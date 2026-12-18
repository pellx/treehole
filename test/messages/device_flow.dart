// Debug-only AVD entry point. The fixture runs on loopback via adb reverse.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:treehole/services/messages/message_sync.service.dart';
import 'package:treehole/storage/message.storage.dart';
import 'package:uuid/uuid.dart';

typedef Json = Map<String, dynamic>;
final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
Future<Json> request(int actor, String route, {Json? body}) async {
  final req = await client.openUrl(
    body == null ? 'GET' : 'POST',
    Uri.parse('http://127.0.0.1:38174/node/messages/v1/$route'),
  );
  req.headers.set('x-fixture', actor);
  if (body != null) {
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode(body));
  }
  final response = await req.close();
  final result =
      jsonDecode(await response.transform(utf8.decoder).join()) as Json;
  if (response.statusCode >= 400) {
    throw StateError('$route HTTP ${response.statusCode}');
  }
  return result;
}

void check(bool ok, String step) {
  if (!ok) throw StateError(step);
  debugPrint('MESSAGES_STEP $step');
}

Future<void> flow() async {
  await Hive.initFlutter();
  final run = const Uuid().v4();
  var bootstrap = 0;
  final permissionPaths = <String>[];
  Future<MessageSyncService> account(int actor) async => MessageSyncService(
    await MessageStorage.open('$run-$actor'),
    (ns, path, {body}) {
      if (path == 'sync/bootstrap') bootstrap++;
      if (actor == 8) permissionPaths.add(path);
      return request(actor, ns == 'system' ? 'system/$path' : path, body: body);
    },
  );
  final a = await account(6), b = await account(7);
  final first = await a.refresh(), second = await b.refresh();
  check(
    bootstrap == 2 && first['user_id'] != second['user_id'],
    'account-bootstrap',
  );
  Future<Json> send(int actor, int peer, String text) => request(
    actor,
    'send',
    body: {
      'target': {'peer_user_id': peer},
      'client_message_id': const Uuid().v4(),
      'type': 'text',
      'content': {'text': text},
    },
  );
  final sent = await send(6, second['user_id'], 'hello');
  final id = sent['conversation_id'] as int;
  final route = 'conversations/$id/messages';
  Future<List> history(MessageSyncService account) async =>
      (await account.load('dm', route))['items'] as List;
  check(
    (await b.load('dm', route))['is_request'] == true &&
        b.cached('dm', 'unread')!['unread_count'] == 0,
    'request',
  );
  await send(7, first['user_id'], 'reply');
  check((await a.load('dm', route))['status'] == 'active', 'active');
  await a.local(id, 'delete', seq: 1);
  check((await history(a)).length == 1, 'delete');
  await a.local(id, 'clear');
  final reopened = await account(6);
  check(
    (await history(reopened)).isEmpty && (await history(b)).length == 2,
    'clear-reopen-peer',
  );
  await reopened.local(id, 'restore');
  check((await history(reopened)).length == 2, 'restore');
  await reopened.local(id, 'hide');
  check(
    (reopened.cached('dm', 'conversations')!['items'] as List).isEmpty,
    'hide',
  );
  await Future<void>.delayed(const Duration(milliseconds: 1100));
  await send(7, first['user_id'], 'again');
  check(
    ((await reopened.load('dm', 'conversations'))['items'] as List).length ==
            1 &&
        (await history(reopened)).length == 3 &&
        bootstrap == 2,
    'new-message',
  );
  await request(6, 'read-all', body: {});
  check(
    (await reopened.load('dm', 'unread'))['total_unread_count'] == 0,
    'read-all',
  );

  final many = await account(8);
  final restricted = await many.refresh();
  final version = restricted['version'];
  final rows = MessageSyncService.rows(
    many.cached('dm', 'conversations')!['items'],
  );
  final listed = await request(8, 'conversations?type=normal');
  final ids = rows.map((c) => c['id']).toSet();
  final apiIds = MessageSyncService.rows(
    listed['items'],
  ).map((c) => c['id']).toSet();
  check(
    rows.length == 55 &&
        ids.length == 55 &&
        rows.every((c) {
          final items = MessageSyncService.rows(c['items']);
          return items.length == 1 &&
              items.single['seq'] == 1 &&
              items.single['conversation_id'] == c['id'];
        }) &&
        (listed['items'] as List).length == 55 &&
        setEquals(ids, apiIds) &&
        !listed.containsKey('next_before_id') &&
        !listed.containsKey('has_more') &&
        bootstrap == 3 &&
        permissionPaths.length == 1,
    'all-conversations',
  );
  final target = rows.last;
  final targetId = target['id'] as int;
  final until = DateTime.parse(target['banned_until'] as String);
  check(
    rows.every((c) => c['send_disabled'] == true && c['can_send'] == false),
    'temporary-ban',
  );
  await many.local(targetId, 'clear');
  final wait = until.difference(DateTime.now()) + const Duration(seconds: 1);
  if (wait > const Duration(minutes: 2)) throw StateError('device-clock');
  // Even a fast device clock must wait out the fixture's five-second ban.
  const minimum = Duration(seconds: 6);
  await Future<void>.delayed(wait < minimum ? minimum : wait);
  final refreshed = await many.refresh();
  final after = MessageSyncService.rows(refreshed['conversations']);
  final cleared = many.cached('dm', 'conversations/$targetId/messages')!;
  check(
    permissionPaths.length == 2 &&
        permissionPaths.last == 'sync?version=$version&permissions=1' &&
        refreshed['version'] == version &&
        after.length == 55 &&
        after.every(
          (c) => c['send_disabled'] == false && c['can_send'] == true,
        ) &&
        (cleared['items'] as List).isEmpty &&
        cleared['last_message'] == null,
    'permission-refresh',
  );
  final resumed = await send(8, target['peer_user_id'], 'resumed');
  final latest = await many.load('dm', 'conversations/$targetId/messages');
  check(
    resumed['conversation_id'] == targetId &&
        resumed['seq'] == 2 &&
        (latest['items'] as List).single['seq'] == 2 &&
        permissionPaths.last == 'sync?version=$version' &&
        bootstrap == 3,
    'send-after-expiry',
  );

  const reply = '?category=reply';
  final inbox = await account(9);
  final initial = await inbox.load('system', reply);
  final before = initial['next_before_id'] as int;
  // 独立 HTTP 请求模拟另一端从历史列表打开最早的回复。
  final older = await request(9, 'system$reply&before_id=$before');
  final tail = MessageSyncService.rows(older['items']);
  check(
    MessageSyncService.rows(initial['items']).length == 50 &&
        tail.length == 2 &&
        tail.every((m) => m['is_read'] == false),
    'system-bootstrap',
  );
  await request(9, 'system/${tail.last['id']}/read', body: {});
  final changed = await inbox.load('system', reply);
  final partial = MessageSyncService.rows(changed['items']);
  check(
    partial.length == 51 &&
        partial.last['id'] == tail.last['id'] &&
        partial.last['is_read'] == true &&
        changed['next_before_id'] == before,
    'system-read-delta',
  );
  final page = await inbox.load('system', '$reply&before_id=$before');
  final complete = MessageSyncService.rows(page['items']);
  final saved = (await account(9)).cached('system', reply)!;
  check(
    complete.length == 52 &&
        complete.map((m) => m['id']).toSet().length == 52 &&
        complete[50]['id'] == tail.first['id'] &&
        complete[50]['is_read'] == false &&
        complete.last['is_read'] == true &&
        page['next_before_id'] == null &&
        saved['next_before_id'] == null &&
        (saved['items'] as List).length == 52,
    'system-page-complete',
  );
}

Future<void> main() async {
  if (!kDebugMode || !const bool.fromEnvironment('MESSAGES_FIXTURE')) return;
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: Text('消息流程测试中'))),
    ),
  );
  String status;
  try {
    await flow();
    status = 'PASS';
  } catch (e, stack) {
    status =
        'FAIL ${e.runtimeType} ${e is StateError ? e.message : ''} ${stack.toString().split('\n').take(3).join(' ')}';
  }
  debugPrint('MESSAGES_RESULT $status');
  runApp(
    MaterialApp(
      home: Scaffold(body: Center(child: Text(status))),
    ),
  );
}
