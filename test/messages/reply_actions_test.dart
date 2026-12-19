import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/api/core/api_exception.dart';
import 'package:treehole/pages/messages/system_inbox_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/messages/quick_reply_sheet.dart';
import 'package:treehole/widgets/messages/reply_notice_card.dart';

const _item = <String, dynamic>{
  'id': 17,
  'category': 'reply',
  'post_id': 80426,
  'comment_id': 714,
  'is_read': false,
  'post_content': '哪里有自习室？',
  'content': '东楼还有空位。',
  'title': '不允许从旧标题取署名',
  'author_nickname': '松果',
  'is_anonymous': false,
  'user_id': 99109,
};

Finder _key(String name) => find.byKey(Key(name));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _start(
  WidgetTester tester,
  Widget home, {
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
      home: home,
    ),
  );
}

Widget _launcher(
  SendQuickReply onSend,
  List<bool> results, {
  String? displayName = '山茶',
  String? author,
}) => Scaffold(
  body: Builder(
    builder: (context) => Center(
      child: TextButton(
        onPressed: () async {
          final sent = await showQuickReply(
            context,
            content: _item['content'] as String,
            authorNickname: author,
            displayName: displayName,
            onSend: onSend,
          );
          results.add(sent);
        },
        child: const Text('打开回复'),
      ),
    ),
  ),
);

