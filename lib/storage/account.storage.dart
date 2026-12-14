import 'package:hive/hive.dart';

abstract final class AccountStorage {
  static Box get _customColorsBox => Hive.box('custom_colors');
  static Box get _accountBox => Hive.box('account');

  // ---- 账号 ----
  // 设备凭证、用户凭证、会话凭证已迁移到 CredentialStorage (安全存储)
  // 此处仅保留非敏感的 UI 状态

  static String? getDisplayName() {
    return _accountBox.get('display_name') as String?;
  }

  static Future<void> saveDisplayName(String name) async {
    await _accountBox.put('display_name', name);
  }

  static bool isRegistered() {
    return _accountBox.get('registered', defaultValue: false) as bool;
  }

  static Future<void> setRegistered(bool value) async {
    await _accountBox.put('registered', value);
  }

  static Future<void> clearAccount() async {
    await _accountBox.clear();
  }

  // ---- 用户名 ----

  static String getUserName() {
    final raw = _customColorsBox.get('user_name');
    if (raw == null) return '匿名用户';
    return raw as String;
  }

  static Future<void> saveUserName(String name) async {
    await _customColorsBox.put('user_name', name);
  }
}
