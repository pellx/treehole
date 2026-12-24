import 'package:flutter/material.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/theme/messages/messages_theme.dart';
import 'package:treehole/widgets/app_app_bar.dart';
import 'package:treehole/widgets/app_confirm_dialog.dart';
import 'package:treehole/widgets/app_empty_state.dart';

import 'reply_post.dart';

const _replyInset = 64.0;

class _Notice {
  _Notice(
    this.title,
    this.time,
    this.text, {
    this.unread = false,
    this.publishedAt,
  }) : reply = null;

  _Notice.reply(ReviewReply post)
    : reply = post,
      title = post.name == null ? '有人匿名回复你的帖子' : '${post.name}回复了你的帖子',
      time = post.time,
      text = post.text,
      unread = true,
      publishedAt = null;

  final ReviewReply? reply;
  final String title;
  final String time;
  final String text;
  final DateTime? publishedAt;
  bool unread;
}

/// 每次模拟登录独享一份通知和已收公告 ID，退出后无需保留。
class ReviewNotices extends ChangeNotifier {
  ReviewNotices({DateTime? signedInAt})
    : signedInAt = signedInAt ?? DateTime.now() {
    final login = this.signedInAt.toLocal();
    for (final (id, daysAgo, hour, title, text) in const [
      ('library', 1, 14, '图书馆周末开放安排', '周末开放图书馆东区自习室，开放时间为 8:00 至 22:00。'),
      ('bus', 3, 10, '校车增开晚间班次', '本周起，北区至东区的校车每晚 21:30 增开一班。'),
      ('sports', 5, 16, '体育馆预约时间调整', '每晚 20:00 开放次日羽毛球场地预约。'),
      ('market', 7, 9, '校园旧书市集招募', '周六下午在南门广场举办旧书市集，欢迎带上闲置书籍来交换。'),
    ]) {
      receiveAnnouncement(
        id: id,
        publishedAt: DateTime(
          login.year,
          login.month,
          login.day - daysAgo,
          hour,
        ),
        title: title,
        text: text,
      );
    }
  }

  final DateTime signedInAt;
  final _announcementIds = <String>{};
  // 原帖独立于通知持有，删除通知后仍可在定位页查看原帖及其回复。
  final List<ReviewReply> _posts = [
    ReviewReply(
      postId: 82641,
      original: '想找个晚上十点以后还能自习的地方，大家有推荐吗？',
      text: '二教十点清楼，去北区学生活动中心吧。',
      time: '今天 17:10',
    ),
    ReviewReply(
      postId: 82637,
      original: '第一次去新图书馆，哪边的座位有插座呀？',
      text: '从东门进，二楼靠窗那排有插座。',
      name: '青柚',
      time: '今天 16:52',
    ),
  ];
  late final _notices = {
    'reply': [for (final post in _posts) _Notice.reply(post)],
    'announcement': <_Notice>[],
    'moderation': [_Notice('帖子审核通过', '今天 15:24', '你提交的帖子已通过审核。', unread: true)],
    'security': [_Notice('登录保护已开启', '昨天 10:16', '你的账号已开启登录保护。')],
  };

  Map<String, int> get counts => _notices.map(
    (category, items) =>
        MapEntry(category, items.where((n) => n.unread).length),
  );

  String get securityPreview => _notices['security']!.first.text;

  void readAll() {
    for (final item in _notices.values.expand((items) => items)) {
      item.unread = false;
    }
    notifyListeners();
  }

  /// 首次收到且服务发布时间晚于本次登录的公告才需要提醒。
  bool receiveAnnouncement({
    required String id,
    required DateTime publishedAt,
    required String title,
    required String text,
  }) {
    if (!_announcementIds.add(id)) return false;
    final unread = publishedAt.isAfter(signedInAt);
    final items = _notices['announcement']!;
    final index = items.indexWhere(
      (item) => publishedAt.isAfter(item.publishedAt!),
    );
    items.insert(
      index < 0 ? items.length : index,
      _Notice(
        title,
        _announcementTime(publishedAt),
        text,
        unread: unread,
        publishedAt: publishedAt,
      ),
    );
    notifyListeners();
    return unread;
  }

