import 'dart:async';
import 'dart:math';
import 'dart:ui' show lerpDouble, Shader;

import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'player_stats.dart';
import 'weplay.dart';
import 'socket_service.dart';
import 'sound_manager.dart';
import 'tile_match/tile_match_lobby_screen.dart';
import 'tile_match/tile_match_online.dart';
import 'tile_match/tile_match_rules_screen.dart';
import 'tile_match/tile_match_sfx.dart';
import 'tile_match/triple_tile_engine.dart';

/// The tile in the tray and the box that holds it: the box is the tile plus a
/// one pixel frame on each side.
const double _trayTileSize = 40;
const double _traySlotSize = _trayTileSize + 2;

/// Triple Tile (a.k.a. Tile Match) rebuilt to follow the reference game:
/// a layered pile you clear into a 7 slot tray, a public storage box shared
/// with your team, power-ups, and a team race: 3 vs 3, and if anyone on your
/// team clears their board the whole team wins. When your tray fills you do
/// not lose right away - you wait for a teammate's rescue (a luck card or
/// emptying the collection area), as long as the team still has rescues.
///
/// The rules live in [TripleTileEngine]; this file is only the look and feel.
class TileMatchGameScreen extends StatefulWidget {
  final String roomCode;
  final String currentLanguage;
  final bool isDarkMode;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
  });

  @override
  State<TileMatchGameScreen> createState() => _TileMatchGameScreenState();
}

class _Bot {
  _Bot({required this.name, required this.avatar, required this.speed});

  final String name;
  final String avatar;
  final double speed;
  double progress = 0;
  bool finished = false;

  /// Online racers: socket id and race state (playing, won, lost, left).
  String id = '';
  String state = 'playing';

  /// Teammates only: paused, waiting for the player's help.
  bool needsHelp = false;

  /// Teammates only: out of the round after being stuck too long.
  bool out = false;
  int helpTicksLeft = 0;
}

