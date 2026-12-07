import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_engine.dart';

/// Procedural Kivoo pool table art.
///
/// The table used to be a photo (`assets/pool/pool_table_beige.webp`)
/// hue-shifted to violet, which read flat: no depth in the rails, no
/// cushion bevel, no pocket jaws, and the photo had to be nudged onto
/// the physics pockets with a hand-tuned rect. This draws the whole
/// table from geometry in table units instead, so it stays sharp at
/// any size, the pockets land on the physics pockets exactly, and the
/// rail / cushion / pocket structure reads like a real table.
///
/// Units: the playfield is 0..[poolTableWidth] x 0..[poolTableHeight]
/// (100 x 50). The wooden rail band is [railBand] units wide outside
/// that, and the cushions sit inside the rail band with their nose on
/// the playfield edge.
class PoolTableArt {
  const PoolTableArt._();

  /// Width of the wooden rail band, in table units.
  static const double railBand = 4.0;

  /// How far the cushion body sits inside the rail band.
  static const double cushionDepth = 1.55;

  static const Color _woodLight = Color(0xFF4B2B6D);
  static const Color _woodMid = Color(0xFF331C4C);
  static const Color _woodDark = Color(0xFF1A0E28);
  static const Color _gold = Color(0xFFD9B45A);
  static const Color _feltCentre = Color(0xFF7C3AED);
  static const Color _feltMid = Color(0xFF5B21B6);
  static const Color _feltEdge = Color(0xFF330C66);
  static const Color _rubberLit = Color(0xFF452F66);
  static const Color _rubberDark = Color(0xFF1C1030);
  static const Color _leather = Color(0xFF150C20);

  /// Paint the whole table (frame, rails, cushions, felt, pockets).
  /// [toPx] maps a table-space point to screen pixels, [s] is pixels
  /// per table unit.
  static void paintTable(
    Canvas canvas, {
    required Offset Function(double x, double y) toPx,
    required double s,
  }) {
    _paintFrame(canvas, toPx, s);
    _paintRails(canvas, toPx, s);
    _paintFelt(canvas, toPx, s);
    _paintCushions(canvas, toPx, s);
    _paintPockets(canvas, toPx, s);
  }

