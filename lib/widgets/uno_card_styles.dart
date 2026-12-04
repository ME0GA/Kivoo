// KIVOO_UNO_CARD_STYLES: debug-only preview of four UNO card styles.
//
// Reachable only through the URL fragment "#cardstyles"; there is no menu entry
// and the game never imports it. Presentation only: no game state is read here.
// All four styles are our own drawings. No third-party artwork is used.

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

enum UnoCardStyle { classic, glossy, minimal, boldDark }

extension UnoCardStyleText on UnoCardStyle {
  String get letter {
    switch (this) {
      case UnoCardStyle.classic:
        return 'A';
      case UnoCardStyle.glossy:
        return 'B';
      case UnoCardStyle.minimal:
        return 'C';
      case UnoCardStyle.boldDark:
        return 'D';
    }
  }

  String get title {
    switch (this) {
      case UnoCardStyle.classic:
        return 'Real UNO';
      case UnoCardStyle.glossy:
        return 'Glossy 3D';
      case UnoCardStyle.minimal:
        return 'Modern minimal';
      case UnoCardStyle.boldDark:
        return 'Bold dark';
    }
  }
}

class UnoCardSample {
  const UnoCardSample(this.color, this.value);
  final String color;
  final String value;
}

const List<UnoCardSample> unoCardSamples = [
  UnoCardSample('red', '7'),
  UnoCardSample('blue', 'skip'),
  UnoCardSample('green', 'draw2'),
  UnoCardSample('yellow', 'reverse'),
  UnoCardSample('wild', 'wild'),
  UnoCardSample('wild', 'wild_draw4'),
  UnoCardSample('back', 'back'),
];

Color unoStyleColour(String name) {
  switch (name) {
    case 'red':
      return const Color(0xFFD8261F);
    case 'yellow':
      return const Color(0xFFF2C410);
    case 'green':
      return const Color(0xFF1E9E45);
    case 'blue':
      return const Color(0xFF1478C8);
    default:
      return const Color(0xFF151515);
  }
}

class UnoStyledCard extends StatelessWidget {
  const UnoStyledCard({
    super.key,
    required this.style,
    required this.color,
    required this.value,
    this.width = 96,
    this.material = false,
  });

  final UnoCardStyle style;
  final String color;
  final String value;
  final double width;
  final bool material;

  double get height => width * 1.4;

  @override
  Widget build(BuildContext context) {
    final shadows = <BoxShadow>[];
    switch (style) {
      case UnoCardStyle.classic:
        // Flat print look: no shadow, no gradient, no texture.
        break;
      case UnoCardStyle.glossy:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: width * 0.22,
            offset: Offset(0, width * 0.10),
          ),
        );
        break;
      case UnoCardStyle.minimal:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: width * 0.04,
            offset: Offset(0, width * 0.015),
          ),
        );
        break;
      case UnoCardStyle.boldDark:
        shadows.add(
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.50),
            blurRadius: width * 0.16,
            offset: Offset(0, width * 0.07),
          ),
        );
        break;
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(width * 0.12),
        boxShadow: shadows,
      ),
      child: CustomPaint(
        painter: _StyledCardPainter(
          style: style,
          color: color,
          value: value,
          width: width,
          material: material,
        ),
        isComplex: true,
        willChange: false,
      ),
    );
  }
}

class _StyledCardPainter extends CustomPainter {
  _StyledCardPainter({
    required this.style,
    required this.color,
    required this.value,
    required this.width,
    this.material = false,
  });

  final UnoCardStyle style;
  final String color;
  final String value;
  final double width;
  final bool material;

  bool get _isBack => value == 'back' || color == 'back';
  bool get _isWild => color == 'wild';
  Color get _base => unoStyleColour(color);

