import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/services/messages/message_sync.service.dart';
import 'package:treehole/storage/message.storage.dart';

void main() {
  late Directory dir;
  late Box<String> box;
  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('message_sync_test');
    Hive.init(dir.path);
    box = await Hive.openBox<String>('messages');
  });
  tearDownAll(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });
  setUp(() async {
    await box.clear();
  });
  Map<String, dynamic> row(int seq) => {
    'id': seq,
    'seq': seq,
    'created_at': '2026-09-28T00:00:00.000Z',
    'content': 'message $seq',
  };

  late MessageSyncService sync;
  final calls = <String>[];
  setUp(() {
    calls.clear();
    sync = MessageSyncService(MessageStorage(box, 'a'), (
      ns,
      path, {
      body,
    }) async {
      calls.add(path);
      if (path == 'conversations/8/messages') {
        return {
          'items': [row(2)],
          'next_before_seq': 2,
        };
      }
      if (path.endsWith('before_seq=2')) {
        return {
          'items': [row(1)],
        };
      }
      final first = path == 'sync/bootstrap';
      return {
        'version': first ? '1.0' : '2.0',
        'user_id': 4,
        'counts': {'reply': 1},
        'system_messages': [],
        'conversations': [
          {
            'id': 8,
            'last_seq': first ? 2 : 3,
            'unread_count': 2,
            'is_request': true,
          },
          {'id': 9, 'muted': true, 'unread_count': 5},
          {'id': 10, 'unread_count': 2},
        ],
        'messages': [
          if (first) ...[
            {...row(1), 'conversation_id': 8},
            {...row(2), 'conversation_id': 8},
          ] else ...[
            {
              ...row(1),
              'conversation_id': 8,
              'update_only': true,
              'content': '消息已撤回',
            },
            {...row(3), 'conversation_id': 8},
          ],
        ],
      };
    });
  });
  test(
    'bootstrap coalesces callers and excludes requests and muted rows',
    () async {
      final results = await Future.wait([
        sync.load('dm', 'unread'),
        sync.load('dm', 'conversations'),
      ]);
      expect(calls, ['sync/bootstrap']);
      expect(results.first['unread_count'], 3);
      expect(results.last['items'], hasLength(3));
    },
  );
  test('incremental recall replaces only a cached row', () async {
    await sync.refresh();
    await sync.refresh();
    final rows =
        sync.cached('dm', 'conversations/8/messages')!['items'] as List;
    expect(rows, hasLength(3));
    expect(rows.last['content'], '消息已撤回');
    expect(calls.last, 'sync?version=1.0');
  });
  test(
    'clearing preserves cursor, old edits do not recover messages',
    () async {
      await sync.refresh();
      await sync.local(8, 'clear');
      await sync.refresh();
      expect(calls.last, 'sync?version=1.0');
      final items =
          sync.cached('dm', 'conversations/8/messages')!['items'] as List;
      expect(items.single['seq'], 3);
    },
  );
  test('restore pages only on demand', () async {
    await sync.refresh();
    await sync.local(8, 'clear');
    await sync.local(8, 'restore');
    expect(
      sync.cached('dm', 'conversations/8/messages')!['items'],
      hasLength(2),
    );
    expect(calls.last, 'conversations/8/messages?before_seq=2');
  });
  for (final action in ['clear', 'delete']) {
    test('恢复历史领先同步版本时，$action 后旧增量不会回填', () async {
      var seq = 2;
      final service = MessageSyncService(MessageStorage(box, action), (
        ns,
        path, {
        body,
      }) async {
        final item = {...row(seq), 'conversation_id': 8};
        if (path.endsWith('/messages')) {
          return {
            'items': [item],
          };
        }
        return {
          'user_id': 4,
          'version': '$seq.0',
          'counts': <String, dynamic>{},
          'conversations': [
            {'id': 8, 'last_seq': seq, 'last_message': item},
          ],
          'messages': [item],
        };
      });
      await service.refresh();
      seq = 3;
      await service.local(8, 'restore');
      await service.local(8, action, seq: 3);
      const path = 'conversations/8/messages';
      expect(service.cached('dm', path)!['last_message'], isNull);
      final data = await service.load('dm', path);
      expect(data['last_message'], isNull);
      final kept = action == 'clear' ? <int>[] : [2];
      expect(MessageSyncService.rows(data['items']).map((m) => m['seq']), kept);
      seq = 4;
      final latest = await service.load('dm', path);
      expect(latest['last_message']['seq'], 4);
      expect(MessageSyncService.rows(latest['items']).map((m) => m['seq']), [
        4,
        ...kept,
      ]);
    });
  }
  group('恢复历史时第二页断网', () {
    const path = 'conversations/8/messages';
    const older = '$path?before_seq=3';
    late MessageStorage cache;
    late MessageTransport transport;
    setUp(() async {
      cache = MessageStorage(box, 'interrupted');
      var offline = true;
      transport = (ns, route, {body}) async {
        calls.add(route);
        if (route == path) {
          return {
            'items': [row(4), row(3)],
            'next_before_seq': 3,
          };
        }
        if (route == older) {
          if (offline) {
            offline = false;
            throw const SocketException('offline');
          }
          return {
            'items': [row(2), row(1)],
          };
        }
        final first = route == 'sync/bootstrap';
        return {
          'user_id': 4,
          'version': first ? '2.0' : '5.0',
          'counts': <String, dynamic>{},
          'conversations': [
            {
              'id': 8,
              'last_seq': first ? 2 : 5,
              'last_message': row(first ? 2 : 5),
            },
          ],
          'messages': [
            for (final seq in first ? [2, 1] : [5, 4, 3])
              {...row(seq), 'conversation_id': 8},
          ],
        };
      };
      final service = MessageSyncService(cache, transport);
      await service.refresh();
      await service.local(8, 'clear');
      await expectLater(
        service.local(8, 'restore'),
        throwsA(isA<SocketException>()),
      );
      sync = MessageSyncService(MessageStorage(box, cache.scope), transport);
    });

    test('重开后可见已落盘页，续传只重试失败页并保留新消息', () async {
      final saved = sync.cached('dm', path)!;
      expect(saved['last_seq'], 4);
      expect(saved['last_message']['seq'], 4);
      expect(saved['restore_before'], 3);
      await sync.refresh();
      await sync.local(8, 'restore');
      expect(calls, ['sync/bootstrap', path, older, 'sync?version=2.0', older]);
      final restored = sync.cached('dm', path)!;
      expect(restored['restore_before'], isNull);
      expect(restored['last_message']['seq'], 5);
      expect(MessageSyncService.rows(restored['items']).map((m) => m['seq']), [
        5,
        4,
        3,
        2,
        1,
      ]);
    });

    for (final action in ['clear', 'delete']) {
      test('中断后 $action 再重连，旧增量不回填已移除记录', () async {
        await sync.local(8, action, seq: 4);
        final data = await sync.load('dm', path);
        expect(data['restore_before'], isNull);
        expect(
          MessageSyncService.rows(data['items']).map((m) => m['seq']),
          action == 'clear' ? [5] : [5, 3],
        );
        expect(data['last_message']['seq'], 5);
      });
    }
  });
  test('hidden row returns on new activity', () async {
    await sync.refresh();
    await sync.local(8, 'hide');
    expect(sync.cached('dm', 'conversations')!['items'], hasLength(2));
    await sync.refresh();
    expect(sync.cached('dm', 'conversations')!['items'], hasLength(3));
  });
  for (final legacy in [false, true]) {
    test('跨设备已读增量不跳过系统通知分页，旧缓存=$legacy', () async {
      Map<String, dynamic> notice(int id, {bool read = false}) => {
        'id': id,
        'category': 'reply',
        'is_read': read,
      };
      const route = '?category=reply';
      final initial = {
        'user_id': 4,
        'version': '1.0',
        'counts': {'reply': 52},
        'system_messages': [for (var id = 52; id >= 3; id--) notice(id)],
      };
      final cache = MessageStorage(box, 'system');
      if (legacy) {
        // 旧版会把落单的第 1 条当成翻页边界，错误地记录为已经到底。
        await cache.write(MessageSyncService.key, {
          ...initial,
          'done_reply': true,
          'system_messages': [
            ...initial['system_messages'] as List,
            notice(1, read: true),
          ],
        });
      }
      final service = MessageSyncService(cache, (ns, path, {body}) async {
        calls.add(path);
        if (path == 'sync/bootstrap') return initial;
        if (path == 'sync?version=1.0') {
          return {
            'user_id': 4,
            'version': '2.0',
            'counts': {'reply': 51},
            'system_messages': [notice(1, read: true)],
          };
        }
        if (path == 'sync?version=2.0') return {'user_id': 4, 'version': '2.0'};
        expect(ns, 'system');
        expect(path, '$route&before_id=3');
        return {
          'items': [notice(2), notice(1)],
          'next_before_id': null,
        };
      });
      if (!legacy) await service.refresh();
      final first = await service.load('system', route);
      expect(first['next_before_id'], 3);
      final all = await service.load('system', '$route&before_id=3');
      final items = MessageSyncService.rows(all['items']);
      expect(items.map((m) => m['id']), List.generate(52, (i) => 52 - i));
      expect(items.last['is_read'], isTrue);
      expect(all['next_before_id'], isNull);
      expect(service.cached('system', route)!['next_before_id'], isNull);
    });
  }
  test('各类独立保存翻页进度，到底后迟到响应和新通知不会重启翻页', () async {
    const reply = '?category=reply';
    const older = '$reply&before_id=32';
    const security = '?category=security';
    final started = Completer<void>();
    final resume = Completer<void>();
    var updated = false;
    Map<String, dynamic> item(int id, [String category = 'reply']) => {
      'id': id,
      'category': category,
      'is_read': false,
    };
    Future<Map<String, dynamic>> transport(
      String ns,
      String path, {
      Map<String, dynamic>? body,
    }) async {
      if (path == 'sync/bootstrap') {
        return {
          'user_id': 4,
          'version': '1.0',
          'counts': <String, dynamic>{},
          'system_messages': [
            for (var id = 32; id <= 81; id++) item(id),
            for (var id = 132; id <= 181; id++) item(id, 'security'),
          ],
        };
      }
      if (ns == 'dm') {
        return {
          'user_id': 4,
          'version': updated ? '2.0' : '1.0',
          'counts': <String, dynamic>{},
          if (updated) 'system_messages': [item(182)],
        };
      }
      if (path == older) {
        if (!started.isCompleted) {
          started.complete();
          await resume.future;
        }
        return {
          'items': [for (var id = 31; id >= 2; id--) item(id)],
          'next_before_id': 2,
        };
      }
      expect(path, '$reply&before_id=2');
      return {
        'items': [item(1)],
        'next_before_id': null,
      };
    }

    MessageSyncService reopen() =>
        MessageSyncService(MessageStorage(box, 'pages'), transport);
    final service = reopen();
    expect((await service.load('system', reply))['next_before_id'], 32);
    final latePage = service.load('system', older);
    await started.future;
    await service.load('system', older);
    expect(reopen().cached('system', reply)!['next_before_id'], 2);
    await reopen().load('system', '$reply&before_id=2');
    resume.complete();
    expect((await latePage)['next_before_id'], isNull);
    updated = true;
    final all = await reopen().load('system', reply);
    expect(all['items'], hasLength(82));
    expect(all['next_before_id'], isNull);
    expect(reopen().cached('system', security)!['next_before_id'], 132);
  });
  test('cache remains account scoped', () async {
    await sync.refresh();
    expect(MessageStorage(box, 'b').read(MessageSyncService.key), isNull);
  });
  test('同步中到达的新事件会在返回前补拉', () async {
    final first = sync.refresh();
    MessageSyncService.invalidate();
    expect((await first)['version'], '2.0');
    expect(calls, ['sync/bootstrap', 'sync?version=1.0']);
  });
  test('禁言到期后复核权限，不回填已清空消息', () async {
    final cache = MessageStorage(box, 'expiry');
    final service = MessageSyncService(cache, (ns, path, {body}) async {
      final first = path == 'sync/bootstrap';
      if (!first) expect(path, 'sync?version=1.0&permissions=1');
      return {
        'user_id': 4,
        'version': '1.0',
        'counts': <String, dynamic>{},
        'conversations': [
          {
            'id': 8,
            'last_seq': 2,
            'send_disabled': first,
            'can_send': !first,
            'banned_until': '2020-01-01T00:00:00Z',
            'last_message': row(2),
          },
        ],
      };
    });
    await service.refresh();
    await service.local(8, 'clear');
    final result = await service.load('dm', 'conversations/8/messages');
    expect(result['can_send'], true);
    expect(result['last_message'], isNull);
    expect(result['items'], isEmpty);
  });
}
