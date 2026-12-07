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
class GhamzaBlob extends StatelessWidget {
  const GhamzaBlob({
    super.key,
    required this.color,
    this.size = 64,
    this.isOut = false,
    this.isWinking = false,
    this.clasped = false,
  });

  final Color color;
  final double size;
  final bool isOut;
  final bool isWinking;
  final bool clasped;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size * 1.3,
      child: CustomPaint(
        painter: _GhamzaBlobPainter(
          color: color,
          isOut: isOut,
          isWinking: isWinking,
          clasped: clasped,
        ),
      ),
    );
  }
}

class _GhamzaBlobPainter extends CustomPainter {
  _GhamzaBlobPainter({
    required this.color,
    required this.isOut,
    required this.isWinking,
    required this.clasped,
  });

  final Color color;
  final bool isOut;
  final bool isWinking;
  final bool clasped;

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Color body = isOut
        ? Color.lerp(color, GhamzaColors.textMuted, 0.78)!
        : color;
    final Color edge = Color.lerp(body, const Color(0xFF07060B), 0.30)!;

    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.975),
        width: w * 0.62,
        height: h * 0.07,
      ),
      Paint()..color = const Color(0xFF000000).withValues(alpha: 0.35),
    );

    // Body: an arch on top, softly rounded at the bottom.
    final double topRadius = w / 2;
    final double bottomRadius = w * 0.22;
    final Rect bodyRect = Rect.fromLTWH(0, h * 0.06, w, h * 0.88);
    final RRect rrect = RRect.fromRectAndCorners(
      bodyRect,
      topLeft: Radius.circular(topRadius),
      topRight: Radius.circular(topRadius),
      bottomLeft: Radius.circular(bottomRadius),
      bottomRight: Radius.circular(bottomRadius),
    );
    final Path path = Path()..addRRect(rrect);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color.lerp(body, Colors.white, 0.14)!,
            body,
            Color.lerp(body, Colors.black, 0.06)!,
          ],
        ).createShader(bodyRect),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.028
        ..color = edge,
    );

    // A soft highlight along the top-left of the body.
    canvas.save();
    canvas.clipPath(path);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.34, h * 0.24),
        width: w * 0.42,
        height: h * 0.24,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.13),
    );
    canvas.restore();

    // Arms: crossed over the belly when the player has been winked.
    if (clasped) {
      final Paint arm = Paint()
        ..color = edge
        ..strokeWidth = w * 0.075
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(
        Offset(w * 0.16, h * 0.72),
        Offset(w * 0.84, h * 0.84),
        arm,
      );
      canvas.drawLine(
        Offset(w * 0.84, h * 0.72),
        Offset(w * 0.16, h * 0.84),
        arm,
      );
    }

    final double eyeY = h * 0.40;
    final double eyeDx = w * 0.19;
    final double eyeRx = w * 0.155;
    final double eyeRy = w * 0.185;

    if (isOut) {
      final Paint x = Paint()
        ..color = const Color(0xFF0B0910)
        ..strokeWidth = w * 0.05
        ..strokeCap = StrokeCap.round;
      for (final double dx in <double>[-eyeDx, eyeDx]) {
        final Offset c = Offset(w / 2 + dx, eyeY);
        final double r = w * 0.10;
        canvas.drawLine(c.translate(-r, -r), c.translate(r, r), x);
        canvas.drawLine(c.translate(r, -r), c.translate(-r, r), x);
      }
      return;
    }

    for (int i = 0; i < 2; i++) {
      final bool left = i == 0;
      final Offset center = Offset(w / 2 + (left ? -eyeDx : eyeDx), eyeY);
      if (isWinking && !left) {
        // Closed, happy eye.
        final Paint lid = Paint()
          ..color = const Color(0xFF0B0910)
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * 0.045
          ..strokeCap = StrokeCap.round;
        final Path arc = Path()
          ..moveTo(center.dx - eyeRx * 0.9, center.dy)
          ..quadraticBezierTo(
            center.dx,
            center.dy + eyeRy * 0.75,
            center.dx + eyeRx * 0.9,
            center.dy,
          );
        canvas.drawPath(arc, lid);
        continue;
      }
      canvas.drawOval(
        Rect.fromCenter(
          center: center,
          width: eyeRx * 2,
          height: eyeRy * 2,
        ),
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(
        center,
        w * 0.075,
        Paint()..color = const Color(0xFF0B0910),
      );
      canvas.drawCircle(
        center.translate(-w * 0.026, -w * 0.03),
        w * 0.026,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
    }
  }

  @override
  bool shouldRepaint(_GhamzaBlobPainter old) =>
      old.color != color ||
      old.isOut != isOut ||
      old.isWinking != isWinking ||
      old.clasped != clasped;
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

/// The little eye used as غمزة's mark: a wink in a rounded tile.
class GhamzaEyeMark extends StatelessWidget {
  const GhamzaEyeMark({super.key, this.size = 64, this.color = GhamzaColors.accent});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.34),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: color.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Center(
        child: SizedBox(
          width: size * 0.58,
          height: size * 0.58,
          child: CustomPaint(painter: _GhamzaEyePainter()),
        ),
      ),
    );
  }
}

class _GhamzaEyePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final Paint p = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.13
      ..strokeCap = StrokeCap.round;
    final Path eye = Path()
      ..moveTo(0, size.height * 0.5)
      ..quadraticBezierTo(
        size.width * 0.5,
        -size.height * 0.12,
        size.width,
        size.height * 0.5,
      )
      ..quadraticBezierTo(
        size.width * 0.5,
        size.height * 1.12,
        0,
        size.height * 0.5,
      )
      ..close();
    canvas.drawPath(eye, p);
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.5),
      size.width * 0.13,
      Paint()..color = Colors.white,
    );
    // Wink lashes.
    canvas.drawLine(
      Offset(size.width * 0.86, size.height * 0.28),
      Offset(size.width * 1.02, size.height * 0.12),
      p,
    );
  }

  @override
  bool shouldRepaint(_GhamzaEyePainter oldDelegate) => false;
}
