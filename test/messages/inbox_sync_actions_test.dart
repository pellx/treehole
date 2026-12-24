import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/api/core/api_client.dart' show Json;
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_inbox.service.dart';
import 'package:treehole/services/messages/message_sync.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/message.storage.dart';

import '../support/api_mock.dart';

Json _sync({
  String version = '1.0',
  Json counts = const {},
  List<Json> notices = const [],
}) => {
  'user_id': 4,
  'version': version,
  'counts': counts,
  'system_messages': notices,
};

Json _notice(int id, [String category = 'reply']) => {
  'id': id,
  'category': category,
  'is_read': false,
  'created_at': DateTime.fromMillisecondsSinceEpoch(
    id,
    isUtc: true,
  ).toIso8601String(),
};

Json _message(int seq, {int sender = 6}) => {
  'conversation_id': 8,
  'seq': seq,
  'sender_id': sender,
  'content': 'message $seq',
};

Json _conversation(int last, int unread) => {
  'id': 8,
  'status': 'active',
  'pinned': true,
  'last_seq': last,
  'last_read_seq': 1,
  'unread_count': unread,
  'last_message': _message(last),
};

List<Json> _items(Json data) => MessageSyncService.rows(data['items']);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late Box<String> box;
  late MessageStorage cache;
  const reply = '?category=reply';
  const announcement = '?category=announcement';
  const history = 'conversations/8/messages';
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('inbox_sync_actions');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('inbox_actions');
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
  });
  setUp(() async {
    await box.clear();
    cache = MessageStorage(box, 'test');
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('首页角标数字排除静音和请求，红点覆盖全部可见未读，隐藏后消失', () async {
    await CredentialStorage.select(Session(4, 7, 'a', 'a', DateTime.utc(2030)));
    addTearDown(() => CredentialStorage.select(null));
    final sync = MessageSyncService(
      cache,
      (ns, path, {body}) async => {
        ..._sync(counts: {'security': 1}, notices: [_notice(1, 'security')]),
        'conversations': [
          {..._conversation(3, 2), 'muted': true},
          {..._conversation(4, 3), 'id': 9, 'is_request': true},
          {..._conversation(5, 4), 'id': 10},
        ],
        if (body != null) 'success': true,
      },
    );
    await sync.refresh();
    Future<void> check(int count, int total) async {
      final result = sync.cached('dm', 'unread')!;
      expect(result, {'unread_count': count, 'total_unread_count': total});
      expect(sync.cached('dm', 'conversations')!['unread_count'], count);
      await DmInboxService.refreshWith((_) async => result);
      expect(DmInboxService.unread.value, count);
      expect(DmInboxService.hasUnread.value, total > 0);
    }

    await check(5, 10);
    await sync.systemAction('1/read', {});
    await sync.local(10, 'hide');
    await check(0, 5);
    final both = cache.read(MessageSyncService.key)!;
    await sync.local(8, 'hide');
    await check(0, 3);
    await cache.write(MessageSyncService.key, both);
    await sync.local(9, 'hide');
    await check(0, 2);
    await sync.local(8, 'hide');
    await check(0, 0);
  });

  test('分类批量已读覆盖未加载的历史，迟到页不会恢复红点，也不影响其他分类或新回复', () async {
    final page = Completer<Json>();
    final loading = Completer<void>();
    var changed = false;
    final sync = MessageSyncService(cache, (ns, path, {body}) async {
      if (path == 'sync/bootstrap') {
        return _sync(
          counts: {'reply': 52, 'security': 1, 'moderation': 1},
          notices: [
            for (var id = 52; id > 2; id--) _notice(id),
            _notice(53, 'security'),
            _notice(54, 'moderation'),
          ],
        );
      }
      if (ns == 'dm') {
        return changed
            ? _sync(
                version: '2.0',
                counts: {'reply': 1, 'security': 1, 'moderation': 1},
                notices: [_notice(55)],
              )
            : {'user_id': 4, 'version': '1.0'};
      }
      if (path == 'read-category') {
        expect(body, {'category': 'reply'});
        return {'success': true};
      }
      expect(path, '$reply&before_id=3');
      loading.complete();
      return page.future;
    });
    final first = await sync.load('system', reply);
    expect(first['unread_count'], 52);
    expect(_items(first), hasLength(50));
    final pending = sync.load('system', '$reply&before_id=3');
    await loading.future;
    await sync.systemAction('read-category', {'category': 'reply'});
    expect(sync.cached('dm', 'unread')!['unread_count'], 2);
    expect(sync.cached('system', '?category=security')!['unread_count'], 1);
    changed = true;
    await sync.refresh();
    page.complete({
      'items': [_notice(2), _notice(1)],
      'unread_count': 52,
    });
    final all = await pending;
    expect(all['unread_count'], 1);
    expect(all['next_before_id'], isNull);
    expect(_items(all), hasLength(53));
    expect(_items(all).where((m) => m['is_read'] != true).single['id'], 55);
    expect(sync.cached('dm', 'unread')!['unread_count'], 3);
  });

  test('未确认操作、单条已读、单删与跨设备删除重放保持分类计数和分页一致', () async {
    var accepted = false;
    var updated = false;
    final late = Completer<Json>();
    final loading = Completer<void>();
    Future<Json> transport(String ns, String path, {Json? body}) async {
      if (ns == 'system') {
        if (body == null) {
          loading.complete();
          return late.future;
        }
        return {'success': accepted};
      }
      if (updated) {
        return {
          ..._sync(
            version: '2.0',
            counts: {'reply': 49},
            notices: [_notice(1), _notice(3), _notice(52)],
          ),
          'deleted_system_ids': [1, 3],
        };
      }
      return _sync(
        counts: {'reply': 52},
        notices: [for (var id = 52; id >= 3; id--) _notice(id)],
      );
    }

    final service = MessageSyncService(cache, transport);
    await service.refresh();
    await service.systemAction('52/delete-reply', {});
    expect(service.cached('system', reply)!['unread_count'], 52);
    final pending = service.load('system', '$reply&before_id=3');
    await loading.future;
    accepted = true;
    await service.systemAction('52/read', {});
    expect(service.cached('system', reply)!['unread_count'], 51);
    await service.systemAction('52/delete-reply', {});
    expect(service.cached('system', reply)!['unread_count'], 51);
    await service.systemAction('3/delete-reply', {});
    expect(service.cached('system', reply)!['unread_count'], 50);
    updated = true;
    await service.refresh();
    late.complete({
      'items': [_notice(2), _notice(1)],
    });
    expect(_items(await pending), hasLength(49));
    final reopened = MessageSyncService(cache, transport);
    final data = reopened.cached('system', reply)!;
    expect(data['next_before_id'], isNull);
    expect(_items(data).map((m) => m['id']), [
      for (var id = 51; id >= 4; id--) id,
      2,
    ]);
    expect(reopened.cached('dm', 'unread')!['unread_count'], 49);
    expect(MessageStorage(box, 'other').read(MessageSyncService.key), isNull);
  });

  test('真实回复按 GET 游标分页，重刷不泄漏隐藏评论及旧署名，磁盘和提醒仅存元数据', () async {
    var visible = true;
    final calls = <String>[];
    final service = MessageSyncService(cache, (ns, path, {body}) async {
      calls.add(path);
      if (ns == 'dm') {
        return _sync(
          counts: {'reply': 2},
          notices: [
            {..._notice(2), 'author_nickname': '旧署名'},
          ],
        );
      }
      if (path == reply) {
        return {
          'items': [
            {
              ..._notice(2),
              'author_nickname': visible ? '署名' : null,
              'content': visible ? '回复' : '',
              'is_anonymous': !visible,
            },
          ],
          'next_before_id': 2,
          'unread_count': 2,
        };
      }
      expect(path, '$reply&before_id=2');
      return {
        'items': [_notice(1)],
        'unread_count': 2,
      };
    });
    final first = await service.verifiedReplies(reply);
    expect(_items(first).single['author_nickname'], '署名');
    expect(
      _items(await service.verifiedReplies('$reply&before_id=2')),
      hasLength(2),
    );
    visible = false;
    final hidden = await service.verifiedReplies(reply);
    expect(_items(hidden).single['author_nickname'], isNull);
    expect(_items(hidden).single['content'], isEmpty);
    expect(
      cache.read(MessageSyncService.key).toString(),
      isNot(contains('author_nickname')),
    );
    final snapshot = await service.load('system', 'notification-snapshot');
    expect(snapshot.keys, unorderedEquals(['counts', 'system_messages']));
    expect(snapshot.toString(), isNot(contains('content')));
    expect(calls.where((p) => p.startsWith('?')), [
      reply,
      '$reply&before_id=2',
      reply,
    ]);
  });

  test('回复重刷使旧分页失效，已读、已删除的回复被旧页重放也不恢复未读', () async {
    final loading = Completer<void>();
    final page = Completer<Json>();
    var refreshed = false;
    final sync = MessageSyncService(cache, (ns, path, {body}) async {
      if (ns == 'dm') {
        return _sync(counts: {'reply': 2}, notices: [_notice(2), _notice(1)]);
      }
      if (body != null) return {'success': true};
      if (path == reply) {
        return {
          'items': [if (!refreshed) _notice(2)],
          'next_before_id': 2,
          'unread_count': refreshed ? 1 : 2,
        };
      }
      if (refreshed) {
        return {
          'items': [_notice(1)],
          'unread_count': 1,
        };
      }
      loading.complete();
      return page.future;
    });
    await sync.verifiedReplies(reply);
    final pending = sync.verifiedReplies('$reply&before_id=2');
    await loading.future;
    await sync.systemAction('2/delete-reply', {});
    refreshed = true;
    expect(_items(await sync.verifiedReplies(reply)), isEmpty);
    final rejected = expectLater(pending, throwsStateError);
    page.complete({
      'items': [_notice(1)],
      'unread_count': 2,
    });
    await rejected;
    await sync.systemAction('1/read', {});
    final replay = await sync.verifiedReplies('$reply&before_id=2');
    expect(_items(replay).single['is_read'], true);
    expect(replay['unread_count'], 0);
    refreshed = false;
    final deleted = await sync.verifiedReplies(reply);
    expect(_items(deleted), isEmpty);
    expect(deleted['unread_count'], 0);
  });

  test('旧会话缺少登录时间时历史公告全部静默，重登后按有效边界恢复未读', () async {
    MessageSyncService open(int sid) =>
        MessageSyncService(cache, (ns, path, {body}) async {
          if (body != null) return {'success': true};
          return {
            ..._sync(
              counts: {'announcement': 1, 'security': 1},
              notices: [if (sid == 1) _notice(10, 'announcement')],
            ),
            'announcement_cutoff_ms': sid == 1 ? null : 9,
          };
        }, sessionId: sid);
    final legacy = open(1);
    final silent = await legacy.load('system', announcement);
    expect(silent['unread_count'], 0);
    expect(_items(silent).single['is_silent'], true);
    expect(_items(silent).single['real_read'], false);
    expect(legacy.cached('dm', 'unread')!['unread_count'], 1);
    await legacy.systemAction('read-category', {'category': 'announcement'});
    final latest = await open(2).load('system', announcement);
    expect(latest['unread_count'], 1);
    expect(_items(latest).single['is_read'], false);
    expect(_items(latest).single['is_silent'], false);
  });

  test('同版本重登重算公告：早于及等于登录时间静默，真实已读不回退，私信清空及其他分类不变', () async {
    var cutoff = 10;
    final paths = <String>[];
    MessageSyncService open(int sid) =>
        MessageSyncService(cache, (ns, path, {body}) async {
          paths.add(path);
          if (ns == 'system') return {'success': true};
          final first = path == 'sync/bootstrap';
          return {
            ..._sync(
              counts: {
                'announcement': cutoff == 10
                    ? 1
                    : cutoff == 11
                    ? 0
                    : 2,
                'security': 1,
              },
              notices: [
                if (first) ...[
                  _notice(9, 'announcement'),
                  _notice(10, 'announcement'),
                  _notice(6, 'security'),
                ],
                _notice(11, 'announcement'),
              ],
            ),
            'announcement_cutoff_ms': cutoff,
            'conversations': [_conversation(3, 2)],
            if (first) 'messages': [_message(3), _message(2)],
          };
        }, sessionId: sid);
    final a = open(1);
    final before = await a.load('system', announcement);
    expect(_items(before).map((m) => m['is_silent']), [false, true, true]);
    expect(before['unread_count'], 1);
    await a.local(8, 'clear');
    await a.systemAction('read-category', {'category': 'announcement'});
    expect(a.cached('dm', 'unread')!['unread_count'], 1);
    final b = open(2);
    expect(b.cached('system', announcement)!['unread_count'], 0);
    cutoff = 11;
    final recent = await b.load('system', announcement);
    expect(_items(recent).every((m) => m['is_silent'] == true), isTrue);
    expect(_items(recent).map((m) => m['real_read']), [true, false, false]);
    cutoff = 8;
    final old = await open(3).load('system', announcement);
    expect(old['unread_count'], 2);
    expect(_items(old).map((m) => m['is_read']), [true, false, false]);
    expect(paths, [
      'sync/bootstrap',
      'read-category',
      'sync?version=1.0&permissions=1',
      'sync?version=1.0&permissions=1',
    ]);
    final kept = open(3).cached('dm', history)!;
    expect(kept['last_seq'], 3);
    expect(kept['last_message'], isNull);
    expect(kept['items'], isEmpty);
    expect(kept['unread_count'], 0);
    expect(kept['pinned'], isTrue);
    expect(kept['last_read_seq'], 1);
  });

  test('同一会话轻量包边界变化会补拉 counts，不会重复初始化', () async {
    final calls = <String>[];
    final sync = MessageSyncService(cache, (ns, path, {body}) async {
      calls.add(path);
      if (path == 'sync/bootstrap') {
        return {
          ..._sync(
            counts: {'announcement': 1},
            notices: [_notice(11, 'announcement')],
          ),
          'announcement_cutoff_ms': 10,
        };
      }
      return {
        'version': '1.0',
        'user_id': 4,
        'announcement_cutoff_ms': 11,
        if (path.endsWith('permissions=1')) 'counts': {'announcement': 0},
      };
    }, sessionId: 7);
    await sync.refresh();
    final result = await sync.load('system', announcement);
    expect(result['unread_count'], 0);
    expect(_items(result).single['is_silent'], isTrue);
    expect(calls, [
      'sync/bootstrap',
      'sync?version=1.0',
      'sync?version=1.0&permissions=1',
    ]);
  });

  test('清空不吞排队期间的新私信，不把本人消息、撤回或旧历史计入恢复后未读', () async {
    final started = Completer<void>();
    final resume = Completer<void>();
    final paths = <String>[];
    final messages = [
      _message(2),
      _message(3),
      _message(4),
      _message(5, sender: 4),
      {..._message(6), 'recalled_at': '2026-01-01T00:00:00Z'},
      _message(7),
    ];
    final service = MessageSyncService(cache, (ns, path, {body}) async {
      paths.add(path);
      expect(body, isNull);
      if (path == history) return {'items': messages.reversed.toList()};
      if (path.contains('/unread')) {
        return {'unread_count': 2, 'muted': false, 'is_request': false};
      }
      final first = path == 'sync/bootstrap';
      if (!first) {
        started.complete();
        await resume.future;
      }
      return {
        ..._sync(version: first ? '1.0' : '2.0'),
        'conversations': [first ? _conversation(3, 2) : _conversation(7, 4)],
        'messages': first
            ? messages.take(2).toList()
            : messages.skip(2).toList(),
      };
    });
    await service.refresh();
    final pending = service.refresh();
    await started.future;
    final clearing = service.local(8, 'clear');
    resume.complete();
    await pending;
    await clearing;
    final remaining = service.cached('dm', history)!;
    expect(_items(remaining).map((row) => row['seq']), [7, 6, 5, 4]);
    expect(remaining['last_message']['seq'], 7);
    expect(remaining['unread_count'], 2);
    expect(service.cached('dm', 'unread')!['unread_count'], 2);
    await service.load('dm', 'conversations/8/unread');
    expect(paths.last, 'conversations/8/unread?after_seq=3');
    await service.local(8, 'restore');
    final restored = service.cached('dm', history)!;
    expect(_items(restored).map((row) => row['seq']), [7, 6, 5, 4, 3, 2]);
    expect(restored['unread_count'], 2);
    expect(restored['last_read_seq'], 1);
    await service.local(8, 'restore');
    expect(service.cached('dm', history), restored);
    await service.load('dm', 'conversations/8/unread');
    expect(paths.last, 'conversations/8/unread?after_seq=3');
  });

  test('清空边界以发送回执为准，迟到增量不能补回已清空的发送内容', () async {
    var latest = 2;
    MessageSyncService open(int sid) => MessageSyncService(
      cache,
      (ns, path, {body}) async => {
        ..._sync(version: '$latest.0'),
        'conversations': [_conversation(latest, 2)],
        'messages': [_message(latest, sender: latest == 3 ? 4 : 6)],
      },
      sessionId: sid,
    );
    final first = open(1);
    await first.refresh();
    await first.local(8, 'clear', seq: 3);
    await first.local(8, 'hide');
    final sync = open(2);
    final lagging = await sync.load('dm', history);
    expect(lagging['last_seq'], 3);
    expect(lagging['hidden'], true);
    expect(lagging['last_message'], isNull);
    latest = 3;
    final kept = await sync.load('dm', history);
    expect(_items(kept), isEmpty);
    expect(kept['last_message'], isNull);
    expect(kept['unread_count'], 0);
    expect(kept['hidden'], true);
    latest = 4;
    final fresh = await sync.load('dm', history);
    expect(fresh['hidden'], isNot(true));
    expect(_items(fresh).single['seq'], 4);
    expect(fresh['unread_count'], 1);
  });

  test('分段恢复先于版本后断网，增量仍补齐新消息中间缺口，不回填手动删除', () async {
    final service = MessageSyncService(cache, (ns, path, {body}) async {
      if (path == history) {
        return {
          'items': [_message(7), _message(6)],
          'next_before_seq': 6,
        };
      }
      if (path.contains('before_seq=')) throw const SocketException('offline');
      final (version, start, end) = switch (path) {
        'sync/bootstrap' => ('1.0', 2, 2),
        'sync?version=1.0' => ('2.0', 3, 4),
        _ => ('3.0', 5, 7),
      };
      return {
        ..._sync(version: version),
        'conversations': [_conversation(end, end - 1)],
        'messages': [for (var seq = start; seq <= end; seq++) _message(seq)],
      };
    });
    await service.refresh();
    await service.local(8, 'clear');
    await expectLater(
      service.local(8, 'restore'),
      throwsA(isA<SocketException>()),
    );
    await service.local(8, 'delete', seq: 6);
    final partial = await service.load('dm', history);
    expect(partial['last_seq'], 7);
    expect(_items(partial).map((m) => m['seq']), [7, 4, 3]);
    final result = await service.load('dm', history);
    expect(_items(result).map((m) => m['seq']), [7, 5, 4, 3]);
  });

  group('正式 DmService 路由（内存 HTTP）', () {
    late DmService api;
    setUp(() async {
      await CredentialStorage.select(
        Session(4, 7, 'a', 'a', DateTime.utc(2030)),
      );
      api = (await DmService.openLocal())!;
      await (await MessageStorage.open(api.accountKey)).clear();
    });
    tearDown(() async {
      api.close();
      await CredentialStorage.select(null);
    });
    http.Response response(Json data) => http.Response(jsonEncode(data), 200);

    test('查 A 迟到不覆盖已确认的 B，显式首发、普通会话和原帖目标相互隔离', () async {
      final started = Completer<void>();
      final resume = Completer<void>();
      final targets = <dynamic>[];
      ApiMock.install(
        MockClient((request) async {
          final body = jsonDecode(request.body) as Json;
          expect(request.method, 'POST');
          if (request.url.path.endsWith('/send')) {
            targets.add(body['target']);
            return response({'conversation_id': 8});
          }
          final peer = body['peer_user_id'] ?? 20;
          if (peer == 10) {
            expect(request.url.path, endsWith('/messages/v1/conversations'));
            started.complete();
            await resume.future;
          }
          return response({
            'user_id': 4,
            'conversation': {'id': 0, 'peer_user_id': peer},
          });
        }),
      );
      final lookup = api.lookupPeer(10);
      await started.future;
      await api.startChat(11);
      resume.complete();
      await lookup;
      await api.sendText(0, 'B', 'b');
      await api.fromPost(99);
      await api.sendText(0, 'C', 'c', draftPeerId: 12);
      await api.sendText(8, 'D', 'd', draftPeerId: 12);
      await api.sendText(0, 'E', 'e');
      expect(targets, [
        {'peer_user_id': 11},
        {'peer_user_id': 12},
        {'conversation_id': 8},
        {'source_post_id': 99},
      ]);
    });

    test('分类、删除仅确认后入缓存，重登拦截旧会话的迟到成功和后续操作', () async {
      final started = Completer<void>();
      final resume = Completer<void>();
      final calls = <String>[];
      ApiMock.install(
        MockClient((request) async {
          final path = request.url.path;
          calls.add(path);
          if (request.method == 'GET') {
            return response(
              _sync(
                counts: {'reply': 1, 'moderation': 1},
                notices: [_notice(1), _notice(2, 'moderation')],
              ),
            );
          }
          if (path.endsWith('/read-category')) {
            expect(jsonDecode(request.body), {'category': 'moderation'});
            return response({'success': true});
          }
          expect(jsonDecode(request.body), isEmpty);
          if (path.endsWith('/2/delete-reply')) {
            return response({'success': false});
          }
          started.complete();
          await resume.future;
          return response({'success': true});
        }),
      );
      expect(
        (await api.notificationSnapshot())['system_messages'],
        hasLength(2),
      );
      await api.readCategory('moderation');
      expect((await api.cachedSummary())!['counts'], {
        'reply': 1,
        'moderation': 0,
      });
      await expectLater(
        api.deleteReplyNotification(2),
        throwsA(isA<DmException>()),
      );
      final pending = api.deleteReplyNotification(1);
      await started.future;
      await CredentialStorage.select(
        Session(4, 8, 'b', 'b', DateTime.utc(2030)),
      );
      resume.complete();
      await expectLater(pending, throwsA(isA<DmException>()));
      await expectLater(api.readCategory('reply'), throwsA(isA<DmException>()));
      final state = (await MessageStorage.open(
        api.accountKey,
      )).read(MessageSyncService.key)!;
      expect(state['counts']['reply'], 1);
      expect(state['system_messages'], hasLength(2));
      expect(calls.map((path) => path.split('/messages/v1/').last), [
        'sync/bootstrap',
        'system/read-category',
        'system/2/delete-reply',
        'system/1/delete-reply',
      ]);
    });
  });
}
