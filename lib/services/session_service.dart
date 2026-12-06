import 'dart:async';

import 'package:flutter/material.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

import '../app_navigator.dart';
import '../theme/app_colors.dart';
import '../theme/app_dimens_accent.dart';
import 'account_display.dart';
import 'api.dart';
import 'avatar_storage.dart';
import 'device_credential_store.dart';
import 'phone_account_store.dart';
import 'phone_auth_service.dart';
import 'realtime_service.dart';
import 'storage.dart';

/// Session 管理服务（短信认证 v2）。
///
/// 账号按 userId 保存在 [PhoneAccountStore]：Session（30 分钟）与续期令牌
/// （每次成功续签后 30 天）成对存放。调用时机：App 启动 / 回前台、每次唤出
/// 输入框或发起带登录态的请求之前。
///
/// 逻辑：
///   1. 没有当前账号 → 未登录，交给手机号登录页
///   2. Session 临近到期或已过期 → 调 refreshPhoneSession() 续签；
///      同一账号同时只有一个续签请求，成功后一次性保存新的 Session 和令牌，
///      再用新会话重连实时连接
///   3. 续期令牌失效（PHONE_SESSION_INVALID）→ 移除该账号，重新短信登录
///   4. 同机多账号：切换只换当前账号，请求与实时连接随之切换
enum AccountAccess { signedOut, ready, unavailable, reauthenticate }

enum LocalLogoutResult { revoked, localOnly, unchanged }

class SessionService {
  static final SessionService instance = SessionService._();

  /// 距到期不足该时长就提前续签
  static const refreshLead = Duration(minutes: 2);

  /// 测试用：跳过实时连接的建立（单元测试里不建 Socket.IO 连接）
  @visibleForTesting
  static bool debugSkipRealtime = false;

  /// 正在进行的 ensureSession 调用，让并发调用者等待而非直接失败
  Completer<bool>? _pending;

  /// 上述调用开始时的当前账号；等待期间若账号已切换，要按新账号重新确认
  int? _pendingUserId;

  /// 各账号正在进行的续签：同一账号同时只发一个请求
  final Map<(int, String), Future<bool>> _refreshing = {};

  /// 收到 401 等「服务端认为 Session 已失效」的信号：下次 ensureSession 立即续签
  final Set<(int, int, String)> _rejectedAccess = {};

  /// 退出登录进行中：阻断 ensureSession 与 WS 推送触发自动重建
  bool _loggingOut = false;
  final Map<int, int> _replacingSessions = {};

  /// Invalidation still removes the old credentials, but must not pop the login route.
  Future<T> runPhoneSignIn<T>(Future<T> Function() submit) async {
    final id = (await PhoneAccountStore.current())?.sessionId;
    if (id == null) return submit();
    _replacingSessions.update(id, (count) => count + 1, ifAbsent: () => 1);
    try {
      return await submit();
    } finally {
      final remaining = _replacingSessions[id]! - 1;
      if (remaining == 0) {
        _replacingSessions.remove(id);
      } else {
        _replacingSessions[id] = remaining;
      }
    }
  }

  int? _changingPhoneSession;
  bool _deferredInvalidation = false;
  final Map<int, bool> _localRevocations = {};

  SessionService._() {
    RealtimeService.instance.bindHandlers(
      // v2 没有设备绑定，旧版的解绑推送不再处理
      bindingUnbound: (_) {},
      sessionInvalidated: (id) {
        unawaited(handleSessionInvalidatedFromWs(id));
      },
    );
  }

  /// 使当前 Session 失效（收到 401 等信号时调用）；下次 ensureSession 会续签
  Future<void> invalidate(PhoneAccount requestAccount) async {
    final saved = await PhoneAccountStore.byUserId(requestAccount.userId);
    if (saved != null && _accessKey(saved) == _accessKey(requestAccount)) {
      _rejectedAccess.add(_accessKey(requestAccount));
    }
  }

  (int, int, String) _accessKey(PhoneAccount account) =>
      (account.userId, account.sessionId, account.sessionSecret);

