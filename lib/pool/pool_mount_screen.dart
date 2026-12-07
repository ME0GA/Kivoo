import 'package:flutter/material.dart';

/// The hub exactly as the reference art draws it: the header band and the
/// bottom bar at their reference proportions, the felt band between them
/// taking the whole difference between the reference aspect and the phone's.
/// Nothing here is redrawn - the three bands are the art itself, so the
/// screen matches the reference pixel for pixel.
class PoolMountScreen extends StatelessWidget {
  const PoolMountScreen({super.key});

  /// Reference is 1600x695, sliced at the header's bottom edge (156) and
  /// the bottom bar's top edge (543).
  static const double _refWidth = 1600;
  static const double _headerHeight = 156;
  static const double _barHeight = 152;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final double w = box.maxWidth;
        final double header = _headerHeight / _refWidth * w;
        final double bar = _barHeight / _refWidth * w;
        final double felt = (box.maxHeight - header - bar).clamp(0.0, 1e6);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Column(
              children: <Widget>[
                Image.asset(
                  'assets/hub/mount_header.png',
                  width: w,
                  height: header,
                  fit: BoxFit.fill,
                ),
                Image.asset(
                  'assets/hub/mount_mid.png',
                  width: w,
                  height: felt,
                  fit: BoxFit.fill,
                ),
                Image.asset(
                  'assets/hub/mount_bar.png',
                  width: w,
                  height: bar,
                  fit: BoxFit.fill,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
