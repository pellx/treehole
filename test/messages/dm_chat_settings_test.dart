import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/dm_chat_page.dart';
import 'package:treehole/services/account/account_display.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_inbox.service.dart';
import 'package:treehole/services/messages/message_sync.service.dart';
import 'package:treehole/services/realtime.service.dart';
import 'package:treehole/storage/message.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/account/user_avatar.dart';

typedef _Json = Map<String, dynamic>;
const _history = 'conversations/8/messages';

// 仅替换持久化和传输。清空、增量、恢复分页和按 seq 合并均走正式同步服务。
class _Memory implements MessageStorage {
  String? value;
  @override
  String get scope => 'chat-settings';
  @override
  _Json? read(String key) => value == null ? null : jsonDecode(value!) as _Json;
  @override
  Future<void> write(String key, _Json data) async {
    value = jsonEncode(data);
  }

  @override
  Future<T> serial<T>(String key, Future<T> Function() work) => work();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Api implements DmService {
  _Api({this.pending = false, this.incoming = false, this.recent = 50});
  final int recent;
  bool pending;
  bool incoming;
  final cloud = <_Json>[];
  final preferences = {'muted': false, 'pinned': false, 'blocked': false};
  final sent = <_Json>[];
  final paths = <String>[];
  final pages = <String>[];
  int read = 0;
  int? cutoff;
  int revision = 0;
  bool rejectNext = false;
  Completer<void>? restoreGate;
  late final sync = MessageSyncService(_Memory(), _transport);
  @override
  int get sessionId => 123;

  _Json get details => {
    'id': cloud.isEmpty ? 0 : 8,
    'peer_user_id': 2,
    'peer': {'user_id': 2, 'user_display_id': '对话对象'},
    'self': {'user_id': 1},
    'last_seq': cloud.length,
    'last_read_seq': read,
    'last_message': cloud.lastOrNull,
    'unread_count': cloud
        .where((m) => m['sender_id'] == 2 && m['seq'] > read)
        .length,
    'status': pending ? 'pending' : 'active',
    'is_request': pending && incoming,
    'remaining': pending && !incoming ? 3 - cloud.length : null,
    'can_send': preferences['blocked'] != true,
    ...preferences,
  };
  _Json get cachedChat => sync.cached('dm', _history)!;

  _Json add(String text, {_Json? request}) {
    final seq = cloud.length + 1;
    final message = <String, dynamic>{
      'id': seq,
      'conversation_id': 8,
      'seq': seq,
      'sender_id': request == null ? 2 : 1,
      'client_message_id': request?['client_message_id'] ?? 'other-$seq',
      'content': text,
      'created_at': DateTime.utc(2026, 1, 1, 12, seq).toIso8601String(),
    };
    cloud.add(message);
    return message;
  }

  void push() => RealtimeService.instance.debugDmEvent(
    sessionId: sessionId,
    conversationId: 8,
  );

  Future<_Json> _transport(String ns, String path, {_Json? body}) async {
    if (path.startsWith(_history)) {
      pages.add(path);
      if (restoreGate != null) await restoreGate!.future;
      final before =
          int.tryParse(Uri.parse(path).queryParameters['before_seq'] ?? '') ??
          cloud.length + 1;
      final rows = cloud.reversed
          .where((m) => m['seq'] < before)
          .take(3)
          .toList();
      return {
        'user_id': 1,
        'id': 8,
        'items': rows,
        if (rows.isNotEmpty && rows.last['seq'] > 1)
          'next_before_seq': rows.last['seq'],
      };
    }
    if (!path.startsWith('sync')) throw StateError(path);
    // 刻意重放已经见过的近期消息，检查增量不会带回被清空的记录。
    return {
      'user_id': 1,
      'version': '${++revision}.0',
      'counts': <String, dynamic>{},
      'system_messages': <_Json>[],
      'conversations': [details],
      'messages': cloud.reversed.take(recent).toList(),
    };
  }

  @override
  Future<_Json?> cached(String namespace, String path) async {
    paths.add('cached:$path');
    return sync.cached(namespace, path);
  }

  @override
  Future<_Json> request(String path, {_Json? body}) async {
    paths.add(path);
    switch (path) {
      case _history:
        return sync.load('dm', path);
      case 'conversations/8/read':
        read = body!['last_read_seq'] as int;
        return {};
      case 'conversations/8/preferences':
        preferences.addAll(body!.cast<String, bool>());
        return details;
      case 'local/8/clear':
      case 'local/8/restore':
        final seq = body?['seq'] as int?;
        if (path.endsWith('clear')) cutoff = seq;
        await sync.local(8, path.split('/').last, seq: seq);
        return {};
      case 'send':
        sent.add(body!);
        if (rejectNext) {
          rejectNext = false;
          throw const DmException('稍后重试');
        }
        if (incoming) pending = incoming = false;
        return add(body['content']['text'] as String, request: body);
      default:
        throw StateError(path);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _key(String label) => find.byKey(Key(label));
Finder get _stickers =>
    find.byWidgetPredicate((w) => w is Image && w.semanticLabel == '[表情]');
Future<void> _tap(WidgetTester tester, String key) async {
  await tester.tap(_key(key));
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(_key('chat-input'), text);
  await tester.pump();
  await _tap(tester, 'chat-send');
}

Future<void> _clear(WidgetTester tester) async {
  await _tap(tester, 'chat-clear');
  expect(find.text('清空聊天？'), findsOneWidget);
  await tester.tap(find.text('清空'));
  await tester.pumpAndSettle();
  expect(find.text('暂无聊天记录'), findsOneWidget);
  expect(find.text('没有更多历史对话'), findsNothing);
}

Future<void> _open(
  WidgetTester tester,
  _Api api, {
  bool dark = false,
  bool fromPost = false,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 700);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      home: DmChatPage(
        api: api,
        conversationId: api.cloud.isEmpty ? 0 : 8,
        userId: 1,
        peerId: 2,
        initialConversation: fromPost ? null : api.details,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  for (final fromPost in [false, true]) {
    testWidgets('草稿打开零请求，首发正确绑定，后续使用真实会话，来自帖子=$fromPost', (tester) async {
      final api = _Api(pending: true);
      await _open(tester, api, dark: fromPost, fromPost: fromPost);
      if (!fromPost) expect(find.text('对话对象'), findsOneWidget);
      expect(find.text('发条消息，打个招呼吧'), findsOneWidget);
      expect(find.byType(UserAvatar), findsOneWidget);
      expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
      expect(tester.widget<FilledButton>(_key('chat-send')).onPressed, isNull);
      await _tap(tester, 'chat-settings');
      expect(find.text('会话设置'), findsOneWidget);
      expect(find.text('暂无聊天记录'), findsOneWidget);
      expect(find.text('没有更多历史对话'), findsOneWidget);
      expect(tester.widget<Switch>(_key('chat-pin')).onChanged, isNull);
      await _tap(tester, 'chat-history');
      await _tap(tester, 'chat-clear');
      await _back(tester);
      expect(api.paths, isEmpty);
      expect(DmInboxService.visibleConversationId, isNull);
      await _send(tester, '第一次');
      // 旧帖子入口保留 conversation_id:0，让 DmService 替换为解析时保存的 source_post_id。
      expect(
        api.sent.single['target'],
        fromPost ? {'conversation_id': 0} : {'peer_user_id': 2},
      );
      expect(DmInboxService.visibleConversationId, 8);
      expect(find.text('对方回复前还可发送 2 条消息'), findsOneWidget);
      await _send(tester, '第二次');
      expect(api.sent.last['target'], {'conversation_id': 8});
      expect(find.text('第一次'), findsOneWidget);
      expect(find.text('第二次'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('清空只清本机，保留草稿和设置；重进不恢复，主动翻页合并同文及表情', (tester) async {
    final api = _Api(recent: 3)
      ..add('最早一条')
      ..add('此前记录')
      ..add('同一句')
      ..add('[表情:送花]');
    await _open(tester, api, dark: true);
    expect(find.text('最早一条'), findsNothing);
    expect(_stickers, findsOneWidget);
    await tester.enterText(_key('chat-input'), '仍在输入');
    await _tap(tester, 'chat-settings');
    await _tap(tester, 'chat-pin');
    await _tap(tester, 'chat-mute');
    await _tap(tester, 'chat-clear');
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(api.cutoff, isNull);
    await _clear(tester);
    expect(api.cutoff, 4);
    expect(tester.widget<Switch>(_key('chat-pin')).value, isTrue);
    expect(tester.widget<Switch>(_key('chat-mute')).value, isTrue);
    expect(api.cachedChat['items'], isEmpty);
    expect(api.cachedChat['last_message'], isNull);
    expect(api.cachedChat['unread_count'], 0);
    expect(api.cloud, hasLength(4));
    await _back(tester);
    expect(find.text('暂无聊天记录'), findsOneWidget);
    expect(
      tester.widget<TextField>(_key('chat-input')).controller!.text,
      '仍在输入',
    );
    await tester.pumpWidget(const SizedBox());
    await _open(tester, api, dark: true);
    expect(find.text('暂无聊天记录'), findsOneWidget);
    expect(api.pages, isEmpty);
    await _send(tester, '同一句');
    await _tap(tester, 'chat-stickers');
    expect(find.text('表情'), findsOneWidget);
    await _tap(tester, 'sticker-flower');
    expect(api.sent.last['content'], {'text': '[表情:送花]'});
    expect(api.sent.last['type'], 'text');
    expect(_stickers, findsOneWidget);
    expect(find.text('同一句'), findsOneWidget);
    await _tap(tester, 'chat-settings');
    await _tap(tester, 'chat-history');
    expect(api.pages, [_history, '$_history?before_seq=4']);
    expect(find.text('最早一条').hitTestable(), findsOneWidget);
    expect(find.text('同一句'), findsNWidgets(2));
    expect(_stickers, findsNWidgets(2));
    expect((api.cachedChat['items'] as List).map((m) => m['seq']), [
      6,
      5,
      4,
      3,
      2,
      1,
    ]);
    await _tap(tester, 'chat-settings');
    expect(find.text('没有更多历史对话'), findsOneWidget);
    await _tap(tester, 'chat-history');
    expect(api.pages, hasLength(2));
    await _back(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('同一设置页清空再恢复相同条数定位首条；滑到底可见末条，查看历史不误读新消息', (tester) async {
    final api = _Api(recent: 4);
    for (var i = 1; i <= 36; i++) {
      api.add(i % 3 == 0 ? '消息$i\n较高的气泡\n末行' : '消息$i');
    }
    await _open(tester, api);
    final first = find.text('消息1');
    final last = find.text('消息36\n较高的气泡\n末行');
    expect(last.hitTestable(), findsOneWidget);
    await _tap(tester, 'chat-settings');
    await _tap(tester, 'chat-history');
    expect(first.hitTestable(), findsOneWidget);
    expect(api.pages, hasLength(12));
    for (var i = 0; i < 2; i++) {
      await tester.scrollUntilVisible(
        last,
        360,
        scrollable: find
            .descendant(
              of: find.byType(ListView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      await _tap(tester, 'chat-settings');
      await _clear(tester);
      await _tap(tester, 'chat-history');
      expect(first.hitTestable(), findsOneWidget);
      expect((api.cachedChat['items'] as List).length, 36);
    }
    api.add('尚未读到');
    api.push();
    await tester.pumpAndSettle();
    expect(api.read, 36);
    expect(first.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('尚未读到'),
      360,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(api.read, 37);
  });

  testWidgets('设置遮挡时新消息不标已读，清空按弹窗开启时的截止序号保留并发到达的消息', (tester) async {
    final api = _Api()..add('可见');
    await _open(tester, api);
    expect(api.read, 1);
    await _tap(tester, 'chat-settings');
    expect(DmInboxService.visibleConversationId, isNull);
    await _tap(tester, 'chat-clear');
    api.add('新到的消息');
    api.push();
    await tester.pumpAndSettle();
    expect(api.read, 1);
    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();
    expect(api.cutoff, 1);
    expect(api.cachedChat['unread_count'], 1);
    expect(api.read, 1);
    await _back(tester);
    expect(find.text('可见'), findsNothing);
    expect(find.text('新到的消息'), findsOneWidget);
    expect(api.read, 2);
  });

  testWidgets('清空和恢复不代替回复，真实回复后开放表情，失败重试复用 UUID 且不覆盖文字草稿', (tester) async {
    final api = _Api(pending: true, incoming: true)..add('请求');
    await _open(tester, api);
    await _tap(tester, 'chat-settings');
    await _clear(tester);
    await _tap(tester, 'chat-history');
    expect(find.text('回复后将进入正常会话'), findsOneWidget);
    expect(tester.widget<IconButton>(_key('chat-stickers')).onPressed, isNull);
    expect(api.sent, isEmpty);
    await _send(tester, '收到');
    expect(find.text('回复后将进入正常会话'), findsNothing);
    expect(tester.widget<IconButton>(_key('chat-stickers')).tooltip, '表情');
    api.rejectNext = true;
    await tester.enterText(_key('chat-input'), '文字草稿');
    await _tap(tester, 'chat-stickers');
    await _tap(tester, 'sticker-think');
    expect(find.byIcon(Icons.error_outline), findsOneWidget);
    await tester.tap(find.byIcon(Icons.error_outline));
    await tester.pumpAndSettle();
    expect(api.sent[1], api.sent[2]);
    expect(api.sent[2]['content'], {'text': '[表情:思考]'});
    expect(
      tester.widget<TextField>(_key('chat-input')).controller!.text,
      '文字草稿',
    );
    expect(_stickers, findsOneWidget);
    expect(find.byIcon(Icons.error_outline), findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('切号时立即隐藏对话与设置，迟到的拉取结果不展示也不回写已读', (tester) async {
    final api = _Api(recent: 1)
      ..add('旧消息')
      ..add('近期消息');
    await _open(tester, api);
    await _tap(tester, 'chat-settings');
    api.restoreGate = Completer<void>();
    await tester.tap(_key('chat-history'));
    await tester.pump();
    expect(api.pages, hasLength(1));
    notifyAccountDisplayChanged();
    await tester.pumpAndSettle();
    expect(find.text('账号已变化，请返回消息页'), findsOneWidget);
    expect(find.text('对话对象', skipOffstage: false), findsNothing);
    api.restoreGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('旧消息', skipOffstage: false), findsNothing);
    await _back(tester);
    expect(find.text('账号已变化，请返回消息页'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(api.read, 2);
    expect(DmInboxService.visibleConversationId, isNull);
  });
}
