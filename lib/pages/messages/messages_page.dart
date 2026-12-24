import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/material.dart';

import '../../debug/messages/dm_mock_chat_page.dart';
import '../../debug/messages/dm_mock_data.dart';
import '../../models/messages/conversation.model.dart';
import '../../services/account/account_display.dart';
import '../../services/account/session.service.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../services/messages/message_sync.service.dart';
import '../../services/realtime.service.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/dm_theme.dart';
import '../../theme/messages/messages_theme.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/account/sms_primary_button.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/messages/dm_conversation_tile.dart';
import '../../widgets/messages/message_inbox_shortcuts.dart';
import '../../widgets/messages/message_refresh.dart';
import '../../widgets/page_prompt.dart';
import '../account/register_page.dart';
import '../settings/notification_settings_page.dart';
import '../settings/settings_navigation.dart';
import 'dm_chat_page.dart';
import 'dm_compose.dart';
import 'inbox_actions.dart';
import 'system_inbox_page.dart';

class MessagesPage extends StatefulWidget {
  final bool active;
  final DmService? api;
  @visibleForTesting
  final bool? debugHasSession;
  const MessagesPage({
    super.key,
    this.active = true,
    this.api,
    this.debugHasSession,
  });

  @override
  MessagesPageState createState() => MessagesPageState();
}

