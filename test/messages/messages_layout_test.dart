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

  for (final width in [360.0, 390.0]) {
    testWidgets('消息主页按参考图对齐快捷入口、聚合行和私信 ($width)', (tester) async {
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

      // 原图 1216 px 宽，以标题中心为纵向基准，避开系统状态栏差异。
      final title = tester.getCenter(find.text('消息'));
      final scale = width / 1216;
      void checkCenter(Finder finder, int x, int y) {
        final center = tester.getCenter(finder);
        expect(center.dx, closeTo(x * scale, 1), reason: '$finder 左右位置');
        expect(
          center.dy,
          closeTo(title.dy + (y - 212) * scale, 1),
          reason: '$finder 上下位置',
        );
      }

      expect(title.dx, closeTo(width / 2, 1));
      checkCenter(find.byIcon(Icons.notifications_none), 84, 212);
      checkCenter(find.byIcon(Icons.done_all), 978, 212);
      checkCenter(find.byIcon(Icons.more_vert), 1132, 212);
      checkCenter(find.byIcon(Icons.chat_bubble_rounded), 270, 444);
      checkCenter(find.byIcon(Icons.campaign_rounded), 608, 444);
      checkCenter(find.byIcon(Icons.verified_user_rounded), 946, 444);
      checkCenter(find.text('回复'), 270, 575);
      checkCenter(find.text('公告'), 608, 575);
      checkCenter(find.text('审核'), 946, 575);
      checkCenter(find.byIcon(Icons.security), 124, 767);
      checkCenter(find.byIcon(Icons.mark_email_unread_outlined), 124, 1016);
      checkCenter(find.byType(UserAvatar).first, 124, 1265);
      checkCenter(find.byType(UserAvatar).last, 124, 1514);
      for (final label in ['账号安全', '登录提醒', '消息请求', '同桌', '好的，已经收到。']) {
        expect(tester.getTopLeft(find.text(label)).dx, closeTo(248 * scale, 1));
      }
      final name = tester.getCenter(find.text('同桌'));
      final preview = tester.getCenter(find.text('好的，已经收到。'));
      expect(preview.dy - name.dy, closeTo(81 * scale, 1));
      final time = tester.getRect(find.text('14分钟前'));
      expect(time.right, closeTo(1159 * scale, 1));
      expect(time.center.dy, closeTo(name.dy, 1));
      final lines = find.byType(Divider);
      expect(lines, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        final line = tester.getRect(lines.at(i));
        expect(line.left, closeTo(248 * scale, 1));
        expect(
          line.center.dy,
          closeTo(title.dy + (891 + 249 * i - 212) * scale, 1),
        );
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
        expect(find.byType(DmConversationTile), findsNWidgets(3));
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
        final moderation = tester.getCenter(find.text('审核'));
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
        expect(find.byIcon(Icons.notifications_off_outlined), findsOneWidget);
        expect(find.byIcon(Icons.push_pin), findsOneWidget);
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
    expect(tester.getTopLeft(shortcuts).dy, lessThan(before));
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
    await tester.tap(find.text('审核'));
    expect(opened, ['reply:帖子回复', 'moderation:审核与举报']);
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
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: fontPath.isEmpty ? null : 'LayoutPreview',
          extensions: const [AppColors.dark],
        ),
        home: RepaintBoundary(
          key: boundaryKey,
          child: MessagesPage(api: _LayoutApi()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    if (const bool.fromEnvironment('CAPTURE_MESSAGE_LAYOUT')) {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ImageByteFormat.png);
        await Directory('build/message-layout').create(recursive: true);
        await File(
          'build/message-layout/messages-dark.png',
        ).writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }
  });
}
