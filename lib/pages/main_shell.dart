import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/account/account_display.dart';
import '../services/app_tab_request.dart';
import '../services/messages/dm_inbox.service.dart';
import '../services/messages/dm_notification.service.dart';
import '../services/messages/push.service.dart';
import '../services/realtime.service.dart';
import '../storage/credential.storage.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/app_confirm_dialog.dart';
import '../widgets/app_toast.dart';
import 'account/user_page.dart';
import 'favorites/favorites_page.dart';
import 'messages/messages_page.dart';
import 'post/post_create_page.dart';
import 'settings/settings_navigation.dart';
import 'square/square_page.dart';

/// 应用主外壳：底部导航栏 + 各 Tab 内容
class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(PushService.start());
      unawaited(DmInboxService.refresh());
    }
  }

  StreamSubscription? _dmSubscription;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DmNotificationService.onOpenMessages = () {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _currentIndex = 2);
      DmInboxService.refresh();
    };
    unawaited(PushService.start());
    unawaited(DmNotificationService.initialize().catchError((_) {}));
    CredentialStorage.owner.addListener(DmInboxService.reset);
    accountDisplayEpoch.addListener(_accountChanged);
    _dmSubscription = RealtimeService.instance.dmEvents.listen((event) async {
      if (event.sessionId != CredentialStorage.current?.id) return;
      unawaited(DmInboxService.refresh());
      // 连接就绪和系统通知也要更新角标，但不是私信。所有 tab 的提示统一走提醒设置。
      final id = event.conversationId;
      final foreground = _inForeground;
      String? message;
      if (id == null || id == 0) {
        final reminder = await DmNotificationService.systemReminder(
          event.sessionId,
          baseline: id == null,
        );
        if (id == 0) message = reminder;
      } else if (id > 0 && event.notify) {
        if (foreground
            ? DmInboxService.visibleConversationId == id
            : PushService.ready) {
          return;
        }
        final shown = await DmNotificationService.show(
          event.sessionId,
          id,
          foreground: foreground,
          canShowBackground: () =>
              mounted &&
              !_inForeground &&
              !PushService.ready &&
              DmInboxService.visibleConversationId != id,
        );
        if (shown && DmInboxService.visibleConversationId != id) {
          message = '收到一条新消息';
        }
      }
      if (mounted &&
          foreground &&
          _inForeground &&
          message != null &&
          event.sessionId == CredentialStorage.current?.id) {
        showAppToast(context, message: message);
      }
    });
    _primeSystemReminders();
    DmInboxService.refresh();
    AppTabRequest.pending.addListener(_onTabRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_remindNotificationPermission());
    });
  }

  Future<void> _remindNotificationPermission() async {
    if (!DmNotificationService.supportsNotifications) return;
    try {
      if (!await DmNotificationService.consumeStartupReminder() || !mounted) {
        return;
      }
      final enabled = await DmNotificationService.permissionEnabled();
      if (!mounted || enabled == true) return;
      final confirmed = await showAppConfirmDialog(
        context,
        title: '开启消息通知',
        message: '开启消息通知，及时收到新私信提醒。之后也可在消息页点击铃铛调整。',
        cancelText: '暂不开启',
        confirmText: '开启通知',
      );
      if (!mounted || confirmed != true) return;
      await DmNotificationService.requestPermission();
    } catch (_) {
      if (mounted) {
        showAppToast(context, message: '暂时无法请求通知权限，可在消息页点击铃铛开启');
      }
    }
  }

  bool get _inForeground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _primeSystemReminders() {
    final sessionId = CredentialStorage.current?.id;
    if (sessionId == null) return;
    unawaited(DmNotificationService.systemReminder(sessionId, baseline: true));
  }

  void _accountChanged() {
    if (CredentialStorage.current == null) return;
    _primeSystemReminders();
    unawaited(PushService.start());
    unawaited(DmInboxService.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dmSubscription?.cancel();
    AppTabRequest.pending.removeListener(_onTabRequested);
    CredentialStorage.owner.removeListener(DmInboxService.reset);
    accountDisplayEpoch.removeListener(_accountChanged);
    DmNotificationService.onOpenMessages = null;
    super.dispose();
  }

  int _currentIndex = 0;
  final _homeKey = GlobalKey<SquarePageState>();
  final _favoritesKey = GlobalKey();
  final _messagesKey = GlobalKey<MessagesPageState>();
  final _userKey = GlobalKey();

  static const _labels = ['广场', '收藏', '消息', '我的'];

  Future<void> _openCreatePost() async {
    HapticFeedback.lightImpact();
    final result = await Navigator.of(
      context,
    ).push<bool>(topDownRoute(const PostCreatePage()));
    if (result == true && mounted) {
      // 发布成功后切回主页默认分类并刷新
      setState(() => _currentIndex = 0);
      _homeKey.currentState?.resetToDefault();
    }
  }

  void _onTap(int index) {
    DmInboxService.refresh();
    if (index != _currentIndex) {
      HapticFeedback.lightImpact();
      setState(() => _currentIndex = index);
    }
  }

  /// 消息模块测试页要求跳到某个 Tab（目前只有「消息」）。
  void _onTabRequested() {
    final index = AppTabRequest.pending.value;
    if (index == null || !mounted) return;
    AppTabRequest.pending.value = null;
    if (index >= 0 && index <= 3) _onTap(index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      SquarePage(key: _homeKey),
      FavoritesPage(key: _favoritesKey),
      MessagesPage(key: _messagesKey, active: _currentIndex == 2),
      UserPage(key: _userKey),
    ];

    return Scaffold(
      body: IndexedStack(index: _currentIndex, children: pages),
      bottomNavigationBar: AnimatedBuilder(
        animation: Listenable.merge([
          DmInboxService.unread,
          DmInboxService.hasUnread,
        ]),
        builder: (context, _) => AppBottomNav(
          unreadCount: DmInboxService.unread.value,
          hasUnread: DmInboxService.hasUnread.value,
          currentIndex: _currentIndex,
          onTap: _onTap,
          onPublishTap: _currentIndex == 2
              ? () => _messagesKey.currentState?.compose()
              : _openCreatePost,
          labels: _labels,
        ),
      ),
    );
  }
}
