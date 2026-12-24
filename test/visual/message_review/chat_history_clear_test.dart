import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'preview.dart';
import 'review_asset_bundle.dart';
import 'settings.dart';

Future<void> _pumpReviewApp(WidgetTester tester) async {
  final view = tester.view;
  view.devicePixelRatio = 2.625;
  view.physicalSize = const Size(1080, 2400);
  view.padding = view.viewPadding = const FakeViewPadding(top: 63, bottom: 63);
  addTearDown(view.reset);
  await tester.pumpWidget(
    DefaultAssetBundle(bundle: ReviewAssetBundle(), child: const ReviewApp()),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

ReviewSettingRow _setting(WidgetTester tester, String key) =>
    tester.widget<ReviewSettingRow>(find.byKey(Key(key)));

void main() {
  testWidgets('同一设置页清空后立即重拉，消息总数不变也要从末尾定位到第一条', (tester) async {
    await _pumpReviewApp(tester);
    final settings = find.byKey(const Key('chat-settings'));
    final history = find.byKey(const Key('chat-history'));
    final earliest = find.text('昨天在图书馆门口遇到一只橘猫。');
    final latest = find.text('那就六点半，图书馆门口见。');
    final content = find.descendant(
      of: find.byType(SingleChildScrollView),
      matching: find.byType(Text),
    );
    List<String?> transcript() =>
        tester.widgetList<Text>(content).map((w) => w.data).toList();

    await _tap(tester, find.byKey(const Key('thread-南风')));
    await _tap(tester, settings);
    expect(_setting(tester, 'chat-history').onTap, isNotNull);
    await _tap(tester, history);
    expect(earliest.hitTestable(), findsOneWidget);
    final complete = transcript();
    await tester.ensureVisible(latest);
    await tester.pumpAndSettle();
    expect(latest.hitTestable(), findsOneWidget);
    expect(earliest.hitTestable(), findsNothing);

    await _tap(tester, settings);
    expect(_setting(tester, 'chat-history').onTap, isNull);
    expect(find.text('没有更多历史对话'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('chat-clear')));
    expect(find.text('清空聊天？'), findsOneWidget);
    await _tap(tester, find.text('清空'));
    expect(_setting(tester, 'chat-clear').onTap, isNull);
    expect(_setting(tester, 'chat-clear').status, '暂无聊天记录');
    expect(_setting(tester, 'chat-history').onTap, isNotNull);
    expect(find.text('没有更多历史对话'), findsNothing);

    // 不先退回聊天页，确保这次重拉前后显示的条数相同。
    await _tap(tester, history);
    expect(earliest.hitTestable(), findsOneWidget);
    expect(latest, findsOneWidget);
    expect(transcript(), complete);
    await _tap(tester, settings);
    expect(_setting(tester, 'chat-history').onTap, isNull);
    expect(find.text('没有更多历史对话'), findsOneWidget);
    await _tap(tester, history);
    await _back(tester);
    expect(transcript(), complete);
  });
}
