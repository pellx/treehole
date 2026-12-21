import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:uuid/uuid.dart';

import '../../api/core/api_client.dart';
import '../../api/posts/posts.api.dart';
import '../../models/messages/message.model.dart';
import '../../models/post/post.model.dart';
import '../../services/account/account_display.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/dm_inbox.service.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../services/post/post.service.dart';
import '../../services/realtime.service.dart';
import '../../storage/credential.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/dm_theme.dart';
import '../../utils/server_time.dart';
import '../../widgets/account/user_avatar.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/post/post_card.dart';

part 'dm_chat_settings_page.dart';
part 'dm_chat_view.dart';

class DmChatPage extends StatefulWidget {
  final DmService api;
  final int conversationId;
  final int peerId;
  final int userId;

  /// 已解析的联系人资料和发送权限。
  final Json? initialConversation;

  /// 从署名贴文或回复进入时，首发沿用服务解析的来源。
  final bool fromAuthor;

  const DmChatPage({
    super.key,
    required this.api,
    required this.conversationId,
    required this.peerId,
    required this.userId,
    this.initialConversation,
    this.fromAuthor = false,
  });

  @override
  State<DmChatPage> createState() => _DmChatPageState();
}

class _DmChatPageState extends State<DmChatPage> with WidgetsBindingObserver {
  final _input = TextEditingController();
  final _scroll = ScrollController(keepScrollOffset: false);
  final _newest = GlobalKey();
  final _settingsRevision = ValueNotifier<int>(0);
  final _messages = <Json>[];
  final _bySeq = <int, Json>{};
  // 待发送和失败的内容仅在当前页面中展示，不写入历史或参与已读游标。
  final _localMessages = <Json>[];
  late int _id = widget.conversationId;
  int? get _draftPeerId =>
      _id == 0 && !widget.fromAuthor && widget.initialConversation != null
      ? widget.peerId
      : null;
  bool _expired = false;
  bool get _current => mounted && !_expired;
  bool _busy = false;
  bool _sending = false;
  bool _loaded = false;
  bool _refreshPending = false;
  bool _reading = false;
  int _lastRead = 0;
  int _lastSeq = 0;
  bool _hasCursor = false;
  bool get _canRestore =>
      _id > 0 && (_hasCursor || _lastSeq > _messages.length);
  bool _oldestFirst = false;
  int _historyRevision = 0;
  bool _muted = false;
  bool _pinned = false;
  bool _blocked = false;
  bool _allowed = true;
  bool get _canSend => _loaded && _allowed && !_blocked && _remaining != 0;
  String _status = 'active';
  int? _remaining;
  int? _reply;
  Json? _peerProfile;
  Json? _selfProfile;
  String get _name {
    final name = _peerProfile?['user_display_id']?.toString().trim();
    return name == null || name.isEmpty || _blocked
        ? '用户 #${widget.peerId}'
        : name;
  }

  Json? get _peer => _blocked ? null : _peerProfile;
  Timer? _banExpiry;
  DateTime? _banDeadline;
  Timer? _typingExpiry;
  Timer? _typingStop;
  bool _typing = false;
  DateTime? _lastTyped;
  StreamSubscription? _typingSub;
  StreamSubscription? _realtimeSubscription;

  @override
  void initState() {
    super.initState();
    if (_id == 0) {
      _status = 'pending';
      _remaining = 3;
      _loaded = true;
    }
    final initial = widget.initialConversation;
    if (initial != null) {
      if (_belongsToChat(initial)) {
        _applyDetails(initial);
      } else {
        _expired = true;
      }
    }
    CredentialStorage.owner.addListener(_expire);
    accountDisplayEpoch.addListener(_expire);
    _scroll.addListener(_scheduleRead);
    WidgetsBinding.instance.addObserver(this);
    _typingSub = RealtimeService.instance.typingEvents.listen((event) {
      if (!_current ||
          event.session != widget.api.sessionId ||
          event.id != _id ||
          _status != 'active' ||
          !_canSend) {
        return;
      }
      _typingExpiry?.cancel();
      setState(() => _typing = event.typing);
      _typingExpiry = Timer(const Duration(seconds: 5), () {
        if (_current) setState(() => _typing = false);
      });
    });
    _realtimeSubscription = RealtimeService.instance.dmEvents.listen((event) {
      if (!_current || event.sessionId != widget.api.sessionId) return;
      if (event.conversationId == null || event.conversationId == _id) {
        _refreshLive();
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && _id > 0) _load();
    });
  }

