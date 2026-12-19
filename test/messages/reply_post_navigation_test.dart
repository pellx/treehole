import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/models/account/session.model.dart';
import 'package:treehole/models/post/comment.model.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/pages/messages/system_inbox_page.dart';
import 'package:treehole/pages/square/reply_post_navigation.dart';
import 'package:treehole/pages/square/square_page.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/post.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/post/post_card.dart';

import '../support/api_mock.dart';

const _createdAt = '2026-01-02T03:04:05.000Z';
final _account = Session(1, 7, 'a', 'a', DateTime.utc(2031));

http.Response _json(Map<String, Object?> value) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), 200);

class _Feed {
  final requested = <int>[];
  final queries = <Map<String, String>>[];
  final original = <String, Object?>{
    'id': 42,
    'title': '原帖标题',
    'content': '原帖正文',
    'created_at': _createdAt,
    'update_at': _createdAt,
    'comments': [91],
  };
  List<int> nearby = [43, 42, 41];
  List<int> home = [9001];
  List<int> excluded = [];
  Future<http.Response>? pending;
  Future<http.Response>? pendingComment;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path.endsWith('/session/validate')) return http.Response('{}', 404);
    if (path.endsWith('/visibility')) {
      return _json({
        'hidden_posts': [],
        'hidden_comments': [],
        'excluded_posts': excluded,
      });
    }
    if (path.endsWith('/idListv2')) {
      final params = request.url.queryParameters;
      queries.add(params);
      final ids = params.containsKey('dateEnd') ? nearby : home;
      return _json({
        'total': 9001,
        'items': [
          for (final id in ids) {'id': id, 'update_at': original['update_at']},
        ],
      });
    }
    if (path.endsWith('/comment/91')) {
      if (pendingComment != null) return pendingComment!;
      return _json({'id': 91, 'post_id': 42, 'content': '原有评论'});
    }
    final id = int.parse(request.url.pathSegments.last);
    requested.add(id);
    if (id == 42) return pending ?? Future.value(_json(original));
    return _json({
      'id': id,
      'title': '相邻帖子 $id',
      'update_at': original['update_at'],
    });
  }
}

class _Inbox implements DmService {
  final reads = <String>[];
  final refreshes = <String>[];

  @override
  int get sessionId => 7;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    refreshes.add(path);
    return {'unread_count': 0};
  }

  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    reads.add(path);
    return {'success': true};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_Inbox> _mountInbox(WidgetTester tester) async {
  final api = _Inbox();
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [AppColors.light]),
      home: SystemInboxPage(
        api: api,
        category: 'reply',
        title: '回复通知',
        initialData: const {
          'items': [
            {
              'id': 17,
              'post_id': 42,
              'comment_id': 91,
              'content': '原有评论',
              'is_anonymous': true,
              'is_read': false,
            },
          ],
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

class _HideOnPush extends NavigatorObserver {
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) PostStorage.viewerVisibility({42}, {});
  }
}

