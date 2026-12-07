// All the drawing for the Flame edition. Pure functions on a [Canvas]: no
// widgets, no state. The table is recorded once into a [Picture] (it never
// changes), everything else is drawn each frame.
//
// The look: a walnut frame with a bevel, tournament-blue cloth lit by an
// overhead pool of light with a dark vignette and a faint 8-ball watermark in
// the middle, six dark pockets with a rim highlight, ivory sights, balls with
// a contact shadow, a fixed specular highlight and a number patch that turns
// with the direction of travel, and a tapered maple cue with a ferrule, a
// leather wrap and a rosewood butt sleeve.
//
// Text uses the app's own Cairo font, so the HUD never falls back to a font
// that may not carry the glyphs.

import 'dart:math' as math;
// dart:ui for the canvas primitives; its TextStyle is hidden so the painting
// library's TextStyle (the one TextPainter wants) is the only one in scope.
import 'dart:ui' hide TextStyle;

import 'package:flame/components.dart';
import 'package:flutter/painting.dart';

import 'pool_flame_geometry.dart';
import 'pool_flame_rules.dart';
import 'pool_flame_world.dart';

/// The family the app already bundles (pubspec: Cairo, variable weight
/// 200-1000). Falling back to the platform font if it is missing is fine.
const String poolFlameFont = 'Cairo';

class PoolFlamePalette {
  const PoolFlamePalette._();

  static const Color clothLight = Color(0xFF43A9BF);
  static const Color clothMid = Color(0xFF15687F);
  static const Color clothDark = Color(0xFF072F3E);
  static const Color clothEdge = Color(0xFF052632);

  static const Color woodLight = Color(0xFF9A663A);
  static const Color woodMid = Color(0xFF5C3620);
  static const Color woodDark = Color(0xFF2A1810);

  static const Color hudBackground = Color(0xF20A0A10);
  static const Color hudBorder = Color(0x3DFFFFFF);
  static const Color textPrimary = Color(0xFFF5F1E6);
  static const Color textMuted = Color(0xFF98A2AE);
  static const Color gold = Color(0xFFF3C969);
  static const Color accent = Color(0xFF38BDF8);
  static const Color opponent = Color(0xFFF97316);

  static const Color cueBall = Color(0xFFF7F4EA);

  /// Colour of ball [number]; the cue ball is white.
  static Color ball(int number) {
    switch (number) {
      case 1:
      case 9:
        return const Color(0xFFF2C230);
      case 2:
      case 10:
        return const Color(0xFF1F5FBF);
      case 3:
      case 11:
        return const Color(0xFFD8342C);
      case 4:
      case 12:
        return const Color(0xFF6A3FA8);
      case 5:
      case 13:
        return const Color(0xFFEE7A1B);
      case 6:
      case 14:
        return const Color(0xFF1C8C4E);
      case 7:
      case 15:
        return const Color(0xFF8E2B33);
      case 8:
        return const Color(0xFF16161A);
      default:
        return cueBall;
    }
  }

  static bool isStriped(int number) => number >= 9 && number <= 15;
}

// ---------------------------------------------------------------------------
// Text
// ---------------------------------------------------------------------------

final Map<String, TextPainter> _labelCache = <String, TextPainter>{};

TextPainter _painter(
  String text,
  double size,
  Color color,
  FontWeight weight,
  double letterSpacing,
) {
  final key = '$text|$size|${color.toARGB32()}|${weight.value}|$letterSpacing';
  final cached = _labelCache[key];
  if (cached != null) return cached;
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontFamily: poolFlameFont,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  _labelCache[key] = painter;
  return painter;
}

void paintPoolFlameLabel(
  Canvas canvas,
  String text, {
  required Offset center,
  required double size,
  required Color color,
  FontWeight weight = FontWeight.w800,
  double letterSpacing = 0.08,
}) {
  final painter = _painter(text, size, color, weight, letterSpacing);
  painter.paint(
    canvas,
    Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
  );
}

// ---------------------------------------------------------------------------
// Table
// ---------------------------------------------------------------------------

/// The table, recorded once: the frame, the cloth, the pockets and the
/// sights never move.
Picture buildPoolFlameTablePicture() {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  _paintTable(canvas);
  return recorder.endRecording();
}

