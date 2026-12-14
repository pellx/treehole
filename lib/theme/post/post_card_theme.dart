class PostCardTheme {
  const PostCardTheme._();

  // ---- 帖子卡片 ----
  static const double cardHPadding = 7;
  static const card = (
    contentLeft: 7.0,
    imageTop: 2.0,
    imageBottom: 7.0,
    bodySpacing: 2.0,
    marginBottom: 28.0,
    leftMargin: 22.0,
    borderRadius: 8.0,
    borderWidth: 1.7,
    borderOpacity: 0.18, // 卡片边框透明度
  );

  // ---- 标题区域 ----
  static const title = (verticalPadding: 3.0, idTitleGap: 8.0);

  // ---- 装饰引号 ----
  static const quote = (
    top: -20.0,
    left: -22.0,
    bottom: -10.0,
    right: -21.0,
    opacity: 0.4,
  );

  // ---- 帖子 ID ----
  static const id = (
    right: -32.0,
    top: -2.0,
    opacity: 0.36,
    imageHeight: 32.0,
    imageOverlap: 15.0,
    digitWidth: 23.0,
    vertical: true,
    gradientStopTop: 0.0,
    gradientStopMid: 0.5,
    gradientStopBottom: 1.0,
  );

  // ---- 文字 ----
  static const text = (
    contentLineHeight: 1.5,
    fontSizeQuote: 57.0,
    fontSizeId: 40.0,
    fontSizeTitle: 18.0,
    fontSizeAt: 15.0,
    fontSizeContent: 15.0,
    fontSizeAuthor: 18.0,
    titleAuthorMaxWidth: 282.0,
    authorAtGap: 3.0,
    fontSizeSmall: 14.0,
    contentMaxLength: 256,
  );

  // ---- 缩略图 ----
  static const thumbnails = (
    singleImageMaxArea: 40000.0,
    singleImageMinRatio: 0.25,
    singleImageMaxRatio: 4.0,
    gridImageSize: 92.0,
    thumbnailGap: 4.0,
  );

  // ---- 展开/收起按钮 ----
  static const expand = (
    btnDotsGap: 2.0,
    remainGap: 4.0, // 展开按钮与 +N 间距
    iconSize: 27.0,
    iconCornerRadius: 3.0,
    iconAnimMs: 0,
    iconTop: -4.0,
    iconGrayAlpha: 0.13,
  );

  // ---- 两个点按钮（操作菜单触发器）----
  static const double dotsBtnWidth = 26;
  static const dots = (
    btnHeight: 15.0,
    btnRadius: 4.0,
    btnBorderWidth: 0.5,
    fontSize: 18.0,
    gap: -20.0,
    topPadding: -5.2,
    leftPadding: 5.0,
    rightPadding: 5.0,
    bgOpacity: 0.09,
    positionedTop: 2.0,
    hitWidth: 48.0,
    hitWidthWithExpand: 33.0,
    hitRight: -4.0, // 向右略入卡片内边距
    hitTop: 0.0,
  );
  static const double dotsPositionedRight = 1;
  // 两点按钮放大点击区（宽度48/有展开按钮时收窄为33，避免压住展开图标）
  static const double dotsHitHeight = 24; // 日期行高度需不低于此值，超出部分下方延伸

  // ---- 评论图标按钮（在两点按钮左侧，用于唤出回复栏）----
  static const commentIcon = (
    size: 16.0, // V 形图标大小
    width: 26.0, // 容器宽度（与两点按钮一致）
    height: 15.0, // 容器高度（与两点按钮一致）
    hitWidth: 34.0, // 透明点击区宽度
  );
  static const double commentIconGap = 8; // 与两点按钮间距
  static const double commentIconRight =
      dotsPositionedRight + dotsBtnWidth + commentIconGap;
  static const double commentIconHitHeight = dotsHitHeight;
  static const double commentIconHitRight = commentIconRight; // 右对齐，避免侵入 .. 点击区

  // ---- 操作浮层（从两点按钮上方弹出）----
  static const actionMenu = (
    btnWidth: 50.0, // 操作图标容器宽度
    btnHeight: 30.0, // 操作图标容器高度
    btnGap: 4.0, // 图标间距
    btnRadius: 4.0, // 图标圆角
    iconSize: 18.0, // 图标大小（宽=高）
    iconSizeFavorite: 14.0, // 收藏图标
    iconSizeComment: 15.0, // 评论图标
    iconSizeReport: 16.0, // 举报图标
    boxHeight: 24.0, // 方框高度
    boxTopOffset: -1.0, // 方框顶部相对按钮顶部偏移
    boxRightOffset: -28.0, // 方框右边缘相对按钮右边缘偏移
    shadowBlur: 6.0, // 阴影模糊半径
    shadowOpacity: 1.0, // 阴影透明度
    shadowOffsetY: 2.0, // 阴影Y偏移
  );

  // ---- 时间行 ----
  static const dateRow = (
    topSpacing: 2.0,
    bottomSpacing: 0.0, // 已并入日期行高度，减少额外空隙
  );

  // ---- 回复 ----
  static const comment = (
    bgOpacity: 0.09, // 回复区域背景透明度
    fontSize: 14.0, // 回复内容字号
    dateFontSize: 14.0, // 回复日期字号
    authorFontSize: 14.0, // 回复署名字号
    maxLines: 1000, // 回复内容最大行数
    maxShown: 3, // 折叠时最多显示条数
    step: 3, // 每次点击 + 增加的条数
    lineHeight: 1.4, // 回复内容行高
    verticalPadding: 0.0, // 回复条间距
    dateWidth: 46.0, // 日期列宽
    dateRightMargin: 0.0, // 日期右侧间距
    authorWidth: 52.0, // 署名列宽
    sectionTopPadding: 2.0, // 回复区域内顶部间距
    dateLineTopOffset: 9.0, // 日期分隔横线竖直偏移
    sectionMarginTop: 0.0, // 回复区域距上方日期行间距
    bgRadius: 4.0, // 回复区域背景圆角
    btnSize: 18.0, // +/- 按钮大小
    btnHitHeight: 24.0, // 按钮 18 + 上方 4 + 下方 2
    btnGap: 2.0, // +/- 按钮间距
    remainFontSize: 12.0, // 剩余回复数字号
    remainTopOffset: 0.0, // 剩余回复数竖直偏移
    remainBtnGap: 6.0, // +N 与 [-] 间距
    scrollBottomOffset: 63.0, // 有评论时，滚动定位评论区底部距视口底部偏移
    dateRowScrollBottomOffset: 56.0, // 无评论时，滚动定位日期行底部距视口底部偏移
  );

  // ---- 评论输入栏 ----
  static const commentInput = (
    height: 40.0, // 输入栏最小高度
    maxHeight: 120.0, // 输入栏最大高度（超出后滚动）
    radius: 8.0, // 输入框圆角
    paddingH: 12.0, // 输入框水平内边距
    fontSize: 14.0, // 输入字号
    authorBtnSize: 35.0, // 署名按钮宽高
    authorBtnRadius: 8.0, // 署名按钮圆角
    authorBtnBorderWidth: 1.8, // 署名按钮描边
    authorBtnIconSize: 20.0, // 署名按钮图标大小
    btnGap: 8.0, // 输入框与按钮间距
    sectionMarginTop: 8.0, // 输入栏距上方间距
    sectionMarginBottom: 8.0, // 输入栏距下方评论区间距
    authorHintOffset: 16.0, // 署名提示距输入栏高度
  );
  static const int commentInputAuthorHintMs = 1500; // 署名提示显示时长(ms)
}
