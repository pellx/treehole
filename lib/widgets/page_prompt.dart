import 'package:flutter/material.dart';

/// 将提示组的中心放在页面主体高度的 46% 处，空间不足时允许滚动。
class PagePrompt extends StatelessWidget {
  const PagePrompt({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight * 0.92),
          child: Center(child: child),
        ),
      ),
    );
  }
}
