import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_table_view.dart' show poolTableImageDest;

/// Logical dimensions of the Kivoo pool table canvas (playfield 100x50 +
/// 5.5-unit carved rail on all 4 sides).
const double kKivooTableRail = 5.5;
const double kKivooTableViewW = poolTableWidth + kKivooTableRail * 2; // 111
const double kKivooTableViewH = poolTableHeight + kKivooTableRail * 2; // 61

/// Official 8 Ball / 9 Ball colour palette for balls 1..15.
Color kivooPoolBallColor(int n) {
  switch (n) {
    case 1:
    case 9:
      return const Color(0xFFF5B800); // Yellow
    case 2:
    case 10:
      return const Color(0xFF1D6CE0); // Blue
    case 3:
    case 11:
      return const Color(0xFFE02B2B); // Red
    case 4:
    case 12:
      return const Color(0xFF812BE0); // Purple (Kivoo signature)
    case 5:
    case 13:
      return const Color(0xFFFF6D1F); // Orange
    case 6:
    case 14:
      return const Color(0xFF16A34A); // Green
    case 7:
    case 15:
      return const Color(0xFF8B1E2E); // Maroon
    case 8:
      return const Color(0xFF111118); // 8-Ball
    default:
      return const Color(0xFFFDFCF7); // Cue ball
  }
}

/// Converts a widget-space point inside the table canvas into 100x50 table units.
Offset kivooScreenToTable(Offset local, Size size) {
  final double scale = size.width / kKivooTableViewW;
  return Offset(
    local.dx / scale - kKivooTableRail,
    local.dy / scale - kKivooTableRail,
  );
}

/// Converts 100x50 table units into widget-space pixels on the table canvas.
Offset kivooTableToScreen(Offset tablePt, Size size) {
  final double scale = size.width / kKivooTableViewW;
  return Offset(
    (tablePt.dx + kKivooTableRail) * scale,
    (tablePt.dy + kKivooTableRail) * scale,
  );
}

/// Crisp, high-contrast 8 Ball Pool–style table painter in Kivoo's Neon/Violet
/// palette. Draws rails, diamond sights, pockets, felt watermark, balls with 3D
/// shading & rolling rotation, aim guideline, ghost ball, and cue stick.
class KivooPoolTablePainter extends CustomPainter {
  KivooPoolTablePainter({
    required this.balls,
    required this.aimAngle,
    required this.power,
    required this.showCue,
    required this.cue,
    required this.spin,
    this.tableImage,
    this.guide,
    this.ballRoll = const <int, double>{},
    this.ballRollVec = const <int, Offset>{},
    this.pocketScale = const <int, double>{},
    this.ballInHand = false,
    this.placeX,
    this.placeY,
    this.placeValid = true,
    this.highlightPocket,
    this.showPocketTargets = false,
    this.pulse = 0.5,
  });

  final List<PoolBall> balls;
  final double aimAngle;
  final double power;
  final bool showCue;
  final PoolCue cue;
  final PoolSpin spin;
  final ui.Image? tableImage;
  final PoolAimGuide? guide;
  final Map<int, double> ballRoll;
  final Map<int, Offset> ballRollVec;
  final Map<int, double> pocketScale;
  final bool ballInHand;
  final double? placeX;
  final double? placeY;
  final bool placeValid;
  final int? highlightPocket;
  final bool showPocketTargets;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width / kKivooTableViewW;
    canvas.save();
    canvas.scale(s, s);
    canvas.translate(kKivooTableRail, kKivooTableRail);