void _paintTable(Canvas canvas) {
  const left = PoolFlameGeometry.tableLeft;
  const top = PoolFlameGeometry.tableTop;
  const width = PoolFlameGeometry.tableWidth;
  const height = PoolFlameGeometry.tableHeight;
  final tableRect = const Rect.fromLTWH(left, top, width, height);
  final frame = RRect.fromRectAndRadius(
    tableRect,
    const Radius.circular(3.6),
  );

  // Soft shadow so the table sits on the page instead of floating.
  canvas.drawRRect(
    frame.shift(const Offset(0, 1.1)),
    Paint()
      ..color = const Color(0x8C000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.2),
  );

  // Walnut frame.
  canvas.drawRRect(
    frame,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          PoolFlamePalette.woodLight,
          PoolFlamePalette.woodMid,
          PoolFlamePalette.woodDark,
        ],
        stops: <double>[0.0, 0.45, 1.0],
      ).createShader(tableRect),
  );

  // Grain: a few long strokes, clipped to the frame.
  canvas.save();
  canvas.clipRRect(frame);
  final grain = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.12
    ..color = const Color(0x22FFE0B2);
  for (var i = 0; i < 14; i++) {
    final y = top + 0.6 + i * (height - 1.2) / 13;
    final wave = math.sin(i * 1.7) * 1.6;
    final path = Path()
      ..moveTo(left + 0.4, y)
      ..quadraticBezierTo(left + width / 2, y + wave, left + width - 0.4, y);
    canvas.drawPath(path, grain);
  }
  final darkGrain = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 0.1
    ..color = const Color(0x33000000);
  for (var i = 0; i < 9; i++) {
    final y = top + 1.2 + i * (height - 2.4) / 8;
    final wave = math.cos(i * 2.1) * 1.1;
    final path = Path()
      ..moveTo(left + 0.4, y)
      ..quadraticBezierTo(left + width / 2, y + wave, left + width - 0.4, y);
    canvas.drawPath(path, darkGrain);
  }
  canvas.restore();

  // Bevels: light along the top-left edge, dark along the bottom-right.
  canvas.drawRRect(
    frame.deflate(0.22),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.34
      ..color = const Color(0x4DFFE9C9),
  );
  canvas.drawRRect(
    frame.deflate(0.62),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.3
      ..color = const Color(0x66000000),
  );

  // The cushion band: cloth over the inside edge of the frame.
  final cushionRect = Rect.fromLTWH(
    PoolFlameGeometry.feltLeft - 1.15,
    PoolFlameGeometry.feltTop - 1.15,
    PoolFlameGeometry.feltWidth + 2.3,
    PoolFlameGeometry.feltHeight + 2.3,
  );
  final cushion = RRect.fromRectAndRadius(
    cushionRect,
    const Radius.circular(2.0),
  );
  canvas.drawRRect(
    cushion,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          PoolFlamePalette.clothEdge,
          PoolFlamePalette.clothDark,
          PoolFlamePalette.clothEdge,
        ],
      ).createShader(cushionRect),
  );

  // The cloth: a dark base, then the pool of light from the lamp above the
  // middle of the table, then the vignette that darkens the rails.
  final felt = const Rect.fromLTWH(
    PoolFlameGeometry.feltLeft,
    PoolFlameGeometry.feltTop,
    PoolFlameGeometry.feltWidth,
    PoolFlameGeometry.feltHeight,
  );
  canvas.drawRect(
    felt,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          PoolFlamePalette.clothMid,
          PoolFlamePalette.clothDark,
        ],
      ).createShader(felt),
  );
  canvas.drawRect(
    felt,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.0, -0.28),
        radius: 0.92,
        colors: <Color>[
          Color(0xFF6FC6D8),
          PoolFlamePalette.clothLight,
          Color(0x0015687F),
        ],
        stops: <double>[0.0, 0.34, 1.0],
      ).createShader(felt),
  );
  canvas.drawRect(
    felt,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.0, -0.05),
        radius: 0.86,
        colors: <Color>[Color(0x00000000), Color(0x33000000), Color(0xA6000000)],
        stops: <double>[0.42, 0.78, 1.0],
      ).createShader(felt),
  );

  // Faint 8-ball watermark in the middle of the cloth.
  _paintWatermark(
    canvas,
    Offset(felt.center.dx, felt.center.dy + 1.0),
  );

  // Head string and the foot spot, very faint.
  final headString =
      PoolFlameGeometry.feltLeft + PoolFlameGeometry.headStringX;
  canvas.drawLine(
    Offset(headString, PoolFlameGeometry.feltTop),
    Offset(headString, PoolFlameGeometry.feltBottom),
    Paint()
      ..strokeWidth = 0.09
      ..color = const Color(0x1AFFFFFF),
  );
  canvas.drawCircle(
    Offset(
      PoolFlameGeometry.feltLeft + PoolFlameGeometry.footSpotX,
      PoolFlameGeometry.feltTop + PoolFlameGeometry.feltHeight / 2,
    ),
    0.16,
    Paint()..color = const Color(0x26FFFFFF),
  );

  // Sights on the rails.
  final sightPaint = Paint()..color = const Color(0xFFE8DFC8);
  for (var i = 1; i <= 7; i++) {
    if (i == 4) continue;
    final x = PoolFlameGeometry.feltLeft + PoolFlameGeometry.feltWidth * i / 8;
    _diamond(
      canvas,
      Offset(x, PoolFlameGeometry.tableTop + PoolFlameGeometry.railWidth / 2),
      sightPaint,
    );
    _diamond(
      canvas,
      Offset(
        x,
        PoolFlameGeometry.feltBottom + PoolFlameGeometry.railWidth / 2,
      ),
      sightPaint,
    );
  }
  for (var i = 1; i <= 3; i++) {
    final y = PoolFlameGeometry.feltTop + PoolFlameGeometry.feltHeight * i / 4;
    _diamond(
      canvas,
      Offset(PoolFlameGeometry.tableLeft + PoolFlameGeometry.railWidth / 2, y),
      sightPaint,
    );
    _diamond(
      canvas,
      Offset(PoolFlameGeometry.feltRight + PoolFlameGeometry.railWidth / 2, y),
      sightPaint,
    );
  }

  // Pockets last, so their mouths cover cloth and frame alike.
  for (var i = 0; i < PoolFlameGeometry.pockets.length; i++) {
    final center = PoolFlameGeometry.worldOfPocket(i);
    _paintPocket(canvas, center.toOffset(), PoolFlameGeometry.pockets[i].radius);
  }
}

