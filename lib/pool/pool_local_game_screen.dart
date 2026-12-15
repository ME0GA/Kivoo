import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_ai.dart';
import 'pool_landscape.dart';
import 'pool_call_pocket.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_hub_theme.dart';
import 'pool_table_art.dart';
import 'pool_leaderboard.dart';
import 'pool_match.dart';
import 'pool_match_chat.dart';
import 'pool_opponent_popup.dart';
import 'pool_options.dart';
import 'pool_profile.dart';
import 'pool_profile_cubit.dart';
import 'pool_progress.dart';
import 'pool_settings.dart';
import 'pool_special_modes.dart';
import 'pool_streaks.dart';
import 'pool_practice_replica.dart';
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
    this.variationSeed,
  });
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final PoolMatchConfig config;

  /// Fixed variation seed (tests / replays); null = fresh per match.
  /// 0 = the perfect rack.
  final int? variationSeed;

  @override
  State<PoolLocalGameScreen> createState() => _PoolLocalGameScreenState();
}

class _PoolLocalGameScreenState extends State<PoolLocalGameScreen> {
  /// This match's variation seed: rack jitter + per-ball cloth, so
  /// no two matches break identically. Fresh per match / rematch /
  /// Quick Fire re-rack; the same seed always rebuilds the same
  /// table (see poolRackJitter).
  late int _matchSeed = widget.variationSeed ?? _freshSeed();

  static int _freshSeed() =>
      (DateTime.now().microsecondsSinceEpoch ^
              (math.Random().nextInt(1 << 30) << 2)) &
          0xffffffff;

  /// Balls on the table (ball-number order, cue first).
  List<PoolBall> _balls = poolRackedBalls();

  /// The order balls left the table, oldest first. The tray on the right
  /// shows the last few potted, which needs the order rather than the
  /// set of what is off the table.
  final List<int> _potOrder = <int>[];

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

  /// Initial side spin of the shot being played back, handed to the
  /// display cue ball so the 3D ball rotates about the vertical axis
  /// while it travels (trajectory frames carry only positions).
  double _playbackCueWz = 0;

  /// True while the player is pulling the cue back (power drag).
  bool _pulling = false;

  /// True while the finger is on the power capsule instead of the table.
  /// A capsule drag sets power from its height and never touches the
  /// aim, so the two inputs share one power value without ever fighting
  /// over the angle.
  bool _powerDrag = false;

  /// True while the finger is on the fine-aim wheel. The wheel writes the
  /// same _aimAngle the table drag writes, just far more slowly, so the
  /// two can never hold different angles.
  bool _wheelDrag = false;

