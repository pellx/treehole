import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/services/account/account_display.dart';
import 'package:treehole/services/messages/dm.service.dart';
import 'package:treehole/services/messages/dm_notification.service.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/messages/dm_theme.dart';
import 'package:treehole/theme/messages/messages_theme.dart';
import 'package:treehole/widgets/account/user_avatar.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/messages/dm_conversation_tile.dart';
import 'package:treehole/widgets/messages/message_inbox_shortcuts.dart';

class _ReadAllApi extends _LayoutApi {
  int markAllReadCalls = 0;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (path == 'read-all') {
      markAllReadCalls++;
      return {};
    }
    return super.request(path, body: body);
  }
}

class _LayoutApi implements DmService {
  @override
  int get sessionId => 12;
  @override
  String get accountKey => 'layout-test';

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async => {
    'user_id': 1,
    'items': [
      for (var i = 0; i < 3; i++)
        {
          'id': i + 1,
          'peer_user_id': i + 2,
          'last_seq': 5,
          'updated_at': DateTime.now()
              .toUtc()
              .subtract(Duration(minutes: 12 + i))
              .toIso8601String(),
          'peer': {
            'user_display_id': i == 0
                ? '林同学'
                : i == 1
                ? '一个很长很长的用户昵称用于验证单行截断'
                : '同桌',
            'avatar_url': null,
            if (const bool.fromEnvironment('CAPTURE_MESSAGE_LAYOUT') && i != 1)
              'avatar_asset': i == 0
                  ? 'assets/mu/mu-think.png'
                  : 'assets/mu/mu-flower.png',
          },
          'last_message': {
            'content': i == 0
                ? '可以的，我们明天再聊。'
                : i == 1
                ? '这是一条很长的消息，用来确认小屏幕上摘要不会挤占时间和未读标记。'
                : '好的，已经收到。',
            'created_at': DateTime.now()
                .toUtc()
                .subtract(Duration(minutes: 12 + i))
                .toIso8601String(),
          },
          'unread_count': i == 1
              ? 37
              : i == 0
              ? 5
              : 0,
          'muted': i == 1,
          'pinned': i == 0,
        },
    ],
    'next_before_id': null,
  };

  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async => {
    'counts': {'reply': 2, 'announcement': 0, 'moderation': 1},
  };

  @override
  void close() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GroupedApi extends _LayoutApi {
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final data = await super.request(path, body: body);
    final items = data['items'] as List;
    items.first['pinned'] = false;
    items.first['is_request'] = true;
    data['security'] = {
      'content': '登录提醒',
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    return data;
  }
}

class _EmptyGroupedApi extends _LayoutApi {
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async => {
    'user_id': 1,
    'items': <Map<String, dynamic>>[],
    'next_before_id': null,
  };

  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async => {
    'counts': {'reply': 0, 'announcement': 0, 'moderation': 0},
  };
}

class _ErrorApi extends _LayoutApi {
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async => throw StateError('消息测试失败');
}

class _RetainedApi implements DmService {
  final refresh = Completer<Map<String, dynamic>>();
  int conversationCalls = 0;
  final systemPaths = <String>[];

  @override
  int get sessionId => 12;
  @override
  String get accountKey => 'retained-test';
  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) {
    if (!path.startsWith('conversations')) return Future.value({});
    conversationCalls++;
    if (conversationCalls > 1) return refresh.future;
    return Future.value({
      'user_id': 1,
      'items': [
        {
          'id': 7,
          'peer_user_id': 8,
          'peer': {'user_display_id': '后台预载的会话'},
          'last_message': {'content': '上一条私信'},
          'unread_count': 0,
        },
      ],
      'next_before_id': null,
    });
  }

  @override
  Future<Map<String, dynamic>> systemRequest(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    systemPaths.add(path);
    return path == 'summary'
        ? {
            'counts': {'reply': 0, 'announcement': 0, 'moderation': 0},
          }
        : {'items': <Map<String, dynamic>>[], 'next_before_id': null};
  }