  @override
  void didUpdateWidget(DmChatPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.api != widget.api ||
        oldWidget.userId != widget.userId ||
        oldWidget.peerId != widget.peerId ||
        oldWidget.fromAuthor != widget.fromAuthor ||
        oldWidget.conversationId != widget.conversationId) {
      _expire();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 订阅路由可见性，设置、帖子和底部面板遮住聊天时不能误读消息。
    _updateVisibility();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_current) return;
    _updateVisibility();
    if (state == AppLifecycleState.resumed && _id > 0) _resumeRealtime();
  }

  bool get _visible =>
      _current &&
      ModalRoute.isCurrentOf(context) == true &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  void _updateVisibility() {
    if (_visible && _id > 0) {
      DmInboxService.visibleConversationId = _id;
      _scheduleRead();
    } else {
      if (DmInboxService.visibleConversationId == _id) {
        DmInboxService.visibleConversationId = null;
      }
      _stopTyping();
    }
  }

  void _expire() {
    if (!_current) return;
    _banExpiry?.cancel();
    _typingExpiry?.cancel();
    _stopTyping();
    if (DmInboxService.visibleConversationId == _id) {
      DmInboxService.visibleConversationId = null;
    }
    setState(() {
      _expired = true;
      _input.clear();
      _messages.clear();
      _bySeq.clear();
      _localMessages.clear();
      _peerProfile = _selfProfile = null;
      _reply = null;
    });
    _settingsRevision.value++;
  }

  @override
  void dispose() {
    CredentialStorage.owner.removeListener(_expire);
    accountDisplayEpoch.removeListener(_expire);
    _stopTyping();
    _typingExpiry?.cancel();
    _typingSub?.cancel();
    _banExpiry?.cancel();
    _realtimeSubscription?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (DmInboxService.visibleConversationId == _id) {
      DmInboxService.visibleConversationId = null;
    }
    _settingsRevision.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _typed(String text) {
    if (!_current || _id == 0 || _status != 'active' || !_canSend) return;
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

  bool _belongsToChat(Json data) =>
      (data['id'] == null || data['id'] == _id) &&
      (data['peer_user_id'] == null || data['peer_user_id'] == widget.peerId) &&
      (data['user_id'] == null || data['user_id'] == widget.userId);

  void _applyDetails(Json data) {
    _muted = data['muted'] as bool? ?? _muted;
    _pinned = data['pinned'] as bool? ?? _pinned;
    _blocked = data['blocked'] as bool? ?? _blocked;
    _allowed = data['can_send'] as bool? ?? _allowed;
    _status = data['status'] as String? ?? _status;
    if (data.containsKey('remaining') ||
        _status == 'active' ||
        data['is_request'] == true) {
      _remaining = data['remaining'] as int?;
    }
    if (_blocked || !_allowed || _status != 'active') {
      _typing = false;
      _stopTyping();
    }
    if (data.containsKey('peer')) {
      _peerProfile = data['peer'] is Json ? data['peer'] as Json : null;
    }
    if (data.containsKey('self')) {
      _selfProfile = data['self'] is Json ? data['self'] as Json : null;
    }
    final until = data['send_disabled'] == true && data['permanent'] != true
        ? DateTime.tryParse(data['banned_until']?.toString() ?? '')
        : null;
    // 每个截止时间只安排一次复核，迟到的旧快照不能反复触发它。
    if (until != _banDeadline) {
      _banDeadline = until;
      _banExpiry?.cancel();
      if (until != null && _id > 0) {
        final delay = until.difference(DateTime.now());
        _banExpiry = Timer(
          (delay.isNegative ? Duration.zero : delay) +
              const Duration(seconds: 1),
          _refreshLive,
        );
      }
    }
  }

  void _scheduleRead() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _markVisibleRead());
  }

  Future<void> _markVisibleRead() async {
    if (!_visible || _reading || _id == 0 || _messages.isEmpty) return;
    final seq = _messages.first['seq'] as int;
    if (seq <= _lastRead) return;
    // 最新一条已送达消息必须实际出现在视口内，不能用 last_seq、缓存预建行或失败气泡代替。
    final latest = _newest.currentContext;
    final bubble = latest?.findAncestorWidgetOfExactType<_ChatBubble>();
    if (bubble?.row['seq'] != seq) return;
    final row = latest?.findRenderObject();
    if (row == null || !row.attached) return;
    final viewport = RenderAbstractViewport.maybeOf(row);
    if (viewport == null) return;
    final bounds = MatrixUtils.transformRect(
      row.getTransformTo(viewport),
      row.paintBounds,
    );
    if (!bounds.overlaps(viewport.paintBounds)) return;
    _reading = true;
    var saved = false;
    try {
      await widget.api.markRead(_id, seq);
      if (!_current) return;
      _lastRead = math.max(seq, _lastRead);
      saved = true;
      unawaited(DmInboxService.refresh());
      unawaited(DmNotificationService.cancel(_id));
    } on DmException catch (error) {
      if (error.requiresLogin) _expire();
    } catch (_) {
      // 游标更新失败时，重连或下次可见刷新会重试。
    } finally {
      _reading = false;
      if (saved &&
          _current &&
          _messages.isNotEmpty &&
          (_messages.first['seq'] as int) > _lastRead) {
        unawaited(_markVisibleRead());
      }
    }
  }

  Future<void> _resumeRealtime() async {
    try {
      await widget.api.reconnectRealtime();
      _refreshLive();
    } catch (error) {
      _showError(error);
    }
  }

  void _refreshLive() {
    if (!_current || _id == 0) return;
    if (_busy || _sending) {
      _refreshPending = true;
      return;
    }
    _load(silent: true);
  }

  void _drainRefresh() {
    if (!_current || !_refreshPending || _busy || _sending) return;
    _refreshPending = false;
    _refreshLive();
  }

  void _setBusy(bool value) {
    setState(() => _busy = value);
    _settingsRevision.value++;
  }

  void _showError(Object error, {bool silent = false}) {
    if (!_current) return;
    if (error is DmException && error.requiresLogin) {
      _expire();
    } else if (!silent) {
      showAppToast(context, message: error.toString());
    }
  }

  Future<void> _load({bool silent = false}) async {
    if (!_current || _id == 0 || _busy || _sending) return;
    _setBusy(true);
    try {
      if (!_loaded) {
        try {
          final cached = await widget.api.cachedHistory(_id);
          if (!_current) return;
          if (cached != null &&
              cached['user_id'] == widget.userId &&
              _belongsToChat(cached)) {
            setState(() => _applyHistory(cached));
          }
        } catch (_) {
          // 本机没有可读缓存时，仍尝试同步。
        }
      }
      if (!_current) return;
      final result = await widget.api.history(_id);
      if (!_current) return;
      if (result['user_id'] != widget.userId || !_belongsToChat(result)) {
        _expire();
        return;
      }
      setState(() => _applyHistory(result));
      _scheduleRead();
    } catch (error) {
      _showError(error, silent: silent);
    } finally {
      if (_current) _setBusy(false);
      _drainRefresh();
    }
  }

  void _applyHistory(Json data, {bool localOnly = false}) {
    final previous = _messages.firstOrNull?['seq'];
    final atEnd =
        _oldestFirst &&
        _scroll.hasClients &&
        _scroll.position.axisDirection == AxisDirection.down &&
        _scroll.position.extentAfter == 0;
    _bySeq.clear();
    for (final row in (data['items'] as List).cast<Json>()) {
      _bySeq[row['seq'] as int] = row;
    }
    _messages
      ..clear()
      ..addAll(_bySeq.values)
      ..sort((a, b) => (b['seq'] as int).compareTo(a['seq'] as int));
    if (atEnd && previous != _messages.firstOrNull?['seq']) {
      _oldestFirst = false;
    }
    _lastSeq = math.max(
      data['last_seq'] as int? ?? _lastSeq,
      _messages.firstOrNull?['seq'] as int? ?? 0,
    );
    _hasCursor =
        data['restore_before'] != null || data['next_before_seq'] != null;
    _reconcileLocal();
    // 本机清空、删除、恢复只改变消息集合，不能用旧缓存覆盖刚保存的偏好或请求权限。
    if (!localOnly) {
      _lastRead = math.max(_lastRead, data['last_read_seq'] as int? ?? 0);
      _applyDetails(data);
      _loaded = true;
    }
  }

  void _reconcileLocal() {
    if (_localMessages.isEmpty) return;
    final acknowledged = _messages
        .where((m) => m['sender_id'] == widget.userId)
        .map((m) => m['client_message_id'])
        .whereType<String>()
        .toSet();
    _localMessages.removeWhere((m) {
      if (!acknowledged.contains(m['client_message_id'])) return false;
      // 发送响应丢失后，历史中同一 UUID 也能确认送达，不清除新草稿。
      if (_matchesDraft(m)) {
        _input.clear();
        _reply = null;
      }
      return true;
    });
  }

  bool _matchesDraft(Json item) =>
      item['local_sticker'] != true &&
      item['content'] == _input.text.trim() &&
      item['reply_to_seq'] == _reply;

  void _acceptSent(Json message) {
    final id = message['conversation_id'] as int? ?? _id;
    if (id <= 0 ||
        (_id > 0 && id != _id) ||
        message['sender_id'] != widget.userId) {
      throw const DmException('消息归属异常，请返回消息页重新进入', requiresLogin: true);
    }
    final seq = message['seq'] as int;
    setState(() {
      _id = id;
      _lastSeq = math.max(_lastSeq, seq);
      _bySeq[seq] = message;
      _messages.removeWhere((m) => m['seq'] == seq);
      _messages.insert(0, message);
      _oldestFirst = false;
    });
    _updateVisibility();
    _toLatest();
    _refreshPending = true;
  }

  void _toLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_current && _scroll.hasClients && !_oldestFirst) _scroll.jumpTo(0);
    });
  }

  Future<void> _send({Json? retry, String? sticker}) async {
    if (!_current || _busy || _sending || !_canSend) return;
    final text = retry?['content'] as String? ?? sticker ?? _input.text.trim();
    if (text.isEmpty) return;
    if (text.length > DmTheme.composer.maxLength) {
      showAppToast(context, message: '请输入 1–2000 字的消息');
      return;
    }
    if (_status != 'active' && _stickers.containsKey(text)) {
      showAppToast(context, message: '回复后可发送表情');
      return;
    }
    final isSticker = sticker != null || retry?['local_sticker'] == true;
    final useDraft = !isSticker && (retry == null || _matchesDraft(retry));
    final reply = retry == null ? _reply : retry['reply_to_seq'] as int?;
    final previous =
        retry ??
        (useDraft ? _localMessages.where(_matchesDraft).firstOrNull : null);
    final key = previous?['client_message_id'] as String? ?? const Uuid().v4();
    final local = <String, dynamic>{
      'client_message_id': key,
      'sender_id': widget.userId,
      'content': text,
      if (reply != null) 'reply_to_seq': reply,
      if (isSticker) 'local_sticker': true,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'local_status': 'pending',
    };
    setState(() {
      _sending = true;
      _oldestFirst = false;
      _localMessages.remove(previous);
      _localMessages.insert(0, local);
      if (useDraft) _input.clear();
    });
    _toLatest();
    try {
      final message = await widget.api.sendText(
        _id,
        text,
        key,
        reply: reply,
        draftPeerId: _draftPeerId,
      );
      if (!_current) return;
      _acceptSent(message);
      _localMessages.remove(local);
      if (useDraft) _stopTyping();
      if ((useDraft || isSticker) && _reply == reply) _reply = null;
    } catch (error) {
      if (!mounted || _expired) return;
      if (error is DmException && error.requiresLogin) {
        _expire();
        return;
      }
      final restricted =
          error is DmException &&
          const {
            'ACCOUNT_BANNED',
            'DM_SEND_DISABLED',
            'DM_SEND_RESTRICTED',
            'DM_REQUEST_LIMIT',
            'DM_UNAVAILABLE',
          }.contains(error.code);
      setState(() {
        local['local_status'] = 'failed';
        local['local_error'] = error.toString();
        if (useDraft) _input.text = text;
        if (restricted) _allowed = false;
      });
      _refreshPending = true;
      showAppToast(
        context,
        message: restricted ? error.toString() : '$error；可修改内容或重试',
      );
    } finally {
      if (_current) setState(() => _sending = false);
      _drainRefresh();
    }
  }

  Future<void> _openSettings() async {
    if (!_current || _sending) return;
    FocusScope.of(context).unfocus();
    final action = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ListenableBuilder(
          listenable: _settingsRevision,
          builder: (context, _) {
            if (!_current) return _expiredPage();
            return _ChatSettingsPage(
              name: _name,
              peerId: widget.peerId,
              profile: _peer,
              muted: _muted,
              pinned: _pinned,
              blocked: _blocked,
              enabled: !_busy && _loaded && _id > 0,
              canRefresh: !_busy && _id > 0,
              hasMessages:
                  _id > 0 &&
                  (_messages.isNotEmpty || _localMessages.isNotEmpty),
              canRestore: _canRestore,
              clearThrough: _lastSeq,
              onAction: _action,
            );
          },
        ),
      ),
    );
    if (!_current) return;
    if (action == 'hide') {
      if (mounted) Navigator.of(context).pop();
    } else if (action == 'refresh') {
      await _load();
    }
  }

  Future<bool> _action(String action, {int? seq}) async {
    if (!_current || _id == 0 || _busy || _sending) return false;
    _setBusy(true);
    try {
      if (action == 'recall') {
        await widget.api.request(
          'conversations/$_id/messages/$seq/recall',
          body: {},
        );
        _refreshPending = true;
      } else if (const {
        'clear',
        'hide',
        'restore',
        'delete',
      }.contains(action)) {
        await widget.api.localAction(_id, action, seq: seq);
        if (!_current) return false;
        if (action == 'hide') return true;
        if (action == 'clear') {
          // 确认框打开后到达的消息不属于清空范围；草稿不动，也不请求云端恢复。
          setState(() {
            _messages.removeWhere((m) => (m['seq'] as int) <= seq!);
            _bySeq.removeWhere((s, _) => s <= seq!);
            _localMessages.clear();
            _reply = null;
            _oldestFirst = false;
          });
          if (_messages.isEmpty) unawaited(DmNotificationService.cancel(_id));
        } else {
          final snapshot = await widget.api.cachedHistory(_id);
          if (!_current) return false;
          if (snapshot == null) throw const DmException('本地聊天记录不可用，请刷新后重试');
          if (snapshot['user_id'] != widget.userId ||
              !_belongsToChat(snapshot)) {
            _expire();
            return false;
          }
          setState(() {
            _applyHistory(snapshot, localOnly: true);
            if (action == 'restore') {
              // 每次成功恢复都从最早一条开始布局，不能根据条数或懒列表的估计高度判断。
              _oldestFirst = true;
              _historyRevision++;
            } else if (_reply == seq) {
              _reply = null;
            }
          });
          _scheduleRead();
        }
      } else {
        final value = switch (action) {
          'muted' => !_muted,
          'pinned' => !_pinned,
          'blocked' => !_blocked,
          _ => throw ArgumentError(action),
        };
        final data = await widget.api.preferences(_id, action, value);
        if (!_current) return false;
        if (!_belongsToChat(data)) {
          _expire();
          return false;
        }
        setState(() => _applyDetails(data));
        if (action == 'blocked') {
          unawaited(PostService.syncCachedVisibility().catchError((_) {}));
        }
      }
      return _current;
    } catch (error) {
      _showError(error);
      return false;
    } finally {
      if (_current) _setBusy(false);
      _drainRefresh();
    }
  }

  Future<void> _actions(Json m) async {
    if (!_current || m['seq'] == null) return;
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
    if (choice == null || !_current) return;
    if (choice == 'reply') {
      if (_canSend) setState(() => _reply = m['seq'] as int);
      return;
    }
    await _action(choice, seq: m['seq'] as int);
  }

  Future<void> _openPost(int id) async {
    final session = widget.api.sessionId;
    try {
      final data = await PostsApi.post(id);
      if (!mounted || _expired || CredentialStorage.current?.id != session) {
        return;
      }
      if (data['hidden'] == true || data['id'] != id) {
        throw const DmException('帖子不可用');
      }
      final post = Post.fromJson(data);
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: const Text('分享的帖子')),
            body: ListView(children: [PostCard(post: post)]),
          ),
        ),
      );
    } catch (_) {
      if (mounted && !_expired) showAppToast(context, message: '帖子不可用');
    }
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
    if (!mounted ||
        _expired ||
        action == null ||
        _sending ||
        _busy ||
        !_canSend) {
      return;
    }
    setState(() => _sending = true);
    try {
      Json content;
      if (action == 'image') {
        if (_status != 'active') return;
        final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['jpg', 'jpeg', 'png'],
        );
        final path = result?.files.single.path;
        if (path == null || !_current) return;
        final data = await ApiClient.upload(
          '/messages/v1/images',
          File(path),
          sessionId: widget.api.sessionId,
        );
        if (!_current) return;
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
        if (post == null || !_current) return;
        content = {'post_id': post};
      }
      final sent = await widget.api.sendMessage(
        _id,
        action,
        content,
        const Uuid().v4(),
        reply: _reply,
        draftPeerId: _draftPeerId,
      );
      if (!_current) return;
      _acceptSent(sent);
      _reply = null;
    } catch (error) {
      _showError(error);
    } finally {
      if (_current) setState(() => _sending = false);
      _drainRefresh();
    }
  }

  Future<void> _selectSticker() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => const _StickerPicker(),
    );
    if (_current && choice != null) await _send(sticker: choice);
  }

  Widget _expiredPage() => const AppScaffold(
    title: '私信',
    leading: BackButton(),
    body: Center(child: Text('账号已变化，请返回消息页')),
  );

  @override
  Widget build(BuildContext context) {
    if (_expired) return _expiredPage();
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    final canAct = !_busy && !_sending && _canSend;
    final hint = _blocked
        ? '已加入黑名单，暂时无法发送私信'
        : _status != 'pending'
        ? null
        : _remaining == null
        ? '回复后将进入正常会话'
        : _remaining == 0
        ? '对方回复后才能继续发送'
        : '对方回复前还可发送 $_remaining 条消息';
    return AppScaffold(
      title: _typing ? '对方正在输入…' : _name,
      leading: const BackButton(),
      appBarBackgroundColor: colors.surface,
      backgroundColor: _chatCanvas(colors, scheme),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_id > 0 &&
              (!_canSend || _localMessages.any((m) => DmMessage(m).failed)))
            IconButton(
              tooltip: '刷新私信',
              onPressed: _busy || _sending ? null : () => _load(),
              icon: const Icon(Icons.refresh),
            ),
          IconButton(
            key: const Key('chat-settings'),
            tooltip: '会话设置',
            icon: Icon(
              Icons.more_horiz_rounded,
              size: 26,
              color: colors.barText,
            ),
            onPressed: _sending ? null : _openSettings,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: _timeline()),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                hint,
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurface.withValues(alpha: .7),
                ),
              ),
            ),
          if (_reply != null)
            InputChip(
              label: Text('引用第 $_reply 条消息'),
              onDeleted: () => setState(() => _reply = null),
            ),
          _ChatComposer(
            input: _input,
            canSend: _canSend,
            sending: _sending,
            pending: _status != 'active',
            onChanged: _typed,
            onAttach: canAct ? _attachment : null,
            onSend: canAct ? _send : null,
            onStickers: canAct && _status == 'active' ? _selectSticker : null,
          ),
        ],
      ),
    );
  }

  Widget _timeline() {
    if (_messages.isEmpty && _localMessages.isEmpty) {
      if (!_loaded) return Center(child: Text(_busy ? '' : '消息加载失败，请刷新重试'));
      return _EmptyChat(profile: _peer, peerId: widget.peerId, draft: _id == 0);
    }
    final messages = [..._localMessages, ..._messages];
    // 短对话顶端对齐。普通聊天从末条反向布局，主动恢复后改从首条正向懒加载。
    return Align(
      alignment: Alignment.topCenter,
      child: ListView.builder(
        key: ValueKey((_historyRevision, _oldestFirst)),
        controller: _scroll,
        shrinkWrap: true,
        reverse: !_oldestFirst,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
        itemCount: messages.length,
        itemBuilder: (context, index) {
          final i = _oldestFirst ? messages.length - 1 - index : index;
          final row = messages[i];
          final item = DmMessage(row);
          final mine = item.senderId == widget.userId;
          return _ChatBubble(
            key: ValueKey(row['seq'] ?? row['client_message_id']),
            visibleKey: i == _localMessages.length ? _newest : null,
            row: row,
            mine: mine,
            session: widget.api.sessionId,
            profile: mine ? _selfProfile : _peer,
            previous: i + 1 < messages.length ? messages[i + 1] : null,
            quoted: _bySeq[item.replyToSeq],
            onActions: () => _actions(row),
            onOpenPost: _openPost,
            onRetry: _sending || _busy || !_canSend
                ? null
                : () => _send(retry: row),
          );
        },
      ),
    );
  }
}
