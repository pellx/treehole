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
import 'package:treehole/widgets/post/post_card.dart';
import 'package:treehole/widgets/post/report_reason_dialog.dart';

const _family = 'ReportReviewSC';
const _phone = Size(390, 844);
const _small = Size(320, 568);
const _safeTop = 28.0;
const _safeBottom = 12.0;

Widget _app({GlobalKey? capture, bool dark = false}) {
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
    home: Scaffold(body: capture == null ? null : _feed()),
    builder: (context, navigator) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      if (capture == null) return navigator!;
      // 遮罩覆盖导航栈上的弹窗，仅模拟系统键盘实际占据的区域。
      return Stack(
        fit: StackFit.expand,
        children: [
          navigator!,
          if (keyboard > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: keyboard,
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                child: const Center(child: Text('模拟键盘区域')),
              ),
            ),
        ],
      );
    },
  );
  return capture == null ? app : RepaintBoundary(key: capture, child: app);
}

Future<String?> _open(WidgetTester tester) => showDialog<String>(
  context: tester.element(find.byType(Scaffold)),
  builder: (_) => const ReportReasonDialog(),
);

// Dialog 本身铺满路由，实际绘制的卡片才是用户看到的边界。
Rect _surface(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(Dialog),
    matching: find.byWidgetPredicate(
      (widget) => widget is Material && widget.type == MaterialType.card,
    ),
  ),
);

void _expectRaised(Rect surface, Size size) {
  final area = Rect.fromLTRB(
    0,
    _safeTop,
    size.width,
    size.height - _safeBottom,
  );
  expect(surface.center.dx, closeTo(area.center.dx, 1));
  expect(surface.center.dy, closeTo(area.center.dy - size.height * 0.08, 0.1));
  expect(surface.intersect(area), surface);
}

Future<void> _showKeyboard(WidgetTester tester, double height) async {
  expect(tester.testTextInput.isVisible, isFalse);
  await tester.tap(find.byType(TextField));
  await tester.pumpAndSettle();
  expect(tester.testTextInput.isVisible, isTrue);
  tester.view.padding = FakeViewPadding(top: tester.view.viewPadding.top);
  tester.view.viewInsets = FakeViewPadding(
    bottom: height * tester.view.devicePixelRatio,
  );
  await tester.pumpAndSettle();
}

Future<void> _dismissKeyboard(WidgetTester tester) async {
  final title = find.text('举报内容');
  expect(tester.getCenter(title).dy, lessThan(_keyboardTop(tester)));
  await tester.tap(title);
  await tester.pumpAndSettle();
  expect(tester.testTextInput.isVisible, isFalse);
  tester.view.resetViewInsets();
  tester.view.padding = tester.view.viewPadding;
  await tester.pumpAndSettle();
}

double _keyboardTop(WidgetTester tester) =>
    (tester.view.physicalSize.height - tester.view.viewInsets.bottom) /
    tester.view.devicePixelRatio;

void _expectButtonsAboveKeyboard(WidgetTester tester) {
  final keyboardTop = _keyboardTop(tester);
  for (final label in ['取消', '提交举报']) {
    final button = find.ancestor(
      of: find.text(label),
      matching: find.bySubtype<ButtonStyleButton>(),
    );
    final surface = find.descendant(
      of: button,
      matching: find.byType(Material),
    );
    expect(surface.hitTestable(), findsOneWidget, reason: '「$label」应可点击');
    final bottom = tester.getRect(surface).bottom;
    expect(
      bottom,
      lessThanOrEqualTo(keyboardTop),
      reason: '「$label」按钮表面下沿 $bottom 不应超过键盘顶边 $keyboardTop',
    );
  }
}

void _expectCaretVisible(WidgetTester tester) {
  final editor = tester.state<EditableTextState>(find.byType(EditableText));
  final render = editor.renderEditable;
  final position = editor.widget.controller.selection.extent;
  final caret = render.getLocalRectForCaret(position);
  final center = render.localToGlobal(caret.center);
  final field = tester.getRect(find.byType(TextField));
  final visible = field.intersect(_surface(tester));
  expect(
    visible.contains(center),
    isTrue,
    reason: '光标 $center 应在输入区 $visible 内',
  );
  expect(center.dy, lessThan(_keyboardTop(tester)));
}

