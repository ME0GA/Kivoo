import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The winter pool hall behind the hub, in Kivoo's palette.
///
/// The reference lobby sits on a snowbound hall with a red table in the
/// foreground. This draws the same scene in violet so it belongs to
/// Kivoo: a lit back wall with windows, snow banks along the floor, the
/// near edge of a table silhouette across the bottom, and a warm lamp
/// glow from above. Everything is painted, no image asset.
class PoolHubHallPainter extends CustomPainter {
  const PoolHubHallPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Back wall.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF1A1030), Color(0xFF2A1440), Color(0xFF120A22)]
              : const [Color(0xFFEDE7FA), Color(0xFFD8CCF2), Color(0xFFC3B4E6)],
        ).createShader(Offset.zero & size),
    );

    // Lamp glow from the ceiling.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 1.1,
          colors: [
            const Color(0xFF8B5CF6).withValues(alpha: dark ? 0.35 : 0.22),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size),
    );

    // Two tall windows with a warm light behind them.
    final winPaint = Paint()
      ..color = const Color(0xFFFFD79A).withValues(alpha: dark ? 0.20 : 0.35);
    for (final fx in <double>[0.16, 0.74]) {
      final rect = Rect.fromLTWH(w * fx, h * 0.06, w * 0.10, h * 0.42);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(w * 0.008)),
        winPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(w * 0.008)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, w * 0.002)
          ..color = const Color(0xFF3A1E5C).withValues(alpha: 0.55),
      );
      // Mullions.
      canvas.drawLine(
        Offset(rect.center.dx, rect.top),
        Offset(rect.center.dx, rect.bottom),
        Paint()
          ..color = const Color(0xFF3A1E5C).withValues(alpha: 0.35)
          ..strokeWidth = math.max(1.0, w * 0.0015),
      );
    }

    // Snow banks along the floor.
    final snow = Path()
      ..moveTo(0, h * 0.86)
      ..quadraticBezierTo(w * 0.14, h * 0.78, w * 0.30, h * 0.86)
      ..quadraticBezierTo(w * 0.46, h * 0.93, w * 0.62, h * 0.85)
      ..quadraticBezierTo(w * 0.80, h * 0.76, w, h * 0.86)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      snow,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFFCFC6E8), Color(0xFF8E86B8)]
              : const [Color(0xFFFFFFFF), Color(0xFFD8D2EE)],
        ).createShader(Rect.fromLTWH(0, h * 0.76, w, h * 0.24)),
    );

    // The table silhouette across the bottom, like the reference's red
    // table in the foreground.
    final tableTop = h * 0.90;
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop, w, h - tableTop),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF7A1030), Color(0xFF3A0818)]
              : const [Color(0xFFE03A5E), Color(0xFF9C1030)],
        ).createShader(Rect.fromLTWH(0, tableTop, w, h - tableTop)),
    );
    // Its near rail with a violet-lit cushion line.
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop, w, math.max(2.0, h * 0.012)),
      Paint()..color = const Color(0xFFB98A5A).withValues(alpha: 0.85),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop + h * 0.012, w, math.max(1.0, h * 0.006)),
      Paint()..color = const Color(0xFF8B5CF6).withValues(alpha: 0.55),
    );

    // Vignette so the cards read.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.0,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: dark ? 0.45 : 0.20),
          ],
          stops: const [0.55, 1.0],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant PoolHubHallPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// The light in the room, painted over the hall: a soft radial glow
/// behind the card row, a vignette that darkens the corners, and the
/// floor line where the hall meets the wall. The reference's lobby is
/// lit this way — one pool of light on the cards, dark at the edges.
class PoolHubLightingPainter extends CustomPainter {
  const PoolHubLightingPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final w = size.width;
    final h = size.height;

    // Glow behind the cards.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, 0.05),
          radius: 0.75,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.10 : 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // Floor line: the wall meets the floor behind the boxes row.
    final floorY = h * 0.74;
    canvas.drawRect(
      Rect.fromLTWH(0, floorY, w, h - floorY),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: dark ? 0.22 : 0.10),
            Colors.black.withValues(alpha: dark ? 0.38 : 0.18),
          ],
        ).createShader(Rect.fromLTWH(0, floorY, w, h - floorY)),
    );
    canvas.drawLine(
      Offset(0, floorY),
      Offset(w, floorY),
      Paint()
        ..color = Colors.white.withValues(alpha: dark ? 0.10 : 0.30)
        ..strokeWidth = math.max(1, h * 0.004),
    );

    // Vignette.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.95,
          colors: [
            Colors.transparent,
            Colors.transparent,
            Colors.black.withValues(alpha: dark ? 0.42 : 0.20),
          ],
          stops: const [0.0, 0.62, 1.0],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(PoolHubLightingPainter old) => old.dark != dark;
}


/// Honest countdown cycles for the two hub tiles.
///
/// Break Now runs on a daily cycle and Limited Hoard on a weekly one,
/// both anchored to the calendar rather than to a number stored once:
/// the countdown is always the real time until the next local reset, so
/// it cannot drift and it survives a reload without any storage.
class PoolHubCycles {
  const PoolHubCycles._();

  /// Time until the next local midnight.
  static Duration untilDailyReset(DateTime now) {
    final next = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    return next.difference(now);
  }

  /// Time until the next Monday 00:00 local.
  static Duration untilWeeklyReset(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final daysToMonday = (DateTime.monday - today.weekday + 7) % 7;
    final next = today.add(Duration(days: daysToMonday == 0 ? 7 : daysToMonday));
    return next.difference(now);
  }
}
