import 'package:flutter/material.dart';

/// The Kivoo K logo, picked opposite the current theme's brightness so it
/// always has contrast: the light (white-background) logo on a dark theme,
/// the dark logo on a light theme. The light logo is the default — the app
/// itself defaults to a dark theme.
class KivooLogo extends StatelessWidget {
  const KivooLogo({super.key, this.width = 128, this.height = 128});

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
