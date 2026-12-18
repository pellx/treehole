import 'package:flutter/material.dart';

/// 只有铃铛偏移和入口横向分布随屏宽变化。行高是最小值，允许大字号撑开。
class MessagesLayout {
  final double _width;

  MessagesLayout.of(BuildContext context)
    : _width = MediaQuery.sizeOf(context).width;

  final double headerHeight = 48;
  final double bellWidth = 50;
  double get bellOffset => _width * 0.02;
  final double actionWidth = 44;
  final double actionInset = 2;

  // 360 dp 宽时入口中心约为 x=79、180、281，距安全区顶部 90 dp。
  double get shortcutSide => _width * 0.08;
  final double shortcutSize = 48;
  final double shortcutTop = 18;
  final double labelGap = 3;
  final double labelHeight = 20;
  final double shortcutBottom = 10;

  final double rowHeight = 71;
  final double horizontalPadding = 16;
  final double avatarSize = 40;
  final double avatarGap = 15;
  final double titleHeight = 22;
  final double previewHeight = 18;
  final double textGap = 3;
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
  static const tapOverlay = WidgetStatePropertyAll(Colors.transparent);
  static const actionStyle = ButtonStyle(
    overlayColor: tapOverlay,
    splashFactory: NoSplash.splashFactory,
  );

  static const shortcut = (
    // 三个按钮图标底板的圆角半径。
    radius: 12.0,
    // 底板中“回复”“公告”“审核”图标的尺寸。
    iconSize: 29.0,
    // “回复”“公告”“审核”文字的字号。
    labelFontSize: 13.6,
  );

  // 仅消息主页使用，消息请求详情仍沿用 DmTheme。
  static const inbox = (
    groupAvatarScale: 0.97,
    titleLight: Color(0xFF18191C),
    titleDark: Color(0xFFF5F5F5),
    previewLight: Color(0xFF747474),
    previewDark: Color(0xFFAAAAAA),
    previewFontSize: 13.0,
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
    shortcutBackgroundLight: Color(0xFFF7F9F9),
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