/// A big, very faint 8-ball in the middle of the cloth, the way a branded
/// table prints one. Kept under 7% white so it never fights the balls.
void _paintWatermark(Canvas canvas, Offset center) {
  final radius = 15.5;
  final ink = const Color(0x14FFFFFF);
  canvas.drawCircle(
    center,
    radius,
    Paint()..color = const Color(0x0AFFFFFF),
  );
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.42
      ..color = ink,
  );
  canvas.drawCircle(
    center,
    radius * 0.46,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.3
      ..color = const Color(0x10FFFFFF),
  );
  final painter = _painter(
    '8',
    radius * 1.05,
    const Color(0x16FFFFFF),
    FontWeight.w900,
    0,
  );
  painter.paint(
    canvas,
    Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
  );
}

void _diamond(Canvas canvas, Offset center, Paint paint) {
  final path = Path()
    ..moveTo(center.dx, center.dy - 0.34)
    ..lineTo(center.dx + 0.26, center.dy)
    ..lineTo(center.dx, center.dy + 0.34)
    ..lineTo(center.dx - 0.26, center.dy)
    ..close();
  canvas.drawPath(path, paint);
}

void _paintPocket(Canvas canvas, Offset center, double radius) {
  final outer = radius + 0.9;
  final rect = Rect.fromCircle(center: center, radius: outer);
  // Mouth: a hole with depth, not a flat disc.
  canvas.drawCircle(
    center,
    outer,
    Paint()
      ..shader = const RadialGradient(
        center: Alignment(0.1, 0.15),
        radius: 1.0,
        colors: <Color>[
          Color(0xFF03050A),
          Color(0xFF070D13),
          Color(0xFF1B252E),
        ],
        stops: <double>[0.0, 0.55, 1.0],
      ).createShader(rect),
  );
  // Lip: a bright rim on the lit side, dark on the other.
  canvas.drawArc(
    Rect.fromCircle(center: center, radius: outer - 0.16),
    math.pi * 1.05,
    math.pi * 0.9,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.3
      ..color = const Color(0x59FFFFFF),
  );
  canvas.drawArc(
    Rect.fromCircle(center: center, radius: outer - 0.16),
    math.pi * 0.05,
    math.pi * 0.9,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.34
      ..color = const Color(0xB3000000),
  );
  canvas.drawCircle(
    center,
    outer,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.34
      ..color = const Color(0x99000000),
  );
}

// ---------------------------------------------------------------------------
// Balls
// ---------------------------------------------------------------------------

final Map<int, TextPainter> _numberPainters = <int, TextPainter>{};

