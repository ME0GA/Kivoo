import 'package:flutter/material.dart';

/// Tile Match icon art: our own flat vector set.
///
/// Sixteen fruit and vegetable icons drawn with a CustomPainter from plain
/// shapes: bold flat fills with one dark outline, silhouettes and colours kept
/// far apart so they still read at tile size. No third-party art. Each icon is a list
/// of shapes in a 0..1 box, so one painter covers every size the game needs
/// and nothing decodes per frame.
const List<String> kTileIconSymbols = <String>[
  '🍎',
  '🍌',
  '🍇',
  '🍓',
  '🍉',
  '🍋',
  '🍊',
  '🍒',
  '🍐',
  '🥕',
  '🍅',
  '🍆',
  '🥦',
  '🌽',
  '🍄',
  '🫑',
];

/// Icon ink: the dark outline every shape is stroked with.
const Color _ink = Color(0xFF161121);
const Color _orange = Color(0xFFF28C36);
const Color _yellow = Color(0xFFF7C74A);
const Color _red = Color(0xFFE0544E);
const Color _green = Color(0xFF60AA56);
const Color _dgreen = Color(0xFF3A7C48);
const Color _brown = Color(0xFF9C6A44);
const Color _cream = Color(0xFFF6F1E5);
const Color _pink = Color(0xFFF096AC);
const Color _blue = Color(0xFF5C98DE);
const Color _purple = Color(0xFF9260C4);
const Color _dpurple = Color(0xFF684098);
const Color _lime = Color(0xFFA8CE68);
const Color _white = Color(0xFFFAF8F2);

/// One primitive in a 0..1 icon box.
class _Shape {
  const _Shape.poly(this.pts, this.color)
      : kind = 0,
        a = 0,
        b = 0,
        c = 0,
        d = 0,
        rad = 0;

  const _Shape.circle(double cx, double cy, double r, this.color)
      : kind = 1,
        pts = const <double>[],
        a = cx,
        b = cy,
        c = r,
        d = 0,
        rad = 0;

  const _Shape.ellipse(double cx, double cy, double rx, double ry, this.color)
      : kind = 2,
        pts = const <double>[],
        a = cx,
        b = cy,
        c = rx,
        d = ry,
        rad = 0;

  const _Shape.rect(
      double x, double y, double w, double h, double radius, this.color)
      : kind = 3,
        pts = const <double>[],
        a = x,
        b = y,
        c = w,
        d = h,
        rad = radius;

  final int kind;
  final List<double> pts;
  final Color color;
  final double a;
  final double b;
  final double c;
  final double d;
  final double rad;

  Path path(double k) {
    final Path p = Path();
    if (kind == 0) {
      p.moveTo(pts[0] * k, pts[1] * k);
      for (int i = 2; i + 1 < pts.length; i += 2) {
        p.lineTo(pts[i] * k, pts[i + 1] * k);
      }
      p.close();
    } else if (kind == 1) {
      p.addOval(Rect.fromCircle(center: Offset(a * k, b * k), radius: c * k));
    } else if (kind == 2) {
      p.addOval(Rect.fromCenter(
          center: Offset(a * k, b * k), width: c * 2 * k, height: d * 2 * k));
    } else {
      p.addRRect(RRect.fromRectAndRadius(
          Rect.fromLTWH(a * k, b * k, c * k, d * k), Radius.circular(rad * k)));
    }
    return p;
  }
}

