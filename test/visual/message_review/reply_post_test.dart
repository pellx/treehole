import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';

import 'reply_post.dart';

Finder _key(String key) => find.byKey(Key(key));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

List<ReviewReply> _samples() => [
  ReviewReply(
    postId: 82641,
    original: '想找个晚上十点以后还能自习的地方，大家有推荐吗？',
    text: '二教十点清楼，去北区学生活动中心吧。',
    time: '今天 17:10',
  ),
  ReviewReply(
    postId: 82637,
    original: '第一次去新图书馆，哪边的座位有插座呀？',
    text: '从东门进，二楼靠窗那排有插座。',
    time: '今天 16:52',
    name: '青柚',
  ),
];

Future<void> _start(
  WidgetTester tester,
  List<ReviewReply> posts, {
  List<bool>? results,
  bool dark = false,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(640, 1280);
  tester.view.padding = tester.view.viewPadding = const FakeViewPadding(
    top: 48,
    bottom: 32,
  );
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: const TextScaler.linear(1.2)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                for (final reply in posts) ...[
                  TextButton(
                    onPressed: () => openReviewPost(
                      context,
                      reply,
                      posts: posts.reversed.toList(),
                      unreadCount: 4,
                      hasUnread: true,
                    ),
                    child: Text('原帖${reply.postId}'),
                  ),
                  TextButton(
                    onPressed: () async {
                      final sent = await showQuickReply(context, reply);
                      results?.add(sent);
                    },
                    child: Text('快回${reply.postId}'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void _expectVisible(WidgetTester tester, ReviewReply reply) {
  final card = _key('post-target-${reply.postId}');
  final area = tester.getRect(_key('review-square-feed'));
  final rect = tester.getRect(card);
  expect(rect.top, greaterThanOrEqualTo(area.top));
  expect(rect.bottom, lessThanOrEqualTo(area.bottom));
  for (final text in [reply.original, reply.text, ?reply.name]) {
    expect(
      find.descendant(of: card, matching: find.text(text)),
      findsOneWidget,
    );
  }
  final number = find.descendant(
    of: card,
    matching: find.byType(ReviewPostNumber),
  );
  expect(tester.getSize(number), const Size(32, 83));
  final images = tester.widgetList<Image>(
    find.descendant(of: number, matching: find.byType(Image)),
  );
  expect(
    images.map((image) => (image.image as AssetImage).assetName),
    reply.postId
        .toString()
        .split('')
        .map((digit) => 'assets/numbers/$digit.png'),
  );
}

void _expectAuthor(
  WidgetTester tester, {
  required bool signed,
  String draft = '',
}) {
  final input = _key('reply-input');
  expect(tester.widget<TextField>(input).decoration!.hintText, '写下回复');
  final editable = tester.widget<EditableText>(find.byType(EditableText));
  expect(editable.controller.text, draft);
  if (draft.isNotEmpty) expect(editable.focusNode.hasFocus, isTrue);
  expect(
    find.descendant(
      of: _key('reply-author'),
      matching: find.byIcon(signed ? Icons.person : Icons.person_outline),
    ),
    findsOneWidget,
  );
  expect(find.text('不署名'), signed ? findsNothing : findsOneWidget);
  expect(find.text('署名：小树'), signed ? findsOneWidget : findsNothing);
}

// 每行只允许时间、正文和可选的本人署名，不能借用原留言的作者。
void _expectSentRows(
  WidgetTester tester,
  int postId,
  List<(String, bool)> sent,
) {
  final rows = find.descendant(
    of: _key('post-target-$postId'),
    matching: find.widgetWithText(Row, '刚刚'),
  );
  expect(rows, findsNWidgets(sent.length));
  for (final (index, (body, signed)) in sent.indexed) {
    final texts = find.descendant(
      of: rows.at(index),
      matching: find.byType(Text),
    );
    expect(tester.widgetList<Text>(texts).map((text) => text.data), [
      '刚刚',
      body,
      if (signed) '小树',
    ]);
  }
}

void main() {
  testWidgets('按帖子编号定位不同滚动位置，角标、发帖语义及两种返回路径正确', (tester) async {
    final posts = _samples();
    await _start(tester, posts);
    var previous = 0.0;
    for (final reply in posts) {
      await _tap(tester, find.text('原帖${reply.postId}'));
      _expectVisible(tester, reply);
      final nav = find.byType(AppBottomNav);
      expect(tester.widget<AppBottomNav>(nav).currentIndex, 0);
      expect(tester.widget<AppBottomNav>(nav).unreadCount, 4);
      expect(tester.widget<AppBottomNav>(nav).hasUnread, isTrue);
      expect(find.byType(ReviewPostNumber), findsAtLeastNWidgets(3));
      final card = _key('post-target-${reply.postId}');
      final position = Scrollable.of(tester.element(card)).position;
      expect(position.pixels, greaterThan(previous));
      previous = position.pixels;
      if (reply == posts.first) {
        await tester.tapAt(tester.getCenter(nav));
        await tester.pumpAndSettle();
        expect(find.text('广场＋用于发帖，离线预览不发布'), findsOneWidget);
        await _tap(tester, find.text('消息'));
      } else {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(find.text('原帖${reply.postId}'), findsOneWidget);
    }
  });

  testWidgets('暗色窄屏匿名快回：空白禁发、取消不保存，键盘避让并且只更新所属帖', (tester) async {
    final posts = _samples();
    final results = <bool>[];
    await _start(tester, posts, results: results, dark: true);
    final input = _key('reply-input');
    final send = _key('reply-send');
    final author = _key('reply-author');
    await _tap(tester, find.text('快回82641'));
    expect(find.text('回复匿名留言'), findsOneWidget);
    expect(find.textContaining('用户 ID'), findsNothing);
    _expectAuthor(tester, signed: false);
    await tester.enterText(input, '  \n  ');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.enterText(input, '先不发');
    await _tap(tester, author);
    _expectAuthor(tester, signed: true, draft: '先不发');
    await _tap(tester, find.byTooltip('关闭'));
    expect(results, [false]);

    await _tap(tester, find.text('快回82641'));
    _expectAuthor(tester, signed: false);
    tester.view.viewInsets = const FakeViewPadding(bottom: 600);
    const draft = '  谢谢推荐！\n今晚去看看。  ';
    await tester.enterText(input, draft);
    await tester.pumpAndSettle();
    for (final signed in [true, false]) {
      await _tap(tester, author.hitTestable());
      _expectAuthor(tester, signed: signed, draft: draft);
      for (final field in [input, author, send]) {
        expect(field.hitTestable(), findsOneWidget);
        expect(tester.getBottomLeft(field).dy, lessThanOrEqualTo(340));
      }
    }
    await _tap(tester, send.hitTestable());
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(results, [false, true]);
    await _tap(tester, find.text('快回82637'));
    expect(find.text('回复青柚'), findsOneWidget);
    _expectAuthor(tester, signed: false);
    await tester.enterText(input, '找到插座了');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(results, [false, true, true]);

    await _tap(tester, find.text('原帖82641'));
    _expectVisible(tester, posts.first);
    expect(find.text('先不发'), findsNothing);
    for (final (id, text) in const [
      (82641, '谢谢推荐！\n今晚去看看。'),
      (82637, '找到插座了'),
    ]) {
      expect(find.text(text), findsOneWidget);
      expect(
        find.descendant(of: _key('post-target-$id'), matching: find.text(text)),
        findsOneWidget,
      );
    }
    _expectSentRows(tester, 82641, [(draft.trim(), false)]);
    _expectSentRows(tester, 82637, [('找到插座了', false)]);
    await _tap(tester, find.byType(BackButton));
    expect(find.text('原帖82641'), findsOneWidget);
  });

  testWidgets('署名只对本次快回生效，键盘和按钮混发后逐帖逐行保留本人署名', (tester) async {
    final posts = _samples();
    final results = <bool>[];
    await _start(tester, posts, results: results, dark: true);
    final input = _key('reply-input');
    final send = _key('reply-send');
    final author = _key('reply-author');
    await _tap(tester, find.text('快回82637'));
    await _tap(tester, author);
    await tester.enterText(input, '  \n  ');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(results, isEmpty);
    await _tap(tester, find.byTooltip('关闭'));
    expect(results, [false]);

    for (final (id, body, signed, keyboard) in const [
      (82637, '谢谢指路！', true, true),
      (82637, '找到座位了。', false, false),
      (82641, '我去看看。', true, false),
    ]) {
      await _tap(tester, find.text('快回$id'));
      _expectAuthor(tester, signed: false);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.enterText(input, body);
      await tester.pumpAndSettle();
      if (signed) await _tap(tester, author.hitTestable());
      _expectAuthor(tester, signed: signed, draft: body);
      expect(find.text(id == 82637 ? '回复青柚' : '回复匿名留言'), findsOneWidget);
      if (keyboard) {
        await tester.testTextInput.receiveAction(TextInputAction.send);
      } else {
        await _tap(tester, send.hitTestable());
      }
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(input, findsNothing);
    }
    expect(results, [false, true, true, true]);
    await _tap(tester, find.text('原帖82637'));
    _expectSentRows(tester, 82637, [('谢谢指路！', true), ('找到座位了。', false)]);
    _expectSentRows(tester, 82641, [('我去看看。', true)]);
    expect(find.text('青柚'), findsOneWidget);
    expect(find.text('小树'), findsNWidgets(2));
  });
}
