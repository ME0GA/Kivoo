import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_profile.dart';

/// One world behind the hub: its still, its palette, and the motion drawn
/// on top of the still.
///
/// The still is never animated and never re-decoded: it is one Image.asset
/// in its own layer, and every moving thing is painted above it by a
/// CustomPaint that repaints alone. Three worlds ship, and each one is a
/// whole object: its own still, its own palette and its own cue. Nothing
/// reads Neon Arena's colours once a world is chosen.
@immutable
class PoolHubTheme {
  const PoolHubTheme({
    required this.id,
    required this.name,
    required this.asset,
    required this.palette,
    required this.motion,
    this.tuning = PoolHubTuning.none,
  });

  final String id;
  final String name;
  final String asset;
  final PoolHubPalette palette;
  final PoolHubMotion motion;

  /// What this world's still needs on top of the common ramp. Every field
  /// of it is off by default, so a world that needs nothing declares
  /// nothing and is painted exactly as the ramp alone paints it.
  final PoolHubTuning tuning;

  static const PoolHubTheme neonArena = PoolHubTheme(
    id: 'neon_arena',
    name: 'Neon Arena',
    asset: 'assets/hub/neon_arena.webp',
    palette: PoolHubPalette.neonArena,
    motion: PoolHubMotion.concert,
  );

  static const PoolHubTheme nightHall = PoolHubTheme(
    id: 'night_hall',
    name: 'Night Hall',
    asset: 'assets/hub/night_hall.webp',
    palette: PoolHubPalette.nightHall,
    motion: PoolHubMotion.nightHall,
    tuning: PoolHubTuning(
      // Its wall is about 50 luminance behind the cards against Neon
      // Arena's 130, so it takes a fraction of the ramp.
      scrimDepth: 0.36,
      // The wall is amber and so are three of the cards, so the row gets
      // a cool band of its own to sit against.
      cardBandTint: Color(0xFF0A1E2E),
      cardBandTintAlpha: 0.42,
      // Its own floor falls to about 10 luminance, so the pendants are
      // given a floor to land on. The columns are the three pendants.
      floorLight: Color(0xFFFFC98A),
      floorLightAlpha: 0.16,
      floorLightColumns: <double>[0.29, 0.50, 0.71],
    ),
  );

  static const PoolHubTheme sunsetTerrace = PoolHubTheme(
    id: 'sunset_terrace',
    name: 'Sunset Terrace',
    asset: 'assets/hub/sunset_terrace.webp',
    palette: PoolHubPalette.sunsetTerrace,
    motion: PoolHubMotion.sunsetTerrace,
    tuning: PoolHubTuning(
      scrimDepth: 0.68,
      // The bright horizon runs straight behind the chrome and the
      // wordmark, so that band alone is held down further.
      topBandBoost: 0.16,
    ),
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

/// What a world's still needs before the HUD can sit on it: how hard the
/// ramp is held, and the two local corrections a still can need.
///
/// Night Hall is amber everywhere, so its card row takes a cool band of its
/// own and its floor takes the pendants' light back. Sunset Terrace has its
/// brightest thing - the horizon - right behind the chrome, so that band
/// alone is deepened. Neon Arena needs none of it and declares none of it.
@immutable
class PoolHubTuning {
  const PoolHubTuning({
    this.scrimDepth = 1.0,
    this.topBandBoost = 0.0,
    this.cardBandTint,
    this.cardBandTintAlpha = 0.0,
    this.floorLight,
    this.floorLightAlpha = 0.0,
    this.floorLightColumns = const <double>[],
  });

  /// The whole ramp, scaled for this world's still.
  final double scrimDepth;

  /// Extra depth between the top bar and the wordmark, and nothing else.
  final double topBandBoost;

  /// A colour the card row is washed with, to separate it from a wall of
  /// the same hue as the cards.
  final Color? cardBandTint;
  final double cardBandTintAlpha;

  /// Light the still's own floor does not have, painted under the scrim so
  /// it still obeys it.
  final Color? floorLight;
  final double floorLightAlpha;

  /// Where that light lands, as fractions of the width: the pendant
  /// positions in the still.
  final List<double> floorLightColumns;

  static const PoolHubTuning none = PoolHubTuning();
}

/// The closed set of colours a world may use, one list per world and no
/// borrowing between them: nothing outside a world's own list is allowed
/// in its backdrop.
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
    base: Color(0xFF07050D),
    stage: Color(0xFF120B20),
    headerBar: Color(0xEB0B0713),
    headerRim: Color(0xFF56318A),
    primary: Color(0xFF9B5CFF),
    primaryLabel: Color(0xFFFFFFFF),
    secondaryFill: Color(0xFF211532),
    secondaryBorder: Color(0x889B5CFF),
    secondaryLabel: Color(0xFFE9DDFB),
    activeChip: Color(0xFFFFC64A),
    activeChipLabel: Color(0xFF211506),
    powerStart: Color(0xFF6D35C5),
    powerMid: Color(0xFF9B5CFF),
    powerEnd: Color(0xFFFFC64A),
    live: Color(0xFFFFC64A),
    inactive: Color(0xFF38294B),
    textPrimary: Color(0xFFFFFFFF),
    textSecondary: Color(0xFFBDB0CE),
  );

