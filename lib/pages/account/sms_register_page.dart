import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

import '../../config/api_config.dart';
import '../../services/api.dart';
import '../../services/phone_auth_service.dart';
import '../../services/session_service.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_dimens_sms.dart';
import '../../widgets/sms_primary_button.dart';
import '../../widgets/user_avatar.dart';
import 'captcha_prompt.dart';

/// 注册/登录页（官方「手机号登录」样式，系统默认路由推入）。
///
/// 短信认证 v2（/user/phone-auth/v2）的主体页面。人机验证已由上一页完成
/// 并拿到 [flowId]，本页从手机号开始：
///   1. 输入手机号点「发送验证码」→ sendPhoneAuthV2Code
///   2. 输入验证码点「验证并登录」→ verifyPhoneAuthV2Code，按返回状态收尾：
///      authenticated         会话已签发 → 保存账号的 Session 与续期令牌
///      registration_required 出现昵称输入 → registerPhoneAuthV2；
///                            canBind 时另给「绑定原账号」→ claimPhoneAuthV2
/// 成功后 pop(true)，由上一页收尾退出。
///
/// [changePhone] 为 true 时是换绑手机号：先验证旧手机号，再用返回的
/// nextFlow 验证新手机号；成功后 pop(true)，由唤起页引导重新登录。
///
/// 样式集中在 SmsDimens（形状）与 SmsPageColors（颜色，亮/暗成对）。
class SmsRegisterPage extends StatefulWidget {
  /// startPhoneAuthV2() / startPhoneChange() 返回的流程 ID（人机验证已完成）。
  /// 为空时本页在发送验证码前先弹出人机验证开启流程。
  final String? flowId;

  /// 换绑手机号流程
  final bool changePhone;
  final int? changeUserId;

  /// 新账号注册完成时回调；登录、绑定原账号与换绑不触发
  final VoidCallback? onRegistered;
  final Future<String?> Function(BuildContext) requestCaptcha;

  const SmsRegisterPage({
    super.key,
    this.flowId,
    this.changePhone = false,
    this.changeUserId,
    this.onRegistered,
    this.requestCaptcha = showCaptchaPrompt,
  });

  @override
  State<SmsRegisterPage> createState() => _SmsRegisterPageState();
}

