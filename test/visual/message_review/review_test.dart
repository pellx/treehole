import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';
import 'package:treehole/widgets/messages/dm_conversation_tile.dart';

import 'inbox.dart';
import 'preview.dart';
import 'review_asset_bundle.dart';
import 'settings.dart';

const _font = String.fromEnvironment('MESSAGE_LAYOUT_FONT');
const _output = String.fromEnvironment('INBOX_REVIEW_OUTPUT');
const _dpr = 2.625;
const _greeting = '你好，周六一起去看影展吗？';
const _categories = [
  ('reply', '回复', Icons.chat_bubble_rounded),
  ('announcement', '公告', Icons.campaign_rounded),
  ('moderation', '通知', Icons.mail_rounded),
];
const _replies = [
  (82641, '有人匿名回复你的帖子', '想找个晚上十点以后还能自习的地方，大家有推荐吗？'),
  (82637, '青柚回复了你的帖子', '第一次去新图书馆，哪边的座位有插座呀？'),
];
const _answer = '谢谢推荐，我今晚去活动中心看看！';
const _signedAnswer = '找到自习室了，三楼还有空位。';
const _newTitle = '校园摄影展今晚开放';
const _newHint = '新公告 · $_newTitle';
const _oldTitles = ['图书馆周末开放安排', '校车增开晚间班次', '体育馆预约时间调整', '校园旧书市集招募'];
final _reviewAssets = ReviewAssetBundle();

typedef _Shot = Future<void> Function(String);

Finder _key(String key) => find.byKey(Key(key));

