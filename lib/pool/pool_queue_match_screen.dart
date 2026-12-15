import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../config/app_theme.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_call_pocket.dart';
import 'pool_cheering.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_leaderboard.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_match_chat.dart';
import 'pool_missions.dart';
import 'pool_online_chat.dart';
import 'pool_online_service.dart';
import 'pool_opponent_popup.dart';
import 'pool_options.dart';
import 'pool_pass.dart';
import 'pool_profile.dart';
import 'pool_rings.dart';
import 'pool_settings.dart';
import 'pool_streaks.dart';
import 'pool_table_view.dart';
import 'pool_vip.dart';
import 'pool_vip_online.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';
import 'pool_win_overlay.dart';

/// Online 1v1 queue match (audit item 1): the first consumer of
/// [PoolOnlineService.onShot] / [sendShot]. A human-vs-human 8-ball
/// match found by the venues queue (or a friends challenge) — the
/// table, gestures and shot flow are the same as the local screen
/// ([PoolLocalGameScreen]), but the physics run on the SHOOTER's
/// device and the result travels over the server's turn-checked relay.
///
/// HOW A SHOT TRAVELS
/// - The shooter simulates locally ([poolSimulate]), plays the
///   trajectory, and sends a [PoolShotPacket] with the shot inputs
///   (angle / power / spin) + the FINAL ball positions + the events
///   ('first-contact:N', 'potted:N', 'jumped:N', 'scratch', 'rail').
/// - The server relays the packet to the opponent (turn-checked) and
///   flips the turn. The receiver re-simulates the shot from the
///   packet's inputs for the trajectory playback, then snaps to the
///   packet's final positions and decides the outcome from the packet
///   data (authoritative over its own re-sim).
/// - [PoolShotPacket.spin] carries only one spin component, so the
///   shooter's Y spin rides as an extra `'spin-y:<value>'` event — the
///   server relays events verbatim, so the receiver can rebuild the
///   full [PoolSpin] for playback.
///
/// TURN RULE (server is the authority): a legal shot that pots one of
/// the shooter's own balls keeps the shooter at the table; any other
/// shot hands it over. The server sets the next turn from the packet's
/// `continues` flag and echoes it back on the relayed packet, so both
/// clients apply the server's ruling rather than their own reading.
/// Against a server that does not advertise `continuesOnPot` (old
/// builds that flip `turnUid` after every shot) this screen keeps
/// alternating turns, so a shot is never dropped by the turn check.
/// A foul still gives the other seat ball in hand.
///
/// CALL-POCKET (manifest §6): every packet carries `calledPocket`,
/// `pocketedIn` ({ballNumber: pocketIndex}, built from the sim's
/// `pocketed` + `pocketedPockets`, same order) and
/// `callPocketAllShots`. The server adjudicates per shot: a wrong-pocket
/// 8 ends the match (`pool:matchEnd`, reason 'wrong-pocket'); a variant
/// foul is stamped on the relayed packet's `foul` and applied here as
/// ball in hand. A missing call is never punished. The queue carries no
/// match settings, so this match plays 8-only call-pocket
/// (`_callPocketAllShots` is false).
///
/// MATCH END: the winner is decided locally from the shot outcome and
/// reported once via `pool:matchEnd`; the server's `pool:matchEnd`
/// (opponent disconnect, wrong-pocket 8, the other side's report) ends
/// the match the same way. Hooks (§4) run exactly once per match
/// ([_hooksRecorded]). The pot (2 x entry fee) is granted locally to
/// the winner through [PoolWalletService] — the pre-Blaze model: the
/// server is the record, the client is the granter. No entry fee is
/// deducted (nothing is, anywhere on this path yet); that gap is a
/// pre-Blaze known limit, not a silent rule.
///
/// DISCONNECT: the server ends the match the moment either player
/// disconnects (winner = the other player, reason 'opponent-left'), so
/// a dropped socket means this match is already over server-side: on
/// reconnect this screen ends locally as a loss with reason
/// 'disconnect'. The opponent-left end offers a vs-AI rematch
/// (labelled AI, never presented as human) or exit to the hub.
class PoolQueueMatchScreen extends StatefulWidget {
  const PoolQueueMatchScreen({
    super.key,
    required this.matchId,
    required this.opponent,
    required this.venueId,
    required this.venueName,
    required this.entryFee,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.mySeat = 0,
  });

  final String matchId;
  final PoolOnlinePlayer opponent;
  final String venueId;
  final String venueName;
  final int entryFee;
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// My seat in this match (from the `pool:matched` payload's
  /// `yourSeat`). Seat 0 breaks — the server's first turn is always
  /// players[0].
  final int mySeat;

  @override
  State<PoolQueueMatchScreen> createState() => _PoolQueueMatchScreenState();
}

class _PoolQueueMatchScreenState extends State<PoolQueueMatchScreen> {
  final _service = PoolOnlineService.instance;

  /// Match variation seed derived from the shared matchId: both
  /// players rack the identical jittered table and roll on the
  /// identical cloth with no server change, while every match
  /// breaks differently (see poolRackJitter).
  late final int _matchSeed = poolSeedFromString(widget.matchId);

  /// Balls on the table (ball-number order, cue first).
  List<PoolBall> _balls = poolRackedBalls();

  /// Assigned group per seat ('solids'/'stripes'), null = open table.
  final List<String?> _groups = <String?>[null, null];

  /// Whose turn it is: seat 0 breaks, then the turn strictly
  /// alternates after every shot (server rule — see class doc).
  int _turn = 0;

  /// True until the first shot of the game is taken.
  bool _isBreak = true;

  /// Aim angle (radians, table coordinates: +x right, +y down).
  double _aimAngle = 0;

  /// Settings that drive this match (sensitivity, tap-to-aim/shoot,
  /// aiming wheel, power-bar shape, guideline, stickers, cheering).
  /// Loaded once in initState and reloaded when the ⋮ sheet changes
  /// the aim guide. This screen is an ONLINE match.
  PoolSettingsMatchConfig _match = const PoolSettingsMatchConfig.defaults();

  /// Photo-like table base image (see [loadPoolTableImage]):
  /// loaded once here and handed to [PoolTablePainter]. Null
  /// while loading — the painter falls back to a painted beige base.
  ui.Image? _tableImage;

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
  /// decided from the exact pre-shot state when playback ends. For an
  /// incoming shot this is the SYNTHETIC sim built from the packet
  /// (authoritative); the trajectory comes from a local re-sim.
  PoolSimResult? _pendingSim;
  int _pendingSeat = 0;
  String? _pendingGroup;
  bool _pendingBreak = true;
  bool _pendingOnEight = false;

  /// The call + requirement captured when a shot resolved, so the
  /// outcome is decided from the exact pre-shot state when playback
  /// ends (the live [_calledPocket] is cleared at shoot time).
  int? _pendingCalledPocket;
  bool _pendingCallRequired = false;

  /// Foul stamped by the server on a relayed packet ('' = none).
  /// Applied on top of the local outcome — the server recomputes the
  /// call-pocket foul correctly, the local engine does not (known bug:
  /// `pool_engine.dart` captures `foul` before the non-8 wrong-pocket
  /// check, so it returns `foul: false` with
  /// `foulReason: 'wrong-pocket'`).
  String _pendingPacketFoul = '';

