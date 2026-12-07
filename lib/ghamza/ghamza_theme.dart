import 'package:flutter/material.dart';

/// The look of غمزة: a soft mint table, warm paper cards and round blob
/// characters with big cartoon eyes — the reference video's world, redrawn in
/// Kivoo's type and spacing so it reads premium rather than clip-art.
/// The look of غمزة: Kivoo's own palette — a near-black table, dark elevated
/// cards, and the magenta-to-purple run of the reference weapon skin as the one
/// accent, with cyan kept to a thin rim light. White and off-white type.
///
/// Every colour on every غمزة screen comes from this class. The screens and the
/// widgets below only ever name a token, so a palette change is an edit here and
/// nowhere else.
class GhamzaColors {
  GhamzaColors._();

  // ------------------------------------------------------------- background
  /// Full-screen background: a cool charcoal, dark but never pure black.
  static const Color bgTop = Color(0xFF17131F);
  static const Color bgMid = Color(0xFF100D17);
  static const Color bgBottom = Color(0xFF09070E);

  // ---------------------------------------------------------------- surface
  /// An elevated card.
  static const Color surface = Color(0xFF1B1727);

  /// The hairline around a card.
  static const Color surfaceEdge = Color(0xFF2E2742);

  /// A sunken field inside a card: inputs, pickable rows.
  static const Color surfaceSunk = Color(0xFF14111D);

  /// A row the player has picked.
  static const Color selectedTint = Color(0xFF2A1D46);

  // ------------------------------------------------------------------- type
  static const Color textPrimary = Color(0xFFF6F3FB);
  static const Color textSecondary = Color(0xFFADA5C0);
  static const Color textMuted = Color(0xFF8B83A0);

  // ----------------------------------------------------------------- accent
  /// The blade's magenta to purple run, sampled from the reference skin.
  static const Color accentStart = Color(0xFFEC49E4);
  static const Color accentMid = Color(0xFFB333F8);
  static const Color accentEnd = Color(0xFF7415EB);

  /// The solid primary: fills and text that cannot take a gradient.
  static const Color accent = accentMid;

  /// The deep end of the same run: pressed states, gradient tails.
  static const Color accentDeep = Color(0xFF4E0FB0);

  /// Rim light only. Never a fill.
  static const Color accentGlow = Color(0xFF58E9F5);

  /// The soft wash in the corners behind the content.
  static const Color glowWash = Color(0x33B333F8);

  /// The primary gradient: buttons, highlights, the eye mark.
  static const List<Color> accentGradient = <Color>[
    accentStart,
    accentMid,
    accentEnd,
  ];

  // ----------------------------------------------------------------- states
  static const Color danger = Color(0xFFFF4062);
  static const Color dangerDeep = Color(0xFFC11B3E);
  static const List<Color> dangerGradient = <Color>[danger, dangerDeep];

  static const Color success = Color(0xFF2BE08B);
  static const Color successDeep = Color(0xFF0E9A63);
  static const List<Color> successGradient = <Color>[success, successDeep];

  // ------------------------------------------------------------------ table
  /// The phone mat the table sits around.
  static const Color mat = Color(0xFF221C33);
  static const Color matDeep = Color(0xFF191430);
  static const Color matEdge = Color(0xFF3B2F5E);
  static const Color cushion = Color(0xFF2B2442);
  static const Color cushionEdge = Color(0xFF463A6E);

  // ------------------------------------------------------------------ knife
  static const Color knifeBlade = Color(0xFFF3F0FB);
  static const Color knifeHandle = Color(0xFF1B1727);
  static const Color knifeShadow = Color(0xFF726A87);

  /// One colour per seat, in seat order. The killer is NOT colour-coded: the
  /// colour only makes the characters easy to tell apart on the table.
  static const List<Color> seats = <Color>[
    accentStart,
    accentMid,
    accentGlow,
    danger,
    success,
    Color(0xFF9B65FF),
    Color(0xFFFFB13C),
    Color(0xFFFF7BD5),
    Color(0xFF5B7CFF),
    Color(0xFF00D3C0),
  ];

  static Color seatColor(int index) => seats[index % seats.length];