  /// How far the wheel turns the aim per pixel of vertical travel. A full
  /// sweep of the wheel is 151 du, about 180 px on a phone, which is
  /// roughly 4 degrees at this rate: a nudge, which is the whole point.
  /// A table drag moves the same angle about twelve times faster.
  static const double _aimWheelRadiansPerPixel = 0.0004;
  /// The one-time "how you shoot" line has been dismissed. Set the first
  /// time the player touches the table or the power bar.
  bool _shotHintDone = false;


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
    if (_isNineBall) return poolRackedNineBall(seed: _matchSeed);
    return poolRackedBalls(seed: _matchSeed);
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
    // Every mode starts from its own seeded layout (standard rack,
    // nine-ball diamond, or the Creator challenge layout).
    _balls = _initialBalls();
    if (_isCreator) {
      _potOrder.clear();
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
      _potOrder.clear();
      _matchSeed = widget.variationSeed ?? _freshSeed();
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
    _playbackCueWz =
        -5 * spin.x * poolSpinMaxOffset * poolCueSpeedForPower(power) /
            (2 * poolBallRadius);
    final shooterSeat = _turn;
    final shooterGroup = _groups[shooterSeat];
    final isBreak = _isBreak;
    final onEight = poolIsOnEight(group: shooterGroup, balls: _balls);
    if (_isNineBall) _pendingNineLowest = poolNineBallLowest(_balls);
    final sim = poolSimulate(_balls,
        angle: angle, power: power, spin: spin, variationSeed: _matchSeed);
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
          vx: (x1 - x0) * poolTrajectoryFps,
          vy: (y1 - y0) * poolTrajectoryFps,
          // Trajectory frames carry [x, y, wx, wy, wz] so the 3D
          // ball rotates by its real spin while sliding; older
          // 2-element frames fall back to the cue side-spin estimate.
          wx: frame[n].length > 2 ? frame[n][2] : 0,
          wy: frame[n].length > 3 ? frame[n][3] : 0,
          wz: frame[n].length > 4
              ? frame[n][4]
              : (n == 0 ? _playbackCueWz : 0),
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
    _playbackCueWz = 0;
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
      // Record what this shot took off the table, in the order it went
      // down, before the new state replaces the old one.
      for (final b in sim.balls) {
        if ((b.pocketed || b.offTable) && !_isBallPocketed(b.n)) {
          _potOrder.add(b.n);
        }
      }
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
        _potOrder.clear();
        _matchSeed = widget.variationSeed ?? _freshSeed();
        _balls = poolRackedBalls(seed: _matchSeed);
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
      // Through ProfileCubit so the hub header/profile XP update live.
      final gain =
          await context.read<ProfileCubit>().recordMatch(_result!);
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
        variationSeed: _matchSeed,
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

  void _onPanStart(
    DragStartDetails d,
    Size size, [
    Offset origin = Offset.zero,
  ]) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    // A drag that starts on the power capsule is a power drag and must
    // not move the aim at all. It is tested before anything else because
    // the capsule sits in the hall, outside the table box, and the guard
    // below would otherwise turn the touch away entirely.
    if (_powerCapsuleVisible) {
      final du = MediaQuery.sizeOf(context).height / 320;
      if (_powerCapsuleRect(du, size, origin).contains(d.localPosition)) {
        // The hint stays put for the whole gesture: dropping its second
        // line the moment he takes hold made the banner change height
        // under his finger. It goes when the shot is actually taken
        // (_shoot), not when the bar is touched.
        _powerDrag = true;
        _pulling = true;
        setState(
          () => _power = _powerFromCapsule(d.localPosition.dy, du, size, origin),
        );
        return;
      }
    }
    // The fine-aim wheel sits in the hall on the right, outside the
    // table box, so it is tested here for the same reason the capsule
    // is: a child out there never receives the touch itself.
    if (_powerCapsuleVisible && _match.aimingWheel) {
      final du = MediaQuery.sizeOf(context).height / 320;
      if (_aimWheelRect(du, size, origin).contains(d.localPosition)) {
        _wheelDrag = true;
        return;
      }
    }
    final (tx, ty) = _toTable(d.localPosition - origin, size);
    // Only the table takes a touch. The stick is not a pull target any
    // more, so a drag that starts out in the hall does nothing at all.
    if (!_insideTableBox(tx, ty)) return;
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
    final dx = tx - cue.x;
    final dy = ty - cue.y;
    // A drag on the table aims, and that is all it does. The shot is
    // loaded from the power capsule, as in the reference, so nothing on
    // the table can set power.
    setState(() => _aimAngle = math.atan2(dy, dx));
    _aimDragX = tx;
    _aimDragY = ty;
  }

