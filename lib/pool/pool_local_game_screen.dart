import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_ai.dart';
import 'pool_landscape.dart';
import 'pool_call_pocket.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_table_art.dart';
import 'pool_leaderboard.dart';
import 'pool_match.dart';
import 'pool_match_chat.dart';
import 'pool_opponent_popup.dart';
import 'pool_options.dart';
import 'pool_profile.dart';
import 'pool_progress.dart';
import 'pool_settings.dart';
import 'pool_special_modes.dart';
import 'pool_streaks.dart';
import 'pool_table_view.dart';
import 'pool_vip.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';
import 'pool_win_overlay.dart';

/// Local 8 Ball Pool: Practice (solo table) or a full match against
/// the local AI. Same table look, gestures and shot flow as the online
/// screen ([pool_game_screen.dart]), but the physics + rules run here
/// in [pool_engine.dart] / [pool_ai.dart] instead of on the server.
/// No network calls; the only write is the pool XP via
/// [PoolProfileService] (SharedPreferences) at the end of a vs-AI game.
class PoolLocalGameScreen extends StatefulWidget {
  const PoolLocalGameScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.config,
  });
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final PoolMatchConfig config;

  @override
  State<PoolLocalGameScreen> createState() => _PoolLocalGameScreenState();
}

class _PoolLocalGameScreenState extends State<PoolLocalGameScreen> {
  /// Balls on the table (ball-number order, cue first).
  List<PoolBall> _balls = poolRackedBalls();

  /// Assigned group per seat ('solids'/'stripes'), null = open table.
  List<String?> _groups = <String?>[null, null];

  /// Whose turn it is: 0 = you, 1 = AI. Ignored in practice.
  int _turn = 0;

  /// True until the first shot of the game is taken.
  bool _isBreak = true;

  /// Aim angle (radians, table coordinates: +x right, +y down).
  double _aimAngle = 0;

  /// Settings that drive this match (sensitivity, tap-to-aim/shoot,
  /// aiming wheel, power-bar shape, guideline, stickers, cheering).
  /// Loaded once in initState and reloaded when the ⋮ sheet changes
  /// the aim guide. The local screen is an offline match.
  PoolSettingsMatchConfig _match = const PoolSettingsMatchConfig.defaults();

  /// Photo-like table base image (see [loadPoolTableImage]):
  /// loaded once here and handed to [PoolTablePainter]. Null
  /// while loading — the painter falls back to a painted beige base.
  ui.Image? _tableImage;

  /// Top-bar identity, real values loaded in initState: coins from the
  /// wallet, level + XP from the pool profile. [_coins] stays null until
  /// the wallet answers, so the plate shows the reference's empty dash
  /// instead of a fake 0.
  int? _coins;
  int _level = 1;
  int _xpIntoLevel = 0;
  int _xpForLevel = 100;

  /// Shot power 0..1.
  double _power = 0.5;

  /// English on the cue ball.
  PoolSpin _spin = const PoolSpin();

  /// True while the player is pulling the cue back (power drag).
  bool _pulling = false;
  /// The one-time "how you shoot" line has been dismissed. Set the first
  /// time the player touches the table or the power bar.
  bool _shotHintDone = false;

  /// Pull-back drag start (table coordinates).
  double _pullStartX = 0;
  double _pullStartY = 0;

  /// Where an aim drag began (table coordinates). A drag that starts
  /// anywhere on the cloth can turn into the pull-back once it travels
  /// backwards along the aim, which is the recording's second way to
  /// draw the cue (the first being a drag that starts on the ball).
  double? _aimDragX;
  double? _aimDragY;

  /// Nine ball: the lowest ball on the table when the shot was taken.
  /// Captured before the sim so the foul test judges the shot against
  /// the table the player actually faced.
  int? _pendingNineLowest;

  /// Ball-in-hand placement preview (table coordinates).
  double? _placeX;
  double? _placeY;

  /// Seat that currently has ball in hand (null = nobody).
  int? _ballInHandSeat;

  /// True while the AI is "thinking" before its shot/placement.
  bool _aiThinking = false;

  /// Token bumped on every reset so a delayed AI callback from a
  /// previous game can never fire into the new one.
  int _aiToken = 0;

  /// Trajectory playback: frames of the shot being played, the
  /// fractional frame position, and the timer advancing it.
  List<List<List<double>>> _playFrames = const [];
  double _playPos = 0;
  Timer? _playTimer;
  bool get _playingTrajectory => _playTimer != null;

  /// Balls to draw right now (playback interpolation, or null to draw
  /// the live balls).
  List<PoolBall>? _displayBalls;

  /// How far each ball has turned, in radians, plus where it was on the
  /// previous playback frame. Presentation only - no rule and no
  /// collision reads these. The painter draws a ball's stripe and its
  /// number at this angle, so a ball that travels rolls instead of
  /// sliding a picture of a ball across the cloth.
  final Map<int, double> _ballRoll = <int, double>{};
  final Map<int, Offset> _ballLast = <int, Offset>{};

  /// The shot currently being played back, so the outcome can be
  /// decided from the exact pre-shot state when playback ends.
  PoolSimResult? _pendingSim;
  int _pendingSeat = 0;
  String? _pendingGroup;
  bool _pendingBreak = true;
  bool _pendingOnEight = false;

  /// Game over (vs AI only) + the banked result and XP gain.
  bool _gameOver = false;
  PoolMatchResult? _result;
  PoolXpGain? _xpGain;
  PoolMatchPayout? _payout;
  bool _xpRecorded = false;

  /// Practice only: the 8-ball went down (banner shown, re-rack offered).
  bool _practiceEightDown = false;

  /// Cue actually in hand this match: starts from the config, and the
  /// mid-match cue-change button can swap it (Force / Spin apply to
  /// the next shots). Equipped in [PoolCueOwnership] too, so the hub
  /// agrees with the table.
  late String _cueId;

  /// The equipped cue's remaining charge (see the profile service). A
  /// hook only: it reads, drains per shot and shows the number.
  int _cueCharge = PoolProfileService.cueChargeFull;

  /// Pocket the player called for this shot (index into [poolPockets]),
  /// or null when no call is owed / none made yet.
  int? _calledPocket;

  /// The call + requirement captured when a shot resolved, so the
  /// outcome is decided from the exact pre-shot state when playback
  /// ends (the live [_calledPocket] is cleared at shoot time).
  int? _pendingCalledPocket;
  bool _pendingCallRequired = false;

  /// In-match chat (local backend: the AI replies from its phrases).
  late final LocalChatBackend _chatBackend;

  /// Match-end presentation: overlay vs winner screen, streak and the
  /// ladder rivals this win passed.
  bool _showWinnerScreen = false;
  int? _streak;
  List<String> _passedFriends = const <String>[];

  /// True once the match-end hooks (streaks / VIP) have run for this
  /// game, so a second _endGame call can never double-bank them.
  bool _hooksRecorded = false;

  /// Balls potted per seat (non-8), for the result screen.
  List<int> _potted = <int>[0, 0];

  late DateTime _startTime;

  bool get _practice => widget.config.isPractice;
  bool get _isVsAi => widget.config.mode == PoolMatchMode.vsAi;
  bool get _isPassNPlay => widget.config.mode == PoolMatchMode.passNPlay;
  bool get _isQuickFire => widget.config.mode == PoolMatchMode.quickFire;
  bool get _isCreator => widget.config.mode == PoolMatchMode.creator;
  bool get _isNineBall => widget.config.isNineBall;

  /// Solo arcade runs (Quick Fire / Creator): no turns, no fouls, no
  /// opponent — the player shoots until the clock / shots run out.
  bool get _isSoloArcade => _isQuickFire || _isCreator;

  /// Display name of a seat: Pass n' Play uses the two human names,
  /// everything else uses the signed-in player (seat 0) / the AI.
  String _seatName(int seat) => seat == 0
      ? (widget.config.player1Name ?? widget.myName)
      : _isPassNPlay
          ? widget.config.player2Name
          : _aiName;

  /// Can this seat shoot? Seat 0 is always human; seat 1 only in
  /// Pass n' Play (the friend on the same phone).
  bool _seatIsHuman(int seat) => seat == 0 || _isPassNPlay;

  // --- Quick Fire state (timed solo shootout) ---
  Timer? _qfTimer;
  int _qfTimeLeft = 60;
  int _qfBalls = 0;
  int _qfScore = 0;
  int _qfStreak = 0;

  // --- Creator Mode state (custom challenge) ---
  Timer? _crTimer;
  int _crShotsLeft = 0;
  int _crTimeLeft = 0;
  int _crBallsPotted = 0;
  int _crShotsUsed = 0;

  /// Starting layout for this match: a Creator challenge uses its own
  /// layout, everything else uses the standard rack.
  List<PoolBall> _initialBalls() {
    final challenge = widget.config.creatorChallenge;
    if (_isCreator && challenge != null) {
      return poolChallengeBalls(challenge.ballNumbers);
    }
    if (_isNineBall) return poolRackedNineBall();
    return poolRackedBalls();
  }

