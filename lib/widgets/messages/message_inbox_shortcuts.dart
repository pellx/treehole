import 'package:flutter/material.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/messages/messages_theme.dart';

/// 顶部三个系统消息入口：回复、公告、通知。通知沿用已有的 moderation 分类。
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
    final theme = Theme.of(context);
    final layout = MessagesLayout.of(context);
    final side = layout.shortcutSide;
    final labelStyle = TextStyle(
      fontSize: MessagesTheme.shortcut.labelFontSize,
      height: layout.labelHeight / MessagesTheme.shortcut.labelFontSize,
      color: theme.extension<AppColors>()!.common.onSurface,
    );
    final background = theme.brightness == Brightness.dark
        ? MessagesTheme.palette.shortcutBackgroundDark
        : MessagesTheme.palette.shortcutBackgroundLight;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        side,
        layout.shortcutTop,
        side,
        layout.shortcutBottom,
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
              '通知',
              '通知',
              Icons.mail_rounded,
              MessagesTheme.icons.moderationIconColor,
            ),
          ])
            Expanded(
              child: InkWell(
                overlayColor: MessagesTheme.tapOverlay,
                splashFactory: NoSplash.splashFactory,
                borderRadius: BorderRadius.circular(12),
                onTap: onOpen == null
                    ? null
                    : () => onOpen!(category.$1, category.$3),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Badge(
                      isLabelVisible:
                          showUnread && (counts[category.$1] as int? ?? 0) > 0,
                      backgroundColor: MessagesTheme.unread.color,
                      textColor: Colors.white,
                      largeSize: MessagesTheme.unread.badgeSize,
                      textStyle: TextStyle(
                        fontSize: MessagesTheme.unread.badgeFontSize,
                        fontFamily: theme.textTheme.bodySmall?.fontFamily,
                      ),
                      label: Text(
                        (counts[category.$1] as int? ?? 0) > 99
                            ? '99+'
                            : '${counts[category.$1] ?? 0}',
                      ),
                      child: Container(
                        width: layout.shortcutSize,
                        height: layout.shortcutSize,
                        decoration: BoxDecoration(
                          color: background,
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
                    SizedBox(height: layout.labelGap),
                    Text(
                      category.$2,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: labelStyle,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
