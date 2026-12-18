import '../../services/post/post.service.dart';
import '../../api/posts/posts.api.dart';
import '../../models/post/post.model.dart';
import '../../widgets/post/post_card.dart';
import '../../storage/credential.storage.dart';
import 'dart:io';
import 'dart:typed_data';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import '../../api/core/api_client.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../models/messages/message.model.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../services/realtime.service.dart';
import '../../theme/messages/dm_theme.dart';
import '../../widgets/account/user_avatar.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_toast.dart';

class DmChatPage extends StatefulWidget {
  final DmService api;
  final int conversationId;
  final int peerId;
  final int userId;
  const DmChatPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.peerId,
    required this.userId,
  });
  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<Map<String, dynamic>> _messages = [];
  // Pending/rejected text stays only in this page's memory, never in the history cache.
  final List<Map<String, dynamic>> _localMessages = [];
  void _reconcileLocal() {
    final acknowledged = _messages
        .where((m) => m['sender_id'] == widget.userId)
        .map((m) => m['client_message_id'])
        .whereType<String>()
        .toSet();
    _localMessages.removeWhere((m) {
      if (!acknowledged.contains(m['client_message_id'])) return false;
      // 发送响应丢失后，历史中同一 UUID 也能确认送达。
      if (_matchesDraft(DmMessage(m))) {
        _input.clear();
        _reply = null;
      }
      return true;
    });
  }

  bool _busy = false;
  bool _sending = false;
  bool _loaded = false;
  bool _reading = false;
  int _lastRead = 0;
  bool _muted = false;
  bool _pinned = false;
  bool _blocked = false;
  bool _canSend = true;
  late int _id = widget.conversationId;
  String _status = 'active';
  int? _remaining;
  int? _reply;
  Timer? _typingExpiry;
  Timer? _typingStop;
  bool _typing = false;
  DateTime? _lastTyped;
  StreamSubscription? _typingSub;
  void _typed(String text) {
    if (_status != 'active' || !_canSend) return;
    final now = DateTime.now();
    if (text.isEmpty) {
      _stopTyping();
      return;
    }
    if (_lastTyped == null || now.difference(_lastTyped!).inSeconds >= 3) {
      RealtimeService.instance.typing(widget.api.sessionId, _id, true);
      _lastTyped = now;
    }
    _typingStop?.cancel();
    _typingStop = Timer(const Duration(seconds: 3), _stopTyping);
  }

  void _stopTyping() {
    _typingStop?.cancel();
    if (_lastTyped != null) {
      RealtimeService.instance.typing(widget.api.sessionId, _id, false);
    }
    _lastTyped = null;
  }

  Timer? _banExpiry;
  DateTime? _banDeadline;
  Map<String, dynamic>? _peerProfile;
  Map<String, dynamic>? _selfProfile;
  void _applyDetails(Map<String, dynamic> data) {
    _muted = data['muted'] == true;
    _pinned = data['pinned'] == true;
    _blocked = data['blocked'] == true;
    _canSend = data['can_send'] != false;
    _status = data['status']?.toString() ?? 'active';
    _remaining = data['remaining'] as int?;
    final until = data['send_disabled'] == true && data['permanent'] != true
        ? DateTime.tryParse(data['banned_until']?.toString() ?? '')
        : null;
    // 每个截止时间只安排一次复核，迟到的旧快照不能取消或反复触发它。
    if (until != _banDeadline) {
      _banDeadline = until;
      _banExpiry?.cancel();
      if (until != null) {
        final delay = until.difference(DateTime.now());
        _banExpiry = Timer(
          (delay.isNegative ? Duration.zero : delay) +
              const Duration(seconds: 1),
          _refreshLive,
        );
      }
    }
    _peerProfile = data['peer'] as Map<String, dynamic>?;
    _selfProfile = data['self'] as Map<String, dynamic>?;
  }

  Future<void> _changePreference(String field) async {
    if (_busy || _sending) return;
    final value = switch (field) {
      'muted' => !_muted,
      'pinned' => !_pinned,
      _ => !_blocked,
    };
    if (field == 'blocked' && value) {
      final ok = await showAppConfirmDialog(
        context,
        title: '加入黑名单',
        message: '双方将无法私信或查看彼此的非匿名帖子，非匿名回复会被遮挡。匿名内容和历史私信保留。',
        confirmText: '加入黑名单',
      );
      if (ok != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final data = await widget.api.preferences(_id, field, value);
      if (!mounted) return;
      setState(() => _applyDetails(data));
      if (field == 'blocked') {
        unawaited(PostService.syncCachedVisibility().catchError((_) {}));
      }
      showAppToast(
        context,
        message: field == 'pinned'
            ? (value ? '已置顶聊天' : '已取消置顶')
            : field == 'muted'
            ? (value ? '已开启消息免打扰' : '已关闭消息免打扰')
            : (value ? '已加入黑名单' : '已移出黑名单'),
      );
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
      _drainRefresh();
    }
  }

  bool _refreshPending = false;
  StreamSubscription? _realtimeSubscription;

  @override
  void initState() {
    super.initState();
    if (_id == 0) {
      _status = 'pending';
      _remaining = 3;
      _loaded = true;
    }
    _typingSub = RealtimeService.instance.typingEvents.listen((event) {
      if (!mounted ||
          event.session != widget.api.sessionId ||
          event.id != _id ||
          _status != 'active') {
        return;
      }
      _typingExpiry?.cancel();
      setState(() => _typing = event.typing);
      _typingExpiry = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _typing = false);
      });
    });

    DmInboxService.visibleConversationId = _id;
    _scroll.addListener(_markVisibleRead);
    WidgetsBinding.instance.addObserver(this);
    _realtimeSubscription = RealtimeService.instance.dmEvents.listen((event) {
      if (event.sessionId != widget.api.sessionId) return;
      if (event.conversationId == null || event.conversationId == _id) {
        _refreshLive();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _resumeRealtime();
    }
  }

  Future<void> _resumeRealtime() async {
    try {
      await widget.api.reconnectRealtime();
      _refreshLive();
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    }
  }

  Future<void> _markVisibleRead() async {
    if (!mounted ||
        _reading ||
        _messages.isEmpty ||
        ModalRoute.of(context)?.isCurrent != true ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) ||
        (_scroll.hasClients && _scroll.offset > 80)) {
      return;
    }
    final seq = _messages.first['seq'] as int;
    if (seq <= _lastRead) return;
    _reading = true;
    var saved = false;
    try {
      await widget.api.markRead(_id, seq);
      if (seq > _lastRead) _lastRead = seq;
      saved = true;
      unawaited(DmInboxService.refresh());
      unawaited(DmNotificationService.cancel(_id));
    } catch (_) {
      // Reconnect or the next visible refresh retries the cursor.
    } finally {
      _reading = false;
      if (saved &&
          mounted &&
          _messages.isNotEmpty &&
          (_messages.first['seq'] as int) > _lastRead) {
        _markVisibleRead();
      }
    }
  }

  void _refreshLive() {
    if (!mounted) return;
    if (_busy || _sending) {
      _refreshPending = true;
      return;
    }
    _load(silent: true);
  }

  void _drainRefresh() {
    if (!mounted || !_refreshPending || _busy || _sending) return;
    _refreshPending = false;
    _load(silent: true);
  }

  Future<void> _load({bool silent = false}) async {
    if (_id == 0) return;
    if (_busy || _sending) return;
    setState(() => _busy = true);
    try {
      if (!_loaded) {
        try {
          final cached = await widget.api.cachedHistory(_id);
          if (mounted && cached != null && cached['user_id'] == widget.userId) {
            setState(() {
              _messages
                ..clear()
                ..addAll(
                  (cached['items'] as List).cast<Map<String, dynamic>>(),
                );
              _lastRead = cached['last_read_seq'] as int? ?? 0;
              _applyDetails(cached);
              _loaded = true;
            });
          }
        } catch (_) {}
      }
      final result = await widget.api.history(_id);
      if (result['user_id'] != widget.userId) {
        throw const DmException('账号已变化，请返回消息页');
      }
      if (!mounted) return;
      setState(() {
        _messages
          ..clear()
          ..addAll((result['items'] as List).cast<Map<String, dynamic>>());
        _messages.sort((a, b) => (b['seq'] as int).compareTo(a['seq'] as int));
        _reconcileLocal();
        final acknowledged = result['last_read_seq'] as int? ?? 0;
        if (acknowledged > _lastRead) _lastRead = acknowledged;
        _applyDetails(result);
        _loaded = true;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());
    } catch (error) {
      if (mounted && error is DmException && error.requiresLogin) {
        setState(() {
          _messages.clear();
          _localMessages.clear();
          _canSend = false;
        });
      }
      if (mounted && !silent) showAppToast(context, message: error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
      _drainRefresh();
    }
  }

  bool _matchesDraft(DmMessage item) =>
      item.content == _input.text.trim() && item.replyToSeq == _reply;

  Future<void> _send({DmMessage? retry}) async {
    if (_busy || _sending) return;
    if (!_canSend) {
      showAppToast(context, message: '当前无法向该用户发送私信');
      return;
    }
    final text = retry?.content ?? _input.text.trim();
    if (text.isEmpty || text.length > 2000) {
      showAppToast(context, message: '请输入 1–2000 字的消息');
      return;
    }
    // 点击失败气泡与直接重发同一草稿共用原请求。其他草稿和引用保持不变。
    final useDraft = retry == null || _matchesDraft(retry);
    final reply = retry == null ? _reply : retry.replyToSeq;
    final previous =
        retry ??
        _localMessages.map(DmMessage.new).where(_matchesDraft).firstOrNull;
    final key = previous?.clientMessageId ?? const Uuid().v4();
    setState(() {
      _sending = true;
      _localMessages.removeWhere((m) => m['client_message_id'] == key);
      _localMessages.insert(0, {
        'client_message_id': key,
        'sender_id': widget.userId,
        'content': text,
        if (reply != null) 'reply_to_seq': reply,
        'created_at': DateTime.now().toIso8601String(),
        'local_status': 'pending',
      });
      if (useDraft) _input.clear();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
    });
    try {
      final message = await widget.api.sendText(_id, text, key, reply: reply);
      if (!mounted) return;
      setState(() {
        _localMessages.removeWhere((m) => m['client_message_id'] == key);
        _messages.removeWhere((m) => m['id'] == message['id']);
        _messages.add(message);
        _messages.sort((a, b) => (b['seq'] as int).compareTo(a['seq'] as int));
        if (_id == 0) {
          _id = message['conversation_id'] as int;
          DmInboxService.visibleConversationId = _id;
        }
        if (useDraft) {
          _stopTyping();
          if (_reply == reply) _reply = null;
        }
      });
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _refreshPending = true;
    } catch (error) {
      if (mounted) {
        setState(() {
          if (error is DmException && error.requiresLogin) {
            _localMessages.clear();
          } else {
            for (final item in _localMessages) {
              if (item['client_message_id'] == key) {
                item['local_status'] = 'failed';
                item['local_error'] = error.toString();
              }
            }
            if (useDraft) _input.text = text;
          }
        });
        // A lost response may hide an already committed send; reconcile with server history.
        _refreshPending = true;
        if (error is DmException &&
            (error.code == 'ACCOUNT_BANNED' ||
                error.code == 'DM_SEND_DISABLED')) {
          setState(() => _canSend = false);
        }
        showAppToast(
          context,
          message:
              error is DmException &&
                  (error.code == 'ACCOUNT_BANNED' ||
                      error.code == 'DM_SEND_DISABLED')
              ? error.toString()
              : '${error.toString()}；可修改内容或重试',
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _drainRefresh();
    }
  }

  @override
  void dispose() {
    _stopTyping();
    _typingExpiry?.cancel();
    _typingSub?.cancel();
    _banExpiry?.cancel();
    _realtimeSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (DmInboxService.visibleConversationId == _id) {
      DmInboxService.visibleConversationId = null;
    }
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _openPost(int id) async {
    final session = widget.api.sessionId;
    try {
      final data = await PostsApi.post(id);
      if (!mounted || CredentialStorage.current?.id != session) return;
      if (data['hidden'] == true || data['id'] != id) {
        throw const DmException('帖子不可用');
      }
      final post = Post.fromJson(data);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('分享的帖子')),
            body: ListView(children: [PostCard(post: post)]),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        showAppToast(context, message: '帖子不可用');
      }
    }
  }

  Future<void> _action(String action, {int? seq}) async {
    try {
      if (action == 'clear' || action == 'hide') {
        if (await showAppConfirmDialog(
                  context,
                  title: action == 'clear' ? '清空本地聊天记录' : '删除会话',
                  message: '仅影响当前设备，云端记录保留。',
                  confirmText: '确定',
                ) !=
                true ||
            !mounted) {
          return;
        }
      }
      if (action == 'recall') {
        await widget.api.request(
          'conversations/$_id/messages/$seq/recall',
          body: {},
        );
      } else if (['clear', 'hide', 'restore', 'delete'].contains(action)) {
        await widget.api.localAction(_id, action, seq: seq);
        if (!mounted) return;
        if (action != 'hide') {
          final snapshot = await widget.api.cachedHistory(_id);
          if (!mounted) return;
          if (snapshot != null) {
            setState(() {
              _messages
                ..clear()
                ..addAll(
                  (snapshot['items'] as List).cast<Map<String, dynamic>>(),
                );
              _reply = null;
            });
            return;
          }
        }
        if (action == 'hide') {
          if (mounted) Navigator.pop(context);
          return;
        }
      } else {
        await _changePreference(action);
        return;
      }
      if (mounted) await _load();
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    }
  }

  Future<void> _actions(Map<String, dynamic> m) async {
    if (m['seq'] == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m['recalled_at'] == null && _canSend)
              ListTile(
                title: const Text('引用回复'),
                onTap: () => Navigator.pop(ctx, 'reply'),
              ),
            if (m['sender_id'] == widget.userId && m['recalled_at'] == null)
              ListTile(
                title: const Text('撤回'),
                onTap: () => Navigator.pop(ctx, 'recall'),
              ),
            ListTile(
              title: const Text('仅从本机删除'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'reply') {
      setState(() => _reply = m['seq'] as int);
      return;
    }
    await _action(choice, seq: m['seq'] as int);
  }

  Future<void> _attachment() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_status == 'active')
              ListTile(
                title: const Text('图片'),
                onTap: () => Navigator.pop(ctx, 'image'),
              ),
            ListTile(
              title: const Text('分享帖子'),
              onTap: () => Navigator.pop(ctx, 'post'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    setState(() => _sending = true);
    try {
      Map<String, dynamic> content;
      if (action == 'image') {
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png'],
        );
        final path = result?.files.single.path;
        if (path == null || !mounted) return;
        final data = await ApiClient.upload(
          '/messages/v1/images',
          File(path),
          sessionId: widget.api.sessionId,
        );
        content = {'image_id': data['id']};
      } else {
        final post = await showDialog<int>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('分享帖子'),
            content: TextField(
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(hintText: '输入帖子 ID 后确认'),
              onSubmitted: (value) => Navigator.pop(ctx, int.tryParse(value)),
            ),
          ),
        );
        if (post == null || !mounted) return;
        content = {'post_id': post};
      }
      final sent = await widget.api.sendMessage(
        _id,
        action,
        content,
        const Uuid().v4(),
        reply: _reply,
      );
      if (!mounted) return;
      _id = sent['conversation_id'] as int;
      DmInboxService.visibleConversationId = _id;
      _reply = null;
      _refreshPending = true;
    } catch (error) {
      if (mounted) showAppToast(context, message: error.toString());
    } finally {
      if (mounted) {
        setState(() => _sending = false);
        _drainRefresh();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final visibleMessages = [..._localMessages, ..._messages];
    return AppScaffold(
      title: _typing ? '对方正在输入…' : '用户 #${widget.peerId}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: '刷新私信',
            onPressed: _busy || _sending ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<String>(
            tooltip: '聊天设置',
            enabled: _id > 0 && _loaded && !_busy && !_sending,
            onSelected: _action,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'restore', child: Text('拉取全部云端聊天记录')),
              const PopupMenuItem(value: 'clear', child: Text('清空本地聊天记录')),
              const PopupMenuItem(value: 'hide', child: Text('删除会话')),
              PopupMenuItem(
                value: 'muted',
                child: Text(_muted ? '关闭消息免打扰' : '开启消息免打扰'),
              ),
              PopupMenuItem(
                value: 'pinned',
                child: Text(_pinned ? '取消置顶聊天' : '置顶聊天'),
              ),
              PopupMenuItem(
                value: 'blocked',
                child: Text(_blocked ? '移出黑名单' : '加入黑名单'),
              ),
            ],
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: visibleMessages.isEmpty
                  ? Center(
                      child: Text(
                        _loaded ? '还没有消息，打个招呼吧' : '',
                        style: const TextStyle(
                          fontSize: DmTheme.emptyChatFontSize,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.all(DmTheme.messageListPadding),
                      itemCount: visibleMessages.length,
                      itemBuilder: (context, index) {
                        final item = DmMessage(visibleMessages[index]);
                        final mine = item.senderId == widget.userId;
                        final date = DateTime.tryParse(
                          item.createdAt ?? '',
                        )?.toLocal();
                        final time = date == null
                            ? ''
                            : '${date.month}/${date.day} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                        return GestureDetector(
                          onLongPress: () => _actions(visibleMessages[index]),
                          child: Align(
                            alignment: mine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              constraints: BoxConstraints(
                                maxWidth:
                                    MediaQuery.sizeOf(context).width *
                                    DmTheme.bubble.maxWidthRatio,
                              ),
                              margin: const EdgeInsets.only(
                                bottom: DmTheme.bubbleBottomGap,
                              ),
                              padding: const EdgeInsets.all(
                                DmTheme.bubblePadding,
                              ),
                              decoration: BoxDecoration(
                                color: mine
                                    ? colors.primary.withValues(
                                        alpha: DmTheme.bubble.mineAlpha,
                                      )
                                    : colors.surface,
                                borderRadius: BorderRadius.circular(
                                  DmTheme.bubble.radius,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  UserAvatar(
                                    url:
                                        (mine
                                                ? _selfProfile
                                                : _peerProfile)?['avatar_url']
                                            as String?,
                                    radius: DmTheme.bubble.avatarRadius,
                                    backgroundColor: colors.surface,
                                  ),
                                  const SizedBox(
                                    height: DmTheme.bubbleAvatarGap,
                                  ),
                                  if (visibleMessages[index]['reply_to_seq'] !=
                                      null)
                                    Text(
                                      _messages
                                              .where(
                                                (m) =>
                                                    m['seq'] ==
                                                    visibleMessages[index]['reply_to_seq'],
                                              )
                                              .firstOrNull?['content'] ??
                                          '引用的消息不在本机',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  if (visibleMessages[index]['image'] != null)
                                    _PrivateImage(
                                      session: widget.api.sessionId,
                                      image: visibleMessages[index]['image'],
                                      key: ValueKey(
                                        visibleMessages[index]['image']['id'],
                                      ),
                                    )
                                  else if (visibleMessages[index]['post_id'] !=
                                      null)
                                    TextButton.icon(
                                      onPressed: () => _openPost(
                                        visibleMessages[index]['post_id']
                                            as int,
                                      ),
                                      icon: const Icon(Icons.article_outlined),
                                      label: Text(
                                        "查看帖子 #${visibleMessages[index]['post_id']}",
                                      ),
                                    )
                                  else
                                    Text(
                                      item.content,
                                      style: TextStyle(
                                        color: colors.onSurface,
                                        fontSize:
                                            DmTheme.bubble.messageTextFontSize,
                                      ),
                                    ),
                                  const SizedBox(height: DmTheme.bubbleTimeGap),
                                  if (item.failed)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: IconButton(
                                        tooltip:
                                            '${item.localError ?? '发送失败'}；点击重试，或在输入框修改',
                                        icon: Icon(
                                          Icons.error_outline,
                                          color: colors.error,
                                          size: DmTheme.bubble.failedIconSize,
                                        ),
                                        onPressed:
                                            _sending || _busy || !_canSend
                                            ? null
                                            : () => _send(retry: item),
                                      ),
                                    ),
                                  Text(
                                    time,
                                    style: TextStyle(
                                      fontSize: DmTheme.bubble.timeFontSize,
                                      color: mine
                                          ? colors.onSurface
                                          : colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (_status == 'pending')
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  _remaining == null
                      ? '回复后将进入正常会话'
                      : _remaining == 0
                      ? '对方回复后才能继续发送'
                      : '对方回复前还可发送 $_remaining 条消息',
                ),
              ),
            if (_reply != null)
              InputChip(
                label: Text('引用第 $_reply 条消息'),
                onDeleted: () => setState(() => _reply = null),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                DmTheme.composerHorizontalPadding,
                DmTheme.composerTopPadding,
                DmTheme.composerHorizontalPadding,
                DmTheme.composerBottomPadding,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    icon: const Icon(Icons.add_circle_outline),
                    onPressed: _busy || _sending || !_canSend
                        ? null
                        : _attachment,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _input,
                      onChanged: _typed,
                      readOnly: _sending || !_canSend,
                      minLines: DmTheme.composer.minLines,
                      maxLines: DmTheme.composer.maxLines,
                      maxLength: DmTheme.composer.maxLength,
                      style: const TextStyle(
                        fontSize: DmTheme.composerFontSize,
                      ),
                      decoration: InputDecoration(
                        hintText: _canSend ? '输入私信' : '当前无法发送私信',
                        counterText: '',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: DmTheme.composerSendGap),
                  FilledButton(
                    onPressed: _busy || _sending || !_canSend ? null : _send,
                    child: const Text(
                      '发送',
                      style: TextStyle(fontSize: DmTheme.composerSendFontSize),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivateImage extends StatefulWidget {
  final int session;
  final Map<String, dynamic> image;
  const _PrivateImage({super.key, required this.session, required this.image});
  @override
  State<_PrivateImage> createState() => _PrivateImageState();
}

class _PrivateImageState extends State<_PrivateImage> {
  Future<Uint8List> fetch() =>
      ApiClient.privateImage(widget.session, widget.image['id']);
  late Future<Uint8List> data = fetch();
  @override
  Widget build(BuildContext context) {
    final w = widget.image['width'] as int, h = widget.image['height'] as int;
    final scale = math.min(
      1.0,
      math.min(
        math.min(240.0, MediaQuery.sizeOf(context).width * 0.55) / w,
        320 / h,
      ),
    );
    return SizedBox(
      width: w * scale,
      height: h * scale,
      child: FutureBuilder<Uint8List>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => data = fetch()),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: Icon(Icons.image_outlined));
          }
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.contain,
            cacheWidth: (w * scale * MediaQuery.devicePixelRatioOf(context))
                .ceil(),
          );
        },
      ),
    );
  }
}
