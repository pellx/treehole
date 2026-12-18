import 'package:flutter/material.dart';

/// 消息主页按 360 dp 宽换算参考图间距。限制横屏、平板上的放大幅度，
/// 只缩放布局尺寸，图标保持原大小，文字仍跟随系统字号。
class MessagesLayout {
  final double _scale;

  MessagesLayout.of(BuildContext context)
    : _scale = MediaQuery.sizeOf(context).width.clamp(320.0, 432.0) / 360;

  double get headerHeight => (52 * _scale).clamp(48.0, double.infinity);
  double get bellWidth => 50 * _scale;
  double get actionWidth => (45.6 * _scale).clamp(44.0, double.infinity);
  double get actionInset => 2 * _scale;

  // 参考图宽 1216 px，标题和快捷入口中心相距 232 px，换算到 360 dp 约为 68.75 dp。
  double get shortcutSize => 50 * _scale;
  double get shortcutTop => 68.75 * _scale - (headerHeight + shortcutSize) / 2;
  double get labelGap => 4 * _scale;
  double get labelHeight => 20 * _scale;
  double get shortcutBottom => 10 * _scale;

  double get rowHeight => 73.75 * _scale;
  double get horizontalPadding => 16 * _scale;
  double get avatarSize => 41.5 * _scale;
  double get avatarGap => 16 * _scale;
  double get titleHeight => 22 * _scale;
  double get previewHeight => 18 * _scale;
  double get textGap => 4 * _scale;
}

/// 消息页图标样式和浅色、深色配色。
class MessagesTheme {
  final Color notificationBellOffColor;
  final Color notificationBellOnColor;
  final Color notificationCheckColor;

  const MessagesTheme({
    required this.notificationBellOffColor,
    required this.notificationBellOnColor,
    required this.notificationCheckColor,
  });

  /// 顶栏与消息列表默认同色，以下尺寸单位均为逻辑像素。
  static const Color headerBackgroundLight = backgroundLight;
  static const Color headerBackgroundDark = backgroundDark;
  static const double actionIconSize = 24;

  static const shortcut = (
    // 三个按钮图标底板的圆角半径。
    radius: 16.0,
    // 底板中“回复”“公告”“审核”图标的尺寸。
    iconSize: 29.0,
    // “回复”“公告”“审核”文字的字号。
    labelFontSize: 14.0,
  );

  static const unread = (
    color: Color(0xFFE7444B),
    // 三个按钮和会话行共用的未读数字底板高度。
    badgeSize: 18.0,
    // 免打扰会话使用的纯红点尺寸。
    dotSize: 7.0,
    // 三个按钮和会话行共用的未读数字字号。
    badgeFontSize: 10.0,
  );

  static const Color backgroundLight = Color(0xFFFFFFFF);
  static const Color backgroundDark = Color(0xFF191919);

  static const palette = (
    // 三个按钮图标底板在浅色模式下的颜色。
    shortcutBackgroundLight: Color(0xFFF5F6F7),
    // 三个按钮图标底板在深色模式下的颜色。
    shortcutBackgroundDark: Color(0xFF222222),
    secondaryLight: Color(0xFF747474),
    secondaryDark: Color(0xFF888888),
    dividerLight: Color(0xFFEDEDED),
    dividerDark: Color(0xFF2C2C2C),
  );

  static const icons = (
    // “回复”按钮图标的颜色。
    replyIconColor: Color(0xFF43AE8A),
    // “公告”按钮图标的颜色。
    announcementIconColor: Color(0xFFE5A14A),
    // “审核”按钮图标的颜色。
    moderationIconColor: Color(0xFF399DCD),
  );

  static const notification = (
    // 铃铛图标和内部对勾大小（逻辑像素）。
    bellSize: 24.0,
    checkSize: 11.0,
  );

  /// 浅色主题。Color 使用 0xAARRGGBB，前两位控制透明度。
  static const light = MessagesTheme(
    notificationBellOffColor: Color(0xCA000000),
    notificationBellOnColor: Color(0xA77BB380),
    notificationCheckColor: Color(0xFFE8F5E9), // 已开启：内部对勾
  );

  /// 深色主题。
  static const dark = MessagesTheme(
    notificationBellOffColor: Color(0x80FFFFFF),
    notificationBellOnColor: Color(0xA77BB380),
    notificationCheckColor: Color(0xFF1B2E1F),
  );

  static MessagesTheme forBrightness(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}
