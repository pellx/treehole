import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/post/comment.model.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/models/post/post_meta.model.dart';
import 'package:treehole/pages/settings/notification_settings_page.dart';
import 'package:treehole/pages/square/square_page.dart';
import 'package:treehole/storage/post.storage.dart';
import 'package:treehole/theme/square/square_refresh_theme.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';

import 'capture.dart';
import 'mailbox.dart';
import 'sample.dart';

Finder _key(String name) => find.byKey(Key(name));

void main() {
  configureCapture();
  for (final dark in [false, true]) {
    final theme = dark ? '深色' : '浅色';
    void flow(
      String title,
      Future<void> Function(MessagePreview) run, {
      bool account = false,
    }) {
      group(theme, () {
        // Hive 及模拟凭据在组件测试时钟之外创建、关闭，避免跨时钟等待异步写队列。
        late SyntheticInbox api;
        setUp(() async {
          api = await SyntheticInbox.create(withAccount: account);
        });
        testWidgets('· $title', (tester) async {
          final preview = MessagePreview(tester, dark, api);
          await preview.open();
          await run(preview);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pumpAndSettle();
        });
      });
    }

    flow('首页与左球', _home, account: true);
    flow('菜单、搜索与发起私信', _compose, account: true);
    flow('消息请求', _requests);
    flow('私信、清空与拉取历史', _chat);
    flow('共用提醒设置', _settings, account: true);
    flow('帖子回复与署名', _reply, account: true);
    flow('通知、公告与账号安全', _notices);
  }
}

Future<void> _home(MessagePreview p) async {
  final nav = p.tester.widget<AppBottomNav>(find.byType(AppBottomNav));
  expect(nav.currentIndex, 2);
  expect(nav.unreadCount, 7);
  expect(find.byIcon(Icons.notifications_rounded), findsOneWidget);
  await p.shot('01-home');
  final gesture = await p.tester.startGesture(const Offset(180, 220));
  await gesture.moveBy(const Offset(0, 32));
  await gesture.moveBy(Offset(0, SquareRefreshTheme.ball.pullThreshold));
  await p.tester.pump();
  expect(_key('message-refresh-ball'), findsOneWidget);
  expect(p.api.listLoads, 1);
  await p.shot('02-pull');
  await gesture.up();
  await p.tester.pumpAndSettle();
  expect(p.api.listLoads, 2);
  expect(_key('message-refresh-ball'), findsNothing);
}

Future<void> _compose(MessagePreview p) async {
  final tester = p.tester;
  await p.tap(_key('inbox-more'));
  expect(find.text('发起私信'), findsOneWidget);
  await p.shot('03-menu');
  await p.tap(find.text('搜索消息'));
  await tester.enterText(find.byType(TextField), '影展');
  await tester.pumpAndSettle();
  expect(find.text('周末放映室'), findsOneWidget);
  expect(find.text('南风'), findsNothing);
  await p.shot('04-search');
  await p.back();
  await p.tap(find.byType(AppBottomNav));
  final list = _key('dm-recent-list');
  expect(_key('dm-recent-10086').hitTestable(), findsOneWidget);
  await p.shot('05-recent');
  await tester.drag(list, const Offset(-460, 0));
  await tester.pumpAndSettle();
  expect(_key('dm-recent-20516').hitTestable(), findsOneWidget);
  expect(_key('dm-recent-10086').hitTestable(), findsNothing);
  await p.shot('06-slide');
  await tester.enterText(_key('dm-id'), '52008');
  await tester.pump(const Duration(milliseconds: 500));
  await tester.pumpAndSettle();
  expect(p.api.lookups, [52008]);
  expect(p.api.starts, isEmpty);
  expect(find.text('用户 ID 52008'), findsOneWidget);
  await p.shot('07-profile');
  await p.tap(_key('dm-start'));
  expect(p.api.starts, [52008]);
  expect(find.text('发条消息，打个招呼吧'), findsOneWidget);
  await p.shot('08-draft');
}

Future<void> _requests(MessagePreview p) async {
  await p.tap(_key('group-request'));
  expect(_key('request-32'), findsOneWidget);
  await p.shot('09-requests');
  await p.tap(_key('request-31'));
  expect(_key('chat-settings'), findsOneWidget);
  await p.shot('10-request-chat');
}

Future<void> _chat(MessagePreview p) async {
  await p.tap(_key('thread-$firstChat'));
  expect(find.text(lastMessage), findsOneWidget);
  expect(find.text(oldestMessage), findsNothing);
  await p.shot('11-chat');
  await p.tap(_key('chat-stickers'));
  expect(_key('sticker-flower'), findsOneWidget);
  await p.shot('12-stickers');
  await p.back();
  await p.tap(_key('chat-settings'));
  expect(find.text('会话设置'), findsOneWidget);
  await p.shot('13-chat-settings');
  await p.tap(_key('chat-clear'));
  expect(find.text('清空聊天？'), findsOneWidget);
  await p.shot('14-confirm-clear');
  await p.tap(find.text('清空'));
  expect(p.api.localActions, ['local/$firstChat/clear']);
  await p.back();
  expect(find.text('暂无聊天记录'), findsOneWidget);
  expect(find.text(lastMessage), findsNothing);
  await p.shot('15-cleared');
  await p.tap(_key('chat-settings'));
  await p.tap(_key('chat-history'));
  expect(p.api.localActions.last, 'local/$firstChat/restore');
  expect(find.text(oldestMessage).hitTestable(), findsOneWidget);
  await p.shot('16-restored');
}

