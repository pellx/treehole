import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../api/posts/posts.api.dart';
import '../../models/files/thumbnail.model.dart';
import '../../models/post/comment.model.dart';
import '../../models/post/post.model.dart';
import '../../pages/account/register_page.dart';
import '../../pages/messages/dm_chat_page.dart';
import '../../pages/settings/settings_navigation.dart';
import '../../services/account/session.service.dart';
import '../../services/files/thumbnail.service.dart';
import '../../services/messages/dm.service.dart';
import '../../services/post/post.service.dart';
import '../../services/timezone.service.dart';
import '../../storage/account.storage.dart';
import '../../storage/credential.storage.dart';
import '../../storage/draft.storage.dart';
import '../../storage/image.storage.dart';
import '../../storage/post.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/common/layout_theme.dart';
import '../../theme/post/post_card_theme.dart';
import '../app_bottom_sheet.dart';
import '../app_toast.dart';
import 'image_overlay.dart';
import 'report_reason_dialog.dart';

class PostCard extends StatefulWidget {
  final Post post;
  final List<Comment> comments; // 帖子回复列表
  final VoidCallback? onNeedCommentRefresh;
  final Future<void> Function()? onRefreshPost;
  final void Function(Comment comment)? onCommentCreated; // 评论成功后直接插入
  final Future<DmService> Function() openDm;

  const PostCard({
    super.key,
    required this.post,
    this.comments = const [],
    this.onNeedCommentRefresh,
    this.onRefreshPost,
    this.onCommentCreated,
    this.openDm = DmService.open,
  });

  @override
  State<PostCard> createState() => _PostCardState();
}

class _PostCardState extends State<PostCard> {
  bool _openingDm = false;
  int _accountRevision = 0;
  ({int postId, int? commentId})? _actionTarget;

  Iterable<Comment> get _visibleComments =>
      widget.comments.where((c) => !PostStorage.isCommentHidden(c.id));

  bool _canMessageComment(Comment comment) =>
      comment.id > 0 &&
      comment.postId > 0 &&
      comment.postId == widget.post.id &&
      !comment.blocked &&
      comment.displayAuthor.isNotEmpty;

  Widget _authorMenu(Widget Function(bool expanded) builder, {Comment? comment}) {
    final postId = widget.post.id;
    final commentId = comment?.id;
    final revision = _accountRevision;
    final author = comment?.displayAuthor ?? widget.post.displayAuthor;
    return _MessageAuthorButton(
      // 署名变化、卡片复用或切号时，一并丢弃展开状态和旧菜单回调。
      key: ValueKey((postId, commentId, revision, author)),
      author: author,
      onMessage: () => _messageAuthor(postId, commentId, revision),
      builder: builder,
    );
  }

