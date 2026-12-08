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
  static const Color _frameBody = Color(0xFF2A1024);

  /// The cushion's lit top face and its shaded flank, also off the
  /// reference. The nose of each cushion is drawn in these so it reads
  /// as the same cushion ending in a rounded cap.
  static const Color _cushionLit = Color(0xFFB84A86);
  static const Color _cushionFace = Color(0xFFA03A76);
  static const Color _cushionShade = Color(0xFF5E1A44);

  /// The liner inside the mouth, shaded ALONG the arc: the peak sits at
  /// the top of the band and falls to a mid grey-blue at both ends. A
  /// flat white crescent reads as a moon on the rim; this reads as metal
  /// catching light, which is what the reference's liner is.
  static const Color _linerChromeEnd = Color(0xFF8FA3B5);
  static const Color _linerChromePeak = Color(0xFFE6EDF3);
  static const Color _linerSteelEnd = Color(0xFF6E9AB0);
  static const Color _linerSteelPeak = Color(0xFFC9E6F4);

  /// The cushion's face where the lit lip is retracted around a corner
  /// pocket, sampled off the build along the top rail: 0xFFA94D3C is the
  /// lip's own shoulder 0.8 units out from the playfield edge, where the
  /// fill starts, and 0xFF6B2A22 is the face at the felt's edge, where it
  /// ends. Both ends therefore land on the colour the texture already has
  /// there, so the fill has no edge of its own to see.
  static const Color _jawFaceOuter = Color(0xFFB44F86);
  static const Color _jawFaceInner = Color(0xFF6E2450);

  /// The table texture, drawn by the painter once it has decoded.
  /// 1504 x 814 at 13.8 px per table unit: rail band 62 px, cloth
  /// 1380 x 690, which is the 100 x 50 playfield exactly, so the image
  /// maps 1:1 onto the 109 x 59 outer box with no stretch either way.
  /// The texture carries the cushion and the pocket mouths; this file
  /// only draws the holes' physics discs and their rims on top.
  static ui.Image? image;

  /// Tan cloth, measured rather than picked: the texture's cloth samples at
  /// (53, 53, 56) and its weave highlights at about (90, 90, 93). This matrix
  /// takes the first to Kivoo's tan cloth #BAA083 = (186, 160, 131) and the
  /// second to (230, 205, 175), so the weave and the vignette survive instead
  /// of being flattened. Per channel it is out = in * k + o, solved from
  /// those two points: r 1.189x + 123, g 1.216x + 96, b 1.188x + 64.
  static const List<double> kClothTanMatrix = <double>[
    1.1892, 0, 0, 0, 122.97, //
    0, 1.2162, 0, 0, 95.54, //
    0, 0, 1.1884, 0, 64.45, //
    0, 0, 0, 1, 0, //
  ];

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
      final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
      canvas.drawImageRect(
        img,
        src,
        outer,
        Paint()..filterQuality = FilterQuality.medium,
      );
      // The cloth is neutral grey in the texture, and the rails, the cushions
      // and the pocket mouths are painted into that same image. So the colour
      // is applied on the same draw, clipped to the playfield: the rails keep
      // their own wood and the pocket mouths are outside the clip. Removing
      // this block restores the grey cloth exactly, nothing else changes.
      canvas.save();
      canvas.clipRect(
        Rect.fromPoints(toPx(0, 0), toPx(poolTableWidth, poolTableHeight)),
      );
      canvas.drawImageRect(
        img,
        src,
        outer,
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = const ColorFilter.matrix(kClothTanMatrix),
      );
      canvas.restore();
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
            colors: const [Color(0xFFC05590), Color(0xFF9E2E6E), Color(0xFF5E1440)],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(outer),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(clothRect, Radius.circular(1.6 * s)),
        Paint()
          ..shader = RadialGradient(
            center: const Alignment(0.0, -0.10),
            radius: 0.95,
            colors: const [Color(0xFFB79AE8), Color(0xFF8B5FD0), Color(0xFF5B2F96)],
            stops: const [0.0, 0.55, 1.0],
          ).createShader(clothRect),
      );
      // A hint of the mark, so the cloth is never a blank wash.
      canvas.drawCircle(
        clothRect.center,
        clothRect.height * 0.30,
        Paint()..color = const Color(0xFFE0D0F5).withValues(alpha: 0.06),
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
    // Only the geometry fallback paints pockets in code. The shipped
    // texture carries the openings itself - the mouths, the gold rim and
    // the depth inside them - so painting the old five-pass finish over
    // it put a red leather tongue against the felt at every corner and
    // read as a nick bitten out of the cloth. One place owns the pocket
    // look: the texture when it decodes, this code when it does not.
    if (img == null) {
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
  }

  /// One pocket. Five passes, in this order because each one sits on the
  /// one before it: the lit lip retracted around the jaw, the two cushion
  /// noses, the shadow the mouth throws on the cloth, the bowl, and the
  /// liner. A side pocket gets no lip pass: it has no jaw, so there is
  /// nothing there to retract.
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

    // 0. The lit lip, retracted around the jaw. The texture runs the
    //    cushion's lit lip straight down to the playfield edge and lets it
    //    dip past the felt's cut, so at a corner there is a bright red
    //    tongue lying against the felt: at 1x that reads as a red nick
    //    bitten out of the cloth at every corner. A side pocket has no
    //    jaw, which is why it never showed there. So the lip is cut back
    //    on an arc concentric with the pocket and the cushion's own face
    //    is laid in its place, shaded across the cushion's depth with the
    //    colours the texture already has at those depths: the face then
    //    runs to the felt's edge and the lip ends where the felt begins.
    //    The felt is never painted. The fill starts 0.12 units outside the
    //    playfield where the felt's cut is deep and 0.32 where it is
    //    shallow, both short of the felt's own overhang line at 0.28.
    for (final n in normals) {
      var along = Offset(-n.dy, n.dx);
      if (along.dx * dir.dx + along.dy * dir.dy < 0) along = -along;
      Offset at(double a, double d) => toPx(
            p.x + along.dx * a + n.dx * d,
            p.y + along.dy * a + n.dy * d,
          );
      ui.Path strip(double a0, double a1, double d0, double d1) => ui.Path()
        ..addPolygon(
          [at(a0, d0), at(a1, d0), at(a1, d1), at(a0, d1)],
          true,
        );
      final region = ui.Path.combine(
        ui.PathOperation.union,
        strip(3.25, 4.30, 0.32, 0.80),
        strip(3.25, 4.00, 0.12, 0.80),
      );
      canvas.save();
      canvas.clipPath(ui.Path.combine(
        ui.PathOperation.intersect,
        region,
        ui.Path()..addOval(Rect.fromCircle(center: c, radius: 4.35 * s)),
      ));
      canvas.drawRect(
        Rect.fromPoints(at(3.0, 0.0), at(4.6, 0.9)),
        Paint()
          ..shader = ui.Gradient.linear(
            at(3.6, 0.80),
            at(3.6, 0.12),
            const [_jawFaceOuter, _jawFaceInner],
          )
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5),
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