TextPainter _numberPainter(int number) {
  final cached = _numberPainters[number];
  if (cached != null) return cached;
  final painter = TextPainter(
    text: TextSpan(
      text: '$number',
      style: const TextStyle(
        color: Color(0xFF15161A),
        fontSize: 20,
        fontFamily: poolFlameFont,
        fontWeight: FontWeight.w900,
        height: 1,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  _numberPainters[number] = painter;
  return painter;
}

/// A ball with its contact shadow, shading, number patch and a specular
/// highlight that stays put while the ball turns under it.
void paintPoolFlameBall(
  Canvas canvas, {
  required Vector2 position,
  required int number,
  required double roll,
  required Vector2 rollDirection,
  double opacity = 1,
}) {
  final radius = PoolFlameGeometry.ballRadius;
  final center = position.toOffset();
  final color = PoolFlamePalette.ball(number);
  final striped = PoolFlamePalette.isStriped(number);

  // Contact shadow: slightly below and to the right, as if lit top-left.
  canvas.drawOval(
    Rect.fromCenter(
      center: center + const Offset(0.18, 0.42),
      width: radius * 2.35,
      height: radius * 1.9,
    ),
    Paint()
      ..color = const Color(0x59000000).withValues(alpha: 0.35 * opacity)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.42),
  );

  canvas.save();
  canvas.translate(center.dx, center.dy);
  final circle = Rect.fromCircle(center: Offset.zero, radius: radius);
  canvas.save();
  canvas.clipPath(Path()..addOval(circle));

  // Base: the colour for solids, white for stripes.
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()..color = striped ? const Color(0xFFF7F5EE) : color,
  );

  // The stripe, kept across the direction of travel so it turns with the
  // ball, with its apparent width tipping as the ball rolls.
  if (striped) {
    final travel = math.atan2(rollDirection.y, rollDirection.x);
    final thickness = radius * 1.22 * (0.86 + 0.14 * math.cos(roll).abs());
    canvas.save();
    canvas.rotate(travel);
    canvas.drawRect(
      Rect.fromLTRB(-radius, -thickness / 2, radius, thickness / 2),
      Paint()..color = color,
    );
    canvas.restore();
  }

  // Spherical shading: light from the top-left, terminator at the bottom.
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.38, -0.42),
        radius: 1.15,
        colors: <Color>[
          const Color(0xFFFFFFFF).withValues(alpha: 0.42),
          const Color(0x00FFFFFF),
          const Color(0x8C000000),
        ],
        stops: const <double>[0.0, 0.42, 1.0],
      ).createShader(circle),
  );

  // Number patch: it slides toward the direction of travel and squashes as
  // it turns over the edge, which is what makes the ball read as rolling.
  if (number > 0) {
    final travel = math.atan2(rollDirection.y, rollDirection.x);
    final offset = radius * 0.6 * math.sin(roll);
    final squash = math.cos(roll).abs().clamp(0.14, 1.0);
    final patchRadius = radius * 0.47;
    canvas.save();
    canvas.translate(math.cos(travel) * offset, math.sin(travel) * offset);
    canvas.rotate(travel);
    canvas.scale(squash, 1.0);
    canvas.drawCircle(
      Offset.zero,
      patchRadius,
      Paint()..color = const Color(0xFFF8F6EF),
    );
    final painter = _numberPainter(number);
    final scale = patchRadius * 1.45 / painter.height;
    canvas.save();
    canvas.scale(scale);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    canvas.restore();
  }

  // Specular highlight. Deliberately outside the roll maths: it is the light
  // in the room, not a mark on the ball.
  final highlightCenter = Offset(-radius * 0.34, -radius * 0.4);
  canvas.drawCircle(
    highlightCenter,
    radius * 0.34,
    Paint()
      ..shader = RadialGradient(
        colors: <Color>[
          const Color(0xFFFFFFFF).withValues(alpha: 0.92),
          const Color(0x00FFFFFF),
        ],
        stops: const <double>[0.0, 1.0],
      ).createShader(
        Rect.fromCircle(center: highlightCenter, radius: radius * 0.34),
      ),
  );

  // Reflected light along the bottom-right rim.
  canvas.drawArc(
    Rect.fromCircle(center: Offset.zero, radius: radius * 0.94),
    math.pi * 0.12,
    math.pi * 0.5,
    false,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.1
      ..color = const Color(0x3DFFFFFF),
  );
  canvas.restore();

  // A thin edge keeps the ball crisp against the cloth.
  canvas.drawCircle(
    Offset.zero,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.055
      ..color = const Color(0x66000000),
  );
  canvas.restore();
}

