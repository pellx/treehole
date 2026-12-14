/// 注册页尺寸、间距、字号、弧度、动画参数
///
/// 竖直定位一律为相对 Stack 垂直中心的 `*VOffset`（负值向上），
/// 水平为 `*HOffset`（负值向左）。Stack `clipBehavior: Clip.none`。
/// 修改后需检查亮色/暗色模式下各阶段显示效果。
class RegisterTheme {
  const RegisterTheme._();

  // ── 页面内容 ──
  static const phaseTitle = (
    // 阶段标题相对垂直中心
    vOffset: -22.0,
    hOffset: 0.0,
    fontSize: 22.0,
  );

  // ── 白色椭圆背景 ──
  static const ellipse = (
    width: 1100.0,
    height: 1000.0,
    vOffset: -580.0,
    hOffset: 0.0,
  );

  // ── 注册页图片 — think（加载中/验证中；宽高为 max，框内等比缩放）──
  static const think = (
    width: 270.0,
    height: 1000.0,
    vOffset: -137.0,
    hOffset: 10.0,
  );

  // ── 注册页图片 — true（可以注册）──
  static const success = (
    width: 270.0,
    height: 1000.0,
    vOffset: -137.0,
    hOffset: 6.0,
  );

  // ── 注册页图片 — flase（已注册）──
  static const failure = (
    width: 270.0,
    height: 1000.0,
    vOffset: -137.0,
    hOffset: 15.0,
  );

  // ── 错误提示 ──
  static const error = (fontSize: 15.0, alpha: 0.7, retryGap: 24.0);

  // ── 已注册提示 ──
  static const registered = (
    vOffset: 21.0,
    hOffset: 0.0,
    fontSize: 16.0,
    alpha: 0.8,
    lineHeight: 1.6,
  );

  // ── 已注册 — 登录按钮 ──
  static const loginButton = (
    width: 88.0,
    height: 37.0,
    paddingH: 0.0,
    paddingV: 0.0,
    vOffset: 72.5,
    hOffset: -60.0,
    radius: 15.0,
    borderWidth: 3.0,
    fontSize: 19.0,
    letterSpacing: 0.0,
  );

  // ── 已注册 — 联系我们按钮 ──
  static const contactButton = (
    width: 110.0,
    height: 37.8,
    paddingH: 0.0,
    paddingV: 0.0,
    vOffset: 72.8,
    hOffset: 50.0,
    radius: 16.0,
    borderWidth: 3.0,
    fontSize: 19.0,
    letterSpacing: 0.0,
  );

  // ── 注册按钮（相对垂直中心；0 约等于原距顶 380）──
  static const button = (
    height: 40.0,
    width: 100.0,
    vOffset: 30.0,
    hOffset: 0.0,
    radius: 13.0,
    borderWidth: 3.0,
    fontSize: 19.0,
    letterSpacing: 6.0,
  );

  // ── 验证步骤行（registering 阶段）──
  static const step = (
    vOffset: 30.0,
    hOffset: 0.0,
    gap: 12.0, // 两行步骤间距
    iconSize: 16.0,
    iconGap: 10.0, // 图标和文字间距
    fontSize: 13.0,
    loadingStrokeWidth: 2.0,
    pendingAlpha: 0.4,
    defaultAlpha: 0.6,
    errorGap: 16.0, // 步骤区和错误信息间距
  );

  // ── 验证码嵌入视图（registering 阶段显示；此前隐藏预渲染）──
  // 高度 320：拼图/滑块二次挑战面板会在验证条下方展开，需预留空间；
  // 一点即过形态仅条高约 40，多余部分透明不可见。
  // VOffset 154 使 320 高视图的顶部与原 72 高视图一致（中心-6），
  // 验证条视觉位置不变
  static const captcha = (
    vOffset: 154.0,
    hOffset: 0.0,
    height: 320.0,
    // 验证条 SDK 固定 320 宽，内边距须保证容器 ≥ 320（屏宽 - 2×20）
    horizontalPadding: 20.0,
  );

