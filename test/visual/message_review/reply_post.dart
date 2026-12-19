import 'package:flutter/material.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/common/layout_theme.dart';
import 'package:treehole/theme/post/post_card_theme.dart';
import 'package:treehole/theme/square/square_top_bar_theme.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';
import 'package:treehole/widgets/app_toast.dart';

typedef _SentReply = ({String text, String? author});

/// 由本次预览持有；匿名回复没有署名，也不保留可反查的账号或头像。
class ReviewReply {
  ReviewReply({
    required this.postId,
    required this.original,
    required this.text,
    this.name,
    required this.time,
  });

  final int postId;
  final String original;
  final String text;
  final String? name;
  final String time;
  final _sent = <_SentReply>[];
}

/// 与 PostCard._idWidget 一致。仅将外层定位交给通知卡片或广场卡片。
class ReviewPostNumber extends StatelessWidget {
  const ReviewPostNumber({super.key, required this.postId});

  final int postId;

  @override
  Widget build(BuildContext context) {
    const id = PostCardTheme.id;
    final digits = postId.toString();
    final tint = Theme.of(context).extension<AppColors>()!.postCard.idTint;
    return Semantics(
      label: '帖子编号 $postId',
      excludeSemantics: true,
      child: RotatedBox(
        quarterTurns: id.vertical ? 3 : 0,
        child: ColorFiltered(
          colorFilter: ColorFilter.mode(tint, BlendMode.srcIn),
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

Future<bool> showQuickReply(BuildContext context, ReviewReply reply) async {
  final sent = await showModalBottomSheet<_SentReply>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuickReply(reply),
  );
  if (sent == null || sent.text.isEmpty) return false;
  reply._sent.add(sent);
  return true;
}

class _QuickReply extends StatefulWidget {
  const _QuickReply(this.reply);

  final ReviewReply reply;

  @override
  State<_QuickReply> createState() => _QuickReplyState();
}

class _QuickReplyState extends State<_QuickReply> {
  static const _selfName = '小树'; // 仅用于离线预览的虚构昵称。
  String _draft = '';
  bool _signed = false;

  void _send(String value) {
    final text = value.trim();
    if (text.isNotEmpty && ModalRoute.of(context)!.isCurrent) {
      Navigator.pop<_SentReply>(context, (
        text: text,
        author: _signed ? _selfName : null,
      ));
    }
  }

  Widget _authorButton(PostCreateColors colors) {
    const input = PostCardTheme.commentInput;
    final size = Size.square(input.authorBtnSize);
    return TextFieldTapRegion(
      child: MergeSemantics(
        child: Semantics(
          label: '回复署名',
          toggled: _signed,
          child: IconButton(
            key: const Key('reply-author'),
            onPressed: () => setState(() => _signed = !_signed),
            style: IconButton.styleFrom(
              // 维持原帖按钮的视觉尺寸，外围仍是完整的触控区域。
              minimumSize: size,
              fixedSize: size,
              padding: EdgeInsets.zero,
              tapTargetSize: MaterialTapTargetSize.padded,
              backgroundColor: _signed
                  ? colors.authorActiveFill
                  : colors.fieldBg,
              foregroundColor: _signed
                  ? colors.authorActiveIcon
                  : colors.authorIcon,
              side: BorderSide(
                color: _signed ? colors.authorActiveFill : colors.authorBorder,
                width: input.authorBtnBorderWidth,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(input.authorBtnRadius),
              ),
            ),
            icon: Icon(
              _signed ? Icons.person : Icons.person_outline,
              size: input.authorBtnIconSize,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final pc = colors.postCard;
    const input = PostCardTheme.commentInput;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Material(
        color: pc.commentInputBarBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '回复${widget.reply.name ?? '匿名留言'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, color: pc.title),
                      ),
                    ),
                    SizedBox(width: input.btnGap),
                    Text(
                      _signed ? '署名：$_selfName' : '不署名',
                      style: TextStyle(
                        fontSize: PostCardTheme.comment.authorFontSize,
                        color: _signed ? pc.commentAuthor : pc.commentDate,
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭',
                      icon: const Icon(Icons.close_rounded, size: 21),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.reply.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pc.commentDate),
                  ),
                ),
                SizedBox(height: input.sectionMarginTop),
                Row(
                  children: [
                    Expanded(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: input.height,
                          maxHeight: input.maxHeight,
                        ),
                        child: TextField(
                          key: const Key('reply-input'),
                          autofocus: true,
                          minLines: 1,
                          maxLines: null,
                          keyboardType: TextInputType.multiline,
                          textInputAction: TextInputAction.send,
                          onChanged: (value) => setState(() => _draft = value),
                          onSubmitted: _send,
                          style: TextStyle(
                            fontSize: input.fontSize,
                            height: PostCardTheme.comment.lineHeight,
                            color: pc.commentContent,
                          ),
                          decoration: InputDecoration(
                            hintText: '写下回复',
                            hintStyle: TextStyle(color: pc.commentDate),
                            isDense: true,
                            filled: true,
                            fillColor: pc.commentInputFieldBg,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: input.paddingH,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(input.radius),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: input.btnGap),
                    _authorButton(colors.postCreate),
                    SizedBox(width: input.btnGap),
                    IconButton.filled(
                      key: const Key('reply-send'),
                      tooltip: '发送',
                      onPressed: _draft.trim().isEmpty
                          ? null
                          : () => _send(_draft),
                      style: IconButton.styleFrom(
                        backgroundColor: pc.commentSendActiveBg,
                        foregroundColor: pc.commentSendActiveIcon,
                        disabledBackgroundColor: pc.commentSendInactiveBg,
                        disabledForegroundColor: pc.commentSendInactiveIcon,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            input.authorBtnRadius,
                          ),
                        ),
                      ),
                      icon: Icon(Icons.send, size: input.authorBtnIconSize),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> openReviewPost(
  BuildContext context,
  ReviewReply reply, {
  List<ReviewReply>? posts,
  int unreadCount = 0,
  bool hasUnread = false,
}) {
  // 以原帖编号而非通知下标关联；快照保留本次预览的回复实例。
  final replies = {
    for (final item in posts ?? const <ReviewReply>[]) item.postId: item,
    reply.postId: reply,
  };
  return Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _ReviewSquare(
        targetId: reply.postId,
        replies: replies,
        unreadCount: unreadCount,
        hasUnread: hasUnread,
      ),
    ),
  );
}

// 正式 SquarePage、PostCard 和 PostCreatePage 会读写账号、草稿或发起请求。
// 在此仅使用原 Post 模型、主题和纯展示部件；原帖正文取自独立于通知列表的样本。
class _ReviewSquare extends StatefulWidget {
  const _ReviewSquare({
    required this.targetId,
    required this.replies,
    required this.unreadCount,
    required this.hasUnread,
  });

  final int targetId;
  final Map<int, ReviewReply> replies;
  final int unreadCount;
  final bool hasUnread;

  @override
  State<_ReviewSquare> createState() => _ReviewSquareState();
}

class _ReviewSquareState extends State<_ReviewSquare> {
  final _target = GlobalKey();
  VoidCallback? _dismissHint;

  late final _posts = <int, Post>{
    for (final (id, time, title, content) in const [
      (82644, '17:18', '落日刚刚好', '今天的晚霞好漂亮，从西操场还能看到月亮。'),
      (82643, '17:13', '旧书交换', '有人想交换读完的小说吗？周末下午可以在南门见。'),
      (82642, '17:06', '校车时间', '刚问过司机，今晚北区回东区的末班车是九点半。'),
      (82640, '16:58', '周末骑行', '沿湖骑一圈大概一个小时，有人想一起吗？'),
      (82639, '16:53', '捡到一串钥匙', '在食堂门口的长椅上捡到的，已经交给值班室了。'),
      (82638, '16:47', '合唱团排练', '这周五排练换到三楼琴房，时间还是晚上七点。'),
      (82636, '16:35', '请教选课', '想选一门艺术类通识课，大家上过电影赏析吗？'),
      (82635, '16:26', '桂花开了', '从宿舍走到实验楼一路都是桂花香。'),
      (82634, '16:14', '借一把球拍', '明天下午去体育馆打羽毛球，服务台可以借球拍吗？'),
      (82633, '16:05', '一起看展', '校园摄影展今晚开幕，想约人吃完晚饭一起去看看。'),
    ])
      id: Post(id: id, title: title, content: content, createdAt: time),
    for (final reply in widget.replies.values)
      reply.postId: Post(
        id: reply.postId,
        title: switch (reply.postId) {
          82641 => '晚上自习的地方',
          82637 => '新图书馆的座位',
          _ => '校园问答',
        },
        content: reply.original,
        createdAt: reply.postId == 82641 ? '17:02' : '16:41',
      ),
  }.values.toList()..sort((a, b) => b.id.compareTo(a.id));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  void _locate() {
    final target = _target.currentContext;
    if (target == null) return;
    final viewport = Scrollable.of(target).position.viewportDimension;
    Scrollable.ensureVisible(
      target,
      alignment: target.size!.height > viewport ? 0 : .32,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  void _hint([String text = '离线预览仅展示原帖所在的广场流']) {
    _dismissHint = showAppToast(context, message: text);
  }

  @override
  void dispose() {
    _dismissHint?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.light
          ? SquareTopBarTheme.background.light
          : SquareTopBarTheme.background.dark,
      bottomNavigationBar: AppBottomNav(
        currentIndex: 0,
        unreadCount: widget.unreadCount,
        hasUnread: widget.hasUnread,
        labels: const ['广场', '收藏', '消息', '我的'],
        onTap: (index) => switch (index) {
          0 => _locate(),
          2 => Navigator.pop(context),
          _ => _hint(),
        },
        onPublishTap: () => _hint('广场＋用于发帖，离线预览不发布'),
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _topBar(colors),
            Expanded(
              child: ColoredBox(
                color: colors.common.background,
                // 少量合成帖子全部布局后再按 ID 定位，不按行高估算滚动距离。
                child: SingleChildScrollView(
                  key: const Key('review-square-feed'),
                  physics: const ClampingScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    LayoutTheme.list.paddingLeft,
                    SquareTopBarTheme.postListTopSpacing,
                    LayoutTheme.list.paddingRight,
                    LayoutTheme.list.paddingBottom,
                  ),
                  child: Column(
                    children: [
                      for (final post in _posts)
                        Padding(
                          padding: EdgeInsets.only(
                            left: PostCardTheme.card.leftMargin,
                            bottom: PostCardTheme.card.marginBottom,
                          ),
                          child: _SquareCard(
                            key: Key('post-target-${post.id}'),
                            post: post,
                            anchor: post.id == widget.targetId ? _target : null,
                            reply: widget.replies[post.id],
                            onAction: _hint,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar(AppColors colors) {
    const tab = SquareTopBarTheme.tab;
    const line = SquareTopBarTheme.indicator;
    final green = colors.common.green;
    return Row(
      children: [
        SizedBox.square(dimension: tab.height, child: const BackButton()),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final label in const ['默认', '问答', '资料', '兴趣', '梗图'])
                  InkWell(
                    onTap: label == '默认' ? _locate : _hint,
                    child: Container(
                      constraints: BoxConstraints(minHeight: tab.height),
                      alignment: Alignment.bottomCenter,
                      padding: const EdgeInsets.symmetric(
                        horizontal: SquareTopBarTheme.itemHorizontalPadding,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: tab.fontSize,
                              fontWeight: label == '默认'
                                  ? tab.selectedFontWeight
                                  : tab.unselectedFontWeight,
                              color: label == '默认'
                                  ? green
                                  : colors.common.onSurface.withValues(
                                      alpha: .7,
                                    ),
                            ),
                          ),
                          Container(
                            margin: EdgeInsets.only(
                              top: line.topSpacing,
                              bottom: line.bottomSpacing,
                            ),
                            width: line.width,
                            height: line.height,
                            decoration: BoxDecoration(
                              color: label == '默认' ? green : Colors.transparent,
                              borderRadius: BorderRadius.circular(
                                line.borderRadius,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(
            right: SquareTopBarTheme.searchIconRightInset,
          ),
          child: SizedBox.square(
            dimension: tab.height,
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.search,
                size: SquareTopBarTheme.searchIconSize,
              ),
              onPressed: _hint,
            ),
          ),
        ),
      ],
    );
  }
}

class _SquareCard extends StatelessWidget {
  const _SquareCard({
    super.key,
    required this.post,
    required this.anchor,
    required this.reply,
    required this.onAction,
  });

  final Post post;
  final GlobalKey? anchor;
  final ReviewReply? reply;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    const card = PostCardTheme.card;
    const text = PostCardTheme.text;
    final colors = Theme.of(context).extension<AppColors>()!;
    final pc = colors.postCard;
    return Column(
      key: anchor,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            border: Border.all(
              color: anchor != null ? colors.common.green : pc.cardBorder,
              width: card.borderWidth,
            ),
            borderRadius: BorderRadius.circular(card.borderRadius),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: PostCardTheme.cardHPadding,
                      vertical: PostCardTheme.title.verticalPadding,
                    ),
                    child: Text(
                      post.title,
                      style: TextStyle(
                        fontSize: text.fontSizeTitle,
                        color: pc.title,
                      ),
                    ),
                  ),
                  Container(height: card.borderWidth, color: pc.cardBorder),
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      PostCardTheme.cardHPadding,
                      card.bodySpacing,
                      PostCardTheme.cardHPadding,
                      0,
                    ),
                    child: Text(
                      post.content,
                      style: TextStyle(
                        fontSize: text.fontSizeContent,
                        color: pc.content,
                        height: text.contentLineHeight,
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                left: PostCardTheme.id.right,
                top: PostCardTheme.id.top,
                child: ReviewPostNumber(postId: post.id),
              ),
            ],
          ),
        ),
        SizedBox(height: PostCardTheme.dateRow.topSpacing),
        _dateRow(colors),
        if (reply case final reply?) _comments(reply, pc),
      ],
    );
  }

  Widget _dateRow(AppColors colors) {
    const dots = PostCardTheme.dots;
    final pc = colors.postCard;
    Widget button(Widget child) => Container(
      width: PostCardTheme.dotsBtnWidth,
      height: dots.btnHeight,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pc.dotsButtonBg,
        borderRadius: BorderRadius.circular(dots.btnRadius),
      ),
      child: child,
    );
    return Row(
      children: [
        SizedBox(width: LayoutTheme.spacing.paddingSm),
        Expanded(
          child: Text(
            '今天 ${post.createdAt}',
            style: TextStyle(
              fontSize: PostCardTheme.text.fontSizeSmall,
              color: pc.dateText,
            ),
          ),
        ),
        InkWell(
          onTap: onAction,
          child: SizedBox(
            height: PostCardTheme.dotsHitHeight,
            child: Row(
              children: [
                button(
                  Icon(Icons.expand_less, size: PostCardTheme.commentIcon.size),
                ),
                const SizedBox(width: PostCardTheme.commentIconGap),
                button(
                  const FittedBox(
                    child: Text(
                      '··',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _comments(ReviewReply reply, PostCardColors pc) {
    const comment = PostCardTheme.comment;
    Widget row(String time, String text, [String? name]) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: comment.dateWidth),
          child: Padding(
            padding: EdgeInsets.only(right: LayoutTheme.spacing.paddingSm),
            child: Text(
              time,
              style: TextStyle(
                fontSize: comment.dateFontSize,
                color: pc.commentDate,
              ),
            ),
          ),
        ),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: comment.fontSize,
              height: comment.lineHeight,
              color: pc.commentContent,
            ),
          ),
        ),
        if (name != null)
          SizedBox(
            width: comment.authorWidth,
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: comment.authorFontSize,
                color: pc.commentAuthor,
              ),
            ),
          ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        color: pc.commentBg,
        borderRadius: BorderRadius.circular(comment.bgRadius),
      ),
      padding: EdgeInsets.fromLTRB(
        LayoutTheme.spacing.paddingSm,
        comment.sectionTopPadding,
        LayoutTheme.spacing.paddingSm,
        PostCardTheme.card.bodySpacing,
      ),
      child: Column(
        children: [
          row(reply.time.split(' ').last, reply.text, reply.name),
          for (final sent in reply._sent) row('刚刚', sent.text, sent.author),
        ],
      ),
    );
  }
}
