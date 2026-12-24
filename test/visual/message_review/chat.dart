import 'package:flutter/material.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/messages/dm_theme.dart';
import 'package:treehole/widgets/account/user_avatar.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/app_confirm_dialog.dart';

import 'settings.dart';

Color _canvas(CommonColors colors, ColorScheme scheme) =>
    scheme.brightness == Brightness.dark
    ? colors.background
    : const Color(0xFFF3F4F6);

const reviewSelfId = 10001;
String reviewAvatar(int userId) =>
    'test/visual/message_review/avatars/$userId.jpg';

Widget _avatar(String asset, double radius, Color background) => UserAvatar(
  url: null,
  assetPath: asset,
  radius: radius,
  backgroundColor: background,
);

class _Line {
  const _Line(this.text, {this.mine = false, this.time, this.image});

  final String text;
  final String? image;
  final bool mine;
  final String? time;
}

// 每个已有会话各有一页更早的样本；请求和新联系人没有此前的往来。
const _earlierMessages = <int, List<_Line>>{
  10086: [
    _Line('昨天在图书馆门口遇到一只橘猫。', mine: true, time: '今天 09:18'),
    _Line('是不是右耳有一小块白毛的那只？'),
    _Line('没错！拍了张照片，等会儿发到树通。', mine: true),
  ],
  10247: [
    _Line('今天的晚霞真好看！', mine: true),
    _Line('我这边看不到，能拍张照片吗？'),
    _Line('刚发在树通了。', mine: true),
  ],
  12501: [_Line('周末露天放映可以带吉他去吗？', mine: true)],
  13206: [_Line('上次说的线代笔记在哪里能看到呀？', mine: true)],
  15379: [_Line('我还在路上，教室里还有空位吗？', mine: true)],
  16822: [_Line('一食堂的砂锅窗口搬去哪儿了？', mine: true)],
  17031: [_Line('一会儿在哪儿碰头？需要我带什么吗？', mine: true)],
  18652: [_Line('明天还是去原来的教室排练吗？', mine: true)],
  19241: [_Line('下次读书会的书目定了吗？', mine: true)],
  20516: [_Line('试试用论文的英文标题搜一下。', mine: true)],
  22190: [_Line('明天的社团活动我来拍照。', mine: true)],
  23407: [_Line('最近校园里哪里适合拍秋景？', mine: true)],
  25820: [_Line('这周要赶作业，周末没法骑车了。', mine: true)],
  27565: [_Line('那本旧版的《飞鸟集》我明天去取，可以吗？', mine: true)],
};

class ReviewThread {
  ReviewThread(
    this.name,
    this.userId,
    String? firstText, {
    this.unread = 0,
    this.muted = false,
    this.pinned = false,
    this.fromRequest = false,
    this.minutesAgo = 3,
  }) : _hasInitialMessage = firstText != null,
       _history = firstText == null || fromRequest
           ? null
           : _earlierMessages[userId],
       _lines = [
         if (userId == 10086 && firstText != null && !fromRequest) ...const [
           _Line('刚在树通刷到你拍的那只橘猫，它枕的是高数书吗？', time: '今天 13:26'),
           _Line('对，还是我的书。', mine: true),
           _Line('哈哈哈，它也要考期末吗？'),
           _Line('我就转身去接了杯水，回来它已经睡着了。', mine: true),
           _Line('看来高数确实助眠'),
           _Line('对了，今晚摄影社在老礼堂办影展，你去不去？', time: '17:16'),
           _Line('去呀！几点开始？', mine: true),
           _Line('七点。要不要一起过去？'),
           _Line('好啊，我下课先去图书馆还书，六点半能出来。', mine: true),
         ],
         if (firstText != null) _Line(firstText),
       ];

