import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/models/post/comment.model.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/pages/account/register_page.dart';
import 'package:treehole/pages/messages/dm_chat_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/post.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/post/post_card.dart';

// 只验证登录路由，取消导航，不在组件测试中挂载原生验证码 WebView。
class _LoginObserver extends NavigatorObserver {
  Widget? destination;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null || route is! MaterialPageRoute<bool>) return;
    destination = route.builder(navigator!.context);
    scheduleMicrotask(() => navigator!.removeRoute(route));
  }
}

class _Dm extends Fake implements DmService {
  final calls = <String>[];
  final bodies = <Map<String, dynamic>?>[];
  Completer<void>? pending;
  bool closed = false;

  @override
  int get sessionId => 7;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    calls.add(path);
    bodies.add(body);
    await pending?.future;
    return {
      'user_id': 1,
      'conversation': {
        'id': 0,
        'peer_user_id': 25,
        'peer': {'user_id': 25, 'user_display_id': '服务端署名'},
        'can_send': false,
      },
    };
  }

  @override
  void close() => closed = true;
}

const _post = Post(id: 42, title: '标题', isAnonymous: true);
const _comment = Comment(id: 81, postId: 42, author: '小树', content: '回复正文');

Widget _card({
  Post post = _post,
  List<Comment> comments = const [_comment],
  Future<DmService> Function() openDm = DmService.open,
  List<NavigatorObserver> observers = const [],
}) => MaterialApp(
  navigatorObservers: observers,
  theme: ThemeData(extensions: const [AppColors.light]),
  home: Scaffold(
    body: SingleChildScrollView(
      child: PostCard(post: post, comments: comments, openDm: openDm),
    ),
  ),
);

Rect _expectCompactMessageMenu(WidgetTester tester) {
  final label = find.text('私信');
  expect(label, findsOneWidget);
  // 量整个菜单的背景，不能只量文字或菜单项而漏掉外围留白。
  final popup = find.ancestor(
    of: label,
    matching: find.byWidgetPredicate(
      (widget) => widget is Material && widget.type == MaterialType.card,
    ),
  );
  expect(
    find.descendant(of: popup, matching: find.byType(Text)),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: popup,
      matching: find.bySubtype<PopupMenuEntry<dynamic>>(),
    ),
    findsOneWidget,
  );
  final frame = tester.getRect(popup);
  final text = tester.renderObject<RenderParagraph>(label);
  expect(text.didExceedMaxLines, isFalse);
  final glyphs = text
      .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 2))
      .single;
  expect(frame.width - glyphs.toRect().width, inInclusiveRange(0, 24));
  expect(frame.height - glyphs.toRect().height, inInclusiveRange(0, 18));
  return frame;
}

Future<void> _message(WidgetTester tester, Finder name) async {
  await tester.tap(name);
  await tester.pumpAndSettle();
  _expectCompactMessageMenu(tester);
  await tester.tap(find.text('私信'));
  await tester.pumpAndSettle();
}

