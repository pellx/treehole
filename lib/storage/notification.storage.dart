import 'package:hive/hive.dart';

import '../models/messages/notification_preferences.model.dart';

abstract final class NotificationStorage {
  static Future<Box> _open() => Hive.openBox('dm_notification_preferences');

  // 使用请求发出时的账号，而非等待磁盘 I/O 后重新取当前账号。
  static Future<NotificationPreferences?> read(int userId) async {
    final data = (await _open()).get('user:$userId:reminders');
    if (data is! Map) return null;
    return NotificationPreferences.fromJson(data);
  }

  static Future<void> save(int userId, NotificationPreferences value) async {
    await (await _open()).put('user:$userId:reminders', value.toJson());
  }

  /// Consume before showing any startup UI, including when permission is already granted.
  /// This installation-wide flag survives restarts and account switches.
  static Future<bool> consumeStartupReminder() async {
    final box = await _open();
    if (box.get('startup_prompt_seen', defaultValue: false) == true) {
      return false;
    }
    final alreadyRequested = box.get('requested', defaultValue: false) == true;
    await box.put('startup_prompt_seen', true);
    return !alreadyRequested;
  }

  static Future<bool> beginRequest({required bool once}) async {
    final box = await _open();
    if (once && box.get('requested', defaultValue: false) == true) return false;
    await box.put('requested', true);
    return true;
  }
}