  /// Full-screen backdrop.
  static BoxDecoration get backdrop => const BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[bgTop, bgMid, bgBottom],
      stops: <double>[0.0, 0.55, 1.0],
    ),
  );

  static List<BoxShadow> get softShadow => <BoxShadow>[
    BoxShadow(
      color: const Color(0xFF000000).withValues(alpha: 0.45),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];

  static List<BoxShadow> get paperShadow => <BoxShadow>[
    BoxShadow(
      color: const Color(0xFF000000).withValues(alpha: 0.45),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
    BoxShadow(
      color: const Color(0xFF000000).withValues(alpha: 0.25),
      blurRadius: 3,
      offset: const Offset(0, 1),
    ),
  ];
}

/// Type scale for غمزة. Cairo is the app font and is already bundled.
class GhamzaType {
  GhamzaType._();

  static const String family = 'Cairo';

  static const TextStyle display = TextStyle(
    fontFamily: family,
    fontSize: 40,
    height: 1.15,
    fontWeight: FontWeight.w900,
    color: GhamzaColors.textPrimary,
  );
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 24,
    height: 1.25,
    fontWeight: FontWeight.w800,
    color: GhamzaColors.textPrimary,
  );
  static const TextStyle subtitle = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 1.45,
    fontWeight: FontWeight.w700,
    color: GhamzaColors.textPrimary,
  );
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 14.5,
    height: 1.6,
    fontWeight: FontWeight.w500,
    color: GhamzaColors.textSecondary,
  );
  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w700,
    color: GhamzaColors.textSecondary,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: GhamzaColors.textMuted,
  );
}

/// A round blob character with big cartoon eyes.
///
/// [isOut] greys it out with X eyes, [isWinking] closes one eye, [clasped]
/// crosses its arms the way a winked player does in the video.
/// The غمزة character: a hooded figure drawn from scratch in Kivoo's own
/// language - glossy body, neon rim, face in shadow. The face carries the
/// state: a warm smile for an innocent, a wide grin and narrowed eyes for the
/// killer, X eyes and a slump once a player is out.
class GhamzaCharacter extends StatelessWidget {
  const GhamzaCharacter({
    super.key,
    required this.color,
    this.size = 64,
    this.isOut = false,
    this.isKiller = false,
    this.onDark = false,
  });

  final Color color;
  final double size;
  final bool isOut;
  final bool isKiller;

  /// On a coloured card the neon rim has nothing to glow against, so the body
  /// is drawn light and the rim is dropped.
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 1.22,
      child: CustomPaint(
        painter: _GhamzaCharacterPainter(
          color: color,
          isOut: isOut,
          isKiller: isKiller,
          onDark: onDark,
        ),
      ),
    );
  }
}

class _GhamzaCharacterPainter extends CustomPainter {
  _GhamzaCharacterPainter({
    required this.color,
    required this.isOut,
    required this.isKiller,
    required this.onDark,
  });

  final Color color;
  final bool isOut;
  final bool isKiller;
  final bool onDark;

  static const Color _ink = Color(0xFF07050C);
  static const Color _calm = Color(0xFFBFEFFF);
  static const Color _warm = Color(0xFFF4EEFF);

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Color body = isOut
        ? Color.lerp(color, GhamzaColors.textMuted, 0.80)!
        : color;
    final Color light = Color.lerp(body, Colors.white, onDark ? 0.10 : 0.26)!;
    final Color shade = Color.lerp(body, const Color(0xFF05040A), 0.46)!;
    final Color edge = Color.lerp(body, const Color(0xFF05040A), 0.58)!;
    final Color neon = onDark
        ? Colors.transparent
        : (isKiller ? GhamzaColors.danger : GhamzaColors.accentMid);