/// Every icon, keyed by the symbol the engine deals.
const Map<String, List<_Shape>> kTileIconShapes = <String, List<_Shape>>{
  '🍎': <_Shape>[
    _Shape.circle(0.5, 0.58, 0.36, _red),
    _Shape.poly(<double>[0.5, 0.24, 0.52, 0.06, 0.6, 0.1, 0.56, 0.26], _brown),
    _Shape.poly(<double>[0.56, 0.24, 0.8, 0.16, 0.78, 0.34], _green),
  ],
  '🍌': <_Shape>[
    _Shape.poly(<double>[0.12, 0.2, 0.3, 0.22, 0.52, 0.34, 0.72, 0.5, 0.88, 0.66, 0.84, 0.82, 0.66, 0.72, 0.46, 0.56, 0.26, 0.42, 0.1, 0.34], _yellow),
  ],
  '🍇': <_Shape>[
    _Shape.circle(0.36, 0.34, 0.11, _purple),
    _Shape.circle(0.6, 0.34, 0.11, _purple),
    _Shape.circle(0.48, 0.5, 0.11, _purple),
    _Shape.circle(0.72, 0.5, 0.11, _purple),
    _Shape.circle(0.36, 0.6, 0.11, _purple),
    _Shape.circle(0.6, 0.66, 0.11, _purple),
    _Shape.circle(0.48, 0.78, 0.11, _purple),
    _Shape.poly(<double>[0.48, 0.22, 0.52, 0.06, 0.58, 0.1, 0.54, 0.24], _dgreen),
  ],
  '🍓': <_Shape>[
    _Shape.poly(<double>[0.5, 0.94, 0.14, 0.44, 0.26, 0.22, 0.74, 0.22, 0.86, 0.44], _red),
    _Shape.poly(<double>[0.5, 0.24, 0.28, 0.08, 0.46, 0.18, 0.5, 0.04, 0.54, 0.18, 0.72, 0.08], _green),
    _Shape.circle(0.38, 0.46, 0.032, _cream),
    _Shape.circle(0.58, 0.44, 0.032, _cream),
    _Shape.circle(0.48, 0.62, 0.032, _cream),
    _Shape.circle(0.64, 0.66, 0.032, _cream),
  ],
  '🍉': <_Shape>[
    _Shape.poly(<double>[0.08, 0.36, 0.92, 0.36, 0.82, 0.68, 0.5, 0.94, 0.18, 0.68], _green),
    _Shape.poly(<double>[0.17, 0.44, 0.83, 0.44, 0.74, 0.68, 0.5, 0.87, 0.26, 0.68], _red),
    _Shape.circle(0.4, 0.6, 0.035, _ink),
    _Shape.circle(0.6, 0.6, 0.035, _ink),
    _Shape.circle(0.5, 0.74, 0.035, _ink),
  ],
  '🍋': <_Shape>[
    _Shape.ellipse(0.5, 0.52, 0.36, 0.26, _yellow),
    _Shape.poly(<double>[0.14, 0.46, 0.04, 0.36, 0.16, 0.42], _yellow),
    _Shape.poly(<double>[0.86, 0.58, 0.96, 0.68, 0.84, 0.62], _yellow),
  ],
  '🍊': <_Shape>[
    _Shape.circle(0.4, 0.58, 0.3, _orange),
    _Shape.poly(<double>[0.7, 0.34, 0.94, 0.5, 0.72, 0.66], _orange),
    _Shape.poly(<double>[0.74, 0.4, 0.88, 0.5, 0.75, 0.58], _yellow),
    _Shape.poly(<double>[0.4, 0.28, 0.46, 0.1, 0.56, 0.14, 0.46, 0.3], _dgreen),
  ],
  '🍒': <_Shape>[
    _Shape.circle(0.32, 0.7, 0.2, _red),
    _Shape.circle(0.7, 0.62, 0.18, _red),
    _Shape.poly(<double>[0.32, 0.5, 0.46, 0.16, 0.52, 0.18, 0.38, 0.52], _dgreen),
    _Shape.poly(<double>[0.7, 0.44, 0.52, 0.16, 0.58, 0.14, 0.74, 0.42], _dgreen),
  ],
  '🍐': <_Shape>[
    _Shape.poly(<double>[0.46, 0.2, 0.56, 0.2, 0.6, 0.36, 0.74, 0.54, 0.78, 0.72, 0.62, 0.9, 0.38, 0.9, 0.22, 0.72, 0.26, 0.54, 0.4, 0.36], _green),
    _Shape.poly(<double>[0.5, 0.2, 0.52, 0.04, 0.6, 0.06, 0.56, 0.22], _brown),
    _Shape.poly(<double>[0.56, 0.14, 0.74, 0.04, 0.84, 0.1, 0.66, 0.2], _lime),
  ],
  '🥕': <_Shape>[
    _Shape.poly(<double>[0.38, 0.3, 0.62, 0.3, 0.58, 0.6, 0.5, 0.94, 0.42, 0.6], _orange),
    _Shape.poly(<double>[0.38, 0.3, 0.22, 0.06, 0.44, 0.18], _green),
    _Shape.poly(<double>[0.62, 0.3, 0.78, 0.06, 0.56, 0.18], _green),
  ],
  '🍅': <_Shape>[
    _Shape.ellipse(0.5, 0.62, 0.37, 0.3, _red),
    _Shape.poly(<double>[0.5, 0.34, 0.32, 0.18, 0.44, 0.28, 0.5, 0.12, 0.56, 0.28, 0.68, 0.18], _green),
  ],
  '🍆': <_Shape>[
    _Shape.poly(<double>[0.62, 0.24, 0.76, 0.3, 0.8, 0.48, 0.72, 0.7, 0.54, 0.9, 0.34, 0.94, 0.24, 0.78, 0.3, 0.52, 0.44, 0.3], _purple),
    _Shape.poly(<double>[0.58, 0.28, 0.42, 0.18, 0.52, 0.22, 0.46, 0.08, 0.56, 0.2, 0.64, 0.06, 0.62, 0.22, 0.76, 0.14, 0.66, 0.28], _dgreen),
    _Shape.poly(<double>[0.5, 0.14, 0.52, 0.02, 0.58, 0.03, 0.56, 0.16], _dgreen),
  ],
  '🥦': <_Shape>[
    _Shape.circle(0.32, 0.4, 0.18, _green),
    _Shape.circle(0.5, 0.3, 0.2, _green),
    _Shape.circle(0.7, 0.42, 0.17, _green),
    _Shape.circle(0.42, 0.56, 0.14, _green),
    _Shape.circle(0.6, 0.56, 0.14, _green),
    _Shape.rect(0.44, 0.56, 0.14, 0.34, 0.05, _lime),
  ],
  '🌽': <_Shape>[
    _Shape.ellipse(0.5, 0.52, 0.18, 0.38, _yellow),
    _Shape.poly(<double>[0.32, 0.24, 0.1, 0.5, 0.32, 0.86], _green),
    _Shape.poly(<double>[0.68, 0.24, 0.9, 0.5, 0.68, 0.86], _dgreen),
  ],
  '🍄': <_Shape>[
    _Shape.poly(<double>[0.08, 0.52, 0.5, 0.12, 0.92, 0.52], _red),
    _Shape.rect(0.36, 0.5, 0.28, 0.38, 0.06, _cream),
    _Shape.circle(0.34, 0.38, 0.055, _white),
    _Shape.circle(0.64, 0.42, 0.045, _white),
  ],
  '🫑': <_Shape>[
    _Shape.poly(<double>[0.3, 0.32, 0.44, 0.22, 0.56, 0.22, 0.7, 0.32, 0.8, 0.6, 0.7, 0.86, 0.5, 0.9, 0.3, 0.86, 0.2, 0.6], _red),
    _Shape.poly(<double>[0.46, 0.22, 0.5, 0.06, 0.56, 0.1, 0.52, 0.24], _dgreen),
  ],
};
/// One icon, drawn as vectors.
class TileIcon extends StatelessWidget {
  const TileIcon({
    super.key,
    required this.symbol,
    required this.size,
    this.dim = false,
  });