  // ── 注册页图片 — flower（输入用户名）──
  static const flower = (
    width: 270.0,
    height: 1000.0,
    vOffset: -140.0,
    hOffset: 6.0,
  );

  // ── 注册页图片 — login（登录令牌输入）──
  static const loginImage = (
    width: 270.0,
    height: 1000.0,
    vOffset: -137.0,
    hOffset: 6.0,
  );

  // ── 取名阶段（naming）──
  static const naming = (
    inputVOffset: 25.0,
    inputHOffset: 0.0,
    inputHeight: 20.0,
    inputWidth: 200.0,
    inputFontSize: 14.0,
    hintFontSize: 14.0,
    hintAlpha: 0.3,
    inputPaddingH: 0.0,
    inputPaddingV: 10.0,
    buttonGap: 6.0,
  );

  static const namingConfirm = (
    width: 50.0,
    height: 27.0,
    paddingH: 0.0,
    paddingV: 0.0,
    radius: 11.0,
    borderWidth: 2.0,
    fontSize: 16.0,
    letterSpacing: 0.0,
  );

  static const namingAction = (
    buttonConfirmSize: 20.0,
    buttonStrokeWidth: 2.0,
    errorGap: 12.0,
  );

  // ── 登录阶段（login）──
  static const login = (
    buttonGap: 10.0,
    inputVOffset: 50.0,
    inputHOffset: 0.0,
    // 注册流程进入 login 时的令牌输入栏高度
    inputHeight: 20.0,
    // 用户侧（切换账户「登录用户」）唤出的令牌输入栏高度
    fromUserInputHeight: 20.0,
    inputWidth: 200.0,
    inputFontSize: 17.0,
    hintFontSize: 17.0,
    hintAlpha: 0.3,
    inputPaddingH: 0.0,
    inputPaddingV: 10.0,
  );

  static const loginMasked = (
    // 粘贴后掩码令牌（首末四位）字号
    fontSize: 17.0,
    // 掩码令牌透明度
    alpha: 0.6,
    // 掩码令牌相对输入框水平偏移（负值向左）
    hOffset: 0.0,
    // 掩码令牌相对输入框竖直偏移（负值向上）
    vOffset: -4.0,
  );

  static const loginConfirm = (
    width: 50.0,
    height: 27.0,
    paddingH: 0.0,
    paddingV: 0.0,
    radius: 11.0,
    borderWidth: 2.0,
    fontSize: 16.0,
    letterSpacing: 0.0,
  );

  static const loginAction = (
    buttonConfirmSize: 20.0,
    buttonStrokeWidth: 2.0,
    errorGap: 12.0,
    errorAreaHeight: 20.0,
  );

  static const loginRecover = (
    gap: 2.0, // 输入框和"找回用户"间距（保留）
    fontSize: 12.0,
    // 「找回用户」相对垂直中心
    vOffset: 44.0,
    hOffset: 0.0,
    hitPaddingH: 12.0,
    hitPaddingV: 8.0,
  );

  // ── 右上角重新加载（相对右上角）──
  static const refresh = (hOffset: -8.0, vOffset: 4.0, iconSize: 22.0);

  // ── 账户切换「登录用户」输入栏下方提示 ──
  static const loginTransferTip = (
    gap: 0.0,
    horizontalPadding: 12.0,
    fontSize: 12.0,
    alpha: 0.45,
    lineHeight: 1.5,
  );

  // ── 已注册阶段（register_page registered：两个继续路径按钮同一行 + 下一行小字）──
  static const deviceRegisteredButton = (
    width: 110.0,
    height: 35.0,
    vOffset: 22.0,
    hOffset: 0.0,
    gap: 12.0,
    paddingH: 8.0,
    paddingV: 0.0,
    radius: 13.0,
    borderWidth: 3.0,
    fontSize: 16.0,
    letterSpacing: 1.0,
  );
  static const deviceRegisteredHint = (
    vOffset: 63.0,
    hOffset: 0.0,
    fontSize: 12.0,
    alpha: 0.45,
  );

  static const double contentHPadding = 40.0;
}
