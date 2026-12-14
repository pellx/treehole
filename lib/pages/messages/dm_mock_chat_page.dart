import 'package:flutter/material.dart';

import '../../services/messages/dm_mock_data.dart';
import '../../theme/messages/dm_theme.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/account/user_avatar.dart';

/// 消息模块测试模式下的聊天页。
///
/// 数据全部来自 [DmMockData]，不访问网络；视觉与真实聊天页共用
/// [DmTheme] 的参数，因此这里看到的间距/字号就是正式页面调整后的效果。
class DmMockChatPage extends StatefulWidget {
  final int conversationId;

  const DmMockChatPage({super.key, required this.conversationId});

  @override
  State<DmMockChatPage> createState() => _DmMockChatPageState();
}

class _DmMockChatPageState extends State<DmMockChatPage> {
  static const int _pageSize = 10;

  final _input = TextEditingController();
  final _scroll = ScrollController();
  int _visible = _pageSize;
  bool _sending = false;

  DmMockData get _store => DmMockData.instance;

  @override
  void initState() {
    super.initState();
    _store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _store.markRead(widget.conversationId);
    });
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _store.removeListener(_onStoreChanged);
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      0,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    final conversation = _store.conversationOf(widget.conversationId);
    if (text.isEmpty || _sending || conversation == null) return;
    if (conversation['status'] != 'accepted') return;
    setState(() => _sending = true);
    _input.clear();
    final message = _store.sendMessage(widget.conversationId, text);
    await Future<void>.delayed(const Duration(milliseconds: 700));
    if (!mounted) return;
    _store.completeSend(widget.conversationId, message['id'] as int);
    setState(() => _sending = false);
    _scrollToBottom();
  }

  String _peerAsset(Map? peer) => peer?['avatar_asset'] as String? ?? '';

  String _time(Map<String, dynamic> item) {
    final date = DateTime.tryParse(
      item['created_at'] as String? ?? '',
    )?.toLocal();
    if (date == null) return '';
    final hour = date.hour.toString().padLeft(2, '0');
    final minute = date.minute.toString().padLeft(2, '0');
    return '${date.month}/${date.day} $hour:$minute';
  }

  Widget _bubble(Map<String, dynamic> item, String peerAsset) {
    final colors = Theme.of(context).colorScheme;
    final mine = item['sender_id'] == DmMockData.selfUserId;
    final failed = item['local_status'] == 'failed';
    final sending = item['local_status'] == 'sending';
    final messageId = item['id'] as int;

    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.sizeOf(context).width * DmTheme.bubble.maxWidthRatio,
        ),
        margin: const EdgeInsets.only(bottom: DmTheme.bubbleBottomGap),
        padding: const EdgeInsets.all(DmTheme.bubblePadding),
        decoration: BoxDecoration(
          color: mine
              ? colors.primary.withValues(alpha: DmTheme.bubble.mineAlpha)
              : colors.surface,
          borderRadius: BorderRadius.circular(DmTheme.bubble.radius),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UserAvatar(
              url: null,
              assetPath: mine ? null : peerAsset,
              radius: DmTheme.bubble.avatarRadius,
              backgroundColor: colors.surface,
            ),
            const SizedBox(height: DmTheme.bubbleAvatarGap),
            Text(
              item['content'] as String,
              style: TextStyle(
                color: colors.onSurface,
                fontSize: DmTheme.bubble.messageTextFontSize,
              ),
            ),
            const SizedBox(height: DmTheme.bubbleTimeGap),
            if (failed)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: '测试：发送失败，点击重试',
                  icon: Icon(
                    Icons.error_outline,
                    color: colors.error,
                    size: DmTheme.bubble.failedIconSize,
                  ),
                  onPressed: () {
                    _store.retrySend(widget.conversationId, messageId);
                    showAppToast(context, message: '正在重试发送');
                  },
                ),
              )
            else if (sending)
              Align(
                alignment: Alignment.centerRight,
                child: SizedBox(
                  width: DmTheme.bubble.failedIconSize,
                  height: DmTheme.bubble.failedIconSize,
                  child: const Padding(
                    padding: EdgeInsets.all(3),
                    child: CircularProgressIndicator(strokeWidth: 1.5),
                  ),
                ),
              ),
            Text(
              _time(item),
              style: TextStyle(
                fontSize: DmTheme.bubble.timeFontSize,
                color: mine ? colors.onSurface : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _banner(Map<String, dynamic> conversation) {
    final colors = Theme.of(context).colorScheme;
    final status = conversation['status'] as String?;
    final isRequester = conversation['is_requester'] == true;
    final rejected = status == 'rejected';
    final text = isRequester
        ? (rejected ? '对方已拒绝你的私信请求，24 小时后可再次申请' : '已发送私信请求，等待对方接受')
        : (rejected ? '你已拒绝该私信请求' : '对方请求与你私信，接受后才能互发消息');

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        DmTheme.bannerHorizontalMargin,
        0,
        DmTheme.bannerHorizontalMargin,
        DmTheme.bannerBottomMargin,
      ),
      padding: const EdgeInsets.all(DmTheme.bannerPadding),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: DmTheme.banner.backgroundAlpha),
        borderRadius: BorderRadius.circular(DmTheme.banner.radius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              color: colors.onSurface,
              fontSize: DmTheme.banner.textFontSize,
            ),
          ),
          if (status == 'pending' && !isRequester) ...[
            const SizedBox(height: DmTheme.bannerActionTopGap),
            Row(
              children: [
                SizedBox(
                  height: DmTheme.banner.buttonMinHeight,
                  child: OutlinedButton(
                    onPressed: () {
                      _store.reject(widget.conversationId);
                      showAppToast(context, message: '已拒绝私信请求');
                    },
                    child: const Text(
                      '拒绝',
                      style: TextStyle(
                        fontSize: DmTheme.bannerButtonFontSize,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: DmTheme.bannerButtonGap),
                SizedBox(
                  height: DmTheme.banner.buttonMinHeight,
                  child: FilledButton(
                    onPressed: () {
                      _store.accept(widget.conversationId);
                      showAppToast(context, message: '已接受私信请求');
                    },
                    child: const Text(
                      '同意',
                      style: TextStyle(
                        fontSize: DmTheme.bannerButtonFontSize,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _composer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DmTheme.composerHorizontalPadding,
        DmTheme.composerTopPadding,
        DmTheme.composerHorizontalPadding,
        DmTheme.composerBottomPadding,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              controller: _input,
              minLines: DmTheme.composer.minLines,
              maxLines: DmTheme.composer.maxLines,
              maxLength: DmTheme.composer.maxLength,
              style: const TextStyle(fontSize: DmTheme.composerFontSize),
              decoration: const InputDecoration(
                hintText: '输入私信（测试数据，不会真的发送）',
                counterText: '',
                border: OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(width: DmTheme.composerSendGap),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: const Text(
              '发送',
              style: TextStyle(fontSize: DmTheme.composerSendFontSize),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conversation = _store.conversationOf(widget.conversationId);
    if (conversation == null) {
      return const AppScaffold(
        title: '测试会话',
        body: Center(child: Text('会话不存在，可能已被重置')),
      );
    }
    final peer = conversation['peer'] as Map?;
    final name = (peer?['user_display_id'] as String?) ?? '用户';
    final status = conversation['status'] as String? ?? 'accepted';
    final all = _store.messagesOf(widget.conversationId);
    final start = all.length > _visible ? all.length - _visible : 0;
    final shown = all.sublist(start).reversed.toList();
    final peerAsset = _peerAsset(peer);

    return AppScaffold(
      title: name,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        '还没有消息，打个招呼吧',
                        style: const TextStyle(
                          fontSize: DmTheme.emptyChatFontSize,
                        ),
                      ),
                    )
                  : ListView.builder(
                      controller: _scroll,
                      reverse: true,
                      padding: const EdgeInsets.all(
                        DmTheme.messageListPadding,
                      ),
                      itemCount: shown.length + (start > 0 ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (index == shown.length) {
                          return TextButton(
                            onPressed: () =>
                                setState(() => _visible += _pageSize),
                            child: const Text(
                              '加载更早消息',
                              style: TextStyle(
                                fontSize: DmTheme.loadOlderFontSize,
                              ),
                            ),
                          );
                        }
                        return _bubble(shown[index], peerAsset);
                      },
                    ),
            ),
            if (status != 'accepted') _banner(conversation),
            if (status == 'accepted') _composer(),
          ],
        ),
      ),
    );
  }
}
