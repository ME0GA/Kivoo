import 'package:flutter/material.dart';

/// Hand-drawn flat icons for the Tile Match board.
///
/// Every icon is drawn from primitives on a 100x100 grid: a flat fill, a
/// darker shade for depth, and a dark outline, which is the look the tiles
/// need to read as solid objects at small sizes. Nothing here is traced or
/// copied from another game; the shapes are ours.
///
/// The board still keys tiles by their symbol string, so the emoji list in
/// the engine stays the source of identity. [tileIconIndex] maps a symbol to
/// its drawing; anything unmapped falls back to the emoji itself.
const List<String> kTileIconSymbols = <String>[
  '🥕',
  '🧀',
  '🥛',
  '🍰',
  '☕',
  '🍩',
  '🍄',
  '🍅',
  '🥑',
  '🌽',
  '🍋',
  '🍓',
  '🧺',
  '🪔',
  '🧦',
  '🥩',
];

const Color _ink = Color(0xFF3A2A1C);

int tileIconIndex(String symbol) => kTileIconSymbols.indexOf(symbol);

/// A drawn icon for one board symbol.
class TileIcon extends StatelessWidget {
  const TileIcon({
    super.key,
    required this.symbol,
    required this.size,
    this.dim = false,
  });

  final String symbol;
  final double size;

  /// Draws the icon as a flat, darkened silhouette: used for tiles buried
  /// under other tiles, where the reference game still shows the shape.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final index = tileIconIndex(symbol);
    if (index < 0) {
      return SizedBox(
        width: size,
        height: size,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(symbol, style: TextStyle(fontSize: size)),
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _TileIconPainter(index, dim)),
    );
  }
}

class _TileIconPainter extends CustomPainter {
  const _TileIconPainter(this.index, this.dim);

