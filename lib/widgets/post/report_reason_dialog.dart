import 'package:flutter/material.dart';

import '../../theme/account/account_theme.dart';
import '../../theme/common/app_colors.dart';
import '../../theme/post/post_create_theme.dart';
import '../app_toast.dart';

// Dialog 对齐时传入的是卡片外的剩余空间。只移动卡片，不压缩短屏的滚动区域。
class _ReportAlignment extends Alignment {
  const _ReportAlignment(this.lift) : super(0, 0);

  final double lift;

  @override
  Offset alongOffset(Offset other) {
    final center = super.alongOffset(other);
    return Offset(center.dx, (center.dy - lift).clamp(0.0, center.dy));
  }

  @override
  bool operator ==(Object other) =>
      other is _ReportAlignment && other.lift == lift;

  @override
  int get hashCode => lift.hashCode;
}

class ReportReasonDialog extends StatefulWidget {
  const ReportReasonDialog({super.key});

  @override
  State<ReportReasonDialog> createState() => _ReportReasonDialogState();
}

class _ReportReasonDialogState extends State<ReportReasonDialog> {
  final _reason = TextEditingController();
  final _inputArea = GlobalKey();
  final _content = GlobalKey();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _reason.text.trim();
    if (text.isEmpty) {
      FocusScope.of(context).unfocus();
      showAppToast(context, message: '请填写举报原因');
      return;
    }
    Navigator.of(context).pop(text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final media = MediaQuery.of(context);
    const dialog = AccountTheme.dialog;
    final lineHeight = media.textScaler.scale(15) * 1.4;
    // 始终测量未变的内容下沿。将键盘挡住的高度从输入区移到按钮下方。
    final box = _content.currentContext?.findRenderObject() as RenderBox?;
    double lift = 0;
    if (media.viewInsets.bottom > 0 && box != null && box.hasSize) {
      final bottom = box.localToGlobal(Offset(0, box.size.height)).dy;
      final keyboardTop = media.size.height - media.viewInsets.bottom;
      lift = (bottom + 10 - keyboardTop).clamp(0.0, box.size.height).toDouble();
    }
    // 至少留一行给输入。空间不足时收起键盘再操作。
    final showActions = lift <= lineHeight * 3;
    if (!showActions) lift = 0;
    // showDialog 已处理安全区。键盘弹出时补回底部导航栏原占用的空间。
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewPadding.bottom),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: Dialog(
          alignment: _ReportAlignment(media.size.height * 0.08),
          backgroundColor: colors.common.surface,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(dialog.radius),
          ),
          insetPadding: const EdgeInsets.all(24),
          constraints: const BoxConstraints(maxWidth: 400),
          clipBehavior: Clip.antiAlias,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => FocusScope.of(context).unfocus(),
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(AccountTheme.dialogPadding),
              child: Column(
                key: _content,
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '举报内容',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: dialog.messageFontSize,
                      fontWeight: FontWeight.bold,
                      height: dialog.messageLineHeight,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _reasonField(colors, media, lineHeight, lift),
                  const SizedBox(height: AccountTheme.dialogActionsTopGap),
                  Visibility(
                    visible: showActions,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: _actions(theme, colors),
                  ),
                  SizedBox(height: lift),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _reasonField(
    AppColors colors,
    MediaQueryData media,
    double lineHeight,
    double lift,
  ) {
    const input = PostCreateTheme.postInput;
    final secondary = Theme.of(context).brightness == Brightness.dark
        ? colors.common.onSurface.withValues(alpha: 0.8)
        : colors.common.secondary;
    final height = lineHeight * 4 - lift;
    var visible = height;
    // 高键盘下只缩短文字视口，让光标随内容在键盘上方滚动。
    final box = _inputArea.currentContext?.findRenderObject() as RenderBox?;
    if (media.viewInsets.bottom > 0 && box != null && box.hasSize) {
      final keyboardTop = media.size.height - media.viewInsets.bottom;
      visible = (keyboardTop - box.localToGlobal(Offset.zero).dy - 8)
          .clamp(lineHeight, height)
          .toDouble();
    }
    return Container(
      decoration: BoxDecoration(
        color: colors.postCreate.fieldBg == colors.common.surface
            ? colors.postCreate.pageBg
            : colors.postCreate.fieldBg,
        borderRadius: BorderRadius.circular(input.radius),
      ),
      padding: EdgeInsets.fromLTRB(input.paddingH, 10, input.paddingH, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: _inputArea,
            height: height,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                height: visible,
                child: TextField(
                  controller: _reason,
                  maxLength: 500,
                  maxLines: null,
                  expands: true,
                  textAlignVertical: TextAlignVertical.top,
                  scrollPadding: EdgeInsets.zero,
                  style: TextStyle(
                    fontSize: 15,
                    height: 1.4,
                    color: colors.common.onSurface,
                  ),
                  decoration: InputDecoration(
                    isCollapsed: true,
                    border: InputBorder.none,
                    counterText: '',
                    hintText: '请说明举报原因',
                    hintStyle: TextStyle(color: secondary),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _reason,
            builder: (_, value, _) => Text(
              '${value.text.characters.length}/500',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12, color: secondary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _actions(ThemeData theme, AppColors colors) {
    const dialog = AccountTheme.dialog;
    final style = TextButton.styleFrom(
      foregroundColor: theme.colorScheme.onSurface.withValues(
        alpha: dialog.cancelTextAlpha,
      ),
      minimumSize: Size(0, dialog.actionHeight),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(
        horizontal: AccountTheme.dialogActionHPadding,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(dialog.actionRadius),
      ),
      textStyle: theme.textTheme.labelLarge!.copyWith(
        fontSize: AccountTheme.dialogActionFontSize,
      ),
    );
    return Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(),
            style: style,
            child: const Text('取消'),
          ),
        ),
        const SizedBox(width: AccountTheme.dialogActionGap),
        Expanded(
          child: ElevatedButton(
            onPressed: _submit,
            style: style.copyWith(
              backgroundColor: WidgetStatePropertyAll(
                colors.postCreate.submitBg,
              ),
              foregroundColor: WidgetStatePropertyAll(
                colors.postCreate.submitText,
              ),
              elevation: const WidgetStatePropertyAll(0),
            ),
            child: const Text('提交举报', textAlign: TextAlign.center),
          ),
        ),
      ],
    );
  }
}
