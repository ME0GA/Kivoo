import 'dart:async';
import 'dart:math' as math;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/economy_service.dart';
import '../../services/pool_online.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_engine.dart';
import 'pool_options.dart';
import 'pool_settings.dart';
import 'pool_table_view.dart';
import 'pool_widgets.dart';

/// Online 8 Ball Pool (2 players), server-authoritative like
/// Backgammon: the client renders [PoolServerState] and sends intents
/// only (sync / shoot / place / leave). The server runs the physics,
/// validates every shot, and decides fouls, groups and the winner. A
/// shot's state carries the sampled trajectory; the client plays it
/// back and then snaps to the final ball positions.
class PoolGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const PoolGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<PoolGameScreen> createState() => _PoolGameScreenState();
}

class _PoolGameScreenState extends State<PoolGameScreen> {
  PoolServerState? _state;
  PoolOnline? _online;
  bool _busy = false, _recording = false, _finishedHandled = false;

  /// Aim angle (radians, table coordinates: +x right, +y down).
  double _aimAngle = 0;

  /// Settings that drive this match (sensitivity, tap-to-aim/shoot,
  /// aiming wheel, power-bar shape, guideline, stickers, cheering).
  /// Loaded once in initState and reloaded when the ⋮ sheet changes
  /// the aim guide. The online screen is NOT offline, so the Settings
  /// "Disable guideline in Offline Mode" flag does not apply here.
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

  /// Trajectory playback: frames of the shot being played, the
  /// fractional frame position, and the timer advancing it.
  List<List<List<double>>> _playFrames = const [];
  double _playPos = 0;
  Timer? _playTimer;
  bool get _playingTrajectory => _playTimer != null;

  /// Balls to draw right now (playback interpolation, or null to draw
  /// the state's balls).
  List<PoolBall>? _displayBalls;

