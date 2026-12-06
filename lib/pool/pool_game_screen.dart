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

/// Logical table size the painter uses: the 100x50 playfield plus a
/// 4-unit rail on every side.
const double _poolLogicalWidth = 108;
const double _poolLogicalHeight = 58;
const double _poolRail = 4;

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
      size.width / _poolLogicalWidth,
      size.height / _poolLogicalHeight,
    );
    final ox = (size.width - _poolLogicalWidth * scale) / 2;
    final oy = (size.height - _poolLogicalHeight * scale) / 2;
    return (
      (local.dx - ox) / scale - _poolRail,
      (local.dy - oy) / scale - _poolRail,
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
      setState(() => _power = (dist / 25).clamp(0.05, 1.0));
    } else {
      setState(
        () => _aimAngle = math.atan2(ty - cue.y, tx - cue.x),
      );
    }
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
                      var height = width * _poolLogicalHeight / _poolLogicalWidth;
                      if (height > h) {
                        height = h;
                        width = height * _poolLogicalWidth / _poolLogicalHeight;
                      }
                      if (width < 150) width = 150;
                      if (height < 100) height = 100;
                      final size = Size(width, height);
                      final cue = _cueBall;
                      final guide = !_inputLocked &&
                              cue != null &&
                              cue.onTable &&
                              st.phase != 'ball-in-hand'
                          ? poolAimGuide(_balls, _aimAngle)
                          : null;
                      return Center(
                        child: GestureDetector(
                          onPanStart: (d) => _onPanStart(d, size),
                          onPanUpdate: (d) => _onPanUpdate(d, size),
                          onPanEnd: _onPanEnd,
                          child: CustomPaint(
                            size: size,
                            painter: _PoolTablePainter(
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
                _AvatarCircle(name: name, seat: seat),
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
                            _TurnPill(
                              label: _tr('دوره', 'دوره', 'to play'),
                              gold: true,
                            ),
                          ],
                          if (gone) ...[
                            const SizedBox(width: 6),
                            _TurnPill(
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
                              child: _BallDot(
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

  Widget _buildControlsRow(
    PoolServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    final finished = st.isFinished;
    final canShoot =
        _myTurn && !_playingTrajectory && !_busy && st.phase != 'ball-in-hand';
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
          Row(
            children: [
              // Spin selector: a little cue-ball diagram; tap/drag to set
              // english (up = follow, down = draw, sides = side spin).
              _SpinSelector(
                spin: _spin,
                enabled: canShoot,
                onChanged: (spin) => setState(() => _spin = spin),
                label: _tr('سبين', 'سبين', 'Spin'),
              ),
              const SizedBox(width: KivooSpacing.sm),
              Expanded(
                child: Column(
                  children: [
                    Row(
                      children: [
                        Text(
                          _tr('القوة', 'القوة', 'Power'),
                          style: TextStyle(
                            color: mutedColor,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        Expanded(
                          child: SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              activeTrackColor: KivooTheme.goldCoin,
                              inactiveTrackColor: Colors.white.withValues(
                                alpha: 0.18,
                              ),
                              thumbColor: KivooTheme.goldBright,
                              overlayColor: KivooTheme.goldCoin.withValues(
                                alpha: 0.25,
                              ),
                              trackHeight: 6,
                              thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 11,
                              ),
                            ),
                            child: Slider(
                              value: _power,
                              onChanged: canShoot
                                  ? (v) => setState(() => _power = v)
                                  : null,
                            ),
                          ),
                        ),
                        Text(
                          '${(_power * 100).round()}%',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.w900,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: canShoot ? _shoot : null,
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.goldCoin,
                          foregroundColor: const Color(0xFF201600),
                          disabledBackgroundColor: Colors.white.withValues(
                            alpha: 0.10,
                          ),
                          disabledForegroundColor: Colors.white.withValues(
                            alpha: 0.35,
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w900,
                            fontSize: 15,
                          ),
                        ),
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: Text(_tr('اضرب!', 'اضرب!', 'Shoot!')),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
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
                      '${_playerName(st.winnerSeat ?? -1)} كسب الجيم',
                      '${_playerName(st.winnerSeat ?? -1)} كسب الجيم',
                      '${_playerName(st.winnerSeat ?? -1)} won the game',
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

/// Avatar circle for a seat: the player's initial on a seat-coloured
/// gradient (gold for seat 0, blue for seat 1), like the 8 Ball Pool
/// header. No photo exists in the state, so the initial stands in.
class _AvatarCircle extends StatelessWidget {
  const _AvatarCircle({required this.name, required this.seat});
  final String name;
  final int seat;

  @override
  Widget build(BuildContext context) {
    final initial = name.isEmpty
        ? '?'
        : String.fromCharCode(name.runes.first).toUpperCase();
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: seat == 0
              ? const [Color(0xFFF6C453), Color(0xFFB45309)]
              : const [Color(0xFF38BDF8), Color(0xFF1D4ED8)],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.4),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// Small pill next to a name: gold "to play" on the turn, grey "left"
/// when the player is gone.
class _TurnPill extends StatelessWidget {
  const _TurnPill({required this.label, required this.gold});
  final String label;
  final bool gold;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: gold
            ? KivooTheme.goldCoin
            : Colors.white.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: gold ? const Color(0xFF201600) : Colors.white70,
          fontSize: 10,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// Small solid/stripe ball dot used in the player chips and the
/// pocketed-ball trays. At tray size (11px) the number is omitted;
/// [dimmed] marks a pocketed ball, [ringGold] rings the 8-ball when a
/// player is on it.
class _BallDot extends StatelessWidget {
  const _BallDot({
    required this.number,
    this.size = 22,
    this.dimmed = false,
    this.ringGold = false,
  });
  final int number;
  final double size;
  final bool dimmed;
  final bool ringGold;

  @override
  Widget build(BuildContext context) {
    final color = poolBallColor(number);
    final stripe = number >= 9;
    final dot = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: stripe ? Colors.white : color,
        border: Border.all(
          color: ringGold
              ? KivooTheme.goldCoin
              : Colors.white.withValues(alpha: 0.35),
          width: ringGold ? 1.5 : 1,
        ),
      ),
      alignment: Alignment.center,
      child: Container(
        width: stripe ? size : size * 0.55,
        height: stripe ? size * 0.36 : size * 0.55,
        decoration: BoxDecoration(
          color: stripe ? color : Colors.white,
          shape: stripe ? BoxShape.rectangle : BoxShape.circle,
          borderRadius: stripe ? BorderRadius.circular(4) : null,
        ),
        alignment: Alignment.center,
        child: stripe || size < 18
            ? null
            : Text(
                '$number',
                style: TextStyle(
                  fontSize: size * 0.36,
                  fontWeight: FontWeight.w900,
                  color: Colors.black87,
                ),
              ),
      ),
    );
    if (!dimmed) return dot;
    return Opacity(opacity: 0.3, child: dot);
  }
}

/// Spin selector: tap or drag on the little cue ball to set english.
class _SpinSelector extends StatelessWidget {
  const _SpinSelector({
    required this.spin,
    required this.enabled,
    required this.onChanged,
    required this.label,
  });

  final PoolSpin spin;
  final bool enabled;
  final ValueChanged<PoolSpin> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: KivooTheme.goldCoin.withValues(
                alpha: enabled ? 0.8 : 0.25,
              ),
              width: 2,
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: KivooTheme.goldCoin.withValues(alpha: 0.25),
                      blurRadius: 10,
                    ),
                  ]
                : null,
          ),
          child: GestureDetector(
            onPanDown: enabled
                ? (d) => _setFromLocal(d.localPosition)
                : null,
            onPanUpdate: enabled
                ? (d) => _setFromLocal(d.localPosition)
                : null,
            child: CustomPaint(
              size: const Size(64, 64),
              painter: _SpinPainter(spin: spin),
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.65),
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  void _setFromLocal(Offset local) {
    // The diagram is 64px; the ball radius is 28px around the center.
    final sx = ((local.dx - 32) / 28).clamp(-1.0, 1.0);
    // Up on the diagram is follow (+y in the engine).
    final sy = (-(local.dy - 32) / 28).clamp(-1.0, 1.0);
    SoundManager.playClick();
    onChanged(PoolSpin(x: sx, y: sy));
  }
}

class _SpinPainter extends CustomPainter {
  _SpinPainter({required this.spin});
  final PoolSpin spin;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = 28.0;
    final ballPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: const [Colors.white, Color(0xFFB9C0CE)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, ballPaint);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // Crosshair: vertical = follow/draw, horizontal = side spin.
    final crossPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.15)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(center.dx, center.dy - radius),
      Offset(center.dx, center.dy + radius),
      crossPaint,
    );
    canvas.drawLine(
      Offset(center.dx - radius, center.dy),
      Offset(center.dx + radius, center.dy),
      crossPaint,
    );
    final dot = Offset(
      center.dx + spin.x * radius * 0.8,
      center.dy - spin.y * radius * 0.8,
    );
    canvas.drawCircle(dot, 6, Paint()..color = const Color(0xFFE53935));
    canvas.drawCircle(
      dot,
      6,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(covariant _SpinPainter old) => old.spin != spin;
}

/// Felt color of ball [n] (0 = cue ball white).
Color poolBallColor(int n) {
  switch (n) {
    case 0:
      return Colors.white;
    case 1:
    case 9:
      return const Color(0xFFFACC15);
    case 2:
    case 10:
      return const Color(0xFF2563EB);
    case 3:
    case 11:
      return const Color(0xFFDC2626);
    case 4:
    case 12:
      return const Color(0xFF7C3AED);
    case 5:
    case 13:
      return const Color(0xFFF97316);
    case 6:
    case 14:
      return const Color(0xFF16A34A);
    case 7:
    case 15:
      return const Color(0xFF7F1D1D);
    case 8:
      return const Color(0xFF111111);
    default:
      return Colors.grey;
  }
}

/// Draws the table, the balls, the aim guide and the cue stick. All
/// coordinates are table units mapped through [_toPx].
class _PoolTablePainter extends CustomPainter {
  _PoolTablePainter({
    required this.balls,
    required this.aimAngle,
    required this.power,
    required this.pulling,
    required this.guide,
    required this.showCueStick,
    required this.placeX,
    required this.placeY,
    required this.ballInHand,
  });

  final List<PoolBall> balls;
  final double aimAngle;
  final double power;
  final bool pulling;
  final PoolAimGuide? guide;
  final bool showCueStick;
  final double? placeX;
  final double? placeY;
  final bool ballInHand;

  double _scale(Size size) => math.min(
    size.width / _poolLogicalWidth,
    size.height / _poolLogicalHeight,
  );

  Offset _toPx(Size size, double x, double y) {
    final s = _scale(size);
    final ox = (size.width - _poolLogicalWidth * s) / 2;
    final oy = (size.height - _poolLogicalHeight * s) / 2;
    return Offset(ox + (x + _poolRail) * s, oy + (y + _poolRail) * s);
  }

  double _r(Size size) => poolBallRadius * _scale(size);

  @override
  void paint(Canvas canvas, Size size) {
    final s = _scale(size);
    final topLeft = _toPx(size, -_poolRail, -_poolRail);
    final tableRect = Rect.fromLTWH(
      topLeft.dx,
      topLeft.dy,
      _poolLogicalWidth * s,
      _poolLogicalHeight * s,
    );
    // Soft drop shadow: the table floats over the hall backdrop.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.translate(0, 2.2 * s),
        Radius.circular(14 * s),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    _drawRails(canvas, size, tableRect, s);
    final feltRect = Rect.fromLTWH(
      topLeft.dx + _poolRail * s,
      topLeft.dy + _poolRail * s,
      poolTableWidth * s,
      poolTableHeight * s,
    );
    _drawCushions(canvas, feltRect, s);
    _drawFelt(canvas, feltRect, s);
    // Head string + spots.
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = math.max(1, 0.35 * s);
    final hsTop = _toPx(size, poolHeadStringX, 0);
    final hsBottom = _toPx(size, poolHeadStringX, poolTableHeight);
    canvas.drawLine(hsTop, hsBottom, linePaint);
    final headSpot = _toPx(size, poolHeadStringX, poolTableHeight / 2);
    final footSpot = _toPx(size, poolFootSpotX, poolTableHeight / 2);
    final spotPaint = Paint()..color = Colors.white.withValues(alpha: 0.5);
    canvas.drawCircle(headSpot, 0.5 * s, spotPaint);
    canvas.drawCircle(footSpot, 0.5 * s, spotPaint);
    // Pockets: gold rim set into the rail + a deep hole.
    for (final p in poolPockets) {
      _drawPocket(canvas, size, p, s);
    }
    // Balls.
    for (final b in balls) {
      if (b.pocketed) continue;
      // A ball inside a pocket mouth (mid-playback) is already down.
      var hidden = false;
      for (final p in poolPockets) {
        final dx = b.x - p.x;
        final dy = b.y - p.y;
        if (dx * dx + dy * dy < p.radius * p.radius) {
          hidden = true;
          break;
        }
      }
      if (hidden) continue;
      if (b.x < -poolBallRadius ||
          b.x > poolTableWidth + poolBallRadius ||
          b.y < -poolBallRadius ||
          b.y > poolTableHeight + poolBallRadius) {
        continue; // Jumped off the table.
      }
      _drawBallShadow(canvas, size, b);
      _drawBall(canvas, size, b);
    }
    // Ball-in-hand placement preview.
    if (ballInHand && placeX != null && placeY != null) {
      final c = _toPx(size, placeX!, placeY!);
      canvas.drawCircle(
        c,
        _r(size),
        Paint()..color = Colors.white.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        c,
        _r(size),
        Paint()
          ..color = KivooTheme.goldCoin
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    // Aim guide + cue stick.
    final cue = _cueBall();
    if (cue != null && cue.onTable && guide != null) {
      _drawAimGuide(canvas, size, cue);
      if (showCueStick) _drawCueStick(canvas, size, cue);
    }
  }

  PoolBall? _cueBall() {
    for (final b in balls) {
      if (b.n == 0) return b;
    }
    return null;
  }

  /// Ornate rails: walnut gradient, gold outer trim + inner pinstripe,
  /// and the classic diamond sights (gold diamonds at the 1/8 points
  /// of each rail, like a real table).
  void _drawRails(Canvas canvas, Size size, Rect tableRect, double s) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(tableRect, Radius.circular(14 * s)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF6D4C41), Color(0xFF4E342E), Color(0xFF3E2723)],
          stops: [0.0, 0.55, 1.0],
        ).createShader(tableRect),
    );
    // Gold outer trim.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.deflate(0.35 * s),
        Radius.circular(13 * s),
      ),
      Paint()
        ..color = const Color(0xFFD4AF37).withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.45 * s),
    );
    // Gold pinstripe just outside the cushions.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        tableRect.deflate(2.0 * s),
        Radius.circular(11 * s),
      ),
      Paint()
        ..color = const Color(0xFFD4AF37).withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.3 * s),
    );
    // Diamond sights.
    final diamond = Paint()..color = const Color(0xFFD4AF37);
    final diamondEdge = Paint()
      ..color = Colors.black.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.5, 0.12 * s);
    void sight(double x, double y) {
      final c = _toPx(size, x, y);
      final r = 0.55 * s;
      final path = Path()
        ..moveTo(c.dx, c.dy - r)
        ..lineTo(c.dx + r, c.dy)
        ..lineTo(c.dx, c.dy + r)
        ..lineTo(c.dx - r, c.dy)
        ..close();
      canvas.drawPath(path, diamond);
      canvas.drawPath(path, diamondEdge);
    }

    for (final x in [12.5, 37.5, 62.5, 87.5]) {
      sight(x, -2);
      sight(x, 52);
    }
    for (final y in [12.5, 37.5]) {
      sight(-2, y);
      sight(102, y);
    }
  }

  /// Bevelled cushion band: light on the outer edge, dark toward the
  /// felt, with a highlight stroke — reads as a raised cushion.
  void _drawCushions(Canvas canvas, Rect feltRect, double s) {
    final cushionRect = feltRect.inflate(1.6 * s);
    canvas.drawRRect(
      RRect.fromRectAndRadius(cushionRect, Radius.circular(8 * s)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF43A047), Color(0xFF2E7D32), Color(0xFF1B5E20)],
          stops: [0.0, 0.5, 1.0],
        ).createShader(cushionRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(cushionRect, Radius.circular(8 * s)),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.35 * s),
    );
  }

  /// Felt: light pool-green centre, deep green edges, a hall-spotlight
  /// vignette, a faint diagonal sheen, and the shadow the cushions
  /// cast on the cloth.
  void _drawFelt(Canvas canvas, Rect feltRect, double s) {
    final feltRR =
        RRect.fromRectAndRadius(feltRect, Radius.circular(6 * s));
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.25),
          radius: 1.15,
          colors: [Color(0xFF3AA76A), Color(0xFF22804A), Color(0xFF166038)],
          stops: [0.0, 0.6, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.95,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: 0.22),
          ],
          stops: const [0.55, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      feltRR,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0x0FFFFFFF),
            Colors.transparent,
            Colors.transparent,
          ],
          stops: [0.0, 0.35, 1.0],
        ).createShader(feltRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        feltRect.deflate(0.3 * s),
        Radius.circular(6 * s),
      ),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.7 * s),
    );
  }

  /// A pocket: gold rim set into the rail, a deep near-black hole,
  /// and a faint glint on the rim.
  void _drawPocket(Canvas canvas, Size size, PoolPocket p, double s) {
    final c = _toPx(size, p.x, p.y);
    final r = p.radius * s;
    canvas.drawCircle(
      c,
      r + 0.22 * s,
      Paint()
        ..color = const Color(0xFFC9A227)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.45 * s),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(-0.2, -0.2),
          radius: 0.9,
          colors: [Color(0xFF000000), Color(0xFF1A0F0A)],
          stops: [0.0, 1.0],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r + 0.22 * s),
      math.pi * 0.9,
      math.pi * 0.5,
      false,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.25 * s),
    );
  }

  /// Soft contact shadow under a ball (light comes from the top-left),
  /// faked with two overlapping ovals — cheap, no blur pass.
  void _drawBallShadow(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.35, c.dy + r * 0.45),
        width: r * 1.9,
        height: r * 1.6,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(c.dx + r * 0.25, c.dy + r * 0.35),
        width: r * 1.4,
        height: r * 1.15,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.22),
    );
  }

  void _drawBall(Canvas canvas, Size size, PoolBall b) {
    final c = _toPx(size, b.x, b.y);
    final r = _r(size);
    final base = poolBallColor(b.n);
    final gloss = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: <Color>[
          Colors.white.withValues(alpha: 0.85),
          base,
          base.withValues(alpha: 0.75),
        ],
        stops: const [0.0, 0.25, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r, gloss);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.5, 0.08 * _scale(size)),
    );
    if (b.n != 0) {
      if (b.n >= 9) {
        // Stripe: white band across the middle.
        final band = Rect.fromLTWH(
          c.dx - r,
          c.dy - r * 0.45,
          2 * r,
          r * 0.9,
        );
        canvas.save();
        canvas.clipPath(
          Path()..addOval(Rect.fromCircle(center: c, radius: r)),
        );
        canvas.drawRect(band, Paint()..color = Colors.white);
        canvas.restore();
      }
      // Number in a white circle (on the band for stripes).
      final numR = r * 0.55;
      canvas.drawCircle(c, numR, Paint()..color = Colors.white);
      final tp = TextPainter(
        text: TextSpan(
          text: '${b.n}',
          style: TextStyle(
            color: Colors.black87,
            fontSize: numR * 1.15,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(
        canvas,
        Offset(c.dx - tp.width / 2, c.dy - tp.height / 2),
      );
    }
    // Specular highlight (top-left) and a shaded rim at the bottom,
    // so the ball reads as a sphere, not a flat disc.
    canvas.drawCircle(
      Offset(c.dx - r * 0.42, c.dy - r * 0.46),
      r * 0.22,
      Paint()..color = Colors.white.withValues(alpha: 0.75),
    );
    canvas.drawArc(
      Rect.fromCircle(center: c, radius: r * 0.92),
      math.pi * 0.2,
      math.pi * 0.6,
      false,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.18 * _scale(size)),
    );
  }

  void _drawAimGuide(Canvas canvas, Size size, PoolBall cue) {
    final g = guide!;
    final s = _scale(size);
    final cuePx = _toPx(size, cue.x, cue.y);
    final end = _toPx(size, g.wallX, g.wallY);
    // Start the line at the cue ball's edge, not its centre.
    var start = cuePx;
    final dir = end - cuePx;
    final len = dir.distance;
    if (len > 0) {
      start = cuePx + dir / len * (_r(size) + 0.3 * s);
    }
    // Glow pass, then a bright core line (like the real game's guide).
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..strokeWidth = math.max(2, 0.9 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      start,
      end,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.95)
        ..strokeWidth = math.max(1, 0.32 * s)
        ..strokeCap = StrokeCap.round,
    );
    if (g.hitBall != null) {
      // Ghost ball: translucent fill + bright ring + centre dot.
      final ghost = _toPx(size, g.ghostX, g.ghostY);
      canvas.drawCircle(
        ghost,
        _r(size),
        Paint()..color = Colors.white.withValues(alpha: 0.20),
      );
      canvas.drawCircle(
        ghost,
        _r(size),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.95)
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, 0.3 * s),
      );
      canvas.drawCircle(
        ghost,
        _r(size) * 0.18,
        Paint()..color = Colors.white.withValues(alpha: 0.9),
      );
      // Predicted direction of the contacted ball (line of centers).
      final hit = balls.firstWhere((b) => b.n == g.hitBall);
      final hitPx = _toPx(size, hit.x, hit.y);
      final ballEnd = Offset(
        hitPx.dx + g.ballDirX * 14 * s,
        hitPx.dy + g.ballDirY * 14 * s,
      );
      canvas.drawLine(
        hitPx,
        ballEnd,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.9)
          ..strokeWidth = math.max(1, 0.35 * s)
          ..strokeCap = StrokeCap.round,
      );
      // Cue-ball deflection (tangent).
      if (g.cueDirX != 0 || g.cueDirY != 0) {
        final cueEnd = Offset(
          ghost.dx + g.cueDirX * 9 * s,
          ghost.dy + g.cueDirY * 9 * s,
        );
        canvas.drawLine(
          ghost,
          cueEnd,
          Paint()
            ..color = Colors.yellowAccent.withValues(alpha: 0.95)
            ..strokeWidth = math.max(1, 0.3 * s)
            ..strokeCap = StrokeCap.round,
        );
      }
    }
  }

  void _drawCueStick(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // The stick sits behind the cue ball, pulled back with power.
    final pull = (2 + power * 10) * s;
    final stickLen = 52 * s;
    final cuePx = _toPx(size, cue.x, cue.y);
    // Tip point: just behind the cue ball (plus the pull-back gap).
    final tipPoint = cuePx - dir * (poolBallRadius * s + pull);
    final buttPoint = tipPoint - dir * stickLen;
    // Soft shadow under the stick.
    final shadowOffset = Offset(0.7 * s, 0.9 * s);
    canvas.drawLine(
      tipPoint + shadowOffset,
      buttPoint + shadowOffset,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.25)
        ..strokeWidth = math.max(2, 1.1 * s)
        ..strokeCap = StrokeCap.round,
    );
    // While pulling back, a faint gold glow under the stick.
    if (pulling) {
      canvas.drawLine(
        tipPoint,
        buttPoint,
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.30)
          ..strokeWidth = math.max(3, 2.0 * s)
          ..strokeCap = StrokeCap.round,
      );
    }
    // Segments from tip to butt: blue tip | white ferrule | maple
    // shaft (gradient) | dark wood butt. Widths taper toward the tip.
    final tipEnd = tipPoint - dir * 1.6 * s;
    final ferruleEnd = tipEnd - dir * 3.2 * s;
    final shaftEnd = ferruleEnd - dir * 30 * s;
    canvas.drawLine(
      tipPoint,
      tipEnd,
      Paint()
        ..color = const Color(0xFF1565C0)
        ..strokeWidth = math.max(2, 0.9 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      tipEnd,
      ferruleEnd,
      Paint()
        ..color = const Color(0xFFFAFAFA)
        ..strokeWidth = math.max(2, 0.85 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      ferruleEnd,
      shaftEnd,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFE9DCC3), Color(0xFFC9A97E)],
        ).createShader(Rect.fromPoints(ferruleEnd, shaftEnd))
        ..strokeWidth = math.max(2, 0.95 * s)
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      shaftEnd,
      buttPoint,
      Paint()
        ..color = const Color(0xFF5D4037)
        ..strokeWidth = math.max(2, 1.15 * s)
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _PoolTablePainter old) => true;
}