/// A small ball for the score strip.
void paintPoolFlameMiniBall(
  Canvas canvas,
  Offset center,
  int number,
  double radius,
) {
  final color = PoolFlamePalette.ball(number);
  final striped = PoolFlamePalette.isStriped(number);
  canvas.drawCircle(
    center + const Offset(0.05, 0.12),
    radius,
    Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.12),
  );
  canvas.drawCircle(
    center,
    radius,
    Paint()..color = striped ? const Color(0xFFF7F5EE) : color,
  );
  if (striped) {
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: center, radius: radius)));
    canvas.drawRect(
      Rect.fromLTRB(
        center.dx - radius,
        center.dy - radius * 0.42,
        center.dx + radius,
        center.dy + radius * 0.42,
      ),
      Paint()..color = color,
    );
    canvas.restore();
  }
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.4, -0.45),
        radius: 1.1,
        colors: <Color>[
          const Color(0x66FFFFFF),
          const Color(0x00000000),
          const Color(0x73000000),
        ],
        stops: const <double>[0.0, 0.45, 1.0],
      ).createShader(Rect.fromCircle(center: center, radius: radius)),
  );
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = radius * 0.14
      ..color = const Color(0x55000000),
  );
}

// ---------------------------------------------------------------------------
// Aim and cue
// ---------------------------------------------------------------------------

void paintPoolFlameAim(Canvas canvas, PoolFlameAim aim) {
  final origin = aim.origin;
  final start = Offset(
    origin.x + aim.direction.x * (PoolFlameGeometry.ballRadius + 0.35),
    origin.y + aim.direction.y * (PoolFlameGeometry.ballRadius + 0.35),
  );
  final end = aim.contact.toOffset();
  _dashedLine(
    canvas,
    start,
    end,
    Paint()
      ..strokeWidth = 0.14
      ..color = const Color(0xA6FFFFFF),
    dash: 1.05,
    gap: 0.8,
  );

  // Ghost ball at first contact.
  canvas.drawCircle(
    end,
    PoolFlameGeometry.ballRadius,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.1
      ..color = const Color(0xB3FFFFFF),
  );
  canvas.drawCircle(
    end,
    PoolFlameGeometry.ballRadius,
    Paint()..color = const Color(0x14FFFFFF),
  );

  // Where the object ball would go.
  final objectDirection = aim.objectDirection;
  if (objectDirection != null) {
    final from = Offset(
      aim.contact.x + objectDirection.x * (PoolFlameGeometry.ballDiameter + 0.2),
      aim.contact.y + objectDirection.y * (PoolFlameGeometry.ballDiameter + 0.2),
    );
    final to = Offset(
      aim.contact.x + objectDirection.x * (PoolFlameGeometry.ballDiameter + 5.2),
      aim.contact.y + objectDirection.y * (PoolFlameGeometry.ballDiameter + 5.2),
    );
    _dashedLine(
      canvas,
      from,
      to,
      Paint()
        ..strokeWidth = 0.11
        ..color = const Color(0x66F3C969),
      dash: 0.7,
      gap: 0.55,
    );
  }
}

double _distanceToCanvasEdge(Offset from, Offset direction) {
  var best = double.infinity;
  if (direction.dx > 1e-6) {
    best = math.min(
      best,
      (PoolFlameGeometry.canvasWidth - from.dx) / direction.dx,
    );
  }
  if (direction.dx < -1e-6) {
    best = math.min(best, (0 - from.dx) / direction.dx);
  }
  if (direction.dy > 1e-6) {
    best = math.min(
      best,
      (PoolFlameGeometry.canvasHeight - from.dy) / direction.dy,
    );
  }
  if (direction.dy < -1e-6) {
    best = math.min(best, (0 - from.dy) / direction.dy);
  }
  return best.isFinite ? math.max(best, 0) : 0;
}

void _dashedLine(
  Canvas canvas,
  Offset from,
  Offset to,
  Paint paint, {
  required double dash,
  required double gap,
}) {
  final delta = to - from;
  final length = delta.distance;
  if (length <= 0.001) return;
  final step = delta / length;
  var travelled = 0.0;
  while (travelled < length) {
    final segmentEnd = math.min(travelled + dash, length);
    canvas.drawLine(from + step * travelled, from + step * segmentEnd, paint);
    travelled = segmentEnd + gap;
  }
}

