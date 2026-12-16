import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Design D - Clubhouse. Dark wood ground, copper and gold edges, green felt.
///
/// Everything that draws in D takes its colours and materials from here, so a
/// screen never carries its own copy of the palette.
class Clubhouse {
  Clubhouse._();

  // Ground and wood.
  static const Color woodDeep = Color(0xFF150B06);
  static const Color woodShadow = Color(0xFF231308);
  static const Color woodBase = Color(0xFF4A2E1B);
  static const Color woodLight = Color(0xFF6E4726);
  static const Color woodEdge = Color(0xFF2A1609);

  // Metals.
  static const Color copper = Color(0xFF8A5528);
  static const Color copperLight = Color(0xFFB87B39);
  static const Color gold = Color(0xFFE0BC74);
  static const Color goldBright = Color(0xFFF7E0A6);
  static const Color goldDim = Color(0xFFA07C42);

  // Felt and leather fields.
  static const Color felt = Color(0xFF16210F);
  static const Color feltLight = Color(0xFF1E2C16);
  static const Color feltDeep = Color(0xFF0E1609);
  static const Color leather = Color(0xFF241E19);
  static const Color leatherLight = Color(0xFF342A22);

  // Ink.
  static const Color ink = Color(0xFFF4E8CE);
  static const Color muted = Color(0xFFB79C6F);

  /// Display face for gold titles. Arabic and body copy stay on Cairo.
  static const String serif = 'ClubhouseSerif';

  static TextStyle title(double size, {Color color = gold, double spacing = 0.6}) {
    return TextStyle(
      fontFamily: serif,
      fontSize: size,
      height: 1.05,
      letterSpacing: spacing,
      fontWeight: FontWeight.w700,
      color: color,
    );
  }

  static TextStyle label(double size, {Color color = muted}) {
    return TextStyle(
      fontSize: size,
      height: 1.1,
      letterSpacing: 0.8,
      fontWeight: FontWeight.w800,
      color: color,
    );
  }

  /// The wood ground every D screen sits on: deep walnut with a warm sheen
  /// falling from the top left and a vignette into the corners.
  static BoxDecoration ground() {
    return const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(-0.35, -0.7),
        radius: 1.35,
        colors: <Color>[Color(0xFF3A2413), woodShadow, woodDeep],
        stops: <double>[0.0, 0.55, 1.0],
      ),
    );
  }

  /// A flat wood surface: a plank with grain running left to right.
  static BoxDecoration plank({double radius = 10}) {
    return BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      gradient: const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[woodLight, woodBase, woodShadow],
        stops: <double>[0.0, 0.45, 1.0],
      ),
      border: Border.all(color: woodEdge, width: 1),
      boxShadow: const <BoxShadow>[
        BoxShadow(color: Color(0xCC000000), blurRadius: 10, offset: Offset(0, 3)),
      ],
    );
  }
}

/// A carved gold corner, the ornament that repeats on every D frame.
class ClubhouseCornerPainter extends CustomPainter {
  const ClubhouseCornerPainter({this.size = 14, this.color = Clubhouse.gold});

  final double size;
  final Color color;

  @override
  void paint(Canvas canvas, Size bounds) {
    final Paint stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = color.withValues(alpha: 0.85);
    for (int i = 0; i < 4; i++) {
      final bool right = i == 1 || i == 2;
      final bool bottom = i >= 2;
      final Offset origin = Offset(right ? bounds.width : 0, bottom ? bounds.height : 0);
      final double sx = right ? -1 : 1;
      final double sy = bottom ? -1 : 1;
      final Path path = Path()
        ..moveTo(origin.dx + sx * size, origin.dy + sy * 1.5)
        ..quadraticBezierTo(
          origin.dx + sx * size * 0.35,
          origin.dy + sy * size * 0.35,
          origin.dx + sx * 1.5,
          origin.dy + sy * size,
        );
      canvas.drawPath(path, stroke);
      final Path inner = Path()
        ..moveTo(origin.dx + sx * size * 0.72, origin.dy + sy * 1.5)
        ..quadraticBezierTo(
          origin.dx + sx * size * 0.3,
          origin.dy + sy * size * 0.3,
          origin.dx + sx * 1.5,
          origin.dy + sy * size * 0.72,
        );
      canvas.drawPath(inner, stroke..color = color.withValues(alpha: 0.45));
      canvas.drawCircle(
        Offset(origin.dx + sx * 2.6, origin.dy + sy * 2.6),
        1.1,
        Paint()..color = color.withValues(alpha: 0.8),
      );
      stroke.color = color.withValues(alpha: 0.85);
    }
  }