  /// 确保当前账号有可用 Session。
  ///
  /// 返回 true 表示 Session 已就绪可用，false 表示未登录或登录已失效。
  Future<bool> ensureSession() async {
    var account = await PhoneAccountStore.current();
    if (_loggingOut) return false;
    while (true) {
      final pending = _pending;
      if (pending == null) break;
      final owner = _pendingUserId;
      final bool ok;
      try {
        ok = await pending.future;
      } catch (_) {
        break;
      }
      account = await PhoneAccountStore.current();
      if (_loggingOut) return false;
      if (account?.userId == owner) return ok;
      // 等待期间当前账号已切换（切号 / 退出）：按当前账号重新确认
    }
    final completer = Completer<bool>();
    _pending = completer;
    _pendingUserId = account?.userId;
    try {
      final ok = await _ensure();
      if (ok) {
        await _syncRealtime();
      } else if ((await PhoneAccountStore.current())?.userId ==
          account?.userId) {
        RealtimeService.instance.disconnect();
      }
      completer.complete(ok);
      return ok;
    } catch (e) {
      RealtimeService.instance.disconnect();
      completer.complete(false);
      rethrow;
    } finally {
      _pending = null;
      _pendingUserId = null;
    }
  }

  /// 发起带登录态的请求前取当前 Session；临近到期或已过期时先续签。
  Future<PhoneAccount?> freshAccount({int? expectedUserId}) async {
    final initial = await PhoneAccountStore.current();
    if (initial == null ||
        (expectedUserId != null && initial.userId != expectedUserId)) {
      return null;
    }
    if (!await ensureSession()) return null;
    final account = await PhoneAccountStore.current();
    return !_loggingOut && account?.userId == initial.userId ? account : null;
  }

  Future<AccountAccess> currentAccess() async {
    final account = await PhoneAccountStore.current();
    if (account == null) return AccountAccess.signedOut;
    if (account.expiresAt.isAfter(DateTime.now()) &&
        !_rejectedAccess.contains(_accessKey(account))) {
      return AccountAccess.ready;
    }
    return account.refreshUncertain
        ? AccountAccess.reauthenticate
        : AccountAccess.unavailable;
  }

  Future<TreeholeSession?> freshSession() async {
    final account = await freshAccount();
    if (account == null) return null;
    return TreeholeSession(
      id: account.sessionId,
      secret: account.sessionSecret,
    );
  }

  /// 手机号登录 / 注册 / 认领成功：保存会话、接上实时连接并同步昵称。
  Future<void> adoptPhoneSession(
    TreeholePhoneSession session, {
    bool claimedLegacy = false,
    String? displayName,
  }) async {
    await PhoneAuthService.persistSession(
      session,
      claimedLegacy: claimedLegacy,
      displayName: displayName,
    );
    notifyAccountDisplayChanged();
    unawaited(syncProfile());
  }

  /// 从服务端拉取当前账号昵称，写入展示缓存与账号记录。
  /// 失败不影响已保存的会话。
  Future<void> syncProfile() async {
    try {
      final account = await freshAccount();
      if (account == null) return;
      final profile = await ApiService.getUserProfile(
        sessionId: account.sessionId,
        sessionSecret: account.sessionSecret,
      );
      final name = profile?.userDisplayId ?? '';
      if (name.isEmpty) return;
      await PhoneAccountStore.updateDisplayName(
        account,
        name,
        fromProfile: true,
        updateActiveDisplay: () => PostStorage.saveDisplayName(name),
      );
    } catch (e) {
      debugPrint('[SessionService] 同步昵称失败: $e');
    }
  }

  /// 切换到本机保存的另一个账号：只换当前账号，请求与实时连接随之切换。
  Future<bool> switchToAccount(int userId) async {
    if (_loggingOut) return false;
    final current = await PhoneAccountStore.current();
    if (current?.userId == userId) return ensureSession();
    final target = await PhoneAccountStore.byUserId(userId);
    if (target == null) {
      ApiService.lastError = '该账号已不在本机';
      return false;
    }
    if (_loggingOut || !await _ensureAccount(target)) return false;
    final selected = await PhoneAccountStore.setCurrent(
      userId,
      acceptCurrent: (id) => !_loggingOut && id == current?.userId,
    );
    if (selected == null) return false;
    RealtimeService.instance.disconnect();
    await _applyAccountDisplay(selected);
    notifyAccountDisplayChanged();
    await _syncRealtime();
    unawaited(syncProfile());
    return true;
  }

