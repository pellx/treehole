import 'package:flutter/material.dart';

/// 消息页通知铃铛样式：位置、大小和浅色/深色配色集中在此调整。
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
  static const header = (height: 48.0, titleOffsetY: 0.0, actionIconSize: 24.0);
  static const double clearUnreadOffsetY = 0;
  static const double moreActionsOffsetY = 0;

  /// 三个按钮区域左右两侧到屏幕边缘的距离。
  static const double shortcutHorizontalPadding = 24;

  static const shortcut = (
    // 顶栏下沿到三个按钮区域上沿的距离；负值会让整个消息列表上移。
    topPadding: -8.0,
    // 三个按钮图标底板的宽度和高度。
    size: 56.0,
    // 三个按钮图标底板的圆角半径。
    radius: 16.0,
    // 底板中“回复”“公告”“审核”图标的尺寸。
    iconSize: 29.0,
    // “回复”“公告”“审核”文字的字号。
    labelFontSize: 14.0,
  );

  /// 三个按钮区域（包括文字）到第一条会话行的距离；越小越靠近会话。
  static const double shortcutBottomPadding = 0;

  /// 每个按钮点击区域内部的上下留白，不改变图标底板的尺寸。
  static const double shortcutItemVerticalPadding = 0;

  /// 按钮图标底板与下方文字之间的距离。
  static const double shortcutLabelGap = 9;

  /// 三个按钮到首条会话的纵向偏移；负数让会话列表上移，正数增大间距。
  /// 此处允许负值；不要将它直接传给 Padding（Flutter 不接受负留白）。
  static const double conversationFirstTopPadding = 26;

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

  /// 相对顶栏左侧按钮默认位置的水平偏移（逻辑像素）。
  /// 正数向右，负数向左；按钮的点击区域会随图标一起移动。
  static const double notificationBellOffsetX = 10;

  /// 垂直偏移（逻辑像素）：正数向下，负数向上。
  /// 调整时请让按钮保持在顶栏内，避免点击区域超出顶栏。
  static const double notificationBellOffsetY = 0;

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