  String _announcementTime(DateTime publishedAt) {
    final time = publishedAt.toLocal();
    final login = signedInAt.toLocal();
    final yesterday = DateTime(login.year, login.month, login.day - 1);
    final date = DateUtils.isSameDay(time, login)
        ? '今天'
        : DateUtils.isSameDay(time, yesterday)
        ? '昨天'
        : '${time.month}月${time.day}日';
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    return '$date ${twoDigits(time.hour)}:${twoDigits(time.minute)}';
  }

  void open(
    BuildContext context,
    String id,
    String title,
    ValueChanged<VoidCallback> onChange, {
    (int, bool) Function()? badge,
    VoidCallback? onSettings,
  }) {
    final items = _notices[id]!;
    final showActions = const {
      'reply',
      'announcement',
      'moderation',
    }.contains(id);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ListenableBuilder(
          listenable: this,
          builder: (context, _) {
            final colors = Theme.of(context).extension<AppColors>()!.common;
            return AppScaffold(
              title: title,
              appBarBackgroundColor: colors.surface,
              trailing: showActions
                  ? _NoticeActions(
                      id: id,
                      onReadAll: items.any((item) => item.unread)
                          ? () => _markRead(items, onChange)
                          : null,
                      onSettings: onSettings,
                    )
                  : null,
              body: SafeArea(
                top: false,
                child: items.isEmpty
                    ? const AppEmptyState(
                        message: '暂无回复通知',
                        icon: Icons.chat_bubble_outline_rounded,
                      )
                    : ListView.separated(
                        itemCount: items.length,
                        separatorBuilder: (_, _) => Divider(
                          height: .5,
                          thickness: .5,
                          indent: id == 'reply' ? _replyInset : 16,
                          color: colors.divider,
                        ),
                        itemBuilder: (_, i) =>
                            _tile(context, id, i, items[i], onChange, badge),
                      ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _tile(
    BuildContext context,
    String id,
    int i,
    _Notice item,
    ValueChanged<VoidCallback> onChange,
    (int, bool) Function()? badge,
  ) {
    final reply = item.reply;
    if (reply != null) {
      return _ReplyCard(
        key: Key('notice-reply-$i'),
        index: i,
        reply: reply,
        title: item.title,
        unread: item.unread,
        onOpen: () async {
          _markRead([item], onChange);
          final v = badge?.call();
          await openReviewPost(
            context,
            reply,
            posts: _posts,
            unreadCount: v?.$1 ?? 0,
            hasUnread: v?.$2 ?? false,
          );
        },
        onQuickReply: () async {
          final sent = await showQuickReply(context, reply);
          if (!sent || !context.mounted) return;
          _markRead([item], onChange);
          ScaffoldMessenger.of(context)
            ..removeCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('回复已发送'),
                duration: Duration(seconds: 1),
              ),
            );
        },
        onMore: () => _replyActions(context, item, onChange),
      );
    }
    final theme = Theme.of(context);
    return ListTile(
      key: Key('notice-$id-$i'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      title: Row(
        children: [
          if (item.unread) ...[
            Badge(backgroundColor: MessagesTheme.unread.color),
            const SizedBox(width: 6),
          ],
          Expanded(child: Text(item.title)),
          Text(item.time, style: theme.textTheme.bodySmall),
        ],
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 5),
        child: Text(item.text, maxLines: 2, overflow: TextOverflow.ellipsis),
      ),
      onTap: () => _openNotice(context, item, onChange),
    );
  }

  void _markRead(Iterable<_Notice> items, ValueChanged<VoidCallback> onChange) {
    final unread = items.where((item) => item.unread);
    if (unread.isEmpty) return;
    onChange(() {
      for (final item in unread) {
        item.unread = false;
      }
    });
    notifyListeners();
  }

  void _openNotice(
    BuildContext context,
    _Notice item,
    ValueChanged<VoidCallback> onChange,
  ) {
    _markRead([item], onChange);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (detail) => AppScaffold(
          title: item.title,
          appBarBackgroundColor: Theme.of(detail).colorScheme.surface,
          body: SafeArea(
            top: false,
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(item.time, style: Theme.of(detail).textTheme.bodySmall),
                const SizedBox(height: 16),
                SelectableText(
                  item.text,
                  style: const TextStyle(fontSize: 16, height: 1.6),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _replyActions(
    BuildContext context,
    _Notice item,
    ValueChanged<VoidCallback> onChange,
  ) async {
    final colors = Theme.of(context).colorScheme;
    final delete = await showModalBottomSheet<bool>(
      context: context,
      useSafeArea: true,
      backgroundColor: colors.surface,
      builder: (sheet) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ListTile(
            leading: const Icon(Icons.delete_outline_rounded),
            iconColor: colors.error,
            textColor: colors.error,
            title: const Text('删除通知'),
            onTap: () => Navigator.of(sheet).pop(true),
          ),
        ),
      ),
    );
    if (delete != true || !context.mounted) return;
    final confirmed = await showAppConfirmDialog(
      context,
      title: '删除这条通知？',
      message: '仅删除本条通知，不会删除原帖和回复。',
      confirmText: '删除',
    );
    if (confirmed != true || !context.mounted) return;
    onChange(() => _notices['reply']!.remove(item));
    notifyListeners();
  }
}

class _NoticeActions extends StatelessWidget {
  const _NoticeActions({
    required this.id,
    required this.onReadAll,
    required this.onSettings,
  });

  final String id;
  final VoidCallback? onReadAll;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final layout = MessagesLayout.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: layout.actionWidth,
          child: IconButton(
            key: Key('notice-read-all-$id'),
            style: MessagesTheme.actionStyle,
            tooltip: '一键已读',
            icon: const Icon(Icons.done_all),
            onPressed: onReadAll,
          ),
        ),
        if (onSettings != null)
          SizedBox(
            width: layout.actionWidth,
            child: PopupMenuButton<void>(
              key: Key('notice-more-$id'),
              style: MessagesTheme.actionStyle,
              tooltip: '更多通知操作',
              icon: const Icon(Icons.more_horiz_rounded),
              position: PopupMenuPosition.under,
              itemBuilder: (_) => [
                PopupMenuItem<void>(
                  key: Key('notice-settings-$id'),
                  onTap: onSettings,
                  child: const Text('设置'),
                ),
              ],
            ),
          ),
        SizedBox(width: layout.actionInset),
      ],
    );
  }
}

class _ReplyCard extends StatelessWidget {
  const _ReplyCard({
    required super.key,
    required this.index,
    required this.reply,
    required this.title,
    required this.unread,
    required this.onOpen,
    required this.onQuickReply,
    required this.onMore,
  });

  final int index;
  final ReviewReply reply;
  final String title;
  final bool unread;
  final VoidCallback onOpen;
  final VoidCallback onQuickReply;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!.common;
    final dark = theme.brightness == Brightness.dark;
    final prefix = reply.name ?? '有人匿名';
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
              width: _replyInset,
              child: Center(child: ReviewPostNumber(postId: reply.postId)),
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
                                  text: prefix,
                                  style: TextStyle(
                                    color: colors.onSurface,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: .6,
                                  ),
                                ),
                                TextSpan(
                                  text: title.substring(prefix.length),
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
                        if (unread)
                          Semantics(
                            label: '未读',
                            child: Badge(
                              smallSize: MessagesTheme.unread.dotSize,
                              backgroundColor: MessagesTheme.unread.color,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(0, 6, 16, 10),
                    child: Text(
                      reply.text,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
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
                      reply.original,
                      semanticsLabel: '原帖，${reply.original}',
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
                          reply.time,
                          style: TextStyle(fontSize: 13, color: secondary),
                        ),
                      ),
                      const SizedBox(width: 12),
                      TextButton.icon(
                        key: Key('reply-quick-$index'),
                        style: TextButton.styleFrom(foregroundColor: secondary),
                        onPressed: onQuickReply,
                        icon: const Icon(Icons.reply_rounded, size: 18),
                        label: const Text('回复'),
                      ),
                      IconButton(
                        key: Key('notice-actions-reply-$index'),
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
