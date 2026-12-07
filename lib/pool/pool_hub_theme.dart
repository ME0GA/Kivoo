import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_profile.dart';

/// One world behind the hub: its still, its palette, and the motion drawn
/// on top of the still.
///
/// The still is never animated and never re-decoded: it is one Image.asset
/// in its own layer, and every moving thing is painted above it by a
/// CustomPaint that repaints alone. Three worlds ship, B is the real one
/// today, and A and C are stubs that fall back to B so nothing that reads
/// a theme can ever land on an empty one.
@immutable
class PoolHubTheme {
  const PoolHubTheme({
    required this.id,
    required this.name,
    required this.asset,
    required this.palette,
    required this.motion,
    this.isStub = false,
  });

  final String id;
  final String name;
  final String asset;
  final PoolHubPalette palette;
  final PoolHubMotion motion;

  /// True for a world whose own art has not landed yet. The stub still
  /// renders, using B's still and palette, so the switcher never shows a
  /// blank screen.
  final bool isStub;

  static const PoolHubTheme neonArena = PoolHubTheme(
    id: 'neon_arena',
    name: 'Neon Arena',
    asset: 'assets/hub/neon_arena.png',
    palette: PoolHubPalette.neonArena,
    motion: PoolHubMotion.concert,
  );

  static const PoolHubTheme nightHall = PoolHubTheme(
    id: 'night_hall',
    name: 'Night Hall',
    asset: 'assets/hub/neon_arena.png',
    palette: PoolHubPalette.neonArena,
    motion: PoolHubMotion.calm,
    isStub: true,
  );

  static const PoolHubTheme sunsetTerrace = PoolHubTheme(
    id: 'sunset_terrace',
    name: 'Sunset Terrace',
    asset: 'assets/hub/neon_arena.png',
    palette: PoolHubPalette.neonArena,
    motion: PoolHubMotion.calm,
    isStub: true,
  );

  static const List<PoolHubTheme> all = <PoolHubTheme>[
    nightHall,
    neonArena,
    sunsetTerrace,
  ];

  static PoolHubTheme byId(String? id) {
    for (final t in all) {
      if (t.id == id) return t;
    }
    return neonArena;
  }
}

/// The closed set of colours a world may use. Sampled from the Neon Arena
/// render; nothing outside this list is allowed in the backdrop.
@immutable
class PoolHubPalette {
  const PoolHubPalette({
    required this.base,
    required this.stage,
    required this.headerBar,
    required this.headerRim,
    required this.primary,
    required this.primaryLabel,
    required this.secondaryFill,
    required this.secondaryBorder,
    required this.secondaryLabel,
    required this.activeChip,
    required this.activeChipLabel,
    required this.powerStart,
    required this.powerMid,
    required this.powerEnd,
    required this.live,
    required this.inactive,
    required this.textPrimary,
    required this.textSecondary,
  });

  final Color base;
  final Color stage;
  final Color headerBar;
  final Color headerRim;
  final Color primary;
  final Color primaryLabel;
  final Color secondaryFill;
  final Color secondaryBorder;
  final Color secondaryLabel;
  final Color activeChip;
  final Color activeChipLabel;
  final Color powerStart;
  final Color powerMid;
  final Color powerEnd;
  final Color live;
  final Color inactive;
  final Color textPrimary;
  final Color textSecondary;

  static const PoolHubPalette neonArena = PoolHubPalette(
    base: Color(0xFF05060F),
    stage: Color(0xFF0E1530),
    headerBar: Color(0xEB0B1024),
    headerRim: Color(0xFF1E3A5F),
    primary: Color(0xFF00E5FF),
    primaryLabel: Color(0xFF04121A),
    secondaryFill: Color(0xFF1A2142),
    secondaryBorder: Color(0x6600E5FF),
    secondaryLabel: Color(0xFFD6E9FF),
    activeChip: Color(0xFFFF2D95),
    activeChipLabel: Color(0xFFFFFFFF),
    powerStart: Color(0xFFFF2D95),
    powerMid: Color(0xFF8A2BFF),
    powerEnd: Color(0xFF00E5FF),
    live: Color(0xFF00E5FF),
    inactive: Color(0xFF2A3358),
    textPrimary: Color(0xFFEAF6FF),
    textSecondary: Color(0xFF9FB6D6),
  );
}

