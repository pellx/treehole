/// 账户资料、设备绑定和切换账户共用的样式。
///
/// 与 SettingsTheme 的设置页风格保持一致，独立成文件便于单独调整。
class AccountTheme {
  AccountTheme._();

  // ── 顶部栏（与颜色模式页同款） ──
  static const bar = (
    height: 48.0, // 顶栏高度
    titleFontSize: 17.0, // 顶栏标题字号
    trailingWidth: 48.0, // 标题右侧占位宽度（平衡返回按钮）
  );

  // ── 页面整体 ──
  static const double pagePadding = 16; // ListView 四周留白
  static const page = (
    arrowSize: 21.0, // 跳转行箭头
    dividerThickness: 0.5, // 分隔线粗细
    // 每行最右侧元素距行右边缘的默认基准（跳转箭头等）
    rowRightInset: 17.0,
    copyIconRightInset: 19.0, // 复制图标距右
    dotRightInset: 22.0, // 状态圆点距右
    changeButtonRightInset: 17.0, // 更改/提交按钮距右
  );

  // ── 头像 + ID 行 ──
  static const profile = (
    avatarIdRowVPadding: 10.0, // 行上下留白
    avatarLeftInset: 15.0, // 头像距行左边缘距离
    avatarRadius: 28.0, // 头像半径
    avatarIdGap: 12.0, // 头像与 ID 间距
    idFontSize: 16.0, // ID 字号
    idButtonGap: 12.0, // ID 与按钮间距
    nameInputUnderlineWidth: 1.0, // 输入框下划线粗细
    nameInputUnderlineAlpha: 0.3, // 未聚焦下划线透明度
  );
  static const double nameInputVPadding = 6; // 编辑态输入框上下内边距
  static const int nameMaxLength = 100; // ID 最大长度

  // ── 更改/提交按钮（样式同发帖页发布按钮可点击态） ──
  static const button = (
    height: 24.0, // 按钮高度
    radius: 8.0, // 按钮圆角
    horizontalPadding: 6.0, // 按钮水平内边距
    fontSize: 14.0, // 按钮字号
    bgAlpha: 0.6, // 「更改」态背景透明度（0~1）
    textAlpha: 1.0, // 「更改」态文字透明度（0~1）
    submitBgAlpha: 1.0, // 「提交」态背景透明度
    submitTextAlpha: 1.0, // 「提交」态文字透明度
    submitSpinnerSize: 13.0, // 提交中转圈尺寸
    submitSpinnerStroke: 2.0, // 转圈线宽
  );

  // ── 错误提示 ──
  static const error = (
    fontSize: 13.0, // 错误文字字号
    bottomPadding: 8.0, // 错误文字下方间距
  );

  // ── 列表行（与设置页一致） ──
  static const item = (
    height: 60.0, // 行高
    fontSize: 16.0, // 行标签字号
  );

  // ── 用户令牌行 ──
  static const int tokenHeadChars = 4; // token 显示开头字符数
  static const int tokenTailChars = 4; // token 显示结尾字符数（中间以 ... 隐藏）
  static const token = (
    valueFontSize: 14.0, // token 文本字号
    valueAlpha: 0.6, // token 文本透明度
    copyIconSize: 14.0, // 复制图标大小
    copyIconGap: 12.0, // token 与图标间距
    copyIconAlpha: 0.8, // 复制图标透明度
  );

  // ── 更改令牌行 ──
  static const rename = (
    lastChangedFontSize: 13.0, // 上次更改时间字号
    lastChangedAlpha: 0.5, // 时间文本透明度
    changeableDotSize: 10.0, // 可更改状态圆点直径
    changeableDotGap: 12.0, // 时间与圆点间距
  );

  // ── 更改令牌确认弹窗 ──
  static const dialog = (
    radius: 12.0, // 弹窗圆角
    messageFontSize: 16.0, // 正文字号
    messageLineHeight: 1.5, // 正文行高
    actionHeight: 36.0, // 按钮高度
    actionRadius: 8.0, // 按钮圆角
    cancelTextAlpha: 0.6, // 取消文字透明度
  );
  static const double dialogPadding = 24; // 弹窗内边距
  static const double dialogActionsTopGap = 20; // 正文与按钮间距
  static const double dialogActionGap = 20; // 取消/确认间距
  static const double dialogActionHPadding = 10; // 按钮水平内边距
  static const double dialogActionFontSize = 15; // 按钮字号

  // ── 设备绑定卡片 ──
  static const deviceCard = (
    radius: 12.0, // 卡片圆角
    gap: 18.0, // 卡片间距
    borderWidth: 0.5, // 边框粗细
    titleSize: 16.0, // 显示名称字号
    metaSize: 13.0, // 参数字号
    metaAlpha: 0.65, // 参数文字透明度
    metaGap: 6.0, // 参数行间距
    iconSize: 22.0, // 左侧设备图标
    iconTopInset: 8.0, // 设备图标竖直偏移（负值向上）
    renameGap: -3.0, // 名称与改名图标间距（负值向左）
    renameSize: 17.0, // 改名笔图标大小
    renameAlpha: 0.55, // 改名笔图标透明度
    deleteSize: 21.0, // 删除垃圾桶图标大小
    deleteTopInset: -4.0, // 删除按钮距最上端（负值向上）
    unbindTimeSize: 12.0, // 解绑预计时间字号
    unbindTimeAlpha: 0.5, // 解绑预计时间透明度
    unbindTimeGap: 6.0, // 时间与删除/取消按钮间距
    cancelFontSize: 13.0, // 「取消」文字字号
    primaryCancelAlpha: 0.35, // 取消态星标透明度
    primaryReadonlyAlpha: 0.55, // 非本机主设备星标
    // 与帖子收藏菜单图标接近的尺寸
    primaryStarSize: 18.0,
    primaryTipFontSize: 12.0, // 迁移生效提示字号
    primaryTipAlpha: 0.5,
    primaryTipBottom: 12.0,
  );
  static const double deviceCardPadding = 13; // 卡片内边距
  static const double deviceCardMetaColGap = 0; // 同一行两参数间距
  static const double deviceCardTitleBottom = 6; // 设备名到参数间距
  static const double deviceCardMetaLeftInset = 10; // 参数相对卡片内容左侧间距
  static const double deviceCardIconGap = 5; // 图标与文字间距

  // ── 账户切换卡片 ──
  static const accountCard = (
    currentDotSize: 10.0, // 当前账户绿点直径
    currentDotRight: 10.0, // 绿点距卡片右
    currentDotBottom: 10.0, // 绿点距卡片底
    // 切号冷却中非当前账户卡片透明度
    disabledOpacity: 0.45,
  );
  static const switchLock = (
    tipFontSize: 12.0,
    tipAlpha: 0.45,
    tipBottom: 20.0,
    tipHPadding: 24.0,
    tipLineHeight: 1.4,
  );
}
