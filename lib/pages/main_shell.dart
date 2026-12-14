import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/account/account_display.dart';
import '../services/app_tab_request.dart';
import '../services/messages/dm_inbox.service.dart';
import '../services/messages/dm_notification.service.dart';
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

class _MainShellState extends State<MainShell> {
  StreamSubscription? _dmSubscription;
  @override
  void initState() {
    super.initState();
    DmNotificationService.onOpenMessages = () {
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() => _currentIndex = 2);
      DmInboxService.refresh();
    };
    unawaited(DmNotificationService.initialize().catchError((_) {}));
    RealtimeService.instance.connectionLabel.addListener(_connectionChanged);
    accountDisplayEpoch.addListener(_accountChanged);
    _dmSubscription = RealtimeService.instance.dmEvents.listen((event) {
      DmInboxService.refresh();
      if (event.notify &&
          event.conversationId != null &&
          !(DmInboxService.visibleConversationId == event.conversationId &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed)) {
        unawaited(DmNotificationService.show(event.sessionId, event.conversationId!));
        if (mounted &&
            _currentIndex != 2 &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          showAppToast(context, message: '收到一条新私信');
        }
      }
    });
    DmInboxService.refresh();
    AppTabRequest.pending.addListener(_onTabRequested);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_remindNotificationPermission());
    });
  }

  Future<void> _remindNotificationPermission() async {
    if (!DmNotificationService.supportsNotifications) return;
    try {
      if (!await DmNotificationService.consumeStartupReminder() || !mounted) return;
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

  void _connectionChanged() {
    if (RealtimeService.instance.connectionLabel.value != '未连接') return;
    // 只有登录态真正消失（退出登录或会话被清除）时才清空未读与系统通知。
    // 网络抖动导致短暂断线时保留已确认的未读数，恢复连接后由 refresh 校正，
    // 否则用户会看到角标和通知凭空消失。
    unawaited(
      CredentialStorage.getSessionId().then((id) {
        if (id != null) return;
        DmInboxService.unread.value = 0;
        DmInboxService.hasUnread.value = false;
        unawaited(DmNotificationService.clear());
      }).catchError((_) {}),
    );
  }

  /// 退出登录或被踢下线后账号展示会刷新：此时按登录态清空角标或重新拉取，
  /// 避免 MainShell 一直显示上一个账号的未读数。
  void _accountChanged() {
    unawaited(
      CredentialStorage.getSessionId().then((id) async {
        if (id == null) {
          DmInboxService.reset();
          await DmNotificationService.clear();
        } else {
          await DmInboxService.refresh();
        }
      }).catchError((_) {}),
    );
  }

  @override
  void dispose() {
    _dmSubscription?.cancel();
    AppTabRequest.pending.removeListener(_onTabRequested);
    RealtimeService.instance.connectionLabel.removeListener(_connectionChanged);
    accountDisplayEpoch.removeListener(_accountChanged);
    DmNotificationService.onOpenMessages = null;
    super.dispose();
  }

  int _currentIndex = 0;
  final _homeKey = GlobalKey<SquarePageState>();
  final _favoritesKey = GlobalKey();
  final _messagesKey = GlobalKey();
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
        animation: Listenable.merge([DmInboxService.unread, DmInboxService.hasUnread]),
        builder: (context, _) => AppBottomNav(
          unreadCount: DmInboxService.unread.value,
          hasUnread: DmInboxService.hasUnread.value,
          currentIndex: _currentIndex,
          onTap: _onTap,
          onPublishTap: _openCreatePost,
          labels: _labels,
        ),
      ),
    );
  }
}