  @override
  void close() {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(() {
    DmNotificationService.debugPermissionStatus = null;
  });

  testWidgets('messages load offscreen and remain visible during tab refresh', (
    tester,
  ) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    final api = _RetainedApi();
    final active = ValueNotifier(false);
    addTearDown(active.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: ValueListenableBuilder<bool>(
          valueListenable: active,
          builder: (context, value, _) => MessagesPage(api: api, active: value),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('后台预载的会话'), findsOneWidget);
    expect(api.conversationCalls, 1);
    expect(api.systemPaths, ['summary']);
    active.value = true;
    await tester.pump();
    await tester.pump();
    expect(api.conversationCalls, 2);
    expect(find.text('后台预载的会话'), findsOneWidget);
    api.refresh.complete({
      'user_id': 1,
      'items': <Map<String, dynamic>>[],
      'next_before_id': null,
    });
    await tester.pumpAndSettle();
  });

  testWidgets('account change immediately clears the previous inbox', (
    tester,
  ) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    final api = _RetainedApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('后台预载的会话'), findsOneWidget);

    accountDisplayEpoch.value++;
    await tester.pump();
    expect(find.text('后台预载的会话'), findsNothing);
    api.refresh.complete({
      'user_id': 2,
      'items': <Map<String, dynamic>>[],
      'next_before_id': null,
    });
    await tester.pumpAndSettle();
  });

  testWidgets('消息主页点击无水波纹，一键已读取消或返回不清除，确认只提交一次', (tester) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    final api = _ReadAllApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: api),
      ),
    );
    await tester.pumpAndSettle();
    const pressed = {WidgetState.pressed};
    final buttons = tester.widgetList<IconButton>(find.byType(IconButton));
    expect(buttons, hasLength(3));
    for (final button in buttons) {
      expect(button.style!.overlayColor!.resolve(pressed), Colors.transparent);
      expect(button.style!.splashFactory, NoSplash.splashFactory);
    }
    for (final type in [MessageInboxShortcuts, DmConversationTile]) {
      final areas = tester.widgetList<InkWell>(
        find.descendant(of: find.byType(type), matching: find.byType(InkWell)),
      );
      expect(areas, hasLength(type == MessageInboxShortcuts ? 3 : 5));
      for (final area in areas) {
        expect(area.overlayColor!.resolve(pressed), Colors.transparent);
        expect(area.splashFactory, NoSplash.splashFactory);
      }
    }
    for (final action in ['取消', '返回', '标为已读']) {
      await tester.tap(find.byIcon(Icons.done_all));
      await tester.pumpAndSettle();
      expect(find.text('一键已读'), findsOneWidget);
      expect(find.text('将所有私信和通知标为已读？'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('标为已读'), findsOneWidget);
      expect(api.markAllReadCalls, 0);
      if (action == '返回') {
        await tester.binding.handlePopRoute();
      } else {
        await tester.tap(find.text(action));
      }
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsNothing);
      expect(api.markAllReadCalls, action == '标为已读' ? 1 : 0);
    }
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('空消息仍显示消息请求和账号安全入口', (tester) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: _EmptyGroupedApi()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DmConversationTile), findsNWidgets(2));
    expect(find.text('消息请求'), findsOneWidget);
    expect(find.text('在这里查看收到的消息请求'), findsOneWidget);
    expect(find.text('账号安全'), findsOneWidget);
    expect(find.text('在这里查看登录和账号安全提醒'), findsOneWidget);
    expect(find.text('还没有私信会话'), findsNothing);

    await tester.tap(find.text('消息请求'));
    await tester.pumpAndSettle();
    expect(find.text('暂无消息请求'), findsOneWidget);
  });

  testWidgets('已有登录态但消息尚未就绪不跳登录', (tester) async {
    DmNotificationService.debugPermissionStatus = () async => false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: _ErrorApi(), debugHasSession: true),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.chat_bubble_rounded));
    await tester.pump();
    expect(find.text('消息仍在加载，请稍后重试'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  for (final width in [360.0, 390.0, 411.0]) {
    testWidgets('消息主页按参考图对齐快捷入口、聚合行和私信 ($width)', (tester) async {
      const safeTop = 34.7;
      tester.view.padding = const FakeViewPadding(top: safeTop);
      addTearDown(tester.view.resetPadding);
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      DmNotificationService.debugPermissionStatus = () async => false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: MessagesPage(api: _GroupedApi()),
        ),
      );
      await tester.pumpAndSettle();

      // 实测坐标以安全区下沿为原点；不同宽度下仅入口水平分布和铃铛偏移随屏宽变化。
      void checkCenter(Finder finder, double x, double y) {
        final center = tester.getCenter(finder);
        expect(center.dx, closeTo(x, 0.5), reason: '$finder 左右位置');
        expect(center.dy - safeTop, closeTo(y, 0.5), reason: '$finder 上下位置');
      }

      checkCenter(find.text('消息'), width / 2, 22);
      checkCenter(
        find.descendant(
          of: find.byKey(const Key('inbox-bell')),
          matching: find.byIcon(Icons.notifications_off_outlined),
        ),
        25 + width * 0.02,
        22,
      );
      checkCenter(find.byIcon(Icons.done_all), width - 68, 22);
      checkCenter(find.byIcon(Icons.more_horiz_rounded), width - 24, 22);
      for (final (icon, label, x) in const [
        (Icons.chat_bubble_rounded, '回复', 79.3),
        (Icons.campaign_rounded, '公告', 180.0),
        (Icons.mail_rounded, '通知', 280.7),
      ]) {
        checkCenter(find.byIcon(icon), width * x / 360, 88);
        checkCenter(find.text(label), width * x / 360, 125);
        expect(tester.widget<Text>(find.text(label)).style!.fontSize, 13.6);
        final plate = find
            .ancestor(of: find.byIcon(icon), matching: find.byType(Container))
            .first;
        expect(tester.getSize(plate), const Size.square(48));
        final decoration =
            tester.widget<Container>(plate).decoration! as BoxDecoration;
        expect(decoration.color, const Color(0xFFF7F9F9));
        expect(decoration.borderRadius, BorderRadius.circular(12));
      }
      final rows = find.byType(DmConversationTile);
      expect(tester.getTopLeft(rows.first).dy - safeTop, closeTo(147.3, 0.5));
      checkCenter(find.byIcon(Icons.mark_email_unread_outlined), 36, 182);
      checkCenter(find.byIcon(Icons.security), 36, 253);
      checkCenter(find.byType(UserAvatar).first, 36, 324);
      checkCenter(find.byType(UserAvatar).last, 36, 395);
      final avatarWidth = tester.getSize(find.byType(UserAvatar).first).width;
      expect(avatarWidth, 40);
      for (final icon in [Icons.security, Icons.mark_email_unread_outlined]) {
        final circle = find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(CircleAvatar),
        );
        expect(tester.getSize(circle).width, closeTo(avatarWidth * 0.97, 0.01));
      }
      for (final label in ['账号安全', '登录提醒', '消息请求', '同桌', '好的，已经收到。']) {
        expect(tester.getTopLeft(find.text(label)).dx, 71);
      }
      final name = tester.getCenter(find.text('同桌'));
      final preview = tester.getCenter(find.text('好的，已经收到。'));
      expect(preview.dy - name.dy, closeTo(23, 0.5));
      final time = tester.getRect(find.text('14分钟前'));
      expect(time.right, closeTo(width - 17, 0.1));
      expect(time.center.dy, closeTo(name.dy, 0.5));
      final lines = find.byType(Divider);
      expect(lines, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        final line = tester.getRect(lines.at(i));
        expect(tester.getSize(rows.at(i)).height, 71);
        expect(line.left, 71);
        expect(line.right, width);
        expect(tester.widget<Divider>(lines.at(i)).thickness, 0.5);
        expect(line.bottom - safeTop, closeTo(147 + 71 * (i + 1), 0.1));
      }
    });
  }

  for (final dark in [false, true]) {
    testWidgets(
      'message layout fits a narrow screen with large text (${dark ? 'dark' : 'light'})',
      (tester) async {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        DmNotificationService.debugPermissionStatus = () async => false;

        await tester.pumpWidget(
          MaterialApp(
            theme: (dark ? ThemeData.dark() : ThemeData.light()).copyWith(
              extensions: [dark ? AppColors.dark : AppColors.light],
            ),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(1.6)),
              child: child!,
            ),
            home: MessagesPage(api: _LayoutApi()),
          ),
        );
        expect(find.text('还没有私信会话'), findsNothing);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final header = tester.widget<AppAppBar>(find.byType(AppAppBar));
        expect(
          header.backgroundColor,
          dark
              ? MessagesTheme.headerBackgroundDark
              : MessagesTheme.headerBackgroundLight,
        );
        expect(find.byType(MessageInboxShortcuts), findsOneWidget);
        final tiles = find.byType(DmConversationTile);
        expect(tiles, findsNWidgets(5));
        expect(
          tester
              .widgetList<DmConversationTile>(tiles)
              .map((row) => row.group?.title ?? row.conversation['id']),
          [1, '消息请求', '账号安全', 2, 3],
        );
        for (final label in ['林同学', '消息请求', '账号安全']) {
          final title = tester.widget<Text>(find.text(label));
          expect(
            title.style!.color,
            dark ? const Color(0xFFF5F5F5) : const Color(0xFF18191C),
          );
        }
        for (final label in ['可以的，我们明天再聊。', '在这里查看收到的消息请求', '在这里查看登录和账号安全提醒']) {
          final summary = tester.widget<Text>(find.text(label));
          expect(summary.style!.fontSize, 13);
          expect(
            summary.style!.color,
            dark ? const Color(0xFFAAAAAA) : const Color(0xFF747474),
          );
        }
        for (final (icon, color) in const [
          (Icons.mark_email_unread_outlined, Colors.orange),
          (Icons.security, Colors.red),
        ]) {
          final glyph = find.byIcon(icon);
          final circle = find.ancestor(
            of: glyph,
            matching: find.byType(CircleAvatar),
          );
          expect(
            tester.widget<CircleAvatar>(circle).backgroundColor,
            Colors.white,
          );
          expect(tester.widget<Icon>(glyph).color, color);
        }
        final shortcutBottom = tester
            .getRect(find.byType(MessageInboxShortcuts))
            .bottom;
        final firstRow = tester.getRect(find.byType(DmConversationTile).first);
        final avatar = tester.getRect(find.byType(UserAvatar).first);
        // 320 dp 下参考图的头像上留白约 14 dp，放大文字后行高可以增加。
        expect(avatar.top - shortcutBottom, greaterThanOrEqualTo(14));
        expect(avatar.center.dy, closeTo(firstRow.center.dy, 1));
        final reply = tester.getCenter(find.text('回复'));
        final announcement = tester.getCenter(find.text('公告'));
        final moderation = tester.getCenter(find.text('通知'));
        expect(reply.dx, lessThan(announcement.dx));
        expect(announcement.dx, lessThan(moderation.dx));
        expect(find.text('林同学'), findsOneWidget);
        expect(find.text('可以的，我们明天再聊。'), findsOneWidget);
        const longPreview = '这是一条很长的消息，用来确认小屏幕上摘要不会挤占时间和未读标记。';
        final preview = tester.widget<Text>(find.text(longPreview));
        expect(preview.maxLines, 1);
        expect(preview.softWrap, false);
        expect(preview.overflow, TextOverflow.ellipsis);
        expect(
          tester.getSize(find.text(longPreview)).width,
          lessThanOrEqualTo(DmTheme.previewMaxWidth),
        );
        expect(find.text('37'), findsNothing);
        expect(
          tester.getRect(find.text('5')).right,
          greaterThan(
            tester.getRect(find.byType(DmConversationTile).first).right - 36,
          ),
        );
        expect(
          find.descendant(
            of: tiles,
            matching: find.byIcon(Icons.notifications_off_outlined),
          ),
          findsOneWidget,
        );
        final pin = tester.getRect(find.byIcon(Icons.push_pin));
        final nick = tester.getRect(find.text('林同学'));
        expect(nick.left, tester.getTopLeft(find.text('可以的，我们明天再聊。')).dx);
        expect(pin.left - nick.right, closeTo(5, 0.1));
        expect(pin.right, lessThan(tester.getTopLeft(find.text('12分钟前')).dx));
        final longName = find.text('一个很长很长的用户昵称用于验证单行截断');
        expect(tester.widget<Text>(longName).overflow, TextOverflow.ellipsis);
        expect(
          tester.getRect(longName).right,
          lessThan(tester.getTopLeft(find.text('13分钟前')).dx),
        );
        expect(find.text('消息加载中'), findsNothing);
        expect(find.text('正在获取私信'), findsNothing);
      },
    );
  }

  testWidgets('message shortcuts scroll together with conversations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DmNotificationService.debugPermissionStatus = () async => false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: _LayoutApi()),
      ),
    );
    await tester.pumpAndSettle();
    final shortcuts = find.byType(MessageInboxShortcuts);
    final before = tester.getTopLeft(shortcuts).dy;
    await tester.drag(find.byType(ListView), const Offset(0, -100));
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(shortcuts).dy;
    expect(after, lessThan(before));
    await tester.tap(find.byIcon(Icons.more_horiz_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);
    expect(find.text('发起私信'), findsOneWidget);
    expect(find.text('刷新消息'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getTopLeft(shortcuts).dy, after);
    await tester.tap(find.byIcon(Icons.done_all));
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(shortcuts).dy, after);
  });

  testWidgets('short labels open the existing full inbox titles', (
    tester,
  ) async {
    final opened = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: Scaffold(
          body: MessageInboxShortcuts(
            counts: const {},
            showUnread: false,
            onOpen: (category, title) => opened.add('$category:$title'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('回复'));
    await tester.tap(find.text('通知'));
    expect(opened, ['reply:帖子回复', 'moderation:通知']);
  });

  testWidgets('a conversation never falls back to a message count', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: const Scaffold(
          body: DmConversationTile(
            conversation: {
              'peer_user_id': 2,
              'peer': {'user_display_id': '对方'},
              'last_seq': 5,
              'unread_count': 0,
            },
          ),
        ),
      ),
    );
    expect(find.textContaining('共 5 条消息'), findsNothing);
    expect(find.text('无历史消息'), findsOneWidget);
  });

  testWidgets('render message page at a normal phone size', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    DmNotificationService.debugPermissionStatus = () async => true;
    const fontPath = String.fromEnvironment('MESSAGE_LAYOUT_FONT');
    if (fontPath.isNotEmpty) {
      await tester.runAsync(() async {
        final loader = FontLoader('LayoutPreview')
          ..addFont(
            Future.value(
              ByteData.sublistView(await File(fontPath).readAsBytes()),
            ),
          );
        await loader.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
      });
    }
    const light = bool.fromEnvironment('MESSAGE_LAYOUT_LIGHT');
    const mode = light ? 'light' : 'dark';
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            brightness: light ? Brightness.light : Brightness.dark,
            fontFamily: fontPath.isEmpty ? null : 'LayoutPreview',
            extensions: const [light ? AppColors.light : AppColors.dark],
          ),
          home: MessagesPage(api: _LayoutApi()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('CAPTURE_MESSAGE_LAYOUT')) {
      final avatars = find.byType(UserAvatar);
      final images = find.descendant(of: avatars, matching: find.byType(Image));
      expect(images, findsNWidgets(3));
      await tester.runAsync(() async {
        for (final element in images.evaluate()) {
          await precacheImage((element.widget as Image).image, element);
        }
      });
      await tester.pumpAndSettle();
      final decoded = find.descendant(
        of: avatars,
        matching: find.byType(RawImage),
      );
      expect(decoded, findsNWidgets(3));
      for (final image in tester.widgetList<RawImage>(decoded)) {
        expect(image.image, isNotNull);
      }

      Future<void> capture(String name) async {
        final boundary =
            boundaryKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          try {
            final bytes = await image.toByteData(format: ImageByteFormat.png);
            final file = File('build/message-layout/$name.png');
            await file.parent.create(recursive: true);
            await file.writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      await capture('messages-$mode');
      await tester.tap(find.byIcon(Icons.done_all));
      await tester.pumpAndSettle();
      expect(find.text('将所有私信和通知标为已读？'), findsOneWidget);
      await capture('messages-read-all-$mode');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
    }
  });
}