void main() {
  test('接口和缓存仅接受明确的非匿名标记，构造的署名回复不变', () {
    const data = {'id': 81, 'post_id': 42, 'author': '署名'};
    expect(Comment.fromJson(data).displayAuthor, isEmpty);
    for (final flag in [null, true, 1, '1', 'true', '未知', '', -1]) {
      final c = Comment.fromJson({...data, 'is_anonymous': flag});
      expect(c.displayAuthor, isEmpty, reason: '$flag');
    }
    for (final flag in [false, 0, 'false', '0']) {
      final c = Comment.fromJson({...data, 'is_anonymous': flag});
      expect(c.displayAuthor, '署名', reason: '$flag');
    }
    expect(_comment.displayAuthor, '小树');
  });

  testWidgets('同名回复和楼主各自按来源 ID 打开私信，带回会话资料和权限', (tester) async {
    final clients = <_Dm>[];
    await tester.pumpWidget(
      _card(
        post: const Post(id: 42, title: '标题', author: '小树'),
        comments: const [
          _comment,
          Comment(id: 99, postId: 42, author: '小树'),
        ],
        openDm: () async {
          final api = _Dm();
          clients.add(api);
          return api;
        },
      ),
    );
    for (final id in [99, 81, null]) {
      final names = find.byTooltip('私信小树');
      final name = id == null
          ? names.first
          : find.descendant(
              of: find.byKey(ValueKey('cmt_$id')),
              matching: names,
            );
      await _message(tester, name);
      final api = clients.last;
      expect(api.calls, [
        id == null ? 'conversations/from-post' : 'conversations/from-comment',
      ]);
      expect(api.bodies, [
        if (id == null) {'post_id': 42} else {'comment_id': id},
      ]);
      final chat = tester.widget<DmChatPage>(find.byType(DmChatPage));
      expect(chat.api, same(api));
      expect(chat.peerId, 25);
      expect(chat.fromAuthor, isTrue);
      expect(chat.initialConversation?['can_send'], isFalse);
      expect(find.text('服务端署名'), findsOneWidget);
      Navigator.of(tester.element(find.byType(DmChatPage))).pop();
      await tester.pumpAndSettle();
      expect(api.closed, isTrue);
    }
    expect(clients, hasLength(3));
  });

  testWidgets('匿名、屏蔽、隐藏、空署名、无效或错帖回复不展示私信入口', (tester) async {
    await PostStorage.applyHidden(comments: [501]);
    for (final c in const [
      Comment(id: 11, postId: 42, author: '匿名', isAnonymous: true),
      Comment(id: 12, postId: 42, author: '屏蔽', blocked: true),
      Comment(id: 501, postId: 42, author: '隐藏'),
      Comment(id: 13, postId: 42, author: '  '),
      Comment(id: 0, postId: 42, author: '无效'),
      Comment(id: 14, postId: 43, author: '错帖'),
    ]) {
      await tester.pumpWidget(_card(comments: [c]));
      expect(find.byTooltip(RegExp('^私信')), findsNothing);
      if (c.author.trim().isNotEmpty) {
        expect(find.text(c.author), findsNothing);
      }
      expect(find.text('私信'), findsNothing);
    }
  });

  testWidgets('窄屏匿名帖只展开当前回复的蓝字署名，菜单仅显示私信，关闭还原后仍可长按复制', (tester) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const reply = Comment(
      id: 82,
      postId: 42,
      author: '这是一位名字很长很长的署名回复者小树同学',
      content: '沿着河走到第二个路口向右转就到了。',
    );
    const other = Comment(
      id: 83,
      postId: 42,
      author: '喜欢在湖边散步的同学',
      content: '谢谢指路！',
    );
    await tester.pumpWidget(_card(comments: const [reply, other]));
    final row = find.byKey(ValueKey('cmt_${reply.id}'));
    final name = find.descendant(of: row, matching: find.text(reply.author));
    final body = find.text(reply.content);
    final neighbor = find.text(other.author);
    bool clipped(Finder text) =>
        tester.renderObject<RenderParagraph>(text).didExceedMaxLines;
    final collapsed = tester.getRect(name);
    final initialBody = tester.getRect(body);
    final initialNeighbor = tester.getRect(neighbor);
    expect(clipped(name), isTrue);
    expect(clipped(neighbor), isTrue);
    await tester.tap(name);
    await tester.pumpAndSettle();

    expect(find.text(reply.author), findsOneWidget);
    expect(name, findsOneWidget);
    expect(clipped(name), isFalse);
    expect(
      tester.widget<Text>(name).style?.color,
      AppColors.light.postCard.commentAuthor,
    );
    expect(clipped(neighbor), isTrue);
    expect(tester.getSize(neighbor), initialNeighbor.size);
    final expanded = tester.getRect(name);
    expect(expanded.right, closeTo(collapsed.right, 1));
    expect(expanded.height, greaterThan(collapsed.height));
    expect(
      tester.getRect(row).inflate(1).contains(expanded.bottomRight),
      isTrue,
    );
    expect(clipped(body), isFalse);
    expect(tester.getRect(body).overlaps(expanded), isFalse);

    final popup = _expectCompactMessageMenu(tester);
    expect(popup.overlaps(expanded), isFalse);
    expect(popup.overlaps(tester.getRect(body)), isFalse);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(10, 500));
    await tester.pumpAndSettle();
    expect(find.text('私信'), findsNothing);
    expect(clipped(name), isTrue);
    expect(tester.getRect(name), collapsed);
    expect(tester.getRect(body), initialBody);
    expect(tester.getRect(neighbor), initialNeighbor);
    await tester.longPress(body);
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    expect(find.text('私信'), findsNothing);
  });

  testWidgets('未登录点署名回复进入登录页，取消后不进聊天', (tester) async {
    final observer = _LoginObserver();
    await tester.pumpWidget(_card(observers: [observer]));
    await _message(tester, find.byTooltip('私信小树'));
    expect(observer.destination, isA<RegisterPage>());
    expect(find.byType(DmChatPage), findsNothing);
    expect(find.byTooltip('私信小树'), findsOneWidget);
  });

  testWidgets('请求中重复选择不重复请求，切换回复后丢弃旧结果', (tester) async {
    final api = _Dm()..pending = Completer<void>();
    await tester.pumpWidget(_card(openDm: () async => api));
    await _message(tester, find.byTooltip('私信小树'));
    await _message(tester, find.byTooltip('私信小树'));
    expect(api.calls, hasLength(1));
    await tester.pumpWidget(
      _card(comments: const [Comment(id: 99, postId: 42, author: '小树')]),
    );
    api.pending!.complete();
    await tester.pumpAndSettle();
    expect(api.closed, isTrue);
    expect(find.byType(DmChatPage), findsNothing);
  });

  testWidgets('服务打开期间整张卡片被复用，不向新旧帖子发送请求', (tester) async {
    final opening = Completer<DmService>();
    final api = _Dm();
    await tester.pumpWidget(_card(openDm: () => opening.future));
    await _message(tester, find.byTooltip('私信小树'));
    await tester.pumpWidget(
      _card(
        post: const Post(id: 43, title: '另一张帖子'),
        comments: const [Comment(id: 99, postId: 43, author: '小树')],
      ),
    );
    opening.complete(api);
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);
    expect(api.closed, isTrue);
    expect(find.byType(DmChatPage), findsNothing);
  });

  testWidgets('服务打开期间切换账号，不用新账号请求原回复', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      await CredentialStorage.init();
      await CredentialStorage.select(
        Session(1, 7, 'a', 'a', DateTime.utc(2030)),
      );
    });
    addTearDown(() => CredentialStorage.select(null));
    final opening = Completer<DmService>();
    final api = _Dm();
    await tester.pumpWidget(_card(openDm: () => opening.future));
    await _message(tester, find.byTooltip('私信小树'));
    await tester.runAsync(
      () =>
          CredentialStorage.select(Session(2, 8, 'b', 'b', DateTime.utc(2030))),
    );
    opening.complete(api);
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty);
    expect(api.closed, isTrue);
    expect(find.byType(DmChatPage), findsNothing);
  });
}