/// The cue stick, drawn behind the cue ball along [angle].
///
/// Maple shaft tapering from the ferrule to the wrap, a black leather wrap
/// with gold rings, a rosewood butt sleeve and a rubber bumper. Local +x
/// points away from the shot, so the tip is nearest the ball.
void paintPoolFlameCue(
  Canvas canvas, {
  required Vector2 origin,
  required double angle,
  required double pullBack,
  required double power,
}) {
  final radius = PoolFlameGeometry.ballRadius;
  final gap = radius + 0.45 + pullBack * 5.2;
  final back = Offset(-math.cos(angle), -math.sin(angle));
  final room = _distanceToCanvasEdge(origin.toOffset(), back);
  final cueLength = (room - gap - 0.7).clamp(16.0, 58.0).toDouble();

  const tipHalf = 0.15;
  const buttHalf = 0.72;
  final tipX = gap;
  final buttX = gap + cueLength;

  canvas.save();
  canvas.translate(origin.x, origin.y);
  canvas.rotate(angle + math.pi);

  double halfAt(double x) {
    final t = ((x - tipX) / cueLength).clamp(0.0, 1.0).toDouble();
    // Slight convex taper, like a real shaft.
    return tipHalf + (buttHalf - tipHalf) * math.pow(t, 0.85).toDouble();
  }

  Path body(double dx, double dy) {
    final path = Path()
      ..moveTo(tipX + dx, -tipHalf + dy)
      ..lineTo(buttX + dx, -buttHalf + dy)
      ..lineTo(buttX + dx, buttHalf + dy)
      ..lineTo(tipX + dx, tipHalf + dy)
      ..close();
    return path;
  }

  // Shadow on the cloth.
  canvas.drawPath(
    body(0.34, 0.8),
    Paint()
      ..color = const Color(0x45000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.45),
  );

  final bodyPath = body(0, 0);
  final shaftRect = Rect.fromLTRB(tipX, -buttHalf, buttX, buttHalf);

  // Maple shaft: light along the top, dark underneath, so it reads round.
  canvas.save();
  canvas.clipPath(bodyPath);
  canvas.drawRect(
    shaftRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0xFFFFF3DA),
          Color(0xFFF0DCB4),
          Color(0xFFC79A63),
          Color(0xFF6E4522),
        ],
        stops: <double>[0.0, 0.30, 0.68, 1.0],
      ).createShader(shaftRect),
  );
  // A thin specular line down the lit side.
  canvas.drawRect(
    Rect.fromLTRB(tipX, -buttHalf * 0.42, buttX, -buttHalf * 0.30),
    Paint()..color = const Color(0x33FFFFFF),
  );

  // Leather wrap with gold rings.
  final wrapStart = tipX + cueLength * 0.58;
  final wrapEnd = tipX + cueLength * 0.76;
  final wrapRect = Rect.fromLTRB(wrapStart, -buttHalf, wrapEnd, buttHalf);
  canvas.drawRect(
    wrapRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0xFF3A2C27),
          Color(0xFF1C1512),
          Color(0xFF120D0B),
        ],
      ).createShader(wrapRect),
  );
  // Stitching lines across the wrap.
  final stitch = Paint()
    ..strokeWidth = 0.045
    ..color = const Color(0x33FFFFFF);
  for (var x = wrapStart + 0.35; x < wrapEnd - 0.2; x += 0.55) {
    canvas.drawLine(
      Offset(x, -buttHalf * 0.9),
      Offset(x + 0.22, buttHalf * 0.9),
      stitch,
    );
  }
  final ring = Paint()..color = PoolFlamePalette.gold;
  canvas.drawRect(
    Rect.fromLTRB(wrapStart - 0.18, -buttHalf, wrapStart, buttHalf),
    ring,
  );
  canvas.drawRect(
    Rect.fromLTRB(wrapEnd, -buttHalf, wrapEnd + 0.18, buttHalf),
    ring,
  );

  // Rosewood butt sleeve and bumper.
  final sleeveStart = wrapEnd + 0.18;
  final sleeveEnd = buttX - 0.55;
  final sleeveRect = Rect.fromLTRB(sleeveStart, -buttHalf, sleeveEnd, buttHalf);
  canvas.drawRect(
    sleeveRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[
          Color(0xFF6B3B2C),
          Color(0xFF40241B),
          Color(0xFF1E100B),
        ],
      ).createShader(sleeveRect),
  );
  canvas.drawRect(
    Rect.fromLTRB(sleeveStart, -buttHalf, sleeveStart + 0.12, buttHalf),
    Paint()..color = const Color(0xCCF3C969),
  );
  canvas.drawRect(
    Rect.fromLTRB(buttX - 0.55, -buttHalf, buttX, buttHalf),
    Paint()..color = const Color(0xFF0E0B0A),
  );

  // Ferrule and tip.
  canvas.drawRect(
    Rect.fromLTRB(tipX + 0.42, -halfAt(tipX + 0.42), tipX + 0.92, halfAt(tipX + 0.42)),
    Paint()..color = const Color(0xFFF7F2E4),
  );
  canvas.drawRect(
    Rect.fromLTRB(tipX, -halfAt(tipX) * 0.96, tipX + 0.42, halfAt(tipX) * 0.96),
    Paint()..color = const Color(0xFF2B3A4A),
  );
  canvas.restore();

  // Outline the whole stick so it stays crisp over the cloth.
  canvas.drawPath(
    bodyPath,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.045
      ..color = const Color(0x66000000),
  );

  // Energy at the tip while the shot is charged.
  if (power > 0.01) {
    final glowCenter = Offset(tipX - 0.25, 0);
    canvas.drawCircle(
      glowCenter,
      1.4 + power * 2.6,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            PoolFlamePalette.gold.withValues(alpha: 0.6 * power),
            const Color(0x00F3C969),
          ],
        ).createShader(
          Rect.fromCircle(center: glowCenter, radius: 1.4 + power * 2.6),
        ),
    );
  }

  canvas.restore();
}