  @override
  bool shouldRepaint(ClubhouseCornerPainter old) =>
      old.size != size || old.color != color;
}

/// A framed D panel: a wood rail, a copper edge, a gold bevel, then the
/// field. [felt] gives the green baize interior, otherwise dark leather.
class ClubhousePanel extends StatelessWidget {
  const ClubhousePanel({
    super.key,
    required this.child,
    this.felt = true,
    this.radius = 8,
    this.padding = const EdgeInsets.all(7),
    this.corners = true,
  });

  final Widget child;
  final bool felt;
  final double radius;
  final EdgeInsets padding;
  final bool corners;

  @override
  Widget build(BuildContext context) {
    final BorderRadius r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: r,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            Clubhouse.woodLight,
            Clubhouse.woodBase,
            Clubhouse.woodShadow,
          ],
          stops: <double>[0.0, 0.5, 1.0],
        ),
        border: Border.all(color: Clubhouse.copper, width: 1.2),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0xB3000000),
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
          BoxShadow(
            color: Color(0x33F7E0A6),
            blurRadius: 1,
            offset: Offset(0, -1),
          ),
        ],
      ),
      child: Padding(
        padding: padding,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(math.max(2, radius - 3)),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: felt
                  ? const <Color>[
                      Clubhouse.feltLight,
                      Clubhouse.felt,
                      Clubhouse.feltDeep,
                    ]
                  : const <Color>[
                      Clubhouse.leatherLight,
                      Clubhouse.leather,
                      Color(0xFF161210),
                    ],
              stops: const <double>[0.0, 0.55, 1.0],
            ),
            border: Border.all(
              color: Clubhouse.goldDim.withValues(alpha: 0.75),
              width: 1,
            ),
          ),
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              if (corners)
                CustomPaint(
                  painter: const ClubhouseCornerPainter(size: 13),
                  child: child,
                )
              else
                child,
              // The field sits in shadow at the top and catches the light on
              // its rim, so the card reads as a recess rather than a fill.
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(math.max(2, radius - 3)),
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: <Color>[
                          Color(0x66000000),
                          Color(0x22000000),
                          Color(0x00000000),
                        ],
                        stops: <double>[0.0, 0.35, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(math.max(2, radius - 3)),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(
                            color: Colors.white.withValues(alpha: 0.10),
                          ),
                          left: BorderSide(
                            color: Colors.white.withValues(alpha: 0.05),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A billiard ball drawn as a material, not an emoji: a lit sphere with the
/// number patch a real ball carries.
class ClubhouseBall extends StatelessWidget {
  const ClubhouseBall({
    super.key,
    required this.number,
    required this.color,
    this.stripe = false,
    this.diameter = 34,
  });

  final int number;
  final Color color;
  final bool stripe;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: diameter,
      height: diameter,
      child: CustomPaint(
        painter: _BallPainter(number: number, color: color, stripe: stripe),
      ),
    );
  }
}

class _BallPainter extends CustomPainter {
  _BallPainter({required this.number, required this.color, required this.stripe});

  final int number;
  final Color color;
  final bool stripe;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;
    final Rect box = Rect.fromCircle(center: c, radius: r);

