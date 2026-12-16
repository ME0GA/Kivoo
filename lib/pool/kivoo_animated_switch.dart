import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Kivoo's animated switch, matching the Code XR switch reel Youssef shared:
/// a wide rounded-rectangle track (not a full pill, ~2:1) with a large
/// rounded-SQUARE knob that slides across without resizing. Inside the knob
/// a dotted/pixel-grid icon: OFF is a white dotted crescent moon with tiny
/// sparkles on a dark slate knob with a blue neon glow on its left/bottom
/// edges; ON is a black dotted sun on a white knob with a warm orange halo
/// on its right edge. Toggling scatters the icon's dots into a particle
/// swarm mid-travel while every colour cross-fades dark<->light, then the
/// dots re-coalesce into the other icon. Direction follows the ambient
/// [Directionality], so in Arabic ON travels to the left; moon=OFF/dark and
/// sun=ON/light semantics never change. No ON/OFF text labels.
class KivooAnimatedSwitch extends StatefulWidget {
  const KivooAnimatedSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.width = 88,
    this.height = 44,
  });

  final bool value;
  final ValueChanged<bool> onChanged;
  final double width;
  final double height;

  @override
  State<KivooAnimatedSwitch> createState() => _KivooAnimatedSwitchState();
}

class _KivooAnimatedSwitchState extends State<KivooAnimatedSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
    value: widget.value ? 1 : 0,
  );

  @override
  void didUpdateWidget(KivooAnimatedSwitch old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) {
      if (widget.value) {
        _c.forward();
      } else {
        _c.reverse();
      }
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool rtl = Directionality.of(context) == TextDirection.rtl;
    return Semantics(
      toggled: widget.value,
      button: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => widget.onChanged(!widget.value),
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (BuildContext context, Widget? child) {
              return CustomPaint(
                size: Size(widget.width, widget.height),
                painter: _SwitchPainter(t: _c.value, rtl: rtl),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One icon dot's journey: moon position -> scattered particle -> sun
/// position, all relative to the knob centre in icon-box units (-1..1).
class _Dot {
  const _Dot(this.moon, this.scatter, this.sun);
  final Offset moon;
  final Offset scatter;
  final Offset sun;
}

class _SwitchPainter extends CustomPainter {
  const _SwitchPainter({required this.t, required this.rtl});

  /// 0 = OFF (dark, moon), 1 = ON (light, sun).
  final double t;
  final bool rtl;

  static const Color _trackDark = Color(0xFF0C0D10);
  static const Color _trackLight = Color(0xFFF6F4F0);
  static const Color _knobDarkTop = Color(0xFF3D434F);
  static const Color _knobDarkBottom = Color(0xFF16191F);
  static const Color _knobLightTop = Color(0xFFFFFFFF);
  static const Color _knobLightBottom = Color(0xFFF0ECE4);
  static const Color _glowBlue = Color(0xFF6FB1FF);
  static const Color _glowOrange = Color(0xFFFF9A2A);
  static const Color _dotDark = Color(0xFF141414);

  /// Deterministic dot set, built once. Moon and sun grids are resampled to
  /// the same count so every dot has a moon home, a scatter point and a sun
  /// home.
  static final List<_Dot> _dots = _buildDots();

  static List<_Dot> _buildDots() {
    const int n = 72;
    const int grid = 12; // dot centres at -1..1 in steps of 2/(grid-1)... see below
    final List<Offset> moon = <Offset>[];
    final List<Offset> sun = <Offset>[];
    for (int i = 0; i < grid; i++) {
      for (int j = 0; j < grid; j++) {
        final double x = -1 + 2 * i / (grid - 1);
        final double y = -1 + 2 * j / (grid - 1);
        final Offset p = Offset(x, y);
        // Crescent moon: inside the outer circle, outside the bite circle
        // shifted upper-right, so the crescent opens to the upper-right.
        final bool inMoon = p.distance <= 0.92 &&
            (p - const Offset(0.38, -0.30)).distance > 0.66;
        if (inMoon) moon.add(p);
        // Sun core: filled dotted circle.
        if (p.distance <= 0.52) sun.add(p);
      }
    }
    // Sun rays: 8 directions, two dots each.
    for (int k = 0; k < 8; k++) {
      final double a = k * math.pi / 4;
      for (final double r in <double>[0.76, 0.96]) {
        sun.add(Offset(math.cos(a) * r, math.sin(a) * r));
      }
    }
    // Moon sparkles: tiny dots upper-right of the crescent.
    moon.addAll(const <Offset>[
      Offset(0.78, -0.86),
      Offset(0.98, -0.52),
      Offset(0.62, -0.62),
      Offset(0.92, -0.94),
    ]);

    Offset sample(List<Offset> pts, int i) =>
        pts[(i * pts.length / n).floor().clamp(0, pts.length - 1)];

    final math.Random rng = math.Random(7);
    return List<_Dot>.generate(n, (int i) {
      // Seeded scatter: a cloud biased toward the travel direction (+x in
      // LTR), wider than tall, roughly knob-sized.
      final double a = rng.nextDouble() * math.pi * 2;
      final double r = math.sqrt(rng.nextDouble());
      final Offset scatter = Offset(
        0.70 + math.cos(a) * r * 2.20,
        math.sin(a) * r * 1.60,
      );
      return _Dot(sample(moon, i), scatter, sample(sun, i));
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final double dir = rtl ? -1 : 1;
    final double tt = t.clamp(0.0, 1.0);
    // Colour cross-fade follows the whole trip; the knob starts moving a
    // beat after the dots begin scattering and lands as they re-form.
    final double c = Curves.easeInOut.transform(tt);
    final double knobP = Curves.easeInOut
        .transform(((tt - 0.08) / 0.84).clamp(0.0, 1.0));
    final double scatterAmt = math.sin(math.pi * tt);

    // Geometry, reel proportions: track radius ~38/135 of height, knob a
    // rounded square nearly filling the height, radius ~30/130 of itself.
    final double trackRadius = h * 0.28;
    final RRect track = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(trackRadius),
    );
    final double inset = h * 0.035;
    final double knobSize = h - inset * 2;
    final double knobRadius = knobSize * 0.23;
    final double travel = w - inset * 2 - knobSize;
    final double knobLeft = inset + travel * (rtl ? 1 - knobP : knobP);
    final Rect knobRect = Rect.fromLTWH(knobLeft, inset, knobSize, knobSize);
    final RRect knob = RRect.fromRectAndRadius(
      knobRect,
      Radius.circular(knobRadius),
    );
    final Offset knobC = knobRect.center;

    final Color glowColor = Color.lerp(_glowBlue, _glowOrange, c)!;
    // Glow sits on the outer/bottom edges: left+bottom when OFF (dark),
    // right+bottom-right when ON (light); intensifies mid-toggle.
    final double glowSide = dir * (c * 2 - 1); // -dir at OFF, +dir at ON

    // Track soft drop shadow.
    canvas.drawRRect(
      track.shift(Offset(0, h * 0.045)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.50 - 0.32 * c)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, h * 0.09),
    );

    // Halo spilling out of the knob onto the track/background.
    canvas.drawRRect(
      knob.shift(Offset(glowSide * knobSize * 0.10, knobSize * 0.07)).inflate(knobSize * 0.03),
      Paint()
        ..color = glowColor.withValues(alpha: 0.55 + 0.35 * scatterAmt)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, knobSize * 0.16),
    );

    // Track: near-black -> white. Empty half stays plain.
    canvas.drawRRect(
      track,
      Paint()..color = Color.lerp(_trackDark, _trackLight, c)!,
    );
    canvas.drawRRect(
      track.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = Color.lerp(
          Colors.white.withValues(alpha: 0.07),
          Colors.black.withValues(alpha: 0.06),
          c,
        )!,
    );

    // Knob body: dark slate gradient (lighter at top) -> white.
    canvas.drawRRect(
      knob,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color.lerp(_knobDarkTop, _knobLightTop, c)!,
            Color.lerp(_knobDarkBottom, _knobLightBottom, c)!,
          ],
        ).createShader(knobRect),
    );

    // Warm orange wash on the knob's outer edge when ON.
    if (c > 0.02) {
      canvas.save();
      canvas.clipRRect(knob);
      final Offset washC = knobC + Offset(glowSide * knobSize * 0.52, knobSize * 0.18);
      canvas.drawCircle(
        washC,
        knobSize * 0.62,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              _glowOrange.withValues(alpha: 0.36 * c),
              _glowOrange.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: washC, radius: knobSize * 0.62)),
      );
      canvas.restore();
    }

    // Neon edge light on the glow side of the knob (blue left/bottom OFF,
    // orange right/bottom ON).
    canvas.drawRRect(
      knob.deflate(0.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (knobSize * 0.035).clamp(1.2, 6.0)
        ..shader = LinearGradient(
          begin: Alignment(-glowSide, -0.7),
          end: Alignment(glowSide, 0.7),
          colors: <Color>[
            glowColor.withValues(alpha: 0),
            glowColor.withValues(alpha: 0.85),
          ],
        ).createShader(knobRect),
    );

    // Dotted icon / particle swarm. Icon box ~half the knob so the dots
    // stay legible at settings size; dots travel moon -> scatter -> sun.
    final double iconHalf = knobSize * 0.26;
    final double dotR =
        (iconHalf * 2 / 12 * 0.34 * (1 + 0.55 * scatterAmt)).clamp(0.55, 9.0);
    final Paint dotPaint = Paint()
      ..color = Color.lerp(Colors.white, _dotDark, c)!;
    final double first = Curves.easeOut.transform((tt * 2).clamp(0.0, 1.0));
    final double second =
        Curves.easeInOut.transform(((tt - 0.5) * 2).clamp(0.0, 1.0));
    for (final _Dot d in _dots) {
      final Offset mid = Offset.lerp(d.moon, d.scatter, first)!;
      final Offset p = Offset.lerp(mid, d.sun, second)!;
      canvas.drawCircle(
        knobC + Offset(p.dx * iconHalf * dir, p.dy * iconHalf),
        dotR,
        dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_SwitchPainter old) => old.t != t || old.rtl != rtl;
}
