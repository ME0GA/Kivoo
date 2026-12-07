import 'package:flutter/material.dart';

/// The look of غمزة: a soft mint table, warm paper cards and round blob
/// characters with big cartoon eyes — the reference video's world, redrawn in
/// Kivoo's type and spacing so it reads premium rather than clip-art.
class GhamzaColors {
  GhamzaColors._();

  // Background: two mint washes.
  static const Color bgTop = Color(0xFFEDF6F0);
  static const Color bgMid = Color(0xFFE2F0E7);
  static const Color bgBottom = Color(0xFFD3E7DB);

  // Paper cards.
  static const Color paper = Color(0xFFFCFAF4);
  static const Color paperEdge = Color(0xFFE7E0D2);
  static const Color paperSunk = Color(0xFFF4EFE4);

  // Ink.
  static const Color ink = Color(0xFF1C3A34);
  static const Color inkSoft = Color(0xFF5A7169);
  static const Color inkFaint = Color(0xFF8CA097);

  // The table.
  static const Color mat = Color(0xFFC58A5B);
  static const Color matDeep = Color(0xFFA96B3E);
  static const Color matEdge = Color(0xFF8E5730);
  static const Color cushion = Color(0xFFF8E9CE);
  static const Color cushionEdge = Color(0xFFE3CFAC);

  // Characters and accents.
  static const Color teal = Color(0xFF207066);
  static const Color tealDeep = Color(0xFF12544C);
  static const Color mint = Color(0xFFB9E3CE);
  static const Color amber = Color(0xFFEAB24A);
  static const Color slate = Color(0xFF3F5B5A);
  static const Color coral = Color(0xFFDB7C63);
  static const Color sage = Color(0xFF7FA893);
  static const Color killerRed = Color(0xFFC8453C);
  static const Color killerRedDeep = Color(0xFF982F28);
  static const Color gold = Color(0xFFF2C85B);

  /// One colour per seat, in seat order. The killer is NOT colour-coded: the
  /// colour only makes the characters easy to tell apart on the table.
  static const List<Color> seats = <Color>[
    teal,
    amber,
    slate,
    coral,
    sage,
    tealDeep,
    Color(0xFF6E8FBF),
    Color(0xFFB98B4E),
    Color(0xFF5E7F6B),
    Color(0xFF9A6A7A),
  ];

  static Color seatColor(int index) => seats[index % seats.length];

  /// Full-screen mint backdrop.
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
      color: const Color(0xFF1C3A34).withValues(alpha: 0.10),
      blurRadius: 18,
      offset: const Offset(0, 8),
    ),
  ];

  static List<BoxShadow> get paperShadow => <BoxShadow>[
    BoxShadow(
      color: const Color(0xFF1C3A34).withValues(alpha: 0.08),
      blurRadius: 24,
      offset: const Offset(0, 10),
    ),
    BoxShadow(
      color: const Color(0xFF1C3A34).withValues(alpha: 0.04),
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
    color: GhamzaColors.ink,
  );
  static const TextStyle title = TextStyle(
    fontFamily: family,
    fontSize: 24,
    height: 1.25,
    fontWeight: FontWeight.w800,
    color: GhamzaColors.ink,
  );
  static const TextStyle subtitle = TextStyle(
    fontFamily: family,
    fontSize: 16,
    height: 1.45,
    fontWeight: FontWeight.w700,
    color: GhamzaColors.ink,
  );
  static const TextStyle body = TextStyle(
    fontFamily: family,
    fontSize: 14.5,
    height: 1.6,
    fontWeight: FontWeight.w500,
    color: GhamzaColors.inkSoft,
  );
  static const TextStyle label = TextStyle(
    fontFamily: family,
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w700,
    color: GhamzaColors.inkSoft,
  );
  static const TextStyle caption = TextStyle(
    fontFamily: family,
    fontSize: 11.5,
    height: 1.4,
    fontWeight: FontWeight.w600,
    color: GhamzaColors.inkFaint,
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
        ? Color.lerp(color, const Color(0xFF9AA6A2), 0.72)!
        : color;
    final Color edge = Color.lerp(body, const Color(0xFF10211E), 0.22)!;

    // Ground shadow.
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w / 2, h * 0.975),
        width: w * 0.62,
        height: h * 0.07,
      ),
      Paint()..color = const Color(0xFF1C3A34).withValues(alpha: 0.12),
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
        ..color = const Color(0xFF3E4A47)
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
          ..color = const Color(0xFF10211E)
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
        Paint()..color = const Color(0xFF10211E),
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
        color: GhamzaColors.paper,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: GhamzaColors.paperEdge),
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
    this.color = GhamzaColors.teal,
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
    final Color base = enabled ? color : const Color(0xFFB7C6C0);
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
                colors: <Color>[
                  Color.lerp(base, Colors.white, 0.10)!,
                  base,
                ],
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
                  Icon(icon, color: Colors.white, size: 20),
                  const SizedBox(width: 8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: GhamzaType.family,
                      color: Colors.white,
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
    this.color = GhamzaColors.ink,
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
            color: Colors.white.withValues(alpha: 0.55),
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
    this.color = GhamzaColors.teal,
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
            child: _softCircle(190, GhamzaColors.mint.withValues(alpha: 0.55)),
          ),
          Positioned(
            bottom: -90,
            right: -60,
            child: _softCircle(230, GhamzaColors.mint.withValues(alpha: 0.45)),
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
  const GhamzaEyeMark({super.key, this.size = 64, this.color = GhamzaColors.teal});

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
