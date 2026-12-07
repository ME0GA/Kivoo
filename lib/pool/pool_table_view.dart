import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_table_art.dart';
import 'pool_widgets.dart';

/// Logical table size the painter uses: the 100x50 playfield plus a
/// 4.5-unit rail on every side, the reference's rail-to-cloth ratio.
/// Shared by the online screen and the local (Practice / vs AI)
/// screen so both tables measure identically.
const double poolViewWidth = 109;
const double poolViewHeight = 59;
const double poolViewRail = 4.5;

/// The table texture (assets/pool/table.png, 1600 x 910), generated at
/// 13.8 px per table unit: a 110 px rail band around 1380 x 690 of
/// cloth, which is the 100 x 50 playfield exactly. It maps 1:1 onto the
/// 116 x 66 outer box, so it is drawn with no stretch. Loaded once per
/// match screen and handed to [PoolTablePainter] as
/// [PoolTablePainter.tableImage]; null until it loads (or if the asset
/// is missing), when the table art falls back to a flat frame and
/// cloth and never crashes.
Future<ui.Image?> loadPoolTableImage() async {
  try {
    final data = await rootBundle.load('assets/pool/table.png');
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(),
    );
    final frame = await codec.getNextFrame();
    return frame.image;
  } catch (_) {
    return null;
  }
}

/// Where the table photo lands on the table, in playfield units
/// (x: 0..100 across, y: 0..50 down; the rail is -4..0 / 50..54).
///
/// Least-squares fit of the RECOLOURED LONDON photo's measured pocket
/// centroids (alpha==0 hole centroids on the 1771x980 v2 image:
/// TL (66.27, 66.55), TM (883.88, 46.89), TR (1701.22, 66.46),
/// BL (66.23, 909.52), BM (884.42, 928.33), BR (1701.68, 910.21))
/// onto the physics pockets (0,0) (50,0) (100,0)
/// (0,50) (50,50) (100,50):
///   x = -4.058 + 108.305 * fx,  y = -3.490 + 57.214 * fy.
///
/// Max residual 0.752 units — inside the ~1.5-unit threshold.
/// The v1 (regenerated Neon) rect scores max 3.51 on THESE
/// centroids — do NOT restore it.
///
/// CAVEAT: dest aspect 1.893 vs photo 1.807 — the image is stretched
/// ~4.8% horizontally (pockets align; rails/felt run ~5% wider;
/// balls and overdrawn pockets stay round because the painter draws
/// them). The uniform-aspect alternative would push corner residuals
/// over the bar, so the least-squares rect stands unless a render
/// shows it looking wrong.
///
/// NOTE on the pocket holes: the photo's holes are TRANSPARENT
/// (alpha=0), not black discs — libwebp's lossless encoder rewrites
/// RGB under alpha=0, so an image viewer shows junk colours at the
/// hole centres. Alpha is bit-identical to London's, so in Flutter
/// (premultiplied alpha) the holes render transparent exactly as
/// London's do, and the painter's black overdraw below is what
/// renders them black in-app. Judge the holes in the rendered app,
/// never in a viewer.
const Rect poolTableImageDest = Rect.fromLTWH(
  -4.058,
  -3.490,
  108.305,
  57.214,
);

/// How much bigger (table units) the overdrawn pocket holes are than
/// the physics capture radius: the photo's own holes measure ~3.1-3.5
/// units in radius, so physics + 1.3 fully covers them at the physics
/// positions (corner 3.5, side 3.3).
const double poolPocketOverdraw = 1.3;

/// Avatar circle for a seat: the player's initial on a seat-coloured
/// gradient (gold for seat 0, blue for seat 1), like the 8 Ball Pool
/// header. No photo exists in the state, so the initial stands in.
class PoolAvatarCircle extends StatelessWidget {
  const PoolAvatarCircle({required this.name, required this.seat, this.size = 40});
  final String name;
  final int seat;

