import 'message_cache.dart';
import 'message_sync.dart';
import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config/api_config.dart';
import 'phone_account_store.dart';
import 'session_service.dart';
import 'realtime_service.dart';

class DmException implements Exception {
  final String message;
  final bool requiresLogin;
  final String? code;
  const DmException(this.message, {this.requiresLogin = false, this.code});
  @override
  String toString() => message;
}

/// One instance belongs to one account; never reuse after switching.
class DmApi {
  final http.Client _client = http.Client();
  final int _userId;
  String get accountKey => 'user:$_userId';

  int sessionId;
  String sessionSecret;
  DmApi._(PhoneAccount account)
    : _userId = account.userId,
      sessionId = account.sessionId,
      sessionSecret = account.sessionSecret;
  Future<MessageSync> _sync() async =>
      MessageSync(await MessageCache.open(accountKey), _request);

  /// 不发起网络请求：只打开当前账号的本地缓存。
  static Future<DmApi?> openLocal() async {
    final account = await PhoneAccountStore.current();
    return account == null ? null : DmApi._(account);
  }

  /// 读本地缓存：不联网、不续签，只确认仍是同一个账号
  Future<Map<String, dynamic>?> cached(String namespace, String path) async {
    await _checkAccount();
    final key = MessageSync.keyFor(namespace, path);
    if (key == null) return null;
    final data = (await MessageCache.open(accountKey)).read(key);
    await _checkAccount();
    return data;
  }

  Future<Map<String, dynamic>> _load(String namespace, String path) async {
    await _ensureSession();
    final result = await (await _sync()).load(namespace, path);
    await _checkAccount();
    return result;
  }

  static Future<DmApi> open() async {
    final initial = await PhoneAccountStore.current();
    if (initial == null) {
      throw const DmException('请先登录，再打开消息', requiresLogin: true);
    }
    final api = DmApi._(initial);
    try {
      await api._ensureSession();
      return api;
    } catch (_) {
      api.close();
      rethrow;
    }
  }

  Future<void> _checkAccount() async {
    if ((await PhoneAccountStore.current())?.userId != _userId) {
      throw const DmException('登录状态已变化，请返回消息页重新进入');
    }
  }

  Future<PhoneAccount> _ensureSession() async {
    await _checkAccount();
    final account = await SessionService.instance.freshAccount(
      expectedUserId: _userId,
    );
    await _checkAccount();
    if (account != null) {
      sessionId = account.sessionId;
      sessionSecret = account.sessionSecret;
      return account;
    }
    final access = await SessionService.instance.currentAccess();
    if (access == AccountAccess.unavailable || access == AccountAccess.ready) {
      throw const DmException('暂时无法验证登录，请稍后重试');
    }
    throw const DmException('登录已失效，请返回消息页重新登录', requiresLogin: true);
  }

  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (body == null) return _load('dm', path);
    final data = await _request('dm', path, body: body);
    if (path == 'conversations' || path == 'conversations/from-post') {
      try {
        final row = data['conversation'] as Map<String, dynamic>;
        final cache = await MessageCache.open(accountKey);
        await cache.serial('dm/conversations', () async {
          final saved = cache.read('dm/conversations');
          if (saved != null &&
              !(saved['items'] as List).any(
                (item) => item['id'] == row['id'],
              )) {
            final state = await _request(
              'dm',
              'conversations/state',
              body: {
                'known': [
                  {'id': row['id'], 'hash': List.filled(64, '0').join()},
                ],
              },
            );
            (saved['items'] as List).addAll(state['items'] as List);
            await cache.write('dm/conversations', saved);
          }
        });
      } catch (_) {}
    }
    if (RegExp(r'^conversations/[0-9]+/messages$').hasMatch(path)) {
      try {
        await (await _sync()).recordSent(path, data);
      } catch (_) {}
    }
    return data;
  }

  /// 接受 / 拒绝陌生人的私信请求（仅接收方可调用）。
  Future<Map<String, dynamic>> accept(int id) =>
      request('conversations/$id/accept', body: const {});

  Future<Map<String, dynamic>> reject(int id) =>
      request('conversations/$id/reject', body: const {});

  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) => body == null
      ? _load('system', path)
      : _request('system', path, body: body);

  Future<Map<String, dynamic>> _request(
    String namespace,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final account = await _ensureSession();
    final uri = Uri.parse('$kApiOrigin/node/messages/$namespace/$path');
    final headers = {
      'x-session-id': '${account.sessionId}',
      'x-session-secret': account.sessionSecret,
      'Content-Type': 'application/json',
    };
    try {
      final response =
          await (body == null
                  ? _client.get(uri, headers: headers)
                  : _client.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(const Duration(seconds: 20));
      await _checkAccount();
      if (response.statusCode == 401) {
        await SessionService.instance.invalidate(account);
        await (await MessageCache.open(accountKey)).clear();
        throw const DmException('登录已失效，请返回消息页重新登录', requiresLogin: true);
      }
      if (response.statusCode == 404 &&
          !response.headers['content-type'].toString().contains('json')) {
        throw const DmException('私信接口尚未就绪，请检查后端部署');
      }
      if (response.statusCode >= 500) {
        throw const DmException('私信服务暂不可用，请稍后重试');
      }
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final message = decoded['message'];
        throw DmException(
          message is String
              ? message
              : message is List
              ? message.join('；')
              : '请求失败，请重试',
          code: decoded['code'] as String?,
        );
      }
      return decoded;
    } on TimeoutException {
      throw const DmException('请求超时，请重试');
    } on http.ClientException {
      throw const DmException('网络连接失败，请重试');
    } on FormatException {
      throw const DmException('私信接口响应异常，请检查后端部署');
    }
  }

  Future<void> reconnectRealtime() async {
    final account = await _ensureSession();
    RealtimeService.instance.connect(
      sessionId: account.sessionId,
      sessionSecret: account.sessionSecret,
    );
  }

  void close() => _client.close();
}
