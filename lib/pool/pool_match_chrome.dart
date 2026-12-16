import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import 'pool_table_view.dart';

/// Kivoo's own match chrome (v52 originality redesign).
///
/// The reference game's layout — long black name bars, a row of dark
/// ball sockets, a square prize box between square avatars, a grey
/// power ruler on the right, a cue strip on the left, a green menu
/// square — is deliberately gone. In its place:
///
/// - two floating angled glass player docks in the top corners,
///   circular avatar with a level badge on the ring, pocketed balls
///   as a small cluster of real ball dots;
/// - a circular gold-rimmed pot medallion top-centre carrying the
///   elapsed timer under it;
/// - a curved segmented power arc in a bottom corner;
/// - a circular fine-aim dial in the opposite bottom corner;
/// - glass orb buttons for menu / spin / cue.
///
/// Violet, black and gold throughout, frosted glass over the hall.
abstract final class KivooChrome {
  static const violet = Color(0xFF9B4DFF);
  static const deepViolet = Color(0xFF42245B);
  static const gold = Color(0xFFFFD477);
  static const ink = Color(0xFF140D22);
}

/// Frosted-glass panel with an angled (chamfered) outer corner, the
/// dock silhouette. [flip] mirrors the chamfer for the right dock.
class _DockClipper extends CustomClipper<Path> {
  const _DockClipper({required this.flip, required this.chamfer});
  final bool flip;
  final double chamfer;

  @override
  Path getClip(Size size) {
    final c = chamfer;
    final r = 18.0;
    final p = Path();
    if (!flip) {
      // Chamfer on the bottom-right (inner-bottom) corner.
      p.moveTo(r, 0);
      p.lineTo(size.width - r, 0);
      p.quadraticBezierTo(size.width, 0, size.width, r);
      p.lineTo(size.width, size.height - c);
      p.lineTo(size.width - c, size.height);
      p.lineTo(r, size.height);
      p.quadraticBezierTo(0, size.height, 0, size.height - r);
      p.lineTo(0, r);
      p.quadraticBezierTo(0, 0, r, 0);
    } else {
      // Chamfer on the bottom-left (inner-bottom) corner.
      p.moveTo(r, 0);
      p.lineTo(size.width - r, 0);
      p.quadraticBezierTo(size.width, 0, size.width, r);
      p.lineTo(size.width, size.height - r);
      p.quadraticBezierTo(
          size.width, size.height, size.width - r, size.height);
      p.lineTo(c, size.height);
      p.lineTo(0, size.height - c);
      p.lineTo(0, r);
      p.quadraticBezierTo(0, 0, r, 0);
    }
    return p..close();
  }

  @override
  bool shouldReclip(_DockClipper old) =>
      old.flip != flip || old.chamfer != chamfer;
}

class _DockBorderPainter extends CustomPainter {
  const _DockBorderPainter({
    required this.flip,
    required this.chamfer,
    required this.color,
    required this.width,
  });
  final bool flip;
  final double chamfer;
  final Color color;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final path = _DockClipper(flip: flip, chamfer: chamfer).getClip(size);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
  }

  @override
  bool shouldRepaint(_DockBorderPainter old) =>
      old.flip != flip ||
      old.chamfer != chamfer ||
      old.color != color ||
      old.width != width;
}

/// One player's floating dock. [alignRight] puts the avatar on the
/// right (opponent dock, top-right corner) and mirrors the chamfer.
class KivooPlayerDock extends StatelessWidget {
  const KivooPlayerDock({
    super.key,
    required this.name,
    required this.levelLabel,
    required this.avatar,
    required this.division,
    required this.pocketed,
    required this.isTurn,
    this.alignRight = false,
    this.subtitle,
    this.openLabel,
    this.onTap,
    this.scale = 1,
  });

  final String name;

  /// Real level text, or a dash / badge when there is no level.
  final String levelLabel;

  /// The avatar art, clipped into the dock's circle by the dock.
  final Widget avatar;

  /// The player's full division: their 7 group balls + the 8, in
  /// order. Empty before groups are assigned (open table) — the dock
  /// then shows [openLabel] instead of inventing a division.
  final List<int> division;

  /// Which of [division] are already pocketed. Remaining balls render
  /// full-colour, pocketed ones faded with a gold ring, so what is
  /// left to clear reads at a glance.
  final Set<int> pocketed;

  /// Shown in the division row on an open table.
  final String? openLabel;
  final bool isTurn;
  final bool alignRight;
  final String? subtitle;
  final VoidCallback? onTap;