  String get _label {
    switch (value) {
      case 'draw2':
        return '+2';
      case 'wild_draw4':
        return '+4';
      case 'skip':
      case 'reverse':
      case 'wild':
      case 'back':
        return '';
      default:
        return value;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (_isBack) {
      _paintBack(canvas, size);
      return;
    }
    switch (style) {
      case UnoCardStyle.classic:
        _paintClassic(canvas, w, h);
        break;
      case UnoCardStyle.glossy:
        _paintGlossy(canvas, w, h);
        break;
      case UnoCardStyle.minimal:
        _paintMinimal(canvas, w, h);
        break;
      case UnoCardStyle.boldDark:
        _paintBoldDark(canvas, w, h);
        break;
    }
  }

  // ---------------------------------------------------------------- style A
  // Real UNO geometry, checked against the product shots: light card body with
  // the coloured face inset, a white ELLIPSE OUTLINE on the colour cards (the
  // colour shows through it), white symbols and values with a thick black
  // outline, and outlined white corner values.
  void _paintClassic(Canvas canvas, double w, double h) {
    if (material) {
      _paintContactShadow(canvas, w, h, w * 0.10);
    }
    final rect = Offset.zero & Size(w, h);
    final outer = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.10));
    canvas.drawRRect(outer, Paint()..color = const Color(0xFFF3F3F3));

