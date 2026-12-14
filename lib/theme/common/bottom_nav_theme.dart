import 'package:flutter/material.dart';

/// 底部导航栏样式参数，可在此集中调整
class BottomNavTheme {
  const BottomNavTheme._();

  static const bar = (
    // 整体高度
    height: 50.0,
    // 文字 tab 字号
    labelFontSize: 16.0,
    // 文字 tab 字重
    labelFontWeight: FontWeight.normal,
  );

  static const messageBadge = (
    // 消息未读角标的定位基准：默认位于文字右上角。
    alignment: AlignmentDirectional.topEnd,
    // 只有免打扰未读消息时，纯红点的直径。
    dotSize: 6.0,
    // 数字角标的高度及最小宽度（逻辑像素）；多位数字时宽度自动增加。
    size: 16.0,
  );

  /// 水平偏移（逻辑像素）：正数向右，负数向左。
  static const double messageBadgeOffsetX = 8;

  /// 垂直偏移（逻辑像素）：正数向下，负数向上。
  static const double messageBadgeOffsetY = -4;

  /// 角标数字字号，缩小角标时可一起调小。
  static const double messageBadgeFontSize = 12;

  /// 数字左右内边距，控制多位数字角标的宽度。
  static const double messageBadgeHorizontalPadding = 4;

  /// 背景色
  static const Color backgroundLight = Color(0xFFF7F7F7);
  static const Color backgroundDark = Color(0xFF1A1A1A);

  static const colors = (
    // 选中文字颜色
    selectedLabelLight: Color(0xFF00A650),
    selectedLabelDark: Color(0xFF07C160),
    // 未选中文字颜色
    unselectedLabelLight: Color(0xFF999999),
    unselectedLabelDark: Color(0xFF888888),
  );

  static const publishButton = (
    // 中央发布按钮
    width: 36.0,
    height: 28.0,
    borderRadius: 9.0,
    borderWidth: 2.2,
    iconSize: 22.0,
    colorLight: Color(0xFF36373c),
    colorDark: Color(0xFFCCCCCC),
  );
}
