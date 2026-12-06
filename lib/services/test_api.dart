import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'device_credential_store.dart';

/// 测试后端的造数接口（`/test/*`，仅后端 `TEST_MODEL=true` 时存在）。
///
/// 只在调试面板里使用。线上后端没有这些路由，调用会得到 404，
/// [lastError] 会说明「当前后端未开启测试模式」。
class TestApi {
  TestApi._();

  static const _timeout = Duration(seconds: 10);

  static http.Client _client = http.Client();

  /// 测试注入 MockClient；生产代码不要使用
  @visibleForTesting
  static set debugClient(http.Client client) => _client = client;

  /// 最近一次失败的原因
  static String? lastError;

  static Uri _uri(String path) => Uri.parse('$kApiOrigin/node/test/$path');

  static Future<Map<String, dynamic>?> _call(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    lastError = null;
    try {
      final request = http.Request(method, _uri(path))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body ?? const <String, Object?>{});
      if (kTestApiKey.isNotEmpty) request.headers['x-test-key'] = kTestApiKey;
      final response =
          await http.Response.fromStream(await _client.send(request))
              .timeout(_timeout);
      Object? decoded;
      try {
        decoded = response.body.isEmpty ? null : jsonDecode(response.body);
      } catch (_) {
        // 非 JSON 响应体：按状态码处理
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return decoded is Map<String, dynamic>
            ? decoded
            : <String, dynamic>{};
      }
      if (response.statusCode == 404) {
        lastError = '当前后端未开启测试模式（/test 不存在）';
        return null;
      }
      final detail = decoded is Map
          ? (decoded['code'] ?? decoded['message'])
          : null;
      lastError = detail is String && detail.isNotEmpty
          ? detail
          : 'HTTP ${response.statusCode}';
      return null;
    } catch (e) {
      lastError = '请求失败：$e';
      return null;
    }
  }

  /// 测试后端配置：测试号段、固定验证码、人机验证令牌
  static Future<Map<String, dynamic>?> info() => _call('GET', 'info');

  /// 释放手机号：清空该号码的绑定并注销其会话，之后同一号码可重新注册
  static Future<bool> releasePhone(String phone) async =>
      (await _call('POST', 'phone/release', {'phone': phone}))?['released'] ==
      true;

  /// 造一个未绑手机的旧版账号，返回可导入本机的旧凭据
  static Future<Map<String, dynamic>?> createLegacyAccount({
    String? displayName,
  }) =>
      _call('POST', 'legacy-account', {'user_display_id': displayName ?? ''});

  /// 让服务端某个 Session 立即过期（保留续期令牌）：
  /// App 下次带 Session 的请求会得到 401，随后自动续签
  static Future<bool> expireSession(int sessionId) async =>
      (await _call('POST', 'session/expire', {'session_id': sessionId}))?[
          'expired'] ==
      true;

  /// 注销服务端某个会话（含续期令牌）：
  /// App 续签会得到 PHONE_SESSION_INVALID，须重新短信登录
  static Future<bool> revokeSession(int sessionId) async =>
      (await _call('POST', 'session/revoke', {'session_id': sessionId}))?[
          'revoked'] ==
      true;

  /// 把旧凭据写入本机安全存储（模拟「升级前已登录的旧用户」）
  static Future<void> importLegacyCredentials(Map<String, dynamic> creds) async {
    final sessionId = creds['session_id'];
    final sessionSecret = creds['session_secret'];
    final deviceId = creds['device_id'];
    final deviceSecret = creds['device_secret'];
    final userToken = creds['user_token'];
    if (sessionId is int) await DeviceCredentialStore.saveSessionId(sessionId);
    if (sessionSecret is String) {
      await DeviceCredentialStore.saveSessionSecret(sessionSecret);
    }
    if (deviceId is int) await DeviceCredentialStore.saveDeviceId(deviceId);
    if (deviceSecret is String) {
      await DeviceCredentialStore.saveDeviceSecret(deviceSecret);
    }
    if (userToken is String) {
      await DeviceCredentialStore.saveUserExternalToken(userToken);
    }
  }
}
