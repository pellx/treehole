import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/models/post/comment.model.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/common/layout_theme.dart';
import 'package:treehole/theme/post/post_card_theme.dart';
import 'package:treehole/widgets/post/post_card.dart';

// 使用已格式化的时间，避免组件测试依赖本地时区设置和 Hive。
const _first = PostCard(
  post: Post(
    id: 41,
    title: '雨停了',
    content: '刚走到桥边，正好看见云缝里漏出来的一点晚霞。',
    createdAt: '今天 18:12',
  ),
  comments: [
    Comment(id: 80, postId: 41, content: '西边还有一道彩虹！', createdAt: '18:15'),
  ],
);
const _post = Post(
  id: 42,
  title: '周末去看展',
  author: '夏木',
  content: '第一次去市美术馆，想看二楼的水彩展。从地铁站出来走哪个门比较近？',
  createdAt: '今天 17:40',
);
const _reply = Comment(
  id: 82,
  postId: 42,
  content: '走东门，顺着河边的小路就到了。\n记得提前预约，周末人会多一些。',
  author: '小满',
  createdAt: '17:52',
);
const _comments = [
  Comment(id: 81, postId: 42, content: '我也打算周六去。', createdAt: '17:45'),
  _reply,
  Comment(
    id: 83,
    postId: 42,
    content: '谢谢，已经约好啦！',
    author: '夏木',
    createdAt: '17:58',
  ),
];
const _second = PostCard(post: _post, comments: _comments);

Widget _feed({
  bool dark = false,
  List<PostCard> cards = const [_first, _second],
  GlobalKey? capture,
}) {
  final colors = dark ? AppColors.dark : AppColors.light;
  final app = MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      platform: TargetPlatform.android,
      brightness: dark ? Brightness.dark : Brightness.light,
      fontFamily: capture == null ? null : _family,
      scaffoldBackgroundColor: colors.common.background,
      extensions: [colors],
    ),
    home: Scaffold(
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          LayoutTheme.list.paddingLeft,
          LayoutTheme.list.paddingTop,
          LayoutTheme.list.paddingRight,
          LayoutTheme.list.paddingBottom,
        ),
        child: Column(children: cards),
      ),
    ),
  );
  return capture == null ? app : RepaintBoundary(key: capture, child: app);
}

Finder get _highlights => find.byWidgetPredicate((widget) {
  final key = widget.key;
  return key is ValueKey<String> && key.value.startsWith('action-highlight-');
});

Rect _onlyHighlight(WidgetTester tester, String target) {
  expect(find.text('举报'), findsOneWidget);
  expect(_highlights, findsOneWidget);
  return tester.getRect(find.byKey(ValueKey('action-highlight-$target')));
}

Future<void> _expectClosed(WidgetTester tester) async {
  await tester.pumpAndSettle();
  expect(find.text('举报'), findsNothing);
  expect(_highlights, findsNothing);
}

Future<void> _tapDots(WidgetTester tester, {bool extended = false}) async {
  final dots = find.descendant(
    of: find.widgetWithText(PostCard, _post.title),
    matching: find.text('·'),
  );
  expect(dots, findsNWidgets(2));
  final center =
      (tester.getCenter(dots.first) + tester.getCenter(dots.last)) / 2;
  // 左侧留白在可见按钮外，仍属于两点按钮的扩展点击区。
  final dx = extended ? PostCardTheme.dotsBtnWidth / 2 + 4 : 0.0;
  await tester.tapAt(center - Offset(dx, 0));
  await tester.pumpAndSettle();
}

Map<String, Rect> _layout(WidgetTester tester) => {
  for (final text in [
    _post.title,
    _post.content,
    _post.createdAt,
    _comments.first.content,
    _reply.createdAt,
    _reply.content,
    _reply.author,
    _comments.last.content,
  ])
    text: tester.getRect(find.text(text)),
};

void _expectInside(Rect frame, Rect text) {
  // 允许边缘像素取整，仍需覆盖多行正文的首尾两行。
  expect(frame.inflate(1).contains(text.topLeft), isTrue);
  expect(frame.inflate(1).contains(text.bottomRight), isTrue);
}

