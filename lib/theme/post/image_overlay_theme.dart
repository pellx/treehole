class ImageOverlayTheme {
  const ImageOverlayTheme._();

  // ---- 图片查看器动画 ----
  static const image = (
    expandMs: 250, // 打开/关闭伸缩动画时长
    fadeMs: 500, // WebP 淡出时长
  );
  static const pageSnap = (
    mass: 0.2, // 切页弹簧质量（越小越快）
    stiffness: 100.0, // 切页弹簧刚度（越大越快）
    dampingRatio: 1.4, // 切页阻尼比（0.9=稍有回弹, 1.0=临界无回弹, 1.1=柔和减速）
  );
  static const bounce = (
    mass: 0.2, // 溢出回弹弹簧质量（越小越快）
    stiffness: 300.0, // 溢出回弹弹簧刚度（越大越快）
    dampingRatio: 1.4, // 溢出回弹阻尼比
  );

  // ---- 长按操作栏 ----
  static const actionBar = (
    height: 48.0, // 操作栏高度
    radius: 12.0, // 操作栏圆角
    bottomMargin: 60.0, // 距底部距离
    btnSize: 28.0, // 按钮图标大小
    animMs: 80, // 操作栏显示动画时长
    closeAnimMs: 80, // 操作栏隐藏动画时长
    btnGap: 40.0, // 两按钮间距
  );

  // ---- 保存提示弹窗 ----
  static const saveToast = (
    radius: 5.0, // 弹窗圆角
    horizontalPadding: 24.0, // 弹窗水平内边距
    verticalPadding: 10.0, // 弹窗垂直内边距
    bottomMargin: 112.0, // 距底部距离
    fontSize: 14.0, // 文字大小
    durationMs: 1500, // 显示时长
    animMs: 80, // 动画时长
  );

  static const pageIndicator = (
    dotSize: 6.0, // 圆点大小
    dotGap: 8.0, // 圆点间距
    activeOpacity: 0.9, // 当前页透明度
    inactiveOpacity: 0.4, // 非当前页透明度
    bottomMargin: 40.0, // 距底部距离
    fadeMs: 80, // 页码指示器消失动画时长
  );

  // ---- 图片查看器页码点透明度（image_overlay.dart 引用名）----
  static const overlayPageDot = (activeOpacity: 0.9, inactiveOpacity: 0.4);
}
