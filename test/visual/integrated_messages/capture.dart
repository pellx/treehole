import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/services/messages/dm_inbox.service.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';

import '../message_review/review_asset_bundle.dart';
import 'mailbox.dart';

const _font = String.fromEnvironment('MESSAGE_LAYOUT_FONT');
const _output = String.fromEnvironment('INTEGRATED_MESSAGES_OUTPUT');
const _family = 'IntegratedSC';
const _ratio = 2.625;
const _size = Size(1080, 2400);
final _assets = ReviewAssetBundle();

// 除了 Flutter 组件测试自带的 HTTP 隔离，还将任何意外创建客户端的行为记为失败。
class _OfflineOnly extends HttpOverrides {
  int attempts = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    attempts++;
    throw UnsupportedError('合成消息测试不允许网络访问');
  }
}

void configureCapture() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final previous = HttpOverrides.current;
    final offline = _OfflineOnly();
    HttpOverrides.global = offline;
    addTearDown(() {
      HttpOverrides.global = previous;
      expect(offline.attempts, 0);
    });
  });
  setUpAll(() async {
    if (_output.isNotEmpty) {
      expect(_font, isNotEmpty, reason: '导出中文图片必须提供 MESSAGE_LAYOUT_FONT');
    }
    if (_font.isEmpty) return;
    final bytes = File(_font).readAsBytes().then(ByteData.sublistView);
    await (FontLoader(_family)..addFont(bytes)).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
}

ThemeData _theme(bool dark) {
  final colors = dark ? AppColors.dark : AppColors.light;
  final common = colors.common;
  return ThemeData(
    platform: TargetPlatform.android,
    fontFamily: _font.isEmpty ? null : _family,
    colorScheme: (dark ? const ColorScheme.dark() : const ColorScheme.light())
        .copyWith(
          primary: common.green,
          onPrimary: dark ? Colors.black : Colors.white,
          surface: common.surface,
          onSurface: common.onSurface,
        ),
    scaffoldBackgroundColor: common.background,
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: common.green,
      selectionColor: common.green.withValues(alpha: .3),
      selectionHandleColor: common.green,
    ),
    extensions: [colors],
  );
}

class MessagePreview {
  MessagePreview(this.tester, this.dark, this.api);

  final WidgetTester tester;
  final bool dark;
  final SyntheticInbox api;
  final _boundary = GlobalKey();
  final _messages = GlobalKey<MessagesPageState>();

  Future<void> open() async {
    final view = tester.view;
    view.devicePixelRatio = _ratio;
    view.physicalSize = _size;
    view.padding = view.viewPadding = const FakeViewPadding(
      top: _ratio * 24,
      bottom: _ratio * 24,
    );
    addTearDown(view.reset);
    addTearDown(() {
      DmInboxService.unread.value = 0;
      DmInboxService.hasUnread.value = false;
    });
    // 只挂接 MainShell 的消息 tab 与真实底栏，不启动推送、登录、广场预加载等后台工作。
    await tester.pumpWidget(
      RepaintBoundary(
        key: _boundary,
        child: DefaultAssetBundle(
          bundle: _assets,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            theme: _theme(dark),
            home: Scaffold(
              body: MessagesPage(
                key: _messages,
                api: api,
                debugHasSession: true,
              ),
              bottomNavigationBar: AnimatedBuilder(
                animation: Listenable.merge([
                  DmInboxService.unread,
                  DmInboxService.hasUnread,
                ]),
                builder: (context, _) => AppBottomNav(
                  currentIndex: 2,
                  labels: const ['广场', '收藏', '消息', '我的'],
                  unreadCount: DmInboxService.unread.value,
                  hasUnread: DmInboxService.hasUnread.value,
                  onTap: (_) => fail('不应离开消息页'),
                  onPublishTap: () => _messages.currentState!.compose(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('南风'), findsOneWidget);
    expect(api.listLoads, 1);
  }

  Future<void> tap(Finder target) async {
    await tester.tap(target.hitTestable());
    await tester.pumpAndSettle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> _loadImages(String name) async {
    final images = find.byType(Image).evaluate().toList();
    await tester.runAsync(() async {
      for (final element in images) {
        final provider = (element.widget as Image).image;
        Object? error;
        await precacheImage(provider, element, onError: (e, _) => error = e);
        expect(error, isNull, reason: '$name $provider');
      }
    });
    expect(tester.takeException(), isNull);
    await tester.pump();
    for (final raw in tester.widgetList<RawImage>(find.byType(RawImage))) {
      expect(raw.image, isNotNull, reason: '$name 仍有图片未解码');
    }
  }

  Future<void> shot(String slug) async {
    expect(tester.takeException(), isNull, reason: slug);
    if (_output.isEmpty) return;
    final name = '$slug-${dark ? 'dark' : 'light'}.png';
    await _loadImages(name);
    // AppBottomNav 的数字独立指定了无字族的 Badge 样式。仅导出时为其补齐
    // 中文字体，防止测试引擎用 Ahem 方块替代数字，不改文案、色彩或字号。
    final badges = find.descendant(
      of: find.byType(AppBottomNav),
      matching: find.textContaining(RegExp(r'^\d+\+?$')),
    );
    for (final paragraph in tester.renderObjectList<RenderParagraph>(badges)) {
      final span = paragraph.text as TextSpan;
      if (span.style?.fontFamily == null) {
        paragraph.text = TextSpan(
          text: span.text,
          style: span.style!.copyWith(fontFamily: _family),
        );
      }
    }
    await tester.pump();
    final boundary =
        _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: _ratio);
      try {
        expect(image.width, _size.width);
        expect(image.height, _size.height);
        final data = (await image.toByteData(format: ImageByteFormat.png))!;
        final file = File('$_output/$name');
        await file.parent.create(recursive: true);
        await file.create(exclusive: true);
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    });
    expect(tester.takeException(), isNull, reason: name);
  }
}