  /// Ply of the trajectory already played and of the foul banner
  /// already shown, so a re-sync never replays or re-banners a shot.
  int _lastPlayedPly = -1;
  int _lastFoulPly = -1;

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
      case 'last-player':
        return _tr('الخصم خرج من اللعبة', 'الخصم طلع من اللعبة', 'The opponent left');
      default:
        return _tr('خلص الجيم', 'انتهى الجيم', 'Game over');
    }
  }

  /// Server foul / error codes (poolPhysics.js + partyGames.js) in the
  /// room's language.
  String _errorLabel(String code) {
    switch (code) {
      case 'not-your-turn':
        return _tr('مش دورك', 'ليس دورك', 'Not your turn');
      case 'illegal-shot':
        return _tr('الضربة دي مينفعش', 'هذه الضربة غير صالحة', 'That shot is not allowed');
      case 'place-cue-first':
        return _tr(
          'حط الكورة البيضا الأول',
          'ضع الكرة البيضاء أولًا',
          'Place the cue ball first',
        );
      case 'bad-placement':
        return _tr(
          'المكان ده مينفعش — جرّب مكان فاضي بعيد عن الجيوب',
          'هذا المكان لا يصلح — جرّب مكانًا فارغًا بعيدًا عن الجيوب',
          'That spot does not work — try an empty spot away from the pockets',
        );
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

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
  }

  int get _me {
    final players = _state?.players;
    if (players == null) return -1;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    for (var i = 0; i < players.length; i++) {
      if (players[i].id == SocketService.socket.id ||
          (uid != null && players[i].uid == uid)) {
        return i;
      }
    }
    return -1;
  }

  String _playerName(int seat) {
    final st = _state;
    if (st == null || seat < 0 || seat >= st.players.length) return '';
    return st.players[seat].name;
  }

  bool get _myTurn {
    final st = _state;
    return st != null && !st.isFinished && st.turn == _me && _me >= 0;
  }

  bool get _inputLocked =>
      _state == null ||
      _state!.isFinished ||
      !_myTurn ||
      _playingTrajectory ||
      _busy;

  List<PoolBall> get _balls =>
      _displayBalls ?? _state?.balls ?? const <PoolBall>[];

  PoolBall? get _cueBall {
    for (final b in _balls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _online = PoolOnline(roomCode: widget.roomCode, socket: SocketService.socket);
    _online!.onState = _onState;
    _online!.onError = (message) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(_errorLabel(message));
    };
    _online!.attach();
    SocketService.socket.on('connect', _onConnect);
    _online!.sync();
    _reloadMatchSettings();
  }

  /// (Re)read the Settings match config: the in-game ⋮ sheet's
  /// aim-guide switch composes with the Settings flags inside
  /// [PoolSettingsMatchConfig].
  Future<void> _reloadMatchSettings() async {
    final match = await PoolSettingsService().loadMatchConfig(offline: false);
    if (mounted) setState(() => _match = match);
  }

  void _onConnect(dynamic _) => _online?.sync();

  void _onState(PoolServerState state) {
    if (state.roomCode != widget.roomCode || !mounted) return;
    setState(() {
      _state = state;
      _busy = false;
      _placeX = null;
      _placeY = null;
    });
    if (state.isFinished && !_finishedHandled) {
      _finishedHandled = true;
      final won = state.winnerSeat == _me;
      SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
      _record();
      return;
    }
    // A foul on this shot: banner it once per ply.
    if (state.shotEvents['foul'] == true && state.ply != _lastFoulPly) {
      _lastFoulPly = state.ply;
      final reason = (state.shotEvents['foulReason'] ?? '').toString();
      _toast(_errorLabel(reason));
    }
    // A shot to play back: the trajectory of a new ply.
    if (state.trajectory.isNotEmpty &&
        state.ply != _lastPlayedPly &&
        !_playingTrajectory) {
      _lastPlayedPly = state.ply;
      _startPlayback(state.trajectory);
    }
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
    final j = (_playPos.ceil()).clamp(0, frames.length - 1);
    final f = _playPos - i;
    final balls = <PoolBall>[];
    final frame = frames[i];
    final next = frames[j];
    for (var n = 0; n < frame.length && n < 16; n++) {
      final x0 = frame[n][0];
      final y0 = frame[n][1];
      final x1 = n < next.length ? next[n][0] : x0;
      final y1 = n < next.length ? next[n][1] : y0;
      final wasPocketed = _state?.ball(n)?.pocketed ?? false;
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

  Future<void> _record() async {
    if (_recording || _me < 0) return;
    _recording = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final id = _state?.gameId ?? '';
    if (id.isEmpty) return;
    final won = _state?.winnerSeat == _me;
    try {
      await EconomyService.recordGameResult(
        game: 'pool',
        gameId: id,
        won: won,
      );
    } catch (_) {
      _recording = false;
    }
  }

  @override
  void dispose() {
    _playTimer?.cancel();
    _online?.detach();
    SocketService.maybeSocket?.off('connect', _onConnect);
    super.dispose();
  }

  /// The ⋮ options sheet (music / SFX / vibration / aim guide /
  /// how-to-play / forfeit). Forfeit reuses [_leave]: it already
  /// confirms and counts as quitting, so the opponent wins.
  Future<void> _showOptions() async {
    await showPoolOptionsSheet(
      context,
      dark: true,
      language: widget.currentLanguage,
      matchFinished: _state?.isFinished == true,
      onAimGuideChanged: _reloadMatchSettings,
      onForfeit: _leave,
    );
  }

  Future<void> _leave() async {
    if (_state?.isFinished != true) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _tr('تخرج من اللعبة؟', 'تطلع من اللعبة؟', 'Leave the game?'),
          ),
          content: Text(
            _tr(
              'الخروج هيحسب انسحاب، والخصم هيكسب الجيم.',
              'الخروج يُحسب انسحابًا، والخصم يكسب الجيم.',
              'Leaving counts as quitting, and the opponent wins the game.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(_tr('اخرج', 'اطلع', 'Leave')),
            ),
          ],
        ),
      );
      if (yes != true || !mounted) return;
    }
    _online?.leave();
    SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _shoot() {
    final st = _state;
    if (st == null || _inputLocked || st.phase == 'ball-in-hand') return;
    setState(() => _busy = true);
    SoundManager.playClick();
    PoolHaptics.light();
    _online?.shoot(angle: _aimAngle, power: _power, spin: _spin);
    setState(() {
      _power = 0.5;
      _spin = const PoolSpin();
      _pulling = false;
    });
  }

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
    final st = _state;
    if (st == null || st.isFinished || !_myTurn || _playingTrajectory) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (st.phase == 'ball-in-hand' && st.ballInHandSeat == _me) {
      // Ball in hand: the drag previews the spot; releasing places it.
      if (poolPlacementValid(st.balls, tx, ty)) {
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
    final st = _state;
    if (st == null || st.isFinished || !_myTurn || _playingTrajectory) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (st.phase == 'ball-in-hand' && st.ballInHandSeat == _me) {
      if (poolPlacementValid(st.balls, tx, ty)) {
        setState(() {
          _placeX = tx;
          _placeY = ty;
        });
      }
      return;
    }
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
      // Sensitivity scales the aim-drag delta.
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
    final st = _state;
    if (!_match.tapToAim ||
        st == null ||
        st.isFinished ||
        !_myTurn ||
        _playingTrajectory) {
      return;
    }
    if (st.phase == 'ball-in-hand') return;
    final (tx, ty) = _toTable(d.localPosition, size);
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    setState(() => _aimAngle = math.atan2(ty - cue.y, tx - cue.x));
  }

  void _onPanEnd(DragEndDetails d) {
    final st = _state;
    if (st == null || st.isFinished || !_myTurn || _playingTrajectory) return;
    if (st.phase == 'ball-in-hand' && st.ballInHandSeat == _me) {
      final px = _placeX;
      final py = _placeY;
      if (px != null && py != null) {
        SoundManager.playClick();
        _online?.placeCue(px, py);
      } else {
        _toast(_errorLabel('bad-placement'));
      }
      setState(() {
        _placeX = null;
        _placeY = null;
      });
      return;
    }
    if (_pulling) {
      _pulling = false;
      if (_power >= 0.08) _shoot();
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

  String _statusText() {
    final st = _state;
    if (st == null) return '';
    if (st.isFinished) {
      final winner = _playerName(st.winnerSeat ?? -1);
      return _tr('$winner كسب الجيم', '$winner كسب الجيم', '$winner won the game');
    }
    if (st.phase == 'ball-in-hand') {
      if (st.ballInHandSeat == _me) {
        return _tr(
          'كورة حرة! دوس على الطاولة تحط الكورة البيضا',
          'كرة حرة! اضغط على الطاولة لتضع الكرة البيضاء',
          'Ball in hand! Tap the table to place the cue ball',
        );
      }
      return _tr(
        'الخصم بيحط الكورة البيضا',
        'الخصم يضع الكرة البيضاء',
        'The opponent is placing the cue ball',
      );
    }
    if (st.turn == _me) {
      final onEight = st.isOnEight(_me);
      if (st.phase == 'break') {
        return _tr('الكسرة بتاعتك — صوّب واضرب!', 'الكرة لك — صوّب واضرب!', 'Your break — aim and shoot!');
      }
      if (onEight) {
        return _tr(
          'دورك — فاضل الثمانية بس!',
          'دورك — بقيت الثمانية فقط!',
          'Your turn — only the 8-ball left!',
        );
      }
      return _tr('دورك — صوّب واضرب', 'دورك — صوّب واضرب', 'Your turn — aim and shoot');
    }
    return _tr(
      'دور ${_playerName(st.turn)}',
      'دور ${_playerName(st.turn)}',
      '${_playerName(st.turn)}\'s turn',
    );
  }

  @override
  Widget build(BuildContext context) {
    // The pool hall is always dark (like the real game), in both app
    // modes, so the chrome uses light text here regardless of theme.
    const textColor = Colors.white;
    final mutedColor = Colors.white.withValues(alpha: 0.65);
    final st = _state;

    return Scaffold(
      backgroundColor: const Color(0xFF04100A),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            // Hall wash: a soft spotlight over the table fading to
            // near-black at the edges, so the tall phone screen reads
            // as a pool hall instead of empty black space.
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
          child: st == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: KivooSpacing.md),
                  Text(
                    _tr(
                      'مستني حالة اللعبة…',
                      'بانتظار حالة اللعبة…',
                      'Waiting for the game state…',
                    ),
                    style: TextStyle(color: mutedColor),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                _buildHallHeader(textColor),
                _buildPlayersRow(st, textColor, mutedColor),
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
                      final cue = _cueBall;
                      final guide = !_inputLocked &&
                              cue != null &&
                              cue.onTable &&
                              st.phase != 'ball-in-hand' &&
                              _match.guidelineEnabled(offline: false)
                          ? poolAimGuide(_balls, _aimAngle)
                          : null;
                      return Center(
                        child: GestureDetector(
                          onTapDown: (d) => _onTapDown(d, size),
                          onPanStart: (d) => _onPanStart(d, size),
                          onPanUpdate: (d) => _onPanUpdate(d, size),
                          onPanEnd: _onPanEnd,
                          child: CustomPaint(
                            size: size,
                            painter: PoolTablePainter(
                              balls: _balls,
                              aimAngle: _aimAngle,
                              power: _power,
                              pulling: _pulling,
                              guide: guide,
                              showCueStick: !_inputLocked && st.phase != 'ball-in-hand',
                              placeX: _placeX,
                              placeY: _placeY,
                              ballInHand: st.phase == 'ball-in-hand' &&
                                  st.ballInHandSeat == _me,
                              showStickers: _match.tableStickers,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                _buildControlsRow(st, textColor, mutedColor),
                const SizedBox(height: KivooSpacing.sm),
              ],
            ),
        ),
      ),
    );
  }

  /// Slim top bar: back (pop the screen, as the old AppBar did) +
  /// centered title + leave (quit the game with confirmation).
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
          IconButton(
            icon: const Icon(Icons.exit_to_app_rounded),
            color: Colors.white.withValues(alpha: 0.85),
            tooltip: _tr('خروج', 'خروج', 'Leave'),
            onPressed: _leave,
          ),
        ],
      ),
    );
  }

  Widget _buildPlayersRow(
    PoolServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    Widget seatCard(int seat) {
      final isMe = seat == _me;
      final isTurn = st.turn == seat && !st.isFinished;
      final name = _playerName(seat);
      final group = st.groupOf(seat);
      final remaining = group == null
          ? st.balls.where((b) => b.n >= 1 && b.n <= 15 && b.onTable).length
          : st.ballsRemaining(seat);
      final onEight = st.isOnEight(seat);
      final gone = seat < st.players.length && st.players[seat].gone;
      // Pocketed-ball tray: the seat's group (or just the 8 on an open
      // table); pocketed balls render dimmed. The 8-ball is appended
      // once a group is assigned, ringed in gold when on the 8.
      final tray = <int>[
        if (group == 'solids') ...[1, 2, 3, 4, 5, 6, 7]
        else if (group == 'stripes') ...[9, 10, 11, 12, 13, 14, 15]
        else 8,
        if (group != null) 8,
      ];
      return Expanded(
        child: Opacity(
          opacity: gone ? 0.55 : 1,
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
                              '${isMe ? '👤 ' : ''}$name',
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
                          if (gone) ...[
                            const SizedBox(width: 6),
                            PoolTurnPill(
                              label: _tr('خرج', 'خرج', 'Left'),
                              gold: false,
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
                                dimmed: st.ball(n)?.pocketed ?? false,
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

  Widget _buildControlsRow(
    PoolServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    final finished = st.isFinished;
    final canShoot =
        _myTurn && !_playingTrajectory && !_busy && st.phase != 'ball-in-hand';
    // Cheering (Settings): "Mine Only" shows the 🎉 celebration only
    // on your own win; "Play All" cheers every win.
    final cheerWinner =
        _match.cheering == PoolCheeringScope.all || st.winnerSeat == _me;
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
          if (finished) ...[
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
                  Text(
                    _tr(
                      '${_playerName(st.winnerSeat ?? -1)} كسب الجيم${cheerWinner ? ' 🎉' : ''}',
                      '${_playerName(st.winnerSeat ?? -1)} كسب الجيم${cheerWinner ? ' 🎉' : ''}',
                      '${_playerName(st.winnerSeat ?? -1)} won the game${cheerWinner ? ' 🎉' : ''}',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _reasonLabel(st.resultReason),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: mutedColor),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  FilledButton(
                    onPressed: _leave,
                    child: Text(_tr('خروج', 'خروج', 'Exit')),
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