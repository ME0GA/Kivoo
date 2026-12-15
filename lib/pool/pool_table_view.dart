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

/// How much wider the cue stick is drawn than its 1:1 table profile.
///
/// The profile itself (0.46 units at the tip widening to 1.38 at the
/// butt) is already a readable stick; scaling it UP made it read as a
/// log next to the reference's thin decorated cue (Mega, 2026-12-15:
/// "العصايه عندنا تخينه اوي"). At 0.88 the shaft runs about 0.5 to 1.0
/// units across - roughly a quarter of a ball width, like the video -
/// while the taper stays obvious. The stick is drawn on a local frame
/// stretched across its own axis by this factor, so tip, ferrule,
/// shaft, wrap and butt keep their proportions to each other.
const double cueWidthScale = 0.88;

/// The gap between the cue's tip and the cue ball, in table units, for a
/// power of 0 to 1. The painter draws the stick with it and the match
/// screen's pull target places the tip with it, so it lives in one place
/// and the stick you can grab is the stick you can see.
///
/// At rest the power is 0.5, and there the tip sits one ball diameter
/// (3 units) off the ball: the reference's resting cue is close enough to
/// read as about to strike, where it used to sit 7.75 units away, about
/// two and a half ball widths. A pull just begun (0.05) closes it to 0.3
/// units and full power opens it to the same 15 units the pull has always
/// had. Only the gap changes: the pull distance, the power mapping and
/// the physics are untouched.
double poolCueGap(double power) {
  final p = power.clamp(0.0, 1.0);
  if (p <= 0.5) return 6.0 * p;
  return 3.0 + (p - 0.5) * 24.0;
}

/// The table texture (assets/pool/table.png, 1504 x 814), generated at
/// 13.8 px per table unit: a 62 px rail band (4.5 units) around
/// 1380 x 690 of cloth, which is the 100 x 50 playfield exactly. It maps
/// 1:1 onto the 109 x 59 outer box, so it is drawn with no stretch.
/// Loaded once per match screen and handed to [PoolTablePainter] as
/// [PoolTablePainter.tableImage]; null until it loads (or if the asset
/// is missing), when the table art falls back to a flat frame and
/// cloth and never crashes.
/// Set when the texture failed to decode. The painter draws it across
/// the table, so a build with a missing texture cannot pass for a build
/// with the right one.
String? poolTableTextureError;

Future<ui.Image?> loadPoolTableImage() async {
  try {
    final data = await rootBundle.load('assets/pool/table.png');
    // The ByteData is a view into the bundle's buffer; slice exactly the
    // bytes this asset owns rather than the whole buffer.
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    final frame = await codec.getNextFrame();
    // Say what actually decoded. If the felt ever comes out the wrong
    // colour again, this line is the difference between guessing and
    // knowing: it prints the real size and byte count of the texture the
    // build shipped, and a stale asset in a web build is a different
    // size and a different byte count from the one in the repo.
    debugPrint(
      '[pool] table texture ok: '
      '${frame.image.width}x${frame.image.height}, '
      '${data.lengthInBytes} bytes',
    );
    poolTableTextureError = null;
    return frame.image;
  } catch (e) {
    // Loud on purpose. This used to swallow the error and return null,
    // and the painter's stand-in then drew a table that was not the
    // texture at all. A build spent days with the wrong felt and there
    // was no error anywhere to point at.
    debugPrint('[pool] table texture FAILED to load: $e');
    poolTableTextureError = '$e';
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
    // Illustrated fallback avatar (no initial-letter placeholder);
    // seat 0 gets the gold frame, seat 1 the violet frame.
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: seat == 0
              ? const Color(0xFF22C55E)
              : const Color(0xFFF97316),
          width: 2.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
        image: const DecorationImage(
          image: AssetImage('assets/pool/avatar_fallback.png'),
          fit: BoxFit.cover,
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
    this.empty = false,
  });
  final int number;
  final double size;
  final bool dimmed;
  final bool ringGold;

  /// An unfilled socket. The reference's trays are dark holes that fill
  /// only when the ball drops; they are not a dimmed preview of every
  /// ball in the group.
  final bool empty;

  @override
  Widget build(BuildContext context) {
    if (empty) {
      // A dark socket with a faint rim: visible as an empty slot at
      // the break, filled only when its ball actually drops.
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            center: Alignment(-0.25, -0.35),
            radius: 1.05,
            colors: [Color(0xFF1B2635), Color(0xFF070D16)],
          ),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.16),
            width: 1,
          ),
        ),
      );
    }
    final dot = Opacity(
      opacity: dimmed ? 0.3 : 1,
      child: Image.asset('assets/pool/ball_$number.png',
          width: size, height: size),
    );
    if (!ringGold) return dot;
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFFFFD477), width: 1.5),
      ),
      child: dot,
    );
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
/// Ball artwork for the match table, decoded once and cached:
///
/// - the 3D path: [ballProgram] (shaders/pool_ball3d.frag) plus one
///   equirectangular texture per ball (assets/pool/ball3d_N.png).
///   [_drawBall] prefers it, so colour, stripe and number wrap around
///   a sphere surface and roll with the ball.
/// - the fallback path: the old flat sprites (assets/pool/ball_N.png),
///   then the painted ball, if the shader or a texture failed to load.
///
/// It is a [ChangeNotifier] so painters repaint when the async decode
/// lands instead of sitting on the fallback until the next rebuild.
class PoolBallSprites extends ChangeNotifier {
  PoolBallSprites._();

