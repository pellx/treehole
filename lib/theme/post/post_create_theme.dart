class PostCreateTheme {
  const PostCreateTheme._();

  // ---- 主页发布入口（右下角）----
  static const createButton = (
    size: 52.0, // 按钮宽高
    right: 20.0, // 距右边距
    bottom: 20.0, // 距底边距
    radius: 26.0, // 按钮圆角
    iconSize: 28.0, // 图标大小
  );

  // ---- 发布页整页 ----
  static const postCreate = (
    pagePadding: 12.0, // 整页左右边距（控制输入区和按钮行距屏幕距离）
    sectionGap: 12.0, // 各部分间距
    submitMarginRight: 20.0, // 发布按钮距右边距
    errorDismissMs: 3000, // 错误提示自动消失时长（毫秒）
    toastDismissMs: 500, // 署名切换提示消失时长（毫秒）
  );

  // ---- 第一部分：椭圆输入区 ----
  static const postInput = (
    radius: 8.0,
    borderWidth: 0.0,
    paddingH: 10.0,
    paddingV: 6.0,
    dividerThickness: 1.0,
    dividerIndent: 2.0,
    titleMinHeight: 48.0,
    contentMinHeight: 160.0,
    contentMaxHeight: 280.0,
  );

  // ---- Floating label（标题）----
  static const titleLabel = (
    fontSizeLarge: 16.0,
    fontSizeSmall: 12.0,
    restDx: 0.0,
    restDy: 15.0,
    floatDx: 0.0,
    floatDy: -8.0,
    animMs: 170,
  );

  // ---- Floating label（内容）----
  static const double postCreateContentLabelFontSizeLarge = 16;
  static const contentLabel = (
    fontSizeSmall: 12.0,
    restDx: 0.0,
    restDy: -32.0,
    floatDx: 0.0,
    floatDy: -8.0,
    animMs: 170,
  );

  // ---- 第二部分：按钮行 ----
  static const postActions = (
    buttonRowPaddingH: 16.0, // 按钮行距屏幕左右距离（可单独控制）
    actionRowGap: 4.0, // 按钮之间水平间距
    previewGap: 8.0, // 预览区与按钮行间距
    previewThumbSize: 77.0, // 预览缩略图大小
    previewDividerHeight: 1.0, // 预览区下方横线高度
  );

  // 上传 / 清除按钮（统一样式）
  static const actionButton = (
    size: 35.0, // 上传 & 清除按钮宽高（正方形）
    radius: 8.0, // 上传 & 清除按钮圆角
    iconSize: 20.0, // 上传 & 清除按钮图标大小
    borderWidth: 1.8, // 上传 & 清除按钮描边粗细
  );

  // 展开按钮（样式与上传/清除一致）
  static const expandButton = (
    size: 35.0, // 展开按钮宽高
    radius: 8.0, // 展开按钮圆角
    borderWidth: 1.8, // 展开按钮描边粗细
    iconSize: 20.0, // 展开图标大小
    thresholdChars: 80, // 展开按钮出现阈值（字符数）
  );

  // ---- 署名切换按钮（旧自定义开关，已弃用）----
  static const authorSwitch = (
    width: 54.0,
    height: 30.0,
    radius: 999.0,
    padding: 3.0,
    thumbSize: 24.0,
    iconSize: 14.0,
  );

  // ---- 第三部分：发布按钮 ----
  static const submit = (
    height: 28.0, // 按钮高度
    radius: 8.0, // 按钮圆角
    horizontalPadding: 11.0, // 按钮水平内边距
    fontSize: 14.0, // 按钮文字大小
  );

  // ---- 内容展开覆盖层 ----
  static const contentOverlay = (
    expandedTopGap: -40.0, // 完全展开后顶部保留高度
    expandedPadding: 12.0, // 展开卡片内部边距
    expandedRadius: 8.0, // 展开卡片圆角
    expandedTextHPadding: 4.0, // 展开后文本左右内边距
    expandedTextTopStart: 19.0, // 展开/收起时文本距顶部起始/终点值
    expandedTextLeftStart: 10.0, // 文本距左边起始值（展开起点/收起终点，匹配原位）
    expandedTextLeftEnd: 12.0, // 文本距左边终点值（展开终点/收起起点）
    overlayOpacity: 0.8, // 展开时遮罩最大透明度
    collapseWidthSwitchT: 0.15, // 收起到此进度后切回原文本宽度
    expandAnimMs: 300, // 展开/收起动画时长
    collapseIconSize: 28.0, // 收起图标大小
  );
}
