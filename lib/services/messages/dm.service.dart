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
    final data = (await _sync()).cached(namespace, path);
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
    if (path.startsWith('local/')) {
      await _checkSession();
      final parts = path.split('/');
      await (await _sync()).local(
        int.parse(parts[1]),
        parts[2],
        seq: body['seq'] as int?,
      );
      return {};
    }
    if (path == 'send') {
      final data = Map<String, dynamic>.of(body);
      if (data['target']['conversation_id'] == 0) data['target'] = _draftTarget;
      return _request('dm', path, body: data);
    }
    final data = await _request('dm', path, body: body);
    if (path == 'conversations' || path == 'conversations/from-post') {
      _draftTarget = path == 'conversations'
          ? body
          : {'source_post_id': body['post_id']};
    }
    return data;
  }

  Json? _draftTarget;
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
      if (body != null) {
        MessageSyncService.invalidate();
      }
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
  Future<Json> conversations() => request('conversations');
  Future<Json?> cachedConversations() => cached('dm', 'conversations');
  Future<Json> fromPost(int id) =>
      request('conversations/from-post', body: {'post_id': id});
  Future<Json> startChat(int peer) =>
      request('conversations', body: {'peer_user_id': peer});
  Future<Json> preferences(int id, String field, bool value) =>
      request('conversations/$id/preferences', body: {field: value});
  Future<Json> markRead(int id, int seq) =>
      request('conversations/$id/read', body: {'last_read_seq': seq});
  Future<Json> markAllRead() => request('read-all', body: {});
  Future<Json> unread([int? id]) =>
      request(id == null ? 'unread' : 'conversations/$id/unread');
  Future<Json?> cachedHistory(int id) =>
      cached('dm', 'conversations/$id/messages');
  Future<Json> history(int id) => request('conversations/$id/messages');
  Future<Json> sendText(int id, String text, String key, {int? reply}) =>
      sendMessage(id, 'text', {'text': text}, key, reply: reply);
  Future<Json> sendMessage(
    int id,
    String type,
    Json content,
    String key, {
    int? reply,
  }) => request(
    'send',
    body: {
      'target': {'conversation_id': id},
      'type': type,
      'content': content,
      'client_message_id': key,
      if (reply != null) 'reply_to_seq': reply,
    },
  );
  Future<Json> localAction(int id, String action, {int? seq}) =>
      request('local/$id/$action', body: {'seq': seq});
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
