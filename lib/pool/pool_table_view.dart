import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_widgets.dart';

/// Logical table size the painter uses: the 100x50 playfield plus a
/// 4-unit rail on every side. Shared by the online screen and the
/// local (Practice / vs AI) screen so both tables measure identically.
const double poolViewWidth = 108;
const double poolViewHeight = 58;
const double poolViewRail = 4;


/// Avatar circle for a seat: the player's initial on a seat-coloured
/// gradient (gold for seat 0, blue for seat 1), like the 8 Ball Pool
/// header. No photo exists in the state, so the initial stands in.
class PoolAvatarCircle extends StatelessWidget {
  const PoolAvatarCircle({required this.name, required this.seat});
  final String name;
  final int seat;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: seat == 0
              ? const [Color(0xFFF6C453), Color(0xFFB45309)]
              : const [Color(0xFF38BDF8), Color(0xFF1D4ED8)],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.4),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// Small pill next to a name: gold "to play" on the turn, grey "left"
/// when the player is gone.
class PoolTurnPill extends StatelessWidget {
  const PoolTurnPill({required this.label, required this.gold});
  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: gold
            ? KivooTheme.goldCoin
            : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: gold ? const Color(0xFF201600) : Colors.white70,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// Small solid/stripe ball dot used in the player chips and the
/// pocketed-ball trays. At tray size (11px) the number is omitted;
/// [dimmed] marks a pocketed ball, [ringGold] rings the 8-ball when a
/// player is on it.
class PoolBallDot extends StatelessWidget {
  const PoolBallDot({
    required this.number,
    this.size = 22,
    this.dimmed = false,
    this.ringGold = false,
  });
  final int number;
  final double size;
  final bool dimmed;
  final bool ringGold;

  @override
  Widget build(BuildContext context) {
    final color = poolBallColor(number);
    final stripe = number >= 9;
    final dot = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: stripe ? Colors.white : color,
        border: Border.all(
          color: ringGold
              ? KivooTheme.goldCoin
              : Colors.white.withValues(alpha: 0.35),
          width: ringGold ? 1.5 : 1,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: stripe ? size : size * 0.55,
        height: stripe ? size * 0.36 : size * 0.55,
        decoration: BoxDecoration(
          color: stripe ? color : Colors.white,
          shape: stripe ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: stripe ? BorderRadius.circular(4) : null,
        ),
        alignment: Alignment.center,
        child: stripe || size < 18
            ? null
            : Text(
                '$number',
                style: TextStyle(
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w900,
                  color: Colors.black87,
                ),
              ),
      ),
    );
    if (!dimmed) return dot;
    return Opacity(opacity: 0.3, child: dot);
  }
}

/// Spin selector: tap or drag on the little cue ball to set english.
class PoolSpinSelector extends StatelessWidget {
  const PoolSpinSelector({
    required this.spin,
    required this.enabled,
    required this.onChanged,
    required this.label,
  });

  final PoolSpin spin;
  final bool enabled;
  final ValueChanged<PoolSpin> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: KivooTheme.goldCoin.withValues(
                alpha: enabled ? 0.8 : 0.25,
              ),
              width: 2,
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: KivooTheme.goldCoin.withValues(alpha: 0.25),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: GestureDetector(
            onPanDown: enabled
                ? (d) => _setFromLocal(d.localPosition)
                : null,
            onPanUpdate: enabled
                ? (d) => _setFromLocal(d.localPosition)
                : null,
            child: CustomPaint(
              size: const Size(64, 64),
              painter: _SpinPainter(spin: spin),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  void _setFromLocal(Offset local) {
    // The diagram is 64px; the ball radius is 28px around the center.
    final sx = ((local.dx - 32) / 28).clamp(-1.0, 1.0);
    // Up on the diagram is follow (+y in the engine).
    final sy = (-(local.dy - 32) / 28).clamp(-1.0, 1.0);
    SoundManager.playClick();
    onChanged(PoolSpin(x: sx, y: sy));
  }
}

class _SpinPainter extends CustomPainter {
  _SpinPainter({required this.spin});
  final PoolSpin spin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = 28.0;
    final ballPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: const [Colors.white, Color(0xFFB9C0CE)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, ballPaint);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // Crosshair: vertical = follow/draw, horizontal = side spin.
    final crossPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.15)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      crossPaint,
    );
    final dot = Offset(
      center.dx + spin.x * radius * 0.8,
      center.dy - spin.y * radius * 0.8,
    );
    canvas.drawCircle(dot, 6, Paint()..color = const Color(0xFFE53935));
    canvas.drawCircle(
      dot,
      6,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _SpinPainter old) => old.spin != spin;
}