    final face = RRect.fromRectAndRadius(
      rect.deflate(w * 0.05),
      Radius.circular(w * 0.075),
    );
    final isDark = _isWild || value == 'wild_draw4';
    canvas.drawRRect(
      face,
      Paint()..color = isDark ? const Color(0xFF121212) : _base,
    );

    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: h * 0.86,
      height: w * 0.62,
    );
    canvas.save();
    canvas.clipRRect(face);
    canvas.translate(w / 2, h / 2);
    canvas.rotate(-math.pi / 9);
    if (isDark) {
      canvas.drawOval(oval, Paint()..color = const Color(0xFFF2F2F2));
    } else {
      canvas.drawOval(
        oval,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.045
          ..color = const Color(0xFFF7F7F7),
      );
    }
    if (value == 'wild') {
      _paintWildQuadrants(canvas, oval);
    }
    canvas.restore();

    _paintRealCentre(canvas, w, h);
    _paintRealCorners(canvas, w, h);
    if (material) {
      _paintMaterialFinish(canvas, w, h, w * 0.10);
    }
  }

  void _paintWildQuadrants(Canvas canvas, Rect oval) {
    canvas.save();
    canvas.clipPath(Path()..addOval(oval));
    final cx = oval.center.dx;
    final cy = oval.center.dy;
    canvas.drawRect(
      Rect.fromLTRB(oval.left, oval.top, cx, cy),
      Paint()..color = const Color(0xFFD8261F),
    );
    canvas.drawRect(
      Rect.fromLTRB(cx, oval.top, oval.right, cy),
      Paint()..color = const Color(0xFF1478C8),
    );
    canvas.drawRect(
      Rect.fromLTRB(oval.left, cy, cx, oval.bottom),
      Paint()..color = const Color(0xFFF2C410),
    );
    canvas.drawRect(
      Rect.fromLTRB(cx, cy, oval.right, oval.bottom),
      Paint()..color = const Color(0xFF1E9E45),
    );
    canvas.restore();
  }

  void _paintRealCentre(Canvas canvas, double w, double h) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'wild') {
      _paintWildWord(canvas, centre, w * 0.72);
      return;
    }
    if (value == 'wild_draw4') {
      _paintMiniCards(
        canvas,
        centre,
        w * 0.22,
        count: 4,
        colours: const [
          Color(0xFF1E9E45),
          Color(0xFF1478C8),
          Color(0xFFD8261F),
          Color(0xFFF2C410),
        ],
      );
      return;
    }
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.26, count: 2);
      return;
    }
    if (value == 'skip') {
      _paintSkip(canvas, centre, w * 0.50);
      return;
    }
    if (value == 'reverse') {
      _paintReverse(canvas, centre, w * 0.60);
      return;
    }
    _textOutlined(
      canvas,
      value,
      centre,
      w * 0.66,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
  }

  void _paintWildWord(Canvas canvas, Offset centre, double targetWidth) {
    // The app's own wordmark on the wild card: one UNO colour per letter,
    // scaled so the whole word spans targetWidth.
    const letters = ['K', 'i', 'n', 'o'];
    const colours = [
      Color(0xFFD8261F),
      Color(0xFF1478C8),
      Color(0xFF1E9E45),
      Color(0xFFF2C410),
    ];
    var fs = targetWidth / 3.0;
    var total = 0.0;
    for (final letter in letters) {
      total += _measure(letter, fs);
    }
    if (total > 0) {
      fs = fs * (targetWidth / total);
    }
    var x = centre.dx - targetWidth / 2;
    for (var i = 0; i < letters.length; i++) {
      final lw = _measure(letters[i], fs);
      final outline = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: TextStyle(
            fontSize: fs,
            fontWeight: FontWeight.w900,
            height: 1,
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = fs * 0.16
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF1A1A1A),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      outline.paint(canvas, Offset(x, centre.dy - outline.height / 2));
      final fill = TextPainter(
        text: TextSpan(
          text: letters[i],
          style: TextStyle(
            fontSize: fs,
            fontWeight: FontWeight.w900,
            height: 1,
            color: colours[i],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      fill.paint(canvas, Offset(x, centre.dy - fill.height / 2));
      x += lw;
    }
  }

  double _measure(String text, double fs) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontSize: fs, fontWeight: FontWeight.w900, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.width;
  }

  void _paintRealCorners(Canvas canvas, double w, double h) {
    if (value == 'skip' || value == 'reverse') {
      void cornerSymbol(Offset c) {
        if (value == 'skip') {
          _paintSkip(canvas, c, w * 0.22);
        } else {
          _paintReverse(canvas, c, w * 0.25);
        }
      }

      cornerSymbol(Offset(w * 0.190, h * 0.150));
      canvas.save();
      canvas.translate(w * 0.810, h * 0.850);
      canvas.rotate(math.pi);
      cornerSymbol(Offset.zero);
      canvas.restore();
      return;
    }
    if (value == 'wild') {
      _paintQuadrantOval(canvas, Offset(w * 0.215, h * 0.165), w * 0.17);
      canvas.save();
      canvas.translate(w * 0.785, h * 0.835);
      canvas.rotate(math.pi);
      _paintQuadrantOval(canvas, Offset.zero, w * 0.17);
      canvas.restore();
      return;
    }
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * 0.26;
    _textOutlined(
      canvas,
      corner,
      Offset(w * 0.205, h * 0.160),
      fs,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
    canvas.save();
    canvas.translate(w * 0.795, h * 0.840);
    canvas.rotate(math.pi);
    _textOutlined(
      canvas,
      corner,
      Offset.zero,
      fs,
      Colors.white,
      const Color(0xFF1A1A1A),
    );
    canvas.restore();
  }

  void _paintQuadrantOval(Canvas canvas, Offset centre, double size) {
    const colours = [
      Color(0xFFD8261F),
      Color(0xFF1478C8),
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
    ];
    final oval = Rect.fromCenter(
      center: centre,
      width: size,
      height: size * 0.72,
    );
    canvas.save();
    canvas.clipPath(Path()..addOval(oval));
    canvas.drawRect(
      Rect.fromLTRB(oval.left, oval.top, centre.dx, centre.dy),
      Paint()..color = colours[0],
    );
    canvas.drawRect(
      Rect.fromLTRB(centre.dx, oval.top, oval.right, centre.dy),
      Paint()..color = colours[1],
    );
    canvas.drawRect(
      Rect.fromLTRB(oval.left, centre.dy, centre.dx, oval.bottom),
      Paint()..color = colours[2],
    );
    canvas.drawRect(
      Rect.fromLTRB(centre.dx, centre.dy, oval.right, oval.bottom),
      Paint()..color = colours[3],
    );
    canvas.restore();
    canvas.drawOval(
      oval,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, size * 0.10)
        ..color = const Color(0xFFF2F2F2),
    );
  }

  void _paintSkip(Canvas canvas, Offset centre, double size) {
    // Real card: a white RING with a thick black outline, the card colour
    // showing through the hole, and a black bar across the diagonal.
    final ro = size * 0.46;
    final ri = size * 0.235;
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: centre, radius: ro))
      ..addOval(Rect.fromCircle(center: centre, radius: ri));
    canvas.drawPath(ring, Paint()..color = Colors.white);
    canvas.drawPath(
      ring,
      Paint()
        ..color = const Color(0xFF1A1A1A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = size * 0.085,
    );
    canvas.save();
    canvas.clipPath(
      Path()
        ..addOval(
          Rect.fromCircle(center: centre, radius: ro + size * 0.043),
        ),
    );
    canvas.drawLine(
      centre.translate(-ro, ro),
      centre.translate(ro, -ro),
      Paint()
        ..color = const Color(0xFF1A1A1A)
        ..strokeWidth = size * 0.17,
    );
    canvas.restore();
  }

  void _paintReverse(Canvas canvas, Offset centre, double size) {
    // Real card: two chunky BENT arrows, each with a right-angle elbow, one
    // pointing right along the top and one pointing left along the bottom,
    // interlocking in the middle.
    final s = size;
    final edge = Paint()
      ..color = const Color(0xFF1A1A1A)
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.055
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    final arrow = Path()
      ..moveTo(-0.36 * s, -0.30 * s)
      ..lineTo(0.13 * s, -0.30 * s)
      ..lineTo(0.13 * s, -0.41 * s)
      ..lineTo(0.47 * s, -0.205 * s)
      ..lineTo(0.13 * s, 0.00 * s)
      ..lineTo(0.13 * s, -0.11 * s)
      ..lineTo(-0.17 * s, -0.11 * s)
      ..lineTo(-0.17 * s, 0.20 * s)
      ..lineTo(-0.36 * s, 0.20 * s)
      ..close();

    void drawArrow() {
      canvas.drawPath(arrow, Paint()..color = Colors.white);
      canvas.drawPath(arrow, edge);
    }

    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    drawArrow();
    canvas.restore();
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(math.pi);
    drawArrow();
    canvas.restore();
  }

  // ------------------------------------------------------------- material
  // Physical card stock under the same printed artwork: paper grain, a lit
  // rim with a dark line under it, a tight contact shadow and a gentle sheen
  // falloff. Restrained on purpose - no gloss sweep, no plastic highlight.
  void _paintContactShadow(Canvas canvas, double w, double h, double radius) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.02, h * 0.030, w * 0.96, h * 0.978),
        Radius.circular(radius),
      ),
      Paint()
        ..color = const Color(0x45000000)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.050),
    );
  }

  bool get _darkCard => _isBack || _isWild;

  void _paintPaperGrain(
    Canvas canvas,
    double w,
    double h,
    double radius,
    double density,
  ) {
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(Offset.zero & Size(w, h), Radius.circular(radius)),
    );
    var seed = 20261201;
    int next() {
      seed = (seed * 1103515245 + 12345) & 0x7FFFFFFF;
      return seed;
    }

    final count = (w * h / 11 * density).round();
    for (var i = 0; i < count; i++) {
      final x = (next() % 10000) / 10000.0 * w;
      final y = (next() % 10000) / 10000.0 * h;
      final light = next() % 2 == 0;
      final r = w * 0.0035 + (next() % 100) / 100.0 * w * 0.0035;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = light ? const Color(0x0FFFFFFF) : const Color(0x0B000000),
      );
    }
    canvas.restore();
  }

  void _paintSheen(Canvas canvas, double w, double h, double radius) {
    final rect = Offset.zero & Size(w, h);
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x14FFFFFF),
            Color(0x00FFFFFF),
            Color(0x0D000000),
          ],
          stops: [0.0, 0.58, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  void _paintCardEdge(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final rim = RRect.fromRectAndRadius(
      Rect.fromLTWH(w * 0.008, w * 0.008, w * 0.984, h - w * 0.016),
      Radius.circular(w * 0.115),
    );
    canvas.drawRRect(
      rim,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.018
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x40FFFFFF),
            Color(0x10FFFFFF),
            Color(0x3D000000),
          ],
          stops: [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    canvas.save();
    canvas.translate(0, w * 0.012);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.008, w * 0.008, w * 0.984, h - w * 0.016),
        Radius.circular(w * 0.115),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.012
        ..color = const Color(0x1A000000),
    );
    canvas.restore();
  }

  void _paintMaterialFinish(Canvas canvas, double w, double h, double radius) {
    // Black stock shows speckle much more than colour stock, so the wilds and
    // the back get a thinner grain: card stock, not dust.
    _paintPaperGrain(canvas, w, h, radius, _darkCard ? 0.32 : 1.0);
    _paintSheen(canvas, w, h, radius);
    _paintCardEdge(canvas, w, h);
  }

  void _textOutlined(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color fill,
    Color outline,
  ) {
    final styles = <TextStyle>[
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        height: 1,
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = fontSize * 0.14
          ..strokeJoin = StrokeJoin.round
          ..color = outline,
      ),
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        height: 1,
        color: fill,
      ),
    ];
    for (final style in styles) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(centre.dx - painter.width / 2, centre.dy - painter.height / 2),
      );
    }
  }

  // ---------------------------------------------------------------- style B
  void _paintGlossy(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));
    canvas.drawRRect(face, Paint()..color = Colors.white);
    final inner = RRect.fromRectAndRadius(
      rect.deflate(w * 0.045),
      Radius.circular(w * 0.09),
    );
    final base = _isWild ? const Color(0xFF151515) : _base;

    canvas.save();
    canvas.clipRRect(inner);
    canvas.drawRRect(inner, Paint()..color = base);
    canvas.drawRRect(
      inner,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.34),
            Colors.white.withValues(alpha: 0.04),
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    final spec = Rect.fromCenter(
      center: Offset(w * 0.30, h * 0.16),
      width: w * 0.62,
      height: h * 0.26,
    );
    canvas.drawOval(
      spec,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.30)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.06),
    );
    canvas.restore();

    canvas.drawRRect(
      inner.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.016)
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    canvas.drawRRect(
      inner.deflate(w * 0.030),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.6, w * 0.010)
        ..color = Colors.black.withValues(alpha: 0.18),
    );

    _paintOval(canvas, w, h, tilt: -math.pi / 9, filled: true, shadowed: true);
    final ink = _isWild ? Colors.white : _base;
    _paintCentre(canvas, w, h, ink, 1.0);
    _paintCorners(canvas, w, h, Colors.white, 0.16, true);
  }

  // ---------------------------------------------------------------- style C
  void _paintMinimal(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.10));
    final base = _isWild ? const Color(0xFF151515) : _base;
    canvas.drawRRect(face, Paint()..color = base);
    canvas.drawRRect(
      face.deflate(w * 0.035),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, w * 0.012)
        ..color = Colors.white.withValues(alpha: 0.85),
    );
    final ink = _isWild ? Colors.white : Colors.white;
    _paintCentre(canvas, w, h, ink, 1.35);
    _paintCorners(canvas, w, h, Colors.white, 0.13, false, spaced: true);
  }

  // ---------------------------------------------------------------- style D
  void _paintBoldDark(Canvas canvas, double w, double h) {
    final rect = Offset.zero & Size(w, h);
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));
    canvas.drawRRect(face, Paint()..color = const Color(0xFF0E0E10));

    canvas.save();
    canvas.clipRRect(face);
    final band = Rect.fromLTWH(0, h * 0.055, w, h * 0.055);
    canvas.drawRect(
      band,
      Paint()..color = _isWild ? const Color(0xFFEDEDED) : _base,
    );
    canvas.drawRect(
      Rect.fromLTWH(w * 0.055, h * 0.83, w * 0.16, h * 0.045),
      Paint()..color = _isWild ? const Color(0xFFEDEDED) : _base,
    );
    canvas.restore();

    canvas.drawRRect(
      face.deflate(w * 0.012),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.7, w * 0.010)
        ..color = (_isWild ? const Color(0xFFEDEDED) : _base)
            .withValues(alpha: 0.75),
    );

    final ink = _isWild ? const Color(0xFFEDEDED) : _base;
    final glow = Paint()
      ..color = ink.withValues(alpha: 0.45)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.05);
    canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.22, glow);
    _paintCentre(canvas, w, h, ink, 1.15);
    _paintCorners(canvas, w, h, ink, 0.14, true);
  }

  // ------------------------------------------------------------------ back
  void _paintBack(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final rect = Offset.zero & size;
    final face = RRect.fromRectAndRadius(rect, Radius.circular(w * 0.12));

    switch (style) {
      case UnoCardStyle.classic:
        if (material) {
          _paintContactShadow(canvas, w, h, w * 0.12);
        }
        canvas.drawRRect(face, Paint()..color = const Color(0xFFF3F3F3));
        final inner = RRect.fromRectAndRadius(
          rect.deflate(w * 0.05),
          Radius.circular(w * 0.075),
        );
        canvas.drawRRect(inner, Paint()..color = const Color(0xFF121212));
        // Real back: a tilted ellipse, long axis 0.80 of the card height and
        // short axis 0.62 of the card width, leaning top-right, with the UNO
        // wordmark scaled to span about 0.72 of the card width.
        canvas.save();
        canvas.clipRRect(inner);
        canvas.translate(w / 2, h / 2);
        canvas.rotate(math.pi * 25 / 180);
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset.zero,
            width: w * 0.62,
            height: h * 0.80,
          ),
          Paint()..color = const Color(0xFFD8261F),
        );
        canvas.restore();
        var unoFont = w * 0.30;
        final unoWidth = _measure('Kino', unoFont);
        if (unoWidth > 0) {
          unoFont = unoFont * (w * 0.72) / unoWidth;
        }
        canvas.save();
        canvas.translate(w / 2, h / 2);
        canvas.rotate(-math.pi / 12);
        _textOutlined(
          canvas,
          'Kino',
          Offset.zero,
          unoFont,
          const Color(0xFFF2C410),
          Colors.white,
        );
        canvas.restore();
        if (material) {
          _paintMaterialFinish(canvas, w, h, w * 0.12);
        }
        break;
      case UnoCardStyle.glossy:
        canvas.drawRRect(face, Paint()..color = Colors.white);
        final inner = RRect.fromRectAndRadius(
          rect.deflate(w * 0.045),
          Radius.circular(w * 0.09),
        );
        canvas.save();
        canvas.clipRRect(inner);
        canvas.drawRRect(inner, Paint()..color = const Color(0xFF121214));
        canvas.drawRRect(
          inner,
          Paint()
            ..shader = RadialGradient(
              center: const Alignment(-0.4, -0.6),
              radius: 1.1,
              colors: [
                Colors.white.withValues(alpha: 0.28),
                Colors.white.withValues(alpha: 0.02),
                Colors.black.withValues(alpha: 0.30),
              ],
            ).createShader(rect),
        );
        canvas.restore();
        canvas.save();
        canvas.translate(w / 2, h / 2);
        canvas.rotate(-math.pi / 9);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: w * 0.72, height: h * 0.48),
          Paint()..color = const Color(0xFFC4201B),
        );
        canvas.restore();
        _paintDots(canvas, w, h, const Color(0xFF121214));
        break;
      case UnoCardStyle.minimal:
        canvas.drawRRect(face, Paint()..color = const Color(0xFF1A1A1C));
        canvas.drawRRect(
          face.deflate(w * 0.035),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.8, w * 0.012)
            ..color = Colors.white.withValues(alpha: 0.85),
        );
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w / 2, h / 2),
            width: w * 0.30,
            height: w * 0.30,
          ),
          Paint()..color = const Color(0xFFD8261F),
        );
        break;
      case UnoCardStyle.boldDark:
        canvas.drawRRect(face, Paint()..color = const Color(0xFF0E0E10));
        canvas.save();
        canvas.clipRRect(face);
        canvas.drawRect(
          Rect.fromLTWH(0, h * 0.055, w, h * 0.055),
          Paint()..color = const Color(0xFFD8261F),
        );
        canvas.restore();
        canvas.drawRRect(
          face.deflate(w * 0.012),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(0.7, w * 0.010)
            ..color = const Color(0xFFD8261F).withValues(alpha: 0.75),
        );
        final ring = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.2, w * 0.035)
          ..color = const Color(0xFFD8261F);
        canvas.drawCircle(Offset(w / 2, h / 2), w * 0.18, ring);
        break;
    }
  }

  void _paintDots(Canvas canvas, double w, double h, Color ring) {
    const dots = [
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
      Color(0xFF1478C8),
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

  // ------------------------------------------------------------- shared bits
  void _paintOval(
    Canvas canvas,
    double w,
    double h, {
    required double tilt,
    required bool filled,
    bool shadowed = false,
  }) {
    canvas.save();
    canvas.translate(w / 2, h / 2);
    canvas.rotate(tilt);
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: w * 0.82,
      height: h * 0.58,
    );
    if (shadowed) {
      canvas.drawOval(
        oval,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.18)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.03),
      );
    }
    if (filled) {
      canvas.drawOval(oval, Paint()..color = Colors.white);
    }
    canvas.restore();
  }

  void _paintCentre(Canvas canvas, double w, double h, Color ink, double scale) {
    final centre = Offset(w / 2, h / 2);
    if (value == 'draw2') {
      _paintMiniCards(canvas, centre, w * 0.20 * scale);
      return;
    }
    if (value == 'wild_draw4') {
      _paintMiniCards(canvas, centre, w * 0.17 * scale);
      return;
    }
    if (_label.isNotEmpty) {
      _text(
        canvas,
        _label,
        centre,
        w * (style == UnoCardStyle.minimal ? 0.56 : 0.44) * scale,
        ink,
      );
      return;
    }
    _paintGlyph(canvas, centre, w * 0.38 * scale, ink);
  }

  void _paintMiniCards(
    Canvas canvas,
    Offset centre,
    double cw, {
    int count = 2,
    List<Color>? colours,
  }) {
    final ch = cw * 1.4;
    final offsets = count == 4
        ? const [
            Offset(-0.62, 0.62),
            Offset(-0.20, 0.20),
            Offset(0.20, -0.20),
            Offset(0.62, -0.62),
          ]
        : const [Offset(-0.32, -0.10), Offset(0.32, 0.10)];
    for (var i = 0; i < offsets.length; i++) {
      final r = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: centre.translate(offsets[i].dx * cw, offsets[i].dy * ch),
          width: cw,
          height: ch,
        ),
        Radius.circular(cw * 0.14),
      );
      canvas.drawRRect(
        r,
        Paint()..color = colours == null ? Colors.white : colours[i % colours.length],
      );
      canvas.drawRRect(
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(0.8, cw * 0.10)
          ..color = const Color(0xFF1A1A1A),
      );
    }
  }

  void _paintCorners(
    Canvas canvas,
    double w,
    double h,
    Color ink,
    double size,
    bool shadowed, {
    bool spaced = false,
  }) {
    final corner = _label.isNotEmpty ? _label : _cornerGlyph();
    if (corner.isEmpty) return;
    final fs = w * size;
    _text(canvas, corner, Offset(w * 0.20, h * 0.135), fs, ink, spaced: spaced);
    canvas.save();
    canvas.translate(w * 0.80, h * 0.865);
    canvas.rotate(math.pi);
    _text(canvas, corner, Offset.zero, fs, ink, spaced: spaced);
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
    canvas.drawLine(
      Offset(origin.dx - size * 0.42, origin.dy),
      Offset(origin.dx + size * 0.26, origin.dy),
      paint,
    );
    final head = Path()
      ..moveTo(origin.dx + size * 0.44, origin.dy)
      ..lineTo(origin.dx + size * 0.16, origin.dy - size * 0.20)
      ..moveTo(origin.dx + size * 0.44, origin.dy)
      ..lineTo(origin.dx + size * 0.16, origin.dy + size * 0.20);
    canvas.drawPath(head, paint);
  }

  void _paintQuadrants(Canvas canvas, double r, [Offset? at]) {
    const colours = [
      Color(0xFFD8261F),
      Color(0xFFF2C410),
      Color(0xFF1E9E45),
      Color(0xFF1478C8),
    ];
    const angles = [
      math.pi / 4,
      3 * math.pi / 4,
      5 * math.pi / 4,
      7 * math.pi / 4,
    ];
    final origin = at ?? Offset.zero;
    for (var i = 0; i < 4; i++) {
      final c = origin.translate(
        math.cos(angles[i]) * r * 0.5,
        math.sin(angles[i]) * r * 0.5,
      );
      canvas.drawOval(
        Rect.fromCenter(center: c, width: r * 0.64, height: r * 0.46),
        Paint()..color = colours[i],
      );
    }
  }

  void _text(
    Canvas canvas,
    String text,
    Offset centre,
    double fontSize,
    Color ink, {
    bool spaced = false,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ink,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1,
          letterSpacing: spaced ? fontSize * 0.12 : 0,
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
  bool shouldRepaint(_StyledCardPainter old) =>
      old.style != style || old.color != color || old.value != value;
}

class UnoRealisticCardFace extends StatelessWidget {
  const UnoRealisticCardFace({
    super.key,
    required this.color,
    required this.value,
    this.width = 74,
  });

  final String color;
  final String value;
  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: width * 1.4,
      child: CustomPaint(
        painter: _StyledCardPainter(
          style: UnoCardStyle.classic,
          color: color,
          value: value,
          width: width,
          material: true,
        ),
        isComplex: true,
        willChange: false,
      ),
    );
  }
}