  /// Overall size multiplier (the local screen's du-based bar uses a
  /// compact dock).
  final double scale;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    final ringColor = isTurn ? KivooChrome.gold : KivooChrome.violet;
    final avatarStack = SizedBox(
      width: 76 * s,
      height: 76 * s,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 72 * s,
            height: 72 * s,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  ringColor,
                  KivooChrome.deepViolet,
                  KivooChrome.gold,
                  ringColor,
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: ringColor.withValues(alpha: isTurn ? 0.65 : 0.30),
                  blurRadius: isTurn ? 18 : 8,
                  spreadRadius: isTurn ? 1.5 : 0,
                ),
              ],
            ),
            padding: EdgeInsets.all(3.2 * s),
            child: ClipOval(child: avatar),
          ),
          // Level badge riding the ring, bottom-inner side.
          Positioned(
            bottom: -2 * s,
            left: alignRight ? null : 44 * s,
            right: alignRight ? 44 * s : null,
            child: Container(
              constraints: BoxConstraints(minWidth: 30 * s),
              height: 24 * s,
              padding: EdgeInsets.symmetric(horizontal: 6 * s),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFE9B0), Color(0xFFF6C453)],
                ),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: KivooChrome.ink, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.45),
                    blurRadius: 5,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                levelLabel,
                style: TextStyle(
                  color: const Color(0xFF201600),
                  fontSize: 13 * s,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final textColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          alignRight ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: isTurn ? Colors.white : Colors.white.withValues(alpha: 0.72),
            fontSize: 20 * s,
            fontWeight: FontWeight.w900,
            height: 1.05,
            shadows: const [Shadow(color: Colors.black54, blurRadius: 3)],
          ),
        ),
        if (subtitle != null)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooChrome.gold.withValues(alpha: 0.92),
              fontSize: 13 * s,
              fontWeight: FontWeight.w800,
              height: 1.2,
            ),
          ),
      ],
    );

    // The division arc: the player's 7 group balls + the 8 across
    // the dock's full width, gently arced. Remaining balls are
    // full-colour; pocketed ones fade under a gold ring, so what is
    // left to clear is what pops. Open table shows its label instead
    // of an invented division.
    final divisionRow = SizedBox(
      height: 36 * s,
      child: division.isEmpty
          ? Align(
              alignment:
                  alignRight ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                padding: EdgeInsets.symmetric(
                    horizontal: 12 * s, vertical: 5 * s),
                decoration: BoxDecoration(
                  color: KivooChrome.violet.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: KivooChrome.violet.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  openLabel ?? '',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13 * s,
                    fontWeight: FontWeight.w800,
                    height: 1,
                  ),
                ),
              ),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (var i = 0; i < division.length; i++)
                  Padding(
                    // Gentle arc: middle balls ride higher.
                    padding: EdgeInsets.only(
                      top: (3.5 - (i - (division.length - 1) / 2).abs())
                              .clamp(0, 3.5) *
                          1.6 *
                          s,
                    ),
                    child: PoolBallDot(
                      number: division[i],
                      size: 31 * s,
                      dimmed: pocketed.contains(division[i]),
                      ringGold: pocketed.contains(division[i]) ||
                          division[i] == 8,
                    ),
                  ),
              ],
            ),
    );

    final headerRow = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: alignRight
          ? [
              Flexible(child: textColumn),
              SizedBox(width: 12 * s),
              avatarStack,
            ]
          : [
              avatarStack,
              SizedBox(width: 12 * s),
              Flexible(child: textColumn),
            ],
    );

    final row = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        headerRow,
        SizedBox(height: 7 * s),
        divisionRow,
      ],
    );

    final dock = SizedBox(
      width: 348 * s,
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: _DockClipper(flip: alignRight, chamfer: 26 * s),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: alignRight
                          ? Alignment.topRight
                          : Alignment.topLeft,
                      end: alignRight
                          ? Alignment.bottomLeft
                          : Alignment.bottomRight,
                      colors: [
                        const Color(0xFF2A1745).withValues(alpha: 0.88),
                        KivooChrome.ink.withValues(alpha: 0.82),
                        const Color(0xFF0B0805).withValues(alpha: 0.78),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: CustomPaint(
              painter: _DockBorderPainter(
                flip: alignRight,
                chamfer: 26 * s,
                color: isTurn
                    ? KivooChrome.gold.withValues(alpha: 0.9)
                    : KivooChrome.violet.withValues(alpha: 0.55),
                width: isTurn ? 2.2 : 1.4,
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              (alignRight ? 20 : 14) * s,
              10 * s,
              (alignRight ? 14 : 20) * s,
              12 * s,
            ),
            child: row,
          ),
        ],
      ),
    );
    if (onTap == null) return dock;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: dock,
    );
  }
}

/// Circular pot medallion, top-centre. The elapsed timer rides under
/// it as a small glass pill ([timer] is the caller's PoolMatchTimer).
class KivooPotMedallion extends StatelessWidget {
  const KivooPotMedallion({
    super.key,
    required this.amountLabel,
    this.timer,
    this.scale = 1,
  });

