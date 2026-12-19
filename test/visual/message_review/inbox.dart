import 'package:flutter/material.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/messages/messages_theme.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/app_bottom_nav.dart';
import 'package:treehole/widgets/app_confirm_dialog.dart';
import 'package:treehole/widgets/messages/dm_conversation_tile.dart';
import 'package:treehole/widgets/messages/message_inbox_shortcuts.dart';

import 'chat.dart';
import 'compose.dart';
import 'notices.dart';

/// 不启动正式消息页的同步、已读或权限流程。每个预览实例独享一份样本。
class ReviewMailbox {
  final notices = ReviewNotices();
  Map<String, int> get counts => notices.counts;

  final threads = [
    ReviewThread('南风', 10086, '那就六点半，图书馆门口见。', unread: 1),
    ReviewThread('咸柠七', 10247, '你拍的晚霞好像一杯橘子汽水！', minutesAgo: 12),
    ReviewThread(
      '周末放映室',
      12501,
      '可以带吉他！我们留了一排座位给乐队。',
      muted: true,
      unread: 1,
      minutesAgo: 26,
    ),
    ReviewThread('铅笔头', 13206, '线代的笔记已经补到原帖里了。', unread: 1, minutesAgo: 41),
    ReviewThread('雨停以后', 15379, '我帮你在二教靠窗那排占了座。', minutesAgo: 62),
    ReviewThread('玻璃糖纸', 16822, '砂锅搬到二楼，煎饼窗口旁边啦。', minutesAgo: 90),
    ReviewThread('初八', 17031, '操场东门见，我带飞盘。', minutesAgo: 125),
    ReviewThread('一小片云', 18652, '明天排练换到三楼琴房。', minutesAgo: 190),
    ReviewThread('夜读社', 19241, '这次读书会选的是《边城》。', muted: true, minutesAgo: 250),
    ReviewThread('青柚', 20516, '论文找到了，谢谢你！', minutesAgo: 360),
    ReviewThread('半格胶片', 22190, '拍完可以把照片发给我吗？', minutesAgo: 1000),
    ReviewThread('秋分', 23407, '食堂门口的银杏已经黄了。', minutesAgo: 1440),
    ReviewThread('橘子海', 25820, '下周再一起骑车吧。', minutesAgo: 1900),
    ReviewThread('北门书摊', 27565, '那本旧书给你留着。', minutesAgo: 3000),
    ReviewThread(
      '风筝线',
      31807,
      '你好，请问周六的飞盘活动还可以报名吗？',
      unread: 1,
      minutesAgo: 8,
      fromRequest: true,
    ),
    ReviewThread(
      '山雀',
      36021,
      '你拍的那片银杏林在哪儿呀？想去写生。',
      minutesAgo: 1560,
      fromRequest: true,
    ),
    // 未联系的样本不参与会话搜索，首次发出消息后才显示在主页。
    ReviewThread('林间', 52008, null),
  ];

  ReviewThread? byId(int id) =>
      threads.where((t) => t.userId == id).singleOrNull;
  List<ReviewThread> get requests => threads.where((t) => t.pending).toList();
  Iterable<ReviewThread> get _regular =>
      threads.where((t) => t.hasConversation && !t.pending);
  List<ReviewThread> get recent =>
      _regular.where((t) => !t.blocked).toList()
        ..sort((a, b) => _activity(b).compareTo(_activity(a)));

  int get unread =>
      counts.values.fold<int>(0, (n, count) => n + count) +
      _regular.where((t) => !t.muted).fold<int>(0, (n, t) => n + t.unread);

  bool get hasUnread =>
      counts.values.any((n) => n > 0) || threads.any((t) => t.unread > 0);

  void readAll() {
    notices.readAll();
    for (final thread in threads) {
      thread.unread = 0;
    }
  }

  final _now = DateTime.now().toUtc();
  DateTime _activity(ReviewThread thread) =>
      thread.lastSent?.toUtc() ??
      _now.subtract(Duration(minutes: thread.minutesAgo));

  // 展示样本的相对时间，避免长期开窗后触发正式账号的时区存储。
  String _relativeTime(ReviewThread thread) {
    final date = _activity(thread);
    final earliest = DateTime.now().toUtc().subtract(const Duration(days: 6));
    return (date.isBefore(earliest) ? earliest : date).toIso8601String();
  }

  List<ReviewThread> get ordered => _regular.toList()
    ..sort(
      (a, b) => a.pinned == b.pinned
          ? _activity(b).compareTo(_activity(a))
          : a.pinned
          ? -1
          : 1,
    );

  Map<String, dynamic> conversation(ReviewThread thread) => {
    if (thread.pending) ...{'is_request': true, 'status': 'pending'},
    'peer_user_id': thread.userId,
    'peer': {'user_display_id': thread.name, 'avatar_asset': thread.avatar},
    if (thread.hasMessages)
      'last_message': {
        'content': thread.preview,
        'created_at': _relativeTime(thread),
      },
    'unread_count': thread.unread,
    'pinned': thread.pinned,
    'muted': thread.muted,
  };
}