  /// Diameter in px (40 in player cards; 28 in the compact side rail).
  final double size;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return Container(
      width: size,
      height: size,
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
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.45,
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
            onPanDown: enabled ? (d) => _setFromLocal(d.localPosition) : null,
            onPanUpdate: enabled ? (d) => _setFromLocal(d.localPosition) : null,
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
    this.tableImage,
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

  /// The photo-like table base image (see [loadPoolTableImage]).
  /// Null while loading or if the asset is missing: the painter
  /// falls back to a painted violet Neon World base ([_drawFallbackTable]).
  final ui.Image? tableImage;

  /// Legacy sticker flag (Settings "Table Stickers"). The old giant
  /// "K" watermark was removed outright and nothing is drawn for
  /// this flag any more — the photo already carries the table's own
  /// centre line. Kept so existing call sites keep compiling.
  final bool showStickers;

  /// Pocket index (into [poolPockets]) the shooter called: drawn with
  /// a bright green glow so the called pocket is unmistakable.
  final int? highlightPocket;

  /// True while a call is still owed (on the 8, or under
  /// call-pocket-all-shots) and no pocket has been called yet: every
  /// pocket gets a soft gold hint ring ("tap a pocket").
  final bool showPocketHint;

  // Width first: the table is drawn as wide as its box, and the rail
  // band may run a little past the box vertically rather than the
  // whole table shrinking to fit the height (that shrink is what left
  // dead space around a landscape table).
  double _scale(Size size) {
    final byWidth = size.width / poolViewWidth;
    final byHeight = size.height / (poolViewHeight - 2);
    return math.min(byWidth, byHeight);
  }

  Offset _toPx(Size size, double x, double y) {
    final s = _scale(size);
    final ox = (size.width - poolViewWidth * s) / 2;
    final oy = (size.height - poolViewHeight * s) / 2;
    return Offset(ox + (x + poolViewRail) * s, oy + (y + poolViewRail) * s);
  }

  double _r(Size size) => poolBallRadius * _scale(size);

  @override
  void paint(Canvas canvas, Size size) {
    // Nothing the table paints may leave its own box: the cue
    // used to run across the power rail and the label beside it.
    canvas.clipRect(Offset.zero & size);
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
    // Table base: the photo, fitted so its pockets land on the
    // physics pockets (see [poolTableImageDest]). The photo is drawn
    // slightly larger than the table so its rails reach the table
    // edge; pocket holes are overdrawn at the exact physics
    // positions below. While the image loads (or if the asset is
    // missing) a painted violet base stands in — never a crash, never
    // the old green painter table.
    // Procedural table: frame, carved rails, cushion bevel,
    // felt with depth and real pockets, all drawn from geometry
    // in table units (see pool_table_art.dart). The old
    // hue-shifted photo base is no longer drawn.
    // The reference table is seen from a raised camera, not straight
    // down. Everything below is authored flat in the 100 x 50
    // playfield and projected through one perspective matrix, so the
    // frame, cloth, pockets, balls, aim guide and cue all inherit the
    // same tilt. Touch is unprojected through the inverse (see
    // _toTable in the game screens).
    canvas.save();
    canvas.transform(PoolTableCamera.matrix(size).storage);
    // The texture the painter draws, handed over before the table art.
    PoolTableArt.image = tableImage;
    PoolTableArt.paintTable(
      canvas,
      toPx: (x, y) => _toPx(size, x, y),
      s: s,
    );
    // Head string + spots (the photo's own centre line sits at x=50;
    // the head string at x=25 is a gameplay line, drawn on top).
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
    // Pockets are part of the table art now: PoolTableArt draws the
    // jaws, the leather rim and the gold trim at the exact physics
    // pocket positions.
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
    // Ball-in-hand placement preview: the ball where it will sit, and
    // an arrow along the aim showing where it will be sent from there.
    // The recording asks for exactly this - drag the ball itself, with
    // an arrow telling you where it goes.
    if (ballInHand && placeX != null && placeY != null) {
      final c = _toPx(size, placeX!, placeY!);
      final rad = _r(size);
      final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
      // The arrow first, so the ball sits on top of its tail.
      final tail = c + dir * (rad * 1.25);
      final head = c + dir * (rad * 4.6);
      final wing = Offset(-dir.dy, dir.dx) * (rad * 0.55);
      canvas.drawLine(
        tail,
        head,
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.55)
          ..strokeWidth = math.max(1.4, 0.26 * s)
          ..strokeCap = StrokeCap.round,
      );
      final path = Path()
        ..moveTo(head.dx + dir.dx * rad * 0.9, head.dy + dir.dy * rad * 0.9)
        ..lineTo(head.dx + wing.dx, head.dy + wing.dy)
        ..lineTo(head.dx - wing.dx, head.dy - wing.dy)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = KivooTheme.goldCoin.withValues(alpha: 0.75),
      );
      canvas.drawCircle(
        c,
        rad,
        Paint()..color = Colors.white.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        c,
        rad,
        Paint()
          ..color = KivooTheme.goldCoin
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    // Aim guide + cue stick — AIM COUPLING INVARIANT: both are
    // drawn from the SAME [aimAngle] and pivot around the cue ball
    // together. The cue is NOT gated on the guide: with the
    // guideline switched off the guide hides but the cue must still
    // track the aim (before this fix the whole block was skipped
    // when guide == null, so the stick vanished with the line). The
    // stick is allowed to overhang the table onto the hall
    // background like the video's cue — the screens give this
    // CustomPaint a Clip.none Stack for exactly that.
    final cue = _cueBall();
    if (cue != null && cue.onTable) {
      if (guide != null) _drawAimGuide(canvas, size, cue);
      if (showCueStick) {
        _drawCueStick(canvas, size, cue);
      }
    }
    canvas.restore(); // end of the projected table group
  }

  PoolBall? _cueBall() {
    for (final b in balls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  /// Fallback table base (image missing / still loading): a painted
  /// NEON WORLD table in Kivoo's colours — near-black violet frame
  /// with a gold pinstripe, violet felt (#8B5CF6 centre fading to
  /// #4C1D95 at the edges) with a faint centre line. Deliberately
  /// plain: it is only a stand-in until the photo loads, never the
  /// old green painter table — and never the old beige one either.
  void _drawFallbackTable(Canvas canvas, Size size, Rect tableRect, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(tableRect, Radius.circular(10 * s)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF201A33), Color(0xFF06050E)],
        ).createShader(tableRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.deflate(0.5 * s),
        Radius.circular(9 * s),
      ),
      Paint()
        ..color = const Color(0xFFFACC15).withValues(alpha: 0.8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.35 * s),
    );
    final feltRect = Rect.fromLTWH(
      tableRect.left + poolViewRail * s,
      tableRect.top + poolViewRail * s,
      poolTableWidth * s,
      poolTableHeight * s,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(feltRect, Radius.circular(4 * s)),
      Paint()
        ..shader = const RadialGradient(
          center: Alignment.center,
          radius: 0.9,
          colors: [Color(0xFF8B5CF6), Color(0xFF4C1D95)],
          stops: [0.0, 1.0],
        ).createShader(feltRect),
    );
    // Faint centre line, like the photo's own seam.
    final midTop = _toPx(size, poolTableWidth / 2, 0);
    final midBottom = _toPx(size, poolTableWidth / 2, poolTableHeight);
    canvas.drawLine(
      midTop,
      midBottom,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..strokeWidth = math.max(1, 0.2 * s),
    );
  }

