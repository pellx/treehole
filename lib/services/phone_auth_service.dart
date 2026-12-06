import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

import '../config/api_config.dart';
import '../models/device_fingerprint.dart';
import 'api.dart';
import 'avatar_storage.dart';
import 'device_credential_store.dart';
import 'device_fingerprint.dart';
import 'phone_account_store.dart';
import 'storage.dart';

/// 短信认证 v2（`/user/phone-auth/v2`）与账号会话。
///
/// 所有请求都经后端仓库 `treehole_backend_nestjs/sdk/flutter` 的
/// [TreeholeClient] 发出：
///   1. 人机验证 → [start]（startPhoneAuthV2，带本次安装的 UUID）
///   2. 手机号 → [sendCode]（sendPhoneAuthV2Code）
///   3. 短信验证码 → [verifyCode]（verifyPhoneAuthV2Code，带旧账号凭据）
///   4. registration_required → [register] / [claim]
///   5. Session 续期 → [refresh]（refreshPhoneSession）
///   6. 设备管理 → [listSessions] / [revokeSession] / [revokeAllSessions]
///   7. 换绑手机号 → [startPhoneChange]
///
/// 失败统一返回 null，并把原因写入 [ApiService.lastError]（优先服务端 code，
/// 其次 message），沿用现有页面展示错误的写法。
class PhoneAuthService {
  PhoneAuthService._();

  /// API 前缀（保留完整前缀，SDK 自行拼接后续路径）
  static const String baseUrl = '$kApiOrigin/node/';

  /// 续期令牌已失效：该账号须重新短信登录
  static const String sessionInvalid = 'PHONE_SESSION_INVALID';

  /// 流程已过期（flow_id 超过有效期），须从 startPhoneAuthV2 重新开始
  static const String flowExpired = 'PHONE_AUTH_FLOW_EXPIRED';

  /// 流程阶段与请求不匹配（如验证码已用掉后又去发短信）
  static const String stateChanged = 'PHONE_AUTH_STATE_CHANGED';

  /// 同一续期令牌 60 秒内只能续签一次
  static const String refreshTooSoon = 'SESSION_REFRESH_TOO_SOON';

  /// 认领原账号时没有可提交的旧凭据
  static const String proofRequired = 'SAVED_ACCOUNT_PROOF_REQUIRED';

  static TreeholeClient _client = TreeholeClient(
    baseUri: Uri.parse(baseUrl),
    sessionProvider: _readSession,
  );

  static TreeholeClient get client => _client;

  /// 测试注入 MockClient；生产代码不要使用
  @visibleForTesting
  static set debugClient(TreeholeClient client) => _client = client;

  /// SDK 发带登录态的请求（设备列表、退出设备、换绑手机号）时读取当前账号
  static Future<TreeholeSession?> _readSession() async {
    final account = await PhoneAccountStore.current();
    if (account == null) return null;
    return TreeholeSession(
      id: account.sessionId,
      secret: account.sessionSecret,
    );
  }

  /// 1) 人机验证通过后开启流程，返回 flow_id（10 分钟有效）
  static Future<PhoneAuthFlow?> start(String captchaVerification) =>
      _guard(() async {
        final installationId = await PhoneAccountStore.installationId();
        return _client.startPhoneAuthV2(
          installationId: installationId,
          captchaVerification: captchaVerification,
          deviceName: await _deviceName(),
        );
      });

  /// 2) 向手机号发送与本次流程关联的验证码
  static Future<PhoneAuthSms?> sendCode(String flowId, String phone) =>
      _guard(() => _client.sendPhoneAuthV2Code(flowId, phone));

  /// 3) 提交短信验证码；返回 authenticated / registration_required，
  /// 换绑流程返回 new_phone_required / phone_changed。
  ///
  /// [withLegacyProof] 为 true（登录 / 注册）时带上本机旧账号凭据，供服务端
  /// 判断能否认领原账号；换绑手机号不需要，设为 false。
  static Future<TreeholePhoneAuthV2Result?> verifyCode({
    required String flowId,
    required String code,
    bool withLegacyProof = true,
  }) async {
    final proof = withLegacyProof
        ? await legacyProof()
        : (session: null, saved: null);
    return _guard(
      () => _client.verifyPhoneAuthV2Code(
        flowId,
        code,
        legacySession: proof.session,
        savedAccount: proof.saved,
      ),
    );
  }

