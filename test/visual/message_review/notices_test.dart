import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';

import 'notices.dart';
import 'reply_post.dart';

const _titles = {
  'reply': '帖子回复',
  'announcement': '公告',
  'moderation': '通知',
  'security': '账号安全',
};

Finder _key(String value) => find.byKey(Key(value));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

// 用入口上的数字验证 onChange 能把列表中的操作同步回首页。
Future<void> _start(
  WidgetTester tester,
  ReviewNotices notices, {
  bool dark = false,
  double width = 360,
  (int, bool) Function()? badge,
  VoidCallback? onSettings,
}) async {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = Size(width * 2, 1520);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(
        brightness: dark ? Brightness.dark : Brightness.light,
        extensions: [dark ? AppColors.dark : AppColors.light],
      ),
      home: StatefulBuilder(
        builder: (context, update) => Scaffold(
          body: Column(
            children: [
              for (final entry in notices.counts.entries)
                TextButton(
                  key: Key('open-${entry.key}'),
                  onPressed: () => notices.open(
                    context,
                    entry.key,
                    _titles[entry.key]!,
                    update,
                    badge: badge,
                    onSettings: onSettings,
                  ),
                  child: Text('${entry.key} ${entry.value}'),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

bool _receive(ReviewNotices notices, String id, DateTime time) =>
    notices.receiveAnnouncement(
      id: id,
      publishedAt: time,
      title: '公告$id',
      text: '正文$id',
    );

void _expectNoDelete(WidgetTester tester) {
  final rows = tester.widgetList<ListTile>(find.byType(ListTile));
  expect(rows.map((row) => row.trailing), everyElement(isNull));
  expect(
    find.descendant(
      of: find.byType(ListTile),
      matching: find.byIcon(Icons.more_horiz_rounded),
    ),
    findsNothing,
  );
  expect(find.byType(Dismissible), findsNothing);
  expect(find.text('删除通知'), findsNothing);
}

Future<void> _requestDelete(WidgetTester tester, int index) async {
  await _tap(tester, _key('notice-actions-reply-$index'));
  await _tap(tester, find.text('删除通知'));
  expect(find.text('删除这条通知？'), findsOneWidget);
  expect(find.text('仅删除本条通知，不会删除原帖和回复。'), findsOneWidget);
}

void main() {
  final login = DateTime.utc(2026, 12, 19, 9);
  final before = login.subtract(const Duration(microseconds: 1));
  final after = login.add(const Duration(microseconds: 1));

  test('仅严格晚于登录的公告提示一次，已读后重放不恢复未读', () {
    final notices = ReviewNotices(signedInAt: login);
    expect(notices.signedInAt, login);
    expect(notices.counts, {
      'reply': 2,
      'announcement': 0,
      'moderation': 1,
      'security': 0,
    });
    expect(notices.securityPreview, '你的账号已开启登录保护。');
    expect(_receive(notices, '旧', before), isFalse);
    expect(_receive(notices, '边界', login.toLocal()), isFalse);
    expect(notices.counts['announcement'], 0);
    expect(_receive(notices, '新', after), isTrue);
    expect(_receive(notices, '新', after), isFalse);
    expect(_receive(notices, '同一时刻另一条', after), isTrue);
    expect(notices.counts['announcement'], 2);
    notices.readAll();
    expect(_receive(notices, '新', after), isFalse);
    expect(notices.counts.values, everyElement(0));
  });

  test('切换账号或重新登录后，按各自登录时间判断同一公告', () {
    final first = ReviewNotices(signedInAt: login);
    final second = ReviewNotices(signedInAt: before);
    final nextLogin = ReviewNotices(signedInAt: after);
    expect(_receive(first, '同一条', after), isTrue);
    expect(_receive(second, '同一条', after), isTrue);
    expect(_receive(nextLogin, '同一条', after), isFalse);
    first.readAll();
    expect(second.counts['announcement'], 1);
    expect(nextLogin.counts['announcement'], 0);
    expect(nextLogin.counts['reply'], 2);
  });

  for (final (id, titles) in const [
    ('reply', ['有人匿名回复你的帖子', '青柚回复了你的帖子']),
    ('announcement', ['公告甲', '公告乙', '图书馆周末开放安排']),
    ('moderation', ['帖子审核通过']),
  ]) {
    testWidgets('${_titles[id]}一键已读只更新本分类一次，保留通知并同步入口', (tester) async {
      final notices = ReviewNotices(signedInAt: login);
      _receive(notices, '甲', after);
      _receive(notices, '乙', after);
      final initial = notices.counts;
      var updates = 0;
      notices.addListener(() => updates++);
      await _start(tester, notices);
      await _tap(tester, _key('open-$id'));
      // 未提供设置回调时不展示无效菜单。
      expect(_key('notice-more-$id'), findsNothing);
      expect(find.byType(Badge), findsNWidgets(initial[id]!));
      final read = _key('notice-read-all-$id');
      final icon = find.descendant(
        of: read,
        matching: find.byIcon(Icons.done_all),
      );
      final enabled = tester.widget<IconButton>(read);
      expect(enabled.tooltip, '一键已读');
      expect(enabled.onPressed, isNotNull);
      final activeColor = IconTheme.of(tester.element(icon)).color;
      await _tap(tester, read);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(Badge), findsNothing);
      expect(tester.widget<IconButton>(read).onPressed, isNull);
      expect(IconTheme.of(tester.element(icon)).color, isNot(activeColor));
      // 模拟同一帧再次触发先前的回调，不能重复广播或影响其他分类。
      enabled.onPressed!();
      await tester.pumpAndSettle();
      expect(updates, 1);
      expect(notices.counts, {...initial, id: 0});
      for (final (index, title) in titles.indexed) {
        expect(
          find.descendant(
            of: _key('notice-$id-$index'),
            matching: find.text(title),
          ),
          findsOneWidget,
        );
      }
      await _back(tester);
      expect(find.text('$id 0'), findsOneWidget);
      await _tap(tester, _key('open-$id'));
      expect(tester.widget<IconButton>(read).onPressed, isNull);
      expect(find.text(titles.first), findsOneWidget);
    });
  }

  testWidgets('公告页只在新公告到达时启用双勾，已读重放与历史公告始终静默', (tester) async {
    final notices = ReviewNotices(signedInAt: login);
    await _start(tester, notices, dark: true);
    await _tap(tester, _key('open-announcement'));
    final read = _key('notice-read-all-announcement');
    expect(tester.widget<IconButton>(read).onPressed, isNull);
    expect(_receive(notices, '历史', before), isFalse);
    expect(_receive(notices, '边界', login), isFalse);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(read).onPressed, isNull);
    expect(_receive(notices, '新', after), isTrue);
    await tester.pumpAndSettle();
    await _tap(tester, read);
    expect(_receive(notices, '新', after), isFalse);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(read).onPressed, isNull);
    expect(find.byType(Badge), findsNothing);
    expect(_receive(notices, '再来一条', after), isTrue);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(read).onPressed, isNotNull);
    expect(find.byType(Badge), findsOneWidget);
    expect(notices.counts['announcement'], 1);
    for (final title in ['公告新', '公告再来一条', '公告边界', '公告历史']) {
      expect(find.text(title), findsOneWidget);
    }
    _expectNoDelete(tester);
  });

  testWidgets('四条历史公告均可见且无红点，公告、安全和审核均无删除入口', (tester) async {
    final notices = ReviewNotices();
    await _start(tester, notices);
    await _tap(tester, _key('open-announcement'));
    for (final (i, title) in const [
      '图书馆周末开放安排',
      '校车增开晚间班次',
      '体育馆预约时间调整',
      '校园旧书市集招募',
    ].indexed) {
      expect(
        find.descendant(
          of: _key('notice-announcement-$i'),
          matching: find.text(title),
        ),
        findsOneWidget,
      );
    }
    expect(find.text('昨天 14:00'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);
    _expectNoDelete(tester);
    await _tap(tester, _key('notice-announcement-0'));
    expect(find.text('周末开放图书馆东区自习室，开放时间为 8:00 至 22:00。'), findsOneWidget);
    await _back(tester);
    await _back(tester);
    expect(find.text('announcement 0'), findsOneWidget);
    for (final (id, title) in [
      ('security', '登录保护已开启'),
      ('moderation', '帖子审核通过'),
    ]) {
      await _tap(tester, _key('open-$id'));
      expect(find.text(title), findsOneWidget);
      _expectNoDelete(tester);
      await _tap(tester, _key('notice-$id-0'));
      expect(find.byType(SelectableText), findsOneWidget);
      await _back(tester);
      await _back(tester);
      expect(find.text('$id 0'), findsOneWidget);
    }
  });

  testWidgets('新旧公告乱序到达时按发布时间排列，重复收取和反复查看均不重复计数', (tester) async {
    final notices = ReviewNotices(signedInAt: login);
    final latest = login.add(const Duration(minutes: 10));
    await _start(tester, notices, dark: true);
    await _tap(tester, _key('open-announcement'));
    expect(_receive(notices, '最新', latest), isTrue);
    expect(_receive(notices, '历史', before), isFalse);
    expect(_receive(notices, '边界', login), isFalse);
    expect(_receive(notices, '历史', before), isFalse);
    expect(_receive(notices, '晚到', after), isTrue);
    expect(_receive(notices, '最新', latest), isFalse);
    await tester.pumpAndSettle();
    for (final (i, title) in const [
      '公告最新',
      '公告晚到',
      '公告边界',
      '公告历史',
      '图书馆周末开放安排',
    ].indexed) {
      final row = _key('notice-announcement-$i');
      expect(
        find.descendant(of: row, matching: find.text(title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.byType(Badge)),
        i < 2 ? findsOneWidget : findsNothing,
      );
    }
    _expectNoDelete(tester);
    for (var i = 0; i < 2; i++) {
      await _tap(tester, _key('notice-announcement-0'));
      expect(find.text('正文最新'), findsOneWidget);
      expect(notices.counts['announcement'], 1);
      expect(_receive(notices, '最新', latest), isFalse);
      await _back(tester);
      expect(find.byType(Badge), findsOneWidget);
      expect(find.text('公告最新'), findsOneWidget);
    }
    await _back(tester);
    expect(find.text('announcement 1'), findsOneWidget);
    await _tap(tester, _key('open-announcement'));
    await _tap(tester, _key('notice-announcement-1'));
    await _back(tester);
    expect(find.byType(Badge), findsNothing);
    await _back(tester);
    expect(find.text('announcement 0'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    testWidgets('320dp ${dark ? '深色' : '浅色'}分类顶栏居中，更多仅含设置，安全页无操作', (
      tester,
    ) async {
      final notices = ReviewNotices();
      final initial = notices.counts;
      var opened = 0;
      await _start(
        tester,
        notices,
        dark: dark,
        width: 320,
        onSettings: () => opened++,
      );
      for (final MapEntry(key: id, value: title) in _titles.entries) {
        await _tap(tester, _key('open-$id'));
        final read = _key('notice-read-all-$id');
        final more = _key('notice-more-$id');
        expect(tester.getCenter(find.text(title)).dx, closeTo(160, .5));
        if (id == 'security') {
          expect(read, findsNothing);
          expect(more, findsNothing);
          expect(find.byIcon(Icons.done_all), findsNothing);
          expect(find.byIcon(Icons.more_horiz_rounded), findsNothing);
        } else {
          expect(
            tester.getRect(find.text(title)).right,
            lessThan(tester.getRect(read).left),
          );
          expect(
            tester.getCenter(read).dx,
            lessThan(tester.getCenter(more).dx),
          );
          expect(
            find.descendant(
              of: more,
              matching: find.byIcon(Icons.more_horiz_rounded),
            ),
            findsOneWidget,
          );
          await _tap(tester, more);
          expect(find.text('设置'), findsOneWidget);
          expect(find.text('删除通知'), findsNothing);
          await _tap(tester, _key('notice-settings-$id'));
          expect(find.text('设置'), findsNothing);
          expect(find.text(title), findsOneWidget);
          expect(notices.counts, initial);
        }
        await _back(tester);
      }
      expect(opened, 3);
    });

    testWidgets('360dp ${dark ? '深色' : '浅色'}回复卡只展示帖子编号，匿名行无身份信息', (
      tester,
    ) async {
      await _start(tester, ReviewNotices(), dark: dark);
      await _tap(tester, _key('open-reply'));
      expect(find.byType(CircleAvatar), findsNothing);
      expect(find.bySemanticsLabel(RegExp('有人匿名回复你的帖子')), findsWidgets);
      expect(
        find.descendant(
          of: _key('notice-reply-0'),
          matching: find.bySemanticsLabel(RegExp('青柚|昵称|用户名|用户编号')),
        ),
        findsNothing,
      );
      expect(
        find.bySemanticsLabel(
          RegExp(r'头像|用户\s*ID|UID|账号编号', caseSensitive: false),
        ),
        findsNothing,
      );
      for (final (index, data) in const [
        (
          82641,
          '有人匿名回复你的帖子',
          '二教十点清楼，去北区学生活动中心吧。',
          '想找个晚上十点以后还能自习的地方，大家有推荐吗？',
          '今天 17:10',
        ),
        (
          82637,
          '青柚回复了你的帖子',
          '从东门进，二楼靠窗那排有插座。',
          '第一次去新图书馆，哪边的座位有插座呀？',
          '今天 16:52',
        ),
      ].indexed) {
        final row = _key('notice-reply-$index');
        Finder inside(Finder finder) =>
            find.descendant(of: row, matching: finder);
        final number = inside(find.byType(ReviewPostNumber));
        expect(tester.widget<ReviewPostNumber>(number).postId, data.$1);
        // 允许编号素材，其他位置没有头像图片。
        expect(
          inside(find.byType(Image)).evaluate().length,
          find
              .descendant(of: number, matching: find.byType(Image))
              .evaluate()
              .length,
        );
        expect(inside(find.byType(Badge)), findsOneWidget);
        expect(inside(find.byIcon(Icons.more_horiz_rounded)), findsOneWidget);
        expect(_key('reply-quick-$index').hitTestable(), findsOneWidget);
        final title = inside(find.text(data.$2));
        final body = inside(find.text(data.$3));
        final quote = inside(find.text(data.$4));
        final time = inside(find.text(data.$5));
        expect(
          tester.getRect(number).right,
          lessThanOrEqualTo(tester.getRect(title).left),
        );
        expect(
          tester.getRect(title).bottom,
          lessThanOrEqualTo(tester.getRect(body).top),
        );
        expect(
          tester.getRect(body).bottom,
          lessThanOrEqualTo(tester.getRect(quote).top),
        );
        expect(
          tester.getRect(quote).bottom,
          lessThanOrEqualTo(tester.getRect(time).top),
        );
        expect(
          tester.widget<Divider>(find.byType(Divider)).indent,
          tester.getRect(body).left,
        );
      }
    });
  }

  testWidgets('快捷回复取消不读，成功只读该条，删除通知后仍能在原帖看到已发回复', (tester) async {
    final notices = ReviewNotices();
    await _start(tester, notices);
    await _tap(tester, _key('open-reply'));
    await _tap(tester, _key('reply-quick-0'));
    expect(_key('reply-input'), findsOneWidget);
    expect(notices.counts['reply'], 2);
    await _back(tester);
    expect(find.text('回复已发送'), findsNothing);
    expect(find.byType(Badge), findsNWidgets(2));
    expect(notices.counts['reply'], 2);
    await _tap(tester, _key('reply-quick-0'));
    const answer = '谢谢推荐，晚上就去看一看！';
    await tester.enterText(_key('reply-input'), answer);
    await tester.pumpAndSettle();
    expect(notices.counts['reply'], 2);
    await _tap(tester, _key('reply-send').hitTestable());
    expect(find.text('回复已发送'), findsOneWidget);
    expect(notices.counts['reply'], 1);
    expect(
      find.descendant(of: _key('notice-reply-0'), matching: find.byType(Badge)),
      findsNothing,
    );
    expect(
      find.descendant(of: _key('notice-reply-1'), matching: find.byType(Badge)),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('回复已发送'), findsNothing);
    await _requestDelete(tester, 0);
    await _tap(tester, find.text('删除'));
    expect(notices.counts['reply'], 1);
    await _tap(tester, _key('notice-reply-0'));
    expect(_key('post-target-82637'), findsOneWidget);
    expect(find.textContaining(answer, findRichText: true), findsOneWidget);
  });

  testWidgets('收起菜单或取消删除不影响回复，确认移除未读并保留空态', (tester) async {
    final notices = ReviewNotices();
    await _start(tester, notices);
    await _tap(tester, _key('open-reply'));
    await _tap(tester, _key('notice-actions-reply-0'));
    await _back(tester);
    expect(notices.counts['reply'], 2);
    await _requestDelete(tester, 0);
    await _tap(tester, find.text('取消'));
    expect(find.text('有人匿名回复你的帖子'), findsOneWidget);
    expect(find.byType(Badge), findsNWidgets(2));
    expect(notices.counts['reply'], 2);
    await _requestDelete(tester, 0);
    await _tap(tester, find.text('删除'));
    expect(find.text('有人匿名回复你的帖子'), findsNothing);
    expect(find.text('青柚回复了你的帖子'), findsOneWidget);
    expect(find.byType(Badge), findsOneWidget);
    expect(notices.counts['reply'], 1);
    await _back(tester);
    expect(find.text('reply 1'), findsOneWidget);
    await _tap(tester, _key('open-reply'));
    await _requestDelete(tester, 0);
    await _tap(tester, find.text('删除'));
    expect(find.text('暂无回复通知'), findsOneWidget);
    expect(find.byType(Badge), findsNothing);
    expect(
      tester.widget<IconButton>(_key('notice-read-all-reply')).onPressed,
      isNull,
    );
    await _back(tester);
    expect(find.text('reply 0'), findsOneWidget);
    expect(find.text('moderation 1'), findsOneWidget);
    await _tap(tester, _key('open-reply'));
    expect(find.text('暂无回复通知'), findsOneWidget);
  });

  testWidgets('重复查看及删除已读回复不会扣减另一条未读', (tester) async {
    final notices = ReviewNotices();
    final snapshots = <int>[];
    await _start(
      tester,
      notices,
      dark: true,
      badge: () {
        final remaining = notices.counts['reply']!;
        snapshots.add(remaining);
        return (remaining + 3, true);
      },
    );
    await _tap(tester, _key('open-reply'));
    expect(snapshots, isEmpty);
    for (var i = 0; i < 2; i++) {
      await _tap(tester, _key('notice-reply-1'));
      expect(snapshots, List.filled(i + 1, 1));
      final nav = tester.widget<AppBottomNav>(find.byType(AppBottomNav));
      expect(nav.unreadCount, 4);
      expect(nav.hasUnread, isTrue);
      expect(_key('post-target-82637'), findsOneWidget);
      expect(
        find
            .textContaining('第一次去新图书馆，哪边的座位有插座呀？', findRichText: true)
            .hitTestable(),
        findsOneWidget,
      );
      expect(notices.counts['reply'], 1);
      await _back(tester);
      expect(notices.counts['reply'], 1);
      expect(find.byType(Badge), findsOneWidget);
    }
    await _requestDelete(tester, 1);
    await _tap(tester, find.text('删除'));
    expect(find.text('青柚回复了你的帖子'), findsNothing);
    expect(find.text('有人匿名回复你的帖子'), findsOneWidget);
    expect(find.byType(Badge), findsOneWidget);
    await _back(tester);
    expect(find.text('reply 1'), findsOneWidget);
  });
}
