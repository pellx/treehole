class LayoutTheme {
  const LayoutTheme._();

  // ---- 间距 ----
  static const spacing = (
    xs: 2.0,
    paddingXs: 2.0,
    paddingSm: 4.0,
    paddingMd: 8.0,
    paddingLg: 4.0,
    paddingXl: 24.0,
  );

  // ---- 列表 ----
  static const list = (
    paddingLeft: 12.0,
    paddingTop: 24.0,
    paddingRight: 12.0,
    paddingBottom: 40.0,
  );

  // ---- 加载动画 ----
  static const loading = (
    gifSize: 40.0,
    refreshIndicatorDisplacement: 2.0, // 下拉位移（0=不推内容）
  );
  static const double loadingGifThumbSize = 24;

  // ---- 抽屉 ----
  static const drawer = (
    edgeDragWidth: 50.0, // 左滑唤出抽屉灵敏度
    animMs: 300, // 抽屉动画时长(ms)
    avatarSize: 56.0, // 抽屉头像大小
    headerPaddingLeft: 16.0, // 头部左间距
    headerPaddingRight: 16.0, // 头部右间距
    headerPaddingTop: 50.0, // 头部上间距
    headerPaddingBottom: 20.0, // 头部下间距
    avatarTextGap: 12.0, // 头像与名字间距
    nameFontSize: 16.0, // 名字字号
  );
}