  /// 4a) registration_required：填写昵称注册新账号
  static Future<TreeholePhoneSession?> register(
    String flowId,
    String displayName,
  ) => _guard(() => _client.registerPhoneAuthV2(flowId, displayName));

  /// 4b) registration_required + canBind：把手机号绑到本机原账号，保留原 user_id
  static Future<TreeholePhoneSession?> claim(String flowId) async {
    final proof = await legacyProof();
    if (proof.session == null && proof.saved == null) {
      ApiService.lastError = proofRequired;
      return null;
    }
    return _guard(
      () => _client.claimPhoneAuthV2(
        flowId,
        legacySession: proof.session,
        savedAccount: proof.saved,
      ),
    );
  }

  /// 5) 用续期令牌换新的 Session 与续期令牌
  static Future<TreeholePhoneSession?> refresh(String refreshToken) async =>
      (await refreshResult(refreshToken)).session;

  static Future<({TreeholePhoneSession? session, String? error})> refreshResult(
    String refreshToken,
  ) async {
    try {
      final session = await _client.refreshPhoneSession(refreshToken);
      ApiService.lastError = null;
      return (session: session, error: null);
    } on TreeholeApiException catch (e) {
      final error = _apiErrorOf(e);
      // A gateway error may arrive after the server has already rotated the token.
      final reason = switch ((e.statusCode, error)) {
        (401, sessionInvalid) => sessionInvalid,
        (409, refreshTooSoon) => refreshTooSoon,
        (502, _) => ApiService.errNetwork,
        (504, _) => ApiService.errTimeout,
        _ => '续签服务暂不可用',
      };
      ApiService.lastError = reason;
      return (session: null, error: reason);
    } catch (e) {
      final error = _networkErrorOf(e);
      ApiService.lastError = error;
      return (session: null, error: error);
    }
  }

  /// 6) 当前账号的登录设备：`{ id, device_name, last_seen_at }`
  static Future<List<JsonObject>?> listSessions({TreeholeSession? session}) =>
      _guard(() => _client.listPhoneSessions(session: session));

  /// 退出指定设备的登录
  static Future<bool> revokeSession(int id, {TreeholeSession? session}) async {
    final ok = await _guard(() async {
      await _client.revokePhoneSession(id, session: session);
      return true;
    });
    return ok == true;
  }

  /// 退出当前账号在所有设备上的登录
  static Future<bool> revokeAllSessions({TreeholeSession? session}) async {
    final ok = await _guard(() async {
      await _client.revokeAllPhoneSessions(session: session);
      return true;
    });
    return ok == true;
  }

  /// 7) 换绑手机号：人机验证后开启流程，先验证旧手机号
  static Future<PhoneAuthFlow?> startPhoneChange(
    String captchaVerification, {
    int? expectedUserId,
  }) => _guard(() async {
    if (expectedUserId == null) {
      return _client.startPhoneChange(captchaVerification);
    }
    final account = await PhoneAccountStore.current();
    if (account?.userId != expectedUserId) {
      throw TreeholeApiException(401, {'code': sessionInvalid});
    }
    return _client.startPhoneChange(
      captchaVerification,
      session: TreeholeSession(
        id: account!.sessionId,
        secret: account.sessionSecret,
      ),
    );
  });