  /// 退出当前账号在本机的登录：注销服务端 Session 并移除本机保存的会话。
  /// 本机还有其他账号时切到最近使用的那个，否则停留未登录态。
  Future<LocalLogoutResult> logout({int? expectedUserId}) async {
    if (_loggingOut) return LocalLogoutResult.unchanged;
    _loggingOut = true;
    try {
      final account = await PhoneAccountStore.current();
      if (account == null ||
          (expectedUserId != null && account.userId != expectedUserId)) {
        return LocalLogoutResult.unchanged;
      }
      RealtimeService.instance.disconnect();
      var revoked = false;
      {
        try {
          final pending = _refreshing[(account.userId, account.refreshToken)];
          if (pending != null) {
            await pending;
          } else if (!account.refreshUncertain &&
              (account.expiresAt.isBefore(DateTime.now()) ||
                  _rejectedAccess.contains(_accessKey(account)))) {
            await _refresh(account);
          }
          final latest = await PhoneAccountStore.byUserId(account.userId);
          if (latest?.sessionId == account.sessionId) {
            revoked = await PhoneAuthService.revokeSession(
              latest!.sessionId,
              session: latest.session,
            );
          } else if (latest == null) {
            revoked = true;
          }
        } finally {
          await _dropAccount(
            account.userId,
            expectedSessionId: account.sessionId,
          );
        }
      }
      return revoked ? LocalLogoutResult.revoked : LocalLogoutResult.localOnly;
    } finally {
      _loggingOut = false;
    }
  }

  Future<bool> closeAccount(int userId) async {
    final account = await freshAccount(expectedUserId: userId);
    if (account == null) return false;
    return _revokeLocal(account, () => ApiService.closeAccount(account));
  }

  /// 设备页：退出指定设备的登录。退出的是本机当前会话时等同退出登录。
  Future<bool> revokeDevice(int id, {int? expectedUserId}) async {
    final account = await freshAccount(expectedUserId: expectedUserId);
    if (account == null) return false;
    if (account.sessionId == id) {
      return _revokeLocal(
        account,
        () => PhoneAuthService.revokeSession(id, session: account.session),
      );
    }
    return PhoneAuthService.revokeSession(id, session: account.session);
  }

  Future<bool> revokeAllDevices({int? expectedUserId}) async {
    final account = await freshAccount(expectedUserId: expectedUserId);
    if (account == null) return false;
    return _revokeLocal(
      account,
      () => PhoneAuthService.revokeAllSessions(session: account.session),
    );
  }

  Future<bool> _revokeLocal(
    PhoneAccount account,
    Future<bool> Function() revoke,
  ) async {
    final id = account.sessionId;
    if (_localRevocations.containsKey(id)) return false;
    _localRevocations[id] = false;
    var revoked = false;
    try {
      revoked = await revoke();
      if (revoked) await _dropAccount(account.userId, expectedSessionId: id);
      return revoked;
    } finally {
      final notified = _localRevocations.remove(id) == true;
      if (notified && !revoked) {
        await _dropAccount(account.userId, expectedSessionId: id);
      }
    }
  }

