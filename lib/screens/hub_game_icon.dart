import 'package:flutter/material.dart';

import '../ghamza/ghamza_theme.dart';

/// The hub's one icon system (2026-12-07).
///
/// Mega's rule: every game in the hub wears the same mark as غمزة — a
/// near-black glossy tile, one magenta-to-purple gradient as the only light,
/// cyan kept to a rim, red only where it carries state. No per-game palettes.
///
/// Each game is a vector emblem rather than a bitmap so the whole set stays on
/// one grid and one gradient, and so a colour change is an edit in
/// [GhamzaColors] and nowhere else.
enum HubGameMark {
  ghamza,
  chess,
  ludo,
  uno,
  tileMatch,
  racing,
  caseFile,
  domino,
  jackaroo,
  tarneeb,
  backgammon,
  pool,
}

/// The tile itself: a rounded near-black square with the game's emblem.
class HubGameIcon extends StatelessWidget {
  const HubGameIcon({
    super.key,
    required this.mark,
    this.size = 54,
    this.radiusFactor = 0.30,
  });

  final HubGameMark mark;
  final double size;
  final double radiusFactor;

  @override
  Widget build(BuildContext context) {
    // غمزة is not drawn here: the hub wears the game's own character so the
    // emblem and the game can never drift apart.
    if (mark == HubGameMark.ghamza) {
      return SizedBox(
        width: size,
        height: size,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: _HubGameIconPainter(
                  mark: mark,
                  radiusFactor: radiusFactor,
                ),
              ),
            ),
            Center(
              child: Padding(
                padding: EdgeInsets.only(top: size * 0.06),
                child: GhamzaCharacter(
                  color: GhamzaColors.accentMid,
                  size: size * 0.52,
                  onDark: true,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _HubGameIconPainter(mark: mark, radiusFactor: radiusFactor),
      ),
    );
  }
}

class _HubGameIconPainter extends CustomPainter {
  _HubGameIconPainter({required this.mark, required this.radiusFactor});

  final HubGameMark mark;
  final double radiusFactor;

  static const Color _ink = Color(0xFF05040A);

