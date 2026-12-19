import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/square/square_refresh_theme.dart';
import 'package:treehole/widgets/messages/message_refresh.dart';

const _ball = Key('message-refresh-ball');
const _height = 44.0;
double get _threshold => SquareRefreshTheme.ball.pullThreshold;

Widget _list(Future<void> Function() refresh, {int length = 1}) => MaterialApp(
  theme: ThemeData(
    platform: TargetPlatform.iOS,
    extensions: const [AppColors.light],
  ),
  home: Scaffold(
    body: Column(
      children: [
        const SizedBox(height: _height),
        Expanded(
          child: MessageRefresh(
            onRefresh: refresh,
            headerHeight: _height,
            child: ListView.builder(
              primary: false,
              padding: EdgeInsets.zero,
              itemCount: length,
              itemExtent: 60,
              itemBuilder: (_, i) => Text('第 $i 行'),
            ),
          ),
        ),
      ],
    ),
  ),
);

Future<TestGesture> _pull(WidgetTester tester, double distance) async {
  final drag = await tester.startGesture(const Offset(200, 120));
  await drag.moveBy(const Offset(0, 32));
  await drag.moveBy(Offset(0, distance - 32));
  await tester.pump();
  return drag;
}

class _InboxApi extends Fake implements DmService {
  _InboxApi(this.sessionId);

  @override
  final int sessionId;
  int requests = 0;
  Completer<void>? pending;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    expect(path, 'conversations');
    final n = ++requests;
    await pending?.future;
    return {
      'user_id': sessionId,
      'counts': <String, dynamic>{},
      'items': [
        {
          'id': 1,
          'peer_user_id': 2,
          'peer': {'user_display_id': '会话 $sessionId'},
          'last_message': {'content': '第 $n 次同步'},
        },
      ],
    };
  }

  @override
  void close() {}
}

Widget _inbox(_InboxApi api) => MaterialApp(
  theme: ThemeData(extensions: const [AppColors.light]),
  home: MessagesPage(api: api),
);

void main() {
  testWidgets('短列表：左球对齐广场，松手才刷新，等待期间不挤压也不重复触发', (tester) async {
    var calls = 0;
    final gate = Completer<void>();
    await tester.pumpWidget(
      _list(() {
        calls++;
        return gate.future;
      }),
    );
    final row = find.text('第 0 行');
    final before = tester.getRect(row);
    final drag = await _pull(tester, _threshold);
    expect(calls, 0);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(tester.getRect(row), before);
    expect(
      tester.getTopLeft(find.byKey(_ball)),
      Offset(
        SquareRefreshTheme.ball.leftFinalInset,
        SquareRefreshTheme.ball.topFinalInset,
      ),
    );
    expect(
      tester.getSize(find.byKey(_ball)),
      Size.square(SquareRefreshTheme.ball.size),
    );
    await drag.up();
    await tester.pump();
    expect(calls, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await (await _pull(tester, _threshold + 30)).up();
    await tester.pump();
    expect(tester.getRect(row), before);
    expect(calls, 1);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(_ball), findsNothing);
    await (await _pull(tester, _threshold + 1)).up();
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('空列表：未达阈值、拉回或系统取消都不刷新', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _list(() async {
        calls++;
      }, length: 0),
    );
    await (await _pull(tester, _threshold - 1)).up();
    await tester.pumpAndSettle();
    expect(find.byKey(_ball), findsNothing);
    final reversed = await _pull(tester, _threshold + 10);
    await reversed.moveBy(const Offset(0, -40));
    await reversed.up();
    await tester.pumpAndSettle();
    final cancelled = await _pull(tester, _threshold + 10);
    expect(find.byKey(_ball), findsOneWidget);
    await cancelled.cancel();
    await tester.pumpAndSettle();
    expect(find.byKey(_ball), findsNothing);
    expect(calls, 0);
    await (await _pull(tester, _threshold)).up();
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('长列表：底部不拉伸，从中途滑回顶部不误刷新，下次置顶下拉生效', (tester) async {
    var calls = 0;
    await tester.pumpWidget(
      _list(() async {
        calls++;
      }, length: 30),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    final last = find.text('第 29 行');
    final before = tester.getRect(last);
    final drag = await tester.startGesture(const Offset(200, 450));
    await drag.moveBy(const Offset(0, -40));
    await drag.moveBy(const Offset(0, -160));
    await tester.pump();
    expect(tester.getRect(last), before);
    expect(position.outOfRange, isFalse);
    expect(find.byType(StretchingOverscrollIndicator), findsNothing);
    await drag.up();
    await tester.pumpAndSettle();
    position.jumpTo(50);
    await tester.pumpAndSettle();
    await (await _pull(tester, 300)).up();
    await tester.pumpAndSettle();
    expect(position.extentBefore, 0);
    expect(calls, 0);
    await (await _pull(tester, _threshold + 10)).up();
    await tester.pumpAndSettle();
    expect(calls, 1);
  });

  testWidgets('更多菜单和下拉共用同步；失败保留上次内容，切换账号丢弃旧响应', (tester) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    addTearDown(() => DmNotificationService.debugPermissionStatus = null);
    final old = _InboxApi(11);
    await tester.pumpWidget(_inbox(old));
    await tester.pumpAndSettle();
    expect(find.text('第 1 次同步'), findsOneWidget);
    old.pending = Completer<void>();
    await tester.tap(find.byKey(const Key('inbox-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新消息'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(old.requests, 2);
    expect(find.byKey(_ball), findsOneWidget);
    expect(find.text('第 1 次同步'), findsOneWidget);
    await (await _pull(tester, 220)).up();
    expect(old.requests, 2);
    old.pending!.completeError(const DmException('加载未完成'));
    await tester.pumpAndSettle();
    expect(find.text('加载未完成'), findsOneWidget);
    expect(find.text('第 1 次同步'), findsOneWidget);
    expect(find.byKey(_ball), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    old.pending = Completer<void>();
    await (await _pull(tester, 220)).up();
    await tester.pump();
    expect(old.requests, 3);
    final next = _InboxApi(12);
    await tester.pumpWidget(_inbox(next));
    await tester.pumpAndSettle();
    expect(find.text('会话 11'), findsNothing);
    expect(find.text('会话 12'), findsOneWidget);
    expect(find.byKey(_ball), findsNothing);
    old.pending!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('会话 11'), findsNothing);
    expect(find.text('会话 12'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
