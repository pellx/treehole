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
