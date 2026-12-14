import 'package:flutter/material.dart';
import 'package:hive/hive.dart';

abstract final class SettingsStorage {
  static Box get _customColorsBox => Hive.box('custom_colors');
  static Box get _accountBox => Hive.box('account');

  static Future<void> initTimezone() async {
    await Hive.openBox('settings');
  }

  static String? get timezone =>
      Hive.box('settings').get('selected_timezone') as String?;
  static Future<void> saveTimezone(String name) =>
      Hive.box('settings').put('selected_timezone', name);

  // ---- 主题模式 ----

  static ThemeMode getThemeMode() {
    final raw = _accountBox.get('theme_mode') as String?;
    return ThemeMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  static Future<void> saveThemeMode(ThemeMode mode) async {
    await _accountBox.put('theme_mode', mode.name);
  }

  // ---- 自定义颜色 ----

  static Map<String, int> getCustomColors() {
    final raw = _customColorsBox.get('colors');
    if (raw == null) return {};
    return Map<String, int>.from(raw as Map);
  }

  static Future<void> saveCustomColors(Map<String, int> colors) async {
    await _customColorsBox.put('colors', colors);
  }

  static Future<void> clearCustomColors() async {
    await _customColorsBox.delete('colors');
  }
}