  @override
  void paint(Canvas canvas, Size size) {
    final double s = size.shortestSide;
    final Rect rect = Rect.fromLTWH(0, 0, s, s);
    final RRect tile = RRect.fromRectAndRadius(
      rect,
      Radius.circular(s * radiusFactor),
    );

    // The tile: near-black, a hair lighter at the top so it reads as glass.
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF201A33), Color(0xFF09070F)],
        ).createShader(rect),
    );

    // A soft sheen across the top third.
    canvas.save();
    canvas.clipRRect(tile);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, s, s * 0.46),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, s, s * 0.46)),
    );
    canvas.restore();

    // The rim: cyan, thin, never a fill.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(s * 0.012),
        Radius.circular(s * radiusFactor),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.018
        ..color = GhamzaColors.accentGlow.withValues(alpha: 0.24),
    );

    // The emblem sits on an inner square so every mark keeps the same optical
    // weight whatever its shape.
    final double inset = s * 0.15;
    final Rect inner = Rect.fromLTWH(inset, inset, s - inset * 2, s - inset * 2);
    canvas.save();
    canvas.translate(inner.left, inner.top);
    _drawMark(canvas, inner.width);
    canvas.restore();
  }

  /// Draws [mark] inside a unit square of side [u], with (0,0) at its
  /// top-left. All geometry below is expressed as fractions of [u].
  void _drawMark(Canvas canvas, double u) {
    // One light: bright magenta at the top-left falling to deep violet. The
    // extra bright head is what makes the shape read as glossed metal.
    final Paint fill = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: <Color>[
          Color(0xFFF472F2),
          GhamzaColors.accentStart,
          GhamzaColors.accentMid,
          GhamzaColors.accentEnd,
        ],
        stops: <double>[0.0, 0.22, 0.62, 1.0],
      ).createShader(Rect.fromLTWH(0, 0, u, u));
    final Paint dark = Paint()..color = _ink;
    final Paint edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.035
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = GhamzaColors.accentGlow.withValues(alpha: 0.75);
    final Paint gloss = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = u * 0.026
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.40);

    switch (mark) {
      case HubGameMark.ghamza:
        // Painted by HubGameIcon with the game's own character widget.
        break;
      case HubGameMark.chess:
        _knight(canvas, u, fill, dark, gloss);
      case HubGameMark.ludo:
        _ludo(canvas, u, fill, dark);
      case HubGameMark.uno:
        _uno(canvas, u, fill, dark, edge);
      case HubGameMark.tileMatch:
        _tiles(canvas, u, fill, dark);
      case HubGameMark.racing:
        _flag(canvas, u, fill, dark);
      case HubGameMark.caseFile:
        _folder(canvas, u, fill, dark, edge);
      case HubGameMark.domino:
        _domino(canvas, u, fill, dark);
      case HubGameMark.jackaroo:
        _jackaroo(canvas, u, fill, dark, edge);
      case HubGameMark.tarneeb:
        _tarneeb(canvas, u, fill, dark);
      case HubGameMark.backgammon:
        _backgammon(canvas, u, fill, dark);
      case HubGameMark.pool:
        _pool(canvas, u, fill, dark);
    }
  }

  // ------------------------------------------------------------------ marks

  /// Chess: the knight's head in profile, muzzle to the right.
  void _knight(Canvas canvas, double u, Paint fill, Paint dark, Paint gloss) {
    final Path p = Path()
      ..moveTo(u * 0.16, u * 0.92)
      ..lineTo(u * 0.24, u * 0.70)
      ..cubicTo(u * 0.28, u * 0.54, u * 0.36, u * 0.44, u * 0.46, u * 0.36)
      ..lineTo(u * 0.40, u * 0.14)
      ..cubicTo(u * 0.46, u * 0.20, u * 0.52, u * 0.24, u * 0.56, u * 0.28)
      ..cubicTo(u * 0.68, u * 0.30, u * 0.78, u * 0.36, u * 0.84, u * 0.44)
      ..cubicTo(u * 0.90, u * 0.50, u * 0.88, u * 0.56, u * 0.78, u * 0.58)
      ..cubicTo(u * 0.70, u * 0.60, u * 0.66, u * 0.66, u * 0.64, u * 0.76)
      ..lineTo(u * 0.62, u * 0.92)
      ..close();
    canvas.drawPath(p, fill);
    // Base.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.12, u * 0.92, u * 0.56, u * 0.08),
        Radius.circular(u * 0.03),
      ),
      fill,
    );
    // Nostril and eye.
    canvas.drawCircle(Offset(u * 0.80, u * 0.47), u * 0.028, dark);
    canvas.drawCircle(Offset(u * 0.60, u * 0.38), u * 0.034, dark);
    // A glint along the muzzle.
    canvas.drawPath(
      Path()
        ..moveTo(u * 0.66, u * 0.34)
        ..cubicTo(u * 0.74, u * 0.34, u * 0.80, u * 0.38, u * 0.83, u * 0.43),
      gloss,
    );
  }

  /// Ludo: the board and its cross of paths.
  void _ludo(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.02, u * 0.02, u * 0.96, u * 0.96),
        Radius.circular(u * 0.18),
      ),
      Paint()..color = const Color(0xFF1A1426),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.02, u * 0.02, u * 0.96, u * 0.96),
        Radius.circular(u * 0.18),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.03
        ..color = GhamzaColors.accentGlow.withValues(alpha: 0.55),
    );
    // The cross of paths.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.38, u * 0.06, u * 0.24, u * 0.88),
        Radius.circular(u * 0.05),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.06, u * 0.38, u * 0.88, u * 0.24),
        Radius.circular(u * 0.05),
      ),
      fill,
    );
    // The four yards.
    for (final List<double> at in <List<double>>[
      <double>[0.10, 0.10],
      <double>[0.62, 0.10],
      <double>[0.10, 0.62],
      <double>[0.62, 0.62],
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(at[0], at[1], u * 0.28, u * 0.28),
          Radius.circular(u * 0.06),
        ),
        Paint()..color = const Color(0xFF0B0812),
      );
      canvas.drawCircle(
        Offset(u * (at[0] + 0.14), u * (at[1] + 0.14)),
        u * 0.06,
        fill,
      );
    }
    canvas.drawCircle(Offset(u * 0.5, u * 0.5), u * 0.075, Paint()..color = const Color(0xFF0B0812));
    canvas.drawCircle(Offset(u * 0.5, u * 0.5), u * 0.075, fill);
  }

  /// UNO: three cards fanned, the front one face up.
  void _uno(Canvas canvas, double u, Paint fill, Paint dark, Paint edge) {
    // Back cards first, then the face-up one on top.
    for (final List<double> at in <List<double>>[
      <double>[-0.22, -0.34],
      <double>[0.22, 0.34],
    ]) {
      canvas.save();
      canvas.translate(u * (0.5 + at[0]), u * 0.5);
      canvas.rotate(at[1]);
      final RRect card = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: u * 0.44, height: u * 0.66),
        Radius.circular(u * 0.07),
      );
      canvas.drawRRect(card, Paint()..color = const Color(0xFF1A1426));
      canvas.drawRRect(card, edge);
      canvas.restore();
    }
    final RRect front = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset(u * 0.5, u * 0.5), width: u * 0.46, height: u * 0.70),
      Radius.circular(u * 0.07),
    );
    canvas.drawRRect(front, fill);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(u * 0.5, u * 0.5), width: u * 0.26, height: u * 0.17),
      dark,
    );
  }

  /// Tile Match: a 2x2 of glossy tiles, one lifted off the grid.
  void _tiles(Canvas canvas, double u, Paint fill, Paint dark) {
    const double cell = 0.40;
    for (final List<double> at in <List<double>>[
      <double>[0.06, 0.06],
      <double>[0.54, 0.06],
      <double>[0.06, 0.54],
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(u * at[0], u * at[1], u * cell, u * cell),
          Radius.circular(u * 0.08),
        ),
        fill,
      );
    }
    canvas.save();
    canvas.translate(u * (0.54 + cell / 2), u * (0.54 + cell / 2));
    canvas.rotate(0.22);
    final RRect lifted = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: u * cell, height: u * cell),
      Radius.circular(u * 0.08),
    );
    canvas.drawRRect(
      lifted.shift(Offset(u * 0.02, u * 0.05)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.65)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, u * 0.06),
    );
    canvas.drawRRect(lifted, fill);
    canvas.drawRRect(
      lifted,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = u * 0.025
        ..color = dark.color,
    );
    canvas.restore();
  }

  /// Racing: the chequered flag on its pole.
  void _flag(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawLine(
      Offset(u * 0.16, u * 0.06),
      Offset(u * 0.16, u * 0.96),
      Paint()
        ..strokeWidth = u * 0.09
        ..strokeCap = StrokeCap.round
        ..shader = fill.shader,
    );
    final double x0 = u * 0.22;
    final double y0 = u * 0.10;
    final double w = u * 0.72;
    final double h = u * 0.50;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x0, y0, w, h),
        Radius.circular(u * 0.05),
      ),
      fill,
    );
    final double cw = w / 3;
    final double ch = h / 2;
    for (int r = 0; r < 2; r++) {
      for (int c = 0; c < 3; c++) {
        if ((r + c).isEven) continue;
        canvas.drawRect(Rect.fromLTWH(x0 + c * cw, y0 + r * ch, cw, ch), dark);
      }
    }
  }

  /// Case File: a folder with the lens over it.
  void _folder(Canvas canvas, double u, Paint fill, Paint dark, Paint edge) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.04, u * 0.18, u * 0.44, u * 0.16),
        Radius.circular(u * 0.05),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.04, u * 0.28, u * 0.92, u * 0.60),
        Radius.circular(u * 0.10),
      ),
      fill,
    );
    final Offset lens = Offset(u * 0.58, u * 0.56);
    canvas.drawCircle(lens, u * 0.22, dark);
    canvas.drawCircle(lens, u * 0.22, edge);
    canvas.drawLine(
      lens.translate(u * 0.17, u * 0.17),
      lens.translate(u * 0.32, u * 0.32),
      Paint()
        ..strokeWidth = u * 0.09
        ..strokeCap = StrokeCap.round
        ..color = GhamzaColors.accentGlow,
    );
  }

  /// Domino: one tile, two halves, pips cut out.
  void _domino(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.16, u * 0.04, u * 0.68, u * 0.92),
        Radius.circular(u * 0.11),
      ),
      fill,
    );
    canvas.drawLine(
      Offset(u * 0.21, u * 0.50),
      Offset(u * 0.79, u * 0.50),
      Paint()
        ..strokeWidth = u * 0.04
        ..color = dark.color,
    );
    for (final Offset p in <Offset>[
      Offset(0.34, 0.20),
      Offset(0.66, 0.20),
      Offset(0.50, 0.35),
      Offset(0.34, 0.65),
      Offset(0.66, 0.65),
      Offset(0.50, 0.80),
    ]) {
      canvas.drawCircle(Offset(u * p.dx, u * p.dy), u * 0.058, dark);
    }
  }

  /// Jackaroo: a card and its marbles.
  void _jackaroo(Canvas canvas, double u, Paint fill, Paint dark, Paint edge) {
    canvas.save();
    canvas.translate(u * 0.32, u * 0.36);
    canvas.rotate(-0.26);
    final RRect card = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: u * 0.44, height: u * 0.64),
      Radius.circular(u * 0.07),
    );
    canvas.drawRRect(card, Paint()..color = const Color(0xFF1A1426));
    canvas.drawRRect(card, edge);
    canvas.drawCircle(
      Offset.zero,
      u * 0.08,
      Paint()..color = GhamzaColors.accentMid.withValues(alpha: 0.55),
    );
    canvas.restore();

    for (final List<double> at in <List<double>>[
      <double>[0.70, 0.48],
      <double>[0.60, 0.80],
    ]) {
      final Offset c = Offset(u * at[0], u * at[1]);
      canvas.drawCircle(c, u * 0.19, fill);
      canvas.drawCircle(
        c.translate(-u * 0.06, -u * 0.07),
        u * 0.055,
        Paint()..color = Colors.white.withValues(alpha: 0.55),
      );
      canvas.drawCircle(
        c,
        u * 0.19,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = u * 0.02
          ..color = dark.color.withValues(alpha: 0.55),
      );
    }
  }

  /// Tarneeb: the card and its suit.
  void _tarneeb(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(u * 0.20, u * 0.03, u * 0.60, u * 0.94),
        Radius.circular(u * 0.10),
      ),
      fill,
    );
    final Path spade = Path()
      ..moveTo(u * 0.50, u * 0.22)
      ..cubicTo(u * 0.34, u * 0.38, u * 0.28, u * 0.46, u * 0.33, u * 0.56)
      ..cubicTo(u * 0.37, u * 0.64, u * 0.45, u * 0.62, u * 0.47, u * 0.57)
      ..lineTo(u * 0.43, u * 0.74)
      ..lineTo(u * 0.57, u * 0.74)
      ..lineTo(u * 0.53, u * 0.57)
      ..cubicTo(u * 0.55, u * 0.62, u * 0.63, u * 0.64, u * 0.67, u * 0.56)
      ..cubicTo(u * 0.72, u * 0.46, u * 0.66, u * 0.38, u * 0.50, u * 0.22)
      ..close();
    canvas.drawPath(spade, dark);
  }

  /// Backgammon: two dice over the board's point.
  void _backgammon(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawPath(
      Path()
        ..moveTo(u * 0.06, u * 0.98)
        ..lineTo(u * 0.50, u * 0.58)
        ..lineTo(u * 0.94, u * 0.98)
        ..close(),
      Paint()..color = GhamzaColors.accentMid.withValues(alpha: 0.30),
    );
    void die(double x, double y, double size, List<Offset> pips) {
      final RRect d = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, size, size),
        Radius.circular(u * 0.06),
      );
      canvas.drawRRect(d, fill);
      for (final Offset p in pips) {
        canvas.drawCircle(
          Offset(x + size * p.dx, y + size * p.dy),
          size * 0.115,
          dark,
        );
      }
    }

    die(u * 0.06, u * 0.06, u * 0.42, <Offset>[
      const Offset(0.30, 0.30),
      const Offset(0.70, 0.70),
    ]);
    die(u * 0.52, u * 0.22, u * 0.38, <Offset>[
      const Offset(0.28, 0.28),
      const Offset(0.72, 0.28),
      const Offset(0.28, 0.72),
      const Offset(0.72, 0.72),
    ]);
  }

  /// 8 Ball Pool: the eight ball and the cue.
  void _pool(Canvas canvas, double u, Paint fill, Paint dark) {
    canvas.drawLine(
      Offset(u * 0.96, u * 0.04),
      Offset(u * 0.58, u * 0.52),
      Paint()
        ..strokeWidth = u * 0.075
        ..strokeCap = StrokeCap.round
        ..shader = fill.shader,
    );
    final Offset ball = Offset(u * 0.36, u * 0.64);
    canvas.drawCircle(ball, u * 0.32, fill);
    canvas.drawCircle(ball, u * 0.22, dark);
    final TextPainter tp = TextPainter(
      text: const TextSpan(
        text: '8',
        style: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 10,
          height: 1,
          fontWeight: FontWeight.w900,
          color: Color(0xFFF6F3FB),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final double scale = (u * 0.34) / tp.height;
    canvas.save();
    canvas.translate(
      ball.dx - tp.width * scale / 2,
      ball.dy - tp.height * scale / 2,
    );
    canvas.scale(scale);
    tp.paint(canvas, Offset.zero);
    canvas.restore();
    canvas.drawCircle(
      ball.translate(-u * 0.11, -u * 0.12),
      u * 0.06,
      Paint()..color = Colors.white.withValues(alpha: 0.50),
    );
  }

  @override
  bool shouldRepaint(_HubGameIconPainter old) =>
      old.mark != mark || old.radiusFactor != radiusFactor;
}