  Future<void> _messageAuthor(int postId, int? commentId, int revision) async {
    bool sourceVisible() {
      if (!mounted ||
          widget.post.id != postId ||
          PostStorage.isPostHidden(postId)) {
        return false;
      }
      if (commentId == null) return widget.post.displayAuthor.isNotEmpty;
      return _visibleComments
          .take(_commentsShowCount)
          .any((c) => c.id == commentId && _canMessageComment(c));
    }

    bool current() => revision == _accountRevision && sourceVisible();

    if (_openingDm || !current()) return;
    _openingDm = true;
    DmService? api;
    try {
      try {
        api = await widget.openDm();
      } on DmException catch (error) {
        if (!error.requiresLogin) rethrow;
        // 会话校验过期时可能已经清空了旧账号；只有未登录时才引导登录。
        if (!mounted || CredentialStorage.current != null || !sourceVisible()) {
          return;
        }
        final loggedIn = await Navigator.of(
          context,
        ).push<bool>(MaterialPageRoute(builder: (_) => const RegisterPage()));
        if (loggedIn != true || !mounted) return;
        revision = _accountRevision;
        if (!current()) return;
        api = await widget.openDm();
      }
      if (!current()) return;
      final result = commentId == null
          ? await api.fromPost(postId)
          : await api.fromComment(commentId);
      if (!mounted || !current()) return;
      final conversation = result['conversation'] as Map<String, dynamic>;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => DmChatPage(
            api: api!,
            conversationId: conversation['id'] as int,
            peerId: conversation['peer_user_id'] as int,
            userId: result['user_id'] as int,
            initialConversation: conversation,
            fromAuthor: true,
          ),
        ),
      );
    } catch (error) {
      if (mounted && current()) {
        showAppToast(context, message: error.toString());
      }
    } finally {
      api?.close();
      _openingDm = false;
    }
  }

  bool _expanded = false; // 正文是否展开
  bool _hasBeenExpanded = false; // 是否曾经被展开过
  int _commentsShowCount = PostCardTheme.comment.maxShown; // 当前展开的回复数
  OverlayEntry? _commentOverlay; // 评论输入浮层
  final _commentController = TextEditingController();
  final _commentFocusNode = FocusNode();
  bool _commentHasAuthor = false;
  bool _commentMultiLine = false; // 多行时去掉垂直 padding
  bool _commentHadText = false; // 跟踪是否有文字（发送按钮状态）
  String? _commentAuthorHint; // 署名提示文字
  Timer? _commentAuthorTimer;
  final _commentTextFieldKey = GlobalKey(); // 保持 TextField 状态跨重建
  final _cardKey = GlobalKey(); // 卡片定位
  final _dateRowKey = GlobalKey(); // 日期行定位
  final _commentSectionKey = GlobalKey(); // 回复区域底部定位
  final _commentInputBarKey = GlobalKey(); // 输入栏定位（用于滚动对齐）
  bool _commentKeyboardVisible = false; // 跟踪键盘状态
  double _commentLastBottomInset = 0; // 上次键盘高度
  Timer? _commentScrollTimer; // 滚动对齐防抖计时器
  double _commentLastAlignedBottomInset = -1; // 上次对齐时的键盘高度

  @override
  void initState() {
    super.initState();
    PostStorage.visibilityRevision.addListener(_visibilityChanged);
    CredentialStorage.owner.addListener(_accountChanged);
    widget.onNeedCommentRefresh?.call();
    _commentController.addListener(_onCommentTextChanged);
    _commentFocusNode.addListener(_onCommentFocusChanged);
  }

  @override
  void didUpdateWidget(covariant PostCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _checkActionTarget();
  }

  // 卡片复用、回复被移除或隐藏后，旧菜单的回调也随高亮一起失效。
  void _checkActionTarget() {
    final target = _actionTarget;
    if (target == null) return;
    if (widget.post.id != target.postId ||
        PostStorage.isPostHidden(target.postId) ||
        (target.commentId != null &&
            !_visibleComments
                .take(_commentsShowCount)
                .any((c) => c.id == target.commentId))) {
      _actionTarget = null;
    }
  }

  void _accountChanged() {
    setState(() {
      _accountRevision++;
      _actionTarget = null;
    });
    _dismissCommentOverlay();
    _commentController.removeListener(_onCommentTextChanged);
    _commentController.clear();
    _commentController.addListener(_onCommentTextChanged);
    _commentMultiLine = false;
  }

  void _visibilityChanged() {
    if (!mounted) return;
    if (PostStorage.isPostHidden(widget.post.id)) _dismissCommentOverlay();
    setState(_checkActionTarget);
  }

  void _onCommentFocusChanged() {
    if (!_commentFocusNode.hasFocus) {
      _dismissCommentOverlay();
    }
  }

  void _onCommentTextChanged() {
    final text = _commentController.text.trim();
    final hasText = text.isNotEmpty;
    final needsRebuild = hasText != _commentHadText;

    // 文本空/非空状态变化 → 重建（更新发送按钮）
    if (hasText != _commentHadText) {
      _commentHadText = hasText;
    }

    // 保存草稿
    DraftStorage.saveCommentDraft(widget.post.id, _commentController.text);

    if (text.isEmpty) {
      if (_commentMultiLine || needsRebuild) {
        _commentMultiLine = false;
        _commentOverlay?.markNeedsBuild();
      }
      return;
    }

    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(fontSize: 14, height: 1.4),
      ),
      textDirection: TextDirection.ltr,
    );
    final screenW = MediaQuery.of(context).size.width;
    final availW =
        screenW -
        PostCardTheme.commentInput.sectionMarginBottom * 2 -
        PostCardTheme.commentInput.authorBtnSize * 2 -
        PostCardTheme.commentInput.btnGap * 2 -
        PostCardTheme.commentInput.paddingH * 2;
    painter.layout(maxWidth: availW);
    final isMulti = painter.height > 19.6 * 1.2;

    if (isMulti != _commentMultiLine || needsRebuild) {
      _commentMultiLine = isMulti;
      _commentOverlay?.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    PostStorage.visibilityRevision.removeListener(_visibilityChanged);
    CredentialStorage.owner.removeListener(_accountChanged);
    _commentController.removeListener(_onCommentTextChanged);
    _commentFocusNode.removeListener(_onCommentFocusChanged);
    _commentOverlay?.remove();
    _commentAuthorTimer?.cancel();
    _commentScrollTimer?.cancel();
    _commentController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  String _dateTransform(String dateStr) => TimezoneService.format(dateStr);

  String _timeTransform(String dateStr) =>
      TimezoneService.format(dateStr, showDate: false);

  @override
  Widget build(BuildContext context) {
    if (PostStorage.isPostHidden(widget.post.id)) {
      return const SizedBox.shrink();
    }
    final post = widget.post;
    final isLong = post.content.length > PostCardTheme.text.contentMaxLength;
    final remaining = isLong
        ? post.content.length - PostCardTheme.text.contentMaxLength
        : 0;
    final displayContent = (_expanded || !isLong)
        ? post.content
        : post.content.substring(0, PostCardTheme.text.contentMaxLength);
    final hasBody =
        post.content.isNotEmpty ||
        post.images.isNotEmpty ||
        post.attachments.isNotEmpty;

    final colors = Theme.of(context).extension<AppColors>()!;
    final primary = Theme.of(context).colorScheme.onSurface;
    final pc = colors.postCard;

    return Padding(
      key: _cardKey,
      padding: EdgeInsets.only(
        bottom: PostCardTheme.card.marginBottom,
        left: PostCardTheme.card.leftMargin,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _postFrame(
            pc,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _titleRow(post, primary, colors),
                    if (hasBody)
                      Container(
                        height: PostCardTheme.card.borderWidth,
                        color: pc.cardBorder,
                      ),
                    if (hasBody)
                      Padding(
                        padding: EdgeInsets.only(
                          left: PostCardTheme.cardHPadding,
                          right: PostCardTheme.cardHPadding,
                          top: PostCardTheme.card.bodySpacing,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (post.content.isNotEmpty)
                              _content(displayContent, pc),
                            if (post.images.isNotEmpty) _images(post),
                            if (post.attachments.isNotEmpty)
                              _attachments(post, colors),
                          ],
                        ),
                      ),
                  ],
                ),
                if (_actionTarget == (postId: post.id, commentId: null))
                  _actionHighlight(
                    colors,
                    ValueKey('action-highlight-post-${post.id}'),
                  ),
                _idWidget(post, pc),
              ],
            ),
          ),
          SizedBox(height: PostCardTheme.dateRow.topSpacing),
          Container(
            key: _dateRowKey,
            child: _dateRow(colors, isLong, remaining),
          ),
          SizedBox(height: PostCardTheme.dateRow.bottomSpacing),
          if (widget.comments.isNotEmpty) _commentSection(colors),
        ],
      ),
    );
  }

  Widget _postFrame(PostCardColors pc, {required Widget child}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () {
        if (_commentOverlay == null) _onComment();
      },
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: pc.cardBorder,
            width: PostCardTheme.card.borderWidth,
          ),
          borderRadius: BorderRadius.circular(PostCardTheme.card.borderRadius),
        ),
        child: child,
      ),
    );
  }

  Widget _actionHighlight(AppColors colors, Key key, {bool comment = false}) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark
        ? colors.common.accentText.withValues(alpha: 1)
        : colors.common.expandIconActive;
    // 原卡框占用 Stack 外的边宽。回复行没有行间距，只向左右留白延伸。
    final dx = comment
        ? LayoutTheme.spacing.paddingSm / 2
        : PostCardTheme.card.borderWidth;
    final dy = comment ? 0.0 : PostCardTheme.card.borderWidth;
    return Positioned.fill(
      key: const ValueKey('action-outline'),
      left: -dx,
      right: -dx,
      top: -dy,
      bottom: -dy,
      child: IgnorePointer(
        child: DecoratedBox(
          key: key,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: dark ? 0.18 : 0.10),
            border: Border.all(color: accent, width: comment ? 1.5 : 2.2),
            borderRadius: BorderRadius.circular(
              comment
                  ? PostCardTheme.comment.bgRadius
                  : PostCardTheme.card.borderRadius,
            ),
          ),
        ),
      ),
    );
  }

  Widget _titleRow(post, Color primary, AppColors colors) {
    return Padding(
      padding: EdgeInsets.only(
        left: PostCardTheme.cardHPadding,
        right: PostCardTheme.cardHPadding,
        top: PostCardTheme.title.verticalPadding,
        bottom: PostCardTheme.title.verticalPadding,
      ),
      child: _TitleAuthorRow(
        post: post,
        primary: primary,
        colors: colors,
        wrapAuthor: (child) => _authorMenu((_) => child),
      ),
    );
  }

  Widget _idWidget(post, PostCardColors pc) {
    final len = post.id.toString().length;

    final child = ColorFiltered(
      colorFilter: ColorFilter.mode(pc.idTint, BlendMode.srcIn),
      child: SizedBox(
        width: PostCardTheme.id.imageOverlap * (len - 1) + PostCardTheme.id.digitWidth,
        height: PostCardTheme.id.imageHeight,
        child: Stack(
          clipBehavior: Clip.none,
          children: List.generate(len, (i) {
            final digit = post.id.toString()[i];
            return Positioned(
              left: i * PostCardTheme.id.imageOverlap * 1.0,
              child: Image.asset(
                'assets/numbers/$digit.png',
                width: PostCardTheme.id.digitWidth,
                height: PostCardTheme.id.imageHeight,
                fit: BoxFit.fill,
                errorBuilder: (context, error, stackTrace) => Text(
                  digit,
                  style: TextStyle(
                    fontSize: PostCardTheme.text.fontSizeId,
                    color: pc.idErrorFallback,
                  ),
                ),
              ),
            );
          }),
        ),
      ),
    );

    Widget content = child;
    if (PostCardTheme.id.vertical) {
      content = RotatedBox(quarterTurns: 3, child: content);
    }

    return Positioned(
      left: PostCardTheme.id.right,
      top: PostCardTheme.id.top,
      child: content,
    );
  }

  Widget _content(String displayContent, PostCardColors pc) {
    return Text(
      displayContent,
      style: TextStyle(
        fontSize: PostCardTheme.text.fontSizeContent,
        color: pc.content,
        height: PostCardTheme.text.contentLineHeight,
      ),
    );
  }

  Widget _images(post) {
    if (post.images.isEmpty) return const SizedBox.shrink();
    final count = post.images.length;

    if (count == 1) {
      return _buildSingleImage(post);
    } else {
      return _buildGrid(post);
    }
  }

  List<GlobalKey> _gridKeys = [];
  List<GlobalKey> _singleKey = [];

  void _openOverlay(List<PostImage> images, int index, List<GlobalKey> keys) {
    if (ImageOverlay.currentEntry != null) return;
    final rects = <Rect?>[];
    for (final key in keys) {
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null) {
        rects.add(null);
        continue;
      }
      final offset = box.localToGlobal(Offset.zero);
      final size = box.size;
      rects.add(Rect.fromLTWH(offset.dx, offset.dy, size.width, size.height));
    }
    // 确保至少有 index 对应的 rect
    while (rects.length <= index) {
      rects.add(null);
    }

    final thumbs = <Uint8List?>[];
    for (final img in images) {
      thumbs.add(ImageStorage.getThumbnail(img.fileName)?.bytes);
    }

    final overlay = Overlay.of(context);
    ImageOverlay.currentEntry = OverlayEntry(
      builder: (_) {
        return ImageOverlay(
          images: images,
          initialIndex: index,
          thumbRects: rects,
          thumbnails: thumbs,
        );
      },
    );
    overlay.insert(ImageOverlay.currentEntry!);
  }

  Widget _buildSingleImage(post) {
    if (_singleKey.isEmpty) _singleKey = [GlobalKey()];
    return GestureDetector(
      onTap: () => _openOverlay(post.images, 0, _singleKey),
      child: Padding(
        padding: EdgeInsets.only(
          top: PostCardTheme.card.imageTop,
          bottom: PostCardTheme.card.imageBottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight:
                PostCardTheme.thumbnails.singleImageMaxRatio * PostCardTheme.text.titleAuthorMaxWidth,
          ),
          child: SizedBox(
            key: _singleKey[0],
            child: ThumbnailImage(
              key: ValueKey(post.images[0].fileName),
              fileName: post.images[0].fileName,
              fit: BoxFit.contain,
              constrainSingle: true,
              apiWidth: post.images[0].width,
              apiHeight: post.images[0].height,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(post) {
    if (_gridKeys.length != post.images.length) {
      _gridKeys = List.generate(post.images.length, (_) => GlobalKey());
    }

    return Padding(
      padding: EdgeInsets.only(
        top: PostCardTheme.card.imageTop,
        bottom: PostCardTheme.card.imageBottom,
      ),
      child: Wrap(
        spacing: PostCardTheme.thumbnails.thumbnailGap,
        runSpacing: PostCardTheme.thumbnails.thumbnailGap,
        children: post.images.asMap().entries.take(12).map<Widget>((entry) {
          final i = entry.key;
          final img = entry.value;
          return GestureDetector(
            onTap: () => _openOverlay(post.images, i, _gridKeys),
            child: SizedBox(
              key: _gridKeys[i],
              width: PostCardTheme.thumbnails.gridImageSize,
              height: PostCardTheme.thumbnails.gridImageSize,
              child: ThumbnailImage(
                key: ValueKey(img.fileName),
                fileName: img.fileName,
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _attachments(post, AppColors colors) {
    final pc = colors.postCard;
    return Padding(
      padding: EdgeInsets.only(top: LayoutTheme.spacing.paddingSm),
      child: Column(
        children: post.attachments.map<Widget>((att) {
          return Text(
            '📎 ${att.sourceName}',
            style: TextStyle(
              fontSize: PostCardTheme.text.fontSizeSmall,
              color: pc.attachmentText,
            ),
          );
        }).toList(),
      ),
    );
  }

  // 回复区域：无边框，默认折叠显示前 commentMaxShown 条，末尾有展开/收起文字按钮
  Widget _commentSection(AppColors colors) {
    final pc = colors.postCard;
    final all = _visibleComments.toList();
    final showMore = all.length > _commentsShowCount;
    final hasMinus = _commentsShowCount > PostCardTheme.comment.maxShown;
    final visible = all.take(_commentsShowCount).toList();
    final postDay = widget.post.createdAt.length >= 10
        ? widget.post.createdAt.substring(0, 10)
        : '';

    String? lastDay;
    final rows = <Widget>[];
    for (int i = 0; i < visible.length; i++) {
      final cmtDay = visible[i].createdAt.length >= 10
          ? visible[i].createdAt.substring(0, 10)
          : '';
      if (cmtDay != postDay && cmtDay != lastDay) {
        rows.add(
          Padding(
            key: ValueKey('sep_$cmtDay'),
            padding: EdgeInsets.only(bottom: PostCardTheme.comment.verticalPadding),
            child: _commentDateSeparator(visible[i].createdAt, colors),
          ),
        );
      }
      rows.add(
        Padding(
          key: ValueKey('cmt_${visible[i].id}'),
          padding: EdgeInsets.only(bottom: PostCardTheme.comment.verticalPadding),
          child: LayoutBuilder(
            builder: (ctx, constraints) =>
                _commentRow(ctx, visible[i], colors, constraints.maxWidth),
          ),
        ),
      );
      lastDay = cmtDay;
    }
    if (showMore || hasMinus) {
      final remain = all.length - _commentsShowCount;
      rows.add(
        Align(
          key: const ValueKey('comment_btns'),
          alignment: Alignment.centerRight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showMore) ...[
                Padding(
                  padding: EdgeInsets.only(
                    top: PostCardTheme.comment.remainTopOffset,
                  ),
                  child: Text(
                    '+$remain',
                    style: TextStyle(
                      fontSize: PostCardTheme.comment.remainFontSize,
                      color: pc.commentRemain,
                    ),
                  ),
                ),
                SizedBox(width: PostCardTheme.comment.remainBtnGap),
              ],
              if (hasMinus)
                GestureDetector(
                  onTap: () => setState(
                    () => _commentsShowCount = PostCardTheme.comment.maxShown,
                  ),
                  child: SvgPicture.asset(
                    'assets/minus.svg',
                    width: PostCardTheme.comment.btnSize,
                    height: PostCardTheme.comment.btnSize,
                    colorFilter: ColorFilter.mode(
                      pc.commentIcon,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              if (showMore && hasMinus)
                SizedBox(width: PostCardTheme.comment.btnGap),
              if (showMore)
                GestureDetector(
                  onTap: () => setState(
                    () => _commentsShowCount += PostCardTheme.comment.step,
                  ),
                  child: SvgPicture.asset(
                    'assets/plus.svg',
                    width: PostCardTheme.comment.btnSize,
                    height: PostCardTheme.comment.btnSize,
                    colorFilter: ColorFilter.mode(
                      pc.commentIcon,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Container(
      key: _commentSectionKey,
      margin: EdgeInsets.only(top: PostCardTheme.comment.sectionMarginTop),
      decoration: BoxDecoration(
        color: pc.commentBg,
        borderRadius: BorderRadius.circular(PostCardTheme.comment.bgRadius),
      ),
      padding: EdgeInsets.only(
        left: LayoutTheme.spacing.paddingSm,
        right: LayoutTheme.spacing.paddingSm,
        top: PostCardTheme.comment.sectionTopPadding,
        bottom: PostCardTheme.card.bodySpacing,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: rows,
      ),
    );
  }

  Widget _commentDateSeparator(String dateStr, AppColors colors) {
    final pc = colors.postCard;
    return Padding(
      padding: EdgeInsets.only(bottom: PostCardTheme.comment.verticalPadding),
      child: Row(
        children: [
          Text(
            _dateOnlyTransform(dateStr),
            style: TextStyle(
              fontSize: PostCardTheme.comment.dateFontSize,
              color: pc.commentDate,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: PostCardTheme.comment.dateLineTopOffset),
              child: Container(height: 1, color: pc.commentDateSeparatorLine),
            ),
          ),
        ],
      ),
    );
  }

  // ---- 评论输入覆盖层（全屏宽 + 键盘同步）----

  Widget _buildCommentOverlay() {
    return Builder(
      builder: (ctx) {
        final colors = Theme.of(ctx).extension<AppColors>()!;
        final pc = colors.postCard;
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        final safeBottom = MediaQuery.of(ctx).padding.bottom;
        final keyboardUp = bottomInset > 0;

        // 键盘高度下降 → 立即关闭输入栏
        if (_commentKeyboardVisible && bottomInset < _commentLastBottomInset) {
          _commentKeyboardVisible = false;
          _commentScrollTimer?.cancel();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            _dismissCommentOverlay();
          });
        } else {
          _commentKeyboardVisible = keyboardUp;
        }

        // 键盘升起或高度变化稳定时，自动平滑滚动对齐帖子底部到输入栏上方
        if (keyboardUp &&
            (bottomInset - _commentLastAlignedBottomInset).abs() > 1) {
          _commentScrollTimer?.cancel();
          _commentScrollTimer = Timer(const Duration(milliseconds: 60), () {
            _commentLastAlignedBottomInset = bottomInset;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToAlignPostBottom();
            });
          });
        }

        _commentLastBottomInset = bottomInset;

        return Material(
          color: Colors.transparent,
          child: Stack(
            children: [
              // 署名提示（输入栏上方）
              if (_commentAuthorHint != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom:
                      (bottomInset > 0
                          ? bottomInset
                          : safeBottom +
                                PostCardTheme.commentInput.sectionMarginBottom) +
                      PostCardTheme.commentInput.height +
                      PostCardTheme.commentInput.authorHintOffset,
                  child: Center(
                    child: Text(
                      _commentAuthorHint!,
                      style: TextStyle(
                        fontSize: 14,
                        color: colors.postCreate.bottomHintText,
                      ),
                    ),
                  ),
                ),
              // 输入栏贴在键盘上方
              Positioned(
                left: 0,
                right: 0,
                bottom: bottomInset > 0
                    ? bottomInset
                    : safeBottom + PostCardTheme.commentInput.sectionMarginBottom,
                child: Container(
                  key: _commentInputBarKey,
                  color: pc.commentInputBarBg,
                  padding: EdgeInsets.only(
                    left: PostCardTheme.commentInput.sectionMarginBottom,
                    right: PostCardTheme.commentInput.sectionMarginBottom,
                    top: PostCardTheme.commentInput.sectionMarginTop,
                    bottom: bottomInset > 0
                        ? PostCardTheme.commentInput.sectionMarginBottom
                        : 0,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: PostCardTheme.commentInput.height,
                            maxHeight: PostCardTheme.commentInput.maxHeight,
                          ),
                          child: Stack(
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  color: pc.commentInputFieldBg,
                                  borderRadius: BorderRadius.circular(
                                    PostCardTheme.commentInput.radius,
                                  ),
                                ),
                                child: TextField(
                                  key: _commentTextFieldKey,
                                  controller: _commentController,
                                  focusNode: _commentFocusNode,
                                  autofocus: true,
                                  minLines: 1,
                                  maxLines: null,
                                  keyboardType: TextInputType.multiline,
                                  textAlignVertical: _commentMultiLine
                                      ? TextAlignVertical.top
                                      : TextAlignVertical.center,
                                  style: TextStyle(
                                    fontSize: PostCardTheme.commentInput.fontSize,
                                    color: pc.commentContent,
                                    height: 1.4,
                                  ),
                                  decoration: InputDecoration(
                                    hintText: '输入评论...',
                                    hintStyle: TextStyle(
                                      fontSize: PostCardTheme.commentInput.fontSize,
                                      color: pc.commentDate,
                                      height: 1.4,
                                    ),
                                    contentPadding: _commentMultiLine
                                        ? EdgeInsets.symmetric(
                                            horizontal:
                                                PostCardTheme.commentInput.paddingH,
                                          )
                                        : EdgeInsets.fromLTRB(
                                            PostCardTheme.commentInput.paddingH,
                                            10,
                                            PostCardTheme.commentInput.paddingH,
                                            10,
                                          ),
                                    border: InputBorder.none,
                                    isDense: true,
                                  ),
                                  textInputAction: TextInputAction.send,
                                  onSubmitted: (_) => _submitComment(),
                                ),
                              ),
                              if (!AccountStorage.isRegistered())
                                Positioned.fill(
                                  child: GestureDetector(
                                    onTap: () async {
                                      final registered =
                                          await Navigator.of(
                                            context,
                                          ).push<bool>(
                                            bottomUpRoute<bool>(
                                              const RegisterPage(),
                                            ),
                                          );
                                      if (registered == true && mounted) {
                                        setState(() {});
                                      }
                                    },
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: pc.commentInputFieldBg,
                                        borderRadius: BorderRadius.circular(
                                          PostCardTheme.commentInput.radius,
                                        ),
                                      ),
                                      alignment: Alignment.centerLeft,
                                      padding: _commentMultiLine
                                          ? EdgeInsets.symmetric(
                                              horizontal: PostCardTheme.commentInput.paddingH,
                                            )
                                          : EdgeInsets.fromLTRB(
                                              PostCardTheme.commentInput.paddingH,
                                              10,
                                              PostCardTheme.commentInput.paddingH,
                                              10,
                                            ),
                                      child: Text(
                                        '目前未绑定账号，请注册',
                                        style: TextStyle(
                                          fontSize:
                                              PostCardTheme.commentInput.fontSize,
                                          color: pc.commentDate,
                                          height: 1.4,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      SizedBox(width: PostCardTheme.commentInput.btnGap),
                      _commentAuthorBtn(colors),
                      SizedBox(width: PostCardTheme.commentInput.btnGap),
                      _commentSendBtn(colors),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _commentAuthorBtn(AppColors colors) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        _commentHasAuthor = !_commentHasAuthor;
        _commentAuthorTimer?.cancel();
        _commentAuthorHint = _commentHasAuthor ? '开启署名' : '关闭署名';
        _commentOverlay?.markNeedsBuild();
        _commentAuthorTimer = Timer(
          const Duration(milliseconds: PostCardTheme.commentInputAuthorHintMs),
          () {
            _commentAuthorHint = null;
            _commentOverlay?.markNeedsBuild();
          },
        );
      },
      child: Container(
        width: PostCardTheme.commentInput.authorBtnSize,
        height: PostCardTheme.commentInput.authorBtnSize,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(
            PostCardTheme.commentInput.authorBtnRadius,
          ),
          color: _commentHasAuthor
              ? colors.postCreate.authorActiveFill
              : colors.postCreate.fieldBg,
          border: Border.all(
            color: _commentHasAuthor
                ? colors.postCreate.authorActiveFill
                : colors.postCreate.authorBorder,
            width: PostCardTheme.commentInput.authorBtnBorderWidth,
          ),
        ),
        child: Icon(
          _commentHasAuthor ? Icons.person : Icons.person_outline,
          size: PostCardTheme.commentInput.authorBtnIconSize,
          color: _commentHasAuthor
              ? colors.postCreate.authorActiveIcon
              : colors.postCreate.authorIcon,
        ),
      ),
    );
  }

  Widget _commentSendBtn(AppColors colors) {
    final hasText = _commentController.text.trim().isNotEmpty;
    final pc = colors.postCard;
    return GestureDetector(
      onTap: hasText ? _submitComment : null,
      child: Container(
        width: PostCardTheme.commentInput.authorBtnSize,
        height: PostCardTheme.commentInput.authorBtnSize,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(
            PostCardTheme.commentInput.authorBtnRadius,
          ),
          color: hasText ? pc.commentSendActiveBg : pc.commentSendInactiveBg,
          border: Border.all(
            color: hasText
                ? pc.commentSendActiveBg
                : pc.commentSendInactiveBorder,
            width: PostCardTheme.commentInput.authorBtnBorderWidth,
          ),
        ),
        child: Icon(
          Icons.send,
          size: PostCardTheme.commentInput.authorBtnIconSize,
          color: hasText
              ? pc.commentSendActiveIcon
              : pc.commentSendInactiveIcon,
        ),
      ),
    );
  }

  Future<void> _submitComment() async {
    final owner = CredentialStorage.current?.userId;
    final postId = widget.post.id;
    HapticFeedback.mediumImpact();
    final content = _commentController.text.trim();
    if (content.isEmpty) return;

    // v2 回复：session 必带；署名作者由后端按 session 解析，body 不带 author / user_id
    try {
      final result = await PostsApi.createComment(
        postId: widget.post.id,
        content: content,
        isAnonymous: !_commentHasAuthor,
      );
      if (!mounted ||
          owner != CredentialStorage.current?.userId ||
          widget.post.id != postId) {
        return;
      }
      _commentController.clear();
      DraftStorage.clearCommentDraft(widget.post.id);
      PostStorage.saveComment(result);
      widget.onCommentCreated?.call(result);
      _dismissCommentOverlay();
      widget.onNeedCommentRefresh?.call();
    } catch (e) {
      if (mounted) showAppToast(context, message: e.toString());
    }
  }

  String _dateOnlyTransform(String dateStr) =>
      TimezoneService.format(dateStr, showTime: false);

  // 单条回复行：[时间] 内容 [署名]
  Widget _commentRow(
    BuildContext rowContext,
    Comment comment,
    AppColors colors,
    double rowWidth,
  ) {
    final pc = colors.postCard;
    const layout = PostCardTheme.comment;
    final contentWidth = max(
      0.0,
      rowWidth - layout.dateWidth - 2 * layout.dateRightMargin,
    );
    final authorWidth = min(layout.authorWidth, contentWidth);
    final row = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _showCommentActions(rowContext, comment),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: PostCardTheme.comment.dateWidth,
            child: Text(
              _timeTransform(comment.createdAt),
              style: TextStyle(
                fontSize: PostCardTheme.comment.dateFontSize,
                color: pc.commentDate,
              ),
            ),
          ),
          SizedBox(width: PostCardTheme.comment.dateRightMargin),
          Expanded(
            child: Text(
              comment.content,
              maxLines: PostCardTheme.comment.maxLines,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: PostCardTheme.comment.fontSize,
                color: pc.commentContent,
                height: PostCardTheme.comment.lineHeight,
              ),
            ),
          ),
          SizedBox(width: PostCardTheme.comment.dateRightMargin),
          if (_canMessageComment(comment))
            _authorMenu(
              (expanded) => ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: authorWidth,
                  maxWidth: expanded
                      ? max(authorWidth, contentWidth / 2)
                      : authorWidth,
                ),
                child: Text(
                  comment.displayAuthor,
                  maxLines: expanded ? null : 1,
                  softWrap: expanded,
                  overflow: expanded
                      ? TextOverflow.visible
                      : TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: PostCardTheme.comment.authorFontSize,
                    color: pc.commentAuthor,
                  ),
                ),
              ),
              comment: comment,
            ),
        ],
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        row,
        if (_actionTarget?.commentId == comment.id)
          _actionHighlight(
            colors,
            ValueKey('action-highlight-comment-${comment.id}'),
            comment: true,
          ),
      ],
    );
  }

  void _copyComment(Comment comment) {
    HapticFeedback.lightImpact();
    Clipboard.setData(ClipboardData(text: comment.content));
    showAppToast(context, message: '已复制该回复');
  }

  Widget _dateRow(AppColors colors, bool isLong, int remaining) {
    final pc = colors.postCard;
    return Stack(
      alignment: Alignment.centerLeft,
      clipBehavior: Clip.none,
      children: [
        Padding(
          padding: EdgeInsets.only(left: LayoutTheme.spacing.paddingSm),
          child: Text(
            _dateTransform(widget.post.createdAt),
            style: TextStyle(
              fontSize: PostCardTheme.text.fontSizeSmall,
              color: pc.dateText,
            ),
          ),
        ),
        if (isLong && !_hasBeenExpanded)
          Positioned(
            top: PostCardTheme.expand.iconTop,
            right:
                PostCardTheme.commentIconRight +
                PostCardTheme.commentIcon.width +
                PostCardTheme.expand.btnDotsGap +
                PostCardTheme.expand.iconSize +
                PostCardTheme.expand.remainGap,
            child: Text(
              '+$remaining',
              style: TextStyle(
                fontSize: PostCardTheme.text.fontSizeSmall,
                color: pc.commentDate,
              ),
            ),
          ),
        if (isLong)
          Positioned(
            top: PostCardTheme.expand.iconTop,
            right:
                PostCardTheme.commentIconRight +
                PostCardTheme.commentIcon.width +
                PostCardTheme.expand.btnDotsGap,
            child: GestureDetector(
              onTap: () => setState(() {
                _expanded = !_expanded;
                _hasBeenExpanded = true;
              }),
              child: AnimatedRotation(
                turns: _expanded ? 0.0 : 0.5,
                duration: Duration(milliseconds: PostCardTheme.expand.iconAnimMs),
                child: SvgPicture.asset(
                  'assets/expand_icon.svg',
                  width: PostCardTheme.expand.iconSize,
                  height: PostCardTheme.expand.iconSize,
                  colorFilter: ColorFilter.mode(
                    _hasBeenExpanded ? pc.expandIconGray : pc.expandIconBlue,
                    BlendMode.srcIn,
                  ),
                ),
              ),
            ),
          ),
        // 评论图标按钮（在两点按钮左侧）
        Positioned(
          right: PostCardTheme.commentIconRight,
          top: PostCardTheme.dots.positionedTop,
          child: Container(
            width: PostCardTheme.commentIcon.width,
            height: PostCardTheme.commentIcon.height,
            decoration: BoxDecoration(
              color: pc.dotsButtonBg,
              borderRadius: BorderRadius.circular(PostCardTheme.dots.btnRadius),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.expand_less,
              size: PostCardTheme.commentIcon.size,
              color: colors.common.onSurface,
            ),
          ),
        ),
        // 评论图标按钮扩大点击区
        Positioned(
          right: PostCardTheme.commentIconHitRight,
          top: PostCardTheme.dots.hitTop,
          child: _invisibleHitBox(
            width: PostCardTheme.commentIcon.hitWidth,
            height: PostCardTheme.commentIconHitHeight,
            onTap: _onComment,
          ),
        ),
        // 两点按钮
        Positioned(
          right: PostCardTheme.dotsPositionedRight,
          top: PostCardTheme.dots.positionedTop,
          child: _dotsOnly(pc, colors.common.onSurface),
        ),
        // 两点按钮扩大点击区
        Positioned(
          right: PostCardTheme.dots.hitRight,
          top: PostCardTheme.dots.hitTop,
          child: _invisibleHitBox(
            width: isLong
                ? PostCardTheme.dots.hitWidthWithExpand
                : PostCardTheme.dots.hitWidth,
            height: PostCardTheme.dotsHitHeight,
            onTap: _showPostActionsSheet,
          ),
        ),
      ],
    );
  }

  // 透明命中盒：只扩大点击区域，不参与视觉布局
  Widget _invisibleHitBox({
    required double width,
    required double height,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: onTap,
      child: Container(width: width, height: height, color: Colors.transparent),
    );
  }

  // ---- 两点按钮（点击弹出底部菜单）----

  Widget _dotsOnly(PostCardColors pc, Color dotsColor) {
    return GestureDetector(
      onTap: _showPostActionsSheet,
      child: Container(
        width: PostCardTheme.dotsBtnWidth,
        height: PostCardTheme.dots.btnHeight,
        decoration: BoxDecoration(
          color: pc.dotsButtonBg,
          borderRadius: BorderRadius.circular(PostCardTheme.dots.btnRadius),
        ),
        child: Stack(
          children: [
            Positioned(
              top: PostCardTheme.dots.topPadding,
              left: PostCardTheme.dots.leftPadding,
              child: Text(
                '·',
                style: TextStyle(
                  fontSize: PostCardTheme.dots.fontSize,
                  fontWeight: FontWeight.bold,
                  color: dotsColor,
                ),
              ),
            ),
            Positioned(
              top: PostCardTheme.dots.topPadding,
              right: PostCardTheme.dots.rightPadding,
              child: Text(
                '·',
                style: TextStyle(
                  fontSize: PostCardTheme.dots.fontSize,
                  fontWeight: FontWeight.bold,
                  color: dotsColor,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showActions({
    required List<AppSheetAction> actions,
    int? commentId,
    BuildContext? rowContext,
  }) async {
    if (_actionTarget != null) return;
    final target = (postId: widget.post.id, commentId: commentId);
    final box = (rowContext ?? _cardKey.currentContext)?.findRenderObject();
    final top = box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero).dy
        : null;
    HapticFeedback.lightImpact();
    setState(() => _actionTarget = target);
    try {
      await showAppActionsSheet(
        context: context,
        actions: actions,
        targetTop: top,
        canPerformAction: () => mounted && _actionTarget == target,
      );
    } finally {
      if (mounted && _actionTarget == target) {
        setState(() => _actionTarget = null);
      }
    }
  }

  Future<void> _showCommentActions(BuildContext rowContext, Comment comment) {
    return _showActions(
      commentId: comment.id,
      rowContext: rowContext,
      actions: [
        AppSheetAction(
          icon: Icons.content_copy,
          label: '复制',
          onTap: () => _copyComment(comment),
        ),
        AppSheetAction(
          icon: Icons.star_border,
          label: '收藏',
          onTap: () => showAppToast(context, message: '收藏功能即将上线'),
        ),
        AppSheetAction(
          icon: Icons.report_outlined,
          label: '举报',
          onTap: () => _reportContent('comment', comment.id),
        ),
      ],
    );
  }

  bool _reporting = false;
  Future<void> _reportContent(String type, int id) async {
    if (_reporting) return;
    final revision = _accountRevision;
    final postId = widget.post.id;
    bool current() => revision == _accountRevision && widget.post.id == postId;
    _reporting = true;
    try {
      if (!await SessionService.instance.ensureSession()) {
        if (!mounted || !current()) return;
        if (SessionService.instance.current != null) {
          showAppToast(context, message: '网络连接失败，请重试');
        } else {
          await Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const RegisterPage()));
        }
        return;
      }
      final sid = await CredentialStorage.getSessionId();
      if (!mounted || !current() || sid == null) return;
      final reason = await showDialog<String>(
        context: context,
        builder: (_) => const ReportReasonDialog(),
      );
      if (reason == null || !mounted || !current()) return;
      final dismiss = showAppToast(
        context,
        message: '正在提交举报',
        duration: const Duration(seconds: 35),
      );
      try {
        final result = await PostService.reportContent(
          type: type,
          id: id,
          reason: reason,
          sessionId: sid,
        );
        dismiss();
        if (mounted && current()) {
          showAppToast(
            context,
            message: result['hidden'] == true
                ? '该内容已隐藏'
                : result['duplicate'] == true
                ? '你已举报过该内容，不会重复计数'
                : '举报已提交',
          );
        }
      } finally {
        dismiss();
      }
    } catch (error) {
      if (mounted && current()) {
        showAppToast(
          context,
          message: error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      _reporting = false;
    }
  }

  Future<void> _showPostActionsSheet() {
    return _showActions(
      actions: [
        AppSheetAction(
          icon: Icons.refresh,
          label: '刷新帖子',
          onTap: () {
            if (widget.onRefreshPost != null) {
              unawaited(widget.onRefreshPost!());
            }
          },
        ),
        AppSheetAction(
          icon: Icons.content_copy,
          label: '复制内容',
          onTap: () {
            final text = '${widget.post.title}\n${widget.post.content}';
            Clipboard.setData(ClipboardData(text: text));
            showAppToast(context, message: '已复制帖子内容');
          },
        ),
        AppSheetAction(
          icon: Icons.star_border,
          label: '收藏',
          onTap: () => showAppToast(context, message: '收藏功能即将上线'),
        ),
        AppSheetAction(
          icon: Icons.report_outlined,
          label: '举报',
          onTap: () => _reportContent('post', widget.post.id),
        ),
      ],
    );
  }

  void _onComment() {
    HapticFeedback.lightImpact();
    if (_commentOverlay != null) {
      _dismissCommentOverlay();
      return;
    }
    // 确保有有效 session
    SessionService.instance.ensureSession();
    final overlay = Overlay.of(context);
    _commentOverlay = OverlayEntry(builder: (_) => _buildCommentOverlay());
    overlay.insert(_commentOverlay!);
    // 恢复草稿
    final draft = DraftStorage.getCommentDraft(widget.post.id);
    _commentController.text = draft ?? '';
    _commentKeyboardVisible = false;
    _commentLastAlignedBottomInset = -1;
    // 先聚焦唤出键盘，再滚动对齐
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _commentOverlay == null) return;
      _commentFocusNode.requestFocus();
      // 兜底：若在部分设备或无软键盘变化场景下，延时触发对齐
      _commentScrollTimer?.cancel();
      _commentScrollTimer = Timer(const Duration(milliseconds: 250), () {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _scrollToAlignPostBottom();
        });
      });
    });
  }

  void _scrollToAlignPostBottom() {
    if (!mounted || _commentOverlay == null) return;

    // 目标：帖子最底下，即回复内容展示的下面（有回复展示时为评论区底部，无回复时为日期行底部）
    final targetCtx =
        (widget.comments.isNotEmpty &&
            _commentSectionKey.currentContext != null)
        ? _commentSectionKey.currentContext
        : _dateRowKey.currentContext;

    if (targetCtx == null || !targetCtx.mounted) return;

    final targetBox = targetCtx.findRenderObject() as RenderBox?;
    if (targetBox == null || !targetBox.hasSize) return;

    final scrollable = Scrollable.maybeOf(targetCtx);
    if (scrollable == null) return;

    // 目标区域底部在屏幕中的全局绝对 Y 坐标
    final targetBottom = targetBox
        .localToGlobal(Offset(0, targetBox.size.height))
        .dy;

    // 获取输入栏顶部在屏幕中的全局绝对 Y 坐标
    final inputBarCtx = _commentInputBarKey.currentContext;
    final double inputBarTop;
    if (inputBarCtx != null && inputBarCtx.mounted) {
      final inputBarBox = inputBarCtx.findRenderObject() as RenderBox?;
      if (inputBarBox != null && inputBarBox.hasSize) {
        inputBarTop = inputBarBox.localToGlobal(Offset.zero).dy;
      } else {
        final mq = MediaQuery.of(context);
        final bottomOccupied = max(mq.viewInsets.bottom, mq.padding.bottom);
        inputBarTop =
            mq.size.height -
            bottomOccupied -
            PostCardTheme.commentInput.height -
            PostCardTheme.commentInput.sectionMarginTop -
            PostCardTheme.commentInput.sectionMarginBottom;
      }
    } else {
      final mq = MediaQuery.of(context);
      final bottomOccupied = max(mq.viewInsets.bottom, mq.padding.bottom);
      inputBarTop =
          mq.size.height -
          bottomOccupied -
          PostCardTheme.commentInput.height -
          PostCardTheme.commentInput.sectionMarginTop -
          PostCardTheme.commentInput.sectionMarginBottom;
    }

    final desiredGap = PostCardTheme.commentInput.sectionMarginBottom;
    final delta = targetBottom - (inputBarTop - desiredGap);

    if (delta.abs() > 1) {
      final newOffset = (scrollable.position.pixels + delta).clamp(
        scrollable.position.minScrollExtent,
        scrollable.position.maxScrollExtent,
      );
      scrollable.position.animateTo(
        newOffset,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  void _dismissCommentOverlay() {
    _commentScrollTimer?.cancel();
    _commentLastAlignedBottomInset = -1;
    _commentOverlay?.remove();
    _commentOverlay = null;
    _commentFocusNode.unfocus();
    _commentHadText = false;
  }
}

class _TitleAuthorRow extends StatelessWidget {
  final Post post;
  final Color primary;
  final AppColors colors;
  final Widget Function(Widget) wrapAuthor;

  const _TitleAuthorRow({
    required this.post,
    required this.primary,
    required this.colors,
    required this.wrapAuthor,
  });

  @override
  Widget build(BuildContext context) {
    final pc = colors.postCard;
    final titleStyle = TextStyle(
      fontSize: PostCardTheme.text.fontSizeTitle,
      fontWeight: FontWeight.w400,
      color: pc.title,
    );
    final authorStyle = TextStyle(
      fontSize: PostCardTheme.text.fontSizeAuthor,
      color: pc.authorName,
    );
    final atStyle = TextStyle(
      fontSize: PostCardTheme.text.fontSizeAt,
      color: pc.atSymbol,
      fontStyle: FontStyle.italic,
    );

    Widget authorName({bool withAt = false, bool wrap = false}) =>
        wrapAuthor(
          Text.rich(
            TextSpan(
              children: [
                if (withAt) TextSpan(text: '@', style: atStyle),
                TextSpan(text: post.displayAuthor, style: authorStyle),
              ],
            ),
            maxLines: wrap ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        );

    // 测量标题和作者宽度（标题最多2行）
    final tp = TextPainter(
      text: TextSpan(text: post.title, style: titleStyle),
      maxLines: 2,
      textDirection: TextDirection.ltr,
    )..layout();
    final ap = TextPainter(
      text: TextSpan(text: '@${post.displayAuthor}', style: authorStyle),
      maxLines: 1,
      textDirection: TextDirection.ltr,
    );
    if (post.displayAuthor.isNotEmpty) ap.layout();

    final titleW = tp.width;
    final authorW = post.displayAuthor.isEmpty
        ? 0
        : ap.width + LayoutTheme.spacing.paddingLg;

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: PostCardTheme.text.titleAuthorMaxWidth),
      child: post.displayAuthor.isEmpty
          ? Text(
              post.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: titleStyle,
            )
          : titleW + authorW <= PostCardTheme.text.titleAuthorMaxWidth
          // 不超宽：都 inline，不换行
          ? Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  post.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: titleStyle,
                ),
                SizedBox(width: LayoutTheme.spacing.paddingLg),
                Text('@', style: atStyle),
                SizedBox(width: PostCardTheme.text.authorAtGap),
                authorName(),
              ],
            )
          // 超宽
          : () {
              final halfW = PostCardTheme.text.titleAuthorMaxWidth / 2;
              final gap = LayoutTheme.spacing.paddingLg;
              final bothLong = titleW > halfW && authorW > halfW;

              if (bothLong) {
                // 按比例分配：titleShare = titleW / totalW * maxWidth
                final totalW = titleW + authorW;
                final avail = PostCardTheme.text.titleAuthorMaxWidth - gap;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Flexible(
                      flex: (titleW / totalW * avail).round().clamp(1, 999),
                      child: Text(
                        post.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        softWrap: true,
                        style: titleStyle,
                      ),
                    ),
                    SizedBox(width: gap),
                    Flexible(
                      flex: (authorW / totalW * avail).round().clamp(1, 999),
                      child: authorName(withAt: true, wrap: true),
                    ),
                  ],
                );
              } else {
                // 短的 inline，长的被约束到 maxWidth - 短宽度
                final titleLong = titleW > halfW;
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    if (titleLong)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              PostCardTheme.text.titleAuthorMaxWidth - authorW - gap,
                        ),
                        child: Text(
                          post.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                      )
                    else
                      Text(
                        post.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle,
                      ),
                    SizedBox(width: gap),
                    if (!titleLong)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth:
                              PostCardTheme.text.titleAuthorMaxWidth - titleW - gap,
                        ),
                        child: authorName(withAt: true),
                      )
                    else
                      authorName(withAt: true),
                  ],
                );
              }
            }(),
    );
  }
}

class ThumbnailImage extends StatefulWidget {
  final String fileName;
  final BoxFit fit;
  final bool constrainSingle;
  final int apiWidth;
  final int apiHeight;
  const ThumbnailImage({
    super.key,
    required this.fileName,
    this.fit = BoxFit.cover,
    this.constrainSingle = false,
    this.apiWidth = 0,
    this.apiHeight = 0,
  });

  @override
  State<ThumbnailImage> createState() => _ThumbnailImageState();
}

class _ThumbnailImageState extends State<ThumbnailImage> {
  Uint8List? _bytes;
  bool _loading = true;
  double? _displayW;
  double? _displayH;

  @override
  void initState() {
    super.initState();
    _initDims();
    _load();
  }

  void _initDims() {
    if (!widget.constrainSingle) return;
    if (widget.apiWidth > 0 && widget.apiHeight > 0) {
      _calcDisplaySizeFromApi();
      return;
    }
    final data = ImageStorage.getThumbnail(widget.fileName);
    if (data != null) _calcDisplaySize(data);
  }

  void _calcDisplaySizeFromApi() {
    final ratio = (widget.apiWidth / widget.apiHeight).clamp(
      PostCardTheme.thumbnails.singleImageMinRatio,
      PostCardTheme.thumbnails.singleImageMaxRatio,
    );
    final h = sqrt(PostCardTheme.thumbnails.singleImageMaxArea / ratio);
    _displayH = h;
    _displayW = ratio * h;
  }

  void _calcDisplaySize(ThumbnailData data) {
    if (data.width > 0 && data.height > 0) {
      final ratio = (data.width / data.height).clamp(
        PostCardTheme.thumbnails.singleImageMinRatio,
        PostCardTheme.thumbnails.singleImageMaxRatio,
      );
      final h = sqrt(PostCardTheme.thumbnails.singleImageMaxArea / ratio);
      _displayH = h;
      _displayW = ratio * h;
    }
  }

  Future<void> _load() async {
    final downloaded = await ThumbnailService.load(widget.fileName);
    if (!mounted) return;
    if (downloaded != null) {
      _calcDisplaySize(downloaded);
      setState(() {
        _bytes = downloaded.bytes;
        _loading = false;
      });
    } else {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final defaultMax = sqrt(PostCardTheme.thumbnails.singleImageMaxArea);
    if (_loading) {
      final child = const Image(
        image: AssetImage('assets/loading.gif'),
        width: LayoutTheme.loadingGifThumbSize,
        height: LayoutTheme.loadingGifThumbSize,
      );
      if (widget.constrainSingle) {
        final w = _displayW ?? defaultMax;
        final h = _displayH ?? defaultMax;
        return SizedBox(
          width: w,
          height: h,
          child: Center(child: child),
        );
      }
      return Center(child: child);
    }
    if (_bytes != null) {
      Widget img = Image.memory(_bytes!, fit: widget.fit);
      if (widget.constrainSingle) {
        final w = _displayW ?? defaultMax;
        final h = _displayH ?? defaultMax;
        img = SizedBox(width: w, height: h, child: img);
      }
      return img;
    }
    if (widget.constrainSingle) {
      return SizedBox(
        width: defaultMax,
        height: defaultMax,
        child: Image.asset('assets/404.png', fit: BoxFit.cover),
      );
    }
    return Image.asset('assets/404.png', fit: BoxFit.cover);
  }
}

class _MessageAuthorButton extends StatefulWidget {
  const _MessageAuthorButton({
    required super.key,
    required this.author,
    required this.onMessage,
    required this.builder,
  });

  final String author;
  final VoidCallback onMessage;
  final Widget Function(bool expanded) builder;

  @override
  State<_MessageAuthorButton> createState() => _MessageAuthorButtonState();
}

class _MessageAuthorButtonState extends State<_MessageAuthorButton> {
  bool _expanded = false;

  Future<void> _open() async {
    if (_expanded) return;
    final collapsedHeight = context.size!.height;
    setState(() => _expanded = true);
    bool? selected;
    try {
      // 等原行换行排版完成，再以展开后的蓝字定位菜单。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      if (context.size!.height > collapsedHeight) {
        await Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
        if (!mounted) return;
      }
      final anchor = context.findRenderObject() as RenderBox;
      final overlay =
          Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
      final safe = MediaQuery.paddingOf(context);
      final style = Theme.of(context).textTheme.bodyMedium!.copyWith(
        inherit: false,
      );
      const label = '私信';
      const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width.ceilToDouble() + padding.horizontal;
      final height = painter.height.ceilToDouble() + padding.vertical;
      painter.dispose();

      RelativeRect position() {
        final rect =
            anchor.localToGlobal(Offset.zero, ancestor: overlay) & anchor.size;
        final below = rect.bottom + 4;
        final top = below + height <= overlay.size.height - safe.bottom - 8
            ? below
            : rect.top - height - 4;
        return RelativeRect.fromSize(
          Rect.fromLTWH(rect.left, top, rect.width, 0),
          overlay.size,
        );
      }

      var lastPosition = position();
      selected = await showMenu<bool>(
        context: context,
        positionBuilder: (_, _) {
          if (mounted && anchor.attached && overlay.attached) {
            lastPosition = position();
          }
          return lastPosition;
        },
        menuPadding: EdgeInsets.zero,
        constraints: BoxConstraints.tightFor(width: width),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        items: [
          PopupMenuItem(
            value: true,
            height: 0,
            padding: padding,
            child: Text(label, style: style),
          ),
        ],
      );
    } finally {
      if (mounted) setState(() => _expanded = false);
    }
    if (mounted && selected == true) widget.onMessage();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    message: '私信${widget.author}',
    triggerMode: TooltipTriggerMode.manual,
    child: InkWell(onTap: _open, child: widget.builder(_expanded)),
  );
}
