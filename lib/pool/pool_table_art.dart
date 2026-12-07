import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show MatrixUtils;
import 'package:vector_math/vector_math_64.dart' show Matrix4;
import 'package:flutter/services.dart' show rootBundle;

import 'pool_engine.dart';

/// The table's texture set.
///
/// The table is composited from four swappable textures — carved frame
/// band, cloth, cushion, pocket bronze — so a new table design is a
/// texture swap, not a repaint of the whole table. Every texture is a
/// seamless tile drawn with an [ui.ImageShader], so the same set works
/// at any screen size and stays sharp.
///
/// Assets live in `assets/pool/`:
///   table_rail_ornate.png    carved copper scrollwork band (tileable x)
///   table_cloth_tan.png      tan cloth weave
///   table_cushion_olive.png  olive cushion cloth
///   table_pocket_bronze.png  dark bronze for the pocket rim
///
/// All four are generated CC0-safe art (see CREDITS.md), no Miniclip
/// art and no scraped photos.
class PoolTableTextures extends ChangeNotifier {
  PoolTableTextures._();

  static final PoolTableTextures instance = PoolTableTextures._();

  ui.Image? railOrnate;
  ui.Image? clothTan;
  ui.Image? cushionOlive;
  ui.Image? pocketBronze;

  bool _loading = false;

  /// True once every texture decoded; until then the painter draws flat
  /// colours so the table never disappears while the images load.
  bool get ready =>
      railOrnate != null &&
      clothTan != null &&
      cushionOlive != null &&
      pocketBronze != null;

  Future<void> ensureLoaded() async {
    if (ready || _loading) return;
    _loading = true;
    try {
      railOrnate = await _decode('assets/pool/table_rail_ornate.png');
      clothTan = await _decode('assets/pool/table_cloth_tan.png');
      cushionOlive = await _decode('assets/pool/table_cushion_olive.png');
      pocketBronze = await _decode('assets/pool/table_pocket_bronze.png');
    } catch (_) {
      // Missing asset: the flat-colour table stays. Never a crash.
    }
    _loading = false;
    if (ready) notifyListeners();
  }

  static Future<ui.Image> _decode(String path) async {
    final data = await rootBundle.load(path);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    final frame = await codec.getNextFrame();
    return frame.image;
  }
}

/// The camera.
///
/// The reference table is not seen from straight above: the far rail is
/// narrower and higher, the near rail wide. That is a perspective
/// projection, and it is applied here as a single matrix around the
/// whole table drawing — the table is still authored flat in the
/// 100 x 50 playfield, so every vector piece (frame, cushions, pockets,
/// balls, aim guide, cue) inherits the tilt for free.
///
/// [farRatio] is the far edge width over the near edge width, measured
/// off the reference frames at about 0.87. Touch input is unprojected
/// through the inverse matrix, so the aim maths keeps working in flat
/// table units.
class PoolTableCamera {
  const PoolTableCamera._();

  /// Camera tilt in radians. 0 = straight down, no perspective.
  static const double tilt = 0.30;

  /// Far edge width / near edge width, from the reference frames.
  static const double farRatio = 0.87;

  static bool get enabled => tilt != 0;

  /// The perspective matrix for a table drawn centred in [size].
  static Matrix4 matrix(Size size) {
    if (!enabled) return Matrix4.identity();
    const viewW = poolTableWidth + 2 * PoolTableArt.railBand;
    const viewH = poolTableHeight + 2 * PoolTableArt.railBand;
    final scale = math.min(size.width / viewW, size.height / viewH);
    final half = viewH * scale / 2;
    // Solve the perspective distance that lands the far/near ratio on
    // the reference: (1 - k) / (1 + k) = farRatio, k = half * sin(tilt) / d.
    final k = (1 - farRatio) / (1 + farRatio);
    final d = math.max(1.0, half * math.sin(tilt) / k);
    // Rotate about the CENTRE of the table box: the canvas transform
    // pivots on its origin, so translate in, tilt, translate back.
    final cx = size.width / 2;
    final cy = size.height / 2;
    return Matrix4.identity()
      ..translate(cx, cy)
      ..setEntry(3, 2, 1 / d)
      ..rotateX(-tilt)
      ..translate(-cx, -cy);
  }

