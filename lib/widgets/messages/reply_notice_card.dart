import 'package:flutter/material.dart';

import '../../theme/common/app_colors.dart';
import '../../theme/messages/messages_theme.dart';
import '../../theme/post/post_card_theme.dart';

/// 回复通知只消费明确公开的昵称，不能从旧标题、用户编号或头像推断作者。
class ReplyNotice {
  final int id;
  final int? postId;
  final String? authorNickname;
  final String content;
  final String postContent;

  const ReplyNotice._({
    required this.id,
    this.postId,
    this.authorNickname,
    this.content = '',
    this.postContent = '',
  });

  factory ReplyNotice.fromItem(Map<String, dynamic> item) {
    final id = item['id'] as int;
    final postId = item['post_id'];
    if (postId is! int || postId <= 0) return ReplyNotice._(id: id);
    final content = (item['content'] as String? ?? '').trim();
    if (content.isEmpty || content == '你的帖子收到新回复，请打开帖子查看。') {
      return ReplyNotice._(id: id, postId: postId);
    }
    final name = item['author_nickname'];
    return ReplyNotice._(
      id: id,
      postId: postId,
      content: content,
      postContent: (item['post_content'] as String? ?? '').trim(),
      authorNickname:
          item['is_anonymous'] == false &&
              name is String &&
              name.trim().isNotEmpty
          ? name.trim()
          : null,
    );
  }

  bool get canReply => postId != null && content.isNotEmpty;
}

class ReplyNoticeCard extends StatelessWidget {
  const ReplyNoticeCard({
    super.key,
    required this.reply,
    required this.time,
    required this.unread,
    required this.onOpen,
    required this.onQuickReply,
    required this.onMore,
  });

  static const inset = 64.0;
  final ReplyNotice reply;
  final String time;
  final bool unread;
  final VoidCallback? onOpen;
  final VoidCallback? onQuickReply;
  final VoidCallback? onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!.common;
    final dark = theme.brightness == Brightness.dark;
    final name = reply.authorNickname;
    final secondary = dark
        ? MessagesTheme.inbox.previewDark
        : MessagesTheme.inbox.previewLight;
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: inset,
              child: reply.postId == null
                  ? null
                  : Center(child: _PostNumber(postId: reply.postId!)),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: name ?? '有人匿名',
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: .6,
                                  ),
                                ),
                                TextSpan(
                                  text: name == null ? '回复你的帖子' : '回复了你的帖子',
                                  style: TextStyle(
                                    color: secondary,
                                    fontWeight: FontWeight.w400,
                                  ),
                                ),
                              ],
                            ),
                            style: const TextStyle(fontSize: 15, height: 1.4),
                          ),
                        ),
                        if (unread) const NoticeUnreadDot(),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 16, 10),
                    child: Text(
                      reply.content.isNotEmpty
                          ? reply.content
                          : reply.postId == null
                          ? '回复内容暂不可用'
                          : '打开原帖查看回复',
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        color: reply.content.isEmpty
                            ? secondary
                            : colors.onSurface,
                      ),
                    ),
                  ),
                  if (reply.postId != null)
                    Container(
                      margin: const EdgeInsets.only(right: 16),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: dark
                            ? MessagesTheme.palette.shortcutBackgroundDark
                            : MessagesTheme.palette.shortcutBackgroundLight,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        reply.postContent.isEmpty
                            ? '原帖内容暂不可用'
                            : reply.postContent,
                        semanticsLabel: reply.postContent.isEmpty
                            ? null
                            : '原帖，${reply.postContent}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.45,
                          color: secondary,
                        ),
                      ),
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          time,
                          style: TextStyle(fontSize: 13, color: secondary),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (reply.canReply)
                        TextButton.icon(
                          key: Key('reply-quick-${reply.id}'),
                          style: TextButton.styleFrom(
                            foregroundColor: secondary,
                          ),
                          onPressed: onQuickReply,
                          icon: const Icon(Icons.reply_rounded, size: 18),
                          label: const Text('回复'),
                        ),
                      IconButton(
                        key: Key('notice-actions-reply-${reply.id}'),
                        tooltip: '更多回复通知操作',
                        icon: const Icon(Icons.more_horiz_rounded, size: 20),
                        color: secondary,
                        onPressed: onMore,
                      ),
                      const SizedBox(width: 4),
                    ],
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

class NoticeUnreadDot extends StatelessWidget {
  const NoticeUnreadDot({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: '未读',
    child: Badge(
      smallSize: MessagesTheme.unread.dotSize,
      backgroundColor: MessagesTheme.unread.color,
    ),
  );
}

/// 与广场 PostCard 使用相同的数字素材、重叠量和主题色，仅外层定位不同。
class _PostNumber extends StatelessWidget {
  const _PostNumber({required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) {
    const id = PostCardTheme.id;
    final digits = postId.toString();
    final pc = Theme.of(context).extension<AppColors>()!.postCard;
    return Semantics(
      label: '帖子编号 $postId',
      excludeSemantics: true,
      child: RotatedBox(
        quarterTurns: id.vertical ? 3 : 0,
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(pc.idTint, BlendMode.srcIn),
          child: SizedBox(
            width: id.imageOverlap * (digits.length - 1) + id.digitWidth,
            height: id.imageHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = 0; i < digits.length; i++)
                  Positioned(
                    left: i * id.imageOverlap,
                    child: Image.asset(
                      'assets/numbers/${digits[i]}.png',
                      width: id.digitWidth,
                      height: id.imageHeight,
                      fit: BoxFit.fill,
                      errorBuilder: (_, _, _) => Text(digits[i]),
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
