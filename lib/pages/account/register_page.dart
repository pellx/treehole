import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/api_config.dart';
import '../../services/account_display.dart';
import '../../services/api.dart';
import '../../services/phone_auth_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens_register.dart';
import '../../widgets/app_toast.dart';
import 'captcha_view.dart';
import 'sms_register_page.dart';

/// 注册 / 登录页：统一手机号入口（人机验证 → 手机号 → 验证码 → 登录或注册）。
///
/// 页面布局不变：「通过一些测试」阶段内嵌阿里云人机验证，验证通过的回调参数
/// 原样交给 startPhoneAuthV2() 开启流程，随后进入手机号页。
///
/// [changePhone] 为 true 时是「换绑手机号」：验证参数交给 startPhoneChange()，
/// 先验证旧手机号，再用返回的 nextFlow 验证新手机号。
class RegisterPage extends StatefulWidget {
  final bool changePhone;
  final int? changeUserId;

  const RegisterPage({super.key, this.changePhone = false, this.changeUserId});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  // registering | done
  String _phase = 'registering';

  /// 验证码 WebView 的重载序号：SDK 只能初始化一次，重试必须整页重载
  int _captchaEpoch = 0;

  @override
  void initState() {
    super.initState();
    // 测试模式：不加载验证码 WebView，直接用固定令牌开启流程
    if (kTestMode) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startInTestMode());
    }
  }

  /// 测试模式：跳过阿里云人机验证，用固定令牌开启流程（仅测试后端接受）
  Future<void> _startInTestMode() async {
    final flowId = await _startPhoneAuth(kTestCaptchaToken);
    if (!mounted) return;
    if (flowId == null) {
      showAppToast(
        context,
        message: ApiService.lastError ?? '测试模式：开启流程失败',
        duration: const Duration(seconds: 3),
      );
      return;
    }
    _onCaptchaVerified(flowId);
  }

  /// Stack 内相对中心偏移定位（与椭圆/插图同一套坐标系）
  Widget _offsetLayer({
    required double vOffset,
    double hOffset = 0,
    bool ignorePointer = false,
    required Widget child,
  }) {
    final layer = Align(
      alignment: Alignment.center,
      child: Transform.translate(
        offset: Offset(hOffset, vOffset),
        child: child,
      ),
    );
    return Positioned.fill(
      child: ignorePointer ? IgnorePointer(child: layer) : layer,
    );
  }

  /// 「通过一些测试」阶段：验证码回调参数原样交给 startPhoneAuthV2()，
  /// 成功返回 flow_id；失败返回 null，原因由 CaptchaView 原地展示
  Future<String?> _startPhoneAuth(String captchaVerifyParam) async {
    if (!widget.changePhone) {
      return (await PhoneAuthService.start(captchaVerifyParam))?.id;
    }
    final userId = widget.changeUserId;
    final flow = userId == null
        ? null
        : await PhoneAuthService.startPhoneChange(
            captchaVerifyParam,
            expectedUserId: userId,
          );
    if (userId == null ||
        (flow == null &&
            ApiService.lastError == PhoneAuthService.sessionInvalid)) {
      ApiService.lastError = '发起换绑的账号已变更或登录已失效，请返回后重试';
    }
    return flow?.id;
  }

  /// 人机验证通过：进入手机号页继续流程
  void _onCaptchaVerified(String flowId) {
    if (!mounted) return;
    unawaited(_openPhoneAuth(flowId));
  }

  /// 重新进行人机验证
  void _reset() {
    setState(() {
      _phase = 'registering';
      // 验证码 SDK 只能初始化一次：换 key 强制整页重载
      _captchaEpoch++;
    });
  }

  /// 手机号页（默认路由，右侧滑入子页）：发送验证码、验证并按状态收尾。
  /// 子页 pop(true) 表示登录/注册成功，本页直接退出回到进入前的页面；
  /// 取消则回到人机验证，验证码整页重载后可再次验证。
  Future<void> _openPhoneAuth(String flowId) async {
    var newRegistration = false;
    final ok = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => SmsRegisterPage(
          flowId: flowId,
          changePhone: widget.changePhone,
          changeUserId: widget.changeUserId,
          onRegistered: () => newRegistration = true,
        ),
      ),
    );
    if (!mounted) return;
    if (ok == true) {
      if (widget.changePhone) {
        // 换绑成功：登录态由唤起页面处理（退出并引导用新手机号重新登录）
        Navigator.of(context).pop(true);
        return;
      }
      await _finishSuccessfully(newRegistration: newRegistration);
      return;
    }
    setState(() => _captchaEpoch++);
  }

  /// 注册/登录的统一成功出口：把 true 返回给唤起页面，并广播账户展示变化。
  /// 新注册先展示持花形象与成功提示，停留片刻后再退出。
  Future<void> _finishSuccessfully({required bool newRegistration}) async {
    if (!mounted) return;
    notifyAccountDisplayChanged();
    setState(() => _phase = 'done');
    if (newRegistration) {
      await Future.delayed(const Duration(milliseconds: 1600));
      if (!mounted) return;
    }
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: colors.register.pageBg,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 中心 + V/HOffset → Positioned 左上角；定宽高避免 Image 无界约束崩溃
              double centerLeft(double width, double hOffset) =>
                  constraints.maxWidth / 2 - width / 2 + hOffset;
              double centerTop(double height, double vOffset) =>
                  constraints.maxHeight / 2 - height / 2 + vOffset;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // 白色椭圆 — 相对中心偏移
                  Positioned(
                    left: centerLeft(
                      RegisterDimens.ellipseWidth,
                      RegisterDimens.ellipseHOffset,
                    ),
                    top: centerTop(
                      RegisterDimens.ellipseHeight,
                      RegisterDimens.ellipseVOffset,
                    ),
                    width: RegisterDimens.ellipseWidth,
                    height: RegisterDimens.ellipseHeight,
                    child: IgnorePointer(
                      child: ClipOval(
                        child: ColoredBox(color: colors.register.ellipseBg),
                      ),
                    ),
                  ),
                  // 悬浮图片：验证阶段思考，新注册成功后持花致意
                  Positioned(
                    left: centerLeft(
                      RegisterDimens.thinkWidth,
                      RegisterDimens.thinkHOffset,
                    ),
                    top: centerTop(
                      RegisterDimens.thinkHeight,
                      RegisterDimens.thinkVOffset,
                    ),
                    width: RegisterDimens.thinkWidth,
                    height: RegisterDimens.thinkHeight,
                    child: IgnorePointer(
                      child: Image.asset(
                        _phase == 'done'
                            ? 'assets/mu/mu-login.png'
                            : 'assets/mu/mu-think.png',
                        fit: BoxFit.contain,
                        alignment: Alignment.center,
                        filterQuality: FilterQuality.medium,
                      ),
                    ),
                  ),
                  // 阶段标题：注册成功与「通过一些测试」使用完全相同的位置和样式
                  if (_phase == 'registering' || _phase == 'done')
                    _offsetLayer(
                      vOffset: RegisterDimens.phaseTitleVOffset,
                      hOffset: RegisterDimens.phaseTitleHOffset,
                      child: Text(
                        _phase == 'done' ? '注册成功' : '通过一些测试',
                        style: TextStyle(
                          fontSize: RegisterDimens.phaseTitleFontSize,
                          fontWeight: FontWeight.bold,
                          color: onSurface,
                        ),
                      ),
                    ),
                  // 验证码 WebView：统一手机号认证的第一步。回调参数原样交给
                  // startPhoneAuthV2()；透明区域同时预留拼图/滑块挑战面板的展开空间
                  if (_phase == 'registering' && !kTestMode)
                    _offsetLayer(
                      vOffset: RegisterDimens.captchaVOffset,
                      hOffset: RegisterDimens.captchaHOffset,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: RegisterDimens.captchaHPadding,
                        ),
                        child: CaptchaView(
                          // SDK 只能初始化一次：重试/返回后换 key 整页重载
                          key: ValueKey(_captchaEpoch),
                          height: RegisterDimens.captchaHeight,
                          verifyHandler: _startPhoneAuth,
                          onVerified: _onCaptchaVerified,
                        ),
                      ),
                    ),
                  if (_phase == 'registering' && kTestMode)
                    _offsetLayer(
                      vOffset: RegisterDimens.captchaVOffset,
                      hOffset: RegisterDimens.captchaHOffset,
                      child: Text(
                        '测试模式：已跳过人机验证',
                        style: TextStyle(
                          fontSize: 14,
                          color: onSurface.withValues(alpha: 0.5),
                        ),
                      ),
                    ),
                  // 右上角重新加载（相对右上角偏移）
                  if (_phase == 'registering')
                    Positioned.fill(
                      child: Align(
                        alignment: Alignment.topRight,
                        child: Transform.translate(
                          offset: Offset(
                            RegisterDimens.refreshHOffset,
                            RegisterDimens.refreshVOffset,
                          ),
                          child: IconButton(
                            icon: Icon(
                              Icons.refresh,
                              size: RegisterDimens.refreshIconSize,
                              color: onSurface.withValues(alpha: 0.35),
                            ),
                            tooltip: '重新加载',
                            onPressed: kTestMode ? _startInTestMode : _reset,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