  final String name;
  final int userId;
  String get avatar => reviewAvatar(userId);
  final bool _hasInitialMessage;
  bool get hasConversation => _hasInitialMessage || lastSent != null;
  bool get hasMessages => _lines.isNotEmpty;
  final bool fromRequest;
  final int minutesAgo;
  bool get pending => fromRequest && lastSent == null;
  int unread;
  bool muted;
  bool pinned;
  bool blocked = false;
  DateTime? lastSent;
  final List<_Line> _lines;
  // 离线模拟中，待拉取的历史按时间排在本地可见消息之前。
  List<_Line>? _history;
  int _historyPullCount = 0;

  String get preview => _lines.lastOrNull?.text ?? '';

  void _pullHistory() {
    final history = _history;
    if (history == null) return;
    _lines.insertAll(0, history);
    _history = null;
    _historyPullCount++;
  }

  void _clearMessages() {
    if (_lines.isNotEmpty) {
      _history = [...?_history, ..._lines];
      _lines.clear();
    }
    unread = 0;
  }
}

class ReviewChat extends StatefulWidget {
  const ReviewChat({super.key, required this.thread, required this.onSettings});

  final ReviewThread thread;
  final Future<void> Function() onSettings;

  @override
  State<ReviewChat> createState() => _ReviewChatState();
}

