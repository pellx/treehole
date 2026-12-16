import 'package:flutter/material.dart';

import '../../api/core/api_exception.dart';
import '../../api/user/auth.api.dart';
import '../../services/account/phone_auth.service.dart';
import '../../theme/account/sms_theme.dart';
import '../../theme/common/app_colors.dart';
import '../../widgets/account/user_avatar.dart';
import '../../widgets/account/sms_primary_button.dart';

/// 短信验证后直接替换原表单，注册与绑定共用当前已验证的流程。
class AccountRecoveryPage extends StatefulWidget {
  const AccountRecoveryPage({
    super.key,
    required this.options,
    required this.flow,
    required this.onRestart,
  });

  final RecoveryOptions options;
  final PhoneAuthService flow;
  final VoidCallback onRestart;

  @override
  State<AccountRecoveryPage> createState() => _AccountRecoveryPageState();
}

class _AccountRecoveryPageState extends State<AccountRecoveryPage> {
  final _name = TextEditingController();
  final _proof = TextEditingController();
  bool _registerMode = false;
  bool _submitting = false;
  String? _error;
  RecoveryProfile? _profile;
  late RecoveryCandidate? _selected = widget.options.candidates.length == 1
      ? widget.options.candidates.single
      : null;
  bool get _bindFirst => !_registerMode;
  bool get _direct => widget.options.direct && !_preview;
  bool get _needsCode => !_preview && !_direct && _profile == null;
  bool get _preview => widget.options.preview;
  static const _accountHint = '该手机号无绑定账号，但您似乎曾经注册过\n';

  bool get _enabled =>
      !_submitting &&
      (_bindFirst
          ? !_preview &&
                _selected != null &&
                (_direct
                    ? _selected!.profile != null
                    : RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(_proof.text.trim()))
          : _name.text.isNotEmpty &&
                PhoneAuthService.nicknameError(_name.text) == null);

  @override
  void dispose() {
    _name.dispose();
    _proof.dispose();
    super.dispose();
  }

  void _toggleRegistration() {
    FocusScope.of(context).unfocus();
    setState(() {
      _registerMode = !_registerMode;
      _proof.clear();
      _profile = null;
      _error = null;
    });
  }