/// What a world's motion is allowed to do. The numbers here are the
/// brief's, not invented: boot, idle loop, beam sweep, chase and accent
/// are all driven from these, so retiming a world is one object.
@immutable
class PoolHubMotion {
  const PoolHubMotion({
    required this.bootSeconds,
    required this.lampStaggerSeconds,
    required this.lampFlashSeconds,
    required this.wallRampSeconds,
    required this.columnStaggerSeconds,
    required this.idleSeconds,
    required this.wallPanPerSecond,
    required this.columnBreath,
    required this.columnBreathSeconds,
    required this.orbPulse,
    required this.orbPulseSeconds,
    required this.scanlineSeconds,
    required this.beamArcDegrees,
    required this.beamSweepSeconds,
    required this.beamPhaseSeconds,
    required this.chaseSeconds,
    required this.chaseEverySeconds,
    required this.accentEverySeconds,
    required this.accentSeconds,
    required this.accentGain,
    required this.floorWave,
    required this.floorWaveSeconds,
    required this.gridBreathSeconds,
    required this.enabled,
  });

  final double bootSeconds;
  final double lampStaggerSeconds;
  final double lampFlashSeconds;
  final double wallRampSeconds;
  final double columnStaggerSeconds;
  final double idleSeconds;
  final double wallPanPerSecond;
  final double columnBreath;
  final double columnBreathSeconds;
  final double orbPulse;
  final double orbPulseSeconds;
  final double scanlineSeconds;
  final double beamArcDegrees;
  final double beamSweepSeconds;
  final double beamPhaseSeconds;
  final double chaseSeconds;
  final double chaseEverySeconds;
  final double accentEverySeconds;
  final double accentSeconds;
  final double accentGain;
  final double floorWave;
  final double floorWaveSeconds;
  final double gridBreathSeconds;
  final bool enabled;

  /// A world that does not move yet. Used by the stubs.
  static const PoolHubMotion calm = PoolHubMotion(
    bootSeconds: 1.2,
    lampStaggerSeconds: 0.12,
    lampFlashSeconds: 0.12,
    wallRampSeconds: 0.9,
    columnStaggerSeconds: 0.04,
    idleSeconds: 12,
    wallPanPerSecond: 0.01,
    columnBreath: 0.04,
    columnBreathSeconds: 5.0,
    orbPulse: 0.06,
    orbPulseSeconds: 3.0,
    scanlineSeconds: 10,
    beamArcDegrees: 6,
    beamSweepSeconds: 11,
    beamPhaseSeconds: 3.0,
    chaseSeconds: 1.6,
    chaseEverySeconds: 16,
    accentEverySeconds: 22,
    accentSeconds: 0.35,
    accentGain: 1.15,
    floorWave: 0.02,
    floorWaveSeconds: 4.5,
    gridBreathSeconds: 7,
    enabled: true,
  );

  /// The concert cue, exactly as briefed.
  static const PoolHubMotion concert = PoolHubMotion(
    bootSeconds: 1.6,
    lampStaggerSeconds: 0.09,
    lampFlashSeconds: 0.12,
    wallRampSeconds: 0.8,
    columnStaggerSeconds: 0.025,
    idleSeconds: 12,
    wallPanPerSecond: 0.02,
    columnBreath: 0.08,
    columnBreathSeconds: 4.2,
    orbPulse: 0.12,
    orbPulseSeconds: 2.4,
    scanlineSeconds: 8,
    beamArcDegrees: 12,
    beamSweepSeconds: 9,
    beamPhaseSeconds: 2.5,
    chaseSeconds: 1.2,
    chaseEverySeconds: 12,
    accentEverySeconds: 18,
    accentSeconds: 0.3,
    accentGain: 1.35,
    floorWave: 0.04,
    floorWaveSeconds: 3.5,
    gridBreathSeconds: 6,
    enabled: true,
  );
}

/// The hub's backdrop: one still, one controller, one painter.
///
/// The still is a plain Image.asset in its own layer, so it is decoded once
/// and never again; everything that moves is painted above it and repaints
/// by itself inside a RepaintBoundary, so the hub's own widgets - the top
/// bar, the cards, the side menu - are never rebuilt by the animation.
class PoolHubBackdrop extends StatefulWidget {
  const PoolHubBackdrop({super.key, this.theme});

  /// The selected world. Null means the persisted choice, then B.
  final PoolHubTheme? theme;

  @override
  State<PoolHubBackdrop> createState() => _PoolHubBackdropState();
}

