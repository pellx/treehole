import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/messages/conversation.model.dart';
import '../../services/account/account_display.dart';
import '../../services/messages/dm.service.dart';
import '../../services/messages/message_sync.service.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/account/user_avatar.dart';

/// 仅返回用户明确选中的会话。查资料不改草稿、会话列表或未读数。
Future<Map<String, dynamic>?> showDmCompose(
  BuildContext context, {
  required DmService api,
  required int userId,
  required List<Map<String, dynamic>> conversations,
}) => showModalBottomSheet<Map<String, dynamic>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  // 下拉关闭会绕过 PopScope；确认期间不能关闭重开另一个草稿。
  enableDrag: false,
  barrierColor: Colors.black.withValues(alpha: .32),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (_) =>
      _RecipientSheet(api: api, userId: userId, conversations: conversations),
);

typedef _Row = Map<String, dynamic>;

bool _blocked(_Row row) =>
    row['blocked'] == true || row['reason'] == 'DM_UNAVAILABLE';

String _name(Conversation peer) {
  final name = peer.displayName?.trim();
  return name == null || name.isEmpty ? '用户 #${peer.peerId}' : name;
}

class _RecipientSheet extends StatefulWidget {
  const _RecipientSheet({
    required this.api,
    required this.userId,
    required this.conversations,
  });

  final DmService api;
  final int userId;
  final List<_Row> conversations;

  @override
  State<_RecipientSheet> createState() => _RecipientSheetState();
}

class _RecipientSheetState extends State<_RecipientSheet> {
  static final _digits = RegExp(r'^[0-9]{0,10}$');
  final _input = TextEditingController();
  Timer? _pause;
  int _generation = 0;
  bool _looking = false;
  bool _opening = false;
  bool _retry = false;
  _Row? _match;
  String? _error;

  int? _parseId(String value) {
    final id = int.tryParse(value);
    if (id == null || id <= 0 || id > 2147483647 || value != id.toString()) {
      return null;
    }
    return id;
  }

  bool _known(_Row row) {
    final id = row['id'];
    final peer = row['peer_user_id'];
    final profile = row['peer'];
    return id is int &&
        id > 0 &&
        peer is int &&
        peer > 0 &&
        peer <= 2147483647 &&
        peer != widget.userId &&
        row['hidden'] != true &&
        (profile == null ||
            profile is Map &&
                (profile['user_id'] == null || profile['user_id'] == peer));
  }

  bool _regular(_Row row) =>
      _known(row) &&
      row['is_request'] != true &&
      row['status'] != 'pending' &&
      !_blocked(row);

  // 最近联系按时间，而非消息主页的置顶顺序；保留原始会话供点击返回。
  late final _recent = widget.conversations.where(_regular).toList()
    ..sort(
      (a, b) => MessageSyncService.order(
        {...a, 'pinned': false},
        {...b, 'pinned': false},
      ),
    );

  @override
  void initState() {
    super.initState();
    accountDisplayEpoch.addListener(_accountChanged);
  }

  void _accountChanged() {
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    accountDisplayEpoch.removeListener(_accountChanged);
    _pause?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _pause?.cancel();
    _generation++;
    final id = _parseId(value);
    setState(() {
      _looking = false;
      _match = null;
      _error = null;
      _retry = false;
      if (value.isEmpty) return;
      if (id == null) {
        _error = '请输入有效的数字 ID';
      } else if (id == widget.userId) {
        _error = '不能给自己发私信';
      } else {
        // 不完整的缓存只够续聊，需补齐资料再让用户确认新输入的 ID。
        final cached = widget.conversations
            .where((row) => row['peer_user_id'] == id && _known(row))
            .singleOrNull;
        if (cached != null &&
            (_blocked(cached) || cached['peer']?['user_id'] == id)) {
          _match = cached;
        } else {
          _pause = Timer(const Duration(milliseconds: 450), _lookup);
        }
      }
    });
  }

  _Row _verified(_Row data, int peerId) {
    final row = data['conversation'];
    if (data['user_id'] != widget.userId ||
        row is! _Row ||
        row['id'] is! int ||
        row['id'] < 0 ||
        row['peer_user_id'] is! int ||
        row['peer_user_id'] != peerId ||
        row['peer'] is! Map ||
        row['peer']['user_id'] != peerId) {
      throw const DmException('用户资料不匹配，请重试');
    }
    if (_blocked(row)) {
      throw const DmException('当前无法向该用户发送私信', code: 'DM_UNAVAILABLE');
    }
    return row;
  }