  final int index;
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 100;
    canvas.save();
    canvas.translate(
      (size.width - size.shortestSide) / 2,
      (size.height - size.shortestSide) / 2,
    );
    canvas.scale(scale);
    _draw(canvas, index);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TileIconPainter old) =>
      old.index != index || old.dim != dim;

  // -- helpers ---------------------------------------------------------------

  static const Color _dimInk = Color(0xFF39431F);
  static const Color _dimTone = Color(0xFF4C5830);

  Paint _fill(Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  Paint _line([double width = 4]) => Paint()
    ..color = dim ? _dimInk : _ink
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;

  Color _col(Color c) =>
      dim ? Color.lerp(c, _dimTone, 0.62)! : c;

  /// Fill plus the cartoon treatment the reference tiles have: a darker
  /// shape peeking out at the bottom for depth, a soft white highlight at the
  /// top-left inside the shape, then a dark outline. Two ovals and one clip,
  /// no shaders, so a board full of icons stays cheap.
  void _shape(Canvas canvas, Path path, Color color, [double lw = 4]) {
    final b = path.getBounds();
    final base = _col(color);
    if (!dim) {
      canvas.save();
      canvas.translate(0, b.height * 0.055);
      canvas.drawPath(path, _fill(Color.lerp(base, _ink, 0.30)!));
      canvas.restore();
    }
    canvas.drawPath(path, _fill(base));
    if (!dim) {
      // Gloss band across the top third, clipped to the shape.
      canvas.save();
      canvas.clipPath(path);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(b.left, b.top, b.right, b.top + b.height * 0.30),
          Radius.circular(b.height * 0.16),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.16),
      );
      canvas.restore();
      // Shade the lower third so the shape reads as a solid object, then a
      // small specular dot near the top-left. Both stay inside the shape.
      canvas.save();
      canvas.clipPath(path);
      canvas.drawRect(
        Rect.fromLTRB(
          b.left,
          b.top + b.height * 0.62,
          b.right,
          b.bottom,
        ),
        Paint()..color = const Color(0x26000000),
      );
      canvas.drawCircle(
        Offset(b.left + b.width * 0.33, b.top + b.height * 0.22),
        b.shortestSide * 0.075,
        Paint()..color = Colors.white.withValues(alpha: 0.55),
      );
      canvas.restore();
    }
    canvas.drawPath(path, _line(lw));
  }

  static Path _roundRect(double l, double t, double r, double b, double rad) {
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(l, t, r, b),
          Radius.circular(rad),
        ),
      );
  }

  // -- the set ---------------------------------------------------------------

  void _draw(Canvas canvas, int i) {
    switch (i) {
      case 0:
        _carrot(canvas);
        break;
      case 1:
        _cheese(canvas);
        break;
      case 2:
        _bottle(canvas);
        break;
      case 3:
        _cake(canvas);
        break;
      case 4:
        _cup(canvas);
        break;
      case 5:
        _donut(canvas);
        break;
      case 6:
        _mushroom(canvas);
        break;
      case 7:
        _tomato(canvas);
        break;
      case 8:
        _avocado(canvas);
        break;
      case 9:
        _corn(canvas);
        break;
      case 10:
        _lemon(canvas);
        break;
      case 11:
        _strawberry(canvas);
        break;
      case 12:
        _basket(canvas);
        break;
      case 13:
        _lamp(canvas);
        break;
      case 14:
        _sock(canvas);
        break;
      default:
        _steak(canvas);
        break;
    }
  }

  void _carrot(Canvas canvas) {
    final body = Path()
      ..moveTo(34, 40)
      ..quadraticBezierTo(50, 32, 66, 40)
      ..quadraticBezierTo(60, 66, 50, 90)
      ..quadraticBezierTo(40, 66, 34, 40)
      ..close();
    _shape(canvas, body, const Color(0xFFF08A24));
    // ridges
    canvas.drawLine(const Offset(44, 50), const Offset(52, 56), _line(3));
    canvas.drawLine(const Offset(56, 52), const Offset(48, 60), _line(3));
    // leaves
    for (final a in <double>[-0.5, 0, 0.5]) {
      final leaf = Path()
        ..addOval(
          Rect.fromCenter(
            center: Offset(50 + a * 16, 26 + a.abs() * 6),
            width: 16,
            height: 26,
          ),
        );
      _shape(canvas, leaf, const Color(0xFF6FBF3B), 3.5);
    }
  }

  void _cheese(Canvas canvas) {
    final wedge = Path()
      ..moveTo(20, 72)
      ..lineTo(22, 46)
      ..lineTo(78, 30)
      ..lineTo(80, 70)
      ..close();
    _shape(canvas, wedge, const Color(0xFFF7C948));
    for (final c in <Offset>[
      const Offset(40, 58),
      const Offset(60, 50),
      const Offset(52, 66),
      const Offset(68, 62),
    ]) {
      canvas.drawCircle(c, 6, _fill(const Color(0xFFE0A62E)));
    }
  }

  void _bottle(Canvas canvas) {
    final body = _roundRect(34, 30, 66, 84, 12);
    _shape(canvas, body, const Color(0xFFEAF5FF));
    // milk
    final milk = _roundRect(38, 54, 62, 80, 9);
    canvas.drawPath(milk, _fill(const Color(0xFFFFFFFF)));
    // cap
    final cap = _roundRect(40, 18, 60, 32, 6);
    _shape(canvas, cap, const Color(0xFFC9743C), 3.5);
    canvas.drawLine(const Offset(34, 54), const Offset(66, 54), _line(3));
  }

  void _cake(Canvas canvas) {
    final slice = Path()
      ..moveTo(24, 74)
      ..lineTo(76, 74)
      ..lineTo(50, 34)
      ..close();
    _shape(canvas, slice, const Color(0xFFF6D08A));
    final icing = Path()
      ..moveTo(34, 62)
      ..lineTo(66, 62)
      ..lineTo(60, 50)
      ..lineTo(40, 50)
      ..close();
    canvas.drawPath(icing, _fill(const Color(0xFFF06C8B)));
    canvas.drawCircle(const Offset(50, 30), 7, _fill(const Color(0xFFE23B4E)));
    canvas.drawCircle(const Offset(50, 30), 7, _line(3));
  }

  void _cup(Canvas canvas) {
    final mug = _roundRect(26, 40, 64, 78, 10);
    _shape(canvas, mug, const Color(0xFFE4573D));
    final handle = Path()
      ..addOval(Rect.fromCircle(center: const Offset(70, 56), radius: 12));
    canvas.drawPath(handle, _line(7));
    final coffee = _roundRect(32, 46, 58, 58, 5);
    canvas.drawPath(coffee, _fill(const Color(0xFF6B3B22)));
    // steam
    for (final x in <double>[38, 50, 60]) {
      final steam = Path()
        ..moveTo(x, 34)
        ..quadraticBezierTo(x + 6, 26, x, 18);
      canvas.drawPath(steam, _line(3.5));
    }
  }

  void _donut(Canvas canvas) {
    canvas.drawCircle(const Offset(50, 52), 30, _fill(const Color(0xFFD79A5B)));
    canvas.drawCircle(const Offset(50, 52), 30, _line(4));
    canvas.drawCircle(const Offset(50, 52), 21, _fill(const Color(0xFFF07FA6)));
    canvas.drawCircle(const Offset(50, 52), 10, _fill(const Color(0xFFFFFFFF)));
    canvas.drawCircle(const Offset(50, 52), 10, _line(4));
    for (final s in <Offset>[
      const Offset(36, 40),
      const Offset(62, 44),
      const Offset(44, 64),
      const Offset(60, 62),
    ]) {
      canvas.drawCircle(s, 3.2, _fill(const Color(0xFF6FBF3B)));
    }
  }

  void _mushroom(Canvas canvas) {
    final stem = _roundRect(42, 52, 58, 82, 8);
    _shape(canvas, stem, const Color(0xFFF4E3C8));
    final cap = Path()
      ..moveTo(22, 52)
      ..quadraticBezierTo(50, 14, 78, 52)
      ..close();
    _shape(canvas, cap, const Color(0xFFE4573D));
    canvas.drawCircle(const Offset(38, 42), 5, _fill(const Color(0xFFFFF6E8)));
    canvas.drawCircle(const Offset(58, 36), 6, _fill(const Color(0xFFFFF6E8)));
  }

  void _tomato(Canvas canvas) {
    canvas.drawCircle(const Offset(50, 56), 28, _fill(const Color(0xFFE23B3B)));
    canvas.drawCircle(const Offset(50, 56), 28, _line(4));
    final leaf = Path()
      ..moveTo(50, 30)
      ..lineTo(62, 24)
      ..lineTo(58, 34)
      ..lineTo(70, 34)
      ..lineTo(56, 40)
      ..close();
    canvas.drawPath(leaf, _fill(const Color(0xFF5FA83A)));
    canvas.drawPath(leaf, _line(3));
  }

  void _avocado(Canvas canvas) {
    final body = Path()
      ..moveTo(50, 18)
      ..quadraticBezierTo(74, 30, 72, 56)
      ..quadraticBezierTo(70, 84, 50, 84)
      ..quadraticBezierTo(30, 84, 28, 56)
      ..quadraticBezierTo(26, 30, 50, 18)
      ..close();
    _shape(canvas, body, const Color(0xFF7CC242));
    final flesh = Path()
      ..moveTo(50, 28)
      ..quadraticBezierTo(66, 38, 65, 56)
      ..quadraticBezierTo(63, 76, 50, 76)
      ..quadraticBezierTo(37, 76, 35, 56)
      ..quadraticBezierTo(34, 38, 50, 28)
      ..close();
    canvas.drawPath(flesh, _fill(const Color(0xFFD9E86B)));
    canvas.drawCircle(const Offset(50, 58), 12, _fill(const Color(0xFF8C5A2B)));
    canvas.drawCircle(const Offset(50, 58), 12, _line(3.5));
  }

  void _corn(Canvas canvas) {
    final cob = Path()
      ..addOval(Rect.fromCenter(center: const Offset(50, 52), width: 36, height: 64));
    _shape(canvas, cob, const Color(0xFFF7C948));
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 3; c++) {
        canvas.drawCircle(
          Offset(40.0 + c * 10, 34.0 + r * 12),
          3,
          _fill(const Color(0xFFE0A62E)),
        );
      }
    }
    final huskL = Path()
      ..moveTo(34, 28)
      ..quadraticBezierTo(20, 52, 34, 80)
      ..quadraticBezierTo(42, 54, 34, 28)
      ..close();
    _shape(canvas, huskL, const Color(0xFF6FBF3B));
    final huskR = Path()
      ..moveTo(66, 28)
      ..quadraticBezierTo(80, 52, 66, 80)
      ..quadraticBezierTo(58, 54, 66, 28)
      ..close();
    _shape(canvas, huskR, const Color(0xFF6FBF3B));
  }

  void _lemon(Canvas canvas) {
    final body = Path()
      ..addOval(Rect.fromCenter(center: const Offset(50, 52), width: 62, height: 48));
    _shape(canvas, body, const Color(0xFFF7D64A));
    canvas.drawCircle(const Offset(50, 52), 4, _fill(const Color(0xFFE8B93A)));
    final tipL = Path()
      ..moveTo(20, 46)
      ..lineTo(12, 40)
      ..lineTo(20, 58)
      ..close();
    canvas.drawPath(tipL, _fill(const Color(0xFFF7D64A)));
    canvas.drawPath(tipL, _line(3));
  }

  void _strawberry(Canvas canvas) {
    final body = Path()
      ..moveTo(50, 86)
      ..quadraticBezierTo(18, 56, 26, 38)
      ..quadraticBezierTo(50, 20, 74, 38)
      ..quadraticBezierTo(82, 56, 50, 86)
      ..close();
    _shape(canvas, body, const Color(0xFFE23B4E));
    for (final s in <Offset>[
      const Offset(42, 46),
      const Offset(56, 48),
      const Offset(48, 60),
      const Offset(38, 58),
      const Offset(60, 62),
    ]) {
      canvas.drawCircle(s, 2.6, _fill(const Color(0xFFFFF3D6)));
    }
    final crown = Path()
      ..moveTo(34, 32)
      ..lineTo(66, 32)
      ..lineTo(50, 24)
      ..close();
    canvas.drawPath(crown, _fill(const Color(0xFF5FA83A)));
  }

  void _basket(Canvas canvas) {
    final body = Path()
      ..moveTo(22, 48)
      ..lineTo(78, 48)
      ..lineTo(70, 82)
      ..lineTo(30, 82)
      ..close();
    _shape(canvas, body, const Color(0xFFC98A4B));
    for (var x = 32.0; x <= 68; x += 12) {
      canvas.drawLine(Offset(x, 50), Offset(x, 80), _line(3));
    }
    final handle = Path()
      ..moveTo(30, 48)
      ..quadraticBezierTo(50, 18, 70, 48);
    canvas.drawPath(handle, _line(6));
  }

  void _lamp(Canvas canvas) {
    final pot = Path()
      ..moveTo(28, 56)
      ..lineTo(72, 56)
      ..lineTo(64, 84)
      ..lineTo(36, 84)
      ..close();
    _shape(canvas, pot, const Color(0xFFC9743C));
    final flame = Path()
      ..moveTo(50, 18)
      ..quadraticBezierTo(64, 34, 50, 48)
      ..quadraticBezierTo(36, 34, 50, 18)
      ..close();
    canvas.drawPath(flame, _fill(const Color(0xFFF7B733)));
    canvas.drawPath(flame, _line(3));
    canvas.drawCircle(const Offset(50, 40), 5, _fill(const Color(0xFFFFF1B8)));
  }

  void _sock(Canvas canvas) {
    final sock = Path()
      ..moveTo(38, 20)
      ..lineTo(62, 20)
      ..lineTo(62, 60)
      ..quadraticBezierTo(78, 60, 78, 74)
      ..quadraticBezierTo(78, 84, 64, 84)
      ..quadraticBezierTo(38, 84, 38, 66)
      ..close();
    _shape(canvas, sock, const Color(0xFF6FA8DC));
    final cuff = _roundRect(34, 14, 66, 28, 6);
    canvas.drawPath(cuff, _fill(const Color(0xFF4C86B8)));
    canvas.drawPath(cuff, _line(3.5));
  }

  void _steak(Canvas canvas) {
    final body = Path()
      ..moveTo(24, 62)
      ..quadraticBezierTo(20, 32, 50, 28)
      ..quadraticBezierTo(82, 24, 80, 52)
      ..quadraticBezierTo(78, 78, 48, 80)
      ..quadraticBezierTo(26, 80, 24, 62)
      ..close();
    _shape(canvas, body, const Color(0xFFC0623A));
    final fat = Path()
      ..moveTo(36, 46)
      ..quadraticBezierTo(54, 38, 68, 48)
      ..quadraticBezierTo(54, 56, 36, 46)
      ..close();
    canvas.drawPath(fat, _fill(const Color(0xFFF3D9C0)));
    final bone = _roundRect(60, 66, 82, 74, 4);
    canvas.drawPath(bone, _fill(const Color(0xFFF7F0E2)));
    canvas.drawPath(bone, _line(3));
  }
}

/// Small helper so the board can ask for an icon size without importing the
/// painter details.
double iconSizeForTile(double cell) => cell * 0.60;

/// Rotates a symbol list so the drawn set and the engine pool stay aligned.
String symbolForIconIndex(int index) =>
    kTileIconSymbols[index % kTileIconSymbols.length];

/// Number of drawn icons in the set.
int get tileIconCount => kTileIconSymbols.length;
