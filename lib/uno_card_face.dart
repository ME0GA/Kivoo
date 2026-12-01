// KIVOO_UNO_CARD_ART: realistic card faces for UNO, drawn in Flutter.
//
// Presentation only: nothing here reads or writes game state. UnoGameScreen
// keeps its own logic and renders its cards through UnoCardFace.
//
// The art is our own: true 2.5:3.5 card proportions, a paper-grain face, a soft
// inner edge, a gloss sweep across the top left, a real drop shadow, and drawn
// symbols (two-arrow reverse, barred skip, +2 as two mini cards, wild as four
// quadrants, wild+4 as four mini cards). Symbol shapes were informed by the
// CC0 "4 Colour Cards" pack by VerzatileDev (see CREDITS.md); none of its files
// ship in the app.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class UnoFaceColors {
  static const Color red = Color(0xFFD8261F);
  static const Color yellow = Color(0xFFF2C410);
  static const Color green = Color(0xFF1E9E45);
  static const Color blue = Color(0xFF1478C8);
  static const Color black = Color(0xFF151515);

  static Color of(String color) {
    switch (color) {
      case 'red':
        return red;
      case 'yellow':
        return yellow;
      case 'green':
        return green;
      case 'blue':
        return blue;
      default:
        return black;
    }
  }
}

class UnoCardFace extends StatelessWidget {
  const UnoCardFace({
    super.key,
    required this.color,
    required this.value,
    this.width = 74,
    this.dimmed = false,
    this.lifted = false,
  });

  final String color;
  final String value;
  final double width;
  final bool dimmed;
  final bool lifted;

  double get height => width * 1.4;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.13),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: lifted ? 0.45 : 0.30),
            blurRadius: width * (lifted ? 0.20 : 0.12),
            offset: Offset(0, width * (lifted ? 0.08 : 0.05)),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _UnoCardPainter(color: color, value: value, width: width),
        isComplex: true,
        willChange: false,
      ),
    );
    return Opacity(
      opacity: dimmed ? 0.5 : 1,
      child: AnimatedSlide(
        duration: const Duration(milliseconds: 160),
        offset: lifted ? const Offset(0, -0.07) : Offset.zero,
        child: AnimatedScale(
          duration: const Duration(milliseconds: 160),
          scale: lifted ? 1.06 : 1,
          child: card,
        ),
      ),
    );
  }
}

class UnoCardBack extends StatelessWidget {
  const UnoCardBack({super.key, this.width = 74});
  final double width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: width * 1.4,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.13),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: width * 0.12,
            offset: Offset(0, width * 0.05),
          ),
        ],
      ),
      child: CustomPaint(painter: _UnoBackPainter()),
    );
  }
}

class _UnoCardPainter extends CustomPainter {
  _UnoCardPainter({required this.color, required this.value, required this.width});

  final String color;
  final String value;
  final double width;

  bool get _isWild => color == 'wild';

