import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/core/api_exception.dart';
import '../../api/user/auth.api.dart';
import '../../services/account/phone_auth.service.dart';
import '../../theme/account/sms_theme.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/account/phone_prefix_picker.dart';
import '../../widgets/account/sms_primary_button.dart';
import 'account_recovery_page.dart';
import 'captcha_view.dart';

class RegisterPage extends StatefulWidget {
  final bool changePhone;
  const RegisterPage({super.key, this.changePhone = false});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final _phoneController = TextEditingController();
  final _phoneFocusNode = FocusNode();
  final _codeController = TextEditingController();
  final _codeFocusNode = FocusNode();

  bool _sending = false;
  bool _submitting = false;
  late PhoneAuthService _flow = PhoneAuthService(change: widget.changePhone);
  final _name = TextEditingController();
  bool get _codeSent => _flow.step == PhoneStep.code;

  int _cooldown = 0;
  Timer? _cooldownTimer;
  String? _error;
  RecoveryOptions? _options;
  bool get _awaitingLookup => _flow.step == PhoneStep.name && _options == null;

  PhoneRegion _region = PhoneRegion.mainland;

  @override
  void initState() {
    super.initState();
    _phoneController.addListener(() {
      if (mounted) setState(() {});
    });
    _codeController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    _name.dispose();
    _phoneController.dispose();
    _phoneFocusNode.dispose();
    _codeController.dispose();
    _codeFocusNode.dispose();
    super.dispose();
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    setState(() => _cooldown = seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_cooldown <= 1) {
        timer.cancel();
        setState(() => _cooldown = 0);
      } else {
        setState(() => _cooldown -= 1);
      }
    });
  }

  bool _restartIfExpired(ApiException error) {
    if (error.code != 'PHONE_AUTH_FLOW_EXPIRED') return false;
    if (mounted) _reset(expired: true);
    return true;
  }

  void _reset({bool expired = false}) {
    FocusScope.of(context).unfocus();
    if (_flow.newNumber) _phoneController.clear();
    _cooldownTimer?.cancel();
    _name.clear();
    _codeController.clear();
    setState(() {
      _options = null;
      _flow = PhoneAuthService(change: widget.changePhone);
      _error = expired ? '本次验证已过期，请重新完成人机验证。' : null;
      _cooldown = 0;
    });
  }

  Future<void> _onPrimary() async {
    if (_awaitingLookup) return _findAccounts();
    if (_flow.step == PhoneStep.phone) {
      await _sendCode();
      if (_codeSent && mounted) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _codeFocusNode.requestFocus();
        });
      }
      return;
    }
    await _confirm();
  }

  Future<void> _sendCode() async {
    if (!_region.canSend(_phoneController.text.trim())) return;
    if (_sending || _submitting || _cooldown > 0 || !_flow.canResend) return;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final result = await _flow.send(_phoneController.text.trim());
      if (!mounted) return;
      _startCooldown(result.cooldownSeconds);
      if (!result.sent) _error = '请在倒计时结束后重新发送';
    } on ApiException catch (e) {
      if (_restartIfExpired(e)) return;
      _error = e.message;
    } catch (_) {
      _error = '验证码发送失败，请稍后重试';
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _findAccounts() async {
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final options = await _flow.findAccounts();
      if (!mounted) return;
      _options = options;
    } on ApiException catch (e) {
      if (_restartIfExpired(e)) return;
      _error = '暂时无法查询旧账号，请重试。';
    } catch (_) {
      _error = '暂时无法查询旧账号，请重试。';
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _confirm() async {
    if (_submitting || _sending) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final verifying = _flow.step == PhoneStep.code;
      await _flow.submit(_codeController.text.trim(), _name.text.trim());
      if (!mounted) return;
      if (verifying && _flow.step == PhoneStep.name) {
        _cooldownTimer?.cancel();
        _codeController.clear();
        await _findAccounts();
        return;
      }
      if (_flow.step == PhoneStep.done) {
        Navigator.of(context).pop(true);
        return;
      }
      if (_flow.step == PhoneStep.phone) {
        _phoneController.clear();
        _codeController.clear();
        _cooldownTimer?.cancel();
        _cooldown = 0;
      }
    } on ApiException catch (e) {
      if (_restartIfExpired(e)) return;
      _error = switch (e.code) {
        'SMS_CODE_INVALID' => '验证码错误，请重试',
        'SMS_CODE_EXPIRED' => '验证码已过期，请重新发送',
        'NAME_TAKEN' => '昵称已被占用',
        'PHONE_AUTH_STATE_CHANGED' ||
        'SMS_CODE_ATTEMPTS_EXCEEDED' => '本次验证已失效，请重新开始',
        _ => e.message,
      };
    } catch (_) {
      _error = '操作失败，请重试';
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _options;
    if (options != null && options.candidates.isNotEmpty) {
      return AccountRecoveryPage(
        options: options,
        flow: _flow,
        onRestart: () => _reset(expired: true),
      );
    }
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;

    final phone = _phoneController.text.trim();
    final code = _codeController.text.trim();
    final canSend = _region.canSend(phone) && !_sending && _cooldown == 0;
    final naming = _flow.step == PhoneStep.name && options != null;
    final nameError = naming
        ? PhoneAuthService.nicknameError(_name.text)
        : null;
    final visibleError = nameError ?? _error;
    final enabled =
        !_sending &&
        !_submitting &&
        (_awaitingLookup ||
            (naming
                ? _name.text.isNotEmpty && nameError == null
                : _codeSent
                ? code.length >= 4
                : canSend));
    final form = ListView(
      padding: const EdgeInsets.symmetric(horizontal: SmsTheme.pageHPadding),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          // 平移量 = 绝对左距 - 页面边距，使图标左缘精确落在
          // backIconLeftInset 处（点击区宽度不影响图标位置）
          child: Transform.translate(
            offset: Offset(
              SmsTheme.back.iconLeftInset - SmsTheme.pageHPadding,
              0,
            ),
            child: IconButton(
              onPressed: () => Navigator.of(context).maybePop(),
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(
                width: SmsTheme.back.iconSize,
                height: SmsTheme.back.tapHeight,
              ),
              icon: Icon(
                Icons.arrow_back_ios_new,
                size: SmsTheme.back.iconSize,
                color: colors.title,
              ),
            ),
          ),
        ),
        const SizedBox(height: SmsTheme.titleTopGap),
        Text(
          widget.changePhone
              ? (_flow.newNumber ? '验证新手机号' : '验证原手机号')
              : '登录/注册',
          style: TextStyle(
            fontSize: SmsTheme.title.fontSize,
            fontWeight: SmsTheme.title.fontWeight,
            color: colors.title,
          ),
        ),
        const SizedBox(height: SmsTheme.subtitleTopGap),
        Text(
          widget.changePhone
              ? '验证原手机号和新手机号后，所有设备需重新登录。'
              : naming
              ? '该手机号尚未绑定账号。请输入昵称，注册新账号。'
              : '验证手机号后，可登录、找回旧账号或注册新账号。',
          style: TextStyle(
            fontSize: SmsTheme.subtitle.fontSize,
            height: SmsTheme.subtitle.lineHeight,
            color: colors.subtitle,
          ),
        ),
        const SizedBox(height: SmsTheme.formTopGap),
        if (_flow.step == PhoneStep.captcha)
          CaptchaView(
            verifyHandler: _flow.start,
            onVerified: (_) => setState(() => _error = null),
          )
        else ...[
          if (naming) ...[
            _buildBox(
              colors,
              child: TextField(
                controller: _name,
                autofocus: false,
                onChanged: (_) => setState(() => _error = null),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  hintText: '注册新账号的昵称',
                ),
              ),
            ),
          ] else ...[
            _buildPhoneBox(colors),
            if (!_region.supportsSms) ...[
              const SizedBox(height: 8),
              Text(
                '暂不支持向该地区发送验证码，请切换至 +86。',
                style: TextStyle(
                  fontSize: SmsTheme.errorFontSize,
                  color: colors.subtitleEmphasis,
                ),
              ),
            ],
            if (_codeSent) ...[
              const SizedBox(height: SmsTheme.fieldGap),
              _buildCodeBox(colors),
            ],
          ],
          ...[
            const SizedBox(height: SmsTheme.buttonTopGap),
            SmsPrimaryButton(
              label: _awaitingLookup
                  ? '重试查询'
                  : naming
                  ? '完成注册'
                  : _codeSent
                  ? '验证并继续'
                  : _cooldown > 0
                  ? '重新发送 $_cooldown s'
                  : '发送验证码',
              loading: _sending || _submitting,
              onPressed: enabled ? _onPrimary : null,
            ),
          ],
        ],
        if (visibleError != null) ...[
          const SizedBox(height: SmsTheme.errorTopGap),
          Text(
            visibleError,
            style: TextStyle(
              fontSize: SmsTheme.errorFontSize,
              color: colors.error,
            ),
          ),
        ],
      ],
    );
    return Scaffold(
      backgroundColor: colors.pageBg,
      body: SafeArea(child: form),
      // 表单随键盘缩小，底部操作留在原位，由键盘覆盖。
      bottomNavigationBar: _flow.step == PhoneStep.captcha
          ? null
          : SafeArea(
              top: false,
              maintainBottomViewPadding: true,
              child: Padding(
                padding: const EdgeInsets.only(
                  bottom: SmsTheme.restartBottomGap,
                ),
                child: Center(
                  heightFactor: 1,
                  child: TextButton(
                    onPressed: _sending || _submitting ? null : _reset,
                    child: const Text('重新开始'),
                  ),
                ),
              ),
            ),
    );
  }

  /// 圆角描边输入框容器
  Widget _buildBox(SmsPageColors colors, {required Widget child}) {
    return Container(
      height: SmsTheme.box.height,
      padding: const EdgeInsets.symmetric(horizontal: SmsTheme.boxHPadding),
      decoration: BoxDecoration(
        color: colors.boxBg,
        borderRadius: BorderRadius.circular(SmsTheme.box.radius),
        border: Border.all(
          color: colors.boxBorder,
          width: SmsTheme.box.borderWidth,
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
          PhonePrefixPicker(
            region: _region,
            onChanged: _awaitingLookup || _codeSent || _sending || _submitting
                ? null
                : (region) {
                    _phoneController.clear();
                    setState(() {
                      _region = region;
                      _error = null;
                    });
                    _phoneFocusNode.requestFocus();
                  },
          ),
          const SizedBox(width: SmsTheme.prefixGap),
          Container(
            width: SmsTheme.divider.width,
            height: SmsTheme.divider.height,
            color: colors.boxBorder,
          ),
          const SizedBox(width: SmsTheme.dividerGap),
          Expanded(
            child: TextField(
              controller: _phoneController,
              readOnly: _awaitingLookup || _codeSent || _sending,
              focusNode: _phoneFocusNode,
              keyboardType: TextInputType.phone,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(_region.maxDigits),
              ],
              style: TextStyle(
                fontSize: SmsTheme.field.fontSize,
                color: colors.fieldText,
              ),
              cursorColor: colors.fieldText,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '请输入手机号',
                hintStyle: TextStyle(
                  fontSize: SmsTheme.field.fontSize,
                  color: colors.hintText,
                ),
              ),
            ),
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
                LengthLimitingTextInputFormatter(8),
              ],
              style: TextStyle(
                fontSize: SmsTheme.field.fontSize,
                color: colors.fieldText,
              ),
              cursorColor: colors.fieldText,
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: '请输入验证码',
                hintStyle: TextStyle(
                  fontSize: SmsTheme.field.fontSize,
                  color: colors.hintText,
                ),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap:
                (_cooldown > 0 || _sending || _submitting || !_flow.canResend)
                ? null
                : () {
                    _codeFocusNode.unfocus();
                    _sendCode();
                  },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SmsTheme.suffixHPadding,
                vertical: SmsTheme.suffixVPadding,
              ),
              child: Text(
                _cooldown > 0 ? '重新发送 $_cooldown s' : '重新发送',
                style: TextStyle(
                  fontSize: SmsTheme.field.suffixFontSize,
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
}