  /// The called pocket: a bright green ring + outer glow around the
  /// hole, so it reads at a glance even mid-aim. The ring sits
  /// outside the overdrawn hole ([_drawPocket] radius).
  void _drawPocketHighlight(
    Canvas canvas,
    Size size,
    int pocketIndex,
    double s,
  ) {
    if (pocketIndex < 0 || pocketIndex >= poolPockets.length) return;
    final p = poolPockets[pocketIndex];
    final c = _toPx(size, p.x, p.y);
    final r = (p.radius + poolPocketOverdraw) * s;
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

  /// The "tap a pocket" hint: a soft gold ring on one pocket,
  /// outside the overdrawn hole.
  void _drawPocketHint(Canvas canvas, Size size, int pocketIndex, double s) {
    if (pocketIndex < 0 || pocketIndex >= poolPockets.length) return;
    final p = poolPockets[pocketIndex];
    final c = _toPx(size, p.x, p.y);
    final r = (p.radius + poolPocketOverdraw) * s;
    canvas.drawCircle(
      c,
      r + 0.35 * s,
      Paint()
        ..color = const Color(0xFFF6C453).withValues(alpha: 0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.3 * s),
    );
  }

  /// A pocket, drawn at the EXACT physics position on top of the
  /// photo: the photo's own hole is covered by a bigger PLAIN BLACK
  /// hole (physics radius + [poolPocketOverdraw]) — London's pockets
  /// are plain black holes with silver brackets, and the v1 gold rims
  /// are gone entirely (removed in the Neon World v2 round). The
  /// photo's own silver brackets stay visible around the overdraw.
  /// The photo's holes sit up to ~0.75 units off the physics spot
  /// (worst hole-centroid residual under the v2 dest rect), so the
  /// overdraw radius is what makes the photo's hole disappear; a
  /// faint crescent of the corner pockets' dark throat shadow can
  /// still peek out beyond the drawn hole, where it reads as pocket
  /// shadow. Position and capture radius still come from [PoolPocket]
  /// unchanged — only the painting.
  void _drawPocket(Canvas canvas, Size size, PoolPocket p, double s) {
    final c = _toPx(size, p.x, p.y);
    final r = (p.radius + poolPocketOverdraw) * s;
    // Recess: a dark ring outside the hole, so the pocket sits down
    // into the rail instead of floating on it.
    canvas.drawCircle(
      c,
      r + 0.5 * s,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.5 * s),
    );
    // Deep hole: pure black centre fading to a dark leather edge.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.15, -0.15),
          radius: 0.95,
          colors: [Color(0xFF000000), Color(0xFF120806)],
          stops: [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Inner shadow along the top of the hole: the far wall of the
    // pocket in shade, which sells the depth.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.82),
      math.pi * 1.05,
      math.pi * 0.9,
      false,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.35 * s),
    );
  }

  /// Contact shadow under a ball (light comes from the top-left):
  /// a wide soft oval offset down-right plus a tighter dark core
  /// right under the ball, so the sphere sits ON the felt instead
  /// of floating on it. Cheap ovals, no blur pass.
  void _drawBallShadow(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    // Ambient spread, then the cast shadow, then a dark core right
    // where the sphere meets the felt — three weights instead of two
    // so the ball is anchored rather than haloed.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.36, c.dy + r * 0.46),
        width: r * 2.0,
        height: r * 1.55,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.16),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.24, c.dy + r * 0.32),
        width: r * 1.55,
        height: r * 1.15,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.24),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.12, c.dy + r * 0.20),
        width: r * 1.05,
        height: r * 0.70,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.30),
    );
  }

  /// A ball as a 3D sphere, not a flat disc: a radial gradient lit
  /// from the top-left (hot white highlight fading into the ball
  /// colour, then a darkened rim at the bottom-right), a crisp
  /// specular dot, a warm rim-light arc on the lower-right edge
  /// (bounce light off the felt) and a shaded lower arc. Radius and
  /// position come from the engine unchanged; the number stays on a
  /// crisp white disc with a dark numeral.
  void _drawBall(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    final s = _scale(size);
    // A sphere, not a disc with a white smear on it: the body keeps
    // its own colour across the lit face and only falls off towards
    // the shadow side, the way a phenolic ball does under a hall
    // light. The bright spot is drawn separately, small and hard,
    // further down; a white stop inside this gradient turned the top
    // third of every ball into a pale blob at game scale.
    final base = poolBallColor(b.n);
    final dark = Color.lerp(base, Colors.black, 0.42) ?? base;
    final light = Color.lerp(base, Colors.white, b.n == 0 ? 0.06 : 0.22) ?? base;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.40, -0.44),
          radius: 1.12,
          // The last stop used to fall to near-black, which shrank
          // the visible sphere to about nine tenths of its radius: on
          // the rack that read as a gap between balls that are in fact
          // touching. The rim keeps the ball's own colour now.
          colors: <Color>[
            light,
            base,
            dark,
            dark,
          ],
          stops: const [0.0, 0.40, 0.80, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.48)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.10 * s),
    );
    if (b.n != 0) {
      if (b.n >= 9) {
        // Stripe: white band across the middle, shaded top-to-bottom
        // so the band curves with the sphere instead of reading flat.
        final band = Rect.fromLTWH(c.dx - r, c.dy - r * 0.45, 2 * r, r * 0.9);
        canvas.save();
        canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: r)));
        canvas.drawRect(band, Paint()..color = Colors.white);
        canvas.drawRect(
          band,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.40, -0.44),
              radius: 1.12,
              colors: [
                Colors.white,
                Colors.white.withValues(alpha: 0.55),
                Colors.black.withValues(alpha: 0.10),
                Colors.black.withValues(alpha: 0.35),
              ],
              stops: const [0.0, 0.42, 0.86, 1.0],
            ).createShader(Rect.fromCircle(center: c, radius: r)),
        );
        canvas.restore();
      }
      // Number in a white circle (on the band for stripes), ringed
      // so the disc stays crisp against the ball colour, with a
      // faint drop shadow so the disc sits on the sphere. The disc
      // is 0.66r and the numeral is set large (1.35x the disc radius
      // for one digit, 1.05x for two) so the number stays legible at
      // real game size — a ball is only ~15px across on an 844px
      // screen, and the old 0.55r disc / 1.2x numeral read as mush.
      // Colours match the video frame: 1 yellow, 2 blue, 3 red,
      // 4 purple, 5 orange, 6 green, 7 maroon, 8 black, 9-15 stripes.
      // The disc is a detail on the ball, not the ball: 0.50r instead
      // of 0.66r, and not pure white, so it stops blowing out at game
      // size and the colour carries the sphere.
      final numR = r * 0.50;
      canvas.drawCircle(
        Offset(c.dx + numR * 0.10, c.dy + numR * 0.12),
        numR,
        Paint()..color = Colors.black.withValues(alpha: 0.32),
      );
      canvas.drawCircle(
        c,
        numR,
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
      canvas.drawCircle(
        c,
        numR,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.18)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.5, 0.08 * s),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '${b.n}',
          style: TextStyle(
            color: Colors.black87,
            fontSize: numR * (b.n >= 10 ? 0.78 : 0.92),
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
    }
    // Specular highlight (top-left): a soft hot spot plus a tiny
    // hard dot, the way a real phenolic ball catches the hall light.
    canvas.drawCircle(
      Offset(c.dx - r * 0.40, c.dy - r * 0.44),
      r * 0.26,
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );
    canvas.drawCircle(
      Offset(c.dx - r * 0.44, c.dy - r * 0.48),
      r * 0.10,
      Paint()..color = Colors.white.withValues(alpha: 0.95),
    );
    // Rim light along the bottom-right edge (felt bounce) and a
    // shaded arc at the very bottom, so the sphere has a lit side
    // and a dark side.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.94),
      math.pi * 0.05,
      math.pi * 0.45,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.38)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.14 * s),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.92),
      math.pi * 0.35,
      math.pi * 0.5,
      false,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.2 * s),
    );
  }

  /// Aim guide, restyled to the video: one THIN light line from the
  /// cue ball's edge to the wall/ghost ball (no thick glow pass) plus
  /// a ghost-ball outline. Behaviour unchanged — same [guide] math,
  /// same predicted directions, only the paint.
  /// The reference aim guide: a long line from the cue ball to the
  /// contact point, the projected path continuing to the cushion, a
  /// ringed ghost ball at contact, the object ball's projected
  /// direction and the cue ball's deflection.
  /// The pale disc the reference lays on the cue ball while aiming: a
  /// translucent white wash plus a thin ring, so the cue ball and the
  /// aim point read at a glance over the cloth.
  void _drawCueBallDisc(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final c = _toPx(size, cue.x, cue.y);
    final r = _r(size) * 1.55;
    canvas.drawCircle(
      c,
      r,
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.16 * s)
        ..color = Colors.white.withValues(alpha: 0.5),
    );
  }

  void _drawAimGuide(Canvas canvas, Size size, PoolBall cue) {
    final g = guide!;
    final s = _scale(size);
    final cuePx = _toPx(size, cue.x, cue.y);
    final end = _toPx(size, g.wallX, g.wallY);
    final dir = end - cuePx;
    final len = dir.distance;
    if (len <= 0) return;
    final unit = dir / len;
    final start = cuePx + unit * (_r(size) + 0.3 * s);
    // The ring marks the cue ball's centre AT CONTACT: exactly one ball
    // diameter behind the centre of the ball it hits, measured on that
    // ball's drawn position. It is derived here rather than read from
    // the guide's ghost point so the ring's edge always touches the
    // ball, whatever units the guide reports.
    final hit = g.hitBall == null
        ? null
        : balls.firstWhere(
            (b) => b.n == g.hitBall,
            orElse: () => balls.first,
          );
    final hitPx = hit == null ? null : _toPx(size, hit.x, hit.y);
    final ghost = hitPx == null ? null : hitPx - unit * (2 * _r(size));
    final lineEnd = ghost ?? end;

    // Main line: a wide soft glow under a crisp core.
    canvas.drawLine(
      start,
      lineEnd,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.10)
        ..strokeWidth = math.max(3.0, 1.15 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      start,
      lineEnd,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92)
        ..strokeWidth = math.max(1.2, 0.30 * s)
        ..strokeCap = StrokeCap.round,
    );

    if (ghost == null) return;

    // The guide stops at the contact point. Nothing is drawn past the
    // first ball it touches: no projected run-through, so the line can
    // never read as passing through a rack.

    // Ghost ball at the contact point.
    canvas.drawCircle(
      ghost,
      _r(size),
      Paint()..color = Colors.white.withValues(alpha: 0.10),
    );
    canvas.drawCircle(
      ghost,
      _r(size),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.2, 0.30 * s),
    );
    canvas.drawCircle(
      ghost,
      _r(size) * 0.16,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );

    // Object ball's projected direction (the line of centres), as a
    // SHORT stub. It used to run 24 table units, a quarter of the cloth,
    // which on a head-on shot carried it straight through the rack and
    // out the far side - the line that read as the guideline running
    // through the balls. Three units is a direction, not a path.
    final hitPoint = hitPx!;
    final objEnd = Offset(
      hitPoint.dx + g.ballDirX * 3.0 * s,
      hitPoint.dy + g.ballDirY * 3.0 * s,
    );
    canvas.drawLine(
      hitPoint,
      objEnd,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.white.withValues(alpha: 0.90),
            Colors.white.withValues(alpha: 0.12),
          ],
        ).createShader(Rect.fromPoints(hitPoint, objEnd))
        ..strokeWidth = math.max(1.4, 0.34 * s)
        ..strokeCap = StrokeCap.round,
    );

    // Cue ball deflection (tangent), dashed and shorter.
    if (g.cueDirX != 0 || g.cueDirY != 0) {
      final cueEnd = Offset(
        ghost.dx + g.cueDirX * 14 * s,
        ghost.dy + g.cueDirY * 14 * s,
      );
      _dashedLine(
        canvas,
        ghost,
        cueEnd,
        s,
        Colors.yellowAccent.withValues(alpha: 0.85),
      );
    }
  }

  /// A dashed segment, in table pixels, used for the projected paths.
  void _dashedLine(
    Canvas canvas,
    Offset a,
    Offset b,
    double s,
    Color colour,
  ) {
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    final dash = 1.6 * s;
    final gap = 1.2 * s;
    final paint = Paint()
      ..color = colour
      ..strokeWidth = math.max(1.0, 0.26 * s)
      ..strokeCap = StrokeCap.round;
    var t = 0.0;
    while (t < total) {
      final t2 = math.min(t + dash, total);
      canvas.drawLine(a + dir * t, a + dir * t2, paint);
      t = t2 + gap;
    }
  }

  /// A tapered quad (a trapezoid) between two points: the cue is a
  /// real tapered stick, wide at the butt and narrow at the tip, not
  /// a constant-width line. [wFrom]/[wTo] are full widths in px.
  void _drawTaperedQuad(
    Canvas canvas,
    Offset from,
    Offset to,
    double wFrom,
    double wTo,
    Paint paint,
  ) {
    final d = to - from;
    final len = d.distance;
    if (len <= 0) return;
    final n = Offset(-d.dy / len, d.dx / len);
    canvas.drawPath(
      Path()
        ..moveTo(from.dx + n.dx * wFrom / 2, from.dy + n.dy * wFrom / 2)
        ..lineTo(to.dx + n.dx * wTo / 2, to.dy + n.dy * wTo / 2)
        ..lineTo(to.dx - n.dx * wTo / 2, to.dy - n.dy * wTo / 2)
        ..lineTo(from.dx - n.dx * wFrom / 2, from.dy - n.dy * wFrom / 2)
        ..close(),
      paint,
    );
  }

  /// Lighten [c] toward white by [t] (0..1).
  Color _lighten(Color c, double t) =>
      Color.lerp(c, Colors.white, t.clamp(0.0, 1.0))!;

  /// Darken [c] toward black by [t] (0..1).
  Color _darken(Color c, double t) =>
      Color.lerp(c, Colors.black, t.clamp(0.0, 1.0))!;

  /// A tapered quad whose centreline is shifted along [perp] by
  /// [centerFrom]/[centerTo] (px): the building block for the cue's
  /// 3D cross-section — the dark base, the mid body and the bright
  /// top strip are three such quads stacked on the same axis.
  void _drawCueQuad(
    Canvas canvas,
    Offset from,
    Offset to,
    double wFrom,
    double wTo,
    Offset perp,
    double centerFrom,
    double centerTo,
    Paint paint,
  ) {
    final d = to - from;
    final len = d.distance;
    if (len <= 0) return;
    final cf = from + perp * centerFrom;
    final ct = to + perp * centerTo;
    canvas.drawPath(
      Path()
        ..moveTo(cf.dx + perp.dx * wFrom / 2, cf.dy + perp.dy * wFrom / 2)
        ..lineTo(ct.dx + perp.dx * wTo / 2, ct.dy + perp.dy * wTo / 2)
        ..lineTo(ct.dx - perp.dx * wTo / 2, ct.dy - perp.dy * wTo / 2)
        ..lineTo(cf.dx - perp.dx * wFrom / 2, cf.dy - perp.dy * wFrom / 2)
        ..close(),
      paint,
    );
  }

  /// One cue segment painted as a round cylinder: a dark base the
  /// full width, a mid body (2/3 width, tone running [midFrom] ->
  /// [midTo] along the axis) and a bright strip near the top edge,
  /// so the stick reads as 3D wood at any aim angle. [perp] is the
  /// unit normal to the cue axis.
  void _drawCueSegment(
    Canvas canvas,
    Offset from,
    Offset to,
    double wFrom,
    double wTo,
    Offset perp,
    Color midFrom,
    Color midTo, {
    double hiAlpha = 0.55,
  }) {
    final mid = Color.lerp(midFrom, midTo, 0.5)!;
    // Dark base: full width — shows as the dark bottom edge.
    _drawCueQuad(canvas, from, to, wFrom, wTo, perp, 0, 0,
        Paint()..color = _darken(mid, 0.45));
    // Mid body: 2/3 width, tone running tip -> butt.
    _drawCueQuad(
      canvas,
      from,
      to,
      wFrom * 0.66,
      wTo * 0.66,
      perp,
      0,
      0,
      Paint()..shader = ui.Gradient.linear(from, to, [midFrom, midTo]),
    );
    // Bright strip: near the top edge — the gloss on the wood.
    _drawCueQuad(
      canvas,
      from,
      to,
      wFrom * 0.30,
      wTo * 0.30,
      perp,
      0.32 * wFrom,
      0.32 * wTo,
      Paint()..color = Colors.white.withValues(alpha: hiAlpha),
    );
  }

  /// A wood-grain streak along a cue segment: a gently bowed line
  /// [frac] of the way from the centreline toward the top edge
  /// (negative = toward the bottom edge), following the taper.
  void _drawCueGrain(
    Canvas canvas,
    Offset from,
    Offset to,
    double wFrom,
    double wTo,
    Offset perp,
    double frac,
    double bow,
    Color color,
    double width,
  ) {
    final start = from + perp * (frac * wFrom / 2);
    final end = to + perp * (frac * wTo / 2);
    final mid = (start + end) / 2 + perp * bow;
    canvas.drawPath(
      Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, width)
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The cue stick, in one of two paint styles (see [PoolCueStyle]):
  /// the classic wooden cue (tapered maple shaft, grain, brass
  /// ferrule, blue tip, ringed butt) or the futuristic weapon-skin
  /// cue (dark metallic body, glowing accent lines flowing into the
  /// black, silver collars). Both are drawn from behind the cue ball
  /// along the aim direction, pivoting around the cue ball together
  /// with the aim guide (see the coupling note in [paint]). The
  /// stick overhangs the table onto the hall background, like the
  /// frame's cue crossing the rail. Geometry (tip/butt points,
  /// pull-back) is the same for both styles; only the paint differs.
  /// A soft two-pass shadow grounds it on the felt.
  void _drawCueStick(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // Pull-back: the GAP between the tip and the ball is the power. It
    // is measured in table units, so it reads the same at every screen
    // size, and it opens from 0.5 to 15 units (about 0.4 to 13 ball
    // widths) as the drag grows — a visible distance, not a slider.
    final gap = pulling ? (0.5 + power * 14.5) : 0.9;
    final pull = gap * s;
    // A full-length cue: the butt overhangs the table and runs off the
    // edge of the screen like the reference's stick, never a stub
    // floating near the ball.
    // 47 units: the reference's cue is 188 du against a 463 du table,
    // 0.406 of it, and this view box is 116 units wide.
    final stickLen = 62 * s;
    final cuePx = _toPx(size, cue.x, cue.y);
    // Tip point: just behind the cue ball (plus the pull-back gap).
    final tipPoint = cuePx - dir * (poolBallRadius * s + pull);
    final buttPoint = tipPoint - dir * stickLen;
    // The cue RISES with power (the recording: power is the cue being
    // raised, not a slider). On a flat table that reads as the tip
    // leaving the cloth, so the stick lifts a little and its shadow
    // stays behind on the felt, growing softer as the gap opens.
    // Deliberately small: a stick that visibly floats at low power
    // looks broken.
    final liftY = math.pow(power.clamp(0.0, 1.0), 1.5).toDouble() * 0.9 * s;
    // Soft shadow under the stick (two offset passes, no blur).
    final shadowOffset = Offset(0.8 * s, 1.1 * s + liftY * 0.55);
    _drawTaperedQuad(
      canvas,
      tipPoint + shadowOffset,
      buttPoint + shadowOffset,
      0.75 * s,
      1.35 * s,
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );
    _drawTaperedQuad(
      canvas,
      tipPoint + shadowOffset * 0.5,
      buttPoint + shadowOffset * 0.5,
      0.75 * s,
      1.35 * s,
      Paint()..color = Colors.black.withValues(alpha: 0.14),
    );
    // While pulling back, a faint gold glow under the stick.
    if (pulling) {
      canvas.drawLine(
        tipPoint.translate(0, -liftY),
        buttPoint.translate(0, -liftY),
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.22)
          ..strokeWidth = math.max(3, 2.2 * s)
          ..strokeCap = StrokeCap.round,
      );
    }
    // The two paint styles share geometry and coupling; only the
    // paint differs (see [PoolCueStyle]): the classic wooden cue or
    // the futuristic weapon-skin cue. Both draw under the lift, so the
    // raise is one transform and the two styles cannot drift apart.
    canvas.save();
    canvas.translate(0, -liftY);
    if (this.cue?.style == PoolCueStyle.skin) {
      _drawSkinCueStick(canvas, tipPoint, buttPoint, dir, s);
    } else {
      _drawWoodCueStick(canvas, tipPoint, buttPoint, dir, s);
    }
    canvas.restore();
  }

  /// The classic wooden cue (see [_drawCueStick]): blue tip | brass
  /// ferrule | long maple shaft with wood grain | dark butt with
  /// gold rings + butt cap. Widths in px (* s). The cue's own
  /// colours still drive the shaft/butt, so an equipped cue keeps
  /// its look — only the shading is new.
  void _drawWoodCueStick(
    Canvas canvas,
    Offset tipPoint,
    Offset buttPoint,
    Offset dir,
    double s,
  ) {
    final perp = Offset(-dir.dy, dir.dx);
    final total = (buttPoint - tipPoint).distance;
    if (total <= 0) return;
    // Proportions of a real cue: short tip, brass ferrule, the long
    // maple shaft, a wrapped handle, then the heavy butt.
    final tipEnd = tipPoint - dir * (total * 0.028);
    final ferruleEnd = tipEnd - dir * (total * 0.050);
    final shaftEnd = ferruleEnd - dir * (total * 0.470);
    final wrapEnd = shaftEnd - dir * (total * 0.105);
    final shaftTop = this.cue?.shaftTop ?? const Color(0xFFF0E2C4);
    final shaftBottom = this.cue?.shaftBottom ?? const Color(0xFFC9A97E);
    final buttColor = this.cue?.butt ?? const Color(0xFF5D4037);

    // Blue tip, with a darker rounded striking face.
    _drawCueSegment(
      canvas,
      tipPoint,
      tipEnd,
      0.58 * s,
      0.64 * s,
      perp,
      const Color(0xFF1E88E5),
      const Color(0xFF1565C0),
      hiAlpha: 0.45,
    );
    canvas.drawCircle(
      tipPoint,
      0.32 * s,
      Paint()..color = const Color(0xFF0D47A1),
    );

    // Brass ferrule, visibly wider than the tip.
    _drawCueSegment(
      canvas,
      tipEnd,
      ferruleEnd,
      0.64 * s,
      0.74 * s,
      perp,
      const Color(0xFFF2D67C),
      const Color(0xFFC9A227),
      hiAlpha: 0.6,
    );
    canvas.drawLine(
      ferruleEnd + perp * 0.38 * s,
      ferruleEnd - perp * 0.38 * s,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..strokeWidth = math.max(1, 0.26 * s),
    );

    // Long maple shaft: 3D body, wood grain, gloss along the top edge.
    _drawCueSegment(
      canvas,
      ferruleEnd,
      shaftEnd,
      0.74 * s,
      1.02 * s,
      perp,
      shaftTop,
      shaftBottom,
      hiAlpha: 0.5,
    );
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, 0.30, 0.10 * s, const Color(0xFF8D6E63).withValues(alpha: 0.28), 0.30 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, -0.32, -0.08 * s, const Color(0xFF8D6E63).withValues(alpha: 0.20), 0.26 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, 0.36, 0.0, Colors.white.withValues(alpha: 0.16), 0.22 * s);

    // Wrapped handle: dark blue leather with pale cross bands.
    _drawCueSegment(
      canvas,
      shaftEnd,
      wrapEnd,
      1.02 * s,
      1.14 * s,
      perp,
      const Color(0xFF2A3E74),
      const Color(0xFF16224A),
      hiAlpha: 0.30,
    );
    for (var i = 0; i < 9; i++) {
      final t = (i + 0.5) / 9;
      final c = Offset.lerp(shaftEnd, wrapEnd, t)!;
      final w = (1.02 + (1.14 - 1.02) * t) * s;
      canvas.drawLine(
        c + perp * (w * 0.34),
        c - perp * (w * 0.34),
        Paint()
          ..color = const Color(0xFFBFD0F0).withValues(alpha: 0.5)
          ..strokeWidth = math.max(1, 0.09 * s),
      );
    }
    canvas.drawLine(
      shaftEnd + perp * 0.55 * s,
      shaftEnd - perp * 0.55 * s,
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.85)
        ..strokeWidth = math.max(1.2, 0.26 * s),
    );

    // Heavy butt: dark wood, three gold inlay rings.
    _drawCueSegment(
      canvas,
      wrapEnd,
      buttPoint,
      1.14 * s,
      1.34 * s,
      perp,
      buttColor,
      _darken(buttColor, 0.22),
      hiAlpha: 0.35,
    );
    for (final f in <double>[0.18, 0.52, 0.86]) {
      final c = Offset.lerp(wrapEnd, buttPoint, f)!;
      final w = (1.14 + (1.34 - 1.14) * f) * s;
      canvas.drawLine(
        c + perp * (w * 0.5 + 0.04 * s),
        c - perp * (w * 0.5 + 0.04 * s),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.5)
          ..strokeWidth = math.max(1.5, 0.5 * s),
      );
      canvas.drawLine(
        c + perp * (w * 0.5),
        c - perp * (w * 0.5),
        Paint()
          ..color = const Color(0xFFFFD54F)
          ..strokeWidth = math.max(1.5, 0.34 * s),
      );
    }

    // Butt cap: near-black end with a gold edge line.
    final capStart = buttPoint + dir * (total * 0.055);
    _drawCueQuad(
      canvas,
      capStart,
      buttPoint,
      1.32 * s,
      1.36 * s,
      perp,
      0,
      0,
      Paint()..color = const Color(0xFF1A1210),
    );
    canvas.drawLine(
      capStart + perp * 0.68 * s,
      capStart - perp * 0.68 * s,
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.8)
        ..strokeWidth = math.max(1, 0.26 * s),
    );
  }

  /// A glowing line: a wide soft pass underneath and a bright core
  /// on top, so an accent line reads as lit, not painted. Used by
  /// the skin cue's energy lines and rings.
  void _drawGlowLine(
    Canvas canvas,
    Offset from,
    Offset to,
    Color color, {
    required double coreWidth,
    required double glowWidth,
  }) {
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color.withValues(alpha: 0.30)
        ..strokeWidth = glowWidth
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      from,
      to,
      Paint()
        ..color = color.withValues(alpha: 0.95)
        ..strokeWidth = coreWidth
        ..strokeCap = StrokeCap.round,
    );
  }

  /// One accent band flowing across the skin cue's shaft: a
  /// parallelogram slanted along the axis, bright accent at the top
  /// edge fading to transparent at the bottom edge — the purple
  /// panels of the reference skin flowing into the black body.
  /// [distance] is how far along the shaft (from [shaftStart]) the
  /// band's leading edge sits; [slant] shifts its top edge further
  /// along the axis.
  void _drawSkinBand(
    Canvas canvas,
    Offset shaftStart,
    Offset dir,
    Offset perp,
    double distance,
    double bandLen,
    double slant,
    double wFrom,
    double wTo,
    double shaftLen,
    Color accent,
  ) {
    double widthAt(double d) =>
        wFrom + (wTo - wFrom) * (d / shaftLen);
    final w0 = widthAt(distance);
    final w1 = widthAt(distance + bandLen);
    final c0 = shaftStart - dir * distance;
    final c1 = shaftStart - dir * (distance + bandLen);
    final p1 = c0 - perp * (w0 / 2);
    final p2 = c1 - perp * (w1 / 2);
    final p3 = c1 + perp * (w1 / 2) + dir * slant;
    final p4 = c0 + perp * (w0 / 2) + dir * slant;
    final topCenter = (p4 + p3) / 2;
    final bottomCenter = (p1 + p2) / 2;
    canvas.drawPath(
      Path()
        ..moveTo(p1.dx, p1.dy)
        ..lineTo(p2.dx, p2.dy)
        ..lineTo(p3.dx, p3.dy)
        ..lineTo(p4.dx, p4.dy)
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(
          topCenter,
          bottomCenter,
          [accent.withValues(alpha: 1.0), accent.withValues(alpha: 0.25)],
        ),
    );
  }

  /// The equipped skin's cue, drawn as a real cue: a taper from the
  /// tip (0.32 * s) to the butt cap (1.30 * s) in the five parts a cue
  /// has - blue tip, white ferrule, shaft, wrap, butt - so it reads as
  /// a stick and not as a flat bar. The skin's own colours still drive
  /// the shaft, wrap and butt.
  void _drawSkinCueStick(
    Canvas canvas,
    Offset tipPoint,
    Offset buttPoint,
    Offset dir,
    double s,
  ) {
    final perp = Offset(-dir.dy, dir.dx);
    final skin = this.cue!;
    final accent = skin.accent;
    final glow = _lighten(accent, 0.35);
    final total = (buttPoint - tipPoint).distance;
    if (total <= 0) return;
    final tipEnd = tipPoint - dir * (total * 0.018);
    final ferruleEnd = tipEnd - dir * (total * 0.032);
    final shaftEnd = ferruleEnd - dir * (total * 0.545);
    final wrapEnd = shaftEnd - dir * (total * 0.135);

    // Blue tip.
    _drawCueSegment(
      canvas,
      tipPoint,
      tipEnd,
      0.32 * s,
      0.34 * s,
      perp,
      const Color(0xFF3E7BF0),
      const Color(0xFF1B4AA8),
      hiAlpha: 0.4,
    );
    // White ferrule.
    _drawCueSegment(
      canvas,
      tipEnd,
      ferruleEnd,
      0.36 * s,
      0.40 * s,
      perp,
      const Color(0xFFFAFAFF),
      const Color(0xFFC9CBD6),
      hiAlpha: 0.5,
    );
    // Shaft: the skin's colours, tapering out towards the wrap.
    _drawCueSegment(
      canvas,
      ferruleEnd,
      shaftEnd,
      0.42 * s,
      0.80 * s,
      perp,
      skin.shaftTop,
      skin.shaftBottom,
      hiAlpha: 0.26,
    );
    // Wrapped handle.
    _drawCueSegment(
      canvas,
      shaftEnd,
      wrapEnd,
      0.82 * s,
      1.00 * s,
      perp,
      _lighten(accent, 0.12),
      skin.shaftBottom,
      hiAlpha: 0.3,
    );
    // Butt, widening to the cap.
    _drawCueSegment(
      canvas,
      wrapEnd,
      buttPoint,
      1.02 * s,
      1.30 * s,
      perp,
      skin.butt,
      Color.lerp(skin.butt, const Color(0xFF000000), 0.4)!,
      hiAlpha: 0.34,
    );
    // Thin accent rings at the joint and the wrap, so the skin's colour
    // reads as a ring on the cue instead of a collar at the tip.
    for (final p in [shaftEnd, wrapEnd]) {
      canvas.drawLine(
        p + perp * 0.55 * s,
        p - perp * 0.55 * s,
        Paint()
          ..color = glow.withValues(alpha: 0.9)
          ..strokeWidth = math.max(1, 0.22 * s),
      );
    }
  }


  @override
  bool shouldRepaint(covariant PoolTablePainter old) => true;
}

