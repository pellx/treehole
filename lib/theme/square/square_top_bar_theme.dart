import 'package:flutter/material.dart';

import '../common/bottom_nav_theme.dart';

/// 广场页顶部分类栏样式参数，可在此集中调整。
///
/// 顶栏是一个高度固定的水平 Row（高度 = `tab.height`），内部包含：
///   - 左侧横向滚动的分类 tab
///   - 右侧搜索图标按钮
///
/// 背景色与底部导航栏保持一致（`background.light` / `background.dark`）。
///
/// 每个 tab 内部采用「底部对齐」布局，结构如下（从下到上）：
///   顶栏底部
///   `indicator.bottomSpacing`  ← 指示条底部到顶栏底部的距离，直接决定指示条位置
///   指示条（宽 `indicator.width` × 高 `indicator.height`）
///   `indicator.topSpacing`     ← 文字底部到指示条顶部的距离
///   文字
class SquareTopBarTheme {
  const SquareTopBarTheme._();

  static const tab = (
    // 顶栏容器高度，所有内容都必须在这个高度内排布。
    // 如果改这个值，tab 文字、指示条、搜索图标的视觉位置会一起被撑开/压缩。
    height: 35.0,
    // 分类 tab 字号。
    fontSize: 16.0,
    // 分类 tab 字重。
    selectedFontWeight: FontWeight.w600,
    unselectedFontWeight: FontWeight.normal,
  );

  /// 每个分类 tab 的左右内边距，用来控制 tab 之间的间距。
  /// 数值越大，tab 之间越疏松。
  static const double itemHorizontalPadding = 13.4;

  static const indicator = (
    // 底部指示条的宽度、高度、圆角。
    width: 20.0,
    height: 2.5,
    borderRadius: 1.25,
    // 文字底部到指示条顶部的距离。
    // 这个值越大，文字和指示条分得越开。
    topSpacing: 2.0,
    // 指示条底部到顶栏容器底部的距离。
    // 这是「直接距离」：tab 内部按底部对齐，改这个值会立刻改变指示条在顶栏里的高低。
    bottomSpacing: 4.0,
  );

  /// 搜索图标本身的大小。
  static const double searchIconSize = 24;

  /// 搜索按钮右侧到顶栏右边缘的留白。
  /// 数值越小，搜索图标越贴近屏幕右边。
  static const double searchIconRightInset = 4;

  /// 搜索按钮的顶部内边距。
  /// [IconButton] 会把图标放在剩余空间的中心；topPadding 越大，图标越靠下。
  /// 和 [searchIconBottomPadding] 加起来必须 ≤ height - searchIconSize，否则会溢出。
  static const double searchIconTopPadding = 3;

  /// 搜索按钮的底部内边距。
  /// 与 [searchIconTopPadding] 配合，调大一个、调小另一个即可让图标上下偏移。
  static const double searchIconBottomPadding = 5.5;

  static const background = (
    // 顶栏背景色（与底部导航栏保持一致）。
    light: BottomNavTheme.backgroundLight,
    // 顶栏暗色背景色（与底部导航栏保持一致）。
    dark: BottomNavTheme.backgroundDark,
  );

  /// 第一个帖子与顶栏之间的间距。
  /// 改为 0 会让第一个卡片紧贴顶栏；调大则会出现一段背景色间隙。
  static const double postListTopSpacing = 8.0;
}
