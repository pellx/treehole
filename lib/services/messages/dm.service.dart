import '../../api/core/api_client.dart';
import '../../api/core/api_exception.dart';
import '../../api/messages/dm.api.dart';
import '../../api/messages/system.api.dart';
import '../../storage/message.storage.dart';
import '../account/session.service.dart';
import 'message_sync.service.dart';

class DmException implements Exception {
  final String message;
  final bool requiresLogin;
  final String? code;
  const DmException(this.message, {this.requiresLogin = false, this.code});
  @override
  String toString() => message;
}

/// One instance belongs to one authenticated session; never reuse after switching.
class DmService {
  final int sessionId;
  final String accountKey;
  bool _closed = false;
  DmService._(this.sessionId, this.accountKey);
  Future<MessageSyncService> _sync() async =>
      MessageSyncService(await MessageStorage.open(accountKey), _request);

  static Future<DmService?> openLocal() async {
    final s = SessionService.instance.current;
    return s == null ? null : DmService._(s.id, 'user:${s.userId}');
  }

  Future<Map<String, dynamic>?> cached(String namespace, String path) async {
    await _checkSession();
    final key = MessageSyncService.keyFor(namespace, path);
    if (key == null) return null;
    final data = (await MessageStorage.open(accountKey)).read(key);
    await _checkSession();
    return data;
  }

  Future<Map<String, dynamic>> _load(String namespace, String path) async {
    await _checkSession();
    final result = await (await _sync()).load(namespace, path);
    await _checkSession();
    return result;
  }

  static Future<DmService> open() async {
    await SessionService.instance.ensureSession();
    final local = await openLocal();
    if (local == null) {
      throw const DmException('请先登录，再打开消息', requiresLogin: true);
    }
    return local;
  }

  Future<void> _checkSession() async {
    if (_closed || SessionService.instance.current?.id != sessionId) {
      throw const DmException('登录状态已变化，请返回消息页重新进入');
    }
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
        final cache = await MessageStorage.open(accountKey);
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
    await _checkSession();
    try {
      final data = switch (namespace) {
        'dm' => await DmApi.request(sessionId, path, body: body),
        'system' => await SystemApi.request(sessionId, path, body: body),
        _ => throw ArgumentError.value(namespace, 'namespace'),
      };
      await _checkSession();
      return data;
    } on ApiException catch (e) {
      throw DmException(
        e.status == 401 ? '登录已失效，请重新登录' : e.message,
        requiresLogin: e.status == 401,
        code: e.code,
      );
    }
  }

  Future<void> reconnectRealtime() async {
    await _checkSession();
    await SessionService.instance.ensureSession();
  }

  void close() => _closed = true;
}

extension ConversationActions on DmService {
  Future<Json> conversations(int? before, int pinned) => request(
    'conversations${before == null ? '' : '?before_id=$before&before_pinned=$pinned'}',
  );
  Future<Json?> cachedConversations() => cached('dm', 'conversations');
  Future<Json> fromPost(int id) =>
      request('conversations/from-post', body: {'post_id': id});
  Future<Json> startChat(int peer) =>
      request('conversations', body: {'peer_user_id': peer});
  Future<Json> respond(int id, bool accepted) =>
      request('conversations/$id/${accepted ? 'accept' : 'reject'}', body: {});
  Future<Json> preferences(int id, String field, bool value) =>
      request('conversations/$id/preferences', body: {field: value});
  Future<Json> markRead(int id, int seq) =>
      request('conversations/$id/read', body: {'last_read_seq': seq});
  Future<Json> markAllRead() => request('read-all', body: {});
  Future<Json> unread([int? id]) =>
      request(id == null ? 'unread' : 'conversations/$id/unread');
  Future<Json?> cachedHistory(int id) =>
      cached('dm', 'conversations/$id/messages');
  Future<Json> history(int id, int? before) => request(
    'conversations/$id/messages${before == null ? '' : '?before_seq=$before'}',
  );
  Future<Json> sendText(int id, String text, String key) => request(
    'conversations/$id/messages',
    body: {'content': text, 'client_message_id': key},
  );
}

extension SystemInboxActions on DmService {
  Future<Json> summary() => systemRequest('summary');
  Future<Json?> cachedSummary() => cached('system', 'summary');
  Future<Json?> cachedInbox(String category) =>
      cached('system', '?category=$category');
  Future<Json> inbox(String category, [int? before]) => systemRequest(
    '?category=$category${before == null ? '' : '&before_id=$before'}',
  );
  Future<Json> readNotification(int id) => systemRequest('$id/read', body: {});
}