void _expectMore(String key) {
  expect(
    find.descendant(
      of: _key(key),
      matching: find.byIcon(Icons.more_horiz_rounded),
    ),
    findsOneWidget,
  );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

ReviewMailbox _mailbox(WidgetTester tester) =>
    tester.widget<ReviewInbox>(find.byType(ReviewInbox)).mailbox;

Future<void> _shortcut(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await tester.sendKeyEvent(key);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
  await tester.pumpAndSettle();
}

void _expectReplies({required int unread}) {
  for (final (i, reply) in _replies.indexed) {
    final row = _key('notice-reply-$i');
    _expectMore('notice-actions-reply-$i');
    for (final text in [reply.$2, reply.$3]) {
      expect(
        find.descendant(of: row, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: row, matching: find.byType(Badge)),
      i >= _replies.length - unread ? findsOneWidget : findsNothing,
    );
  }
}

Future<void> _openPost(WidgetTester tester, int index) async {
  final (id, _, text) = _replies[index];
  await _tap(tester, _key('notice-reply-$index'));
  // 不用 ensureVisible，打开卡片后应由页面自行定位原帖。
  final target = _key('post-target-$id');
  final body = find.descendant(
    of: target,
    matching: find.textContaining(text, findRichText: true),
  );
  expect(target, findsOneWidget);
  expect(body.hitTestable(), findsOneWidget);
  final viewport = tester.getRect(
    find.ancestor(of: body, matching: find.byType(Scrollable)).first,
  );
  final bounds = tester.getRect(body);
  expect(bounds.top, greaterThanOrEqualTo(viewport.top));
  expect(bounds.bottom, lessThanOrEqualTo(viewport.bottom));
}

Future<void> _deleteReplies(WidgetTester tester, [_Shot? shot]) async {
  final mailbox = _mailbox(tester);
  await _tap(tester, find.text('回复'));
  for (final remaining in [1, 0]) {
    await _tap(tester, _key('notice-actions-reply-0'));
    expect(find.text('删除通知'), findsOneWidget);
    if (remaining == 1) await shot?.call('reply-more');
    await _tap(tester, find.text('删除通知'));
    expect(find.text('删除这条通知？'), findsOneWidget);
    expect(mailbox.counts['reply'], remaining + 1);
    if (remaining == 1) await shot?.call('reply-delete');
    await _tap(tester, find.text('删除'));
    expect(mailbox.counts['reply'], remaining);
    expect(find.byType(Badge), findsNWidgets(remaining));
    expect(find.text(_replies.first.$2), findsNothing);
    if (remaining == 1) {
      expect(find.text(_replies.last.$2), findsOneWidget);
      await shot?.call('reply-deleted');
    }
  }
  expect(find.text('暂无回复通知'), findsOneWidget);
  expect(
    tester.widget<IconButton>(_key('notice-read-all-reply')).onPressed,
    isNull,
  );
  await shot?.call('replies-empty');
  await _back(tester);
  expect(tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount, 3);
  await _tap(tester, find.text('回复'));
  expect(find.text('暂无回复通知'), findsOneWidget);
}

Future<void> _sendQuickReply(
  WidgetTester tester, {
  required bool signed,
  _Shot? shot,
}) async {
  await _tap(tester, _key('reply-quick-0'));
  expect(find.text('不署名'), findsOneWidget);
  await tester.enterText(_key('reply-input'), signed ? _signedAnswer : _answer);
  await tester.pumpAndSettle();
  if (signed) {
    await _tap(tester, _key('reply-author').hitTestable());
    expect(find.text('署名：小树'), findsOneWidget);
    expect(find.text(_signedAnswer), findsOneWidget);
    await shot?.call('reply-quick-signed');
  } else {
    await shot?.call('reply-quick');
  }
  await _tap(tester, _key('reply-send').hitTestable());
  expect(_key('reply-input'), findsNothing);
  expect(find.text('回复已发送'), findsOneWidget);
  _expectReplies(unread: 1);
  if (!signed) await shot?.call('reply-quick-sent');
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  expect(find.text('回复已发送'), findsNothing);
}

Future<void> _quickReply(WidgetTester tester, [_Shot? shot]) async {
  await _sendQuickReply(tester, signed: false, shot: shot);
  await _openPost(tester, 0);
  expect(
    find.textContaining(_answer, findRichText: true).hitTestable(),
    findsOneWidget,
  );
  expect(find.text('小树'), findsNothing);
  await shot?.call('reply-post-sent');
  await _back(tester);

  await _sendQuickReply(tester, signed: true, shot: shot);
  await _openPost(tester, 0);
  final post = _key('post-target-${_replies.first.$1}');
  for (final (body, signed) in [(_answer, false), (_signedAnswer, true)]) {
    final row = find.descendant(
      of: post,
      matching: find.widgetWithText(Row, body),
    );
    expect(
      find.descendant(of: row, matching: find.text(body)).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('小树')),
      signed ? findsOneWidget : findsNothing,
    );
  }
  await shot?.call('reply-post-signed');
}

void _expectShortcut(WidgetTester tester, IconData icon, int count) {
  final badge = find.ancestor(
    of: find.byIcon(icon),
    matching: find.byType(Badge),
  );
  expect(tester.widget<Badge>(badge).isLabelVisible, count > 0);
  if (count > 0) {
    expect(
      find.descendant(of: badge, matching: find.text('$count')),
      findsOneWidget,
    );
  }
}

void _expectAnnouncementCount(WidgetTester tester, int count) {
  final nav = find.byType(AppBottomNav);
  expect(tester.widget<AppBottomNav>(nav).unreadCount, 5 + count);
  expect(
    find.descendant(of: nav, matching: find.text('${5 + count}')),
    findsOneWidget,
  );
  expect(_mailbox(tester).counts['announcement'], count);
  _expectShortcut(tester, Icons.campaign_rounded, count);
}

void _expectAnnouncements({required bool unread}) {
  for (final (i, title) in [_newTitle, ..._oldTitles].indexed) {
    final row = _key('notice-announcement-$i');
    expect(
      find.descendant(of: row, matching: find.text(title)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.byType(Badge)),
      unread && i == 0 ? findsOneWidget : findsNothing,
    );
  }
  expect(find.text(_newTitle), findsOneWidget);
}

Future<void> _newAnnouncement(WidgetTester tester, [_Shot? shot]) async {
  _expectAnnouncementCount(tester, 0);
  await _shortcut(tester, LogicalKeyboardKey.keyN);
  _expectAnnouncementCount(tester, 1);
  expect(find.text(_newHint), findsOneWidget);
  await shot?.call('announcement-new-hint');
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  expect(find.text(_newHint), findsNothing);
  await _shortcut(tester, LogicalKeyboardKey.keyN);
  _expectAnnouncementCount(tester, 1);
  expect(find.text(_newHint), findsNothing);
  await _tap(tester, find.text('公告'));
  _expectAnnouncements(unread: true);
  await shot?.call('announcement-new');
  await _tap(tester, _key('notice-announcement-0'));
  expect(find.text(_newTitle), findsOneWidget);
  expect(find.byType(SelectableText), findsOneWidget);
  await _back(tester);
  _expectAnnouncements(unread: false);
  await shot?.call('announcement-read');
  await _back(tester);
  _expectAnnouncementCount(tester, 0);
  await _shortcut(tester, LogicalKeyboardKey.keyN);
  expect(find.text(_newHint), findsNothing);
  _expectAnnouncementCount(tester, 0);
  await _tap(tester, find.text('公告'));
  _expectAnnouncements(unread: false);
}

Future<void> _noticeActions(
  WidgetTester tester,
  String id,
  String label, [
  _Shot? shot,
]) async {
  final mailbox = _mailbox(tester);
  // 每个分类都从三类均有未读的独立邮箱开始，避免前一项掩盖误清其他分类。
  await _shortcut(tester, LogicalKeyboardKey.keyN);
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  _expectAnnouncementCount(tester, 1);
  final counts = {
    'reply': 2,
    'announcement': 1,
    'moderation': 1,
    'security': 0,
  };
  final unread = [for (final thread in mailbox.threads) thread.unread];
  final remaining = mailbox.unread - counts[id]!;
  final read = _key('notice-read-all-$id');
  final more = _key('notice-more-$id');
  final settings = _key('notice-settings-$id');

  void expectPage() {
    final count = counts[id]!;
    expect(mailbox.counts, counts);
    expect([for (final thread in mailbox.threads) thread.unread], unread);
    expect(
      tester.widget<IconButton>(read).onPressed,
      count > 0 ? isNotNull : isNull,
    );
    expect(
      find.descendant(of: read, matching: find.byIcon(Icons.done_all)),
      findsOneWidget,
    );
    _expectMore('notice-more-$id');
    if (id == 'reply') {
      _expectReplies(unread: count);
    } else if (id == 'announcement') {
      _expectAnnouncements(unread: count > 0);
    } else {
      final row = _key('notice-moderation-0');
      expect(row, findsOneWidget);
      expect(
        find.descendant(of: row, matching: find.byType(Badge)),
        findsNWidgets(count),
      );
    }
  }

  await _tap(tester, find.text(label));
  expectPage();
  await _tap(tester, more);
  expect(
    find.descendant(of: settings, matching: find.text('设置')),
    findsOneWidget,
  );
  expect(find.text('删除通知'), findsNothing);
  if (id == 'reply') await shot?.call('notice-menu');
  await _tap(tester, settings);
  expect(find.byType(ReviewMessageSettings), findsOneWidget);
  final notify = _key('notify-switch');
  expect(tester.widget<Switch>(notify).value, isTrue);
  await _tap(tester, notify);
  await _back(tester);
  expect(settings, findsNothing);
  expectPage();

  await _tap(tester, read.hitTestable());
  expect(find.byType(Dialog), findsNothing);
  counts[id] = 0;
  expectPage();
  expect(mailbox.unread, remaining);
  if (id == 'moderation') await shot?.call('moderation-read');
  await _back(tester);
  for (final (category, _, icon) in _categories) {
    _expectShortcut(tester, icon, counts[category]!);
  }
  expect(
    tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount,
    remaining,
  );
  expect(tester.widget<ReviewInbox>(find.byType(ReviewInbox)).notify, isFalse);
  await _tap(tester, _key('inbox-bell'));
  expect(tester.widget<Switch>(notify).value, isFalse);
  await _back(tester);
  await _tap(tester, find.text(label));
  expectPage();
}

Future<void> _openDm(WidgetTester tester, {bool fromMenu = false}) async {
  if (fromMenu) {
    await _tap(tester, _key('inbox-more'));
    await _tap(tester, find.text('发起私信'));
  } else {
    await tester.tapAt(tester.getCenter(find.byType(AppBottomNav)));
    await tester.pumpAndSettle();
  }
  expect(find.byType(TextField), findsOneWidget);
  expect(_key('dm-id'), findsOneWidget);
}

ScrollPosition _recentPosition(WidgetTester tester) {
  final list = _key('dm-recent-list');
  expect(tester.widget<ListView>(list).scrollDirection, Axis.horizontal);
  final scroll = find.descendant(of: list, matching: find.byType(Scrollable));
  return tester.state<ScrollableState>(scroll).position;
}

void _expectRecentSheet(WidgetTester tester) {
  expect(tester.widget<TextField>(_key('dm-id')).controller!.text, isEmpty);
  expect(find.text('左右滑动查看更多'), findsNothing);
  expect(_key('chat-input'), findsNothing);
  for (final id in [31807, 36021, 52008]) {
    expect(_key('dm-recent-$id'), findsNothing);
  }
}

Future<void> _recentEnd(
  WidgetTester tester,
  PointerDeviceKind kind, [
  _Shot? shot,
]) async {
  final mailbox = _mailbox(tester);
  await _openDm(tester);
  final list = _key('dm-recent-list');
  final last = _key('dm-recent-27565');
  final position = _recentPosition(tester);
  expect(position.extentBefore, 0);
  expect(last.hitTestable(), findsNothing);
  // 从头像上起手，在弹层内多次横拖，不能误选或消耗会话未读。
  await tester.drag(_key('dm-recent-12501'), const Offset(-140, 0), kind: kind);
  await tester.pumpAndSettle();
  expect(position.pixels, greaterThan(0));
  for (var i = 0; i < 5 && position.extentAfter > 0; i++) {
    _expectRecentSheet(tester);
    final bounds = tester.getRect(list);
    await tester.dragFrom(
      bounds.centerRight - const Offset(24, 0),
      Offset(48 - bounds.width, 0),
      kind: kind,
    );
    await tester.pumpAndSettle();
  }
  _expectRecentSheet(tester);
  expect(position.extentAfter, 0);
  expect(mailbox.unread, 5);
  expect(last.hitTestable(), findsOneWidget);
  expect(
    find.descendant(of: last, matching: find.text('北门书摊')),
    findsOneWidget,
  );
  await shot?.call('compose-recent-end');
  await _tap(tester, last);
  expect(_key('dm-id'), findsNothing);
  expect(_key('chat-input'), findsOneWidget);
  expect(find.text('北门书摊'), findsOneWidget);
  expect(find.text('那本旧书给你留着。'), findsOneWidget);
}

Future<void> _enterId(WidgetTester tester, String id) async {
  await tester.enterText(_key('dm-id'), id);
  await tester.pumpAndSettle();
}

Future<void> _done(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

void _expectCard(
  WidgetTester tester,
  String name,
  int id, {
  bool blocked = false,
}) {
  final card = _key('dm-card');
  final start = _key('dm-start');
  expect(card, findsOneWidget);
  for (final text in [name, '用户 ID $id']) {
    expect(
      find.descendant(of: card, matching: find.text(text)),
      findsOneWidget,
    );
  }
  expect(
    find.descendant(of: start, matching: find.text(blocked ? '已加入黑名单' : '发私信')),
    findsOneWidget,
  );
  expect(
    tester.widget<FilledButton>(start).onPressed,
    blocked ? isNull : isNotNull,
  );
}

Future<void> _sendGreeting(WidgetTester tester) async {
  await tester.enterText(_key('chat-input'), _greeting);
  await tester.pump();
  await _tap(tester, _key('chat-send'));
  expect(find.text(_greeting), findsOneWidget);
  expect(find.text('发条消息，打个招呼吧'), findsNothing);
}

void _expectRequestOptions(String selected) {
  final sheet = find.byType(BottomSheet);
  for (final text in ['消息请求', '接收', '不接收']) {
    expect(
      find.descendant(of: sheet, matching: find.text(text)),
      findsOneWidget,
    );
  }
  expect(
    find.descendant(
      of: find.widgetWithText(ListTile, selected),
      matching: find.byIcon(Icons.check),
    ),
    findsOneWidget,
  );
}

void _expectChatActions(
  WidgetTester tester, {
  required bool history,
  required bool clear,
}) {
  final pull = tester.widget<ReviewSettingRow>(_key('chat-history'));
  final remove = tester.widget<ReviewSettingRow>(_key('chat-clear'));
  expect(pull.title, '拉取历史对话');
  expect(pull.onTap, history ? isNotNull : isNull);
  expect(find.text('没有更多历史对话'), history ? findsNothing : findsOneWidget);
  expect(remove.title, '清空聊天');
  expect(remove.onTap, clear ? isNotNull : isNull);
  expect(remove.status, clear ? null : '暂无聊天记录');
}

const _earlierSouth = [
  '昨天在图书馆门口遇到一只橘猫。',
  '是不是右耳有一小块白毛的那只？',
  '没错！拍了张照片，等会儿发到树通。',
];

// 按气泡顺序读取正文，排除时间标签、标题和输入框。
List<String> _chatMessages(WidgetTester tester) {
  final rows = find.descendant(
    of: find.byType(SingleChildScrollView),
    matching: find.byType(Row),
  );
  final messages = find.descendant(
    of: rows,
    matching: find.byWidgetPredicate(
      (w) => w is Text || w is Image && w.semanticLabel == '[表情]',
    ),
  );
  return [
    for (final w in tester.widgetList<Widget>(messages))
      w is Text ? w.data! : (w as Image).semanticLabel!,
  ];
}

// 从会话设置确认清空，仍留在设置页；手动返回才应看到空会话。
Future<void> _clearChat(WidgetTester tester, [_Shot? shot]) async {
  await _tap(tester, _key('chat-clear'));
  expect(find.text('清空聊天？'), findsOneWidget);
  expect(find.text('取消'), findsOneWidget);
  await shot?.call('chat-clear-confirm');
  await _tap(tester, find.text('清空'));
  expect(find.byType(Dialog), findsNothing);
  _expectChatActions(tester, history: true, clear: false);
  expect(find.text('暂无聊天记录'), findsOneWidget);
  await shot?.call('chat-history-available');
  await _back(tester);
  expect(find.text('暂无聊天记录'), findsOneWidget);
  expect(find.text('聊天记录已清空'), findsNothing);
  expect(_chatMessages(tester), isEmpty);
  expect(tester.widget<TextField>(_key('chat-input')).enabled, isTrue);
  await shot?.call('chat-cleared');
}

Future<void> _restoreClearedChat(WidgetTester tester) async {
  await _tap(tester, _key('chat-settings'));
  _expectChatActions(tester, history: true, clear: false);
  await _tap(tester, _key('chat-history'));
  expect(find.text('暂无聊天记录'), findsNothing);
}

Future<void> _chatHistory(WidgetTester tester, [_Shot? shot]) async {
  final mailbox = _mailbox(tester);
  final south = mailbox.byId(10086)!;
  final row = _key('thread-南风');
  final settings = _key('chat-settings');
  final history = _key('chat-history');
  final earliest = find.text(_earlierSouth.first);
  final original = find.text('刚在树通刷到你拍的那只橘猫，它枕的是高数书吗？');
  final latest = find.text('那就六点半，图书馆门口见。');
  await _tap(tester, row);
  final recent = _chatMessages(tester);
  expect(recent, hasLength(10));
  final complete = [..._earlierSouth, ...recent];
  expect(earliest, findsNothing);
  expect(latest.hitTestable(), findsOneWidget);
  await _tap(tester, settings);
  _expectChatActions(tester, history: true, clear: true);
  await _tap(tester, history);
  // 不主动滚动，检查从设置自动返回后第一条确实在可点击区域。
  expect(earliest.hitTestable(), findsOneWidget);
  expect(
    tester.getTopLeft(earliest).dy,
    lessThan(tester.getTopLeft(original).dy),
  );
  expect(latest, findsOneWidget);
  expect(_chatMessages(tester), complete);
  await shot?.call('chat-history');

  await _tap(tester, settings);
  _expectChatActions(tester, history: false, clear: true);
  await _tap(tester, history);
  await _tap(tester, _key('chat-clear'));
  await _tap(tester, find.text('取消'));
  _expectChatActions(tester, history: false, clear: true);
  await _back(tester);
  expect(earliest, findsOneWidget);
  expect(original, findsOneWidget);
  expect(latest, findsOneWidget);
  await _back(tester);
  expect(find.descendant(of: row, matching: latest), findsOneWidget);
  expect(south.lastSent, isNull);

  await _tap(tester, row);
  await _tap(tester, settings);
  await _tap(tester, _key('chat-pin'));
  await _tap(tester, _key('chat-mute'));
  await _clearChat(tester, shot);
  expect(earliest, findsNothing);
  expect(original, findsNothing);
  expect(latest, findsNothing);
  expect(south.preview, isEmpty);
  await _back(tester);
  final conversation = tester.widget<DmConversationTile>(row).conversation;
  expect(conversation['last_message'], isNull);
  expect(conversation['pinned'], isTrue);
  expect(conversation['muted'], isTrue);
  expect(mailbox.unread, 4);

  await _tap(tester, _key('inbox-more'));
  await _tap(tester, find.text('搜索消息'));
  final search = find.byType(TextField);
  await tester.enterText(search, '图书馆门口见');
  await tester.pumpAndSettle();
  expect(find.text('没有匹配的会话'), findsOneWidget);
  await tester.enterText(search, '南风');
  await tester.pumpAndSettle();
  final match = find.widgetWithText(ListTile, '南风');
  expect(match.hitTestable(), findsOneWidget);
  expect(
    find.descendant(of: match, matching: find.text('无历史消息')),
    findsOneWidget,
  );
  expect(latest, findsNothing);
  await _back(tester);

  // 其他联系人仍有独立的摘要和可拉取历史。
  await _tap(tester, _key('thread-咸柠七'));
  final sunset = find.text('你拍的晚霞好像一杯橘子汽水！');
  final earlySunset = find.text('今天的晚霞真好看！');
  expect(sunset, findsOneWidget);
  expect(earlySunset, findsNothing);
  await _tap(tester, settings);
  _expectChatActions(tester, history: true, clear: true);
  expect(tester.widget<Switch>(_key('chat-mute')).value, isFalse);
  expect(tester.widget<Switch>(_key('chat-pin')).value, isFalse);
  await _tap(tester, history);
  expect(earlySunset.hitTestable(), findsOneWidget);
  expect(earliest, findsNothing);
  await _back(tester);
  expect(sunset, findsOneWidget);

  await _openDm(tester);
  await _tap(tester, _key('dm-recent-10086'));
  expect(find.text('暂无聊天记录'), findsOneWidget);
  await _sendGreeting(tester);
  expect(_chatMessages(tester), [_greeting]);
  final sentAt = south.lastSent;
  await _tap(tester, settings);
  _expectChatActions(tester, history: true, clear: true);
  await _tap(tester, history);
  final greeting = find.text(_greeting);
  final restored = [...complete, _greeting];
  expect(earliest.hitTestable(), findsOneWidget);
  expect(_chatMessages(tester), restored);
  expect(
    tester.getTopLeft(latest).dy,
    lessThan(tester.getTopLeft(greeting).dy),
  );
  expect(south.preview, _greeting);
  expect(south.lastSent, sentAt);
  // 先验证自动定位，再滚到末尾展示新消息和刚恢复的近期对话。
  await tester.ensureVisible(greeting);
  await tester.pumpAndSettle();
  expect(greeting.hitTestable(), findsOneWidget);
  await shot?.call('chat-history-reloaded');

  await _tap(tester, settings);
  _expectChatActions(tester, history: false, clear: true);
  await _tap(tester, history);
  await _back(tester);
  expect(_chatMessages(tester), restored);
  await _back(tester);
  expect(find.descendant(of: row, matching: greeting), findsOneWidget);
  expect(sunset, findsOneWidget);
}

Future<GlobalKey> _start(
  WidgetTester tester, {
  bool dark = false,
  bool compact = false,
}) async {
  final view = tester.view;
  final ratio = compact ? 2.0 : _dpr;
  view.devicePixelRatio = ratio;
  view.physicalSize = compact ? const Size(720, 1520) : const Size(1080, 2400);
  view.padding = view.viewPadding = FakeViewPadding(
    top: ratio * 24,
    bottom: ratio * 24,
  );
  addTearDown(view.reset);
  final key = GlobalKey();
  await tester.pumpWidget(
    RepaintBoundary(
      key: key,
      child: DefaultAssetBundle(
        bundle: _reviewAssets,
        child: ReviewApp(
          dark: dark,
          fontFamily: _font.isEmpty ? null : 'ReviewSC',
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return key;
}

Future<void> _precacheImages(WidgetTester tester, String name) async {
  // 联系人和黑名单用 CircleAvatar 的装饰图，遍历 RawImage 无法覆盖。
  final images = [
    ...find.byType(Image).evaluate(),
    ...find.byType(CircleAvatar).evaluate(),
  ];
  await tester.runAsync(() async {
    for (final element in images) {
      final widget = element.widget;
      final providers = <ImageProvider>[
        if (widget is Image) widget.image,
        if (widget is CircleAvatar) ...[
          ?widget.backgroundImage,
          ?widget.foregroundImage,
        ],
      ];
      for (final provider in providers) {
        Object? error;
        await precacheImage(provider, element, onError: (e, _) => error = e);
        expect(error, isNull, reason: '$name $provider');
      }
    }
  });
  expect(tester.takeException(), isNull);
  await tester.pumpAndSettle();
  for (final image in tester.widgetList<RawImage>(find.byType(RawImage))) {
    expect(image.image, isNotNull, reason: name);
  }
}

Future<void> _openStickers(WidgetTester tester) async {
  final button = _key('chat-stickers');
  expect(tester.widget<IconButton>(button).tooltip, '表情');
  await _tap(tester, button);
  expect(
    find.descendant(of: find.byType(BottomSheet), matching: find.text('表情')),
    findsOneWidget,
  );
}

Future<void> _sendFlower(WidgetTester tester) async {
  await _openStickers(tester);
  // 表情的点击区域取决于素材高度，首次解码完成后才能点击。
  await _precacheImages(tester, '表情');
  await _tap(tester, _key('sticker-flower').hitTestable());
}

Future<void> _save(WidgetTester tester, GlobalKey key, String name) async {
  expect(tester.takeException(), isNull);
  if (_output.isEmpty) return;
  // 仅显式导出时写新文件，不覆盖前次的审阅图。
  expect(_font, isNotEmpty);
  await _precacheImages(tester, name);
  // AppBottomNav 给数字单独指定了不含字体的样式。在测试引擎中缺省字体
  // 是实心方块 Ahem；仅在审图排版时补齐字族，保留实际数字、大小和颜色。
  final badges = find.descendant(
    of: find.byType(AppBottomNav),
    matching: find.textContaining(RegExp(r'^\d+\+?$')),
  );
  for (final paragraph in tester.renderObjectList<RenderParagraph>(badges)) {
    final span = paragraph.text as TextSpan;
    if (span.style?.fontFamily == null) {
      paragraph.text = TextSpan(
        text: span.text,
        style: span.style!.copyWith(fontFamily: 'ReviewSC'),
      );
    }
  }
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final file = File('$_output/$name.png');
    await file.parent.create(recursive: true);
    await file.create(exclusive: true);
    final image = await boundary.toImage(pixelRatio: _dpr);
    try {
      final bytes = await image.toByteData(format: ImageByteFormat.png);
      await file.writeAsBytes(bytes!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
  expect(tester.takeException(), isNull);
}

// 只在显式导出时逐条演示，每条流程从全新的合成邮箱开始。
void _exportFlows(bool dark, String mode) {
  void flow(String title, Future<void> Function(WidgetTester, _Shot) steps) {
    testWidgets('导出 $title $mode', (tester) async {
      final key = await _start(tester, dark: dark);
      await steps(tester, (id) => _save(tester, key, '$id-$mode'));
    });
  }

  flow(
    '横滑最近会话至末尾',
    (tester, shot) => _recentEnd(tester, PointerDeviceKind.touch, shot),
  );
  flow('回复顶栏菜单', (tester, shot) => _noticeActions(tester, 'reply', '回复', shot));
  flow(
    '通知一键已读',
    (tester, shot) => _noticeActions(tester, 'moderation', '通知', shot),
  );
  flow('拉取历史对话与清空聊天', _chatHistory);

  flow('首页提醒、刷新和一键已读', (tester, shot) async {
    final bell = _key('inbox-bell');
    await _tap(tester, bell);
    await _tap(tester, _key('notify-switch'));
    await _back(tester);
    expect(
      find.descendant(
        of: bell,
        matching: find.byIcon(Icons.notifications_off_outlined),
      ),
      findsOneWidget,
    );
    expect(
      tester.widget<ReviewInbox>(find.byType(ReviewInbox)).notify,
      isFalse,
    );
    await shot('quiet');
    await _tap(tester, bell);
    await _tap(tester, _key('notify-switch'));
    await _back(tester);

    await _tap(tester, _key('inbox-more'));
    await _tap(tester, find.text('刷新消息'));
    final hint = find.text('离线预览 · 没有新消息');
    expect(hint, findsOneWidget);
    await shot('refresh');
    expect(hint, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    await _tap(tester, _key('read-all'));
    await _tap(tester, find.text('标为已读'));
    expect(tester.widget<IconButton>(_key('read-all')).onPressed, isNull);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount,
      0,
    );
    await shot('cleared');
  });

  flow('消息列表到底', (tester, shot) async {
    final more = _key('inbox-more');
    final header = tester.getCenter(more);
    await tester.drag(_key('thread-雨停以后'), const Offset(0, -700));
    await tester.pumpAndSettle();
    expect(tester.getCenter(more), header);
    expect(_key('thread-北门书摊').hitTestable(), findsOneWidget);
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
    expect(scroll.position.extentAfter, 0);
    await shot('scrolled');
  });

  flow('搜索消息和按用户 ID 发起私信', (tester, shot) async {
    final input = find.byType(TextField);
    await _tap(tester, _key('inbox-more'));
    await _tap(tester, find.text('搜索消息'));
    expect(find.text('搜索已有会话的昵称或最新消息'), findsOneWidget);
    await shot('search');
    await tester.enterText(input, '晚霞');
    await tester.pumpAndSettle();
    expect(find.text('你拍的晚霞好像一杯橘子汽水！'), findsOneWidget);
    expect(find.byType(CircleAvatar), findsOneWidget);
    await shot('search-match');
    await tester.enterText(input, '流星雨');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的会话'), findsOneWidget);
    await shot('search-empty');
    await _back(tester);

    await _openDm(tester);
    expect(_key('dm-recent-10086'), findsOneWidget);
    await shot('compose');
    await _enterId(tester, '52199');
    await _done(tester);
    expect(find.text('未找到该用户，请核对 ID'), findsOneWidget);
    await shot('compose-missing');
    await _enterId(tester, '52008');
    _expectCard(tester, '林间', 52008);
    await shot('compose-match');
    await _tap(tester, _key('dm-start'));
    expect(find.text('发条消息，打个招呼吧'), findsOneWidget);
    await shot('compose-empty-chat');
    await _sendGreeting(tester);
    await shot('compose-sent');
    await _back(tester);
    expect(
      find.descendant(of: _key('thread-林间'), matching: find.text(_greeting)),
      findsOneWidget,
    );
    await shot('compose-inbox');
  });

  flow('通知列表、定位原帖与已读变化', (tester, shot) async {
    await _tap(tester, find.text('回复'));
    _expectReplies(unread: 2);
    await _openPost(tester, 0);
    await shot('reply-detail');
    await _back(tester);
    _expectReplies(unread: 1);
    await shot('replies-partial');
    await _openPost(tester, 1);
    await _back(tester);
    _expectReplies(unread: 0);
    await shot('replies-read');
    await _back(tester);

    for (final (id, entry) in [
      ('announcement', find.text('公告')),
      ('moderation', find.text('通知')),
      ('security', _key('group-security')),
    ]) {
      await _tap(tester, entry);
      final first = _key('notice-$id-0');
      expect(first, findsOneWidget);
      await shot(id);
      await _tap(tester, first);
      expect(find.byType(SelectableText), findsOneWidget);
      await shot('$id-detail');
      await _back(tester);
      await _back(tester);
    }
  });

  flow('删除回复通知与空态', _deleteReplies);
  flow('快捷回复与原帖回看', (tester, shot) async {
    await _tap(tester, find.text('回复'));
    await _quickReply(tester, shot);
  });
  flow('登录后收到新公告并查看', _newAnnouncement);

  flow('回复消息请求并转入常规会话', (tester, shot) async {
    final requests = _key('group-request');
    final stickers = _key('chat-stickers');
    for (final (person, answer) in const [
      ('风筝线', '还有名额，周六下午三点在东操场集合。'),
      ('山雀', '就在东门旁边，穿过小桥就到了。'),
    ]) {
      await _tap(tester, requests);
      await _tap(tester, _key('request-$person'));
      expect(find.text('回复后将进入正常会话'), findsOneWidget);
      expect(tester.widget<IconButton>(stickers).onPressed, isNull);
      if (person == '风筝线') await shot('pending');
      await tester.enterText(_key('chat-input'), answer);
      await tester.pump();
      await _tap(tester, _key('chat-send'));
      expect(find.text(answer), findsOneWidget);
      expect(find.text('回复后将进入正常会话'), findsNothing);
      expect(tester.widget<IconButton>(stickers).onPressed, isNotNull);
      if (person == '风筝线') await shot('accepted');
      await _back(tester);
      expect(_key('thread-$person').hitTestable(), findsOneWidget);
      if (person == '风筝线') await shot('promoted');
    }
    await _tap(tester, requests);
    expect(find.text('暂无消息请求'), findsOneWidget);
    await shot('requests-empty');
  });

  flow('短对话、草稿、文字和表情', (tester, shot) async {
    await _tap(tester, _key('thread-咸柠七'));
    expect(find.text('你拍的晚霞好像一杯橘子汽水！'), findsOneWidget);
    await shot('short-chat');
    await _back(tester);
    await _tap(tester, _key('thread-南风'));
    final input = _key('chat-input');
    final send = _key('chat-send');
    final height = tester.getSize(input).height;
    const draft = '好呀，我会带上相机。\n看完影展一起去吃碗面吧？';
    await tester.enterText(input, draft);
    await tester.pumpAndSettle();
    expect(tester.getSize(input).height, greaterThan(height));
    expect(tester.widget<FilledButton>(send).onPressed, isNotNull);
    await shot('draft');
    await _tap(tester, send);
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
    expect(find.text(draft), findsOneWidget);
    await shot('sent');
    await _sendFlower(tester);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.semanticLabel == '[表情]'),
      findsOneWidget,
    );
    await shot('sticker-sent');
    await _back(tester);
    expect(
      find.descendant(of: _key('thread-南风'), matching: find.text('[表情]')),
      findsOneWidget,
    );
    await shot('sticker-summary');
  });

  flow('会话免打扰与黑名单', (tester, shot) async {
    await _tap(tester, _key('thread-南风'));
    await _tap(tester, _key('chat-settings'));
    final mute = _key('chat-mute');
    final block = _key('chat-block');
    expect(tester.widget<Switch>(_key('chat-pin')).value, isFalse);
    expect(tester.widget<Switch>(mute).value, isFalse);
    await shot('thread-default');
    await _tap(tester, mute);
    expect(tester.widget<Switch>(mute).value, isTrue);
    await shot('muted');
    await _tap(tester, block);
    expect(find.text('加入黑名单？'), findsOneWidget);
    await shot('block-confirm');
    await _tap(tester, find.text('加入'));
    expect(tester.widget<Switch>(block).value, isTrue);
    expect(find.text('已加入黑名单'), findsOneWidget);
    await shot('blocked-settings');
    await _back(tester);
    expect(tester.widget<TextField>(_key('chat-input')).enabled, isFalse);
    expect(find.text('已加入黑名单，暂时无法发送私信'), findsOneWidget);
    await shot('blocked-chat');
    await _back(tester);
    await _openDm(tester);
    await _enterId(tester, '10086');
    _expectCard(tester, '南风', 10086, blocked: true);
    await shot('compose-blocked');
    await _back(tester);

    await _tap(tester, _key('inbox-bell'));
    await tester.ensureVisible(_key('blocked-list'));
    await _tap(tester, _key('blocked-list'));
    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(find.text('南风'), findsOneWidget);
    await shot('blocked-list');
    await _tap(tester, find.text('南风'));
    await _tap(tester, block);
    expect(find.text('移出黑名单？'), findsOneWidget);
    await shot('unblock-confirm');
    await _tap(tester, find.text('移出'));
    await _back(tester);
    expect(find.text('黑名单里还没有人'), findsOneWidget);
    await shot('blocked-empty');
  });

  flow('通知内容、消息请求规则与分类提醒', (tester, shot) async {
    ReviewSettingRow setting(String name) => tester.widget<ReviewSettingRow>(
      find.widgetWithText(ReviewSettingRow, name),
    );
    await _tap(tester, _key('inbox-bell'));
    await _tap(tester, find.text('私信通知内容'));
    expect(find.text('显示昵称和内容'), findsOneWidget);
    await shot('preview-options');
    await _back(tester);
    expect(setting('消息请求').status, '接收');
    await _tap(tester, find.text('消息请求'));
    _expectRequestOptions('接收');
    await shot('stranger-options');
    await _tap(tester, find.text('不接收'));
    expect(setting('消息请求').status, '不接收');
    expect(setting('消息请求提醒').onTap, isNull);
    await shot('stranger-denied');

    await _tap(tester, find.text('消息请求'));
    _expectRequestOptions('不接收');
    await _tap(tester, find.text('接收'));
    expect(setting('消息请求').status, '接收');
    await _tap(tester, find.text('私信提醒'));
    expect(setting('私信提醒').checked, isFalse);
    expect(setting('私信通知内容').onTap, isNull);
    expect(setting('消息请求提醒').onTap, isNull);
    expect(setting('消息请求').onTap, isNotNull);
    await shot('direct-off');
    await _tap(tester, find.text('私信提醒'));
    await _tap(tester, find.text('私信通知内容'));
    await _tap(tester, find.text('显示昵称和内容'));
    for (final (name, value) in const [
      ('声音', false),
      ('振动', true),
      ('帖子回复', false),
      ('公告', false),
      ('消息请求提醒', true),
    ]) {
      await _tap(tester, find.text(name));
      expect(setting(name).checked, value);
    }
    await shot('custom-alerts');
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  if (_font.isNotEmpty) {
    setUpAll(() async {
      final typeface = File(_font).readAsBytes().then(ByteData.sublistView);
      await (FontLoader('ReviewSC')..addFont(typeface)).load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    if (_output.isNotEmpty) _exportFlows(dark, mode);
    for (final compact in [false, true]) {
      testWidgets('消息四页与菜单 ${compact ? 360 : 411.43} dp $mode', (tester) async {
        final key = await _start(tester, dark: dark, compact: compact);
        Future<void> shot(String name) async {
          expect(tester.takeException(), isNull);
          if (!compact) await _save(tester, key, '$name-$mode');
        }

        await _tap(tester, _key('inbox-bell'));
        await shot('notifications');
        await _tap(tester, _key('notify-switch'));
        expect(tester.widget<Switch>(_key('notify-switch')).value, isFalse);
        expect(
          tester
              .widgetList<Switch>(find.byType(Switch))
              .skip(1)
              .every((s) => s.onChanged == null),
          isTrue,
        );
        await shot('paused');
        await _back(tester);
        expect(
          tester.widget<ReviewInbox>(find.byType(ReviewInbox)).notify,
          isFalse,
        );
        expect(
          find.descendant(
            of: _key('inbox-bell'),
            matching: find.byIcon(Icons.notifications_off_outlined),
          ),
          findsOneWidget,
        );
        await _tap(tester, _key('inbox-more'));
        await _tap(tester, find.text('消息设置'));
        expect(tester.widget<Switch>(_key('notify-switch')).value, isFalse);
        await _tap(tester, _key('notify-switch'));
        await _back(tester);
        expect(
          tester.widget<ReviewInbox>(find.byType(ReviewInbox)).notify,
          isTrue,
        );
        expect(
          find.descendant(
            of: _key('inbox-bell'),
            matching: find.byIcon(Icons.notifications_rounded),
          ),
          findsOneWidget,
        );
        expect(
          tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount,
          5,
        );
        final first = _key('group-request');
        expect(tester.getTopLeft(first).dy - 24, closeTo(147, .1));
        expect(tester.getSize(first).height, closeTo(71, .1));
        expect(tester.getCenter(_key('inbox-more')).dy - 24, closeTo(22, .1));
        _expectMore('inbox-more');
        await shot('inbox');
        await _tap(tester, _key('group-request'));
        await shot('requests');
        await _back(tester);
        await _tap(tester, find.text('回复'));
        _expectReplies(unread: 2);
        await shot('replies');
        await _back(tester);
        await _tap(tester, _key('inbox-more'));
        expect(
          tester.getCenter(find.text('发起私信')).dy -
              tester.getCenter(find.text('消息设置')).dy,
          closeTo(52, .1),
        );
        await shot('menu');
        await tester.tapAt(const Offset(140, 45));
        await tester.pumpAndSettle();
        expect(find.text('发起私信'), findsNothing);
        await _tap(tester, _key('read-all'));
        await shot('confirm');
        await _tap(tester, find.text('取消'));
        await _tap(tester, _key('thread-南风'));
        expect(find.text('那就六点半，图书馆门口见。'), findsOneWidget);
        _expectMore('chat-settings');
        await shot('chat');
        await _openStickers(tester);
        await shot('stickers');
        await _back(tester);
        await _tap(tester, _key('chat-settings'));
        await _tap(tester, _key('chat-pin'));
        await shot('thread');
        await _back(tester);
        await _back(tester);
        expect(
          tester.getTopLeft(_key('thread-南风')).dy,
          lessThan(tester.getTopLeft(first).dy),
        );
        expect(
          tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount,
          4,
        );
        await shot('pinned');
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('启动即为消息，其他底栏标签只提示范围，换肤保留路由、草稿与未读', (tester) async {
    await _start(tester);
    final nav = find.byType(AppBottomNav);
    final inbox = find.byType(ReviewInbox);
    expect(tester.widget<AppBottomNav>(nav).currentIndex, 2);
    final mailbox = tester.widget<ReviewInbox>(inbox).mailbox;
    for (final label in ['广场', '收藏', '我的']) {
      await _tap(tester, find.descendant(of: nav, matching: find.text(label)));
      expect(find.text('本次仅预览消息模块'), findsOneWidget);
      expect(tester.widget<ReviewInbox>(inbox).mailbox, same(mailbox));
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }
    expect(tester.widget<AppBottomNav>(nav).currentIndex, 2);

    Future<void> toggleTheme() => _shortcut(tester, LogicalKeyboardKey.keyD);

    expect(Theme.of(tester.element(inbox)).brightness, Brightness.light);
    await _tap(tester, _key('thread-南风'));
    final input = _key('chat-input');
    await tester.enterText(input, '先留一条草稿');
    await toggleTheme();
    expect(Theme.of(tester.element(input)).brightness, Brightness.dark);
    expect(tester.widget<TextField>(input).controller!.text, '先留一条草稿');
    await _back(tester);
    expect(tester.widget<AppBottomNav>(nav).unreadCount, 4);
    await toggleTheme();
    expect(Theme.of(tester.element(inbox)).brightness, Brightness.light);
    expect(tester.widget<ReviewInbox>(inbox).mailbox, same(mailbox));
    expect(tester.widget<AppBottomNav>(nav).unreadCount, 4);
  });

  testWidgets('底栏＋和菜单都打开私信弹层，空输入可从最近普通会话续聊', (tester) async {
    await _start(tester);
    for (final fromMenu in [false, true]) {
      await _openDm(tester, fromMenu: fromMenu);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_key('dm-card'), findsNothing);
      expect(_key('dm-start'), findsNothing);
      expect(_key('dm-recent-10086'), findsOneWidget);
      expect(_key('dm-recent-10247'), findsOneWidget);
      expect(_key('dm-recent-31807'), findsNothing);
      expect(_key('dm-recent-52008'), findsNothing);
      if (!fromMenu) await _back(tester);
    }
    await _tap(tester, _key('dm-recent-10086'));
    expect(_key('dm-id'), findsNothing);
    expect(_key('chat-input'), findsOneWidget);
    expect(find.text('那就六点半，图书馆门口见。'), findsOneWidget);
  });

  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('360 dp 最近会话 ${kind.name} 拖到最尾，点击才进入北门书摊', (tester) async {
      await _start(tester, compact: true);
      await _recentEnd(tester, kind);
    });
  }

  testWidgets('鼠标竖向滚轮连续横移最近会话，反向回滚不误选', (tester) async {
    await _start(tester, compact: true, dark: true);
    await _openDm(tester, fromMenu: true);
    final position = _recentPosition(tester);
    final point = tester.getCenter(_key('dm-recent-12501'));
    Future<void> wheel(double dy) => tester.sendEventToBinding(
      PointerScrollEvent(
        kind: PointerDeviceKind.mouse,
        position: point,
        scrollDelta: Offset(0, dy),
      ),
    );
    await wheel(90);
    await wheel(90);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(180, .1));
    _expectRecentSheet(tester);
    await wheel(-90);
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(90, .1));
    _expectRecentSheet(tester);
    await wheel(-180);
    await tester.pumpAndSettle();
    expect(position.extentBefore, 0);
    _expectRecentSheet(tester);
    await _tap(tester, _key('dm-recent-10086'));
    expect(find.text('那就六点半，图书馆门口见。'), findsOneWidget);
  });

  testWidgets('最近会话过滤黑名单、待回复请求和未联系用户，短列表不提示横滑', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    // 仅保留一个可选会话，所有未屏蔽请求和新联系人仍保留在样本中。
    for (final thread in mailbox.recent.skip(1)) {
      thread.blocked = true;
    }
    await _openDm(tester);
    expect(_recentPosition(tester).extentAfter, 0);
    expect(find.text('左右滑动查看更多'), findsNothing);
    expect(_key('dm-recent-10086').hitTestable(), findsOneWidget);
    expect(
      tester.widget<ListView>(_key('dm-recent-list')).semanticChildCount,
      1,
    );
    for (final id in [10247, 31807, 36021, 52008]) {
      expect(_key('dm-recent-$id'), findsNothing);
    }
  });

  testWidgets('仅完整数字 ID 匹配，键盘完成不发起私信，修改或清空即撤销卡片', (tester) async {
    await _start(tester);
    await _openDm(tester);
    final recent = _key('dm-recent-10086');
    void noMatch() {
      expect(_key('dm-card'), findsNothing);
      expect(_key('dm-start'), findsNothing);
    }

    for (final invalid in ['林间', '52a008', '-52008', '52\n008']) {
      await _enterId(tester, invalid);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        isEmpty,
      );
      noMatch();
    }
    for (final id in ['0', '2147483648', '5200']) {
      await _enterId(tester, id);
      noMatch();
    }
    expect(recent, findsNothing);
    for (final invalid in ['52a008', '52\n008']) {
      await _enterId(tester, '52008');
      _expectCard(tester, '林间', 52008);
      await _enterId(tester, invalid);
      noMatch();
    }
    await _enterId(tester, '52008');
    _expectCard(tester, '林间', 52008);
    expect(recent, findsNothing);
    final input = _key('dm-id');
    final fill = tester.widget<TextField>(input).decoration!.fillColor;
    await _shortcut(tester, LogicalKeyboardKey.keyD);
    expect(Theme.of(tester.element(input)).brightness, Brightness.dark);
    expect(tester.widget<TextField>(input).decoration!.fillColor, isNot(fill));
    expect(tester.widget<TextField>(input).controller!.text, '52008');
    _expectCard(tester, '林间', 52008);
    await _done(tester);
    _expectCard(tester, '林间', 52008);
    expect(_key('chat-input'), findsNothing);

    await _enterId(tester, '52199');
    noMatch();
    await _done(tester);
    expect(find.text('未找到该用户，请核对 ID'), findsOneWidget);
    await _enterId(tester, '10001');
    await _done(tester);
    noMatch();
    expect(find.text('不能给自己发私信'), findsOneWidget);
    await _enterId(tester, '10086');
    _expectCard(tester, '南风', 10086);
    expect(find.text('不能给自己发私信'), findsNothing);
    await _tap(tester, _key('dm-clear'));
    noMatch();
    expect(recent, findsOneWidget);
  });

  testWidgets('新联系人发出首条消息才进入主页，再次匹配复用同一会话', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    final row = _key('thread-林间');
    Future<void> openChat() async {
      await _openDm(tester);
      await _enterId(tester, '52008');
      await _tap(tester, _key('dm-start'));
    }

    expect(row, findsNothing);
    await openChat();
    expect(find.text('发条消息，打个招呼吧'), findsOneWidget);
    await _tap(tester, _key('chat-settings'));
    _expectChatActions(tester, history: false, clear: false);
    expect(find.text('暂无聊天记录'), findsOneWidget);
    await _back(tester);
    await _back(tester);
    expect(row, findsNothing);
    expect(mailbox.recent, isNot(contains(mailbox.byId(52008))));
    await openChat();
    await _sendGreeting(tester);
    await _back(tester);
    expect(
      find.descendant(of: row, matching: find.text(_greeting)),
      findsOneWidget,
    );
    await openChat();
    expect(find.text(_greeting), findsOneWidget);
    await _tap(tester, _key('chat-settings'));
    _expectChatActions(tester, history: false, clear: true);
    await _clearChat(tester);
    expect(find.text('发条消息，打个招呼吧'), findsNothing);
    await _restoreClearedChat(tester);
    expect(_chatMessages(tester), [_greeting]);
    await _back(tester);
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text(_greeting)),
      findsOneWidget,
    );
  });

  testWidgets('360 dp 深色键盘上方可点发私信进入已有会话', (tester) async {
    await _start(tester, compact: true, dark: true);
    await _openDm(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 580);
    tester.view.padding = const FakeViewPadding(top: 48);
    await _enterId(tester, '10247');
    _expectCard(tester, '咸柠七', 10247);
    final start = _key('dm-start');
    expect(tester.getBottomLeft(start).dy, lessThanOrEqualTo(760 - 290));
    await _tap(tester, start.hitTestable());
    expect(_key('chat-input'), findsOneWidget);
    expect(find.text('你拍的晚霞好像一杯橘子汽水！'), findsOneWidget);
  });

  testWidgets('暂停提醒保留私信偏好，消息请求接收规则独立生效', (tester) async {
    await _start(tester, compact: true, dark: true);
    await _tap(tester, _key('inbox-bell'));
    Future<void> select(String label, String choice) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await _tap(tester, find.text(label));
      if (label == '消息请求') {
        _expectRequestOptions(choice == '不接收' ? '接收' : '不接收');
      }
      await _tap(tester, find.text(choice).last);
    }

    await select('私信通知内容', '显示昵称和内容');
    await tester.ensureVisible(_key('notify-switch'));
    await tester.pumpAndSettle();
    await _tap(tester, _key('notify-switch').hitTestable());
    expect(tester.widget<Switch>(_key('notify-switch')).value, isFalse);
    await select('消息请求', '不接收');
    await _back(tester);
    await _tap(tester, _key('inbox-more'));
    await _tap(tester, find.text('消息设置'));
    await _tap(tester, _key('notify-switch'));
    await tester.ensureVisible(find.text('消息请求提醒'));
    await tester.pumpAndSettle();
    expect(find.text('显示昵称和内容'), findsOneWidget);
    expect(find.text('不接收'), findsOneWidget);
    Switch requests() => tester.widgetList<Switch>(find.byType(Switch)).last;
    expect(requests().onChanged, isNull);
    await select('消息请求', '接收');
    expect(requests().onChanged, isNotNull);
    await _tap(tester, find.text('消息请求提醒'));
    expect(requests().value, isTrue);
  });

  testWidgets('360 dp 历史前插去重、取消和确认清空、保留设置与重新发送，联系人各自独立', (tester) async {
    await _start(tester, compact: true, dark: true);
    await _chatHistory(tester);
  });

  testWidgets('未拉取就清空，重进仍为空，主动拉取后完整恢复 3 条历史和 10 条近期消息', (tester) async {
    await _start(tester);
    final row = _key('thread-南风');
    final settings = _key('chat-settings');
    await _tap(tester, row);
    final recent = _chatMessages(tester);
    expect(recent, hasLength(10));
    final complete = [..._earlierSouth, ...recent];
    await _tap(tester, settings);
    _expectChatActions(tester, history: true, clear: true);
    await _clearChat(tester);
    await _back(tester);
    expect(
      tester.widget<DmConversationTile>(row).conversation['last_message'],
      isNull,
    );
    await _tap(tester, row);
    expect(find.text('暂无聊天记录'), findsOneWidget);
    expect(_chatMessages(tester), isEmpty);

    await _restoreClearedChat(tester);
    expect(find.text(complete.first).hitTestable(), findsOneWidget);
    expect(_chatMessages(tester), complete);
    await _tap(tester, settings);
    _expectChatActions(tester, history: false, clear: true);
    await _tap(tester, _key('chat-history'));
    await _back(tester);
    expect(_chatMessages(tester), complete);
    await _back(tester);
    expect(
      find.descendant(of: row, matching: find.text(recent.last)),
      findsOneWidget,
    );
  });

  testWidgets('连续清空再发送相同文字和表情，拉取保留每一条且顺序不变', (tester) async {
    await _start(tester);
    final thread = _mailbox(tester).byId(12501)!;
    final settings = _key('chat-settings');
    await _tap(tester, _key('thread-周末放映室'));
    final expected = ['周末露天放映可以带吉他去吗？', thread.preview];
    for (var i = 0; i < 2; i++) {
      await _tap(tester, settings);
      _expectChatActions(tester, history: true, clear: true);
      await _clearChat(tester);
      await _sendGreeting(tester);
      await _sendFlower(tester);
      expect(_chatMessages(tester), [_greeting, '[表情]']);
      expected.addAll([_greeting, '[表情]']);
    }
    await _tap(tester, settings);
    await _tap(tester, _key('chat-history'));
    expect(_chatMessages(tester), expected);
    expect(thread.preview, '[表情]');
    await _tap(tester, settings);
    _expectChatActions(tester, history: false, clear: true);
    await _tap(tester, _key('chat-history'));
    await _back(tester);
    expect(_chatMessages(tester), expected);
  });

  testWidgets('清空和重拉不代替回复，已接受的请求也不退回待回复', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    final person = mailbox.byId(31807)!;
    final message = person.preview;
    final requests = _key('group-request');
    final request = _key('request-风筝线');
    void expectRequest({required bool pending}) {
      final stickers = tester.widget<IconButton>(_key('chat-stickers'));
      expect(stickers.tooltip, pending ? '回复后可发送表情' : '表情');
      expect(stickers.onPressed, pending ? isNull : isNotNull);
      expect(find.text('回复后将进入正常会话'), pending ? findsOneWidget : findsNothing);
      expect(
        mailbox.requests,
        pending ? contains(person) : isNot(contains(person)),
      );
      expect(
        mailbox.recent,
        pending ? isNot(contains(person)) : contains(person),
      );
    }

    for (final pending in [true, false]) {
      await _tap(tester, requests);
      await _tap(tester, request);
      if (!pending) await _sendGreeting(tester);
      final expected = [message, if (!pending) _greeting];
      expect(_chatMessages(tester), expected);
      await _tap(tester, _key('chat-settings'));
      _expectChatActions(tester, history: false, clear: true);
      await _clearChat(tester);
      expectRequest(pending: pending);
      await _restoreClearedChat(tester);
      expectRequest(pending: pending);
      expect(_chatMessages(tester), expected);
      expect(person.preview, expected.last);
      expect(person.unread, 0);
      await _back(tester);
      expect(_key('thread-风筝线'), pending ? findsNothing : findsOneWidget);
    }
    await _tap(tester, requests);
    expect(request, findsNothing);
    expect(_key('request-山雀'), findsOneWidget);
  });

  testWidgets('发送与键盘避让，免打扰、拉黑与不同联系人互不串线', (tester) async {
    await _start(tester, compact: true);
    await _tap(tester, _key('thread-南风'));
    final input = _key('chat-input');
    tester.view.viewInsets = const FakeViewPadding(bottom: 580);
    tester.view.padding = const FakeViewPadding(top: 48);
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(input).dy, lessThan(760 - 290));
    await tester.enterText(input, '    ');
    await tester.pump();
    expect(tester.widget<FilledButton>(_key('chat-send')).onPressed, isNull);
    await tester.enterText(input, '  到啦，在东门。  ');
    await tester.pump();
    await _tap(tester, _key('chat-send'));
    expect(find.text('到啦，在东门。'), findsOneWidget);
    tester.view.resetViewInsets();
    tester.view.padding = tester.view.viewPadding;
    await tester.pumpAndSettle();
    await _tap(tester, _key('chat-settings'));
    await _tap(tester, _key('chat-mute'));
    await _tap(tester, _key('chat-block'));
    await _tap(tester, find.text('取消'));
    expect(find.text('加入黑名单'), findsOneWidget);
    await _tap(tester, _key('chat-block'));
    await _tap(tester, find.text('加入'));
    await _back(tester);
    expect(tester.widget<TextField>(input).enabled, isFalse);
    await _tap(tester, _key('chat-settings'));
    await _tap(tester, _key('chat-block'));
    await _tap(tester, find.text('移出'));
    await _back(tester);
    await _back(tester);
    final row = tester.widget<DmConversationTile>(_key('thread-南风'));
    expect(row.conversation['muted'], isTrue);
    expect(row.conversation['unread_count'], 0);
    expect(find.text('到啦，在东门。'), findsOneWidget);
    await _tap(tester, _key('thread-咸柠七'));
    expect(find.text('到啦，在东门。'), findsNothing);
    expect(find.text('你拍的晚霞好像一杯橘子汽水！'), findsOneWidget);
    await _back(tester);
    await _tap(tester, _key('thread-南风'));
    expect(find.text('到啦，在东门。'), findsOneWidget);
  });

  testWidgets('消息请求只在进入会话后清未读，回复后转为普通会话，空列表保留入口', (tester) async {
    await _start(tester, compact: true);
    final group = _key('group-request');
    int requestCount() =>
        tester.widget<DmConversationTile>(group).conversation['unread_count']
            as int;
    int unread() =>
        tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount;
    expect(requestCount(), 1);
    expect(unread(), 5);
    await _tap(tester, group);
    expect(_key('request-风筝线'), findsOneWidget);
    await _tap(tester, _key('request-山雀'));
    expect(find.text('回复后将进入正常会话'), findsOneWidget);
    await _back(tester);
    expect(requestCount(), 1);
    await _tap(tester, group);
    await _tap(tester, _key('request-风筝线'));
    expect(tester.widget<IconButton>(_key('chat-stickers')).onPressed, isNull);
    await _back(tester);
    expect(requestCount(), 0);
    expect(unread(), 5);
    expect(_key('thread-风筝线'), findsNothing);
    for (final name in ['风筝线', '山雀']) {
      await _tap(tester, group);
      await _tap(tester, _key('request-$name'));
      await tester.enterText(_key('chat-input'), '你好，$name！');
      await tester.pump();
      await _tap(tester, _key('chat-send'));
      expect(find.text('回复后将进入正常会话'), findsNothing);
      expect(
        tester.widget<IconButton>(_key('chat-stickers')).onPressed,
        isNotNull,
      );
      await _back(tester);
      expect(_key('thread-$name'), findsOneWidget);
      expect(find.text('你好，$name！'), findsOneWidget);
      expect(unread(), 5);
    }
    expect(find.text('在这里查看收到的消息请求'), findsOneWidget);
    await _tap(tester, group);
    expect(find.text('暂无消息请求'), findsOneWidget);
  });

  for (final (id, label, _) in _categories) {
    testWidgets('$label顶栏设置与主页共用，返回原分类后一键已读只清当前未读', (tester) async {
      await _start(tester, compact: true);
      await _noticeActions(tester, id, label);
    });
  }

  testWidgets('匿名和署名回复分别定位原帖，按条清未读且重复打开不重复扣数', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    final nav = find.byType(AppBottomNav);
    expect(tester.widget<AppBottomNav>(nav).unreadCount, 5);
    await _tap(tester, find.text('回复'));
    _expectReplies(unread: 2);
    expect(mailbox.counts['reply'], 2);
    for (final (visit, i) in [0, 0, 1].indexed) {
      await _openPost(tester, i);
      expect(mailbox.counts['reply'], 1 - i);
      expect(tester.widget<AppBottomNav>(nav).unreadCount, 4 - i);
      if (visit == 0) {
        await tester.tapAt(tester.getCenter(nav));
        await tester.pumpAndSettle();
        expect(find.text('广场＋用于发帖，离线预览不发布'), findsOneWidget);
        expect(_key('dm-id'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      await _back(tester);
      _expectReplies(unread: 1 - i);
      expect(mailbox.unread, 4 - i);
    }
    await _back(tester);
    expect(mailbox.unread, 3);
    for (final (entry, category) in [
      (find.text('公告'), 'announcement'),
      (_key('group-security'), 'security'),
      (find.text('通知'), 'moderation'),
    ]) {
      await _tap(tester, entry);
      await _tap(tester, _key('notice-$category-0'));
      expect(mailbox.counts[category], 0);
      await _back(tester);
      await _back(tester);
    }
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount,
      2,
    );
  });

  testWidgets('回复更多菜单及取消不误读，确认删除逐条减未读并保留空态', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    await _tap(tester, find.text('回复'));
    final more = _key('notice-actions-reply-0');
    await _tap(tester, more);
    await _back(tester);
    _expectReplies(unread: 2);
    await _tap(tester, more);
    await _tap(tester, find.text('删除通知'));
    await _tap(tester, find.text('取消'));
    _expectReplies(unread: 2);
    expect(mailbox.unread, 5);
    await _back(tester);
    await _deleteReplies(tester);
  });

  testWidgets('快捷回复取消不误读，发送后可回到原帖看到回复', (tester) async {
    await _start(tester, compact: true, dark: true);
    final mailbox = _mailbox(tester);
    await _tap(tester, find.text('回复'));
    await _tap(tester, _key('reply-quick-0'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 580);
    tester.view.padding = const FakeViewPadding(top: 48);
    const draft = '这条先不发';
    await tester.enterText(_key('reply-input'), draft);
    await tester.pumpAndSettle();
    await _tap(tester, _key('reply-author').hitTestable());
    expect(find.text('署名：小树'), findsOneWidget);
    expect(
      tester.getBottomLeft(_key('reply-send')).dy,
      lessThanOrEqualTo(760 - 290),
    );
    await _back(tester);
    tester.view.resetViewInsets();
    tester.view.padding = tester.view.viewPadding;
    await tester.pumpAndSettle();
    expect(_key('reply-input'), findsNothing);
    expect(find.text('回复已发送'), findsNothing);
    _expectReplies(unread: 2);
    expect(mailbox.unread, 5);
    await _quickReply(tester);
    expect(find.textContaining(draft, findRichText: true), findsNothing);
    await _back(tester);
    _expectReplies(unread: 1);
    expect(mailbox.unread, 4);
  });

  testWidgets('署名快回空白不提交，首次发送只读当前通知', (tester) async {
    await _start(tester);
    final mailbox = _mailbox(tester);
    await _tap(tester, find.text('回复'));
    await _tap(tester, _key('reply-quick-0'));
    await _tap(tester, _key('reply-author'));
    await tester.enterText(_key('reply-input'), '  \n ');
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(_key('reply-send')).onPressed, isNull);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(_key('reply-input'), findsOneWidget);
    await _tap(tester, find.byTooltip('关闭'));
    expect(find.text('回复已发送'), findsNothing);
    _expectReplies(unread: 2);
    expect(mailbox.unread, 5);

    await _sendQuickReply(tester, signed: true);
    expect(mailbox.counts['reply'], 1);
    expect(mailbox.unread, 4);
    await _openPost(tester, 0);
    expect(find.text('刚刚'), findsOneWidget);
    expect(find.text(_signedAnswer).hitTestable(), findsOneWidget);
    expect(find.text('小树').hitTestable(), findsOneWidget);
    await _back(tester);
    _expectReplies(unread: 1);
    expect(mailbox.unread, 4);
  });

  testWidgets('登录后 Ctrl+N 提示新公告，保留历史公告，重复接收和已读重放均去重', (tester) async {
    await _start(tester);
    await _newAnnouncement(tester);
  });

  for (final categoryOnly in [false, true]) {
    testWidgets('关闭${categoryOnly ? '公告' : '全部'}提醒后收到新公告仍更新角标，不显示浮条', (
      tester,
    ) async {
      await _start(tester);
      await _tap(tester, _key('inbox-bell'));
      await _tap(
        tester,
        categoryOnly ? find.text('公告') : _key('notify-switch'),
      );
      await _back(tester);
      _expectAnnouncementCount(tester, 0);
      await _shortcut(tester, LogicalKeyboardKey.keyN);
      _expectAnnouncementCount(tester, 1);
      expect(find.byType(SnackBar), findsNothing);
      await _tap(tester, find.text('公告'));
      _expectAnnouncements(unread: true);
    });
  }

  testWidgets('快捷入口同滚，菜单与确认框保留位置，一键已读只清除预览', (tester) async {
    await _start(tester);
    int unread() =>
        tester.widget<AppBottomNav>(find.byType(AppBottomNav)).unreadCount;
    await _tap(tester, find.text('回复'));
    expect(find.text('帖子回复'), findsOneWidget);
    await _back(tester);
    expect(unread(), 5);
    await _tap(tester, _key('group-request'));
    await _back(tester);
    expect(unread(), 5);
    final more = _key('inbox-more');
    final row = _key('thread-铅笔头');
    final header = tester.getCenter(more);
    await tester.drag(row, const Offset(0, -195));
    await tester.pumpAndSettle();
    expect(find.text('回复').hitTestable(), findsNothing);
    expect(tester.getCenter(more), header);
    final after = tester.getCenter(row);
    await _tap(tester, more);
    await _back(tester);
    await _tap(tester, _key('read-all'));
    await _tap(tester, find.text('取消'));
    expect(tester.getCenter(row), after);
    expect(unread(), 5);
    await _tap(tester, _key('read-all'));
    await _tap(tester, find.text('标为已读'));
    expect(tester.getCenter(row), after);
    expect(unread(), 0);
    expect(_mailbox(tester).counts.values, everyElement(0));
    expect(
      _mailbox(tester).threads.map((thread) => thread.unread),
      everyElement(0),
    );
    expect(tester.widget<IconButton>(_key('read-all')).onPressed, isNull);
    expect(
      tester.widget<AppBottomNav>(find.byType(AppBottomNav)).hasUnread,
      isFalse,
    );
  });

  testWidgets('更多菜单发起私信与搜索，表情和黑名单按联系人联动', (tester) async {
    await _start(tester);
    await _tap(tester, _key('inbox-more'));
    await _tap(tester, find.text('搜索消息'));
    final search = find.byType(TextField);
    await tester.enterText(search, '林间');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的会话'), findsOneWidget);
    await tester.enterText(search, '咸柠');
    await tester.pumpAndSettle();
    expect(find.text('咸柠七'), findsOneWidget);
    await tester.enterText(search, '晚霞');
    await tester.pumpAndSettle();
    expect(find.text('南风'), findsNothing);
    await _tap(tester, find.text('咸柠七'));
    await _sendFlower(tester);
    await _tap(tester, _key('chat-settings'));
    await _tap(tester, _key('chat-block'));
    await _tap(tester, find.text('加入'));
    await _back(tester);
    await _back(tester);
    expect(find.text('[表情]'), findsOneWidget);
    expect(
      tester.getTopLeft(_key('thread-咸柠七')).dy,
      lessThan(tester.getTopLeft(_key('thread-南风')).dy),
    );
    await _openDm(tester);
    await _enterId(tester, '10247');
    _expectCard(tester, '咸柠七', 10247, blocked: true);
    await _back(tester);
    await _tap(tester, _key('inbox-bell'));
    await tester.ensureVisible(_key('blocked-list'));
    await _tap(tester, _key('blocked-list'));
    await _tap(tester, find.text('咸柠七'));
    await _tap(tester, _key('chat-block'));
    await _tap(tester, find.text('移出'));
    await _back(tester);
    expect(find.text('黑名单里还没有人'), findsOneWidget);
    await _back(tester);
    await _back(tester);
    await _openDm(tester, fromMenu: true);
    await _enterId(tester, '10247');
    _expectCard(tester, '咸柠七', 10247);
    await _tap(tester, _key('dm-start'));
    expect(tester.widget<TextField>(_key('chat-input')).enabled, isTrue);
    expect(
      find.byWidgetPredicate((w) => w is Image && w.semanticLabel == '[表情]'),
      findsOneWidget,
    );
  });
}
