import 'package:flutter/material.dart';

/// Lays the pool world out on the height it was drawn and approved at,
/// then scales the result down to the viewport when the viewport is
/// shorter.
///
/// The pool screens are drawn on a 844 x 390 canvas. A phone in
/// landscape is smaller than that: a 1080 x 2400 screen at a device
/// pixel ratio of 3 is 800 x 360 logical, 30 px shorter than the
/// canvas. The hub sizes itself off the canvas height (see
/// [PoolHubLayout]) and copes, but the splash is a column of
/// fixed-pixel lines and did not: it overflowed by 98 px at 800 x 360
/// and by 68 px even at the full 844 x 390.
///
/// So this widget gives the subtree the design height and scales it to
/// the real one. Width is left alone - every pool screen either flexes
/// it or centres inside it - and the scale only ever goes down: at or
/// above the design height the child is laid out exactly as before, so
/// the approved desktop and tablet look does not change.
class PoolFitCanvas extends StatelessWidget {
  const PoolFitCanvas({
    super.key,
    required this.child,
    this.designHeight = kPoolDesignHeight,
  });

  final Widget child;
  final double designHeight;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final width = constraints.maxWidth;
        if (!height.isFinite ||
            !width.isFinite ||
            height <= 0 ||
            width <= 0 ||
            height >= designHeight) {
          return child;
        }
        final k = height / designHeight;
        // The child is laid out on a canvas of the same *proportion*
        // the real viewport has, so the fit is exact: width / k at the
        // design height, scaled by k, lands on the real width and
        // height with nothing cropped and no letterbox.
        final canvas = SizedBox(
          width: width / k,
          height: designHeight,
          // Children that measure themselves against MediaQuery (the
          // hub's side menu does) must see the canvas, not the screen,
          // or they come out a scale too small.
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              size: Size(width / k, designHeight),
            ),
            child: child,
          ),
        );
        return FittedBox(fit: BoxFit.contain, child: canvas);
      },
    );
  }
}

/// The canvas every pool screen is drawn on: 844 x 390.
const double kPoolDesignHeight = 390;
