import 'package:flutter/material.dart';

import '../../models/messages/conversation.model.dart';
import '../../services/timezone.service.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/dm_theme.dart';
import '../../theme/messages/messages_theme.dart';
import '../account/user_avatar.dart';

/// 会话行：头像、昵称、最近消息，右侧时间和未读标记。
///
/// 主页按 [MessagesLayout] 排列所有会话和聚合入口，请求详情沿用 [DmTheme]。
class DmConversationTile extends StatelessWidget {
  final Map<String, dynamic> conversation;
  final VoidCallback? onTap;
  final bool isFirst;
  final MessagesLayout? inboxLayout;
  final ({String title, IconData icon, Color badgeColor})? group;

  const DmConversationTile({
    super.key,
    required this.conversation,
    this.onTap,
    this.isFirst = false,
    this.inboxLayout,
    this.group,
  }) : assert(group == null || inboxLayout != null);

  /// 会话行、请求与搜索只展示同一份摘要；普通文字里出现表情标记时不替换。
  static String? messagePreview(String? content) => switch (content) {
    '[表情:送花]' || '[表情:赞同]' || '[表情:思考]' || '[表情:不行]' => '[表情]',
    _ => content?.replaceAll(RegExp(r'\s+'), ' ').trim(),
  };

  String _time(String? raw) {
    final date = TimezoneService.parseServerDateTime(raw);
    if (date == null) return '';
    final now = DateTime.now().toUtc();
    final elapsed = now.difference(date);
    if (elapsed.isNegative || elapsed.inMinutes < 1) return '刚刚';
    if (elapsed.inHours < 1) return '${elapsed.inMinutes}分钟前';
    if (elapsed.inDays < 1) return '${elapsed.inHours}小时前';
    if (elapsed.inDays < 7) return '${elapsed.inDays}天前';
    final local = TimezoneService.convert(date);
    final current = TimezoneService.convert(now);
    return local.year == current.year
        ? '${local.month}月${local.day}日'
        : '${local.year}/${local.month}/${local.day}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final dark = theme.brightness == Brightness.dark;
    final secondary = dark
        ? MessagesTheme.palette.secondaryDark
        : MessagesTheme.palette.secondaryLight;
    final layout = inboxLayout;
    final entry = group;
    final flushTop = layout == null && isFirst;
    final horizontal =
        layout?.horizontalPadding ?? DmTheme.conversation.horizontalPadding;
    final avatarSize = layout?.avatarSize ?? DmTheme.avatar.size;
    final avatarGap = layout?.avatarGap ?? DmTheme.avatar.gap;
    // 主页行高包含分隔线，内部留白可随大字号自然增高。
    final minHeight = layout != null
        ? layout.rowHeight - DmTheme.divider.height
        : flushTop
        ? 0.0
        : DmTheme.conversation.minHeight;
    final vertical = layout == null
        ? DmTheme.conversation.verticalPadding
        : layout.textGap * 2;

    final row = Conversation(conversation);
    final displayName = row.displayName?.trim();
    final name =
        entry?.title ??
        (displayName == null || displayName.isEmpty
            ? '用户 #${row.peerId}'
            : displayName);
    final pending = entry == null && row.status == 'pending';
    final content = messagePreview(row.lastContent);
    final preview = content ?? (pending ? '消息请求' : '');
    final time = entry != null
        ? ''
        : !row.hasLastMessage
        ? '无历史消息'
        : _time(row.lastCreatedAt);
    final count = row.unreadCount;
    final muted = entry == null && row.muted;
    final pinned = entry == null && row.pinned;

    const inbox = MessagesTheme.inbox;
    final titleStyle = entry == null
        ? TextStyle(
            fontSize: DmTheme.summary.titleFontSize,
            fontWeight: FontWeight.w500,
            color: colors.common.onSurface,
          )
        : theme.textTheme.bodyLarge!;
    final previewStyle = entry == null
        ? TextStyle(fontSize: DmTheme.summary.previewFontSize, color: secondary)
        : theme.textTheme.bodyMedium!;

    final title = Text(
      name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: layout == null
          ? titleStyle
          : titleStyle.copyWith(
              color: dark ? inbox.titleDark : inbox.titleLight,
              height: layout.titleHeight / titleStyle.fontSize!,
            ),
    );
    final pin = Icon(
      Icons.push_pin,
      size: DmTheme.status.pinIconSize,
      color: secondary,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: pinned
              ? theme.colorScheme.primary.withValues(
                  alpha: DmTheme.conversation.pinnedBackgroundAlpha,
                )
              : Colors.transparent,
          child: InkWell(
            overlayColor: layout == null ? null : MessagesTheme.tapOverlay,
            splashFactory: layout == null ? null : NoSplash.splashFactory,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  horizontal,
                  flushTop ? 0 : vertical,
                  horizontal,
                  vertical,
                ),
                child: Row(
                  crossAxisAlignment: flushTop
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    if (entry != null)
                      SizedBox.square(
                        dimension: avatarSize,
                        child: Center(
                          child: CircleAvatar(
                            radius: avatarSize * inbox.groupAvatarScale / 2,
                            backgroundColor: Colors.white,
                            child: Icon(
                              entry.icon,
                              size:
                                  (theme.iconTheme.size ?? 24) *
                                  inbox.groupAvatarScale,
                              color: entry.badgeColor,
                            ),
                          ),
                        ),
                      )
                    else
                      UserAvatar(
                        url: row.avatarUrl,
                        // 仅消息模块测试数据会带 avatar_asset，正式数据为 null。
                        assetPath: row.avatarAsset,
                        radius: avatarSize / 2,
                        backgroundColor: theme.colorScheme.surface,
                      ),
                    SizedBox(width: avatarGap),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              if (pinned && layout == null) ...[
                                pin,
                                const SizedBox(width: DmTheme.pinIconGap),
                              ],
                              Expanded(
                                child: pinned && layout != null
                                    ? Row(
                                        children: [
                                          Flexible(child: title),
                                          const SizedBox(
                                            width: DmTheme.pinIconGap,
                                          ),
                                          pin,
                                        ],
                                      )
                                    : title,
                              ),
                              if (pending) ...[
                                const SizedBox(width: DmTheme.requestTagGap),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal:
                                        DmTheme.requestTagHorizontalPadding,
                                    vertical: DmTheme.requestTagVerticalPadding,
                                  ),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primary.withValues(
                                      alpha: DmTheme.requestTag.backgroundAlpha,
                                    ),
                                    borderRadius: BorderRadius.circular(
                                      DmTheme.requestTag.radius,
                                    ),
                                  ),
                                  child: Text(
                                    '请求',
                                    style: TextStyle(
                                      fontSize: DmTheme.requestTag.fontSize,
                                      color: theme.colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                              if (time.isNotEmpty) ...[
                                const SizedBox(width: DmTheme.timeGap),
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: DmTheme.timeMaxWidth,
                                  ),
                                  child: Text(
                                    time,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: DmTheme.summary.timeFontSize,
                                      color: secondary,
                                    ),
                                  ),
                                ),
                                if (layout != null) const SizedBox(width: 1),
                              ],
                            ],
                          ),
                          SizedBox(height: layout?.textGap ?? DmTheme.textGap),
                          Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: DmTheme.previewMaxWidth,
                                    ),
                                    child: Text(
                                      preview,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                      style: layout == null
                                          ? previewStyle
                                          : previewStyle.copyWith(
                                              color: dark
                                                  ? inbox.previewDark
                                                  : inbox.previewLight,
                                              fontSize: inbox.previewFontSize,
                                              height:
                                                  layout.previewHeight /
                                                  inbox.previewFontSize,
                                            ),
                                    ),
                                  ),
                                ),
                              ),
                              if (muted) ...[
                                const SizedBox(width: DmTheme.muteIconGap),
                                Icon(
                                  Icons.notifications_off_outlined,
                                  size: DmTheme.status.muteIconSize,
                                  color: secondary,
                                ),
                              ],
                              if (count > 0) ...[
                                const SizedBox(width: DmTheme.unreadGap),
                                Semantics(
                                  label: muted ? '免打扰，有未读消息' : '$count 条未读消息',
                                  child: Badge(
                                    smallSize: MessagesTheme.unread.dotSize,
                                    largeSize: MessagesTheme.unread.badgeSize,
                                    backgroundColor:
                                        entry?.badgeColor ??
                                        (pending && !row.requester
                                            ? Colors.orange
                                            : MessagesTheme.unread.color),
                                    textColor: Colors.white,
                                    textStyle: TextStyle(
                                      fontFamily:
                                          theme.textTheme.bodySmall?.fontFamily,
                                      fontSize:
                                          MessagesTheme.unread.badgeFontSize,
                                    ),
                                    label: muted
                                        ? null
                                        : Text(count > 99 ? '99+' : '$count'),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.only(left: horizontal + avatarSize + avatarGap),
          child: Divider(
            height: DmTheme.divider.height,
            thickness: DmTheme.divider.thickness,
            color: dark
                ? MessagesTheme.palette.dividerDark
                : MessagesTheme.palette.dividerLight,
          ),
        ),
      ],
    );
  }
}