class _TileMatchGameScreenState extends State<TileMatchGameScreen>
    with TickerProviderStateMixin {
  static const Color _sand = Color(0xFFF3DFAE);
  static const Color _sandDeep = Color(0xFFE9CD93);
  static const Color _woodDark = Color(0xFF6E3B17);
  static const Color _woodMid = Color(0xFF9C5E28);
  static const Color _ink = Color(0xFF3E2A15);
  static const Color _teamGreen = Color(0xFF4E9B47);
  static const Color _enemyRed = Color(0xFFC0533F);

  final Random _rng = Random();

  // ---- motion state
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _storageKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();
  final List<GlobalKey> _traySlotKeys =
      List<GlobalKey>.generate(TripleTileEngine.trayLimit, (_) => GlobalKey());
  final List<_Flight> _flights = <_Flight>[];
  int _flightSeq = 0;
  int _roundNo = 0;
  final Set<int> _hiddenBoard = <int>{};
  final Set<int> _hiddenTray = <int>{};
  int? _pressedId;
  BoardTile? _dragTile;
  Offset _dragPos = Offset.zero;
  Offset _dragGrab = Offset.zero;
  double _dragTilt = 0;
  double _boardCell = 50;
  final Offset _boardOrigin = Offset.zero;

  late TripleTileEngine _engine;
  bool _menuOpen = false;
  int _secondsLeft = 0;
  Timer? _clock;
  Timer? _raceTimer;
  Timer? _hintTimer;
  Timer? _helpTimer;

  List<_Bot> _opponents = <_Bot>[];
  List<_Bot> _mates = <_Bot>[];
  bool _hammerMode = false;
  int? _armedStorage;
  BoardTile? _hintTile;

  bool _roundOver = false;
  bool _won = false;
  String _endReason = '';
  int _rank = 6;

  // ---- tutorial + online race state
  TileMatchOnline? _net;
  bool _netActive = false; // the server answered our join
  bool _netGaveUp = false; // no answer: play offline against bots
  Timer? _netTimer;
  Timer? _stateTimer;
  Timer? _countdownTimer;
  bool _stateDirty = false;
  bool _tutorialMode = false;
  bool _tutorialPending = false;
  bool _tutorialDone = false;
  bool _tutorialOverlay = false;
  bool _waiting = true;
  int _readyCount = 0;
  int _readyTotal = 0;
  int _countdown = 0;
  bool _raceStarted = false;
  int _raceSeed = 0;
  int _raceSeconds = 1200;
  String _myId = '';
  String _role = 'player';
  List<Map<String, dynamic>> _roster = <Map<String, dynamic>>[];

  /// True when the server says this race can be replayed: the rematch button
  /// then sends everyone back to the room lobby instead of starting a game.
  bool _canRematch = false;
  bool _backToLobbyPending = false;

  /// The finished race is recorded once per race on each device.
  bool _recordedResult = false;
  bool _spectating = false;
  String _watchId = '';
  TripleTileEngine? _specEngine;
  Map<String, dynamic>? _baseSnap;
  List<Map<String, dynamic>>? _finalRanks;

  bool get _online => widget.roomCode.isNotEmpty;

  /// The board shown on screen: our own, or the player we are watching.
  TripleTileEngine get _view =>
      (_spectating && _specEngine != null) ? _specEngine! : _engine;

  // Team-rescue state.
  bool _stuck = false;
  bool _stuckNoMates = false;
  int _stuckSecondsLeft = 0;

  int _lastCoins = 0;
  int _ticks = 0;
  final List<BoardTile?> _storageSnapshot = List<BoardTile?>.filled(
    TripleTileEngine.storageSlots,
    null,
  );
  final List<int> _storageAge = List<int>.filled(
    TripleTileEngine.storageSlots,
    0,
  );

  bool get _isArabic => !widget.currentLanguage.toLowerCase().startsWith('en');

  static const Map<String, String> _ar = <String, String>{
    'orders': 'قائمة الطلبات',
    'tutorial': 'تعليمي',
    'tipTap': 'اضغط على بلاطة منوّرة (مش معتمة) عشان تنزل الشريط ⬇️',
    'tipMatch': 'اجمع 3 بلاطات شبه بعض في الشريط وهتختفي ✨',
    'tipCovered': 'البلاطات المعتمة عليها بلاطات تانية، فضّي اللي فوقها الأول',
    'tipTools': 'المطرقة والتراجع والخلط والتلميح بيساعدوك لما تتعلق 🔨',
    'tutorialDone': 'خلصت التدريب! 🎉',
    'tutorialDoneBody': 'الليفل الكبير فيه بلاطات كتير فوق بعض. يلا نبدأ!',
    'startRace': 'يلا نبدأ',
    'skip': 'تخطي',
    'waitingPlayers': 'في انتظار باقي اللاعبين',
    'connecting': 'بنتصل بالسيرفر…',
    'watchOthers': 'اتفرج على الباقي 👀',
    'watching': 'بتتفرج على',
    'switchHint': 'اضغط على لاعب فوق عشان تتنقل بينهم',
    'standings': 'الترتيب النهائي',
    'firstDone': 'خلّص أول واحد 🏆',
    'playerLeft': 'خرج من السباق',
    'raceOver': 'السباق خلص',
    'offlineMode': 'السيرفر مردش، هتلعب ضد بوتات',
    'storage': 'المستودع العام',
    'level': 'المستوى',
    'you': 'أنت',
    'yourTeam': 'فريقك',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'كسبت! 🏆',
    'lost': 'خسرت',
    'timeUp': 'خلص الوقت',
    'trayFull': 'الشريط اتملى',
    'noHelpReason': 'الشريط اتملى',
    'enemyWonReason': 'حد من فريق الخصم خلّص لوحته الأول',
    'mateWonReason': 'زميلك خلّص لوحته الأول، الفريق كله كسب!',
    'playAgain': 'من جديد',
    'rematch': 'لعبة تانية 🔁',
    'rematchWaiting': 'بنجهز اللعبة التانية…',
    'rematchUnavailable': 'السيرفر مش بيدعم اللعبة التانية دلوقتي',
    'nextLevel': 'المستوى اللي بعده',
    'exit': 'خروج',
    'blocked': 'البلاطة دي مغطّاة، شيل اللي فوقها الأول',
    'storageFull': 'المستودع مليان',
    'noCharges': 'مفيش استخدامات فاضلة',
    'storageHint': 'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
    'hammerMode': 'وضع المطرقة: اختار بلاطة تشيلها',
    'undo': 'تراجع',
    'hammer': 'مطرقة',
    'shuffle': 'خلط',
    'hint': 'تلميح',
    'stuckTitle': 'الشريط اتملى!',
    'stuckWait': 'مستنيين حد من فريقك يساعدك…',
    'stuckNoMates': 'مفيش حد في فريقك يقدر يساعدك!',
    'giveUp': 'استسلم',
    'luckCard': 'بعتتلك ورقة الحظ 🍀 وفرّغت خانة',
    'emptied': 'فرّغتلك منطقة التجميع ✨',
    'gift': 'بعتتلك بلاطة في المستودع 🎁',
    'tookTile': 'خدت بلاطة من المستودع',
    'helpMe': 'ساعدني!',
    'helpedMate': 'ساعدت زميلك، كملوا 💪',
    'mateOut': 'خرج من الجولة',
    'orderReward': 'مكافأة الطلب',
  };

  static const Map<String, String> _en = <String, String>{
    'orders': 'Orders',
    'tutorial': 'Tutorial',
    'tipTap': 'Tap a bright tile (not dimmed) to send it down to the tray ⬇️',
    'tipMatch': 'Collect 3 identical tiles in the tray and they vanish ✨',
    'tipCovered': 'Dimmed tiles have tiles on top. Clear the ones above first',
    'tipTools': 'Hammer, undo, shuffle and hint help when you get stuck 🔨',
    'tutorialDone': 'Tutorial complete! 🎉',
    'tutorialDoneBody': 'The big level has loads of stacked tiles. Let us start!',
    'startRace': 'Start',
    'skip': 'Skip',
    'waitingPlayers': 'Waiting for the other players',
    'connecting': 'Connecting to the server…',
    'watchOthers': 'Watch the others 👀',
    'watching': 'Watching',
    'switchHint': 'Tap a player above to switch between them',
    'standings': 'Final standings',
    'firstDone': 'finished first 🏆',
    'playerLeft': 'left the race',
    'raceOver': 'Race over',
    'offlineMode': 'No answer from the server, playing against bots',
    'storage': 'Public storage',
    'level': 'Level',
    'you': 'You',
    'yourTeam': 'Your team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'trayFull': 'The tray filled up',
    'noHelpReason': 'The tray filled up',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason': 'Your teammate cleared their board first - the whole team wins!',
    'playAgain': 'Play again',
    'rematch': 'Rematch 🔁',
    'rematchWaiting': 'Getting the next game ready…',
    'rematchUnavailable': 'This server does not support a rematch yet',
    'nextLevel': 'Next level',
    'exit': 'Exit',
    'blocked': 'That tile is covered. Clear the tiles on top first.',
    'storageFull': 'Storage is full',
    'noCharges': 'No charges left',
    'storageHint': 'Tap a storage slot then a tile, or long-press a tile',
    'hammerMode': 'Hammer: pick a tile to remove',
    'undo': 'Undo',
    'hammer': 'Hammer',
    'shuffle': 'Shuffle',
    'hint': 'Hint',
    'stuckTitle': 'Tray is full!',
    'stuckWait': 'Waiting for a teammate to help you…',
    'stuckNoMates': 'No teammate can help you!',
    'giveUp': 'Give up',
    'luckCard': 'sent you a luck card 🍀 and freed a slot',
    'emptied': 'emptied your collection area ✨',
    'gift': 'dropped a tile in the storage for you 🎁',
    'tookTile': 'took a tile from the storage',
    'helpMe': 'Help me!',
    'helpedMate': 'You helped your teammate, keep going 💪',
    'mateOut': 'is out of the round',
    'orderReward': 'order reward',
  };

  String _t(String key) => (_isArabic ? _ar : _en)[key] ?? key;

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    // Placeholder board so the first frame has something to draw; the real
    // round starts in _boot once we know about the tutorial and the server.
    _engine = TripleTileEngine(level: TripleTileLevel.tutorialLevel(), seed: 1);
    _boot();
  }

  Future<void> _boot() async {
    var seen = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      seen = prefs.getBool('tile_match_tutorial_done') ?? false;
    } catch (_) {}
    if (!mounted) return;
    _tutorialPending = !seen;
    if (_online) {
      final net = TileMatchOnline(
        roomCode: widget.roomCode,
        socket: SocketService.socket,
      );
      _net = net;
      _wireNet(net);
      net.attach();
      SocketService.ensureConnected();
      net.join();
      _netTimer = Timer(const Duration(seconds: 6), () {
        if (!mounted || _netActive) return;
        setState(() => _netGaveUp = true);
        if (_waiting) {
          _toast(_t('offlineMode'));
          _startOfflineRace();
        }
      });
    }
    if (_tutorialPending) {
      _startTutorial();
    } else if (!_online) {
      _startOfflineRace();
    }
    // Online without tutorial: stay on the waiting screen until init + go.
  }

  void _startTutorial() {
    setState(() {
      _waiting = false;
      _startRound(lvl: TripleTileLevel.tutorialLevel());
    });
  }

  void _startOfflineRace() {
    setState(() {
      _waiting = false;
      _raceStarted = true;
      _startRound(lvl: TripleTileLevel.grand());
    });
  }

  void _completeTutorial() {
    if (_tutorialOverlay) return;
    _clock?.cancel();
    SharedPreferences.getInstance()
        .then((p) => p.setBool('tile_match_tutorial_done', true))
        .catchError((_) => true);
    setState(() {
      _tutorialOverlay = true;
      _roundOver = true;
    });
  }

  /// Tutorial finished (or skipped): join the real race.
  void _afterTutorial() {
    setState(() {
      _tutorialOverlay = false;
      _tutorialMode = false;
      _tutorialDone = true;
      _tutorialPending = false;
      _roundOver = false;
    });
    if (_netActive && _role == 'player') {
      _net?.ready();
      setState(() => _waiting = true);
    } else if (_online && !_netGaveUp) {
      setState(() => _waiting = true); // init or go will move us on
    } else {
      _startOfflineRace();
    }
  }

  void _wireNet(TileMatchOnline net) {
    net.onInit = (m) {
      if (!mounted || _netGaveUp) return;
      _netTimer?.cancel();
      final players = (m['players'] is List)
          ? (m['players'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _netActive = true;
        _myId = (m['me'] ?? '').toString();
        _role = (m['role'] ?? 'player').toString();
        _raceSeed = ((m['seed'] ?? 1) as num).toInt();
        _raceSeconds = ((m['durationSec'] ?? 1200) as num).toInt();
        _roster = players;
        _readyTotal = players.length;
      });
      if (_role == 'spectator') {
        setState(() => _waiting = true);
      } else if (!_tutorialPending || _tutorialDone) {
        net.ready();
        setState(() => _waiting = true);
      }
    };
    net.onReadyCount = (m) {
      if (!mounted) return;
      setState(() {
        _readyCount = ((m['ready'] ?? 0) as num).toInt();
        _readyTotal = ((m['total'] ?? 0) as num).toInt();
      });
    };
    net.onGo = (m) {
      if (!mounted || !_netActive || _raceStarted) return;
      _raceSeed = ((m['seed'] ?? _raceSeed) as num).toInt();
      _raceSeconds = ((m['durationSec'] ?? _raceSeconds) as num).toInt();
      final ms = ((m['goInMs'] ?? 3000) as num).toInt();
      _clock?.cancel();
      setState(() {
        _tutorialMode = false;
        _tutorialOverlay = false;
        _roundOver = false;
        _waiting = false;
        _countdown = max(1, (ms / 1000).ceil());
      });
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_countdown <= 1) {
          t.cancel();
          setState(() => _countdown = 0);
          _startOnlineRace();
        } else {
          setState(() => _countdown -= 1);
        }
      });
    };
    net.onProgress = (id, progress) {
      if (!mounted) return;
      final bot = _opponents.where((b) => b.id == id).toList();
      if (bot.isEmpty) return;
      setState(() => bot.first.progress = progress);
    };
    net.onPlayerDone = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final state = (m['state'] ?? '').toString();
      final bots = _opponents.where((b) => b.id == id).toList();
      if (bots.isEmpty) return;
      final bot = bots.first;
      setState(() {
        bot.state = state;
        if (state == 'won') {
          bot.progress = 1;
          bot.finished = true;
        } else {
          bot.finished = true;
          bot.out = state == 'left';
        }
      });
      if (state == 'left') _toast('${bot.name} ${_t('playerLeft')}');
      if (_spectating && _watchId == id) _pickNextToWatch();
    };
    net.onWinner = (m) {
      if (!mounted) return;
      if ((m['id'] ?? '').toString() == _myId) return;
      _toast('${m['name'] ?? ''} ${_t('firstDone')}');
    };
    net.onResult = (ranks) {
      if (!mounted) return;
      final mine = ranks.where((r) => r['id'] == _myId).toList();
      setState(() {
        _finalRanks = ranks;
        if (mine.isNotEmpty) _rank = ((mine.first['rank'] ?? _rank) as num).toInt();
        _spectating = false;
        _roundOver = true;
        _tutorialOverlay = false;
      });
      if (_netActive && !_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: _rank == 1);
      }
    };
    net.onResultData = (m) {
      if (!mounted) return;
      if (m['canRematch'] == true && !_canRematch) {
        setState(() => _canRematch = true);
      }
    };
    net.onEmote = (m) {
      if (!mounted) return;
      final emoji = (m['emoji'] ?? '').toString();
      if (emoji.isEmpty) return;
      final name = (m['name'] ?? '').toString();
      _toast(name.isEmpty ? emoji : '$emoji $name');
    };
    net.onLobby = (m) {
      if (!mounted) return;
      final status = (m['status'] ?? '').toString();
      if (status != 'lobby') return;
      // Only a room that has already raced can fall back to its lobby.
      if (!_raceStarted && !_roundOver) return;
      _returnToLobby(m);
    };
    net.onSnap = (id, snap) {
      if (!mounted || !_spectating || id != _watchId || _specEngine == null) return;
      setState(() {
        if (snap != null) {
          _specEngine!.applySnapshot(snap);
        } else if (_baseSnap != null) {
          _specEngine!.applySnapshot(_baseSnap!);
        }
      });
    };
  }

  String get _myRosterName {
    for (final r in _roster) {
      if ((r['id'] ?? '').toString() == _myId) {
        final name = (r['name'] ?? '').toString().trim();
        if (name.isNotEmpty) return name;
      }
    }
    return '';
  }

  /// Rematch: asks the server to put the room back in its lobby. Nothing here
  /// starts a game; every player lands on the pre-game page and the host
  /// presses Start when everyone is ready.
  void _requestRematchOnline() {
    if (!_netActive || !_canRematch) return;
    _net?.lobbyReset();
    _toast(_t('rematchWaiting'));
    Timer(const Duration(seconds: 5), () {
      if (!mounted || _backToLobbyPending) return;
      _toast(_t('rematchUnavailable'));
    });
  }

  void _returnToLobby(Map<String, dynamic> lobby) {
    if (!mounted || _backToLobbyPending) return;
    _backToLobbyPending = true;
    // Detach before the lobby screen attaches: socket.io's off() clears every
    // handler for an event, so detaching afterwards would kill its listeners.
    _net?.detach();
    final players = (lobby['players'] is List)
        ? (lobby['players'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : _roster;
    final hostId = (lobby['hostId'] ?? '').toString();
    final maxPlayers = ((lobby['maxPlayers'] ?? 4) as num).toInt();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => TileMatchLobbyScreen(
          roomCode: widget.roomCode,
          playerName: _myRosterName,
          isHost: hostId.isNotEmpty && hostId == _myId,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          initialPlayers: players,
          initialHostId: hostId,
          initialMaxPlayers: maxPlayers,
        ),
      ),
    );
  }

  static const List<String> _emoteChoices = <String>[
    '👍',
    '😂',
    '😮',
    '😡',
    '😭',
    '🔥',
  ];

  void _sendEmote(String emoji) {
    if (!_netActive) return;
    _net?.emote(emoji);
    WePlayService.record('react');
  }

  /// A small strip of quick reactions on the side of the board. It only shows
  /// during an online race, and the server sends them to everyone in the room.
  Widget _buildEmoteBar() {
    return Positioned(
      right: 6,
      bottom: 120,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final emoji in _emoteChoices)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: GestureDetector(
                onTap: () => _sendEmote(emoji),
                child: Container(
                  width: 34,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 16)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _startOnlineRace() {
    if (_raceStarted) return;
    setState(() {
      _raceStarted = true;
      _startRound(lvl: TripleTileLevel.grand(), seed: _raceSeed);
      _baseSnap = _engine.snapshot();
      if (_role == 'spectator') {
        _clock?.cancel();
        _roundOver = false;
      }
    });
    if (_role == 'spectator') _startSpectating();
  }

  // -------------------------------------------------------------- spectating

  void _startSpectating() {
    final candidates = _opponents.where((b) => b.state == 'playing').toList();
    final target = candidates.isNotEmpty
        ? candidates.first
        : (_opponents.isNotEmpty ? _opponents.first : null);
    if (target == null) return;
    setState(() => _spectating = true);
    _watch(target.id);
  }

  void _watch(String id) {
    if (id.isEmpty || _net == null) return;
    final level = TripleTileLevel.grand();
    _specEngine ??= TripleTileEngine(level: level, seed: _raceSeed);
    if (_baseSnap != null) _specEngine!.applySnapshot(_baseSnap!);
    setState(() => _watchId = id);
    _net!.watch(id);
  }

  void _pickNextToWatch() {
    final next = _opponents.where((b) => b.state == 'playing').toList();
    if (next.isNotEmpty) _watch(next.first.id);
  }

  // ------------------------------------------------------------- state push

  void _pushState() {
    if (!_netActive || !_raceStarted || _tutorialMode || _spectating) return;
    _stateDirty = true;
    _stateTimer ??= Timer(const Duration(milliseconds: 150), () {
      _stateTimer = null;
      _flushState();
    });
  }

  void _flushState() {
    if (!_stateDirty || !_netActive) return;
    _stateDirty = false;
    _net?.sendState(
      cleared: _engine.cleared,
      total: _engine.totalTiles,
      snap: _engine.snapshot(),
    );
  }

  @override
  void dispose() {
    _netTimer?.cancel();
    _stateTimer?.cancel();
    _countdownTimer?.cancel();
    if (_net != null) {
      // A rematch already detached and must not leave the room: the player
      // stays in it for the next game.
      if (!_backToLobbyPending) {
        _net!.leave();
        _net!.detach();
      }
    }
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();
    _bg.dispose();
    super.dispose();
  }

  void _startRound({TripleTileLevel? lvl, int? seed}) {
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();

    _roundNo++;
    _flights.clear();
    _hiddenBoard.clear();
    _hiddenTray.clear();
    _dragTile = null;
    final level = lvl ?? TripleTileLevel.grand();
    _tutorialMode = level.tutorial;
    _engine = TripleTileEngine(level: level, seed: seed);
    _secondsLeft = (_netActive && !level.tutorial && _raceStarted)
        ? _raceSeconds
        : level.seconds;
    _finalRanks = null;
    _spectating = false;
    _roundOver = false;
    _won = false;
    _endReason = '';
    _rank = 6;
    _hammerMode = false;
    _armedStorage = null;
    _hintTile = null;
    _stuck = false;
    _stuckNoMates = false;
    _stuckSecondsLeft = 0;
    _lastCoins = 0;
    _ticks = 0;
    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      _storageSnapshot[i] = null;
      _storageAge[i] = 0;
    }
    if (level.tutorial) {
      _opponents = <_Bot>[];
    } else if (_netActive) {
      const avatars = <String>['🦊', '🦁', '🐺'];
      final others =
          _roster.where((r) => (r['id'] ?? '').toString() != _myId).toList();
      _opponents = <_Bot>[
        for (var i = 0; i < others.length; i++)
          _Bot(
            name: (others[i]['name'] ?? '').toString(),
            avatar: avatars[i % avatars.length],
            speed: 0,
          )..id = (others[i]['id'] ?? '').toString(),
      ];
    } else {
      _opponents = _buildOpponents(level);
    }
    _mates = <_Bot>[];

    if (!level.tutorial) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      setState(() {
        _secondsLeft -= 1;
        if (_stuckNoMates && _engine.isStuck) {
          _stuckSecondsLeft -= 1;
          if (_stuckSecondsLeft <= 0) {
            _engine.giveUp();
            lostNoHelp = true;
          }
        }
      });
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
      });
    }

    if (!level.tutorial && !_netActive) {
      _raceTimer = Timer.periodic(const Duration(milliseconds: 850), (timer) {
        if (!mounted || _roundOver) {
          timer.cancel();
          return;
        }
        _raceTick();
      });
    }

    setState(() {});
  }

  List<_Bot> _buildOpponents(TripleTileLevel level) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15;
    return List<_Bot>.generate(3, (index) {
      return _Bot(
        name: names[index],
        avatar: avatars[index],
        speed: (0.75 + _rng.nextDouble() * 0.5) / pace,
      );
    });
  }

  void _raceTick() {
    _ticks += 1;
    var enemyWon = false;
    var mateWon = false;
    final messages = <String>[];
    setState(() {
      for (final bot in _opponents) {
        if (bot.finished) continue;
        final step = bot.speed * (0.55 + _rng.nextDouble() * 1.05);
        bot.progress = (bot.progress + step).clamp(0.0, 1.0);
        if (bot.progress >= 1) {
          bot.finished = true;
          enemyWon = true;
        }
      }
      for (final mate in _mates) {
        if (mate.finished || mate.out) continue;
        if (mate.needsHelp) {
          mate.helpTicksLeft -= 1;
          if (mate.helpTicksLeft <= 0) {
            mate.needsHelp = false;
            mate.out = true;
            messages.add('${mate.name} ${_t('mateOut')}');
          }
          continue;
        }
        final step = mate.speed * (0.55 + _rng.nextDouble() * 1.05);
        mate.progress = (mate.progress + step).clamp(0.0, 1.0);
        if (mate.progress >= 1) {
          mate.finished = true;
          mateWon = true;
        }
      }
      messages.addAll(_teamEvents());
    });
    for (final message in messages) {
      _toast(message);
    }
    if (mateWon) {
      _finish(won: true, reason: _t('mateWonReason'));
    } else if (enemyWon) {
      _finish(won: false, reason: _t('enemyWonReason'));
    }
  }

  /// Simulated teammates using the shared storage and asking for help.
  /// Runs inside the race tick's setState; returns toast messages.
  List<String> _teamEvents() {
    final messages = <String>[];
    if (_roundOver || _engine.isOver || _engine.isStuck) return messages;

    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      final tile = _engine.storage[i];
      if (identical(tile, _storageSnapshot[i])) {
        _storageAge[i] += 1;
      } else {
        _storageSnapshot[i] = tile;
        _storageAge[i] = 0;
      }
    }

    final active = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    if (active.isEmpty) return messages;

    // A teammate drops a helpful tile into the public storage.
    if (_rng.nextDouble() < 0.05) {
      final symbol = _engine.mostNeededSymbol() ?? _randomBoardSymbol();
      if (symbol != null) {
        final mate = active[_rng.nextInt(active.length)];
        if (_engine.teammateDeposit(symbol, mate.name) != null) {
          messages.add('${mate.name} ${_t('gift')}');
        }
      }
    }

    // A teammate borrows a tile that sat in the storage too long.
    for (var i = 0; i < _engine.storage.length; i++) {
      if (_engine.storage[i] != null &&
          _storageAge[i] > 22 &&
          _rng.nextDouble() < 0.3) {
        final mate = active[_rng.nextInt(active.length)];
        _engine.teammateTake(i);
        messages.add('${mate.name} ${_t('tookTile')}');
        break;
      }
    }

    // A teammate gets stuck and asks the player for help.
    if (_ticks > 25 &&
        !_mates.any((m) => m.needsHelp) &&
        _rng.nextDouble() < 0.012) {
      final candidates = _mates.where((m) => !m.out && !m.finished).toList();
      if (candidates.isNotEmpty) {
        final mate = candidates[_rng.nextInt(candidates.length)];
        mate.needsHelp = true;
        mate.helpTicksLeft = 18;
      }
    }
    return messages;
  }

  String? _randomBoardSymbol() {
    final onBoard = _engine.tiles.where((t) => t.onBoard).toList();
    if (onBoard.isEmpty) return null;
    return onBoard[_rng.nextInt(onBoard.length)].symbol;
  }

  void _finish({required bool won, required String reason}) {
    if (_roundOver) return;
    _clock?.cancel();
    _raceTimer?.cancel();
    _helpTimer?.cancel();
    if (_tutorialMode) {
      if (won) {
        _completeTutorial();
      } else {
        setState(() => _startRound(lvl: TripleTileLevel.tutorialLevel()));
      }
      return;
    }
    unawaited(won ? TileMatchSfx.win() : TileMatchSfx.fail());
    if (_netActive && _raceStarted) {
      _stateTimer?.cancel();
      _stateTimer = null;
      _stateDirty = true;
      _flushState();
      _net?.finished(
        won: won,
        cleared: _engine.cleared,
        total: _engine.totalTiles,
      );
    }
    final playerProgress = won ? 1.0 : _engine.progress;
    final everyone = <_Bot>[..._opponents, ..._mates];
    final ahead = everyone
        .where((b) => b.progress > playerProgress + 0.001)
        .length;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = won;
      _endReason = reason;
      _rank = (ahead + 1).clamp(1, 6);
    });
  }

  void _onStuck() {
    _helpTimer?.cancel();
    final helpers = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    setState(() {
      _stuck = true;
      _stuckNoMates = helpers.isEmpty;
      _stuckSecondsLeft = 6;
    });
    if (helpers.isEmpty) return;

    final helper = helpers[_rng.nextInt(helpers.length)];
    final delay = Duration(milliseconds: 2600 + _rng.nextInt(2600));
    _helpTimer = Timer(delay, () {
      if (!mounted || !_engine.isStuck || _roundOver) return;
      final empty = _engine.tray.length >= 6 && _rng.nextBool();
      final outcome = empty
          ? _engine.rescueByEmptyingTray()
          : _engine.rescueWithLuckCard();
      if (outcome.kind == MoveKind.rescued) {
        setState(() {
          _stuck = false;
          _stuckNoMates = false;
        });
        _toast(empty
            ? '${helper.name} ${_t('emptied')}'
            : '${helper.name} ${_t('luckCard')}');
      }
    });
  }

  // ------------------------------------------------------------- interaction

  void _afterMove(MoveOutcome outcome) {
    if (!mounted) return;
    setState(() {
      if (outcome.kind == MoveKind.matched || outcome.kind == MoveKind.moved) {
        _hammerMode = false;
        _armedStorage = null;
        _hintTile = null;
      }
    });

    if (outcome.kind == MoveKind.matched) {
      unawaited(TileMatchSfx.match());
    } else if (outcome.kind == MoveKind.moved) {
      unawaited(TileMatchSfx.tap());
    }

    switch (outcome.kind) {
      case MoveKind.blocked:
        _toast(_t('blocked'));
      case MoveKind.storageFull:
        _toast(_t('storageFull'));
      case MoveKind.noCharges:
        _toast(_t('noCharges'));
      case MoveKind.stuck:
        _onStuck();
      case MoveKind.trayFull:
        if (_engine.status == MoveKind.lost) {
          _finish(won: false, reason: _t('trayFull'));
        }
      case MoveKind.won:
        _finish(won: true, reason: _t('won'));
      default:
        break;
    }

    // A finished order pays the whole team: call it out when coins jump.
    if (_engine.coins > _lastCoins) {
      final gained = _engine.coins - _lastCoins;
      _toast('+$gained 🪙 ${_t('orderReward')}');
    }
    _lastCoins = _engine.coins;

    if (_engine.status == MoveKind.won && !_roundOver) {
      _finish(won: true, reason: _t('won'));
    }
    if (_engine.status == MoveKind.lost && !_roundOver) {
      _finish(won: false, reason: _t('trayFull'));
    }
    _pushState();
  }

  void _onTileTap(BoardTile tile) {
    if (_roundOver || _stuck) return;

    if (_hammerMode) {
      _afterMove(_engine.useHammer(tile.id));
      return;
    }

    final armed = _armedStorage;
    if (armed != null) {
      _afterMove(_engine.sendToStorage(tile.id));
      return;
    }

    _moveTileToTray(tile, _tileRect(tile));
  }

  // ------------------------------------------------------------- motion

  Rect? _rectOf(GlobalKey key) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || box == null || !box.attached) return null;
    final topLeft = stackBox.globalToLocal(box.localToGlobal(Offset.zero));
    return topLeft & box.size;
  }

  Rect _tileRect(BoardTile tile) {
    final o = _rectOf(_boardKey)?.topLeft ?? _boardOrigin;
    return Rect.fromLTWH(
      o.dx + _boardOffset.dx + tile.x * _boardCell,
      o.dy + _boardOffset.dy + tile.y * _boardCell,
      _boardCell,
      _boardCell,
    );
  }

  Offset _boardOffset = Offset.zero;

  void _launch(_Flight f) {
    setState(() => _flights.add(f));
  }

  void _endFlight(_Flight f) {
    if (!mounted) return;
    setState(() {
      _flights.remove(f);
      _hiddenTray.removeAll(f.hideTray);
      _hiddenBoard.removeAll(f.hideBoard);
    });
  }

  /// Moves a board tile into the tray with a flying animation.
  void _moveTileToTray(BoardTile tile, Rect from) {
    if (_roundOver || _stuck) return;
    final before = _engine.tray.map((t) => t.id).toList();
    final symbol = tile.symbol;
    final outcome = _engine.tapTile(tile.id);
    final moved = outcome.kind == MoveKind.moved ||
        outcome.kind == MoveKind.matched ||
        (outcome.kind == MoveKind.stuck && _engine.tray.contains(tile)) ||
        (outcome.kind == MoveKind.trayFull && _engine.tray.contains(tile));
    if (moved) {
      final slotIdx = outcome.kind == MoveKind.matched
          ? min(
              TripleTileEngine.trayLimit - 1,
              outcome.matched
                      .where((t) => t.id != tile.id)
                      .map((t) => before.indexOf(t.id))
                      .fold<int>(-1, max) +
                  1,
            )
          : _engine.tray.indexOf(tile).clamp(0, TripleTileEngine.trayLimit - 1);
      final to = _rectOf(_traySlotKeys[slotIdx]);
      if (to != null) {
        final ghosts = <_Ghost>[];
        if (outcome.kind == MoveKind.matched) {
          for (final m in outcome.matched) {
            if (m.id == tile.id) continue;
            final i = before.indexOf(m.id);
            final r = i < 0 ? null : _rectOf(_traySlotKeys[i]);
            if (r != null) ghosts.add(_Ghost(m.symbol, r));
          }
        }
        final f = _Flight(
          id: _flightSeq++,
          symbol: symbol,
          from: from,
          to: to,
          matched: outcome.kind == MoveKind.matched,
          ghosts: ghosts,
        );
        if (!f.matched) _hiddenTray.add(tile.id);
        if (f.matched) {
          // Hold the old tray state visually until the burst finishes.
        }
        f.hideTray.add(tile.id);
        _launch(f);
      }
    }
    _afterMove(outcome);
  }

  void _onDragStart(BoardTile tile, DragStartDetails d) {
    if (_roundOver || _stuck || _hammerMode || tile.covered) return;
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null) return;
    final local = stackBox.globalToLocal(d.globalPosition);
    final r = _tileRect(tile);
    setState(() {
      _dragTile = tile;
      _dragPos = local;
      _dragGrab = local - r.center;
      _dragTilt = 0;
      _hiddenBoard.add(tile.id);
      _hintTile = null;
    });
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_dragTile == null) return;
    setState(() {
      _dragPos += d.delta;
      _dragTilt = (d.delta.dx * 0.02).clamp(-0.25, 0.25);
    });
  }

  void _onDragEnd() {
    final tile = _dragTile;
    if (tile == null) return;
    final center = _dragPos - _dragGrab;
    final home = _tileRect(tile);
    final dragRect = Rect.fromCenter(
      center: center,
      width: _boardCell,
      height: _boardCell,
    );
    final trayRect = _rectOf(_trayKey);
    final storageRect = _rectOf(_storageKey);
    final boardRect = _rectOf(_boardKey);
    var toTray = false;
    var toStorage = false;
    if (trayRect != null && trayRect.inflate(30).contains(center)) {
      toTray = true;
    } else if (storageRect != null && storageRect.contains(center)) {
      toStorage = true;
    } else if (boardRect != null && center.dy > boardRect.bottom - _boardCell * 0.2) {
      toTray = true;
    } else if ((center - home.center).distance > _boardCell * 1.6) {
      toTray = true;
    }
    setState(() {
      _dragTile = null;
      _dragTilt = 0;
    });
    if (toStorage) {
      _hiddenBoard.remove(tile.id);
      final out = _engine.sendToStorage(tile.id);
      if (out.kind == MoveKind.moved) {
        _launch(_Flight(
          id: _flightSeq++,
          symbol: tile.symbol,
          from: dragRect,
          to: storageRect!.deflate(6),
          matched: false,
          ghosts: const <_Ghost>[],
        ));
      }
      _afterMove(out);
    } else if (toTray) {
      _hiddenBoard.remove(tile.id);
      _moveTileToTray(tile, dragRect);
    } else {
      // Not far enough: spring back home.
      final f = _Flight(
        id: _flightSeq++,
        symbol: tile.symbol,
        from: dragRect,
        to: home,
        matched: false,
        ghosts: const <_Ghost>[],
        springBack: true,
      );
      f.hideBoard.add(tile.id);
      _launch(f);
    }
  }

  void _onTileLongPress(BoardTile tile) {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.sendToStorage(tile.id));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        backgroundColor: _ink,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 205),
      ),
    );
  }

  void _toggleHammer() {
    if (_roundOver) return;
    if (_engine.hammerCharges <= 0) {
      _toast(_t('noCharges'));
      return;
    }
    setState(() {
      _hammerMode = !_hammerMode;
      _armedStorage = null;
      if (_hammerMode) _toast(_t('hammerMode'));
    });
  }

  void _pressUndo() {
    if (_roundOver) return;
    final outcome = _engine.useUndo();
    if (_stuck && outcome.kind == MoveKind.undone) {
      _helpTimer?.cancel();
      setState(() {
        _stuck = false;
        _stuckNoMates = false;
      });
      _pushState();
      return;
    }
    _afterMove(outcome);
  }

  void _pressShuffle() {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.useShuffle());
  }

  void _pressHint() {
    if (_roundOver || _stuck) return;
    final tile = _engine.hintTile();
    if (tile == null) return;
    setState(() {
      _hintTile = tile;
    });
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() => _hintTile = null);
    });
  }

  void _onStorageTap(int slot) {
    if (_roundOver || _stuck) return;
    if (slot >= _engine.unlockedStorage) {
      _toast(_t('storageFull'));
      return;
    }
    final tile = _engine.storage[slot];
    if (tile != null) {
      _afterMove(_engine.takeFromStorage(slot));
      return;
    }
    setState(() {
      _armedStorage = _armedStorage == slot ? null : slot;
      _hammerMode = false;
      if (_armedStorage != null) _toast(_t('storageHint'));
    });
  }

  void _onMateTap(_Bot mate) {
    if (_roundOver || !mate.needsHelp) return;
    setState(() {
      mate.needsHelp = false;
      mate.progress = (mate.progress + 0.08).clamp(0.0, 1.0);
    });
    _toast(_t('helpedMate'));
  }

  void _pressGiveUp() {
    if (!_stuck) return;
    _helpTimer?.cancel();
    _engine.giveUp();
    _finish(won: false, reason: _t('noHelpReason'));
  }

  // -------------------------------------------------------------- rendering

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _sand,
        body: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: widget.isDarkMode
                        ? const <Color>[Color(0xFF3B2B1D), Color(0xFF241811)]
                        : const <Color>[Color(0xFFF9EBC6), _sandDeep],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              // The desert scene animates at 60fps; without this boundary its
              // repaint drags every tile and shadow on screen along with it.
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DesertPainter(dark: widget.isDarkMode, t: _bg),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _buildHeader(),
                  _buildMateStrip(),
                  if (_tutorialMode && !_roundOver) _buildTutorialTip(),
                  Expanded(
                    child: IgnorePointer(
                      ignoring: _spectating,
                      child: RepaintBoundary(child: _buildBoard()),
                    ),
                  ),
                  IgnorePointer(ignoring: _spectating, child: _buildStorage()),
                  const SizedBox(height: 6),
                  IgnorePointer(ignoring: _spectating, child: _buildTray()),
                  const SizedBox(height: 8),
                  _spectating ? _buildSpectateBar() : _buildPowerUps(),
                  const SizedBox(height: 8),
                ],
              ),
            ),
            ..._buildMotionLayer(),
            if (_stuck && !_roundOver) _buildStuckOverlay(),
            if (_roundOver && !_spectating && !_tutorialMode) _buildResultOverlay(),
            if (_netActive && !_roundOver) _buildEmoteBar(),
            if (_tutorialOverlay) _buildTutorialDoneOverlay(),
            if (_waiting) _buildWaitingOverlay(),
            if (_countdown > 0) _buildCountdownOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    // The reference keeps the order card on the left and the racers on the
    // right in both languages, so this row stays LTR.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            _buildOrderCard(),
            const SizedBox(width: 8),
            Expanded(child: _buildOpponentRow()),
            _buildMenuButton(),
          ],
        ),
      ),
    );
  }

  /// The game menu: three lines instead of three dots, opening a small card
  /// with sound, the rules and the way out.
  Widget _buildMenuButton() {
    return PopupMenuButton<String>(
      tooltip: _isArabic ? 'القائمة' : 'Menu',
      offset: const Offset(0, 42),
      color: Colors.white,
      elevation: 10,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onOpened: () => setState(() => _menuOpen = true),
      onCanceled: () => setState(() => _menuOpen = false),
      onSelected: (value) {
        setState(() => _menuOpen = false);
        if (value == 'sound') {
          setState(() => TileMatchSfx.enabled = !TileMatchSfx.enabled);
          if (TileMatchSfx.enabled) unawaited(TileMatchSfx.tap());
        } else if (value == 'rules') {
          _openRules();
        } else if (value == 'exit') {
          Navigator.of(context).maybePop();
        }
      },
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'sound',
          child: _menuRow(
            TileMatchSfx.enabled
                ? Icons.volume_up_rounded
                : Icons.volume_off_rounded,
            _isArabic ? 'الصوت' : 'Sound',
            on: TileMatchSfx.enabled,
          ),
        ),
        PopupMenuItem<String>(
          value: 'rules',
          child: _menuRow(
            Icons.menu_book_rounded,
            _isArabic ? 'القواعد' : 'Rules',
          ),
        ),
        PopupMenuItem<String>(
          value: 'exit',
          child: _menuRow(
            Icons.logout_rounded,
            _isArabic ? 'الخروج' : 'Exit',
            danger: true,
          ),
        ),
      ],
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF6E3B17).withValues(alpha: 0.35),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, animation) => RotationTransition(
            turns: Tween<double>(begin: 0.75, end: 1).animate(animation),
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Icon(
            _menuOpen ? Icons.close_rounded : Icons.menu_rounded,
            key: ValueKey<bool>(_menuOpen),
            size: 20,
            color: const Color(0xFF6E3B17),
          ),
        ),
      ),
    );
  }

  Widget _menuRow(
    IconData icon,
    String label, {
    bool danger = false,
    bool? on,
  }) {
    final Color color = danger ? const Color(0xFFC0533F) : const Color(0xFF3E2A15);
    return Row(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      children: <Widget>[
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (on != null)
          Icon(
            on ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 15,
            color: on ? const Color(0xFF4E9B47) : Colors.black26,
          ),
      ],
    );
  }

  void _openRules() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TileMatchRulesScreen(
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF66BB6A), Color(0xFF388E3C)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2E7D32), width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic ? Icons.arrow_forward_ios_rounded : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildOrderCard() {
    final order = _engine.order;
    return Container(
      width: 96,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFB9763C), Color(0xFF8A4E20)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF5E3313), width: 2.5),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Screw heads in the corners, like the wooden sign in the reference.
          for (final alignment in const <Alignment>[
            Alignment.topLeft,
            Alignment.topRight,
            Alignment.bottomLeft,
            Alignment.bottomRight,
          ])
            Positioned.fill(
              child: Align(
                alignment: alignment,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF5E3313),
                    border: Border.all(color: const Color(0xFFD9A668), width: 1),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _t('orders'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFF3DC),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    order == null ? '—' : '${order.target}×',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      shadows: <Shadow>[
                        Shadow(color: Color(0xFF5E3313), blurRadius: 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    order?.symbol ?? '🍬',
                    style: const TextStyle(fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: order?.progress ?? 0,
                      minHeight: 9,
                      backgroundColor: const Color(0xFF5E3313),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFFD84D),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: <Color>[Color(0xFFFFE082), Color(0xFFF5A623)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF8A5A00),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '${_engine.coins}',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF5E3313),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOpponentRow() {
    final minutes = (_secondsLeft ~/ 60).toString().padLeft(1, '0');
    final seconds = (_secondsLeft % 60).toString().padLeft(2, '0');

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _opponents
              .map(
                (bot) => GestureDetector(
                  onTap: () {
                    if (_spectating && bot.id.isNotEmpty) _watch(bot.id);
                  },
                  child: _buildPlayerChip(
                    name: bot.name,
                    avatar: bot.avatar,
                    progress: bot.progress,
                    frame: _enemyRed,
                    highlight: _spectating && bot.id == _watchId,
                    dimmed: bot.finished && bot.state != 'won' && !_spectating,
                    badge: bot.state == 'won' ? '🏆' : null,
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF8A6A42), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer_rounded, size: 12, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _tutorialMode ? _t('tutorial') : '',
                style: const TextStyle(
                  color: Color(0xFFFFD84D),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: const Color(0xFFF5A623),
              highlight: true,
              dimmed: false,
            ),
            const SizedBox(width: 6),
            for (final mate in _mates.skip(1)) _buildMateChip(mate),
          ],
        ),
      ),
    );
  }

  Widget _buildMateChip(_Bot mate) {
    return GestureDetector(
      onTap: () => _onMateTap(mate),
      child: _buildPlayerChip(
        name: mate.out ? '${mate.name} ❌' : mate.name,
        avatar: mate.avatar,
        progress: mate.progress,
        frame: mate.needsHelp ? const Color(0xFFE94B4B) : _teamGreen,
        highlight: false,
        dimmed: mate.out,
        badge: mate.needsHelp ? _t('helpMe') : null,
      ),
    );
  }

  Widget _buildPlayerChip({
    required String name,
    required String avatar,
    required double progress,
    required Color frame,
    required bool highlight,
    bool dimmed = false,
    String? badge,
  }) {
    final percent = (progress * 100).round();
    return Opacity(
      opacity: dimmed ? 0.45 : 1,
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight ? const Color(0xFF7ED957) : const Color(0xFFCDEB6B),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _ink, width: 1.2),
              ),
              child: Text(
                '$percent%',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: _ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[Color(0xFFFFE9A8), Color(0xFFF5C95C)]
                      : const <Color>[Color(0xFFFFF7E6), Color(0xFFEAD9B8)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFFE94B4B).withValues(alpha: 0.6),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(avatar, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(height: 2),
            Text(
              badge ?? name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: badge != null
                    ? const Color(0xFFE94B4B)
                    : (widget.isDarkMode ? Colors.white70 : _ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBoard() {
    final cols = _view.level.columns.toDouble();
    final rows = _view.level.rows.toDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        // Fill the space the board is given instead of shrinking it: on a
        // phone the old 70% factor left tiny tiles and a wide empty margin,
        // and a readable tile face matters more than spare margin.
        const double pad = 6;
        final availW = max(1.0, constraints.maxWidth - pad * 2);
        final availH = max(1.0, constraints.maxHeight - pad * 2);
        final cell = min(min(availW / cols, availH / rows), 72.0);
        final boardWidth = cols * cell;
        final boardHeight = rows * cell;
        final offsetX = (constraints.maxWidth - boardWidth) / 2;
        final offsetY = (constraints.maxHeight - boardHeight) / 2;

        final visible = _view.tiles.where((t) => t.onBoard).toList()
          ..sort((a, b) => a.layer.compareTo(b.layer));
        _boardCell = cell;
        _boardOffset = Offset(offsetX, offsetY);

        return Stack(
          key: _boardKey,
          clipBehavior: Clip.none,
          children: visible.asMap().entries.map((e) {
            final tile = e.value;
            return Positioned(
              key: ValueKey<String>('t$_roundNo-${tile.id}'),
              left: offsetX + tile.x * cell,
              top: offsetY + tile.y * cell,
              width: cell,
              height: cell,
              child: RepaintBoundary(
                child: _Pop(
                  delay: Duration(milliseconds: 14 * min<int>(e.key, 40) + 40),
                  child: _buildTile(tile, cell),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  /// Glossy stone tile with a thick lower slab. It lifts when pressed and
  /// can be dragged into the tray.
  Widget _buildTile(BoardTile tile, double cell) {
    final playable = !tile.covered;
    final hinted = _hintTile?.id == tile.id;
    final hidden = _hiddenBoard.contains(tile.id);
    final pressed = _pressedId == tile.id;
    return Padding(
      padding: EdgeInsets.all(cell * 0.04),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          if (playable) setState(() => _pressedId = tile.id);
        },
        onTapCancel: () {
          if (_pressedId == tile.id) setState(() => _pressedId = null);
        },
        onTapUp: (_) {
          if (_pressedId == tile.id) setState(() => _pressedId = null);
        },
        onTap: () => _onTileTap(tile),
        onLongPress: () => _onTileLongPress(tile),
        onPanStart: playable ? (d) => _onDragStart(tile, d) : null,
        onPanUpdate: playable ? _onDragUpdate : null,
        onPanEnd: playable ? (_) => _onDragEnd() : null,
        onPanCancel: playable ? _onDragEnd : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 90),
          opacity: hidden ? 0 : 1,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutBack,
            offset: Offset(0, playable ? (pressed ? 0.04 : -0.02) : 0.02),
            child: AnimatedScale(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              scale: pressed ? 0.93 : (hinted ? 1.08 : 1.0),
              child: _TileFace(
                symbol: tile.symbol,
                size: cell * 0.92,
                dimmed: !playable,
                glow: hinted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMotionLayer() {
    final out = <Widget>[];
    for (final f in _flights) {
      out.add(_FlightView(
        key: ValueKey<int>(f.id),
        flight: f,
        onDone: () => _endFlight(f),
      ));
    }
    final d = _dragTile;
    if (d != null) {
      final c = _dragPos - _dragGrab;
      final size = _boardCell * 1.12;
      out.add(Positioned(
        left: c.dx - size / 2,
        top: c.dy - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: Transform.rotate(
            angle: _dragTilt,
            child: _TileFace(
              symbol: d.symbol,
              size: size,
              lifted: true,
            ),
          ),
        ),
      ));
    }
    return out;
  }

  Widget _buildStorage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: widget.isDarkMode ? Colors.white70 : _ink,
              shadows: const <Shadow>[
                Shadow(color: Color(0x40FFFFFF), blurRadius: 2),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            key: _storageKey,
            height: 46,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF4A7DD6), Color(0xFF2E5BB8)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(TripleTileEngine.storageSlots, (
                index,
              ) {
                final locked = index >= _view.unlockedStorage;
                final tile = _view.storage[index];
                final armed = _armedStorage == index;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: () => _onStorageTap(index),
                    child: Container(
                      width: 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[Color(0xFF8B5A2B), Color(0xFF6E451F)]
                              : (armed
                                    ? const <Color>[Color(0xFFFFF3C4), Color(0xFFF5DF9E)]
                                    : const <Color>[Color(0xFF24448A), Color(0xFF1B356B)]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? const Color(0xFFFFC531)
                              : const Color(0xFF15264D),
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? const Text('🔒', style: TextStyle(fontSize: 15))
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: const TextStyle(fontSize: 19),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white.withValues(
                                            alpha: 0.85,
                                          ),
                                        ),
                                      )),
                          if (tile != null && tile.isGift)
                            const Positioned(
                              top: -7,
                              right: -7,
                              child: Text('🎁', style: TextStyle(fontSize: 11)),
                            ),
                          Positioned(
                            bottom: 0,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTray() {
    final fill = _view.tray.length / TripleTileEngine.trayLimit;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          AnimatedContainer(
            key: _trayKey,
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFC08047), _woodMid, Color(0xFF7E4519)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _dragTile != null ? const Color(0xFFFFD34D) : _woodDark,
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
                if (_dragTile != null)
                  const BoxShadow(
                    color: Color(0x99FFD34D),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
              ],
            ),
            // Each box is exactly one tile big, so the tray never looks
            // roomier than what sits inside it.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                  index,
                ) {
                  final tile = index < _view.tray.length &&
                          !_hiddenTray.contains(_view.tray[index].id)
                      ? _view.tray[index]
                      : null;
                  return Container(
                    key: _traySlotKeys[index],
                    width: _traySlotSize,
                    height: _traySlotSize,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[Color(0xFF4A2A10), Color(0xFF5E3313)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFF3A1F0B),
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: tile == null
                        ? const SizedBox.shrink()
                        : _Pop(
                            key: ValueKey<int>(tile.id),
                            delay: Duration.zero,
                            child: _TileFace(
                              symbol: tile.symbol,
                              size: _trayTileSize,
                              small: true,
                            ),
                          ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? const Color(0xFFE94B4B) : const Color(0xFF9C4DFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPowerUps() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildPowerButton(
          icon: Icons.gavel_rounded,
          count: _engine.hammerCharges,
          active: _hammerMode,
          onTap: _toggleHammer,
          label: _t('hammer'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.search_rounded,
          count: -1,
          active: _hintTile != null,
          onTap: _pressHint,
          label: _t('hint'),
        ),
      ],
    );
  }

  Widget _buildPowerButton({
    required IconData icon,
    required int count,
    required bool active,
    required VoidCallback onTap,
    required String label,
  }) {
    return Semantics(
      label: label,
      button: true,
      child: _PressScale(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 56,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[Color(0xFFFFE082), Color(0xFFFFC531)]
                      : const <Color>[Color(0xFFFFF3B8), Color(0xFFF2C93C)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active ? const Color(0xFFE07A00) : const Color(0xFF9C7600),
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStuckOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFFFF7E6), Color(0xFFF3E3C0)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFE94B4B), width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🐪💨', style: TextStyle(fontSize: 34)),
                const SizedBox(height: 8),
                Text(
                  _t('stuckTitle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _stuckNoMates
                      ? '${_t('stuckNoMates')} $_stuckSecondsLeft'
                      : _t('stuckWait'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B5233),
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    backgroundColor: _ink.withValues(alpha: 0.2),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFE94B4B),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '🍀 ${_engine.rescuesLeft} • ${_t('rescues')}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _pressGiveUp,
                  child: Text(
                    _t('giveUp'),
                    style: const TextStyle(
                      color: Color(0xFFB03A2E),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: widget.isDarkMode
                    ? const <Color>[Color(0xFF3A2C1E), Color(0xFF2B2118)]
                    : const <Color>[Color(0xFFFFFDF5), Color(0xFFF3E5C5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: _won ? const Color(0xFFF5CE3E) : const Color(0xFFB03A2E),
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _role == 'spectator'
                      ? _t('raceOver')
                      : (_won ? _t('won') : _t('lost')),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: widget.isDarkMode ? Colors.white : _ink,
                  ),
                ),
                if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                  const SizedBox(height: 6),
                  Text(
                    _endReason,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStat(_t('rank'), '$_rank / ${_opponents.length + 1}'),
                    _buildStat(_t('score'), '${_engine.score}'),
                    _buildStat(_t('coins'), '${_engine.coins}'),
                  ],
                ),
                const SizedBox(height: 16),
                if (_finalRanks != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _t('standings'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF8A6A42),
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final r in _finalRanks!)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        '${r['rank']}. ${r['id'] == _myId ? _t('you') : r['name']}  '
                        '${(((r['progress'] ?? 0) as num) * 100).round()}%'
                        '${r['state'] == 'won' ? ' 🏆' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: r['id'] == _myId
                              ? FontWeight.w900
                              : FontWeight.w600,
                          color: widget.isDarkMode ? Colors.white : _ink,
                        ),
                      ),
                    ),
                ],
                if (_netActive &&
                    _finalRanks == null &&
                    _opponents.any((b) => b.state == 'playing')) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7ED957),
                        foregroundColor: _ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _startSpectating,
                      child: Text(
                        _t('watchOthers'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _netActive
                            ? (_canRematch ? _requestRematchOnline : null)
                            : () {
                                setState(() => _startRound());
                              },
                        child: Text(
                          _netActive && _canRematch
                              ? _t('rematch')
                              : _t('playAgain'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text(
                          _t('exit'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialTip() {
    final String tip;
    if (_engine.matches == 0 && _engine.tray.isEmpty) {
      tip = _t('tipTap');
    } else if (_engine.matches == 0) {
      tip = _t('tipMatch');
    } else if (_engine.matches == 1) {
      tip = _t('tipCovered');
    } else {
      tip = _t('tipTools');
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFD84D), width: 1.5),
      ),
      child: Row(
        children: [
          const Text('💡', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                tip,
                key: ValueKey<String>(tip),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: _completeTutorial,
            child: Text(
              _t('skip'),
              style: const TextStyle(color: Color(0xFFFFD84D), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerCard({required List<Widget> children}) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.6),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: widget.isDarkMode
                    ? const <Color>[Color(0xFF3A2C1E), Color(0xFF2B2118)]
                    : const <Color>[Color(0xFFFFFDF5), Color(0xFFF3E5C5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFF5CE3E), width: 3),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialDoneOverlay() {
    final fg = widget.isDarkMode ? Colors.white : _ink;
    return _centerCard(children: [
      Text(
        _t('tutorialDone'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: fg),
      ),
      const SizedBox(height: 8),
      Text(
        _t('tutorialDoneBody'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: fg),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF7ED957),
            foregroundColor: _ink,
          ),
          onPressed: _afterTutorial,
          child: Text(
            _t('startRace'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ),
    ]);
  }

  Widget _buildWaitingOverlay() {
    final fg = widget.isDarkMode ? Colors.white : _ink;
    final text = _netActive
        ? '${_t('waitingPlayers')}  $_readyCount/$_readyTotal'
        : _t('connecting');
    return _centerCard(children: [
      const SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(strokeWidth: 3),
      ),
      const SizedBox(height: 14),
      Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg),
      ),
    ]);
  }

  Widget _buildCountdownOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(_countdown),
            tween: Tween<double>(begin: 1.6, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Text(
              '$_countdown',
              style: const TextStyle(
                fontSize: 120,
                fontWeight: FontWeight.w900,
                color: Color(0xFFFFD84D),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpectateBar() {
    final matches = _opponents.where((b) => b.id == _watchId).toList();
    final name = matches.isNotEmpty ? matches.first.name : '';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '👀 ${_t('watching')} $name',
            style: const TextStyle(
              color: Color(0xFFFFD84D),
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t('switchHint'),
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: widget.isDarkMode ? Colors.white : _ink,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: Colors.grey),
        ),
      ],
    );
  }
}

/// The desert backdrop from the reference: a low sun, layered dunes and a
/// couple of cactus silhouettes, kept soft so the pile stays readable.
class _DesertPainter extends CustomPainter {
  _DesertPainter({required this.dark, required this.t}) : super(repaint: t);

  final bool dark;
  final Animation<double> t;

  Size? _vignetteSize;
  Shader? _vignetteShader;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final time = t.value * 40; // seconds, loops every 40s
    final tau = 2 * pi;

    // Stars twinkle at night.
    if (dark) {
      final starPaint = Paint();
      for (var i = 0; i < 38; i++) {
        final x = ((i * 97) % 101) / 101 * w;
        final y = ((i * 53) % 61) / 61 * h * 0.34;
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * 1.6 + i * 1.7));
        starPaint.color = Color.fromRGBO(255, 240, 200, 0.55 * tw);
        canvas.drawCircle(Offset(x, y), 0.8 + (i % 3) * 0.5, starPaint);
      }
    }

    // Sun / moon with a breathing glow.
    final pulse = 1 + 0.06 * sin(time * tau / 5);
    final sunCenter = Offset(w * 0.80, h * 0.085);
    canvas.drawCircle(
      sunCenter,
      w * 0.30 * pulse,
      Paint()
        ..shader = RadialGradient(
          colors: dark
              ? const <Color>[Color(0x55FFE9A8), Color(0x00FFE9A8)]
              : const <Color>[Color(0x80FFE9A8), Color(0x00FFE9A8)],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: w * 0.30 * pulse)),
    );
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()..color = dark ? const Color(0xAAFFF1C4) : const Color(0xFFFFE9A8),
    );

    // Drifting clouds / haze.
    void cloud(double speed, double offset, double y, double scale, double alpha) {
      final x = ((time * speed + offset) % 1.4 - 0.2) * w;
      final c = Paint()
        ..color = (dark ? const Color(0xFFD9C29A) : Colors.white).withValues(alpha: alpha);
      final s = w * 0.10 * scale;
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: s * 2.4, height: s * 0.8), c);
      canvas.drawOval(Rect.fromCenter(center: Offset(x - s * 0.6, y - s * 0.2), width: s * 1.4, height: s * 0.8), c);
      canvas.drawOval(Rect.fromCenter(center: Offset(x + s * 0.5, y - s * 0.15), width: s * 1.2, height: s * 0.7), c);
    }

    cloud(0.012, 0.1, h * 0.12, 1.0, dark ? 0.08 : 0.55);
    cloud(0.008, 0.6, h * 0.20, 1.4, dark ? 0.06 : 0.45);
    cloud(0.016, 0.85, h * 0.05, 0.8, dark ? 0.05 : 0.4);

    // Birds crossing the sky, flapping.
    final birdPaint = Paint()
      ..color = dark ? const Color(0x77B89A63) : const Color(0x99000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    void bird(double phase, double y, double s) {
      final x = ((time / 22 + phase) % 1.3 - 0.15) * w;
      final flap = sin(time * 9 + phase * 20);
      final yy = y + sin(time * 0.9 + phase * 9) * 6;
      final path = Path()
        ..moveTo(x - s, yy + flap * s * 0.3)
        ..quadraticBezierTo(x - s / 2, yy - s * (0.5 + 0.4 * flap), x, yy)
        ..quadraticBezierTo(x + s / 2, yy - s * (0.5 + 0.4 * flap), x + s, yy + flap * s * 0.3);
      canvas.drawPath(path, birdPaint);
    }

    bird(0.15, h * 0.10, 7);
    bird(0.21, h * 0.13, 5);
    bird(0.62, h * 0.07, 6);

    // Dunes with slow parallax sway.
    void dune(double baseY, double lift, Color color, double sway) {
      final dx = sin(time * tau / 20 + sway) * w * 0.03;
      final path = Path()
        ..moveTo(-w * 0.1 + dx, baseY)
        ..quadraticBezierTo(w * 0.25 + dx, baseY - lift, w * 0.5 + dx, baseY)
        ..quadraticBezierTo(w * 0.75 + dx, baseY + lift * 0.6, w * 1.1 + dx, baseY - lift * 0.4)
        ..lineTo(w * 1.1, h)
        ..lineTo(-w * 0.1, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, const Color(0xFF5B432A), 0);
      dune(h * 0.52, h * 0.06, const Color(0xFF4A3520), 2);
      dune(h * 0.72, h * 0.07, const Color(0xFF3A2918), 4);
    } else {
      dune(h * 0.34, h * 0.05, const Color(0xFFF0D6A0), 0);
      dune(h * 0.52, h * 0.06, const Color(0xFFE7C88C), 2);
      dune(h * 0.72, h * 0.07, const Color(0xFFDEB87E), 4);
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark ? const Color(0xFF2E2013) : const Color(0x59B89A63);
    void cactus(double x, double y, double s) {
      RRect r(double l, double tp, double ww, double hh, double rad) =>
          RRect.fromRectAndRadius(Rect.fromLTWH(l, tp, ww, hh), Radius.circular(rad));
      canvas.drawRRect(r(x - s * 0.10, y - s, s * 0.20, s, s * 0.10), cactusPaint);
      canvas.drawRRect(r(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42, s * 0.08), cactusPaint);
      canvas.drawRRect(r(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52, s * 0.08), cactusPaint);
      canvas.drawRect(Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14), cactusPaint);
      canvas.drawRect(Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14), cactusPaint);
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // Floating dust / fireflies drifting upward.
    final mote = Paint();
    for (var i = 0; i < 26; i++) {
      final speed = 0.015 + (i % 5) * 0.006;
      final yy = h * (1.05 - ((time * speed + i * 0.137) % 1.1));
      final xx = w * (((i * 61) % 97) / 97) + sin(time * 0.8 + i) * 14;
      final a = (0.12 + 0.18 * (0.5 + 0.5 * sin(time * 2 + i))) * (dark ? 1.4 : 0.9);
      mote.color = (dark ? const Color(0xFFFFE08A) : Colors.white).withValues(alpha: a.clamp(0.0, 0.5));
      canvas.drawCircle(Offset(xx, yy), 1.2 + (i % 3) * 0.7, mote);
    }

    // Soft vignette so the board pops. The shader only depends on the canvas
    // size and the theme, so build it once and reuse it across frames.
    if (_vignetteSize != size || _vignetteShader == null) {
      _vignetteSize = size;
      _vignetteShader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: <Color>[Colors.transparent, Colors.black.withValues(alpha: dark ? 0.32 : 0.12)],
      ).createShader(Offset.zero & size);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = _vignetteShader);
  }

  @override
  bool shouldRepaint(_DesertPainter oldDelegate) => oldDelegate.dark != dark;
}

// ------------------------------------------------------------ motion widgets

class _Ghost {
  const _Ghost(this.symbol, this.rect);
  final String symbol;
  final Rect rect;
}

class _Flight {
  _Flight({
    required this.id,
    required this.symbol,
    required this.from,
    required this.to,
    required this.matched,
    required this.ghosts,
    this.springBack = false,
  });

  final int id;
  final String symbol;
  final Rect from;
  final Rect to;
  final bool matched;
  final List<_Ghost> ghosts;
  final bool springBack;
  final Set<int> hideTray = <int>{};
  final Set<int> hideBoard = <int>{};
}

/// Glossy stone tile used on the board, in the tray, in flight and in drag.
class _TileFace extends StatelessWidget {
  const _TileFace({
    required this.symbol,
    required this.size,
    this.dimmed = false,
    this.lifted = false,
    this.glow = false,
    this.small = false,
  });

  final String symbol;
  final double size;
  final bool dimmed;
  final bool lifted;
  final bool glow;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final depth = size * (small ? 0.07 : 0.11);
    final radius = size * 0.22;
    final border = BorderRadius.circular(radius);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Lower slab (thickness).
          Positioned(
            left: 0,
            right: 0,
            top: depth,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: border,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0xFFD9B27C), Color(0xFFA9783F)],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: lifted ? 0.45 : 0.30),
                    blurRadius: lifted ? 8 : 4,
                    offset: Offset(0, lifted ? 5 : 2),
                  ),
                  if (glow)
                    const BoxShadow(color: Color(0xFFFFD34D), blurRadius: 16, spreadRadius: 2),
                ],
              ),
            ),
          ),
          // Top face.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: depth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: border,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFFFFFFFA), Color(0xFFF6E8C8), Color(0xFFE9D3A6)],
                ),
                border: Border.all(
                  color: glow ? const Color(0xFFFFC531) : const Color(0xFFC9A66F),
                  width: glow ? 3 : max(1.0, size * 0.03),
                ),
              ),
              child: ClipRRect(
                borderRadius: border,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Gloss highlight.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: (size - depth) * 0.45,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              Colors.white.withValues(alpha: 0.65),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      symbol,
                      style: TextStyle(
                        fontSize: size * (small ? 0.52 : 0.50),
                        shadows: const <Shadow>[
                          Shadow(color: Color(0x33000000), blurRadius: 2, offset: Offset(0, 1)),
                        ],
                      ),
                    ),
                    if (dimmed)
                      Positioned.fill(
                        child: ColoredBox(color: Colors.black.withValues(alpha: 0.30)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bouncy entrance: scale + fade in after [delay].
class _Pop extends StatefulWidget {
  const _Pop({super.key, required this.child, required this.delay});
  final Widget child;
  final Duration delay;

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
    return FadeTransition(
      opacity: CurvedAnimation(parent: _c, curve: const Interval(0, 0.5)),
      child: ScaleTransition(scale: curved, child: widget.child),
    );
  }
}

/// Button that squishes while pressed.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutBack,
        scale: _down ? 0.88 : 1.0,
        child: widget.child,
      ),
    );
  }
}

/// Plays one tile flight (board -> tray / storage / back home) and, for a
/// match, the pop-and-sparkle of the three tiles.
class _FlightView extends StatefulWidget {
  const _FlightView({super.key, required this.flight, required this.onDone});
  final _Flight flight;
  final VoidCallback onDone;

  @override
  State<_FlightView> createState() => _FlightViewState();
}

class _FlightViewState extends State<_FlightView> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final f = widget.flight;
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: f.matched ? 820 : (f.springBack ? 380 : 420)),
    )
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.flight;
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final flyEnd = f.matched ? 0.5 : 1.0;
            final ft = (t / flyEnd).clamp(0.0, 1.0);
            final e = f.springBack
                ? Curves.easeOutBack.transform(ft)
                : Curves.easeInOutCubic.transform(ft);
            final center = Offset.lerp(f.from.center, f.to.center, e)!;
            final arc = f.springBack ? 0.0 : sin(pi * ft) * 46;
            final size = lerpDouble(f.from.width, f.to.width * 0.95, e)!;
            final angle = f.springBack ? 0.0 : sin(pi * ft) * 0.35;
            final children = <Widget>[];

            if (f.matched) {
              final pt = ((t - 0.5) / 0.5).clamp(0.0, 1.0);
              final scale = pt < 0.35
                  ? 1 + 0.45 * Curves.easeOut.transform(pt / 0.35)
                  : 1.45 * (1 - Curves.easeIn.transform((pt - 0.35) / 0.65));
              final fade = pt < 0.5 ? 1.0 : 1 - (pt - 0.5) / 0.5;
              final spots = <Rect>[for (final g in f.ghosts) g.rect, f.to];
              final syms = <String>[for (final g in f.ghosts) g.symbol, f.symbol];
              for (var i = 0; i < spots.length; i++) {
                final r = spots[i];
                if (i < f.ghosts.length) {
                  children.add(Positioned.fromRect(
                    rect: r,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF4A2A10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ));
                }
                final sz = r.width * 0.95;
                final tileCenter = (i == spots.length - 1 && pt == 0) ? center : r.center;
                if (pt > 0 || i < f.ghosts.length) {
                  children.add(Positioned(
                    left: tileCenter.dx - sz / 2,
                    top: tileCenter.dy - sz / 2,
                    width: sz,
                    height: sz,
                    child: Opacity(
                      opacity: fade.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: pt > 0 ? scale : 1.0,
                        child: _TileFace(symbol: syms[i], size: sz, small: true),
                      ),
                    ),
                  ));
                }
                if (pt > 0) {
                  children.add(Positioned.fill(
                    child: CustomPaint(painter: _BurstPainter(r.center, pt)),
                  ));
                }
              }
              if (pt == 0) {
                children.add(_flying(center, size, angle, arc, f));
              }
            } else {
              children.add(_flying(center, size, angle, arc, f));
            }
            return Stack(children: children);
          },
        ),
      ),
    );
  }

  Widget _flying(Offset center, double size, double angle, double arc, _Flight f) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2 - arc,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: angle,
        child: _TileFace(symbol: f.symbol, size: size, lifted: !f.springBack, small: size < 48),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.center, this.t);
  final Offset center;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - t).clamp(0.0, 1.0);
    canvas.drawCircle(
      center,
      14 + 34 * t,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * fade + 0.5
        ..color = const Color(0xFFFFD34D).withValues(alpha: fade),
    );
    final p = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * 2 * pi / 10 + 0.3;
      final d = 10 + 40 * Curves.easeOut.transform(t);
      p.color = (i.isEven ? const Color(0xFFFFE27A) : const Color(0xFFFF9F43))
          .withValues(alpha: fade);
      canvas.drawCircle(center + Offset(cos(a), sin(a)) * d, 3.2 * fade + 0.6, p);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.center != center;
}

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
  });

  @override
  State<TileMatchGameScreen> createState() => _TileMatchGameScreenState();
}

