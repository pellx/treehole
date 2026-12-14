class SettingsTheme {
  const SettingsTheme._();

  static const double settingsBarHeight = 48; // 设置页顶部栏高度
  static const settings = (
    itemFontSize: 16.0, // 设置项字号
    itemHeight: 60.0, // 设置项行高
    arrowSize: 21.0, // 箭头图标大小
  );
  static const double settingsArrowRightMargin = 17; // 箭头距右侧距离

  // ---- 版本卡片 ----
  static const versionCard = (
    bottomMargin: 10.0,
    versionFontSize: 19.0,
    badgeGap: 7.0,
    badgeHPadding: 4.0,
    badgeVPadding: 1.0,
    badgeRadius: 4.0,
    badgeFontSize: 12.0,
    rowToBoxGap: 5.0,
    versionPaddingLeft: 7.0,
    boxPadding: 8.0,
    titleFontSize: 18.0,
    logFontSize: 14.0,
    titleLogGap: 2.0,
    titlePaddingLeft: 1.0,
    latestBorderWidth: 1.5,
    maxHeight: 131.0,
    logMaxLines: 4,
  );

  static const double updateArrowSize = 14.0;
}