  /// Prize amount, or a title when there is no pot (solo modes).
  final String amountLabel;
  final Widget? timer;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final s = scale;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 104 * s,
          height: 104 * s,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const SweepGradient(
              colors: [
                KivooChrome.gold,
                Color(0xFFB45309),
                KivooChrome.violet,
                KivooChrome.gold,
              ],
            ),
            boxShadow: [
              BoxShadow(
                color: KivooChrome.gold.withValues(alpha: 0.35),
                blurRadius: 18,
                spreadRadius: 1,
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 10,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: EdgeInsets.all(3.5 * s),
          child: Container(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                center: Alignment(-0.3, -0.4),
                radius: 1.15,
                colors: [Color(0xFF3B2166), KivooChrome.ink],
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset(
                  'assets/hub/pill_coins.png',
                  width: 40 * s,
                  height: 34 * s,
                  fit: BoxFit.contain,
                ),
                Text(
                  amountLabel,
                  maxLines: 1,
                  style: TextStyle(
                    color: KivooChrome.gold,
                    fontSize: 24 * s,
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (timer != null) ...[
          SizedBox(height: 6 * s),
          timer!,
        ],
      ],
    );
  }
}

/// Round frosted-glass orb button (menu, spin, cue, back…).
class KivooGlassOrb extends StatelessWidget {
  const KivooGlassOrb({
    super.key,
    required this.child,
    required this.onTap,
    this.size = 56,
    this.tooltip,
    this.accent = KivooChrome.violet,
    this.dimWhenDisabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double size;
  final String? tooltip;
  final Color accent;

  /// False for orbs whose tap is handled by a parent (popup menu).
  final bool dimWhenDisabled;

  @override
  Widget build(BuildContext context) {
    final orb = Opacity(
      opacity: onTap == null && dimWhenDisabled ? 0.45 : 1,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            center: const Alignment(-0.35, -0.45),
            radius: 1.2,
            colors: [
              const Color(0xFF3B2166).withValues(alpha: 0.92),
              KivooChrome.ink.withValues(alpha: 0.88),
            ],
          ),
          border: Border.all(color: accent.withValues(alpha: 0.75), width: 1.6),
          boxShadow: [
            BoxShadow(
              color: accent.withValues(alpha: 0.35),
              blurRadius: 12,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        alignment: Alignment.center,
        child: child,
      ),
    );
    final target = GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: orb,
    );
    return tooltip == null ? target : Tooltip(message: tooltip!, child: target);
  }
}

/// Segmented power arc for a bottom corner. Dragging vertically (or
/// around the arc) sets power through [onChanged]; the gesture
/// semantics are the caller's existing ones — this widget only
/// reports the value, exactly like the old ruler did.
class KivooPowerArc extends StatelessWidget {
  const KivooPowerArc({
    super.key,
    required this.power,
    required this.enabled,
    required this.onChanged,
    this.size = 168,
    this.mirror = false,
  });

  final double power;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final double size;

  /// True when the arc sits in the bottom-left corner.
  final bool mirror;

  void _setFromLocal(Offset local) {
    // Vertical drag is the primary mapping (bottom = soft, top =
    // full), matching the old ruler's muscle memory.
    onChanged((1 - local.dy / size).clamp(0.05, 1.0));
  }

  @override
  Widget build(BuildContext context) {
    final pct = (power.clamp(0.05, 1.0) * 100).round();
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragDown: enabled ? (d) => _setFromLocal(d.localPosition) : null,
      onVerticalDragUpdate:
          enabled ? (d) => _setFromLocal(d.localPosition) : null,
      onPanDown: enabled ? (d) => _setFromLocal(d.localPosition) : null,
      onPanUpdate: enabled ? (d) => _setFromLocal(d.localPosition) : null,
      child: Opacity(
        opacity: enabled ? 1 : 0.55,
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: Size.square(size),
                painter: _PowerArcPainter(power: power, mirror: mirror),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.bolt_rounded,
                    size: size * 0.20,
                    color: KivooChrome.gold,
                  ),
                  Text(
                    '$pct%',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: size * 0.17,
                      fontWeight: FontWeight.w900,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PowerArcPainter extends CustomPainter {
  const _PowerArcPainter({required this.power, required this.mirror});
  final double power;
  final bool mirror;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.42;
    // Glass disc behind the arc.
    canvas.drawCircle(
      c,
      size.width * 0.36,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1.2,
          colors: [Color(0xE63B2166), Color(0xE0140D22)],
        ).createShader(Rect.fromCircle(center: c, radius: size.width * 0.36)),
    );
    canvas.drawCircle(
      c,
      size.width * 0.36,
      Paint()
        ..color = KivooChrome.violet.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    // Segmented arc: 24 segments sweeping 240 degrees, opening at
    // the bottom. Lit segments run violet -> gold -> red.
    const segments = 24;
    const sweep = math.pi * 4 / 3; // 240 degrees
    final start = math.pi / 2 + (math.pi * 2 - sweep) / 2;
    final lit = (power.clamp(0.0, 1.0) * segments).round();
    for (var i = 0; i < segments; i++) {
      final t = i / (segments - 1);
      final angle = mirror
          ? math.pi - (start + sweep * t)
          : start + sweep * t;
      final inner = r * 0.82;
      final outer = r * (i % 6 == 5 ? 1.08 : 1.0);
      final p0 = c + Offset(math.cos(angle) * inner, math.sin(angle) * inner);
      final p1 = c + Offset(math.cos(angle) * outer, math.sin(angle) * outer);
      final color = i < lit
          ? Color.lerp(
              KivooChrome.violet,
              t < 0.62
                  ? KivooChrome.gold
                  : const Color(0xFFEF4444),
              t < 0.62 ? t / 0.62 : (t - 0.62) / 0.38,
            )!
          : Colors.white.withValues(alpha: 0.14);
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..color = color
          ..strokeWidth = size.width * 0.045
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_PowerArcPainter old) =>
      old.power != power || old.mirror != mirror;
}

/// Circular fine-aim dial for the opposite bottom corner: a tick
/// ring with a cue glyph through the middle. Vertical drag (or drag
/// around the ring) reports pixel deltas through [onDragDelta]; the
/// caller turns them into aim-angle change with its existing rate.
class KivooAimDial extends StatelessWidget {
  const KivooAimDial({
    super.key,
    required this.enabled,
    required this.onDragDelta,
    this.onNudgeUp,
    this.onNudgeDown,
    this.size = 140,
  });

  final bool enabled;
  final ValueChanged<double> onDragDelta;
  final VoidCallback? onNudgeUp;
  final VoidCallback? onNudgeDown;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate:
                  enabled ? (d) => onDragDelta(d.delta.dy) : null,
              onPanUpdate: enabled ? (d) => onDragDelta(d.delta.dy) : null,
              child: CustomPaint(
                size: Size.square(size),
                painter: const _AimDialPainter(),
              ),
            ),
            // Nudge arrows on the ring's vertical axis.
            Positioned(
              top: 0,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: BoxConstraints(
                  minWidth: size * 0.30,
                  minHeight: size * 0.26,
                ),
                icon: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: KivooChrome.gold,
                  size: size * 0.20,
                ),
                onPressed: enabled ? onNudgeUp : null,
              ),
            ),
            Positioned(
              bottom: 0,
              child: IconButton(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: BoxConstraints(
                  minWidth: size * 0.30,
                  minHeight: size * 0.26,
                ),
                icon: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: KivooChrome.gold,
                  size: size * 0.20,
                ),
                onPressed: enabled ? onNudgeDown : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AimDialPainter extends CustomPainter {
  const _AimDialPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width * 0.46;
    // Glass disc.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.45),
          radius: 1.2,
          colors: [Color(0xE63B2166), Color(0xE0140D22)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    // Tick ring.
    const ticks = 36;
    for (var i = 0; i < ticks; i++) {
      final angle = i / ticks * math.pi * 2;
      final major = i % 9 == 0;
      final inner = r * (major ? 0.80 : 0.87);
      final outer = r * 0.96;
      canvas.drawLine(
        c + Offset(math.cos(angle) * inner, math.sin(angle) * inner),
        c + Offset(math.cos(angle) * outer, math.sin(angle) * outer),
        Paint()
          ..color = major
              ? KivooChrome.gold.withValues(alpha: 0.9)
              : Colors.white.withValues(alpha: 0.28)
          ..strokeWidth = major ? 2.6 : 1.6
          ..strokeCap = StrokeCap.round,
      );
    }
    canvas.drawCircle(
      c,
      r * 0.78,
      Paint()
        ..color = KivooChrome.violet.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    // Cue glyph diagonal through the centre, tip toward upper right.
    final tip = c + Offset(r * 0.52, -r * 0.52);
    final butt = c + Offset(-r * 0.58, r * 0.58);
    canvas.drawLine(
      butt,
      tip,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF42245B), Color(0xFF9B4DFF), Color(0xFFFFD477)],
        ).createShader(Rect.fromPoints(butt, tip))
        ..strokeWidth = size.width * 0.045
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(tip, size.width * 0.035,
        Paint()..color = const Color(0xFF6EC6FF));
    // Centre hub.
    canvas.drawCircle(
      c,
      size.width * 0.055,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.4),
          colors: [Color(0xFFFFE9B0), Color(0xFFF6C453)],
        ).createShader(
            Rect.fromCircle(center: c, radius: size.width * 0.055)),
    );
  }

  @override
  bool shouldRepaint(_AimDialPainter old) => false;
}
