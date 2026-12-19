import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/messages/notification_preferences.model.dart';
import '../../services/messages/dm_notification.service.dart';
import '../../storage/credential.storage.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/app_app_bar.dart';
import '../../widgets/app_bottom_sheet.dart';
import '../../widgets/app_toast.dart';
import 'notification_blocked_users_page.dart';
import 'settings_navigation.dart';

class NotificationSettingsPage extends StatefulWidget {
  const NotificationSettingsPage({super.key});

  @override
  State<NotificationSettingsPage> createState() =>
      _NotificationSettingsPageState();
}

class _NotificationSettingsPageState extends State<NotificationSettingsPage>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    CredentialStorage.owner.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    CredentialStorage.owner.removeListener(_reload);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _reload();
  }

  void _reload() => unawaited(DmNotificationService.refreshReminderStatus());

  Future<void> _systemSettings() async {
    try {
      await DmNotificationService.openSystemNotificationSettings();
    } catch (_) {
      if (mounted) showAppToast(context, message: '无法打开系统通知设置，请在手机设置中查看');
    }
  }

  Future<void> _change(int sessionId, ReminderOption option, bool value) async {
    await DmNotificationService.setPreference(sessionId, option, value);
    final state = DmNotificationService.status.value;
    if (!mounted || state.sessionId != sessionId || state.error == null) return;
    showAppToast(context, message: state.error!);
  }

  Future<void> _chooseRequests(int sessionId, bool value) async {
    final selected = await showAppSelectorSheet<bool>(
      context: context,
      title: '消息请求',
      options: const [true, false],
      labelBuilder: (option) => option ? '接收' : '不接收',
      selected: value,
    );
    if (mounted && selected != null && selected != value) {
      await _change(sessionId, ReminderOption.acceptRequests, selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!.common;
    return AppScaffold(
      title: '消息提醒设置',
      appBarBackgroundColor: colors.surface,
      backgroundColor: theme.brightness == Brightness.dark
          ? colors.background
          : const Color(0xFFF5F6F7),
      body: SafeArea(
        top: false,
        child: ValueListenableBuilder(
          valueListenable: DmNotificationService.status,
          builder: (context, state, _) => ListView(
            padding: const EdgeInsets.all(12),
            children: _groups(state),
          ),
        ),
      ),
    );
  }

  List<Widget> _groups(ReminderStatus state) {
    final prefs = state.preferences;
    final sessionId = state.sessionId;
    final editable = state.error == null && !state.saving;
    final systemStatus = switch (state.permission) {
      null => '未确认',
      false => '未开启',
      true => state.directChannel ? '已开启' : '私信已关闭',
    };

    Widget reminder(
      String title,
      ReminderOption option, {
      String? note,
      bool enabled = true,
    }) {
      final master = option == ReminderOption.enabled;
      final checked = prefs![option];
      return _SettingRow(
        title,
        note: note,
        checked: checked,
        switchKey: Key(master ? 'notify-switch' : 'notify-${option.field}'),
        onTap: editable && enabled && (master || prefs.enabled)
            ? () => _change(sessionId!, option, !checked)
            : null,
      );
    }

    return [
      if (state.error != null) ...[
        _Group([
          _SettingRow(
            state.error!,
            note: prefs == null ? null : '以下为上次确认的设置，暂时无法修改',
            status: '重试',
            onTap: _reload,
          ),
        ]),
        const SizedBox(height: 12),
      ],
      _Group([
        if (sessionId == null)
          _SettingRow(
            DmNotificationService.mockMode ? '消息测试模式不修改账号提醒' : '请先登录，再设置消息提醒',
            onTap: null,
          )
        else if (prefs == null && state.error == null)
          const Padding(
            padding: EdgeInsets.all(18),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (prefs != null)
          reminder(
            '接收新消息提醒',
            ReminderOption.enabled,
            note: !prefs.enabled
                ? '已暂停提醒，重新开启后沿用以下设置'
                : state.permission == false
                ? '系统通知未开启，本机暂时无法提醒'
                : '关闭后仍可在消息页查看新消息',
          ),
        _SettingRow(
          '系统通知设置',
          note: '通知权限、声音和振动由系统管理',
          status: systemStatus,
          onTap: DmNotificationService.canOpenSettings ? _systemSettings : null,
        ),
      ]),
      if (prefs != null && sessionId != null) ...[
        _Group([
          reminder('帖子回复', ReminderOption.replies),
          reminder('公告', ReminderOption.announcements),
          reminder('通知', ReminderOption.moderation),
          reminder('账号安全', ReminderOption.security),
        ], title: '互动与系统通知'),
        _Group([
          reminder('私信提醒', ReminderOption.direct, note: '已设为免打扰的会话除外'),
          const _SettingRow('私信通知内容', status: '不显示昵称和内容', onTap: null),
          _SettingRow(
            '消息请求',
            status: prefs.acceptRequests ? '接收' : '不接收',
            onTap: editable
                ? () => _chooseRequests(sessionId, prefs.acceptRequests)
                : null,
          ),
          reminder(
            '消息请求提醒',
            ReminderOption.requests,
            enabled: prefs.direct && prefs.acceptRequests,
            note: '消息请求不计入总未读数',
          ),
        ], title: '私信规则'),
      ],
      if (sessionId != null) ...[
        const SizedBox(height: 12),
        _Group([
          _SettingRow(
            '黑名单',
            key: const Key('blocked-list'),
            onTap: () => Navigator.of(context).push(
              topDownRoute(NotificationBlockedUsersPage(sessionId: sessionId)),
            ),
          ),
        ]),
      ],
    ];
  }
}

Color _secondary(BuildContext context) {
  final theme = Theme.of(context);
  final colors = theme.extension<AppColors>()!.common;
  return theme.brightness == Brightness.dark
      ? colors.onSurface.withValues(alpha: 0.76)
      : colors.secondary;
}

class _Group extends StatelessWidget {
  const _Group(this.items, {this.title});

  final String? title;
  final List<Widget> items;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Text(
              title!,
              style: TextStyle(
                fontSize: 12,
                height: 1.35,
                color: _secondary(context),
              ),
            ),
          ),
        Material(
          color: colors.surface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (int i = 0; i < items.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 0.5,
                    thickness: 0.5,
                    indent: 12,
                    endIndent: 12,
                    color: colors.divider.withValues(alpha: 0.72),
                  ),
                items[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow(
    this.title, {
    super.key,
    this.note,
    this.status,
    this.checked,
    this.switchKey,
    required this.onTap,
  });

  final String title;
  final String? note;
  final String? status;
  final bool? checked;
  final Key? switchKey;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.common;
    final secondary = _secondary(context);
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        enableFeedback: false,
        excludeFromSemantics: checked != null,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: note == null ? 0 : 10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.4,
                        color: onTap == null ? secondary : colors.onSurface,
                      ),
                    ),
                    if (note != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        note!,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: secondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (checked != null)
                Opacity(
                  opacity: onTap == null ? 0.5 : 1,
                  child: Transform.scale(
                    scale: 0.8,
                    alignment: Alignment.centerRight,
                    child: Switch(
                      key: switchKey,
                      value: checked!,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      activeTrackColor: colors.switchActive,
                      inactiveTrackColor: colors.onSurface.withValues(
                        alpha: 0.22,
                      ),
                      activeThumbColor: Colors.white,
                      inactiveThumbColor: Colors.white,
                      trackOutlineColor: const WidgetStatePropertyAll(
                        Colors.transparent,
                      ),
                      onChanged: onTap == null ? null : (_) => onTap!(),
                    ),
                  ),
                )
              else ...[
                if (status != null)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                    ),
                    child: Text(
                      status!,
                      style: TextStyle(fontSize: 13, color: secondary),
                    ),
                  ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right,
                    size: 16,
                    color: colors.trailingIcon,
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}
