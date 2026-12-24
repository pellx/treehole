import 'package:flutter/material.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/app_app_bar.dart';

/// 由预览入口持有，铃铛与更多菜单共用同一份内存状态。
class ReviewPreferences {
  bool notify = true;
  bool _sound = true;
  bool _vibrate = false;
  bool _replies = true;
  bool _announcements = true;
  bool get alertForAnnouncements => notify && _announcements;
  bool _moderation = true;
  bool _security = true;
  bool _direct = true;
  bool _requests = false;
  String _requestRule = '接收';
  String _preview = '仅显示条数';
}

class ReviewMessageSettings extends StatefulWidget {
  const ReviewMessageSettings({
    super.key,
    required this.preferences,
    required this.onBlocked,
  });

  final ReviewPreferences preferences;
  final VoidCallback onBlocked;

  @override
  State<ReviewMessageSettings> createState() => _ReviewMessageSettingsState();
}

class _ReviewMessageSettingsState extends State<ReviewMessageSettings> {
  @override
  Widget build(BuildContext context) {
    final prefs = widget.preferences;
    // 总开关只控制提醒，保留各分类选择和独立的消息请求接收规则。
    Widget reminder(
      String title,
      bool value,
      VoidCallback change, {
      String? note,
      bool enabled = true,
    }) => ReviewSettingRow(
      title,
      note: note,
      checked: value,
      onTap: prefs.notify && enabled ? () => setState(change) : null,
    );

    return _SettingsPage(
      title: '消息设置',
      groups: [
        _Group([
          ReviewSettingRow(
            '接收新消息提醒',
            switchKey: const Key('notify-switch'),
            note: prefs.notify ? '关闭后仍可在消息页查看新消息' : '已暂停提醒，重新开启后沿用以下设置',
            checked: prefs.notify,
            onTap: () => setState(() => prefs.notify = !prefs.notify),
          ),
          reminder('声音', prefs._sound, () => prefs._sound = !prefs._sound),
          reminder(
            '振动',
            prefs._vibrate,
            () => prefs._vibrate = !prefs._vibrate,
          ),
        ]),
        _Group([
          reminder(
            '帖子回复',
            prefs._replies,
            () => prefs._replies = !prefs._replies,
          ),
          reminder(
            '公告',
            prefs._announcements,
            () => prefs._announcements = !prefs._announcements,
          ),
          reminder(
            '审核与举报',
            prefs._moderation,
            () => prefs._moderation = !prefs._moderation,
          ),
          reminder(
            '账号安全',
            prefs._security,
            () => prefs._security = !prefs._security,
          ),
        ], title: '互动与系统通知'),
        _Group([
          reminder(
            '私信提醒',
            prefs._direct,
            () => prefs._direct = !prefs._direct,
            note: '已设为免打扰的会话除外',
          ),
          _Choice(
            '私信通知内容',
            value: prefs._preview,
            options: const ['仅显示条数', '显示昵称和内容'],
            onChanged: prefs.notify && prefs._direct
                ? (value) => setState(() => prefs._preview = value)
                : null,
          ),
          _Choice(
            '消息请求',
            value: prefs._requestRule,
            options: const ['接收', '不接收'],
            onChanged: (value) => setState(() => prefs._requestRule = value),
          ),
          reminder(
            '消息请求提醒',
            prefs._requests,
            () => prefs._requests = !prefs._requests,
            enabled: prefs._direct && prefs._requestRule == '接收',
            note: '消息请求不计入总未读数',
          ),
        ], title: '私信规则'),
        const SizedBox(height: 12),
        _Group([
          ReviewSettingRow(
            '黑名单',
            key: const Key('blocked-list'),
            onTap: widget.onBlocked,
          ),
        ]),
      ],
    );
  }
}

Color _secondary(BuildContext context) {
  final theme = Theme.of(context);
  final colors = theme.extension<AppColors>()!.common;
  return theme.brightness == Brightness.dark
      ? colors.onSurface.withValues(alpha: 0.76)
      : colors.secondary;
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage({required this.title, required this.groups});

  final String title;
  final List<Widget> groups;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!.common;
    return AppScaffold(
      title: title,
      appBarBackgroundColor: colors.surface,
      backgroundColor: theme.brightness == Brightness.dark
          ? colors.background
          : const Color(0xFFF5F6F7),
      body: SafeArea(
        top: false,
        child: ListView(padding: const EdgeInsets.all(12), children: groups),
      ),
    );
  }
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

class ReviewSettingRow extends StatelessWidget {
  const ReviewSettingRow(
    this.title, {
    super.key,
    this.note,
    this.status,
    this.checked,
    this.switchKey,
    this.inConversation = false,
    required this.onTap,
  });

  final bool inConversation;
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
          constraints: BoxConstraints(minHeight: inConversation ? 56 : 52),
          padding: EdgeInsets.symmetric(
            horizontal: inConversation ? 16 : 12,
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
                        fontSize: inConversation ? 14 : 16,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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

class _Choice extends StatelessWidget {
  const _Choice(
    this.title, {
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String title;
  final String value;
  final List<String> options;
  final ValueChanged<String>? onChanged;

  Future<void> _select(BuildContext context) async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheet) {
        final colors = Theme.of(sheet).extension<AppColors>()!.common;
        return SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: _secondary(sheet)),
                ),
              ),
              for (final option in options)
                ListTile(
                  enableFeedback: false,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  title: Text(
                    option,
                    style: TextStyle(fontSize: 16, color: colors.onSurface),
                  ),
                  trailing: option == value
                      ? Icon(Icons.check, color: colors.switchActive, size: 20)
                      : null,
                  onTap: () => Navigator.of(sheet).pop(option),
                ),
            ],
          ),
        );
      },
    );
    if (context.mounted && selected != null) onChanged?.call(selected);
  }

  @override
  Widget build(BuildContext context) => ReviewSettingRow(
    title,
    status: value,
    onTap: onChanged == null ? null : () => _select(context),
  );
}
