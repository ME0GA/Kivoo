import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widgets/kivoo_logo.dart';
import 'pool_cues.dart';
import 'pool_landscape.dart';
import 'pool_data_consent.dart';
import 'pool_hub_screen.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_profile.dart';

/// Full-screen "entering the pool world" page.
///
/// This is a branded world-entry, never a bare spinner: logo, wordmark,
/// a code-drawn 8-ball with a gentle idle animation, and a progress bar
/// whose staged messages track real work — loading the pool profile and
/// the selected cue, and precaching the logo art. The page takes at
/// least ~1.4s so it reads as entering a separate app, then replaces
/// itself with [PoolHubScreen]. A tap anywhere skips ahead.
class PoolLoadingScreen extends StatefulWidget {
  const PoolLoadingScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.onLogout,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// GUEST PERSISTENCE (2026-12-06): the app-root logout, threaded
  /// through to the pool settings screen so a guest logging out from
  /// pool settings gets the soft logout (same guest back), not a real
  /// sign-out. Passed on to [PoolHubScreen].
  final Future<void> Function() onLogout;

  @override
  State<PoolLoadingScreen> createState() => _PoolLoadingScreenState();
}

class _PoolLoadingScreenState extends State<PoolLoadingScreen>
    with SingleTickerProviderStateMixin {
  // One step per real piece of work; the last one is the "Ready" beat.
  static const int _stepCount = 5;

  late final AnimationController _bobController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  int _step = 0;
  bool _done = false;
  bool _navigating = false;

  // "Connecting…" state (audit item 34): while the first real work
  // (profile load + logo precache) runs, the screen shows a
  // "Connecting…" line with an elapsed-seconds counter. It is the
  // local load, not a server handshake — there is no server yet —
  // and it clears once the profile is in.
  bool _connecting = true;
  int _connectSeconds = 0;
  Timer? _connectTimer;
  /// The player's level, read with the profile in step 1. The reference's
  /// loading frame greets the player by name and level before it says
  /// Connecting, so this page does too.
  int? _level;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    // Data-consent popup first (audit item 34, once ever), then the
    // load steps. Post-frame so the dialog has a mounted context.
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted || _done) return;
    await PoolDataConsent.ensureAsked(
      context,
      dark: widget.isDarkMode,
      language: widget.currentLanguage,
    );
    if (!mounted || _done) return;
    _connectTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) {
        if (mounted) setState(() => _connectSeconds++);
      },
    );
    unawaited(_runSteps());
  }

  void _stopConnecting() {
    _connectTimer?.cancel();
    _connectTimer = null;
    if (mounted && _connecting) setState(() => _connecting = false);
  }

  @override
  void dispose() {
    _connectTimer?.cancel();
    _bobController.dispose();
    super.dispose();
  }

  Future<void> _runSteps() async {
    final startedAt = DateTime.now();

    // Step 1 — Preparing the table: load the pool profile (XP + cue).
    await _advance(() async {
      final service = PoolProfileService();
      final xp = await service.xp();
      await service.selectedCueId();
      final level = PoolProfileService.levelForXp(xp);
      if (mounted) setState(() => _level = level);
    });

    // Step 2 — Racking the balls: precache the logo art used on this page.
    await _advance(() async {
      await precacheImage(
        AssetImage(
          KivooLogo.assetForBrightness(
            widget.isDarkMode ? Brightness.dark : Brightness.light,
          ),
        ),
        context,
      );
    });
    // Profile + art are in: the "Connecting…" state clears here.
    _stopConnecting();

    // Step 3 — Chalking the cue: resolve the selected cue's colours.
    await _advance(() async {
      final cueId = await PoolProfileService().selectedCueId();
      poolCueById(cueId);
    });

    // Step 4 — Polishing the felt: nothing heavy left, just a beat so the
    // staged messages are readable.
    await _advance(() async {});

    // Never flash: the page is a world-entry, so it takes at least ~1.4s.
    final elapsed = DateTime.now().difference(startedAt);
    const minTotal = Duration(milliseconds: 1400);
    if (elapsed < minTotal) {
      await Future<void>.delayed(minTotal - elapsed);
    }

    // Step 5 — Ready.
    if (!mounted) return;
    setState(() => _step = _stepCount);
    await Future<void>.delayed(const Duration(milliseconds: 350));
    _goToHub();
  }

  /// Runs one step's real work, then moves the progress bar forward.
  /// Each step gets a short floor so the message is actually readable.
  Future<void> _advance(Future<void> Function() work) async {
    if (_done || !mounted) return;
    try {
      await work();
    } catch (_) {
      // A failed load must not trap the player on this screen; the hub
      // re-reads the same values and falls back to defaults.
    }
    if (!mounted || _done) return;
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted || _done) return;
    setState(() => _step = (_step + 1).clamp(0, _stepCount - 1));
  }

  void _skip() {
    if (_done) return;
    _done = true;
    _goToHub();
  }

  void _goToHub() {
    if (_navigating || !mounted) return;
    _navigating = true;
    _connectTimer?.cancel();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PoolHubScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          onLogout: widget.onLogout,
        ),
      ),
    );
  }

  /// "Practice Offline" badge (audit item 34): skip the hub entirely
  /// and go straight into a local practice match — no loading, no
  /// account, no connection needed.
  void _goPracticeOffline() {
    if (_done) return;
    _done = true;
    _connectTimer?.cancel();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PoolLocalGameScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          config: const PoolMatchConfig(mode: PoolMatchMode.practice),
        ),
      ),
    );
  }

  String get _stageMessage {
    switch (_step) {
      case 0:
        return _tr('بنجهّز الطاولة…', 'نجهّز الطاولة…', 'Preparing the table…');
      case 1:
        return _tr('بنرصّ الكور…', 'نرتّب الكرات…', 'Racking the balls…');
      case 2:
        return _tr('بنطبّش العصاية…', 'نطبّش العصا…', 'Chalking the cue…');
      case 3:
        return _tr('بنلمّع القماش…', 'نلمّع القماش…', 'Polishing the felt…');
      default:
        return _tr('جاهزة!', 'جاهزة!', 'Ready!');
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final progress = _step / _stepCount;

    return PoolLandscape(isDark: dark, language: widget.currentLanguage, child: Scaffold(
      backgroundColor: KivooTheme.neonBg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skip,
        child: Container(
          width: double.infinity,
          decoration: KivooTheme.background(dark),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // The Kivoo logo asset has no alpha channel and reads
                  // as a grey square on this dark screen, so the pool
                  // entry composes its own mark below: the code-drawn
                  // 8-ball with a violet glow behind it.
                  Text(
                    'KIVOO POOL',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ink,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _tr('بلياردو كيفو', 'بلياردو كيفو', 'Kivoo Billiards'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: KivooTheme.accent(dark),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  // The tagline under the name, the way the reference's
                  // loading frame carries its own.
                  Text(
                    _tr(
                      'صوّب. اسحب. اكسب.',
                      'صوّب. اسحب. اكسب.',
                      'Aim. Pull. Win.',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: muted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 2,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Who is walking in: the reference greets the player by
                  // name with the level beside it, before Connecting.
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          _tr(
                            'أهلاً يا ${widget.myName}',
                            'أهلاً يا ${widget.myName}',
                            'Hey there, ${widget.myName}',
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (_level != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: KivooTheme.accent(dark)
                                .withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: KivooTheme.accent(dark)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            _tr(
                              'المستوى ${_level!}',
                              'المستوى ${_level!}',
                              'Level ${_level!}',
                            ),
                            style: TextStyle(
                              color: KivooTheme.accent(dark),
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  // Code-drawn 8-ball, gently bobbing and pulsing. It
                  // gets the room the fixed lines leave and no more:
                  // on the 390 px canvas that is the full 132, and on a
                  // shorter one the ball shrinks instead of pushing the
                  // page off the bottom. Two Spacers used to sit here,
                  // which do not shrink content - the column simply
                  // overflowed by 98 px on a 800x360 phone.
                  Expanded(
                    child: Center(
                      child: AnimatedBuilder(
                        animation: _bobController,
                        builder: (context, child) {
                          final t = _bobController.value;
                          return Transform.translate(
                            offset: Offset(0, -6 * t),
                            child: Transform.scale(
                              scale: 1 + 0.04 * t,
                              child: child,
                            ),
                          );
                        },
                        child: const _EightBall(),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 10,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(
                        KivooTheme.accent(dark),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _stageMessage,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: muted,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_connecting) ...[
                    const SizedBox(height: 4),
                    Text(
                      _tr(
                        'جارٍ الاتصال… $_connectSeconds ث',
                        'جارٍ الاتصال… $_connectSeconds ث',
                        'Connecting… ${_connectSeconds}s',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: KivooTheme.accent(dark),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  // "Practice Offline" badge: straight into a local
                  // practice match, skipping the hub.
                  OutlinedButton.icon(
                    onPressed: _goPracticeOffline,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: ink,
                      side: BorderSide(
                        color: KivooTheme.accent(dark).withValues(
                          alpha: 0.6,
                        ),
                        width: 1.5,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 9,
                      ),
                    ),
                    icon: const Text('🎱', style: TextStyle(fontSize: 16)),
                    label: Text(
                      _tr(
                        'تدرّب من غير نت',
                        'تدرّب دون اتصال',
                        'Practice Offline',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tr(
                      'دوس في أي مكان للتخطي',
                      'اضغط في أي مكان للتخطي',
                      'Tap anywhere to skip',
                    ),
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
  }
}

/// The 8-ball, drawn entirely in code: black ball, white number circle,
/// and the "8". No image asset, no Miniclip art.
///
/// It is 132 px on the design canvas and takes whatever height it is
/// given below that, so the splash never overflows because of it.
class _EightBall extends StatelessWidget {
  const _EightBall();

  /// The ball's size on the design canvas.
  static const double designSize = 132;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : designSize;
        final d = room.clamp(64.0, designSize);
        final inner = d * 0.394;
        return Container(
          width: d,
          height: d,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              center: Alignment(-0.35, -0.4),
              radius: 0.9,
              colors: [Color(0xFF3A3A44), Color(0xFF0A0A0E), Colors.black],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.22),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: KivooTheme.violet.withValues(alpha: 0.45),
                blurRadius: 44,
                spreadRadius: 6,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          alignment: Alignment.center,
          child: Container(
            width: inner,
            height: inner,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white,
            ),
            alignment: Alignment.center,
            child: Text(
              '8',
              style: TextStyle(
                color: Colors.black,
                fontSize: inner * 0.577,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        );
      },
    );
  }
}

