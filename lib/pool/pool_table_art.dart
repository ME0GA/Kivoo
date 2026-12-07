import 'dart:math' as math;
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
  ///
  /// FLAT ON PURPOSE (Mega, 2026-12-07): the reference table is
  /// orthographic top-down - the far rail is the same width as the near
  /// one and nothing tapers. The tilt was the single biggest reason our
  /// table read as a cartoon. With 0 the matrix is the identity and
  /// unproject() is a pass-through, so the aim and pull-back gestures
  /// keep working in flat table units exactly as before.
  static const double tilt = 0.0;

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

  /// Width of the carved rail band, in table units. 4.5 of the 100
  /// unit cloth width, which is the reference's 45 to 50 px band on a
  /// 995 px cloth. The band is the cushion plus the frame: the cushion
  /// takes the inner 1.9 units, the frame the outer 2.6.
  static const double railBand = 4.5;

  /// How far the cushion body sits inside the rail band.
  static const double cushionDepth = 1.9;

  /// The carved band sits this far inside the outer frame edge, and is
  /// this wide, both in table units.

  // Flat colours used until the textures decode (and as a base coat).
  static const Color _frameBody = Color(0xFF2A1810);
  static const Color _feltBase = Color(0xFFC09C76);
  static const Color _gold = Color(0xFFE2C478);

  /// The table texture, drawn by the painter once it has decoded.
  /// 1504 x 814 at 13.8 px per table unit: rail band 62 px, cloth
  /// 1380 x 690, which is the 100 x 50 playfield exactly, so the image
  /// maps 1:1 onto the 109 x 59 outer box with no stretch either way.
  /// The texture carries the cushion and the pocket mouths; this file
  /// only draws the holes' physics discs and their rims on top.
  static ui.Image? image;

  /// Paint the whole table: the texture, then the holes. The texture has
  /// no pockets in it, so every hole here is drawn at the physics centre
  /// and radius: the hole a ball falls into is exactly the hole that is
  /// drawn.
  static void paintTable(
    Canvas canvas, {
    required Offset Function(double x, double y) toPx,
    required double s,
  }) {
    final outer = Rect.fromPoints(
      toPx(-railBand, -railBand),
      toPx(poolTableWidth + railBand, poolTableHeight + railBand),
    );
    final img = image;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        outer,
        Paint()..filterQuality = FilterQuality.medium,
      );
    } else {
      // Until the texture decodes (or if the asset is missing) the table
      // is the reference table drawn from geometry: blue felt with the
      // glow and the vignette, a maroon cushion band and a dark frame.
      // It used to fall back to a flat tan cloth, which is why a build
      // with a missing texture looked nothing like the art.
      final clothRect = Rect.fromPoints(
        toPx(0, 0),
        toPx(poolTableWidth, poolTableHeight),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(outer, Radius.circular(2.4 * s)),
        Paint()..color = _frameBody,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          outer.deflate(railBand * 0.30 * s),
          Radius.circular(2.0 * s),
        ),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Color(0xFFB24A38), Color(0xFF96322A), Color(0xFF601A14)],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(outer),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(clothRect, Radius.circular(1.6 * s)),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.0, -0.10),
            radius: 0.95,
            colors: const [Color(0xFF96CEE0), Color(0xFF46A4C5), Color(0xFF28709A)],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(clothRect),
      );
      // A hint of the mark, so the cloth is never a blank wash.
      canvas.drawCircle(
        clothRect.center,
        clothRect.height * 0.30,
        Paint()..color = const Color(0xFFD6ECF2).withValues(alpha: 0.06),
      );
    }

    // The holes. A soft shadow just outside the rim makes the pocket a
    // cut in the cloth rather than a printed circle, the disc itself is
    // near-black with the rim falling into shadow, and the gold ring sits
    // on the rim.
    for (final p in poolPockets) {
      final c = toPx(p.x, p.y);
      final pr = p.radius * s;
      canvas.drawCircle(
        c,
        pr * 1.04,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.55)
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            math.max(1.0, 0.38 * s),
          ),
      );
      // The hole is not flat black. In the reference it is a deep
      // maroon-black, darkest at the top inside the cut where the far
      // wall throws its shadow, warming to a maroon rim along the near
      // edge. The size stays the physics radius, so the hole a ball
      // falls into is still exactly the hole that is drawn.
      canvas.drawCircle(c, pr, Paint()..color = const Color(0xFF160608));
      canvas.drawCircle(
        c,
        pr,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(-0.10, -0.50),
            radius: 1.18,
            colors: const [
              Color(0xFF000000),
              Color(0xFF100409),
              Color(0xFF33090D),
              Color(0xFF4E120F),
            ],
            stops: const [0.0, 0.52, 0.86, 1.0],
          ).createShader(Rect.fromCircle(center: c, radius: pr)),
      );
      // The far wall's shadow, hugging the inside of the top rim.
      canvas.drawCircle(
        c,
        pr * 0.97,
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0, -0.72),
            radius: 1.0,
            colors: const [Color(0xD9000000), Color(0x00000000)],
            stops: const [0.0, 0.72],
          ).createShader(Rect.fromCircle(center: c, radius: pr * 0.97)),
      );
      canvas.drawCircle(
        c,
        pr * 1.005,
        Paint()
          ..color = _gold.withValues(alpha: 0.72)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, 0.26 * s),
      );
    }
  }

}




