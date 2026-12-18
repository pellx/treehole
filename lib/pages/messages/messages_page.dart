import '../../services/messages/message_sync.service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../debug/messages/dm_mock_chat_page.dart';
import '../../debug/messages/dm_mock_data.dart';
import '../../services/account/account_display.dart';
import '../../services/account/session.service.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../services/realtime.service.dart';
import '../../theme/messages/dm_theme.dart';
import '../../theme/messages/messages_theme.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/messages/dm_conversation_tile.dart';
import '../../widgets/messages/message_inbox_shortcuts.dart';
import '../account/register_page.dart';
import 'dm_chat_page.dart';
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
  State<MessagesPage> createState() => _MessagesPageState();
}

class _MessagesPageState extends State<MessagesPage>
    with WidgetsBindingObserver {
  DmService? _api;
  final List<Map<String, dynamic>> _items = [];
  int? _userId;
  Map<String, dynamic> _systemCounts = {};
  int _generation = 0;
  bool _busy = false;
  bool _initializing = true;
  bool _openingSystemInbox = false;
  bool _failed = false;
  bool _refreshPending = false;
  StreamSubscription? _realtimeSubscription;
  bool _requiresLogin = false;
  bool _notificationsEnabled = false;

  /// 设置里的「消息模块测试」是否开启：开启后列表与聊天页全部走内存假数据。
  bool get _mock => kDebugMode && DmMockData.instance.enabled;

  void _onMockChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Map<String, dynamic>? _security;
  Future<void> _refreshNotificationPermission() async {
    try {
      final enabled = await DmNotificationService.permissionEnabled();
      if (mounted) setState(() => _notificationsEnabled = enabled == true);
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    _realtimeSubscription = RealtimeService.instance.dmEvents.listen((event) {
      if (!mounted || _api == null || event.sessionId != _api!.sessionId) {
        return;
      }
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (event.notify && widget.active) {
        showAppToast(context, message: '收到一条新私信');
      }
      if (_busy) {
        _refreshPending = true;
        return;
      }
      _load(reset: true, silent: true);
    });
    WidgetsBinding.instance.addObserver(this);
    accountDisplayEpoch.addListener(_accountChanged);
    if (kDebugMode) DmMockData.instance.addListener(_onMockChanged);
    unawaited(_refreshNotificationPermission());
    _scheduleReload();
  }

  void _scheduleReload() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_busy) {
        _refreshPending = true;
      } else {
        _load(reset: true, silent: true);
      }
    });
  }

  void _accountChanged() {
    if (!mounted) return;
    _generation++;
    _api?.close();
    _api = null;
    setState(() {
      _busy = false;
      _initializing = true;
      _items.clear();
      _security = null;
      _userId = null;
      _systemCounts = {};
      _refreshPending = false;
    });
    _scheduleReload();
  }

  @override
  void didUpdateWidget(covariant MessagesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _scheduleReload();
      unawaited(_refreshNotificationPermission());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true) {
      _load(reset: true, silent: true);
      unawaited(_refreshNotificationPermission());
    }
  }

  Future<void> _load({bool reset = false, bool silent = false}) async {
    if (_mock) {
      // 测试模式：数据完全来自内存，不初始化 DmService、不发任何请求。
      if (mounted) {
        setState(() {
          _busy = false;
          _initializing = false;
          _failed = false;
          _requiresLogin = false;
        });
      }
      return;
    }
    if (_busy) return;
    final generation = ++_generation;
    setState(() {
      _busy = true;
      _failed = false;
      _requiresLogin = false;
    });
    try {
      if (reset && (!silent || _api == null)) {
        _api?.close();
        _api = null;
        final local = widget.api == null ? await DmService.openLocal() : null;
        final cachedAccount = local?.accountKey;
        if (local != null) {
          try {
            final cached = await local.cachedConversations();
            final summary = await local.cachedSummary();
            if (mounted && generation == _generation && cached != null) {
              setState(() {
                _items
                  ..clear()
                  ..addAll(
                    (cached['items'] as List).cast<Map<String, dynamic>>(),
                  );
                _security = cached['security'] as Map<String, dynamic>?;
                _userId = cached['user_id'] as int?;
                _systemCounts =
                    summary?['counts'] as Map<String, dynamic>? ?? {};
              });
            }
          } finally {
            local.close();
          }
        } else {
          setState(() {
            _items.clear();
            _security = null;
            _userId = null;
            _systemCounts = {};
          });
        }
        final api = widget.api ?? await DmService.open();
        if (!mounted || generation != _generation) {
          api.close();
          return;
        }
        if (cachedAccount != api.accountKey) {
          setState(() {
            _items.clear();
            _security = null;
            _userId = null;
            _systemCounts = {};
          });
        }
        _api = api;
      }
      if (!mounted || generation != _generation || _api == null) return;
      final api = _api!;
      final data = await api.conversations();
      if (!mounted || generation != _generation) return;
      final summary = data['counts'] != null ? data : await api.summary();
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.clear();
        _security = null;
        _userId = data['user_id'] as int;
        _items.addAll((data['items'] as List).cast<Map<String, dynamic>>());
        _security = data['security'] as Map<String, dynamic>?;
        _systemCounts = summary['counts'] as Map<String, dynamic>;
      });
      if (widget.active && data['counts'] != null) {
        final count = data['unread_count'] as int?;
        if (count != null) {
          DmInboxService.unread.value = count;
          DmInboxService.hasUnread.value = count > 0;
        }
      }
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _failed = true;
          _requiresLogin = error is DmException && error.requiresLogin;
          if (_requiresLogin) {
            _items.clear();
            _security = null;
            _userId = null;
            _systemCounts = {};
          }
        });
        if (!silent) showAppToast(context, message: error.toString());
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _busy = false;
          _initializing = false;
        });
        if (_refreshPending) {
          _refreshPending = false;
          _load(reset: true, silent: true);
        }
      }
    }
  }

  Future<void> _openNotificationSettings() async {
    try {
      await DmNotificationService.openSystemNotificationSettings();
      await _refreshNotificationPermission();
    } catch (_) {
      if (mounted) showAppToast(context, message: '无法打开通知设置');
    }
  }

  Future<void> _login() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RegisterPage()));
    if (mounted) await _load(reset: true);
  }

  Future<void> _open(Map<String, dynamic> conversation) async {
    if (_mock) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              DmMockChatPage(conversationId: conversation['id'] as int),
        ),
      );
      if (mounted) setState(() {});
      return;
    }
    if (_api == null || _userId == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => DmChatPage(
          api: _api!,
          conversationId: conversation['id'] as int,
          peerId: conversation['peer_user_id'] as int,
          userId: _userId!,
        ),
      ),
    );
    if (mounted && widget.active) await _load(reset: true, silent: true);
  }

  Future<void> _openSystemInbox(String category, String title) async {
    if (_mock) {
      showAppToast(context, message: '测试模式下系统消息暂未接入');
      return;
    }
    if (_openingSystemInbox || (_busy && _api == null)) return;
    if (_api == null || _userId == null) {
      if (!(widget.debugHasSession ??
          SessionService.instance.current != null)) {
        await _login();
      } else {
        showAppToast(context, message: '消息仍在加载，请稍后重试');
        if (!_busy) unawaited(_load(reset: true, silent: true));
      }
      return;
    }
    final api = _api!;

    setState(() => _openingSystemInbox = true);
    Map<String, dynamic>? initialData;
    var refreshOnOpen = false;
    try {
      initialData = await api.cachedInbox(category);
      if (initialData == null || (initialData['items'] as List).isEmpty) {
        initialData = await api.inbox(category);
      } else {
        refreshOnOpen = true;
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _openingSystemInbox = false);
      showAppToast(context, message: error.toString());
      return;
    }
    if (!mounted) return;
    setState(() => _openingSystemInbox = false);
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SystemInboxPage(
          api: api,
          category: category,
          title: title,
          initialData: initialData,
          refreshOnOpen: refreshOnOpen,
        ),
      ),
    );
    if (mounted && widget.active) await _load(reset: true, silent: true);
  }

  Future<void> _create() async {
    if (_mock) {
      DmMockData.instance.spawnOutgoingRequest();
      if (mounted) {
        showAppToast(context, message: '已发送私信请求，等待对方接受');
      }
      return;
    }
    if (_busy || _api == null || _userId == null) return;
    final peer = await showDialog<int>(
      context: context,
      builder: (_) => _PeerDialog(userId: _userId!),
    );
    if (peer == null || !mounted) return;
    setState(() => _busy = true);
    Map<String, dynamic>? conversation;
    try {
      final result = await _api!.startChat(peer);
      conversation = result['conversation'] as Map<String, dynamic>;
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && conversation != null) {
      await _open(conversation);
    }
  }

  Future<void> _requests(List<Map<String, dynamic>> requests) async {
    final target = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('消息请求')),
          body: requests.isEmpty
              ? const Center(child: Text('暂无消息请求'))
              : ListView.builder(
                  itemCount: requests.length,
                  itemBuilder: (context, i) => DmConversationTile(
                    conversation: requests[i],
                    isFirst: i == 0,
                    onTap: () => Navigator.pop(context, requests[i]),
                  ),
                ),
        ),
      ),
    );
    if (mounted && target != null) await _open(target);
  }

  Future<void> _clearUnread() async {
    final accountEpoch = accountDisplayEpoch.value;
    final mock = _mock;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '一键已读',
      message: '是否清除全部新消息提醒？',
      confirmText: '清除',
    );
    if (!mounted || confirmed != true) return;
    if (mock != _mock || accountEpoch != accountDisplayEpoch.value) return;
    if (mock) {
      DmMockData.instance.markAllRead();
      if (mounted) showAppToast(context, message: '已清理未读消息');
      return;
    }
    if (_busy || _api == null || _userId == null) return;
    setState(() => _busy = true);
    try {
      await _api!.markAllRead();
      if (!mounted) return;
      setState(() {
        for (final item in _items) {
          item['unread_count'] = 0;
        }
        _systemCounts = {'announcement': 0, 'moderation': 0, 'reply': 0};
      });
      unawaited(DmInboxService.refresh());
      showAppToast(context, message: '已清理未读消息');
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && widget.active) await _load(reset: true, silent: true);
  }

  void _showActions() {
    showAppActionsSheet(
      context: context,
      actions: [
        AppSheetAction(
          icon: Icons.add_comment_outlined,
          label: '发起私信',
          onTap: () => _create(),
        ),
        AppSheetAction(
          icon: Icons.refresh,
          label: '刷新消息',
          onTap: () => _load(reset: true, silent: true),
        ),
      ],
    );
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

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final messagesTheme = MessagesTheme.forBrightness(brightness);
    final layout = MessagesLayout.of(context);
    final showMock = _mock;
    final all = showMock ? DmMockData.instance.conversations : _items;
    final requests = all.where((c) => c['is_request'] == true).toList()
      ..sort(
        (a, b) => MessageSyncService.order(
          {...a, 'pinned': false},
          {...b, 'pinned': false},
        ),
      );
    final visibleItems = all.where((c) => c['is_request'] != true).toList();
    final hasRequestContent = requests.isNotEmpty;
    final groupFallback = _failed ? '消息加载失败，请点击更多后重试' : null;
    final requestGroup = <String, dynamic>{
      'id': -1,
      'last_message': hasRequestContent
          ? requests.first['last_message']
          : {'content': groupFallback ?? '在这里查看陌生人发来的私信'},
      'unread_count': requests.fold<int>(
        0,
        (n, c) => n + (c['unread_count'] as int? ?? 0),
      ),
      if (hasRequestContent && requests.first['updated_at'] != null)
        'updated_at': requests.first['updated_at'],
    };
    final hasSecurityContent = !showMock && _security != null;
    final securityGroup = <String, dynamic>{
      'id': -2,
      'last_message': hasSecurityContent
          ? _security
          : {'content': groupFallback ?? '在这里查看登录和账号安全提醒'},
      'unread_count': hasSecurityContent
          ? (_systemCounts['security'] as int? ?? 0)
          : 0,
    };
    visibleItems
      ..add(requestGroup)
      ..add(securityGroup)
      ..sort((a, b) {
        if (!hasRequestContent && !hasSecurityContent) {
          final aGroup = a['id'] == -1 || a['id'] == -2;
          final bGroup = b['id'] == -1 || b['id'] == -2;
          if (aGroup && bGroup) return a['id'] == -1 ? -1 : 1;
        }
        return MessageSyncService.order(a, b);
      });
    final systemCounts = showMock
        ? const <String, dynamic>{
            'reply': 3,
            'announcement': 2,
            'moderation': 1,
          }
        : _systemCounts;
    final selfUserId = showMock ? DmMockData.selfUserId : _userId;
    return AppScaffold(
      title: '消息',
      backgroundColor: brightness == Brightness.dark
          ? MessagesTheme.backgroundDark
          : MessagesTheme.backgroundLight,
      appBarBackgroundColor: brightness == Brightness.dark
          ? MessagesTheme.headerBackgroundDark
          : MessagesTheme.headerBackgroundLight,
      appBarHeight: layout.headerHeight,
      automaticallyImplyLeading: false,
      leading: SizedBox(
        width: layout.bellWidth + 2 * layout.bellOffset,
        child: IconButton(
          style: MessagesTheme.actionStyle,
          tooltip: _notificationsEnabled ? '消息通知已开启，打开系统设置' : '开启消息通知',
          onPressed: _openNotificationSettings,
          iconSize: MessagesTheme.notification.bellSize,
          // 加宽点击区域使中心右移；仅下移图案，保留顶栏完整触控高度。
          icon: Transform.translate(
            offset: Offset(0, layout.bellOffset),
            child: _notificationsEnabled
                ? Stack(
                    alignment: Alignment.center,
                    children: [
                      Icon(
                        Icons.notifications,
                        color: messagesTheme.notificationBellOnColor,
                      ),
                      Icon(
                        Icons.check,
                        size: MessagesTheme.notification.checkSize,
                        color: messagesTheme.notificationCheckColor,
                      ),
                    ],
                  )
                : Icon(
                    Icons.notifications_none,
                    color: messagesTheme.notificationBellOffColor,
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
              style: MessagesTheme.actionStyle,
              tooltip: '一键清理未读',
              onPressed: _clearUnread,
              iconSize: MessagesTheme.actionIconSize,
              icon: const Icon(Icons.done_all),
            ),
          ),
          SizedBox(
            width: layout.actionWidth,
            child: IconButton(
              style: MessagesTheme.actionStyle,
              tooltip: '更多消息操作',
              onPressed: _showActions,
              iconSize: MessagesTheme.actionIconSize,
              icon: const Icon(Icons.more_vert),
            ),
          ),
          SizedBox(width: layout.actionInset),
        ],
      ),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: () => _load(reset: true),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: 1 + visibleItems.length,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return MessageInboxShortcuts(
                    counts: systemCounts,
                    showUnread: selfUserId != null,
                    onOpen:
                        _openingSystemInbox ||
                            (_busy && _api == null) ||
                            _initializing
                        ? null
                        : _openSystemInbox,
                  );
                }
                final item = visibleItems[index - 1];
                final (group, onTap) = switch (item['id']) {
                  -1 => (
                    const (
                      title: '消息请求',
                      icon: Icons.mark_email_unread_outlined,
                      badgeColor: Colors.orange,
                    ),
                    () => _requests(requests),
                  ),
                  -2 => (
                    const (
                      title: '账号安全',
                      icon: Icons.security,
                      badgeColor: Colors.red,
                    ),
                    () => _openSystemInbox('security', '账号安全'),
                  ),
                  _ => (
                    null,
                    (showMock || _api != null) ? () => _open(item) : null,
                  ),
                };
                return DmConversationTile(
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
}

class _PeerDialog extends StatefulWidget {
  final int userId;
  const _PeerDialog({required this.userId});
  @override
  State<_PeerDialog> createState() => _PeerDialogState();
}

class _PeerDialogState extends State<_PeerDialog> {
  final _controller = TextEditingController();
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final id = int.tryParse(_controller.text);
    if (id == null || id < 1 || id > 2147483647 || id == widget.userId) {
      showAppToast(context, message: '请输入其他用户的有效 ID');
      return;
    }
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('发起私信'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
      decoration: const InputDecoration(labelText: '对方用户 ID'),
      onSubmitted: (_) => _submit(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('取消'),
      ),
      FilledButton(onPressed: _submit, child: const Text('开始聊天')),
    ],
  );
}