  /// The outcome of MY shot, decided at shoot time so the wire packet
  /// can carry `continues` (the server needs it to set the next turn
  /// before it relays). [PoolShotOutcome] is deterministic, so
  /// [_applyShotOutcome] reuses this instead of deciding twice.
  PoolShotOutcome? _pendingPreview;

  /// The turn the server ruled for the shot being played back, from
  /// the relayed packet (`continues`). Null for my own shot, where the
  /// local outcome stands.
  bool? _pendingServerContinues;

  /// True when the server honours "pot your own ball, shoot again" on
  /// this queue path (`continuesOnPot` on `pool:matched`). False
  /// against an old server that flips the turn after every shot — the
  /// screen then keeps alternating, so the server never drops a shot.
  bool _serverContinuesOnPot = false;

  /// Whether the pending shot used spin (for [PoolMissionsService.recordPot]).
  bool _pendingUsedSpin = false;

  /// Pocket the opponent called on the shot being played back (green
  /// highlight while it plays). Null for my own shots (mine uses
  /// [_calledPocket] until shoot time, then [_pendingCalledPocket]).
  int? _incomingCalledPocket;

  /// A shot / match-end that arrived while a trajectory was still
  /// playing: applied after the current playback finishes.
  PoolShotPacket? _queuedShot;
  Map<String, dynamic>? _queuedMatchEnd;

  /// Game over + the banked result and XP gain.
  bool _gameOver = false;
  PoolMatchResult? _result;
  PoolXpGain? _xpGain;

  /// True when the match ended because the opponent left (server
  /// 'opponent-left') or my connection dropped ('disconnect'): the
  /// result screen offers a vs-AI rematch instead of a re-queue.
  bool _opponentGone = false;

  /// Match-end presentation: overlay vs winner screen, streak and the
  /// trophies total after the match.
  bool _showWinnerScreen = false;
  int? _streak;
  int? _trophiesAfter;
  int? _prizeCoins;

  /// True once the match-end hooks (streaks / VIP / missions / rings)
  /// have run for this game, so a second end path can never
  /// double-bank them.
  bool _hooksRecorded = false;

  /// True once this client has reported the match end to the server
  /// (`pool:matchEnd`), so a local outcome and a forfeit can never
  /// report twice.
  bool _matchEndReported = false;

  /// Balls potted per seat (non-8), for the result screen + missions.
  final List<int> _potted = <int>[0, 0];

  /// Venue id for the rings hook: from the constructor, updated from
  /// a `pool:matchEnd` payload when the server sends one.
  late String _venueId;

  /// Cue actually in hand this match: the equipped cue, loaded in
  /// initState; the mid-match cue-change button can swap it.
  String _cueId = 'maple';

  /// My real profile level for the name-bar star. Null until it loads:
  /// the star shows a dash rather than a made-up level.
  int? _myLevel;

  /// Initial side spin of the shot being played back, handed to the
  /// display cue ball so the 3D ball visibly rotates about the
  /// vertical axis while it travels (trajectory frames carry only
  /// positions, so the spin would otherwise be lost in playback).
  double _playbackCueWz = 0;

  /// Pocket the player called for this shot (index into [poolPockets]),
  /// or null when no call is owed / none made yet.
  int? _calledPocket;

  /// The queue carries no match settings, so this match plays 8-only
  /// call-pocket (see class doc). Sent with every shot.
  static const bool _callPocketAllShots = false;

  /// In-match chat (online backend: phrases go to the opponent).
  late final OnlineChatBackend _chatBackend;

  /// Opponent-turn stall detection: if the opponent does not shoot
  /// for [_stallAfter], offer to keep waiting or leave (forfeit).
  Timer? _stallTimer;
  bool _stallNoticed = false;
  static const _stallAfter = Duration(seconds: 75);

  /// Socket-drop detection: the server ends the match the moment a
  /// player disconnects, so a reconnect means this match is over.
  bool _connectionLost = false;
  bool _everConnected = false;

  late DateTime _startTime;

  StreamSubscription<PoolShotPacket>? _shotSub;
  StreamSubscription<Map<String, dynamic>>? _matchEndSub;
  StreamSubscription<Map<String, dynamic>>? _cheerSub;

