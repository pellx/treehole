/// 广场页顶部下拉刷新球的交互与视觉参数。
///
/// 交互过程：
///   1. 列表在最顶部时，从屏幕任意位置向下滑动。
///   2. 随着下拉距离增加，刷新球从屏幕左上角外逐渐滑入，直到下拉距离达到
///      `ball.pullThreshold` 时球完全显示并停在左上角
///      （左偏移 `ball.leftFinalInset`，上偏移 `ball.topFinalInset`）。
///   3. 继续下拉不再改变球的位置（进度被钳制在 1.0）。
///   4. 松手时如果进度 ≥ 1.0，触发刷新并显示加载指示器；否则球收回。
class SquareRefreshTheme {
  const SquareRefreshTheme._();

  static const ball = (
    // 需要下拉多少像素，刷新球才算完全拉出并触发刷新。
    pullThreshold: 150.0,
    // 刷新球直径。
    size: 48.0,
    // 刷新球完全拉出后，球左侧到屏幕左边缘的距离。
    leftFinalInset: 16.0,
    // 刷新球完全拉出后，球顶部到屏幕顶部的距离（在 SafeArea 内，即状态栏下方）。
    topFinalInset: 50.0,
    // 刷新球阴影的不透明度。
    shadowOpacity: 0.15,
    // 刷新图标的大小。
    iconSize: 24.0,
  );

  static const indicator = (
    // 加载指示器的大小。
    size: 22.0,
    // 加载指示器的描边宽度。
    strokeWidth: 2.0,
  );
}
