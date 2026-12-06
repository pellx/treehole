import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_dimens_sms.dart';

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
    const labelStyle = TextStyle(
      fontSize: SmsDimens.savedButtonFontSize,
      fontWeight: FontWeight.w600,
    );

    return SizedBox(
      width: double.infinity,
      height: SmsDimens.savedButtonHeight,
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: colors.buttonBg,
          foregroundColor: colors.buttonText,
          disabledBackgroundColor: colors.buttonBg.withValues(alpha: 0.4),
          disabledForegroundColor: colors.buttonText,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SmsDimens.savedButtonRadius),
          ),
        ),
        child: loading
            ? SizedBox(
                width: SmsDimens.buttonSpinnerSize,
                height: SmsDimens.buttonSpinnerSize,
                child: CircularProgressIndicator(
                  strokeWidth: SmsDimens.buttonSpinnerStroke,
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
                  const SizedBox(width: SmsDimens.savedAvatarGap / 2),
                  Flexible(
                    child: Text(
                      secondaryLabel!,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SmsDimens.savedButtonSecondaryFontSize,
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