// ---------------------------------------------------------------------------
// HUD
// ---------------------------------------------------------------------------

/// The strip under the table: who is shooting, what they have potted, and
/// the new-rack button.
void paintPoolFlameHud(
  Canvas canvas, {
  required PoolFlameRules rules,
  required bool yourTurn,
  required bool gameOver,
  required String message,
  required Offset newRackCenter,
  required Size newRackSize,
}) {
  final panelRect = Rect.fromLTWH(
    PoolFlameGeometry.tableLeft,
    PoolFlameGeometry.hudTop + 0.4,
    PoolFlameGeometry.tableWidth,
    PoolFlameGeometry.canvasHeight - PoolFlameGeometry.hudTop - 1.6,
  );
  final panel = RRect.fromRectAndRadius(panelRect, const Radius.circular(2.6));
  canvas.drawRRect(panel, Paint()..color = PoolFlamePalette.hudBackground);
  // A light line along the top edge reads as a metal trim.
  canvas.drawLine(
    Offset(panelRect.left + 2, panelRect.top + 0.12),
    Offset(panelRect.right - 2, panelRect.top + 0.12),
    Paint()
      ..strokeWidth = 0.08
      ..color = const Color(0x33FFFFFF),
  );
  canvas.drawRRect(
    panel,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.09
      ..color = PoolFlamePalette.hudBorder,
  );

  final left = PoolFlameGeometry.tableLeft + 2.6;
  _playerRow(
    canvas,
    label: 'YOU',
    active: yourTurn && !gameOver,
    group: rules.yourGroup,
    potted: rules.yourPotted,
    left: left,
    top: PoolFlameGeometry.hudTop + 1.9,
    accent: PoolFlamePalette.accent,
  );
  _playerRow(
    canvas,
    label: 'OPPONENT',
    active: !yourTurn && !gameOver,
    group: rules.opponentGroup,
    potted: rules.opponentPotted,
    left: left,
    top: PoolFlameGeometry.hudTop + 6.0,
    accent: PoolFlamePalette.opponent,
  );

  // New rack button: gold plate, dark label, so it reads as the one control.
  final buttonRect = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: newRackCenter,
      width: newRackSize.width,
      height: newRackSize.height,
    ),
    const Radius.circular(1.7),
  );
  canvas.drawRRect(
    buttonRect.shift(const Offset(0, 0.12)),
    Paint()
      ..color = const Color(0x66000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.3),
  );
  canvas.drawRRect(
    buttonRect,
    Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[Color(0xFFF7D98A), Color(0xFFD9A63C)],
      ).createShader(buttonRect.outerRect),
  );
  canvas.drawRRect(
    buttonRect.deflate(0.16),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.06
      ..color = const Color(0x66FFFFFF),
  );
  paintPoolFlameLabel(
    canvas,
    'NEW RACK',
    center: newRackCenter,
    size: 1.55,
    color: const Color(0xFF231703),
    weight: FontWeight.w900,
    letterSpacing: 0.1,
  );

  if (message.isNotEmpty) {
    paintPoolFlameLabel(
      canvas,
      message,
      center: Offset(
        PoolFlameGeometry.tableLeft + PoolFlameGeometry.tableWidth / 2,
        PoolFlameGeometry.hudTop + 9.7,
      ),
      size: 1.5,
      color: PoolFlamePalette.textMuted,
      weight: FontWeight.w600,
      letterSpacing: 0.02,
    );
  }
}