    // Ground shadow, kept tight so the silhouette does the work.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.985),
        width: w * 0.54,
        height: h * 0.05,
      ),
      Paint()..color = const Color(0xFF000000).withValues(alpha: 0.42),
    );

    if (isOut) {
      canvas.save();
      canvas.translate(w * 0.5, h * 0.5);
      canvas.rotate(0.07);
      canvas.translate(-w * 0.5, -h * 0.5);
    }

    // Shoulders under the cloak.
    final Rect shouldersRect = Rect.fromLTWH(0, h * 0.58, w, h * 0.42);
    final Path shoulders = Path()
      ..moveTo(w * 0.05, h * 1.00)
      ..quadraticBezierTo(w * 0.08, h * 0.79, w * 0.30, h * 0.71)
      ..lineTo(w * 0.70, h * 0.71)
      ..quadraticBezierTo(w * 0.92, h * 0.79, w * 0.95, h * 1.00)
      ..close();
    canvas.drawPath(shoulders, _grad(shouldersRect, light, body, shade));
    _edge(canvas, shoulders, edge, w);
    _rim(canvas, shoulders, neon, w);

    // The hood itself: a tall arch with a soft peak.
    final Rect hoodRect = Rect.fromLTWH(0, h * 0.04, w, h * 0.68);
    final Path hood = Path()
      ..moveTo(w * 0.50, h * 0.05)
      ..cubicTo(w * 0.79, h * 0.11, w * 0.85, h * 0.37, w * 0.79, h * 0.58)
      ..cubicTo(w * 0.75, h * 0.68, w * 0.65, h * 0.72, w * 0.50, h * 0.72)
      ..cubicTo(w * 0.35, h * 0.72, w * 0.25, h * 0.68, w * 0.21, h * 0.58)
      ..cubicTo(w * 0.15, h * 0.37, w * 0.21, h * 0.11, w * 0.50, h * 0.05)
      ..close();
    canvas.drawPath(hood, _grad(hoodRect, light, body, shade));
    _edge(canvas, hood, edge, w);
    _rim(canvas, hood, neon, w);

    // The face: a dark opening under the hood, so the eyes carry.
    final Rect face = Rect.fromCenter(
      center: Offset(w * 0.50, h * 0.455),
      width: w * 0.50,
      height: h * 0.40,
    );
    canvas.drawOval(
      face,
      Paint()
        ..shader = const RadialGradient(
          colors: <Color>[Color(0xFF1B1528), _ink],
        ).createShader(face),
    );

    _eyes(canvas, w, h);
    _mouth(canvas, w, h);

    if (isOut) canvas.restore();
  }

  // --------------------------------------------------------------- the face
  void _eyes(Canvas canvas, double w, double h) {
    final Color glowColor = onDark
        ? Colors.white
        : (isKiller ? GhamzaColors.danger : _calm);
    final double eyeY = h * 0.415;
    final double eyeDx = w * 0.090;
    final double eyeW = w * 0.115;
    final double eyeH = h * 0.050;
    for (final double sign in <double>[-1, 1]) {
      final Offset centre = Offset(w / 2 + sign * eyeDx, eyeY);
      if (isOut) {
        final Paint x = Paint()
          ..color = Color.lerp(glowColor, _ink, 0.35)!
          ..strokeWidth = w * 0.040
          ..strokeCap = StrokeCap.round;
        final double r = w * 0.072;
        canvas.drawLine(centre.translate(-r, -r), centre.translate(r, r), x);
        canvas.drawLine(centre.translate(r, -r), centre.translate(-r, r), x);
        continue;
      }
      // A killer narrows and tilts the eyes inward, so it reads as looking at
      // you even before the grin.
      final double hh = isKiller ? eyeH * 0.62 : eyeH;
      final double ww = isKiller ? eyeW * 1.05 : eyeW;
      if (isKiller) {
        canvas.save();
        canvas.translate(centre.dx, centre.dy);
        canvas.rotate(sign * 0.22);
        canvas.translate(-centre.dx, -centre.dy);
      }
      final RRect rr = RRect.fromRectAndRadius(
        Rect.fromCenter(center: centre, width: ww, height: hh),
        Radius.circular(hh * 0.5),
      );
      if (!onDark) {
        canvas.drawRRect(
          rr.inflate(w * 0.028),
          Paint()
            ..color = glowColor.withValues(alpha: 0.42)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.045),
        );
      }
      canvas.drawRRect(rr, Paint()..color = glowColor);
      if (isKiller) canvas.restore();
    }
  }

  void _mouth(Canvas canvas, double w, double h) {
    if (isOut) return;
    final Paint line = Paint()..color = _warm;
    if (isKiller) {
      _brow(canvas, w, h, line);
      return;
    }
    // A warm, small smile: one stroke, so it still lands at 34px.
    final double y = h * 0.552;
    final Path smile = Path()
      ..moveTo(w * 0.40, y)
      ..quadraticBezierTo(w * 0.50, y + h * 0.042, w * 0.60, y);
    canvas.drawPath(
      smile,
      line
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.042
        ..strokeCap = StrokeCap.round,
    );
  }

  /// The killer's face: angry brows slanting down over the narrowed eyes,
  /// and a thin grin. The anger sits in the brows, so it still reads at 34px.
  void _brow(Canvas canvas, double w, double h, Paint line) {
    final Paint stroke = Paint()
      ..color = line.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.042
      ..strokeCap = StrokeCap.round;
    for (final double sign in <double>[-1, 1]) {
      final Path brow = Path()
        ..moveTo(w * 0.50 + sign * w * 0.175, h * 0.345)
        ..lineTo(w * 0.50 + sign * w * 0.060, h * 0.385);
      canvas.drawPath(brow, stroke);
    }
    final Path grin = Path()
      ..moveTo(w * 0.38, h * 0.570)
      ..quadraticBezierTo(w * 0.50, h * 0.610, w * 0.63, h * 0.560);
    canvas.drawPath(
      grin,
      Paint()
        ..color = line.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.036
        ..strokeCap = StrokeCap.round,
    );
  }

  // ------------------------------------------------------------- helpers
  Paint _grad(Rect rect, Color light, Color body, Color shade) {
    return Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: <Color>[light, body, shade],
        stops: const <double>[0.0, 0.55, 1.0],
      ).createShader(rect);
  }

  void _edge(Canvas canvas, Path path, Color edge, double w) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.018
        ..strokeJoin = StrokeJoin.round
        ..color = edge,
    );
  }

  void _rim(Canvas canvas, Path path, Color neon, double w) {
    if (neon.a == 0) return;
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05
        ..strokeJoin = StrokeJoin.round
        ..color = neon.withValues(alpha: 0.50)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, w * 0.05),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.011
        ..strokeJoin = StrokeJoin.round
        ..color = neon.withValues(alpha: 0.75),
    );
  }

  @override
  bool shouldRepaint(_GhamzaCharacterPainter old) =>
      old.color != color ||
      old.isOut != isOut ||
      old.isKiller != isKiller ||
      old.onDark != onDark;
}