class MessagesPageState extends State<MessagesPage>
    with WidgetsBindingObserver {
  DmService? _api;
  int? _userId;
  final List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _security;
  Map<String, dynamic> _systemCounts = {};
  int _generation = 0;
  Future<void>? _loading;
  bool _initializing = true;
  bool _failed = false;
  bool _requiresLogin = false;
  bool _refreshPending = false;
  bool _reportFailure = false;
  bool _openingSystemInbox = false;
  bool _composing = false;
  bool _readingAll = false;
  StreamSubscription? _realtimeSubscription;
  var _refreshKey = GlobalKey<MessageRefreshState>();

  // 保留调试开关：这里只走原有 DmMockData，不打开正式会话或同步数据。
  bool get _mock => kDebugMode && DmMockData.instance.enabled;
  bool get _sessionPresent =>
      widget.debugHasSession ?? SessionService.instance.current != null;
  bool get _sessionGated =>
      !_mock && (widget.api == null || widget.debugHasSession != null);
  bool get _needsLogin => _sessionGated && !_sessionPresent;
  late bool _wasMock;
  bool _mockNoticesRead = false;
  List<Map<String, dynamic>> get _all =>
      _mock ? DmMockData.instance.conversations : _items;
  List<Map<String, dynamic>> get _ordinary =>
      _all
          .where(
            (item) =>
                item['is_request'] != true &&
                item['hidden'] != true &&
                item['id'] != 0,
          )
          .toList()
        ..sort(MessageSyncService.order);

  @override
  void initState() {
    super.initState();
    _wasMock = _mock;
    if (_needsLogin) {
      _requiresLogin = true;
      _initializing = false;
    }
    _realtimeSubscription = RealtimeService.instance.dmEvents.listen((event) {
      if (!mounted || _mock || event.sessionId != _api?.sessionId) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      // 全局提示由 MainShell 按消息设置统一处理，首页只同步列表。
      unawaited(_load(silent: true));
    });
    WidgetsBinding.instance.addObserver(this);
    accountDisplayEpoch.addListener(_accountChanged);
    if (kDebugMode) DmMockData.instance.addListener(_onMockChanged);
    _scheduleReload();
  }

  void _onMockChanged() {
    if (!mounted) return;
    if (_wasMock != _mock) {
      _wasMock = _mock;
      _accountChanged();
    } else {
      setState(() {});
    }
  }

  void _scheduleReload() {
    if (_needsLogin) return;
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _generation) return;
      unawaited(_load(silent: true));
      if (!_mock) unawaited(DmNotificationService.refreshReminderStatus());
    });
  }

  void _clearItems() {
    _items.clear();
    _userId = null;
    _security = null;
    _systemCounts = {};
  }

  void _accountChanged() {
    if (!mounted) return;
    _generation++;
    _api?.close();
    _api = null;
    final needsLogin = _needsLogin;
    setState(() {
      _clearItems();
      _refreshKey = GlobalKey<MessageRefreshState>();
      _loading = null;
      _initializing = !needsLogin;
      _failed = _refreshPending = false;
      _requiresLogin = needsLogin;
      _readingAll = _openingSystemInbox = _composing = false;
      _mockNoticesRead = false;
    });
    _scheduleReload();
  }

  @override
  void didUpdateWidget(covariant MessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.api, widget.api) ||
        oldWidget.debugHasSession != widget.debugHasSession) {
      _accountChanged();
    } else if (widget.active && !oldWidget.active) {
      _scheduleReload();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load(silent: true));
      if (!_mock) unawaited(DmNotificationService.refreshReminderStatus());
    }
  }

  @override
  void dispose() {
    _generation++;
    _realtimeSubscription?.cancel();
    _api?.close();
    accountDisplayEpoch.removeListener(_accountChanged);
    if (kDebugMode) DmMockData.instance.removeListener(_onMockChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _sameSession(int generation, DmService? api) =>
      mounted &&
      generation == _generation &&
      identical(api, _api) &&
      (api == null ||
          widget.api != null ||
          SessionService.instance.current?.id == api.sessionId);

  Future<void> _openSettings() async {
    final generation = _generation;
    final api = _api;
    await Navigator.of(
      context,
    ).push(topDownRoute<void>(const NotificationSettingsPage()));
    if (!_sameSession(generation, api) || _mock) return;
    // 设置内可能已解除拉黑，返回时不依赖离开首页期间的实时事件。
    await Future.wait([
      DmNotificationService.refreshReminderStatus(),
      _load(silent: true),
    ]);
  }

  Future<void> _notReady() async {
    if (_requiresLogin || _needsLogin) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const RegisterPage()));
      if (mounted) await _load();
      return;
    }
    showAppToast(context, message: '消息仍在加载，请稍后重试');
    if (_loading == null) unawaited(_load(silent: true));
  }

  Future<void> _open(Map<String, dynamic> conversation) async {
    if (_mock) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) =>
              DmMockChatPage(conversationId: conversation['id'] as int),
        ),
      );
      if (mounted) setState(() {});
      return;
    }
    final generation = _generation;
    final api = _api;
    final userId = _userId;
    if (api == null || userId == null) return _notReady();
    if (!_sameSession(generation, api)) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DmChatPage(
          api: api,
          conversationId: conversation['id'] as int,
          peerId: conversation['peer_user_id'] as int,
          userId: userId,
          initialConversation: conversation,
        ),
      ),
    );
    if (_sameSession(generation, api) && widget.active) {
      await _load(silent: true);
    }
  }

  /// 仅消息 tab 的底栏加号和首页菜单共用；新收件人沿用本次查找的草稿目标。
  Future<void> compose() async {
    if (_composing || _openingSystemInbox || !mounted) return;
    if (_mock) {
      DmMockData.instance.spawnOutgoingRequest();
      showAppToast(context, message: '已发送私信请求，等待对方接受');
      return;
    }
    final generation = _generation;
    final api = _api;
    final userId = _userId;
    _composing = true;
    try {
      if (api == null || userId == null) {
        await _notReady();
        return;
      }
      if (!_sameSession(generation, api)) return;
      final target = await showDmCompose(
        context,
        api: api,
        userId: userId,
        conversations: List.of(_items),
      );
      if (target == null ||
          !_sameSession(generation, api) ||
          _userId != userId) {
        return;
      }
      await _open(target);
    } finally {
      if (mounted && generation == _generation) _composing = false;
    }
  }

  Future<void> _pick(Widget page) async {
    final generation = _generation;
    final api = _api;
    final navigator = Navigator.of(context);
    final route = MaterialPageRoute<Map<String, dynamic>>(builder: (_) => page);
    // 搜索和请求页使用本次打开时的快照，切号时不能让旧列表留在屏幕上。
    void dismiss() {
      if (route.isActive) navigator.removeRoute(route);
    }

    accountDisplayEpoch.addListener(dismiss);
    Map<String, dynamic>? target;
    try {
      target = await navigator.push(route);
    } finally {
      accountDisplayEpoch.removeListener(dismiss);
    }
    if (target != null && _sameSession(generation, api)) await _open(target);
  }

  Future<void> _openSystemInbox(String category, String title) async {
    if (_mock) {
      showAppToast(context, message: '测试模式下系统消息暂未接入');
      return;
    }
    if (_openingSystemInbox || _composing) return;
    final generation = _generation;
    final api = _api;
    if (api == null || _userId == null) return _notReady();
    if (!_sameSession(generation, api)) return;
    setState(() => _openingSystemInbox = true);
    Map<String, dynamic>? initialData;
    var refreshOnOpen = false;
    try {
      initialData = await api.cachedInbox(category);
      if (!_sameSession(generation, api)) return;
      if (initialData == null || (initialData['items'] as List).isEmpty) {
        initialData = await api.inbox(category);
      } else {
        refreshOnOpen = true;
      }
    } catch (error) {
      if (mounted && _sameSession(generation, api)) {
        showAppToast(
          context,
          message: error is DmException ? error.message : '消息加载失败，请稍后重试',
        );
      }
      return;
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _openingSystemInbox = false);
      }
    }
    if (!mounted || !_sameSession(generation, api) || !widget.active) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SystemInboxPage(
          api: api,
          category: category,
          title: title,
          initialData: initialData,
          refreshOnOpen: refreshOnOpen,
        ),
      ),
    );
    if (_sameSession(generation, api) && widget.active) {
      await _load(silent: true);
    }
  }

  Future<void> _clearUnread() async {
    if (_readingAll || _openingSystemInbox) return;
    final generation = _generation;
    final api = _api;
    if (!_mock && (api == null || _userId == null)) return _notReady();
    final confirmed = await showAppConfirmDialog(
      context,
      title: '一键已读',
      message: '将所有私信和通知标为已读？',
      confirmText: '标为已读',
    );
    if (confirmed != true || _readingAll || !_sameSession(generation, api)) {
      return;
    }
    if (_mock) {
      _mockNoticesRead = true;
      DmMockData.instance.markAllRead();
      return;
    }
    if (api == null) return;
    setState(() => _readingAll = true);
    try {
      await api.markAllRead();
      if (!_sameSession(generation, api)) return;
      setState(() {
        for (var i = 0; i < _items.length; i++) {
          _items[i] = {..._items[i], 'unread_count': 0};
        }
        _systemCounts = {};
      });
      DmInboxService.unread.value = 0;
      DmInboxService.hasUnread.value = false;
      // 注入的接口只访问自身数据，不能另外打开设备上的登录会话。
      if (widget.api == null) unawaited(DmInboxService.refresh());
      await _load(silent: true);
    } catch (error) {
      if (mounted && _sameSession(generation, api)) {
        showAppToast(
          context,
          message: error is DmException ? error.message : '标为已读失败，请稍后重试',
        );
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _readingAll = false);
      }
    }
  }

  Future<void> _showActions() async {
    final generation = _generation;
    final action = await showInboxActions(context);
    if (!mounted || generation != _generation || action == null) return;
    switch (action) {
      case InboxAction.settings:
        await _openSettings();
      case InboxAction.compose:
        await compose();
      case InboxAction.search:
        await _pick(MessageSearchPage(conversations: _ordinary));
      case InboxAction.refresh:
        await _refreshKey.currentState?.refresh();
    }
  }

  Widget _buildLoginPrompt(CommonColors colors) {
    final textColor = colors.onSurface;
    final secondaryColor = colors.secondary;
    return PagePrompt(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
        child: SizedBox(
          width: 280,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.mail_outline_rounded, size: 48, color: textColor),
              const SizedBox(height: 16),
              Text(
                '登录后查看消息',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '登录后即可查看私信和通知',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: secondaryColor),
              ),
              const SizedBox(height: 24),
              SmsPrimaryButton(
                key: const Key('messages-login'),
                label: '登录/注册',
                onPressed: _notReady,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    if (_needsLogin || (_sessionGated && _requiresLogin)) {
      return AppScaffold(
        title: '消息',
        backgroundColor: colors.background,
        appBarBackgroundColor: colors.background,
        appBarHeight: MessagesLayout.of(context).headerHeight - 4,
        automaticallyImplyLeading: false,
        body: _buildLoginPrompt(colors),
      );
    }
    final layout = MessagesLayout.of(context);
    final headerHeight = layout.headerHeight - 4;
    final counts = _mock
        ? (_mockNoticesRead
              ? const <String, dynamic>{}
              : const {'reply': 3, 'announcement': 2, 'moderation': 1})
        : _systemCounts;
    final hasUnread =
        counts.values.any((count) => count is int && count > 0) ||
        _all.any((item) => Conversation(item).unreadCount > 0);
    final requests = _all.where((c) => c['is_request'] == true).toList()
      ..sort(
        (a, b) => MessageSyncService.order(
          {...a, 'pinned': false},
          {...b, 'pinned': false},
        ),
      );
    final ordinary = _ordinary;
    final fallback = _failed ? '消息加载失败，请点击更多后重试' : null;
    final visible = [
      ...ordinary.where((item) => item['pinned'] == true),
      <String, dynamic>{
        'id': -1,
        'last_message':
            requests
                .map((item) => item['last_message'])
                .whereType<Map>()
                .firstOrNull ??
            {'content': fallback ?? '在这里查看收到的消息请求'},
        'unread_count': requests.fold<int>(
          0,
          (n, item) => n + Conversation(item).unreadCount,
        ),
      },
      <String, dynamic>{
        'id': -2,
        'last_message': _security ?? {'content': fallback ?? '在这里查看登录和账号安全提醒'},
        'unread_count': counts['security'] ?? 0,
      },
      ...ordinary.where((item) => item['pinned'] != true),
    ];
    return AppScaffold(
      title: '消息',
      backgroundColor: colors.background,
      appBarBackgroundColor: colors.background,
      appBarHeight: headerHeight,
      automaticallyImplyLeading: false,
      leading: SizedBox(
        width: layout.bellWidth + 2 * layout.bellOffset,
        child: ValueListenableBuilder<bool>(
          valueListenable: DmNotificationService.remindersEnabled,
          builder: (context, enabled, _) => IconButton(
            key: const Key('inbox-bell'),
            tooltip: '消息设置',
            onPressed: _openSettings,
            style: MessagesTheme.actionStyle,
            icon: Icon(
              enabled
                  ? Icons.notifications_rounded
                  : Icons.notifications_off_outlined,
              color: enabled ? colors.green : colors.trailingIcon,
            ),
          ),
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: layout.actionWidth,
            child: IconButton(
              key: const Key('read-all'),
              style: MessagesTheme.actionStyle,
              tooltip: '一键已读',
              onPressed: hasUnread && !_readingAll ? _clearUnread : null,
              icon: const Icon(Icons.done_all),
            ),
          ),
          SizedBox(
            width: layout.actionWidth,
            child: IconButton(
              key: const Key('inbox-more'),
              style: MessagesTheme.actionStyle,
              tooltip: '更多消息操作',
              onPressed: _showActions,
              icon: const Icon(Icons.more_horiz_rounded),
            ),
          ),
          SizedBox(width: layout.actionInset),
        ],
      ),
      body: Stack(
        children: [
          MessageRefresh(
            key: _refreshKey,
            headerHeight: headerHeight,
            onRefresh: _load,
            child: ListView.builder(
              primary: false,
              padding: EdgeInsets.zero,
              itemCount: visible.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: MessageInboxShortcuts(
                      counts: counts,
                      showUnread: _mock || _userId != null,
                      onOpen: _openingSystemInbox || _initializing
                          ? null
                          : _openSystemInbox,
                    ),
                  );
                }
                final item = visible[index - 1];
                final (key, group, onTap) = switch (item['id']) {
                  -1 => (
                    'group-request',
                    const (
                      title: '消息请求',
                      icon: Icons.mark_email_unread_outlined,
                      badgeColor: Colors.orange,
                    ),
                    () => _pick(MessageRequestsPage(requests: requests)),
                  ),
                  -2 => (
                    'group-security',
                    const (
                      title: '账号安全',
                      icon: Icons.security,
                      badgeColor: Colors.red,
                    ),
                    () => _openSystemInbox('security', '账号安全'),
                  ),
                  _ => ('thread-${item['id']}', null, () => _open(item)),
                };
                return DmConversationTile(
                  key: ValueKey(key),
                  conversation: item,
                  inboxLayout: layout,
                  group: group,
                  onTap: onTap,
                );
              },
            ),
          ),
          if (_openingSystemInbox)
            const Positioned.fill(
              child: ColoredBox(
                color: DmTheme.loadingOverlayColor,
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
        ],
      ),
    );
  }

  // 只在切号或失效时释放 api。下拉和菜单共享在途请求，保留可见缓存；
  // 同步途中收到实时变更则结束后再补拉一次。
  Future<void> _load({bool silent = false}) {
    final running = _loading;
    if (running != null) {
      if (silent) {
        _refreshPending = true;
      } else {
        _reportFailure = true;
      }
      return running;
    }
    final generation = _generation;
    _reportFailure = !silent;
    return _loading = _loadInbox(generation).whenComplete(() {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = null;
        _initializing = false;
      });
      if (_refreshPending) {
        _refreshPending = false;
        unawaited(_load(silent: true));
      }
    });
  }

  void _applyInbox(Map<String, dynamic> data, Map<String, dynamic>? summary) {
    final items = MessageSyncService.rows(data['items']);
    setState(() {
      _items
        ..clear()
        ..addAll(items);
      _security = data['security'] as Map<String, dynamic>?;
      _userId = data['user_id'] as int?;
      _systemCounts = summary?['counts'] as Map<String, dynamic>? ?? {};
      _failed = _requiresLogin = false;
    });
  }

  Future<void> _loadInbox(int generation) async {
    if (_mock) return;
    if (_needsLogin) {
      if (mounted && generation == _generation) {
        setState(() {
          _clearItems();
          _failed = false;
          _requiresLogin = true;
        });
      }
      return;
    }
    try {
      if (_api == null) {
        final local = widget.api == null ? await DmService.openLocal() : null;
        if (local != null) {
          try {
            final cached = await local.cachedConversations();
            final summary = await local.cachedSummary();
            if (mounted && generation == _generation && cached != null) {
              _applyInbox(cached, summary);
            }
          } finally {
            local.close();
          }
        }
        if (!mounted || generation != _generation) return;
        final api = widget.api ?? await DmService.open();
        if (!mounted || generation != _generation) {
          api.close();
          return;
        }
        if (local != null && local.accountKey != api.accountKey) {
          setState(_clearItems);
        }
        _api = api;
      }
      final api = _api!;
      final data = await api.conversations();
      if (!_sameSession(generation, api)) return;
      final summary = data['counts'] != null ? data : await api.summary();
      if (!_sameSession(generation, api)) return;
      _applyInbox(data, summary);
      final count = data['unread_count'] as int?;
      if (widget.active && data['counts'] != null && count != null) {
        DmInboxService.unread.value = count;
        DmInboxService.hasUnread.value =
            count > 0 ||
            _items.any((item) => Conversation(item).unreadCount > 0);
      }
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _failed = true;
        _requiresLogin = error is DmException && error.requiresLogin;
        if (_requiresLogin) {
          _api?.close();
          _api = null;
          _clearItems();
        }
      });
      if (_reportFailure) {
        showAppToast(
          context,
          message: error is DmException ? error.message : '消息加载失败，请稍后重试',
        );
      }
    }
  }
}
