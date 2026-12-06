import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_ai.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_match.dart';
import 'pool_options.dart';
import 'pool_profile.dart';
import 'pool_progress.dart';
import 'pool_settings.dart';
import 'pool_table_view.dart';
import 'pool_widgets.dart';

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

  /// Shot power 0..1.
  double _power = 0.5;

  /// English on the cue ball.
  PoolSpin _spin = const PoolSpin();

  /// True while the player is pulling the cue back (power drag).
  bool _pulling = false;

  /// Pull-back drag start (table coordinates).
  double _pullStartX = 0;
  double _pullStartY = 0;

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

  /// Balls potted per seat (non-8), for the result screen.
  List<int> _potted = <int>[0, 0];

  late DateTime _startTime;

  bool get _practice => widget.config.isPractice;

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
      case 'forfeit':
        return _tr(
          'انسحبت من الجيم — الكمبيوتر كسب',
          'انسحبت من الجيم — الكمبيوتر كسب',
          'You forfeited — the AI takes the game',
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

  List<PoolBall> get _drawBalls => _displayBalls ?? _balls;

  PoolBall? get _cueBall {
    for (final b in _drawBalls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  bool get _canShoot =>
      !_gameOver &&
      !_playingTrajectory &&
      !_aiThinking &&
      _ballInHandSeat == null &&
      (_practice || _turn == 0);

  bool get _onEight =>
      poolIsOnEight(group: _groups[_turn], balls: _balls);

  @override
  void initState() {
    super.initState();
    _startTime = DateTime.now();
    SoundManager.stopMusic();
    _reloadMatchSettings();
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
    _playTimer?.cancel();
    _aiToken++;
    super.dispose();
  }

  /// Fresh rack, same config (rematch / re-rack).
  void _resetGame() {
    _playTimer?.cancel();
    _playTimer = null;
    _aiToken++;
    setState(() {
      _balls = poolRackedBalls();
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
    });
  }

  // ------------------------------------------------------------------
  // Shooting: one shared path for the player and the AI.
  // ------------------------------------------------------------------

  void _shoot() {
    if (!_canShoot) return;
    // Stage 2: the equipped cue's stats are real — Force scales the
    // shot power, Spin scales the cue-ball spin. (Aim/Time take effect
    // in online play, stage 3.)
    final cue = poolCueById(widget.config.cueId);
    final spin = PoolSpin(
      x: (_spin.x * cue.spinMultiplier).clamp(-1.0, 1.0),
      y: (_spin.y * cue.spinMultiplier).clamp(-1.0, 1.0),
    );
    _resolveShot(
      angle: _aimAngle,
      power: (_power * cue.forceMultiplier).clamp(0.05, 1.0),
      spin: spin,
    );
  }

  void _resolveShot({
    required double angle,
    required double power,
    required PoolSpin spin,
  }) {
    if (_playingTrajectory || _gameOver) return;
    final shooterSeat = _turn;
    final shooterGroup = _groups[shooterSeat];
    final isBreak = _isBreak;
    final onEight = poolIsOnEight(group: shooterGroup, balls: _balls);
    final sim = poolSimulate(_balls, angle: angle, power: power, spin: spin);
    _pendingSim = sim;
    _pendingSeat = shooterSeat;
    _pendingGroup = shooterGroup;
    _pendingBreak = isBreak;
    _pendingOnEight = onEight;
    SoundManager.playClick();
    if (shooterSeat == 0) PoolHaptics.light();
    setState(() {
      _pulling = false;
      _power = 0.5;
      _spin = const PoolSpin();
    });
    _startPlayback(sim.trajectory);
  }

  void _startPlayback(List<List<List<double>>> frames) {
    _playFrames = frames;
    _playPos = 0;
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
      balls.add(
        PoolBall(
          n: n,
          x: x0 + (x1 - x0) * f,
          y: y0 + (y1 - y0) * f,
          pocketed: wasPocketed,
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
    setState(() {
      _balls = sim.balls;
      _isBreak = false;
    });
    if (_practice) {
      _finishPracticeShot(sim);
    } else {
      _finishMatchShot(sim);
    }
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
    );
    final seat = _pendingSeat;
    if (outcome.assignedGroup != null) {
      _groups[seat] = outcome.assignedGroup;
    }
    _potted[seat] += outcome.pocketed.where((n) => n != 8).length;
    if (outcome.pocketed.isNotEmpty && seat == 0) PoolHaptics.medium();
    if (outcome.gameOver) {
      _endGame(outcome);
      return;
    }
    if (outcome.foul) {
      _toast(_foulLabel(outcome.foulReason ?? ''));
      setState(() {
        _turn = 1 - seat;
        _ballInHandSeat = _turn;
      });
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

  Future<void> _endGame(PoolShotOutcome outcome) async {
    final winnerSeat = outcome.shooterWins ? _pendingSeat : 1 - _pendingSeat;
    final reason = outcome.endReason ?? 'eight';
    final duration = DateTime.now().difference(_startTime);
    final won = winnerSeat == 0;
    SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
    setState(() {
      _gameOver = true;
      _result = PoolMatchResult(
        winnerSeat: winnerSeat,
        reason: reason,
        ballsPottedByWinner: _potted[winnerSeat],
        duration: duration,
        xpEarned: 0,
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
          ballsPottedByWinner: _potted[winnerSeat],
          duration: duration,
          xpEarned: gain.gained,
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
        if (!mounted) return;
        setState(() => _payout = payout);
      }
    } catch (_) {
      // Local economy must never break the result screen.
    }
  }

  // ------------------------------------------------------------------
  // AI turn.
  // ------------------------------------------------------------------

  void _maybeAiTurn() {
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
      setState(() {
        _aiThinking = false;
        _aimAngle = shot.angle;
        _power = shot.power;
      });
      _resolveShot(angle: shot.angle, power: shot.power, spin: shot.spin);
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
    if (_ballInHandSeat == 0) {
      // Ball in hand: the drag previews the spot; releasing places it.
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
      return;
    }
    if (!_practice && _turn != 0) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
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
      // Drag anywhere else: aim the cue at the pointer.
      setState(() => _aimAngle = math.atan2(dy, dx));
    }
  }

  void _onPanUpdate(DragUpdateDetails d, Size size) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (_ballInHandSeat == 0) {
      if (poolPlacementValid(_balls, tx, ty)) {
        setState(() {
          _placeX = tx;
          _placeY = ty;
        });
      }
      return;
    }
    if (!_practice && _turn != 0) return;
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
    if (!_match.tapToAim || _gameOver || _playingTrajectory || _aiThinking) {
      return;
    }
    if (_ballInHandSeat != null) return;
    if (!_practice && _turn != 0) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    setState(() => _aimAngle = math.atan2(ty - cue.y, tx - cue.x));
  }

  void _onPanEnd(DragEndDetails d) {
    if (_gameOver || _playingTrajectory || _aiThinking) return;
    if (_ballInHandSeat == 0) {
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
      return;
    }
    if (_pulling) {
      _pulling = false;
      if (_power >= 0.08) _shoot();
    }
  }

  String _statusText() {
    if (_gameOver) {
      final winner = _result?.winnerSeat == 0 ? widget.myName : _aiName;
      return _tr('$winner كسب الجيم', '$winner كسب الجيم', '$winner won the game');
    }
    if (_ballInHandSeat == 0) {
      return _tr(
        'كورة حرة! دوس على الطاولة تحط الكورة البيضا',
        'كرة حرة! اضغط على الطاولة لتضع الكرة البيضاء',
        'Ball in hand! Tap the table to place the cue ball',
      );
    }
    if (_ballInHandSeat == 1) {
      return _tr(
        'الخصم بيحط الكورة البيضا',
        'الخصم يضع الكرة البيضاء',
        'The opponent is placing the cue ball',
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
      return _tr('دور $_aiName', 'دور $_aiName', '$_aiName\'s turn');
    }
    if (_isBreak) {
      return _tr(
        'الكسرة بتاعتك — صوّب واضرب!',
        'الكرة لك — صوّب واضرب!',
        'Your break — aim and shoot!',
      );
    }
    if (_onEight) {
      return _tr(
        'دورك — فاضل الثمانية بس!',
        'دورك — بقيت الثمانية فقط!',
        'Your turn — only the 8-ball left!',
      );
    }
    return _tr('دورك — صوّب واضرب', 'دورك — صوّب واضرب', 'Your turn — aim and shoot');
  }

  String _durationText(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  /// The ⋮ options sheet (music / SFX / vibration / aim guide /
  /// how-to-play / forfeit).
  Future<void> _showOptions() async {
    await showPoolOptionsSheet(
      context,
      dark: true,
      language: widget.currentLanguage,
      matchFinished: _gameOver,
      onAimGuideChanged: _reloadMatchSettings,
      onForfeit: _forfeit,
    );
  }

  /// Forfeit from the options sheet: vs AI the AI wins (banks like any
  /// other loss); in practice the game just ends and we go back to the
  /// hub — nothing is recorded.
  Future<void> _forfeit() async {
    if (_gameOver) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          _tr('تنسحب من الجيم؟', 'تنسحب من الجيم؟', 'Forfeit the match?'),
        ),
        content: Text(
          _practice
              ? _tr(
                  'الجيم هيخلص وترجع للهب.',
                  'سينتهي الجيم وتعود للردهة.',
                  'The game ends and you go back to the hub.',
                )
              : _tr(
                  'الانسحاب هيحسب خسارة، والكمبيوتر هيكسب الجيم.',
                  'الانسحاب يُحسب خسارة، والكمبيوتر يكسب الجيم.',
                  'Forfeiting counts as a loss — the AI wins the game.',
                ),
        ),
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
    _pendingSeat = 0;
    await _endGame(poolForfeitOutcome());
  }

  @override
  Widget build(BuildContext context) {
    // The pool hall is always dark (like the real game), in both app
    // modes, so the chrome uses light text here regardless of theme.
    const textColor = Colors.white;
    final mutedColor = Colors.white.withValues(alpha: 0.65);
    final cue = _cueBall;
    final canAim =
        !_gameOver &&
        !_playingTrajectory &&
        !_aiThinking &&
        _ballInHandSeat == null &&
        cue != null &&
        cue.onTable &&
        (_practice || _turn == 0);
    // The aim guide (line + ghost ball) shows only when both allow
    // it: the ⋮ sheet's aim-guide switch AND the Settings
    // "Disable guideline in Offline Mode" flag (this screen IS
    // offline). The cue stick itself stays visible whenever aiming
    // is possible.
    final showGuide = canAim && _match.guidelineEnabled(offline: true);
    final guide = showGuide ? poolAimGuide(_drawBalls, _aimAngle) : null;

    return Scaffold(
      backgroundColor: const Color(0xFF04100A),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.15,
              colors: [
                Color(0xFF123524),
                Color(0xFF04100A),
                Color(0xFF020604),
              ],
              stops: [0.0, 0.45, 1.0],
            ),
          ),
          child: Column(
            children: [
              _buildHallHeader(textColor),
              _buildPlayersRow(textColor, mutedColor),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KivooSpacing.md,
                  vertical: KivooSpacing.xs,
                ),
                child: Text(
                  _statusText(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: mutedColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final w = box.maxWidth - 8;
                    final h = box.maxHeight - 4;
                    var width = w;
                    var height = width * poolViewHeight / poolViewWidth;
                    if (height > h) {
                      height = h;
                      width = height * poolViewWidth / poolViewHeight;
                    }
                    if (width < 150) width = 150;
                    if (height < 100) height = 100;
                    final size = Size(width, height);
                    return Center(
                      child: GestureDetector(
                        onTapDown: (d) => _onTapDown(d, size),
                        onPanStart: (d) => _onPanStart(d, size),
                        onPanUpdate: (d) => _onPanUpdate(d, size),
                        onPanEnd: _onPanEnd,
                        child: CustomPaint(
                          size: size,
                          painter: PoolTablePainter(
                            balls: _drawBalls,
                            aimAngle: _aimAngle,
                            power: _power,
                            pulling: _pulling,
                            guide: guide,
                            showCueStick: canAim,
                            placeX: _placeX,
                            placeY: _placeY,
                            ballInHand: _ballInHandSeat == 0,
                            cue: poolCueById(widget.config.cueId),
                            showStickers: _match.tableStickers,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              _buildControlsRow(textColor, mutedColor),
              const SizedBox(height: KivooSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }

  /// Slim top bar: back (pop the screen) + centered title.
  Widget _buildHallHeader(Color textColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        KivooSpacing.xs,
        KivooSpacing.xs,
        KivooSpacing.xs,
        0,
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            color: Colors.white.withValues(alpha: 0.85),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: Text(
              _tr('بلياردو', 'بلياردو', '8 Ball Pool'),
              textAlign: TextAlign.center,
              style: KivooTheme.titleSmallStyle.copyWith(color: textColor),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.more_vert_rounded),
            color: Colors.white.withValues(alpha: 0.85),
            tooltip: _tr('خيارات', 'خيارات', 'Options'),
            onPressed: _showOptions,
          ),
        ],
      ),
    );
  }

  Widget _buildPlayersRow(Color textColor, Color mutedColor) {
    Widget seatCard(int seat) {
      final isTurn = !_gameOver && !_practice && _turn == seat;
      final name = seat == 0 ? widget.myName : _aiName;
      final group = _groups[seat];
      final remaining = poolBallsRemaining(group, _balls);
      final onEight = poolIsOnEight(group: group, balls: _balls);
      // Pocketed-ball tray: the seat's group (or just the 8 on an open
      // table); pocketed balls render dimmed. The 8-ball is appended
      // once a group is assigned, ringed in gold when on the 8.
      final tray = <int>[
        if (group == 'solids') ...[1, 2, 3, 4, 5, 6, 7]
        else if (group == 'stripes') ...[9, 10, 11, 12, 13, 14, 15]
        else 8,
        if (group != null) 8,
      ];
      bool isPocketed(int n) {
        for (final b in _balls) {
          if (b.n == n) return b.pocketed || b.offTable;
        }
        return false;
      }

      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KivooSpacing.sm,
            vertical: KivooSpacing.sm,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isTurn
                  ? const [Color(0xFF2A2113), Color(0xFF171207)]
                  : const [Color(0xFF141824), Color(0xFF0C0E18)],
            ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isTurn
                  ? KivooTheme.goldCoin
                  : Colors.white.withValues(alpha: 0.12),
              width: isTurn ? 2 : 1,
            ),
            boxShadow: isTurn
                ? [
                    BoxShadow(
                      color: KivooTheme.goldCoin.withValues(alpha: 0.35),
                      blurRadius: 14,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              PoolAvatarCircle(name: name, seat: seat),
              const SizedBox(width: KivooSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textColor,
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                        if (isTurn) ...[
                          const SizedBox(width: 6),
                          PoolTurnPill(
                            label: _tr('دوره', 'دوره', 'to play'),
                            gold: true,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        for (final n in tray)
                          Padding(
                            padding: const EdgeInsets.only(right: 2),
                            child: PoolBallDot(
                              number: n,
                              size: 11,
                              dimmed: isPocketed(n),
                              ringGold: n == 8 && onEight,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      onEight
                          ? _tr(
                              'على الثمانية! • فاضل 1',
                              'على الثمانية! • بقي 1',
                              'On the 8-ball! • 1 left',
                            )
                          : '${_groupLabel(group)} • ${_tr('فاضل $remaining', 'بقي $remaining', '$remaining left')}',
                      style: TextStyle(color: mutedColor, fontSize: 10),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_practice) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
        child: Row(
          children: [
            seatCard(0),
            const SizedBox(width: KivooSpacing.sm),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: KivooSpacing.md,
                vertical: KivooSpacing.sm,
              ),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.12),
                ),
              ),
              child: Text(
                _tr('تدريب', 'تدريب', 'Practice'),
                style: TextStyle(
                  color: mutedColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Row(
        children: [
          seatCard(0),
          const SizedBox(width: KivooSpacing.sm),
          seatCard(1),
        ],
      ),
    );
  }

  /// The Shoot button: shown only when Settings "Tap to Shoot" is on.
  /// With it off, shooting is pull-back-and-release only.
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
      '${(_power * 100).round()}%',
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
      onChanged: (v) => setState(() => _power = v),
    );
    // Spin selector: a little cue-ball diagram; tap/drag to set
    // english (up = follow, down = draw, sides = side spin).
    final spinSelector = _match.aimingWheel
        ? PoolSpinSelector(
            spin: _spin,
            enabled: canShoot,
            onChanged: (spin) => setState(() => _spin = spin),
            label: _tr('سبين', 'سبين', 'Spin'),
          )
        : null;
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
          if (powerOnLeft) ...[
            powerBar,
            gap,
            middle,
            if (spinSelector != null) ...[gap, spinSelector],
          ] else ...[
            if (spinSelector != null) ...[spinSelector, gap],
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
    return Row(
      children: [
        if (powerOnLeft) ...[
          powerColumn,
          if (spinSelector != null) ...[gap, spinSelector],
        ] else ...[
          if (spinSelector != null) ...[spinSelector, gap],
          powerColumn,
        ],
      ],
    );
  }

  Widget _buildControlsRow(Color textColor, Color mutedColor) {
    final canShoot = _canShoot;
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
          if (_gameOver && _result != null) ...[
            const SizedBox(height: KivooSpacing.md),
            Container(
              padding: const EdgeInsets.all(KivooSpacing.md),
              decoration: BoxDecoration(
                color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                children: [
                  // Cheering (Settings): "Mine Only" shows the 🎉
                  // celebration only on your own win; "Play All"
                  // cheers every win, including the AI's.
                  Text(
                    _result!.youWon
                        ? _tr('كسبت! 🎉', 'فزت! 🎉', 'You won! 🎉')
                        : _tr('خسرت 😞', 'خسرت 😞', 'You lost 😞'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  if (_match.cheering == PoolCheeringScope.all ||
                      _result!.youWon)
                    const Text(
                      '🎉 🎊 🎉',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 22),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    _reasonLabel(_result!.reason),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: mutedColor),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_tr('المدة', 'المدة', 'Time')}: ${_durationText(_result!.duration)}'
                    ' • ${_tr('كور دخلت', 'كرات دخلت', 'Balls potted')}: ${_result!.ballsPottedByWinner}',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: mutedColor, fontSize: 12),
                  ),
                  if (_xpGain != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      '+${_xpGain!.gained} XP',
                      style: TextStyle(
                        color: KivooTheme.goldCoin,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    if (_xpGain!.leveledUp)
                      Text(
                        _tr(
                          'مستوى جديد! وصلت للمستوى ${_xpGain!.level} 🎉',
                          'مستوى جديد! وصلت للمستوى ${_xpGain!.level} 🎉',
                          'LEVEL UP! You reached level ${_xpGain!.level} 🎉',
                        ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: KivooTheme.goldCoin,
                          fontWeight: FontWeight.w900,
                          fontSize: 14,
                        ),
                      ),
                  ],
                  if (_payout != null && !_practice) ...[
                    const SizedBox(height: 4),
                    Text(
                      '+${_payout!.coins} 🪙  •  +${_payout!.points} ⭐  •  🏆 ${_payout!.trophies}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: KivooTheme.goldCoin,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: KivooSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            SoundManager.playClick();
                            _resetGame();
                          },
                          style: FilledButton.styleFrom(
                            backgroundColor: KivooTheme.goldCoin,
                            foregroundColor: const Color(0xFF201600),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          icon: const Icon(Icons.replay_rounded),
                          label: Text(_tr('إعادة اللعب', 'إعادة اللعب', 'Rematch')),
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
              ),
            ),
          ],
        ],
      ),
    );
  }
}
