import 'package:flutter/material.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/messages_theme.dart';

/// 顶部三个系统消息入口：回复、公告、审核。
class MessageInboxShortcuts extends StatelessWidget {
  final Map<String, dynamic> counts;
  final bool showUnread;
  final void Function(String category, String title)? onOpen;

  const MessageInboxShortcuts({
    super.key,
    required this.counts,
    required this.showUnread,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).extension<AppColors>()!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        MessagesTheme.shortcutHorizontalPadding,
        0,
        MessagesTheme.shortcutHorizontalPadding,
        MessagesTheme.shortcutBottomPadding,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final category in [
            (
              'reply',
              '回复',
              '帖子回复',
              Icons.chat_bubble_rounded,
              MessagesTheme.icons.replyIconColor,
            ),
            (
              'announcement',
              '公告',
              '公告',
              Icons.campaign_rounded,
              MessagesTheme.icons.announcementIconColor,
            ),
            (
              'moderation',
              '审核',
              '审核与举报',
              Icons.verified_user_rounded,
              MessagesTheme.icons.moderationIconColor,
            ),
          ])
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onOpen == null
                    ? null
                    : () => onOpen!(category.$1, category.$3),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: MessagesTheme.shortcutItemVerticalPadding,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Badge(
                        isLabelVisible:
                            showUnread &&
                            (counts[category.$1] as int? ?? 0) > 0,
                        backgroundColor: MessagesTheme.unread.color,
                        textColor: Colors.white,
                        largeSize: MessagesTheme.unread.badgeSize,
                        textStyle: TextStyle(
                          fontSize: MessagesTheme.unread.badgeFontSize,
                          fontFamily: Theme.of(
                            context,
                          ).textTheme.bodySmall?.fontFamily,
                        ),
                        label: Text(
                          (counts[category.$1] as int? ?? 0) > 99
                              ? '99+'
                              : '${counts[category.$1] ?? 0}',
                        ),
                        child: Container(
                          width: MessagesTheme.shortcut.size,
                          height: MessagesTheme.shortcut.size,
                          decoration: BoxDecoration(
                            color: dark
                                ? MessagesTheme.palette.shortcutBackgroundDark
                                : MessagesTheme.palette.shortcutBackgroundLight,
                            borderRadius: BorderRadius.circular(
                              MessagesTheme.shortcut.radius,
                            ),
                          ),
                          child: Icon(
                            category.$4,
                            size: MessagesTheme.shortcut.iconSize,
                            color: category.$5,
                          ),
                        ),
                      ),
                      const SizedBox(height: MessagesTheme.shortcutLabelGap),
                      Text(
                        category.$2,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: MessagesTheme.shortcut.labelFontSize,
                          color: colors.common.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