class UnoCardMaterialCompareScreen extends StatelessWidget {
  const UnoCardMaterialCompareScreen({super.key});

  static const List<UnoCardSample> _samples = [
    UnoCardSample('red', '7'),
    UnoCardSample('blue', 'skip'),
    UnoCardSample('wild', 'wild'),
    UnoCardSample('back', 'back'),
  ];

  Widget _row(bool material, double width) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (final sample in _samples)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: UnoStyledCard(
              style: UnoCardStyle.classic,
              color: sample.color,
              value: sample.value,
              width: width,
              material: material,
            ),
          ),
      ],
    );
  }

  Widget _label(String text) {
    return Text(
      text,
      style: TextStyle(
        color: Colors.white.withValues(alpha: 0.85),
        fontSize: 13,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.4,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0E3B2E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _label('FLAT PRINT'),
              const SizedBox(height: 10),
              _row(false, 80),
              const SizedBox(height: 40),
              _label('REALISTIC PAPER'),
              const SizedBox(height: 10),
              _row(true, 80),
              const SizedBox(height: 34),
              Text(
                'Same geometry and printed colours. Only the card stock differs.',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.65),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class UnoCardStylesPreviewScreen extends StatefulWidget {
  const UnoCardStylesPreviewScreen({super.key});

  @override
  State<UnoCardStylesPreviewScreen> createState() =>
      _UnoCardStylesPreviewScreenState();
}

class _UnoCardStylesPreviewScreenState
    extends State<UnoCardStylesPreviewScreen> {
  UnoCardStyle _style = UnoCardStyle.classic;

  @override
  Widget build(BuildContext context) {
    // KIVOO_SECFIX (S15): the compare screen is a debug tool — it can never
    // render in a release build, even if this screen is reached directly.
    if (!kReleaseMode && Uri.base.queryParameters['compare'] == '1') {
      return const UnoCardMaterialCompareScreen();
    }
    return Scaffold(
      backgroundColor: const Color(0xFF0E3B2E),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _style.letter,
                      style: const TextStyle(
                        color: Color(0xFF0E3B2E),
                        fontSize: 26,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      _style.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  for (final s in UnoCardStyle.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: GestureDetector(
                        onTap: () => setState(() => _style = s),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: s == _style
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            s.letter,
                            style: TextStyle(
                              color: s == _style
                                  ? const Color(0xFF0E3B2E)
                                  : Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Expanded(
                child: Center(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 14,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final sample in unoCardSamples)
                        UnoStyledCard(
                          style: _style,
                          color: sample.color,
                          value: sample.value,
                          width: 96,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'A classic   B glossy   C minimal   D bold dark',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.7),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