Future<void> _settings(MessagePreview p) async {
  await p.tap(_key('inbox-bell'));
  expect(find.byType(NotificationSettingsPage), findsOneWidget);
  expect(find.text('接收新消息提醒'), findsOneWidget);
  await p.shot('17-settings');
  await p.tap(_key('blocked-list'));
  expect(find.text('移出黑名单'), findsOneWidget);
  await p.shot('18-blocked');
  await p.back();
  await p.tap(_key('notify-switch'));
  expect(p.api.preferences['enabled'], isFalse);
  await p.shot('19-paused');
  await p.back();
  expect(
    find.descendant(
      of: _key('inbox-bell'),
      matching: find.byIcon(Icons.notifications_off_outlined),
    ),
    findsOneWidget,
  );
  await p.shot('20-bell-off');
  await p.tap(_key('inbox-more'));
  await p.tap(find.text('消息设置'));
  expect(find.byType(NotificationSettingsPage), findsOneWidget);
  expect(p.tester.widget<Switch>(_key('notify-switch')).value, isFalse);
}

Future<void> _reply(MessagePreview p) async {
  await p.tap(find.text('回复'));
  expect(find.text(firstReply), findsOneWidget);
  await p.shot('21-replies');
  await p.tap(_key('reply-quick-91'));
  await p.tester.enterText(_key('reply-input'), '谢谢！今晚就去看看。');
  await p.tester.pumpAndSettle();
  expect(find.text('不署名'), findsOneWidget);
  await p.shot('22-anonymous');
  await p.tap(_key('reply-author'));
  expect(find.text('署名：小树'), findsOneWidget);
  await p.shot('23-signed');
  await p.tap(find.byTooltip('关闭'));
  await p.tap(_key('notice-actions-reply-91'));
  expect(find.text('删除通知'), findsOneWidget);
  await p.shot('24-actions');
  await p.tap(find.text('删除通知'));
  expect(find.text('删除这条通知？'), findsOneWidget);
  await p.shot('25-confirm-delete');
  await p.tap(find.text('取消'));
  expect(find.text(firstReply), findsOneWidget);
  await _square(p);
}

/// 单独挂载原帖广场，跳过导航前的在线可见性核验；不模拟点击或已读。
Future<void> _square(MessagePreview p) async {
  await PostStorage.restoreVisibility();
  final now = DateTime.now().toUtc();
  String time(int minutes) =>
      now.subtract(Duration(minutes: minutes)).toIso8601String();
  final posts = [
    Post(
      id: 82641,
      title: firstPost,
      category: '问答',
      content: '最近准备期末考试，图书馆闭馆后想再看一会儿书。大家有没有推荐的地方？',
      author: '小树',
      createdAt: time(18),
      updateAt: time(4),
      comments: const [9091],
    ),
    Post(
      id: 82640,
      title: '傍晚的操场',
      category: '日常',
      content: '今天跑到第四圈的时候，天边的云刚好变成了粉色。',
      isAnonymous: true,
      createdAt: time(24),
      updateAt: time(24),
    ),
    Post(
      id: 82639,
      title: '周末影展还有空位',
      content: '周六晚上七点在老礼堂放映，门口凭学生证入场。',
      author: '周末放映室',
      createdAt: time(26),
      updateAt: time(26),
    ),
    Post(
      id: 82638,
      title: '求推荐一本适合冬天读的书',
      category: '问答',
      content: '想在放假之前找一本温暖的小说，带回家慢慢看。',
      isAnonymous: true,
      createdAt: time(31),
      updateAt: time(31),
    ),
  ];
  for (final post in posts) {
    await PostStorage.savePost(post);
  }
  await PostStorage.saveComment(
    Comment(
      id: 9091,
      postId: posts.first.id,
      isAnonymous: true,
      content: firstReply,
      createdAt: time(4),
    ),
  );
  final target = (
    post: posts.first,
    items: [
      for (final post in posts) PostMeta(id: post.id, updateAt: post.updateAt),
    ],
    cardKey: GlobalKey(),
  );
  final context = p.tester.element(find.text(firstReply));
  Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => SquarePage(replyTarget: target)),
  );
  await p.tester.pumpAndSettle();
  expect(find.byKey(target.cardKey), findsOneWidget);
  expect(find.text(firstPost), findsOneWidget);
  expect(find.text(firstReply), findsOneWidget);
  expect(find.text(posts[1].title), findsOneWidget);
  await p.shot('26-original-post');
}

Future<void> _notices(MessagePreview p) async {
  for (final (entry, category, id, title, list, detail) in [
    ('通知', 'moderation', 87, '举报处理结果', '27-personal', '28-personal-detail'),
    (
      '公告',
      'announcement',
      88,
      '校园摄影展今晚开放',
      '29-announcements',
      '30-announcement-detail',
    ),
    ('账号安全', 'security', 89, '新设备登录提醒', '31-security', '32-security-detail'),
  ]) {
    await p.tap(find.text(entry));
    expect(find.text(title), findsOneWidget);
    await p.shot(list);
    await p.tap(_key('notice-$category-$id'));
    expect(p.api.openedNotices.last, id);
    expect(find.text(title), findsOneWidget);
    await p.shot(detail);
    await p.back();
    await p.back();
  }
}
