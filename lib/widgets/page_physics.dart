import 'package:flutter/widgets.dart';
import '../theme/post/image_overlay_theme.dart';

class FastPageScrollPhysics extends PageScrollPhysics {
  @override
  FastPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return FastPageScrollPhysics(parent: buildParent(ancestor));
  }

  @override
  SpringDescription get spring => SpringDescription.withDampingRatio(
        mass: ImageOverlayTheme.pageSnap.mass,
        stiffness: ImageOverlayTheme.pageSnap.stiffness,
        ratio: ImageOverlayTheme.pageSnap.dampingRatio,
      );

  const FastPageScrollPhysics({super.parent});
}