  final String symbol;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    // Bundled 3D art: decoded once per file and cached by the image cache, so a
    // full board costs nothing per frame.
    if (symbol.startsWith('asset:')) {
      final Widget art = Image.asset(
        symbol.substring(6),
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      );
      if (!dim) return SizedBox(width: size, height: size, child: art);
      // Buried tiles keep their art and are dimmed as a whole, never blanked.
      return SizedBox(
        width: size,
        height: size,
        child: ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0x8A000000),
            BlendMode.srcATop,
          ),
          child: art,
        ),
      );
    }
    final List<_Shape> shapes = kTileIconShapes[symbol] ?? const <_Shape>[];
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _TileIconPainter(shapes, size, dim)),
    );
  }
}

class _TileIconPainter extends CustomPainter {
  const _TileIconPainter(this.shapes, this.size, this.dim);

  final List<_Shape> shapes;
  final double size;

  /// Kept so callers can pass the tile state through; the art itself always
  /// draws at full contrast, because a buried tile has to stay readable.
  final bool dim;

  @override
  void paint(Canvas canvas, Size size) {
    final double k = size.width;
    final Paint fill = Paint()..isAntiAlias = true;
    final Paint line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = k * 0.075
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round
      ..color = _ink
      ..isAntiAlias = true;
    for (final _Shape s in shapes) {
      final Path p = s.path(k);
      fill.color = s.color;
      canvas.drawPath(p, fill);
      canvas.drawPath(p, line);
    }
  }

  @override
  bool shouldRepaint(_TileIconPainter oldDelegate) =>
      oldDelegate.shapes != shapes ||
      oldDelegate.size != size ||
      oldDelegate.dim != dim;
}


