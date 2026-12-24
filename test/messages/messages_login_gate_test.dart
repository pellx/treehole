import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/debug/messages/dm_mock_data.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/theme/common/app_colors.dart';

void main() {
  setUp(() => DmMockData.instance.disable());
  tearDown(() => DmMockData.instance.disable());

  testWidgets('未登录时消息页只显示登录提示', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: const MessagesPage(debugHasSession: false),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('登录后查看消息'), findsOneWidget);
    expect(find.byKey(const Key('messages-login')), findsOneWidget);
    expect(find.text('消息请求'), findsNothing);
    expect(find.text('账号安全'), findsNothing);
    expect(find.byKey(const Key('inbox-bell')), findsNothing);
    expect(find.byKey(const Key('inbox-more')), findsNothing);
  });
}