class _ReviewChatState extends State<ReviewChat> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(ReviewChat oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.thread != oldWidget.thread) {
      _draft.clear();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send({String? sticker}) {
    final text = sticker == null ? _draft.text.trim() : '[表情]';
    final thread = widget.thread;
    if (text.isEmpty || thread.blocked || (sticker != null && thread.pending)) {
      return;
    }
    setState(() {
      thread._lines.add(_Line(text, mine: true, image: sticker));
      thread.lastSent = DateTime.now();
    });
    if (sticker == null) _draft.clear();
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  Future<void> _openSettings() async {
    FocusScope.of(context).unfocus();
    final thread = widget.thread;
    // 在同一次设置中清空再拉取，消息总数可能不变。
    final previousPullCount = thread._historyPullCount;
    await widget.onSettings();
    if (!mounted || widget.thread != thread) return;
    setState(() {});
    if (thread._historyPullCount != previousPullCount) {
      // 历史前插后，反向滚动视图的最大偏移才是最早一条。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.thread == thread && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  // 只从随项目打包的素材选择，不申请相册权限，也不上传文件。
  Future<void> _stickers() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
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
                  for (final (id, label) in const [
                    ('flower', '送花'),
                    ('true', '赞同'),
                    ('think', '思考'),
                    ('flase', '不行'),
                  ])
                    Expanded(
                      child: InkWell(
                        key: Key('sticker-$id'),
                        onTap: () => Navigator.pop(sheet, id),
                        child: Image.asset(
                          'assets/mu/mu-$id.png',
                          semanticLabel: label,
                          cacheWidth: 240,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && choice != null) _send(sticker: 'assets/mu/mu-$choice.png');
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    final lines = widget.thread._lines;
    return AppScaffold(
      title: widget.thread.name,
      leading: const BackButton(),
      appBarBackgroundColor: colors.surface,
      backgroundColor: _canvas(colors, scheme),
      trailing: IconButton(
        key: const Key('chat-settings'),
        tooltip: '会话设置',
        icon: Icon(Icons.more_horiz_rounded, size: 26, color: colors.barText),
        onPressed: _openSettings,
      ),
      body: Column(
        children: [
          Expanded(
            // 短对话从标题下开始，超出一屏时从最后一条消息向上滚动。
            child: lines.isEmpty
                ? SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 44, 24, 16),
                    child: Column(
                      children: [
                        _avatar(widget.thread.avatar, 36, colors.surface),
                        const SizedBox(height: 12),
                        Text(
                          '用户 ID ${widget.thread.userId}',
                          style: TextStyle(
                            fontSize: 13,
                            color: scheme.onSurface.withValues(alpha: .7),
                          ),
                        ),
                        if (widget.thread.hasConversation ||
                            !widget.thread.blocked) ...[
                          const SizedBox(height: 20),
                          Text(
                            widget.thread.hasConversation
                                ? '暂无聊天记录'
                                : '发条消息，打个招呼吧',
                            style: TextStyle(
                              fontSize: 14,
                              color: scheme.onSurface.withValues(alpha: .65),
                            ),
                          ),
                        ],
                      ],
                    ),
                  )
                : Align(
                    alignment: Alignment.topCenter,
                    // 少量预览消息一起布局，拉取后可直接定位最早一条，不依赖懒列表的高度估算。
                    child: SingleChildScrollView(
                      controller: _scroll,
                      reverse: true,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                      child: Column(
                        children: [
                          for (final (index, line) in lines.indexed) ...[
                            if (index > 0) const SizedBox(height: 4),
                            _bubble(line, colors, scheme),
                          ],
                        ],
                      ),
                    ),
                  ),
          ),
          if (widget.thread.blocked || widget.thread.pending)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Text(
                widget.thread.blocked ? '已加入黑名单，暂时无法发送私信' : '回复后将进入正常会话',
                style: TextStyle(
                  fontSize: 13,
                  color: scheme.onSurface.withValues(alpha: 0.7),
                ),
              ),
            ),
          _composer(colors, scheme),
        ],
      ),
    );
  }

  Widget _bubble(_Line line, CommonColors colors, ColorScheme scheme) {
    final mine = line.mine;
    const corner = Radius.circular(14);
    const tip = Radius.circular(4);
    return Column(
      children: [
        if (line.time != null) ...[
          Text(
            line.time!,
            style: TextStyle(
              fontSize: 12,
              height: 1.33,
              color: scheme.onSurface.withValues(alpha: 0.58),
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
                child: Center(
                  child: _avatar(
                    mine ? reviewAvatar(reviewSelfId) : widget.thread.avatar,
                    20,
                    colors.surface,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              if (line.image != null)
                Image.asset(
                  line.image!,
                  width: 96,
                  height: 96,
                  cacheWidth: 280,
                  semanticLabel: line.text,
                )
              else
                Flexible(
                  child: Container(
                    margin: const EdgeInsets.only(top: 9),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: mine
                          ? Color.lerp(
                              colors.drawerHeaderBg,
                              colors.green,
                              0.27,
                            )
                          : colors.surface,
                      borderRadius: BorderRadius.only(
                        topLeft: mine ? corner : tip,
                        topRight: mine ? tip : corner,
                        bottomLeft: corner,
                        bottomRight: corner,
                      ),
                    ),
                    child: Text(
                      line.text,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.375,
                        letterSpacing: 0,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _composer(CommonColors colors, ColorScheme scheme) {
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
                  onPressed: widget.thread.blocked || widget.thread.pending
                      ? null
                      : _stickers,
                  tooltip: widget.thread.pending ? '回复后可发送表情' : '表情',
                  padding: EdgeInsets.zero,
                  icon: const Icon(
                    Icons.sentiment_satisfied_alt_outlined,
                    size: 25,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  key: const Key('chat-input'),
                  controller: _draft,
                  enabled: !widget.thread.blocked,
                  minLines: DmTheme.composer.minLines,
                  maxLines: DmTheme.composer.maxLines,
                  maxLength: DmTheme.composer.maxLength,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  style: TextStyle(
                    fontSize: DmTheme.composerFontSize,
                    height: 1.4,
                    color: scheme.onSurface,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '发条私信…',
                    hintStyle: TextStyle(
                      color: scheme.onSurface.withValues(alpha: 0.5),
                    ),
                    filled: true,
                    fillColor: _canvas(colors, scheme),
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
                valueListenable: _draft,
                builder: (_, draft, _) => FilledButton(
                  key: const Key('chat-send'),
                  onPressed: widget.thread.blocked || draft.text.trim().isEmpty
                      ? null
                      : _send,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(52, 33),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    backgroundColor: dark
                        ? colors.green
                        : Color.lerp(colors.green, Colors.black, 0.35),
                    foregroundColor: dark ? Colors.black : Colors.white,
                    disabledBackgroundColor: colors.green.withValues(
                      alpha: 0.16,
                    ),
                    disabledForegroundColor: scheme.onSurface.withValues(
                      alpha: 0.42,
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

class ReviewChatSettings extends StatefulWidget {
  const ReviewChatSettings({
    super.key,
    required this.thread,
    this.fromChat = false,
  });

  final ReviewThread thread;
  final bool fromChat;

  @override
  State<ReviewChatSettings> createState() => _ReviewChatSettingsState();
}

class _ReviewChatSettingsState extends State<ReviewChatSettings> {
  void _pullHistory() {
    final thread = widget.thread;
    final history = thread._history;
    if (history == null) return;
    setState(thread._pullHistory);
    if (widget.fromChat) {
      Navigator.of(context).pop();
    } else {
      // 从黑名单直接进入时，下层不是聊天页。
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '已拉取 ${history.length} 条历史对话，可在与${thread.name}的聊天顶部查看',
            ),
          ),
        );
    }
  }

  Future<void> _clearMessages() async {
    final thread = widget.thread;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '清空聊天？',
      message: '将清空与${thread.name}的本地聊天记录，保留联系人和会话设置。之后可通过「拉取历史对话」恢复。',
      confirmText: '清空',
    );
    if (mounted && widget.thread == thread && confirmed == true) {
      setState(thread._clearMessages);
    }
  }

  Future<void> _toggleBlock() async {
    final thread = widget.thread;
    final confirmed = await showAppConfirmDialog(
      context,
      title: thread.blocked ? '移出黑名单？' : '加入黑名单？',
      message: thread.blocked
          ? '移出后就能和${thread.name}互发私信。'
          : '加入后将无法和${thread.name}互发私信。',
      confirmText: thread.blocked ? '移出' : '加入',
    );
    if (mounted && confirmed == true) {
      setState(() => thread.blocked = !thread.blocked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final scheme = Theme.of(context).colorScheme;
    final thread = widget.thread;

    Widget group(List<ReviewSettingRow> rows) => Material(
      color: colors.surface,
      child: Column(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0)
              Divider(
                height: 0.5,
                thickness: 0.5,
                indent: 16,
                endIndent: 16,
                color: colors.divider.withValues(alpha: 0.72),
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
      backgroundColor: _canvas(colors, scheme),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 10),
          children: [
            Material(
              color: colors.surface,
              child: SizedBox(
                height: 84,
                child: Row(
                  children: [
                    const SizedBox(width: 12),
                    _avatar(thread.avatar, 26, colors.drawerHeaderBg),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            thread.name,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w500,
                              color: scheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            thread.blocked
                                ? '已加入黑名单'
                                : '用户 ID ${thread.userId}',
                            style: TextStyle(
                              fontSize: 12,
                              color: thread.blocked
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
              ReviewSettingRow(
                '消息免打扰',
                switchKey: const Key('chat-mute'),
                inConversation: true,
                note: '接收新消息，但不发出提醒',
                checked: thread.muted,
                onTap: () => setState(() => thread.muted = !thread.muted),
              ),
              ReviewSettingRow(
                '置顶聊天',
                switchKey: const Key('chat-pin'),
                inConversation: true,
                checked: thread.pinned,
                onTap: () => setState(() => thread.pinned = !thread.pinned),
              ),
            ]),
            const SizedBox(height: 10),
            group([
              ReviewSettingRow(
                '加入黑名单',
                inConversation: true,
                switchKey: const Key('chat-block'),
                checked: thread.blocked,
                onTap: _toggleBlock,
              ),
            ]),
            const SizedBox(height: 10),
            group([
              ReviewSettingRow(
                '拉取历史对话',
                key: const Key('chat-history'),
                inConversation: true,
                status: thread._history == null ? '没有更多历史对话' : null,
                onTap: thread._history == null ? null : _pullHistory,
              ),
              ReviewSettingRow(
                '清空聊天',
                key: const Key('chat-clear'),
                inConversation: true,
                status: thread.hasMessages ? null : '暂无聊天记录',
                onTap: thread.hasMessages ? _clearMessages : null,
              ),
            ]),
          ],
        ),
      ),
    );
  }
}
