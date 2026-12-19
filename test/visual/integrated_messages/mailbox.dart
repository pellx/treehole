import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/services/messages/message_sync.service.dart';
import 'package:treehole/storage/account.storage.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/message.storage.dart';

import 'sample.dart';

/// 只替换传输与持久化介质。聚合、未读排除、排序与本机清空使用正式同步逻辑。
class SyntheticInbox implements DmService {
  SyntheticInbox._(this._cache, this._server);

  static Future<SyntheticInbox> create({required bool withAccount}) async {
    // bytes 指定 Hive 的内存后端；不调用应用初始化，不读写磁盘和原设备凭证。
    for (final name in [
      'settings',
      'account',
      'custom_colors',
      'dm_notification_preferences',
      'posts',
      'comments',
      'id_list',
    ]) {
      expect(Hive.isBoxOpen(name), isFalse);
      final box = await Hive.openBox(name, bytes: Uint8List(0));
      addTearDown(box.close);
    }
    const name = 'integrated_messages';
    expect(Hive.isBoxOpen(name), isFalse);
    final box = await Hive.openBox<String>(name, bytes: Uint8List(0));
    addTearDown(box.close);
    final sample = sampleMailbox();
    final inbox = SyntheticInbox._(MessageStorage(box, name), sample);
    // 初始只同步最近八条，本机清空后从合成历史页恢复完整对话。
    await inbox._save({
      ...sample,
      'conversations': [
        for (final row in MessageSyncService.rows(sample['conversations']))
          {
            ...row,
            'items': MessageSyncService.rows(row['items']).take(8).toList(),
          },
      ],
    });
    // 正式组件会兜底处理请求错误；即使异常被页面捕获，协议不匹配也要让测试失败。
    addTearDown(() => expect(inbox._unexpectedRequests, isEmpty));
    DmNotificationService.debugPermissionStatus = () async => true;
    DmNotificationService.debugNotificationRequest = inbox._notificationRequest;
    addTearDown(() async {
      if (withAccount) await CredentialStorage.select(null, remove: selfId);
      DmNotificationService.debugPermissionStatus = null;
      DmNotificationService.debugNotificationRequest = null;
    });
    // 仅设置和署名场景需要合成身份。会话已读、通知已读场景不激活全局会话。
    if (withAccount) {
      FlutterSecureStorage.setMockInitialValues({});
      await CredentialStorage.init();
      await CredentialStorage.select(
        Session(selfId, inbox.sessionId, 'demo', 'demo', DateTime.utc(2030)),
      );
      await AccountStorage.saveDisplayName('小树');
      await AccountStorage.saveUserName('小树');
    }
    return inbox;
  }

  final MessageStorage _cache;
  final RowData _server;
  late final _sync = MessageSyncService(_cache, _history);
  final _unexpectedRequests = <String>[];
  final lookups = <int>[];
  final starts = <int>[];
  final localActions = <String>[];
  final openedNotices = <int>[];
  int listLoads = 0;
  final preferences = <String, dynamic>{
    'enabled': true,
    'direct': true,
    'requests': false,
    'accept_requests': true,
    'replies': true,
    'announcements': true,
    'moderation': true,
    'security': true,
  };

  Future<RowData> _notificationRequest(
    int session,
    String path, {
    RowData? body,
  }) async {
    if (session != sessionId) return _unexpected('账号不匹配');
    if (path == 'notification-preferences') {
      if (body != null) preferences.addAll(body);
      return {...preferences};
    }
    if (path == 'conversations' && body == null) {
      return {
        'user_id': selfId,
        'items': [
          {
            'id': 42,
            'peer_user_id': 23407,
            'peer': profile(23407, '秋分'),
            'blocked': true,
          },
        ],
      };
    }
    return _unexpected(path);
  }

  @override
  int get sessionId => 12;
  @override
  String get accountKey => 'integrated-messages';
  @override
  void close() {}
  @override
  Future<void> reconnectRealtime() async {}

  Never _unexpected(String path) {
    _unexpectedRequests.add(path);
    throw StateError('未约定的合成消息请求：$path');
  }

  Future<void> _save(RowData state) {
    final notices = MessageSyncService.rows(state['system_messages']);
    state['counts'] = {
      for (final category in [
        'reply',
        'announcement',
        'moderation',
        'security',
      ])
        category: notices
            .where((n) => n['category'] == category && n['is_read'] == false)
            .length,
    };
    return _cache.write(MessageSyncService.key, state);
  }

  RowData get _state => _cache.read(MessageSyncService.key)!;
  RowData _thread(RowData state, int id) => MessageSyncService.rows(
    state['conversations'],
  ).singleWhere((chat) => chat['id'] == id);

  Future<RowData> _history(
    String namespace,
    String path, {
    RowData? body,
  }) async {
    if (namespace == 'dm' &&
        path == 'conversations/$firstChat/messages' &&
        body == null) {
      return {
        'items': _thread(_server, firstChat)['items'],
        'next_before_seq': null,
      };
    }
    return _unexpected(path);
  }

  @override
  Future<RowData?> cached(String namespace, String path) async =>
      _sync.cached(namespace, path);

  @override
  Future<RowData> request(String path, {RowData? body}) async {
    if (body == null) {
      if (path == 'conversations') {
        listLoads++;
      } else if (!RegExp(r'^conversations/\d+/messages$').hasMatch(path)) {
        return _unexpected(path);
      }
      return _sync.cached('dm', path)!;
    }
    if (path == 'lookup-peer' || path == 'conversations') {
      final peer = body['peer_user_id'] as int;
      (path == 'lookup-peer' ? lookups : starts).add(peer);
      if (peer != 52008) throw const DmException('未找到该用户');
      return {
        'user_id': selfId,
        'conversation': {
          'id': 0,
          'peer_user_id': peer,
          'peer': profile(peer, '林间'),
          'self': profile(selfId, '小树'),
          'status': 'pending',
          'is_requester': true,
          'remaining': 3,
          'can_send': true,
        },
      };
    }
    final parts = path.split('/');
    if (parts.length == 3 &&
        parts.first == 'conversations' &&
        parts.last == 'read') {
      final state = _state;
      final chat = _thread(state, int.parse(parts[1]));
      chat['last_read_seq'] = body['last_read_seq'];
      chat['unread_count'] = 0;
      await _save(state);
      return {'success': true};
    }
    if (parts.length == 3 &&
        parts.first == 'local' &&
        const ['clear', 'restore'].contains(parts.last)) {
      localActions.add(path);
      await _sync.local(
        int.parse(parts[1]),
        parts.last,
        seq: body['seq'] as int?,
      );
      return {};
    }
    return _unexpected(path);
  }

  @override
  Future<RowData> systemRequest(String path, {RowData? body}) async {
    final category = Uri.parse(path).queryParameters['category'];
    if (body == null && category != null) {
      final data = _sync.cached('system', path)!;
      // 缓存只提供回复元数据；用本轮合成服务端结果补充可见正文和公开署名。
      if (category == 'reply') {
        data['items'] = MessageSyncService.rows(
          _server['system_messages'],
        ).where((row) => row['category'] == category).toList();
      }
      return data;
    }
    if (body != null && RegExp(r'^\d+/read$').hasMatch(path)) {
      final id = int.parse(path.split('/').first);
      final state = _state;
      final notices = MessageSyncService.rows(state['system_messages']);
      notices.singleWhere((n) => n['id'] == id)['is_read'] = true;
      openedNotices.add(id);
      await _save(state);
      return {'success': true};
    }
    return _unexpected(path);
  }
}