void main() {
  for (final dark in [false, true]) {
    final mode = dark ? '深色' : '浅色';
    testWidgets('$mode长按只圈选该条回复的时间、正文和署名，${dark ? '返回' : '点遮罩'}后清除', (
      tester,
    ) async {
      await tester.pumpWidget(_feed(dark: dark));
      final before = _layout(tester);
      expect(_highlights, findsNothing);
      await tester.longPress(find.text(_reply.content));
      await tester.pumpAndSettle();
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('私信'), findsNothing);
      final frame = _onlyHighlight(tester, 'comment-${_reply.id}');
      expect(_layout(tester), before);
      for (final text in [_reply.createdAt, _reply.content, _reply.author]) {
        _expectInside(frame, before[text]!);
      }
      for (final other in [_comments.first, _comments.last]) {
        expect(frame.contains(before[other.content]!.center), isFalse);
      }
      if (dark) {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tapAt(const Offset(12, 12));
      }
      await _expectClosed(tester);
      expect(_layout(tester), before);
    });

    testWidgets(
      '$mode点${dark ? '两点按钮' : '扩展区'}只圈选帖子原框，${dark ? '刷新' : '横滑'}后清除',
      (tester) async {
        var refreshes = 0;
        await tester.pumpWidget(
          _feed(
            dark: dark,
            cards: [
              _first,
              PostCard(
                post: _post,
                comments: _comments,
                onRefreshPost: () async {
                  refreshes++;
                },
              ),
            ],
          ),
        );
        final before = _layout(tester);
        expect(_highlights, findsNothing);
        await _tapDots(tester, extended: !dark);
        final frame = _onlyHighlight(tester, 'post-${_post.id}');
        expect(_layout(tester), before);
        _expectInside(frame, before[_post.title]!);
        _expectInside(frame, before[_post.content]!);
        expect(frame.bottom, lessThan(before[_post.createdAt]!.center.dy));
        expect(
          frame.top,
          greaterThan(tester.getCenter(find.text(_first.post.content)).dy),
        );
        final refresh = find.text('刷新帖子');
        if (dark) {
          await tester.tap(refresh);
        } else {
          await tester.fling(refresh, const Offset(150, 0), 900);
        }
        await _expectClosed(tester);
        expect(refreshes, dark ? 1 : 0);
        expect(_layout(tester), before);
      },
    );
  }

  testWidgets('靠近屏幕下沿的评论仍可见，操作菜单不遮住圈选行', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_feed());
    final reply = find.text(_reply.content);
    final before = tester.getRect(reply);
    tester.view.physicalSize = Size(400, (before.bottom + 48).ceilToDouble());
    await tester.pumpAndSettle();
    await tester.longPress(reply);
    await tester.pumpAndSettle();
    final frame = _onlyHighlight(tester, 'comment-${_reply.id}');
    expect(tester.getRect(reply), before);
    _expectInside(frame, before);
    expect(tester.getBottomLeft(find.text('举报')).dy, lessThan(frame.top));
    await tester.binding.handlePopRoute();
    await _expectClosed(tester);
  });

  testWidgets('点击楼主和回复署名打开私信菜单不会圈选', (tester) async {
    await tester.pumpWidget(_feed());
    for (final name in [_post.author, _reply.author]) {
      await tester.tap(find.byTooltip('私信$name').first);
      await tester.pumpAndSettle();
      expect(find.text('私信'), findsOneWidget);
      expect(_highlights, findsNothing);
      await tester.binding.handlePopRoute();
      await _expectClosed(tester);
    }
  });

  testWidgets('操作栏打开时复用同一张卡片，圈选不会转移到新帖或同位置的新回复', (tester) async {
    await tester.pumpWidget(_feed(cards: const [_second]));
    final state = tester.state(find.byType(PostCard));
    await tester.longPress(find.text(_reply.content));
    await tester.pumpAndSettle();
    _onlyHighlight(tester, 'comment-${_reply.id}');
    await tester.pumpWidget(
      _feed(
        cards: [
          PostCard(post: _post, comments: [_comments.first, _comments.last]),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(PostCard)), same(state));
    expect(find.text(_reply.content), findsNothing);
    expect(find.text(_comments.last.content), findsOneWidget);
    expect(_highlights, findsNothing);
    if (find.text('举报').evaluate().isNotEmpty) {
      await tester.binding.handlePopRoute();
    }
    await _expectClosed(tester);
    await _tapDots(tester);
    _onlyHighlight(tester, 'post-${_post.id}');
    var refreshed = false;
    await tester.pumpWidget(
      _feed(
        cards: [
          PostCard(
            post: _first.post,
            comments: _first.comments,
            onRefreshPost: () async {
              refreshed = true;
            },
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.state(find.byType(PostCard)), same(state));
    expect(find.text(_first.post.title), findsOneWidget);
    expect(_highlights, findsNothing);
    if (find.text('刷新帖子').evaluate().isNotEmpty) {
      await tester.tap(find.text('刷新帖子'));
    }
    await _expectClosed(tester);
    expect(refreshed, isFalse);
  });

  if (const bool.fromEnvironment('EXPORT_ACTION_HIGHLIGHTS')) {
    group('操作圈选审阅图', _review);
  }
}

const _family = 'ActionReviewSC';
const _ratio = 2.625;
const _size = Size(1080, 2400);

void _review() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    const font = String.fromEnvironment('MESSAGE_LAYOUT_FONT');
    final path = font.isNotEmpty
        ? font
        : Platform.environment['TREEHOLE_REVIEW_FONT'] ??
              '${Platform.environment['WINDIR'] ?? Platform.environment['SystemRoot']}/Fonts/msyh.ttc';
    expect(
      File(path).existsSync(),
      isTrue,
      reason: '请通过 MESSAGE_LAYOUT_FONT 指定中文字体文件',
    );
    final bytes = File(path).readAsBytes().then(ByteData.sublistView);
    await (FontLoader(_family)..addFont(bytes)).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  for (final name in [
    'comment-light',
    'post-dark',
    'comment-bottom-light',
    'author-expanded-light',
  ]) {
    testWidgets(name, (tester) async {
      final dark = name == 'post-dark';
      final bottom = name == 'comment-bottom-light';
      final expandAuthor = name == 'author-expanded-light';
      const longName = '骑单车去看日落';
      final boundary = GlobalKey();
      tester.view.devicePixelRatio = _ratio;
      tester.view.physicalSize = _size;
      addTearDown(tester.view.reset);
      const others = [
        PostCard(
          post: Post(
            id: 40,
            title: '新开的图书馆',
            content: '三楼靠窗的位置能看到整排梧桐，下午的阳光刚好照在书桌上。',
            createdAt: '今天 16:35',
          ),
        ),
        PostCard(
          post: Post(
            id: 39,
            title: '有人一起跑步吗',
            content: '打算傍晚去公园慢跑两圈，北门的步道现在修好了吗？',
            createdAt: '今天 15:20',
          ),
        ),
        PostCard(
          post: Post(
            id: 38,
            title: '今天的午饭',
            content: '食堂新出了番茄牛肉面，汤里还有一大勺炖得软软的番茄。',
            createdAt: '今天 12:15',
          ),
        ),
      ];
      await tester.pumpWidget(
        _feed(
          dark: dark,
          capture: boundary,
          cards: [
            if (bottom) ...const [
              PostCard(
                post: Post(
                  id: 46,
                  title: '晚安',
                  content: '今天终于把拖了好久的事情做完了。早点睡，明天再去湖边走一走。',
                  createdAt: '今天 22:10',
                ),
              ),
              PostCard(
                post: Post(
                  id: 45,
                  title: '阳台上的薄荷',
                  content: '上个月剪下来的枝条已经长出新叶了，最近每天路过都忍不住闻一闻。',
                  createdAt: '今天 21:05',
                ),
              ),
              PostCard(
                post: Post(
                  id: 44,
                  title: '路边的小店',
                  content: '回家路上路过一家旧书店，竟然找到了小时候最喜欢的那本画册。',
                  createdAt: '今天 20:23',
                ),
              ),
              PostCard(
                post: Post(
                  id: 43,
                  title: '夜跑打卡',
                  content: '沿着河边跑了五公里，风吹过来的时候有一点桂花香。',
                  createdAt: '今天 19:01',
                ),
              ),
            ],
            _first,
            if (expandAuthor)
              PostCard(
                post: _post,
                comments: [
                  _comments.first,
                  Comment(
                    id: _reply.id,
                    postId: _post.id,
                    author: longName,
                    content: _reply.content,
                    createdAt: _reply.createdAt,
                  ),
                  _comments.last,
                ],
              )
            else
              _second,
            ...others,
          ],
        ),
      );
      await tester.pumpAndSettle();
      // 保留私信弹窗的真实阴影，避免测试引擎将阴影画成粗黑边。
      final disableShadows = debugDisableShadows;
      try {
        if (expandAuthor) {
          debugDisableShadows = false;
          final author = find.text(longName);
          expect(
            tester.renderObject<RenderParagraph>(author).didExceedMaxLines,
            isTrue,
          );
          await tester.tap(author);
          await tester.pumpAndSettle();
          expect(author, findsOneWidget);
          expect(
            tester.renderObject<RenderParagraph>(author).didExceedMaxLines,
            isFalse,
          );
          expect(find.text('私信'), findsOneWidget);
          expect(_highlights, findsNothing);
        } else if (dark) {
          await _tapDots(tester);
          _onlyHighlight(tester, 'post-${_post.id}');
        } else {
          final reply = find.text(_reply.content);
          if (bottom) {
            await Scrollable.ensureVisible(
              tester.element(reply),
              alignment: .9,
            );
            await tester.pumpAndSettle();
            expect(
              tester.getCenter(reply).dy,
              greaterThan(_size.height / _ratio * .8),
            );
          }
          await tester.longPress(reply);
          await tester.pumpAndSettle();
          final frame = _onlyHighlight(tester, 'comment-${_reply.id}');
          if (bottom) {
            expect(
              tester.getBottomLeft(find.text('举报')).dy,
              lessThan(frame.top),
            );
          }
        }
        await _saveReview(tester, boundary, name);
        await tester.binding.handlePopRoute();
        await _expectClosed(tester);
      } finally {
        debugDisableShadows = disableShadows;
      }
    });
  }
}

Future<void> _saveReview(
  WidgetTester tester,
  GlobalKey key,
  String name,
) async {
  final images = find.byType(Image).evaluate().toList();
  await tester.runAsync(() async {
    for (final element in images) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
  for (final raw in tester.widgetList<RawImage>(find.byType(RawImage))) {
    expect(raw.image, isNotNull);
  }
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: _ratio);
    try {
      expect(image.width, _size.width);
      expect(image.height, _size.height);
      final data = (await image.toByteData(format: ImageByteFormat.png))!;
      final file = File('../screenshot/post-action-highlight/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
  expect(tester.takeException(), isNull);
}