  /// Screen point -> the same point in the flat, untransformed table
  /// space. Used by the aim and pull-back gestures.
  static Offset unproject(Offset local, Size size) {
    if (!enabled) return local;
    final inv = Matrix4.inverted(matrix(size));
    return MatrixUtils.transformPoint(inv, local);
  }
}

/// The Kivoo pool table, composited from textures.
///
/// Units: the playfield is 0..[poolTableWidth] x 0..[poolTableHeight]
/// (100 x 50). The carved rail band is [railBand] units wide outside
/// that; the cushions sit inside the band with their nose on the
/// playfield edge, so the physics pockets and the drawn pockets cannot
/// drift apart.
class PoolTableArt {
  const PoolTableArt._();

  /// Width of the carved rail band, in table units.
  static const double railBand = 8.0;

  /// How far the cushion body sits inside the rail band.
  static const double cushionDepth = 1.9;

  /// The carved band sits this far inside the outer frame edge, and is
  /// this wide, both in table units.
  static const double _bandInset = 1.0;
  static const double _bandWidth = 6.0;

  // Flat colours used until the textures decode (and as a base coat).
  static const Color _frameBody = Color(0xFF2A1810);
  static const Color _copperEdge = Color(0xFFC87838);
  static const Color _feltBase = Color(0xFFC09C76);
  static const Color _cushionBase = Color(0xFF8C8664);
  static const Color _gold = Color(0xFFE2C478);

  /// Paint the whole table: carved frame, cloth, cushions, pockets.
  static void paintTable(
    Canvas canvas, {
    required Offset Function(double x, double y) toPx,
    required double s,
  }) {
    final t = PoolTableTextures.instance;
    t.ensureLoaded();

    final w = poolTableWidth;
    final h = poolTableHeight;
    final outer = Rect.fromPoints(
      toPx(-railBand, -railBand),
      toPx(w + railBand, h + railBand),
    );
    final felt = Rect.fromPoints(toPx(0, 0), toPx(w, h));
    final frameRR = RRect.fromRectAndRadius(outer, Radius.circular(2.4 * s));

    // 1. Frame body.
    canvas.drawRRect(frameRR, Paint()..color = _frameBody);

    // 2. The carved band, on all four sides. The strip is drawn along
    // +x and the canvas rotated per side, so one texture serves all
    // four rails; TileMode.mirror hides the tile seam.
    final bandW = _bandWidth * s;
    final band = t.railOrnate;
    if (band != null) {
      void strip(double lengthPx) {
        canvas.drawRect(
          Rect.fromLTWH(0, 0, lengthPx, bandW),
          Paint()
            ..shader = ui.ImageShader(
              band,
              TileMode.mirror,
              TileMode.mirror,
              _tileMatrix(bandW / band.height, 0, 0),
            ),
        );
      }

      canvas.save();
      canvas.translate(outer.left, outer.top);
      strip(outer.width);
      canvas.restore();

      canvas.save();
      canvas.translate(outer.left, outer.bottom);
      canvas.scale(1, -1);
      strip(outer.width);
      canvas.restore();

      canvas.save();
      canvas.translate(outer.left + bandW, outer.top);
      canvas.rotate(math.pi / 2);
      strip(outer.height);
      canvas.restore();

      canvas.save();
      canvas.translate(outer.right, outer.top);
      canvas.rotate(math.pi / 2);
      strip(outer.height);
      canvas.restore();
    }

    // 3. Copper outer bevel + a dark inner edge, so the frame reads as
    // a carved moulding rather than a flat band.
    canvas.drawRRect(
      frameRR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 0.45 * s)
        ..color = _copperEdge,
    );
    canvas.drawRRect(
      frameRR.deflate(0.28 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.0, 0.18 * s)
        ..color = Colors.black.withValues(alpha: 0.35),
    );