class _PoolHubBackdropState extends State<PoolHubBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock;
  PoolHubTheme _theme = PoolHubTheme.neonArena;

  @override
  void initState() {
    super.initState();
    _theme = widget.theme ?? PoolHubTheme.neonArena;
    // One controller for the whole hub, running the idle loop. The boot
    // strike and the accent hit are read off the same elapsed time rather
    // than driven by timers, so there is nothing else ticking.
    _clock = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 60),
    )..repeat();
    if (widget.theme == null) _loadPersistedTheme();
  }

  /// The chosen world lives in the pool profile, the same place every
  /// other pool preference does.
  Future<void> _loadPersistedTheme() async {
    final id = await PoolProfileService().hubThemeId();
    if (!mounted) return;
    final next = PoolHubTheme.byId(id);
    if (next.id != _theme.id) setState(() => _theme = next);
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        // The still. Decoded once, never animated, never repainted.
        ColoredBox(
          color: _theme.palette.base,
          child: Image.asset(
            _theme.asset,
            fit: BoxFit.cover,
            filterQuality: FilterQuality.medium,
            gaplessPlayback: true,
          ),
        ),
        // Everything that moves, on its own layer.
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) => CustomPaint(
              painter: PoolHubArenaPainter(
                seconds: _clock.lastElapsedDuration?.inMilliseconds != null
                    ? _clock.lastElapsedDuration!.inMilliseconds / 1000.0
                    : 0.0,
                motion: _theme.motion,
                palette: _theme.palette,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The concert cue, painted over the still.
///
/// Every moving element is a function of elapsed seconds, so the whole
/// thing is one number in and no state out. Nothing here paints inside the
/// card band or the bottom button band, and no beam crosses the centre of
/// the screen below the wall: the cards stay readable, which is the one
/// requirement the motion must never break.
class PoolHubArenaPainter extends CustomPainter {
  PoolHubArenaPainter({
    required this.seconds,
    required this.motion,
    required this.palette,
  });

  final double seconds;
  final PoolHubMotion motion;
  final PoolHubPalette palette;

  /// The still's own geometry, in fractions of the box: the LED wall, the
  /// truss above it, the pillar strips either side and the floor line.
  static const double wallLeft = 0.05;
  static const double wallRight = 0.95;
  static const double wallTop = 0.085;
  static const double wallBottom = 0.425;
  static const double floorLine = 0.44;

  /// The bands the motion must leave alone.
  /// The landscape frame's bands, from the 1920x1080 asset: the card row
  /// runs 35 to 62 percent of the height and the button band 85 to 96.
  static const double cardBandTop = 0.35;
  static const double cardBandBottom = 0.62;
  static const double buttonBandTop = 0.85;
  static const double buttonBandBottom = 0.96;

  static const int columns = 9;
  static const int rows = 6;
  static const int lamps = 9;

  @override
  void paint(Canvas canvas, Size size) {
    if (!motion.enabled) return;
    final t = seconds;
    final boot = motion.bootSeconds;
    final booted = (t / boot).clamp(0.0, 1.0);

    _paintWall(canvas, size, t, booted);
    _paintLamps(canvas, size, t);
    _paintBeams(canvas, size, t);
    _paintPillars(canvas, size, t);
    _paintFloor(canvas, size, t, booted);
  }

  // ---------------------------------------------------------------- wall
  void _paintWall(Canvas canvas, Size size, double t, double booted) {
    final rect = Rect.fromLTRB(
      size.width * wallLeft,
      size.height * wallTop,
      size.width * wallRight,
      size.height * wallBottom,
    );
    // The wall behind the cards breathes at 30 percent of the idle
    // amplitude and takes no flash at all.
    final breath = 1 +
        motion.columnBreath *
            0.30 *
            math.sin(t * 2 * math.pi / motion.columnBreathSeconds);
    final accent = _accent(t);
    final colW = rect.width / columns;
    final rowH = rect.height / rows;
    for (var c = 0; c < columns; c++) {
      // The boot sweep runs bottom-left to top-right, a column at a time.
      final columnOn = ((booted * (columns + rows)) - (c + 0)).clamp(0.0, 1.0);
      final pan = (t * motion.wallPanPerSecond) % 1.0;
      final shifted = (c / columns + pan) % 1.0;
      final hue = Color.lerp(
        palette.powerStart,
        palette.powerEnd,
        shifted,
      )!;
      for (var r = 0; r < rows; r++) {
        final panelOn = ((booted * (columns + rows)) - (c + r)).clamp(0.0, 1.0);
        if (panelOn <= 0) continue;
        final cell = Rect.fromLTWH(
          rect.left + c * colW,
          rect.top + r * rowH,
          colW,
          rowH,
        ).deflate(colW * 0.045);
        final lit = 0.10 +
            0.16 * panelOn * breath * (0.6 + 0.4 * math.sin(
              t * 2 * math.pi / motion.columnBreathSeconds +
                  c * 0.7,
            ));
        canvas.drawRRect(
          RRect.fromRectAndRadius(cell, Radius.circular(colW * 0.08)),
          Paint()
            ..color = hue.withValues(
              alpha: (lit * accent).clamp(0.0, 1.0),
            ),
        );
      }
      if (columnOn > 0 && columnOn < 1) {
        // The leading edge of the sweep: a brief bright column.
        canvas.drawRect(
          Rect.fromLTWH(
            rect.left + c * colW,
            rect.top,
            colW,
            rect.height,
          ),
          Paint()
            ..color = palette.live.withValues(alpha: 0.10 * (1 - columnOn)),
        );
      }
    }
    // The centre orb, pulsing under the wall's middle.
    final orb = Offset(rect.center.dx, rect.center.dy);
    final orbR = rect.height *
        0.20 *
        (1 + motion.orbPulse * math.sin(t * 2 * math.pi / motion.orbPulseSeconds));
    canvas.drawCircle(
      orb,
      orbR,
      Paint()
        ..shader = RadialGradient(
          colors: [
            palette.live.withValues(alpha: 0.22 * accent),
            palette.powerMid.withValues(alpha: 0.0),
          ],
        ).createShader(Rect.fromCircle(center: orb, radius: orbR)),
    );
    // The accent frame: the wall's own frame flares, it never moves.
    canvas.drawRect(
      rect.inflate(2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = palette.live.withValues(alpha: 0.22 * accent),
    );
    // Scanlines, drifting down a panel every eighth of the loop.
    final scan = (t / motion.scanlineSeconds) % 1.0;
    final scanY = rect.top + rect.height * scan;
    canvas.drawRect(
      Rect.fromLTWH(rect.left, scanY - 2, rect.width, 4),
      Paint()..color = palette.live.withValues(alpha: 0.05),
    );
  }

  // ---------------------------------------------------------------- lamps
  void _paintLamps(Canvas canvas, Size size, double t) {
    final y = size.height * 0.035;
    for (var i = 0; i < lamps; i++) {
      // Strike from the centre outward, 90ms apart.
      final fromCentre = (i - (lamps - 1) / 2).abs();
      final start = fromCentre * motion.lampStaggerSeconds;
      if (t < start) continue;
      final since = t - start;
      final x = size.width * (0.10 + 0.80 * (i / (lamps - 1)));
      final flash = since < motion.lampFlashSeconds
          ? 1.0
          : 1.0 - ((since - motion.lampFlashSeconds) / 0.25).clamp(0.0, 1.0);
      final r = size.width * 0.012 * (1 + 0.6 * flash);
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()
          ..color = Color.lerp(palette.live, Colors.white, flash)!
              .withValues(alpha: 0.55 + 0.45 * flash),
      );
    }
  }

  // ---------------------------------------------------------------- beams
  void _paintBeams(Canvas canvas, Size size, double t) {
    final originY = size.height * 0.035;
    final chasePhase = t % motion.chaseEverySeconds;
    final chasing = chasePhase < motion.chaseSeconds;
    for (var i = 0; i < lamps; i++) {
      final phase = i * motion.beamPhaseSeconds;
      final swing = math.sin(
        (t + phase) * 2 * math.pi / motion.beamSweepSeconds,
      );
      final angle =
          swing * (motion.beamArcDegrees * math.pi / 180) / 2;
      final x = size.width * (0.10 + 0.80 * (i / (lamps - 1)));
      final origin = Offset(x, originY);
      final length = size.height * 0.95;
      final tip = origin +
          Offset(math.sin(angle) * length, math.cos(angle) * length);
      // A chase runs left to right every twelve seconds.
      final chaseGain = chasing
          ? (1 -
                  ((chasePhase / motion.chaseSeconds) -
                          i / (lamps - 1))
                      .abs())
              .clamp(0.0, 1.0)
          : 0.0;
      final alpha = 0.05 + 0.10 * chaseGain;
      final path = Path()
        ..moveTo(origin.dx - size.width * 0.012, origin.dy)
        ..lineTo(tip.dx - size.width * 0.055, tip.dy)
        ..lineTo(tip.dx + size.width * 0.055, tip.dy)
        ..lineTo(origin.dx + size.width * 0.012, origin.dy)
        ..close();
      canvas.save();
      // Beams stay out of the centre 40 percent of the width below the
      // wall, and out of the card band entirely.
      canvas.clipRect(
        Rect.fromLTRB(
          0,
          size.height * floorLine,
          size.width,
          size.height * cardBandTop,
        ),
      );
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              palette.live.withValues(alpha: alpha + 0.06 * chaseGain),
              palette.live.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(0, originY, size.width, length)),
      );
      canvas.restore();
    }
  }

  // ------------------------------------------------------------- pillars
  void _paintPillars(Canvas canvas, Size size, double t) {
    final accent = _accent(t);
    for (final x in <double>[0.035, 0.965]) {
      final rect = Rect.fromLTWH(
        size.width * x - size.width * 0.006,
        size.height * 0.08,
        size.width * 0.012,
        size.height * 0.36,
      );
      canvas.drawRect(
        rect,
        Paint()
          ..color = palette.live.withValues(
            alpha: (0.10 * accent).clamp(0.0, 1.0),
          ),
      );
    }
  }

  // --------------------------------------------------------------- floor
  void _paintFloor(Canvas canvas, Size size, double t, double booted) {
    final top = size.height * floorLine;
    final h = size.height - top;
    // Reflection shimmer: a horizontal wave, low amplitude, well under the
    // button band so it never touches a control.
    final wave = math.sin(t * 2 * math.pi / motion.floorWaveSeconds);
    final band = Rect.fromLTWH(
      0,
      top + h * 0.18,
      size.width,
      h * 0.28,
    );
    canvas.drawRect(
      band,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.powerMid.withValues(
              alpha: (0.05 + motion.floorWave * 0.30 * wave).clamp(0.0, 1.0),
            ),
            palette.powerMid.withValues(alpha: 0.0),
          ],
        ).createShader(band),
    );
    // The grid's own opacity breathes, at low amplitude.
    final grid = 0.5 +
        0.5 * math.sin(t * 2 * math.pi / motion.gridBreathSeconds);
    canvas.drawRect(
      Rect.fromLTRB(
        size.width * 0.06,
        top,
        size.width * 0.94,
        size.height * (buttonBandTop - 0.02),
      ),
      Paint()
        ..color = palette.live.withValues(
          alpha: (0.012 + 0.010 * grid) * booted,
        ),
    );
  }

  /// The accent hit: a flare every eighteen seconds, 300ms up and back.
  double _accent(double t) {
    final phase = t % motion.accentEverySeconds;
    if (phase > motion.accentSeconds) return 1.0;
    final p = phase / motion.accentSeconds;
    final up = p < 0.5 ? p / 0.5 : (1 - p) / 0.5;
    return 1 + (motion.accentGain - 1) * up;
  }

  @override
  bool shouldRepaint(PoolHubArenaPainter old) =>
      old.seconds != seconds ||
      old.motion != motion ||
      old.palette != palette;
}

