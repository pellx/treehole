import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:treehole/theme/common/app_colors.dart';

import 'chat.dart';

/// 「＋」和更多菜单共用，只返回用户主动选中的会话，不在查找时标记已读。
Future<ReviewThread?> showReviewRecipient(
  BuildContext context, {
  required List<ReviewThread> recent,
  required ReviewThread? Function(int) byId,
}) => showModalBottomSheet<ReviewThread>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  barrierColor: Colors.black.withValues(alpha: .32),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
  ),
  builder: (_) => _RecipientSheet(recent: recent, byId: byId),
);

class _RecipientSheet extends StatefulWidget {
  const _RecipientSheet({required this.recent, required this.byId});

  final List<ReviewThread> recent;
  final ReviewThread? Function(int) byId;

  @override
  State<_RecipientSheet> createState() => _RecipientSheetState();
}

class _RecipientSheetState extends State<_RecipientSheet> {
  static final _digits = RegExp(r'^[0-9]{0,10}$');
  final _input = TextEditingController();
  Timer? _pause;

  int? _parseId(String value) {
    final id = int.tryParse(value);
    if (id == null || id <= 0 || id > 2147483647 || value != id.toString()) {
      return null;
    }
    return id;
  }

  @override
  void dispose() {
    _pause?.cancel();
    _input.dispose();
    super.dispose();
  }

  void _changed(String value) {
    _pause?.cancel();
    final id = _parseId(value);
    // 卡片即时更新；只延迟无结果提示，避免每敲一位都报错。
    setState(() {
      _pause = id != null && id != reviewSelfId && widget.byId(id) == null
          ? Timer(const Duration(milliseconds: 450), _finish)
          : null;
    });
  }

  void _finish() {
    if (_pause == null) return;
    _pause!.cancel();
    setState(() => _pause = null);
  }

  void _choose(ReviewThread thread, String expectedInput) {
    // 编辑与点击可能在同一帧到达，旧卡片不能确认已变化的输入。
    if (_input.text != expectedInput ||
        thread.blocked ||
        widget.byId(thread.userId) != thread ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    Navigator.pop(context, thread);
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
    final id = _parseId(value);
    final peer = id != null && id != reviewSelfId ? widget.byId(id) : null;
    final error = id == null
        ? '请输入有效的数字 ID'
        : id == reviewSelfId
        ? '不能给自己发私信'
        : '未找到该用户，请核对 ID';

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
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
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('dm-id'),
                controller: _input,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                enableSuggestions: false,
                // 单行模式会在校验前剔除粘贴的换行，错误拼接两个号码。
                // 先校验整段原文，混输或超长时清空，不能留下旧卡片。
                minLines: 1,
                maxLines: 2,
                inputFormatters: [
                  TextInputFormatter.withFunction(
                    (_, next) => _digits.hasMatch(next.text)
                        ? next
                        : const TextEditingValue(
                            selection: TextSelection.collapsed(offset: 0),
                          ),
                  ),
                ],
                onChanged: _changed,
                onSubmitted: (_) => _finish(),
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
                  suffixIcon: value.isEmpty
                      ? null
                      : IconButton(
                          key: const Key('dm-clear'),
                          tooltip: '清空',
                          onPressed: () {
                            _input.clear();
                            _changed('');
                          },
                          icon: Icon(Icons.cancel, size: 18, color: secondary),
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
              if (value.isEmpty && widget.recent.isNotEmpty)
                _Recent(
                  threads: widget.recent,
                  secondary: secondary,
                  onChoose: (thread) => _choose(thread, ''),
                )
              else if (peer != null)
                _Match(
                  thread: peer,
                  secondary: secondary,
                  accent: accent,
                  onChoose: () => _choose(peer, value),
                )
              else
                SizedBox(
                  height: 112,
                  child: Center(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        value.isNotEmpty && _pause == null
                            ? error
                            : '输入完整 ID 后显示对方的资料',
                        style: TextStyle(color: secondary, fontSize: 14),
                      ),
                    ),
                  ),
                ),
            ],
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
  final List<ReviewThread> threads;
  final Color secondary;
  final ValueChanged<ReviewThread> onChoose;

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
    const gap = 10.0;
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
            child: ListView.separated(
              key: const Key('dm-recent-list'),
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              itemCount: widget.threads.length,
              separatorBuilder: (_, _) => const SizedBox(width: gap),
              itemBuilder: (context, index) {
                final thread = widget.threads[index];
                return InkWell(
                  key: Key('dm-recent-${thread.userId}'),
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onChoose(thread),
                  child: SizedBox(
                    width: width,
                    child: Column(
                      children: [
                        CircleAvatar(
                          radius: 25,
                          backgroundImage: AssetImage(thread.avatar),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          thread.name,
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
      ],
    );
  }
}

class _Match extends StatelessWidget {
  const _Match({
    required this.thread,
    required this.secondary,
    required this.accent,
    required this.onChoose,
  });
  final ReviewThread thread;
  final Color secondary;
  final Color accent;
  final VoidCallback onChoose;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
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
          CircleAvatar(radius: 28, backgroundImage: AssetImage(thread.avatar)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  thread.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '用户 ID ${thread.userId}',
                  style: TextStyle(color: secondary, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            key: const Key('dm-start'),
            onPressed: thread.blocked ? null : onChoose,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              backgroundColor: accent,
              foregroundColor: Theme.of(context).brightness == Brightness.dark
                  ? Colors.black
                  : Colors.white,
            ),
            child: Text(thread.blocked ? '已加入黑名单' : '发私信'),
          ),
        ],
      ),
    );
  }
}