  /// 旧账号凭据：升级前保存的 Session，或用户令牌 + 设备凭据。
  ///
  /// 只用于让服务端确认「这台设备上的旧账号」并保留它；格式不合法时不提交，
  /// 避免连带整个请求被参数校验拒绝。
  static Future<({TreeholeSession? session, TreeholeRegistration? saved})>
  legacyProof() async {
    final sessionId = await DeviceCredentialStore.getLegacySessionId();
    final sessionSecret = await DeviceCredentialStore.getLegacySessionSecret();
    final session =
        sessionId != null &&
            sessionId > 0 &&
            sessionSecret != null &&
            _hex64.hasMatch(sessionSecret)
        ? TreeholeSession(id: sessionId, secret: sessionSecret)
        : null;

    final deviceSecret = await DeviceCredentialStore.getDeviceSecret();
    final userToken = await DeviceCredentialStore.getUserExternalToken();
    final saved =
        deviceSecret != null &&
            _hex64.hasMatch(deviceSecret) &&
            userToken != null &&
            userToken.trim().isNotEmpty
        ? TreeholeRegistration(
            userToken: userToken.trim(),
            device: TreeholeDeviceCredential(
              deviceId: await DeviceCredentialStore.getDeviceId(),
              secret: deviceSecret,
            ),
          )
        : null;
    return (session: session, saved: saved);
  }

  /// 保存账号会话并设为当前账号：Session 与续期令牌在同一次写入里落盘。
  ///
  /// [claimedLegacy] 为 true 表示刚认领了原账号，旧版会话与令牌不再需要。
  static Future<void> persistSession(
    TreeholePhoneSession session, {
    bool claimedLegacy = false,
    String? displayName,
  }) async {
    final previous = await PhoneAccountStore.current();
    final sameAccount = previous?.userId == session.userId;
    if (previous != null && !sameAccount) {
      // 换账号：头像与昵称是按当前账号展示的
      try {
        await AvatarStorage.clear();
      } catch (e) {
        debugPrint('[PhoneAuthService] 清除头像失败: $e');
      }
      await PostStorage.saveDisplayName('');
    }
    await PhoneAccountStore.save(
      PhoneAccount.fromSession(
        session,
        displayName:
            displayName ??
            (await PhoneAccountStore.byUserId(session.userId))?.displayName,
      ),
    );
    await PhoneAccountStore.setCurrent(session.userId);
    await PostStorage.setActivationPending(false);
    await PostStorage.clearRegistrationRequestId();
    await PostStorage.setRegistered(true);
    if (claimedLegacy) await DeviceCredentialStore.clearLegacyAccount();
  }

  /// 设备列表里展示的名称（服务端限 50 字）；采集失败时不给
  static Future<String?> _deviceName() async {
    try {
      final fp = await DeviceFingerprintService.collect();
      final String name;
      if (fp.platform == DevicePlatform.android && fp.android != null) {
        name = '${fp.android!.build.brand} ${fp.android!.build.model}'.trim();
      } else if (fp.platform == DevicePlatform.ios && fp.ios != null) {
        name = fp.ios!.device.modelName.trim();
      } else {
        return null;
      }
      if (name.isEmpty) return null;
      return name.length > 50 ? name.substring(0, 50) : name;
    } catch (e) {
      debugPrint('[PhoneAuthService] 读取设备名称失败: $e');
      return null;
    }
  }

  static final RegExp _hex64 = RegExp(r'^[a-f0-9]{64}$');

  static Future<T?> _guard<T>(Future<T> Function() call) async {
    ApiService.lastError = null;
    try {
      final result = await call();
      ApiService.lastError = null;
      return result;
    } on TreeholeApiException catch (e) {
      ApiService.lastError = _apiErrorOf(e);
      debugPrint('[PhoneAuthService] ${e.statusCode} ${ApiService.lastError}');
      return null;
    } catch (e) {
      ApiService.lastError = _networkErrorOf(e);
      debugPrint('[PhoneAuthService] error: $e');
      return null;
    }
  }

  /// 服务端业务码优先；没有 code 时退回 message（Nest 校验错误为数组）
  static String _apiErrorOf(TreeholeApiException e) {
    final code = e.code;
    if (code != null && code.isNotEmpty) return code;
    if (e.messages.isNotEmpty) return e.messages.first;
    return '操作失败';
  }

  static String _networkErrorOf(Object e) =>
      e is TimeoutException ? ApiService.errTimeout : ApiService.errNetwork;
}