/// The warm paper card every غمزة screen is built on.
class GhamzaPaper extends StatelessWidget {
  const GhamzaPaper({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.radius = 26,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: GhamzaColors.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: GhamzaColors.surfaceEdge),
        boxShadow: GhamzaColors.paperShadow,
      ),
      child: child,
    );
  }
}

/// The one primary action on a screen.
class GhamzaPrimaryButton extends StatelessWidget {
  const GhamzaPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = GhamzaColors.accent,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onPressed != null;
    final Color base = enabled ? color : GhamzaColors.surfaceSunk;
    return Opacity(
      opacity: enabled ? 1 : 0.75,
      child: Material(
        color: base,
        borderRadius: BorderRadius.circular(20),
        elevation: 0,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onPressed,
          child: Container(
            height: 56,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 22),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: enabled
                    ? (color == GhamzaColors.accent
                          ? GhamzaColors.accentGradient
                          : <Color>[
                              color,
                              Color.lerp(color, Colors.black, 0.32)!,
                            ])
                    : <Color>[
                        GhamzaColors.surfaceSunk,
                        GhamzaColors.surfaceSunk,
                      ],
              ),
              border: Border.all(
                color: GhamzaColors.accentGlow.withValues(
                  alpha: enabled ? 0.30 : 0.10,
                ),
              ),
              boxShadow: enabled
                  ? <BoxShadow>[
                      BoxShadow(
                        color: base.withValues(alpha: 0.32),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : null,
            ),
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  Icon(
                    icon,
                    color: enabled ? Colors.white : GhamzaColors.textMuted,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: GhamzaType.family,
                      color: enabled ? Colors.white : GhamzaColors.textMuted,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A quieter outlined action.
class GhamzaGhostButton extends StatelessWidget {
  const GhamzaGhostButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.color = GhamzaColors.textPrimary,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onPressed,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: color.withValues(alpha: 0.35), width: 1.4),
            color: GhamzaColors.surface.withValues(alpha: 0.75),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (icon != null) ...<Widget>[
                Icon(icon, color: color, size: 18),
                const SizedBox(width: 8),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: GhamzaType.family,
                  color: color,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small pill badge (counts, "جديد", seat numbers).
class GhamzaBadge extends StatelessWidget {
  const GhamzaBadge({
    super.key,
    required this.label,
    this.color = GhamzaColors.accent,
    this.filled = false,
  });

  final String label;
  final Color color;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: filled ? color : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: color.withValues(alpha: filled ? 1 : 0.28)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: GhamzaType.family,
          fontSize: 11.5,
          fontWeight: FontWeight.w800,
          color: filled ? Colors.white : color,
        ),
      ),
    );
  }
}

/// The shared screen shell: mint wash, optional soft blobs in the corners.
class GhamzaBackdrop extends StatelessWidget {
  const GhamzaBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: GhamzaColors.backdrop,
      child: Stack(
        children: <Widget>[
          Positioned(
            top: -70,
            left: -50,
            child: _softCircle(
              190,
              GhamzaColors.accentStart.withValues(alpha: 0.14),
            ),
          ),
          Positioned(
            bottom: -90,
            right: -60,
            child: _softCircle(
              230,
              GhamzaColors.accentEnd.withValues(alpha: 0.18),
            ),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }

  Widget _softCircle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

