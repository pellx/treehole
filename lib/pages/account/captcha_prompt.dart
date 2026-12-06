import 'package:flutter/material.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_dimens_accent.dart';
import 'captcha_view.dart';

/// 弹出阿里云人机验证（复用注册页的 [CaptchaView]），返回用户完成验证后的
/// `captchaVerifyParam`；取消或点空白处关闭返回 null。
///
/// 用于流程中途补做验证的场景：登录返回 captchaRequired、绑定已有账号、
/// 会话续期返回 CAPTCHA_REQUIRED。
Future<String?> showCaptchaPrompt(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (dialogCtx) {
      final colors = Theme.of(dialogCtx).extension<AppColors>()!;
      final onSurface = Theme.of(dialogCtx).colorScheme.onSurface;
      return Dialog(
        backgroundColor: colors.common.surface,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AccentDimens.dialogRadius),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AccentDimens.dialogPadding),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '请完成人机验证',
                style: TextStyle(
                  fontSize: AccentDimens.dialogMessageFontSize,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: AccentDimens.dialogActionsTopGap),
              // 验证控件固定 320 宽；高度需容纳挑战面板在验证条下方展开
              SizedBox(
                width: 320,
                height: 320,
                child: CaptchaView(
                  height: 320,
                  // 回调参数原样返回：服务端自行校验，不经 captcha/verify 换票
                  verifyHandler: (captchaVerifyParam) async =>
                      captchaVerifyParam,
                  onVerified: (captchaVerifyParam) =>
                      Navigator.of(dialogCtx).pop(captchaVerifyParam),
                ),
              ),
              SizedBox(
                height: AccentDimens.dialogActionHeight,
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: onSurface.withValues(
                      alpha: AccentDimens.dialogCancelTextAlpha,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('取消'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
