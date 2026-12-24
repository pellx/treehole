import 'package:flutter/material.dart';

import '../../services/messages/dm_notification.service.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_confirm_dialog.dart';
import '../../widgets/app_empty_state.dart';
import '../../widgets/app_toast.dart';

class NotificationBlockedUsersPage extends StatefulWidget {
  const NotificationBlockedUsersPage({super.key, required this.sessionId});
  final int sessionId;

  @override
  State<NotificationBlockedUsersPage> createState() =>
      _NotificationBlockedUsersPageState();
}

class _NotificationBlockedUsersPageState
    extends State<NotificationBlockedUsersPage> {
  List<({int conversationId, int userId})>? _users;
  bool _failed = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_failed) setState(() => _failed = false);
    try {
      final users = await DmNotificationService.blockedUsers(widget.sessionId);
      if (mounted) setState(() => _users = users);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _unblock(int conversationId) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showAppConfirmDialog(
        context,
        title: '移出黑名单？',
        message: '移出后将不再拦截对方发来的私信。',
        confirmText: '移出',
      );
      if (!mounted || confirmed != true) return;
      final success = await DmNotificationService.unblock(
        widget.sessionId,
        conversationId,
      );
      if (!mounted ||
          DmNotificationService.status.value.sessionId != widget.sessionId) {
        return;
      }
      if (success) {
        _users?.removeWhere((user) => user.conversationId == conversationId);
      } else {
        showAppToast(context, message: '移出黑名单失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppScaffold(
    title: '黑名单',
    appBarBackgroundColor: Theme.of(
      context,
    ).extension<AppColors>()!.common.surface,
    body: ValueListenableBuilder(
      valueListenable: DmNotificationService.status,
      builder: (context, state, _) {
        if (state.sessionId != widget.sessionId) {
          return const AppEmptyState(message: '登录状态已变化，请返回');
        }
        if (_failed) {
          return AppEmptyState(
            message: '黑名单加载失败',
            actionLabel: '重试',
            onAction: _load,
          );
        }
        final users = _users;
        if (users == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (users.isEmpty) {
          return const AppEmptyState(
            message: '黑名单里还没有人',
            icon: Icons.person_off_outlined,
          );
        }
        return SafeArea(
          top: false,
          child: ListView.builder(
            itemCount: users.length,
            itemBuilder: (context, index) {
              final user = users[index];
              return ListTile(
                leading: const CircleAvatar(
                  child: Icon(Icons.person_off_outlined),
                ),
                title: Text('用户 #${user.userId}'),
                trailing: TextButton(
                  onPressed: _busy ? null : () => _unblock(user.conversationId),
                  child: const Text('移出黑名单'),
                ),
              );
            },
          ),
        );
      },
    ),
  );
}