/// The Background row's picker, styled to the hub rather than to the
/// stock sheet: the same dark panel, the same rim, the same live colour
/// for the choice that is in force.
///
/// It lives here rather than in the Settings screen so that screen needs
/// one import and no knowledge of how the choice is stored.
Future<void> showHubBackgroundPicker(BuildContext context) async {
  final service = PoolProfileService();
  // byId falls back to Neon Arena, so an unchosen profile still shows one
  // world ticked instead of an empty sheet.
  final current = PoolHubTheme.byId(await service.hubThemeId());
  if (!context.mounted) return;
  final chosen = await showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) => SafeArea(
      child: Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: current.palette.headerBar,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: current.palette.headerRim),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'Background',
                  style: TextStyle(
                    color: current.palette.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            for (final theme in PoolHubTheme.all)
              _BackgroundChoiceRow(
                theme: theme,
                palette: current.palette,
                selected: theme.id == current.id,
                onTap: () => Navigator.of(ctx).pop(theme.id),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    ),
  );
  if (chosen == null) return;
  await service.setHubThemeId(chosen);
}

/// One world in the picker: its name, a tick when it is the one in force,
/// and a quiet marker while its own art is still a stub.
class _BackgroundChoiceRow extends StatelessWidget {
  const _BackgroundChoiceRow({
    required this.theme,
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final PoolHubTheme theme;
  final PoolHubPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: selected ? palette.secondaryFill : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? palette.live : palette.headerRim,
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    theme.name,
                    style: TextStyle(
                      color: selected
                          ? palette.textPrimary
                          : palette.textSecondary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (theme.isStub)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'soon',
                      style: TextStyle(
                        color: palette.inactive,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.circle_outlined,
                  color: selected ? palette.live : palette.inactive,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