    canvas.drawCircle(
      c.translate(0, r * 0.14),
      r * 0.98,
      Paint()
        ..color = const Color(0x99000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    canvas.drawCircle(c, r, Paint()..color = Colors.white);
    if (stripe) {
      final Rect band = Rect.fromLTWH(0, c.dy - r * 0.52, size.width, r * 1.04);
      canvas.save();
      canvas.clipPath(Path()..addOval(box));
      canvas.drawRect(band, Paint()..color = color);
      canvas.restore();
    } else if (number != 0) {
      canvas.drawCircle(c, r, Paint()..color = color);
    } else {
      // A cue ball is cream, not paper white, and carries a faint red spot.
      canvas.drawCircle(c, r, Paint()..color = const Color(0xFFF6F1E2));
      canvas.drawCircle(
        c.translate(-r * 0.16, -r * 0.12),
        r * 0.075,
        Paint()..color = const Color(0x33B23A2E),
      );
    }

    // Number patch.
    if (number > 0) {
      final double pr = r * 0.46;
      canvas.drawCircle(c, pr, Paint()..color = Colors.white);
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: '$number',
          style: TextStyle(
            color: const Color(0xFF171310),
            fontSize: pr * 1.15,
            fontWeight: FontWeight.w900,
            height: 1.0,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }

    // Sphere shading: a highlight up left, a shadow rolling off the bottom.
    canvas.save();
    canvas.clipPath(Path()..addOval(box));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.45, -0.55),
          radius: 1.0,
          colors: <Color>[
            Colors.white.withValues(alpha: 0.55),
            Colors.white.withValues(alpha: 0.0),
            const Color(0x66000000),
          ],
          stops: const <double>[0.0, 0.55, 1.0],
        ).createShader(box),
    );
    canvas.restore();
    canvas.drawCircle(
      c,
      r - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..color = const Color(0x55000000),
    );
  }

  @override
  bool shouldRepaint(_BallPainter old) =>
      old.number != number || old.color != color || old.stripe != stripe;
}

/// The merged Kivoo and Pool mark: a gold ring with a K whose counter is an
/// eight ball. A placeholder until the design lane sends the real asset.
class ClubhouseMark extends StatelessWidget {
  const ClubhouseMark({super.key, this.size = 54});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Offset c = Offset(size.width / 2, size.height / 2);
    final double r = size.width / 2;

    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1B1109));
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.09
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Clubhouse.goldBright, Clubhouse.copper, Clubhouse.gold],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * 0.78,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Clubhouse.goldDim.withValues(alpha: 0.7),
    );

    // The K: a stem and two arms, cut in gold.
    final Paint k = Paint()
      ..color = Clubhouse.goldBright
      ..strokeWidth = size.width * 0.075
      ..strokeCap = StrokeCap.round;
    final double h = size.height * 0.24;
    canvas.drawLine(c.translate(-r * 0.34, -h), c.translate(-r * 0.34, h), k);
    canvas.drawLine(c.translate(-r * 0.34, 0), c.translate(r * 0.12, -h), k);
    canvas.drawLine(c.translate(-r * 0.34, 0), c.translate(r * 0.12, h), k);

    // The eight ball sitting in the K's counter.
    final Offset ball = c.translate(r * 0.30, 0);
    final double br = r * 0.30;
    canvas.drawCircle(ball, br, Paint()..color = const Color(0xFF0D0B0A));
    canvas.drawCircle(ball, br * 0.52, Paint()..color = Colors.white);
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '8',
        style: TextStyle(
          color: const Color(0xFF141110),
          fontSize: br * 0.95,
          fontWeight: FontWeight.w900,
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, ball - Offset(tp.width / 2, tp.height / 2));
    canvas.drawCircle(
      ball,
      br,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Clubhouse.gold.withValues(alpha: 0.8),
    );
  }

  @override
  bool shouldRepaint(CustomPainter old) => false;
}


/// The room the shelf sits in: walnut with grain running through it, a warm
/// light from the top and a vignette that falls into the corners.
class ClubhouseGround extends StatelessWidget {
  const ClubhouseGround({super.key, this.child});

