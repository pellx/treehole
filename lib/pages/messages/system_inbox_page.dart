import 'dart:async';

import 'package:flutter/material.dart';

import '../../api/core/api_exception.dart';
import '../../api/posts/posts.api.dart';
import '../../models/post/comment.model.dart';
import '../../services/account/account_display.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/realtime.service.dart';
import '../../storage/account.storage.dart';
import '../../storage/credential.storage.dart';
import '../../storage/post.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/messages_theme.dart';
import '../../theme/settings/settings_theme.dart';
import '../../utils/server_time.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/messages/message_refresh.dart';
import '../../widgets/messages/quick_reply_sheet.dart';
import '../../widgets/messages/reply_notice_card.dart';
import '../settings/notification_settings_page.dart';
import '../square/reply_post_navigation.dart';

const _physics = AlwaysScrollableScrollPhysics(parent: ClampingScrollPhysics());

String _noticeTime(Map<String, dynamic> item) {
  final date = ServerTime.parse(item['created_at'] as String?)?.toLocal();
  if (date == null) return '';
  final now = DateTime.now();
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final day = DateUtils.isSameDay(date, now)
      ? '今天'
      : DateUtils.isSameDay(date, yesterday)
      ? '昨天'
      : date.year == now.year
      ? '${date.month}月${date.day}日'
      : '${date.year}.${date.month}.${date.day}';
  String two(int n) => n.toString().padLeft(2, '0');
  return '$day ${two(date.hour)}:${two(date.minute)}';
}

class SystemInboxPage extends StatefulWidget {
  final DmService api;
  final String category;
  final String title;
  final Map<String, dynamic>? initialData;
  final bool refreshOnOpen;
  const SystemInboxPage({
    super.key,
    required this.api,
    required this.category,
    required this.title,
    this.initialData,
    this.refreshOnOpen = false,
  });
  @override
  State<SystemInboxPage> createState() => _SystemInboxPageState();
}