  /// Socket.IO：当前 Session 被服务端注销（他处退出、换绑手机号、令牌重放）
  Future<void> handleSessionInvalidatedFromWs(int sessionId) async {
    if (_loggingOut) return;
    if (_localRevocations.containsKey(sessionId)) {
      _localRevocations[sessionId] = true;
      return;
    }
    final owner = await PhoneAccountStore.current();
    if (owner == null || owner.sessionId != sessionId) return;
    if (_localRevocations.containsKey(sessionId)) {
      _localRevocations[sessionId] = true;
      return;
    }
    if (_changingPhoneSession == sessionId) {
      _deferredInvalidation = true;
      return;
    }
    debugPrint('[SessionService] WS session.invalidated');
    final replacing = _replacingSessions.containsKey(sessionId);
    await _dropAccount(owner.userId, expectedSessionId: sessionId);
    if (replacing || await PhoneAccountStore.current() != null) return;
    _popToPostsPage();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_showNoticeDialog('当前账号的登录已失效，请重新登录'));
    });
  }

  Future<bool> _ensure() async {
    final account = await PhoneAccountStore.current();
    if (_loggingOut) return false;
    if (account == null) {
      // An upgraded install may retain an old registered flag but only v1 credentials.
      if (PostStorage.isRegistered()) {
        await _markLoggedOut();
        notifyAccountDisplayChanged();
      }
      ApiService.lastError = null;
      return false;
    }
    return _ensureAccount(account);
  }

  Future<bool> _ensureAccount(PhoneAccount account) async {
    final remaining = account.expiresAt.difference(DateTime.now());
    final rejected = _rejectedAccess.contains(_accessKey(account));
    if (!rejected && remaining >= refreshLead) return true;
    if (account.refreshUncertain) {
      // 续期令牌可能已在服务端轮换：不再自动重放，Session 过期后重新短信登录。
      return !rejected && remaining > Duration.zero;
    }
    return _refresh(account);
  }

  Future<bool> _refresh(PhoneAccount account) {
    final key = (account.userId, account.refreshToken);
    final running = _refreshing[key];
    if (running != null) return running;
    final future = _refreshNow(account);
    _refreshing[key] = future;
    return future.whenComplete(() => _refreshing.remove(key));
  }

  Future<bool> _refreshNow(PhoneAccount account) async {
    final result = await PhoneAuthService.refreshResult(account.refreshToken);
    final refreshed = result.session;
    if (refreshed != null && refreshed.userId == account.userId) {
      final updated = await PhoneAccountStore.updateIfUnchanged(
        account,
        (saved) => saved.copyWith(
          sessionId: refreshed.session.id,
          sessionSecret: refreshed.session.secret,
          refreshToken: refreshed.refreshToken,
          expiresAt: refreshed.expiresAt,
          refreshUncertain: false,
        ),
      );
      _rejectedAccess.remove(_accessKey(account));
      return updated;
    }

    final err = result.error;
    final rejected = _rejectedAccess.contains(_accessKey(account));
    final stillValid = account.expiresAt.isAfter(DateTime.now());
    if (err == PhoneAuthService.sessionInvalid) {
      _rejectedAccess.remove(_accessKey(account));
      await _dropAccount(
        account.userId,
        expectedRefreshToken: account.refreshToken,
      );
      return false;
    }
    if (err == PhoneAuthService.refreshTooSoon) {
      return stillValid && !rejected;
    }
    if (ApiService.isNetworkError(err)) {
      // An ambiguous network failure must not replay a potentially rotated token.
      final saved = await PhoneAccountStore.updateIfUnchanged(
        account,
        (stored) => stored.copyWith(refreshUncertain: true),
      );
      return saved && stillValid && !rejected;
    }
    // Service failures (including 5xx) are not proof of logout.
    return stillValid && !rejected;
  }

  /// 换绑期间等 HTTP 返回，再按原账号清理，不让失效推送弹掉流程。
  Future<bool> changePhone(Future<bool?> Function(int userId) open) async {
    if (_changingPhoneSession != null) return false;
    final account = await freshAccount();
    if (account == null || _changingPhoneSession != null) return false;
    _changingPhoneSession = account.sessionId;
    _deferredInvalidation = false;
    var changed = false;
    try {
      changed = await open(account.userId) == true;
      if (changed) {
        await _dropAccount(
          account.userId,
          expectedSessionId: account.sessionId,
        );
      }
      return changed;
    } finally {
      _changingPhoneSession = null;
      if (!changed && _deferredInvalidation) {
        await handleSessionInvalidatedFromWs(account.sessionId);
      }
    }
  }

  Future<void> _dropAccount(
    int userId, {
    String? expectedRefreshToken,
    int? expectedSessionId,
  }) async {
    if (expectedSessionId != null) {
      _rejectedAccess.removeWhere(
        (key) => key.$1 == userId && key.$2 == expectedSessionId,
      );
    }
    final wasActive = await PhoneAccountStore.remove(
      userId,
      expectedRefreshToken: expectedRefreshToken,
      expectedSessionId: expectedSessionId,
    );
    if (wasActive) {
      RealtimeService.instance.disconnect();
      final fallback = await PhoneAccountStore.current();
      if (fallback == null) {
        await _markLoggedOut();
      } else {
        await PostStorage.setRegistered(true);
        await _applyAccountDisplay(fallback);
      }
    }
    notifyAccountDisplayChanged();
  }

  /// 未登录态。旧版 Session 与设备凭据保留，仍可用于之后认领原账号。
  Future<void> _markLoggedOut() async {
    RealtimeService.instance.disconnect();
    _rejectedAccess.clear();
    await PostStorage.setRegistered(false);
    await PostStorage.setActivationPending(false);
    await PostStorage.clearRegistrationRequestId();
    await _clearAccountDisplay();
  }

  /// 头像与昵称按当前账号展示：换账号时清掉上一个账号的缓存
  Future<void> _applyAccountDisplay(PhoneAccount account) async {
    await _clearAccountDisplay();
    await PostStorage.saveDisplayName(account.displayName ?? '');
  }

  Future<void> _clearAccountDisplay() async {
    await PostStorage.saveDisplayName('');
    try {
      await AvatarStorage.clear();
    } catch (e) {
      debugPrint('[SessionService] 清除头像失败: $e');
    }
  }

  Future<void> _syncRealtime() async {
    if (debugSkipRealtime) return;
    final account = await PhoneAccountStore.current();
    if (_loggingOut || account == null) {
      RealtimeService.instance.disconnect();
      return;
    }
    RealtimeService.instance.connect(
      sessionId: account.sessionId,
      sessionSecret: account.sessionSecret,
    );
  }

  /// 调试面板：只清本机状态、不通知服务端。
  ///
  /// [keepLegacyCredentials] 为 true 时保留旧版凭据（仍可认领原账号）；
  /// 为 false 时连同旧凭据与安装 ID 一起清掉，相当于卸载重装。
  Future<void> debugClearLocal({bool keepLegacyCredentials = false}) async {
    if (keepLegacyCredentials) {
      await PhoneAccountStore.clear();
    } else {
      await DeviceCredentialStore.clearAll();
    }
    await _markLoggedOut();
    notifyAccountDisplayChanged();
  }

  /// 调试面板：把当前账号的 Session 到期时间改到指定时刻（只改本机）。
  /// 用来在不必等 30 分钟的情况下触发「临近到期 / 已过期」的续签。
  Future<bool> debugSetSessionExpiry(DateTime expiresAt) async {
    final account = await PhoneAccountStore.current();
    if (account == null) return false;
    await PhoneAccountStore.save(
      account.copyWith(expiresAt: expiresAt, refreshUncertain: false),
    );
    return true;
  }

  /// 弹出到根路由（贴文 / SquarePage）
  void _popToPostsPage() {
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;
    try {
      nav.popUntil((route) => route.isFirst);
    } catch (e) {
      debugPrint('[SessionService] popToPostsPage: $e');
    }
  }

  Future<void> _showNoticeDialog(String message) async {
    final nav = appNavigatorKey.currentState;
    if (nav == null) return;
    final ctx = nav.overlay?.context;
    if (ctx == null || !ctx.mounted) return;
    try {
      final colors = Theme.of(ctx).extension<AppColors>()!;
      final onSurface = Theme.of(ctx).colorScheme.onSurface;
      await showDialog<void>(
        context: ctx,
        barrierDismissible: true,
        builder: (dialogCtx) => Dialog(
          backgroundColor: colors.common.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AccentDimens.dialogRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(AccentDimens.dialogPadding),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AccentDimens.dialogMessageFontSize,
                    height: AccentDimens.dialogMessageLineHeight,
                    color: onSurface,
                  ),
                ),
                const SizedBox(height: AccentDimens.dialogActionsTopGap),
                SizedBox(
                  height: AccentDimens.dialogActionHeight,
                  width: double.infinity,
                  child: TextButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.common.green,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Text('知道了'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      debugPrint('[SessionService] 提示弹窗失败: $e');
    }
  }
}