  String get _label {
    switch (value) {
      case 'draw2':
        return '+2';
      case 'wild_draw4':
        return '+4';
      case 'skip':
        return '';
      case 'reverse':
        return '';
      case 'wild':
        return '';
      default:
        return value;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13));
    final faceColor = _isWild ? UnoFaceColors.black : UnoFaceColors.of(color);

    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );

    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = faceColor);
    _paintFaceGradient(canvas, inner, faceColor);
    _paintGrain(canvas, inner, w);
    canvas.restore();

    _paintInnerEdge(canvas, inner, w);

    if (_isWild) {
      _paintQuadrantOval(canvas, w, h);
      _paintWildFour(canvas, w, h);
    } else {
      _paintTiltedOval(canvas, w, h);
      _paintCentre(canvas, w, h, faceColor);
    }

    _paintCorners(canvas, w, h);

    canvas.save();
    canvas.clipRRect(face);
    _paintGloss(canvas, w, h);
    canvas.restore();
  }

  void _paintFaceGradient(Canvas canvas, RRect inner, Color base) {
    final shade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.16),
          Colors.white.withValues(alpha: 0.0),
          Colors.black.withValues(alpha: 0.14),
        ],
        stops: const [0.0, 0.55, 1.0],
      ).createShader(inner.outerRect);
    canvas.drawRRect(inner, shade);
  }

  void _paintGrain(Canvas canvas, RRect inner, double w) {
    if (w < 34) return;
    final rand = math.Random(7);
    final grain = Paint()..strokeWidth = math.max(0.6, w * 0.006);
    for (var i = 0; i < 90; i++) {
      final x = inner.left + rand.nextDouble() * inner.width;
      final y = inner.top + rand.nextDouble() * inner.height;
      final len = w * (0.02 + rand.nextDouble() * 0.05);
      final light = rand.nextBool();
      grain.color = (light ? Colors.white : Colors.black)
          .withValues(alpha: light ? 0.055 : 0.045);
      canvas.drawLine(Offset(x, y), Offset(x + len, y + len * 0.35), grain);
    }
  }

  void _paintInnerEdge(Canvas canvas, RRect inner, double w) {
    canvas.drawRRect(
      inner.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.22),
    );
  }

  void _paintTiltedOval(Canvas canvas, double w, double h) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
    );
    canvas.drawOval(
      oval.shift(Offset(0, -w * 0.008)),
      Paint()..color = Colors.white,
    );
    canvas.drawOval(
      oval.shift(Offset(0, -w * 0.008)).deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, w * 0.008)
        ..color = Colors.black.withValues(alpha: 0.07),
    );
    canvas.restore();
  }

  void _paintCentre(Canvas canvas, double w, double h, Color ink) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.20, 2);
      return;
    }
    if (_label.isNotEmpty) {
      _text(
        canvas,
        _label,
        centre,
        w * (_label.length > 2 ? 0.30 : 0.42),
        ink,
      );
      return;
    }
    _paintGlyph(canvas, centre, w * 0.36, ink);
  }

  void _paintMiniCards(Canvas canvas, Offset centre, double cw, int count) {
    final ch = cw * 1.4;
    for (var i = 0; i < count; i++) {
      final dx = count == 2 ? (i == 0 ? -cw * 0.30 : cw * 0.30) : 0.0;
      final dy = count == 2 ? (i == 0 ? -ch * 0.12 : ch * 0.12) : 0.0;
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(center: centre.translate(dx, dy), width: cw, height: ch),
        Radius.circular(cw * 0.16),
      );
      canvas.drawRRect(r, Paint()..color = UnoFaceColors.black.withValues(alpha: 0.85));
      canvas.drawRRect(
        r.deflate(cw * 0.10),
        Paint()..color = Colors.white,
      );
    }
  }

  void _paintWildFour(Canvas canvas, double w, double h) {
    if (value != 'wild_draw4') return;
    _paintMiniCards(canvas, Offset(w / 2, h / 2), w * 0.17, 2);
  }

  void _paintQuadrantOval(Canvas canvas, double w, double h) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    canvas.drawOval(
      oval,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.02),
    );
    canvas.drawOval(oval, Paint()..color = Colors.white);
    _paintQuadrants(canvas, w * 0.52);
    canvas.restore();
  }

  String _cornerGlyph() {
    switch (value) {
      case 'skip':
        return 'X';
      case 'reverse':
        return 'R';
      case 'wild':
        return 'W';
      case 'wild_draw4':
        return '+4';
      default:
        return '';
    }
  }

  void _paintQuadrants(Canvas canvas, double r) {
    const colours = [
      UnoFaceColors.red,
      UnoFaceColors.yellow,
      UnoFaceColors.green,
      UnoFaceColors.blue,
    ];
    const angles = [
      math.pi / 4,
      3 * math.pi / 4,
      5 * math.pi / 4,
      7 * math.pi / 4,
    ];
    for (var i = 0; i < 4; i++) {
      final c = Offset(
        math.cos(angles[i]) * r * 0.5,
        math.sin(angles[i]) * r * 0.5,
      );
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r * 0.64, height: r * 0.46),
        Paint()..color = colours[i],
      );
    }
  }

  void _paintGlyph(Canvas canvas, Offset centre, double size, Color ink) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.17
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (value == 'skip') {
      canvas.drawCircle(centre, size * 0.46, paint);
      canvas.drawLine(
        centre.translate(-size * 0.33, size * 0.33),
        centre.translate(size * 0.33, -size * 0.33),
        paint,
      );
      return;
    }
    if (value == 'reverse') {
      _paintReverseArrow(canvas, centre.translate(0, -size * 0.16), size, paint);
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.rotate(math.pi);
      _paintReverseArrow(canvas, Offset(0, -size * 0.16), size, paint);
      canvas.restore();
      return;
    }
    if (value == 'wild') {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      _paintQuadrants(canvas, size * 1.15);
      canvas.restore();
    }
  }

  void _paintReverseArrow(
    Canvas canvas,
    Offset origin,
    double size,
    Paint paint,
  ) {
    final shaftY = origin.dy;
    canvas.drawLine(
      Offset(origin.dx - size * 0.42, shaftY),
      Offset(origin.dx + size * 0.26, shaftY),
      paint,
    );
    final head = Path()
      ..moveTo(origin.dx + size * 0.44, shaftY)
      ..lineTo(origin.dx + size * 0.16, shaftY - size * 0.20)
      ..moveTo(origin.dx + size * 0.44, shaftY)
      ..lineTo(origin.dx + size * 0.16, shaftY + size * 0.20);
    canvas.drawPath(head, paint);
  }

  void _paintCorners(Canvas canvas, double w, double h) {
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * (corner.length > 2 ? 0.15 : 0.17);
    _text(canvas, corner, Offset(w * 0.22, h * 0.145), fs, Colors.white);
    canvas.save();
    canvas.translate(w * 0.78, h * 0.855);
    canvas.rotate(math.pi);
    _text(canvas, corner, Offset.zero, fs, Colors.white);
    canvas.restore();
  }

  void _paintGloss(Canvas canvas, double w, double h) {
    final sweep = Path()
      ..moveTo(-w * 0.1, h * 0.62)
      ..lineTo(w * 0.62, -h * 0.1)
      ..lineTo(w * 1.1, -h * 0.1)
      ..lineTo(w * 0.24, h * 0.78)
      ..close();
    canvas.drawPath(
      sweep,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.20),
            Colors.white.withValues(alpha: 0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
  }

  void _text(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color ink,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ink,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.22),
              blurRadius: fontSize * 0.10,
              offset: Offset(0, fontSize * 0.03),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
    );
  }

  @override
  bool shouldRepaint(_UnoCardPainter old) =>
      old.color != color || old.value != value;
}

