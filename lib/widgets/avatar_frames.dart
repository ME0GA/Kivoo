import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Drawn avatar frames, one look per rarity. Every frame is painted in code,
/// so it costs nothing to ship and stays sharp at any size. The ids match the
/// shop items exactly, so an equipped frame keeps working.
class AvatarFrames {
  AvatarFrames._();

  static const String bronze = 'frame_bronze';
  static const String silver = 'frame_silver';
  static const String gold = 'frame_gold';
  static const String neon = 'frame_neon';
  static const String rose = 'frame_rose';
  static const String obsidian = 'frame_obsidian';

  static const List<String> all = <String>[
    bronze,
    silver,
    gold,
    neon,
    rose,
    obsidian,
  ];

  static bool isKnown(String id) => all.contains(id);
}

/// The frame drawn around an avatar. The avatar itself sits in the middle, so
/// the frame wraps the player's own photo.
class FramedAvatar extends StatelessWidget {
  const FramedAvatar({
    super.key,
    required this.frameId,
    required this.size,
    required this.child,
  });

  final String frameId;
  final double size;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inner = size * 0.80;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(painter: AvatarFramePainter(frameId)),
          ),
          SizedBox(
            width: inner,
            height: inner,
            child: ClipOval(child: child),
          ),
        ],
      ),
    );
  }
}

class AvatarFramePainter extends CustomPainter {
  AvatarFramePainter(this.frameId);

