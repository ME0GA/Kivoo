
// KIVOO_UNO_CARD_ART: classic card faces for UNO, drawn in Flutter.
//
// Presentation only: nothing here reads or writes game state. UnoGameScreen
// keeps its own logic and renders its cards through UnoCardFace.
//
// The art is our own: saturated colour faces, a tilted white oval, the value
// in the card's colour inside the oval, small corner values, and drawn glyphs
// for +2, skip, reverse, wild and wild+4. No third-party artwork is used.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class UnoFaceColors {
  static const Color red = Color(0xFFE5322D);
  static const Color yellow = Color(0xFFF7C90E);
  static const Color green = Color(0xFF2FA84F);
  static const Color blue = Color(0xFF1C86D6);
  static const Color black = Color(0xFF141414);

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

  double get height => width * 1.42;

  @override
  Widget build(BuildContext context) {
    final card = SizedBox(
      width: width,
      height: height,
      child: CustomPaint(
        painter: _UnoCardPainter(color: color, value: value),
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
    return SizedBox(
      width: width,
      height: width * 1.42,
      child: CustomPaint(painter: _UnoBackPainter()),
    );
  }
}

class _UnoCardPainter extends CustomPainter {
  _UnoCardPainter({required this.color, required this.value});

  final String color;
  final String value;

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
    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.055),
      Radius.circular(w * 0.10),
    );
    canvas.drawRRect(
      inner,
      Paint()..color = _isWild ? UnoFaceColors.black : UnoFaceColors.of(color),
    );

    final ovalRect = Rect.fromCenter(
      center: Offset(w / 2, h / 2),
      width: w * 0.80,
      height: h * 0.60,
    );
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.80, height: h * 0.60),
      Paint()..color = Colors.white,
    );
    if (_isWild) _paintQuadrants(canvas, w * 0.46);
    canvas.restore();

    final centreInk = _isWild ? Colors.white : UnoFaceColors.of(color);
    if (_label.isNotEmpty) {
      _text(canvas, _label, Offset(w / 2, h / 2),
          w * (_label.length > 2 ? 0.30 : 0.40), centreInk);
    } else {
      _paintGlyph(canvas, Offset(w / 2, h / 2), w * 0.34, centreInk);
    }

    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isNotEmpty) {
      _text(canvas, corner, Offset(w * 0.21, h * 0.15), w * 0.17, Colors.white);
      _text(canvas, corner, Offset(w * 0.79, h * 0.85), w * 0.17, Colors.white);
    }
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
        Rect.fromCenter(center: c, width: r * 0.62, height: r * 0.45),
        Paint()..color = colours[i],
      );
    }
  }

  void _paintGlyph(Canvas canvas, Offset centre, double size, Color ink) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = size * 0.16
      ..strokeCap = StrokeCap.round;

    if (value == 'skip') {
      canvas.drawCircle(centre, size * 0.5, paint);
      canvas.drawLine(
        centre.translate(-size * 0.36, size * 0.36),
        centre.translate(size * 0.36, -size * 0.36),
        paint,
      );
      return;
    }
    if (value == 'reverse') {
      final path = Path()
        ..moveTo(centre.dx - size * 0.5, centre.dy - size * 0.22)
        ..lineTo(centre.dx + size * 0.42, centre.dy - size * 0.22)
        ..lineTo(centre.dx + size * 0.16, centre.dy - size * 0.48)
        ..moveTo(centre.dx + size * 0.5, centre.dy + size * 0.22)
        ..lineTo(centre.dx - size * 0.42, centre.dy + size * 0.22)
        ..lineTo(centre.dx - size * 0.16, centre.dy + size * 0.48);
      canvas.drawPath(path, paint);
      return;
    }
    if (value == 'wild') {
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      _paintQuadrants(canvas, size * 1.15);
      canvas.restore();
    }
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
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(w * 0.055),
        Radius.circular(w * 0.10),
      ),
      Paint()..color = UnoFaceColors.black,
    );
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    canvas.drawOval(
      Rect.fromCenter(center: Offset.zero, width: w * 0.72, height: h * 0.50),
      Paint()..color = UnoFaceColors.red,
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
        w * 0.045,
        Paint()..color = dots[i],
      );
    }
  }

  @override
  bool shouldRepaint(_UnoBackPainter old) => false;
}