  /// Night Hall, sampled from the world still: a dark timber hall lit by
  /// amber pendants. Wall panels #4A2E1B, lamp cores #F4F5BB, the halo
  /// around them #C58952, the floor #372015, the dark corners #090505.
  static const PoolHubPalette nightHall = PoolHubPalette(
    base: Color(0xFF0A0605),
    stage: Color(0xFF1A100B),
    headerBar: Color(0xEB140C08),
    headerRim: Color(0xFF3A2416),
    primary: Color(0xFFE9B96B),
    primaryLabel: Color(0xFF140C06),
    secondaryFill: Color(0xFF241610),
    secondaryBorder: Color(0x66E9B96B),
    secondaryLabel: Color(0xFFF6E5CE),
    activeChip: Color(0xFFC58952),
    activeChipLabel: Color(0xFF1A0F07),
    powerStart: Color(0xFF7A3E18),
    powerMid: Color(0xFFC58952),
    powerEnd: Color(0xFFFFE9A8),
    live: Color(0xFFFFD79A),
    inactive: Color(0xFF3A2416),
    textPrimary: Color(0xFFFFF3E2),
    textSecondary: Color(0xFFC8A98A),
  );

  /// Sunset Terrace, sampled from the world still: the sky runs #140C27 at
  /// the top through #2E1942 and #692E5A to #A25156 at the horizon, the
  /// city sits at #A24566, the floor is #3E1F1C falling to #1D0F0C.
  static const PoolHubPalette sunsetTerrace = PoolHubPalette(
    base: Color(0xFF0C0710),
    stage: Color(0xFF1D0F1A),
    headerBar: Color(0xEB140A16),
    headerRim: Color(0xFF43203A),
    primary: Color(0xFFFFA36B),
    primaryLabel: Color(0xFF1A0B06),
    secondaryFill: Color(0xFF26121F),
    secondaryBorder: Color(0x66FFA36B),
    secondaryLabel: Color(0xFFFFE7D6),
    activeChip: Color(0xFFE2655F),
    activeChipLabel: Color(0xFFFFFFFF),
    powerStart: Color(0xFF2E1942),
    powerMid: Color(0xFFA25156),
    powerEnd: Color(0xFFFFD08A),
    live: Color(0xFFFFB27A),
    inactive: Color(0xFF3B2038),
    textPrimary: Color(0xFFFFF1E6),
    textSecondary: Color(0xFFC9A3A8),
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

  /// Night Hall's cue: the same brief, played slower and quieter. Long
  /// sweeps, a late chase, an accent that comes round less often.
  static const PoolHubMotion nightHall = PoolHubMotion(
    bootSeconds: 1.4,
    lampStaggerSeconds: 0.11,
    lampFlashSeconds: 0.12,
    wallRampSeconds: 0.9,
    columnStaggerSeconds: 0.03,
    idleSeconds: 14,
    wallPanPerSecond: 0.012,
    columnBreath: 0.05,
    columnBreathSeconds: 5.4,
    orbPulse: 0.07,
    orbPulseSeconds: 3.4,
    scanlineSeconds: 10,
    beamArcDegrees: 8,
    beamSweepSeconds: 12,
    beamPhaseSeconds: 3.2,
    chaseSeconds: 1.5,
    chaseEverySeconds: 16,
    accentEverySeconds: 24,
    accentSeconds: 0.35,
    accentGain: 1.18,
    floorWave: 0.025,
    floorWaveSeconds: 4.6,
    gridBreathSeconds: 7.5,
    enabled: true,
  );

  /// Sunset Terrace's cue: slower still, a longer lamp strike and a wider
  /// flare, because the whole world is warm and low.
  static const PoolHubMotion sunsetTerrace = PoolHubMotion(
    bootSeconds: 1.5,
    lampStaggerSeconds: 0.10,
    lampFlashSeconds: 0.14,
    wallRampSeconds: 1.0,
    columnStaggerSeconds: 0.03,
    idleSeconds: 13,
    wallPanPerSecond: 0.014,
    columnBreath: 0.055,
    columnBreathSeconds: 5.0,
    orbPulse: 0.08,
    orbPulseSeconds: 3.0,
    scanlineSeconds: 11,
    beamArcDegrees: 9,
    beamSweepSeconds: 13,
    beamPhaseSeconds: 3.6,
    chaseSeconds: 1.6,
    chaseEverySeconds: 18,
    accentEverySeconds: 22,
    accentSeconds: 0.4,
    accentGain: 1.2,
    floorWave: 0.03,
    floorWaveSeconds: 4.2,
    gridBreathSeconds: 7,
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
            // A world whose still has not landed yet shows the arena's
            // still instead of an empty layer, so the wiring can ship
            // ahead of the art without the hub going blank.
            errorBuilder: (context, error, stack) => Image.asset(
              PoolHubTheme.neonArena.asset,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
          ),
        ),
        // Everything that moves, on its own layer.
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) => CustomPaint(
              painter: PoolHubArenaPainter(
                seconds: _seconds,
                motion: _theme.motion,
                palette: _theme.palette,
              ),
            ),
          ),
        ),
        // The scrim, between the still and the HUD. It sits above the
        // motion as well as the still: what the HUD fights is the lit
        // wall, whether the light comes from the asset or from the cue.
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _clock,
            builder: (context, _) => CustomPaint(
              painter: _HubScrimPainter(
                seconds: _seconds,
                motion: _theme.motion,
                palette: _theme.palette,
                tuning: _theme.tuning,
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// One number for every layer: the controller's elapsed time in seconds.
  double get _seconds =>
      (_clock.lastElapsedDuration?.inMilliseconds ?? 0) / 1000.0;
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
      // A beam runs from its lamp down to the top of the card row and no
      // further, so nothing is ever painted over a card. The clip used to
      // be written upside down, which made it empty: the beams were never
      // drawn at all.
      final beamAlpha = alpha + 0.06 * chaseGain;
      // The centre of the screen belongs to the wordmark, so a beam fades
      // out as its lamp approaches the middle and is gone inside 20
      // percent of it. Fading each lamp's beam rather than cutting the
      // canvas leaves no seam for a sweeping beam to pop across.
      final centreFade =
          ((x / size.width - 0.5).abs() / 0.20).clamp(0.0, 1.0);
      if (beamAlpha * centreFade <= 0.001) continue;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(
          0,
          originY,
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
              palette.live.withValues(alpha: beamAlpha * centreFade),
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
  double _accent(double t) => _accentGainAt(t, motion);

  @override
  bool shouldRepaint(PoolHubArenaPainter old) =>
      old.seconds != seconds ||
      old.motion != motion ||
      old.palette != palette;
}

/// The accent hit: one flare every [PoolHubMotion.accentEverySeconds],
/// [PoolHubMotion.accentSeconds] up and back, returning the gain the wall
/// multiplies its panels by. The wall and the scrim read the same number so
/// the two can never drift apart.
double _accentGainAt(double t, PoolHubMotion motion) {
  final phase = t % motion.accentEverySeconds;
  if (phase > motion.accentSeconds) return 1.0;
  final p = phase / motion.accentSeconds;
  final up = p < 0.5 ? p / 0.5 : (1 - p) / 0.5;
  return 1 + (motion.accentGain - 1) * up;
}

/// The scrim between the still and the HUD.
///
/// A lit LED wall under white text and bright cards is unreadable, and the
/// card band is meant to be the calm one. So the still is darkened towards
/// the palette's own base colour - never towards grey - along one vertical
/// ramp: clear at the top of the wall so it still glows, deepening through
/// the wordmark, deepest across the card row, and staying dark behind the
/// buttons. A horizontal falloff gives the scrim back at the left and right
/// edges, so the wall keeps glowing around its frame and the scene does not
/// go flat.
///
/// The ramp breathes with the wall's own column breath and accent hit and
/// only ever deepens: when the wall brightens the scrim follows it down, so
/// the card band stays even and the backdrop never flashes through the HUD.
/// With motion off it is a still ramp, because there is nothing to follow.
class _HubScrimPainter extends CustomPainter {
  _HubScrimPainter({
    required this.seconds,
    required this.motion,
    required this.palette,
    required this.tuning,
  });

  final double seconds;
  final PoolHubMotion motion;
  final PoolHubPalette palette;

  /// The world's own corrections to the common ramp.
  final PoolHubTuning tuning;

  /// The vertical ramp, as fractions of the box: where the ramp turns, and
  /// how deep it is there. The bands are the arena painter's, read from it
  /// rather than retyped, so the scrim can never slide off the card row.
  static const List<double> _stops = <double>[
    0.00,
    0.05,
    0.12,
    0.20,
    0.28,
    PoolHubArenaPainter.cardBandTop,
    PoolHubArenaPainter.cardBandBottom,
    PoolHubArenaPainter.buttonBandTop,
    1.00,
  ];
  static const List<double> _depths = <double>[
    0.00, // the top of the wall: untouched, it still glows
    0.06,
    0.22, // the top bar
    0.38, // the wordmark
    0.48,
    0.50, // the card row, deepest and even all the way across it
    0.48, // the row ends and the floor begins: the ramp starts letting go
    0.34, // eased off through the button band, so the lower venue stays lit
    0.26, // and the floor never reads black
  ];

  /// How lit the wall is right now, 0 to 1. Mirrors the panel formula in
  /// [PoolHubArenaPainter] so the scrim moves with the wall instead of
  /// against it.
  double _wallLevel() {
    final t = seconds;
    final breath =
        0.5 + 0.5 * math.sin(t * 2 * math.pi / motion.columnBreathSeconds);
    final lit = (0.10 + 0.16 * breath) * _accentGainAt(t, motion);
    const lo = 0.10;
    final hi = 0.26 * motion.accentGain;
    return ((lit - lo) / (hi - lo)).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final base = palette.base;
    // The floor light goes down first, so the ramp still dims it and the
    // floor keeps obeying the same scrim as everything else.
    _paintFloorLight(canvas, size);
    // The breath deepens the scrim by at most 16 percent and never
    // lightens it, so the band can only get calmer as the wall flares.
    final depth =
        (motion.enabled ? 1 + 0.16 * _wallLevel() : 1.0) * tuning.scrimDepth;
    final colors = <Color>[
      for (final d in _depths)
        base.withValues(alpha: (d * depth).clamp(0.0, 1.0)),
    ];
    final ramp = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
      stops: _stops,
    ).createShader(rect);
    // One layer, so the edge falloff can cut the ramp back without
    // touching the still underneath it.
    canvas.saveLayer(rect, Paint());
    canvas.drawRect(rect, Paint()..shader = ramp);
    // The top band: extra depth between the chrome and the wordmark, so a
    // bright horizon can still read as a horizon without sitting under
    // the white chrome at full strength.
    if (tuning.topBandBoost > 0) {
      final a = tuning.topBandBoost;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              base.withValues(alpha: 0),
              base.withValues(alpha: a),
              base.withValues(alpha: a),
              base.withValues(alpha: 0),
              base.withValues(alpha: 0),
            ],
            stops: const <double>[0.0, 0.07, 0.28, 0.36, 1.0],
          ).createShader(rect),
      );
    }
    // The card band's own tint, for a wall that is the same hue as the
    // cards. Feathered at both ends so it reads as the row's shadow and
    // not as a panel laid over the still.
    final tint = tuning.cardBandTint;
    if (tint != null && tuning.cardBandTintAlpha > 0) {
      final a = tuning.cardBandTintAlpha;
      canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[
              tint.withValues(alpha: 0),
              tint.withValues(alpha: a),
              tint.withValues(alpha: a),
              tint.withValues(alpha: 0),
            ],
            stops: const <double>[0.31, 0.38, 0.60, 0.67],
          ).createShader(rect),
      );
    }
    canvas.drawRect(
      rect,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xD9000000),
            Color(0x73000000),
            Color(0x00000000),
            Color(0x00000000),
            Color(0x73000000),
            Color(0xD9000000),
          ],
          stops: <double>[0.0, 0.045, 0.11, 0.89, 0.955, 1.0],
        ).createShader(rect),
    );
    canvas.restore();
  }

  /// The floor's own light: a broad wash so the band under the bottom row
  /// is a floor and not a void, then one soft pool under each pendant.
  void _paintFloorLight(Canvas canvas, Size size) {
    final light = tuning.floorLight;
    final alpha = tuning.floorLightAlpha;
    if (light == null || alpha <= 0) return;
    final wash = Rect.fromLTRB(
      0,
      size.height * 0.58,
      size.width,
      size.height,
    );
    canvas.drawRect(
      wash,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            light.withValues(alpha: 0),
            light.withValues(alpha: alpha * 0.70),
            light.withValues(alpha: alpha * 0.25),
          ],
          stops: const <double>[0.0, 0.42, 1.0],
        ).createShader(wash),
    );
    for (final x in tuning.floorLightColumns) {
      final rx = size.width * 0.15;
      final ry = size.height * 0.17;
      canvas.save();
      canvas.translate(size.width * x, size.height * 0.80);
      canvas.scale(1, ry / rx);
      canvas.drawCircle(
        Offset.zero,
        rx,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              light.withValues(alpha: alpha),
              light.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: rx)),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_HubScrimPainter old) =>
      old.seconds != seconds ||
      old.motion != motion ||
      old.palette != palette ||
      old.tuning != tuning;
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

