import 'package:flutter/material.dart';

import '../../theme/common/app_colors.dart';
import '../../theme/account/sms_theme.dart';

/// 手机号流程共用主按钮：发送、验证、绑定与注册保持一致的外观。
class SmsPrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final String? secondaryLabel;

  const SmsPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.secondaryLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!.smsPage;
    final labelStyle = TextStyle(
      fontSize: SmsTheme.button.fontSize,
      fontWeight: FontWeight.w600,
    );

    return SizedBox(
      width: double.infinity,
      height: SmsTheme.button.height,
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.buttonBg,
          foregroundColor: colors.buttonText,
          disabledBackgroundColor: colors.buttonBg.withValues(alpha: 0.4),
          disabledForegroundColor: colors.buttonText,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmsTheme.button.radius),
          ),
        ),
        child: loading
            ? SizedBox(
                width: SmsTheme.button.spinnerSize,
                height: SmsTheme.button.spinnerSize,
                child: CircularProgressIndicator(
                  strokeWidth: SmsTheme.button.spinnerStroke,
                  valueColor: AlwaysStoppedAnimation(colors.buttonText),
                ),
              )
            : secondaryLabel == null
            ? Text(label, style: labelStyle)
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: labelStyle),
                  const SizedBox(width: SmsTheme.savedAvatarGap / 2),
                  Flexible(
                    child: Text(
                      secondaryLabel!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SmsTheme.button.secondaryFontSize,
                        color: colors.buttonText.withValues(alpha: 0.75),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
