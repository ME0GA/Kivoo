import 'package:flutter/material.dart';

/// The one responsive helper for the app (m34 / n7).
///
/// Previously every screen invented its own phone thresholds (<340 / <360 /
/// <390 / <420); wide web/desktop windows had no breakpoint at all. Screens
/// should branch on these values instead of adding new thresholds.
class KivooResponsive {
  KivooResponsive._();

  /// Desktop / wide-web breakpoint (m34).
  static const double desktopBreakpoint = 720;

  /// Max content width for centred wide-screen layouts.
  static const double maxContentWidth = 720;

  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= desktopBreakpoint;

  static bool isWide(double width) => width >= desktopBreakpoint;

  /// Hub grid columns: 1 narrow phone, 2 phones, 3 wide, 4 desktop (M22).
  static int hubColumns(double width) {
    if (width >= 1000) return 4;
    if (width >= desktopBreakpoint) return 3;
    if (width > 340) return 2;
    return 1;
  }

  /// Centres [child] and caps it at [maxContentWidth] on wide screens.
  static Widget centered({required Widget child, double? maxWidth}) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth ?? maxContentWidth),
        child: child,
      ),
    );
  }
}