    if (tableImage != null) {
      // Draw the textured 3D table photo (rails, cushions, felt, pockets).
      canvas.drawRect(
        const Rect.fromLTWH(
          -kKivooTableRail,
          -kKivooTableRail,
          kKivooTableViewW,
          kKivooTableViewH,
        ),
        Paint()..color = const Color(0xFF0A0614),
      );
      final Rect src = Rect.fromLTWH(
        0,
        0,
        tableImage!.width.toDouble(),
        tableImage!.height.toDouble(),
      );
      canvas.drawImageRect(
        tableImage!,
        src,
        poolTableImageDest,
        Paint()..filterQuality = FilterQuality.high,
      );
      // Draw black pocket bases + optional call-pocket rings.
      _drawPockets(canvas, photoMode: true);
      _drawTableMarkings(canvas);
    } else {
      _drawOuterFrame(canvas);
      _drawFelt(canvas);
      _drawCushions(canvas);
      _drawDiamondSights(canvas);
      _drawPockets(canvas, photoMode: false);
    }

    if (ballInHand && placeX != null && placeY != null) {
      _drawBallInHandRing(canvas, placeX!, placeY!, placeValid);
    }

    if (showCue && guide != null) {
      _drawAimGuide(canvas, guide!);
    }

    _drawBalls(canvas);

    if (showCue) {
      _drawCueStick(canvas);
    }