  int get _mySeat => widget.mySeat;
  int get _oppSeat => 1 - _mySeat;
  bool get _myTurn => !_gameOver && _turn == _mySeat;
  int get _pot => widget.entryFee * 2;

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
      case 'forfeit':
        return _tr(
          'انسحبت من الجيم — الخصم كسب',
          'انسحبت من الجيم — الخصم كسب',
          'You forfeited — the opponent takes the game',
        );
      case 'opponent-left':
        return _tr(
          'الخصم خرج من الجيم — كسبت!',
          'الخصم خرج من الجيم — فزت!',
          'Your opponent left the game — you win!',
        );
      case 'disconnect':
        return _tr(
          'الاتصال اتقطع — السيرفر حسب الجيم للخصم',
          'انقطع الاتصال — احتسب الخادم الجيم للخصم',
          'Connection lost — the server awarded the match to your opponent',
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
      _ballInHandSeat == null &&
      _myTurn;

  bool get _onEight =>
      poolIsOnEight(group: _groups[_turn], balls: _balls);

  /// Is [seat] required to call a pocket before shooting? On the 8, or
  /// on every shot under the "Call Pocket on All Shots" variant. The
  /// break is exempt. The queue match plays 8-only
  /// ([_callPocketAllShots] is false).
  bool _callRequiredForSeat(int seat) =>
      !_isBreak &&
      (poolIsOnEight(group: _groups[seat], balls: _balls) ||
          _callPocketAllShots);

  /// Does the player owe a call right now (their turn, able to shoot)?
  bool get _callRequired =>
      !_gameOver &&
      !_playingTrajectory &&
      _ballInHandSeat == null &&
      _myTurn &&
      _callRequiredForSeat(_mySeat);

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
    _balls = poolRackedBalls(seed: _matchSeed);
    _venueId = widget.venueId;
    _chatBackend = OnlineChatBackend(
      matchId: widget.matchId,
      myUid: widget.myUid,
    );
    _everConnected = _service.isOnline;
    _serverContinuesOnPot = _service.serverContinuesOnPot;
    SoundManager.stopMusic();
    _reloadMatchSettings();
    _loadCue();
    _service.ensureListening();
    _shotSub = _service.onShot.listen(_onShot);
    _matchEndSub = _service.onMatchEnd.listen(_onMatchEnd);
    _cheerSub = _service.onCheer.listen(_onCheer);
    SocketService.maybeSocket?.on('disconnect', _onSocketDisconnect);
    SocketService.maybeSocket?.on('connect', _onSocketConnect);
    _restartStallTimer();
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
  /// in Offline Mode" flag inside [PoolSettingsMatchConfig]. This
  /// screen is ONLINE, so the offline flag does not apply here.
  Future<void> _reloadMatchSettings() async {
    final match = await PoolSettingsService().loadMatchConfig(offline: false);
    if (mounted) setState(() => _match = match);
  }

  Future<void> _loadCue() async {
    try {
      final profile = PoolProfileService();
      final cueId = await profile.selectedCueId();
      final level = await profile.level();
      if (mounted) {
        setState(() {
          _cueId = cueId;
          _myLevel = level;
        });
      }
    } catch (_) {
      // Starter cue stays; the level star keeps its dash.
    }
  }

  @override
  void dispose() {
    _restorePoolOrientation();
    _playTimer?.cancel();
    _stallTimer?.cancel();
    _shotSub?.cancel();
    _matchEndSub?.cancel();
    _cheerSub?.cancel();
    _chatBackend.dispose();
    SocketService.maybeSocket?.off('disconnect', _onSocketDisconnect);
    SocketService.maybeSocket?.off('connect', _onSocketConnect);
    super.dispose();
  }

  // ------------------------------------------------------------------
  // Shooting: my shot is simulated here, played back, and sent.
  // ------------------------------------------------------------------

  void _shoot() {
    if (!_canShoot) return;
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
    if (!_service.isOnline) {
      _toast(
        _tr(
          'النت اتقطع — الضربة مش هتتبعت لحد ما الاتصال يرجع',
          'انقطع الاتصال — لن تُرسل الضربة حتى يعود الاتصال',
          'You are offline — the shot will not send until you reconnect',
        ),
      );
      return;
    }
    // The equipped cue's stats are real — Force scales the shot power,
    // Spin scales the cue-ball spin.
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
    _pendingCallRequired = _callRequiredForSeat(shooterSeat) &&
        calledPocket != null;
    _pendingPacketFoul = '';
    _pendingServerContinues = null;
    // Decide my own shot now: the packet has to carry `continues` so
    // the server can hand the next turn to the right player before it
    // relays. Same inputs as _applyShotOutcome, so the two agree.
    _pendingPreview = poolAnalyzeShot(
      shooterSeat: shooterSeat,
      shooterGroup: shooterGroup,
      isBreak: isBreak,
      shooterOnEight: onEight,
      sim: sim,
      calledPocket: calledPocket,
      callPocketRequired: _pendingCallRequired,
    );
    _pendingUsedSpin = spin.x != 0 || spin.y != 0;
    _incomingCalledPocket = null;
    SoundManager.playClick();
    PoolHaptics.light();
    setState(() {
      _pulling = false;
      _power = 0.5;
      _spin = const PoolSpin();
      _calledPocket = null;
    });
    _sendShot(sim, angle: angle, power: power, spin: spin);
    _startPlayback(sim.trajectory);
  }

  /// Build the wire packet from the local sim and send it. `pocketedIn`
  /// maps each pocketed ball to the pocket it dropped into, built from
  /// the sim's `pocketed` + `pocketedPockets` in the same order.
  /// `spin` is one double on the wire, so the Y spin rides as a
  /// `'spin-y:<value>'` event (relayed verbatim).
  void _sendShot(
    PoolSimResult sim, {
    required double angle,
    required double power,
    required PoolSpin spin,
  }) {
    final pocketedIn = <int, int>{};
    for (var i = 0; i < sim.pocketed.length; i++) {
      final pocket = i < sim.pocketedPockets.length
          ? sim.pocketedPockets[i]
          : -1;
      if (pocket >= 0) pocketedIn[sim.pocketed[i]] = pocket;
    }
    final events = <String>[
      if (sim.firstContact != null)
        'first-contact:${sim.firstContact}'
      else
        'no-contact',
      for (final n in sim.pocketed) 'potted:$n',
      for (final n in sim.jumped) 'jumped:$n',
      if (sim.cuePocketed) 'scratch',
      if (sim.railAfterContact) 'rail',
      if (spin.y != 0) 'spin-y:${spin.y}',
    ];
    _service.sendShot(
      PoolShotPacket(
        matchId: widget.matchId,
        fromUid: widget.myUid,
        angle: angle,
        power: power,
        spin: spin.x,
        ballPositions: sim.balls
            .map(
              (b) => <String, dynamic>{
                'id': b.n,
                'x': b.x,
                'y': b.y,
                'potted': b.pocketed,
              },
            )
            .toList(),
        events: events,
        calledPocket: _pendingCalledPocket,
        pocketedIn: pocketedIn,
        callPocketAllShots: _callPocketAllShots,
        continues: (_pendingPreview?.shooterContinues ?? false) &&
            _serverContinuesOnPot,
      ),
    );
  }

  // ------------------------------------------------------------------
  // Incoming shots: relayed by the server, turn-checked.
  // ------------------------------------------------------------------

  void _onShot(PoolShotPacket packet) {
    if (packet.matchId != widget.matchId) return;
    if (packet.fromUid == widget.myUid) return;
    if (_gameOver) return;
    if (_playingTrajectory) {
      // A shot that lands mid-playback waits its turn — applying it
      // now would overwrite the balls mid-flight.
      _queuedShot = packet;
      return;
    }
    _applyIncomingShot(packet);
  }

  void _applyIncomingShot(PoolShotPacket packet) {
    // Final ball states, from the packet (authoritative). A ball whose
    // final position lies outside the playfield jumped off the table.
    final balls = _balls.map((b) => b.clone()).toList();
    for (final entry in packet.ballPositions) {
      final id = (entry['id'] as num?)?.toInt();
      if (id == null) continue;
      for (final b in balls) {
        if (b.n != id) continue;
        b.x = (entry['x'] as num?)?.toDouble() ?? b.x;
        b.y = (entry['y'] as num?)?.toDouble() ?? b.y;
        b.pocketed = entry['potted'] == true;
        b.offTable =
            !b.pocketed &&
            (b.x < -poolBallRadius ||
                b.x > poolTableWidth + poolBallRadius ||
                b.y < -poolBallRadius ||
                b.y > poolTableHeight + poolBallRadius);
        b.vx = 0;
        b.vy = 0;
        b.wx = 0;
        b.wy = 0;
        b.wz = 0;
      }
    }
    // Outcome inputs, parsed from the packet's events (same order the
    // shooter sent them).
    final pocketed = <int>[];
    final jumped = <int>[];
    int? firstContact;
    var rail = false;
    var spinY = 0.0;
    for (final e in packet.events) {
      if (e.startsWith('potted:')) {
        final n = int.tryParse(e.substring('potted:'.length));
        if (n != null) pocketed.add(n);
      } else if (e.startsWith('first-contact:')) {
        firstContact = int.tryParse(e.substring('first-contact:'.length));
      } else if (e.startsWith('jumped:')) {
        final n = int.tryParse(e.substring('jumped:'.length));
        if (n != null) jumped.add(n);
      } else if (e == 'rail') {
        rail = true;
      } else if (e.startsWith('spin-y:')) {
        spinY = double.tryParse(e.substring('spin-y:'.length)) ?? 0.0;
      }
    }
    final pocketedPockets = <int>[
      for (final n in pocketed) packet.pocketedIn[n] ?? -1,
    ];
    final shooterSeat = _oppSeat;
    final shooterGroup = _groups[shooterSeat];
    final isBreak = _isBreak;
    final onEight = poolIsOnEight(group: shooterGroup, balls: _balls);
    // Call-pocket adjudication needs a call AND a known 8 pocket. A
    // missing call (or a missing 8 pocket) is never punished — the
    // server's rule, applied here too.
    final eightKnown =
        !pocketed.contains(8) || packet.pocketedIn.containsKey(8);
    _pendingSim = PoolSimResult(
      balls: balls,
      firstContact: firstContact,
      pocketed: pocketed,
      jumped: jumped,
      railAfterContact: rail,
      simSeconds: 0,
      trajectory: const [],
      pocketedPockets: pocketedPockets,
    );
    _pendingSeat = shooterSeat;
    _pendingGroup = shooterGroup;
    _pendingBreak = isBreak;
    _pendingOnEight = onEight;
    _pendingCalledPocket = packet.calledPocket;
    _pendingCallRequired =
        _callRequiredForSeat(shooterSeat) &&
        packet.calledPocket != null &&
        eightKnown;
    _pendingPacketFoul = packet.foul;
    _pendingServerContinues = packet.continues;
    _pendingPreview = null;
    _pendingUsedSpin = false;
    _incomingCalledPocket = packet.calledPocket;
    // Playback: re-simulate the shot locally from the packet's inputs
    // so the balls move like a real shot; the end state snaps to the
    // packet's positions when playback finishes.
    final reSim = poolSimulate(
      _balls,
      angle: packet.angle,
      power: packet.power,
      spin: PoolSpin(x: packet.spin, y: spinY),
      variationSeed: _matchSeed,
    );
    _playbackCueWz =
        -5 * packet.spin * poolSpinMaxOffset *
            poolCueSpeedForPower(packet.power) /
            (2 * poolBallRadius);
    _startPlayback(reSim.trajectory);
  }

  // ------------------------------------------------------------------
  // Trajectory playback (shared by my shots and incoming shots).
  // ------------------------------------------------------------------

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
      // A ball pocketed in the final state is already down (the
      // painter hides balls inside a pocket anyway).
      final wasPocketed =
          n < finalBalls.length ? finalBalls[n].pocketed : false;
      balls.add(
        PoolBall(
          n: n,
          x: x0 + (x1 - x0) * f,
          y: y0 + (y1 - y0) * f,
          // Frame-delta velocity (30 fps trajectory) and the cue
          // ball's side spin, so the 3D orientation rolls and spins
          // from the same motion the player sees.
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
    setState(() {
      _balls = sim.balls;
      _isBreak = false;
      _incomingCalledPocket = null;
    });
    _applyShotOutcome(sim);
    if (_gameOver) return;
    // A shot / match-end that arrived mid-playback is applied now.
    final queuedShot = _queuedShot;
    _queuedShot = null;
    if (queuedShot != null) {
      _applyIncomingShot(queuedShot);
      return;
    }
    final queuedEnd = _queuedMatchEnd;
    _queuedMatchEnd = null;
    if (queuedEnd != null) _endFromServer(queuedEnd);
  }

  /// Decide one resolved shot from its sim: groups, pots, fouls, turn.
  /// A foul gives the other seat ball in hand. A legal shot that potted
  /// one of the shooter's own balls keeps the shooter at the table —
  /// but only when the server honours that rule (see
  /// [_serverContinuesOnPot]): the server's turn check drops a shot
  /// from the player whose turn it is not, so the client must never
  /// hold the turn the server has already given away.
  void _applyShotOutcome(PoolSimResult sim) {
    final outcome = _pendingPreview ??
        poolAnalyzeShot(
          shooterSeat: _pendingSeat,
          shooterGroup: _pendingGroup,
          isBreak: _pendingBreak,
          shooterOnEight: _pendingOnEight,
          sim: sim,
          calledPocket: _pendingCalledPocket,
          callPocketRequired: _pendingCallRequired,
        );
    _pendingPreview = null;
    // Foul override: the local engine can return foul:false with a
    // foulReason (known bug), and the server stamps the variant foul
    // on the relayed packet — either one means a foul happened.
    final foul =
        outcome.foul ||
        outcome.foulReason != null ||
        _pendingPacketFoul.isNotEmpty;
    final foulReason =
        outcome.foulReason ??
        (_pendingPacketFoul.isEmpty ? null : _pendingPacketFoul);
    final seat = _pendingSeat;
    if (outcome.assignedGroup != null) {
      // BOTH seats: the shooter takes the group they potted, the
      // opponent takes the other one. Storing only the shooter's group
      // leaves the opponent on an open table, where they may legally
      // hit any ball and can be assigned the shooter's own group.
      _groups[seat] = outcome.assignedGroup;
      _groups[1 - seat] = outcome.opponentGroup;
    }
    _potted[seat] += outcome.pocketed.where((n) => n != 8).length;
    // Mission pots: only MY pots count, one recordPot per ball potted,
    // with the spin that shot actually used. (PoolProgress is NOT used
    // here — it would double-pay on top of the server-banked payout.)
    if (seat == _mySeat) {
      for (final n in outcome.pocketed) {
        if (n != 8) {
          PoolMissionsService.recordPot(usedSpin: _pendingUsedSpin);
        }
      }
      if (outcome.pocketed.isNotEmpty) PoolHaptics.medium();
    }
    if (outcome.gameOver) {
      _endGame(
        winnerSeat: outcome.shooterWins ? seat : 1 - seat,
        reason: outcome.endReason ?? 'eight',
      );
      return;
    }
    if (foul) {
      _toast(_foulLabel(foulReason ?? ''));
      setState(() {
        _turn = 1 - seat;
        _ballInHandSeat = 1 - seat;
      });
      _restartStallTimer();
      return;
    }
    // Shoot again only when the server plays the real 8-ball turn rule.
    // On a relayed shot the server's own ruling wins over the local
    // reading, so both clients always match its turn check.
    final keepsTurn = _serverContinuesOnPot &&
        (_pendingServerContinues ?? outcome.shooterContinues);
    setState(() => _turn = keepsTurn ? seat : 1 - seat);
    _restartStallTimer();
  }

  // ------------------------------------------------------------------
  // Match end: local outcomes, server matchEnd, forfeit, disconnect.
  // ------------------------------------------------------------------

  /// End the match. [reportToServer] is true when the end was decided
  /// here (a shot outcome or a forfeit) — the server still has to tell
  /// the opponent. False when the server already ended it
  /// (`pool:matchEnd`) or already knows (my disconnect).
  Future<void> _endGame({
    required int winnerSeat,
    required String reason,
    bool reportToServer = true,
  }) async {
    if (_gameOver) return;
    _stopPlayback();
    _stallTimer?.cancel();
    final won = winnerSeat == _mySeat;
    final duration = DateTime.now().difference(_startTime);
    final potOrZero = won ? _pot : 0;
    SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
    setState(() {
      _gameOver = true;
      _result = PoolMatchResult(
        winnerSeat: winnerSeat,
        reason: reason,
        ballsPottedByWinner: winnerSeat >= 0 ? _potted[winnerSeat] : 0,
        duration: duration,
        xpEarned: 0,
      );
      _opponentGone = reason == 'opponent-left' || reason == 'disconnect';
      _prizeCoins = won ? _pot : null;
    });
    if (reportToServer && !_matchEndReported) {
      _matchEndReported = true;
      _service.reportMatchEnd(
        matchId: widget.matchId,
        winnerUid: won ? widget.myUid : widget.opponent.uid,
        reason: reason,
      );
    }
    // Match-end hooks (manifest §4) — exactly once per finished match.
    // NOT PoolProgress.recordMatchEnd: it grants local coins/trophies/
    // pass points/stats that would double-pay on top of the
    // server-banked online payout. Each piece below is the one
    // non-duplicating equivalent.
    if (_hooksRecorded) return;
    _hooksRecorded = true;
    try {
      // The pot: winner takes 2 x entry fee (pre-Blaze client granter).
      if (won && _pot > 0) {
        await PoolWalletService().addCoins(_pot);
      }
      // XP + games/wins: PoolMatchResult.youWon means winnerSeat == 0,
      // but seat 0 is not always me here — pass a remapped result
      // (me = seat 0) so a win from seat 1 still banks win XP/wins.
      // The displayed [_result] keeps the real seats.
      final gain = await PoolProfileService().recordMatch(
        PoolMatchResult(
          winnerSeat: winnerSeat == -1 ? -1 : (won ? 0 : 1),
          reason: reason,
          ballsPottedByWinner: winnerSeat >= 0 ? _potted[winnerSeat] : 0,
          duration: duration,
          xpEarned: 0,
        ),
      );
      await PoolProfileService().recordMatchStats(
        won: won,
        coinsEarned: potOrZero,
        ballsPotted: _potted[_mySeat],
      );
      final trophiesAfter =
          await PoolLeaderboardService().applyMatchResult(won);
      await PoolPassService().addPoints(won ? 20 : 5);
      await PoolStreaks.recordMatch(won: won);
      await PoolVip.recordMatch(won: won, coinsWon: potOrZero);
      final streak = await PoolStreaks.currentStreak;
      if (!mounted) return;
      setState(() {
        _xpGain = gain;
        _trophiesAfter = trophiesAfter;
        _streak = streak;
        _result = PoolMatchResult(
          winnerSeat: winnerSeat,
          reason: reason,
          ballsPottedByWinner: winnerSeat >= 0 ? _potted[winnerSeat] : 0,
          duration: duration,
          xpEarned: gain.gained,
        );
      });
      await PoolVip.checkLevelUp(context);
      await PoolVipOnlineSync.sync();
      PoolMissionsService.recordMatchEnd(
        won: won,
        ballsPotted: _potted[_mySeat],
        entryFee: widget.entryFee,
      );
      await PoolRings.recordMatch(won: won, venueId: _venueId);
    } catch (_) {
      // Local hooks must never break the result screen.
    }
  }

  /// A `pool:matchEnd` payload from the server (opponent disconnect,
  /// wrong-pocket 8, the other side's report). The server is the
  /// authority here — no re-report.
  void _onMatchEnd(Map<String, dynamic> payload) {
    if (payload['matchId']?.toString() != widget.matchId) return;
    if (_gameOver) return;
    if (_playingTrajectory) {
      _queuedMatchEnd = payload;
      return;
    }
    _endFromServer(payload);
  }

  void _endFromServer(Map<String, dynamic> payload) {
    final venue = payload['venueId']?.toString();
    if (venue != null && venue.isNotEmpty) _venueId = venue;
    final winnerUid = payload['winnerUid']?.toString() ?? '';
    final reason = payload['reason']?.toString() ?? 'finished';
    final winnerSeat = winnerUid.isEmpty
        ? -1
        : winnerUid == widget.myUid
            ? _mySeat
            : _oppSeat;
    _endGame(
      winnerSeat: winnerSeat,
      reason: reason,
      reportToServer: false,
    );
  }

  void _onCheer(Map<String, dynamic> event) {
    if (event['matchId']?.toString() != widget.matchId) return;
    if (event['fromUid']?.toString() == widget.myUid) return;
    if (_gameOver) return;
    // A cheer that lands on me: bump the local mirror + say so.
    PoolCheering.recordIncomingCheer();
    _toast(
      _tr(
        'الخصم شجّعك 👏',
        'الخصم شجّعك 👏',
        'Your opponent cheered you 👏',
      ),
    );
  }

  void _onSocketDisconnect(dynamic _) {
    if (!_everConnected || _gameOver || _connectionLost) return;
    _connectionLost = true;
    _toast(
      _tr(
        'الاتصال اتقطع — لو مرجعش، السيرفر هيحسب الجيم للخصم',
        'انقطع الاتصال — إذا لم يعد، سيحتسب الخادم الجيم للخصم',
        'Connection lost — if it does not come back, the server awards the match to your opponent',
      ),
    );
  }

  void _onSocketConnect(dynamic _) {
    if (!_connectionLost || _gameOver) return;
    // The server ends the match the moment a player disconnects, so by
    // the time we are back this match is already over: the opponent won.
    _endGame(
      winnerSeat: _oppSeat,
      reason: 'disconnect',
      reportToServer: false,
    );
  }

  /// Restart the opponent-stall timer: it only runs on the opponent's
  /// turn, while the match is live.
  void _restartStallTimer() {
    _stallTimer?.cancel();
    _stallTimer = null;
    _stallNoticed = false;
    if (_gameOver || _turn != _oppSeat) return;
    _stallTimer = Timer(_stallAfter, _onOpponentStall);
  }

  Future<void> _onOpponentStall() async {
    if (!mounted || _gameOver || _turn != _oppSeat) return;
    if (_stallNoticed) return;
    _stallNoticed = true;
    _toast(
      _tr(
        'الخصم بقاله شوية ملعبش — ممكن يكون خرج. استنى ولا تنسحب؟',
        'الخصم لم يلعب منذ فترة — قد يكون قد خرج. تنتظر أم تنسحب؟',
        'Your opponent has not played for a while — they may have left. Keep waiting, or leave?',
      ),
    );
    final leave = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('الخصم مش بيلعب', 'الخصم لا يلعب', 'Opponent is not playing'),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          _tr(
            'بقاله 75 ثانية من غير ضربة. لو خرج فعلًا السيرفر هيخلّص الجيم لوحده؛ لو انسحبت دلوقتي الجيم هيتحسب خسارة ليك.',
            'مرت 75 ثانية دون ضربة. إذا خرج فعلًا سينهي الخادم الجيم بنفسه؛ أما إذا انسحبت الآن فسيُحتسب الجيم خسارة لك.',
            'No shot for 75 seconds. If they really left, the server ends the match on its own; if you leave now, the match counts as a loss for you.',
          ),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('استنى', 'انتظر', 'Keep waiting')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_tr('انسحب', 'انسحب', 'Leave')),
          ),
        ],
      ),
    );
    if (leave == true && mounted && !_gameOver) {
      await _forfeit();
    } else if (mounted && !_gameOver) {
      // Keep waiting: watch for another stall window.
      _stallNoticed = false;
      _restartStallTimer();
    }
  }

  // ------------------------------------------------------------------
  // Gestures (mirror the local screen).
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
    if (_gameOver || _playingTrajectory) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (_ballInHandSeat == _mySeat) {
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
    if (!_myTurn) return;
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
    if (_gameOver || _playingTrajectory) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    if (_ballInHandSeat == _mySeat) {
      if (poolPlacementValid(_balls, tx, ty)) {
        setState(() {
          _placeX = tx;
          _placeY = ty;
        });
      }
      return;
    }
    if (!_myTurn) return;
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
    if (!_match.tapToAim || _gameOver || _playingTrajectory) return;
    if (_ballInHandSeat != null) return;
    if (!_myTurn) return;
    final cue = _cueBall;
    if (cue == null || !cue.onTable) return;
    final (tx, ty) = _toTable(d.localPosition, size);
    setState(() => _aimAngle = math.atan2(ty - cue.y, tx - cue.x));
  }

  void _onPanEnd(DragEndDetails d) {
    if (_gameOver || _playingTrajectory) return;
    if (_ballInHandSeat == _mySeat) {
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
    await showPoolChatSheet(
      context,
      backend: _chatBackend,
      language: widget.currentLanguage,
      myName: widget.myName,
      opponentName: widget.opponent.name,
      note: _tr(
        'الشات أونلاين — الرسايل بتوصل للخصم',
        'الشات أونلاين — الرسائل تصل للخصم',
        'Online chat — phrases go to your opponent',
      ),
    );
  }

  /// Cheer the opponent (online cheering service + local counters).
  Future<void> _cheer() async {
    await PoolCheering.cheer(toUid: widget.opponent.uid);
    if (!mounted) return;
    _toast(_tr('بعت تشجيع 👏', 'أرسلت تشجيعًا 👏', 'Cheer sent 👏'));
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
    _toast(
      _tr(
        'العصاية اتغيرت: ${poolCueById(picked).nameAr}',
        'تم تغيير العصا: ${poolCueById(picked).nameAr}',
        'Cue changed: ${poolCueById(picked).name}',
      ),
    );
  }

  /// Opponent profile popup: name + status + real cheer counters.
  /// Winnings are unknown for a queue opponent (the server never sends
  /// them), the level is unknown, and the server always reports the
  /// cue as 'maple' whatever the opponent really uses — so all three
  /// render as "—" rather than invented numbers. Trophies and club
  /// come from the `pool:matched` payload.
  Future<void> _showOpponentPopup() async {
    final received = await PoolCheering.received;
    final sent = await PoolCheering.sent;
    if (!mounted) return;
    await showPoolOpponentPopup(
      context,
      profile: PoolOpponentProfile(
        name: widget.opponent.name,
        cueId: null,
        level: null,
        winnings: null,
        cheersReceived: received,
        cheersSent: sent,
        club: widget.opponent.clubName.isEmpty
            ? null
            : widget.opponent.clubName,
        trophies: widget.opponent.trophies,
        status: _gameOver
            ? _tr('خصم أونلاين', 'خصم أونلاين', 'Online opponent')
            : _tr('خصم أونلاين', 'خصم أونلاين', 'Online opponent'),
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

  /// The ⋮ options sheet (music / SFX / vibration / aim guide /
  /// how-to-play / forfeit) — the same sheet the local screens use.
  Future<void> _showOptions() async {
    await showPoolOptionsSheet(
      context,
      dark: true,
      language: widget.currentLanguage,
      matchFinished: _gameOver,
      onAimGuideChanged: _reloadMatchSettings,
      onChangeCue: _changeCue,
      onForfeit: _forfeit,
    );
  }

  /// Forfeit from the options sheet (or the back button / stall
  /// dialog): the opponent wins, the match is reported to the server,
  /// and the result screen stays up — the Hub button there exits.
  Future<void> _forfeit() async {
    if (_gameOver) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('تنسحب من الجيم؟', 'تنسحب من الجيم؟', 'Forfeit the match?'),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          _tr(
            'الانسحاب هيحسب خسارة، والخصم هيكسب الجيم والجايزة.',
            'الانسحاب يُحسب خسارة، والخصم يكسب الجيم والجائزة.',
            'Forfeiting counts as a loss — the opponent wins the match and the pot.',
          ),
          style: const TextStyle(color: Colors.white70),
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
    // Let the confirmation dialog's exit finish before the result
    // screen appears (same 250ms guard the local screen uses).
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted) return;
    _stopPlayback();
    await _endGame(
      winnerSeat: _oppSeat,
      reason: 'forfeit',
      reportToServer: true,
    );
  }

  /// Back button: a live match is a forfeit, a finished match just pops.
  Future<void> _onBack() async {
    if (_gameOver) {
      Navigator.of(context).maybePop();
      return;
    }
    await _forfeit();
  }

  /// "Rematch" on the result screen. When the opponent is gone (left /
  /// connection lost) there is nobody to rematch against, so the offer
  /// is a vs-AI game — clearly labelled AI by the local screen. After
  /// a normal finish, rematch means back to the venues to queue a new
  /// human opponent.
  void _onRematch() {
    if (_opponentGone) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PoolLocalGameScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: widget.isDarkMode,
            config: PoolMatchConfig(
              mode: PoolMatchMode.vsAi,
              difficulty: PoolDifficulty.normal,
              cueId: _cueId,
            ),
          ),
        ),
      );
      return;
    }
    Navigator.of(context).pop();
  }

  String _statusText() {
    if (_gameOver) {
      final winner = _result?.winnerSeat == _mySeat
          ? widget.myName
          : widget.opponent.name;
      return _tr('$winner كسب الجيم', '$winner كسب الجيم', '$winner won the game');
    }
    if (_ballInHandSeat == _mySeat) {
      return _tr(
        'كورة حرة! دوس على الطاولة تحط الكورة البيضا',
        'كرة حرة! اضغط على الطاولة لتضع الكرة البيضاء',
        'Ball in hand! Tap the table to place the cue ball',
      );
    }
    if (_ballInHandSeat == _oppSeat) {
      return _tr(
        'الخصم بيحط الكورة البيضا',
        'الخصم يضع الكرة البيضاء',
        'The opponent is placing the cue ball',
      );
    }
    if (_playingTrajectory) {
      return _tr('الضربة شغالة…', 'الضربة جارية…', 'Shot rolling…');
    }
    if (!_myTurn) {
      return _tr(
        'دور ${widget.opponent.name}…',
        'دور ${widget.opponent.name}…',
        '${widget.opponent.name}\'s turn…',
      );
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
        _ballInHandSeat == null &&
        cue != null &&
        cue.onTable &&
        _myTurn;
    // The aim guide (line + ghost ball) shows only when both allow
    // it: the ⋮ sheet's aim-guide switch AND the Settings flag (this
    // screen is ONLINE, so the offline-disable flag does not apply).
    final showGuide = canAim && _match.guidelineEnabled(offline: false);
    final guide = showGuide ? poolAimGuide(_drawBalls, _aimAngle) : null;

    return Scaffold(
      backgroundColor: const Color(0xFF0B1622),
      body: SafeArea(
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.35),
              radius: 1.15,
              colors: [
                Color(0xFF1D3249),
                Color(0xFF122336),
                Color(0xFF0B1622),
              ],
              stops: [0.0, 0.45, 1.0],
            ),
          ),
          child: Stack(
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment(0, -0.2),
                      radius: 1.25,
                      colors: [
                        Color(0xFF243B55),
                        Color(0xFF16283D),
                        Color(0xFF0B1622),
                      ],
                      stops: [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
              Column(
                children: [
                  _buildTopBar(textColor, mutedColor),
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
                              final w = (box.maxWidth - 8) * 0.86;
                              final h = box.maxHeight - 4;
                              var width = w;
                              var height =
                                  width * poolViewHeight / poolViewWidth;
                              if (height > h) {
                                height = h;
                                width =
                                    height * poolViewWidth / poolViewHeight;
                              }
                              if (width < 150) width = 150;
                              if (height < 100) height = 100;
                              final size = Size(width, height);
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
                                      child: SizedBox(
                                        width: size.width,
                                        height: size.height,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Positioned(
                                              left: -350,
                                              top: -120,
                                              child: CustomPaint(
                                        size: Size(size.width + 700,
                                            size.height + 240),
                                        painter: PoolTablePainter(
                                          balls: _drawBalls,
                                          aimAngle: _aimAngle,
                                          power: _power,
                                          pulling: _pulling,
                                          guide: guide,
                                          showCueStick: canAim,
                                          placeX: _placeX,
                                          placeY: _placeY,
                                          ballInHand:
                                              _ballInHandSeat == _mySeat,
                                          cue: poolCueById(_cueId),
                                          tableImage: _tableImage,
                                          showStickers:
                                              _match.tableStickers,
                                          // Called pocket glows green;
                                          // while a call is owed, every
                                          // pocket gets a gold hint ring.
                                          // During an incoming shot the
                                          // opponent's called pocket
                                          // shows instead of mine.
                                          highlightPocket: _myTurn
                                              ? _calledPocket
                                              : _incomingCalledPocket,
                                          showPocketHint:
                                              _myTurn &&
                                              poolShowPocketHint(
                                                callRequired: _callRequired,
                                                calledPocket: _calledPocket,
                                              ),
                                          clipToBox: false,
                                          logicalSize: size,
                                          paintOffset:
                                              const Offset(350, 120),
                                        ),
                                              ),
                                            ),
                                          ],
                                        ),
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
                        if (false) PoolSideRail(
                          balls: _drawBalls,
                          group0: _groups[0],
                          group1: _groups[1],
                          name0: _mySeat == 0
                              ? widget.myName
                              : widget.opponent.name,
                          name1: _mySeat == 0
                              ? widget.opponent.name
                              : widget.myName,
                          turnSeat: _turn,
                        ),
                        const SizedBox(width: 6),
                      ],
                    ),
                  ),
                  if (_match.tapToShoot) _shootButton(_canShoot),
                ],
              ),
              // Spin ball: bare white ball, top-right corner of the
              // screen (outside the table), as in the reference.
              if (_match.aimingWheel)
                Positioned(
                  top: 8,
                  right: 22,
                  child: Transform.scale(
                    scale: 1.45,
                    child: PoolSpinButton(
                      spin: _spin,
                      enabled: _canShoot,
                      onTap: _showSpinSheet,
                    ),
                  ),
                ),
              // Cue-change button under the spin ball (reference).
              Positioned(
                top: 86,
                right: 24,
                child: GestureDetector(
                  onTap: _changeCue,
                  child: Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0xFF7C3AED), Color(0xFF42245B)],
                      ),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                          color: const Color(0xFFFFD477), width: 1.6),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 6,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(Icons.sports_bar_rounded,
                        color: Color(0xFFFFD477), size: 28),
                  ),
                ),
              ),
              // Elapsed match time, left side under the menu.
              Positioned(
                left: 26,
                top: 132,
                child: PoolMatchTimer(startTime: _startTime),
              ),
              // Fine-aim control (left, as in the reference): nudges
              // the real aim angle.
              Positioned(
                left: 92,
                top: 205,
                bottom: 55,
                child: Column(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.keyboard_arrow_up_rounded,
                          color: Colors.white70, size: 22),
                      onPressed: _canShoot
                          ? () => setState(() => _aimAngle -= 0.01)
                          : null,
                    ),
                    Expanded(
                      child: Container(
                        width: 34,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [
                              Color(0xFF3A3F4A),
                              Color(0xFF14161C),
                              Color(0xFF2B2F38),
                            ],
                          ),
                          borderRadius: BorderRadius.circular(7),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.35),
                              width: 1.4),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.55),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: GestureDetector(
                          onVerticalDragUpdate: _canShoot
                              ? (d) => setState(
                                  () => _aimAngle += d.delta.dy * 0.0008)
                              : null,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                vertical: 10, horizontal: 6),
                            child: RotatedBox(
                              quarterTurns: 1,
                              child: Image.asset(
                                  'assets/pool/cue_sprite.png',
                                  fit: BoxFit.fill),
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.keyboard_arrow_down_rounded,
                          color: Colors.white70, size: 22),
                      onPressed: _canShoot
                          ? () => setState(() => _aimAngle += 0.01)
                          : null,
                    ),
                  ],
                ),
              ),
              // Power meter: tall metal ruler rail right of the table.
              Positioned(
                right: 54,
                top: 185,
                bottom: 55,
                child: PoolPowerBar(
                  power: _power,
                  enabled: _canShoot,
                  type: PoolPowerBarType.modern,
                  vertical: true,
                  onChanged: (v) => setState(() => _power = v),
                ),
              ),
              // Match end: full-table overlay, then the winner screen.
              if (_gameOver && _result != null && !_showWinnerScreen)
                PoolWinOverlay(
                  // youWon here is "did I win", not result.youWon
                  // (that getter means winnerSeat == 0, and seat 0 is
                  // not always me in a queue match).
                  youWon: _result!.winnerSeat == _mySeat,
                  winnerName: _result!.winnerSeat == _mySeat
                      ? widget.myName
                      : widget.opponent.name,
                  reasonLabel: _reasonLabel(_result!.reason),
                  language: widget.currentLanguage,
                  onRematch: () {
                    SoundManager.playClick();
                    _onRematch();
                  },
                  onViewResult: () =>
                      setState(() => _showWinnerScreen = true),
                  onExit: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  prizeCoins: _prizeCoins,
                  xpGained: _xpGain?.gained,
                  trophies: _trophiesAfter,
                  winStreak: _streak,
                  durationLabel: _durationText(_result!.duration),
                  ballsPotted: _result!.ballsPottedByWinner,
                ),
              if (_gameOver && _result != null && _showWinnerScreen)
                PoolWinnerScreen(
                  winnerName: _result!.winnerSeat == _mySeat
                      ? widget.myName
                      : widget.opponent.name,
                  loserName: _result!.winnerSeat == _mySeat
                      ? widget.opponent.name
                      : widget.myName,
                  youWon: _result!.winnerSeat == _mySeat,
                  myName: widget.myName,
                  language: widget.currentLanguage,
                  onRematch: () {
                    SoundManager.playClick();
                    _onRematch();
                  },
                  onExit: () =>
                      Navigator.of(context).popUntil((r) => r.isFirst),
                  opponentStatus: _opponentGone
                      ? _tr(
                          'الخصم خرج — إعادة اللعب ضد الكمبيوتر',
                          'الخصم خرج — إعادة اللعب ضد الكمبيوتر',
                          'Opponent left — rematch is vs AI',
                        )
                      : _tr(
                          'خصم أونلاين • ${widget.venueName}',
                          'خصم أونلاين • ${widget.venueName}',
                          'Online opponent • ${widget.venueName}',
                        ),
                  prizeCoins: _prizeCoins,
                  xpGained: _xpGain?.gained,
                  trophies: _trophiesAfter,
                  winStreak: _streak,
                  durationLabel: _durationText(_result!.duration),
                  ballsPotted: _result!.ballsPottedByWinner,
                  onBack: () =>
                      setState(() => _showWinnerScreen = false),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Slim top bar: back (forfeit while live) + centered title with the
  /// venue and the pot.

  Widget _playerChip(int seat, Color textColor, Color mutedColor) {
    final isTurn = !_gameOver && _turn == seat;
    final isMe = seat == _mySeat;
    final name = isMe ? widget.myName : widget.opponent.name;
    final group = _groups[seat];
    // Reference tray: eight dark slots under the name bar - the seven
    // group balls plus the 8 at the end nearest the avatar. A slot
    // stays an empty dark socket until its ball actually drops; only
    // pocketed balls are shown in the slots. Before groups are
    // assigned my side previews solids and the opponent stripes, so
    // a ball potted on the break still lands in a slot.
    final base = group == 'stripes' || (group == null && !isMe)
        ? <int>[9, 10, 11, 12, 13, 14, 15]
        : <int>[1, 2, 3, 4, 5, 6, 7];
    final tray = isMe ? <int>[...base, 8] : <int>[8, ...base.reversed];
    bool isPocketed(int n) {
      for (final b in _balls) {
        if (b.n == n) return b.pocketed || b.offTable;
      }
      return false;
    }

    final level = isMe ? _myLevel : (widget.opponent.trophies ~/ 100 + 1);
    final star = SizedBox(
      width: 42,
      height: 42,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(Icons.star_rounded,
              size: 42,
              color: isTurn
                  ? const Color(0xFFF6C453)
                  : const Color(0xFF8A6D2F)),
          Text(level == null ? '–' : '$level',
              style: const TextStyle(
                  color: Color(0xFF201600),
                  fontWeight: FontWeight.w900,
                  fontSize: 13)),
        ],
      ),
    );
    final column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment:
          isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        // Long black name bar: level star at the outer end, name at
        // the end nearest the avatar (reference layout).
        SizedBox(
          width: 300,
          height: 42,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned(
                left: isMe ? 18 : 0,
                right: isMe ? 0 : 18,
                top: 8,
                child: Container(
                  height: 27,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment:
                      isMe ? Alignment.centerRight : Alignment.centerLeft,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: isTurn ? Colors.white : mutedColor,
                          fontWeight: FontWeight.w900,
                          fontSize: 17)),
                ),
              ),
              Positioned(
                left: isMe ? 0 : null,
                right: isMe ? null : 0,
                child: star,
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < tray.length; i++)
            Padding(
              padding: EdgeInsets.only(right: i == tray.length - 1 ? 0 : 4),
              child: PoolBallDot(
                number: tray[i],
                size: 34,
                empty: !isPocketed(tray[i]),
                ringGold: tray[i] == 8 && isPocketed(8),
              ),
            ),
        ]),
      ],
    );
    final avatar = Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFE9B0), Color(0xFFF6C453), Color(0xFFB45309)],
        ),
        boxShadow: [
          BoxShadow(
            color: isTurn
                ? const Color(0xFF22C55E).withValues(alpha: 0.55)
                : Colors.black.withValues(alpha: 0.5),
            blurRadius: isTurn ? 14 : 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: PoolAvatarCircle(name: name, seat: seat, size: 82),
    );
    // Avatar sits nearest the centre pot; name bar + tray extend
    // OUTWARD from it (me: leftwards, opponent: rightwards).
    final chip = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: isMe
          ? [column, const SizedBox(width: 8), avatar]
          : [avatar, const SizedBox(width: 8), column],
    );
    return isMe
        ? chip
        : GestureDetector(onTap: _showOpponentPopup, child: chip);
  }

  Widget _buildTopBar(Color textColor, Color mutedColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 10, 26, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Reference: big green menu square, top-left. Chat / cheer /
          // cue / options / leave all live inside it.
          PopupMenuButton<String>(
            offset: const Offset(0, 62),
            onSelected: (v) {
              if (v == 'chat') _showChat();
              if (v == 'cheer') _cheer();
              if (v == 'cue') _changeCue();
              if (v == 'options') _showOptions();
              if (v == 'leave') _onBack();
            },
            itemBuilder: (_) => [
              if (_match.chatEnabled)
                PopupMenuItem(
                    value: 'chat',
                    child: Text(_tr('شات', 'شات', 'Chat'))),
              PopupMenuItem(
                  value: 'cheer',
                  child: Text(_tr('شجّع', 'شجّع', 'Cheer'))),
              PopupMenuItem(
                  value: 'cue',
                  child: Text(
                      _tr('غيّر العصاية', 'غيّر العصا', 'Change cue'))),
              PopupMenuItem(
                  value: 'options',
                  child: Text(_tr('خيارات', 'خيارات', 'Options'))),
              PopupMenuItem(
                  value: 'leave',
                  child: Text(_tr('اخرج', 'اخرج', 'Leave'))),
            ],
            child: Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF4ADE80), Color(0xFF16A34A)],
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                    color: Colors.white.withValues(alpha: 0.55), width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 8,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(Icons.menu_rounded,
                  color: Colors.white, size: 36),
            ),
          ),
          const Spacer(),
          _playerChip(_mySeat, textColor, mutedColor),
          const SizedBox(width: 10),
          // Centre pot box: coin pile over the amount (reference).
          Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22), width: 1.4),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Image.asset('assets/hub/pill_coins.png',
                    width: 46, height: 40, fit: BoxFit.contain),
                Text('$_pot',
                    style: const TextStyle(
                        color: Color(0xFFFFD60A),
                        fontWeight: FontWeight.w900,
                        fontSize: 24,
                        height: 1.05)),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _playerChip(1 - _mySeat, textColor, mutedColor),
          const Spacer(),
          // Balances the menu square so the pot stays centred; the
          // spin ball + cue button are positioned over this side.
          const SizedBox(width: 58),
        ],
      ),
    );
  }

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
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFEF4444).withValues(alpha: 0.18),
              border: Border.all(
                color: const Color(0xFFEF4444).withValues(alpha: 0.6),
              ),
            ),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded),
              color: const Color(0xFFFCA5A5),
              onPressed: _onBack,
            ),
          ),
          Expanded(
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF140D22).withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: const Color(0xFFFFD477).withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.venueName,
                      style: const TextStyle(
                        color: Color(0xFFF3EFFF),
                        fontWeight: FontWeight.w900,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Image.asset(
                      'assets/hub/pill_coins.png',
                      width: 22,
                      height: 22,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '$_pot',
                      style: const TextStyle(
                        color: Color(0xFFFFD477),
                        fontWeight: FontWeight.w900,
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_match.chatEnabled)
            IconButton(
              icon: const Icon(Icons.chat_bubble_rounded),
              color: Colors.white.withValues(alpha: 0.85),
              tooltip: _tr('شات', 'شات', 'Chat'),
              onPressed: _showChat,
            ),
          IconButton(
            icon: const Text('👏', style: TextStyle(fontSize: 19)),
            color: Colors.white.withValues(alpha: 0.85),
            tooltip: _tr('شجّع', 'شجّع', 'Cheer'),
            onPressed: _cheer,
          ),
          IconButton(
            icon: const Icon(Icons.swap_horiz_rounded),
            color: Colors.white.withValues(alpha: 0.85),
            tooltip: _tr('غيّر العصاية', 'غيّر العصا', 'Change cue'),
            onPressed: _changeCue,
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
      final isTurn = !_gameOver && _turn == seat;
      final isMe = seat == _mySeat;
      final name = isMe ? widget.myName : widget.opponent.name;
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

      final card = Container(
        padding: const EdgeInsets.symmetric(
          horizontal: KivooSpacing.sm,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: isTurn
                ? const [Color(0xFF42245B), Color(0xFF1A1028)]
                : const [Color(0xFF1A1028), Color(0xFF0B0805)],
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
                    color: const Color(0xFFFFD477).withValues(alpha: 0.35),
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
      );
      // The opponent's card opens their profile popup.
      return Expanded(
        child: isMe
            ? card
            : GestureDetector(onTap: _showOpponentPopup, child: card),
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
          backgroundColor: const Color(0xFF9B4DFF),
          foregroundColor: Colors.white,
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
      decoration: const BoxDecoration(color: Colors.transparent),
      child: Column(
        children: [
          _buildControlsMainRow(textColor, mutedColor, canShoot),
        ],
      ),
    );
  }
}
