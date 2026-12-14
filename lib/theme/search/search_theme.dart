import 'package:flutter/material.dart';

/// 搜索页主题参数：集中在此，方便微调样式。
///
/// 修改后直接热重启（按 R）即可生效。
class SearchTheme {
  SearchTheme._();

  // ---- 颜色 ----
  /// 搜索页强调色，用于光标、搜索按钮文字、历史选中项等。
  static const Color searchAccent = Color(0xFF0EAB00);

  /// 右侧「搜索」按钮的文字颜色，默认与强调色一致。
  static const Color searchButtonColor = searchAccent;

  static const Color _chipBgLight = Color(0xFFF5F5F5);
  static const Color _chipBgDark = Color(0xFF2C2C2C);

  /// 搜索历史 chip 的背景色（根据主题自动切换深浅）。
  static Color chipBg(BuildContext context) {
    return Theme.of(context).brightness == Brightness.light
        ? _chipBgLight
        : _chipBgDark;
  }

  // ---- 顶部搜索栏 ----
  /// 搜索栏容器左侧内边距。
  static const double barHorizontalPadding = 0;

  /// 搜索栏容器右侧内边距（搜索按钮左侧）。
  static const double barTrailingPadding = 10;

  /// 搜索栏容器上下内边距。
  static const double barVerticalPadding = 6;

  /// 左上角返回箭头图标大小。
  static const double backIconSize = 32;

  static const input = (
    // 输入框为空时的提示文字。
    hint: '输入关键词',
    // 输入框圆角半径。
    borderRadius: 22.0,
    // 输入框边框宽度。
    borderWidth: 1.4,
    // 输入框整体固定高度。
    searchBarHeight: 40.0,
    // 搜索图标左侧到输入框左边缘的距离。
    searchIconLeftPadding: 12.0,
    // 搜索图标右侧到输入文字的距离。
    searchIconToTextGap: 2.0,
    // 输入框提示文字字号。
    hintFontSize: 16.0,
    // 输入框文字字号。
    textFontSize: 16.0,
    // 搜索图标大小。
    prefixIconSize: 24.0,
    // 清空按钮（×）图标大小。
    clearIconSize: 18.0,
  );

  /// 清空按钮右侧到输入框右边缘的距离。
  static const double clearIconRightPadding = 10;

  static const button = (
    // 右侧「搜索」按钮文字字号。
    fontSize: 16.0,
    // 右侧「搜索」按钮文字字重。
    fontWeight: FontWeight.w600,
    // 右侧按钮文字。
    text: '搜索',
  );

  /// 输入框与「搜索」按钮之间的水平间距。
  static const double searchButtonLeftGap = 8;

  /// 「搜索」按钮最小宽度。
  static const double searchButtonMinWidth = 40;

  /// 「搜索」按钮最小高度。
  static const double searchButtonMinHeight = 36;

  // ---- 搜索历史 ----
  static const history = (
    // 历史标题与 chip 列表之间的垂直间距。
    titleChipGap: 14.0,
    // 历史超过多少条时折叠（当前未使用，可保留）。
    collapseThreshold: 8,
    // 历史展开/收起动画时长（当前未使用，可保留）。
    expandAnimationDuration: Duration(milliseconds: 200),
    // 历史区域标题文字。
    title: '搜索历史',
    // 历史标题字号。
    titleFontSize: 16.0,
    // 历史标题字重。
    titleFontWeight: FontWeight.w600,
    // 清空历史按钮图标大小。
    clearIconSize: 20.0,
    // 清空历史按钮图标透明度（0~1）。
    clearIconAlpha: 0.3,
    // 展开/收起历史按钮图标大小（当前未使用，可保留）。
    expandIconSize: 20.0,
    // 展开/收起历史按钮图标透明度（当前未使用，可保留）。
    expandIconAlpha: 0.35,
    // 历史区竖线分隔线宽度（当前未使用，可保留）。
    dividerWidth: 0.0,
    // 历史区竖线分隔线高度（当前未使用，可保留）。
    dividerHeight: 16.0,
    // 历史区竖线分隔线左右间距（当前未使用，可保留）。
    dividerHorizontalMargin: 4.0,
    // 历史 chip 水平间距。
    wrapSpacing: 12.0,
    // 历史 chip 垂直间距。
    wrapRunSpacing: 12.0,
  );