  void _failed(Object error) {
    setState(() {
      _looking = false;
      _opening = false;
      _match = null;
      _retry = false;
      if (error is DmException && error.message == '用户不存在') {
        _error = '未找到该用户，请核对 ID';
      } else if (error is DmException && error.code == 'DM_UNAVAILABLE') {
        _error = '当前无法向该用户发送私信';
      } else {
        _error = error is DmException ? error.message : '暂时无法获取用户资料';
        _retry = error is! DmException || !error.requiresLogin;
      }
    });
  }

  Future<void> _lookup() async {
    _pause?.cancel();
    final id = _parseId(_input.text);
    if (id == null ||
        id == widget.userId ||
        _match != null ||
        _looking ||
        _opening ||
        ModalRoute.of(context)?.isActive != true) {
      return;
    }
    final generation = _generation;
    setState(() {
      _looking = true;
      _error = null;
      _retry = false;
    });
    // 即使从 A 改到 B 又改回 A，第一份 A 的响应也不能覆盖最新资料。
    try {
      final data = await widget.api.lookupPeer(id);
      if (!mounted || generation != _generation || _input.text != '$id') return;
      final match = _verified(data, id);
      setState(() {
        _looking = false;
        _match = match;
      });
    } catch (error) {
      if (!mounted || generation != _generation || _input.text != '$id') return;
      _failed(error);
    }
  }