class _Inbox implements DmService {
  final page = Completer<Map<String, dynamic>>();
  final actions = <(String, Map<String, dynamic>)>[];
  @override
  int get sessionId => 37;
  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) {
    if (body != null) {
      actions.add((path, body));
      return Future.value({'success': true});
    }
    expect(path, '?category=reply');
    return page.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('只有明确的非匿名标记与公开昵称才能署名，旧提示不当作正文', () {
    expect(ReplyNotice.fromItem(_item).authorNickname, '松果');
    for (final value in [true, null, 0, 'false']) {
      expect(
        ReplyNotice.fromItem({..._item, 'is_anonymous': value}).authorNickname,
        isNull,
      );
    }
    expect(
      ReplyNotice.fromItem({..._item, 'author_nickname': '   '}).authorNickname,
      isNull,
    );
    for (final text in ['', '  ', '你的帖子收到新回复，请打开帖子查看。']) {
      final notice = ReplyNotice.fromItem({..._item, 'content': text});
      expect(notice.postId, 80426);
      expect(notice.content, isEmpty);
      expect(notice.authorNickname, isNull);
      expect(notice.canReply, isFalse);
    }
    final hidden = ReplyNotice.fromItem({..._item, 'post_id': null});
    expect(hidden.postContent, isEmpty);
    expect(hidden.content, isEmpty);
    expect(hidden.authorNickname, isNull);
    expect(hidden.canReply, isFalse);
  });

  testWidgets('缓存回复须等在线核验，不可见的通知无快回、无旧正文，仍可删除', (tester) async {
    final api = _Inbox();
    await _start(
      tester,
      SystemInboxPage(
        api: api,
        category: 'reply',
        title: '帖子回复',
        initialData: const {
          'items': [_item],
        },
        refreshOnOpen: true,
      ),
    );
    void expectHidden() {
      expect(find.textContaining('松果'), findsNothing);
      expect(find.textContaining('东楼'), findsNothing);
      expect(find.textContaining('自习室'), findsNothing);
      expect(_key('reply-quick-17'), findsNothing);
      expect(_key('notice-actions-reply-17'), findsOneWidget);
    }

    expectHidden();
    api.page.complete({
      'items': [
        {
          ..._item,
          'post_id': null,
          'comment_id': null,
          'content': '',
          'post_content': '',
        },
      ],
    });
    await tester.pumpAndSettle();
    expectHidden();
    expect(find.text('回复内容暂不可用'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await _tap(tester, _key('notice-actions-reply-17'));
    await _tap(tester, find.text('删除通知'));
    expect(find.text('仅删除本条通知，不会删除原帖和回复。'), findsOneWidget);
    await _tap(tester, find.text('取消'));
    expectHidden();
    expect(find.byType(Badge), findsOneWidget);
  });

  for (final category in ['reply', 'announcement', 'moderation']) {
    testWidgets('$category 一键已读仅提交当前分类，未加载页也能清除', (tester) async {
      final api = _Inbox();
      await _start(
        tester,
        SystemInboxPage(
          api: api,
          category: category,
          title: '通知',
          initialData: {
            'items': [
              {..._item, 'category': category, 'is_read': true},
            ],
            'unread_count': 1,
            'next_before_id': 17,
          },
        ),
      );
      final mark = _key('notice-read-all-$category');
      await _tap(tester, mark);
      expect(api.actions.single.$1, 'read-category');
      expect(api.actions.single.$2, {'category': category});
      expect(tester.widget<IconButton>(mark).onPressed, isNull);
    });
  }

  for (final dark in [false, true]) {
    testWidgets('320dp ${dark ? '深色' : '浅色'}只展示帖号数字素材和公开昵称，三个触点相互独立', (
      tester,
    ) async {
      final tapped = <String>[];
      final reply = ReplyNotice.fromItem({..._item, 'is_anonymous': dark});
      await _start(
        tester,
        Scaffold(
          body: SafeArea(
            child: ReplyNoticeCard(
              reply: reply,
              time: '今天 09:05',
              unread: true,
              onOpen: () => tapped.add('原帖'),
              onQuickReply: () => tapped.add('快捷回复'),
              onMore: () => tapped.add('更多'),
            ),
          ),
        ),
        dark: dark,
      );
      await tester.pumpAndSettle();
      expect(find.text(dark ? '有人匿名回复你的帖子' : '松果回复了你的帖子'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('99109|旧标题|用户编号|头像')), findsNothing);
      if (dark) expect(find.bySemanticsLabel(RegExp('松果')), findsNothing);
      expect(find.byType(CircleAvatar), findsNothing);
      final images = tester.widgetList<Image>(find.byType(Image));
      expect(images.map((image) => (image.image as AssetImage).assetName), [
        for (final digit in '80426'.split('')) 'assets/numbers/$digit.png',
      ]);
      expect(find.text('哪里有自习室？'), findsOneWidget);
      expect(find.text('今天 09:05'), findsOneWidget);
      await _tap(tester, _key('reply-quick-17'));
      await _tap(tester, _key('notice-actions-reply-17'));
      await _tap(tester, find.text('东楼还有空位。'));
      expect(tapped, ['快捷回复', '更多', '原帖']);
    });

    testWidgets('320dp ${dark ? '深色' : '浅色'}署名开关保留草稿与焦点，回复以本次选择发送、下次重置', (
      tester,
    ) async {
      final sent = <(String, bool)>[];
      final results = <bool>[];
      await _start(
        tester,
        _launcher(
          (text, {required isAnonymous}) async {
            sent.add((text, isAnonymous));
          },
          results,
          author: dark ? '松果' : null,
        ),
        dark: dark,
      );
      final input = _key('reply-input');
      final author = _key('reply-author');
      final send = _key('reply-send');
      await _tap(tester, find.text('打开回复'));
      expect(find.text(dark ? '回复松果' : '回复匿名留言'), findsOneWidget);
      expect(find.text('不署名'), findsOneWidget);
      await tester.enterText(input, '   \n ');
      await tester.pump();
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      expect(sent, isEmpty);
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      const draft = '  谢谢！\n晚点去看看。 ';
      await tester.enterText(input, draft);
      await tester.pumpAndSettle();
      for (final signed in [true, false, true]) {
        await _tap(tester, author.hitTestable());
        expect(find.text(signed ? '署名：山茶' : '不署名'), findsOneWidget);
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        expect(editable.controller.text, draft);
        expect(editable.focusNode.hasFocus, isTrue);
        expect(
          tester.getCenter(input).dx,
          lessThan(tester.getCenter(author).dx),
        );
        expect(
          tester.getCenter(author).dx,
          lessThan(tester.getCenter(send).dx),
        );
        for (final target in [input, author, send]) {
          expect(target.hitTestable(), findsOneWidget);
          expect(tester.getBottomLeft(target).dy, lessThanOrEqualTo(340));
        }
      }
      await tester.testTextInput.receiveAction(TextInputAction.send);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(sent, [(draft.trim(), false)]);
      expect(results, [true]);
      await _tap(tester, find.text('打开回复'));
      expect(find.text('不署名'), findsOneWidget);
      expect(find.text(draft), findsNothing);
      await tester.enterText(input, '不署名发送');
      await tester.pump();
      await _tap(tester, send);
      expect(sent.last, ('不署名发送', true));
      await _tap(tester, find.text('打开回复'));
      await _tap(tester, author);
      await tester.enterText(input, '关闭时丢弃');
      await _tap(tester, find.byTooltip('关闭'));
      expect(results, [true, true, false]);
      expect(sent, hasLength(2));
      await _tap(tester, find.text('打开回复'));
      expect(find.text('不署名'), findsOneWidget);
      expect(find.text('关闭时丢弃'), findsNothing);
      expect(tester.widget<IconButton>(send).onPressed, isNull);
      await _tap(tester, find.byTooltip('关闭'));
    });
  }

  testWidgets('发送中拒绝重复提交，失败不退出、重试成功后才确认', (tester) async {
    final gate = Completer<void>();
    final sent = <(String, bool)>[];
    final results = <bool>[];
    await _start(
      tester,
      _launcher(
        (text, {required isAnonymous}) async {
          sent.add((text, isAnonymous));
          if (sent.length == 1) await gate.future;
        },
        results,
        displayName: '',
        author: '很长的公开昵称不应挤掉关闭按钮',
      ),
    );
    await _tap(tester, find.text('打开回复'));
    final input = _key('reply-input');
    final send = _key('reply-send');
    await tester.enterText(input, '字' * 512);
    await tester.pumpAndSettle();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    expect(find.text('回复不能超过 511 个字'), findsOneWidget);
    await tester.enterText(input, '保留这份内容');
    await tester.pumpAndSettle();
    await _tap(tester, _key('reply-author'));
    expect(find.text('署名发布'), findsOneWidget);
    final submit = tester.widget<IconButton>(send).onPressed!;
    submit();
    submit();
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    expect(tester.widget<IconButton>(_key('reply-author')).onPressed, isNull);
    expect(sent, [('保留这份内容', false)]);
    await tester.binding.handlePopRoute();
    await tester.pump();
    expect(input, findsOneWidget);
    gate.completeError(const ApiException('暂时无法发送'));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法发送'), findsOneWidget);
    expect(find.text('署名发布'), findsOneWidget);
    expect(find.text('保留这份内容'), findsOneWidget);
    expect(results, isEmpty);
    await _tap(tester, send);
    expect(input, findsNothing);
    expect(results, [true]);
    expect(sent, List.filled(2, ('保留这份内容', false)));
  });
}