/// Felt color of ball [n] (0 = cue ball white).
Color poolBallColor(int n) {
  switch (n) {
    case 0:
      return Colors.white;
    case 1:
    case 9:
      return const Color(0xFFFACC15);
    case 2:
    case 10:
      return const Color(0xFF2563EB);
    case 3:
    case 11:
      return const Color(0xFFDC2626);
    case 4:
    case 12:
      return const Color(0xFF7C3AED);
    case 5:
    case 13:
      return const Color(0xFFF97316);
    case 6:
    case 14:
      return const Color(0xFF16A34A);
    case 7:
    case 15:
      return const Color(0xFF7F1D1D);
    case 8:
      return const Color(0xFF111111);
    default:
      return Colors.grey;
  }
}

/// Draws the table, the balls, the aim guide and the cue stick. All
/// coordinates are table units mapped through [_toPx].
class PoolTablePainter extends CustomPainter {
  PoolTablePainter({
    required this.balls,
    required this.aimAngle,
    required this.power,
    required this.pulling,
    required this.guide,
    required this.showCueStick,
    required this.placeX,
    required this.placeY,
    required this.ballInHand,
    this.cue,
    this.showStickers = true,
    this.highlightPocket,
    this.showPocketHint = false,
  });

  final List<PoolBall> balls;
  final double aimAngle;
  final double power;
  final bool pulling;
  final PoolAimGuide? guide;
  final bool showCueStick;
  final double? placeX;
  final double? placeY;
  final bool ballInHand;

  /// Selected cue (stage 1 visual variant). Null = the maple starter
  /// look the table already draws.
  final PoolCue? cue;

  /// The sticker layer: a subtle Kivoo "K" decal on the felt. The
  /// Settings "Table Stickers" switch toggles it.
  final bool showStickers;

  /// Pocket index (into [poolPockets]) the shooter called: drawn with
  /// a bright green glow so the called pocket is unmistakable.
  final int? highlightPocket;

  /// True while a call is still owed (on the 8, or under
  /// call-pocket-all-shots) and no pocket has been called yet: every
  /// pocket gets a soft gold hint ring ("tap a pocket").
  final bool showPocketHint;

  double _scale(Size size) => math.min(
    size.width / poolViewWidth,
    size.height / poolViewHeight,
  );

  Offset _toPx(Size size, double x, double y) {
    final s = _scale(size);
    final ox = (size.width - poolViewWidth * s) / 2;
    final oy = (size.height - poolViewHeight * s) / 2;
    return Offset(ox + (x + poolViewRail) * s, oy + (y + poolViewRail) * s);
  }

  double _r(Size size) => poolBallRadius * _scale(size);

