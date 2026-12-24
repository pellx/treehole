import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/debug/messages/dm_mock_data.dart';
import 'package:treehole/theme/common/app_colors.dart';

void main() {
  setUp(() {
    DmMockData.instance.enable();
    DmMockData.instance.reset();
  });

  testWidgets('模拟会话仅在确认一键已读后清空未读', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: const MessagesPage(),
      ),
    );
    await tester.pumpAndSettle();
    List<int> unread() => [
      for (final row in DmMockData.instance.conversations)
        row['unread_count'] as int,
    ];
    final before = unread();
    expect(before, contains(greaterThan(0)));
    await tester.tap(find.byIcon(Icons.done_all));
    await tester.pumpAndSettle();
    expect(find.text('将所有私信和通知标为已读？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(unread(), before);
    await tester.tap(find.byIcon(Icons.done_all));
    await tester.pumpAndSettle();
    await tester.tap(find.text('标为已读'));
    await tester.pumpAndSettle();
    expect(unread(), everyElement(0));
    expect(
      tester.widget<IconButton>(find.byKey(const Key('read-all'))).onPressed,
      isNull,
    );
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('测试模式下消息页直接显示假会话，不发网络请求', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: const MessagesPage(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('林夕'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('消息请求'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('消息请求'), findsOneWidget);
    await tester.tap(find.text('消息请求'));
    await tester.pumpAndSettle();
    expect(find.text('林夕'), findsOneWidget);
    expect(find.text('同意'), findsNothing);
  });
}
