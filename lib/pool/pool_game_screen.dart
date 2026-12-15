import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_theme.dart';
import '../../services/economy_service.dart';
import '../../services/pool_online.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_call_pocket.dart';
import 'pool_landscape.dart';
import 'pool_cheering.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_table_art.dart';
import 'pool_match_chat.dart';
import 'pool_online_chat.dart';
import 'pool_opponent_popup.dart';
import 'pool_options.dart';
import 'pool_rings.dart';
import 'pool_settings.dart';
import 'pool_streaks.dart';
import 'pool_table_view.dart';
import 'pool_vip.dart';
import 'pool_vip_online.dart';
import 'pool_widgets.dart';
import 'pool_win_overlay.dart';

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

  /// Cue actually in hand this match (visual on the table; the
  /// mid-match cue-change button can swap it). Loaded from the
  /// equipped cue at init.
  String _cueId = 'neon_shadow';

  /// Photo-like table base image (see [loadPoolTableImage]): loaded
  /// once here and handed to [PoolTablePainter]. Null while loading
  /// — the painter falls back to a painted beige base.
  ui.Image? _tableImage;

  /// Pocket the player called for this shot (index into [poolPockets]),
  /// or null when no call is owed / none made yet. Sent with the shot;
  /// the server does not adjudicate it yet (see [PoolOnline.shoot]).
  int? _calledPocket;

  /// In-match chat (online backend: phrases travel over the socket).
  /// Created in initState; null until the Firebase uid is known.
  OnlineChatBackend? _chatBackend;

  /// Match-end presentation: overlay vs winner screen + streak.
  bool _showWinnerScreen = false;
  int? _streak;

  /// True once the match-end hooks (streaks / VIP) have run for this
  /// game, so a second finished state can never double-bank them.
  bool _hooksRecorded = false;

  /// When the first state arrived, for the match duration label.
  DateTime? _matchStart;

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
      case 'wrong-pocket':
        return _tr(
          'الثمانية دخلت في الجيب الغلط — لازم الجيب اللي اتنده عليه',
          'الثمانية دخلت في الجيب الخطأ — يجب الجيب الذي تم النداء عليه',
          'The 8-ball dropped in the wrong pocket — it must go in the called pocket',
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

  /// Does the player owe a call-pocket before shooting? On the 8, and
  /// on every shot when the room plays the "Call Pocket on All Shots"
  /// event variant (the server sends `callPocketAllShots` in
  /// `poolState` and adjudicates it).
  bool get _callRequired {
    final st = _state;
    if (st == null || st.isFinished || !_myTurn) return false;
    if (st.phase == 'ball-in-hand' || st.phase == 'break') return false;
    return st.isOnEight(_me) || st.callPocketAllShots;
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
    // Matches are landscape (بالعرض): force landscape even when the
    // phone is held vertically. The pool orientation setting is
    // restored on dispose.
    _lockLandscape();
    loadPoolTableImage().then((img) {
      if (mounted && img != null) setState(() => _tableImage = img);
    });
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
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    _chatBackend = OnlineChatBackend(matchId: widget.roomCode, myUid: uid);
    PoolCueOwnership().equippedId().then((id) {
      if (mounted) setState(() => _cueId = id);
    });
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
  /// aim-guide switch composes with the Settings flags inside
  /// [PoolSettingsMatchConfig].
  Future<void> _reloadMatchSettings() async {
    final match = await PoolSettingsService().loadMatchConfig(offline: false);
    if (mounted) setState(() => _match = match);
  }

  void _onConnect(dynamic _) => _online?.sync();

  void _onState(PoolServerState state) {
    if (state.roomCode != widget.roomCode || !mounted) return;
    _matchStart ??= DateTime.now();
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
      _recordMatchHooks(won);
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

  /// Match-end hooks (streaks / VIP / rings / VIP server mirror).
  /// Runs once per game. Coins are unknown client-side here (the
  /// server / EconomyService banks the online payout), so VIP records
  /// the win/loss with 0 coins — the +20/+5 points still apply.
  /// Rings need a ranked venue: the server patch carries venueId on
  /// poolState ('' when the room has none) and recordMatch ignores
  /// unknown ids, so calling unconditionally is safe. Trophies /
  /// passed-friend checks are local-ladder values the online match
  /// does not move (see report).
  Future<void> _recordMatchHooks(bool won) async {
    if (_hooksRecorded) return;
    _hooksRecorded = true;
    try {
      await PoolStreaks.recordMatch(won: won);
      await PoolVip.recordMatch(won: won, coinsWon: 0);
      await PoolRings.recordMatch(
        won: won,
        venueId: _state?.venueId ?? '',
      );
      unawaited(PoolVipOnlineSync.sync());
      final streak = await PoolStreaks.currentStreak;
      if (!mounted) return;
      setState(() => _streak = streak);
      await PoolVip.checkLevelUp(context);
    } catch (_) {
      // Local hooks must never break the result screen.
    }
  }

  @override
  void dispose() {
    _restorePoolOrientation();
    _playTimer?.cancel();
    _chatBackend?.dispose();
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
      onChangeCue: _changeCue,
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
    setState(() => _busy = true);
    SoundManager.playClick();
    PoolHaptics.light();
    _online?.shoot(
      angle: _aimAngle,
      power: _power,
      spin: _spin,
      calledPocket: _calledPocket,
    );
    setState(() {
      _power = 0.5;
      _spin = const PoolSpin();
      _pulling = false;
      _calledPocket = null;
    });
  }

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

  /// In-match chat sheet (online backend: phrases go to the opponent).
  Future<void> _showChat() async {
    final backend = _chatBackend;
    if (backend == null) return;
    await showPoolChatSheet(
      context,
      backend: backend,
      language: widget.currentLanguage,
      myName: _playerName(_me),
      opponentName: _playerName(1 - _me),
      note: _tr(
        'الشات أونلاين — الرسايل بتوصل للخصم',
        'الشات أونلاين — الرسائل تصل للخصم',
        'Online chat — phrases go to your opponent',
      ),
    );
  }

  /// Cheer the opponent (online cheering service + local counters).
  Future<void> _cheer() async {
    await PoolCheering.cheer(matchId: _state?.gameId);
    if (!mounted) return;
    _toast(_tr('بعت تشجيع 👏', 'أرسلت تشجيعًا 👏', 'Cheer sent 👏'));
  }

  /// Mid-match cue change: equip + swap the in-hand cue at once.
  Future<void> _changeCue() async {
    if (_state?.isFinished == true) return;
    final picked = await showPoolCueChangeSheet(
      context,
      currentCueId: _cueId,
      language: widget.currentLanguage,
    );
    if (picked == null || !mounted || picked == _cueId) return;
    await PoolCueOwnership().equip(picked);
    if (!mounted) return;
    setState(() => _cueId = picked);
    _toast(
      _tr(
        'العصاية اتغيرت: ${poolCueById(picked).nameAr}',
        'تم تغيير العصا: ${poolCueById(picked).nameAr}',
        'Cue changed: ${poolCueById(picked).name}',
      ),
    );
  }

  /// Opponent profile popup (name + status; winnings / club / cue are
  /// unknown until stage 3 sends them, so they render as "—").
  Future<void> _showOpponentPopup() async {
    final st = _state;
    if (st == null) return;
    final oppSeat = _me == 0 ? 1 : 0;
    if (oppSeat < 0 || oppSeat >= st.players.length) return;
    final received = await PoolCheering.received;
    final sent = await PoolCheering.sent;
    if (!mounted) return;
    await showPoolOpponentPopup(
      context,
      profile: PoolOpponentProfile(
        name: _playerName(oppSeat),
        cheersReceived: received,
        cheersSent: sent,
        status: st.players[oppSeat].gone
            ? _tr('خرج من اللعبة', 'خرج من اللعبة', 'Left the game')
            : _tr('خصم أونلاين', 'خصم أونلاين', 'Online opponent'),
      ),
      language: widget.currentLanguage,
    );
  }

  /// Top-right round spin button: opens the full spin picker sheet.
  Future<void> _showSpinSheet() async {
    final canShoot =
        _myTurn && !_playingTrajectory && !_busy && _state?.phase != 'ball-in-hand';
    if (!canShoot) return;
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

  /// Balls the winner pocketed (their group, or all 1..15 on an open
  /// table), for the winner screen.
  int _ballsPottedByWinner(PoolServerState st) {
    final winner = st.winnerSeat;
    if (winner == null) return 0;
    final group = st.groupOf(winner);
    var count = 0;
    for (final b in st.balls) {
      if (b.n == 0 || b.n == 8 || !b.pocketed) continue;
      if (group == null || poolGroupOfBall(b.n) == group) count++;
    }
    return count;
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

  String _durationText(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    // The pool hall is always dark (like the real game), in both app
    // modes, so the chrome uses light text here regardless of theme.
    const textColor = Colors.white;
    final mutedColor = Colors.white.withValues(alpha: 0.65);
    final st = _state;
    // Landscape match layout: the table is height-bound on a wide
    // phone, so the vertical chrome is kept as slim as possible and
    // a vertical power bar moves to the side of the table (below)
    // instead of eating a ~130px strip under it.
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;
    final verticalPower =
        _match.powerBarOrientation == PoolPowerBarOrientation.vertical;
    final powerOnLeft =
        _match.powerBarLocation == PoolPowerBarLocation.left;
    final canShoot =
        _myTurn && !_playingTrajectory && !_busy && st?.phase != 'ball-in-hand';

    return PoolLandscape(isDark: true, language: widget.currentLanguage, child: Scaffold(
      backgroundColor: const Color(0xFF1E2B3C),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            // Hall wash: the video's dark navy room (#1E2B3C), so
            // the screen never reads as empty black space around
            // the table.
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color(0xFF27394F),
                Color(0xFF1E2B3C),
                Color(0xFF141F2E),
              ],
              stops: [0.0, 0.55, 1.0],
            ),
          ),
          child: Stack(
            children: [
              // Fine-aim vertical cue (left), drag changes _aimAngle.
              Positioned(
                left: 10,
                top: 140,
                bottom: 140,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_up_rounded,
                          color: Colors.white70),
                      onPressed: () =>
                          setState(() => _aimAngle -= 0.01),
                    ),
                    GestureDetector(
                      onVerticalDragUpdate: (d) => setState(
                          () => _aimAngle += d.delta.dy * 0.0008),
                      child: Container(
                        width: 46,
                        height: 230,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F2233)
                              .withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: RotatedBox(
                          quarterTurns: 1,
                          child: Image.asset('assets/pool/cue_sprite.png',
                              width: 220, height: 26, fit: BoxFit.contain),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.keyboard_arrow_down_rounded,
                          color: Colors.white70),
                      onPressed: () =>
                          setState(() => _aimAngle += 0.01),
                    ),
                  ],
                ),
              ),
              // Soft cool glow behind the table.
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(0, 0.05),
                        radius: 0.85,
                        colors: [
                          const Color(0xFF3D5A78).withValues(alpha: 0.35),
                          Colors.transparent,
                        ],
                        stops: const [0.0, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              // Vignette: soft dark corners, no flat black void.
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 1.05,
                        colors: [
                          Colors.transparent,
                          Colors.black.withValues(alpha: 0.42),
                        ],
                        stops: const [0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned.fill(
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
          : Stack(
              children: [
                Column(
                  children: [
                    _buildHallHeader(textColor, compact: isLandscape),
                    _buildPlayersRow(
                      st,
                      textColor,
                      mutedColor,
                      compact: isLandscape,
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: KivooSpacing.md,
                        vertical: isLandscape ? 2 : KivooSpacing.xs,
                      ),
                      child: Text(
                        _statusText(),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: mutedColor,
                          fontWeight: FontWeight.w700,
                          fontSize: isLandscape ? 12 : null,
                        ),
                      ),
                    ),
                    // Call-pocket banner: owed a call (tap a pocket on
                    // the table, or pick from the sheet).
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
                          // its place changes.
                          if (isLandscape && verticalPower && powerOnLeft) ...[
                            const SizedBox(width: 4),
                            LayoutBuilder(
                              builder: (context, sideBox) {
                                return _buildPowerSideColumn(
                                  canShoot: canShoot,
                                  barHeight: (sideBox.maxHeight - 48)
                                      .clamp(96.0, 170.0),
                                );
                              },
                            ),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) {
                                final w = box.maxWidth - 8;
                                final h = box.maxHeight - 4;
                                var width = w;
                                var height =
                                    width * poolViewHeight / poolViewWidth;
                                if (height > h) {
                                  height = h;
                                  width = height *
                                      poolViewWidth /
                                      poolViewHeight;
                                }
                                if (width < 150) width = 150;
                                if (height < 100) height = 100;
                                final size = Size(width, height);
                                final cue = _cueBall;
                                final guide = !_inputLocked &&
                                        cue != null &&
                                        cue.onTable &&
                                        st.phase != 'ball-in-hand' &&
                                        _match.guidelineEnabled(
                                          offline: false,
                                        )
                                    ? poolAimGuide(_balls, _aimAngle)
                                    : null;
                                return Center(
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
                                          painter: PoolTablePainter(
                                            balls: _balls,
                                            aimAngle: _aimAngle,
                                            power: _power,
                                            pulling: _pulling,
                                            guide: guide,
                                            showCueStick:
                                                !_inputLocked &&
                                                st.phase != 'ball-in-hand',
                                            placeX: _placeX,
                                            placeY: _placeY,
                                            ballInHand:
                                                st.phase ==
                                                        'ball-in-hand' &&
                                                    st.ballInHandSeat == _me,
                                            cue: poolCueById(_cueId),
                                            tableImage: _tableImage,
                                            showStickers:
                                                _match.tableStickers,
                                            // Called pocket glows green;
                                            // while a call is owed, every
                                            // pocket gets a gold hint ring.
                                            highlightPocket:
                                                _myTurn ? _calledPocket : null,
                                            showPocketHint: _myTurn &&
                                                poolShowPocketHint(
                                                  callRequired:
                                                      _callRequired,
                                                  calledPocket:
                                                      _calledPocket,
                                                ),
                                          ),
                                        ),
                                      ),
                                      // Top-right round spin button.
                                      if (_match.aimingWheel)
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: PoolSpinButton(
                                            spin: _spin,
                                            enabled: _myTurn &&
                                                !_playingTrajectory &&
                                                !_busy &&
                                                st.phase != 'ball-in-hand',
                                            onTap: _showSpinSheet,
                                          ),
                                        ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          // Side rail: each side's remaining balls.
                          PoolSideRail(
                            balls: _balls,
                            group0: st.groupOf(0),
                            group1: st.groupOf(1),
                            name0: _playerName(0),
                            name1: _playerName(1),
                            turnSeat: st.turn,
                            compact: isLandscape,
                          ),
                          if (isLandscape && verticalPower && !powerOnLeft) ...[
                            const SizedBox(width: 6),
                            LayoutBuilder(
                              builder: (context, sideBox) {
                                return _buildPowerSideColumn(
                                  canShoot: canShoot,
                                  barHeight: (sideBox.maxHeight - 48)
                                      .clamp(96.0, 170.0),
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
                      st,
                      textColor,
                      mutedColor,
                      landscapeSidePower: isLandscape && verticalPower,
                    ),
                    const SizedBox(height: KivooSpacing.sm),
                  ],
                ),
                // Match end: full-table overlay, then the winner screen.
                if (st.isFinished && !_showWinnerScreen)
                  PoolWinOverlay(
                    youWon: st.winnerSeat == _me,
                    winnerName: _playerName(st.winnerSeat ?? -1),
                    reasonLabel: _reasonLabel(st.resultReason),
                    language: widget.currentLanguage,
                    onRematch: () {
                      _toast(
                        _tr(
                          'ارجع للهب وابدأ ماتش جديد',
                          'ارجع للردهة وابدأ مباراة جديدة',
                          'Back to the hub to start a new match',
                        ),
                      );
                      _leave();
                    },
                    onViewResult: () =>
                        setState(() => _showWinnerScreen = true),
                    onExit: () => Navigator.of(context).maybePop(),
                    winStreak: _streak,
                    durationLabel: _matchStart == null
                        ? null
                        : _durationText(
                            DateTime.now().difference(_matchStart!),
                          ),
                    ballsPotted: _ballsPottedByWinner(st),
                  ),
                if (st.isFinished && _showWinnerScreen)
                  PoolWinnerScreen(
                    winnerName: _playerName(st.winnerSeat ?? -1),
                    loserName: _playerName(
                      (st.winnerSeat ?? 0) == 0 ? 1 : 0,
                    ),
                    youWon: st.winnerSeat == _me,
                    myName: _playerName(_me),
                    language: widget.currentLanguage,
                    onRematch: () {
                      _toast(
                        _tr(
                          'ارجع للهب وابدأ ماتش جديد',
                          'ارجع للردهة وابدأ مباراة جديدة',
                          'Back to the hub to start a new match',
                        ),
                      );
                      _leave();
                    },
                    onExit: () => Navigator.of(context).maybePop(),
                    opponentStatus: _tr(
                      'خصم أونلاين',
                      'خصم أونلاين',
                      'Online opponent',
                    ),
                    winStreak: _streak,
                    durationLabel: _matchStart == null
                        ? null
                        : _durationText(
                            DateTime.now().difference(_matchStart!),
                          ),
                    ballsPotted: _ballsPottedByWinner(st),
                    onBack: () =>
                        setState(() => _showWinnerScreen = false),
                  ),
              ],
            ),
              ),
            ],
          ),
        ),
      ),
    ));
  }

  /// Slim top bar: back (pop the screen, as the old AppBar did) +
  /// centered title + leave (quit the game with confirmation).
  /// [compact] (landscape) shrinks the buttons to 36px so the table
  /// keeps the height.
  Widget _buildHallHeader(Color textColor, {bool compact = false}) {
    final buttonStyle = compact
        ? IconButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(36, 36),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            iconSize: 20,
          )
        : null;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        KivooSpacing.xs,
        compact ? 0 : KivooSpacing.xs,
        KivooSpacing.xs,
        0,
      ),
      child: Row(
        children: [
          IconButton(
            style: buttonStyle,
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
          PopupMenuButton<String>(
            icon: const Icon(Icons.menu_rounded, color: Colors.white),
            onSelected: (v) {
              if (v == 'chat') _showChat();
              if (v == 'cheer') _cheer();
              if (v == 'cue') _changeCue();
              if (v == 'options') _showOptions();
            },
            itemBuilder: (_) => [
              if (_match.chatEnabled)
                PopupMenuItem(value: 'chat', child: Text(_tr('شات', 'شات', 'Chat'))),
              PopupMenuItem(value: 'cheer', child: Text(_tr('شجّع', 'شجّع', 'Cheer'))),
              PopupMenuItem(value: 'cue', child: Text(_tr('غيّر العصاية', 'غيّر العصا', 'Change cue'))),
              PopupMenuItem(value: 'options', child: Text(_tr('خيارات', 'خيارات', 'Options'))),
            ],
          ),
          IconButton(
            style: buttonStyle,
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
    Color mutedColor, {
    bool compact = false,
  }) {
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
      // Eight dark slots: the seat's group plus the 8. A slot stays
      // empty until its ball drops; only pocketed balls are shown.
      // Before groups are assigned, seat 0 previews solids and seat 1
      // stripes so an early pot still lands in a slot.
      final tray = <int>[
        if (group == 'stripes' || (group == null && seat == 1))
          ...[9, 10, 11, 12, 13, 14, 15]
        else
          ...[1, 2, 3, 4, 5, 6, 7],
        8,
      ];
      final card = Container(
            padding: EdgeInsets.symmetric(
              horizontal: KivooSpacing.sm,
              vertical: compact ? 6 : KivooSpacing.sm,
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
                      if (compact) ...[
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            for (final n in tray)
                              Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: PoolBallDot(
                                  number: n,
                                  size: 11,
                                  empty: !(st.ball(n)?.pocketed ?? false),
                                  ringGold: n == 8 && onEight,
                                ),
                              ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                onEight
                                    ? _tr(
                                        'على الثمانية! • فاضل 1',
                                        'على الثمانية! • بقي 1',
                                        'On the 8-ball! • 1 left',
                                      )
                                    : '${_groupLabel(group)} • ${_tr('فاضل $remaining', 'بقي $remaining', '$remaining left')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: mutedColor,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ] else ...[
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            for (final n in tray)
                              Padding(
                                padding: const EdgeInsets.only(right: 2),
                                child: PoolBallDot(
                                  number: n,
                                  size: 11,
                                  empty: !(st.ball(n)?.pocketed ?? false),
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
                    ],
                  ),
                ),
              ],
            ),
          );
      // The opponent's card opens their profile popup.
      return Expanded(
        child: Opacity(
          opacity: gone ? 0.55 : 1,
          child: seat != _me
              ? GestureDetector(onTap: _showOpponentPopup, child: card)
              : card,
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

  /// Vertical power bar on the side of the table (landscape only):
  /// label + bar + percentage in a slim column, so the bar stops
  /// eating a strip under the table. Same [PoolPowerBar], same
  /// behaviour — only its place changes.
  Widget _buildPowerSideColumn({
    required bool canShoot,
    required double barHeight,
  }) {
    return SizedBox(
      width: 56,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _tr('القوة', 'القوة', 'Power'),
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.65),
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 4),
          SizedBox(
            height: barHeight,
            child: PoolPowerBar(
              power: _power,
              enabled: canShoot,
              type: _match.powerBarType,
              vertical: true,
              onChanged: (v) => setState(() => _power = v),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${(_power * 100).round()}%',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlsRow(
    PoolServerState st,
    Color textColor,
    Color mutedColor, {
    bool landscapeSidePower = false,
  }) {
    final canShoot =
        _myTurn && !_playingTrajectory && !_busy && st.phase != 'ball-in-hand';
    // Landscape + vertical power: the bar already sits on the side
    // of the table, so the bottom bar holds only the Shoot button
    // (Tap to Shoot) — or nothing at all, so the table keeps the
    // height instead of a big empty strip.
    if (landscapeSidePower) {
      if (!_match.tapToShoot) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.only(top: KivooSpacing.xs),
        padding: const EdgeInsets.fromLTRB(
          KivooSpacing.md,
          KivooSpacing.xs,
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
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: _shootButton(canShoot),
          ),
        ),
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
        ],
      ),
    );
  }
}