  final String frameId;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final rect = Rect.fromCircle(center: c, radius: r);
    switch (frameId) {
      case AvatarFrames.bronze:
        _bronze(canvas, c, r, rect);
        break;
      case AvatarFrames.silver:
        _silver(canvas, c, r, rect);
        break;
      case AvatarFrames.gold:
        _gold(canvas, c, r, rect);
        break;
      case AvatarFrames.neon:
        _neon(canvas, c, r, rect);
        break;
      case AvatarFrames.rose:
        _rose(canvas, c, r, rect);
        break;
      case AvatarFrames.obsidian:
        _obsidian(canvas, c, r, rect);
        break;
      default:
        _bronze(canvas, c, r, rect);
    }
  }

  Paint _ring(Paint p, Rect rect, List<Color> colors, double width) {
    p.shader = SweepGradient(
      colors: colors,
      transform: const GradientRotation(-math.pi / 3),
    ).createShader(rect);
    p.style = PaintingStyle.stroke;
    p.strokeWidth = width;
    return p;
  }

  void _dot(Canvas canvas, Offset at, double radius, Color color, {bool glow = true}) {
    if (glow) {
      canvas.drawCircle(
        at,
        radius * 1.9,
        Paint()
          ..color = color.withValues(alpha: 0.55)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 1.2),
      );
    }
    canvas.drawCircle(at, radius, Paint()..color = color);
  }

  void _bronze(Canvas canvas, Offset c, double r, Rect rect) {
    canvas.drawCircle(
      c,
      r - r * 0.05,
      _ring(Paint(), rect, const <Color>[
        Color(0xFF7A4A21),
        Color(0xFFE7B87C),
        Color(0xFF8E5A2B),
        Color(0xFFF3D6AE),
        Color(0xFF7A4A21),
      ], r * 0.10),
    );
    canvas.drawCircle(
      c,
      r * 0.86,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.022
        ..color = const Color(0xFFF3D6AE).withValues(alpha: 0.85),
    );
    for (int i = 0; i < 4; i++) {
      final a = math.pi / 4 + i * math.pi / 2;
      _dot(
        canvas,
        Offset(c.dx + math.cos(a) * r * 0.90, c.dy + math.sin(a) * r * 0.90),
        r * 0.055,
        const Color(0xFFFFE6C2),
      );
    }
  }

  void _silver(Canvas canvas, Offset c, double r, Rect rect) {
    canvas.drawCircle(
      c,
      r - r * 0.04,
      _ring(Paint(), rect, const <Color>[
        Color(0xFF8E9AA8),
        Color(0xFFF4F8FC),
        Color(0xFF9BA8B6),
        Color(0xFFFFFFFF),
        Color(0xFF8E9AA8),
      ], r * 0.075),
    );
    canvas.drawCircle(
      c,
      r * 0.87,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.018
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    for (int i = 0; i < 8; i++) {
      final a = i * math.pi / 4;
      final p1 = Offset(
        c.dx + math.cos(a) * r * 0.80,
        c.dy + math.sin(a) * r * 0.80,
      );
      final p2 = Offset(
        c.dx + math.cos(a) * r * 0.99,
        c.dy + math.sin(a) * r * 0.99,
      );
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = r * 0.030
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.75),
      );
    }
  }

  void _gold(Canvas canvas, Offset c, double r, Rect rect) {
    // Rays first, so the ring sits on top of them.
    final ray = Paint()..color = const Color(0xFFFFD979);
    for (int i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      final tip = Offset(
        c.dx + math.cos(a) * r * 0.99,
        c.dy + math.sin(a) * r * 0.99,
      );
      final base = Offset(
        c.dx + math.cos(a) * r * 0.78,
        c.dy + math.sin(a) * r * 0.78,
      );
      final left = Offset(
        c.dx + math.cos(a - 0.10) * r * 0.80,
        c.dy + math.sin(a - 0.10) * r * 0.80,
      );
      final right = Offset(
        c.dx + math.cos(a + 0.10) * r * 0.80,
        c.dy + math.sin(a + 0.10) * r * 0.80,
      );
      canvas.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..lineTo(tip.dx, tip.dy)
          ..lineTo(right.dx, right.dy)
          ..lineTo(left.dx, left.dy)
          ..close(),
        ray,
      );
    }
    canvas.drawCircle(
      c,
      r - r * 0.06,
      _ring(Paint(), rect, const <Color>[
        Color(0xFFC8892A),
        Color(0xFFFFF0BE),
        Color(0xFFE8A93B),
        Color(0xFFFFF7D6),
        Color(0xFFC8892A),
      ], r * 0.11),
    );
    canvas.drawCircle(
      c,
      r * 0.84,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.02
        ..color = const Color(0xFFFFF0BE).withValues(alpha: 0.9),
    );
    for (int i = 0; i < 4; i++) {
      final a = math.pi / 4 + i * math.pi / 2;
      _dot(
        canvas,
        Offset(c.dx + math.cos(a) * r * 0.92, c.dy + math.sin(a) * r * 0.92),
        r * 0.05,
        const Color(0xFFFFF7D6),
      );
    }
  }

  void _neon(Canvas canvas, Offset c, double r, Rect rect) {
    final glow = _ring(Paint(), rect, const <Color>[
      Color(0xFF00E5FF),
      Color(0xFF7B5CFF),
      Color(0xFF00E5FF),
      Color(0xFF7B5CFF),
      Color(0xFF00E5FF),
    ], r * 0.075)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.10);
    canvas.drawCircle(c, r - r * 0.05, glow);
    canvas.drawCircle(
      c,
      r - r * 0.05,
      _ring(Paint(), rect, const <Color>[
        Color(0xFF00E5FF),
        Color(0xFF9B7BFF),
        Color(0xFF00E5FF),
        Color(0xFF9B7BFF),
        Color(0xFF00E5FF),
      ], r * 0.055),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.88),
      -math.pi * 0.9,
      math.pi * 0.55,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.018
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.75),
    );
  }

  void _rose(Canvas canvas, Offset c, double r, Rect rect) {
    canvas.drawCircle(
      c,
      r - r * 0.05,
      _ring(Paint(), rect, const <Color>[
        Color(0xFFB03A8F),
        Color(0xFFFFB3DE),
        Color(0xFFD2539F),
        Color(0xFFFFE0F2),
        Color(0xFFB03A8F),
      ], r * 0.095),
    );
    canvas.drawCircle(
      c,
      r * 0.86,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.02
        ..color = const Color(0xFFFFE0F2).withValues(alpha: 0.8),
    );
    for (int i = 0; i < 6; i++) {
      final a = i * math.pi / 3;
      _dot(
        canvas,
        Offset(c.dx + math.cos(a) * r * 0.90, c.dy + math.sin(a) * r * 0.90),
        r * 0.045,
        const Color(0xFFFFE0F2),
      );
    }
  }

  void _obsidian(Canvas canvas, Offset c, double r, Rect rect) {
    canvas.drawCircle(
      c,
      r - r * 0.03,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.020
        ..color = const Color(0xFF8A6BFF).withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.07),
    );
    canvas.drawCircle(
      c,
      r - r * 0.07,
      _ring(Paint(), rect, const <Color>[
        Color(0xFF14141C),
        Color(0xFF4B3A7A),
        Color(0xFF1B1B24),
        Color(0xFF6E52B8),
        Color(0xFF14141C),
      ], r * 0.115),
    );
    for (int i = 0; i < 4; i++) {
      final a = math.pi / 4 + i * math.pi / 2;
      _dot(
        canvas,
        Offset(c.dx + math.cos(a) * r * 0.92, c.dy + math.sin(a) * r * 0.92),
        r * 0.05,
        const Color(0xFFB9A2FF),
      );
    }
  }

  @override
  bool shouldRepaint(AvatarFramePainter oldDelegate) =>
      oldDelegate.frameId != frameId;
}
