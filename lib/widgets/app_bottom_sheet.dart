import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/common/app_colors.dart';

/// 底部操作项
class AppSheetAction {
  final IconData? icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  const AppSheetAction({
    this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });
}

/// 统一底部操作菜单
Future<void> showAppActionsSheet({
  required BuildContext context,
  required List<AppSheetAction> actions,
  // 选中目标在屏幕上的顶边。传入时为目标留出可见空间。
  double? targetTop,
  bool Function()? canPerformAction,
}) async {
  final colors = Theme.of(context).extension<AppColors>()!;
  final onSurface = Theme.of(context).colorScheme.onSurface;
  final screen = MediaQuery.of(context);
  // 单行 ListTile 通常高 56，加分隔、底边和至少一行目标内容。
  final bottomSpace = actions.length * 57 + 5 + 28;
  final atTop =
      targetTop != null &&
      targetTop > screen.size.height / 2 &&
      screen.size.height - targetTop < bottomSpace;

  Widget buildSheet(BuildContext ctx) {
    void dismissOnSwipe(DragEndDetails details) {
      if ((details.primaryVelocity?.abs() ?? 0) > 120) {
        Navigator.of(ctx).pop();
      }
    }

    Widget fitMenu(Widget child) {
      if (targetTop == null) return child;
      // 横屏或字体放大时让菜单内部滚动，原列表不移动。
      final available = atTop
          ? targetTop - screen.padding.top - 4
          : screen.size.height - targetTop - 28;
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: available.clamp(0.0, double.infinity),
        ),
        child: SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: child,
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: dismissOnSwipe,
      onVerticalDragEnd: atTop ? dismissOnSwipe : null,
      child: fitMenu(
        Container(
          decoration: BoxDecoration(
            color: colors.common.surface,
            borderRadius: atTop
                ? const BorderRadius.vertical(bottom: Radius.circular(14))
                : const BorderRadius.vertical(top: Radius.circular(14)),
          ),
          padding: const EdgeInsets.only(bottom: 5),
          child: Material(
            type: MaterialType.transparency,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ...List.generate(actions.length, (i) {
                  final action = actions[i];
                  return Column(
                    children: [
                      ListTile(
                        leading: action.icon != null
                            ? Icon(
                                action.icon,
                                color: action.destructive
                                    ? Colors.red
                                    : onSurface,
                                size: 22,
                              )
                            : null,
                        title: Text(
                          action.label,
                          textAlign: action.icon == null
                              ? TextAlign.center
                              : TextAlign.start,
                          style: TextStyle(
                            fontSize: 16,
                            color: action.destructive ? Colors.red : onSurface,
                          ),
                        ),
                        onTap: () {
                          HapticFeedback.lightImpact();
                          Navigator.of(ctx).pop();
                          if (canPerformAction?.call() ?? true) action.onTap();
                        },
                      ),
                      if (i < actions.length - 1)
                        Divider(
                          height: 1,
                          indent: action.icon == null ? 0 : 56,
                          color: colors.common.divider,
                        ),
                    ],
                  );
                }),
              ],
            ),
          ),
        ),
      ),
    );
  }

  if (atTop) {
    await showDialog<void>(
      context: context,
      useRootNavigator: false,
      barrierColor: Colors.black38,
      builder: (ctx) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: buildSheet(ctx),
        ),
      ),
    );
    return;
  }
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    useSafeArea: false,
    barrierColor: targetTop == null ? null : Colors.black38,
    builder: (ctx) =>
        SafeArea(top: false, bottom: false, child: buildSheet(ctx)),
  );
}

/// 底部单选选择器
Future<T?> showAppSelectorSheet<T>({
  required BuildContext context,
  required String title,
  required List<T> options,
  required String Function(T) labelBuilder,
  required T? selected,
}) async {
  final colors = Theme.of(context).extension<AppColors>()!;
  final onSurface = Theme.of(context).colorScheme.onSurface;

  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Material(
          color: colors.common.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    color: colors.common.trailingIcon,
                  ),
                ),
              ),
              Divider(height: 1, color: colors.common.divider),
              ...List.generate(options.length, (i) {
                final option = options[i];
                final isSelected = option == selected;
                return Column(
                  children: [
                    ListTile(
                      leading: Icon(
                        isSelected
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: isSelected
                            ? colors.common.green
                            : colors.common.trailingIcon,
                        size: 20,
                      ),
                      title: Text(
                        labelBuilder(option),
                        style: TextStyle(fontSize: 16, color: onSurface),
                      ),
                      onTap: () {
                        HapticFeedback.lightImpact();
                        Navigator.of(ctx).pop(option);
                      },
                    ),
                    if (i < options.length - 1)
                      Divider(
                        height: 1,
                        indent: 56,
                        color: colors.common.divider,
                      ),
                  ],
                );
              }),
            ],
          ),
        ),
      ),
    ),
  );
}
