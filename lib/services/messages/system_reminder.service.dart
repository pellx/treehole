import '../../models/messages/notification_preferences.model.dart';

/// 首次同步只确定各分类的边界；后续只处理超过该边界的新消息。
/// 一个快照只弹一次，不通过未读总数猜测分类，也不保留消息正文。
class SystemReminderCursor {
  final _latest = <String, int>{};
  bool get initialized => _latest.isNotEmpty;

  Iterable<String> advance(Map<String, dynamic> snapshot) {
    final counts = snapshot['counts'] as Map;
    final highest = {
      for (final category in NotificationPreferences.categories.keys)
        category: _latest[category] ?? 0,
    };
    final fresh = <String, int>{};
    for (final item in (snapshot['system_messages'] as List).cast<Map>()) {
      final category = item['category'] as String;
      final id = item['id'] as int;
      final previous = _latest[category];
      if (!highest.containsKey(category)) continue;
      if (id > highest[category]!) highest[category] = id;
      if (previous != null &&
          id > previous &&
          id > (fresh[category] ?? 0) &&
          item['is_read'] == false &&
          item['is_silent'] != true &&
          (counts[category] as int? ?? 0) > 0) {
        fresh[category] = id;
      }
    }
    // 即使该分类已静音、已读或未获系统权限，也不在下次重放旧通知。
    _latest.addAll(highest);
    return fresh.keys.toList()..sort((a, b) => fresh[b]!.compareTo(fresh[a]!));
  }
}