  void _onPanUpdate(
    DragUpdateDetails d,
    Size size, [
    Offset origin = Offset.zero,
  ]) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    if (_powerDrag) {
      final du = MediaQuery.sizeOf(context).height / 320;
      setState(
        () => _power = _powerFromCapsule(d.localPosition.dy, du, size, origin),
      );
      return;
    }
    if (_wheelDrag) {
      // Fine aim: the same angle the table drag writes, moved by a
      // fraction of the distance, so the wheel is the slow control.
      setState(
        () => _aimAngle += d.delta.dy * _aimWheelRadiansPerPixel,
      );
      return;
    }
    final (tx, ty) = _toTable(d.localPosition - origin, size);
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
    // Aim only. The pull on the table is gone with the stick's hit
    // area, so this drag can never load a shot; it only turns the cue.
    // Sensitivity scales the aim-drag delta (slow cues turn sluggishly,
    // fast cues snap to the pointer).
    final target = math.atan2(ty - cue.y, tx - cue.x);
    setState(
      () => _aimAngle = PoolSettingsMatchConfig.applyAimSensitivity(
        _aimAngle,
        target,
        _match.sensitivityMultiplier,
      ),
    );
  }

  /// The power capsule is on screen only for this seat's turn, which is
  /// also the only time it can be dragged.
  bool get _powerCapsuleVisible =>
      !_gameOver && (_practice || _seatIsHuman(_turn));

  /// Which side the power capsule sits on. Settings defaults to the
  /// right, as in the reference; the fine-aim wheel mirrors it.
  /// Practice keeps its replica chrome, whose power column is fixed
  /// on the left, so its drag rect stays there too.
  bool get _powerOnLeft =>
      _practice || _match.powerBarLocation == PoolPowerBarLocation.left;

  /// The capsule's rectangle in the row's own coordinates. It mirrors
  /// the frame's placement exactly: outside the table box when the hall
  /// is wide enough for it, against the box edge when it is not.
  Rect _powerCapsuleRect(double du, Size size, Offset origin) {
    final h = du * 151;
    final x = _powerOnLeft
        ? origin.dx + (origin.dx > du * 43 ? -du * 35 : 0.0)
        : origin.dx + size.width + (origin.dx > du * 43 ? du * 8 : -du * 27);
    return Rect.fromLTWH(x, origin.dy + (size.height - h) / 2, du * 27, h);
  }

  /// The fine-aim wheel's rectangle in the row's own coordinates. It is
  /// the top of the right-hand column: the wheel itself, not the potted
  /// tray hanging under it.
  Rect _aimWheelRect(double du, Size size, Offset origin) {
    final x = _powerOnLeft
        ? origin.dx + size.width + (origin.dx > du * 43 ? du * 8 : -du * 27)
        : origin.dx + (origin.dx > du * 43 ? -du * 35 : 0.0);
    return Rect.fromLTWH(
      x,
      origin.dy + (size.height - du * 178) / 2,
      du * 27,
      du * 151,
    );
  }

  /// Power from a touch height inside the capsule: the bottom is nothing
  /// and the top is full, with the same floor the pull starts from.
  double _powerFromCapsule(double dy, double du, Size size, Offset origin) {
    final rect = _powerCapsuleRect(du, size, origin);
    return ((rect.bottom - dy) / rect.height).clamp(0.05, 1.0);
  }

  /// Is this table point on the table itself, wood included? The gesture
  /// region is the whole row now, so a point off the table has to be told
  /// apart from one on it: the playfield runs 0..poolTableWidth by
  /// 0..poolTableHeight, and the rail band sits poolViewRail outside it.
  bool _insideTableBox(double x, double y) =>
      x >= -poolViewRail &&
      x <= poolTableWidth + poolViewRail &&
      y >= -poolViewRail &&
      y <= poolTableHeight + poolViewRail;

  /// Tap to Aim: a tap on the table sets the aim angle toward the tap
  /// point (instead of only drag-aim). Only when the setting is on.
  void _onTapDown(
    TapDownDetails d,
    Size size, [
    Offset origin = Offset.zero,
  ]) {
    final (tx, ty) = _toTable(d.localPosition - origin, size);
    // A tap off the table is not an aim tap: the gesture region is wider
    // than the table now so the stick's butt can be grabbed out there.
    if (!_insideTableBox(tx, ty)) return;
    // Calling a pocket by tapping it on the table works even when
    // Tap to Aim is off — it is a call, not an aim.
    if (_callRequired && _calledPocket == null) {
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
    if (_powerDrag) {
      _powerDrag = false;
      setState(() => _pulling = false);
      if (_power >= 0.08) _shoot();
      return;
    }
    if (_wheelDrag) {
      _wheelDrag = false;
      return;
    }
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
  }

  /// A cancelled drag (a second finger, or the gesture arena taking the
  /// pan away) is not a shot: the pull lets go, the stick stays where the
  /// finger left it, and the gauge goes with the pull.
  void _onPanCancel() {
    _powerDrag = false;
    _wheelDrag = false;
    if (!_pulling) return;
    setState(() => _pulling = false);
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
    // kept slim — compact header + player cards, small status line, and
    // the reference's two side panels in the hall either side of the
    // table: the power capsule on the left and the ribbed metal panel on
    // the right. The pull is still the only input.
    // The reference's unit: 320 du is the screen height.
    final du = MediaQuery.sizeOf(context).height / 320;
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
    // The power capsule is turn-scoped, not furniture: the reference's
    // left edge is empty until the turn starts, the capsule appears with
    // it, and it stays for the rest of the turn. Absent when it is not
    // this seat's shot.
    final showPowerCapsule = _powerCapsuleVisible;
    final showGuide = canAim &&
        !widget.config.isNoGuidelines &&
        _match.guidelineEnabled(offline: true);
    final guide = showGuide ? poolAimGuide(_drawBalls, _aimAngle) : null;

    if (_practice) {
      return _buildReplicaScreen(canAim, guide);
    }

    return PoolLandscape(isDark: true, language: widget.currentLanguage, child: Scaffold(
      backgroundColor: const Color(0xFF122336),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.15,
              colors: [
                Color(0xFF243B55),
                Color(0xFF16283D),
                Color(0xFF0B1622),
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
                                    // further as the power rises. Before
                                    // this the stick only left the ball
                                    // while a drag was in flight, which is
                                    // why nothing on screen said it could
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
                              // The table sits centred in the row, so
                              // the handlers need its corner to map a
                              // touch back into table units.
                              final originX = (box.maxWidth - size.width) / 2;
                              final originY =
                                  (box.maxHeight - size.height - trayH) / 2 +
                                      trayH;
                              final origin = Offset(originX, originY);
                              return GestureDetector(
                                // The gesture region is the whole row, not
                                // just the table box: the stick's butt hangs
                                // out over the hall, and that is the part
                                // nearest the thumb. Inside the table
                                // nothing changes - the handlers subtract
                                // the table's own origin first.
                                behavior: HitTestBehavior.translucent,
                                onTapDown: (d) => _onTapDown(d, size, origin),
                                onPanStart: (d) =>
                                    _onPanStart(d, size, origin),
                                onPanUpdate: (d) =>
                                    _onPanUpdate(d, size, origin),
                                onPanEnd: _onPanEnd,
                                onPanCancel: _onPanCancel,
                                child: Center(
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
                                    CustomPaint(
                                      size: size,
                                      painter: tablePainter(false),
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
                                    // The power capsule, down the left
                                    // edge of the hall. Turn-scoped, as the
                                    // reference has it: absent before the
                                    // turn, there from the moment it starts,
                                    // gone with it. It reads the pull and
                                    // it also takes the finger: dragging
                                    // inside it sets power and fires.
                                    if (showPowerCapsule)
                                      Positioned(
                                        left: _powerOnLeft
                                            ? (((box.maxWidth - size.width) /
                                                        2 >
                                                    du * 43)
                                                ? -du * 35
                                                : 0)
                                            : null,
                                        right: _powerOnLeft
                                            ? null
                                            : (((box.maxWidth - size.width) /
                                                        2 >
                                                    du * 43)
                                                ? -du * 35
                                                : 0),
                                        top: 0,
                                        bottom: 0,
                                        child: IgnorePointer(
                                          child: Center(
                                            child: _buildPowerCapsule(du),
                                          ),
                                        ),
                                      ),

                                    // The right-hand column: the fine-aim
                                    // wheel, and the potted-ball tray under
                                    // it. Both are in the hall, outside the
                                    // table box, so the wheel takes its
                                    // touches through the row gesture.
                                    Positioned(
                                      left: _powerOnLeft
                                          ? null
                                          : (((box.maxWidth - size.width) /
                                                      2 >
                                                  du * 43)
                                              ? -du * 35
                                              : 0),
                                      right: _powerOnLeft
                                          ? (((box.maxWidth - size.width) /
                                                      2 >
                                                  du * 43)
                                              ? -du * 35
                                              : 0)
                                          : null,
                                      top: 0,
                                      bottom: 0,
                                      child: IgnorePointer(
                                        child: Center(
                                          child: _buildRightPanel(du),
                                        ),
                                      ),
                                    ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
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
                      ],
                    ),
                  ),
                  _buildControlsRow(),
                  // Landscape: no bottom strip, so the table takes
                  // the height it gains.
                ],
              ),
              // Elapsed match time, left side under the top bar.
              Positioned(
                left: du * 8,
                top: du * 64,
                child: PoolMatchTimer(startTime: _startTime),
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

  // ---------------------------------------------------------------------
  // Practice replica.
  //
  // Practice runs the reference frame as a replica: the whole screen is
  // authored in the mockup's 844 x 390 design space (see
  // pool_practice_replica.dart) with the live table dropped into the
  // mockup's own table box. Only practice takes this path; vs-AI, Pass
  // n' Play, Quick Fire and Creator keep the existing match chrome.
  // ---------------------------------------------------------------------
  Widget _buildReplicaScreen(bool canAim, PoolAimGuide? guide) {
    final name = _seatName(0);
    // The mockup's row is seven slots: the lowest six of the player's own
    // balls, then the 8. Practice has every ball on the table, so the row
    // reads 1-6 then 8 exactly as the reference does.
    final mine = _seatTrayNumbers(0).where((n) => !_isBallPocketed(n)).toList()
      ..sort();
    final balls = <int>[
      ...mine.where((n) => n >= 1 && n <= 7).take(6),
      if (mine.contains(8)) 8,
    ];
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      child: Scaffold(
        backgroundColor: const Color(0xFF0E1420),
        body: Stack(
          children: [
            Positioned.fill(
              child: PoolPracticeReplica(
                table: _buildReplicaTableBox(
                  kReplicaTableRect.size,
                  canAim,
                  guide,
                ),
                playerName: name,
                level: _level,
                remainingBalls: balls,
                statusText: _playingTrajectory ? '' : _statusText(),
                power: _power,
                onMenu: _showOptions,
              ),
            ),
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
                onViewResult: () => setState(() => _showWinnerScreen = true),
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
                opponentStatus: 'AI opponent',
                prizeCoins: _payout?.coins,
                xpGained: _xpGain?.gained,
                trophies: _payout?.trophies,
                winStreak: _streak,
                durationLabel: _durationText(_result!.duration),
                ballsPotted: _result!.ballsPottedByWinner,
                passedFriends: _passedFriends,
                onBack: () => setState(() => _showWinnerScreen = false),
              ),
          ],
        ),
      ),
    );
  }

  /// The live table for the replica: the same two painter layers and the
  /// same touch handlers as the match layout, on a box that is exactly
  /// the mockup's table rect. Nothing else is drawn inside it - the
  /// status line, the power column and both side panels belong to the
  /// replica chrome, which sits outside the table's box.
  Widget _buildReplicaTableBox(
    Size size,
    bool canAim,
    PoolAimGuide? guide,
  ) {
    const origin = Offset.zero;
    PoolTablePainter tablePainter(bool cueLayer) => PoolTablePainter(
      balls: _drawBalls,
      aimAngle: _aimAngle,
      power: _power,
      pulling: canAim,
      guide: guide,
      showCueStick: canAim,
      placeX: _placeX,
      placeY: _placeY,
      ballInHand:
          _ballInHandSeat != null && _seatIsHuman(_ballInHandSeat!),
      cue: poolCueById(_cueId),
      tableImage: _tableImage,
      showStickers: false,
      highlightPocket: _seatIsHuman(_turn) ? _calledPocket : null,
      showPocketHint: _seatIsHuman(_turn) &&
          poolShowPocketHint(
            callRequired: _callRequired,
            calledPocket: _calledPocket,
          ),
      paintTableLayer: !cueLayer,
      paintCueLayer: cueLayer,
      clipToBox: !cueLayer,
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: (d) => _onTapDown(d, size, origin),
      onPanStart: (d) => _onPanStart(d, size, origin),
      onPanUpdate: (d) => _onPanUpdate(d, size, origin),
      onPanEnd: _onPanEnd,
      onPanCancel: _onPanCancel,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            CustomPaint(size: size, painter: tablePainter(false)),
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: tablePainter(true)),
              ),
            ),
          ],
        ),
      ),
    );
  }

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
            // The bar wears the hub's own header: the same deep glass,
            // the same steel-blue rim and the same cyan bloom under it,
            // so the match screen reads as the same app as the hub
            // instead of a default app bar over a pool table.
            child: Container(
              margin: EdgeInsets.symmetric(horizontal: du * 2),
              padding: EdgeInsets.symmetric(horizontal: du * 5),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xF20B1024), Color(0xE60B1024)],
                ),
                borderRadius: BorderRadius.circular(du * 14),
                border: Border.all(
                  color: PoolHubPalette.neonArena.headerRim,
                ),
                boxShadow: [
                  BoxShadow(
                    color: PoolHubPalette.neonArena.primary
                        .withValues(alpha: 0.16),
                    blurRadius: du * 8,
                    spreadRadius: du * 0.4,
                  ),
                ],
              ),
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
            ? PoolHubPalette.neonArena.secondaryFill.withValues(alpha: 0.92)
            : null,
        borderRadius: BorderRadius.circular(du * size * 0.30),
        border: Border.all(
          color: gradient == null
              ? PoolHubPalette.neonArena.secondaryBorder
              : Colors.white.withValues(alpha: 0.30),
        ),
        boxShadow: [
          BoxShadow(
            color: gradient == null
                ? PoolHubPalette.neonArena.primary.withValues(alpha: 0.16)
                : Colors.black.withValues(alpha: 0.35),
            blurRadius: 6,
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
    final slotW = width / 8;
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
                  empty: !_isBallPocketed(n),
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
        if (!_practice && !_isSoloArcade && widget.config.entryFee > 0) ...[
          SizedBox(height: du * 1),
          // The pot between the avatars, like the reference: both
          // seats staked the entry fee, so the prize is twice it.
          Container(
            padding: EdgeInsets.symmetric(
              horizontal: du * 5,
              vertical: du * 1.5,
            ),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.62),
              borderRadius: BorderRadius.circular(du * 5),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.20),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/hub/pill_coins.png',
                  width: du * 10,
                  height: du * 10,
                  fit: BoxFit.contain,
                ),
                SizedBox(width: du * 2),
                Text(
                  '${widget.config.entryFee * 2}',
                  style: TextStyle(
                    color: const Color(0xFFFFD60A),
                    fontSize: du * 11,
                    fontWeight: FontWeight.w900,
                    height: 1,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (_isNineBall && !_practice && !_isSoloArcade) ...[
          SizedBox(height: du * 0.5),
          // Nine ball's row is 9 discs wide; scaling it down rather than
          // letting it push the Expanded past its width keeps the bar
          // from overflowing on a narrow surface. In 8-ball the 8 sits
          // in each player's rack, so the centre is the title alone.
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
                empty: !_isBallPocketed(n),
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
          empty: !_isBallPocketed(8),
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
        return SizedBox(
        width: slotW * 8,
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
                    empty: !_isBallPocketed(n),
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
                    empty: !_isBallPocketed(n),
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
                  empty: !_isBallPocketed(8),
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
    if (group == 'solids') return <int>[1, 2, 3, 4, 5, 6, 7, 8];
    if (group == 'stripes') return <int>[9, 10, 11, 12, 13, 14, 15, 8];
    // Open table: eight dark slots a side from the break, solids
    // previewed on seat 0 and stripes on seat 1, so a ball potted
    // before groups are assigned still lands in a slot.
    return seat == 0
        ? <int>[1, 2, 3, 4, 5, 6, 7, 8]
        : <int>[9, 10, 11, 12, 13, 14, 15, 8];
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
    // Nothing at all while a shot is playing. The break toast ("Your break
    // - aim and shoot!") used to sit over the result because the flag
    // behind it clears when the balls stop, not when the shot fires. The
    // guard covers every status line, all of which are stale once the cue
    // has struck.
    if (_playingTrajectory) return const SizedBox.shrink();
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
              // The first turn says how a shot is actually taken: drag
              // the power bar and let go. The cue is not a control, so
              // the line must not name it. It goes for good the moment
              // he takes hold of the bar.
              if (_showShotHint) ...[
                SizedBox(height: du * 1.5),
                Text(
                  _tr(
                    'اسحب شريط القوة لورا وسيبه',
                    'اسحب شريط القوة إلى الخلف ثم اتركه',
                    'Drag the power bar and let go',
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


  /// The power capsule down the left edge of the hall. Turn-scoped: it
  /// appears when the turn starts and leaves with it, empty at rest and
  /// filling only as the stick is pulled, with the handle riding the top
  /// of the fill. It is also a control: a drag that starts inside it sets
  /// power from its height and fires on release, alongside the pull-the-
  /// stick gesture. Both write the same _power, so they cannot disagree.
  ///
  /// Size from the reference frame: 27 by 151 of the screen's 320 du.
  Widget _buildPowerCapsule(double du) {
    // Empty at rest. _power holds the resting pull position between
    // shots, which is not a power reading, and a half-full tube sitting
    // there is the one thing the reference's frame never shows. The tube
    // fills only while the stick is actually being pulled.
    final fill = _pulling ? _power.clamp(0.0, 1.0) : 0.0;
    return Container(
      width: du * 23,
      height: du * 151,
      // Grey metal ruler like the reference, not a pink/purple block:
      // brushed steel body, dense ticks, a thin power track and a red
      // knob riding the level.
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Color(0xFF4B5563),
            Color(0xFF9CA3AF),
            Color(0xFF6B7280),
            Color(0xFF374151),
          ],
          stops: [0.0, 0.35, 0.7, 1.0],
        ),
        borderRadius: BorderRadius.circular(du * 6),
        border: Border.all(
          color: Colors.black.withValues(alpha: 0.65),
          width: 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.5),
            blurRadius: du * 4,
            offset: Offset(0, du * 1.5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(du * 5),
        child: Stack(
          children: [
            // Dense ruler ticks.
            for (var i = 1; i < 40; i++)
              Positioned(
                left: du * (i % 5 == 0 ? 3 : 6),
                right: du * (i % 5 == 0 ? 3 : 6),
                top: du * 151 * i / 40 - 1,
                child: Container(
                  height: i % 5 == 0 ? 2.2 : 1.3,
                  color: Colors.black.withValues(
                    alpha: i % 5 == 0 ? 0.55 : 0.35,
                  ),
                ),
              ),
            // Thin centre track the fill runs up.
            Center(
              child: Container(
                width: du * 5,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(du * 2.5),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                    width: 0.8,
                  ),
                ),
              ),
            ),
            // The lit part: rises from the bottom with the pull.
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: fill,
                widthFactor: 1,
                child: Center(
                  child: Container(
                    width: du * 5,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Color(0xFF22C55E),
                          Color(0xFFFACC15),
                          Color(0xFFEF4444),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(du * 2.5),
                    ),
                  ),
                ),
              ),
            ),
            // Red knob riding the top of the fill.
            Align(
              alignment: Alignment(0, 1 - 2 * fill),
              child: Container(
                width: du * 11,
                height: du * 11,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    center: Alignment(-0.35, -0.4),
                    colors: [
                      Color(0xFFFCA5A5),
                      Color(0xFFDC2626),
                      Color(0xFF7F1D1D),
                    ],
                  ),
                  border: Border.all(
                    color: Colors.black.withValues(alpha: 0.6),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      blurRadius: du * 2,
                      offset: Offset(0, du * 0.8),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The right-hand column: the fine-aim wheel with the potted-ball tray
  /// hanging under it.
  ///
  /// The wheel is a control, not decoration. A vertical drag on it turns
  /// the aim by a fraction of what the same drag on the table would, so
  /// a full sweep is a few degrees: it is the slow control for setting a
  /// shot precisely without moving the cue. It writes _aimAngle, the same
  /// field the table drag writes, so the two cannot disagree.
  ///
  /// The tray under it is where potted balls drop. It is a second display
  /// of the same fact the socket rows across the top show, kept because
  /// the reference keeps both.
  Widget _buildRightPanel(double du) {
    // The last three down, and the count beside them. The column is the
    // reference's width, so three is what reads at a glance; the count
    // carries the rest honestly instead of pretending they are all there.
    final shown = _potOrder.reversed.take(3).toList();
    return SizedBox(
      width: du * 27,
      height: du * 178,
      child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: du * 20,
          height: du * 151,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(du * 13.5),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.30),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: du * 4,
                offset: Offset(0, du * 1.5),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(du * 12),
            child: CustomPaint(painter: const _RibbedPanelPainter()),
          ),
        ),
        SizedBox(height: du * 3),
        Container(
          width: du * 20,
          height: du * 24,
          padding: EdgeInsets.symmetric(
            vertical: du * 2,
            horizontal: du * 2.5,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF0A1521).withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(du * 6),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.28),
              width: 1,
            ),
          ),
          child: Center(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final n in shown) ...[
                  PoolBallDot(number: n, size: du * 6),
                  SizedBox(width: du * 1.2),
                ],
                Text(
                  '${_potOrder.length}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: du * 6.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      ),
    );
  }

  /// The controls row under the table. It holds nothing but Practice's
  /// Re-rack and Back to Hub: the power bar, its label and its percentage
  /// went with the Shoot button, because the reference has no power
  /// control at all. So a match has nothing under the table and the table
  /// keeps the height.
  Widget _buildControlsRow() {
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
    if (children.isEmpty) return const SizedBox.shrink();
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

/// The brushed, ribbed body of the panel on the right edge. Vertical
/// gradient across the width so it reads as a tube, horizontal ribs
/// across it so it reads as metal.
class _RibbedPanelPainter extends CustomPainter {
  const _RibbedPanelPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [Color(0xFF3A4149), Color(0xFF8A939D), Color(0xFF2C3238)],
          stops: [0.0, 0.45, 1.0],
        ).createShader(rect),
    );
    final stroke = math.max(1.0, size.width * 0.03);
    final rib = Paint()
      ..color = Colors.white.withValues(alpha: 0.16)
      ..strokeWidth = stroke;
    final shade = Paint()
      ..color = Colors.black.withValues(alpha: 0.22)
      ..strokeWidth = stroke;
    const ribs = 26;
    for (var i = 1; i < ribs; i++) {
      final y = size.height * i / ribs;
      canvas.drawLine(
        Offset(size.width * 0.18, y),
        Offset(size.width * 0.82, y),
        rib,
      );
      canvas.drawLine(
        Offset(size.width * 0.18, y + stroke * 1.4),
        Offset(size.width * 0.82, y + stroke * 1.4),
        shade,
      );
    }
  }

  @override
  bool shouldRepaint(_RibbedPanelPainter old) => false;
}