  final Widget? child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: Clubhouse.ground(),
      child: CustomPaint(
        painter: const _GrainPainter(),
        child: child ?? const SizedBox.expand(),
      ),
    );
  }
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final math.Random rnd = math.Random(7);
    final Paint grain = Paint()..style = PaintingStyle.stroke;
    final int lines = (size.height / 2.2).round().clamp(24, 220);
    for (int i = 0; i < lines; i++) {
      final double y = size.height * (i / lines) + rnd.nextDouble() * 3;
      final double amp = 1.0 + rnd.nextDouble() * 3.0;
      final double phase = rnd.nextDouble() * math.pi * 2;
      final double freq = 0.008 + rnd.nextDouble() * 0.02;
      final bool light = rnd.nextDouble() > 0.55;
      grain
        ..color = (light ? const Color(0xFFB98A4E) : const Color(0xFF120A05))
            .withValues(alpha: 0.05 + rnd.nextDouble() * 0.06)
        ..strokeWidth = 0.6 + rnd.nextDouble() * 1.1;
      final Path path = Path()..moveTo(0, y);
      for (double x = 0; x <= size.width; x += 14) {
        path.lineTo(x, y + math.sin(x * freq + phase) * amp);
      }
      canvas.drawPath(path, grain);
    }

    // Light falling from above, then a vignette into the corners.
    final Rect box = Offset.zero & size;
    canvas.drawRect(
      box,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0x2EF7E0A6), Color(0x00000000)],
          stops: <double>[0.0, 0.45],
        ).createShader(box),
    );
    canvas.drawRect(
      box,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.1, -0.2),
          radius: 1.05,
          colors: <Color>[Color(0x00000000), Color(0x00000000), Color(0xCC000000)],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(box),
    );
  }

  @override
  bool shouldRepaint(CustomPainter old) => false;
}

/// Which line glyph to draw. One weight, no fill, gold on copper.
enum LineGlyphKind { chest, people, trophy, cues }

class LineGlyph extends StatelessWidget {
  const LineGlyph({
    super.key,
    required this.kind,
    this.size = 24,
    this.color = Clubhouse.gold,
  });

  final LineGlyphKind kind;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _GlyphPainter(kind: kind, color: color)),
    );
  }
}

class _GlyphPainter extends CustomPainter {
  const _GlyphPainter({required this.kind, required this.color});

  final LineGlyphKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.width / 24.0;
    final Paint p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7 * s
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas.save();
    canvas.scale(s);
    switch (kind) {
      case LineGlyphKind.chest:
        // A lid with a seam, a body, a lock plate and two feet: at 24px the
        // seam and the lock are what make it read as a chest.
        final Path lid = Path()
          ..moveTo(4.2, 11.0)
          ..cubicTo(4.2, 6.4, 8.0, 5.2, 12.0, 5.2)
          ..cubicTo(16.0, 5.2, 19.8, 6.4, 19.8, 11.0);
        canvas.drawPath(lid, p);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(4.2, 11.0, 19.8, 19.2),
            const Radius.circular(1.8),
          ),
          p,
        );
        canvas.drawLine(const Offset(4.2, 11.0), const Offset(19.8, 11.0), p);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(10.3, 9.6, 13.7, 14.2),
            const Radius.circular(1.0),
          ),
          p,
        );
        canvas.drawCircle(const Offset(12.0, 12.2), 0.7, p);
        canvas.drawLine(const Offset(6.0, 19.2), const Offset(6.0, 21.0), p);
        canvas.drawLine(const Offset(18.0, 19.2), const Offset(18.0, 21.0), p);
        break;
      case LineGlyphKind.people:
        canvas.drawCircle(const Offset(9.0, 8.4), 2.9, p);
        canvas.drawCircle(const Offset(16.2, 9.4), 2.3, p);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(9.0, 18.6), radius: 5.4),
          3.35,
          2.72,
          false,
          p,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(17.4, 19.4), radius: 4.0),
          3.45,
          2.5,
          false,
          p,
        );
        break;
      case LineGlyphKind.trophy:
        final Path cup = Path()
          ..moveTo(7.6, 4.6)
          ..lineTo(16.4, 4.6)
          ..lineTo(16.0, 10.0)
          ..quadraticBezierTo(15.2, 13.4, 12.0, 13.4)
          ..quadraticBezierTo(8.8, 13.4, 8.0, 10.0)
          ..close();
        canvas.drawPath(cup, p);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(6.6, 7.6), radius: 2.2),
          -1.2,
          2.6,
          false,
          p,
        );
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(17.4, 7.6), radius: 2.2),
          -1.1,
          -2.6,
          false,
          p,
        );
        canvas.drawLine(const Offset(12, 13.4), const Offset(12, 17.0), p);
        canvas.drawLine(const Offset(8.6, 19.4), const Offset(15.4, 19.4), p);
        canvas.drawLine(const Offset(12, 17.0), const Offset(12, 19.4), p);
        break;
      case LineGlyphKind.cues:
        canvas.drawLine(const Offset(4.8, 20.6), const Offset(18.6, 6.8), p);
        canvas.drawLine(const Offset(17.0, 5.0), const Offset(20.4, 8.4), p);
        canvas.drawCircle(const Offset(7.2, 15.2), 4.4, p);
        canvas.drawCircle(const Offset(7.2, 15.2), 1.1, p);
        break;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.kind != kind || old.color != color;
}

