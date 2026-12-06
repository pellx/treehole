import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treehole/pages/messages/messages_page.dart';
import 'package:treehole/services/dm_api.dart';
import 'package:treehole/services/dm_notifications.dart';
import 'package:treehole/services/account_display.dart';
import 'package:treehole/theme/app_colors.dart';
import 'package:treehole/theme/app_messages_theme.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/dm_conversation_tile.dart';
import 'package:treehole/widgets/message_inbox_shortcuts.dart';
import 'package:treehole/widgets/user_avatar.dart';

class _LayoutApi implements DmApi {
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

class _RetainedApi implements DmApi {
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

class _ComposeApi extends _LayoutApi {
  final int userId;
  var submitted = 0;
  _ComposeApi(this.userId);

  @override
  String get accountKey => 'compose:$userId';

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (body != null) {
      submitted++;
      throw StateError('unexpected submission');
    }
    return {'user_id': userId, 'items': [], 'next_before_id': null};
  }
}

class _PagedApi extends _LayoutApi {
  final readAll = Completer<Map<String, dynamic>>();
  bool clearing = false;

  @override
  Future<Map<String, dynamic>> request(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    if (path == 'read-all') {
      clearing = true;
      return readAll.future;
    }
    final firstPage = path == 'conversations';
    final data = await super.request(path);
    final items = data['items'] as List<Map<String, dynamic>>;
    return {
      ...data,
      'items': firstPage ? items.take(1).toList() : items.skip(1).toList(),
      'next_before_id': firstPage ? 1 : null,
    };
  }
}

void main() {
  tearDown(() {
    DmNotifications.debugPermissionStatus = null;
  });

  testWidgets('messages load offscreen and remain visible during tab refresh', (
    tester,
  ) async {
    DmNotifications.debugPermissionStatus = () async => false;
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
    expect(
      api.systemPaths,
      containsAll([
        '?category=reply',
        '?category=announcement',
        '?category=moderation',
      ]),
    );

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
    DmNotifications.debugPermissionStatus = () async => false;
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

  testWidgets(
    'a direct message dialog cannot submit after its account changes',
    (tester) async {
      DmNotifications.debugPermissionStatus = () async => false;
      final first = _ComposeApi(1);
      final second = _ComposeApi(2);
      final api = ValueNotifier<DmApi>(first);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: ValueListenableBuilder<DmApi>(
            valueListenable: api,
            builder: (_, value, _) => MessagesPage(api: value),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '发起私信'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '42');
      api.value = second;
      await tester.pump();
      notifyAccountDisplayChanged();
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始聊天'));
      await tester.pumpAndSettle();
      expect(first.submitted, 0);
      expect(second.submitted, 0);
    },
  );

  testWidgets('loading another conversation page retains the first page', (
    tester,
  ) async {
    DmNotifications.debugPermissionStatus = () async => false;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [AppColors.light]),
        home: MessagesPage(api: _PagedApi()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('林同学'), findsOneWidget);
    await tester.tap(find.text('加载更多会话'));
    await tester.pumpAndSettle();
    expect(find.text('林同学'), findsOneWidget);
    expect(find.text('同桌'), findsOneWidget);
  });

  testWidgets(
    'a late read-all response leaves the newly selected inbox unread',
    (tester) async {
      DmNotifications.debugPermissionStatus = () async => false;
      final first = _PagedApi();
      final api = ValueNotifier<DmApi>(first);
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: ValueListenableBuilder<DmApi>(
            valueListenable: api,
            builder: (_, value, _) => MessagesPage(api: value),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('一键清理未读'));
      await tester.pump();
      expect(first.clearing, isTrue);
      api.value = _LayoutApi();
      await tester.pump();
      notifyAccountDisplayChanged();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DmConversationTile>(find.byType(DmConversationTile).first)
            .conversation['unread_count'],
        5,
      );
      first.readAll.complete({});
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<DmConversationTile>(find.byType(DmConversationTile).first)
            .conversation['unread_count'],
        5,
      );
      expect(find.text('已清理未读消息'), findsNothing);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'message layout fits a narrow screen with large text (${dark ? 'dark' : 'light'})',
      (tester) async {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        DmNotifications.debugPermissionStatus = () async => false;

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
              ? AppMessagesTheme.headerBackgroundDark
              : AppMessagesTheme.headerBackgroundLight,
        );
        expect(find.byType(MessageInboxShortcuts), findsOneWidget);
        expect(find.byType(DmConversationTile), findsNWidgets(3));
        final shortcutBottom = tester
            .getRect(find.byType(MessageInboxShortcuts))
            .bottom;
        final avatarTop = tester.getRect(find.byType(UserAvatar).first).top;
        expect(
          avatarTop - shortcutBottom,
          closeTo(AppMessagesTheme.conversationFirstTopPadding, 1),
        );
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
          lessThanOrEqualTo(AppMessagesTheme.conversationPreviewMaxWidth),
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
    DmNotifications.debugPermissionStatus = () async => false;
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
    DmNotifications.debugPermissionStatus = () async => true;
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
