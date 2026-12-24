import 'package:flutter/material.dart';

import '../../api/core/api_exception.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/post/post_card_theme.dart';

typedef SendQuickReply =
    Future<void> Function(String text, {required bool isAnonymous});

/// 仅在发布获确认后返回 true。昵称只用于预览，发送时不传作者身份。
Future<bool> showQuickReply(
  BuildContext context, {
  required String content,
  String? authorNickname,
  String? displayName,
  required SendQuickReply onSend,
}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    backgroundColor: Colors.transparent,
    builder: (_) => _QuickReplySheet(
      content: content,
      authorNickname: authorNickname?.trim() ?? '',
      displayName: displayName?.trim() ?? '',
      onSend: onSend,
    ),
  );
  return sent == true;
}

class _QuickReplySheet extends StatefulWidget {
  const _QuickReplySheet({
    required this.content,
    required this.authorNickname,
    required this.displayName,
    required this.onSend,
  });

  final String content;
  final String authorNickname;
  final String displayName;
  final SendQuickReply onSend;

  @override
  State<_QuickReplySheet> createState() => _QuickReplySheetState();
}

class _QuickReplySheetState extends State<_QuickReplySheet> {
  // 不沿用原帖的评论草稿或上一次的署名选择。
  final _focus = FocusNode();
  String _draft = '';
  bool _signed = false;
  bool _sending = false;
  String? _error;

  bool get _tooLong => _draft.trim().runes.length > 511;
  bool get _canSend => !_sending && _draft.trim().isNotEmpty && !_tooLong;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final route = ModalRoute.of<bool>(context);
    if (!_canSend || route == null || !route.isCurrent) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.onSend(_draft.trim(), isAnonymous: !_signed);
    } catch (error) {
      if (!mounted || !route.isActive) return;
      setState(() {
        _sending = false;
        _error = error is ApiException ? error.message : '回复发送失败，请稍后重试';
      });
      _focus.requestFocus();
      return;
    }
    if (!mounted || !route.isActive) return;
    // 发布期间可能有其他路由盖在弹层上，不能把新页面当成弹层关闭。
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop(true);
    } else {
      navigator.removeRoute<bool>(route, true);
    }
  }

  Widget _authorButton(PostCreateColors colors) {
    const input = PostCardTheme.commentInput;
    final size = Size.square(input.authorBtnSize);
    return MergeSemantics(
      child: Semantics(
        label: '回复署名',
        toggled: _signed,
        child: IconButton(
          key: const Key('reply-author'),
          onPressed: _sending ? null : () => setState(() => _signed = !_signed),
          style: IconButton.styleFrom(
            minimumSize: size,
            fixedSize: size,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.padded,
            backgroundColor: _signed ? colors.authorActiveFill : colors.fieldBg,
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
    );
  }

  Widget _editor(AppColors colors) {
    final pc = colors.postCard;
    const input = PostCardTheme.commentInput;
    // 点击人形开关不算点到输入框外；键盘发送与按钮发送共用同一把锁。
    return TextFieldTapRegion(
      child: Row(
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
                focusNode: _focus,
                readOnly: _sending,
                minLines: 1,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.send,
                onChanged: (value) => setState(() {
                  _draft = value;
                  _error = null;
                }),
                onEditingComplete: () {},
                onSubmitted: (_) => _send(),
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
            onPressed: _canSend ? _send : null,
            style: IconButton.styleFrom(
              backgroundColor: pc.commentSendActiveBg,
              foregroundColor: pc.commentSendActiveIcon,
              disabledBackgroundColor: pc.commentSendInactiveBg,
              disabledForegroundColor: pc.commentSendInactiveIcon,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(input.authorBtnRadius),
              ),
            ),
            icon: _sending
                ? SizedBox.square(
                    dimension: input.authorBtnIconSize,
                    child: const CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: '正在发送回复',
                    ),
                  )
                : Icon(Icons.send, size: input.authorBtnIconSize),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final pc = colors.postCard;
    final error = _tooLong ? '回复不能超过 511 个字' : _error;
    final name = widget.authorNickname;
    final signature = widget.displayName.isEmpty
        ? '署名发布'
        : '署名：${widget.displayName}';
    return PopScope<bool>(
      canPop: !_sending,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Material(
          color: pc.commentInputBarBg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              physics: const ClampingScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 4, 8, 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name.isEmpty ? '回复匿名留言' : '回复$name',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 16, color: pc.title),
                        ),
                      ),
                      SizedBox(width: PostCardTheme.commentInput.btnGap),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * .38,
                        ),
                        child: Text(
                          _signed ? signature : '不署名',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: PostCardTheme.comment.authorFontSize,
                            color: _signed ? pc.commentAuthor : pc.commentDate,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        icon: const Icon(Icons.close_rounded, size: 21),
                        onPressed: _sending
                            ? null
                            : () => Navigator.of(context).pop(),
                      ),
                    ],
                  ),
                  Text(
                    widget.content,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: pc.commentDate),
                  ),
                  if (error != null)
                    Text(
                      error,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  SizedBox(height: PostCardTheme.commentInput.sectionMarginTop),
                  _editor(colors),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