class _UnoBackPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13)),
      Paint()..color = Colors.white,
    );
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );
    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = UnoFaceColors.black);
    final rand = math.Random(11);
    final grain = Paint()..strokeWidth = math.max(0.6, w * 0.006);
    for (var i = 0; i < 80; i++) {
      final x = inner.left + rand.nextDouble() * inner.width;
      final y = inner.top + rand.nextDouble() * inner.height;
      final len = w * (0.02 + rand.nextDouble() * 0.05);
      grain.color = Colors.white.withValues(alpha: 0.04);
      canvas.drawLine(Offset(x, y), Offset(x + len, y + len * 0.35), grain);
    }
    canvas.restore();

    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.74, height: h * 0.50),
      Paint()..color = const Color(0xFFC4201B),
    );
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.74, height: h * 0.50),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.restore();

    const dots = [
      UnoFaceColors.yellow,
      UnoFaceColors.green,
      UnoFaceColors.blue,
      Colors.white,
    ];
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(
        Offset(w * (0.32 + 0.12 * i), h * 0.5),
        w * 0.05,
        Paint()..color = dots[i],
      );
    }

    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(w * 0.13)));
    final sweep = Path()
      ..moveTo(-w * 0.1, h * 0.62)
      ..lineTo(w * 0.62, -h * 0.1)
      ..lineTo(w * 1.1, -h * 0.1)
      ..lineTo(w * 0.24, h * 0.78)
      ..close();
    canvas.drawPath(
      sweep,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnoBackPainter old) => false;
}