class _SmsRegisterPageState extends State<SmsRegisterPage>
    with WidgetsBindingObserver {
  final _phoneController = TextEditingController();
  final _phoneFocusNode = FocusNode();
  final _codeController = TextEditingController();
  final _nameController = TextEditingController();
  final _nameFocusNode = FocusNode();
  final _codeFocusNode = FocusNode();

  bool _sending = false;
  bool _submitting = false;
  bool _codeSent = false;

  /// 发送验证码时后端确定的手机号场景：login / register / bind
  String? _sentScene;
  int _cooldown = 0;
  Timer? _cooldownTimer;
  String? _error;

  /// 当前流程 ID；流程过期/状态变化后经人机验证重新开启
  String? _flowId;

  String get _flow => _flowId!;

  /// 短信验证后的下一步：null 尚未验证 | register 需注册（可绑定原账号）
  String? _next;

  /// registrationRequired 且本机旧账号凭据有效：可把手机号绑到原账号
  bool _canBind = false;

  /// 服务端确认可绑定的本机原账号昵称
  String? _savedAccountName;

  /// 可绑定原账号时，是否仍要注册新账号（点下方小字才切换）
  bool _registerMode = false;

  /// 可绑定原账号时默认优先绑定，注册新账号退为底部小字入口
  bool get _bindFirst => _needsName && _canBind && !_registerMode;

  /// 原账号卡片：ID / 头像 / 创建日期
  int? _savedUserId;
  String? _savedAvatarUrl;
  DateTime? _savedCreatedAt;

  /// 换绑流程的阶段：old 验证旧手机号 | new 验证新手机号
  String _changeStep = 'old';

  bool get _changingNewPhone => widget.changePhone && _changeStep == 'new';

  bool _isValidPhone(String phone) => RegExp(r'^\d{11}$').hasMatch(phone);

  /// 注册场景需要昵称：发送验证码后即展示，不必等到验证码验证通过
  bool get _needsName =>
      !widget.changePhone &&
      (_next == 'register' || (_next == null && _sentScene == 'register'));

  /// 发送验证码后立即区分注册与登录；旧后端未返回 scene 时保留联合标题
  String get _title {
    if (widget.changePhone) return '换绑手机号';
    return switch (_sentScene) {
      'register' => '注册',
      'login' => '登录',
      _ => '注册/登录',
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _flowId = widget.flowId;
    _phoneController.addListener(() => _onTextChanged());
    _codeController.addListener(() => _onTextChanged());
    _nameController.addListener(() => _onTextChanged());
    _phoneFocusNode.addListener(_scrollFocusedFieldIntoView);
    _codeFocusNode.addListener(_scrollFocusedFieldIntoView);
    _nameFocusNode.addListener(_scrollFocusedFieldIntoView);
    // 转场动画结束后再唤起键盘，避免转场与键盘动画打架
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 350));
      if (mounted) _phoneFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cooldownTimer?.cancel();
    _phoneController.dispose();
    _phoneFocusNode.dispose();
    _codeController.dispose();
    _nameController.dispose();
    _nameFocusNode.dispose();
    _codeFocusNode.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  /// 焦点变化或键盘尺寸变化后，把当前输入框滚动到可见区域。
  /// 底部固定入口不参与位移。
  @override
  void didChangeMetrics() {
    _scrollFocusedFieldIntoView();
  }

  void _scrollFocusedFieldIntoView() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final node = _phoneFocusNode.hasFocus
          ? _phoneFocusNode
          : _codeFocusNode.hasFocus
          ? _codeFocusNode
          : _nameFocusNode.hasFocus
          ? _nameFocusNode
          : null;
      final fieldContext = node?.context;
      if (fieldContext == null) return;
      Scrollable.ensureVisible(
        fieldContext,
        alignment: 0.35,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    });
  }

  /// 主按钮：未发送时发送验证码；已发送后按短信验证结果收尾
  Future<void> _onPrimary() async {
    if (!_codeSent) {
      await _sendCode();
      if (_codeSent && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _codeFocusNode.requestFocus();
        });
      }
      return;
    }
    switch (_next) {
      case 'register':
        await _finishRegistration();
      default:
        await _verify();
    }
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _cooldown <= 1) {
        timer.cancel();
        if (mounted) setState(() => _cooldown = 0);
        return;
      }
      setState(() => _cooldown -= 1);
    });
  }

  /// 流程已过期或阶段不匹配：须重新完成人机验证并开启新流程
  bool _isFlowLost(String? error) =>
      error == PhoneAuthService.flowExpired ||
      error == PhoneAuthService.stateChanged;

  /// 弹出人机验证并开启新流程（登录或换绑），成功后换成新流程
  Future<bool> _restartFlow() async {
    final userId = widget.changeUserId;
    if (widget.changePhone && userId == null) {
      ApiService.lastError = PhoneAuthService.sessionInvalid;
      return false;
    }
    ApiService.lastError = null;
    final captcha = kTestMode
        ? kTestCaptchaToken
        : await widget.requestCaptcha(context);
    if (captcha == null || !mounted) return false;
    final flow = widget.changePhone
        ? await PhoneAuthService.startPhoneChange(
            captcha,
            expectedUserId: userId,
          )
        : await PhoneAuthService.start(captcha);
    if (flow == null || !mounted) return false;
    setState(() {
      _flowId = flow.id;
      if (widget.changePhone) {
        if (_changeStep == 'new') _phoneController.clear();
        _changeStep = 'old';
      }
    });
    return true;
  }

  /// 流程失效后回到「输入手机号」并提示重新发送验证码
  Future<void> _resetAfterFlowLost() async {
    final restarted = await _restartFlow();
    if (!mounted) return;
    final accountUnavailable =
        widget.changePhone &&
        ApiService.lastError == PhoneAuthService.sessionInvalid;
    setState(() {
      _codeSent = false;
      _sentScene = null;
      _next = null;
      _canBind = false;
      _registerMode = false;
      _savedAccountName = null;
      _savedUserId = null;
      _savedAvatarUrl = null;
      _savedCreatedAt = null;
      _codeController.clear();
      _cooldownTimer?.cancel();
      _cooldown = 0;
      if (!restarted) {
        _flowId = null;
        if (widget.changePhone && _changeStep == 'new') {
          _phoneController.clear();
          _changeStep = 'old';
        }
      }
      _error = accountUnavailable
          ? _changeAccountError
          : restarted
          ? '验证流程已过期，请重新发送验证码'
          : '验证流程已过期，请返回上一页重新验证';
    });
  }

  Future<void> _sendCode() async {
    final phone = _phoneController.text.trim();
    if (!_isValidPhone(phone) || _sending || _submitting || _cooldown > 0) {
      return;
    }

    setState(() => _sending = true);
    try {
      // 尚未开启流程（未传入 flowId）：先完成人机验证
      if (_flowId == null && !await _restartFlow()) {
        if (mounted) {
          setState(
            () => _error = ApiService.lastError == null
                ? '请先完成人机验证'
                : _mapSendError(ApiService.lastError),
          );
        }
        return;
      }
      if (!mounted || _phoneController.text.trim() != phone) return;
      final result = await PhoneAuthService.sendCode(_flow, phone);
      if (!mounted) return;
      if (result == null) {
        if (_isFlowLost(ApiService.lastError)) {
          await _resetAfterFlowLost();
        } else {
          setState(() => _error = _mapSendError(ApiService.lastError));
        }
        return;
      }
      final cooldown = result.cooldownSeconds;
      _startCooldown(cooldown);
      if (!result.sent) {
        setState(() {
          if (result.canVerify) {
            _codeSent = true;
            _error = null;
          } else {
            _error = '短信已发送，请 $cooldown 秒后重试';
          }
        });
        return;
      }
      final scene = result.scene;
      setState(() {
        _error = null;
        _codeSent = true;
        _sentScene = scene;
        _codeController.clear();
        _next = null;
        _canBind = false;
        _registerMode = false;
        _savedAccountName = null;
        _savedUserId = null;
        _savedAvatarUrl = null;
        _savedCreatedAt = null;
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _changeEnteredPhone() {
    if (_sending || _submitting) return;
    _cooldownTimer?.cancel();
    setState(() {
      // 换绑新号使用同一 nextFlow，保留仍有效的旧号验证。
      if (!_changingNewPhone) _flowId = null;
      _codeSent = false;
      _sentScene = null;
      _next = null;
      _canBind = false;
      _registerMode = false;
      _cooldown = 0;
      _error = null;
      _codeController.clear();
      _nameController.clear();
      _phoneController.clear();
    });
    _phoneFocusNode.requestFocus();
  }

  Future<void> _verify() async {
    final phone = _phoneController.text.trim();
    final code = _codeController.text.trim();
    if (!_isValidPhone(phone) || code.isEmpty || _sending || _submitting) {
      return;
    }

    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });

    Future<bool> submit() async {
      final result = await PhoneAuthService.verifyCode(
        flowId: _flow,
        code: code,
        withLegacyProof: !widget.changePhone,
      );
      if (!mounted) return false;
      if (result == null) {
        final error = ApiService.lastError;
        if (_isFlowLost(error)) return true;
        setState(() => _error = _mapVerifyError(error));
        return false;
      }

      if (widget.changePhone) {
        await _continuePhoneChange(result);
        return false;
      }

      switch (result.status) {
        case 'authenticated':
          final session = result.session;
          if (session == null) {
            setState(() => _error = '登录失败，请重试');
            return false;
          }
          await _complete(session);
        case 'registration_required':
          setState(() {
            _next = 'register';
            _sentScene = 'register';
            _canBind = result.canBind;
            _registerMode = false;
            _savedAccountName = result.savedDisplayName;
            _savedUserId = result.savedUserId;
            _savedAvatarUrl = result.savedAvatarUrl;
            _savedCreatedAt = result.savedCreatedAt;
          });
        default:
          setState(() => _error = '登录失败：${result.status}');
      }
      return false;
    }

    try {
      final flowLost = widget.changePhone
          ? await submit()
          : await SessionService.instance.runPhoneSignIn(submit);
      if (flowLost && mounted) await _resetAfterFlowLost();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 换绑：旧手机号验证通过后换成 nextFlow，继续验证新手机号；
  /// 新手机号验证通过后服务端已注销全部登录，回到唤起页重新登录。
  Future<void> _continuePhoneChange(TreeholePhoneAuthV2Result result) async {
    switch (result.status) {
      case 'new_phone_required':
        final next = result.nextFlow;
        if (next == null) {
          setState(() => _error = '换绑失败，请重试');
          return;
        }
        setState(() {
          _flowId = next.id;
          _changeStep = 'new';
          _codeSent = false;
          _sentScene = null;
          _cooldownTimer?.cancel();
          _cooldown = 0;
          _codeController.clear();
          _phoneController.clear();
          _error = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _phoneFocusNode.requestFocus();
        });
      case 'phone_changed':
        if (!mounted) return;
        Navigator.of(context).pop(true);
      default:
        setState(() => _error = '换绑失败：${result.status}');
    }
  }

  /// registrationRequired：填写昵称注册新账号
  Future<void> _finishRegistration() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;
    await _finishSignIn(
      () => PhoneAuthService.register(_flow, name),
      _mapRegisterError,
      displayName: name,
    );
  }

  /// registrationRequired + canBind：把已验证手机号绑到本机原账号，
  /// 保留原账号的 user_id、帖子和私信
  Future<void> _finishClaim() => _finishSignIn(
    () => PhoneAuthService.claim(_flow),
    _mapClaimError,
    claimedLegacy: true,
  );

  Future<void> _finishSignIn(
    Future<TreeholePhoneSession?> Function() request,
    String Function(String?) mapError, {
    bool claimedLegacy = false,
    String? displayName,
  }) async {
    if (_submitting) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final flowLost = await SessionService.instance.runPhoneSignIn(() async {
        final session = await request();
        if (!mounted) return false;
        if (session == null) {
          final error = ApiService.lastError;
          if (_isFlowLost(error)) return true;
          setState(() => _error = mapError(error));
          return false;
        }
        await _complete(
          session,
          claimedLegacy: claimedLegacy,
          displayName: displayName,
        );
        return false;
      });
      if (flowLost && mounted) await _resetAfterFlowLost();
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  /// 会话已签发：保存账号的 Session 与续期令牌，接上实时连接后返回上一页
  Future<void> _complete(
    TreeholePhoneSession session, {
    bool claimedLegacy = false,
    String? displayName,
  }) async {
    await SessionService.instance.adoptPhoneSession(
      session,
      claimedLegacy: claimedLegacy,
      displayName: displayName,
    );
    if (!mounted) return;
    if (displayName != null && displayName.isNotEmpty) {
      widget.onRegistered?.call();
    }
    Navigator.of(context).pop(true);
  }

  static const _changeAccountError = '发起换绑的账号已变更或登录已失效，请返回后重试';

  String _mapSendError(String? raw) {
    return switch (raw) {
      PhoneAuthService.sessionInvalid when widget.changePhone =>
        _changeAccountError,
      'SMS_DAILY_LIMIT_EXCEEDED' => '该手机号今日发送次数已达上限',
      'SMS_IP_RATE_LIMIT_EXCEEDED' => '发送过于频繁，请稍后再试',
      'SMS_SEND_FAILED' => '短信发送失败，请稍后再试',
      'CAPTCHA_REQUIRED' => '请先完成人机验证',
      'CAPTCHA_INVALID' => '人机验证失败，请重试',
      null || '' => '发送失败',
      final code => '发送失败：$code',
    };
  }

  String _mapVerifyError(String? raw) {
    return switch (raw) {
      'SMS_CODE_INVALID' => '验证码错误',
      'SMS_VERIFICATION_UNAVAILABLE' => '短信验证暂不可用，请稍后重试',
      'PHONE_TAKEN' => '该手机号已绑定其他账号',
      'SMS_CODE_EXPIRED' => '验证码已过期，请重新获取',
      'SMS_CODE_ATTEMPTS_EXCEEDED' => '验证码错误次数过多，请重新获取',
      'CAPTCHA_REQUIRED' => '请完成人机验证',
      'CAPTCHA_INVALID' => '人机验证失败，请重试',
      null || '' => '登录失败',
      final code => '登录失败：$code',
    };
  }

  String _mapRegisterError(String? raw) {
    return switch (raw) {
      'NAME_TAKEN' => '用户名被占用',
      'NAME_REQUIRED' || 'NAME_EMPTY' => '名字不能为空',
      'ACCOUNT_ALREADY_EXISTS' || 'PHONE_TAKEN' => '该手机号已绑定其他账号',
      null || '' => '注册失败',
      final code => '注册失败：$code',
    };
  }

  String _mapClaimError(String? raw) {
    return switch (raw) {
      'SAVED_ACCOUNT_PROOF_REQUIRED' => '本机原账号凭据已失效，无法绑定',
      'ACCOUNT_ALREADY_EXISTS' || 'PHONE_TAKEN' => '该手机号已绑定其他账号',
      'CAPTCHA_REQUIRED' => '请完成人机验证',
      'CAPTCHA_INVALID' => '人机验证失败，请重试',
      null || '' => '绑定失败',
      final code => '绑定失败：$code',
    };
  }

  /// 按短信验证后的状态显示的副标题
  String get _subtitle {
    if (widget.changePhone) {
      return _changeStep == 'old' ? '请先验证当前绑定的手机号' : '旧手机号已验证，请验证要换绑的新手机号';
    }
    switch (_next) {
      case 'register':
        if (!_canBind) return '该手机号未注册，请输入验证码并设置昵称完成注册';
        return '$_bindSubtitleLead绑定会保留原账号的帖子和私信。';
      default:
        if (_codeSent && _sentScene == 'register') {
          return '该手机号未注册，请输入验证码并设置昵称完成注册';
        }
        if (_codeSent && _sentScene == 'login') {
          return '该手机号已注册，请输入验证码登录';
        }
        return _codeSent ? '请输入短信验证码以继续登录或注册' : '验证手机号后继续登录或注册';
    }
  }

  /// 绑定优先时，账号历史数据的说明用更亮、更粗的文字强调
  String get _bindSubtitleLead {
    final saved = _savedAccountName;
    return saved == null
        ? '该手机号未注册。可注册新账号，或绑定本机原账号；'
        : '该手机号未注册。可注册新账号，或绑定原账号「$saved」；';
  }

  Widget _buildBindSubtitle(SmsPageColors colors) {
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: SmsDimens.subtitleFontSize,
          height: SmsDimens.subtitleLineHeight,
          color: colors.savedSubtitle,
        ),
        children: [
          TextSpan(text: _bindSubtitleLead),
          TextSpan(
            text: '绑定会保留原账号的帖子和私信。',
            style: TextStyle(
              color: colors.subtitleEmphasis,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  String get _buttonLabel {
    if (!_codeSent) return '发送验证码';
    if (widget.changePhone) {
      return _changeStep == 'old' ? '验证并继续' : '验证并更换';
    }
    if (_next == null && _sentScene != 'login') return '验证';
    return _needsName ? '验证并注册' : '验证并登录';
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;

    final phone = _phoneController.text.trim();
    final code = _codeController.text.trim();
    final name = _nameController.text.trim();
    final canSend = _isValidPhone(phone) && !_sending && _cooldown == 0;
    final enabled = _codeSent
        ? _isValidPhone(phone) &&
              code.isNotEmpty &&
              (_next != 'register' || _bindFirst || name.isNotEmpty) &&
              !_sending &&
              !_submitting
        : canSend;

    // 验证通过且可认领原账号：输入区换成原账号卡片，注册时只留昵称输入
    final confirmAccount = _needsName && _canBind;

    return PopScope<bool>(
      canPop: !_submitting,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: colors.pageBg,
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(
                    left: SmsDimens.pageHPadding,
                    right: SmsDimens.pageHPadding,
                    bottom: MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      // 平移量 = 绝对左距 - 页面边距，使图标左缘精确落在
                      // backIconLeftInset 处（点击区宽度不影响图标位置）
                      child: Transform.translate(
                        offset: Offset(
                          SmsDimens.backIconLeftInset - SmsDimens.pageHPadding,
                          0,
                        ),
                        child: IconButton(
                          onPressed: _submitting
                              ? null
                              : () => Navigator.of(context).maybePop(),
                          padding: EdgeInsets.zero,
                          constraints: BoxConstraints.tightFor(
                            width: SmsDimens.backIconSize,
                            height: SmsDimens.backTapHeight,
                          ),
                          icon: Icon(
                            Icons.arrow_back_ios_new,
                            size: SmsDimens.backIconSize,
                            color: colors.title,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: SmsDimens.titleTopGap),
                    Text(
                      _title,
                      style: TextStyle(
                        fontSize: SmsDimens.titleFontSize,
                        fontWeight: SmsDimens.titleFontWeight,
                        color: colors.title,
                      ),
                    ),
                    SizedBox(
                      height: confirmAccount ? 12 : SmsDimens.subtitleTopGap,
                    ),
                    if (confirmAccount)
                      _buildBindSubtitle(colors)
                    else
                      Text(
                        _subtitle,
                        style: TextStyle(
                          fontSize: SmsDimens.subtitleFontSize,
                          height: SmsDimens.subtitleLineHeight,
                          color: colors.subtitle,
                        ),
                      ),
                    SizedBox(height: _bindFirst ? 24 : SmsDimens.formTopGap),
                    if (_bindFirst) _buildSavedAccountCard(colors),
                    if (!confirmAccount) _buildPhoneBox(colors),
                    if (_codeSent && !confirmAccount) ...[
                      const SizedBox(height: SmsDimens.fieldGap),
                      _buildCodeBox(colors),
                    ],
                    if (_codeSent && _needsName && !_bindFirst) ...[
                      const SizedBox(height: SmsDimens.fieldGap),
                      _buildNameBox(colors),
                    ],
                    SizedBox(height: _bindFirst ? 24 : SmsDimens.buttonTopGap),
                    SmsPrimaryButton(
                      label: _bindFirst ? '绑定此账号' : _buttonLabel,
                      onPressed: _bindFirst
                          ? (_submitting ? null : _finishClaim)
                          : (enabled ? _onPrimary : null),
                      loading: _sending || _submitting,
                      secondaryLabel: _bindFirst && _savedAccountName != null
                          ? '（$_savedAccountName）'
                          : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: SmsDimens.errorTopGap),
                      Text(
                        _error!,
                        style: TextStyle(
                          fontSize: SmsDimens.errorFontSize,
                          color: colors.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (confirmAccount) _buildRegisterEntry(colors),
            ],
          ),
        ),
      ),
    );
  }

  /// 认领原账号时的账号卡片：头像、昵称、ID、创建日期
  Widget _buildSavedAccountCard(SmsPageColors colors) {
    final created = _savedCreatedAt?.toLocal();
    final createdText = created == null
        ? '创建日期未知'
        : '创建于 ${created.year}-'
              '${created.month.toString().padLeft(2, '0')}-'
              '${created.day.toString().padLeft(2, '0')}';
    final metaStyle = TextStyle(
      fontSize: SmsDimens.suffixFontSize,
      color: colors.savedMeta,
    );

    return Container(
      key: const Key('saved-account-card'),
      width: double.infinity,
      padding: const EdgeInsets.all(SmsDimens.boxHPadding),
      decoration: BoxDecoration(
        color: colors.savedCardBg,
        borderRadius: BorderRadius.circular(SmsDimens.boxRadius),
        border: Border.all(
          color: colors.savedCardBorder,
          width: SmsDimens.boxBorderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UserAvatar(
            url: _savedAvatarUrl,
            radius: SmsDimens.savedAvatarRadius,
            backgroundColor: colors.savedCardBg,
          ),
          const SizedBox(width: SmsDimens.savedAvatarGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _savedAccountName ?? '本机原账号',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SmsDimens.fieldFontSize,
                    fontWeight: FontWeight.w600,
                    color: colors.savedTitle,
                  ),
                ),
                const SizedBox(height: SmsDimens.savedNameGap),
                if (_savedUserId != null) ...[
                  Text('ID: $_savedUserId', style: metaStyle),
                  const SizedBox(height: SmsDimens.savedMetaGap),
                ],
                Text(createdText, style: metaStyle),
              ],
            ),
          ),
          const SizedBox(width: SmsDimens.savedAvatarGap / 2),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: SmsDimens.savedTagHPadding,
              vertical: SmsDimens.savedTagVPadding,
            ),
            decoration: BoxDecoration(
              color: colors.suffixLink.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(SmsDimens.savedTagRadius),
              border: Border.all(
                color: colors.suffixLink.withValues(alpha: 0.30),
              ),
            ),
            child: Text(
              '待绑定',
              style: TextStyle(
                fontSize: SmsDimens.savedDisclaimerFontSize,
                color: colors.suffixLink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 底部注册/返回入口；绑定优先时提示新账号与原账号数据互不关联
  Widget _buildRegisterEntry(SmsPageColors colors) {
    return Padding(
      key: const Key('register-entry'),
      padding: const EdgeInsets.fromLTRB(
        SmsDimens.pageHPadding,
        12,
        SmsDimens.pageHPadding,
        24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 44,
            child: TextButton(
              onPressed: _submitting
                  ? null
                  : () => setState(() => _registerMode = !_registerMode),
              style: TextButton.styleFrom(
                foregroundColor: colors.suffixLink,
                disabledForegroundColor: colors.suffixDisabled,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    SmsDimens.savedButtonRadius,
                  ),
                ),
                textStyle: const TextStyle(
                  fontSize: SmsDimens.savedRegisterFontSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: Text(_bindFirst ? '注册新账号' : '返回绑定原账号'),
            ),
          ),
          if (_bindFirst) ...[
            const SizedBox(height: SmsDimens.savedMetaGap),
            Text(
              '注册新账号将不会关联原账号历史数据',
              key: const Key('register-new-account-disclaimer'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SmsDimens.savedDisclaimerFontSize,
                color: colors.suffixDisabled,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 圆角描边输入框容器
  Widget _buildBox(SmsPageColors colors, {required Widget child}) {
    return Container(
      height: SmsDimens.boxHeight,
      padding: const EdgeInsets.symmetric(horizontal: SmsDimens.boxHPadding),
      decoration: BoxDecoration(
        color: colors.boxBg,
        borderRadius: BorderRadius.circular(SmsDimens.boxRadius),
        border: Border.all(
          color: colors.boxBorder,
          width: SmsDimens.boxBorderWidth,
        ),
      ),
      child: child,
    );
  }

  Widget _buildPhoneBox(SmsPageColors colors) {
    return _buildBox(
      colors,
      child: Row(
        children: [
          Text(
            '+86',
            style: TextStyle(
              fontSize: SmsDimens.prefixFontSize,
              fontWeight: SmsDimens.prefixFontWeight,
              color: colors.fieldText,
            ),
          ),
          Icon(
            Icons.expand_more,
            size: SmsDimens.prefixIconSize,
            color: colors.prefixIcon,
          ),
          const SizedBox(width: SmsDimens.prefixGap),
          Container(
            width: SmsDimens.dividerWidth,
            height: SmsDimens.dividerHeight,
            color: colors.boxBorder,
          ),
          const SizedBox(width: SmsDimens.dividerGap),
          Expanded(
            child: TextField(
              controller: _phoneController,
              focusNode: _phoneFocusNode,
              readOnly: _codeSent || _sending || _submitting,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(11),
              ],
              style: TextStyle(
                fontSize: SmsDimens.fieldFontSize,
                color: colors.fieldText,
              ),
              cursorColor: colors.fieldText,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '请输入手机号',
                hintStyle: TextStyle(
                  fontSize: SmsDimens.fieldFontSize,
                  color: colors.hintText,
                ),
              ),
            ),
          ),
          if (_codeSent &&
              _next == null &&
              (!widget.changePhone || _changingNewPhone))
            TextButton(
              onPressed: _sending || _submitting ? null : _changeEnteredPhone,
              child: const Text('更换号码'),
            ),
        ],
      ),
    );
  }

  Widget _buildCodeBox(SmsPageColors colors) {
    return _buildBox(
      colors,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _codeController,
              focusNode: _codeFocusNode,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              style: TextStyle(
                fontSize: SmsDimens.fieldFontSize,
                color: colors.fieldText,
              ),
              cursorColor: colors.fieldText,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '请输入验证码',
                hintStyle: TextStyle(
                  fontSize: SmsDimens.fieldFontSize,
                  color: colors.hintText,
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: (_cooldown > 0 || _sending || _submitting || _next != null)
                ? null
                : () {
                    _codeFocusNode.unfocus();
                    _sendCode();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SmsDimens.suffixHPadding,
                vertical: SmsDimens.suffixVPadding,
              ),
              child: Text(
                _cooldown > 0 ? '重新发送 $_cooldown s' : '重新发送',
                style: TextStyle(
                  fontSize: SmsDimens.suffixFontSize,
                  color: _cooldown > 0
                      ? colors.suffixDisabled
                      : colors.suffixLink,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNameBox(SmsPageColors colors) {
    return _buildBox(
      colors,
      child: Center(
        child: TextField(
          controller: _nameController,
          focusNode: _nameFocusNode,
          keyboardType: TextInputType.text,
          maxLength: 100,
          style: TextStyle(
            fontSize: SmsDimens.fieldFontSize,
            color: colors.fieldText,
          ),
          cursorColor: colors.fieldText,
          decoration: InputDecoration(
            isCollapsed: true,
            border: InputBorder.none,
            counterText: '',
            hintText: '请输入名字（每14天可更改一次）',
            hintStyle: TextStyle(
              fontSize: SmsDimens.nameHintFontSize,
              color: colors.hintText,
            ),
          ),
        ),
      ),
    );
  }
}