    canvas.restore();
  }

  void _drawOuterFrame(Canvas canvas) {
    final RRect outer = RRect.fromRectAndRadius(
      const Rect.fromLTWH(
        -kKivooTableRail,
        -kKivooTableRail,
        kKivooTableViewW,
        kKivooTableViewH,
      ),
      const Radius.circular(4.2),
    );
    // Soft ambient neon shadow under the table.
    canvas.drawRRect(
      outer.inflate(0.8),
      Paint()
        ..color = const Color(0x559B4DFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
    );
    // Dark obsidian-violet wood rail body.
    canvas.drawRRect(
      outer,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Color(0xFF2B184A),
            Color(0xFF150B29),
            Color(0xFF24133F),
          ],
        ).createShader(outer.outerRect),
    );
    // Brushed gold outer rim.
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.45
        ..color = const Color(0xBBFFD477),
    );
  }

  void _drawFelt(Canvas canvas) {
    const Rect cloth = Rect.fromLTWH(0, 0, poolTableWidth, poolTableHeight);
    canvas.drawRect(
      cloth,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.05),
          radius: 0.95,
          colors: <Color>[
            Color(0xFF2B1B54),
            Color(0xFF1C113A),
            Color(0xFF120A28),
          ],
        ).createShader(cloth),
    );

    // Subtle inner rail shadow around the cloth perimeter.
    canvas.drawRect(
      cloth,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = const Color(0x6606030D),
    );

    // Kitchen (head string) line at x = 25 & foot spot at (75, 25).
    final Paint linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.14)
      ..strokeWidth = 0.22;
    canvas.drawLine(
      const Offset(poolHeadStringX, 0.5),
      const Offset(poolHeadStringX, poolTableHeight - 0.5),
      linePaint,
    );
    canvas.drawCircle(
      const Offset(poolHeadStringX, poolTableHeight / 2),
      0.55,
      Paint()..color = Colors.white.withValues(alpha: 0.2),
    );
    canvas.drawCircle(
      const Offset(poolFootSpotX, poolTableHeight / 2),
      0.55,
      Paint()..color = Colors.white.withValues(alpha: 0.2),
    );

    // KIVOO 8 center crest watermark.
    const Offset center = Offset(poolTableWidth / 2, poolTableHeight / 2);
    canvas.drawCircle(
      center,
      8.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.45
        ..color = const Color(0x24FFD477),
    );
    canvas.drawCircle(
      center,
      6.4,
      Paint()..color = const Color(0x169B4DFF),
    );
    final TextPainter tp = TextPainter(
      text: const TextSpan(
        text: 'KIVOO 8',
        style: TextStyle(
          color: Color(0x28FFD477),
          fontSize: 3.1,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawCushions(Canvas canvas) {
    final Paint cushionPaint = Paint()..color = const Color(0xFF332063);
    final Paint edgeHighlight = Paint()
      ..color = const Color(0x4422D3EE)
      ..strokeWidth = 0.22;
    const double t = 1.45;
    const double gCorner = 3.6;
    const double gSide = 3.2;

    void seg(List<Offset> pts, Offset a, Offset b) {
      final Path p = Path()..moveTo(pts[0].dx, pts[0].dy);
      for (int i = 1; i < pts.length; i++) {
        p.lineTo(pts[i].dx, pts[i].dy);
      }
      p.close();
      canvas.drawPath(p, cushionPaint);
      canvas.drawLine(a, b, edgeHighlight);
    }

    // Top-left & Top-right cushions
    seg(
      <Offset>[
        const Offset(gCorner, -t),
        const Offset(50 - gSide, -t),
        const Offset(50 - gSide - 0.8, 0),
        const Offset(gCorner + 1.0, 0),
      ],
      const Offset(gCorner + 1.0, 0),
      const Offset(50 - gSide - 0.8, 0),
    );
    seg(
      <Offset>[
        const Offset(50 + gSide, -t),
        const Offset(100 - gCorner, -t),
        const Offset(100 - gCorner - 1.0, 0),
        const Offset(50 + gSide + 0.8, 0),
      ],
      const Offset(50 + gSide + 0.8, 0),
      const Offset(100 - gCorner - 1.0, 0),
    );
    // Bottom-left & Bottom-right cushions
    seg(
      <Offset>[
        const Offset(gCorner, 50 + t),
        const Offset(50 - gSide, 50 + t),
        const Offset(50 - gSide - 0.8, 50),
        const Offset(gCorner + 1.0, 50),
      ],
      const Offset(gCorner + 1.0, 50),
      const Offset(50 - gSide - 0.8, 50),
    );
    seg(
      <Offset>[
        const Offset(50 + gSide, 50 + t),
        const Offset(100 - gCorner, 50 + t),
        const Offset(100 - gCorner - 1.0, 50),
        const Offset(50 + gSide + 0.8, 50),
      ],
      const Offset(50 + gSide + 0.8, 50),
      const Offset(100 - gCorner - 1.0, 50),
    );
    // Left & Right cushions
    seg(
      <Offset>[
        const Offset(-t, gCorner),
        const Offset(-t, 50 - gCorner),
        const Offset(0, 50 - gCorner - 1.0),
        const Offset(0, gCorner + 1.0),
      ],
      const Offset(0, gCorner + 1.0),
      const Offset(0, 50 - gCorner - 1.0),
    );
    seg(
      <Offset>[
        const Offset(100 + t, gCorner),
        const Offset(100 + t, 50 - gCorner),
        const Offset(100, 50 - gCorner - 1.0),
        const Offset(100, gCorner + 1.0),
      ],
      const Offset(100, gCorner + 1.0),
      const Offset(100, 50 - gCorner - 1.0),
    );
  }

  void _drawDiamondSights(Canvas canvas) {
    final Paint diamond = Paint()..color = const Color(0xCCFFD477);
    const double midRail = kKivooTableRail * 0.56;

    void dot(double x, double y) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(math.pi / 4);
      canvas.drawRect(const Rect.fromLTWH(-0.42, -0.42, 0.84, 0.84), diamond);
      canvas.restore();
    }

    for (final double x in <double>[12.5, 25, 37.5, 62.5, 75, 87.5]) {
      dot(x, -midRail);
      dot(x, poolTableHeight + midRail);
    }
    for (final double y in <double>[12.5, 25, 37.5]) {
      dot(-midRail, y);
      dot(poolTableWidth + midRail, y);
    }
  }

  void _drawTableMarkings(Canvas canvas) {
    final Paint linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..strokeWidth = 0.20;
    canvas.drawLine(
      const Offset(poolHeadStringX, 0.5),
      const Offset(poolHeadStringX, poolTableHeight - 0.5),
      linePaint,
    );
    canvas.drawCircle(
      const Offset(poolHeadStringX, poolTableHeight / 2),
      0.5,
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      const Offset(poolFootSpotX, poolTableHeight / 2),
      0.5,
      Paint()..color = Colors.white.withValues(alpha: 0.22),
    );
    const Offset center = Offset(poolTableWidth / 2, poolTableHeight / 2);
    canvas.drawCircle(
      center,
      8.0,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.40
        ..color = Colors.white.withValues(alpha: 0.14),
    );
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: 'KIVOO 8',
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.15),
          fontSize: 2.9,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.7,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  void _drawPockets(Canvas canvas, {bool photoMode = false}) {
    for (int i = 0; i < poolPockets.length; i++) {
      final PoolPocket p = poolPockets[i];
      final bool isCorner = p.x == 0 || p.x == poolTableWidth;
      final double r = isCorner ? 3.2 : 2.9;
      final Offset c = Offset(p.x, p.y);

      if (!photoMode) {
        canvas.drawCircle(
          c,
          r + 0.65,
          Paint()
            ..shader = const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFFB58938), Color(0xFF3E2D10)],
            ).createShader(Rect.fromCircle(center: c, radius: r + 0.65)),
        );
      }
      // Deep pocket hole
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFF050408));

      final bool isCalled = highlightPocket == i;
      if (isCalled || showPocketTargets) {
        final Color ringColor =
            isCalled ? const Color(0xFF22D3EE) : const Color(0xFFFFD477);
        canvas.drawCircle(
          c,
          r + 0.9 + (showPocketTargets ? pulse * 0.5 : 0),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = isCalled ? 0.55 : 0.35
            ..color = ringColor.withValues(alpha: isCalled ? 0.95 : 0.65),
        );
      }
    }
  }

  void _drawBallInHandRing(Canvas canvas, double x, double y, bool valid) {
    final Color c = valid ? const Color(0xFF22D3EE) : const Color(0xFFEF4444);
    canvas.drawCircle(
      Offset(x, y),
      poolBallRadius * 2.5,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: valid ? 0.34 : 0.14),
            c.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: Offset(x, y), radius: poolBallRadius * 2.5)),
    );
    canvas.drawCircle(
      Offset(x, y),
      poolBallRadius * 1.9,
      Paint()
        ..color = c
        ..strokeWidth = 0.38
        ..style = PaintingStyle.stroke,
    );
  }

  void _drawAimGuide(Canvas canvas, PoolAimGuide g) {
    final PoolBall cueBall = balls.firstWhere(
      (b) => b.n == 0,
      orElse: () => PoolBall(n: 0, x: 25, y: 25),
    );
    if (!cueBall.onTable) return;

    final Offset start = Offset(cueBall.x, cueBall.y);
    final Offset end = Offset(g.ghostX, g.ghostY);

    // Crisp 8-Ball-Pool style solid white/cyan guideline from cue ball to ghost point.
    final Offset delta = end - start;
    final double len = delta.distance;
    if (len > poolBallRadius * 1.2) {
      final Offset dir = delta / len;
      final Offset rayStart = start + dir * (poolBallRadius + 0.3);
      final Offset rayEnd = end - dir * (poolBallRadius * 0.95);
      canvas.drawLine(
        rayStart,
        rayEnd,
        Paint()
          ..color = const Color(0x5522D3EE)
          ..strokeWidth = 0.72
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawLine(
        rayStart,
        rayEnd,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.92)
          ..strokeWidth = 0.28
          ..strokeCap = StrokeCap.round,
      );
    }

    // Ghost cue-ball ring at impact point.
    canvas.drawCircle(
      end,
      poolBallRadius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.34
        ..color = Colors.white.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      end,
      0.38,
      Paint()..color = const Color(0xFF22D3EE),
    );

    // Target ball path + arrowhead & cue deflection path if hitting an object ball.
    if (g.hitBall != null) {
      final PoolBall target = balls.firstWhere(
        (b) => b.n == g.hitBall,
        orElse: () => cueBall,
      );
      if (target.n == g.hitBall) {
        final Offset tStart = Offset(target.x, target.y);
        final Offset tDir = Offset(g.ballDirX, g.ballDirY);
        final Offset tEnd = tStart + tDir * 14.0;
        canvas.drawLine(
          tStart,
          tEnd,
          Paint()
            ..color = const Color(0xFFFFD477)
            ..strokeWidth = 0.42
            ..strokeCap = StrokeCap.round,
        );
        // Arrowhead on target path
        final Offset perp = Offset(-tDir.dy, tDir.dx);
        final Path arrow = Path()
          ..moveTo(tEnd.dx + tDir.dx * 1.1, tEnd.dy + tDir.dy * 1.1)
          ..lineTo(tEnd.dx - tDir.dx * 0.7 + perp.dx * 0.75,
              tEnd.dy - tDir.dy * 0.7 + perp.dy * 0.75)
          ..lineTo(tEnd.dx - tDir.dx * 0.7 - perp.dx * 0.75,
              tEnd.dy - tDir.dy * 0.7 - perp.dy * 0.75)
          ..close();
        canvas.drawPath(arrow, Paint()..color = const Color(0xFFFFD477));
      }
      if (g.cueDirX != 0 || g.cueDirY != 0) {
        final Offset cEnd = end + Offset(g.cueDirX, g.cueDirY) * 8.5;
        canvas.drawLine(
          end,
          cEnd,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.65)
            ..strokeWidth = 0.28
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  void _drawBalls(Canvas canvas) {
    for (final PoolBall b in balls) {
      if (!b.onTable || b.pocketed) continue;
      final double scale = pocketScale[b.n] ?? 1.0;
      if (scale <= 0.05) continue;
      final Offset c = Offset(b.x, b.y);
      final double r = poolBallRadius * scale;

      // Soft contact shadow on the felt.
      canvas.drawCircle(
        c + const Offset(0.35, 0.45),
        r * 1.02,
        Paint()
          ..color = const Color(0x8804020A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.45),
      );

      final Color base = kivooPoolBallColor(b.n);
      final bool isStripe = b.n >= 9 && b.n <= 15;
      final Offset rv = ballRollVec[b.n] ?? Offset.zero;
      // 3D sphere normal of the ball's number/spot face
      final double rx = rv.dx;
      final double ry = rv.dy;
      final double nx = math.sin(rx) * math.cos(ry * 0.5);
      final double ny = math.sin(ry);
      final double nz = math.cos(rx) * math.cos(ry);

      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: c, radius: r)),
      );

      if (b.n == 0) {
        // Cue ball base
        canvas.drawCircle(c, r, Paint()..color = const Color(0xFFFDFCF7));
        // Rolling alignment spot on cue ball so rolling is clearly visible
        if (nz > -0.15) {
          final double spotScale = (0.3 + 0.7 * nz.clamp(0.0, 1.0));
          canvas.drawCircle(
            c + Offset(nx * r * 0.75, ny * r * 0.75),
            r * 0.16 * spotScale,
            Paint()..color = const Color(0x55E02B2B),
          );
        }
        // User's spin target dot
        if (spin.x != 0 || spin.y != 0) {
          canvas.drawCircle(
            c + Offset(spin.x * r * 0.5, -spin.y * r * 0.5),
            r * 0.2,
            Paint()..color = const Color(0xFFE02B2B),
          );
        }
      } else if (isStripe) {
        // Cream body + rolling colored stripe band
        canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF6F4EC));
        canvas.save();
        canvas.translate(c.dx, c.dy);
        canvas.rotate(math.atan2(ny, nx + 0.001) * 0.25 + rx * 0.25);
        canvas.translate(0, ny * r * 0.45);
        canvas.drawRect(
          Rect.fromCenter(center: Offset.zero, width: r * 2.4, height: r * 1.08),
          Paint()..color = base,
        );
        canvas.restore();
      } else {
        // Solid ball
        canvas.drawCircle(c, r, Paint()..color = base);
      }

      // Rolling number badge for object balls 1..15 (foreshortens near limb, wraps behind)
      if (b.n > 0 && nz > -0.18) {
        final double vis = ((nz + 0.18) / 1.18).clamp(0.0, 1.0);
        final Offset spotPos = c + Offset(nx * r * 0.74, ny * r * 0.74);
        final double badgeR = r * 0.46 * (0.45 + 0.55 * vis);
        canvas.save();
        canvas.translate(spotPos.dx, spotPos.dy);
        canvas.scale(0.55 + 0.45 * math.cos(rx).abs(), 0.55 + 0.45 * math.cos(ry).abs());
        canvas.drawCircle(
          Offset.zero,
          badgeR,
          Paint()..color = const Color(0xFFF8F6EF),
        );
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: '${b.n}',
            style: TextStyle(
              color: const Color(0xFF14111D),
              fontSize: 1.0 * scale,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
        canvas.restore();
      }

      // Overhead 3D sphere shading + specular highlight (stays fixed under lamp)
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.35, -0.38),
            radius: 0.95,
            colors: <Color>[
              Colors.white.withValues(alpha: 0.26),
              Colors.transparent,
              Colors.black.withValues(alpha: 0.36),
            ],
            stops: const <double>[0.0, 0.52, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r)),
      );
      canvas.drawCircle(
        c + Offset(-r * 0.33, -r * 0.33),
        r * 0.24,
        Paint()..color = Colors.white.withValues(alpha: 0.55),
      );

      canvas.restore();
    }
  }

  void _drawCueStick(Canvas canvas) {
    final PoolBall cueBall = balls.firstWhere(
      (b) => b.n == 0,
      orElse: () => PoolBall(n: 0, x: 25, y: 25),
    );
    if (!cueBall.onTable) return;

    final double gap = 2.0 + power * 11.5;
    const double stickLen = 46.0;

    canvas.save();
    canvas.translate(cueBall.x, cueBall.y);
    // Point stick away from aimAngle (behind the cue ball).
    canvas.rotate(aimAngle + math.pi);

    // Shadow under stick
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(gap, -0.32, stickLen, 1.15),
        const Radius.circular(0.5),
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5),
    );

    // Tapered shaft + butt polygon (bright, crisp 8-Ball-Pool visibility)
    final Path stick = Path()
      ..moveTo(gap, -0.34)
      ..lineTo(gap + stickLen, -0.78)
      ..lineTo(gap + stickLen, 0.78)
      ..lineTo(gap, 0.34)
      ..close();

    canvas.drawPath(
      stick,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            const Color(0xFFF6E3BA),
            Color.lerp(cue.shaftBottom, const Color(0xFFE5B968), 0.55)!,
            Color.lerp(cue.butt, const Color(0xFF7C3AED), 0.35)!,
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(Rect.fromLTWH(gap, -0.8, stickLen, 1.6)),
    );
    canvas.drawPath(
      stick,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.14
        ..color = Colors.white.withValues(alpha: 0.35),
    );

    // Ferrule + blue chalk tip
    canvas.drawRect(
      Rect.fromLTWH(gap, -0.34, 1.0, 0.68),
      Paint()..color = const Color(0xFFF8FAFC),
    );
    canvas.drawRect(
      Rect.fromLTWH(gap - 0.42, -0.32, 0.44, 0.64),
      Paint()..color = const Color(0xFF22D3EE),
    );

    // Decorative gold rings
    canvas.drawRect(
      Rect.fromLTWH(gap + stickLen * 0.55, -0.60, 0.85, 1.20),
      Paint()..color = const Color(0xFFFFD477),
    );
    canvas.drawRect(
      Rect.fromLTWH(gap + stickLen * 0.88, -0.74, 0.90, 1.48),
      Paint()..color = const Color(0xFFFFD477),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant KivooPoolTablePainter oldDelegate) => true;
}
