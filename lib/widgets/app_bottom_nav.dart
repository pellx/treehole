import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/common/bottom_nav_theme.dart';
import '../theme/common/app_colors.dart';

/// 应用底部导航栏：纯文字 tab + 中央发布按钮
class AppBottomNav extends StatelessWidget {
  final int
  currentIndex; // 0..3 对应 [labels[0], labels[1], labels[2], labels[3]]
  final ValueChanged<int> onTap;
  final VoidCallback onPublishTap;
  final int unreadCount;
  final bool hasUnread;
  final List<String> labels; // 长度固定为 4

  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.onPublishTap,
    required this.labels,
    this.unreadCount = 0,
    this.hasUnread = false,
  }) : assert(labels.length == 4);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final isLight = Theme.of(context).brightness == Brightness.light;
    final bg = isLight
        ? BottomNavTheme.backgroundLight
        : BottomNavTheme.backgroundDark;
    final divider = colors.common.divider;

    return Container(
      decoration: BoxDecoration(
        color: bg,
        border: Border(top: BorderSide(color: divider, width: 0.5)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: BottomNavTheme.bar.height,
          child: Row(
            children: [
              _navItem(context, 0, labels[0]),
              _navItem(context, 1, labels[1]),
              _publishButton(context),
              _navItem(context, 2, labels[2]),
              _navItem(context, 3, labels[3]),
            ],
          ),
        ),
      ),
    );
  }

  Widget _navItem(BuildContext context, int logicalIndex, String label) {
    final selected = logicalIndex == currentIndex;
    final isLight = Theme.of(context).brightness == Brightness.light;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.lightImpact();
          onTap(logicalIndex);
        },
        child: Center(
          child: Badge(
            alignment: BottomNavTheme.messageBadge.alignment,
            largeSize: unreadCount > 0
                ? BottomNavTheme.messageBadge.size
                : BottomNavTheme.messageBadge.dotSize,
            textStyle: const TextStyle(
              fontSize: BottomNavTheme.messageBadgeFontSize,
            ),
            padding: unreadCount > 0
                ? const EdgeInsets.symmetric(
                    horizontal: BottomNavTheme.messageBadgeHorizontalPadding,
                  )
                : EdgeInsets.zero,
            offset: const Offset(
              BottomNavTheme.messageBadgeOffsetX,
              BottomNavTheme.messageBadgeOffsetY,
            ),
            isLabelVisible: logicalIndex == 2 && (unreadCount > 0 || hasUnread),
            label: unreadCount > 0
                ? Text(unreadCount > 99 ? '99+' : unreadCount.toString())
                : const SizedBox.shrink(),
            child: Text(
              label,
              style: TextStyle(
                fontSize: BottomNavTheme.bar.labelFontSize,
                fontWeight: BottomNavTheme.bar.labelFontWeight,
                color: selected
                    ? (isLight
                          ? BottomNavTheme.colors.selectedLabelLight
                          : BottomNavTheme.colors.selectedLabelDark)
                    : (isLight
                          ? BottomNavTheme.colors.unselectedLabelLight
                          : BottomNavTheme.colors.unselectedLabelDark),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _publishButton(BuildContext context) {
    final isLight = Theme.of(context).brightness == Brightness.light;
    final buttonColor = isLight
        ? BottomNavTheme.publishButton.colorLight
        : BottomNavTheme.publishButton.colorDark;

    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.mediumImpact();
          onPublishTap();
        },
        child: Center(
          child: Container(
            width: BottomNavTheme.publishButton.width,
            height: BottomNavTheme.publishButton.height,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(
                BottomNavTheme.publishButton.borderRadius,
              ),
              border: Border.all(
                color: buttonColor,
                width: BottomNavTheme.publishButton.borderWidth,
              ),
            ),
            child: _plusIcon(buttonColor),
          ),
        ),
      ),
    );
  }

  /// 自定义加号，线段粗细与边框完全一致
  Widget _plusIcon(Color color) {
    final lineWidth = BottomNavTheme.publishButton.borderWidth;
    final lineLength = 14.0;
    final radius = BorderRadius.circular(lineWidth / 2);

    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: lineLength,
          height: lineWidth,
          decoration: BoxDecoration(color: color, borderRadius: radius),
        ),
        Container(
          width: lineWidth,
          height: lineLength,
          decoration: BoxDecoration(color: color, borderRadius: radius),
        ),
      ],
    );
  }
}