/// Side rail (audit item 33): a slim vertical strip beside the table
/// showing each side's remaining balls — group label, the balls still
/// on the table as dots, and the count. The active seat's section is
/// ringed in gold. In practice only your section shows.
///
/// [compact] (landscape) shrinks the sections (28px avatar, tighter
/// padding/spacing) so both seats fit beside the table instead of
/// the second section being cut off at the screen's bottom edge.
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
    this.compact = false,
  });

  final List<PoolBall> balls;
  final String? group0;
  final String? group1;
  final String name0;
  final String name1;

  /// Seat to move, or -1 when nobody's turn is shown (practice).
  final int turnSeat;
  final bool practice;

  /// Landscape compaction (see above).
  final bool compact;

  @override
  Widget build(BuildContext context) {
    Widget section(int seat) {
      final group = seat == 0 ? group0 : group1;
      final name = seat == 0 ? name0 : name1;
      final isTurn = !practice && turnSeat == seat;
      final remaining = poolBallsRemaining(group, balls);
      final onEight = poolIsOnEight(group: group, balls: balls);
      final numbers = <int>[
        if (group == 'solids') ...[
          1,
          2,
          3,
          4,
          5,
          6,
          7,
        ] else if (group == 'stripes') ...[
          9,
          10,
          11,
          12,
          13,
          14,
          15,
        ] else ...[
          1,
          2,
          3,
          4,
          5,
          6,
          7,
          8,
          9,
          10,
          11,
          12,
          13,
          14,
          15,
        ],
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
        padding: EdgeInsets.symmetric(
          vertical: compact ? 4 : 8,
          horizontal: 4,
        ),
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
            PoolAvatarCircle(name: name, seat: seat, size: compact ? 28 : 40),
            SizedBox(height: compact ? 2 : 4),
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
                    size: compact ? 10 : 11,
                    dimmed: isDown(n),
                    ringGold: n == 8 && onEight,
                  ),
              ],
            ),
            SizedBox(height: compact ? 2 : 4),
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
    // never clip the second seat. In compact (landscape) mode the
    // sections shrink enough to fit without scrolling.
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          section(0),
          if (!practice) ...[
            SizedBox(height: compact ? 4 : 8),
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
    // The reference's spin control is the bare ball itself: a white cue
    // ball with a red dot, no plate behind it. The hit target stays 48
    // even though the ball is drawn at 40.
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.45,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: CustomPaint(
                size: const Size(40, 40),
                painter: _SpinButtonPainter(spin: spin),
              ),
            ),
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
    final radius = size.width / 2 - 1;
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
    final dotRadius = radius * 0.26;
    canvas.drawCircle(
      dot,
      dotRadius,
      Paint()..color = const Color(0xFFE53935),
    );
    canvas.drawCircle(
      dot,
      dotRadius,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _SpinButtonPainter old) => old.spin != spin;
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


