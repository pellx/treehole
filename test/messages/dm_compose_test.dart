import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/dm_compose.dart';
import 'package:treehole/services/account/account_display.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/account/user_avatar.dart';

typedef _Row = Map<String, dynamic>;

_Row _row(int peer, {int? id, String? name}) => {
  'id': id ?? peer,
  'peer_user_id': peer,
  'peer': {
    'user_id': peer,
    'user_display_id': name ?? '联系人$peer',
    'avatar_url': null,
  },
  'status': id == 0 ? 'pending' : 'active',
  'unread_count': 2,
};

_Row _response(_Row row) => {'user_id': 1, 'conversation': row};

class _Api implements DmService {
  final calls = <(String, int)>[];
  final replies = <Completer<_Row>>[];
  late final Future<_Row?> choice;

  @override
  Future<_Row> request(String path, {_Row? body}) {
    calls.add((path, body?['peer_user_id'] as int? ?? -1));
    final reply = Completer<_Row>();
    replies.add(reply);
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder _key(String key) => find.byKey(Key(key));
final _input = _key('dm-id');
final _start = _key('dm-start');
final _card = _key('dm-card');
final _recent = _key('dm-recent-list');

Future<_Api> _show(
  WidgetTester tester, {
  List<_Row> conversations = const [],
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(720, 1520);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      home: const Scaffold(),
    ),
  );
  final api = _Api();
  api.choice = showDmCompose(
    tester.element(find.byType(Scaffold)),
    api: api,
    userId: 1,
    conversations: conversations,
  );
  await tester.pumpAndSettle();
  return api;
}

Future<void> _type(WidgetTester tester, String value) async {
  await tester.enterText(_input, value);
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
}

Future<void> _done(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('只接受完整的正整数 ID，拒绝本人、混输、换行拼接及截断', (tester) async {
    final api = await _show(tester);
    expect(_recent, findsNothing);
    expect(find.text('输入完整 ID 后显示对方的资料'), findsOneWidget);
    for (final invalid in ['昵称', '2a3', '-23', '2\n3', '23 ', '21474836470']) {
      await _type(tester, invalid);
      expect(tester.widget<TextField>(_input).controller!.text, isEmpty);
      expect(_card, findsNothing);
    }
    for (final invalid in ['0', '023', '2147483648']) {
      await _type(tester, invalid);
      expect(find.text('请输入有效的数字 ID'), findsOneWidget);
    }
    await _type(tester, '1');
    await _done(tester);
    expect(find.text('不能给自己发私信'), findsOneWidget);
    expect(api.calls, isEmpty);

    await tester.enterText(_input, '2147483647');
    await tester.pump(const Duration(milliseconds: 200));
    expect(api.calls, isEmpty);
    await _done(tester);
    api.replies.single.completeError(const DmException('用户不存在'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(api.calls, [('lookup-peer', 2147483647)]);
    expect(find.text('未找到该用户，请核对 ID'), findsOneWidget);
    expect(_card, findsNothing);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(await api.choice, isNull);
  });

  testWidgets('停留、完成及点击昵称仅查看资料；明确确认才获取草稿，不能重复或中途重开', (tester) async {
    final conversations = <_Row>[];
    final api = await _show(tester, conversations: conversations);
    await _type(tester, '23');
    expect(api.calls, [('lookup-peer', 23)]);
    api.replies.single.complete(_response(_row(23, id: 0)));
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    expect(find.byType(UserAvatar), findsOneWidget);
    expect(find.text('用户 ID 23'), findsOneWidget);
    expect(find.text('发私信'), findsOneWidget);
    await _done(tester);
    await tester.tap(find.text('联系人23'));
    await tester.pumpAndSettle();
    expect(api.calls, [('lookup-peer', 23)]);
    expect(conversations, isEmpty);

    final oldClick = tester.widget<FilledButton>(_start).onPressed!;
    await tester.tap(_start);
    oldClick();
    await tester.pumpAndSettle();
    expect(api.calls, [('lookup-peer', 23), ('conversations', 23)]);
    expect(tester.widget<TextField>(_input).readOnly, isTrue);
    expect(tester.widget<FilledButton>(_start).onPressed, isNull);
    await tester.binding.handlePopRoute();
    await tester.tapAt(const Offset(8, 8));
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    final draft = _row(23, id: 0);
    api.replies.last.complete(_response(draft));
    await tester.pumpAndSettle();
    expect(_input, findsNothing);
    expect(await api.choice, same(draft));
    expect(conversations, isEmpty);
    expect(api.calls, [('lookup-peer', 23), ('conversations', 23)]);
  });

  testWidgets('A→B→A 乱序响应、旧卡片点击、修改及清空均不能串人', (tester) async {
    final api = await _show(tester, conversations: [_row(4)]);
    for (final query in ['23', '24', '23']) {
      await _type(tester, query);
    }
    api.replies[2].complete(_response(_row(23, name: '新资料')));
    await tester.pumpAndSettle();
    api.replies[0].complete(_response(_row(23, name: '旧资料')));
    api.replies[1].completeError(const DmException('网络连接失败'));
    await tester.pumpAndSettle();
    expect(find.text('新资料'), findsOneWidget);
    expect(find.text('旧资料'), findsNothing);
    expect(find.text('网络连接失败'), findsNothing);

    final oldClick = tester.widget<FilledButton>(_start).onPressed!;
    await tester.enterText(_input, '2\n3');
    oldClick();
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(_recent, findsOneWidget);
    await _type(tester, '25');
    await tester.tap(_key('dm-clear'));
    api.replies.last.complete(_response(_row(25)));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(_recent, findsOneWidget);
    expect(api.calls, [
      ('lookup-peer', 23),
      ('lookup-peer', 24),
      ('lookup-peer', 23),
      ('lookup-peer', 25),
    ]);
  });

  testWidgets('之前的查人请求晚于确认返回，仍只设置一次已确认的草稿目标', (tester) async {
    final api = await _show(tester);
    await _type(tester, '23');
    await _type(tester, '24');
    api.replies[1].complete(_response(_row(24, id: 0)));
    await tester.pumpAndSettle();
    await tester.tap(_start);
    api.replies[2].complete(_response(_row(24, id: 0)));
    await tester.pumpAndSettle();
    expect((await api.choice)?['peer_user_id'], 24);
    api.replies[0].complete(_response(_row(23, id: 0)));
    await tester.pumpAndSettle();
    expect(api.calls, [
      ('lookup-peer', 23),
      ('lookup-peer', 24),
      ('conversations', 24),
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('最近会话忽略置顶，排除双向屏蔽、未回复请求、草稿、隐藏及本人；续聊直接返回原记录', (tester) async {
    final pinned = _row(2)
      ..addAll({'pinned': true, 'updated_at': '2026-01-01'});
    final newest = _row(3)
      ..addAll({
        'last_message': {'created_at': '2026-02-01'},
        'can_send': false,
        'reason': 'DM_SEND_RESTRICTED',
      });
    final rows = [
      pinned,
      _row(4)..['blocked'] = true,
      _row(5)..['reason'] = 'DM_UNAVAILABLE',
      _row(6)..['is_request'] = true,
      _row(7)..addAll({'status': 'pending', 'is_requester': true}),
      _row(8, id: 0)..['status'] = 'active',
      _row(9)..['hidden'] = true,
      _row(1),
      newest,
    ];
    final api = await _show(tester, conversations: rows);
    expect(tester.widget<ListView>(_recent).semanticChildCount, 2);
    expect(find.text('左右滑动查看更多'), findsNothing);
    expect(
      tester.getCenter(_key('dm-recent-3')).dx,
      lessThan(tester.getCenter(_key('dm-recent-2')).dx),
    );
    expect(rows.first, same(pinned));
    for (final id in ['4', '5']) {
      await _type(tester, id);
      expect(_recent, findsNothing);
      expect(tester.widget<FilledButton>(_start).onPressed, isNull);
      expect(find.text(id == '4' ? '已加入黑名单' : '无法私信'), findsOneWidget);
    }
    await tester.tap(_key('dm-clear'));
    await tester.pumpAndSettle();
    await tester.tap(_key('dm-recent-3'));
    await tester.pumpAndSettle();
    expect(await api.choice, same(newest));
    expect(newest['unread_count'], 2);
    expect(api.calls, isEmpty);
  });

  testWidgets('最近会话支持触摸和鼠标横拖、连续及反向滚轮，滚动不选人', (tester) async {
    final api = await _show(
      tester,
      conversations: List.generate(12, (i) => _row(30 - i)),
      dark: true,
    );
    expect(tester.widget<ListView>(_recent).scrollDirection, Axis.horizontal);
    final scroll = find.descendant(
      of: _recent,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scroll).position;
    final point = tester.getCenter(_recent);
    Future<void> wheel(double dy) => tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: point,
        scrollDelta: Offset(0, dy),
      ),
    );
    await wheel(90);
    await wheel(90);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(180, .1));
    await wheel(-240);
    await tester.pumpAndSettle();
    expect(position.extentBefore, 0);
    for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
      await tester.drag(
        _key('dm-recent-30'),
        const Offset(-140, 0),
        kind: kind,
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      await wheel(-1000);
      await tester.pumpAndSettle();
      expect(position.extentBefore, 0);
    }
    expect(find.text('左右滑动查看更多'), findsNothing);
    expect(_input, findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('360 dp 深色键盘上方确认既有联系人，使用服务器返回的会话而非搜索快照', (tester) async {
    final rows = [_row(23, id: 9)];
    final api = await _show(tester, conversations: rows, dark: true);
    tester.view.viewInsets = const FakeViewPadding(bottom: 580);
    addTearDown(tester.view.resetViewInsets);
    await _type(tester, '23');
    expect(tester.getBottomLeft(_start).dy, lessThanOrEqualTo(760 - 290));
    expect(api.calls, isEmpty);
    await tester.tap(_start.hitTestable());
    expect(api.calls, [('conversations', 23)]);
    final current = _row(23, id: 9);
    api.replies.single.complete(_response(current));
    await tester.pumpAndSettle();
    expect(await api.choice, same(current));
    expect(rows.single, isNot(same(current)));
  });

  testWidgets('查人和确认都核对双方身份；对方屏蔽不显示资料或进入会话', (tester) async {
    final api = await _show(tester);
    await _type(tester, '23');
    api.replies.last.complete(_response(_row(23))..['user_id'] = 2);
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    await _type(tester, '24');
    api.replies.last.complete(_response(_row(24)..['peer'] = _row(25)['peer']));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    await _type(tester, '25');
    api.replies.last.completeError(
      const DmException('不可用', code: 'DM_UNAVAILABLE'),
    );
    await tester.pumpAndSettle();
    expect(find.text('当前无法向该用户发送私信'), findsOneWidget);
    expect(_card, findsNothing);
    await _type(tester, '26');
    api.replies.last.complete(_response(_row(26)));
    await tester.pumpAndSettle();
    await tester.tap(_start);
    api.replies.last.complete(_response(_row(27)));
    await tester.pumpAndSettle();
    expect(find.text('用户资料不匹配，请重试'), findsOneWidget);
    expect(_card, findsNothing);
    expect(_input, findsOneWidget);
    expect(api.calls.last, ('conversations', 26));
  });

  testWidgets('缓存缺少核对资料时先查人，确认失败允许重新查找但不自动重提', (tester) async {
    final cached = _row(23)..remove('peer');
    final api = await _show(tester, conversations: [cached]);
    await _type(tester, '23');
    expect(_card, findsNothing);
    expect(api.calls, [('lookup-peer', 23)]);
    api.replies.single.complete(_response(_row(23)));
    await tester.pumpAndSettle();
    await tester.tap(_start);
    api.replies.last.completeError(
      const DmException('网络连接失败', code: 'NETWORK'),
    );
    await tester.pumpAndSettle();
    expect(find.text('网络连接失败'), findsOneWidget);
    expect(tester.widget<TextField>(_input).readOnly, isFalse);
    await tester.tap(find.text('重新查找'));
    api.replies.last.complete(_response(_row(23)));
    await tester.pumpAndSettle();
    expect(_card, findsOneWidget);
    expect(api.calls, [
      ('lookup-peer', 23),
      ('conversations', 23),
      ('lookup-peer', 23),
    ]);
    expect(cached.containsKey('peer'), isFalse);
  });

  testWidgets('切换账号立即关闭弹层，不展示旧账号的迟到资料', (tester) async {
    final api = await _show(tester);
    await _type(tester, '23');
    notifyAccountDisplayChanged();
    await tester.pumpAndSettle();
    expect(_input, findsNothing);
    expect(await api.choice, isNull);
    api.replies.single.complete(_response(_row(23)));
    await tester.pumpAndSettle();
    expect(_card, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