/// A card as a framed object: a wood plaque, a copper moulding with a lit
/// top edge, then the felt well inset inside it. When [selected] the plaque
/// takes a lighter wood, a warm glow sits behind it and a gold check disc
/// overlaps the top left corner.
class ClubhouseFramed extends StatelessWidget {
  const ClubhouseFramed({
    super.key,
    required this.child,
    this.selected = false,
    this.radius = 12,
    this.moulding = 6,
    this.inset = 3,
    this.check = false,
  });

  final Widget child;
  final bool selected;
  final double radius;
  final double moulding;
  final double inset;
  final bool check;

  @override
  Widget build(BuildContext context) {
    final BorderRadius outer = BorderRadius.circular(radius);
    final BorderRadius inner = BorderRadius.circular(radius - moulding * 0.5);
    final Widget framed = Container(
      decoration: BoxDecoration(
        borderRadius: outer,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: selected
              ? const <Color>[
                  Color(0xFF8A5A2E),
                  Color(0xFF5E3B1F),
                  Color(0xFF2C1A0D),
                ]
              : const <Color>[
                  Color(0xFF5E3B1F),
                  Clubhouse.woodBase,
                  Clubhouse.woodShadow,
                ],
        ),
        border: Border.all(color: Clubhouse.woodEdge),
        boxShadow: selected
            ? const <BoxShadow>[
                BoxShadow(
                  color: Color(0x66F7E0A6),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: Color(0xAA000000),
                  blurRadius: 10,
                  offset: Offset(0, 3),
                ),
              ]
            : const <BoxShadow>[
                BoxShadow(
                  color: Color(0x99000000),
                  blurRadius: 8,
                  offset: Offset(0, 3),
                ),
              ],
      ),
      padding: EdgeInsets.all(moulding),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: inner,
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              Clubhouse.copperLight,
              Clubhouse.copper,
              Color(0xFF5E3A18),
            ],
            stops: <double>[0.0, 0.45, 1.0],
          ),
          border: const Border(
            top: BorderSide(color: Color(0x88FFE9B8)),
          ),
        ),
        padding: EdgeInsets.all(inset),
        child: ClipRRect(borderRadius: inner, child: child),
      ),
    );

    if (!selected && !check) return framed;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        framed,
        if (check)
          Positioned(
            left: 1,
            top: 1,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: <Color>[Clubhouse.goldBright, Clubhouse.gold],
                ),
                border: Border.all(color: Clubhouse.woodEdge, width: 1.5),
                boxShadow: const <BoxShadow>[
                  BoxShadow(color: Color(0x99000000), blurRadius: 4),
                ],
              ),
              child: const Icon(
                Icons.check_rounded,
                size: 14,
                color: Color(0xFF2A1709),
              ),
            ),
          ),
      ],
    );
  }
}