  void _choose(_Row row) {
    if (_opening ||
        _input.text.isNotEmpty ||
        !_regular(row) ||
        !widget.conversations.contains(row) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    Navigator.pop(context, row);
  }

  Future<void> _start(_Row match) async {
    final id = match['peer_user_id'] as int;
    // 编辑与点击可能发生在同一帧，不能用旧卡片确认新输入。
    if (_opening ||
        !identical(_match, match) ||
        _input.text != '$id' ||
        _blocked(match) ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    setState(() => _opening = true);
    try {
      // 仅此处允许设置发信目标；用户查看资料时不建立会话。
      final data = await widget.api.startChat(id);
      if (!mounted) return;
      final row = _verified(data, id);
      if (_input.text == '$id' && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context, row);
        return;
      }
      setState(() => _opening = false);
    } catch (error) {
      if (!mounted) return;
      _failed(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final common = theme.extension<AppColors>()!.common;
    final dark = theme.brightness == Brightness.dark;
    final accent = dark
        ? common.green
        : Color.lerp(common.green, Colors.black, .38)!;
    final secondary = common.onSurface.withValues(alpha: .66);
    final fill = dark ? const Color(0xff303030) : const Color(0xfff3f5f5);
    final value = _input.text;
    final match = _match;

    return PopScope<Map<String, dynamic>>(
      canPop: !_opening,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  alignment: Alignment.center,
                  children: [
                    Text(
                      '发起私信',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: common.onSurface,
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: IconButton(
                        tooltip: '关闭',
                        icon: Icon(
                          Icons.close_rounded,
                          size: 22,
                          color: secondary,
                        ),
                        onPressed: _opening
                            ? null
                            : () => Navigator.maybePop(context),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const Key('dm-id'),
                  controller: _input,
                  readOnly: _opening,
                  keyboardType: TextInputType.number,
                  textInputAction: TextInputAction.done,
                  autocorrect: false,
                  enableSuggestions: false,
                  // 单行模式会先剔除换行，可能把粘贴的两段数字拼成另一个 ID。
                  minLines: 1,
                  maxLines: 2,
                  inputFormatters: [
                    TextInputFormatter.withFunction((old, next) {
                      if (_opening) return old;
                      return _digits.hasMatch(next.text)
                          ? next
                          : const TextEditingValue(
                              selection: TextSelection.collapsed(offset: 0),
                            );
                    }),
                  ],
                  onChanged: _changed,
                  onSubmitted: (_) => _lookup(),
                  style: TextStyle(fontSize: 16, color: common.onSurface),
                  decoration: InputDecoration(
                    hintText: '输入对方的用户 ID',
                    hintStyle: TextStyle(color: secondary, fontSize: 15),
                    prefixIcon: Center(
                      widthFactor: 1,
                      child: Text(
                        'ID',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ),
                    suffixIcon: value.isEmpty || _opening
                        ? null
                        : IconButton(
                            key: const Key('dm-clear'),
                            tooltip: '清空',
                            onPressed: () {
                              if (_opening) return;
                              _input.clear();
                              _changed('');
                            },
                            icon: Icon(
                              Icons.cancel,
                              size: 18,
                              color: secondary,
                            ),
                          ),
                    filled: true,
                    fillColor: fill,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(vertical: 14),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: common.green),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                if (value.isEmpty && _recent.isNotEmpty)
                  _Recent(
                    threads: _recent,
                    secondary: secondary,
                    onChoose: _choose,
                  )
                else if (match != null)
                  _Match(
                    row: match,
                    secondary: secondary,
                    accent: accent,
                    opening: _opening,
                    onChoose: () => _start(match),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 112),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _error ?? (_looking ? '正在查找…' : '输入完整 ID 后显示对方的资料'),
                            style: TextStyle(color: secondary, fontSize: 14),
                          ),
                        ),
                        if (_retry)
                          TextButton(
                            onPressed: _lookup,
                            child: const Text('重新查找'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Recent extends StatefulWidget {
  const _Recent({
    required this.threads,
    required this.secondary,
    required this.onChoose,
  });
  final List<_Row> threads;
  final Color secondary;
  final ValueChanged<_Row> onChoose;

  @override
  State<_Recent> createState() => _RecentState();
}

class _RecentState extends State<_Recent> {
  final _scroll = ScrollController();
  double? _wheelTarget;
  int _wheelSequence = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent ||
        event.kind != PointerDeviceKind.mouse ||
        event.scrollDelta.dx != 0 ||
        event.scrollDelta.dy == 0 ||
        !_scroll.hasClients) {
      return;
    }
    final position = _scroll.position;
    final dy = event.scrollDelta.dy;
    final delta = axisDirectionIsReversed(position.axisDirection) ? -dy : dy;
    // 连续滚轮累加未走完的距离，反向时从当前画面起步。
    final pending = _wheelTarget ?? position.pixels;
    final start = (pending - position.pixels) * delta > 0
        ? pending
        : position.pixels;
    final target = (start + delta).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target == position.pixels && _wheelTarget == null) return;

    // 原生横滚优先，只有本行还能移动时才接管外层的竖向滚轮。
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      event.respond(allowPlatformDefault: false);
      if (target == _wheelTarget) return;
      final sequence = ++_wheelSequence;
      _wheelTarget = target;
      _scroll
          .animateTo(
            target,
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
            if (_wheelSequence == sequence) _wheelTarget = null;
          });
    });
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    final labelSize = MediaQuery.textScalerOf(context).scale(13);
    final width = math.max(62.0, labelSize * 3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('最近会话', style: TextStyle(fontSize: 13, color: widget.secondary)),
        const SizedBox(height: 12),
        SizedBox(
          height: math.max(84.0, 65 + labelSize * 1.4),
          child: Listener(
            onPointerSignal: _onPointerSignal,
            child: ScrollConfiguration(
              behavior: behavior.copyWith(
                dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
              ),
              child: ListView.separated(
                key: const Key('dm-recent-list'),
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                itemCount: widget.threads.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, index) {
                  final row = widget.threads[index];
                  final peer = Conversation(row);
                  return InkWell(
                    key: Key('dm-recent-${peer.peerId}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => widget.onChoose(row),
                    child: SizedBox(
                      width: width,
                      child: Column(
                        children: [
                          UserAvatar(
                            url: peer.avatarUrl,
                            assetPath: peer.avatarAsset,
                            radius: 25,
                            backgroundColor: Theme.of(
                              context,
                            ).colorScheme.surface,
                          ),
                          const SizedBox(height: 7),
                          Text(
                            _name(peer),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, height: 1.4),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.row,
    required this.secondary,
    required this.accent,
    required this.opening,
    required this.onChoose,
  });
  final _Row row;
  final Color secondary;
  final Color accent;
  final bool opening;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!.common;
    final peer = Conversation(row);
    final label = row['blocked'] == true
        ? '已加入黑名单'
        : _blocked(row)
        ? '无法私信'
        : opening
        ? '正在打开…'
        : '发私信';
    return Container(
      key: const Key('dm-card'),
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider.withValues(alpha: .8)),
      ),
      child: Row(
        children: [
          UserAvatar(
            url: peer.avatarUrl,
            assetPath: peer.avatarAsset,
            radius: 28,
            backgroundColor: theme.colorScheme.surface,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _name(peer),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '用户 ID ${peer.peerId}',
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            key: const Key('dm-start'),
            onPressed: _blocked(row) || opening ? null : onChoose,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: accent,
              foregroundColor: theme.brightness == Brightness.dark
                  ? Colors.black
                  : Colors.white,
            ),
            child: Text(label),
          ),
        ],
      ),
    );
  }
}
