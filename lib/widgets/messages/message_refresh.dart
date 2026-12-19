import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/common/app_colors.dart';
import '../../theme/square/square_refresh_theme.dart';
import '../app_toast.dart';

/// 包裹纵向列表（空态也使用可滚动视图），刷新球只叠加，不改变列表布局。
class MessageRefresh extends StatefulWidget {
  const MessageRefresh({
    super.key,
    required this.onRefresh,
    required this.child,
    this.headerHeight = 0,
  });

  final Future<void> Function() onRefresh;
  final Widget child;

  /// 列表上方已占用的安全区内高度；广场的刷新球坐标以安全区顶部为原点。
  final double headerHeight;

  @override
  MessageRefreshState createState() => MessageRefreshState();
}

class MessageRefreshState extends State<MessageRefresh> {
  int? _pointer;
  double _startY = 0;
  double _currentY = 0;
  double _progress = 0;
  bool _dragging = false;
  bool _haptic = false;
  bool _refreshing = false;

  // 由 Scrollable 判定是否为从顶端开始的纵向拖动；记录手指原始位移，
  // 避免把拖动识别前的距离从广场的触发阈值中扣掉，也不拦截列表项的点击。
  bool _onScroll(ScrollNotification event) {
    if (_pointer == null ||
        event.depth != 0 ||
        event.metrics.axisDirection != AxisDirection.down) {
      return false;
    }
    if (event is ScrollStartNotification && event.dragDetails != null) {
      _dragging = event.metrics.extentBefore == 0;
      if (_dragging) _updatePull();
    } else if (_dragging && event.metrics.extentBefore > 0) {
      _cancel();
    }
    return false;
  }

  void _updatePull() {
    final progress =
        ((_currentY - _startY) / SquareRefreshTheme.ball.pullThreshold).clamp(
          0.0,
          1.0,
        );
    if (progress == _progress) return;
    if (progress == 1 && !_haptic) {
      _haptic = true;
      HapticFeedback.mediumImpact();
    }
    setState(() => _progress = progress);
  }

  void _cancel() {
    _pointer = null;
    _dragging = false;
    _haptic = false;
    if (!_refreshing && _progress != 0) setState(() => _progress = 0);
  }

  /// 更多菜单与松手刷新共用同一入口，进行中不重复发请求。
  Future<void> refresh() async {
    if (_refreshing || !mounted) return;
    _cancel();
    setState(() {
      _refreshing = true;
      _progress = 1;
    });
    try {
      await widget.onRefresh();
    } catch (_) {
      if (mounted) showAppToast(context, message: '消息刷新失败，请稍后重试');
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (mounted) {
        setState(() {
          _refreshing = false;
          _progress = 0;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    const ball = SquareRefreshTheme.ball;
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        Listener(
          onPointerDown: (event) {
            if (_refreshing) return;
            if (_pointer != null) return _cancel();
            _pointer = event.pointer;
            _startY = _currentY = event.position.dy;
          },
          onPointerMove: (event) {
            if (event.pointer != _pointer) return;
            _currentY = event.position.dy;
            if (_dragging) _updatePull();
          },
          onPointerCancel: (event) {
            if (event.pointer == _pointer) _cancel();
          },
          onPointerUp: (event) {
            if (event.pointer != _pointer) return;
            if (_dragging && _progress == 1) {
              unawaited(refresh());
            } else {
              _cancel();
            }
          },
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context).copyWith(
                overscroll: false,
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
              ),
              child: widget.child,
            ),
          ),
        ),
        if (_progress > 0)
          // 仅刷新球可画到顶栏上，裁切到安全区边界，不遮挡顶栏点击。
          Positioned.fill(
            top: -widget.headerHeight,
            child: IgnorePointer(
              child: Stack(
                children: [
                  Positioned(
                    left:
                        -ball.size +
                        (ball.size + ball.leftFinalInset) * _progress,
                    top:
                        -ball.size +
                        (ball.size + ball.topFinalInset) * _progress,
                    child: Opacity(
                      opacity: _progress,
                      child: _buildBall(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildBall(BuildContext context) {
    const ball = SquareRefreshTheme.ball;
    const indicator = SquareRefreshTheme.indicator;
    final colors = Theme.of(context).extension<AppColors>()!.common;
    return Container(
      key: const Key('message-refresh-ball'),
      width: ball.size,
      height: ball.size,
      decoration: BoxDecoration(
        color: colors.surface,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: colors.onSurface.withValues(alpha: ball.shadowOpacity),
            blurRadius: 8,
            offset: const Offset(2, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: _refreshing
          ? SizedBox.square(
              dimension: indicator.size,
              child: CircularProgressIndicator(
                strokeWidth: indicator.strokeWidth,
                color: colors.green,
                semanticsLabel: '正在刷新消息',
              ),
            )
          : Icon(Icons.refresh, size: ball.iconSize, color: colors.green),
    );
  }
}