  static void _paintFrame(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    final frame = Rect.fromPoints(
      toPx(-railBand, -railBand),
      toPx(w + railBand, h + railBand),
    );
    final frameRR = RRect.fromRectAndRadius(frame, Radius.circular(2.6 * s));

    // Body: dark plum wood, lit from the top-left.
    canvas.drawRRect(
      frameRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_woodMid, _woodLight, _woodDark, _woodMid],
          stops: [0.0, 0.38, 0.76, 1.0],
        ).createShader(frame),
    );

    // Bevel: a light edge top-left, a dark edge bottom-right.
    canvas.drawRRect(
      frameRR.deflate(0.45 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 0.9 * s)
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.18),
            Colors.white.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.45),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(frame),
    );

    // Gold inlay: two pinstripes following the frame.
    final inlay = RRect.fromRectAndRadius(
      frame.deflate(1.15 * s),
      Radius.circular(2.0 * s),
    );
    canvas.drawRRect(
      inlay,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, 0.32 * s)
        ..color = _gold.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      inlay.deflate(0.55 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, 0.13 * s)
        ..color = _gold.withValues(alpha: 0.26),
    );
  }

  static void _paintRails(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    const outer = railBand - 0.95;
    const inner = cushionDepth;

    _railBand(
      canvas,
      Rect.fromPoints(toPx(-outer, -outer), toPx(w + outer, -inner)),
      s,
      vertical: true,
      outwardTop: true,
    );
    _railBand(
      canvas,
      Rect.fromPoints(toPx(-outer, h + inner), toPx(w + outer, h + outer)),
      s,
      vertical: true,
      outwardTop: false,
    );
    _railBand(
      canvas,
      Rect.fromPoints(toPx(-outer, -inner), toPx(-inner, h + inner)),
      s,
      vertical: false,
      outwardTop: true,
    );
    _railBand(
      canvas,
      Rect.fromPoints(toPx(w + inner, -inner), toPx(w + outer, h + inner)),
      s,
      vertical: false,
      outwardTop: false,
    );

    // Diamond sights: gold lozenges inlaid in the rail top.
    final sights = <Offset>[];
    for (final fx in <double>[0.125, 0.25, 0.375, 0.625, 0.75, 0.875]) {
      sights.add(Offset(w * fx, -outer / 2 - inner / 2));
      sights.add(Offset(w * fx, h + outer / 2 + inner / 2));
    }
    for (final fy in <double>[0.25, 0.5, 0.75]) {
      sights.add(Offset(-outer / 2 - inner / 2, h * fy));
      sights.add(Offset(w + outer / 2 + inner / 2, h * fy));
    }
    final sightPaint = Paint()..color = _gold.withValues(alpha: 0.70);
    for (final o in sights) {
      final c = toPx(o.dx, o.dy);
      final d = 0.30 * s;
      final path = Path()
        ..moveTo(c.dx, c.dy - d)
        ..lineTo(c.dx + d, c.dy)
        ..lineTo(c.dx, c.dy + d)
        ..lineTo(c.dx - d, c.dy)
        ..close();
      canvas.drawPath(path, sightPaint);
    }
  }

  static void _railBand(
    Canvas canvas,
    Rect rect,
    double s, {
    required bool vertical,
    required bool outwardTop,
  }) {
    if (rect.width <= 0 || rect.height <= 0) return;
    final begin = vertical
        ? (outwardTop ? Alignment.topCenter : Alignment.bottomCenter)
        : (outwardTop ? Alignment.centerLeft : Alignment.centerRight);
    final end = vertical
        ? (outwardTop ? Alignment.bottomCenter : Alignment.topCenter)
        : (outwardTop ? Alignment.centerRight : Alignment.centerLeft);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: const [_woodLight, _woodMid, _woodDark],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );
    // Grain: a few long strokes along the rail.
    final grain = Paint()
      ..color = Colors.black.withValues(alpha: 0.10)
      ..strokeWidth = math.max(0.5, 0.10 * s);
    for (var i = 1; i <= 3; i++) {
      final t = i / 4.0;
      if (vertical) {
        final y = rect.top + rect.height * t;
        canvas.drawLine(
          Offset(rect.left + rect.width * 0.02, y),
          Offset(rect.right - rect.width * 0.02, y),
          grain,
        );
      } else {
        final x = rect.left + rect.width * t;
        canvas.drawLine(
          Offset(x, rect.top + rect.height * 0.02),
          Offset(x, rect.bottom - rect.height * 0.02),
          grain,
        );
      }
    }
    // Top-edge catch light.
    final light = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..strokeWidth = math.max(0.6, 0.16 * s);
    if (vertical) {
      final y = outwardTop ? rect.top + 0.2 * s : rect.bottom - 0.2 * s;
      canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), light);
    } else {
      final x = outwardTop ? rect.left + 0.2 * s : rect.right - 0.2 * s;
      canvas.drawLine(Offset(x, rect.top), Offset(x, rect.bottom), light);
    }
  }

  static void _paintFelt(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    final felt = Rect.fromPoints(toPx(0, 0), toPx(w, h));

    // Base cloth: violet, brighter in the middle, deeper at the rails.
    canvas.drawRect(
      felt,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.12),
          radius: 0.95,
          colors: [_feltCentre, _feltMid, _feltEdge],
          stops: [0.0, 0.55, 1.0],
        ).createShader(felt),
    );

    // Light pool from the lamp above the table.
    canvas.drawRect(
      felt,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.08, -0.42),
          radius: 0.85,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 1.0],
        ).createShader(felt),
    );

    // Cloth sheen: a very light diagonal sweep so the felt is not flat.
    canvas.drawRect(
      felt,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.045),
            Colors.white.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.05),
          ],
          stops: const [0.0, 0.5, 1.0],
        ).createShader(felt),
    );

    // Inner shadow where the cloth meets the cushions.
    final edge = 1.1 * s;
    final shadowColour = Colors.black.withValues(alpha: 0.22);
    final clear = Colors.black.withValues(alpha: 0.0);
    canvas.drawRect(
      Rect.fromLTWH(felt.left, felt.top, felt.width, edge),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [shadowColour, clear],
        ).createShader(Rect.fromLTWH(felt.left, felt.top, felt.width, edge)),
    );
    canvas.drawRect(
      Rect.fromLTWH(felt.left, felt.bottom - edge, felt.width, edge),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [shadowColour, clear],
        ).createShader(
          Rect.fromLTWH(felt.left, felt.bottom - edge, felt.width, edge),
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(felt.left, felt.top, edge, felt.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [shadowColour, clear],
        ).createShader(Rect.fromLTWH(felt.left, felt.top, edge, felt.height)),
    );
    canvas.drawRect(
      Rect.fromLTWH(felt.right - edge, felt.top, edge, felt.height),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerRight,
          end: Alignment.centerLeft,
          colors: [shadowColour, clear],
        ).createShader(
          Rect.fromLTWH(felt.right - edge, felt.top, edge, felt.height),
        ),
    );
  }

  static void _paintCushions(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    const midGap = 3.4;
    const cornerTaper = 2.2;

    // Long rails: two segments each, split around the side pocket.
    _cushion(
      canvas,
      toPx,
      s,
      Offset(0.6, -cushionDepth),
      Offset(w / 2 - midGap, -cushionDepth),
      Offset(w / 2 - midGap - 1.0, 0),
      Offset(0.6 + 1.6, 0),
      Alignment.topCenter,
      Alignment.bottomCenter,
    );
    _cushion(
      canvas,
      toPx,
      s,
      Offset(w / 2 + midGap, -cushionDepth),
      Offset(w - 0.6, -cushionDepth),
      Offset(w - 0.6 - 1.6, 0),
      Offset(w / 2 + midGap + 1.0, 0),
      Alignment.topCenter,
      Alignment.bottomCenter,
    );
    _cushion(
      canvas,
      toPx,
      s,
      Offset(0.6, h + cushionDepth),
      Offset(w / 2 - midGap, h + cushionDepth),
      Offset(w / 2 - midGap - 1.0, h),
      Offset(0.6 + 1.6, h),
      Alignment.bottomCenter,
      Alignment.topCenter,
    );
    _cushion(
      canvas,
      toPx,
      s,
      Offset(w / 2 + midGap, h + cushionDepth),
      Offset(w - 0.6, h + cushionDepth),
      Offset(w - 0.6 - 1.6, h),
      Offset(w / 2 + midGap + 1.0, h),
      Alignment.bottomCenter,
      Alignment.topCenter,
    );

    // Short rails: one segment each.
    _cushion(
      canvas,
      toPx,
      s,
      Offset(-cushionDepth, 1.2),
      Offset(-cushionDepth, h - 1.2),
      Offset(0, h - 1.2 - cornerTaper),
      Offset(0, 1.2 + cornerTaper),
      Alignment.centerLeft,
      Alignment.centerRight,
    );
    _cushion(
      canvas,
      toPx,
      s,
      Offset(w + cushionDepth, 1.2),
      Offset(w + cushionDepth, h - 1.2),
      Offset(w, h - 1.2 - cornerTaper),
      Offset(w, 1.2 + cornerTaper),
      Alignment.centerRight,
      Alignment.centerLeft,
    );
  }

  static void _cushion(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
    Offset outerA,
    Offset outerB,
    Offset noseB,
    Offset noseA,
    Alignment begin,
    Alignment end,
  ) {
    final path = Path()
      ..moveTo(toPx(outerA.dx, outerA.dy).dx, toPx(outerA.dx, outerA.dy).dy)
      ..lineTo(toPx(outerB.dx, outerB.dy).dx, toPx(outerB.dx, outerB.dy).dy)
      ..lineTo(toPx(noseB.dx, noseB.dy).dx, toPx(noseB.dx, noseB.dy).dy)
      ..lineTo(toPx(noseA.dx, noseA.dy).dx, toPx(noseA.dx, noseA.dy).dy)
      ..close();
    final bounds = path.getBounds();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: begin,
          end: end,
          colors: const [_rubberLit, _rubberDark],
        ).createShader(bounds),
    );
    // Nose catch light: the top of the rubber catches the lamp.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, 0.22 * s)
        ..color = Colors.white.withValues(alpha: 0.14),
    );
  }

  static void _paintPockets(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    for (final p in poolPockets) {
      final c = toPx(p.x, p.y);
      final r = math.max(p.radius * 1.22 * s, 2.0);
      final jaw = Rect.fromCircle(center: c, radius: r * 1.5);

      // Jaw shadow: the pocket darkens the felt and the rail around it.
      canvas.drawCircle(
        c,
        r * 1.5,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.black.withValues(alpha: 0.55),
              Colors.black.withValues(alpha: 0.0),
            ],
            stops: const [0.62, 1.0],
          ).createShader(jaw),
      );

      // The hole itself.
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, 0.35),
            radius: 1.0,
            colors: const [Color(0xFF0C0716), Colors.black],
            stops: const [0.0, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );

      // Leather rim + a thin catch light on the inner edge.
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, 0.55 * s)
          ..color = _leather,
      );
      canvas.drawCircle(
        c,
        r * 0.94,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.6, 0.16 * s)
          ..color = Colors.white.withValues(alpha: 0.10),
      );

      // Gold trim on the outside face of the pocket.
      final outward = math.atan2(p.y - h / 2, p.x - w / 2);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * 1.34),
        outward - 1.05,
        2.1,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, 0.30 * s)
          ..color = _gold.withValues(alpha: 0.45),
      );
    }
  }
}