  static final PoolBallSprites instance = PoolBallSprites._();

  static final Map<int, ui.Image> _cache = {};
  static final Map<int, ui.Image> _textures = {};
  static ui.FragmentProgram? ballProgram;
  static ui.Image? cueSprite;
  static bool _loading = false;
  static bool _loaded = false;

  static ui.Image? of(int n) => _cache[n];
  static ui.Image? textureOf(int n) => _textures[n];

  static Future<ui.Image> _decode(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    return (await codec.getNextFrame()).image;
  }

  static void ensureLoaded() {
    if (_loading || _loaded) return;
    _loading = true;
    () async {
      await Future.wait([
        for (var n = 0; n < 16; n++)
          () async {
            try {
              _cache[n] = await _decode('assets/pool/ball_$n.png');
            } catch (_) {}
            try {
              _textures[n] = await _decode('assets/pool/ball3d_$n.png');
            } catch (_) {}
          }(),
        () async {
          try {
            cueSprite = await _decode('assets/pool/cue_sprite.png');
          } catch (_) {}
        }(),
        () async {
          try {
            ballProgram =
                await ui.FragmentProgram.fromAsset('shaders/pool_ball3d.frag');
          } catch (_) {
            // No shader (old build, missing asset): the sprite and
            // painted fallbacks below keep the table playable.
            ballProgram = null;
          }
        }(),
      ]);
      _loading = false;
      _loaded = true;
      instance.notifyListeners();
    }();
  }
}

/// A unit quaternion (x, y, z, w) for a ball's orientation in world
/// axes: x right, y down, z toward the viewer.
class PoolBallQuat {
  const PoolBallQuat(this.x, this.y, this.z, this.w);

  final double x;
  final double y;
  final double z;
  final double w;

  static const identity = PoolBallQuat(0, 0, 0, 1);

  PoolBallQuat normalized() {
    final len = math.sqrt(x * x + y * y + z * z + w * w);
    if (len <= 0) return identity;
    return PoolBallQuat(x / len, y / len, z / len, w / len);
  }

  /// this * other (apply [other] first, then this), Hamilton product.
  PoolBallQuat operator *(PoolBallQuat o) => PoolBallQuat(
        w * o.x + x * o.w + y * o.z - z * o.y,
        w * o.y - x * o.z + y * o.w + z * o.x,
        w * o.z + x * o.y - y * o.x + z * o.w,
        w * o.w - x * o.x - y * o.y - z * o.z,
      ).normalized();

  /// Rotation of [angle] radians about the unit axis (ax, ay, az),
  /// composed in world space on top of the current orientation.
  PoolBallQuat rotated(double ax, double ay, double az, double angle) {
    if (angle == 0) return this;
    final half = angle / 2;
    final s = math.sin(half);
    return PoolBallQuat(ax * s, ay * s, az * s, math.cos(half)) * this;
  }
}

/// Per-ball orientation state for the 3D shader balls.
///
/// Orientation persists across paints and across shots: each paint
/// compares the ball's position with where it was last drawn and
/// rolls the sphere by that displacement (angle = distance / radius
/// about the axis across the travel direction - rolling without
/// slipping). That works for live balls and for trajectory playback,
/// whose display balls move by interpolation and carry no angular
/// velocity of their own. Side spin ([PoolBall.wz]) adds rotation
/// about the vertical axis while the ball is actually moving, capped
/// so a hard english shot reads as spin instead of aliasing. A jump
/// of more than [_teleportUnits] between paints is a rack, a respot
/// or a new match, and the orientation reseeds instead of rolling
/// across the table. A stationary ball never turns.
class _BallOrientation {
  _BallOrientation(this.q, this.x, this.y, this.lastMicros);

  PoolBallQuat q;
  double x;
  double y;
  int lastMicros;
}

class PoolBall3dOrientation {
  PoolBall3dOrientation._();

  static const double _teleportUnits = 4.0;
  static final Map<int, _BallOrientation> _states = {};
  static final Stopwatch _clock = Stopwatch()..start();

  /// Deterministic starting pose per ball: numbers facing the camera
  /// at the rack, each ball turned a little differently so the rack
  /// does not read as sixteen copies of one ball.
  static PoolBallQuat _seed(int n) {
    if (n == 0) return PoolBallQuat.identity;
    final ax = ((n * 37) % 11 - 5) * 0.045;
    final ay = ((n * 53) % 13 - 6) * 0.040;
    final az = ((n * 29) % 17 - 8) * 0.055;
    return PoolBallQuat.identity
        .rotated(1, 0, 0, ax)
        .rotated(0, 1, 0, ay)
        .rotated(0, 0, 1, az);
  }

