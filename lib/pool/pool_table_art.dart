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

  /// The cushion's lit top face and its shaded flank, also off the
  /// reference. The nose of each cushion is drawn in these so it reads
  /// as the same cushion ending in a rounded cap.
  static const Color _cushionLit = Color(0xFFA34A3A);
  static const Color _cushionFace = Color(0xFF943C2F);
  static const Color _cushionShade = Color(0xFF5C1F19);

  /// The liner inside the mouth, shaded ALONG the arc: the peak sits at
  /// the top of the band and falls to a mid grey-blue at both ends. A
  /// flat white crescent reads as a moon on the rim; this reads as metal
  /// catching light, which is what the reference's liner is.
  static const Color _linerChromeEnd = Color(0xFF8FA3B5);
  static const Color _linerChromePeak = Color(0xFFE6EDF3);
  static const Color _linerSteelEnd = Color(0xFF6E9AB0);
  static const Color _linerSteelPeak = Color(0xFFC9E6F4);

  /// The felt's own colour where a corner pocket cuts it, sampled off the
  /// build at the top-left pocket along the mouth's diagonal: darkest at
  /// the mouth (0xFF2C7897 at 3.2 units out), settled by 3.8
  /// (0xFF3590B4) and flat past 4 (0xFF3993B8). The cloth pass below is
  /// shaded with these so it meets the texture's felt without a seam
  /// instead of laying a flat colour over a shaded cloth.
  static const Color _jawClothIn = Color(0xFF2C7897);
  static const Color _jawClothMid = Color(0xFF3590B4);
  static const Color _jawClothOut = Color(0xFF3993B8);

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

    // The holes. A pocket is a cavity cut into the cloth, not a disc
    // laid on top of it: the cloth runs to a jaw, the cushion ends in a
    // rounded nose either side of the mouth, and the mouth is a bowl
    // with a metallic liner. The hole's radius is the physics capture
    // radius and never moves - everything here is finish.
    final clothPath = ui.Path()
      ..addRect(Rect.fromPoints(
        toPx(0, 0),
        toPx(poolTableWidth, poolTableHeight),
      ));
    final cushionBand = ui.Path.combine(
      ui.PathOperation.difference,
      ui.Path()
        ..addRect(Rect.fromPoints(
          toPx(-railBand, -railBand),
          toPx(poolTableWidth + railBand, poolTableHeight + railBand),
        )),
      clothPath,
    );
    for (final p in poolPockets) {
      _paintPocket(
        canvas,
        toPx: toPx,
        s: s,
        p: p,
        cushionBand: cushionBand,
      );
    }
  }

  /// One pocket. Five passes, in this order because each one sits on the
  /// one before it: the cloth laid over the jaw, the two cushion noses,
  /// the shadow the mouth throws on the cloth, the bowl, and the liner.
  /// A side pocket gets no cloth pass: it has no jaw, so there is nothing
  /// there to cover.
  static void _paintPocket(
    Canvas canvas, {
    required Offset Function(double x, double y) toPx,
    required double s,
    required PoolPocket p,
    required ui.Path cushionBand,
  }) {
    final c = toPx(p.x, p.y);
    final pr = p.radius * s;
    // The mouth faces the middle of the table.
    final mx = poolTableWidth / 2 - p.x;
    final my = poolTableHeight / 2 - p.y;
    final ml = math.sqrt(mx * mx + my * my);
    final dir = ml <= 0.0001 ? const Offset(0, 1) : Offset(mx / ml, my / ml);
    // Which cushions this hole is cut into, as outward normals.
    final normals = <Offset>[
      if (p.y <= 0.001) const Offset(0, -1),
      if (p.y >= poolTableHeight - 0.001) const Offset(0, 1),
      if (p.x <= 0.001) const Offset(-1, 0),
      if (p.x >= poolTableWidth - 0.001) const Offset(1, 0),
    ];
    // A cushion nose is a half-round of the cushion's own depth whose
    // centre sits on the cushion's centre line at exactly the distance
    // that makes it tangent to the capture circle. So the nose meets the
    // hole without a gap and without eating into it.
    final halfDepth = cushionDepth / 2;
    final reach = math.sqrt(
      math.max(0.0, p.radius * p.radius - halfDepth * halfDepth),
    );
    final caps = <({Offset at, Offset normal})>[];
    final capAngles = <double>[];
    for (final n in normals) {
      final t = Offset(-n.dy, n.dx);
      for (final sign in const <double>[1, -1]) {
        final vx = p.x + n.dx * halfDepth + t.dx * reach * sign;
        final vy = p.y + n.dy * halfDepth + t.dy * reach * sign;
        // Only the nose that lies along the cushion's own run: the
        // other one would be off the end of the table.
        final alongOk = n.dx.abs() > 0.5
            ? (vy >= -0.01 && vy <= poolTableHeight + 0.01)
            : (vx >= -0.01 && vx <= poolTableWidth + 0.01);
        if (!alongOk) continue;
        final cc = toPx(vx, vy);
        caps.add((at: cc, normal: n));
        capAngles.add(math.atan2(cc.dy - c.dy, cc.dx - c.dx));
      }
    }

    // 0. The cloth at the jaw, corners only. The texture paints the
    //    cushion's lit lip out to the playfield edge and cuts the felt
    //    back around the pocket, so between the felt's arc and the rail
    //    there is a wedge of the texture's own red where the felt should
    //    be: at 1x that reads as a red nick bitten out of the cloth at
    //    every corner, and it is why a side pocket never showed it - a
    //    side pocket has no jaw to leave a wedge. Measured off the build,
    //    that red runs from the mouth out to 4.2 units and stays inside
    //    the top 0.35 units of the rail band, so the cloth is laid over
    //    the felt's edge out to 4.3 and over the lip's own depth, no
    //    further: the clip stops at 0.4 units past the playfield, well
    //    inside the 4.5 unit rail band, so it cannot reach the rail or
    //    the frame. The noses are drawn after this and stay crisp on top.
    if (normals.length >= 2) {
      const lipDepth = 0.4;
      const fillRadius = 4.3;
      canvas.save();
      canvas.clipPath(ui.Path()
        ..addRect(Rect.fromPoints(
          toPx(-lipDepth, -lipDepth),
          toPx(poolTableWidth + lipDepth, poolTableHeight + lipDepth),
        )));
      canvas.drawCircle(
        c,
        fillRadius * s,
        Paint()
          ..shader = ui.Gradient.radial(
            c,
            fillRadius * s,
            const [_jawClothIn, _jawClothIn, _jawClothMid, _jawClothOut],
            const [0.0, 0.744, 0.837, 1.0],
          ),
      );
      canvas.restore();
    }

    // 1. The cushion noses, clipped to the rail band so a nose can never
    //    paint cushion colour onto the cloth.
    final noseR = halfDepth * s;
    canvas.save();
    canvas.clipPath(cushionBand);
    for (final cap in caps) {
      final cc = cap.at;
      final n = cap.normal;
      // Shaded across the cushion's depth, not radially: the nose has to
      // read as the cushion ending in a rounded cap, and a radial shade
      // with a ring round it reads as a ball sitting in the band.
      canvas.drawCircle(
        cc,
        noseR,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(cc.dx - n.dx * noseR, cc.dy - n.dy * noseR),
            Offset(cc.dx + n.dx * noseR, cc.dy + n.dy * noseR),
            const [_cushionLit, _cushionFace, _cushionShade],
            const [0.0, 0.55, 1.0],
          ),
      );
    }
    canvas.restore();

    // 2. The shadow the mouth throws on the cloth.
    canvas.drawCircle(
      c,
      pr * 1.05,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.42)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          math.max(1.0, 0.40 * s),
        ),
    );

    // 3. The bowl: black at the bottom, maroon where the far wall
    //    catches the light, which is what makes it read as depth rather
    //    than a black disc.
    canvas.drawCircle(c, pr, Paint()..color = const Color(0xFF050101));
    final farAngle = math.atan2(-dir.dy, -dir.dx);
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: pr * 0.84),
      farAngle - math.pi * 0.62,
      math.pi * 1.24,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = pr * 0.34
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, pr * 0.17)
        ..color = const Color(0xFF4E0A0D),
    );

    // 4. The liner. A corner pocket's hole sits in a chrome plate on the
    //    frame side, which is what the reference has at its corners; a
    //    side pocket carries a steel-blue crescent along the mouth, on
    //    the cloth side. Both taper to nothing at the ends, so neither
    //    reads as a ring drawn round the hole.
    //
    //    The sweep is derived from the mouth direction and the tighter of
    //    the two jaws, not from the order the jaws were found in, so it
    //    is centred on the mouth by construction. A side pocket's jaws
    //    are 110.9 degrees either side of its mouth; a corner's are 63.9.
    if (capAngles.length >= 2) {
      final dirAngle = math.atan2(dir.dy, dir.dx);
      var half = math.pi;
      for (final a in capAngles) {
        final gap = _angleGap(a, dirAngle);
        if (gap < half) half = gap;
      }
      final inset = half * 0.16;
      final mouthSweep = (half - inset) * 2;
      if (normals.length >= 2) {
        // The plate wraps the outside of the corner, clear of the jaws.
        final outerAngle = math.atan2(-dir.dy, -dir.dx);
        final plateSweep =
            math.min(math.pi * 1.30, math.pi * 2 - mouthSweep - 0.06);
        _taperedArc(
          canvas,
          c: c,
          radius: pr * 1.10,
          start: outerAngle - plateSweep / 2,
          sweep: plateSweep,
          thickness: pr * 0.30,
          colors: const [
            _linerChromeEnd,
            _linerChromePeak,
            _linerChromeEnd,
          ],
        );
      } else {
        _taperedArc(
          canvas,
          c: c,
          radius: pr * 1.02,
          start: dirAngle - half + inset,
          sweep: mouthSweep,
          thickness: pr * 0.17,
          colors: const [_linerSteelEnd, _linerSteelPeak, _linerSteelEnd],
        );
      }
    }
  }

  /// A band along an arc that is thickest in the middle and dies to
  /// nothing at both ends, so a liner reads as metal catching light
  /// rather than as a ring drawn round the hole.
  static void _taperedArc(
    Canvas canvas, {
    required Offset c,
    required double radius,
    required double start,
    required double sweep,
    required double thickness,
    required List<Color> colors,
  }) {
    const steps = 28;
    final path = ui.Path();
    final outer = <Offset>[];
    final inner = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final a = start + sweep * t;
      final w = thickness * math.sin(math.pi * t);
      final ca = math.cos(a);
      final sa = math.sin(a);
      outer.add(Offset(c.dx + ca * (radius + w * 0.5), c.dy + sa * (radius + w * 0.5)));
      inner.add(Offset(c.dx + ca * (radius - w * 0.5), c.dy + sa * (radius - w * 0.5)));
    }
    path.moveTo(outer.first.dx, outer.first.dy);
    for (final o in outer.skip(1)) {
      path.lineTo(o.dx, o.dy);
    }
    for (final o in inner.reversed) {
      path.lineTo(o.dx, o.dy);
    }
    path.close();
    // The shade runs ALONG the band, from one end to the other: the
    // first and last colours are the ends and the middle one is the
    // peak, so the brightest part lands at the top of the arc. Blurred by
    // a pixel or two, the outer edge stops being a drawn line.
    final from = Offset(
      c.dx + math.cos(start) * radius,
      c.dy + math.sin(start) * radius,
    );
    final to = Offset(
      c.dx + math.cos(start + sweep) * radius,
      c.dy + math.sin(start + sweep) * radius,
    );
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(from, to, colors, const [0.0, 0.5, 1.0])
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          math.max(0.6, radius * 0.10),
        ),
    );
  }

  static double _normAngle(double a) {
    final t = a % (math.pi * 2);
    return t < 0 ? t + math.pi * 2 : t;
  }

  /// The absolute angle between two directions, in [0, pi].
  static double _angleGap(double a, double b) {
    final d = _normAngle(a - b);
    return d > math.pi ? math.pi * 2 - d : d;
  }


}