void main() {
  for (final screen in const [
    (size: _phone, keyboard: 320.0, scale: 1.0),
    (size: _phone, keyboard: 380.0, scale: 1.0),
    (size: _small, keyboard: 270.0, scale: 1.0),
    (size: _small, keyboard: 270.0, scale: 1.5),
  ]) {
    for (final submit in [true, false]) {
      final action = submit ? '提交举报' : '取消';
      final label = '${screen.size} 字号${screen.scale}倍 键盘${screen.keyboard}';
      testWidgets('$label 举报框上移整屏高度的 8%，键盘不顶起弹窗，收起后可$action', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = screen.size;
        tester.view.padding = tester.view.viewPadding = const FakeViewPadding(
          top: _safeTop,
          bottom: _safeBottom,
        );
        addTearDown(tester.view.reset);
        tester.platformDispatcher.textScaleFactorTestValue = screen.scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await tester.pumpWidget(_app());
        final result = _open(tester);
        await tester.pumpAndSettle();
        final initial = _surface(tester);
        _expectRaised(initial, screen.size);
        final title = find.text('举报内容');
        final top = tester.getTopLeft(title).dy;

        await _showKeyboard(tester, screen.keyboard);
        expect(_surface(tester), rectMoreOrLessEquals(initial, epsilon: 1));
        expect(tester.getTopLeft(title).dy, closeTo(top, 1));
        _expectCaretVisible(tester);
        if (screen.size == _phone) _expectButtonsAboveKeyboard(tester);

        final lines = List.generate(12, (i) => '第${i + 1}条补充说明，重复发布广告。');
        final draft = '  ${lines.join('\n')}  ';
        tester.testTextInput.enterText(draft);
        await tester.pumpAndSettle();
        expect(find.text(draft), findsOneWidget);
        _expectCaretVisible(tester);
        if (screen.size == _phone) _expectButtonsAboveKeyboard(tester);
        final filled = _surface(tester);
        expect(filled, rectMoreOrLessEquals(initial, epsilon: 1));

        await _dismissKeyboard(tester);
        expect(_surface(tester), rectMoreOrLessEquals(filled, epsilon: 1));
        expect(find.text(draft), findsOneWidget);
        final button = find.text(action);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.byType(ReportReasonDialog), findsNothing);
        expect(await result, submit ? draft.trim() : null);
        expect(tester.takeException(), isNull);
      });
    }
  }
  testWidgets('屏高变化时重新计算上移距离，短屏保留原大小，极短屏可在安全区内滚动', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _phone;
    tester.view.padding = tester.view.viewPadding = const FakeViewPadding(
      top: _safeTop,
      bottom: _safeBottom,
    );
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app());
    final result = _open(tester);
    await tester.pumpAndSettle();
    final initial = _surface(tester);
    _expectRaised(initial, _phone);

    Future<Rect> resize(double height) async {
      tester.view.physicalSize = Size(_phone.width, height);
      await tester.pumpAndSettle();
      return _surface(tester);
    }

    _expectRaised(await resize(640), const Size(390, 640));
    const inset = 24.0;
    const margins = _safeTop + _safeBottom + 2 * inset;
    final short = await resize(initial.height + margins + 20);
    expect(short.size, initial.size);
    expect(short.top, closeTo(_safeTop + inset, 0.1));

    const height = 260.0;
    final tiny = await resize(height);
    expect(tiny.top, closeTo(_safeTop + inset, 0.1));
    expect(tiny.bottom, closeTo(height - _safeBottom - inset, 0.1));
    expect(tiny.center.dx, closeTo(_phone.width / 2, 0.1));
    expect(find.text('举报内容').hitTestable(), findsOneWidget);
    expect(find.text('提交举报').hitTestable(), findsNothing);
    await tester.drag(find.text('举报内容'), const Offset(0, -220));
    await tester.pumpAndSettle();
    expect(_surface(tester), tiny);
    _expectButtonsAboveKeyboard(tester);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(await result, isNull);
    expect(tester.takeException(), isNull);
  });

  if (const bool.fromEnvironment('EXPORT_REPORT_DIALOG')) {
    group('举报弹窗审阅图', _review);
  }
}

Widget _feed() => SingleChildScrollView(
  padding: EdgeInsets.fromLTRB(
    LayoutTheme.list.paddingLeft,
    LayoutTheme.list.paddingTop,
    LayoutTheme.list.paddingRight,
    LayoutTheme.list.paddingBottom,
  ),
  child: const Column(
    children: [
      PostCard(
        post: Post(
          id: 41,
          title: '雨后的操场',
          content: '傍晚从图书馆出来，刚好看见一道彩虹。大家都在抬头看天。',
          createdAt: '今天 18:12',
        ),
        comments: [
          Comment(id: 81, postId: 41, content: '我在北门也看到了！', createdAt: '18:15'),
        ],
      ),
      PostCard(
        post: Post(
          id: 42,
          title: '周末去看展',
          content: '第一次去市美术馆，想看二楼的水彩展。从地铁站出来走哪个门比较近？',
          createdAt: '今天 17:40',
        ),
        comments: [
          Comment(id: 82, postId: 42, content: '东门近，记得预约。', createdAt: '17:52'),
          Comment(id: 83, postId: 42, content: '谢谢，已经约好啦。', createdAt: '17:58'),
        ],
      ),
      PostCard(
        post: Post(
          id: 43,
          title: '今天的午饭',
          content: '食堂新出了番茄牛肉面，汤里还有一大勺炖得软软的番茄。',
          createdAt: '今天 12:15',
        ),
      ),
      PostCard(
        post: Post(
          id: 44,
          title: '晨跑路线',
          content: '从东门沿湖边走一圈有多远？打算明天早上试试这条路线。',
          createdAt: '今天 09:02',
        ),
      ),
    ],
  ),
);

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

  for (final name in ['empty-light', 'filled-dark', 'keyboard-light']) {
    testWidgets(name, (tester) async {
      const ratio = 3.0;
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = _phone * ratio;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      final shadows = debugDisableShadows;
      try {
        debugDisableShadows = false;
        await tester.pumpWidget(
          _app(capture: key, dark: name == 'filled-dark'),
        );
        final result = _open(tester);
        await tester.pumpAndSettle();
        if (name != 'empty-light') {
          await _showKeyboard(tester, 320);
          tester.testTextInput.enterText('这条内容重复发送了多次广告，影响正常讨论。');
          await tester.pumpAndSettle();
          if (name == 'filled-dark') {
            await _dismissKeyboard(tester);
          } else {
            _expectCaretVisible(tester);
            _expectButtonsAboveKeyboard(tester);
          }
        }
        await _saveReview(tester, key, name);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(await result, isNull);
      } finally {
        debugDisableShadows = shadows;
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
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(
      pixelRatio: tester.view.devicePixelRatio,
    );
    try {
      final data = (await image.toByteData(format: ImageByteFormat.png))!;
      final file = File('../screenshot/report-dialog/$name.png');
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