class _Bot {
  _Bot({required this.name, required this.avatar, required this.speed});

  final String name;
  final String avatar;
  final double speed;
  double progress = 0;
  bool finished = false;

  /// Online racers: socket id and race state (playing, won, lost, left).
  String id = '';
  String state = 'playing';

  /// Teammates only: paused, waiting for the player's help.
  bool needsHelp = false;

  /// Teammates only: out of the round after being stuck too long.
  bool out = false;
  int helpTicksLeft = 0;
}

class _TileMatchGameScreenState extends State<TileMatchGameScreen>
    with TickerProviderStateMixin {
  static const Color _sand = Color(0xFFF3DFAE);
  static const Color _sandDeep = Color(0xFFE9CD93);
  static const Color _woodDark = Color(0xFF6E3B17);
  static const Color _woodMid = Color(0xFF9C5E28);
  static const Color _ink = Color(0xFF3E2A15);
  static const Color _teamGreen = Color(0xFF4E9B47);
  static const Color _enemyRed = Color(0xFFC0533F);

  final Random _rng = Random();

  // ---- motion state
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _storageKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();
  final List<GlobalKey> _traySlotKeys =
      List<GlobalKey>.generate(TripleTileEngine.trayLimit, (_) => GlobalKey());
  final List<_Flight> _flights = <_Flight>[];
  int _flightSeq = 0;
  int _roundNo = 0;
  final Set<int> _hiddenBoard = <int>{};
  final Set<int> _hiddenTray = <int>{};
  int? _pressedId;
  BoardTile? _dragTile;
  Offset _dragPos = Offset.zero;
  Offset _dragGrab = Offset.zero;
  double _dragTilt = 0;
  double _boardCell = 50;
  final Offset _boardOrigin = Offset.zero;

  late TripleTileEngine _engine;
  bool _menuOpen = false;
  int _secondsLeft = 0;
  Timer? _clock;
  Timer? _raceTimer;
  Timer? _hintTimer;
  Timer? _helpTimer;

  List<_Bot> _opponents = <_Bot>[];
  List<_Bot> _mates = <_Bot>[];
  bool _hammerMode = false;
  int? _armedStorage;
  BoardTile? _hintTile;

  bool _roundOver = false;
  bool _won = false;
  String _endReason = '';
  int _rank = 6;

  // ---- tutorial + online race state
  TileMatchOnline? _net;
  bool _netActive = false; // the server answered our join
  bool _netGaveUp = false; // no answer: play offline against bots
  Timer? _netTimer;
  Timer? _stateTimer;
  Timer? _countdownTimer;
  bool _stateDirty = false;
  bool _tutorialMode = false;
  bool _tutorialPending = false;
  bool _tutorialDone = false;
  bool _tutorialOverlay = false;
  bool _waiting = true;
  int _readyCount = 0;
  int _readyTotal = 0;
  int _countdown = 0;
  bool _raceStarted = false;
  int _raceSeed = 0;
  int _raceSeconds = 1200;
  String _myId = '';
  String _role = 'player';
  List<Map<String, dynamic>> _roster = <Map<String, dynamic>>[];

  /// True when the server says this race can be replayed: the rematch button
  /// then sends everyone back to the room lobby instead of starting a game.
  bool _canRematch = false;
  bool _backToLobbyPending = false;

  /// The finished race is recorded once per race on each device.
  bool _recordedResult = false;
  bool _spectating = false;
  String _watchId = '';
  TripleTileEngine? _specEngine;
  Map<String, dynamic>? _baseSnap;
  List<Map<String, dynamic>>? _finalRanks;

  bool get _online => widget.roomCode.isNotEmpty;

  /// The board shown on screen: our own, or the player we are watching.
  TripleTileEngine get _view =>
      (_spectating && _specEngine != null) ? _specEngine! : _engine;

  // Team-rescue state.
  bool _stuck = false;
  bool _stuckNoMates = false;
  int _stuckSecondsLeft = 0;

  int _lastCoins = 0;
  int _ticks = 0;
  final List<BoardTile?> _storageSnapshot = List<BoardTile?>.filled(
    TripleTileEngine.storageSlots,
    null,
  );
  final List<int> _storageAge = List<int>.filled(
    TripleTileEngine.storageSlots,
    0,
  );

  bool get _isArabic => !widget.currentLanguage.toLowerCase().startsWith('en');

  static const Map<String, String> _ar = <String, String>{
    'orders': 'قائمة الطلبات',
    'tutorial': 'تعليمي',
    'tipTap': 'اضغط على بلاطة منوّرة (مش معتمة) عشان تنزل الشريط ⬇️',
    'tipMatch': 'اجمع 3 بلاطات شبه بعض في الشريط وهتختفي ✨',
    'tipCovered': 'البلاطات المعتمة عليها بلاطات تانية، فضّي اللي فوقها الأول',
    'tipTools': 'المطرقة والتراجع والخلط والتلميح بيساعدوك لما تتعلق 🔨',
    'tutorialDone': 'خلصت التدريب! 🎉',
    'tutorialDoneBody': 'الليفل الكبير فيه بلاطات كتير فوق بعض. يلا نبدأ!',
    'startRace': 'يلا نبدأ',
    'skip': 'تخطي',
    'waitingPlayers': 'في انتظار باقي اللاعبين',
    'connecting': 'بنتصل بالسيرفر…',
    'watchOthers': 'اتفرج على الباقي 👀',
    'watching': 'بتتفرج على',
    'switchHint': 'اضغط على لاعب فوق عشان تتنقل بينهم',
    'standings': 'الترتيب النهائي',
    'firstDone': 'خلّص أول واحد 🏆',
    'playerLeft': 'خرج من السباق',
    'raceOver': 'السباق خلص',
    'offlineMode': 'السيرفر مردش، هتلعب ضد بوتات',
    'storage': 'المستودع العام',
    'level': 'المستوى',
    'you': 'أنت',
    'yourTeam': 'فريقك',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'كسبت! 🏆',
    'lost': 'خسرت',
    'timeUp': 'خلص الوقت',
    'trayFull': 'الشريط اتملى',
    'noHelpReason': 'الشريط اتملى',
    'enemyWonReason': 'حد من فريق الخصم خلّص لوحته الأول',
    'mateWonReason': 'زميلك خلّص لوحته الأول، الفريق كله كسب!',
    'playAgain': 'من جديد',
    'rematch': 'لعبة تانية 🔁',
    'rematchWaiting': 'بنجهز اللعبة التانية…',
    'rematchUnavailable': 'السيرفر مش بيدعم اللعبة التانية دلوقتي',
    'nextLevel': 'المستوى اللي بعده',
    'exit': 'خروج',
    'blocked': 'البلاطة دي مغطّاة، شيل اللي فوقها الأول',
    'storageFull': 'المستودع مليان',
    'noCharges': 'مفيش استخدامات فاضلة',
    'storageHint': 'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
    'hammerMode': 'وضع المطرقة: اختار بلاطة تشيلها',
    'undo': 'تراجع',
    'hammer': 'مطرقة',
    'shuffle': 'خلط',
    'hint': 'تلميح',
    'stuckTitle': 'الشريط اتملى!',
    'stuckWait': 'مستنيين حد من فريقك يساعدك…',
    'stuckNoMates': 'مفيش حد في فريقك يقدر يساعدك!',
    'giveUp': 'استسلم',
    'luckCard': 'بعتتلك ورقة الحظ 🍀 وفرّغت خانة',
    'emptied': 'فرّغتلك منطقة التجميع ✨',
    'gift': 'بعتتلك بلاطة في المستودع 🎁',
    'tookTile': 'خدت بلاطة من المستودع',
    'helpMe': 'ساعدني!',
    'helpedMate': 'ساعدت زميلك، كملوا 💪',
    'mateOut': 'خرج من الجولة',
    'orderReward': 'مكافأة الطلب',
  };

  static const Map<String, String> _en = <String, String>{
    'orders': 'Orders',
    'tutorial': 'Tutorial',
    'tipTap': 'Tap a bright tile (not dimmed) to send it down to the tray ⬇️',
    'tipMatch': 'Collect 3 identical tiles in the tray and they vanish ✨',
    'tipCovered': 'Dimmed tiles have tiles on top. Clear the ones above first',
    'tipTools': 'Hammer, undo, shuffle and hint help when you get stuck 🔨',
    'tutorialDone': 'Tutorial complete! 🎉',
    'tutorialDoneBody': 'The big level has loads of stacked tiles. Let us start!',
    'startRace': 'Start',
    'skip': 'Skip',
    'waitingPlayers': 'Waiting for the other players',
    'connecting': 'Connecting to the server…',
    'watchOthers': 'Watch the others 👀',
    'watching': 'Watching',
    'switchHint': 'Tap a player above to switch between them',
    'standings': 'Final standings',
    'firstDone': 'finished first 🏆',
    'playerLeft': 'left the race',
    'raceOver': 'Race over',
    'offlineMode': 'No answer from the server, playing against bots',
    'storage': 'Public storage',
    'level': 'Level',
    'you': 'You',
    'yourTeam': 'Your team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'trayFull': 'The tray filled up',
    'noHelpReason': 'The tray filled up',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason': 'Your teammate cleared their board first - the whole team wins!',
    'playAgain': 'Play again',
    'rematch': 'Rematch 🔁',
    'rematchWaiting': 'Getting the next game ready…',
    'rematchUnavailable': 'This server does not support a rematch yet',
    'nextLevel': 'Next level',
    'exit': 'Exit',
    'blocked': 'That tile is covered. Clear the tiles on top first.',
    'storageFull': 'Storage is full',
    'noCharges': 'No charges left',
    'storageHint': 'Tap a storage slot then a tile, or long-press a tile',
    'hammerMode': 'Hammer: pick a tile to remove',
    'undo': 'Undo',
    'hammer': 'Hammer',
    'shuffle': 'Shuffle',
    'hint': 'Hint',
    'stuckTitle': 'Tray is full!',
    'stuckWait': 'Waiting for a teammate to help you…',
    'stuckNoMates': 'No teammate can help you!',
    'giveUp': 'Give up',
    'luckCard': 'sent you a luck card 🍀 and freed a slot',
    'emptied': 'emptied your collection area ✨',
    'gift': 'dropped a tile in the storage for you 🎁',
    'tookTile': 'took a tile from the storage',
    'helpMe': 'Help me!',
    'helpedMate': 'You helped your teammate, keep going 💪',
    'mateOut': 'is out of the round',
    'orderReward': 'order reward',
  };

  String _t(String key) => (_isArabic ? _ar : _en)[key] ?? key;

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    // Placeholder board so the first frame has something to draw; the real
    // round starts in _boot once we know about the tutorial and the server.
    _engine = TripleTileEngine(level: TripleTileLevel.tutorialLevel(), seed: 1);
    _boot();
  }

  Future<void> _boot() async {
    var seen = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      seen = prefs.getBool('tile_match_tutorial_done') ?? false;
    } catch (_) {}
    if (!mounted) return;
    _tutorialPending = !seen;
    if (_online) {
      final net = TileMatchOnline(
        roomCode: widget.roomCode,
        socket: SocketService.socket,
      );
      _net = net;
      _wireNet(net);
      net.attach();
      SocketService.ensureConnected();
      net.join();
      _netTimer = Timer(const Duration(seconds: 6), () {
        if (!mounted || _netActive) return;
        setState(() => _netGaveUp = true);
        if (_waiting) {
          _toast(_t('offlineMode'));
          _startOfflineRace();
        }
      });
    }
    if (_tutorialPending) {
      _startTutorial();
    } else if (!_online) {
      _startOfflineRace();
    }
    // Online without tutorial: stay on the waiting screen until init + go.
  }

  void _startTutorial() {
    setState(() {
      _waiting = false;
      _startRound(lvl: TripleTileLevel.tutorialLevel());
    });
  }

  void _startOfflineRace() {
    setState(() {
      _waiting = false;
      _raceStarted = true;
      _startRound(lvl: TripleTileLevel.grand());
    });
  }

  void _completeTutorial() {
    if (_tutorialOverlay) return;
    _clock?.cancel();
    SharedPreferences.getInstance()
        .then((p) => p.setBool('tile_match_tutorial_done', true))
        .catchError((_) => true);
    setState(() {
      _tutorialOverlay = true;
      _roundOver = true;
    });
  }

  /// Tutorial finished (or skipped): join the real race.
  void _afterTutorial() {
    setState(() {
      _tutorialOverlay = false;
      _tutorialMode = false;
      _tutorialDone = true;
      _tutorialPending = false;
      _roundOver = false;
    });
    if (_netActive && _role == 'player') {
      _net?.ready();
      setState(() => _waiting = true);
    } else if (_online && !_netGaveUp) {
      setState(() => _waiting = true); // init or go will move us on
    } else {
      _startOfflineRace();
    }
  }

  void _wireNet(TileMatchOnline net) {
    net.onInit = (m) {
      if (!mounted || _netGaveUp) return;
      _netTimer?.cancel();
      final players = (m['players'] is List)
          ? (m['players'] as List)
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList()
          : <Map<String, dynamic>>[];
      setState(() {
        _netActive = true;
        _myId = (m['me'] ?? '').toString();
        _role = (m['role'] ?? 'player').toString();
        _raceSeed = ((m['seed'] ?? 1) as num).toInt();
        _raceSeconds = ((m['durationSec'] ?? 1200) as num).toInt();
        _roster = players;
        _readyTotal = players.length;
      });
      if (_role == 'spectator') {
        setState(() => _waiting = true);
      } else if (!_tutorialPending || _tutorialDone) {
        net.ready();
        setState(() => _waiting = true);
      }
    };
    net.onReadyCount = (m) {
      if (!mounted) return;
      setState(() {
        _readyCount = ((m['ready'] ?? 0) as num).toInt();
        _readyTotal = ((m['total'] ?? 0) as num).toInt();
      });
    };
    net.onGo = (m) {
      if (!mounted || !_netActive || _raceStarted) return;
      _raceSeed = ((m['seed'] ?? _raceSeed) as num).toInt();
      _raceSeconds = ((m['durationSec'] ?? _raceSeconds) as num).toInt();
      final ms = ((m['goInMs'] ?? 3000) as num).toInt();
      _clock?.cancel();
      setState(() {
        _tutorialMode = false;
        _tutorialOverlay = false;
        _roundOver = false;
        _waiting = false;
        _countdown = max(1, (ms / 1000).ceil());
      });
      _countdownTimer?.cancel();
      _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        if (_countdown <= 1) {
          t.cancel();
          setState(() => _countdown = 0);
          _startOnlineRace();
        } else {
          setState(() => _countdown -= 1);
        }
      });
    };
    net.onProgress = (id, progress) {
      if (!mounted) return;
      final bot = _opponents.where((b) => b.id == id).toList();
      if (bot.isEmpty) return;
      setState(() => bot.first.progress = progress);
    };
    net.onPlayerDone = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final state = (m['state'] ?? '').toString();
      final bots = _opponents.where((b) => b.id == id).toList();
      if (bots.isEmpty) return;
      final bot = bots.first;
      setState(() {
        bot.state = state;
        if (state == 'won') {
          bot.progress = 1;
          bot.finished = true;
        } else {
          bot.finished = true;
          bot.out = state == 'left';
        }
      });
      if (state == 'left') _toast('${bot.name} ${_t('playerLeft')}');
      if (_spectating && _watchId == id) _pickNextToWatch();
    };
    net.onWinner = (m) {
      if (!mounted) return;
      if ((m['id'] ?? '').toString() == _myId) return;
      _toast('${m['name'] ?? ''} ${_t('firstDone')}');
    };
    net.onResult = (ranks) {
      if (!mounted) return;
      final mine = ranks.where((r) => r['id'] == _myId).toList();
      setState(() {
        _finalRanks = ranks;
        if (mine.isNotEmpty) _rank = ((mine.first['rank'] ?? _rank) as num).toInt();
        _spectating = false;
        _roundOver = true;
        _tutorialOverlay = false;
      });
      if (_netActive && !_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: _rank == 1);
      }
    };
    net.onResultData = (m) {
      if (!mounted) return;
      if (m['canRematch'] == true && !_canRematch) {
        setState(() => _canRematch = true);
      }
    };
    net.onEmote = (m) {
      if (!mounted) return;
      final emoji = (m['emoji'] ?? '').toString();
      if (emoji.isEmpty) return;
      final name = (m['name'] ?? '').toString();
      _toast(name.isEmpty ? emoji : '$emoji $name');
    };
    net.onLobby = (m) {
      if (!mounted) return;
      final status = (m['status'] ?? '').toString();
      if (status != 'lobby') return;
      // Only a room that has already raced can fall back to its lobby.
      if (!_raceStarted && !_roundOver) return;
      _returnToLobby(m);
    };
    net.onSnap = (id, snap) {
      if (!mounted || !_spectating || id != _watchId || _specEngine == null) return;
      setState(() {
        if (snap != null) {
          _specEngine!.applySnapshot(snap);
        } else if (_baseSnap != null) {
          _specEngine!.applySnapshot(_baseSnap!);
        }
      });
    };
  }

  String get _myRosterName {
    for (final r in _roster) {
      if ((r['id'] ?? '').toString() == _myId) {
        final name = (r['name'] ?? '').toString().trim();
        if (name.isNotEmpty) return name;
      }
    }
    return '';
  }

  /// Rematch: asks the server to put the room back in its lobby. Nothing here
  /// starts a game; every player lands on the pre-game page and the host
  /// presses Start when everyone is ready.
  void _requestRematchOnline() {
    if (!_netActive || !_canRematch) return;
    _net?.lobbyReset();
    _toast(_t('rematchWaiting'));
    Timer(const Duration(seconds: 5), () {
      if (!mounted || _backToLobbyPending) return;
      _toast(_t('rematchUnavailable'));
    });
  }

  void _returnToLobby(Map<String, dynamic> lobby) {
    if (!mounted || _backToLobbyPending) return;
    _backToLobbyPending = true;
    // Detach before the lobby screen attaches: socket.io's off() clears every
    // handler for an event, so detaching afterwards would kill its listeners.
    _net?.detach();
    final players = (lobby['players'] is List)
        ? (lobby['players'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : _roster;
    final hostId = (lobby['hostId'] ?? '').toString();
    final maxPlayers = ((lobby['maxPlayers'] ?? 4) as num).toInt();
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => TileMatchLobbyScreen(
          roomCode: widget.roomCode,
          playerName: _myRosterName,
          isHost: hostId.isNotEmpty && hostId == _myId,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          initialPlayers: players,
          initialHostId: hostId,
          initialMaxPlayers: maxPlayers,
        ),
      ),
    );
  }

  static const List<String> _emoteChoices = <String>[
    '👍',
    '😂',
    '😮',
    '😡',
    '😭',
    '🔥',
  ];

  void _sendEmote(String emoji) {
    if (!_netActive) return;
    _net?.emote(emoji);
    WePlayService.record('react');
  }

  /// A small strip of quick reactions on the side of the board. It only shows
  /// during an online race, and the server sends them to everyone in the room.
  Widget _buildEmoteBar() {
    return Positioned(
      right: 6,
      bottom: 120,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final emoji in _emoteChoices)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: GestureDetector(
                onTap: () => _sendEmote(emoji),
                child: Container(
                  width: 34,
                  height: 30,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 16)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  void _startOnlineRace() {
    if (_raceStarted) return;
    setState(() {
      _raceStarted = true;
      _startRound(lvl: TripleTileLevel.grand(), seed: _raceSeed);
      _baseSnap = _engine.snapshot();
      if (_role == 'spectator') {
        _clock?.cancel();
        _roundOver = false;
      }
    });
    if (_role == 'spectator') _startSpectating();
  }

  // -------------------------------------------------------------- spectating

  void _startSpectating() {
    final candidates = _opponents.where((b) => b.state == 'playing').toList();
    final target = candidates.isNotEmpty
        ? candidates.first
        : (_opponents.isNotEmpty ? _opponents.first : null);
    if (target == null) return;
    setState(() => _spectating = true);
    _watch(target.id);
  }

  void _watch(String id) {
    if (id.isEmpty || _net == null) return;
    final level = TripleTileLevel.grand();
    _specEngine ??= TripleTileEngine(level: level, seed: _raceSeed);
    if (_baseSnap != null) _specEngine!.applySnapshot(_baseSnap!);
    setState(() => _watchId = id);
    _net!.watch(id);
  }

  void _pickNextToWatch() {
    final next = _opponents.where((b) => b.state == 'playing').toList();
    if (next.isNotEmpty) _watch(next.first.id);
  }

  // ------------------------------------------------------------- state push

  void _pushState() {
    if (!_netActive || !_raceStarted || _tutorialMode || _spectating) return;
    _stateDirty = true;
    _stateTimer ??= Timer(const Duration(milliseconds: 150), () {
      _stateTimer = null;
      _flushState();
    });
  }

  void _flushState() {
    if (!_stateDirty || !_netActive) return;
    _stateDirty = false;
    _net?.sendState(
      cleared: _engine.cleared,
      total: _engine.totalTiles,
      snap: _engine.snapshot(),
    );
  }

  @override
  void dispose() {
    _netTimer?.cancel();
    _stateTimer?.cancel();
    _countdownTimer?.cancel();
    if (_net != null) {
      // A rematch already detached and must not leave the room: the player
      // stays in it for the next game.
      if (!_backToLobbyPending) {
        _net!.leave();
        _net!.detach();
      }
    }
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();
    _bg.dispose();
    super.dispose();
  }

  void _startRound({TripleTileLevel? lvl, int? seed}) {
    _clock?.cancel();
    _raceTimer?.cancel();
    _hintTimer?.cancel();
    _helpTimer?.cancel();

    _roundNo++;
    _flights.clear();
    _hiddenBoard.clear();
    _hiddenTray.clear();
    _dragTile = null;
    final level = lvl ?? TripleTileLevel.grand();
    _tutorialMode = level.tutorial;
    _engine = TripleTileEngine(level: level, seed: seed);
    _secondsLeft = (_netActive && !level.tutorial && _raceStarted)
        ? _raceSeconds
        : level.seconds;
    _finalRanks = null;
    _spectating = false;
    _roundOver = false;
    _won = false;
    _endReason = '';
    _rank = 6;
    _hammerMode = false;
    _armedStorage = null;
    _hintTile = null;
    _stuck = false;
    _stuckNoMates = false;
    _stuckSecondsLeft = 0;
    _lastCoins = 0;
    _ticks = 0;
    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      _storageSnapshot[i] = null;
      _storageAge[i] = 0;
    }
    if (level.tutorial) {
      _opponents = <_Bot>[];
    } else if (_netActive) {
      const avatars = <String>['🦊', '🦁', '🐺'];
      final others =
          _roster.where((r) => (r['id'] ?? '').toString() != _myId).toList();
      _opponents = <_Bot>[
        for (var i = 0; i < others.length; i++)
          _Bot(
            name: (others[i]['name'] ?? '').toString(),
            avatar: avatars[i % avatars.length],
            speed: 0,
          )..id = (others[i]['id'] ?? '').toString(),
      ];
    } else {
      _opponents = _buildOpponents(level);
    }
    _mates = <_Bot>[];

    if (!level.tutorial) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      setState(() {
        _secondsLeft -= 1;
        if (_stuckNoMates && _engine.isStuck) {
          _stuckSecondsLeft -= 1;
          if (_stuckSecondsLeft <= 0) {
            _engine.giveUp();
            lostNoHelp = true;
          }
        }
      });
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
      });
    }

    if (!level.tutorial && !_netActive) {
      _raceTimer = Timer.periodic(const Duration(milliseconds: 850), (timer) {
        if (!mounted || _roundOver) {
          timer.cancel();
          return;
        }
        _raceTick();
      });
    }

    setState(() {});
  }

  List<_Bot> _buildOpponents(TripleTileLevel level) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15;
    return List<_Bot>.generate(3, (index) {
      return _Bot(
        name: names[index],
        avatar: avatars[index],
        speed: (0.75 + _rng.nextDouble() * 0.5) / pace,
      );
    });
  }

  void _raceTick() {
    _ticks += 1;
    var enemyWon = false;
    var mateWon = false;
    final messages = <String>[];
    setState(() {
      for (final bot in _opponents) {
        if (bot.finished) continue;
        final step = bot.speed * (0.55 + _rng.nextDouble() * 1.05);
        bot.progress = (bot.progress + step).clamp(0.0, 1.0);
        if (bot.progress >= 1) {
          bot.finished = true;
          enemyWon = true;
        }
      }
      for (final mate in _mates) {
        if (mate.finished || mate.out) continue;
        if (mate.needsHelp) {
          mate.helpTicksLeft -= 1;
          if (mate.helpTicksLeft <= 0) {
            mate.needsHelp = false;
            mate.out = true;
            messages.add('${mate.name} ${_t('mateOut')}');
          }
          continue;
        }
        final step = mate.speed * (0.55 + _rng.nextDouble() * 1.05);
        mate.progress = (mate.progress + step).clamp(0.0, 1.0);
        if (mate.progress >= 1) {
          mate.finished = true;
          mateWon = true;
        }
      }
      messages.addAll(_teamEvents());
    });
    for (final message in messages) {
      _toast(message);
    }
    if (mateWon) {
      _finish(won: true, reason: _t('mateWonReason'));
    } else if (enemyWon) {
      _finish(won: false, reason: _t('enemyWonReason'));
    }
  }

  /// Simulated teammates using the shared storage and asking for help.
  /// Runs inside the race tick's setState; returns toast messages.
  List<String> _teamEvents() {
    final messages = <String>[];
    if (_roundOver || _engine.isOver || _engine.isStuck) return messages;

    for (var i = 0; i < TripleTileEngine.storageSlots; i++) {
      final tile = _engine.storage[i];
      if (identical(tile, _storageSnapshot[i])) {
        _storageAge[i] += 1;
      } else {
        _storageSnapshot[i] = tile;
        _storageAge[i] = 0;
      }
    }

    final active = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    if (active.isEmpty) return messages;

    // A teammate drops a helpful tile into the public storage.
    if (_rng.nextDouble() < 0.05) {
      final symbol = _engine.mostNeededSymbol() ?? _randomBoardSymbol();
      if (symbol != null) {
        final mate = active[_rng.nextInt(active.length)];
        if (_engine.teammateDeposit(symbol, mate.name) != null) {
          messages.add('${mate.name} ${_t('gift')}');
        }
      }
    }

    // A teammate borrows a tile that sat in the storage too long.
    for (var i = 0; i < _engine.storage.length; i++) {
      if (_engine.storage[i] != null &&
          _storageAge[i] > 22 &&
          _rng.nextDouble() < 0.3) {
        final mate = active[_rng.nextInt(active.length)];
        _engine.teammateTake(i);
        messages.add('${mate.name} ${_t('tookTile')}');
        break;
      }
    }

    // A teammate gets stuck and asks the player for help.
    if (_ticks > 25 &&
        !_mates.any((m) => m.needsHelp) &&
        _rng.nextDouble() < 0.012) {
      final candidates = _mates.where((m) => !m.out && !m.finished).toList();
      if (candidates.isNotEmpty) {
        final mate = candidates[_rng.nextInt(candidates.length)];
        mate.needsHelp = true;
        mate.helpTicksLeft = 18;
      }
    }
    return messages;
  }

  String? _randomBoardSymbol() {
    final onBoard = _engine.tiles.where((t) => t.onBoard).toList();
    if (onBoard.isEmpty) return null;
    return onBoard[_rng.nextInt(onBoard.length)].symbol;
  }

  void _finish({required bool won, required String reason}) {
    if (_roundOver) return;
    _clock?.cancel();
    _raceTimer?.cancel();
    _helpTimer?.cancel();
    if (_tutorialMode) {
      if (won) {
        _completeTutorial();
      } else {
        setState(() => _startRound(lvl: TripleTileLevel.tutorialLevel()));
      }
      return;
    }
    unawaited(won ? TileMatchSfx.win() : TileMatchSfx.fail());
    if (_netActive && _raceStarted) {
      _stateTimer?.cancel();
      _stateTimer = null;
      _stateDirty = true;
      _flushState();
      _net?.finished(
        won: won,
        cleared: _engine.cleared,
        total: _engine.totalTiles,
      );
    }
    final playerProgress = won ? 1.0 : _engine.progress;
    final everyone = <_Bot>[..._opponents, ..._mates];
    final ahead = everyone
        .where((b) => b.progress > playerProgress + 0.001)
        .length;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = won;
      _endReason = reason;
      _rank = (ahead + 1).clamp(1, 6);
    });
  }

  void _onStuck() {
    _helpTimer?.cancel();
    final helpers = _mates
        .where((m) => !m.out && !m.needsHelp && !m.finished)
        .toList();
    setState(() {
      _stuck = true;
      _stuckNoMates = helpers.isEmpty;
      _stuckSecondsLeft = 6;
    });
    if (helpers.isEmpty) return;

    final helper = helpers[_rng.nextInt(helpers.length)];
    final delay = Duration(milliseconds: 2600 + _rng.nextInt(2600));
    _helpTimer = Timer(delay, () {
      if (!mounted || !_engine.isStuck || _roundOver) return;
      final empty = _engine.tray.length >= 6 && _rng.nextBool();
      final outcome = empty
          ? _engine.rescueByEmptyingTray()
          : _engine.rescueWithLuckCard();
      if (outcome.kind == MoveKind.rescued) {
        setState(() {
          _stuck = false;
          _stuckNoMates = false;
        });
        _toast(empty
            ? '${helper.name} ${_t('emptied')}'
            : '${helper.name} ${_t('luckCard')}');
      }
    });
  }

  // ------------------------------------------------------------- interaction

  void _afterMove(MoveOutcome outcome) {
    if (!mounted) return;
    setState(() {
      if (outcome.kind == MoveKind.matched || outcome.kind == MoveKind.moved) {
        _hammerMode = false;
        _armedStorage = null;
        _hintTile = null;
      }
    });

    if (outcome.kind == MoveKind.matched) {
      unawaited(TileMatchSfx.match());
    } else if (outcome.kind == MoveKind.moved) {
      unawaited(TileMatchSfx.tap());
    }

    switch (outcome.kind) {
      case MoveKind.blocked:
        _toast(_t('blocked'));
      case MoveKind.storageFull:
        _toast(_t('storageFull'));
      case MoveKind.noCharges:
        _toast(_t('noCharges'));
      case MoveKind.stuck:
        _onStuck();
      case MoveKind.trayFull:
        if (_engine.status == MoveKind.lost) {
          _finish(won: false, reason: _t('trayFull'));
        }
      case MoveKind.won:
        _finish(won: true, reason: _t('won'));
      default:
        break;
    }

    // A finished order pays the whole team: call it out when coins jump.
    if (_engine.coins > _lastCoins) {
      final gained = _engine.coins - _lastCoins;
      _toast('+$gained 🪙 ${_t('orderReward')}');
    }
    _lastCoins = _engine.coins;

    if (_engine.status == MoveKind.won && !_roundOver) {
      _finish(won: true, reason: _t('won'));
    }
    if (_engine.status == MoveKind.lost && !_roundOver) {
      _finish(won: false, reason: _t('trayFull'));
    }
    _pushState();
  }

  void _onTileTap(BoardTile tile) {
    if (_roundOver || _stuck) return;

    if (_hammerMode) {
      _afterMove(_engine.useHammer(tile.id));
      return;
    }

    final armed = _armedStorage;
    if (armed != null) {
      _afterMove(_engine.sendToStorage(tile.id));
      return;
    }

    _moveTileToTray(tile, _tileRect(tile));
  }

  // ------------------------------------------------------------- motion

  Rect? _rectOf(GlobalKey key) {
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null || box == null || !box.attached) return null;
    final topLeft = stackBox.globalToLocal(box.localToGlobal(Offset.zero));
    return topLeft & box.size;
  }

  Rect _tileRect(BoardTile tile) {
    final o = _rectOf(_boardKey)?.topLeft ?? _boardOrigin;
    return Rect.fromLTWH(
      o.dx + _boardOffset.dx + tile.x * _boardCell,
      o.dy + _boardOffset.dy + tile.y * _boardCell,
      _boardCell,
      _boardCell,
    );
  }

  Offset _boardOffset = Offset.zero;

  void _launch(_Flight f) {
    setState(() => _flights.add(f));
  }

  void _endFlight(_Flight f) {
    if (!mounted) return;
    setState(() {
      _flights.remove(f);
      _hiddenTray.removeAll(f.hideTray);
      _hiddenBoard.removeAll(f.hideBoard);
    });
  }

  /// Moves a board tile into the tray with a flying animation.
  void _moveTileToTray(BoardTile tile, Rect from) {
    if (_roundOver || _stuck) return;
    final before = _engine.tray.map((t) => t.id).toList();
    final symbol = tile.symbol;
    final outcome = _engine.tapTile(tile.id);
    final moved = outcome.kind == MoveKind.moved ||
        outcome.kind == MoveKind.matched ||
        (outcome.kind == MoveKind.stuck && _engine.tray.contains(tile)) ||
        (outcome.kind == MoveKind.trayFull && _engine.tray.contains(tile));
    if (moved) {
      final slotIdx = outcome.kind == MoveKind.matched
          ? min(
              TripleTileEngine.trayLimit - 1,
              outcome.matched
                      .where((t) => t.id != tile.id)
                      .map((t) => before.indexOf(t.id))
                      .fold<int>(-1, max) +
                  1,
            )
          : _engine.tray.indexOf(tile).clamp(0, TripleTileEngine.trayLimit - 1);
      final to = _rectOf(_traySlotKeys[slotIdx]);
      if (to != null) {
        final ghosts = <_Ghost>[];
        if (outcome.kind == MoveKind.matched) {
          for (final m in outcome.matched) {
            if (m.id == tile.id) continue;
            final i = before.indexOf(m.id);
            final r = i < 0 ? null : _rectOf(_traySlotKeys[i]);
            if (r != null) ghosts.add(_Ghost(m.symbol, r));
          }
        }
        final f = _Flight(
          id: _flightSeq++,
          symbol: symbol,
          from: from,
          to: to,
          matched: outcome.kind == MoveKind.matched,
          ghosts: ghosts,
        );
        if (!f.matched) _hiddenTray.add(tile.id);
        if (f.matched) {
          // Hold the old tray state visually until the burst finishes.
        }
        f.hideTray.add(tile.id);
        _launch(f);
      }
    }
    _afterMove(outcome);
  }

  void _onDragStart(BoardTile tile, DragStartDetails d) {
    if (_roundOver || _stuck || _hammerMode || tile.covered) return;
    final stackBox = _stackKey.currentContext?.findRenderObject() as RenderBox?;
    if (stackBox == null) return;
    final local = stackBox.globalToLocal(d.globalPosition);
    final r = _tileRect(tile);
    setState(() {
      _dragTile = tile;
      _dragPos = local;
      _dragGrab = local - r.center;
      _dragTilt = 0;
      _hiddenBoard.add(tile.id);
      _hintTile = null;
    });
  }

  void _onDragUpdate(DragUpdateDetails d) {
    if (_dragTile == null) return;
    setState(() {
      _dragPos += d.delta;
      _dragTilt = (d.delta.dx * 0.02).clamp(-0.25, 0.25);
    });
  }

  void _onDragEnd() {
    final tile = _dragTile;
    if (tile == null) return;
    final center = _dragPos - _dragGrab;
    final home = _tileRect(tile);
    final dragRect = Rect.fromCenter(
      center: center,
      width: _boardCell,
      height: _boardCell,
    );
    final trayRect = _rectOf(_trayKey);
    final storageRect = _rectOf(_storageKey);
    final boardRect = _rectOf(_boardKey);
    var toTray = false;
    var toStorage = false;
    if (trayRect != null && trayRect.inflate(30).contains(center)) {
      toTray = true;
    } else if (storageRect != null && storageRect.contains(center)) {
      toStorage = true;
    } else if (boardRect != null && center.dy > boardRect.bottom - _boardCell * 0.2) {
      toTray = true;
    } else if ((center - home.center).distance > _boardCell * 1.6) {
      toTray = true;
    }
    setState(() {
      _dragTile = null;
      _dragTilt = 0;
    });
    if (toStorage) {
      _hiddenBoard.remove(tile.id);
      final out = _engine.sendToStorage(tile.id);
      if (out.kind == MoveKind.moved) {
        _launch(_Flight(
          id: _flightSeq++,
          symbol: tile.symbol,
          from: dragRect,
          to: storageRect!.deflate(6),
          matched: false,
          ghosts: const <_Ghost>[],
        ));
      }
      _afterMove(out);
    } else if (toTray) {
      _hiddenBoard.remove(tile.id);
      _moveTileToTray(tile, dragRect);
    } else {
      // Not far enough: spring back home.
      final f = _Flight(
        id: _flightSeq++,
        symbol: tile.symbol,
        from: dragRect,
        to: home,
        matched: false,
        ghosts: const <_Ghost>[],
        springBack: true,
      );
      f.hideBoard.add(tile.id);
      _launch(f);
    }
  }

  void _onTileLongPress(BoardTile tile) {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.sendToStorage(tile.id));
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1400),
        backgroundColor: _ink,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 205),
      ),
    );
  }

  void _toggleHammer() {
    if (_roundOver) return;
    if (_engine.hammerCharges <= 0) {
      _toast(_t('noCharges'));
      return;
    }
    setState(() {
      _hammerMode = !_hammerMode;
      _armedStorage = null;
      if (_hammerMode) _toast(_t('hammerMode'));
    });
  }

  void _pressUndo() {
    if (_roundOver) return;
    final outcome = _engine.useUndo();
    if (_stuck && outcome.kind == MoveKind.undone) {
      _helpTimer?.cancel();
      setState(() {
        _stuck = false;
        _stuckNoMates = false;
      });
      _pushState();
      return;
    }
    _afterMove(outcome);
  }

  void _pressShuffle() {
    if (_roundOver || _stuck) return;
    _afterMove(_engine.useShuffle());
  }

  void _pressHint() {
    if (_roundOver || _stuck) return;
    final tile = _engine.hintTile();
    if (tile == null) return;
    setState(() {
      _hintTile = tile;
    });
    _hintTimer?.cancel();
    _hintTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted) return;
      setState(() => _hintTile = null);
    });
  }

  void _onStorageTap(int slot) {
    if (_roundOver || _stuck) return;
    if (slot >= _engine.unlockedStorage) {
      _toast(_t('storageFull'));
      return;
    }
    final tile = _engine.storage[slot];
    if (tile != null) {
      _afterMove(_engine.takeFromStorage(slot));
      return;
    }
    setState(() {
      _armedStorage = _armedStorage == slot ? null : slot;
      _hammerMode = false;
      if (_armedStorage != null) _toast(_t('storageHint'));
    });
  }

  void _onMateTap(_Bot mate) {
    if (_roundOver || !mate.needsHelp) return;
    setState(() {
      mate.needsHelp = false;
      mate.progress = (mate.progress + 0.08).clamp(0.0, 1.0);
    });
    _toast(_t('helpedMate'));
  }

  void _pressGiveUp() {
    if (!_stuck) return;
    _helpTimer?.cancel();
    _engine.giveUp();
    _finish(won: false, reason: _t('noHelpReason'));
  }

  // -------------------------------------------------------------- rendering

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _sand,
        body: Stack(
          key: _stackKey,
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: widget.isDarkMode
                        ? const <Color>[Color(0xFF3B2B1D), Color(0xFF241811)]
                        : const <Color>[Color(0xFFF9EBC6), _sandDeep],
                  ),
                ),
              ),
            ),
            Positioned.fill(
              // The desert scene animates at 60fps; without this boundary its
              // repaint drags every tile and shadow on screen along with it.
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DesertPainter(dark: widget.isDarkMode, t: _bg),
                ),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  _buildHeader(),
                  _buildMateStrip(),
                  if (_tutorialMode && !_roundOver) _buildTutorialTip(),
                  Expanded(
                    child: IgnorePointer(
                      ignoring: _spectating,
                      child: _buildBoard(),
                    ),
                  ),
                  IgnorePointer(ignoring: _spectating, child: _buildStorage()),
                  const SizedBox(height: 6),
                  IgnorePointer(ignoring: _spectating, child: _buildTray()),
                  const SizedBox(height: 8),
                  _spectating ? _buildSpectateBar() : _buildPowerUps(),
                  const SizedBox(height: 8),
                ],
              ),
            ),
            ..._buildMotionLayer(),
            if (_stuck && !_roundOver) _buildStuckOverlay(),
            if (_roundOver && !_spectating && !_tutorialMode) _buildResultOverlay(),
            if (_netActive && !_roundOver) _buildEmoteBar(),
            if (_tutorialOverlay) _buildTutorialDoneOverlay(),
            if (_waiting) _buildWaitingOverlay(),
            if (_countdown > 0) _buildCountdownOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    // The reference keeps the order card on the left and the racers on the
    // right in both languages, so this row stays LTR.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            _buildOrderCard(),
            const SizedBox(width: 8),
            Expanded(child: _buildOpponentRow()),
            _buildMenuButton(),
          ],
        ),
      ),
    );
  }

  /// The game menu: three lines instead of three dots, opening a small card
  /// with sound, the rules and the way out.
  Widget _buildMenuButton() {
    return PopupMenuButton<String>(
      tooltip: _isArabic ? 'القائمة' : 'Menu',
      offset: const Offset(0, 42),
      color: Colors.white,
      elevation: 10,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onOpened: () => setState(() => _menuOpen = true),
      onCanceled: () => setState(() => _menuOpen = false),
      onSelected: (value) {
        setState(() => _menuOpen = false);
        if (value == 'sound') {
          setState(() => TileMatchSfx.enabled = !TileMatchSfx.enabled);
          if (TileMatchSfx.enabled) unawaited(TileMatchSfx.tap());
        } else if (value == 'rules') {
          _openRules();
        } else if (value == 'exit') {
          Navigator.of(context).maybePop();
        }
      },
      itemBuilder: (context) => <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'sound',
          child: _menuRow(
            TileMatchSfx.enabled
                ? Icons.volume_up_rounded
                : Icons.volume_off_rounded,
            _isArabic ? 'الصوت' : 'Sound',
            on: TileMatchSfx.enabled,
          ),
        ),
        PopupMenuItem<String>(
          value: 'rules',
          child: _menuRow(
            Icons.menu_book_rounded,
            _isArabic ? 'القواعد' : 'Rules',
          ),
        ),
        PopupMenuItem<String>(
          value: 'exit',
          child: _menuRow(
            Icons.logout_rounded,
            _isArabic ? 'الخروج' : 'Exit',
            danger: true,
          ),
        ),
      ],
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          border: Border.all(
            color: const Color(0xFF6E3B17).withValues(alpha: 0.35),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 180),
          transitionBuilder: (child, animation) => RotationTransition(
            turns: Tween<double>(begin: 0.75, end: 1).animate(animation),
            child: ScaleTransition(scale: animation, child: child),
          ),
          child: Icon(
            _menuOpen ? Icons.close_rounded : Icons.menu_rounded,
            key: ValueKey<bool>(_menuOpen),
            size: 20,
            color: const Color(0xFF6E3B17),
          ),
        ),
      ),
    );
  }

  Widget _menuRow(
    IconData icon,
    String label, {
    bool danger = false,
    bool? on,
  }) {
    final Color color = danger ? const Color(0xFFC0533F) : const Color(0xFF3E2A15);
    return Row(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      children: <Widget>[
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 13.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (on != null)
          Icon(
            on ? Icons.check_circle_rounded : Icons.circle_outlined,
            size: 15,
            color: on ? const Color(0xFF4E9B47) : Colors.black26,
          ),
      ],
    );
  }

  void _openRules() {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => TileMatchRulesScreen(
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: () => Navigator.of(context).maybePop(),
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF66BB6A), Color(0xFF388E3C)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2E7D32), width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic ? Icons.arrow_forward_ios_rounded : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: Colors.white,
        ),
      ),
    );
  }

  Widget _buildOrderCard() {
    final order = _engine.order;
    return Container(
      width: 96,
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[Color(0xFFB9763C), Color(0xFF8A4E20)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF5E3313), width: 2.5),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Screw heads in the corners, like the wooden sign in the reference.
          for (final alignment in const <Alignment>[
            Alignment.topLeft,
            Alignment.topRight,
            Alignment.bottomLeft,
            Alignment.bottomRight,
          ])
            Positioned.fill(
              child: Align(
                alignment: alignment,
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF5E3313),
                    border: Border.all(color: const Color(0xFFD9A668), width: 1),
                  ),
                ),
              ),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _t('orders'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFFFFF3DC),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    order == null ? '—' : '${order.target}×',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      shadows: <Shadow>[
                        Shadow(color: Color(0xFF5E3313), blurRadius: 2),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    order?.symbol ?? '🍬',
                    style: const TextStyle(fontSize: 18),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              Stack(
                alignment: Alignment.centerLeft,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: order?.progress ?? 0,
                      minHeight: 9,
                      backgroundColor: const Color(0xFF5E3313),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        Color(0xFFFFD84D),
                      ),
                    ),
                  ),
                  Positioned(
                    left: -4,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: <Color>[Color(0xFFFFE082), Color(0xFFF5A623)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        ),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFF8A5A00),
                          width: 1,
                        ),
                      ),
                      child: Text(
                        '${_engine.coins}',
                        style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF5E3313),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOpponentRow() {
    final minutes = (_secondsLeft ~/ 60).toString().padLeft(1, '0');
    final seconds = (_secondsLeft % 60).toString().padLeft(2, '0');

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _opponents
              .map(
                (bot) => GestureDetector(
                  onTap: () {
                    if (_spectating && bot.id.isNotEmpty) _watch(bot.id);
                  },
                  child: _buildPlayerChip(
                    name: bot.name,
                    avatar: bot.avatar,
                    progress: bot.progress,
                    frame: _enemyRed,
                    highlight: _spectating && bot.id == _watchId,
                    dimmed: bot.finished && bot.state != 'won' && !_spectating,
                    badge: bot.state == 'won' ? '🏆' : null,
                  ),
                ),
              )
              .toList(),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF8A6A42), width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.timer_rounded, size: 12, color: Colors.white),
              const SizedBox(width: 4),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _tutorialMode ? _t('tutorial') : '',
                style: const TextStyle(
                  color: Color(0xFFFFD84D),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: const Color(0xFFF5A623),
              highlight: true,
              dimmed: false,
            ),
            const SizedBox(width: 6),
            for (final mate in _mates.skip(1)) _buildMateChip(mate),
          ],
        ),
      ),
    );
  }

  Widget _buildMateChip(_Bot mate) {
    return GestureDetector(
      onTap: () => _onMateTap(mate),
      child: _buildPlayerChip(
        name: mate.out ? '${mate.name} ❌' : mate.name,
        avatar: mate.avatar,
        progress: mate.progress,
        frame: mate.needsHelp ? const Color(0xFFE94B4B) : _teamGreen,
        highlight: false,
        dimmed: mate.out,
        badge: mate.needsHelp ? _t('helpMe') : null,
      ),
    );
  }

  Widget _buildPlayerChip({
    required String name,
    required String avatar,
    required double progress,
    required Color frame,
    required bool highlight,
    bool dimmed = false,
    String? badge,
  }) {
    final percent = (progress * 100).round();
    return Opacity(
      opacity: dimmed ? 0.45 : 1,
      child: SizedBox(
        width: 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight ? const Color(0xFF7ED957) : const Color(0xFFCDEB6B),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: _ink, width: 1.2),
              ),
              child: Text(
                '$percent%',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  color: _ink,
                ),
              ),
            ),
            const SizedBox(height: 2),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[Color(0xFFFFE9A8), Color(0xFFF5C95C)]
                      : const <Color>[Color(0xFFFFF7E6), Color(0xFFEAD9B8)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: const Color(0xFFE94B4B).withValues(alpha: 0.6),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ]
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(avatar, style: const TextStyle(fontSize: 18)),
            ),
            const SizedBox(height: 2),
            Text(
              badge ?? name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: badge != null
                    ? const Color(0xFFE94B4B)
                    : (widget.isDarkMode ? Colors.white70 : _ink),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBoard() {
    final cols = _view.level.columns.toDouble();
    final rows = _view.level.rows.toDouble();

    return LayoutBuilder(
      builder: (context, constraints) {
        final cell = min(
          (constraints.maxWidth - 8) / cols,
          (constraints.maxHeight - 4) / rows,
        ) * 0.7;
        final boardWidth = cols * cell;
        final boardHeight = rows * cell;
        final offsetX = (constraints.maxWidth - boardWidth) / 2;
        final offsetY = (constraints.maxHeight - boardHeight) / 2;

        final visible = _view.tiles.where((t) => t.onBoard).toList()
          ..sort((a, b) => a.layer.compareTo(b.layer));
        _boardCell = cell;
        _boardOffset = Offset(offsetX, offsetY);

        return Stack(
          key: _boardKey,
          clipBehavior: Clip.none,
          children: visible.asMap().entries.map((e) {
            final tile = e.value;
            return Positioned(
              key: ValueKey<String>('t$_roundNo-${tile.id}'),
              left: offsetX + tile.x * cell,
              top: offsetY + tile.y * cell,
              width: cell,
              height: cell,
              child: _Pop(
                delay: Duration(milliseconds: 14 * min<int>(e.key, 40) + 40),
                child: _buildTile(tile, cell),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  /// Glossy stone tile with a thick lower slab. It lifts when pressed and
  /// can be dragged into the tray.
  Widget _buildTile(BoardTile tile, double cell) {
    final playable = !tile.covered;
    final hinted = _hintTile?.id == tile.id;
    final hidden = _hiddenBoard.contains(tile.id);
    final pressed = _pressedId == tile.id;
    return Padding(
      padding: EdgeInsets.all(cell * 0.04),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) {
          if (playable) setState(() => _pressedId = tile.id);
        },
        onTapCancel: () {
          if (_pressedId == tile.id) setState(() => _pressedId = null);
        },
        onTapUp: (_) {
          if (_pressedId == tile.id) setState(() => _pressedId = null);
        },
        onTap: () => _onTileTap(tile),
        onLongPress: () => _onTileLongPress(tile),
        onPanStart: playable ? (d) => _onDragStart(tile, d) : null,
        onPanUpdate: playable ? _onDragUpdate : null,
        onPanEnd: playable ? (_) => _onDragEnd() : null,
        onPanCancel: playable ? _onDragEnd : null,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 90),
          opacity: hidden ? 0 : 1,
          child: AnimatedSlide(
            duration: const Duration(milliseconds: 140),
            curve: Curves.easeOutBack,
            offset: Offset(0, playable ? (pressed ? 0.04 : -0.02) : 0.02),
            child: AnimatedScale(
              duration: const Duration(milliseconds: 160),
              curve: Curves.easeOutBack,
              scale: pressed ? 0.93 : (hinted ? 1.08 : 1.0),
              child: _TileFace(
                symbol: tile.symbol,
                size: cell * 0.92,
                dimmed: !playable,
                glow: hinted,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildMotionLayer() {
    final out = <Widget>[];
    for (final f in _flights) {
      out.add(_FlightView(
        key: ValueKey<int>(f.id),
        flight: f,
        onDone: () => _endFlight(f),
      ));
    }
    final d = _dragTile;
    if (d != null) {
      final c = _dragPos - _dragGrab;
      final size = _boardCell * 1.12;
      out.add(Positioned(
        left: c.dx - size / 2,
        top: c.dy - size / 2,
        width: size,
        height: size,
        child: IgnorePointer(
          child: Transform.rotate(
            angle: _dragTilt,
            child: _TileFace(
              symbol: d.symbol,
              size: size,
              lifted: true,
            ),
          ),
        ),
      ));
    }
    return out;
  }

  Widget _buildStorage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
      child: Column(
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: widget.isDarkMode ? Colors.white70 : _ink,
              shadows: const <Shadow>[
                Shadow(color: Color(0x40FFFFFF), blurRadius: 2),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Container(
            key: _storageKey,
            height: 46,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF4A7DD6), Color(0xFF2E5BB8)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 6,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: List<Widget>.generate(TripleTileEngine.storageSlots, (
                index,
              ) {
                final locked = index >= _view.unlockedStorage;
                final tile = _view.storage[index];
                final armed = _armedStorage == index;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: GestureDetector(
                    onTap: () => _onStorageTap(index),
                    child: Container(
                      width: 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[Color(0xFF8B5A2B), Color(0xFF6E451F)]
                              : (armed
                                    ? const <Color>[Color(0xFFFFF3C4), Color(0xFFF5DF9E)]
                                    : const <Color>[Color(0xFF24448A), Color(0xFF1B356B)]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? const Color(0xFFFFC531)
                              : const Color(0xFF15264D),
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? const Text('🔒', style: TextStyle(fontSize: 15))
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: const TextStyle(fontSize: 19),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: Colors.white.withValues(
                                            alpha: 0.85,
                                          ),
                                        ),
                                      )),
                          if (tile != null && tile.isGift)
                            const Positioned(
                              top: -7,
                              right: -7,
                              child: Text('🎁', style: TextStyle(fontSize: 11)),
                            ),
                          Positioned(
                            bottom: 0,
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTray() {
    final fill = _view.tray.length / TripleTileEngine.trayLimit;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          AnimatedContainer(
            key: _trayKey,
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFC08047), _woodMid, Color(0xFF7E4519)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _dragTile != null ? const Color(0xFFFFD34D) : _woodDark,
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
                if (_dragTile != null)
                  const BoxShadow(
                    color: Color(0x99FFD34D),
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
              ],
            ),
            // Each box is exactly one tile big, so the tray never looks
            // roomier than what sits inside it.
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                  index,
                ) {
                  final tile = index < _view.tray.length &&
                          !_hiddenTray.contains(_view.tray[index].id)
                      ? _view.tray[index]
                      : null;
                  return Container(
                    key: _traySlotKeys[index],
                    width: _traySlotSize,
                    height: _traySlotSize,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[Color(0xFF4A2A10), Color(0xFF5E3313)],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: const Color(0xFF3A1F0B),
                        width: 1,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: tile == null
                        ? const SizedBox.shrink()
                        : _Pop(
                            key: ValueKey<int>(tile.id),
                            delay: Duration.zero,
                            child: _TileFace(
                              symbol: tile.symbol,
                              size: _trayTileSize,
                              small: true,
                            ),
                          ),
                  );
                }),
              ),
            ),
          ),
          const SizedBox(height: 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? const Color(0xFFE94B4B) : const Color(0xFF9C4DFF),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPowerUps() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _buildPowerButton(
          icon: Icons.gavel_rounded,
          count: _engine.hammerCharges,
          active: _hammerMode,
          onTap: _toggleHammer,
          label: _t('hammer'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        const SizedBox(width: 12),
        _buildPowerButton(
          icon: Icons.search_rounded,
          count: -1,
          active: _hintTile != null,
          onTap: _pressHint,
          label: _t('hint'),
        ),
      ],
    );
  }

  Widget _buildPowerButton({
    required IconData icon,
    required int count,
    required bool active,
    required VoidCallback onTap,
    required String label,
  }) {
    return Semantics(
      label: label,
      button: true,
      child: _PressScale(
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 56,
              height: 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[Color(0xFFFFE082), Color(0xFFFFC531)]
                      : const <Color>[Color(0xFFFFF3B8), Color(0xFFF2C93C)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: active ? const Color(0xFFE07A00) : const Color(0xFF9C7600),
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildStuckOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFFFFF7E6), Color(0xFFF3E3C0)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFE94B4B), width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🐪💨', style: TextStyle(fontSize: 34)),
                const SizedBox(height: 8),
                Text(
                  _t('stuckTitle'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _stuckNoMates
                      ? '${_t('stuckNoMates')} $_stuckSecondsLeft'
                      : _t('stuckWait'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF6B5233),
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    minHeight: 8,
                    backgroundColor: _ink.withValues(alpha: 0.2),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFE94B4B),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '🍀 ${_engine.rescuesLeft} • ${_t('rescues')}',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: _ink,
                  ),
                ),
                const SizedBox(height: 10),
                TextButton(
                  onPressed: _pressGiveUp,
                  child: Text(
                    _t('giveUp'),
                    style: const TextStyle(
                      color: Color(0xFFB03A2E),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.55),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: widget.isDarkMode
                    ? const <Color>[Color(0xFF3A2C1E), Color(0xFF2B2118)]
                    : const <Color>[Color(0xFFFFFDF5), Color(0xFFF3E5C5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(
                color: _won ? const Color(0xFFF5CE3E) : const Color(0xFFB03A2E),
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.35),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _role == 'spectator'
                      ? _t('raceOver')
                      : (_won ? _t('won') : _t('lost')),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: widget.isDarkMode ? Colors.white : _ink,
                  ),
                ),
                if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                  const SizedBox(height: 6),
                  Text(
                    _endReason,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _buildStat(_t('rank'), '$_rank / ${_opponents.length + 1}'),
                    _buildStat(_t('score'), '${_engine.score}'),
                    _buildStat(_t('coins'), '${_engine.coins}'),
                  ],
                ),
                const SizedBox(height: 16),
                if (_finalRanks != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _t('standings'),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF8A6A42),
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final r in _finalRanks!)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 1),
                      child: Text(
                        '${r['rank']}. ${r['id'] == _myId ? _t('you') : r['name']}  '
                        '${(((r['progress'] ?? 0) as num) * 100).round()}%'
                        '${r['state'] == 'won' ? ' 🏆' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: r['id'] == _myId
                              ? FontWeight.w900
                              : FontWeight.w600,
                          color: widget.isDarkMode ? Colors.white : _ink,
                        ),
                      ),
                    ),
                ],
                if (_netActive &&
                    _finalRanks == null &&
                    _opponents.any((b) => b.state == 'playing')) ...[
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7ED957),
                        foregroundColor: _ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: _startSpectating,
                      child: Text(
                        _t('watchOthers'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _netActive
                            ? (_canRematch ? _requestRematchOnline : null)
                            : () {
                                setState(() => _startRound());
                              },
                        child: Text(
                          _netActive && _canRematch
                              ? _t('rematch')
                              : _t('playAgain'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.isDarkMode
                              ? Colors.white
                              : _ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () => Navigator.of(context).maybePop(),
                        child: Text(
                          _t('exit'),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialTip() {
    final String tip;
    if (_engine.matches == 0 && _engine.tray.isEmpty) {
      tip = _t('tipTap');
    } else if (_engine.matches == 0) {
      tip = _t('tipMatch');
    } else if (_engine.matches == 1) {
      tip = _t('tipCovered');
    } else {
      tip = _t('tipTools');
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 2, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFFD84D), width: 1.5),
      ),
      child: Row(
        children: [
          const Text('💡', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                tip,
                key: ValueKey<String>(tip),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          TextButton(
            onPressed: _completeTutorial,
            child: Text(
              _t('skip'),
              style: const TextStyle(color: Color(0xFFFFD84D), fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerCard({required List<Widget> children}) {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.6),
        child: Center(
          child: Container(
            width: 290,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: widget.isDarkMode
                    ? const <Color>[Color(0xFF3A2C1E), Color(0xFF2B2118)]
                    : const <Color>[Color(0xFFFFFDF5), Color(0xFFF3E5C5)],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: const Color(0xFFF5CE3E), width: 3),
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialDoneOverlay() {
    final fg = widget.isDarkMode ? Colors.white : _ink;
    return _centerCard(children: [
      Text(
        _t('tutorialDone'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: fg),
      ),
      const SizedBox(height: 8),
      Text(
        _t('tutorialDoneBody'),
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13, color: fg),
      ),
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF7ED957),
            foregroundColor: _ink,
          ),
          onPressed: _afterTutorial,
          child: Text(
            _t('startRace'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ),
    ]);
  }

  Widget _buildWaitingOverlay() {
    final fg = widget.isDarkMode ? Colors.white : _ink;
    final text = _netActive
        ? '${_t('waitingPlayers')}  $_readyCount/$_readyTotal'
        : _t('connecting');
    return _centerCard(children: [
      const SizedBox(
        width: 26,
        height: 26,
        child: CircularProgressIndicator(strokeWidth: 3),
      ),
      const SizedBox(height: 14),
      Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: fg),
      ),
    ]);
  }

  Widget _buildCountdownOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: Colors.black.withValues(alpha: 0.45),
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(_countdown),
            tween: Tween<double>(begin: 1.6, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: Text(
              '$_countdown',
              style: const TextStyle(
                fontSize: 120,
                fontWeight: FontWeight.w900,
                color: Color(0xFFFFD84D),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSpectateBar() {
    final matches = _opponents.where((b) => b.id == _watchId).toList();
    final name = matches.isNotEmpty ? matches.first.name : '';
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.86),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '👀 ${_t('watching')} $name',
            style: const TextStyle(
              color: Color(0xFFFFD84D),
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t('switchHint'),
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
      ),
    );
  }

  Widget _buildStat(String label, String value) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w900,
            color: widget.isDarkMode ? Colors.white : _ink,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: Colors.grey),
        ),
      ],
    );
  }
}

/// The desert backdrop from the reference: a low sun, layered dunes and a
/// couple of cactus silhouettes, kept soft so the pile stays readable.
class _DesertPainter extends CustomPainter {
  _DesertPainter({required this.dark, required this.t}) : super(repaint: t);

  final bool dark;
  final Animation<double> t;

  Size? _vignetteSize;
  Shader? _vignetteShader;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final time = t.value * 40; // seconds, loops every 40s
    final tau = 2 * pi;

    // Stars twinkle at night.
    if (dark) {
      final starPaint = Paint();
      for (var i = 0; i < 38; i++) {
        final x = ((i * 97) % 101) / 101 * w;
        final y = ((i * 53) % 61) / 61 * h * 0.34;
        final tw = 0.35 + 0.65 * (0.5 + 0.5 * sin(time * 1.6 + i * 1.7));
        starPaint.color = Color.fromRGBO(255, 240, 200, 0.55 * tw);
        canvas.drawCircle(Offset(x, y), 0.8 + (i % 3) * 0.5, starPaint);
      }
    }

    // Sun / moon with a breathing glow.
    final pulse = 1 + 0.06 * sin(time * tau / 5);
    final sunCenter = Offset(w * 0.80, h * 0.085);
    canvas.drawCircle(
      sunCenter,
      w * 0.30 * pulse,
      Paint()
        ..shader = RadialGradient(
          colors: dark
              ? const <Color>[Color(0x55FFE9A8), Color(0x00FFE9A8)]
              : const <Color>[Color(0x80FFE9A8), Color(0x00FFE9A8)],
        ).createShader(Rect.fromCircle(center: sunCenter, radius: w * 0.30 * pulse)),
    );
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()..color = dark ? const Color(0xAAFFF1C4) : const Color(0xFFFFE9A8),
    );

    // Drifting clouds / haze.
    void cloud(double speed, double offset, double y, double scale, double alpha) {
      final x = ((time * speed + offset) % 1.4 - 0.2) * w;
      final c = Paint()
        ..color = (dark ? const Color(0xFFD9C29A) : Colors.white).withValues(alpha: alpha);
      final s = w * 0.10 * scale;
      canvas.drawOval(Rect.fromCenter(center: Offset(x, y), width: s * 2.4, height: s * 0.8), c);
      canvas.drawOval(Rect.fromCenter(center: Offset(x - s * 0.6, y - s * 0.2), width: s * 1.4, height: s * 0.8), c);
      canvas.drawOval(Rect.fromCenter(center: Offset(x + s * 0.5, y - s * 0.15), width: s * 1.2, height: s * 0.7), c);
    }

    cloud(0.012, 0.1, h * 0.12, 1.0, dark ? 0.08 : 0.55);
    cloud(0.008, 0.6, h * 0.20, 1.4, dark ? 0.06 : 0.45);
    cloud(0.016, 0.85, h * 0.05, 0.8, dark ? 0.05 : 0.4);

    // Birds crossing the sky, flapping.
    final birdPaint = Paint()
      ..color = dark ? const Color(0x77B89A63) : const Color(0x99000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    void bird(double phase, double y, double s) {
      final x = ((time / 22 + phase) % 1.3 - 0.15) * w;
      final flap = sin(time * 9 + phase * 20);
      final yy = y + sin(time * 0.9 + phase * 9) * 6;
      final path = Path()
        ..moveTo(x - s, yy + flap * s * 0.3)
        ..quadraticBezierTo(x - s / 2, yy - s * (0.5 + 0.4 * flap), x, yy)
        ..quadraticBezierTo(x + s / 2, yy - s * (0.5 + 0.4 * flap), x + s, yy + flap * s * 0.3);
      canvas.drawPath(path, birdPaint);
    }

    bird(0.15, h * 0.10, 7);
    bird(0.21, h * 0.13, 5);
    bird(0.62, h * 0.07, 6);

    // Dunes with slow parallax sway.
    void dune(double baseY, double lift, Color color, double sway) {
      final dx = sin(time * tau / 20 + sway) * w * 0.03;
      final path = Path()
        ..moveTo(-w * 0.1 + dx, baseY)
        ..quadraticBezierTo(w * 0.25 + dx, baseY - lift, w * 0.5 + dx, baseY)
        ..quadraticBezierTo(w * 0.75 + dx, baseY + lift * 0.6, w * 1.1 + dx, baseY - lift * 0.4)
        ..lineTo(w * 1.1, h)
        ..lineTo(-w * 0.1, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, const Color(0xFF5B432A), 0);
      dune(h * 0.52, h * 0.06, const Color(0xFF4A3520), 2);
      dune(h * 0.72, h * 0.07, const Color(0xFF3A2918), 4);
    } else {
      dune(h * 0.34, h * 0.05, const Color(0xFFF0D6A0), 0);
      dune(h * 0.52, h * 0.06, const Color(0xFFE7C88C), 2);
      dune(h * 0.72, h * 0.07, const Color(0xFFDEB87E), 4);
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark ? const Color(0xFF2E2013) : const Color(0x59B89A63);
    void cactus(double x, double y, double s) {
      RRect r(double l, double tp, double ww, double hh, double rad) =>
          RRect.fromRectAndRadius(Rect.fromLTWH(l, tp, ww, hh), Radius.circular(rad));
      canvas.drawRRect(r(x - s * 0.10, y - s, s * 0.20, s, s * 0.10), cactusPaint);
      canvas.drawRRect(r(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42, s * 0.08), cactusPaint);
      canvas.drawRRect(r(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52, s * 0.08), cactusPaint);
      canvas.drawRect(Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14), cactusPaint);
      canvas.drawRect(Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14), cactusPaint);
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // Floating dust / fireflies drifting upward.
    final mote = Paint();
    for (var i = 0; i < 26; i++) {
      final speed = 0.015 + (i % 5) * 0.006;
      final yy = h * (1.05 - ((time * speed + i * 0.137) % 1.1));
      final xx = w * (((i * 61) % 97) / 97) + sin(time * 0.8 + i) * 14;
      final a = (0.12 + 0.18 * (0.5 + 0.5 * sin(time * 2 + i))) * (dark ? 1.4 : 0.9);
      mote.color = (dark ? const Color(0xFFFFE08A) : Colors.white).withValues(alpha: a.clamp(0.0, 0.5));
      canvas.drawCircle(Offset(xx, yy), 1.2 + (i % 3) * 0.7, mote);
    }

    // Soft vignette so the board pops. The shader only depends on the canvas
    // size and the theme, so build it once and reuse it across frames.
    if (_vignetteSize != size || _vignetteShader == null) {
      _vignetteSize = size;
      _vignetteShader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: <Color>[Colors.transparent, Colors.black.withValues(alpha: dark ? 0.32 : 0.12)],
      ).createShader(Offset.zero & size);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = _vignetteShader);
  }

  @override
  bool shouldRepaint(_DesertPainter oldDelegate) => oldDelegate.dark != dark;
}

// ------------------------------------------------------------ motion widgets

class _Ghost {
  const _Ghost(this.symbol, this.rect);
  final String symbol;
  final Rect rect;
}

class _Flight {
  _Flight({
    required this.id,
    required this.symbol,
    required this.from,
    required this.to,
    required this.matched,
    required this.ghosts,
    this.springBack = false,
  });

  final int id;
  final String symbol;
  final Rect from;
  final Rect to;
  final bool matched;
  final List<_Ghost> ghosts;
  final bool springBack;
  final Set<int> hideTray = <int>{};
  final Set<int> hideBoard = <int>{};
}

/// Glossy stone tile used on the board, in the tray, in flight and in drag.
class _TileFace extends StatelessWidget {
  const _TileFace({
    required this.symbol,
    required this.size,
    this.dimmed = false,
    this.lifted = false,
    this.glow = false,
    this.small = false,
  });

  final String symbol;
  final double size;
  final bool dimmed;
  final bool lifted;
  final bool glow;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final depth = size * (small ? 0.07 : 0.11);
    final radius = size * 0.22;
    final border = BorderRadius.circular(radius);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Lower slab (thickness).
          Positioned(
            left: 0,
            right: 0,
            top: depth,
            bottom: 0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: border,
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[Color(0xFFD9B27C), Color(0xFFA9783F)],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: lifted ? 0.45 : 0.30),
                    blurRadius: lifted ? size * 0.35 : size * 0.14,
                    offset: Offset(0, lifted ? size * 0.22 : size * 0.06),
                  ),
                  if (glow)
                    const BoxShadow(color: Color(0xFFFFD34D), blurRadius: 16, spreadRadius: 2),
                ],
              ),
            ),
          ),
          // Top face.
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            bottom: depth,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: border,
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: <Color>[Color(0xFFFFFFFA), Color(0xFFF6E8C8), Color(0xFFE9D3A6)],
                ),
                border: Border.all(
                  color: glow ? const Color(0xFFFFC531) : const Color(0xFFC9A66F),
                  width: glow ? 3 : max(1.0, size * 0.03),
                ),
              ),
              child: ClipRRect(
                borderRadius: border,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Gloss highlight.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: (size - depth) * 0.45,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: <Color>[
                              Colors.white.withValues(alpha: 0.65),
                              Colors.white.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      symbol,
                      style: TextStyle(
                        fontSize: size * (small ? 0.52 : 0.50),
                        shadows: const <Shadow>[
                          Shadow(color: Color(0x33000000), blurRadius: 2, offset: Offset(0, 1)),
                        ],
                      ),
                    ),
                    if (dimmed)
                      Positioned.fill(
                        child: ColoredBox(color: Colors.black.withValues(alpha: 0.30)),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bouncy entrance: scale + fade in after [delay].
class _Pop extends StatefulWidget {
  const _Pop({super.key, required this.child, required this.delay});
  final Widget child;
  final Duration delay;

  @override
  State<_Pop> createState() => _PopState();
}

class _PopState extends State<_Pop> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  Timer? _t;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _t = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curved = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);
    return FadeTransition(
      opacity: CurvedAnimation(parent: _c, curve: const Interval(0, 0.5)),
      child: ScaleTransition(scale: curved, child: widget.child),
    );
  }
}

/// Button that squishes while pressed.
class _PressScale extends StatefulWidget {
  const _PressScale({required this.child, required this.onTap});
  final Widget child;
  final VoidCallback onTap;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _down = true),
      onTapUp: (_) => setState(() => _down = false),
      onTapCancel: () => setState(() => _down = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOutBack,
        scale: _down ? 0.88 : 1.0,
        child: widget.child,
      ),
    );
  }
}

