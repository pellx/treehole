import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/debug/messages/dm_mock_data.dart';
import 'package:treehole/pages/favorites/favorites_page.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_app_bar.dart';

const _bottomBar = Key('bottom-bar');

Future<void> _pumpPage(
  WidgetTester tester,
  Widget page,
  Size size, {
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [AppColors.light]),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          padding: const EdgeInsets.only(top: 24),
          textScaler: TextScaler.linear(scale),
        ),
        child: child!,
      ),
      home: Scaffold(
        body: page,
        bottomNavigationBar: const SizedBox(key: _bottomBar, height: 64),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => DmMockData.instance.disable());
  tearDown(() => DmMockData.instance.disable());

  for (final (name, page, icon, last) in [
    ('收藏', const FavoritesPage(), Icons.star_border, find.text('收藏功能即将上线')),
    (
      '未登录消息',
      const MessagesPage(debugHasSession: false),
      Icons.mail_outline_rounded,
      find.byKey(const Key('messages-login')),
    ),
  ]) {
    for (final size in const [Size(320, 568), Size(430, 932)]) {
      testWidgets('$name提示组在 $size 下水平居中且位于主体高度的 46%', (tester) async {
        await _pumpPage(tester, page, size);
        final bar = tester.getRect(find.byType(AppAppBar));
        final bottom = tester.getTopLeft(find.byKey(_bottomBar)).dy;
        final firstRect = tester.getRect(find.byIcon(icon));
        final lastRect = tester.getRect(last);
        expect(firstRect.center.dx, closeTo(bar.center.dx, 1));
        expect(lastRect.center.dx, closeTo(bar.center.dx, 1));
        expect(
          (firstRect.top + lastRect.bottom) / 2,
          closeTo(bar.bottom + (bottom - bar.bottom) * 0.46, 1),
        );
      });
    }

    testWidgets('$name横屏大字可滚动到提示末尾且无溢出', (tester) async {
      await _pumpPage(tester, page, const Size(640, 240), scale: 2);
      expect(tester.takeException(), isNull);
      final bottom = tester.getTopLeft(find.byKey(_bottomBar)).dy;
      expect(tester.getBottomLeft(last).dy, greaterThan(bottom));
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -300),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getBottomLeft(last).dy, lessThanOrEqualTo(bottom));
      expect(last.hitTestable(), findsOneWidget);
    });
  }
}
