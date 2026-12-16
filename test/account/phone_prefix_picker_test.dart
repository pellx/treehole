import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/account/phone_prefix_picker.dart';

void main() {
  test('区号唯一，仅 +86 的 11 位号码可以发送', () {
    expect(
      PhoneRegion.values.map((e) => e.prefix).toSet().length,
      PhoneRegion.values.length,
    );
    expect(PhoneRegion.mainland.canSend('13800138000'), isTrue);
    expect(PhoneRegion.mainland.canSend('1380013800'), isFalse);
    expect(PhoneRegion.mainland.canSend('138001380000'), isFalse);
    for (final region in PhoneRegion.values.skip(1)) {
      expect(region.canSend('13800138000'), isFalse);
    }
  });

  testWidgets('默认只显示固定 +86，没有箭头或点击入口', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [AppColors.light]),
        home: Scaffold(
          body: PhonePrefixPicker(
            region: PhoneRegion.mainland,
            onChanged: (_) => fail('区号切换未启用'),
          ),
        ),
      ),
    );
    expect(find.text('+86'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more), findsNothing);
    expect(
      find.descendant(
        of: find.byType(PhonePrefixPicker),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    await tester.tap(find.text('+86'));
    await tester.pumpAndSettle();
    expect(find.text('选择国家或地区'), findsNothing);
  });

  for (final dark in [false, true]) {
    testWidgets('区号切换、取消与锁定，深色模式 $dark', (tester) async {
      var selected = PhoneRegion.mainland;
      var changes = 0;
      var locked = false;
      late StateSetter rebuild;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            extensions: [dark ? AppColors.dark : AppColors.light],
          ),
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return PhonePrefixPicker(
                  allowSwitching: true,
                  region: selected,
                  onChanged: locked
                      ? null
                      : (r) => setState(() {
                          selected = r;
                          changes++;
                        }),
                );
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('+86'));
      await tester.pumpAndSettle();
      expect(find.text('选择国家或地区'), findsOneWidget);
      await tester.tap(find.text('中国香港'));
      await tester.pumpAndSettle();
      expect(selected, PhoneRegion.hongKong);
      expect(find.text('+852'), findsOneWidget);
      await tester.tap(find.text('+852'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('关闭'));
      await tester.pumpAndSettle();
      expect(changes, 1);
      await tester.tap(find.text('+852'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('中国大陆'));
      await tester.pumpAndSettle();
      expect(selected, PhoneRegion.mainland);
      rebuild(() => locked = true);
      await tester.pump();
      await tester.tap(find.text('+86'));
      await tester.pumpAndSettle();
      expect(find.text('选择国家或地区'), findsNothing);
      expect(changes, 2);
    });
  }
}