  static PoolBallQuat orientationFor(PoolBall b) {
    final now = _clock.elapsedMicroseconds;
    final state = _states[b.n];
    if (state == null) {
      final q = _seed(b.n);
      _states[b.n] = _BallOrientation(q, b.x, b.y, now);
      return q;
    }
    final dx = b.x - state.x;
    final dy = b.y - state.y;
    final dist = math.sqrt(dx * dx + dy * dy);
    final gapSeconds = (now - state.lastMicros) / 1000000.0;
    state.x = b.x;
    state.y = b.y;
    state.lastMicros = now;
    if (dist > _teleportUnits) {
      state.q = _seed(b.n);
      return state.q;
    }
    if (dist > 0.0001) {
      // Rolling without slipping: axis across the travel direction.
      state.q = state.q.rotated(-dy / dist, dx / dist, 0, dist / poolBallRadius);
      if (b.wz != 0 && gapSeconds > 0 && gapSeconds <= 0.1) {
        final visualWz = b.wz.clamp(-14.0, 14.0);
        state.q = state.q.rotated(0, 0, 1, visualWz * gapSeconds);
      }
    }
    return state.q;
  }

  /// Forget every orientation (new match / re-rack from scratch).
  static void reset() => _states.clear();
}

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
    this.paintTableLayer = true,
    this.paintCueLayer = true,
    this.clipToBox = true,
    this.logicalSize,
    this.paintOffset = Offset.zero,
  }) : super(repaint: PoolBallSprites.instance);

  /// Which half of the table this painter draws. The table and the cue
  /// are painted by two painters on two layers: the table must never
  /// leave its own box, and the cue must, because the reference's stick
  /// crosses the rail and reaches out over the hall. One painter class
  /// with two flags keeps the geometry in one place - both layers run the
  /// same camera matrix, so the stick cannot drift off the ball.
  final bool paintTableLayer;
  final bool paintCueLayer;

  /// Whether this layer is clipped to its own box. False for the cue
  /// layer, which is why it needs its own painter in the first place.
  final bool clipToBox;
  final Size? logicalSize;
  final Offset paintOffset;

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

  /// The table texture (see [loadPoolTableImage]). Null while loading or
  /// if the asset failed to decode: pool_table_art.dart then paints its
  /// own stand-in table, and [_drawTextureWarning] stamps the failure
  /// across the top of the screen so it cannot pass for the real one.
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
  void paint(Canvas canvas, Size canvasSize) {
    final size = logicalSize ?? canvasSize;
    canvas.translate(paintOffset.dx, paintOffset.dy);
    if (clipToBox) canvas.clipRect(Offset.zero & size);
    if (paintTableLayer) {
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
    // The table itself is drawn by pool_table_art.dart: the texture when
    // it has decoded, and a reference-style painted table when it has
    // not. Nothing in this painter draws a felt of its own, so there is
    // exactly one place the cloth colour can come from.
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
    // No head string, no spots. A white line at x=25 down the whole felt
    // plus a spot at each quarter is a rules diagram, not a pool table:
    // the reference has neither, and with the aim line crossing it the
    // pair read as an axis crosshair pinned to the cue ball. The head
    // string is still the break position (poolHeadStringX), it is just no
    // longer painted.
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
    // Balls. Two passes: every contact shadow first, then every ball.
    // Drawn shadow-then-ball per ball, each ball's shadow landed on the
    // ball drawn just before it - in a rack that is the ball touching
    // it - so touching balls read as balls cutting into each other. The
    // rack's geometry is exact (centres 2r apart, drawn at the same r),
    // so the shadow was the whole of that effect.
    final drawn = <PoolBall>[];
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
      drawn.add(b);
    }
    for (final b in drawn) {
      _drawBallShadow(canvas, size, b);
    }
    for (final b in drawn) {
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
    if (cue != null && cue.onTable && guide != null) {
      _drawAimGuide(canvas, size, cue);
    }
    canvas.restore(); // end of the projected table group
    _drawTextureWarning(canvas, size);
    }
    // The cue, on its own layer: same camera, same aim angle, no clip,
    // so the whole stick can be on screen from the player's side instead
    // of a stub cut off at the table's edge.
    if (paintCueLayer) {
      final cue = _cueBall();
      if (cue != null && cue.onTable && showCueStick) {
        // The stick is on its own layer so it can overhang the felt.
        // Clipping it to the felt cut the butt off at the rail and left
        // a stub that read as a short cue; a 62 unit stick is longer
        // than the table is wide at this camera, so it has to leave the
        // felt to look like one. It is still clipped to this painter's
        // own box, so it cannot paint over anything outside it, and the
        // HUD beside the table is painted over the stick, not under it.
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(
            -size.width, -size.height, size.width * 3, size.height * 3));
        canvas.transform(PoolTableCamera.matrix(size).storage);
        _drawCueStick(canvas, size, cue);
        canvas.restore();
      }
    }
  }

  /// A build whose texture did not decode is a build with the wrong
  /// felt, and it must not be able to look like a finished screen. This
  /// paints the failure across the table: the asset's name, the reason,
  /// and the fact that what is underneath is a stand-in.
  void _drawTextureWarning(Canvas canvas, Size size) {
    if (tableImage != null) return;
    final reason = poolTableTextureError ?? 'still loading, or not loaded';
    final box = Rect.fromLTWH(0, 0, size.width, math.min(64.0, size.height * 0.16));
    canvas.drawRect(
      box,
      Paint()..color = const Color(0xE6B00020),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: 'TABLE TEXTURE MISSING\nassets/pool/table.png - $reason',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w800,
          height: 1.25,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
      ellipsis: '\u2026',
    )..layout(maxWidth: size.width - 16);
    tp.paint(canvas, Offset(8, 6));
  }

  PoolBall? _cueBall() {
    for (final b in balls) {
      if (b.n == 0) return b;
    }
    return null;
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

  void _drawPocket(Canvas canvas, Size size, PoolPocket p, double s) {
    final c = _toPx(size, p.x, p.y);
    // Exactly the capture circle: what you see is what the physics uses.
    // The old overdraw of +1.3 units painted a black disc wider than the
    // hole, which is why the pockets read as flat coins on the rail.
    final r = p.radius * s;
    // The texture carries the hole, the cushion's cut face and the rim.
    // This only deepens the middle of it, so the pocket stays sunk.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.12, -0.14),
          radius: 1.0,
          colors: [
            const Color(0xFF000000).withValues(alpha: 0.90),
            const Color(0xFF000000).withValues(alpha: 0.62),
            const Color(0xFF000000).withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.68, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Far wall of the pocket in shade, which sells the depth.
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.78),
      math.pi * 1.05,
      math.pi * 0.9,
      false,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.30 * s),
    );
  }

  /// One contact shadow per ball: narrower than the ball, close under it
  /// and lightly blurred, so it reads as the ball sitting on the cloth.
  /// It used to be wider than the ball and offset a quarter of the
  /// radius down, which put a dark band across the top of whichever ball
  /// was touching it.
  void _drawBallShadow(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.06, c.dy + r * 0.14),
        width: r * 2.10,
        height: r * 1.16,
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.30)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.30),
    );
  }

  /// A ball as a sphere, to the reference's spec: a lit body, the stripe
  /// band on 9 to 15, a soft specular at 30 percent from the top left,
  /// the colour falling to about 55 percent at the bottom right, a
  /// hairline rim, and the number on a small white circle toward the
  /// lower right (patch 0.55 of the ball across, centred at 0.62 of the
  /// box, numeral cap height 0.28 of the ball). The old white band the
  /// full width of the ball is gone: it read as a sticker.
  void _drawBall(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    PoolBallSprites.ensureLoaded();
    // 3D sphere first: the shader wraps the ball's texture around a
    // sphere surface oriented by its rolling history, so the stripe
    // and number travel over the edge as it moves and the highlight
    // stays where the lamp is.
    final program = PoolBallSprites.ballProgram;
    final texture = PoolBallSprites.textureOf(b.n);
    if (program != null && texture != null) {
      final q = PoolBall3dOrientation.orientationFor(b);
      final shader = program.fragmentShader();
      var i = 0;
      shader.setFloat(i++, c.dx);
      shader.setFloat(i++, c.dy);
      shader.setFloat(i++, r);
      shader.setFloat(i++, q.x);
      shader.setFloat(i++, q.y);
      shader.setFloat(i++, q.z);
      shader.setFloat(i++, q.w);
      shader.setImageSampler(0, texture);
      canvas.drawRect(
        Rect.fromCircle(center: c, radius: r),
        Paint()
          ..shader = shader
          ..filterQuality = FilterQuality.medium,
      );
      return;
    }
    final sprite = PoolBallSprites.of(b.n);
    if (sprite != null) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.clipPath(Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r)));
      canvas.rotate(b.roll);
      canvas.drawImageRect(
        sprite,
        Rect.fromLTWH(sprite.width * 0.09, sprite.height * 0.09,
            sprite.width * 0.82, sprite.height * 0.82),
        Rect.fromCircle(center: Offset.zero, radius: r),
        Paint()..filterQuality = FilterQuality.medium,
      );
      canvas.restore();
      return;
    }
    final s = _scale(size);
    final cue = b.n == 0;
    final base = cue ? const Color(0xFFF8F0D6) : poolBallColor(b.n);
    final stripe = b.n >= 9;
    final body = stripe ? const Color(0xFFF7F4EC) : base;
    final circle = Rect.fromCircle(center: c, radius: r);

    // The body is a colour ramp in the ball's own hue, not a flat disc
    // with black painted over it. Lightening toward the lamp and
    // deepening at the rim is what makes it read as a sphere instead of
    // a sticker, and it is the part that shows at 1x.
    final lit = Color.lerp(body, Colors.white, 0.45)!;
    final deep = Color.lerp(body, Colors.black, 0.58)!;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.38, -0.42),
          radius: 1.05,
          colors: <Color>[lit, body, deep],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(circle),
    );
    // The ball's own markings turn as it travels. A rolling ball's
    // pattern rotates about the axis across its path; on a top-down
    // table that reads as the stripe and the number sweeping round, and
    // it is the difference between a ball and a picture of a ball being
    // dragged across the cloth. The light does not turn with it: the
    // specular highlight and the contact shadow are drawn outside this
    // transform, because they belong to the lamp and the cloth.
    void turnBody() {
      if (b.roll == 0) return;
      canvas.translate(c.dx, c.dy);
      canvas.rotate(b.roll);
      canvas.translate(-c.dx, -c.dy);
    }

    if (stripe) {
      canvas.save();
      turnBody();
      canvas.clipPath(Path()..addOval(circle));
      canvas.drawOval(
        Rect.fromCenter(
          center: c,
          width: 2.05 * r,
          height: 1.28 * r,
        ),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.38, -0.42),
            radius: 1.05,
            colors: <Color>[
              Color.lerp(base, Colors.white, 0.45)!,
              base,
              Color.lerp(base, Colors.black, 0.58)!,
            ],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(circle),
      );
      canvas.restore();
    }
    // The turning-away side. Weaker than it was, because the ramp above
    // already carries the form and doubling both flattened the ball.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.42, -0.42),
          radius: 1.22,
          // A gentle fall from the lit side instead of nothing at all
          // until the black: the cliff into the body colour was half of
          // why the balls read as sweets.
          colors: <Color>[
            Colors.white.withValues(alpha: 0.12),
            Colors.white.withValues(alpha: 0.02),
            Colors.black.withValues(alpha: 0.14),
            Colors.black.withValues(alpha: 0.40),
          ],
          stops: const [0.0, 0.30, 0.80, 1.0],
        ).createShader(circle),
    );
    // Reflected light off the cloth, low on the lit side: the detail that
    // stops a shaded disc reading as matte.
    final bounce = Offset(c.dx + r * 0.32, c.dy + r * 0.40);
    canvas.drawCircle(
      bounce,
      r * 0.36,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: 0.13),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: bounce, radius: r * 0.36)),
    );
    // The highlight: a soft glow and, inside it, a small hard oval, which
    // is what a polished ball actually catches off a lamp. The old single
    // soft blob read as a smudge at this size.
    // Much smaller than it was: the glow used to reach a third of the
    // ball and the core sat on top of it, which blew the whole upper
    // third to white.
    final hl = Offset(c.dx - r * 0.32, c.dy - r * 0.34);
    canvas.drawCircle(
      hl,
      r * 0.18,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            Colors.white.withValues(alpha: 0.22),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: hl, radius: r * 0.18)),
    );
    canvas.save();
    canvas.translate(hl.dx, hl.dy);
    canvas.rotate(-0.5);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset.zero,
        width: r * 0.17,
        height: r * 0.12,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.85),
    );
    canvas.restore();
    // A hairline rim, thin enough not to read as an outline.
    canvas.drawCircle(
      c,
      r - math.max(0.4, 0.015 * r),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.26)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, 0.030 * r),
    );
    if (cue) return;
    canvas.save();
    turnBody();
    final pc = c;
    final pr = r * 0.46;
    canvas.drawCircle(pc, pr, Paint()..color = const Color(0xFFFCFCFA));
    canvas.drawCircle(
      pc,
      pr,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, 0.05 * s),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '${b.n}',
        style: TextStyle(
          color: base,
          fontSize: r * 0.78,
          fontWeight: FontWeight.w700,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pc - Offset(tp.width / 2, tp.height / 2));
    canvas.restore();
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
      Paint()..color = Colors.white.withValues(alpha: 0.0),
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

  /// How far the ball at [from] travels along the unit vector (dx, dy)
  /// before it touches another ball, in table units, capped at
  /// [maxUnits]. Two balls touch when their centres are 2r apart, so the
  /// ray is tested against every other ball at exactly that radius, and
  /// against the cushions. This is what keeps a projected path from
  /// being drawn through a rack.
  double _clearRun(PoolBall from, double dx, double dy, double maxUnits) {
    var best = maxUnits;
    const rr = 2 * poolBallRadius;
    for (final b in balls) {
      if (identical(b, from) || b.pocketed || b.offTable) continue;
      final ox = b.x - from.x;
      final oy = b.y - from.y;
      final along = ox * dx + oy * dy;
      if (along <= 0) continue;
      final perp2 = ox * ox + oy * oy - along * along;
      if (perp2 >= rr * rr) continue;
      final t = along - math.sqrt(rr * rr - perp2);
      if (t > 0 && t < best) best = t;
    }
    if (dx > 0) best = math.min(best, (poolTableWidth - from.x) / dx);
    if (dx < 0) best = math.min(best, (0 - from.x) / dx);
    if (dy > 0) best = math.min(best, (poolTableHeight - from.y) / dy);
    if (dy < 0) best = math.min(best, (0 - from.y) / dy);
    return math.max(0.0, best);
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

    // Object ball's projected direction (the line of centres), fading,
    // and CUT at the first ball it would touch. On a break the object
    // ball has a whole rack in front of it; a line drawn to a fixed 24
    // units ran through the rack and out to the far cushion, which is
    // the line that read as ignoring the balls entirely.
    final hitPoint = hitPx!;
    final bdLen = math.sqrt(g.ballDirX * g.ballDirX + g.ballDirY * g.ballDirY);
    final bdx = bdLen == 0 ? 1.0 : g.ballDirX / bdLen;
    final bdy = bdLen == 0 ? 0.0 : g.ballDirY / bdLen;
    final runUnits = _clearRun(hit!, bdx, bdy, 24);
    final objEnd = Offset(
      hitPoint.dx + bdx * runUnits * s,
      hitPoint.dy + bdy * runUnits * s,
    );
    // Nothing to draw when the object ball is already touching another
    // ball: its run is zero, which is exactly what a break looks like.
    if ((objEnd - hitPoint).distance > 2) {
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
    }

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
  /// Its shadow follows the stick's own taper and fades along it.
  void _drawCueStick(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // Pull-back: the GAP between the tip and the ball comes from the
    // power through poolCueGap, in table units so it reads the same at
    // every screen size. At rest that is one ball diameter, and a full
    // pull opens it to 15 units — a visible distance, not a slider.
    final gap = pulling ? poolCueGap(power) : 0.9;
    final pull = gap * s;
    // A full-length cue: the butt overhangs the table and runs off the
    // edge of the screen like the reference's stick, never a stub
    // floating near the ball.
    // 62 units is about 21 ball widths, which is what a real cue is
    // against a real ball. The reference's cue is 188 du against a
    // 463 du table, 0.406 of it, and this view box is 116 units wide,
    // so a full-length stick has to leave the canvas to read as one.
    final stickLen = 82 * s;
    final cuePx = _toPx(size, cue.x, cue.y);
    // Tip point: just behind the cue ball (plus the pull-back gap).
    final tipPoint = cuePx - dir * (poolBallRadius * s + pull);
    // The butt runs off the edge of the canvas on purpose: you only ever
    // see the front of the stick, the way the reference shows it. It
    // used to be shrunk until its butt sat inside this painter's box,
    // which cut a 62 unit cue - about 21 ball widths - down to 21 units,
    // and that clamp is the stub Mega has been pointing at. The cue has
    // its own unclipped layer and the power bar is painted over it, so
    // nothing here has to stay inside the box.
    final buttPoint = tipPoint - dir * stickLen;
    // The cue RISES with power (the recording: power is the cue being
    // raised, not a slider). On a flat table that reads as the tip
    // leaving the cloth, so the stick lifts a little and its shadow
    // stays behind on the felt, growing softer as the gap opens.
    // Deliberately small: a stick that visibly floats at low power
    // looks broken.
    final liftY = math.pow(power.clamp(0.0, 1.0), 1.5).toDouble() * 0.9 * s;
    // The stick's shadow follows the stick: the same taper as its own
    // profile (0.46 units at the tip to 1.38 at the butt), close under
    // it, blurred, and fading along the shaft. The old shadow was a
    // constant-width quad with hard edges that did not follow the taper,
    // so it read as a grey bar lying on the felt beside the cue.
    final shadowOffset = Offset(0.35 * s, 0.85 * s + liftY * 0.55);
    final shadowFrom = tipPoint + shadowOffset;
    final shadowTo = buttPoint + shadowOffset;
    _drawTaperedQuad(
      canvas,
      shadowFrom,
      shadowTo,
      0.46 * s * cueWidthScale,
      1.38 * s * cueWidthScale,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.black.withValues(alpha: 0.34),
            Colors.black.withValues(alpha: 0.14),
            Colors.black.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(Rect.fromPoints(shadowFrom, shadowTo))
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          math.max(1.0, 0.45 * s),
        ),
    );
    // No glow under the stick. A gold line at 22 percent over the blue
    // felt blends to olive green, and a stick-length rounded bar of it
    // read as a hit-target highlight painted on the cloth. The reference
    // has none: the stick is a stick on the felt.
    // The two paint styles share geometry and coupling; only the
    // paint differs (see [PoolCueStyle]): the classic wooden cue or
    // the futuristic weapon-skin cue. Both draw under the lift, so the
    // raise is one transform and the two styles cannot drift apart.
    canvas.save();
    canvas.translate(0, -liftY);
    // The stick is drawn on a frame whose x runs along its own axis and
    // whose y is the width axis, then stretched across that axis by
    // [cueWidthScale]. Both styles keep drawing in table units against
    // the same profile, so the taper and the proportions between tip,
    // ferrule, shaft, wrap and butt cannot drift apart from each other.
    canvas.save();
    canvas.translate(tipPoint.dx, tipPoint.dy);
    canvas.rotate(math.atan2(dir.dy, dir.dx));
    canvas.scale(1, cueWidthScale);
    const localDir = Offset(1, 0);
    final localButt = Offset(-stickLen, 0);
    final sprite = PoolBallSprites.cueSprite;
    // The photo sprite is the classic maple cue only. It used to draw
    // over EVERY equipped cue, so a Neon/Mono Shadow skin still showed
    // a wooden stick; skins and coloured wood cues keep their own
    // painted profile below.
    final useSprite =
        sprite != null && (this.cue == null || this.cue!.id == 'maple');
    if (useSprite) {
      // Photorealistic cue sprite: tip at the local origin, butt to
      // the left, stretched to the full stick length. The whole
      // sprite is drawn (the old 9% crop cut the tip and butt off);
      // its transparent padding is part of the height, so 1.45 units
      // here reads as the thin shaft of the reference once the
      // cueWidthScale frame is applied.
      final h = 1.45 * s;
      canvas.drawImageRect(
        sprite,
        Rect.fromLTWH(
            0, 0, sprite.width.toDouble(), sprite.height.toDouble()),
        Rect.fromLTWH(-stickLen, -h / 2, stickLen, h),
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else if (this.cue?.style == PoolCueStyle.skin) {
      _drawSkinCueStick(canvas, Offset.zero, localButt, localDir, s);
    } else {
      _drawWoodCueStick(canvas, Offset.zero, localButt, localDir, s);
    }
    canvas.restore();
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
    // One profile for the whole stick, in fractions of its length and
    // full widths in table units: tip 0.030 long (0.46 to 0.50 wide),
    // ferrule 0.055 (0.50 to 0.54), shaft 0.470 (0.54 to 1.10), wrap
    // 0.110 (1.10 to 1.20), butt 0.280 (1.20 to 1.38), cap 0.055.
    //
    // The shaft is the part that is on screen, and it now runs 0.54 to
    // 1.10 units across: a wedge you can see. The old profile went 0.74
    // to 1.02 over the same run, about two pixels at the build's scale,
    // so the cue read as a parallel-sided rod whose only taper was in
    // its last few per cent.
    final tipEnd = tipPoint - dir * (total * 0.030);
    final ferruleEnd = tipEnd - dir * (total * 0.055);
    final shaftEnd = ferruleEnd - dir * (total * 0.470);
    final wrapEnd = shaftEnd - dir * (total * 0.110);
    final capStart = buttPoint + dir * (total * 0.055);
    final shaftTop = this.cue?.shaftTop ?? const Color(0xFFF0E2C4);
    final shaftBottom = this.cue?.shaftBottom ?? const Color(0xFFC9A97E);
    final buttColor = this.cue?.butt ?? const Color(0xFF5D4037);

    // Blue tip with a rounded striking face of its own width. The old
    // cap was a separate, darker circle centred on the very tip point,
    // so it stuck out past the stick as a stray dot.
    _drawCueSegment(
      canvas,
      tipPoint,
      tipEnd,
      0.46 * s,
      0.50 * s,
      perp,
      const Color(0xFF2E9BF0),
      const Color(0xFF1565C0),
      hiAlpha: 0.30,
    );
    canvas.drawCircle(
      tipPoint,
      0.23 * s,
      Paint()..color = const Color(0xFF1565C0),
    );

    // White ferrule, held between two dark rings, the way a ferrule
    // reads on a real cue: a bright band with a shadow at each end.
    _drawCueSegment(
      canvas,
      tipEnd,
      ferruleEnd,
      0.50 * s,
      0.54 * s,
      perp,
      const Color(0xFFFCFBF4),
      const Color(0xFFD9D4C4),
      hiAlpha: 0.40,
    );
    for (final p in <Offset>[tipEnd, ferruleEnd]) {
      canvas.drawLine(
        p + perp * 0.27 * s,
        p - perp * 0.27 * s,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.0)
          ..strokeWidth = math.max(1, 0.14 * s),
      );
    }

    // Long shaft: the visible taper, then wood grain and a gloss along
    // the top edge.
    _drawCueSegment(
      canvas,
      ferruleEnd,
      shaftEnd,
      0.54 * s,
      1.10 * s,
      perp,
      shaftTop,
      shaftBottom,
      hiAlpha: 0.26,
    );
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.54 * s, 1.10 * s,
        perp, 0.30, 0.10 * s, const Color(0xFF8D6E63).withValues(alpha: 0.28), 0.30 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.54 * s, 1.10 * s,
        perp, -0.32, -0.08 * s, const Color(0xFF8D6E63).withValues(alpha: 0.20), 0.26 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.54 * s, 1.10 * s,
        perp, 0.36, 0.0, Colors.white.withValues(alpha: 0.14), 0.22 * s);

    // Wrapped handle: dark leather with pale cross bands.
    _drawCueSegment(
      canvas,
      shaftEnd,
      wrapEnd,
      1.10 * s,
      1.20 * s,
      perp,
      const Color(0xFF2A3E74),
      const Color(0xFF16224A),
      hiAlpha: 0.24,
    );
    for (var i = 0; i < 9; i++) {
      final t = (i + 0.5) / 9;
      final c = Offset.lerp(shaftEnd, wrapEnd, t)!;
      final w = (1.10 + (1.20 - 1.10) * t) * s;
      canvas.drawLine(
        c + perp * (w * 0.34),
        c - perp * (w * 0.34),
        Paint()
          ..color = const Color(0xFFBFD0F0).withValues(alpha: 0.5)
          ..strokeWidth = math.max(1, 0.09 * s),
      );
    }
    canvas.drawLine(
      shaftEnd + perp * 0.58 * s,
      shaftEnd - perp * 0.58 * s,
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.85)
        ..strokeWidth = math.max(1.2, 0.26 * s),
    );

    // Heavy butt: dark wood, three gold inlay rings.
    _drawCueSegment(
      canvas,
      wrapEnd,
      capStart,
      1.20 * s,
      1.38 * s,
      perp,
      buttColor,
      _darken(buttColor, 0.22),
      hiAlpha: 0.28,
    );
    for (final f in <double>[0.18, 0.52, 0.86]) {
      final c = Offset.lerp(wrapEnd, capStart, f)!;
      final w = (1.20 + (1.38 - 1.20) * f) * s;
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
    _drawCueQuad(
      canvas,
      capStart,
      buttPoint,
      1.36 * s,
      1.40 * s,
      perp,
      0,
      0,
      Paint()..color = const Color(0xFF1A1210),
    );
    canvas.drawLine(
      capStart + perp * 0.70 * s,
      capStart - perp * 0.70 * s,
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
    // The same profile as the wooden cue (see [_drawWoodCueStick]), in
    // the same fractions and the same widths: the two styles differ in
    // paint only. They used to differ in geometry as well - the skin cue
    // ran 0.32 units at the tip against the wooden cue's 0.58, and 1.30
    // at the butt - which is how a skin ended up looking like a wire
    // next to the wood.
    final tipEnd = tipPoint - dir * (total * 0.030);
    final ferruleEnd = tipEnd - dir * (total * 0.055);
    final shaftEnd = ferruleEnd - dir * (total * 0.470);
    final wrapEnd = shaftEnd - dir * (total * 0.110);
    final capStart = buttPoint + dir * (total * 0.055);

    // Blue tip.
    _drawCueSegment(
      canvas,
      tipPoint,
      tipEnd,
      0.46 * s,
      0.50 * s,
      perp,
      const Color(0xFF3E7BF0),
      const Color(0xFF1B4AA8),
      hiAlpha: 0.30,
    );
    canvas.drawCircle(
      tipPoint,
      0.23 * s,
      Paint()..color = const Color(0xFF1B4AA8),
    );
    // White ferrule.
    _drawCueSegment(
      canvas,
      tipEnd,
      ferruleEnd,
      0.50 * s,
      0.54 * s,
      perp,
      const Color(0xFFFAFAFF),
      const Color(0xFFC9CBD6),
      hiAlpha: 0.40,
    );
    // Shaft: the skin's colours, tapering out towards the wrap.
    _drawCueSegment(
      canvas,
      ferruleEnd,
      shaftEnd,
      0.54 * s,
      1.10 * s,
      perp,
      skin.shaftTop,
      skin.shaftBottom,
      hiAlpha: 0.22,
    );
    // Wrapped handle.
    _drawCueSegment(
      canvas,
      shaftEnd,
      wrapEnd,
      1.10 * s,
      1.20 * s,
      perp,
      _lighten(accent, 0.12),
      skin.shaftBottom,
      hiAlpha: 0.26,
    );
    // Butt, widening to the cap.
    _drawCueSegment(
      canvas,
      wrapEnd,
      capStart,
      1.20 * s,
      1.38 * s,
      perp,
      skin.butt,
      Color.lerp(skin.butt, const Color(0xFF000000), 0.4)!,
      hiAlpha: 0.30,
    );
    // Thin accent rings at the joint and the wrap, so the skin's colour
    // reads as a ring on the cue instead of a collar at the tip.
    for (final p in <Offset>[shaftEnd, wrapEnd]) {
      canvas.drawLine(
        p + perp * 0.58 * s,
        p - perp * 0.58 * s,
        Paint()
          ..color = glow.withValues(alpha: 0.9)
          ..strokeWidth = math.max(1, 0.22 * s),
      );
    }
    // Butt cap in the accent, so the skin still reads as its own cue.
    _drawCueQuad(
      canvas,
      capStart,
      buttPoint,
      1.36 * s,
      1.40 * s,
      perp,
      0,
      0,
      Paint()..color = Color.lerp(skin.butt, const Color(0xFF000000), 0.55)!,
    );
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





