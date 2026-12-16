import 'package:flutter/material.dart';

import '../theme/common/app_colors.dart';
import '../theme/account/account_theme.dart';

/// 通用确认弹窗，复用设置页「清除数据」的弹窗样式。
///
/// [title] 为可选标题，如果不为空则显示在正文上方。
/// 返回 `true` 表示用户点击了确认，`false` 表示取消，`null` 表示关闭弹窗。
Future<bool?> showAppConfirmDialog(
  BuildContext context, {
  String? title,
  required String message,
  String cancelText = '取消',
  String confirmText = '确认',
}) async {
  final colors = Theme.of(context).extension<AppColors>()!;
  final onSurface = Theme.of(context).colorScheme.onSurface;

  return showDialog<bool>(
    context: context,
    builder: (ctx) => Dialog(
      backgroundColor: colors.common.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AccountTheme.dialog.radius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AccountTheme.dialogPadding),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ...[
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AccountTheme.dialog.messageFontSize,
                  fontWeight: FontWeight.bold,
                  height: AccountTheme.dialog.messageLineHeight,
                  color: onSurface,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AccountTheme.dialog.messageFontSize,
                height: AccountTheme.dialog.messageLineHeight,
                color: onSurface,
              ),
            ),
            const SizedBox(height: AccountTheme.dialogActionsTopGap),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: AccountTheme.dialog.actionHeight,
                    child: TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      style: TextButton.styleFrom(
                        foregroundColor: onSurface.withValues(
                          alpha: AccountTheme.dialog.cancelTextAlpha,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AccountTheme.dialogActionHPadding,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AccountTheme.dialog.actionRadius,
                          ),
                        ),
                        textStyle: Theme.of(context).textTheme.labelLarge!
                            .copyWith(
                              fontSize: AccountTheme.dialogActionFontSize,
                            ),
                      ),
                      child: Text(cancelText),
                    ),
                  ),
                ),
                const SizedBox(width: AccountTheme.dialogActionGap),
                Expanded(
                  child: SizedBox(
                    height: AccountTheme.dialog.actionHeight,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: colors.postCreate.submitBg,
                        foregroundColor: colors.postCreate.submitText,
                        elevation: 0,
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AccountTheme.dialogActionHPadding,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AccountTheme.dialog.actionRadius,
                          ),
                        ),
                        textStyle: Theme.of(context).textTheme.labelLarge!
                            .copyWith(
                              fontSize: AccountTheme.dialogActionFontSize,
                            ),
                      ),
                      child: Text(confirmText),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
