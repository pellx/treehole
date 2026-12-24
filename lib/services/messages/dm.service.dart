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
  final int _userId;
  bool _closed = false;
  MessageSyncService? _messages;
  DmService._(this.sessionId, this._userId) : accountKey = 'user:$_userId';

  Future<MessageSyncService> _sync() async {
    _checkSession();
    final saved = _messages;
    if (saved != null) return saved;
    final cache = await MessageStorage.open(accountKey);
    _checkSession();
    return _messages ??= MessageSyncService(
      cache,
      _request,
      userId: _userId,
      sessionId: sessionId,
      checkSession: _checkSession,
    );
  }

  static Future<DmService?> openLocal() async {
    final s = SessionService.instance.current;
    return s == null ? null : DmService._(s.id, s.userId);
  }

  bool _isReplyPage(String namespace, String path) =>
      namespace == 'system' &&
      Uri.parse(path).queryParameters['category'] == 'reply';

  Future<Json?> cached(String namespace, String path) async {
    _checkSession();
    // 拉黑、删帖或隐藏评论未必推进消息版本；不能从旧缓存展示署名和正文。
    if (_isReplyPage(namespace, path)) return null;
    final data = (await _sync()).cached(namespace, path);
    _checkSession();
    return data;
  }

  Future<Json> _load(String namespace, String path) async {
    final sync = await _sync();
    final result = _isReplyPage(namespace, path)
        ? await sync.verifiedReplies(path)
        : await sync.load(namespace, path);
    _checkSession();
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

  void _checkSession() {
    final current = SessionService.instance.current;
    if (_closed || current?.id != sessionId || current?.userId != _userId) {
      throw const DmException('登录状态已变化，请返回消息页重新进入');
    }
  }

  Json? _draftTarget;
  int _draftGeneration = 0;

  Future<Json> request(String path, {Json? body}) async {
    if (body == null) return _load('dm', path);
    if (path.startsWith('local/')) {
      final parts = path.split('/');
      await (await _sync()).local(
        int.parse(parts[1]),
        parts[2],
        seq: body['seq'] as int?,
      );
      _checkSession();
      return {};
    }
    if (path == 'send' && body['target']['conversation_id'] == 0) {
      final target = _draftTarget;
      if (target == null) throw const DmException('请重新选择私信对象');
      return _request('dm', path, body: {...body, 'target': target});
    }
    final lookup = path == 'lookup-peer';
    // 首发保留原始来源，便于服务端在发送时重新核验署名和可见性。
    final Json? target = switch (path) {
      'conversations' => {'peer_user_id': body['peer_user_id']},
      'conversations/from-post' => {'source_post_id': body['post_id']},
      'conversations/from-comment' => {'source_comment_id': body['comment_id']},
      _ => null,
    };
    if (lookup || target != null) {
      final generation = lookup ? null : ++_draftGeneration;
      if (!lookup) _draftTarget = null;
      final result = await _request(
        'dm',
        lookup ? 'conversations' : path,
        body: body,
        invalidate: false,
      );
      _checkSession();
      final conversation = result['conversation'];
      if (result['user_id'] != _userId ||
          conversation is! Json ||
          conversation['id'] is! int ||
          conversation['id'] < 0 ||
          conversation['peer_user_id'] is! int ||
          conversation['peer_user_id'] <= 0 ||
          conversation['peer_user_id'] == _userId ||
          (body['peer_user_id'] != null &&
              conversation['peer_user_id'] != body['peer_user_id'])) {
        throw const DmException('私信对象不匹配，请重新选择');
      }
      if (!lookup) {
        if (generation != _draftGeneration) throw const DmException('私信对象已变化');
        if (conversation['id'] == 0) _draftTarget = target;
      }
      return result;
    }
    return _request('dm', path, body: body);
  }

  Future<Json> systemRequest(String path, {Json? body}) async {
    if (body == null) return _load('system', path);
    final result = await (await _sync()).systemAction(path, body);
    _checkSession();
    if (result['success'] != true) throw const DmException('服务器未确认操作');
    return result;
  }

  Future<Map<String, dynamic>> _request(
    String namespace,
    String path, {
    Map<String, dynamic>? body,
    bool invalidate = true,
  }) async {
    _checkSession();
    try {
      final data = switch (namespace) {
        'dm' => await DmApi.request(sessionId, path, body: body),
        'system' => await SystemApi.request(sessionId, path, body: body),
        _ => throw ArgumentError.value(namespace, 'namespace'),
      };
      _checkSession();
      if (body != null && invalidate) {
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
    _checkSession();
    await SessionService.instance.ensureSession();
    _checkSession();
  }

  void close() => _closed = true;
}

extension ConversationActions on DmService {
  Future<Json> conversations() => request('conversations');
  Future<Json?> cachedConversations() => cached('dm', 'conversations');
  Future<Json> fromPost(int id) =>
      request('conversations/from-post', body: {'post_id': id});
  Future<Json> fromComment(int id) =>
      request('conversations/from-comment', body: {'comment_id': id});
  Future<Json> lookupPeer(int peer) =>
      request('lookup-peer', body: {'peer_user_id': peer});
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
  Future<Json> sendText(
    int id,
    String text,
    String key, {
    int? reply,
    int? draftPeerId,
  }) => sendMessage(
    id,
    'text',
    {'text': text},
    key,
    reply: reply,
    draftPeerId: draftPeerId,
  );
  Future<Json> sendMessage(
    int id,
    String type,
    Json content,
    String key, {
    int? reply,
    int? draftPeerId,
  }) => request(
    'send',
    body: {
      'target': id == 0 && draftPeerId != null
          ? {'peer_user_id': draftPeerId}
          : {'conversation_id': id},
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
  Future<Json> notificationSnapshot() => systemRequest('notification-snapshot');
  Future<Json?> cachedSummary() => cached('system', 'summary');
  Future<Json?> cachedInbox(String category) =>
      cached('system', '?category=$category');
  Future<Json> inbox(String category, [int? before]) => systemRequest(
    '?category=$category${before == null ? '' : '&before_id=$before'}',
  );
  Future<Json> readNotification(int id) => systemRequest('$id/read', body: {});
  Future<Json> readCategory(String category) =>
      systemRequest('read-category', body: {'category': category});
  Future<Json> deleteReplyNotification(int id) =>
      systemRequest('$id/delete-reply', body: {});
}