/// Plays one tile flight (board -> tray / storage / back home) and, for a
/// match, the pop-and-sparkle of the three tiles.
class _FlightView extends StatefulWidget {
  const _FlightView({super.key, required this.flight, required this.onDone});
  final _Flight flight;
  final VoidCallback onDone;

  @override
  State<_FlightView> createState() => _FlightViewState();
}

class _FlightViewState extends State<_FlightView> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final f = widget.flight;
    _c = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: f.matched ? 820 : (f.springBack ? 380 : 420)),
    )
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onDone();
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.flight;
    return Positioned.fill(
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            final t = _c.value;
            final flyEnd = f.matched ? 0.5 : 1.0;
            final ft = (t / flyEnd).clamp(0.0, 1.0);
            final e = f.springBack
                ? Curves.easeOutBack.transform(ft)
                : Curves.easeInOutCubic.transform(ft);
            final center = Offset.lerp(f.from.center, f.to.center, e)!;
            final arc = f.springBack ? 0.0 : sin(pi * ft) * 46;
            final size = lerpDouble(f.from.width, f.to.width * 0.95, e)!;
            final angle = f.springBack ? 0.0 : sin(pi * ft) * 0.35;
            final children = <Widget>[];

            if (f.matched) {
              final pt = ((t - 0.5) / 0.5).clamp(0.0, 1.0);
              final scale = pt < 0.35
                  ? 1 + 0.45 * Curves.easeOut.transform(pt / 0.35)
                  : 1.45 * (1 - Curves.easeIn.transform((pt - 0.35) / 0.65));
              final fade = pt < 0.5 ? 1.0 : 1 - (pt - 0.5) / 0.5;
              final spots = <Rect>[for (final g in f.ghosts) g.rect, f.to];
              final syms = <String>[for (final g in f.ghosts) g.symbol, f.symbol];
              for (var i = 0; i < spots.length; i++) {
                final r = spots[i];
                if (i < f.ghosts.length) {
                  children.add(Positioned.fromRect(
                    rect: r,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFF4A2A10),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ));
                }
                final sz = r.width * 0.95;
                final tileCenter = (i == spots.length - 1 && pt == 0) ? center : r.center;
                if (pt > 0 || i < f.ghosts.length) {
                  children.add(Positioned(
                    left: tileCenter.dx - sz / 2,
                    top: tileCenter.dy - sz / 2,
                    width: sz,
                    height: sz,
                    child: Opacity(
                      opacity: fade.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: pt > 0 ? scale : 1.0,
                        child: _TileFace(symbol: syms[i], size: sz, small: true),
                      ),
                    ),
                  ));
                }
                if (pt > 0) {
                  children.add(Positioned.fill(
                    child: CustomPaint(painter: _BurstPainter(r.center, pt)),
                  ));
                }
              }
              if (pt == 0) {
                children.add(_flying(center, size, angle, arc, f));
              }
            } else {
              children.add(_flying(center, size, angle, arc, f));
            }
            return Stack(children: children);
          },
        ),
      ),
    );
  }

  Widget _flying(Offset center, double size, double angle, double arc, _Flight f) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2 - arc,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: angle,
        child: _TileFace(symbol: f.symbol, size: size, lifted: !f.springBack, small: size < 48),
      ),
    );
  }
}

class _BurstPainter extends CustomPainter {
  _BurstPainter(this.center, this.t);
  final Offset center;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final fade = (1 - t).clamp(0.0, 1.0);
    canvas.drawCircle(
      center,
      14 + 34 * t,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 * fade + 0.5
        ..color = const Color(0xFFFFD34D).withValues(alpha: fade),
    );
    final p = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * 2 * pi / 10 + 0.3;
      final d = 10 + 40 * Curves.easeOut.transform(t);
      p.color = (i.isEven ? const Color(0xFFFFE27A) : const Color(0xFFFF9F43))
          .withValues(alpha: fade);
      canvas.drawCircle(center + Offset(cos(a), sin(a)) * d, 3.2 * fade + 0.6, p);
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.center != center;
}