  /// 历史区域上内边距。
  static const double historySectionTopPadding = 0;

  /// 历史区域下内边距。
  static const double historySectionBottomPadding = 0;

  /// 历史区域左右内边距。
  static const double historySectionHorizontalPadding = 16;

  /// 历史区图标按钮最小尺寸。
  static const double historyIconButtonSize = 36;

  /// 历史 chip 水平内边距。
  static const double historyChipHorizontalPadding = 7;

  /// 历史 chip 垂直内边距。
  static const double historyChipVerticalPadding = 8;

  static const historyChip = (
    // 历史 chip 圆角半径。
    borderRadius: 6.0,
    // 历史 chip 文字字号。
    fontSize: 14.0,
    // 历史 chip 文字透明度（0~1）。
    textAlpha: 0.85,
  );

  // ---- 搜索结果筛选面板 ----
  static const filterPanel = (
    // 筛选面板悬浮在帖子流上方的顶部偏移（0 表示与贴文流顶部对齐，向下展开）。
    overlayTop: 0.0,
    // 筛选面板悬浮在帖子流上方的左侧偏移（0 表示左对齐）。
    overlayLeft: 0.0,
    // 筛选面板悬浮在帖子流上方的右侧偏移（0 表示右对齐）。
    overlayRight: 0.0,
    // 筛选面板内边距。
    padding: EdgeInsets.fromLTRB(7, 7, 7, 7),
    // 筛选面板背景色（与顶边栏共用纯白/暗色 surface）。
    // 实际代码中跟随顶边栏背景，此处仅作占位说明。
    backgroundNote: '跟随顶边栏背景',
    // 筛选面板底部分隔线宽度（用于视觉区分贴文流）。
    bottomBorderWidth: 0.5,
    // 筛选分区标题字号。
    titleFontSize: 14.0,
    // 筛选分区标题字重。
    titleFontWeight: FontWeight.w600,
    // 两个筛选分区之间的垂直间距。
    sectionSpacing: 7.0,
  );

  /// 筛选分区标题与下方 chip 的垂直间距。
  static const double filterPanelTitleBottomGap = 6;

  static const filterChip = (
    // 每行固定显示的 chip 数量（排序/发布时间均一行 4 个）。
    crossAxisCount: 4,
    // chip 的宽高比（值越小 chip 越宽）。
    childAspectRatio: 2.6,
    // chip 之间的水平间距。
    spacing: 6.0,
    // chip 之间的垂直间距。
    runSpacing: 0.0,
    // chip 圆角半径。
    borderRadius: 6.0,
    // chip 文字字号。
    fontSize: 13.0,
    // 选中 chip 的边框宽度。
    filterPanelSelectedBorderWidth: 1.2,
    // 未选中 chip 的边框宽度。
    filterPanelUnselectedBorderWidth: 0.8,
  );

  /// chip 水平内边距。
  static const double filterPanelChipHorizontalPadding = 2;

  /// chip 垂直内边距。
  static const double filterPanelChipVerticalPadding = 2;

  // ---- 筛选按钮（顶边栏右侧漏斗图标） ----
  /// 筛选按钮容器水平内边距。
  static const double filterButtonHorizontalPadding = 14;

  static const filterButton = (
    // 筛选按钮图标大小。
    iconSize: 22.0,
    // 筛选按钮图标颜色透明度（0~1）。
    iconAlpha: 0.7,
  );

  // ---- 自定义时间区域（属于「发布时间」块） ----
  static const dateRange = (
    // 时间 chip 与下方自定义日期选择行之间的垂直间距。
    topGap: 4.0,
    // 开始/结束日期 chip 与中间「至」字之间的水平间距。
    chipSpacing: 10.0,
    // 开始/结束日期之间的连接文字。
    middleText: '至',
  );
}