    // 4. Shadow lip where the rail meets the cushion line.
    final lip = Rect.fromPoints(
      toPx(-cushionDepth, -cushionDepth),
      toPx(w + cushionDepth, h + cushionDepth),
    );
    canvas.drawRect(
      lip,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(2.0, 0.5 * s)
        ..color = Colors.black.withValues(alpha: 0.55),
    );

    // 5. Gold sight studs at the diamond positions.
    _paintSights(canvas, toPx, s);

    // 6. Cloth.
    canvas.drawRect(felt, Paint()..color = _feltBase);
    final cloth = t.clothTan;
    if (cloth != null) {
      canvas.drawRect(
        felt,
        Paint()
          ..shader = ui.ImageShader(
            cloth,
            TileMode.mirror,
            TileMode.mirror,
            _tileMatrix(9 * s / cloth.width, 0, 0),
          ),
      );
    }
    // Lamp falloff: lit under the light, deeper at the corners.
    canvas.drawRect(
      felt,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.28),
          radius: 0.95,
          colors: [
            Colors.white.withValues(alpha: 0.05),
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: 0.34),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(felt),
    );
    // Centre seam of the cloth.
    canvas.drawLine(
      toPx(w / 2, 0),
      toPx(w / 2, h),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.10)
        ..strokeWidth = math.max(1, 0.10 * s),
    );

    // 7. Cushions.
    _paintCushions(canvas, toPx, s, t.cushionOlive);

    // 8. Pockets.
    _paintPockets(canvas, toPx, s, t.pocketBronze);
  }

  static Float64List _tileMatrix(double scale, double tx, double ty) {
    final m = Float64List(16);
    m[0] = scale;
    m[5] = scale;
    m[10] = 1;
    m[12] = tx;
    m[13] = ty;
    m[15] = 1;
    return m;
  }

  static void _paintSights(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    // Centre of the carved band, measured out from the felt edge.
    const mid = _bandInset + _bandWidth / 2;
    final r = 0.30 * s;
    final spots = <Offset>[];
    for (final fx in <double>[0.125, 0.25, 0.375, 0.625, 0.75, 0.875]) {
      spots.add(Offset(w * fx, -mid));
      spots.add(Offset(w * fx, h + mid));
    }
    for (final fy in <double>[0.25, 0.5, 0.75]) {
      spots.add(Offset(-mid, h * fy));
      spots.add(Offset(w + mid, h * fy));
    }
    for (final o in spots) {
      final c = toPx(o.dx, o.dy);
      canvas.drawCircle(c, r * 1.45, Paint()..color = Colors.black.withValues(alpha: 0.55));
      canvas.drawCircle(c, r, Paint()..color = _gold);
      canvas.drawCircle(
        c + Offset(-r * 0.28, -r * 0.28),
        r * 0.42,
        Paint()..color = Colors.white.withValues(alpha: 0.75),
      );
    }
  }

  static void _paintCushions(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
    ui.Image? texture,
  ) {
    final w = poolTableWidth;
    final h = poolTableHeight;
    const midGap = 3.4;
    const cornerTaper = 2.2;

    final segments = <List<Offset>>[
      [
        Offset(0.6, -cushionDepth),
        Offset(w / 2 - midGap, -cushionDepth),
        Offset(w / 2 - midGap - 1.0, 0),
        Offset(0.6 + 1.6, 0),
      ],
      [
        Offset(w / 2 + midGap, -cushionDepth),
        Offset(w - 0.6, -cushionDepth),
        Offset(w - 0.6 - 1.6, 0),
        Offset(w / 2 + midGap + 1.0, 0),
      ],
      [
        Offset(0.6, h + cushionDepth),
        Offset(w / 2 - midGap, h + cushionDepth),
        Offset(w / 2 - midGap - 1.0, h),
        Offset(0.6 + 1.6, h),
      ],
      [
        Offset(w / 2 + midGap, h + cushionDepth),
        Offset(w - 0.6, h + cushionDepth),
        Offset(w - 0.6 - 1.6, h),
        Offset(w / 2 + midGap + 1.0, h),
      ],
      [
        Offset(-cushionDepth, 1.2),
        Offset(-cushionDepth, h - 1.2),
        Offset(0, h - 1.2 - cornerTaper),
        Offset(0, 1.2 + cornerTaper),
      ],
      [
        Offset(w + cushionDepth, 1.2),
        Offset(w + cushionDepth, h - 1.2),
        Offset(w, h - 1.2 - cornerTaper),
        Offset(w, 1.2 + cornerTaper),
      ],
    ];

    for (final seg in segments) {
      final path = Path()
        ..moveTo(toPx(seg[0].dx, seg[0].dy).dx, toPx(seg[0].dx, seg[0].dy).dy)
        ..lineTo(toPx(seg[1].dx, seg[1].dy).dx, toPx(seg[1].dx, seg[1].dy).dy)
        ..lineTo(toPx(seg[2].dx, seg[2].dy).dx, toPx(seg[2].dx, seg[2].dy).dy)
        ..lineTo(toPx(seg[3].dx, seg[3].dy).dx, toPx(seg[3].dx, seg[3].dy).dy)
        ..close();
      final bounds = path.getBounds();

      canvas.save();
      canvas.clipPath(path);
      canvas.drawRect(bounds, Paint()..color = _cushionBase);
      if (texture != null) {
        canvas.drawRect(
          bounds,
          Paint()
            ..shader = ui.ImageShader(
              texture,
              TileMode.mirror,
              TileMode.mirror,
              _tileMatrix(4 * s / texture.width, 0, 0),
            ),
        );
      }
      // The base of the cushion sits in shadow, the nose catches light.
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.black.withValues(alpha: 0.30),
              Colors.black.withValues(alpha: 0.0),
            ],
          ).createShader(bounds),
      );
      canvas.restore();

      // Lit nose along the playing edge.
      canvas.drawLine(
        toPx(seg[3].dx, seg[3].dy),
        toPx(seg[2].dx, seg[2].dy),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.34)
          ..strokeWidth = math.max(1.5, 0.22 * s)
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  static void _paintPockets(
    Canvas canvas,
    Offset Function(double, double) toPx,
    double s,
    ui.Image? bronze,
  ) {
    for (final p in poolPockets) {
      final c = toPx(p.x, p.y);
      final r = math.max(p.radius * 1.14 * s, 2.0);

      // Shadow on the cloth around the jaw.
      canvas.drawCircle(
        c,
        r * 1.55,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.black.withValues(alpha: 0.55),
              Colors.black.withValues(alpha: 0.0),
            ],
            stops: const [0.62, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: r * 1.55)),
      );

      // Bronze rim.
      final rimPaint = Paint()..color = const Color(0xFF4A2A16);
      if (bronze != null) {
        rimPaint.shader = ui.ImageShader(
          bronze,
          TileMode.mirror,
          TileMode.mirror,
          _tileMatrix(2 * s / bronze.width, 0, 0),
        );
      }
      canvas.drawCircle(c, r * 1.10, rimPaint);

      // Inner wall: maroon falling into black — the cavity reads as depth.
      for (var i = 0; i < 6; i++) {
        final t = i / 5;
        canvas.drawCircle(
          c,
          r * (1.02 - 0.30 * t),
          Paint()
            ..color = Color.lerp(
              const Color(0xFF5C1610),
              const Color(0xFF050304),
              t,
            )!,
        );
      }
      canvas.drawCircle(c, r * 0.70, Paint()..color = const Color(0xFF050304));

      // Thin catch light on the outer lip.
      canvas.drawCircle(
        c,
        r * 1.10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, 0.12 * s)
          ..color = const Color(0xFFD08A4A).withValues(alpha: 0.55),
      );
    }
  }
}

