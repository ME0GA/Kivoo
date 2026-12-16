import 'package:flutter/material.dart';

/// The Kivoo wordmark ("kiv" plus the merged oo mark), picked opposite the
/// current theme's brightness so it always has contrast: the light wordmark
/// on a dark theme, the dark one on a light theme. The light wordmark is the
/// default — the app itself defaults to a dark theme.
///
/// The asset is 942x400, so the default box is wordmark-shaped; BoxFit.contain
/// keeps it from stretching if a call site passes another shape.
class KivooLogo extends StatelessWidget {
  const KivooLogo({super.key, this.width = 220, this.height = 94});

  final double width;
  final double height;

  /// The bundled logo asset for a given theme brightness.
  static String assetForBrightness(Brightness brightness) =>
      brightness == Brightness.dark
          ? 'assets/images/kivoo_logo_light.png'
          : 'assets/images/kivoo_logo_dark.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      assetForBrightness(Theme.of(context).brightness),
      width: width,
      height: height,
      fit: BoxFit.contain,
    );
  }
}