  @override
  void paint(Canvas canvas, Size size) {
    final s = _scale(size);
    final topLeft = _toPx(size, -poolViewRail, -poolViewRail);
    final tableRect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      poolViewWidth * s,
      poolViewHeight * s,
    );
    // Soft drop shadow: the table floats over the hall backdrop.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.translate(0, 2.2 * s),
        Radius.circular(14 * s),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    _drawRails(canvas, size, tableRect, s);
    final feltRect = Rect.fromLTWH(
      topLeft.dx + poolViewRail * s,
      topLeft.dy + poolViewRail * s,
      poolTableWidth * s,
      poolTableHeight * s,
    );
    _drawCushions(canvas, feltRect, s);
    _drawFelt(canvas, feltRect, s);
    if (showStickers) _drawSticker(canvas, feltRect, s);
    // Head string + spots.
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = math.max(1, 0.35 * s);
    final hsTop = _toPx(size, poolHeadStringX, 0);
    final hsBottom = _toPx(size, poolHeadStringX, poolTableHeight);
    canvas.drawLine(hsTop, hsBottom, linePaint);
    final headSpot = _toPx(size, poolHeadStringX, poolTableHeight / 2);
    final footSpot = _toPx(size, poolFootSpotX, poolTableHeight / 2);
    final spotPaint = Paint()..color = Colors.white.withValues(alpha: 0.5);
    canvas.drawCircle(headSpot, 0.5 * s, spotPaint);
    canvas.drawCircle(footSpot, 0.5 * s, spotPaint);
    // Pockets: gold rim set into the rail + a deep hole.
    for (final p in poolPockets) {
      _drawPocket(canvas, size, p, s);
    }
    // Call-pocket highlight: the called pocket glows green; while a
    // call is still owed, every pocket gets a soft gold hint ring.
    if (highlightPocket != null) {
      _drawPocketHighlight(canvas, size, highlightPocket!, s);
    } else if (showPocketHint) {
      for (var i = 0; i < poolPockets.length; i++) {
        _drawPocketHint(canvas, size, i, s);
      }
    }
    // Balls.
    for (final b in balls) {
      if (b.pocketed) continue;
      // A ball inside a pocket mouth (mid-playback) is already down.
      var hidden = false;
      for (final p in poolPockets) {
        final dx = b.x - p.x;
        final dy = b.y - p.y;
        if (dx * dx + dy * dy < p.radius * p.radius) {
          hidden = true;
          break;
        }
      }
      if (hidden) continue;
      if (b.x < -poolBallRadius ||
          b.x > poolTableWidth + poolBallRadius ||
          b.y < -poolBallRadius ||
          b.y > poolTableHeight + poolBallRadius) {
        continue; // Jumped off the table.
      }
      _drawBallShadow(canvas, size, b);
      _drawBall(canvas, size, b);
    }
    // Ball-in-hand placement preview.
    if (ballInHand && placeX != null && placeY != null) {
      final c = _toPx(size, placeX!, placeY!);
      canvas.drawCircle(
        c,
        _r(size),
        Paint()..color = Colors.white.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        c,
        _r(size),
        Paint()
          ..color = KivooTheme.goldCoin
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    // Aim guide + cue stick.
    final cue = _cueBall();
    if (cue != null && cue.onTable && guide != null) {
      _drawAimGuide(canvas, size, cue);
      if (showCueStick) _drawCueStick(canvas, size, cue);
    }
  }

  PoolBall? _cueBall() {
    for (final b in balls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  /// The sticker layer: a big, subtle Kivoo "K" in the middle of the
  /// felt (faint white, so it reads as a printed table logo, not a
  /// distraction). Hidden when Settings turns Table Stickers off.
  void _drawSticker(Canvas canvas, Rect feltRect, double s) {
    final tp = TextPainter(
      text: TextSpan(
        text: 'K',
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.08),
          fontSize: 22 * s,
          fontWeight: FontWeight.w900,
          fontFamily: 'Cairo',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(
        feltRect.center.dx - tp.width / 2,
        feltRect.center.dy - tp.height / 2,
      ),
    );
  }

  /// Ornate rails: walnut gradient, gold outer trim + inner pinstripe,
  /// and the classic diamond sights (gold diamonds at the 1/8 points
  /// of each rail, like a real table).
  void _drawRails(Canvas canvas, Size size, Rect tableRect, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(tableRect, Radius.circular(14 * s)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6D4C41), Color(0xFF4E342E), Color(0xFF3E2723)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(tableRect),
    );
    // Gold outer trim.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.deflate(0.35 * s),
        Radius.circular(13 * s),
      ),
      Paint()
        ..color = const Color(0xFFD4AF37).withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.45 * s),
    );
    // Gold pinstripe just outside the cushions.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.deflate(2.0 * s),
        Radius.circular(11 * s),
      ),
      Paint()
        ..color = const Color(0xFFD4AF37).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.3 * s),
    );
    // Diamond sights.
    final diamond = Paint()..color = const Color(0xFFD4AF37);
    final diamondEdge = Paint()
      ..color = Colors.black.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, 0.12 * s);
    void sight(double x, double y) {
      final c = _toPx(size, x, y);
      final r = 0.55 * s;
      final path = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r, c.dy)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r, c.dy)
        ..close();
      canvas.drawPath(path, diamond);
      canvas.drawPath(path, diamondEdge);
    }

    for (final x in [12.5, 37.5, 62.5, 87.5]) {
      sight(x, -2);
      sight(x, 52);
    }
    for (final y in [12.5, 37.5]) {
      sight(-2, y);
      sight(102, y);
    }
  }

  /// Bevelled cushion band: light on the outer edge, dark toward the
  /// felt, with a highlight stroke — reads as a raised cushion.
  void _drawCushions(Canvas canvas, Rect feltRect, double s) {
    final cushionRect = feltRect.inflate(1.6 * s);
    canvas.drawRRect(
      RRect.fromRectAndRadius(cushionRect, Radius.circular(8 * s)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF43A047), Color(0xFF2E7D32), Color(0xFF1B5E20)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(cushionRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(cushionRect, Radius.circular(8 * s)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.35 * s),
    );
  }

  /// Felt: light pool-green centre, deep green edges, a hall-spotlight
  /// vignette, a faint diagonal sheen, and the shadow the cushions
  /// cast on the cloth.
  void _drawFelt(Canvas canvas, Rect feltRect, double s) {
    final feltRR =
        RRect.fromRectAndRadius(feltRect, Radius.circular(6 * s));
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.25),
          radius: 1.15,
          colors: [Color(0xFF3AA76A), Color(0xFF22804A), Color(0xFF166038)],
          stops: [0.0, 0.6, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.95,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.55, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x0FFFFFFF),
            Colors.transparent,
            Colors.transparent,
          ],
          stops: [0.0, 0.35, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        feltRect.deflate(0.3 * s),
        Radius.circular(6 * s),
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.7 * s),
    );
  }

  /// The called pocket: a bright green ring + outer glow around the
  /// hole, so it reads at a glance even mid-aim.
  void _drawPocketHighlight(
    Canvas canvas,
    Size size,
    int pocketIndex,
    double s,
  ) {
    if (pocketIndex < 0 || pocketIndex >= poolPockets.length) return;
    final p = poolPockets[pocketIndex];
    final c = _toPx(size, p.x, p.y);
    final r = p.radius * s;
    canvas.drawCircle(
      c,
      r + 0.9 * s,
      Paint()
        ..color = const Color(0xFF22C55E).withValues(alpha: 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2, 0.9 * s),
    );
    canvas.drawCircle(
      c,
      r + 0.35 * s,
      Paint()
        ..color = const Color(0xFF22C55E)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2, 0.55 * s),
    );
  }

  /// The "tap a pocket" hint: a soft gold ring on one pocket.
  void _drawPocketHint(Canvas canvas, Size size, int pocketIndex, double s) {
    if (pocketIndex < 0 || pocketIndex >= poolPockets.length) return;
    final p = poolPockets[pocketIndex];
    final c = _toPx(size, p.x, p.y);
    final r = p.radius * s;
    canvas.drawCircle(
      c,
      r + 0.35 * s,
      Paint()
        ..color = const Color(0xFFF6C453).withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.3 * s),
    );
  }

  /// A pocket: gold rim set into the rail, a deep near-black hole,
  /// and a faint glint on the rim.
  void _drawPocket(Canvas canvas, Size size, PoolPocket p, double s) {
    final c = _toPx(size, p.x, p.y);
    final r = p.radius * s;
    canvas.drawCircle(
      c,
      r + 0.22 * s,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.45 * s),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.2),
          radius: 0.9,
          colors: [Color(0xFF000000), Color(0xFF1A0F0A)],
          stops: [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r + 0.22 * s),
      math.pi * 0.9,
      math.pi * 0.5,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.25 * s),
    );
  }

  /// Soft contact shadow under a ball (light comes from the top-left),
  /// faked with two overlapping ovals — cheap, no blur pass.
  void _drawBallShadow(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.35, c.dy + r * 0.45),
        width: r * 1.9,
        height: r * 1.6,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.25, c.dy + r * 0.35),
        width: r * 1.4,
        height: r * 1.15,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );
  }

  void _drawBall(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    final base = poolBallColor(b.n);
    final gloss = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: <Color>[
          Colors.white.withValues(alpha: 0.85),
          base,
          base.withValues(alpha: 0.75),
        ],
        stops: const [0.0, 0.25, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, gloss);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, 0.08 * _scale(size)),
    );
    if (b.n != 0) {
      if (b.n >= 9) {
        // Stripe: white band across the middle.
        final band = Rect.fromLTWH(
          c.dx - r,
          c.dy - r * 0.45,
          2 * r,
          r * 0.9,
        );
        canvas.save();
        canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: c, radius: r)),
        );
        canvas.drawRect(band, Paint()..color = Colors.white);
        canvas.restore();
      }
      // Number in a white circle (on the band for stripes).
      final numR = r * 0.55;
      canvas.drawCircle(c, numR, Paint()..color = Colors.white);
      final tp = TextPainter(
        text: TextSpan(
          text: '${b.n}',
          style: TextStyle(
            color: Colors.black87,
            fontSize: numR * 1.15,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(c.dx - tp.width / 2, c.dy - tp.height / 2),
      );
    }
    // Specular highlight (top-left) and a shaded rim at the bottom,
    // so the ball reads as a sphere, not a flat disc.
    canvas.drawCircle(
      Offset(c.dx - r * 0.42, c.dy - r * 0.46),
      r * 0.22,
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.92),
      math.pi * 0.2,
      math.pi * 0.6,
      false,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.18 * _scale(size)),
    );
  }

  void _drawAimGuide(Canvas canvas, Size size, PoolBall cue) {
    final g = guide!;
    final s = _scale(size);
    final cuePx = _toPx(size, cue.x, cue.y);
    final end = _toPx(size, g.wallX, g.wallY);
    // Start the line at the cue ball's edge, not its centre.
    var start = cuePx;
    final dir = end - cuePx;
    final len = dir.distance;
    if (len > 0) {
      start = cuePx + dir / len * (_r(size) + 0.3 * s);
    }
    // Glow pass, then a bright core line (like the real game's guide).
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = math.max(2, 0.9 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..strokeWidth = math.max(1, 0.32 * s)
        ..strokeCap = StrokeCap.round,
    );
    if (g.hitBall != null) {
      // Ghost ball: translucent fill + bright ring + centre dot.
      final ghost = _toPx(size, g.ghostX, g.ghostY);
      canvas.drawCircle(
        ghost,
        _r(size),
        Paint()..color = Colors.white.withValues(alpha: 0.20),
      );
      canvas.drawCircle(
        ghost,
        _r(size),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, 0.3 * s),
      );
      canvas.drawCircle(
        ghost,
        _r(size) * 0.18,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
      // Predicted direction of the contacted ball (line of centers).
      final hit = balls.firstWhere((b) => b.n == g.hitBall);
      final hitPx = _toPx(size, hit.x, hit.y);
      final ballEnd = Offset(
        hitPx.dx + g.ballDirX * 14 * s,
        hitPx.dy + g.ballDirY * 14 * s,
      );
      canvas.drawLine(
        hitPx,
        ballEnd,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9)
          ..strokeWidth = math.max(1, 0.35 * s)
          ..strokeCap = StrokeCap.round,
      );
      // Cue-ball deflection (tangent).
      if (g.cueDirX != 0 || g.cueDirY != 0) {
        final cueEnd = Offset(
          ghost.dx + g.cueDirX * 9 * s,
          ghost.dy + g.cueDirY * 9 * s,
        );
        canvas.drawLine(
          ghost,
          cueEnd,
          Paint()
            ..color = Colors.yellowAccent.withValues(alpha: 0.95)
            ..strokeWidth = math.max(1, 0.3 * s)
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  void _drawCueStick(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // The stick sits behind the cue ball, pulled back with power.
    final pull = (2 + power * 10) * s;
    final stickLen = 52 * s;
    final cuePx = _toPx(size, cue.x, cue.y);
    // Tip point: just behind the cue ball (plus the pull-back gap).
    final tipPoint = cuePx - dir * (poolBallRadius * s + pull);
    final buttPoint = tipPoint - dir * stickLen;
    // Soft shadow under the stick.
    final shadowOffset = Offset(0.7 * s, 0.9 * s);
    canvas.drawLine(
      tipPoint + shadowOffset,
      buttPoint + shadowOffset,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..strokeWidth = math.max(2, 1.1 * s)
        ..strokeCap = StrokeCap.round,
    );
    // While pulling back, a faint gold glow under the stick.
    if (pulling) {
      canvas.drawLine(
        tipPoint,
        buttPoint,
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.30)
          ..strokeWidth = math.max(3, 2.0 * s)
          ..strokeCap = StrokeCap.round,
      );
    }
    // Segments from tip to butt: blue tip | white ferrule | maple
    // shaft (gradient) | dark wood butt. Widths taper toward the tip.
    final tipEnd = tipPoint - dir * 1.6 * s;
    final ferruleEnd = tipEnd - dir * 3.2 * s;
    final shaftEnd = ferruleEnd - dir * 30 * s;
    canvas.drawLine(
      tipPoint,
      tipEnd,
      Paint()
        ..color = const Color(0xFF1565C0)
        ..strokeWidth = math.max(2, 0.9 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tipEnd,
      ferruleEnd,
      Paint()
        ..color = const Color(0xFFFAFAFA)
        ..strokeWidth = math.max(2, 0.85 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      ferruleEnd,
      shaftEnd,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            this.cue?.shaftTop ?? const Color(0xFFE9DCC3),
            this.cue?.shaftBottom ?? const Color(0xFFC9A97E),
          ],
        ).createShader(Rect.fromPoints(ferruleEnd, shaftEnd))
        ..strokeWidth = math.max(2, 0.95 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      shaftEnd,
      buttPoint,
      Paint()
        ..color = this.cue?.butt ?? const Color(0xFF5D4037)
        ..strokeWidth = math.max(2, 1.15 * s)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant PoolTablePainter old) => true;
}

/// Side rail (audit item 33): a slim vertical strip beside the table
/// showing each side's remaining balls — group label, the balls still
/// on the table as dots, and the count. The active seat's section is
/// ringed in gold. In practice only your section shows.
class PoolSideRail extends StatelessWidget {
  const PoolSideRail({
    super.key,
    required this.balls,
    required this.group0,
    required this.group1,
    required this.name0,
    required this.name1,
    required this.turnSeat,
    this.practice = false,
  });

  final List<PoolBall> balls;
  final String? group0;
  final String? group1;
  final String name0;
  final String name1;

  /// Seat to move, or -1 when nobody's turn is shown (practice).
  final int turnSeat;
  final bool practice;

  @override
  Widget build(BuildContext context) {
    Widget section(int seat) {
      final group = seat == 0 ? group0 : group1;
      final name = seat == 0 ? name0 : name1;
      final isTurn = !practice && turnSeat == seat;
      final remaining = poolBallsRemaining(group, balls);
      final onEight = poolIsOnEight(group: group, balls: balls);
      final numbers = <int>[
        if (group == 'solids') ...[1, 2, 3, 4, 5, 6, 7]
        else if (group == 'stripes') ...[9, 10, 11, 12, 13, 14, 15]
        else ...[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
        if (group != null) 8,
      ];
      bool isDown(int n) {
        for (final b in balls) {
          if (b.n == n) return b.pocketed || b.offTable;
        }
        return false;
      }

      final groupLabel = group == 'solids'
          ? 'SOLIDS'
          : group == 'stripes'
              ? 'STRIPES'
              : 'OPEN';
      return Container(
        width: 62,
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        decoration: BoxDecoration(
          color: isTurn
              ? KivooTheme.goldCoin.withValues(alpha: 0.14)
              : Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isTurn
                ? KivooTheme.goldCoin
                : Colors.white.withValues(alpha: 0.12),
            width: isTurn ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PoolAvatarCircle(name: name, seat: seat),
            const SizedBox(height: 4),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              groupLabel,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 8,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 2,
              runSpacing: 2,
              alignment: WrapAlignment.center,
              children: [
                for (final n in numbers)
                  PoolBallDot(
                    number: n,
                    size: 11,
                    dimmed: isDown(n),
                    ringGold: n == 8 && onEight,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              onEight ? '8 left!' : '$remaining left',
              style: TextStyle(
                color: onEight
                    ? KivooTheme.goldCoin
                    : Colors.white.withValues(alpha: 0.7),
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      );
    }

    // Two sections are taller than a short table (~355px vs a 311px
    // table area): scroll instead of overflowing, so short screens
    // never clip the second seat.
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          section(0),
          if (!practice) ...[
            const SizedBox(height: 8),
            section(1),
          ],
        ],
      ),
    );
  }
}

/// Round spin button for the table's top-right corner (audit item 33):
/// a mini cue-ball diagram showing the current english; tapping it
/// opens the full spin picker. The old bottom-row spin selector is
/// gone — spin now lives here.
class PoolSpinButton extends StatelessWidget {
  const PoolSpinButton({
    super.key,
    required this.spin,
    required this.enabled,
    required this.onTap,
  });

  final PoolSpin spin;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF14102A).withValues(alpha: 0.92),
            border: Border.all(
              color: KivooTheme.goldCoin.withValues(alpha: 0.8),
              width: 2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: CustomPaint(
            size: const Size(48, 48),
            painter: _SpinButtonPainter(spin: spin),
          ),
        ),
      ),
    );
  }
}

class _SpinButtonPainter extends CustomPainter {
  _SpinButtonPainter({required this.spin});
  final PoolSpin spin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 15.0;
    final ballPaint = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: [Colors.white, Color(0xFFB9C0CE)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, ballPaint);
    final dot = Offset(
      center.dx + spin.x * radius * 0.8,
      center.dy - spin.y * radius * 0.8,
    );
    canvas.drawCircle(dot, 4, Paint()..color = const Color(0xFFE53935));
    canvas.drawCircle(
      dot,
      4,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(covariant _SpinButtonPainter old) =>
      old.spin != spin;
}

/// Mid-match cue change (audit item 33): a bottom sheet of the cues
/// the player owns, with Force / Spin shown. Returns the picked cue id,
/// or null when dismissed. The caller equips it (via
/// [PoolCueOwnership.equip]) and swaps the in-match cue immediately,
/// so Force / Spin change for subsequent shots.
Future<String?> showPoolCueChangeSheet(
  BuildContext context, {
  required String currentCueId,
  required String language,
}) async {
  SoundManager.playClick();
  final owned = await PoolCueOwnership().ownedIds();
  final cues = kPoolCues.where((c) => owned.contains(c.id)).toList();
  if (!context.mounted) return null;
  final title = language == 'English' ? 'Change cue' : 'غيّر العصاية';
  final hint = language == 'English'
      ? 'Force and Spin apply to your next shots.'
      : 'القوة والسبين هيتطبقوا من الضربة الجاية.';
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) {
      return Container(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: Color(0xFF14102A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: cues.length,
                itemBuilder: (context, i) {
                  final cue = cues[i];
                  final equipped = cue.id == currentCueId;
                  return ListTile(
                    leading: SizedBox(
                      width: 56,
                      child: PoolMiniCue(
                        shaftTop: cue.shaftTop,
                        shaftBottom: cue.shaftBottom,
                        butt: cue.butt,
                      ),
                    ),
                    title: Text(
                      language == 'English' ? cue.name : cue.nameAr,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    subtitle: Text(
                      'Force ${cue.force} • Aim ${cue.aim} • '
                      'Spin ${cue.spin} • Time ${cue.time}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                    trailing: equipped
                        ? Icon(
                            Icons.check_circle_rounded,
                            color: KivooTheme.goldCoin,
                          )
                        : null,
                    onTap: () {
                      SoundManager.playClick();
                      Navigator.of(context).pop(cue.id);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}
