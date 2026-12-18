import '../../services/messages/message_sync.service.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../debug/messages/dm_mock_chat_page.dart';
import '../../debug/messages/dm_mock_data.dart';
import '../../services/account/account_display.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../services/realtime.service.dart';
import '../../theme/messages/dm_theme.dart';
import '../../theme/messages/messages_theme.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/messages/dm_conversation_tile.dart';
import '../../widgets/messages/message_inbox_shortcuts.dart';
import '../account/register_page.dart';
import 'dm_chat_page.dart';
import 'system_inbox_page.dart';

class MessagesPage extends StatefulWidget {
  final bool active;
  final DmService? api;
  const MessagesPage({super.key, this.active = true, this.api});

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
      await _login();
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
          body: ListView.builder(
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
    if (_mock) {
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
    final messagesTheme = MessagesTheme.forBrightness(
      Theme.of(context).brightness,
    );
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
    if (requests.isNotEmpty) {
      visibleItems.add({
        'id': -1,
        'last_message': requests.first['last_message'],
        'updated_at': requests.first['updated_at'],
        'unread_count': requests.fold<int>(
          0,
          (n, c) => n + (c['unread_count'] as int),
        ),
      });
    }
    if (_security != null && !showMock) {
      visibleItems.add({
        'id': -2,
        'last_message': _security,
        'unread_count': _systemCounts['security'] ?? 0,
      });
    }
    visibleItems.sort(MessageSyncService.order);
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
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? MessagesTheme.backgroundDark
          : MessagesTheme.backgroundLight,
      appBarBackgroundColor: Theme.of(context).brightness == Brightness.dark
          ? MessagesTheme.headerBackgroundDark
          : MessagesTheme.headerBackgroundLight,
      appBarHeight: MessagesTheme.header.height,
      appBarTitleOffsetY: MessagesTheme.header.titleOffsetY,
      automaticallyImplyLeading: false,
      leading: Transform.translate(
        offset: const Offset(
          MessagesTheme.notificationBellOffsetX,
          MessagesTheme.notificationBellOffsetY,
        ),
        child: IconButton(
          tooltip: _notificationsEnabled ? '消息通知已开启，打开系统设置' : '开启消息通知',
          onPressed: _openNotificationSettings,
          iconSize: MessagesTheme.notification.bellSize,
          icon: _notificationsEnabled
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
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.translate(
            offset: const Offset(0, MessagesTheme.clearUnreadOffsetY),
            child: IconButton(
              tooltip: '一键清理未读',
              onPressed: _clearUnread,
              iconSize: MessagesTheme.header.actionIconSize,
              icon: const Icon(Icons.done_all),
            ),
          ),
          Transform.translate(
            offset: const Offset(0, MessagesTheme.moreActionsOffsetY),
            child: IconButton(
              tooltip: '更多消息操作',
              onPressed: _showActions,
              iconSize: MessagesTheme.header.actionIconSize,
              icon: const Icon(Icons.more_vert),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              Expanded(
                child: Transform.translate(
                  offset: Offset(
                    0,
                    MessagesTheme.shortcut.topPadding < 0
                        ? MessagesTheme.shortcut.topPadding
                        : 0,
                  ),
                  child: RefreshIndicator(
                    onRefresh: () => _load(reset: true),
                    child: ListView.builder(
                      padding: EdgeInsets.only(
                        top: MessagesTheme.shortcut.topPadding > 0
                            ? MessagesTheme.shortcut.topPadding
                            : 0,
                      ),
                      physics: const AlwaysScrollableScrollPhysics(),
                      itemCount:
                          1 + (visibleItems.isEmpty ? 1 : visibleItems.length),
                      itemBuilder: (context, index) {
                        if (index == 0) {
                          return MessageInboxShortcuts(
                            counts: systemCounts,
                            showUnread: selfUserId != null,
                            onOpen:
                                _openingSystemInbox || (_busy && _api == null)
                                ? null
                                : _openSystemInbox,
                          );
                        }
                        if (visibleItems.isEmpty) {
                          if (!showMock && (_busy || _initializing)) {
                            return const SizedBox.shrink();
                          }
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: DmTheme.emptyTopPadding,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(_failed ? '暂未获取到会话' : '还没有私信会话'),
                                  const SizedBox(height: DmTheme.emptyTextGap),
                                  if (selfUserId != null)
                                    FilledButton(
                                      onPressed: _create,
                                      child: const Text('发起私信'),
                                    ),
                                  if (_requiresLogin)
                                    TextButton(
                                      onPressed: _login,
                                      child: const Text('登录'),
                                    ),
                                  if (_failed)
                                    TextButton(
                                      onPressed: () => _load(reset: true),
                                      child: const Text('重试'),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }
                        final conversationIndex = index - 1;
                        final item = visibleItems[conversationIndex];
                        if ((item['id'] as int) < 0) {
                          final request = item['id'] == -1;
                          final count = item['unread_count'] as int;
                          return ListTile(
                            leading: CircleAvatar(
                              child: Icon(
                                request
                                    ? Icons.mark_email_unread_outlined
                                    : Icons.security,
                              ),
                            ),
                            title: Text(request ? '消息请求' : '账号安全'),
                            subtitle: Text(
                              item['last_message']?['content'] ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: count == 0
                                ? null
                                : Badge(
                                    backgroundColor: request
                                        ? Colors.orange
                                        : Colors.red,
                                    label: Text(count > 99 ? '99+' : '$count'),
                                  ),
                            onTap: () => request
                                ? _requests(requests)
                                : _openSystemInbox('security', '账号安全'),
                          );
                        }
                        final gap = MessagesTheme.conversationFirstTopPadding;
                        return Padding(
                          padding: EdgeInsets.only(
                            top: conversationIndex == 0 && gap > 0 ? gap : 0,
                          ),
                          child: Transform.translate(
                            offset: Offset(0, gap < 0 ? gap : 0),
                            child: DmConversationTile(
                              conversation: item,
                              isFirst: conversationIndex == 0,
                              onTap: (showMock || _api != null)
                                  ? () => _open(item)
                                  : null,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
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
