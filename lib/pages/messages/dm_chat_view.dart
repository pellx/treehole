part of 'dm_chat_page.dart';

Color _chatCanvas(CommonColors colors, ColorScheme scheme) =>
    scheme.brightness == Brightness.dark
    ? colors.background
    : const Color(0xFFF3F4F6);

Widget _chatAvatar(Json? profile, double radius, Color background) =>
    UserAvatar(
      url: profile?['avatar_url'] as String?,
      assetPath: kDebugMode ? (profile?['avatar_asset'] as String?) : null,
      radius: radius,
      backgroundColor: background,
    );

// 服务端只接受文字、图片和帖子。内置表情走文字审核与同步，素材路径来自本机白名单。
const _stickers = {
  '[表情:送花]': (id: 'flower', label: '送花'),
  '[表情:赞同]': (id: 'true', label: '赞同'),
  '[表情:思考]': (id: 'think', label: '思考'),
  '[表情:不行]': (id: 'flase', label: '不行'),
};

class _StickerPicker extends StatelessWidget {
  const _StickerPicker();

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('表情'),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final entry in _stickers.entries)
                Expanded(
                  child: InkWell(
                    key: Key('sticker-${entry.value.id}'),
                    onTap: () => Navigator.of(context).pop(entry.key),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Image.asset(
                        'assets/mu/mu-${entry.value.id}.png',
                        semanticLabel: entry.value.label,
                        cacheWidth: 240,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _EmptyChat extends StatelessWidget {
  const _EmptyChat({
    required this.profile,
    required this.peerId,
    required this.draft,
  });
  final Json? profile;
  final int peerId;
  final bool draft;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 44, 24, 16),
      child: Column(
        children: [
          _chatAvatar(profile, 36, colors.surface),
          const SizedBox(height: 12),
          Text(
            '用户 ID $peerId',
            style: TextStyle(
              fontSize: 13,
              color: scheme.onSurface.withValues(alpha: .7),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            draft ? '发条消息，打个招呼吧' : '暂无聊天记录',
            style: TextStyle(
              fontSize: DmTheme.emptyChatFontSize,
              color: scheme.onSurface.withValues(alpha: .65),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatComposer extends StatelessWidget {
  const _ChatComposer({
    required this.input,
    required this.canSend,
    required this.sending,
    required this.pending,
    required this.onChanged,
    required this.onAttach,
    required this.onSend,
    required this.onStickers,
  });
  final TextEditingController input;
  final bool canSend;
  final bool sending;
  final bool pending;
  final ValueChanged<String> onChanged;
  final VoidCallback? onAttach;
  final VoidCallback? onSend;
  final VoidCallback? onStickers;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    return ColoredBox(
      color: colors.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: DmTheme.composerHorizontalPadding,
            vertical: 10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              SizedBox.square(
                dimension: 34,
                child: IconButton(
                  key: const Key('chat-stickers'),
                  onPressed: onStickers,
                  tooltip: pending ? '回复后可发送表情' : '表情',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.sentiment_satisfied_alt_outlined,
                    size: 25,
                  ),
                ),
              ),
              SizedBox.square(
                dimension: 34,
                child: IconButton(
                  key: const Key('chat-attachment'),
                  onPressed: onAttach,
                  tooltip: '附件',
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.add_circle_outline, size: 24),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: input,
                  enabled: canSend,
                  readOnly: sending || !canSend,
                  minLines: DmTheme.composer.minLines,
                  maxLines: DmTheme.composer.maxLines,
                  maxLength: DmTheme.composer.maxLength,
                  textInputAction: TextInputAction.send,
                  onChanged: onChanged,
                  onSubmitted: (_) => onSend?.call(),
                  style: TextStyle(
                    fontSize: DmTheme.composerFontSize,
                    height: 1.4,
                    color: scheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: canSend ? '发条私信…' : '当前无法发送私信',
                    hintMaxLines: 1,
                    hintStyle: TextStyle(
                      color: scheme.onSurface.withValues(alpha: .5),
                    ),
                    filled: true,
                    fillColor: _chatCanvas(colors, scheme),
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(21),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: input,
                builder: (_, value, _) => FilledButton(
                  key: const Key('chat-send'),
                  onPressed: value.text.trim().isEmpty ? null : onSend,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 33),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: dark
                        ? colors.green
                        : Color.lerp(colors.green, Colors.black, .35),
                    foregroundColor: dark ? Colors.black : Colors.white,
                    disabledBackgroundColor: colors.green.withValues(
                      alpha: .16,
                    ),
                    disabledForegroundColor: scheme.onSurface.withValues(
                      alpha: .42,
                    ),
                  ),
                  child: const Text(
                    '发送',
                    style: TextStyle(fontSize: DmTheme.composerSendFontSize),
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

class _ChatBubble extends StatelessWidget {
  const _ChatBubble({
    super.key,
    required this.row,
    required this.visibleKey,
    required this.mine,
    required this.session,
    required this.profile,
    required this.previous,
    required this.quoted,
    required this.onActions,
    required this.onOpenPost,
    required this.onRetry,
  });

  final Json row;
  final Key? visibleKey;
  final bool mine;
  final int session;
  final Json? profile;
  final Json? previous;
  final Json? quoted;
  final VoidCallback onActions;
  final ValueChanged<int> onOpenPost;
  final VoidCallback? onRetry;

  String? _time() {
    final date = ServerTime.parse(DmMessage(row).createdAt)?.toLocal();
    if (date == null) return null;
    final prev = ServerTime.parse(
      previous?['created_at'] as String?,
    )?.toLocal();
    final sameDay = DateUtils.isSameDay(date, prev);
    if (prev != null && sameDay && date.difference(prev).abs().inMinutes < 5) {
      return null;
    }
    final now = DateTime.now();
    final hours = date.hour.toString().padLeft(2, '0');
    final minutes = date.minute.toString().padLeft(2, '0');
    final time = '$hours:$minutes';
    if (sameDay) return time;
    if (DateUtils.isSameDay(date, now)) return '今天 $time';
    final year = now.year == date.year ? '' : '${date.year}/';
    return '$year${date.month}/${date.day} $time';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    final item = DmMessage(row);
    final time = _time();
    final recalled = row['recalled_at'] != null;
    final sticker = recalled ? null : _stickers[row['content']];
    final image = row['image'];
    final post = row['post_id'];
    final Widget content;
    if (sticker != null) {
      content = Image.asset(
        'assets/mu/mu-${sticker.id}.png',
        width: 96,
        height: 96,
        cacheWidth: 280,
        semanticLabel: '[表情]',
      );
    } else if (!recalled && image is Json) {
      content = _PrivateImage(
        key: ValueKey(image['id']),
        session: session,
        image: image,
      );
    } else if (!recalled && post is int) {
      content = TextButton.icon(
        onPressed: () => onOpenPost(post),
        icon: const Icon(Icons.article_outlined),
        label: Text('查看帖子 #$post'),
      );
    } else {
      content = Text(
        recalled ? '消息已撤回' : item.content,
        style: TextStyle(
          fontSize: 16,
          height: 1.375,
          letterSpacing: 0,
          color: scheme.onSurface,
        ),
      );
    }
    const corner = Radius.circular(14);
    const tip = Radius.circular(4);
    final quotedText = quoted?['content'] as String?;
    final bubble = sticker != null && item.replyToSeq == null
        ? content
        : Container(
            margin: const EdgeInsets.only(top: 9),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: mine
                  ? Color.lerp(colors.drawerHeaderBg, colors.green, .27)
                  : colors.surface,
              borderRadius: BorderRadius.only(
                topLeft: mine ? corner : tip,
                topRight: mine ? tip : corner,
                bottomLeft: corner,
                bottomRight: corner,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!recalled && item.replyToSeq != null) ...[
                  Text(
                    _stickers.containsKey(quotedText)
                        ? '[表情]'
                        : quotedText ?? '引用的消息不在本机',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurface.withValues(alpha: .6),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                content,
              ],
            ),
          );
    return Column(
      children: [
        if (previous != null) const SizedBox(height: 4),
        if (time != null) ...[
          Text(
            time,
            style: TextStyle(
              fontSize: 12,
              height: 1.33,
              color: scheme.onSurface.withValues(alpha: .58),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Padding(
          padding: EdgeInsets.only(left: mine ? 54 : 0, right: mine ? 0 : 54),
          child: Row(
            textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox.square(
                dimension: 55,
                child: Center(child: _chatAvatar(profile, 20, colors.surface)),
              ),
              const SizedBox(width: 4),
              Flexible(
                child: GestureDetector(
                  key: visibleKey,
                  onLongPress: row['seq'] == null ? null : onActions,
                  child: bubble,
                ),
              ),
              if (item.failed)
                IconButton(
                  tooltip: '${item.localError ?? '发送失败'}；点击重试，或在输入框修改',
                  icon: Icon(
                    Icons.error_outline,
                    color: scheme.error,
                    size: DmTheme.bubble.failedIconSize,
                  ),
                  onPressed: onRetry,
                )
              else if (row['local_status'] == 'pending')
                const Padding(
                  padding: EdgeInsets.fromLTRB(8, 20, 8, 0),
                  child: SizedBox.square(
                    dimension: 14,
                    child: CircularProgressIndicator(
                      semanticsLabel: '发送中',
                      strokeWidth: 1.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrivateImage extends StatefulWidget {
  final int session;
  final Json image;
  const _PrivateImage({super.key, required this.session, required this.image});
  @override
  State<_PrivateImage> createState() => _PrivateImageState();
}

class _PrivateImageState extends State<_PrivateImage> {
  Future<Uint8List> fetch() =>
      ApiClient.privateImage(widget.session, widget.image['id']);
  late Future<Uint8List> data = fetch();
  @override
  Widget build(BuildContext context) {
    final w = widget.image['width'] as int, h = widget.image['height'] as int;
    final scale = math.min(
      1.0,
      math.min(
        math.min(240.0, MediaQuery.sizeOf(context).width * 0.55) / w,
        320 / h,
      ),
    );
    return SizedBox(
      width: w * scale,
      height: h * scale,
      child: FutureBuilder<Uint8List>(
        future: data,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() => data = fetch()),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: Icon(Icons.image_outlined));
          }
          return Image.memory(
            snapshot.data!,
            fit: BoxFit.contain,
            cacheWidth: (w * scale * MediaQuery.devicePixelRatioOf(context))
                .ceil(),
          );
        },
      ),
    );
  }
}