Future<BuildContext> _mount(
  WidgetTester tester, {
  NavigatorObserver? observer,
  bool square = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(extensions: const [AppColors.light]),
      navigatorObservers: [if (observer != null) observer],
      home: square ? const SquarePage() : const Scaffold(body: Text('回复通知')),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(square ? find.byType(SquarePage) : find.text('回复通知'));
}

Future<bool> _open(WidgetTester tester, BuildContext context) async {
  bool? opened;
  unawaited(
    openReplyPost(context, postId: 42, sessionId: 7).then((v) => opened = v),
  );
  await tester.pumpAndSettle();
  expect(opened, isNotNull, reason: '应在广场首帧确认，不应等到退出广场才返回');
  return opened!;
}

// 凭据写入与 setUp/tearDown 共用串行 Future，切号也要在真实异步区完成。
Future<void> _switchAccount(
  WidgetTester tester, {
  bool signBackIn = true,
}) async {
  await tester.runAsync(() async {
    await CredentialStorage.select(null);
    if (signBackIn) await CredentialStorage.select(_account);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Feed feed;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    await CredentialStorage.init();
    await CredentialStorage.select(_account);
    for (final box in ['posts', 'comments', 'id_list', 'settings']) {
      await Hive.openBox<dynamic>(box, bytes: Uint8List(0));
    }
    await PostStorage.restoreVisibility();
    PostStorage.viewerVisibility({}, {});
    feed = _Feed();
    mockClient = MockClient(feed.handle);
  });
  tearDown(() async {
    await CredentialStorage.select(null);
    await Hive.close();
  });

  testWidgets('回复通知只在原帖可见后已读，系统返回保留列表', (tester) async {
    final api = await _mountInbox(tester);
    feed.nearby = [43, 41];
    await tester.tap(find.text('原有评论'));
    await tester.pumpAndSettle();
    expect(api.reads, isEmpty);
    expect(find.byType(Badge), findsOneWidget);
    feed.nearby = [43, 42, 41];
    await tester.tap(find.text('原有评论'));
    await tester.pumpAndSettle();
    expect(find.text('原帖标题').hitTestable(), findsOneWidget);
    expect(api.reads, ['17/read']);
    expect(api.refreshes, ['unread']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notice-reply-17')), findsOneWidget);
    expect(find.byType(Badge), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (signed, switched) in [
    (false, false),
    (true, false),
    (true, true),
  ]) {
    final label = switched ? '切号后丢弃迟到回执并关闭草稿' : '回执后同步评论和已读';
    testWidgets('快捷回复${signed ? '署名' : '匿名'}仅提交原帖，$label', (tester) async {
      await Hive.openBox<dynamic>('account', bytes: Uint8List(0));
      await PostStorage.savePost(
        const Post(id: 42, title: '原帖', comments: [91]),
      );
      final api = await _mountInbox(tester);
      final submissions = <Map<String, dynamic>>[];
      final pending = Completer<http.Response>();
      mockClient = MockClient((request) async {
        if (request.url.path.endsWith('/posts/v2/comment')) {
          submissions.add(
            jsonDecode(utf8.decode(request.bodyBytes)) as Map<String, dynamic>,
          );
          return pending.future;
        }
        return http.Response('{}', 404);
      });
      await tester.tap(find.byKey(const Key('reply-quick-17')));
      await tester.pumpAndSettle();
      if (signed) await tester.tap(find.byKey(const Key('reply-author')));
      await tester.enterText(find.byKey(const Key('reply-input')), ' 新评论 ');
      await tester.pump();
      final send = find.byKey(const Key('reply-send'));
      expect(tester.widget<IconButton>(send).onPressed, isNotNull);
      await tester.tap(send);
      await tester.pump();
      // 让模拟请求体的异步序列化完成；回执刻意保持未决，不能 pumpAndSettle。
      await tester.pump(Duration.zero);
      expect(submissions, [
        {'postId': 42, 'content': '新评论', 'is_anonymous': !signed},
      ]);
      expect(api.reads, isEmpty);
      if (switched) {
        await _switchAccount(tester);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reply-input')), findsNothing);
        expect(find.text('新评论'), findsNothing);
      }
      pending.complete(
        _json({
          'id': 92,
          'post_id': 42,
          'content': '新评论',
          'is_anonymous': !signed,
          if (signed) 'author': '山茶',
        }),
      );
      await tester.pumpAndSettle();
      expect(api.refreshes, switched ? isEmpty : ['unread']);
      if (switched) {
        expect(api.reads, isEmpty);
        expect(PostStorage.getPost(42)!.comments, [91]);
        expect(PostStorage.getComment(92), isNull);
      } else {
        expect(api.reads, ['17/read']);
        expect(PostStorage.getPost(42)!.comments, [91, 92]);
        expect(PostStorage.getComment(92)!.displayAuthor, signed ? '山茶' : '');
      }
      expect(find.byKey(const Key('reply-input')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('旧帖按发布时间定位，沿用广场评论、相邻帖子、刷新和分类，可返回通知', (tester) async {
    await PostStorage.saveIdList([9001]);
    await PostStorage.savePost(const Post(id: 42, title: '旧缓存'));
    final context = await _mount(tester);
    expect(await _open(tester, context), isTrue);
    expect(feed.queries.single, {'dateEnd': _createdAt});
    expect(feed.requested, [42, 41]);
    expect(find.byType(SquarePage), findsOneWidget);
    expect(find.byType(PostCard), findsNWidgets(2));
    expect(find.text('原帖标题'), findsOneWidget);
    expect(find.text('原帖正文'), findsOneWidget);
    expect(find.text('原有评论'), findsOneWidget);
    expect(find.text('旧缓存'), findsNothing);
    expect(
      tester.getTopLeft(find.text('原帖标题')).dy,
      lessThan(tester.getTopLeft(find.text('相邻帖子 41')).dy),
    );

    feed.original['update_at'] = '2026-01-03T00:00:00.000Z';
    feed.original['title'] = '刷新后的原帖';
    await tester.dragFrom(const Offset(100, 120), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.text('刷新后的原帖'), findsOneWidget);
    expect(feed.queries.last, {'dateEnd': _createdAt});
    expect(PostStorage.getIdList(), [9001]);
    await tester.tap(find.text('问答'));
    await tester.pumpAndSettle();
    expect(feed.queries.last, {'category': '问答'});
    expect(find.text('相邻帖子 9001'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('回复通知'), findsOneWidget);
  });

  for (final failure in [
    '无权限',
    '服务器隐藏',
    '仅当前账号不可见',
    '列表缺少目标',
    '帖子编号错误',
    '缓存可见性收回',
  ]) {
    testWidgets('$failure：不能回退到缓存或相邻帖子', (tester) async {
      await PostStorage.savePost(const Post(id: 42, title: '旧缓存'));
      switch (failure) {
        case '无权限':
          feed.pending = Future.value(http.Response('{}', 403));
        case '服务器隐藏':
          feed.original['hidden'] = true;
        case '仅当前账号不可见':
          feed.original.addAll({'hidden': true, 'viewer_only': true});
        case '列表缺少目标':
          feed.nearby = [43, 41];
        case '帖子编号错误':
          feed.original['id'] = 43;
        case '缓存可见性收回':
          feed.excluded = [42];
      }
      final context = await _mount(tester);
      expect(await _open(tester, context), isFalse);
      expect(find.text('回复通知'), findsOneWidget);
      expect(find.byType(SquarePage), findsNothing);
      expect(feed.requested, [42]);
    });
  }

  testWidgets('本地已隐藏、无效编号和会话不匹配均不发请求', (tester) async {
    final context = await _mount(tester);
    expect(await openReplyPost(context, postId: 0, sessionId: 7), isFalse);
    expect(await openReplyPost(context, postId: 42, sessionId: 8), isFalse);
    await PostStorage.applyHidden(posts: [42]);
    expect(await _open(tester, context), isFalse);
    expect(feed.requested, isEmpty);
  });

  testWidgets('请求中切号又切回时，迟到的原帖响应作废', (tester) async {
    final pending = Completer<http.Response>();
    feed.pending = pending.future;
    final context = await _mount(tester);
    final result = openReplyPost(context, postId: 42, sessionId: 7);
    await tester.pumpAndSettle();
    expect(feed.requested, [42]);
    await _switchAccount(tester);
    pending.complete(_json(feed.original));
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(feed.queries, isEmpty);
    expect(find.byType(SquarePage), findsNothing);
  });

  testWidgets('首帧前目标失去可见性时返回失败并留在消息页', (tester) async {
    final context = await _mount(tester, observer: _HideOnPush());
    expect(await _open(tester, context), isFalse);
    expect(find.text('回复通知'), findsOneWidget);
    expect(find.byType(SquarePage), findsNothing);
  });

  testWidgets('普通广场新增评论也保留帖子索引，重新检查可见性时不丢失', (tester) async {
    feed.home = [42];
    await _mount(tester, square: true);
    const comment = Comment(id: 92, postId: 42, content: '普通评论');
    await PostStorage.saveComment(comment);
    tester.widget<PostCard>(find.byType(PostCard)).onCommentCreated!(comment);
    await tester.pumpAndSettle();
    expect(PostStorage.getPost(42)!.comments, [91, 92]);
    PostStorage.viewerVisibility({41}, {});
    await tester.pumpAndSettle();
    expect(find.text('普通评论'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('快捷回复同步所有已挂载广场，重复通知不重复展示，切号后退出定位页', (tester) async {
    feed.home = [42, 41];
    final pending = Completer<http.Response>();
    feed.pendingComment = pending.future;
    final context = await _mount(tester, square: true);
    expect(find.byType(BackButton), findsNothing);
    expect(await _open(tester, context), isTrue);
    const reply = Comment(id: 92, postId: 42, content: '快捷回复');
    await PostStorage.saveComment(reply);
    await PostStorage.updatePostCommentIds(42, [91, 92]);
    onQuickCommentCreated(reply);
    onQuickCommentCreated(reply);
    pending.complete(_json({'id': 91, 'post_id': 42, 'content': '原有评论'}));
    await tester.pumpAndSettle();
    expect(PostStorage.getPost(42)!.comments, [91, 92]);
    expect(find.text('快捷回复'), findsOneWidget);
    expect(find.text('快捷回复', skipOffstage: false), findsNWidgets(2));
    await _switchAccount(tester, signBackIn: false);
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);
    expect(find.text('快捷回复'), findsOneWidget);
    await PostStorage.applyHidden(comments: [92]);
    onQuickCommentCreated(reply);
    await tester.pumpAndSettle();
    expect(find.text('快捷回复'), findsNothing);
    expect(find.text('原有评论'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
