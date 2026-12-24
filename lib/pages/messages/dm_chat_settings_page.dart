part of 'dm_chat_page.dart';

/// 使用聊天页的同一份会话状态，避免切换偏好、同步新消息时清空范围和开关滞后。
class _ChatSettingsPage extends StatelessWidget {
  const _ChatSettingsPage({
    required this.name,
    required this.peerId,
    required this.profile,
    required this.muted,
    required this.pinned,
    required this.blocked,
    required this.enabled,
    required this.canRefresh,
    required this.hasMessages,
    required this.canRestore,
    required this.clearThrough,
    required this.onAction,
  });

  final String name;
  final int peerId;
  final Json? profile;
  final bool muted;
  final bool pinned;
  final bool blocked;
  final bool enabled;
  final bool canRefresh;
  final bool hasMessages;
  final bool canRestore;
  final int clearThrough;
  final Future<bool> Function(String action, {int? seq}) onAction;

  Future<void> _toggleBlock(BuildContext context) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: blocked ? '移出黑名单？' : '加入黑名单？',
      message: blocked
          ? '移出后将解除对$name的屏蔽。'
          : '双方将无法私信或查看彼此的非匿名帖子，非匿名回复会被遮挡。匿名内容和历史私信保留。',
      confirmText: blocked ? '移出' : '加入',
    );
    if (confirmed == true && context.mounted) await onAction('blocked');
  }

  Future<void> _clear(BuildContext context) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清空聊天？',
      message: '将清空与$name的本地聊天记录，保留联系人和会话设置。之后可通过「拉取历史对话」恢复。',
      confirmText: '清空',
    );
    if (confirmed == true && context.mounted) {
      await onAction('clear', seq: clearThrough);
    }
  }

  Future<void> _leave(BuildContext context, String action) async {
    if (action == 'hide') {
      final confirmed = await showAppConfirmDialog(
        context,
        title: '删除会话？',
        message: '仅从当前设备的会话列表移除，云端记录保留。',
        confirmText: '删除',
      );
      if (confirmed != true || !context.mounted) return;
    }
    if (await onAction(action) &&
        context.mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.of(context).pop(action);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    Widget group(List<Widget> rows) => Material(
      color: colors.surface,
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              Divider(
                height: .5,
                thickness: .5,
                indent: 16,
                endIndent: 16,
                color: colors.divider.withValues(alpha: .72),
              ),
            row,
          ],
        ],
      ),
    );
    return AppScaffold(
      title: '会话设置',
      leading: const BackButton(),
      appBarBackgroundColor: colors.surface,
      backgroundColor: _chatCanvas(colors, scheme),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 10),
          children: [
            Material(
              color: colors.surface,
              child: Container(
                constraints: const BoxConstraints(minHeight: 84),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    _chatAvatar(profile, 26, colors.drawerHeaderBg),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            blocked ? '已加入黑名单' : '用户 ID $peerId',
                            style: TextStyle(
                              fontSize: 12,
                              color: blocked
                                  ? scheme.error
                                  : scheme.onSurface.withValues(alpha: .6),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            group([
              _ChatSetting(
                '消息免打扰',
                switchKey: const Key('chat-mute'),
                note: '接收新消息，但不发出提醒',
                checked: muted,
                onTap: enabled ? () => onAction('muted') : null,
              ),
              _ChatSetting(
                '置顶聊天',
                switchKey: const Key('chat-pin'),
                checked: pinned,
                onTap: enabled ? () => onAction('pinned') : null,
              ),
            ]),
            const SizedBox(height: 10),
            group([
              _ChatSetting(
                '加入黑名单',
                switchKey: const Key('chat-block'),
                checked: blocked,
                onTap: enabled ? () => _toggleBlock(context) : null,
              ),
            ]),
            const SizedBox(height: 10),
            group([
              _ChatSetting(
                '拉取历史对话',
                key: const Key('chat-history'),
                status: canRestore ? null : '没有更多历史对话',
                onTap: enabled && canRestore
                    ? () => _leave(context, 'restore')
                    : null,
              ),
              _ChatSetting(
                '清空聊天',
                key: const Key('chat-clear'),
                status: hasMessages ? null : '暂无聊天记录',
                onTap: enabled && hasMessages ? () => _clear(context) : null,
              ),
            ]),
            if (clearThrough > 0 || canRefresh) ...[
              const SizedBox(height: 10),
              group([
                _ChatSetting(
                  '刷新私信',
                  key: const Key('chat-refresh'),
                  onTap: canRefresh
                      ? () => Navigator.of(context).pop('refresh')
                      : null,
                ),
                _ChatSetting(
                  '删除会话',
                  key: const Key('chat-hide'),
                  onTap: enabled ? () => _leave(context, 'hide') : null,
                ),
              ]),
            ],
          ],
        ),
      ),
    );
  }
}

class _ChatSetting extends StatelessWidget {
  const _ChatSetting(
    this.title, {
    super.key,
    this.note,
    this.status,
    this.checked,
    this.switchKey,
    required this.onTap,
  });
  final String title;
  final String? note;
  final String? status;
  final bool? checked;
  final Key? switchKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final secondary = colors.onSurface.withValues(alpha: .6);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        enableFeedback: false,
        excludeFromSemantics: checked != null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: note == null ? 0 : 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        height: 1.4,
                        color: onTap == null ? secondary : colors.onSurface,
                      ),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        note!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (checked != null)
                Transform.scale(
                  scale: .8,
                  alignment: Alignment.centerRight,
                  child: Switch(
                    key: switchKey,
                    value: checked!,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    activeTrackColor: colors.switchActive,
                    inactiveTrackColor: colors.onSurface.withValues(alpha: .22),
                    activeThumbColor: Colors.white,
                    inactiveThumbColor: Colors.white,
                    trackOutlineColor: const WidgetStatePropertyAll(
                      Colors.transparent,
                    ),
                    onChanged: onTap == null ? null : (_) => onTap!(),
                  ),
                )
              else if (status != null)
                Flexible(
                  child: Text(
                    status!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: secondary),
                  ),
                )
              else if (onTap != null)
                Icon(Icons.chevron_right, size: 16, color: colors.trailingIcon),
            ],
          ),
        ),
      ),
    );
  }
}