class ReviewInbox extends StatelessWidget {
  const ReviewInbox({
    super.key,
    required this.mailbox,
    required this.notify,
    required this.onSettings,
    required this.onChange,
  });
  final ReviewMailbox mailbox;
  final bool notify;
  final VoidCallback onSettings;
  final ValueChanged<VoidCallback> onChange;

  Future<void> _chat(BuildContext context, ReviewThread thread) async {
    final navigator = Navigator.of(context);
    onChange(() => thread.unread = 0);
    await navigator.push(
      MaterialPageRoute<void>(
        builder: (_) => ReviewChat(
          thread: thread,
          onSettings: () => navigator.push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ReviewChatSettings(thread: thread, fromChat: true),
            ),
          ),
        ),
      ),
    );
    if (context.mounted) onChange(() {}); // 重新读取本次对话的摘要、置顶和免打扰。
  }

  Future<void> _requests(
    BuildContext context,
    List<ReviewThread> requests,
  ) async {
    final target = await Navigator.of(context).push<ReviewThread>(
      MaterialPageRoute(
        builder: (page) => AppScaffold(
          title: '消息请求',
          appBarBackgroundColor: Theme.of(page).colorScheme.surface,
          body: requests.isEmpty
              ? const Center(child: Text('暂无消息请求'))
              : SafeArea(
                  top: false,
                  child: ListView(
                    children: [
                      for (final (i, thread) in requests.indexed)
                        DmConversationTile(
                          key: Key('request-${thread.name}'),
                          conversation: mailbox.conversation(thread),
                          isFirst: i == 0,
                          onTap: () => Navigator.of(page).pop(thread),
                        ),
                    ],
                  ),
                ),
        ),
      ),
    );
    if (target != null && context.mounted) await _chat(context, target);
  }

  void _notice(BuildContext context, String id, String title) =>
      mailbox.notices.open(
        context,
        id,
        title,
        onChange,
        badge: () => (mailbox.unread, mailbox.hasUnread),
        onSettings: onSettings,
      );

  Future<void> _readAll(BuildContext context) async {
    final clear = await showAppConfirmDialog(
      context,
      title: '一键已读',
      message: '将所有私信和通知标为已读？',
      confirmText: '标为已读',
    );
    if (clear == true && context.mounted) onChange(mailbox.readAll);
  }

  Future<void> _compose(BuildContext context) async {
    final target = await showReviewRecipient(
      context,
      recent: mailbox.recent,
      byId: mailbox.byId,
    );
    if (target != null && !target.blocked && context.mounted) {
      await _chat(context, target);
    }
  }

  Future<void> _search(BuildContext context) async {
    var query = '';
    final result = await Navigator.of(context).push<ReviewThread>(
      MaterialPageRoute(
        builder: (page) => AppScaffold(
          title: '搜索消息',
          appBarBackgroundColor: Theme.of(page).colorScheme.surface,
          body: StatefulBuilder(
            builder: (context, update) {
              final scheme = Theme.of(context).colorScheme;
              final matches = mailbox.ordered
                  .where(
                    (t) =>
                        t.name.contains(query) ||
                        (t.hasMessages && t.preview.contains(query)),
                  )
                  .toList();
              return SafeArea(
                top: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: TextField(
                        onChanged: (value) =>
                            update(() => query = value.trim()),
                        style: const TextStyle(fontSize: 15),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            color: scheme.onSurface.withValues(alpha: .58),
                          ),
                          hintText: '搜索已有会话的昵称或最新消息',
                          hintStyle: TextStyle(
                            color: scheme.onSurface.withValues(alpha: .6),
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: scheme.onSurface.withValues(alpha: .06),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: matches.isEmpty
                          ? const Center(child: Text('没有匹配的会话'))
                          : ListView(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              children: [
                                for (final t in matches)
                                  ListTile(
                                    leading: CircleAvatar(
                                      backgroundImage: AssetImage(t.avatar),
                                    ),
                                    title: Text(t.name),
                                    subtitle: Text(
                                      t.hasMessages ? t.preview : '无历史消息',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: scheme.onSurface.withValues(
                                          alpha: .65,
                                        ),
                                      ),
                                    ),
                                    onTap: () => Navigator.of(page).pop(t),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
    if (result != null && context.mounted) await _chat(context, result);
  }

  void _refresh(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('离线预览 · 没有新消息'),
          duration: Duration(seconds: 1),
        ),
      );
  }

  Future<void> _menu(BuildContext context) async {
    final actions = [
      (Icons.notifications_none_rounded, '消息设置', onSettings),
      (Icons.edit_square, '发起私信', () => _compose(context)),
      (Icons.search_rounded, '搜索消息', () => _search(context)),
      (Icons.refresh_rounded, '刷新消息', () => _refresh(context)),
    ];
    final selected = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      barrierColor: Colors.black.withValues(alpha: 0.32),
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final colors = theme.extension<AppColors>()!.common;
        return ColoredBox(
          color: theme.brightness == Brightness.dark
              ? colors.background
              : const Color(0xfff6f7f8),
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 22),
              child: Material(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (i, action) in actions.indexed) ...[
                      if (i != 0)
                        Divider(
                          height: 0,
                          thickness: 0.5,
                          indent: 48,
                          color: colors.divider.withValues(alpha: .7),
                        ),
                      InkWell(
                        onTap: () => Navigator.pop(sheet, i),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 52),
                          child: Row(
                            children: [
                              const SizedBox(width: 14),
                              Icon(action.$1, size: 21),
                              const SizedBox(width: 13),
                              Expanded(
                                child: Text(
                                  action.$2,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: colors.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
    if (selected != null && context.mounted) actions[selected].$3();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: _body(context),
    bottomNavigationBar: AppBottomNav(
      currentIndex: 2,
      labels: const ['广场', '收藏', '消息', '我的'],
      unreadCount: mailbox.unread,
      hasUnread: mailbox.hasUnread,
      onTap: (tab) {
        if (tab == 2) return;
        ScaffoldMessenger.of(context)
          ..removeCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text('本次仅预览消息模块'),
              duration: Duration(seconds: 1),
            ),
          );
      },
      // 预览只挂载消息 Tab，广场仍沿用原主壳的发帖动作。
      onPublishTap: () => _compose(context),
    ),
  );

  Widget _body(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final layout = MessagesLayout.of(context);
    final ordered = mailbox.ordered;
    final requests = mailbox.requests;
    Widget row(ReviewThread t) => DmConversationTile(
      key: Key('thread-${t.name}'),
      conversation: mailbox.conversation(t),
      inboxLayout: layout,
      onTap: () => _chat(context, t),
    );
    return Column(
      children: [
        AppAppBar(
          title: '消息',
          height: layout.headerHeight - 4,
          backgroundColor: colors.background,
          leading: SizedBox(
            width: layout.bellWidth + 2 * layout.bellOffset,
            child: IconButton(
              key: const Key('inbox-bell'),
              tooltip: '消息设置',
              onPressed: onSettings,
              style: MessagesTheme.actionStyle,
              icon: Icon(
                notify
                    ? Icons.notifications_rounded
                    : Icons.notifications_off_outlined,
                color: notify ? colors.green : colors.trailingIcon,
              ),
            ),
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: layout.actionWidth,
                child: IconButton(
                  key: const Key('read-all'),
                  style: MessagesTheme.actionStyle,
                  tooltip: '一键已读',
                  icon: const Icon(Icons.done_all),
                  onPressed: mailbox.hasUnread ? () => _readAll(context) : null,
                ),
              ),
              SizedBox(
                width: layout.actionWidth,
                child: IconButton(
                  key: const Key('inbox-more'),
                  style: MessagesTheme.actionStyle,
                  tooltip: '更多消息操作',
                  onPressed: () => _menu(context),
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ),
              SizedBox(width: layout.actionInset),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () async => _refresh(context),
            child: ListView(
              key: const PageStorageKey('review-inbox'),
              padding: EdgeInsets.zero,
              primary: false,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: MessageInboxShortcuts(
                    counts: mailbox.counts,
                    showUnread: true,
                    onOpen: (id, title) => _notice(context, id, title),
                  ),
                ),
                for (final t in ordered.where((t) => t.pinned)) row(t),
                DmConversationTile(
                  key: const Key('group-request'),
                  inboxLayout: layout,
                  conversation: {
                    'unread_count': requests.fold<int>(
                      0,
                      (n, t) => n + t.unread,
                    ),
                    'last_message': {
                      'content':
                          requests
                              .where((t) => t.hasMessages)
                              .firstOrNull
                              ?.preview ??
                          '在这里查看收到的消息请求',
                    },
                  },
                  group: const (
                    title: '消息请求',
                    icon: Icons.mark_email_unread_outlined,
                    badgeColor: Colors.orange,
                  ),
                  onTap: () => _requests(context, requests),
                ),
                DmConversationTile(
                  key: const Key('group-security'),
                  inboxLayout: layout,
                  conversation: {
                    'unread_count': mailbox.counts['security'],
                    'last_message': {
                      'content': mailbox.notices.securityPreview,
                    },
                  },
                  group: const (
                    title: '账号安全',
                    icon: Icons.security,
                    badgeColor: Colors.red,
                  ),
                  onTap: () => _notice(context, 'security', '账号安全'),
                ),
                for (final t in ordered.where((t) => !t.pinned)) row(t),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
