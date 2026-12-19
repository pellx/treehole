import 'package:flutter/material.dart';

import '../../models/messages/conversation.model.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/account/user_avatar.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/messages/dm_conversation_tile.dart';

enum InboxAction {
  settings(Icons.notifications_none_rounded, '消息设置'),
  compose(Icons.edit_square, '发起私信'),
  search(Icons.search_rounded, '搜索消息'),
  refresh(Icons.refresh_rounded, '刷新消息');

  const InboxAction(this.icon, this.label);
  final IconData icon;
  final String label;
}

Future<InboxAction?> showInboxActions(
  BuildContext context,
) => showModalBottomSheet<InboxAction>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  barrierColor: Colors.black.withValues(alpha: .32),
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
                for (final action in InboxAction.values) ...[
                  if (action.index != 0)
                    Divider(
                      height: 0,
                      thickness: .5,
                      indent: 48,
                      color: colors.divider.withValues(alpha: .7),
                    ),
                  ListTile(
                    minTileHeight: 52,
                    minLeadingWidth: 21,
                    horizontalTitleGap: 13,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14),
                    leading: Icon(action.icon, size: 21),
                    title: Text(
                      action.label,
                      style: TextStyle(fontSize: 15, color: colors.onSurface),
                    ),
                    onTap: () => Navigator.pop(sheet, action),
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

/// 只查本地可见会话的昵称和最新摘要，不按 ID 找人、也不查历史消息。
class MessageSearchPage extends StatefulWidget {
  const MessageSearchPage({super.key, required this.conversations});
  final List<Map<String, dynamic>> conversations;

  @override
  State<MessageSearchPage> createState() => _MessageSearchPageState();
}

class _MessageSearchPageState extends State<MessageSearchPage> {
  String _query = '';

  bool _matches(String? value) =>
      value?.toLowerCase().contains(_query) ?? false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final matches = widget.conversations.where((item) {
      final row = Conversation(item);
      return _query.isEmpty ||
          _matches(row.displayName) ||
          _matches(DmConversationTile.messagePreview(row.lastContent));
    }).toList();
    return AppScaffold(
      title: '搜索消息',
      appBarBackgroundColor: scheme.surface,
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: TextField(
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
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
                  : ListView.builder(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final item = matches[index];
                        final row = Conversation(item);
                        final name = row.displayName?.trim();
                        return ListTile(
                          leading: UserAvatar(
                            url: row.avatarUrl,
                            assetPath: row.avatarAsset,
                            radius: 20,
                            backgroundColor: scheme.surface,
                          ),
                          title: Text(
                            name == null || name.isEmpty
                                ? '用户 #${row.peerId}'
                                : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            DmConversationTile.messagePreview(
                                  row.lastContent,
                                ) ??
                                '无历史消息',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: scheme.onSurface.withValues(alpha: .65),
                            ),
                          ),
                          onTap: () => Navigator.pop(context, item),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class MessageRequestsPage extends StatelessWidget {
  const MessageRequestsPage({super.key, required this.requests});
  final List<Map<String, dynamic>> requests;

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: '消息请求',
    appBarBackgroundColor: Theme.of(context).colorScheme.surface,
    body: SafeArea(
      top: false,
      child: requests.isEmpty
          ? const Center(child: Text('暂无消息请求'))
          : ListView.builder(
              itemCount: requests.length,
              itemBuilder: (context, i) => DmConversationTile(
                key: ValueKey('request-${requests[i]['id']}'),
                conversation: requests[i],
                isFirst: i == 0,
                onTap: () => Navigator.pop(context, requests[i]),
              ),
            ),
    ),
  );
}