void _playerRow(
  Canvas canvas, {
  required String label,
  required bool active,
  required String? group,
  required List<int> potted,
  required double left,
  required double top,
  required Color accent,
}) {
  final chipRect = Rect.fromLTWH(left, top, 14.5, 3.3);
  final chip = RRect.fromRectAndRadius(
    chipRect,
    const Radius.circular(1.65),
  );
  if (active) {
    canvas.drawRRect(
      chip.inflate(0.18),
      Paint()
        ..color = accent.withValues(alpha: 0.35)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.45),
    );
  }
  canvas.drawRRect(
    chip,
    Paint()
      ..color = active ? accent : const Color(0xFF191D25),
  );
  if (active) {
    canvas.drawCircle(
      Offset(left + 2.0, top + 1.65),
      0.42,
      Paint()..color = const Color(0xFF06131B),
    );
  }
  paintPoolFlameLabel(
    canvas,
    label,
    center: Offset(left + 8.1, top + 1.7),
    size: 1.35,
    color: active ? const Color(0xFF06131B) : PoolFlamePalette.textMuted,
    weight: FontWeight.w900,
    letterSpacing: 0.1,
  );

  final groupLabel = switch (group) {
    'solids' => 'SOLIDS',
    'stripes' => 'STRIPES',
    _ => 'OPEN',
  };
  paintPoolFlameLabel(
    canvas,
    groupLabel,
    center: Offset(left + 21.4, top + 1.7),
    size: 1.2,
    color: active ? PoolFlamePalette.textPrimary : PoolFlamePalette.textMuted,
    weight: FontWeight.w700,
    letterSpacing: 0.18,
  );

  var x = left + 30.5;
  for (final number in potted) {
    paintPoolFlameMiniBall(canvas, Offset(x, top + 1.65), number, 1.05);
    x += 2.55;
  }
}

/// The vertical power meter to the right of the table.
void paintPoolFlamePower(
  Canvas canvas, {
  required double power,
  required bool charged,
}) {
  const trackLeft = PoolFlameGeometry.powerMeterLeft;
  const trackTop = PoolFlameGeometry.powerMeterTop;
  const trackWidth = PoolFlameGeometry.powerMeterWidth;
  const trackHeight = PoolFlameGeometry.powerMeterHeight;
  final track = RRect.fromRectAndRadius(
    const Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight),
    const Radius.circular(2.2),
  );
  canvas.drawRRect(track, Paint()..color = const Color(0xE60A0A10));
  canvas.drawRRect(
    track,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.09
      ..color = PoolFlamePalette.hudBorder,
  );

  // Tick marks at 25 / 50 / 75 percent.
  final tick = Paint()
    ..strokeWidth = 0.06
    ..color = const Color(0x2EFFFFFF);
  for (var i = 1; i < 4; i++) {
    final y = trackTop + trackHeight * (1 - i / 4);
    canvas.drawLine(
      Offset(trackLeft + 0.6, y),
      Offset(trackLeft + trackWidth - 0.6, y),
      tick,
    );
  }

  final filled = power.clamp(0.0, 1.0).toDouble();
  if (filled > 0.01) {
    final fillHeight = (trackHeight - 0.8) * filled;
    final fillRect = Rect.fromLTWH(
      trackLeft + 0.4,
      trackTop + trackHeight - 0.4 - fillHeight,
      trackWidth - 0.8,
      fillHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(fillRect, const Radius.circular(1.9)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[
            Color(0xFF22C55E),
            Color(0xFFFACC15),
            Color(0xFFEF4444),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(fillRect),
    );
  }

  paintPoolFlameLabel(
    canvas,
    'POWER',
    center: const Offset(trackLeft + trackWidth / 2, trackTop - 1.5),
    size: 1.05,
    color: charged ? PoolFlamePalette.gold : PoolFlamePalette.textMuted,
    weight: FontWeight.w800,
    letterSpacing: 0.14,
  );
}