  Future<void> _finish() async {
    if (!_enabled) return;
    final viewing = _bindFirst && _needsCode;
    final failure = viewing ? '暂时无法查看旧账号，请重试。' : '未确认操作结果，请尝试用该手机号登录。';
    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      if (_bindFirst) {
        if (viewing) {
          _profile = await widget.flow.recoveryProfile(
            _selected!.ref,
            _proof.text.trim().toLowerCase(),
          );
          return;
        }
        await widget.flow.recover(
          _selected!.ref,
          _direct ? null : _proof.text.trim().toLowerCase(),
        );
      } else {
        await widget.flow.submit('', _name.text.trim());
      }
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'PHONE_AUTH_FLOW_EXPIRED' ||
          e.code == 'PHONE_AUTH_STATE_CHANGED') {
        widget.onRestart();
        return;
      }
      if (e.code == 'RECOVERY_CODE_INVALID') _profile = null;
      _error = switch (e.code) {
        'RECOVERY_CODE_INVALID' => '找回码无效或已过期，请核对所选账号和手机号。',
        'NAME_TAKEN' => '昵称已被占用',
        _ => e.isNetwork ? failure : e.message,
      };
    } catch (_) {
      _error = failure;
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;
    final selected = _selected;
    final visibleError = _bindFirst
        ? _error
        : PhoneAuthService.nicknameError(_name.text) ?? _error;
    final header = <Widget>[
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
            onPressed: _submitting
                ? null
                : () => Navigator.of(context).maybePop(),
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
        '登录/注册',
        style: TextStyle(
          fontSize: SmsTheme.title.fontSize,
          fontWeight: SmsTheme.title.fontWeight,
          color: colors.title,
        ),
      ),

      const SizedBox(height: 12),
      _buildBindSubtitle(colors),
      const SizedBox(height: 24),
    ];
    final controls = <Widget>[
      if (_bindFirst) ...[
        const SizedBox(height: SmsTheme.fieldGap),
        Text(
          _preview
              ? '测试号码仅可预览，不能绑定旧账号。'
              : _direct || _profile != null
              ? '请核对旧账号资料。确认绑定后，原有会话将退出。'
              : '请联系管理员核验账号归属，获取一次性找回码。绑定后原有会话将退出。',
          style: TextStyle(
            fontSize: SmsTheme.field.suffixFontSize,
            color: colors.savedMeta,
          ),
        ),
      ],
      if (!_bindFirst || _needsCode) ...[
        if (_bindFirst) const SizedBox(height: 12),
        _buildBox(
          colors,
          child: TextField(
            key: ValueKey(_bindFirst),
            controller: _bindFirst ? _proof : _name,
            obscureText: _bindFirst,
            autocorrect: false,
            enableSuggestions: false,
            enabled: !_submitting,
            onChanged: (_) => setState(() => _error = null),
            style: TextStyle(
              fontSize: SmsTheme.field.fontSize,
              color: colors.fieldText,
            ),
            decoration: InputDecoration(
              border: InputBorder.none,
              hintText: _bindFirst ? '请输入一次性找回码' : '请输入新账号昵称',
              hintStyle: TextStyle(
                fontSize: SmsTheme.field.nameHintFontSize,
                color: colors.hintText,
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 24),
      SmsPrimaryButton(
        label: _bindFirst ? (_needsCode ? '查看旧账号' : '绑定此账号') : '完成注册',
        secondaryLabel: _bindFirst && selected != null
            ? '（${_profile?.name ?? selected.profile?.name ?? selected.label}）'
            : null,
        onPressed: _enabled ? _finish : null,
        loading: _submitting,
      ),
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
    ];
    final candidates = ListView.separated(
      key: const Key('recovery-candidates'),
      primary: false,
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: widget.options.candidates.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) => _buildSavedAccountCard(
        colors,
        widget.options.candidates[index],
        index,
      ),
    );
    return PopScope<bool>(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: colors.pageBg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: SmsTheme.pageHPadding,
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                // 键盘、横屏或大字体压缩空间时，仍能滚动到输入框和提交按钮。
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                final minHeight =
                    (_needsCode ? 530 : 440) *
                    scale.clamp(1.0, double.infinity);
                if (!_bindFirst || constraints.maxHeight < minHeight) {
                  return ListView(
                    padding: EdgeInsets.zero,
                    children: [
                      ...header,
                      if (_bindFirst) SizedBox(height: 160, child: candidates),
                      ...controls,
                    ],
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...header,
                    Flexible(child: candidates),
                    ...controls,
                  ],
                );
              },
            ),
          ),
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          child: _buildRegisterEntry(colors),
        ),
      ),
    );
  }

  Widget _buildBindSubtitle(SmsPageColors colors) {
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: SmsTheme.subtitle.fontSize,
          height: SmsTheme.subtitle.lineHeight,
          color: colors.savedSubtitle,
        ),
        children: [
          if (_bindFirst) const TextSpan(text: _accountHint),
          TextSpan(
            text: _registerMode
                ? '请明确，您希望注册新账号或可恢复账号不属于您\n'
                : '您可以绑定旧账号以恢复帖子和私信，或者注册新的账号\n',
          ),
          TextSpan(
            text: _registerMode ? '注册新账号后手机号将绑定，不会再显示此界面' : '此界面仅在手机号无绑定时出现',
            style: TextStyle(
              color: colors.subtitleEmphasis,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedAccountCard(
    SmsPageColors colors,
    RecoveryCandidate candidate,
    int index,
  ) {
    final selected = _selected == candidate;
    final profile = (selected ? _profile : null) ?? candidate.profile;
    final metaStyle = TextStyle(
      fontSize: SmsTheme.field.suffixFontSize,
      color: colors.savedMeta,
    );

    return Semantics(
      selected: selected,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _submitting
            ? null
            : () {
                if (selected) return;
                FocusScope.of(context).unfocus();
                setState(() {
                  _selected = candidate;
                  _proof.clear();
                  _profile = null;
                  _error = null;
                });
              },
        child: Container(
          key: ValueKey(
            index == 0 ? 'saved-account-card' : 'saved-account-card-$index',
          ),
          width: double.infinity,
          padding: const EdgeInsets.all(SmsTheme.boxHPadding),
          decoration: BoxDecoration(
            color: colors.savedCardBg,
            borderRadius: BorderRadius.circular(SmsTheme.box.radius),
            border: Border.all(
              color: selected && widget.options.candidates.length > 1
                  ? colors.suffixLink
                  : colors.savedCardBorder,
              width: SmsTheme.box.borderWidth,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UserAvatar(
                url: profile?.avatar,
                radius: SmsTheme.savedAvatarRadius,
                backgroundColor: colors.savedCardBg,
              ),
              const SizedBox(width: SmsTheme.savedAvatarGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile?.name ?? candidate.label,
                      style: TextStyle(
                        fontSize: SmsTheme.field.fontSize,
                        fontWeight: FontWeight.w600,
                        color: colors.savedTitle,
                      ),
                    ),
                    const SizedBox(height: SmsTheme.savedNameGap),
                    if (profile == null)
                      Text('本机旧账号 · ${index + 1}', style: metaStyle)
                    else ...[
                      Text('ID: ${profile.id}', style: metaStyle),
                      const SizedBox(height: SmsTheme.savedMetaGap),
                      Text(
                        '注册于 ${profile.created.toIso8601String().substring(0, 10)}',
                        style: metaStyle,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SmsTheme.savedAvatarGap / 2),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: SmsTheme.savedTagHPadding,
                  vertical: SmsTheme.savedTagVPadding,
                ),
                decoration: BoxDecoration(
                  color: colors.suffixLink.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(SmsTheme.savedTagRadius),
                  border: Border.all(
                    color: colors.suffixLink.withValues(alpha: 0.30),
                  ),
                ),
                child: Text(
                  selected ? '待绑定' : '选择',
                  style: TextStyle(
                    fontSize: SmsTheme.savedDisclaimerFontSize,
                    color: colors.suffixLink,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRegisterEntry(SmsPageColors colors) {
    return Padding(
      key: const Key('register-entry'),
      padding: const EdgeInsets.fromLTRB(
        SmsTheme.pageHPadding,
        12,
        SmsTheme.pageHPadding,
        24,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: double.infinity,
            height: 44,
            child: TextButton(
              onPressed: _submitting ? null : _toggleRegistration,
              style: TextButton.styleFrom(
                foregroundColor: colors.suffixLink,
                disabledForegroundColor: colors.suffixDisabled,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(SmsTheme.button.radius),
                ),
                textStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
                  fontSize: SmsTheme.savedRegisterFontSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
              child: Text(_bindFirst ? '注册新账号/账号不属于您' : '返回绑定旧账号'),
            ),
          ),
          if (_bindFirst) ...[
            const SizedBox(height: SmsTheme.savedMetaGap),
            Text(
              '注册新账号就不会关联旧账号历史数据，我们会保留旧账号的信息，但恢复需人工协助',
              key: const Key('register-new-account-disclaimer'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: SmsTheme.savedDisclaimerFontSize,
                color: colors.suffixDisabled,
              ),
            ),
          ],
        ],
      ),
    );
  }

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
}
