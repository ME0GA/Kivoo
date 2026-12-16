import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_cues_catalog.dart';

/// A cue drawn the way Muse's mock draws it: a gradient shaft, a wrapped butt,
/// a gold ring and a pale tip, slanted across the card.
///
/// It is a widget, not an asset, because there are no cue images for this
/// design. [imageAsset] is the seam: hand it an asset path and the same box
/// shows the picture instead of the drawing, with no other change.
class PoolCueGlyph extends StatelessWidget {
  const PoolCueGlyph({
    super.key,
    required this.cue,
    this.angle = -0.34,
    this.imageAsset,
    this.faded = false,
    this.glow = false,
    this.thickness = 0.13,
  });

  final PoolCueEntry cue;
  final double angle;
  final String? imageAsset;
  final bool faded;
  final bool glow;

  /// Cue thickness as a fraction of the shorter side of the box.
  final double thickness;

  @override
  Widget build(BuildContext context) {
    final String? asset = imageAsset;
    if (asset != null && asset.isNotEmpty) {
      return Opacity(
        opacity: faded ? 0.4 : 1,
        child: Image.asset(asset, fit: BoxFit.contain),
      );
    }
    return Opacity(
      opacity: faded ? 0.45 : 1,
      child: CustomPaint(
        painter: _CuePainter(
          cue: cue,
          angle: angle,
          glow: glow,
          thickness: thickness,
        ),
      ),
    );
  }
}

class _CuePainter extends CustomPainter {
  const _CuePainter({
    required this.cue,
    required this.angle,
    required this.glow,
    required this.thickness,
  });

  final PoolCueEntry cue;
  final double angle;
  final bool glow;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final double shortSide = math.min(size.width, size.height);
    final double t = (shortSide * thickness).clamp(4.0, 26.0);
    // The cue runs corner to corner at [angle], long enough that both ends run
    // off the card, which is what makes it read as a crop of a real cue.
    // The longest run that still ends inside the box at this angle, so a cue
    // can never cross its own panel or bleed into the text beside it.
    final double cosine = math.cos(angle).abs();
    final double sine = math.sin(angle).abs();
    final double length = math.min(
      size.width / (cosine < 0.02 ? 0.02 : cosine),
      size.height / (sine < 0.02 ? 0.02 : sine),
    ) * 0.96;
    final Offset center = Offset(size.width / 2, size.height / 2);

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angle);

    final double left = -length / 2;
    final double right = length / 2;
    final RRect body = RRect.fromRectAndRadius(
      Rect.fromLTRB(left, -t / 2, right, t / 2),
      Radius.circular(t / 2),
    );

    if (glow) {
      final Paint halo = Paint()
        ..color = cue.accent.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, t * 0.7);
      canvas.drawRRect(body, halo);
    }

    // The shaft: the butt end dark, the forearm lit, the tip pale. One gradient
    // with stops, so the wood reads as one piece instead of three bars.
    final Paint shaft = Paint()
      ..shader = LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: <Color>[cue.butt, cue.shaftBottom, cue.shaftTop],
        stops: const <double>[0.0, 0.34, 1.0],
      ).createShader(Rect.fromLTRB(left, -t / 2, right, t / 2));
    canvas.drawRRect(body, shaft);

    // A thin lit edge along the top of the shaft.
    canvas.drawLine(
      Offset(left + t, -t / 2 + t * 0.22),
      Offset(right - t, -t / 2 + t * 0.22),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
        ..strokeWidth = math.max(0.8, t * 0.09)
        ..strokeCap = StrokeCap.round,
    );

    // The wrap: three rings over the butt.
    final Paint wrap = Paint()
      ..color = cue.accent.withValues(alpha: 0.75)
      ..strokeWidth = math.max(0.7, t * 0.10);
    for (int i = 0; i < 3; i++) {
      final double x = left + length * (0.09 + i * 0.035);
      canvas.drawLine(Offset(x, -t / 2), Offset(x, t / 2), wrap);
    }

    // The gold ring at the joint, then the pale ferrule and the tip.
    final double joint = left + length * 0.30;
    canvas.drawRect(
      Rect.fromLTRB(joint - t * 0.10, -t / 2, joint + t * 0.10, t / 2),
      Paint()..color = const Color(0xFFF6C453),
    );
    canvas.drawRect(
      Rect.fromLTRB(right - length * 0.035, -t / 2, right - length * 0.022, t / 2),
      Paint()..color = const Color(0xFFF3F0E6),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(right - length * 0.022, -t * 0.42, right, t * 0.42),
        Radius.circular(t * 0.2),
      ),
      Paint()..color = const Color(0xFF6FA8DC),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_CuePainter old) =>
      old.cue.id != cue.id ||
      old.angle != angle ||
      old.glow != glow ||
      old.thickness != thickness;
}