  /// (Re)start the arcade timers for the current mode: the Quick Fire
  /// clock, and the Creator time limit when the challenge has one.
  void _startArcadeTimers() {
    _qfTimer?.cancel();
    _qfTimer = null;
    _crTimer?.cancel();
    _crTimer = null;
    if (_isQuickFire) {
      _qfTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _gameOver) return;
        if (_qfTimeLeft <= 1) {
          _endQuickFire();
          return;
        }
        setState(() => _qfTimeLeft--);
      });
    }
    final challenge = widget.config.creatorChallenge;
    if (_isCreator && challenge != null && challenge.timeLimitSeconds > 0) {
      _crTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _gameOver) return;
        if (_crTimeLeft <= 1) {
          _endCreator(completed: false, reason: 'creator-time-up');
          return;
        }
        setState(() => _crTimeLeft--);
      });
    }
  }

  String get _aiName => widget.config.difficulty == PoolDifficulty.easy
      ? 'Kivoo AI • Easy'
      : 'Kivoo AI';

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _reasonLabel(String reason) {
    switch (reason) {
      case 'break-eight':
        return _tr(
          'الثمانية دخلت في الكسرة — فوز فوري!',
          'الثمانية دخلت في الكسرة — فوز فوري!',
          '8-ball on the break — instant win!',
        );
      case 'eight':
        return _tr(
          'الثمانية دخلت صح — كسبت الجيم!',
          'الثمانية دخلت صح — فزت بالجيم!',
          'The 8-ball dropped clean — you won the game!',
        );
      case 'early-eight':
        return _tr(
          'الثمانية دخلت بدري — قبل ما تخلّص مجموعتك',
          'الثمانية دخلت بدري — قبل ما تخلّص مجموعتك',
          'The 8-ball dropped too early — before clearing your group',
        );
      case 'eight-foul':
        return _tr(
          'الثمانية دخلت مع فاول — خسارة',
          'الثمانية دخلت مع فاول — خسارة',
          'The 8-ball dropped on a foul — loss',
        );
      case 'eight-off-table':
        return _tr(
          'الثمانية طلعت برّه الطاولة — خسارة',
          'الثمانية طلعت برّه الطاولة — خسارة',
          'The 8-ball jumped off the table — loss',
        );
      case 'wrong-pocket':
        return _tr(
          'الثمانية دخلت في الجيب الغلط — لازم الجيب اللي اتنده عليه',
          'الثمانية دخلت في الجيب الخطأ — يجب الجيب الذي تم النداء عليه',
          'The 8-ball dropped in the wrong pocket — it must go in the called pocket',
        );
      case 'nineBall':
        // Nine ball's own ending. Neutral about who won, because this
        // label is shown whoever potted it.
        return _tr(
          'التسعة دخلت — خلص الجيم!',
          'التسعة دخلت — انتهى الجيم!',
          'The 9 dropped — that is the game!',
        );
      case 'forfeit':
        return _tr(
          'انسحبت من الجيم — الكمبيوتر كسب',
          'انسحبت من الجيم — الكمبيوتر كسب',
          'You forfeited — the AI takes the game',
        );
      case 'quick-fire-time':
        return _tr(
          'خلص الوقت! دخّلت $_qfBalls كورة — سكور $_qfScore',
          'انتهى الوقت! أدخلت $_qfBalls كرة — النتيجة $_qfScore',
          'Time! You potted $_qfBalls balls — score $_qfScore',
        );
      case 'creator-complete':
        return _tr(
          'التحدي خلص! الكورة المستهدفة دخلت 🎉',
          'اكتمل التحدي! الكرة المستهدفة دخلت 🎉',
          'Challenge complete! The target ball dropped 🎉',
        );
      case 'creator-failed':
        return _tr(
          'التحدي مخلصش — جرّب تاني',
          'لم يكتمل التحدي — حاول مجددًا',
          'Challenge not completed — try again',
        );
      case 'creator-shots-out':
        return _tr(
          'الضربات خلصت قبل ما الكورة المستهدفة تدخل',
          'انتهت الضربات قبل أن تدخل الكرة المستهدفة',
          'Out of shots before the target ball dropped',
        );
      case 'creator-time-up':
        return _tr(
          'خلص الوقت قبل ما الكورة المستهدفة تدخل',
          'انتهى الوقت قبل أن تدخل الكرة المستهدفة',
          'Time ran out before the target ball dropped',
        );
      case 'creator-wrong-pocket':
        return _tr(
          'الكورة المستهدفة دخلت في الجيب الغلط',
          'الكرة المستهدفة دخلت في الجيب الخطأ',
          'The target ball dropped in the wrong pocket',
        );
      default:
        return _tr('خلص الجيم', 'انتهى الجيم', 'Game over');
    }
  }

  String _foulLabel(String code) {
    switch (code) {
      case 'no-contact':
        return _tr(
          'فاول! الكورة البيضا ملمستش أي كورة',
          'فاول! الكرة البيضاء لم تلمس أي كرة',
          'Foul! The cue ball touched no ball',
        );
      case 'wrong-ball-first':
        return _tr(
          'فاول! لمست كورة غلط الأول',
          'فاول! لمست كرة خاطئة أولًا',
          'Foul! Wrong ball first',
        );
      case 'scratch':
        return _tr(
          'فاول! الكورة البيضا دخلت الجيب',
          'فاول! الكرة البيضاء دخلت الجيب',
          'Foul! The cue ball was pocketed',
        );
      case 'cue-off-table':
        return _tr(
          'فاول! الكورة البيضا طلعت برّه الطاولة',
          'فاول! الكرة البيضاء خرجت من الطاولة',
          'Foul! The cue ball left the table',
        );
      case 'jumped':
        return _tr(
          'فاول! كورة نطّت برّه الطاولة',
          'فاول! كرة قفزت خارج الطاولة',
          'Foul! A ball jumped off the table',
        );
      case 'no-rail':
        return _tr(
          'فاول! مفيش كورة لمست الباند بعد اللمسة',
          'فاول! لا كرة لمست الحافة بعد اللمسة',
          'Foul! No ball hit a rail after contact',
        );
      case 'wrong-pocket':
        return _tr(
          'فاول! الكورة دخلت في جيب غير اللي اتنده عليه',
          'فاول! الكرة دخلت في جيب غير الذي تم النداء عليه',
          'Foul! The ball dropped in a pocket other than the called one',
        );
      default:
        return code.isEmpty
            ? _tr('حصلت مشكلة', 'حدثت مشكلة', 'Something went wrong')
            : code;
    }
  }

  String _groupLabel(String? group) {
    switch (group) {
      case 'solids':
        return _tr('سادة', 'سادة', 'Solids');
      case 'stripes':
        return _tr('مخططة', 'مخططة', 'Stripes');
      default:
        return _tr('طاولة مفتوحة', 'طاولة مفتوحة', 'Open table');
    }
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
  }

  /// The reference's in-match announcements: "You are breaking, good
  /// luck!", "You are Solids!", "Mateo has the ball in hand". They are
  /// not errors, so they never get the warning styling - they use the
  /// same plain top banner as everything else.
  void _announce(String message) => _toast(message);

  List<PoolBall> get _drawBalls => _displayBalls ?? _balls;

  PoolBall? get _cueBall {
    for (final b in _drawBalls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  /// Whether the one-time line that says how a shot is taken belongs on
  /// screen: the player's turn, before they have touched anything.
  bool get _showShotHint =>
      !_shotHintDone && !_gameOver && !_aiThinking && _seatIsHuman(_turn);

  bool get _canShoot =>
      !_gameOver &&
      !_playingTrajectory &&
      !_aiThinking &&
      _ballInHandSeat == null &&
      (_practice || _seatIsHuman(_turn));

  bool get _onEight =>
      poolIsOnEight(group: _groups[_turn], balls: _balls);

  /// Is [seat] required to call a pocket before shooting? On the 8, or
  /// on every shot under the "Call Pocket on All Shots" event variant
  /// (or a Creator challenge with call-pocket on). The break is exempt
  /// (the engine never requires a call there) and practice has no
  /// rules at all.
  bool _callRequiredForSeat(int seat) =>
      !_practice &&
      !_isBreak &&
      (poolIsOnEight(group: _groups[seat], balls: _balls) ||
          widget.config.callPocketAllShots ||
          (_isCreator &&
              (widget.config.creatorChallenge?.callPocket ?? false)));

  /// Does the player owe a call right now (their turn, able to shoot)?
  bool get _callRequired =>
      !_gameOver &&
      !_playingTrajectory &&
      !_aiThinking &&
      _ballInHandSeat == null &&
      _seatIsHuman(_turn) &&
      _callRequiredForSeat(_turn);

  @override
  void initState() {
    super.initState();
    // Matches are landscape (بالعرض): force landscape even when the
    // phone is held vertically. The pool orientation setting is
    // restored on dispose.
    _lockLandscape();
    loadPoolTableImage().then((img) {
      if (mounted && img != null) setState(() => _tableImage = img);
    });
    _startTime = DateTime.now();
    _cueId = widget.config.cueId;
    _chatBackend = LocalChatBackend();
    SoundManager.stopMusic();
    // Creator Mode starts from its own layout, not the standard rack.
    if (_isCreator) {
      _balls = _initialBalls();
      final challenge = widget.config.creatorChallenge;
      _crShotsLeft = challenge?.shotsAllowed ?? 0;
      _crTimeLeft = challenge?.timeLimitSeconds ?? 0;
    }
    if (_isQuickFire) _qfTimeLeft = widget.config.quickFireSeconds;
    _startArcadeTimers();
    _reloadMatchSettings();
    _loadIdentity();
    _reloadCueCharge();
  }

  /// Force landscape for the match. Fire-and-forget: on web the
  /// platform channel is a no-op (caught below).
  Future<void> _lockLandscape() async {
    try {
      await SystemChrome.setPreferredOrientations(
        const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      );
    } catch (_) {}
  }

  /// Leaving the match gives orientation back to the pool world's
  /// setting: portrait lock when auto-rotate is OFF, free rotation
  /// when ON — the same setting the hub applies on load. It is NOT
  /// "all orientations": an auto-rotate-OFF user stays portrait
  /// outside matches.
  Future<void> _restorePoolOrientation() async {
    final autoRotate = await PoolSettingsService().autoRotate();
    await PoolSettingsService.applyOrientation(autoRotate: autoRotate);
  }

  /// (Re)read the Settings match config: the in-game ⋮ sheet's
  /// aim-guide switch composes with the Settings "Disable guideline
  /// in Offline Mode" flag inside [PoolSettingsMatchConfig].
  Future<void> _reloadMatchSettings() async {
    final match = await PoolSettingsService().loadMatchConfig(offline: true);
    if (mounted) setState(() => _match = match);
  }

  @override
  void dispose() {
    _restorePoolOrientation();
    _playTimer?.cancel();
    _qfTimer?.cancel();
    _crTimer?.cancel();
    _chatBackend.dispose();
    _aiToken++;
    super.dispose();
  }

  /// Fresh rack, same config (rematch / re-rack). Arcade modes reset
  /// their clock / shot counters too, so a rematch is a fresh run.
  void _resetGame() {
    _playTimer?.cancel();
    _playTimer = null;
    _qfTimer?.cancel();
    _qfTimer = null;
    _crTimer?.cancel();
    _crTimer = null;
    _aiToken++;
    setState(() {
      _balls = _initialBalls();
      _groups = <String?>[null, null];
      _turn = 0;
      _isBreak = true;
      _aimAngle = 0;
      _power = 0.5;
      _spin = const PoolSpin();
      _pulling = false;
      _placeX = null;
      _placeY = null;
      _ballInHandSeat = null;
      _aiThinking = false;
      _playFrames = const [];
      _playPos = 0;
      _displayBalls = null;
      _pendingSim = null;
      _gameOver = false;
      _result = null;
      _xpGain = null;
      _xpRecorded = false;
      _practiceEightDown = false;
      _potted = <int>[0, 0];
      _startTime = DateTime.now();
      _calledPocket = null;
      _pendingCalledPocket = null;
      _pendingCallRequired = false;
      _showWinnerScreen = false;
      _streak = null;
      _passedFriends = const <String>[];
      _hooksRecorded = false;
      _qfTimeLeft = widget.config.quickFireSeconds;
      _qfBalls = 0;
      _qfScore = 0;
      _qfStreak = 0;
      _crShotsLeft = widget.config.creatorChallenge?.shotsAllowed ?? 0;
      _crTimeLeft = widget.config.creatorChallenge?.timeLimitSeconds ?? 0;
      _crBallsPotted = 0;
      _crShotsUsed = 0;
    });
    // The reference greets the breaker before the first shot of a real
    // match. Arcade modes and pass n' play keep their own status line,
    // which already says whose break it is.
    if (!_practice && !_isQuickFire && !_isCreator && !_isPassNPlay) {
      _announce(
        _tr(
          'أنت اللي بتكسر — حظ سعيد!',
          'أنت من يفتح اللعب — حظًا سعيدًا!',
          'You are breaking, good luck!',
        ),
      );
    }
    _startArcadeTimers();
  }

  // ------------------------------------------------------------------
  // Shooting: one shared path for the player and the AI.
  // ------------------------------------------------------------------

  void _shoot() {
    if (!_canShoot) return;
    _shotHintDone = true;
    // Call-pocket: no shot until the owed pocket is called.
    if (_callRequired && _calledPocket == null) {
      _toast(
        _tr(
          'اختار الجيب الأول — دوس على جيب في الطاولة أو على زرار النداء',
          'اختر الجيب أولًا — اضغط على جيب في الطاولة أو على زر النداء',
          'Call a pocket first — tap a pocket on the table or the call button',
        ),
      );
      return;
    }
    // Stage 2: the equipped cue's stats are real — Force scales the
    // shot power, Spin scales the cue-ball spin. (Aim/Time take effect
    // in online play, stage 3.)
    // The cue's charge steps down with every shot the human plays.
    if (_seatIsHuman(_turn)) {
      PoolProfileService().drainCueCharge(_cueId).then((v) {
        if (mounted) setState(() => _cueCharge = v);
      });
    }
    final cue = poolCueById(_cueId);
    final spin = PoolSpin(
      x: (_spin.x * cue.spinMultiplier).clamp(-1.0, 1.0),
      y: (_spin.y * cue.spinMultiplier).clamp(-1.0, 1.0),
    );
    _resolveShot(
      angle: _aimAngle,
      power: (_power * cue.forceMultiplier).clamp(0.05, 1.0),
      spin: spin,
      calledPocket: _calledPocket,
    );
  }

  void _resolveShot({
    required double angle,
    required double power,
    required PoolSpin spin,
    int? calledPocket,
  }) {
    if (_playingTrajectory || _gameOver) return;
    final shooterSeat = _turn;
    final shooterGroup = _groups[shooterSeat];
    final isBreak = _isBreak;
    final onEight = poolIsOnEight(group: shooterGroup, balls: _balls);
    if (_isNineBall) _pendingNineLowest = poolNineBallLowest(_balls);
    final sim = poolSimulate(_balls, angle: angle, power: power, spin: spin);
    _pendingSim = sim;
    _pendingSeat = shooterSeat;
    _pendingGroup = shooterGroup;
    _pendingBreak = isBreak;
    _pendingOnEight = onEight;
    // Capture the call now: the live _calledPocket is cleared below,
    // and the groups / break flag change before playback ends.
    _pendingCalledPocket = calledPocket;
    _pendingCallRequired = _callRequiredForSeat(shooterSeat);
    // The strike is its own sound, not the UI click. A missing asset
    // is silent, not a crash: playSfx catches and drops the error.
    SoundManager.playSound('cue_strike.mp3');
    if (shooterSeat == 0) PoolHaptics.light();
    setState(() {
      _pulling = false;
      _power = 0.5;
      _spin = const PoolSpin();
      _calledPocket = null;
    });
    _startPlayback(sim.trajectory);
  }

  void _startPlayback(List<List<List<double>>> frames) {
    _playFrames = frames;
    _playPos = 0;
    _ballRoll.clear();
    _ballLast.clear();
    _applyPlaybackFrame();
    _playTimer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (!mounted) return;
      _playPos += 1;
      if (_playPos >= _playFrames.length - 1) {
        _stopPlayback();
        _finishShot();
        return;
      }
      _applyPlaybackFrame();
    });
    setState(() {});
  }

  void _applyPlaybackFrame() {
    final frames = _playFrames;
    if (frames.isEmpty) return;
    final i = _playPos.floor().clamp(0, frames.length - 1);
    final j = _playPos.ceil().clamp(0, frames.length - 1);
    final f = _playPos - i;
    final finalBalls = _pendingSim?.balls ?? _balls;
    final balls = <PoolBall>[];
    final frame = frames[i];
    final next = frames[j];
    for (var n = 0; n < frame.length && n < 16; n++) {
      final x0 = frame[n][0];
      final y0 = frame[n][1];
      final x1 = n < next.length ? next[n][0] : x0;
      final y1 = n < next.length ? next[n][1] : y0;
      // A ball pocketed in the final state is already down, like the
      // online screen (the painter hides balls inside a pocket anyway).
      final wasPocketed =
          n < finalBalls.length ? finalBalls[n].pocketed : false;
      final x = x0 + (x1 - x0) * f;
      final y = y0 + (y1 - y0) * f;
      // Rolling, not sliding: the ball turns by the distance it has just
      // covered divided by its own radius, and the turn follows the
      // direction of travel - clockwise when it goes right, the other
      // way when it comes back - so the pattern sweeps the way the ball
      // is going.
      final last = _ballLast[n];
      if (last != null && !wasPocketed) {
        final dx = x - last.dx;
        final dy = y - last.dy;
        final moved = math.sqrt(dx * dx + dy * dy);
        if (moved > 0) {
          final spin = moved / poolBallRadius * (dx >= 0 ? 1 : -1);
          _ballRoll[n] = (_ballRoll[n] ?? 0) + spin;
        }
      }
      _ballLast[n] = Offset(x, y);
      balls.add(
        PoolBall(
          n: n,
          x: x,
          y: y,
          pocketed: wasPocketed,
          roll: _ballRoll[n] ?? 0,
        ),
      );
    }
    setState(() => _displayBalls = balls);
  }

  void _stopPlayback() {
    _playTimer?.cancel();
    _playTimer = null;
    _playFrames = const [];
    setState(() => _displayBalls = null);
  }

  /// Playback done: snap to the final ball states, then decide the shot.
  void _finishShot() {
    final sim = _pendingSim;
    if (sim == null) return;
    _pendingSim = null;
    // Keep the turn each ball ended the shot with, so the pattern does
    // not snap back to its starting angle the moment playback stops.
    for (final b in sim.balls) {
      final roll = _ballRoll[b.n];
      if (roll != null) b.roll = roll;
    }
    setState(() {
      _balls = sim.balls;
      _isBreak = false;
    });
    if (_practice) {
      _finishPracticeShot(sim);
    } else if (_isQuickFire) {
      _finishQuickFireShot(sim);
    } else if (_isCreator) {
      _finishCreatorShot(sim);
    } else {
      _finishMatchShot(sim);
    }
  }

  /// Scratch in a solo arcade run: respot on the head spot when it is
  /// free, otherwise the player places the cue ball by hand. Shared by
  /// practice, Quick Fire and Creator Mode (no fouls in any of them).
  void _respotCueAfterScratch(PoolSimResult sim) {
    if (!sim.cuePocketed && !sim.cueOffTable) return;
    if (poolPlacementValid(_balls, poolHeadStringX, poolTableHeight / 2)) {
      _placeCueBall(poolHeadStringX, poolTableHeight / 2);
    } else {
      setState(() => _ballInHandSeat = 0);
      _toast(
        _tr(
          'الكورة البيضا دخلت — حطها في أي مكان فاضي',
          'الكرة البيضاء دخلت — ضعها في أي مكان فارغ',
          'Cue ball pocketed — place it on any empty spot',
        ),
      );
    }
  }

  /// Quick Fire: every object ball potted counts (the 8 included —
  /// there is no 8-ball rule in a shootout). Consecutive potting
  /// shots build a streak that adds bonus score; clearing the table
  /// re-racks and the clock keeps running. No fouls.
  void _finishQuickFireShot(PoolSimResult sim) {
    _respotCueAfterScratch(sim);
    final potted = sim.pocketed.where((n) => n != 0).toList();
    if (potted.isNotEmpty) {
      _qfStreak++;
      setState(() {
        _qfBalls += potted.length;
        // Score = balls potted + streak bonus: the 2nd potting shot in
        // a row adds +1, the 3rd +2, and so on.
        _qfScore += potted.length + (_qfStreak - 1);
        _potted[0] += potted.length;
      });
      PoolHaptics.medium();
    } else {
      setState(() => _qfStreak = 0);
    }
    // Table cleared: fresh rack, same clock, same score.
    if (_balls
        .where((b) => b.n >= 1 && b.n <= 15 && b.onTable)
        .isEmpty) {
      setState(() {
        _balls = poolRackedBalls();
        _isBreak = true;
      });
      _toast(
        _tr(
          'الطاولة خلصت — ترتيبة جديدة، كمّل!',
          'انتهت الطاولة — ترتيب جديد، واصل!',
          'Table cleared — fresh rack, keep going!',
        ),
      );
    }
  }

  /// Creator Mode: the challenge is complete the moment the target
  /// ball drops (in the called pocket, when call-pocket is on).
  /// Anything else just clears the way — until the shots or the time
  /// run out.
  void _finishCreatorShot(PoolSimResult sim) {
    _crShotsUsed++;
    _respotCueAfterScratch(sim);
    final challenge = widget.config.creatorChallenge;
    if (challenge == null) return;
    final potted = sim.pocketed.where((n) => n != 0).toList();
    if (potted.isNotEmpty) {
      setState(() {
        _crBallsPotted += potted.length;
        _potted[0] += potted.length;
      });
      PoolHaptics.medium();
    }
    if (!potted.contains(challenge.targetBall)) {
      if (challenge.shotsAllowed > 0) {
        setState(() => _crShotsLeft--);
        if (_crShotsLeft <= 0) {
          _endCreator(completed: false, reason: 'creator-shots-out');
        }
      }
      return;
    }
    // The target ball dropped. With call-pocket on it must be in the
    // called pocket — [PoolSimResult.pocketedPockets] says where each
    // ball actually dropped. The break is exempt (no call was owed).
    if (challenge.callPocket && !_pendingBreak) {
      final idx = sim.pocketed.indexOf(challenge.targetBall);
      final pocket = idx >= 0 && idx < sim.pocketedPockets.length
          ? sim.pocketedPockets[idx]
          : null;
      if (pocket == null || pocket != _pendingCalledPocket) {
        _endCreator(completed: false, reason: 'creator-wrong-pocket');
        return;
      }
    }
    _endCreator(completed: true, reason: 'creator-complete');
  }

  /// Quick Fire run over (clock hit zero, or the player ended it
  /// early): banks the run once — standard match payout plus 100 coins
  /// per ball potted (the submenu's rate).
  Future<void> _endQuickFire() async {
    if (_gameOver) return;
    _qfTimer?.cancel();
    _qfTimer = null;
    await _finishWithResult(
      winnerSeat: 0,
      reason: 'quick-fire-time',
      ballsPottedByWinner: _qfBalls,
      score: _qfScore,
      extraCoins: 100 * _qfBalls,
    );
  }

  /// A Creator challenge ended: banks it once (a completed challenge
  /// pays like a win, a failed one like a loss), then shows the
  /// shareable challenge summary sheet with the code to copy.
  Future<void> _endCreator({
    required bool completed,
    required String reason,
  }) async {
    if (_gameOver) return;
    _crTimer?.cancel();
    _crTimer = null;
    final challenge = widget.config.creatorChallenge;
    await _finishWithResult(
      winnerSeat: completed ? 0 : 1,
      reason: reason,
      ballsPottedByWinner: _crBallsPotted,
    );
    if (challenge == null || !mounted) return;
    // Let the win overlay land first, then slide the summary sheet up
    // over it — closing the sheet reveals the result screen.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    await showPoolChallengeSummarySheet(
      context: context,
      language: widget.currentLanguage,
      challenge: challenge,
      completed: completed,
      reasonLabel: _reasonLabel(reason),
      ballsPotted: _crBallsPotted,
      shotsUsed: _crShotsUsed,
      duration: DateTime.now().difference(_startTime),
    );
  }

  void _finishPracticeShot(PoolSimResult sim) {
    // Scratch in practice: respot on the head spot when it is free,
    // otherwise the player places the cue ball by hand.
    if (sim.cuePocketed || sim.cueOffTable) {
      if (poolPlacementValid(
        _balls,
        poolHeadStringX,
        poolTableHeight / 2,
      )) {
        _placeCueBall(poolHeadStringX, poolTableHeight / 2);
      } else {
        setState(() => _ballInHandSeat = 0);
        _toast(
          _tr(
            'الكورة البيضا دخلت — حطها في أي مكان فاضي',
            'الكرة البيضاء دخلت — ضعها في أي مكان فارغ',
            'Cue ball pocketed — place it on any empty spot',
          ),
        );
      }
    }
    if (sim.eightPocketed) {
      setState(() => _practiceEightDown = true);
      _toast(
        _tr(
          'ضربة حلوة — الثمانية دخلت!',
          'ضربة جميلة — الثمانية دخلت!',
          'Nice shot — 8-ball down!',
        ),
      );
    }
  }

  void _finishMatchShot(PoolSimResult sim) {
    final outcome = poolAnalyzeShot(
      shooterSeat: _pendingSeat,
      shooterGroup: _pendingGroup,
      isBreak: _pendingBreak,
      shooterOnEight: _pendingOnEight,
      sim: sim,
      calledPocket: _pendingCalledPocket,
      callPocketRequired: _pendingCallRequired,
    );
    final seat = _pendingSeat;
    // Nine ball's whole rule: the 9 goes down and the shooter wins on
    // the spot, whoever was on what. Built as an ordinary outcome so it
    // banks through exactly the same path as any other win.
    if (_isNineBall && outcome.pocketed.contains(9)) {
      _endGame(
        PoolShotOutcome(
          foul: false,
          foulReason: null,
          eightPocketed: false,
          shooterWins: true,
          shooterLoses: false,
          endReason: 'nineBall',
          assignedGroup: null,
          opponentGroup: null,
          shooterContinues: false,
          pocketed: outcome.pocketed,
          jumped: const <int>[],
          firstContact: outcome.firstContact,
        ),
      );
      return;
    }
    // Nine ball: the first contact must be the lowest ball left. This
    // is the one nine-ball rule with teeth, and it is checked here
    // against the table as it stood when the shot was taken, so the
    // 8-ball resolver above is untouched.
    if (_isNineBall &&
        poolNineBallFoul(
              lowestBefore: _pendingNineLowest,
              firstContact: outcome.firstContact,
            ) ==
            'wrong-ball') {
      _toast(
        _tr(
          'فاول! لازم تضرب الكورة رقم $_pendingNineLowest الأول',
          'فاول! يجب ضرب الكرة رقم $_pendingNineLowest أولًا',
          'Foul! Ball $_pendingNineLowest is the lowest on the table',
        ),
      );
      setState(() {
        _turn = 1 - seat;
        _ballInHandSeat = _turn;
      });
      _maybeAiTurn();
      return;
    }
    if (outcome.assignedGroup != null) {
      _groups[seat] = outcome.assignedGroup;
      // The rules fix reports the other seat's group with the same
      // outcome; without this the vs-AI and pass-n-play games stay
      // wrong about the opponent's group. Keep this line in every
      // later version of this file - it compiles either way, so
      // nothing will flag it if it goes missing.
      _groups[1 - seat] = outcome.opponentGroup;
      // Say it the moment the table is decided, the way the reference
      // does: the next shot depends on it, so it is not just colour.
      final mine = _groups[0];
      if (!_isPassNPlay && mine != null) {
        _announce(
          mine == 'solids'
              ? _tr('أنت الكور الصلدة!', 'أنت الكور الصلدة!', 'You are Solids!')
              : _tr('أنت الكور المخططة!', 'أنت الكور المخططة!',
                  'You are Stripes!'),
        );
      }
    }
    _potted[seat] += outcome.pocketed.where((n) => n != 8).length;
    if (outcome.pocketed.isNotEmpty && seat == 0) PoolHaptics.medium();
    if (outcome.gameOver) {
      _endGame(outcome);
      return;
    }
    if (outcome.foul) {
      final reason = outcome.foulReason ?? '';
      setState(() {
        _turn = 1 - seat;
        _ballInHandSeat = _turn;
      });
      // The reference names what happened and then who picks the ball
      // up: "You potted the cue ball!" and "Mateo has the ball in hand".
      // Both go in one banner - two banners in the same frame would show
      // only the second.
      final what = reason == 'scratch'
          ? (seat == 0
              ? _tr('دخّلت الكورة البيضا!', 'أدخلت الكرة البيضاء!',
                  'You potted the cue ball!')
              : _tr(
                  '${_seatName(seat)} دخّل الكورة البيضا!',
                  '${_seatName(seat)} أدخل الكرة البيضاء!',
                  '${_seatName(seat)} potted the cue ball!',
                ))
          : _foulLabel(reason);
      final hand = _ballInHandSeat == 0
          ? _tr('والكورة في إيدك', 'والكرة في يدك', 'You have the ball in hand')
          : _tr(
              'والكورة في إيد ${_seatName(_ballInHandSeat!)}',
              'والكرة في يد ${_seatName(_ballInHandSeat!)}',
              '${_seatName(_ballInHandSeat!)} has the ball in hand',
            );
      _toast('$what $hand');
      _maybeAiTurn();
      return;
    }
    if (outcome.shooterContinues) {
      setState(() => _turn = seat);
      _maybeAiTurn();
      return;
    }
    setState(() => _turn = 1 - seat);
    _maybeAiTurn();
  }

  /// A vs-AI / Pass n' Play game ended on a shot: the winner is the
  /// shooter (or the other seat) per the outcome, then the shared
  /// banking path runs. Pass n' Play adds the pot (2 x entry fee) as
  /// extra coins — the winner takes the pot.
  Future<void> _endGame(PoolShotOutcome outcome) async {
    final winnerSeat = outcome.shooterWins ? _pendingSeat : 1 - _pendingSeat;
    await _finishWithResult(
      winnerSeat: winnerSeat,
      reason: outcome.endReason ?? 'eight',
      ballsPottedByWinner: _potted[winnerSeat],
      extraCoins: _isPassNPlay ? widget.config.entryFee * 2 : 0,
    );
  }

  /// The ONE banking path for every finished match (vs AI, Pass n'
  /// Play, Quick Fire, Creator): XP, then [PoolProgress.recordMatchEnd]
  /// exactly once (coins / trophies / missions / pass points), then
  /// the streak / VIP hooks exactly once. [extraCoins] are mode
  /// winnings on top of the standard payout (Quick Fire 100/ball,
  /// Pass n' Play pot) — added to the wallet and folded into the
  /// displayed prize.
  Future<void> _finishWithResult({
    required int winnerSeat,
    required String reason,
    required int ballsPottedByWinner,
    int score = 0,
    int extraCoins = 0,
  }) async {
    final duration = DateTime.now().difference(_startTime);
    final won = winnerSeat == 0;
    // Trophies BEFORE the economy banks this match: the passed-friend
    // check compares the ladder around this value with the total after.
    var trophiesBefore = 0;
    try {
      trophiesBefore = await PoolLeaderboardService().trophies();
    } catch (_) {
      // Local economy must never break the result screen.
    }
    SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
    setState(() {
      _gameOver = true;
      _result = PoolMatchResult(
        winnerSeat: winnerSeat,
        reason: reason,
        ballsPottedByWinner: ballsPottedByWinner,
        duration: duration,
        xpEarned: 0,
        score: score,
      );
    });
    if (_xpRecorded) return;
    _xpRecorded = true;
    try {
      final gain = await PoolProfileService().recordMatch(_result!);
      if (!mounted) return;
      setState(() {
        _xpGain = gain;
        _result = PoolMatchResult(
          winnerSeat: winnerSeat,
          reason: reason,
          ballsPottedByWinner: ballsPottedByWinner,
          duration: duration,
          xpEarned: gain.gained,
          score: score,
        );
      });
    } catch (_) {
      // XP is local (SharedPreferences); a failure must never block the
      // result screen — the game is already over.
    }
    // Stage 2: bank the match into the pool economy (wallet, missions,
    // pass points, trophies). Practice pays nothing — free coins would
    // be an exploit.
    try {
      if (!_practice) {
        final payout = await PoolProgress.recordMatchEnd(
          result: _result!,
          ballsPottedByYou: _potted[0],
          difficulty: widget.config.difficulty,
        );
        if (extraCoins > 0) {
          final balance = await PoolWalletService().addCoins(extraCoins);
          payout.coins += extraCoins;
          payout.balanceAfter = balance;
        }
        if (!mounted) return;
        setState(() => _payout = payout);
      }
    } catch (_) {
      // Local economy must never break the result screen.
    }
    // Match-end hooks (streaks / VIP / passed friends). Runs once per
    // game, after the economy — never from practice. Missions are NOT
    // recorded here: PoolProgress.recordMatchEnd already feeds them
    // (recordEvent), and calling PoolMissions.recordMatchEnd too would
    // double-count every played/won match. Rings need a ranked venue,
    // which a local vs-AI match has none (see report).
    if (!_practice && !_hooksRecorded) {
      _hooksRecorded = true;
      try {
        await PoolStreaks.recordMatch(won: won);
        await PoolVip.recordMatch(
          won: won,
          coinsWon: _payout?.coins ?? 0,
        );
        final streak = await PoolStreaks.currentStreak;
        final trophiesAfter = _payout?.trophies ?? trophiesBefore;
        final passed = won
            ? poolPassedFriends(
                opponents: PoolLeaderboardService.localLadder(
                  myName: widget.myName,
                  myTrophies: trophiesBefore,
                ).where((e) => !e.isYou).toList(),
                trophiesBefore: trophiesBefore,
                trophiesAfter: trophiesAfter,
              )
            : const <String>[];
        if (!mounted) return;
        setState(() {
          _streak = streak;
          _passedFriends = passed;
        });
        await PoolVip.checkLevelUp(context);
      } catch (_) {
        // Local hooks must never break the result screen.
      }
    }
  }

  // ------------------------------------------------------------------
  // AI turn.
  // ------------------------------------------------------------------

  void _maybeAiTurn() {
    if (widget.config.mode != PoolMatchMode.vsAi) return;
    if (_practice || _gameOver || _turn != 1 || _playingTrajectory) return;
    final token = ++_aiToken;
    if (_ballInHandSeat == 1) {
      // AI places the cue ball, then shoots.
      setState(() => _aiThinking = true);
      Future.delayed(const Duration(milliseconds: 900), () {
        if (!mounted || token != _aiToken || _gameOver || _turn != 1) {
          return;
        }
        final spot = poolAiPlaceCue(_balls);
        _placeCueBall(spot.x, spot.y);
        setState(() => _aiThinking = false);
        _maybeAiTurn();
      });
      return;
    }
    setState(() => _aiThinking = true);
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted ||
          token != _aiToken ||
          _gameOver ||
          _turn != 1 ||
          _playingTrajectory) {
        return;
      }
      final aiGroup = _groups[1];
      final shot = poolChooseAiShot(
        balls: _balls,
        group: aiGroup,
        onEight: poolIsOnEight(group: aiGroup, balls: _balls),
        isBreak: _isBreak,
        difficulty: widget.config.difficulty,
      );
      // The AI calls the pocket it is actually shooting at.
      final aiCalled = _callRequiredForSeat(1)
          ? poolAiCalledPocket(_balls, shot.angle)
          : null;
      setState(() {
        _aiThinking = false;
        _aimAngle = shot.angle;
        _power = shot.power;
      });
      _resolveShot(
        angle: shot.angle,
        power: shot.power,
        spin: shot.spin,
        calledPocket: aiCalled,
      );
    });
  }

  /// Put the cue ball at (x, y) and clear ball in hand.
  void _placeCueBall(double x, double y) {
    for (final b in _balls) {
      if (b.n == 0) {
        b.x = x;
        b.y = y;
        b.vx = 0;
        b.vy = 0;
        b.wx = 0;
        b.wy = 0;
        b.wz = 0;
        b.pocketed = false;
        b.offTable = false;
        break;
      }
    }
    setState(() {
      _ballInHandSeat = null;
      _placeX = null;
      _placeY = null;
    });
  }

  // ------------------------------------------------------------------
  // Gestures (mirror the online screen).
  // ------------------------------------------------------------------

  /// Table coordinates of a pointer position inside the table widget.
  (double, double) _toTable(Offset local, Size size) {
    // Undo the camera tilt first: the table is drawn projected, so a
    // screen point has to come back to the flat playfield before the
    // aim maths sees it.
    local = PoolTableCamera.unproject(local, size);
    final scale = math.min(
      size.width / poolViewWidth,
      size.height / poolViewHeight,
    );
    final ox = (size.width - poolViewWidth * scale) / 2;
    final oy = (size.height - poolViewHeight * scale) / 2;
    return (
      (local.dx - ox) / scale - poolViewRail,
      (local.dy - oy) / scale - poolViewRail,
    );
  }

  void _onPanStart(DragStartDetails d, Size size) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (_ballInHandSeat != null) {
      // Ball in hand: the drag previews the spot; releasing places it.
      // Only the human seat holding it can place it.
      if (_seatIsHuman(_ballInHandSeat!)) {
        if (poolPlacementValid(_balls, tx, ty)) {
          setState(() {
            _placeX = tx;
            _placeY = ty;
          });
        } else {
          setState(() {
            _placeX = null;
            _placeY = null;
          });
        }
      }
      return;
    }
    if (!_seatIsHuman(_turn)) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    // The player is on the table: they have found the cue, so the line
    // that tells them it can be pulled has done its job.
    if (!_shotHintDone) setState(() => _shotHintDone = true);
    final dx = tx - cue.x;
    final dy = ty - cue.y;
    if (dx * dx + dy * dy < 16) {
      // Drag started on the cue ball: pull back to set power, release
      // to shoot (Miniclip style).
      _pulling = true;
      _pullStartX = tx;
      _pullStartY = ty;
      setState(() => _power = 0.05);
    } else {
      // Drag anywhere else: aim the cue at the pointer, and remember
      // where the drag began so a backwards pull can take over.
      setState(() => _aimAngle = math.atan2(dy, dx));
      _aimDragX = tx;
      _aimDragY = ty;
    }
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (_ballInHandSeat != null) {
      if (_seatIsHuman(_ballInHandSeat!)) {
        if (poolPlacementValid(_balls, tx, ty)) {
          setState(() {
            _placeX = tx;
            _placeY = ty;
          });
        }
      }
      return;
    }
    if (!_seatIsHuman(_turn)) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    if (_pulling) {
      final dx = tx - _pullStartX;
      final dy = ty - _pullStartY;
      final dist = math.sqrt(dx * dx + dy * dy);
      // Sensitivity scales the pull-back power mapping.
      setState(
        () => _power = PoolSettingsMatchConfig.powerForPullDistance(
          dist,
          _match.sensitivityMultiplier,
        ),
      );
    } else {
      // A drag that started anywhere becomes the pull once it travels
      // backwards along the aim: the recording has the cue drawn from
      // the table's edge as well as from the ball, and pulling back is
      // what sets the power. The threshold is about half a ball, so a
      // sideways aim never trips it. Power then measures from the point
      // the pull took over, so it opens from zero instead of jumping.
      final ax = _aimDragX;
      final ay = _aimDragY;
      if (ax != null && ay != null) {
        final back = -(math.cos(_aimAngle) * (tx - ax) +
            math.sin(_aimAngle) * (ty - ay));
        if (back > 1.2) {
          _pulling = true;
          _pullStartX = tx;
          _pullStartY = ty;
          setState(() => _power = 0.05);
          return;
        }
      }
      // Sensitivity scales the aim-drag delta (slow cues turn
      // sluggishly, fast cues snap to the pointer).
      final target = math.atan2(ty - cue.y, tx - cue.x);
      setState(
        () => _aimAngle = PoolSettingsMatchConfig.applyAimSensitivity(
          _aimAngle,
          target,
          _match.sensitivityMultiplier,
        ),
      );
    }
  }

  /// Tap to Aim: a tap on the table sets the aim angle toward the tap
  /// point (instead of only drag-aim). Only when the setting is on.
  void _onTapDown(TapDownDetails d, Size size) {
    // Calling a pocket by tapping it on the table works even when
    // Tap to Aim is off — it is a call, not an aim.
    if (_callRequired && _calledPocket == null) {
      final (tx, ty) = _toTable(d.localPosition, size);
      final pocket = poolNearestPocketIndex(tx, ty);
      if (pocket != null) {
        SoundManager.playClick();
        setState(() => _calledPocket = pocket);
      }
      return;
    }
    if (!_match.tapToAim || _gameOver || _playingTrajectory || _aiThinking) {
      return;
    }
    if (_ballInHandSeat != null) return;
    if (!_seatIsHuman(_turn)) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    setState(() => _aimAngle = math.atan2(ty - cue.y, tx - cue.x));
  }

  /// Call-pocket picker sheet (also reachable from the call banner).
  Future<void> _pickCallPocket() async {
    if (!_callRequired && _calledPocket == null) return;
    final picked = await showPoolCallPocketSheet(
      context,
      language: widget.currentLanguage,
      selected: _calledPocket,
    );
    if (picked != null && mounted) {
      setState(() => _calledPocket = picked);
    }
  }

  /// In-match chat: a fixed set of quick words, nothing typed and
  /// nothing stored. The recording is explicit that the match keeps no
  /// free chat - only a few small phrases that carry weight - so the
  /// free-text sheet stays out of this screen entirely.
  Future<void> _showChat() async {
    final phrases = <String>[
      _tr('حظ موفق', 'حظ موفق', 'Good luck'),
      _tr('ضربة حلوة', 'ضربة حلوة', 'Nice shot'),
      _tr('دورك', 'دورك', 'Your turn'),
      _tr('قريب أوي', 'قريب جدًا', 'So close'),
      _tr('أحسنت', 'أحسنت', 'Well played'),
      _tr('شكراً', 'شكراً', 'Thanks'),
    ];
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF16243A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _tr('كلمات سريعة', 'كلمات سريعة', 'Quick words'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in phrases)
                    ActionChip(
                      label: Text(p),
                      backgroundColor: const Color(0xFF22344F),
                      labelStyle: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                      onPressed: () => Navigator.of(ctx).pop(p),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) {
      SoundManager.playClick();
      _toast(picked);
    }
  }

  /// Cheer the opponent (local counters; the AI cheers back ~2/3).
  // ignore: unused_element
  Future<void> _cheer() async {
    final r = await PoolLocalCheers.sendCheer();
    if (!mounted) return;
    _toast(
      r.cheeredBack
          ? _tr('بعت تشجيع 👏 والخصم رد عليك 👏', 'أرسلت تشجيعًا 👏 ورد عليك الخصم 👏', 'Cheer sent 👏 — and the AI cheered you back 👏')
          : _tr('بعت تشجيع 👏', 'أرسلت تشجيعًا 👏', 'Cheer sent 👏'),
    );
  }

  /// Mid-match cue change: equip + swap the in-hand cue at once, so
  /// Force / Spin apply to the next shots.
  Future<void> _changeCue() async {
    if (_gameOver) return;
    final picked = await showPoolCueChangeSheet(
      context,
      currentCueId: _cueId,
      language: widget.currentLanguage,
    );
    if (picked == null || !mounted || picked == _cueId) return;
    await PoolCueOwnership().equip(picked);
    if (!mounted) return;
    setState(() => _cueId = picked);
    _reloadCueCharge();
    _toast(
      _tr(
        'العصاية اتغيرت: ${poolCueById(picked).nameAr}',
        'تم تغيير العصا: ${poolCueById(picked).nameAr}',
        'Cue changed: ${poolCueById(picked).name}',
      ),
    );
  }

  /// Opponent profile popup (winnings / cheers / club / cue).
  Future<void> _showOpponentPopup() async {
    final sent = await PoolLocalCheers.sentCount();
    final received = await PoolLocalCheers.receivedCount();
    if (!mounted) return;
    await showPoolOpponentPopup(
      context,
      profile: poolAiOpponentProfile(
        aiName: _aiName,
        easy: widget.config.difficulty == PoolDifficulty.easy,
        // I sent -> the AI received; the AI sent -> I received.
        cheersReceivedByAi: sent,
        cheersSentByAi: received,
      ),
      language: widget.currentLanguage,
    );
  }

  /// Top-right round spin button: opens the full spin picker sheet.
  Future<void> _showSpinSheet() async {
    if (!_canShoot) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              decoration: const BoxDecoration(
                color: Color(0xFF14102A),
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _tr('سبين', 'سبين', 'Spin'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _tr(
                      'حرّك النقطة الحمرا — فوق فولو، تحت درو، الجناب سبين جانبي',
                      'حرّك النقطة الحمراء — أعلى متابعة، أسفل سحب، الجوانب سبين جانبي',
                      'Drag the red dot — up is follow, down is draw, sides are side spin',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.65),
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PoolSpinSelector(
                    spin: _spin,
                    enabled: true,
                    onChanged: (spin) {
                      setState(() => _spin = spin);
                      setSheetState(() {});
                    },
                    label: '',
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () {
                        setState(() => _spin = const PoolSpin());
                        Navigator.of(context).pop();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(_tr('من غير سبين', 'بدون سبين', 'No spin')),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _onPanEnd(DragEndDetails d) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    if (_ballInHandSeat != null) {
      if (_seatIsHuman(_ballInHandSeat!)) {
        final px = _placeX;
        final py = _placeY;
        if (px != null && py != null) {
          SoundManager.playClick();
          _placeCueBall(px, py);
        } else {
          _toast(
            _tr(
              'المكان ده مينفعش — جرّب مكان فاضي بعيد عن الجيوب',
              'هذا المكان لا يصلح — جرّب مكانًا فارغًا بعيدًا عن الجيوب',
              'That spot does not work — try an empty spot away from the pockets',
            ),
          );
        }
      }
      return;
    }
    _aimDragX = null;
    _aimDragY = null;
    if (_pulling) {
      _pulling = false;
      if (_power >= 0.08) _shoot();
    }
  }

  String _statusText() {
    if (_gameOver) {
      final winner = _seatName(_result?.winnerSeat ?? 0);
      return _tr('$winner كسب الجيم', '$winner كسب الجيم', '$winner won the game');
    }
    if (_ballInHandSeat != null) {
      final holder = _seatName(_ballInHandSeat!);
      return _tr(
        'كورة حرة لـ$holder! دوس على الطاولة تحط الكورة البيضا',
        'كرة حرة لـ$holder! اضغط على الطاولة لتضع الكرة البيضاء',
        'Ball in hand for $holder! Tap the table to place the cue ball',
      );
    }
    if (_isQuickFire) {
      return _tr(
        '⏱ ${_durationText(Duration(seconds: _qfTimeLeft))} • سكور $_qfScore • ${_qfBalls} كورة',
        '⏱ ${_durationText(Duration(seconds: _qfTimeLeft))} • النتيجة $_qfScore • ${_qfBalls} كرة',
        '⏱ ${_durationText(Duration(seconds: _qfTimeLeft))} • Score $_qfScore • ${_qfBalls} balls',
      );
    }
    if (_isCreator) {
      final challenge = widget.config.creatorChallenge;
      final target = challenge?.targetBall ?? 8;
      final shots = challenge != null && challenge.shotsAllowed > 0
          ? _tr(' • فاضل $_crShotsLeft ضربة', ' • بقي $_crShotsLeft ضربة', ' • $_crShotsLeft shots left')
          : '';
      final time = challenge != null && challenge.timeLimitSeconds > 0
          ? ' • ⏱ ${_durationText(Duration(seconds: _crTimeLeft))}'
          : '';
      return _tr(
        'الهدف: الكورة رقم $target$shots$time',
        'الهدف: الكرة رقم $target$shots$time',
        'Target: ball $target$shots$time',
      );
    }
    if (_practice) {
      if (_practiceEightDown) {
        return _tr(
          'الثمانية دخلت! اعمل إعادة ترتيب تلعب تاني',
          'الثمانية دخلت! أعد الترتيب لتلعب مجددًا',
          '8-ball down! Re-rack to play again',
        );
      }
      return _tr(
        'تدريب — اضرب براحتك، مفيش فاولات',
        'تدريب — اضرب بحرية، لا فاولات',
        'Practice — shoot freely, no fouls',
      );
    }
    if (_aiThinking) {
      return _tr(
        'الذكاء الاصطناعي بيفكّر…',
        'الذكاء الاصطناعي يفكّر…',
        'Kivoo AI is thinking…',
      );
    }
    if (_turn == 1) {
      final name = _seatName(1);
      return _isPassNPlay
          ? _tr(
              'دور $name — عدّي الموبايل!',
              'دور $name — مرّر الهاتف!',
              '$name\'s turn — pass the phone!',
            )
          : _tr('دور $name', 'دور $name', '$name\'s turn');
    }
    if (_isBreak) {
      return _isPassNPlay
          ? _tr(
              'الكسرة بتاعت ${_seatName(0)} — صوّب واضرب!',
              'الكرة لـ${_seatName(0)} — صوّب واضرب!',
              '${_seatName(0)}\'s break — aim and shoot!',
            )
          : _tr(
              'الكسرة بتاعتك — صوّب واضرب!',
              'الكرة لك — صوّب واضرب!',
              'Your break — aim and shoot!',
            );
    }
    if (_onEight) {
      return _isPassNPlay
          ? _tr(
              'دور ${_seatName(0)} — فاضل الثمانية بس!',
              'دور ${_seatName(0)} — بقيت الثمانية فقط!',
              '${_seatName(0)}\'s turn — only the 8-ball left!',
            )
          : _tr(
              'دورك — فاضل الثمانية بس!',
              'دورك — بقيت الثمانية فقط!',
              'Your turn — only the 8-ball left!',
            );
    }
    return _isPassNPlay
        ? _tr(
            'دور ${_seatName(0)} — صوّب واضرب',
            'دور ${_seatName(0)} — صوّب واضرب',
            '${_seatName(0)}\'s turn — aim and shoot',
          )
        : _tr('دورك — صوّب واضرب', 'دورك — صوّب واضرب', 'Your turn — aim and shoot');
  }

  String _durationText(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// The back arrow: the way out of a match, which is what the bar was
  /// missing entirely. Mid-match that is a forfeit, so it runs the same
  /// confirmation as the sheet's Leave row; once the game is over there
  /// is nothing to forfeit and it simply pops back to the hub.
  void _leaveMatch() {
    if (_gameOver) {
      Navigator.of(context).pop();
      return;
    }
    _forfeit();
  }

  /// The ⋮ options sheet: Leave first (with the consequence in the row),
  /// then Cues, then music / SFX / vibration / aim guide / how-to-play.
  Future<void> _showOptions() async {
    await showPoolOptionsSheet(
      context,
      dark: true,
      language: widget.currentLanguage,
      matchFinished: _gameOver,
      onAimGuideChanged: _reloadMatchSettings,
      onForfeit: _forfeit,
      onChangeCue: _changeCue,
    );
  }

  /// Forfeit from the options sheet: vs AI the AI wins (banks like any
  /// other loss); in practice the game just ends and we go back to the
  /// hub — nothing is recorded. Pass n' Play: the player whose turn it
  /// is forfeits and the other player takes the win (and the pot).
  /// Quick Fire: the run ends now with the score so far. Creator Mode:
  /// the challenge counts as failed.
  Future<void> _forfeit() async {
    if (_gameOver) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          _tr('تنسحب من الجيم؟', 'تنسحب من الجيم؟', 'Forfeit the match?'),
        ),
        content: Text(_forfeitText()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_tr('انسحب', 'انسحب', 'Forfeit')),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    if (_practice) {
      Navigator.of(context).pop();
      return;
    }
    // Let the confirmation dialog's exit finish before the result
    // screen appears: ending the game in the same frame as the dialog
    // pop inserts the result overlay while the dialog route is still
    // leaving, which trips a framework semantics assertion
    // (identical() in _SemanticsGeometry) when accessibility semantics
    // are on. 250ms is past the dialog's ~150ms exit.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    // Stop anything still moving and cancel a pending AI turn, so the
    // result screen can't be overwritten by a shot already in flight.
    _aiToken++;
    _stopPlayback();
    if (_isQuickFire) {
      await _endQuickFire();
      return;
    }
    if (_isCreator) {
      await _endCreator(completed: false, reason: 'creator-failed');
      return;
    }
    _pendingSeat = _isPassNPlay ? _turn : 0;
    await _endGame(poolForfeitOutcome());
  }

  String _forfeitText() {
    if (_practice) {
      return _tr(
        'الجيم هيخلص وترجع للهب.',
        'سينتهي الجيم وتعود للردهة.',
        'The game ends and you go back to the hub.',
      );
    }
    if (_isQuickFire) {
      return _tr(
        'الجولة هتخلص دلوقتي بالسكور اللي جبته ($_qfScore) — والكور اللي دخّلتها هتتحسب.',
        'ستنتهي الجولة الآن بالنتيجة التي حققتها ($_qfScore) — والكرات التي أدخلتها تُحتسب.',
        'The run ends now with the score you have ($_qfScore) — the balls you potted still count.',
      );
    }
    if (_isCreator) {
      return _tr(
        'التحدي هيتحسب فاشل.',
        'سيُحسب التحدي فاشلًا.',
        'The challenge counts as failed.',
      );
    }
    if (_isPassNPlay) {
      final other = _seatName(1 - _turn);
      return _tr(
        '${_seatName(_turn)} هينسحب و$other هيكسب الجيم والجايزة.',
        '${_seatName(_turn)} سينسحب و$other يكسب الجيم والجائزة.',
        '${_seatName(_turn)} forfeits — $other wins the game and the pot.',
      );
    }
    return _tr(
      'الانسحاب هيحسب خسارة، والكمبيوتر هيكسب الجيم.',
      'الانسحاب يُحسب خسارة، والكمبيوتر يكسب الجيم.',
      'Forfeiting counts as a loss — the AI wins the game.',
    );
  }

  @override
  Widget build(BuildContext context) {
    // The pool hall is always dark (like the real game), in both app
    // modes, so the chrome uses light text here regardless of theme.
    const textColor = Colors.white;
    final mutedColor = Colors.white.withValues(alpha: 0.65);
    // Landscape match layout (mirrors the online screen): the table
    // is height-bound on a wide phone, so the vertical chrome is
    // kept slim — compact header + player cards, small status line,
    // and a vertical power bar on the side of the table instead of
    // a ~130px strip under it. The frame's table fills ~70% of the
    // screen; without this the table was ~177x99px on 844x390.
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    // The reference's unit: 320 du is the screen height.
    final du = MediaQuery.sizeOf(context).height / 320;
    final verticalPower =
        _match.powerBarOrientation == PoolPowerBarOrientation.vertical;
    final powerOnLeft =
        _match.powerBarLocation == PoolPowerBarLocation.left;
    final landscapeSidePower = isLandscape && verticalPower;
    final cue = _cueBall;
    final canAim =
        !_gameOver &&
        !_playingTrajectory &&
        !_aiThinking &&
        _ballInHandSeat == null &&
        cue != null &&
        cue.onTable &&
        (_practice || _seatIsHuman(_turn));
    // The aim guide (line + ghost ball) shows only when both allow
    // it: the ⋮ sheet's aim-guide switch AND the Settings
    // "Disable guideline in Offline Mode" flag (this screen IS
    // offline). The cue stick itself stays visible whenever aiming
    // is possible.
    // No Guidelines is a mode, not a setting: in it the projected
    // guideline and the ghost ring are off no matter what the options
    // say. The cue stick is drawn separately and is never gated here.
    final showGuide = canAim &&
        !widget.config.isNoGuidelines &&
        _match.guidelineEnabled(offline: true);
    final guide = showGuide ? poolAimGuide(_drawBalls, _aimAngle) : null;

    return PoolLandscape(isDark: true, language: widget.currentLanguage, child: Scaffold(
      backgroundColor: const Color(0xFF1E2B3C),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.15,
              colors: [
                Color(0xFF27394F),
                Color(0xFF1E2B3C),
                Color(0xFF141F2E),
              ],
              stops: [0.0, 0.45, 1.0],
            ),
          ),
          child: Stack(
            children: [
              Column(
                children: [
                  // One 52 du bar carries the whole chrome (see
                  // _buildMatchTopBar). The old header + player cards +
                  // status line took ~101 du and left the table at
                  // ~219 du against the reference's 266.
                  _buildMatchTopBar(textColor, mutedColor),
                  if (_isQuickFire) _buildQuickFireHud(),
                  if (_isCreator) _buildCreatorHud(),
                  // Call-pocket banner: owed a call (tap a pocket on the
                  // table, or pick from the sheet).
                  if (_callRequired) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: KivooSpacing.md,
                      ),
                      child: SizedBox(
                        width: double.infinity,
                        child: _calledPocket == null
                            ? FilledButton.icon(
                                onPressed: _pickCallPocket,
                                style: FilledButton.styleFrom(
                                  backgroundColor: KivooTheme.goldCoin,
                                  foregroundColor: const Color(0xFF201600),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                  textStyle: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                                icon: const Icon(Icons.adjust_rounded),
                                label: Text(
                                  _tr(
                                    'اختار الجيب 🎯 — دوس على جيب في الطاولة',
                                    'اختر الجيب 🎯 — اضغط على جيب في الطاولة',
                                    'Call a pocket 🎯 — tap a pocket on the table',
                                  ),
                                ),
                              )
                            : OutlinedButton.icon(
                                onPressed: _pickCallPocket,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.white,
                                  side: BorderSide(
                                    color: const Color(
                                      0xFF22C55E,
                                    ).withValues(alpha: 0.8),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 8,
                                  ),
                                ),
                                icon: const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF22C55E),
                                ),
                                label: Text(
                                  '${_tr('الجيب', 'الجيب', 'Called')}: ${poolPocketLabel(_calledPocket!, widget.currentLanguage)} • ${_tr('غيّر', 'غيّر', 'change')}',
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(height: KivooSpacing.xs),
                  ],
                  Expanded(
                    child: Row(
                      children: [
                        // Landscape + vertical power: the bar sits
                        // on the side of the table (Miniclip-style),
                        // so it stops eating a strip under the
                        // table. Same widget, same behaviour — only
                        // its place changes. Mirrors the online
                        // screen.
                        if (landscapeSidePower && powerOnLeft) ...[
                          const SizedBox(width: 4),
                          LayoutBuilder(
                            builder: (context, sideBox) {
                              return _buildPowerSideColumn(
                                canShoot: _canShoot,
                                barHeight: (sideBox.maxHeight - 6)
                                    .clamp(96.0, 420.0),
                              );
                            },
                          ),
                          // The gauge keeps its own column, clear of the
                          // table box: at a narrow width the table's
                          // painted frame used to run right up to it.
                          SizedBox(width: du * 4),
                        ],
                        Expanded(
                          child: LayoutBuilder(
                            builder: (context, box) {
                              // The remaining-balls rows belong in
                              // the dark band above the rail, clear
                              // of the wood, so they get their own
                              // strip and the table is measured
                              // against what is left.
                              // The slots are in the top bar now, so
                              // nothing is reserved above the table.
                              const trayH = 0.0;
                              final w = box.maxWidth - 2;
                              // No +2 fudge: the box is the budget, and
                              // the extra two pixels were part of the
                              // 21 px bottom overflow the tests caught.
                              final h = box.maxHeight - trayH;
                              var width = w;
                              var height =
                                  width * poolViewHeight / poolViewWidth;
                              // The table must fit the box it is
                              // given. The old 6 percent overscan let
                              // it grow past the screen edge, which is
                              // what cut the bottom rail and both
                              // bottom pockets off in the still.
                              final maxHeight = h;
                              if (height > maxHeight) {
                                height = maxHeight;
                                width =
                                    height * poolViewWidth / poolViewHeight;
                              }
                              if (width < 150) width = 150;
                              if (height < 100) height = 100;
                              final size = Size(width, height);
                              // Two layers, one argument list. The table
                              // is clipped to its own box and never
                              // leaves it; the cue is a second painter on
                              // the same box with the clip off, so the
                              // whole stick shows from the player's side
                              // instead of a stub cut at the table's
                              // edge. Same aim angle, same camera, so the
                              // two layers cannot drift apart.
                              PoolTablePainter tablePainter(bool cueLayer) =>
                                  PoolTablePainter(
                                    balls: _drawBalls,
                                    aimAngle: _aimAngle,
                                    power: _power,
                                    // The gap between the tip and the
                                    // ball IS the power, so the cue now
                                    // sits pulled back for as long as it
                                    // is the player's to hit, and opens
                                    // further as the power rises whether
                                    // that comes from pulling the cue or
                                    // from dragging the bar. Before this
                                    // the stick only left the ball while
                                    // a drag was in flight, which is why
                                    // nothing on screen said it could
                                    // move at all.
                                    pulling: canAim,
                                    guide: guide,
                                    showCueStick: canAim,
                                    placeX: _placeX,
                                    placeY: _placeY,
                                    ballInHand: _ballInHandSeat != null &&
                                        _seatIsHuman(_ballInHandSeat!),
                                    cue: poolCueById(_cueId),
                                    tableImage: _tableImage,
                                    showStickers: false,
                                    highlightPocket: _seatIsHuman(_turn)
                                        ? _calledPocket
                                        : null,
                                    showPocketHint: _seatIsHuman(_turn) &&
                                        poolShowPocketHint(
                                          callRequired: _callRequired,
                                          calledPocket: _calledPocket,
                                        ),
                                    paintTableLayer: !cueLayer,
                                    paintCueLayer: cueLayer,
                                    clipToBox: !cueLayer,
                                  );
                              return Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (trayH > 0)
                                      SizedBox(
                                        width: size.width,
                                        height: trayH,
                                        child: _buildBallTrayRow(du),
                                      ),
                                    SizedBox(
                                      width: size.width,
                                      height: size.height,
                                      child: Stack(
                                        clipBehavior: Clip.none,
                                        children: [
                                    GestureDetector(
                                      onTapDown: (d) =>
                                          _onTapDown(d, size),
                                      onPanStart: (d) =>
                                          _onPanStart(d, size),
                                      onPanUpdate: (d) =>
                                          _onPanUpdate(d, size),
                                      onPanEnd: _onPanEnd,
                                      child: CustomPaint(
                                        size: size,
                                        painter: tablePainter(false),
                                      ),
                                    ),
                                    // The cue's own layer. IgnorePointer
                                    // so it never takes a tap from the
                                    // table, and no clip, so the butt can
                                    // reach out over the hall. Anything
                                    // painted later in this Stack - the
                                    // status banner - and the power bar
                                    // beside the table both sit over it.
                                    Positioned.fill(
                                      child: IgnorePointer(
                                        child: CustomPaint(
                                          painter: tablePainter(true),
                                        ),
                                      ),
                                    ),
                                    // The status banner floats clear of
                                    // the rail band, not just clear of the
                                    // felt. The rail band is 4.5 of the
                                    // table's 59 units, about 20 du, so a
                                    // banner at 20 du had its lower edge
                                    // landing on the rail's top edge and
                                    // read as sitting on the rail. 26 du
                                    // leaves a 6 du margin over the band
                                    // and still clears the balls' row.
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      bottom: du * 26,
                                      child: _buildStatusBanner(du),
                                    ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ),
                        // The remaining balls are the row above the
                        // table now, one row per player with the 8 at
                        // the inner end. The side rail showed the same
                        // thing in a second shape, so it is gone.
                        const SizedBox(width: 6),
                        if (landscapeSidePower && !powerOnLeft) ...[
                          SizedBox(width: du * 4),
                          LayoutBuilder(
                            builder: (context, sideBox) {
                              return _buildPowerSideColumn(
                                canShoot: _canShoot,
                                barHeight: (sideBox.maxHeight - 6)
                                    .clamp(96.0, 420.0),
                              );
                            },
                          ),
                          const SizedBox(width: 4),
                        ] else
                          const SizedBox(width: 6),
                      ],
                    ),
                  ),
                  _buildControlsRow(
                    textColor,
                    mutedColor,
                    landscapeSidePower: landscapeSidePower,
                  ),
                  // Landscape: no bottom strip, so the table takes
                  // the height it gains.
                ],
              ),
              // Match end: full-table overlay, then the winner screen.
              if (_gameOver && _result != null && !_showWinnerScreen)
                PoolWinOverlay(
                  youWon: _result!.youWon,
                  winnerName: _seatName(_result!.winnerSeat),
                  reasonLabel: _reasonLabel(_result!.reason),
                  language: widget.currentLanguage,
                  onRematch: () {
                    SoundManager.playClick();
                    _resetGame();
                  },
                  onViewResult: () =>
                      setState(() => _showWinnerScreen = true),
                  onExit: () => Navigator.of(context).maybePop(),
                  prizeCoins: _payout?.coins,
                  xpGained: _xpGain?.gained,
                  trophies: _payout?.trophies,
                  winStreak: _streak,
                  durationLabel: _durationText(_result!.duration),
                  ballsPotted: _result!.ballsPottedByWinner,
                ),
              if (_gameOver && _result != null && _showWinnerScreen)
                PoolWinnerScreen(
                  winnerName: _seatName(_result!.winnerSeat),
                  loserName: _seatName(1 - _result!.winnerSeat),
                  youWon: _result!.youWon,
                  myName: widget.myName,
                  language: widget.currentLanguage,
                  onRematch: () {
                    SoundManager.playClick();
                    _resetGame();
                  },
                  onExit: () => Navigator.of(context).maybePop(),
                  opponentStatus: _isPassNPlay
                      ? "Pass n' Play • local"
                      : _isQuickFire
                          ? 'Quick Fire • solo'
                          : _isCreator
                              ? 'Creator challenge • solo'
                              : 'AI opponent',
                  prizeCoins: _payout?.coins,
                  xpGained: _xpGain?.gained,
                  trophies: _payout?.trophies,
                  winStreak: _streak,
                  durationLabel: _durationText(_result!.duration),
                  ballsPotted: _result!.ballsPottedByWinner,
                  passedFriends: _passedFriends,
                  onBack: () =>
                      setState(() => _showWinnerScreen = false),
                ),
            ],
          ),
        ),
      ),
    ));
  }

  /// Quick Fire HUD: countdown (red under 10s), score and balls.
  Widget _buildQuickFireHud() {
    final low = _qfTimeLeft <= 10 && !_gameOver;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KivooSpacing.md,
        KivooSpacing.xs,
        KivooSpacing.md,
        0,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _hudChip(
            '⏱ ${_durationText(Duration(seconds: _qfTimeLeft))}',
            low ? const Color(0xFFEF4444) : KivooTheme.goldCoin,
          ),
          const SizedBox(width: 8),
          _hudChip(
            '${_tr('سكور', 'النتيجة', 'Score')} $_qfScore',
            Colors.white,
          ),
          const SizedBox(width: 8),
          _hudChip('🎱 $_qfBalls', Colors.white),
        ],
      ),
    );
  }

  /// Creator HUD: target ball, shots left (when limited), time left
  /// (when limited).
  Widget _buildCreatorHud() {
    final challenge = widget.config.creatorChallenge;
    final chips = <Widget>[
      _hudChip(
        '${_tr('الهدف', 'الهدف', 'Target')} 🎱 ${challenge?.targetBall ?? 8}',
        KivooTheme.goldCoin,
      ),
    ];
    if (challenge != null && challenge.shotsAllowed > 0) {
      chips.add(const SizedBox(width: 8));
      chips.add(
        _hudChip(
          '${_tr('ضربات', 'ضربات', 'Shots')} $_crShotsLeft/${challenge.shotsAllowed}',
          Colors.white,
        ),
      );
    }
    if (challenge != null && challenge.timeLimitSeconds > 0) {
      chips.add(const SizedBox(width: 8));
      chips.add(
        _hudChip(
          '⏱ ${_durationText(Duration(seconds: _crTimeLeft))}',
          _crTimeLeft <= 10 && !_gameOver
              ? const Color(0xFFEF4444)
              : Colors.white,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KivooSpacing.md,
        KivooSpacing.xs,
        KivooSpacing.md,
        0,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: chips,
      ),
    );
  }

  Widget _hudChip(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 12.5),
    ),
  );

  /// The match top bar: a menu button on the left, then the player's
  /// plate (level, name and XP) with their ball rack under it, the
  /// avatar card, the 8 in the middle, the opponent's card and plate
  /// with their rack under it, the coins plate, the SPIN and CUE plates
  /// and the cue's charge.
  /// There is no back arrow and no centred title - the menu button is
  /// the way out of a match, and the sheet it opens puts Leave first.
  /// [compact] (landscape) shrinks the buttons so the table keeps the
  /// height.
  /// One 52 du bar carries the whole match chrome, the way the
  /// reference does: menu, level + XP with the player's name on the
  /// bar, avatar card, coins, the opponent's plate, like, spin ball and
  /// cue button. Real values only — coins come from the wallet, level
  /// and XP from the pool profile, and the opponent's badge says what
  /// the seat actually is (the AI's difficulty, or P2 in Pass n' Play)
  /// instead of inventing a level for it.
  Widget _buildMatchTopBar(Color textColor, Color mutedColor) {
    // The bar's children are sized in du, so du must know about WIDTH as
    // well as height: measured from height alone the row needed about
    // 438 du, which overflows a wide-but-short surface (the tests threw
    // 284 px at 800x600). Taking the smaller of the two fits the same
    // bar on a phone held sideways without touching a single font size.
    final size = MediaQuery.sizeOf(context);
    final du = math.min(size.height / 320, size.width / 620);
    final solo = _practice || _isSoloArcade;
    Widget gap(double v) => SizedBox(width: du * v);
    return SizedBox(
      height: du * 58,
      child: Column(
        children: [
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: du * 5),
              child: Row(
          children: [
            // Back to the hub. Leaving a match is a forfeit, so this
            // goes through the same confirmation the sheet's Leave row
            // uses instead of dropping the player out silently.
            _topBarButton(
              du: du,
              size: 25,
              onTap: _leaveMatch,
              tooltip: _tr('رجوع', 'رجوع', 'Back to the hub'),
              child: Icon(
                Icons.arrow_back_rounded,
                size: du * 15,
                color: Colors.white,
              ),
            ),
            gap(6),
            _topBarButton(
              du: du,
              size: 25,
              onTap: _showOptions,
              tooltip: _tr('خيارات', 'خيارات', 'Options'),
              gradient: const [Color(0xFF5BE37A), Color(0xFF1FA845)],
              child: Icon(
                Icons.menu_rounded,
                size: du * 15,
                color: Colors.white,
              ),
            ),
            gap(7),
            // Each player's name plate with the ball rack directly
            // beneath it, at the plate's own width: seven slots under
            // the name they belong to, which is where the reference
            // puts them. The rack used to be one strip across the whole
            // bar, which pinned it to the screen edges, nowhere near
            // the player it belongs to.
            _playerBlock(
              du: du,
              seat: 0,
              showRack: !solo,
              plate: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _levelStar(du),
                  gap(3),
                  // The name bar is the reference's 220 px at 1600 wide,
                  // which is 98 du. It used to be Expanded and swallowed
                  // the whole row, leaving a 1100 px empty pill; the free
                  // width now goes to the gap between the player blocks.
                  SizedBox(width: du * 98, child: _xpBar(du, textColor)),
                ],
              ),
            ),
            gap(4),
            _avatarCard(du, 0),
            // The middle of the bar carries the game's name over the 8.
            // It is Expanded, so the title takes whatever room is left
            // instead of pushing the racks or the cards out of place on a
            // narrow surface: at the tightest width it scales down rather
            // than overflowing.
            Expanded(child: Center(child: _barCentre(du, textColor))),
            if (!solo) ...[
              _avatarCard(du, 1),
              gap(4),
              _playerBlock(
                du: du,
                seat: 1,
                plate: _opponentPlate(du, textColor),
              ),
            ] else
              _modePlate(du, mutedColor),
            if (_match.chatEnabled && _isVsAi) ...[
              gap(4),
              _topBarButton(
                du: du,
                size: 22,
                onTap: _showChat,
                tooltip: _tr('كلمات', 'كلمات', 'Quick words'),
                child: Icon(
                  Icons.chat_bubble_rounded,
                  size: du * 12,
                  color: Colors.white,
                ),
              ),
            ],
            gap(4),
            _coinsPlate(du),
            if (_match.aimingWheel) ...[
              gap(4),
              // Labelled, not a bare cue-ball dot: the reference names
              // its spin control, and a white ball with a red pin in it
              // read as nothing at all.
              _barPlate(
                du: du,
                label: 'SPIN',
                kind: 'spin',
                onTap: _canShoot ? _showSpinSheet : null,
                tooltip: _tr('سبين', 'سبين', 'Spin'),
              ),
            ],
            gap(4),
            _chargePill(du),
            gap(4),
            _barPlate(
              du: du,
              label: 'CUE',
              kind: 'cue',
              onTap: _changeCue,
              tooltip: _tr('غيّر العصاية', 'غيّر العصا', 'Change cue'),
            ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A rounded-square chrome button. The visual keeps the reference's
  /// size; the tap target is padded out to the full bar height so it
  /// stays easy to hit.
  Widget _topBarButton({
    required double du,
    required double size,
    required VoidCallback? onTap,
    required Widget child,
    String? tooltip,
    List<Color>? gradient,
  }) {
    final visual = Container(
      width: du * size,
      height: du * size,
      decoration: BoxDecoration(
        gradient: gradient == null
            ? null
            : LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: gradient,
              ),
        color: gradient == null
            ? const Color(0xFF0B1120).withValues(alpha: 0.88)
            : null,
        borderRadius: BorderRadius.circular(du * size * 0.30),
        border: Border.all(
          color: Colors.white.withValues(alpha: gradient == null ? 0.14 : 0.30),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: child,
    );
    final target = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: du * (size + 6),
        height: du * 46,
        child: Center(child: visual),
      ),
    );
    return tooltip == null
        ? target
        : Tooltip(message: tooltip, child: target);
  }

  /// Gold level star with the real level inside it.
  Widget _levelStar(double du) {
    return SizedBox(
      width: du * 19,
      height: du * 19,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.star_rounded,
            size: du * 19,
            color: const Color(0xFFFFC42E),
          ),
          Padding(
            padding: EdgeInsets.only(top: du * 1.5),
            child: Text(
              '$_level',
              style: TextStyle(
                fontSize: du * 9,
                height: 1,
                fontWeight: FontWeight.w900,
                color: const Color(0xFF3A2600),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// XP track with the player's name sitting on it. [_xpIntoLevel] and
  /// [_xpForLevel] are real profile numbers, so the fill never lies.
  Widget _xpBar(double du, Color textColor) {
    final pct = _xpForLevel <= 0
        ? 0.0
        : (_xpIntoLevel / _xpForLevel).clamp(0.0, 1.0);
    return SizedBox(
      height: du * 12,
      child: Stack(
        children: [
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF0B1120).withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(du * 6),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.10),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: pct <= 0 ? 0.001 : pct,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFD75E), Color(0xFFF5A623)],
                  ),
                  borderRadius: BorderRadius.circular(du * 6),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: du * 6),
                child: Text(
                  _seatName(0),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontSize: du * 11,
                    fontWeight: FontWeight.w900,
                    shadows: const [
                      Shadow(color: Colors.black87, blurRadius: 3),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Square framed portrait card, the reference's avatar shape, instead
  /// of the old round initial circle. The active seat's frame lights up.
  Widget _avatarCard(double du, int seat, {bool tappable = true}) {
    final name = _seatName(seat);
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    final isTurn =
        !_gameOver && !_practice && !_isSoloArcade && _turn == seat;
    // A portrait card, not a badge: the reference's player card is
    // 80 x 100 px at 1600 wide, which is 35 x 44 du, nearly the full
    // height of the identity row.
    final card = Container(
      width: du * 35,
      height: du * 44,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(du * 7),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: seat == 0
              ? const [Color(0xFFF7C95C), Color(0xFFB45309)]
              : const [Color(0xFF4FB8F5), Color(0xFF1D4ED8)],
        ),
        border: Border.all(
          color: isTurn
              ? KivooTheme.goldCoin
              : Colors.white.withValues(alpha: 0.35),
          width: isTurn ? 2 : 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
          if (isTurn)
            BoxShadow(
              color: KivooTheme.goldCoin.withValues(alpha: 0.45),
              blurRadius: 10,
              spreadRadius: 1,
            ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: TextStyle(
          color: Colors.white,
          fontSize: du * 19,
          fontWeight: FontWeight.w900,
          shadows: const [Shadow(color: Colors.black45, blurRadius: 2)],
        ),
      ),
    );
    if (!tappable) return card;
    return GestureDetector(
      onTap: () => _showPlayerProfile(seat),
      behavior: HitTestBehavior.opaque,
      child: card,
    );
  }

  /// Tap a player card for their profile. The recording asks for the
  /// opponent's picture to open their country, the cue they are using
  /// and their rings, and the same on your own side. Rings are not
  /// modelled in the pool world yet, so they are left out rather than
  /// drawn as a fake zero; everything shown here is read, never
  /// invented, and a failed read stays a dash.
  Future<void> _showPlayerProfile(int seat) async {
    final isMe = seat == 0;
    final name = _seatName(seat);
    var country = '—';
    var cueName = '—';
    var levelText = '—';
    var record = '—';
    var streak = '—';
    if (isMe) {
      final profile = PoolProfileService();
      try {
        final code = await profile.countryCode();
        final entry = PoolProfileService.poolCountries[code];
        country = entry == null ? code : '${entry.$1} ${entry.$2}';
        final cue = poolCueById(await profile.selectedCueId());
        cueName = _tr(cue.nameAr, cue.nameAr, cue.name);
        levelText = '${await profile.level()}';
        record = '${await profile.gamesWon()} / ${await profile.gamesPlayed()}';
        streak = '${await profile.bestWinStreak()}';
      } catch (_) {
        // Dashes stay: a profile is never invented.
      }
    }
    if (!mounted) return;
    final du = MediaQuery.sizeOf(context).height / 320;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF16243A),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _avatarCard(du, seat, tappable: false),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 17,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isMe
                              ? _tr('أنت', 'أنت', 'You')
                              : _tr('الخصم', 'الخصم', 'Opponent'),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              _profileRow(_tr('البلد', 'البلد', 'Country'), country),
              _profileRow(_tr('العصاية', 'العصا', 'Cue'), cueName),
              _profileRow(_tr('المستوى', 'المستوى', 'Level'), levelText),
              _profileRow(
                _tr('فوز / مباريات', 'فوز / مباريات', 'Wins / games'),
                record,
              ),
              if (isMe)
                _profileRow(
                  _tr('أطول سلسلة فوز', 'أطول سلسلة فوز', 'Best streak'),
                  streak,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _profileRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  /// Coins plate. Null coins (wallet still loading) shows the dash, not
  /// a fake zero.
  Widget _coinsPlate(double du) {
    final coins = _coins;
    return Container(
      height: du * 24,
      padding: EdgeInsets.symmetric(horizontal: du * 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withValues(alpha: 0.90),
        borderRadius: BorderRadius.circular(du * 6),
        border: Border.all(
          color: const Color(0xFFFFC42E).withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: du * 13,
            height: du * 13,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                center: Alignment(-0.3, -0.35),
                colors: [Color(0xFFFFE58A), Color(0xFFE9A200)],
              ),
              border: Border.all(color: const Color(0xFFFFF3C4)),
            ),
            alignment: Alignment.center,
            child: Icon(
              Icons.star_rounded,
              size: du * 8,
              color: const Color(0xFF8A5A00),
            ),
          ),
          SizedBox(width: du * 4),
          Text(
            coins == null ? '—' : _coinsLabel(coins),
            style: TextStyle(
              color: const Color(0xFFFFD75E),
              fontSize: du * 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  /// 1200 -> "1.2k", 100000 -> "100k", 1500000 -> "1.5m" — the
  /// reference's own coin formatting.
  String _coinsLabel(int coins) {
    if (coins >= 1000000) {
      final m = coins / 1000000;
      return '${m.toStringAsFixed(m >= 10 ? 0 : 1)}m';
    }
    if (coins >= 1000) {
      final k = coins / 1000;
      return '${k.toStringAsFixed(k >= 10 ? 0 : 1)}k';
    }
    return '$coins';
  }

  /// The opponent's plate: name bar plus an honest badge — the AI's
  /// difficulty, or P2 in Pass n' Play. Nothing pretends to be a level
  /// the AI does not have.
  Widget _opponentPlate(double du, Color textColor) {
    final isTurn =
        !_gameOver && !_practice && !_isSoloArcade && _turn == 1;
    return Container(
      width: du * 96,
      height: du * 22,
      padding: EdgeInsets.symmetric(horizontal: du * 6),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(du * 5),
        border: Border.all(
          color: isTurn
              ? KivooTheme.goldCoin
              : Colors.white.withValues(alpha: 0.10),
          width: isTurn ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              _seatName(1),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: textColor,
                fontSize: du * 11,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          SizedBox(width: du * 4),
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: du * 4,
              vertical: du * 1,
            ),
            decoration: BoxDecoration(
              color: const Color(0xFFFFC42E).withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(du * 4),
            ),
            child: Text(
              _opponentBadge(),
              style: TextStyle(
                color: const Color(0xFFFFD75E),
                fontSize: du * 8.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _opponentBadge() {
    if (_isPassNPlay) return 'P2';
    return widget.config.difficulty == PoolDifficulty.easy
        ? _tr('سهل', 'سهل', 'Easy')
        : _tr('عادي', 'عادي', 'Normal');
  }

  /// Practice / Quick Fire / Creator: the right side of the bar is the
  /// mode, since there is no second seat.
  Widget _modePlate(double du, Color mutedColor) {
    final label = _practice
        ? _tr('تدريب', 'تدريب', 'Practice')
        : _isQuickFire
            ? _tr('الضربة السريعة', 'الضربة السريعة', 'Quick Fire')
            : _tr('وضع الإبداع', 'وضع الإبداع', 'Creator Mode');
    return Container(
      height: du * 22,
      padding: EdgeInsets.symmetric(horizontal: du * 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(du * 5),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: TextStyle(
          color: mutedColor,
          fontSize: du * 11,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  /// The reference's remaining-balls row: numbered slots on the table's
  /// top edge, mine from the left, the opponent's from the right, the 8
  /// at the inner end of each group.
  /// A player's plate with the ball rack directly beneath it, both the
  /// same width. The rack is the plate's width, not the card's: seven
  /// slots at the card's 35 du would be 4.4 du dots, too small to read a
  /// number in, and the reference's own rack runs the width of its name
  /// bar with the card at the end of it.
  Widget _playerBlock({
    required double du,
    required int seat,
    required Widget plate,
    bool showRack = true,
  }) {
    final width = du * (seat == 0 ? 98 : 96);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        plate,
        if (showRack) ...[
          SizedBox(height: du * 1.5),
          _ballRack(du: du, seat: seat, width: width),
        ],
      ],
    );
  }

  /// Seven slots for one seat: lit while the ball is still on the table,
  /// greyed until a group is called, empty once it is potted. Seat 1's
  /// row runs the other way, so the inner end of each rack faces the 8.
  Widget _ballRack({
    required double du,
    required int seat,
    required double width,
  }) {
    final nums = _seatTrayNumbers(seat);
    final ordered = seat == 1 ? nums.reversed.toList() : nums;
    final open = _groups[seat] == null;
    final slotW = width / 7;
    final dot = math.min(du * 12.4, slotW * 0.92);
    return SizedBox(
      width: width,
      height: du * 13,
      child: Row(
        children: [
          for (final n in ordered)
            SizedBox(
              width: slotW,
              child: Center(
                child: PoolBallDot(
                  number: n,
                  size: dot,
                  dimmed: open || _isBallPocketed(n),
                  ringGold: false,
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// The middle of the bar: the game's name over the 8. The online
  /// screen's header calls it "8 Ball Pool" and this is the same name in
  /// this bar's own type, so the two screens agree on what the game is
  /// called. Solo modes have no 8 to show, so they get the title alone.
  Widget _barCentre(double du, Color textColor) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            _tr('بلياردو', 'بلياردو', '8 Ball Pool'),
            maxLines: 1,
            style: TextStyle(
              color: textColor,
              fontSize: du * 12,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.2,
              shadows: const [Shadow(color: Colors.black54, blurRadius: 3)],
            ),
          ),
        ),
        if (!_practice && !_isSoloArcade) ...[
          SizedBox(height: du * 0.5),
          // Nine ball's row is 9 discs wide; scaling it down rather than
          // letting it push the Expanded past its width keeps the bar
          // from overflowing on a narrow surface.
          FittedBox(fit: BoxFit.scaleDown, child: _centreTray(du)),
        ],
      ],
    );
  }

  /// What sits between the two racks: the 8, or nine ball's single 1-9
  /// row, which needs the middle of the bar because it belongs to
  /// neither seat.
  Widget _centreTray(double du) {
    if (_isNineBall) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var n = 1; n <= 9; n++)
            Padding(
              padding: EdgeInsets.symmetric(horizontal: du * 0.7),
              child: PoolBallDot(
                number: n,
                size: du * 11,
                dimmed: _isBallPocketed(n),
                ringGold: n == 9,
              ),
            ),
        ],
      );
    }
    return SizedBox(
      width: du * 14,
      height: du * 14,
      child: Center(
        child: PoolBallDot(
          number: 8,
          size: du * 13,
          dimmed: _isBallPocketed(8),
          ringGold: _seatOnEight(0) || _seatOnEight(1),
        ),
      ),
    );
  }

  Widget _buildBallTrayRow(double du) {
    // Seven slots a side with the 8 between them, the reference's strip.
    // Every tray gets a HARD width: seven discs at 13 du plus a 1.4 du
    // gap is 7 x 14.4 du. Without it the row resolved against the whole
    // screen and an open table put one lonely 8 in each corner.
    final slotW = du * 14.4;
    Widget tray(int seat, bool rightAligned) {
      final nums = _seatTrayNumbers(seat);
      final ordered = rightAligned ? nums.reversed : nums;
      final open = _groups[seat] == null;
      return SizedBox(
        width: slotW * 7,
        child: Row(
          mainAxisAlignment:
              rightAligned ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            for (final n in ordered)
              SizedBox(
                width: slotW,
                child: Center(
                  child: PoolBallDot(
                    number: n,
                    size: du * 13,
                    dimmed: open || _isBallPocketed(n),
                    ringGold: false,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (_isNineBall) {
      // One row of 1 to 9, centred: nine ball has no groups, so two
      // seats' rows would say nothing. Same dots, same dimming.
      return IgnorePointer(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: du * 3),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var n = 1; n <= 9; n++)
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: du * 0.7),
                  child: PoolBallDot(
                    number: n,
                    size: du * 13,
                    dimmed: _isBallPocketed(n),
                    ringGold: n == 9,
                  ),
                ),
            ],
          ),
        ),
      );
    }
    return IgnorePointer(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: du * 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            tray(0, false),
            SizedBox(
              width: slotW,
              child: Center(
                child: PoolBallDot(
                  number: 8,
                  size: du * 13,
                  dimmed: _isBallPocketed(8),
                  ringGold: _seatOnEight(0) || _seatOnEight(1),
                ),
              ),
            ),
            tray(1, true),
          ],
        ),
      ),
    );
  }

  /// The balls this seat still has to clear: its group in order with
  /// the 8 at the inner end, or just the 8 on an open table.
  List<int> _seatTrayNumbers(int seat) {
    final group = _groups[seat];
    if (group == 'solids') return <int>[1, 2, 3, 4, 5, 6, 7];
    if (group == 'stripes') return <int>[9, 10, 11, 12, 13, 14, 15];
    // Open table: the strip still shows seven slots a side, greyed, so
    // it reads as a strip from the break instead of two floating dots.
    return seat == 0
        ? <int>[1, 2, 3, 4, 5, 6, 7]
        : <int>[9, 10, 11, 12, 13, 14, 15];
  }

  bool _isBallPocketed(int n) {
    for (final b in _balls) {
      if (b.n == n) return b.pocketed || b.offTable;
    }
    return false;
  }

  bool _seatOnEight(int seat) =>
      poolIsOnEight(group: _groups[seat], balls: _balls);

  /// The reference's black status banner, sitting on the bottom rail
  /// where the old grey line above the table used to be. Ignores
  /// pointers so it never eats a table gesture.
  /// A labelled bar button: drawn glyph over a word. The Material icon
  /// font shipped no glyph for the two icons this bar asked for, so both
  /// buttons came out as empty squares in the build; these are painted.
  Widget _barPlate({
    required double du,
    required String label,
    required String kind,
    required VoidCallback? onTap,
    String? tooltip,
  }) {
    return _topBarButton(
      du: du,
      size: 22,
      onTap: onTap,
      tooltip: tooltip,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(
            size: Size.square(du * 10),
            painter: _BarGlyphPainter(kind),
          ),
          SizedBox(height: du * 0.6),
          Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.92),
              fontSize: du * 5.4,
              fontWeight: FontWeight.w900,
              height: 1,
              letterSpacing: 0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBanner(double du) {
    return IgnorePointer(
      child: Align(
        alignment: const Alignment(0.30, 1),
        child: Container(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.symmetric(
            horizontal: du * 8,
            vertical: du * 4,
          ),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.80),
            borderRadius: BorderRadius.circular(du * 3),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _statusText(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: du * 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
              // The first turn says how a shot is actually taken: pull
              // the cue back and let go, or drag the bar. One line, next
              // to the status the player is already reading, and it goes
              // for good the moment they touch the table.
              if (_showShotHint) ...[
                SizedBox(height: du * 1.5),
                Text(
                  _tr(
                    'اسحب العصا لورا وسيبها، أو استخدم شريط القوة',
                    'اسحب العصا إلى الخلف ثم اتركها، أو استخدم شريط القوة',
                    'Pull the cue back and let go, or drag the bar',
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: KivooTheme.goldBright,
                    fontSize: du * 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// Real identity for the bar: wallet coins, profile level and XP.
  /// Failures leave the dash in place rather than inventing values.
  /// Read the equipped cue's charge. Called on first load, after a cue
  /// swap and after every shot.
  Future<void> _reloadCueCharge() async {
    try {
      final v = await PoolProfileService().cueCharge(_cueId);
      if (mounted) setState(() => _cueCharge = v);
    } catch (_) {
      // Leave the last known value; the pill is not worth a crash.
    }
  }

  /// The equipped cue's remaining charge, beside the change-cue button.
  Widget _chargePill(double du) {
    final low = _cueCharge <= 20;
    final tint = low ? const Color(0xFFEF4444) : KivooTheme.goldCoin;
    return Container(
      height: du * 22,
      padding: EdgeInsets.symmetric(horizontal: du * 5),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1120).withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(du * 7),
        border: Border.all(color: tint.withValues(alpha: low ? 0.55 : 0.22)),
      ),
      alignment: Alignment.center,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.bolt_rounded, size: du * 12, color: tint),
          SizedBox(width: du * 2),
          Text(
            '$_cueCharge',
            style: TextStyle(
              color: Colors.white,
              fontSize: du * 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _loadIdentity() async {
    try {
      final xp = await PoolProfileService().xp();
      final coins = await PoolWalletService().coins();
      if (!mounted) return;
      setState(() {
        _level = PoolProfileService.levelForXp(xp);
        _xpIntoLevel = PoolProfileService.xpIntoLevel(xp);
        _xpForLevel = PoolProfileService.xpNeededForLevel(_level);
        _coins = coins;
      });
    } catch (_) {
      // The bar keeps its dash; the match itself does not depend on it.
    }
  }


  /// The Shoot button. It is on screen whenever the match bar has room
  /// for it, not only under the "Tap to Shoot" setting: in landscape the
  /// pull-back drag was the only way to take a shot and nothing on
  /// screen said so. It fires at whatever power is showing, and the drag
  /// still works exactly as it did.
  Widget _shootButton(bool canShoot) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: canShoot ? _shoot : null,
        style: FilledButton.styleFrom(
          backgroundColor: KivooTheme.goldCoin,
          foregroundColor: const Color(0xFF201600),
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.10),
          disabledForegroundColor: Colors.white.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(vertical: 10),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w900,
            fontSize: 15,
          ),
        ),
        icon: const Icon(Icons.play_arrow_rounded),
        label: Text(_tr('اضرب!', 'اضرب!', 'Shoot!')),
      ),
    );
  }

  /// The controls row, laid out per Settings: the power bar sits on
  /// the configured side (left/right), horizontal under the table or
  /// vertical on the side, in the configured shape (classic/modern/
  /// slider); the spin selector (aiming wheel) hides when its setting
  /// is off; the Shoot button shows only with Tap to Shoot.
  Widget _buildControlsMainRow(
    Color textColor,
    Color mutedColor,
    bool canShoot,
  ) {
    final vertical =
        _match.powerBarOrientation == PoolPowerBarOrientation.vertical;
    final powerOnLeft =
        _match.powerBarLocation == PoolPowerBarLocation.left;
    final powerLabel = Text(
      _tr('القوة', 'القوة', 'Power'),
      style: TextStyle(
        color: mutedColor,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
    );
    final powerPercent = Text(
      '${(_power * 100).round()}P',
      style: TextStyle(
        color: textColor,
        fontWeight: FontWeight.w900,
        fontSize: 12,
      ),
    );
    final powerBar = PoolPowerBar(
      power: _power,
      enabled: canShoot,
      type: _match.powerBarType,
      vertical: vertical,
      onChanged: (v) => setState(() {
        _power = v;
        _shotHintDone = true;
      }),
    );
    // Spin lives in the top-right round button now (PoolSpinButton +
    // _showSpinSheet), not in this row — the aiming-wheel setting gates
    // that button instead.
    const gap = SizedBox(width: KivooSpacing.sm);

    if (vertical) {
      // Vertical bar on the chosen side; the middle column holds the
      // power readout + the Shoot button (when Tap to Shoot is on).
      final middle = Expanded(
        child: Column(
          children: [
            Row(
              children: [powerLabel, const Spacer(), powerPercent],
            ),
            if (_match.tapToShoot) ...[
              const SizedBox(height: KivooSpacing.xs),
              _shootButton(canShoot),
            ],
          ],
        ),
      );
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (powerOnLeft) ...[powerBar, gap, middle] else ...[
            middle,
            gap,
            powerBar,
          ],
        ],
      );
    }

    final powerColumn = Expanded(
      child: Column(
        children: [
          Row(
            children: [
              powerLabel,
              Expanded(child: powerBar),
              powerPercent,
            ],
          ),
          if (_match.tapToShoot) ...[
            const SizedBox(height: KivooSpacing.xs),
            _shootButton(canShoot),
          ],
        ],
      ),
    );
    return Row(children: [powerColumn]);
  }

  /// The power gauge beside the table (landscape only). It has to read
  /// as a control, not as a border: a POWER label above it, the rail in
  /// the middle with a handle you can see and grab, and the percentage
  /// below. The column is 56 wide, which is room for all three, and the
  /// label and readout come out of the bar's own height so the column
  /// still fits the table it stands beside. The rail stays the touch
  /// target, at the same width and the same power mapping as before.
  Widget _buildPowerSideColumn({
    required bool canShoot,
    required double barHeight,
  }) {
    const handleHeight = 12.0;
    const chrome = 37.0;
    // The rail never grows past its own 173 du length, so the track the
    // handle rides has to stop where the rail stops, or the handle and
    // the fill would disagree on a tall table.
    final du = MediaQuery.sizeOf(context).height / 320;
    final track = math.max(
      handleHeight + 8,
      math.min(barHeight - chrome, du * 173),
    );
    final percent = (_power.clamp(0.0, 1.0) * 100).round();
    return SizedBox(
      width: 56,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _tr('القوة', 'القوة', 'POWER'),
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.70),
                fontSize: 9,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 5),
            SizedBox(
              height: track,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  PoolPowerBar(
                    power: _power,
                    enabled: canShoot,
                    type: _match.powerBarType,
                    vertical: true,
                    onChanged: (v) => setState(() {
                      _power = v;
                      _shotHintDone = true;
                    }),
                  ),
                  // The handle rides the top of the fill, so the number
                  // below and the bar beside it say the same thing, and
                  // it is wide enough to read at a glance as something
                  // you grab rather than something you look at.
                  Positioned(
                    top: ((1 - _power.clamp(0.05, 1.0)) * track -
                            handleHeight / 2)
                        .clamp(0.0, track - handleHeight),
                    child: IgnorePointer(
                      child: Container(
                        width: 30,
                        height: handleHeight,
                        decoration: BoxDecoration(
                          color: KivooTheme.goldBright,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: const Color(0xFF201600),
                            width: 1.5,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.45),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Container(
                            width: 12,
                            height: 2,
                            color: const Color(0xFF201600)
                                .withValues(alpha: 0.55),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '$percent%',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlsRow(
    Color textColor,
    Color mutedColor, {
    bool landscapeSidePower = false,
  }) {
    final canShoot = _canShoot;
    // Landscape + vertical power: the bar already sits on the side of
    // the table, so the bottom bar holds the Shoot button and, in
    // Practice, the compact Re-rack / Back buttons. The Shoot button is
    // always here, so the row keeps one height for the whole match
    // instead of appearing and disappearing with the turn.
    if (landscapeSidePower) {
      final children = <Widget>[];
      if (_practice) {
        children.add(
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () {
                SoundManager.playClick();
                _resetGame();
              },
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(_tr('إعادة ترتيب', 'إعادة ترتيب', 'Re-rack')),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.6),
                ),
                padding: const EdgeInsets.symmetric(vertical: 6),
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        );
        children.add(const SizedBox(width: KivooSpacing.sm));
        children.add(
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () => Navigator.of(context).maybePop(),
              icon: const Icon(Icons.home_rounded, size: 18),
              label: Text(_tr('رجوع للهب', 'رجوع للهب', 'Back to Hub')),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: BorderSide(
                  color: Colors.white.withValues(alpha: 0.3),
                ),
                padding: const EdgeInsets.symmetric(vertical: 6),
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ),
        );
      }
      // The Shoot button is always in this row, not behind the "Tap to
      // Shoot" setting: in landscape the pull-back drag was the only way
      // to take a shot, and nothing on screen said so. It fires at the
      // power that is showing and is disabled while the shot is not the
      // player's to take.
      if (children.isNotEmpty) {
        children.add(const SizedBox(width: KivooSpacing.sm));
      }
      children.add(Expanded(child: _shootButton(canShoot)));
      return Container(
        margin: const EdgeInsets.only(top: KivooSpacing.xs),
        padding: const EdgeInsets.fromLTRB(
          KivooSpacing.md,
          KivooSpacing.xs,
          KivooSpacing.md,
          KivooSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35),
          border: Border(
            top: BorderSide(
              color: KivooTheme.goldCoin.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: Row(children: children),
      );
    }
    return Container(
      margin: const EdgeInsets.only(top: KivooSpacing.xs),
      padding: const EdgeInsets.fromLTRB(
        KivooSpacing.md,
        KivooSpacing.sm,
        KivooSpacing.md,
        0,
      ),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        border: Border(
          top: BorderSide(
            color: KivooTheme.goldCoin.withValues(alpha: 0.35),
          ),
        ),
      ),
      child: Column(
        children: [
          _buildControlsMainRow(textColor, mutedColor, canShoot),
          if (_practice) ...[
            const SizedBox(height: KivooSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      SoundManager.playClick();
                      _resetGame();
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(_tr('إعادة ترتيب', 'إعادة ترتيب', 'Re-rack')),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.6),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: KivooSpacing.sm),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.home_rounded),
                    label: Text(
                      _tr('رجوع للهب', 'رجوع للهب', 'Back to Hub'),
                    ),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.3),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}




/// The bar's two drawn glyphs: a cue ball with its spin dot, and a cue.
/// Painted rather than taken from the icon font, which had no glyph for
/// either of the icons this bar used to ask for.
class _BarGlyphPainter extends CustomPainter {
  _BarGlyphPainter(this.kind);
  final String kind;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (kind == 'cue') {
      final p0 = Offset(w * 0.10, h * 0.90);
      final p1 = Offset(w * 0.90, h * 0.10);
      canvas.drawLine(
        p0,
        p1,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.bottomLeft,
            end: Alignment.topRight,
            colors: [Color(0xFF8B5A2B), Color(0xFFE8C68A)],
          ).createShader(Rect.fromPoints(p0, p1))
          ..strokeWidth = w * 0.20
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawCircle(
        p1,
        w * 0.13,
        Paint()..color = const Color(0xFF6EC6FF),
      );
      return;
    }
    // Spin: a white ball with the red dot that marks the strike point.
    final c = Offset(w * 0.5, h * 0.5);
    final r = w * 0.42;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.35, -0.40),
          radius: 1.05,
          colors: [Colors.white, Color(0xFFCBD2DE)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.05,
    );
    canvas.drawCircle(c, r * 0.30, Paint()..color = const Color(0xFFE53935));
  }

  @override
  bool shouldRepaint(covariant _BarGlyphPainter old) => old.kind != kind;
}

