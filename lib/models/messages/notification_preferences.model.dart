enum ReminderOption {
  enabled('enabled'),
  direct('direct'),
  requests('requests'),
  acceptRequests('accept_requests'),
  replies('replies'),
  announcements('announcements'),
  moderation('moderation'),
  security('security');

  const ReminderOption(this.field);
  final String field;
}

/// 服务端确认的账号偏好。系统权限和会话免打扰不属于这份数据。
class NotificationPreferences {
  NotificationPreferences._(this._values);
  final Map<ReminderOption, bool> _values;

  factory NotificationPreferences.fromJson(Map data) {
    final values = <ReminderOption, bool>{};
    for (final option in ReminderOption.values) {
      final value = data[option.field];
      if (value is! bool) throw const FormatException('消息提醒设置不完整');
      values[option] = value;
    }
    return NotificationPreferences._(values);
  }

  Map<String, bool> toJson() => {
    for (final entry in _values.entries) entry.key.field: entry.value,
  };

  bool operator [](ReminderOption option) => _values[option]!;

  bool get enabled => this[ReminderOption.enabled];
  bool get direct => this[ReminderOption.direct];
  bool get acceptRequests => this[ReminderOption.acceptRequests];

  bool allowsDirect({required bool request}) =>
      enabled &&
      direct &&
      (!request || (acceptRequests && this[ReminderOption.requests]));

  static const categories = {
    'reply': ReminderOption.replies,
    'announcement': ReminderOption.announcements,
    'moderation': ReminderOption.moderation,
    'security': ReminderOption.security,
  };

  bool allowsSystem(String category) {
    final option = categories[category];
    return enabled && option != null && this[option];
  }

  bool hasReminders({required bool directChannel}) =>
      enabled &&
      ((directChannel && direct) ||
          categories.values.any((option) => this[option]));
}