class _SystemInboxPageState extends State<SystemInboxPage>
    with WidgetsBindingObserver {
  final List<Map<String, dynamic>> _items = [];
  final _reading = <int>{};
  // 仅服务器已确认的操作能覆盖迟到的列表快照，不按列表下标关联通知。
  final _confirmedReads = <int>{};
  final _deleted = <int>{};
  final _deleting = <int>{};
  int _readThrough = 0;
  int _unloadedUnread = 0;
  int? _next;
  bool _busy = false;
  bool _initializing = true;
  bool _failed = false;
  bool _pending = false;
  bool _readingCategory = false;
  bool _openingReply = false;
  bool _sessionEnded = false;
  StreamSubscription? _events;
  VoidCallback? _dismissToast;

  bool get _active => mounted && !_sessionEnded;
  String get _title => widget.category == 'moderation' ? '通知' : widget.title;
  bool get _hasUnread =>
      _unloadedUnread > 0 || _items.any((item) => !_isRead(item));

  void _toast(String message) {
    if (mounted) _dismissToast = showAppToast(context, message: message);
  }

  void _apply(Map<String, dynamic> data, {bool cached = false}) {
    // inbox() 返回已合并的完整分页快照；刷新前不能把磁盘中的昵称或正文当作仍可见。
    final rows = (data['items'] as List).cast<Map<String, dynamic>>();
    final visibleUnread = rows.where((row) => row['is_read'] != true).length;
    _unloadedUnread =
        (data['unread_count'] as int? ?? visibleUnread) - visibleUnread;
    _items.clear();
    for (final item in rows) {
      if (_deleted.contains(item['id'])) continue;
      if (cached && widget.category == 'reply') {
        _items.add({
          'id': item['id'],
          'is_read': item['is_read'],
          'created_at': item['created_at'],
        });
      } else {
        _items.add(item);
      }
    }
    _next = data['next_before_id'] as int?;
  }

  void _accountChanged() {
    if (CredentialStorage.current?.id != widget.api.sessionId) _endSession();
  }

  void _endSession() {
    if (!_active) return;
    setState(() {
      _sessionEnded = true;
      _items.clear();
      _unloadedUnread = 0;
      _next = null;
    });
    // 退出或切号时一并收起上一会话的详情、回复草稿和确认框。
    final source = ModalRoute.of(context);
    if (source != null && source.isActive && !source.isCurrent) {
      Navigator.of(
        context,
      ).popUntil((route) => route == source || route.isFirst);
    }
  }

  @override
  void initState() {
    super.initState();
    final session = CredentialStorage.current;
    _sessionEnded = session != null && session.id != widget.api.sessionId;
    if (widget.initialData != null && !_sessionEnded) {
      _apply(widget.initialData!, cached: widget.refreshOnOpen);
      _initializing = false;
    }
    CredentialStorage.owner.addListener(_accountChanged);
    accountDisplayEpoch.addListener(_accountChanged);
    WidgetsBinding.instance.addObserver(this);
    _events = RealtimeService.instance.dmEvents.listen((event) {
      if (event.sessionId == widget.api.sessionId &&
          (event.conversationId == null || event.conversationId == 0)) {
        if (_busy) {
          _pending = true;
        } else {
          _load(reset: true, silent: true);
        }
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (widget.initialData == null || widget.refreshOnOpen)) {
        _load(reset: true, silent: true);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_busy) {
        _pending = true;
      } else {
        _load(reset: true, silent: true);
      }
    }
  }

  Future<void> _load({bool reset = false, bool silent = false}) async {
    if (_busy || !_active) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      if (_initializing) {
        try {
          final cached = await widget.api.cachedInbox(widget.category);
          if (_active && cached != null) {
            setState(() => _apply(cached, cached: true));
          }
        } catch (_) {
          // 缓存损坏不阻断在线刷新。
        }
      }
      if (!_active) return;
      final readThrough = _readThrough;
      final data = await widget.api.inbox(
        widget.category,
        reset ? null : _next,
      );
      if (!_active) return;
      setState(() {
        _apply(data);
        if (readThrough != _readThrough) _unloadedUnread = 0;
      });
    } catch (error) {
      if (!_active) return;
      if (error is DmException && error.requiresLogin) {
        _endSession();
      } else {
        setState(() => _failed = true);
        if (!silent) _toast(error.toString());
      }
    } finally {
      if (_active) {
        setState(() {
          _busy = false;
          _initializing = false;
        });
        if (_pending) {
          _pending = false;
          unawaited(_load(reset: true, silent: true));
        }
      }
    }
  }

  bool _isRead(Map<String, dynamic> item) =>
      item['is_read'] == true ||
      (item['id'] as int) <= _readThrough ||
      _confirmedReads.contains(item['id']);

  Future<void> _markRead(Map<String, dynamic> item) async {
    if (!_active || _isRead(item)) return;
    final id = item['id'] as int;
    if (_deleted.contains(id) || !_reading.add(id)) return;
    try {
      final result = await widget.api.readNotification(id);
      if (result['success'] != true) throw const DmException('服务器未确认已读');
      if (!_active) return;
      setState(() => _confirmedReads.add(id));
      unawaited(DmInboxService.refresh(api: widget.api));
    } on DmException catch (error) {
      if (!error.requiresLogin) rethrow;
      _endSession();
    } finally {
      _reading.remove(id);
    }
  }

  Future<void> _markCategoryRead() async {
    if (!_active || _readingCategory || !_hasUnread) return;
    setState(() => _readingCategory = true);
    // 服务器按分类处理全部历史；仅覆盖发起时已存在的通知，不吞并发到达的新消息。
    final through = _items.fold(_readThrough, (maxId, item) {
      final id = item['id'] as int;
      return id > maxId ? id : maxId;
    });
    try {
      final result = await widget.api.readCategory(widget.category);
      if (result['success'] != true) throw const DmException('服务器未确认已读');
      if (!_active) return;
      setState(() {
        if (through > _readThrough) _readThrough = through;
        _unloadedUnread = 0;
      });
      unawaited(DmInboxService.refresh(api: widget.api));
    } catch (error) {
      if (!_active) return;
      if (error is DmException && error.requiresLogin) {
        _endSession();
      } else {
        _toast('标记已读失败：$error');
      }
    } finally {
      if (_active) setState(() => _readingCategory = false);
    }
  }

  Future<void> _deleteReply(int id) async {
    if (!_active || _deleted.contains(id) || _deleting.contains(id)) return;
    setState(() => _deleting.add(id));
    try {
      final colors = Theme.of(context).colorScheme;
      final delete = await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        backgroundColor: colors.surface,
        builder: (sheet) => SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              iconColor: colors.error,
              textColor: colors.error,
              title: const Text('删除通知'),
              onTap: () => Navigator.of(sheet).pop(true),
            ),
          ),
        ),
      );
      if (delete != true || !mounted || _sessionEnded) return;
      final confirmed = await showAppConfirmDialog(
        context,
        title: '删除这条通知？',
        message: '仅删除本条通知，不会删除原帖和回复。',
        confirmText: '删除',
      );
      if (confirmed != true || !_active) return;
      final result = await widget.api.deleteReplyNotification(id);
      if (result['success'] != true) throw const DmException('服务器未确认删除');
      if (!_active) return;
      setState(() {
        _deleted.add(id);
        _items.removeWhere((row) => row['id'] == id);
      });
      unawaited(DmInboxService.refresh(api: widget.api));
    } catch (error) {
      if (!_active) return;
      if (error is DmException && error.requiresLogin) {
        _endSession();
      } else {
        _toast('删除通知失败：$error');
      }
    } finally {
      if (_active) setState(() => _deleting.remove(id));
    }
  }

  Future<void> _markReplyRead(Map<String, dynamic> item) async {
    try {
      await _markRead(item);
    } catch (error) {
      if (_active) _toast('标记已读失败：$error');
    }
  }

  Future<void> _openReply(Map<String, dynamic> item, int postId) async {
    if (!_active || _openingReply) return;
    setState(() => _openingReply = true);
    try {
      final opened = await openReplyPost(
        context,
        postId: postId,
        sessionId: widget.api.sessionId,
      );
      if (!mounted || _sessionEnded) return;
      if (opened) {
        await _markReplyRead(item);
      } else if (ModalRoute.of(context)?.isCurrent == true) {
        _toast('原帖暂不可用，请稍后重试');
      }
    } finally {
      if (_active) setState(() => _openingReply = false);
    }
  }

  bool get _ownsSession =>
      _active && CredentialStorage.current?.id == widget.api.sessionId;

  Future<void> _saveComment(Comment comment) async {
    await PostStorage.saveComment(comment);
    if (!_ownsSession || PostStorage.isPostHidden(comment.postId)) return;
    final post = PostStorage.getPost(comment.postId);
    if (post != null && !post.comments.contains(comment.id)) {
      await PostStorage.updatePostCommentIds(post.id, [
        ...post.comments,
        comment.id,
      ]);
    }
    if (_ownsSession && !PostStorage.isCommentHidden(comment.id)) {
      onQuickCommentCreated(comment);
    }
  }

  Future<void> _quickReply(Map<String, dynamic> item, ReplyNotice reply) async {
    if (!_ownsSession) {
      _endSession();
      return;
    }
    if (!reply.canReply || _openingReply) return;
    final postId = reply.postId!;
    var cached = true;
    final sent = await showQuickReply(
      context,
      content: reply.content,
      authorNickname: reply.authorNickname,
      displayName: AccountStorage.getDisplayName(),
      onSend: (text, {required isAnonymous}) async {
        if (!_ownsSession) throw const ApiException.signedOut();
        final current = _items
            .where((row) => row['id'] == reply.id)
            .firstOrNull;
        if (current == null ||
            current['post_id'] != postId ||
            !ReplyNotice.fromItem(current).canReply ||
            PostStorage.isPostHidden(postId)) {
          throw const ApiException('回复已不可用，请返回刷新');
        }
        final Comment comment;
        try {
          comment = await PostsApi.createComment(
            postId: postId,
            content: text,
            isAnonymous: isAnonymous,
            sessionId: widget.api.sessionId,
          );
        } on ApiException catch (error) {
          if (error.status == 401) _endSession();
          rethrow;
        }
        if (!_ownsSession) throw const ApiException.signedOut();
        if (comment.postId != postId || comment.id <= 0 || comment.blocked) {
          throw const ApiException('服务器未确认回复，请打开原帖核对');
        }
        try {
          await _saveComment(comment);
        } catch (_) {
          // 发布已经成功，缓存写入失败时不能提示用户再次发送。
          cached = false;
        }
      },
    );
    if (!sent || !_ownsSession) return;
    _toast(cached ? '回复已发送' : '回复已发送，请刷新原帖查看');
    await _markReplyRead(item);
  }

  Future<void> _open(Map<String, dynamic> item) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _SystemMessageDetail(
          api: widget.api,
          item: item,
          category: widget.category,
          onRead: () => _markRead(item),
        ),
      ),
    );
    if (mounted) await _load(reset: true, silent: true);
  }

  @override
  void dispose() {
    _dismissToast?.call();
    _events?.cancel();
    CredentialStorage.owner.removeListener(_accountChanged);
    accountDisplayEpoch.removeListener(_accountChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _actionBar() {
    final layout = MessagesLayout.of(context);
    final category = widget.category;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: layout.actionWidth,
          child: IconButton(
            key: Key('notice-read-all-$category'),
            style: MessagesTheme.actionStyle,
            tooltip: '一键已读',
            icon: const Icon(Icons.done_all),
            onPressed: _hasUnread && !_readingCategory
                ? _markCategoryRead
                : null,
          ),
        ),
        SizedBox(
          width: layout.actionWidth,
          child: PopupMenuButton<void>(
            key: Key('notice-more-$category'),
            style: MessagesTheme.actionStyle,
            tooltip: '更多通知操作',
            icon: const Icon(Icons.more_horiz_rounded),
            position: PopupMenuPosition.under,
            itemBuilder: (_) => [
              PopupMenuItem<void>(
                key: Key('notice-settings-$category'),
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const NotificationSettingsPage(),
                  ),
                ),
                child: const Text('设置'),
              ),
            ],
          ),
        ),
        SizedBox(width: layout.actionInset),
      ],
    );
  }

  Widget _tile(Map<String, dynamic> item) {
    final key = Key('notice-${widget.category}-${item['id']}');
    final time = _noticeTime(item);
    final unread = !_isRead(item);
    if (widget.category == 'reply') {
      final reply = ReplyNotice.fromItem(item);
      final busy = _openingReply || _deleting.contains(reply.id);
      return ReplyNoticeCard(
        key: key,
        reply: reply,
        unread: unread,
        time: time,
        onOpen: busy || reply.postId == null
            ? null
            : () => _openReply(item, reply.postId!),
        onQuickReply: busy ? null : () => _quickReply(item, reply),
        onMore: busy ? null : () => _deleteReply(reply.id),
      );
    }
    return ListTile(
      key: key,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      title: Row(
        children: [
          if (unread) ...[const NoticeUnreadDot(), const SizedBox(width: 6)],
          Expanded(child: Text(item['title'] as String)),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: MediaQuery.sizeOf(context).width * .42,
            ),
            child: Text(
              time,
              textAlign: TextAlign.right,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text(
          item['content'] as String,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      onTap: () => _open(item),
    );
  }

  Widget _empty() {
    if (_initializing || _busy) return const SizedBox.shrink();
    if (_failed) {
      return Center(
        child: TextButton(
          onPressed: () => _load(reset: true),
          child: const Text('获取失败，点击重试'),
        ),
      );
    }
    final reply = widget.category == 'reply';
    return AppEmptyState(
      message: reply ? '暂无回复通知' : '暂无$_title',
      icon: reply
          ? Icons.chat_bubble_outline_rounded
          : Icons.notifications_outlined,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final hasActions = const {
      'reply',
      'announcement',
      'moderation',
    }.contains(widget.category);
    return AppScaffold(
      title: _title,
      appBarBackgroundColor: colors.surface,
      trailing: hasActions && !_sessionEnded ? _actionBar() : null,
      body: SafeArea(
        top: false,
        child: _sessionEnded
            ? const AppEmptyState(message: '登录状态已变化，请返回消息页重新进入')
            : MessageRefresh(
                headerHeight: SettingsTheme.settingsBarHeight,
                onRefresh: () => _load(reset: true),
                child: _items.isEmpty && _next == null
                    ? CustomScrollView(
                        physics: _physics,
                        slivers: [
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: _empty(),
                          ),
                        ],
                      )
                    : ListView.separated(
                        physics: _physics,
                        itemCount: _items.length + (_next == null ? 0 : 1),
                        separatorBuilder: (_, _) => Divider(
                          height: .5,
                          thickness: .5,
                          indent: widget.category == 'reply'
                              ? ReplyNoticeCard.inset
                              : 16,
                          color: colors.divider,
                        ),
                        itemBuilder: (_, index) {
                          if (index < _items.length) {
                            return _tile(_items[index]);
                          }
                          return TextButton(
                            onPressed: _busy ? null : () => _load(),
                            child: const Text('查看更多'),
                          );
                        },
                      ),
              ),
      ),
    );
  }
}

class _SystemMessageDetail extends StatefulWidget {
  final DmService api;
  final Map<String, dynamic> item;
  final String category;
  final Future<void> Function() onRead;
  const _SystemMessageDetail({
    required this.onRead,
    required this.api,
    required this.item,
    required this.category,
  });
  @override
  State<_SystemMessageDetail> createState() => _SystemMessageDetailState();
}

class _SystemMessageDetailState extends State<_SystemMessageDetail> {
  late Map<String, dynamic> _item;
  StreamSubscription? _events;
  Future<void> _refresh() async {
    try {
      final data = await widget.api.inbox(widget.category);
      final matches = (data['items'] as List)
          .cast<Map<String, dynamic>>()
          .where((row) => row['id'] == widget.item['id']);
      if (mounted && matches.isNotEmpty) setState(() => _item = matches.first);
    } catch (_) {}
  }

  @override
  void dispose() {
    _events?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _events = RealtimeService.instance.dmEvents.listen((event) {
      if (event.sessionId == widget.api.sessionId &&
          (event.conversationId == null || event.conversationId == 0)) {
        _refresh();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  Future<void> _read() async {
    try {
      if (mounted) await widget.onRead();
    } catch (error) {
      if (mounted) showAppToast(context, message: '标记已读失败：$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final time = _noticeTime(item);
    final theme = Theme.of(context);
    return AppScaffold(
      title: item['title'] as String,
      appBarBackgroundColor: theme.extension<AppColors>()!.common.surface,
      body: SafeArea(
        top: false,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
          child: ListView(
            physics: const ClampingScrollPhysics(),
            padding: const EdgeInsets.all(20),
            children: [
              if (time.isNotEmpty) ...[
                Text(time, style: theme.textTheme.bodySmall),
                const SizedBox(height: 16),
              ],
              SelectableText(
                item['content'] as String,
                style: const TextStyle(fontSize: 16, height: 1.6),
              ),
              if (item['post_id'] != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: SelectableText('关联帖子 #${item['post_id']}'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
