import 'dart:async';
import 'dart:math';
import 'dart:ui' show lerpDouble, Shader;

import 'package:flutter/material.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'app_banner.dart';
import 'player_stats.dart';
import 'weplay.dart';
import 'socket_service.dart';
import 'sound_manager.dart';
import 'tile_match/tile_match_lobby_screen.dart';
import 'tile_match/tile_match_online.dart';
import 'tile_match/tile_match_rules_screen.dart';
import 'tile_match/tile_match_sfx.dart';
import 'tile_match/triple_tile_engine.dart';
import 'app_theme.dart';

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

  /// Pins the screen's own Random (bot speeds, helper timing, emotes) so
  /// screenshot tests are deterministic. Null keeps the current behaviour:
  /// an unseeded Random. The board itself is dealt by the engine from
  /// [_raceSeed], which is already deterministic offline.
  final int? randomSeed;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
    this.randomSeed,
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
  static const Color _sand = TileMatchPalette.sand;
  static const Color _sandDeep = TileMatchPalette.sandDeep;
  static const Color _woodDark = TileMatchPalette.woodDark;
  static const Color _woodMid = TileMatchPalette.woodMid;
  static const Color _ink = TileMatchPalette.ink;
  static const Color _teamGreen = TileMatchPalette.teamGreen;
  static const Color _enemyRed = TileMatchPalette.enemyRed;

  late final Random _rng = Random(widget.randomSeed);

  // ---- motion state
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _storageKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();
  final List<GlobalKey> _traySlotKeys = List<GlobalKey>.generate(
    TripleTileEngine.trayLimit,
    (_) => GlobalKey(),
  );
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
  // Narrow screens (phones) get a tighter chrome so the board keeps the
  // space: same widgets, smaller sizes. Wide screens are untouched.
  bool _compact = false;
  int _secondsLeft = 0;
  Timer? _clock;
  // Bumped by the 1 s clock and the 850 ms race tick so only the clock /
  // race-progress subtree rebuilds (_buildOpponentRow, _buildMateStrip and
  // the stuck overlay, via ValueListenableBuilder), instead of the whole
  // screen — background, board, storage and tray — on every tick.
  final ValueNotifier<int> _clockTick = ValueNotifier<int>(0);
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
  // A solo online room has no human opponents: bots fill the empty seats so
  // the race still has an opponent and a real win path (UNO does the same).
  bool _soloBots = false;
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

  /// The room's team split, straight from the server: which side each player
  /// is on and my own side. Empty when the server sent no teams.
  Map<String, String> _teamOf = <String, String>{};
  String _myTeam = '';
  /// Both sides' scores as the server sends them with every progress message.
  /// My own side is computed on this screen instead, so it moves the moment a
  /// tile clears; the other side follows the server.
  Map<String, double> _teamProgress = <String, double>{};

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
    'otherTeam': 'فريق الخصم',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'كسبت! 🏆',
    'lost': 'خسرت',
    'timeUp': 'خلص الوقت',
    'timeUpWin': 'خلص الوقت وتقدمك كان الأعلى، كسبت! 🏆',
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
    'storageHint':
        'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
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
    'tutorialDoneBody':
        'The big level has loads of stacked tiles. Let us start!',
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
    'otherTeam': 'Other team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'timeUpWin': 'Time is up - you had the most progress. You won! 🏆',
    'trayFull': 'The tray filled up',
    'noHelpReason': 'The tray filled up',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason':
        'Your teammate cleared their board first - the whole team wins!',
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
      // The deal seed comes from _rng (not wall-clock time) so a seeded
      // screen — e.g. screenshot tests with randomSeed — deals the same
      // board every run. Unseeded, _rng is random per launch as before.
      _startRound(lvl: TripleTileLevel.grand(), seed: _rng.nextInt(1 << 31));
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
        _teamOf = <String, String>{};
        final teams = m['teams'];
        if (teams is List) {
          for (final t in teams) {
            if (t is! Map) continue;
            final tid = (t['id'] ?? '').toString();
            final ids = t['players'];
            if (tid.isEmpty || ids is! List) continue;
            for (final pid in ids) {
              _teamOf[pid.toString()] = tid;
            }
          }
        }
        _myTeam = _teamOf[(m['me'] ?? '').toString()] ?? '';
        _teamProgress = <String, double>{};
        final tp = m['teamProgress'];
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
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
    // Teammates race on the same board, so their progress has to land on the
    // mate chips too, and the message carries both sides' scores.
    net.onProgressData = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final progress = ((m['progress'] ?? 0) as num).toDouble();
      final tp = m['teamProgress'];
      setState(() {
        for (final b in _opponents) {
          if (b.id == id) b.progress = progress;
        }
        for (final b in _mates) {
          if (b.id == id) b.progress = progress;
        }
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
      });
    };
    net.onPlayerDone = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final state = (m['state'] ?? '').toString();
      final bots = <_Bot>[
        ..._opponents.where((b) => b.id == id),
        ..._mates.where((b) => b.id == id),
      ];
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
      // Solo rooms already ranked against the bots on this screen. The server
      // sees one player and would call every solo finish first place.
      if (_soloBots) return;
      final mine = ranks.where((r) => r['id'] == _myId).toList();
      setState(() {
        _finalRanks = ranks;
        if (mine.isNotEmpty)
          _rank = ((mine.first['rank'] ?? _rank) as num).toInt();
        _spectating = false;
        _roundOver = true;
        _tutorialOverlay = false;
        // The server's rank is the single source for both the label and the
        // stats write.
        _won = _rank == 1;
      });
      if (_netActive && !_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: _won);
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
      _addFloater(emoji, name);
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
      if (!mounted || !_spectating || id != _watchId || _specEngine == null)
        return;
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

  /// Reactions float up the screen instead of covering the board: a small
  /// emoji with the reactor's avatar beside it, rising and fading out. They
  /// are drawn in an IgnorePointer layer so taps always reach the tiles, and
  /// several can be in the air at once.
  final List<_Floater> _floaters = <_Floater>[];
  int _floaterSeq = 0;

  void _addFloater(String emoji, String name) {
    if (!mounted) return;
    final f = _Floater(++_floaterSeq, emoji, name);
    setState(() => _floaters.add(f));
  }

  void _removeFloater(int id) {
    if (!mounted) return;
    if (_floaters.every((f) => f.id != id)) return;
    setState(() => _floaters.removeWhere((f) => f.id == id));
  }

  Widget _buildFloaters() {
    return IgnorePointer(
      child: Stack(
        children: [
          for (final f in _floaters)
            Positioned.fill(
              child: _FloatingEmote(
                key: ValueKey<int>(f.id),
                emoji: f.emoji,
                name: f.name,
                onDone: () => _removeFloater(f.id),
              ),
            ),
        ],
      ),
    );
  }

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
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
    _clockTick.dispose();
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
    _soloBots = false;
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
      _mates = <_Bot>[];
    } else if (_netActive) {
      const avatars = <String>['🦊', '🦁', '🐺', '🐼', '🐯', '🦉'];
      final others = _roster
          .where((r) => (r['id'] ?? '').toString() != _myId)
          .toList();
      // The server splits the room into two sides: my side shares the level
      // with me (green chips, the mate strip and the team HUD) and the other
      // side races against me (red chips, the opponent row).
      final mates = <Map<String, dynamic>>[];
      final rivals = <Map<String, dynamic>>[];
      for (final r in others) {
        final team = _teamOf[(r['id'] ?? '').toString()] ?? '';
        if (_myTeam.isNotEmpty && team == _myTeam) {
          mates.add(r);
        } else {
          rivals.add(r);
        }
      }
      var seat = 0;
      _opponents = <_Bot>[
        for (final r in rivals)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      _mates = <_Bot>[
        for (final r in mates)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      if (_opponents.isEmpty) {
        // Solo room: fill the other seats with bots paced to still be racing
        // when the clock runs out, so the player can win on progress.
        _soloBots = true;
        _opponents = _buildOpponents(level, paceFactor: 1.9);
      }
    } else {
      _opponents = _buildOpponents(level);
      _mates = <_Bot>[];
    }

    if (!level.tutorial) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      _secondsLeft -= 1;
      if (_stuckNoMates && _engine.isStuck) {
        _stuckSecondsLeft -= 1;
        if (_stuckSecondsLeft <= 0) {
          _engine.giveUp();
          lostNoHelp = true;
        }
      }
      // Only the clock / race-progress subtree rebuilds (ValueListenableBuilder
      // on _clockTick); the board, background and storage stay untouched.
      // _finish below rebuilds the whole screen when the round ends.
      _clockTick.value++;
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
      });
    }

    if (!level.tutorial && (!_netActive || _soloBots)) {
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

  /// [paceFactor] stretches how long the bots need to clear their board.
  List<_Bot> _buildOpponents(TripleTileLevel level, {double paceFactor = 1.0}) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15 * paceFactor;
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
    // A teammate depositing / taking a tile changes the visible storage, so
    // that still needs a full rebuild — but only when it actually happens.
    final storageBefore = List.of(_engine.storage);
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
    var storageChanged = storageBefore.length != _engine.storage.length;
    if (!storageChanged) {
      for (var i = 0; i < storageBefore.length; i++) {
        if (!identical(storageBefore[i], _engine.storage[i])) {
          storageChanged = true;
          break;
        }
      }
    }
    // Opponent / mate progress lives in a ValueListenableBuilder subtree, so
    // the tick only bumps it instead of rebuilding the whole screen.
    _clockTick.value++;
    if (storageChanged) setState(() {});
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
  /// Runs inside the race tick (no setState of its own — the tick bumps
  /// _clockTick and rebuilds the whole screen only when the storage changed);
  /// returns toast messages.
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
    var rank = (ahead + 1).clamp(1, 6);
    if (_soloBots || !_netActive) {
      // Solo and offline rounds rank against the bots on this screen, because
      // the server only knows about the one human in the room. The same rows
      // feed the standings list, the label and the stats write.
      final rows = <Map<String, dynamic>>[];
      var seat = 0;
      for (final b in everyone) {
        seat += 1;
        rows.add(<String, dynamic>{
          'id': b.id.isEmpty ? 'bot$seat' : b.id,
          'name': b.name,
          'progress': b.progress,
          'state': b.finished ? 'won' : 'playing',
        });
      }
      rows.add(<String, dynamic>{
        'id': _myId,
        'name': '',
        'progress': playerProgress,
        'state': 'playing',
      });
      rows.sort((a, b) => ((b['progress'] as num).toDouble())
          .compareTo((a['progress'] as num).toDouble()));
      for (var i = 0; i < rows.length; i++) {
        rows[i]['rank'] = i + 1;
      }
      final myRow = rows.firstWhere(
        (r) => r['id'] == _myId,
        orElse: () => rows.first,
      );
      rank = ((myRow['rank'] ?? rank) as num).toInt();
      _finalRanks = rows;
      if (!_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: won || rank == 1);
      }
    }
    // The result screen and the stats write both read the rank: first place is
    // a win, whether the board was cleared or the clock ran out with the most
    // progress. One source, so the screen and the profile cannot disagree.
    final isWin = won || rank == 1;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = isWin;
      _endReason = isWin && !won ? _t('timeUpWin') : reason;
      _rank = rank;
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
        _toast(
          empty
              ? '${helper.name} ${_t('emptied')}'
              : '${helper.name} ${_t('luckCard')}',
        );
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
    final moved =
        outcome.kind == MoveKind.moved ||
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
    } else if (boardRect != null &&
        center.dy > boardRect.bottom - _boardCell * 0.2) {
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
        _launch(
          _Flight(
            id: _flightSeq++,
            symbol: tile.symbol,
            from: dragRect,
            to: storageRect!.deflate(6),
            matched: false,
            ghosts: const <_Ghost>[],
          ),
        );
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
    if (!mounted) return;
    AppBanner.show(
      context,
      message,
      type: AppBanner.typeFor(message),
      duration: const Duration(milliseconds: 2200),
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
                        ? const <Color>[
                            TileMatchPalette.boardDarkStart,
                            TileMatchPalette.boardDarkEnd,
                          ]
                        : const <Color>[
                            TileMatchPalette.tileFaceLight,
                            _sandDeep,
                          ],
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
              child: LayoutBuilder(
                builder: (context, box) {
                  // Wide screens: the board gets the full height on the left
                  // and the storage, tray and power-ups move into a side
                  // column on the right. Narrow screens keep the stacked
                  // layout unchanged.
                  final bool wide = box.maxWidth >= 900;
                  _compact = !wide;
                  final Widget board = Expanded(
                    child: IgnorePointer(
                      ignoring: _spectating,
                      child: RepaintBoundary(child: _buildBoard()),
                    ),
                  );
                  final Widget side = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IgnorePointer(
                        ignoring: _spectating,
                        child: _buildStorage(),
                      ),
                      const SizedBox(height: 6),
                      IgnorePointer(ignoring: _spectating, child: _buildTray()),
                      const SizedBox(height: KivooSpacing.sm),
                      _spectating ? _buildSpectateBar() : _buildPowerUps(),
                      const SizedBox(height: KivooSpacing.sm),
                    ],
                  );
                  return Column(
                    children: [
                      _buildHeader(),
                      if (_netActive && _myTeam.isNotEmpty && _raceStarted)
                        ValueListenableBuilder<int>(
                          valueListenable: _clockTick,
                          builder: (context, _, _) => _buildTeamHud(),
                        ),
                      ValueListenableBuilder<int>(
                        valueListenable: _clockTick,
                        builder: (context, _, _) => _buildMateStrip(),
                      ),
                      if (_tutorialMode && !_roundOver) _buildTutorialTip(),
                      if (!wide) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _buildOrderCard(horizontal: true),
                          ),
                        ),
                        board,
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildStorage(),
                        ),
                        SizedBox(height: _compact ? 3 : 6),
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildTray(),
                        ),
                        SizedBox(height: _compact ? 4 : KivooSpacing.sm),
                        _spectating ? _buildSpectateBar() : _buildPowerUps(),
                        SizedBox(height: _compact ? 2 : KivooSpacing.sm),
                      ] else
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              board,
                              const SizedBox(width: 14),
                              SizedBox(
                                width: 340,
                                child: SingleChildScrollView(child: side),
                              ),
                              const SizedBox(width: 10),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            ..._buildMotionLayer(),
            if (_floaters.isNotEmpty) Positioned.fill(child: _buildFloaters()),
            if (_stuck && !_roundOver)
              ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildStuckOverlay(),
              ),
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
        padding: _compact
            ? const EdgeInsets.fromLTRB(6, 4, 8, 0)
            : const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            if (!_compact) ...[
              _buildOrderCard(),
              const SizedBox(width: KivooSpacing.sm),
            ],
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildOpponentRow(),
              ),
            ),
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
      color: KivooTheme.inkOnDark,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KivooTheme.rMd),
      ),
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
          color: KivooTheme.inkOnDark.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          border: Border.all(
            color: TileMatchPalette.woodDark.withValues(alpha: 0.35),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.18),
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
            color: TileMatchPalette.woodDark,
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
    final Color color = danger
        ? TileMatchPalette.enemyRed
        : TileMatchPalette.ink;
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
            color: on ? TileMatchPalette.teamGreen : KivooTheme.inkOnLight26,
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

  /// Leaving a live race is a resignation: ask first, then tell the server so
  /// the players who stayed get a result instead of watching the clock run down
  /// against someone who is already back on Home.
  Future<void> _leaveRace() async {
    if (!_netActive) {
      Navigator.of(context).maybePop();
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_isArabic ? 'تطلع من المباراة؟' : 'Leave the race?'),
        content: Text(
          _isArabic ? 'الخروج يُحسب انسحاب.' : 'Leaving counts as resignation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_isArabic ? 'اطلع' : 'Leave'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _net?.leave();
    // The server ends the race for everyone else when this socket goes away.
    // The leave above is the polite path; closing the connection is the proven
    // fallback, because a disconnect runs the same server handler and that one
    // ends the race. Only fall back once the race is really under way: during
    // the countdown or on a slow network the polite path is enough, and a
    // dropped socket there would cost someone a game they never lost.
    if (_raceStarted && !_roundOver) {
      Timer(const Duration(seconds: 2), () {
        _net?.detach();
        SocketService.socket.disconnect();
      });
    } else {
      _net?.detach();
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: _leaveRace,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[KivooTheme.successLight, KivooTheme.successLeaf],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: KivooTheme.successDark, width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic
              ? Icons.arrow_forward_ios_rounded
              : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: KivooTheme.inkOnDark,
        ),
      ),
    );
  }

  /// The order, drawn as a sandstone tag from this game's own world instead
  /// of a borrowed wooden sign: a carved plaque, the tile face itself, and a
  /// slim gold progress line. On phones it sits above the board as a wide
  /// tag; on wide screens it keeps the header slot.
  Widget _buildOrderCard({bool horizontal = false}) {
    final order = _engine.order;
    final progress = (order?.progress ?? 0).clamp(0.0, 1.0);
    final Widget label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[KivooTheme.goldLight, KivooTheme.goldAmber],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: TileMatchPalette.tileBorderGold, width: 1),
      ),
      child: Text(
        _t('orders'),
        style: const TextStyle(
          color: TileMatchPalette.woodBorder,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
        ),
      ),
    );
    final Widget face = _TileFace(
      symbol: order?.symbol ?? '🍬',
      size: horizontal ? 26 : 32,
      small: true,
    );
    final Widget count = Text(
      order == null ? '—' : '${order.target}×',
      style: TextStyle(
        color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
        fontSize: horizontal ? 15 : 17,
        fontWeight: FontWeight.w900,
      ),
    );
    final Widget bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: progress.toDouble(),
        minHeight: horizontal ? 5 : 6,
        backgroundColor: TileMatchPalette.paperSand,
        valueColor: const AlwaysStoppedAnimation<Color>(KivooTheme.goldVivid),
      ),
    );
    final Widget coins = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(
          Icons.monetization_on_rounded,
          size: 11,
          color: KivooTheme.goldAmber,
        ),
        const SizedBox(width: 2),
        Text(
          '${_engine.coins}',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w900,
            color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
          ),
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontal ? 8 : 7,
        vertical: horizontal ? 5 : 6,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            TileMatchPalette.paperWhite,
            TileMatchPalette.paperCream,
            TileMatchPalette.paperSand,
          ],
        ),
        borderRadius: BorderRadius.circular(horizontal ? 12 : 14),
        border: Border.all(color: TileMatchPalette.tileEdge, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KivooTheme.inkBlack.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                label,
                const SizedBox(width: 8),
                face,
                const SizedBox(width: 5),
                count,
                const SizedBox(width: 10),
                SizedBox(width: 64, child: bar),
                const SizedBox(width: 8),
                coins,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(child: label),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[face, const SizedBox(width: 4), count],
                ),
                const SizedBox(height: 5),
                bar,
                const SizedBox(height: 3),
                Center(child: coins),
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
        const SizedBox(height: KivooSpacing.xs),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: TileMatchPalette.tileEdgeBrown, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.timer_rounded,
                size: 12,
                color: KivooTheme.inkOnDark,
              ),
              const SizedBox(width: KivooSpacing.xs),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: KivooSpacing.sm),
              Text(
                _tutorialMode ? _t('tutorial') : '',
                style: const TextStyle(
                  color: KivooTheme.goldBright,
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

  /// The team HUD: my side against the other side, each with the share of the
  /// level it has cleared and who is on it.
  Widget _buildTeamHud() {
    final other = _myTeam == 'A' ? 'B' : 'A';
    final mine = <double>[_engine.progress];
    for (final mate in _mates) {
      mine.add(mate.progress);
    }
    final myScore = mine.isEmpty
        ? 0.0
        : mine.reduce((a, b) => a + b) / mine.length;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
        child: Row(
          children: [
            Expanded(
              child: _buildTeamBar(
                label: _t('yourTeam'),
                score: myScore,
                color: _teamGreen,
                names: <String>[_t('you'), ..._mates.map((m) => m.name)],
                highlight: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildTeamBar(
                label: _t('otherTeam'),
                score: _teamProgress[other] ?? 0,
                color: _enemyRed,
                names: _opponents.map((o) => o.name).toList(),
                highlight: false,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTeamBar({
    required String label,
    required double score,
    required Color color,
    required List<String> names,
    required bool highlight,
  }) {
    final safe = score.clamp(0.0, 1.0);
    final percent = (safe * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: highlight ? color : color.withValues(alpha: 0.5),
          width: highlight ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: KivooTheme.inkOnDark,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Container(
                  height: 5,
                  width: box.maxWidth,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  height: 5,
                  width: box.maxWidth * safe,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          if (names.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                names.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.inkOnDark.withValues(alpha: 0.75),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: _compact
            ? const EdgeInsets.fromLTRB(8, 0, 8, 2)
            : const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: KivooTheme.goldAmber,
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
        frame: mate.needsHelp ? KivooTheme.error : _teamGreen,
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
        width: _compact ? 48 : 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight
                    ? KivooTheme.successBright
                    : KivooTheme.successLime,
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
              width: _compact ? 32 : 38,
              height: _compact ? 32 : 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[KivooTheme.goldCream, KivooTheme.goldPale]
                      : const <Color>[
                          TileMatchPalette.tileCreamStart,
                          TileMatchPalette.tileCreamEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: KivooTheme.error.withValues(alpha: 0.6),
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
                    ? KivooTheme.error
                    : (TileMatchPalette.inkSoftFor(widget.isDarkMode)),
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
        final double pad = _compact ? 2.0 : 6.0;
        final availW = max(1.0, constraints.maxWidth - pad * 2);
        final availH = max(1.0, constraints.maxHeight - pad * 2);
        final cell = min(min(availW / cols, availH / rows), 96.0);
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
      padding: EdgeInsets.all(cell * (_compact ? 0.012 : 0.04)),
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
                size: cell * (_compact ? 0.99 : 0.92),
                dimmed: !playable,
                glow: hinted,
                dense: _compact,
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
      out.add(
        _FlightView(
          key: ValueKey<int>(f.id),
          flight: f,
          onDone: () => _endFlight(f),
        ),
      );
    }
    final d = _dragTile;
    if (d != null) {
      final c = _dragPos - _dragGrab;
      final size = _boardCell * 1.12;
      out.add(
        Positioned(
          left: c.dx - size / 2,
          top: c.dy - size / 2,
          width: size,
          height: size,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: _dragTilt,
              child: _TileFace(symbol: d.symbol, size: size, lifted: true),
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _buildStorage() {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _compact ? 8 : 16,
        vertical: _compact ? 0 : 2,
      ),
      child: Column(
        crossAxisAlignment: _compact
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center,
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
              shadows: const <Shadow>[
                Shadow(color: TileMatchPalette.whiteShadow, blurRadius: 2),
              ],
            ),
          ),
          SizedBox(height: _compact ? 1 : 2),
          Container(
            key: _storageKey,
            height: _compact ? 38 : 46,
            padding: const EdgeInsets.all(KivooSpacing.xs),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.blueTileStart,
                  TileMatchPalette.blueTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(KivooTheme.rSm),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.25),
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
                      width: _compact ? 36 : 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[
                                  TileMatchPalette.brownTileStart,
                                  TileMatchPalette.brownTileEnd,
                                ]
                              : (armed
                                    ? const <Color>[
                                        TileMatchPalette.creamTileStart,
                                        TileMatchPalette.creamTileEnd,
                                      ]
                                    : const <Color>[
                                        TileMatchPalette.navyTileStart,
                                        TileMatchPalette.navyTileEnd,
                                      ]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? KivooTheme.goldSoft
                              : TileMatchPalette.navyTileDeep,
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? Text(
                                  '🔒',
                                  style: TextStyle(
                                    fontSize: _compact ? 12 : 15,
                                  ),
                                )
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: TextStyle(
                                          fontSize: _compact ? 15 : 19,
                                        ),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: KivooTheme.inkOnDark
                                              .withValues(alpha: 0.85),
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
                                color: KivooTheme.inkOnDark.withValues(
                                  alpha: 0.75,
                                ),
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
    final double slotSize = _compact ? 30.0 : _traySlotSize;
    final double trayTile = _compact ? 28.0 : _trayTileSize;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _compact ? 8 : 12),
      child: Column(
        children: [
          AnimatedContainer(
            key: _trayKey,
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.all(_compact ? 4 : 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.woodTileStart,
                  _woodMid,
                  TileMatchPalette.woodTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _dragTile != null ? KivooTheme.goldVivid : _woodDark,
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
                if (_dragTile != null)
                  const BoxShadow(
                    color: TileMatchPalette.goldGlow,
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
              ],
            ),
            // Each box is exactly one tile big, so the tray never looks
            // roomier than what sits inside it. On a phone the tray runs the
            // full width instead of shrinking into a short bar: the boxes stay
            // square, the bar just gets longer.
            child: LayoutBuilder(
              builder: (context, trayBox) {
                final double slot = _compact
                    ? max(
                        30.0,
                        min(
                          46.0,
                          (trayBox.maxWidth -
                                  2 * TripleTileEngine.trayLimit) /
                              TripleTileEngine.trayLimit,
                        ),
                      )
                    : slotSize;
                final double face = _compact ? slot - 4 : trayTile;
                final Widget row = Row(
                  mainAxisSize: _compact ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: _compact
                      ? MainAxisAlignment.spaceBetween
                      : MainAxisAlignment.start,
                  children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                    index,
                  ) {
                  final tile =
                      index < _view.tray.length &&
                          !_hiddenTray.contains(_view.tray[index].id)
                      ? _view.tray[index]
                      : null;
                  return Container(
                    key: _traySlotKeys[index],
                    width: slot,
                    height: slot,
                    margin: EdgeInsets.symmetric(
                      horizontal: _compact ? 1 : 2,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[
                          TileMatchPalette.woodDeep,
                          TileMatchPalette.woodBorder,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: TileMatchPalette.woodDeepest,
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
                              size: face,
                              small: true,
                            ),
                          ),
                  );
                  }),
                );
                return _compact
                    ? row
                    : FittedBox(fit: BoxFit.scaleDown, child: row);
              },
            ),
          ),
          SizedBox(height: _compact ? 2 : 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: _compact ? 4 : 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? KivooTheme.error : KivooTheme.violetNeon,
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
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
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
              width: _compact ? 46 : 56,
              height: _compact ? 40 : 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[KivooTheme.goldLight, KivooTheme.goldSoft]
                      : const <Color>[KivooTheme.goldTint, KivooTheme.goldStar],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(KivooTheme.rMd),
                border: Border.all(
                  color: active
                      ? KivooTheme.amberActive
                      : KivooTheme.amberMuted,
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: _compact ? 20 : 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: KivooTheme.inkOnDark, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: KivooTheme.inkOnDark,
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
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    TileMatchPalette.tileCreamStart,
                    TileMatchPalette.overlayCream,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.error, width: 3),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🐪💨', style: TextStyle(fontSize: 34)),
                  const SizedBox(height: KivooSpacing.sm),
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
                      color: TileMatchPalette.overlayText,
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.md),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      backgroundColor: _ink.withValues(alpha: 0.2),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        KivooTheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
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
                        color: KivooTheme.errorBrick,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _won ? KivooTheme.goldWin : KivooTheme.errorBrick,
                  width: 3,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
                      color: TileMatchPalette.inkFor(widget.isDarkMode),
                    ),
                  ),
                  if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                    const SizedBox(height: 6),
                    Text(
                      _endReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KivooTheme.neutralGrey,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildStat(
                        _t('rank'),
                        '${_rank.clamp(1, _finalRanks?.length ?? (_opponents.length + _mates.length + 1))}'
                        ' / '
                        '${_finalRanks?.length ?? (_opponents.length + _mates.length + 1)}',
                      ),
                      _buildStat(_t('score'), '${_engine.score}'),
                      _buildStat(_t('coins'), '${_engine.coins}'),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.lg),
                  if (_finalRanks != null) ...[
                    const SizedBox(height: KivooSpacing.md),
                    Text(
                      _t('standings'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: TileMatchPalette.tileEdgeBrown,
                      ),
                    ),
                    const SizedBox(height: KivooSpacing.xs),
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
                            color: widget.isDarkMode
                                ? KivooTheme.inkOnDark
                                : _ink,
                          ),
                        ),
                      ),
                  ],
                  if (_netActive &&
                      _finalRanks == null &&
                      _opponents.any((b) => b.state == 'playing')) ...[
                    const SizedBox(height: KivooSpacing.lg),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.successBright,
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
                  const SizedBox(height: KivooSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
                      const SizedBox(width: KivooSpacing.sm),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
        border: Border.all(color: KivooTheme.goldBright, width: 1.5),
      ),
      child: Row(
        children: [
          const Text('💡', style: TextStyle(fontSize: 18)),
          const SizedBox(width: KivooSpacing.sm),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                tip,
                key: ValueKey<String>(tip),
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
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
              style: const TextStyle(
                color: KivooTheme.goldBright,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerCard({required List<Widget> children}) {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.6),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.goldWin, width: 3),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialDoneOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    return _centerCard(
      children: [
        Text(
          _t('tutorialDone'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: fg,
          ),
        ),
        const SizedBox(height: KivooSpacing.sm),
        Text(
          _t('tutorialDoneBody'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: fg),
        ),
        const SizedBox(height: KivooSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: KivooTheme.successBright,
              foregroundColor: _ink,
            ),
            onPressed: _afterTutorial,
            child: Text(
              _t('startRace'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWaitingOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    final text = _netActive
        ? '${_t('waitingPlayers')}  $_readyCount/$_readyTotal'
        : _t('connecting');
    return _centerCard(
      children: [
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(height: 14),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ],
    );
  }

  Widget _buildCountdownOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.45),
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(_countdown),
            tween: Tween<double>(begin: 1.6, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$_countdown',
                style: const TextStyle(
                  fontSize: 120,
                  fontWeight: FontWeight.w900,
                  color: KivooTheme.goldBright,
                ),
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
              color: KivooTheme.goldBright,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t('switchHint'),
            style: const TextStyle(color: KivooTheme.inkOnDark70, fontSize: 11),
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
            color: TileMatchPalette.inkFor(widget.isDarkMode),
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: KivooTheme.neutralGrey),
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
        ..shader =
            RadialGradient(
              colors: dark
                  ? const <Color>[
                      TileMatchPalette.mintGlowMid,
                      TileMatchPalette.mintGlowEnd,
                    ]
                  : const <Color>[
                      TileMatchPalette.mintGlowStart,
                      TileMatchPalette.mintGlowEnd,
                    ],
            ).createShader(
              Rect.fromCircle(center: sunCenter, radius: w * 0.30 * pulse),
            ),
    );
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()
        ..color = dark ? TileMatchPalette.mintGlowPaint : KivooTheme.goldCream,
    );

    // Drifting clouds / haze.
    void cloud(
      double speed,
      double offset,
      double y,
      double scale,
      double alpha,
    ) {
      final x = ((time * speed + offset) % 1.4 - 0.2) * w;
      final c = Paint()
        ..color = (dark ? TileMatchPalette.desertLight : KivooTheme.inkOnDark)
            .withValues(alpha: alpha);
      final s = w * 0.10 * scale;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: s * 2.4, height: s * 0.8),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x - s * 0.6, y - s * 0.2),
          width: s * 1.4,
          height: s * 0.8,
        ),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + s * 0.5, y - s * 0.15),
          width: s * 1.2,
          height: s * 0.7,
        ),
        c,
      );
    }

    cloud(0.012, 0.1, h * 0.12, 1.0, dark ? 0.08 : 0.55);
    cloud(0.008, 0.6, h * 0.20, 1.4, dark ? 0.06 : 0.45);
    cloud(0.016, 0.85, h * 0.05, 0.8, dark ? 0.05 : 0.4);

    // Birds crossing the sky, flapping.
    final birdPaint = Paint()
      ..color = dark
          ? TileMatchPalette.palmShadowDark
          : TileMatchPalette.shadowBlack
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
        ..quadraticBezierTo(
          x + s / 2,
          yy - s * (0.5 + 0.4 * flap),
          x + s,
          yy + flap * s * 0.3,
        );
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
        ..quadraticBezierTo(
          w * 0.75 + dx,
          baseY + lift * 0.6,
          w * 1.1 + dx,
          baseY - lift * 0.4,
        )
        ..lineTo(w * 1.1, h)
        ..lineTo(-w * 0.1, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneDarkA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneDarkB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneDarkC, 4);
    } else {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneLightA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneLightB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneLightC, 4);
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark
          ? TileMatchPalette.groundDark
          : TileMatchPalette.groundLight;
    void cactus(double x, double y, double s) {
      RRect r(double l, double tp, double ww, double hh, double rad) =>
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, tp, ww, hh),
            Radius.circular(rad),
          );
      canvas.drawRRect(
        r(x - s * 0.10, y - s, s * 0.20, s, s * 0.10),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42, s * 0.08),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52, s * 0.08),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14),
        cactusPaint,
      );
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // Floating dust / fireflies drifting upward.
    final mote = Paint();
    for (var i = 0; i < 26; i++) {
      final speed = 0.015 + (i % 5) * 0.006;
      final yy = h * (1.05 - ((time * speed + i * 0.137) % 1.1));
      final xx = w * (((i * 61) % 97) / 97) + sin(time * 0.8 + i) * 14;
      final a =
          (0.12 + 0.18 * (0.5 + 0.5 * sin(time * 2 + i))) * (dark ? 1.4 : 0.9);
      mote.color = (dark ? TileMatchPalette.moteGold : KivooTheme.inkOnDark)
          .withValues(alpha: a.clamp(0.0, 0.5));
      canvas.drawCircle(Offset(xx, yy), 1.2 + (i % 3) * 0.7, mote);
    }

    // Soft vignette so the board pops. The shader only depends on the canvas
    // size and the theme, so build it once and reuse it across frames.
    if (_vignetteSize != size || _vignetteShader == null) {
      _vignetteSize = size;
      _vignetteShader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: <Color>[
          Colors.transparent,
          KivooTheme.inkBlack.withValues(alpha: dark ? 0.32 : 0.12),
        ],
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
    this.dense = false,
  });

  final String symbol;
  final double size;
  final bool dimmed;
  final bool lifted;
  final bool glow;
  final bool small;
  final bool dense;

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
                  colors: <Color>[
                    TileMatchPalette.sandstoneStart,
                    TileMatchPalette.sandstoneEnd,
                  ],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(
                      alpha: lifted ? 0.45 : 0.30,
                    ),
                    blurRadius: lifted ? 8 : 4,
                    offset: Offset(0, lifted ? 5 : 2),
                  ),
                  if (glow)
                    const BoxShadow(
                      color: KivooTheme.goldVivid,
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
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
                  colors: <Color>[
                    TileMatchPalette.paperWhite,
                    TileMatchPalette.paperCream,
                    TileMatchPalette.paperSand,
                  ],
                ),
                border: Border.all(
                  color: glow ? KivooTheme.goldSoft : TileMatchPalette.tileEdge,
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
                              KivooTheme.inkOnDark.withValues(alpha: 0.65),
                              KivooTheme.inkOnDark.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      symbol,
                      style: TextStyle(
                        fontSize: size *
                            (dense
                                ? 0.64
                                : (small ? 0.52 : 0.50)),
                        shadows: const <Shadow>[
                          Shadow(
                            color: TileMatchPalette.textShadow,
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    if (dimmed)
                      Positioned.fill(
                        child: ColoredBox(
                          color: KivooTheme.inkBlack.withValues(alpha: 0.30),
                        ),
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

class _FlightViewState extends State<_FlightView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final f = widget.flight;
    _c =
        AnimationController(
            vsync: this,
            duration: Duration(
              milliseconds: f.matched ? 820 : (f.springBack ? 380 : 420),
            ),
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
              final syms = <String>[
                for (final g in f.ghosts) g.symbol,
                f.symbol,
              ];
              for (var i = 0; i < spots.length; i++) {
                final r = spots[i];
                if (i < f.ghosts.length) {
                  children.add(
                    Positioned.fromRect(
                      rect: r,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: TileMatchPalette.woodDeep,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  );
                }
                final sz = r.width * 0.95;
                final tileCenter = (i == spots.length - 1 && pt == 0)
                    ? center
                    : r.center;
                if (pt > 0 || i < f.ghosts.length) {
                  children.add(
                    Positioned(
                      left: tileCenter.dx - sz / 2,
                      top: tileCenter.dy - sz / 2,
                      width: sz,
                      height: sz,
                      child: Opacity(
                        opacity: fade.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: pt > 0 ? scale : 1.0,
                          child: _TileFace(
                            symbol: syms[i],
                            size: sz,
                            small: true,
                          ),
                        ),
                      ),
                    ),
                  );
                }
                if (pt > 0) {
                  children.add(
                    Positioned.fill(
                      child: CustomPaint(painter: _BurstPainter(r.center, pt)),
                    ),
                  );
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

  Widget _flying(
    Offset center,
    double size,
    double angle,
    double arc,
    _Flight f,
  ) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2 - arc,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: angle,
        child: _TileFace(
          symbol: f.symbol,
          size: size,
          lifted: !f.springBack,
          small: size < 48,
        ),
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
        ..color = KivooTheme.goldVivid.withValues(alpha: fade),
    );
    final p = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * 2 * pi / 10 + 0.3;
      final d = 10 + 40 * Curves.easeOut.transform(t);
      p.color =
          (i.isEven
                  ? TileMatchPalette.confettiGold
                  : TileMatchPalette.confettiOrange)
              .withValues(alpha: fade);
      canvas.drawCircle(
        center + Offset(cos(a), sin(a)) * d,
        3.2 * fade + 0.6,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.center != center;
}

/// One reaction in the air: the emoji with the reactor's avatar beside it,
/// rising from near the bottom of the screen to the top while it fades out.
class _Floater {
  const _Floater(this.id, this.emoji, this.name);
  final int id;
  final String emoji;
  final String name;
}

class _FloatingEmote extends StatefulWidget {
  const _FloatingEmote({
    super.key,
    required this.emoji,
    required this.name,
    required this.onDone,
  });

  final String emoji;
  final String name;
  final VoidCallback onDone;

  @override
  State<_FloatingEmote> createState() => _FloatingEmoteState();
}

class _FloatingEmoteState extends State<_FloatingEmote>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? '?'
        : widget.name.trim().characters.first.toUpperCase();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final fade = _c.value < 0.7 ? 1.0 : (1 - (_c.value - 0.7) / 0.3);
        return Align(
          alignment: Alignment(0.55, 0.95 - 1.75 * t),
          child: Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: RepaintBoundary(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(widget.emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 6),
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          KivooTheme.violetBright,
                          KivooTheme.violetDark,
                        ],
                      ),
                      border: Border.all(
                        color: KivooTheme.inkOnDark70,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: KivooTheme.inkOnDark,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}


  final bool isDarkMode;

  /// Pins the screen's own Random (bot speeds, helper timing, emotes) so
  /// screenshot tests are deterministic. Null keeps the current behaviour:
  /// an unseeded Random. The board itself is dealt by the engine from
  /// [_raceSeed], which is already deterministic offline.
  final int? randomSeed;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
    this.randomSeed,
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
  static const Color _sand = TileMatchPalette.sand;
  static const Color _sandDeep = TileMatchPalette.sandDeep;
  static const Color _woodDark = TileMatchPalette.woodDark;
  static const Color _woodMid = TileMatchPalette.woodMid;
  static const Color _ink = TileMatchPalette.ink;
  static const Color _teamGreen = TileMatchPalette.teamGreen;
  static const Color _enemyRed = TileMatchPalette.enemyRed;

  late final Random _rng = Random(widget.randomSeed);

  // ---- motion state
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _storageKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();
  final List<GlobalKey> _traySlotKeys = List<GlobalKey>.generate(
    TripleTileEngine.trayLimit,
    (_) => GlobalKey(),
  );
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
  // Narrow screens (phones) get a tighter chrome so the board keeps the
  // space: same widgets, smaller sizes. Wide screens are untouched.
  bool _compact = false;
  int _secondsLeft = 0;
  Timer? _clock;
  // Bumped by the 1 s clock and the 850 ms race tick so only the clock /
  // race-progress subtree rebuilds (_buildOpponentRow, _buildMateStrip and
  // the stuck overlay, via ValueListenableBuilder), instead of the whole
  // screen — background, board, storage and tray — on every tick.
  final ValueNotifier<int> _clockTick = ValueNotifier<int>(0);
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
  // A solo online room has no human opponents: bots fill the empty seats so
  // the race still has an opponent and a real win path (UNO does the same).
  bool _soloBots = false;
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

  /// The room's team split, straight from the server: which side each player
  /// is on and my own side. Empty when the server sent no teams.
  Map<String, String> _teamOf = <String, String>{};
  String _myTeam = '';
  /// Both sides' scores as the server sends them with every progress message.
  /// My own side is computed on this screen instead, so it moves the moment a
  /// tile clears; the other side follows the server.
  Map<String, double> _teamProgress = <String, double>{};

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
    'otherTeam': 'فريق الخصم',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'كسبت! 🏆',
    'lost': 'خسرت',
    'timeUp': 'خلص الوقت',
    'timeUpWin': 'خلص الوقت وتقدمك كان الأعلى، كسبت! 🏆',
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
    'storageHint':
        'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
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
    'tutorialDoneBody':
        'The big level has loads of stacked tiles. Let us start!',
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
    'otherTeam': 'Other team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'timeUpWin': 'Time is up - you had the most progress. You won! 🏆',
    'trayFull': 'The tray filled up',
    'noHelpReason': 'The tray filled up',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason':
        'Your teammate cleared their board first - the whole team wins!',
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
      // The deal seed comes from _rng (not wall-clock time) so a seeded
      // screen — e.g. screenshot tests with randomSeed — deals the same
      // board every run. Unseeded, _rng is random per launch as before.
      _startRound(lvl: TripleTileLevel.grand(), seed: _rng.nextInt(1 << 31));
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
        _teamOf = <String, String>{};
        final teams = m['teams'];
        if (teams is List) {
          for (final t in teams) {
            if (t is! Map) continue;
            final tid = (t['id'] ?? '').toString();
            final ids = t['players'];
            if (tid.isEmpty || ids is! List) continue;
            for (final pid in ids) {
              _teamOf[pid.toString()] = tid;
            }
          }
        }
        _myTeam = _teamOf[(m['me'] ?? '').toString()] ?? '';
        _teamProgress = <String, double>{};
        final tp = m['teamProgress'];
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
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
    // Teammates race on the same board, so their progress has to land on the
    // mate chips too, and the message carries both sides' scores.
    net.onProgressData = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final progress = ((m['progress'] ?? 0) as num).toDouble();
      final tp = m['teamProgress'];
      setState(() {
        for (final b in _opponents) {
          if (b.id == id) b.progress = progress;
        }
        for (final b in _mates) {
          if (b.id == id) b.progress = progress;
        }
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
      });
    };
    net.onPlayerDone = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final state = (m['state'] ?? '').toString();
      final bots = <_Bot>[
        ..._opponents.where((b) => b.id == id),
        ..._mates.where((b) => b.id == id),
      ];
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
      // Solo rooms already ranked against the bots on this screen. The server
      // sees one player and would call every solo finish first place.
      if (_soloBots) return;
      final mine = ranks.where((r) => r['id'] == _myId).toList();
      setState(() {
        _finalRanks = ranks;
        if (mine.isNotEmpty)
          _rank = ((mine.first['rank'] ?? _rank) as num).toInt();
        _spectating = false;
        _roundOver = true;
        _tutorialOverlay = false;
        // The server's rank is the single source for both the label and the
        // stats write.
        _won = _rank == 1;
      });
      if (_netActive && !_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: _won);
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
      _addFloater(emoji, name);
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
      if (!mounted || !_spectating || id != _watchId || _specEngine == null)
        return;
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

  /// Reactions float up the screen instead of covering the board: a small
  /// emoji with the reactor's avatar beside it, rising and fading out. They
  /// are drawn in an IgnorePointer layer so taps always reach the tiles, and
  /// several can be in the air at once.
  final List<_Floater> _floaters = <_Floater>[];
  int _floaterSeq = 0;

  void _addFloater(String emoji, String name) {
    if (!mounted) return;
    final f = _Floater(++_floaterSeq, emoji, name);
    setState(() => _floaters.add(f));
  }

  void _removeFloater(int id) {
    if (!mounted) return;
    if (_floaters.every((f) => f.id != id)) return;
    setState(() => _floaters.removeWhere((f) => f.id == id));
  }

  Widget _buildFloaters() {
    return IgnorePointer(
      child: Stack(
        children: [
          for (final f in _floaters)
            Positioned.fill(
              child: _FloatingEmote(
                key: ValueKey<int>(f.id),
                emoji: f.emoji,
                name: f.name,
                onDone: () => _removeFloater(f.id),
              ),
            ),
        ],
      ),
    );
  }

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
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
    _clockTick.dispose();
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
    _soloBots = false;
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
      _mates = <_Bot>[];
    } else if (_netActive) {
      const avatars = <String>['🦊', '🦁', '🐺', '🐼', '🐯', '🦉'];
      final others = _roster
          .where((r) => (r['id'] ?? '').toString() != _myId)
          .toList();
      // The server splits the room into two sides: my side shares the level
      // with me (green chips, the mate strip and the team HUD) and the other
      // side races against me (red chips, the opponent row).
      final mates = <Map<String, dynamic>>[];
      final rivals = <Map<String, dynamic>>[];
      for (final r in others) {
        final team = _teamOf[(r['id'] ?? '').toString()] ?? '';
        if (_myTeam.isNotEmpty && team == _myTeam) {
          mates.add(r);
        } else {
          rivals.add(r);
        }
      }
      var seat = 0;
      _opponents = <_Bot>[
        for (final r in rivals)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      _mates = <_Bot>[
        for (final r in mates)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      if (_opponents.isEmpty) {
        // Solo room: fill the other seats with bots paced to still be racing
        // when the clock runs out, so the player can win on progress.
        _soloBots = true;
        _opponents = _buildOpponents(level, paceFactor: 1.9);
      }
    } else {
      _opponents = _buildOpponents(level);
      _mates = <_Bot>[];
    }

    if (!level.tutorial) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      _secondsLeft -= 1;
      if (_stuckNoMates && _engine.isStuck) {
        _stuckSecondsLeft -= 1;
        if (_stuckSecondsLeft <= 0) {
          _engine.giveUp();
          lostNoHelp = true;
        }
      }
      // Only the clock / race-progress subtree rebuilds (ValueListenableBuilder
      // on _clockTick); the board, background and storage stay untouched.
      // _finish below rebuilds the whole screen when the round ends.
      _clockTick.value++;
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
      });
    }

    if (!level.tutorial && (!_netActive || _soloBots)) {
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

  /// [paceFactor] stretches how long the bots need to clear their board.
  List<_Bot> _buildOpponents(TripleTileLevel level, {double paceFactor = 1.0}) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15 * paceFactor;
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
    // A teammate depositing / taking a tile changes the visible storage, so
    // that still needs a full rebuild — but only when it actually happens.
    final storageBefore = List.of(_engine.storage);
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
    var storageChanged = storageBefore.length != _engine.storage.length;
    if (!storageChanged) {
      for (var i = 0; i < storageBefore.length; i++) {
        if (!identical(storageBefore[i], _engine.storage[i])) {
          storageChanged = true;
          break;
        }
      }
    }
    // Opponent / mate progress lives in a ValueListenableBuilder subtree, so
    // the tick only bumps it instead of rebuilding the whole screen.
    _clockTick.value++;
    if (storageChanged) setState(() {});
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
  /// Runs inside the race tick (no setState of its own — the tick bumps
  /// _clockTick and rebuilds the whole screen only when the storage changed);
  /// returns toast messages.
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
    var rank = (ahead + 1).clamp(1, 6);
    if (_soloBots || !_netActive) {
      // Solo and offline rounds rank against the bots on this screen, because
      // the server only knows about the one human in the room. The same rows
      // feed the standings list, the label and the stats write.
      final rows = <Map<String, dynamic>>[];
      var seat = 0;
      for (final b in everyone) {
        seat += 1;
        rows.add(<String, dynamic>{
          'id': b.id.isEmpty ? 'bot$seat' : b.id,
          'name': b.name,
          'progress': b.progress,
          'state': b.finished ? 'won' : 'playing',
        });
      }
      rows.add(<String, dynamic>{
        'id': _myId,
        'name': '',
        'progress': playerProgress,
        'state': 'playing',
      });
      rows.sort((a, b) => ((b['progress'] as num).toDouble())
          .compareTo((a['progress'] as num).toDouble()));
      for (var i = 0; i < rows.length; i++) {
        rows[i]['rank'] = i + 1;
      }
      final myRow = rows.firstWhere(
        (r) => r['id'] == _myId,
        orElse: () => rows.first,
      );
      rank = ((myRow['rank'] ?? rank) as num).toInt();
      _finalRanks = rows;
      if (!_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: won || rank == 1);
      }
    }
    // The result screen and the stats write both read the rank: first place is
    // a win, whether the board was cleared or the clock ran out with the most
    // progress. One source, so the screen and the profile cannot disagree.
    final isWin = won || rank == 1;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = isWin;
      _endReason = isWin && !won ? _t('timeUpWin') : reason;
      _rank = rank;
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
        _toast(
          empty
              ? '${helper.name} ${_t('emptied')}'
              : '${helper.name} ${_t('luckCard')}',
        );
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
    final moved =
        outcome.kind == MoveKind.moved ||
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
    } else if (boardRect != null &&
        center.dy > boardRect.bottom - _boardCell * 0.2) {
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
        _launch(
          _Flight(
            id: _flightSeq++,
            symbol: tile.symbol,
            from: dragRect,
            to: storageRect!.deflate(6),
            matched: false,
            ghosts: const <_Ghost>[],
          ),
        );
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
    if (!mounted) return;
    AppBanner.show(
      context,
      message,
      type: AppBanner.typeFor(message),
      duration: const Duration(milliseconds: 2200),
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
                        ? const <Color>[
                            TileMatchPalette.boardDarkStart,
                            TileMatchPalette.boardDarkEnd,
                          ]
                        : const <Color>[
                            TileMatchPalette.tileFaceLight,
                            _sandDeep,
                          ],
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
              child: LayoutBuilder(
                builder: (context, box) {
                  // Wide screens: the board gets the full height on the left
                  // and the storage, tray and power-ups move into a side
                  // column on the right. Narrow screens keep the stacked
                  // layout unchanged.
                  final bool wide = box.maxWidth >= 900;
                  _compact = !wide;
                  final Widget board = Expanded(
                    child: IgnorePointer(
                      ignoring: _spectating,
                      child: RepaintBoundary(child: _buildBoard()),
                    ),
                  );
                  final Widget side = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IgnorePointer(
                        ignoring: _spectating,
                        child: _buildStorage(),
                      ),
                      const SizedBox(height: 6),
                      IgnorePointer(ignoring: _spectating, child: _buildTray()),
                      const SizedBox(height: KivooSpacing.sm),
                      _spectating ? _buildSpectateBar() : _buildPowerUps(),
                      const SizedBox(height: KivooSpacing.sm),
                    ],
                  );
                  return Column(
                    children: [
                      _buildHeader(),
                      if (_netActive && _myTeam.isNotEmpty && _raceStarted)
                        ValueListenableBuilder<int>(
                          valueListenable: _clockTick,
                          builder: (context, _, _) => _buildTeamHud(),
                        ),
                      ValueListenableBuilder<int>(
                        valueListenable: _clockTick,
                        builder: (context, _, _) => _buildMateStrip(),
                      ),
                      if (_tutorialMode && !_roundOver) _buildTutorialTip(),
                      if (!wide) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _buildOrderCard(horizontal: true),
                          ),
                        ),
                        board,
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildStorage(),
                        ),
                        SizedBox(height: _compact ? 3 : 6),
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildTray(),
                        ),
                        SizedBox(height: _compact ? 4 : KivooSpacing.sm),
                        _spectating ? _buildSpectateBar() : _buildPowerUps(),
                        SizedBox(height: _compact ? 2 : KivooSpacing.sm),
                      ] else
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              board,
                              const SizedBox(width: 14),
                              SizedBox(
                                width: 340,
                                child: SingleChildScrollView(child: side),
                              ),
                              const SizedBox(width: 10),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            ..._buildMotionLayer(),
            if (_floaters.isNotEmpty) Positioned.fill(child: _buildFloaters()),
            if (_stuck && !_roundOver)
              ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildStuckOverlay(),
              ),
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
        padding: _compact
            ? const EdgeInsets.fromLTRB(6, 4, 8, 0)
            : const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            if (!_compact) ...[
              _buildOrderCard(),
              const SizedBox(width: KivooSpacing.sm),
            ],
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildOpponentRow(),
              ),
            ),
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
      color: KivooTheme.inkOnDark,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KivooTheme.rMd),
      ),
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
          color: KivooTheme.inkOnDark.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          border: Border.all(
            color: TileMatchPalette.woodDark.withValues(alpha: 0.35),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.18),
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
            color: TileMatchPalette.woodDark,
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
    final Color color = danger
        ? TileMatchPalette.enemyRed
        : TileMatchPalette.ink;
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
            color: on ? TileMatchPalette.teamGreen : KivooTheme.inkOnLight26,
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

  /// Leaving a live race is a resignation: ask first, then tell the server so
  /// the players who stayed get a result instead of watching the clock run down
  /// against someone who is already back on Home.
  Future<void> _leaveRace() async {
    if (!_netActive) {
      Navigator.of(context).maybePop();
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_isArabic ? 'تطلع من المباراة؟' : 'Leave the race?'),
        content: Text(
          _isArabic ? 'الخروج يُحسب انسحاب.' : 'Leaving counts as resignation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_isArabic ? 'اطلع' : 'Leave'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _net?.leave();
    // The server ends the race for everyone else when this socket goes away.
    // The leave above is the polite path; closing the connection is the proven
    // fallback, because a disconnect runs the same server handler and that one
    // ends the race. Only fall back once the race is really under way: during
    // the countdown or on a slow network the polite path is enough, and a
    // dropped socket there would cost someone a game they never lost.
    if (_raceStarted && !_roundOver) {
      Timer(const Duration(seconds: 2), () {
        _net?.detach();
        SocketService.socket.disconnect();
      });
    } else {
      _net?.detach();
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: _leaveRace,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[KivooTheme.successLight, KivooTheme.successLeaf],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: KivooTheme.successDark, width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic
              ? Icons.arrow_forward_ios_rounded
              : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: KivooTheme.inkOnDark,
        ),
      ),
    );
  }

  /// The order, drawn as a sandstone tag from this game's own world instead
  /// of a borrowed wooden sign: a carved plaque, the tile face itself, and a
  /// slim gold progress line. On phones it sits above the board as a wide
  /// tag; on wide screens it keeps the header slot.
  Widget _buildOrderCard({bool horizontal = false}) {
    final order = _engine.order;
    final progress = (order?.progress ?? 0).clamp(0.0, 1.0);
    final Widget label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[KivooTheme.goldLight, KivooTheme.goldAmber],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: TileMatchPalette.tileBorderGold, width: 1),
      ),
      child: Text(
        _t('orders'),
        style: const TextStyle(
          color: TileMatchPalette.woodBorder,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
        ),
      ),
    );
    final Widget face = _TileFace(
      symbol: order?.symbol ?? '🍬',
      size: horizontal ? 26 : 32,
      small: true,
    );
    final Widget count = Text(
      order == null ? '—' : '${order.target}×',
      style: TextStyle(
        color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
        fontSize: horizontal ? 15 : 17,
        fontWeight: FontWeight.w900,
      ),
    );
    final Widget bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: progress.toDouble(),
        minHeight: horizontal ? 5 : 6,
        backgroundColor: TileMatchPalette.paperSand,
        valueColor: const AlwaysStoppedAnimation<Color>(KivooTheme.goldVivid),
      ),
    );
    final Widget coins = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(
          Icons.monetization_on_rounded,
          size: 11,
          color: KivooTheme.goldAmber,
        ),
        const SizedBox(width: 2),
        Text(
          '${_engine.coins}',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w900,
            color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
          ),
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontal ? 8 : 7,
        vertical: horizontal ? 5 : 6,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            TileMatchPalette.paperWhite,
            TileMatchPalette.paperCream,
            TileMatchPalette.paperSand,
          ],
        ),
        borderRadius: BorderRadius.circular(horizontal ? 12 : 14),
        border: Border.all(color: TileMatchPalette.tileEdge, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KivooTheme.inkBlack.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                label,
                const SizedBox(width: 8),
                face,
                const SizedBox(width: 5),
                count,
                const SizedBox(width: 10),
                SizedBox(width: 64, child: bar),
                const SizedBox(width: 8),
                coins,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(child: label),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[face, const SizedBox(width: 4), count],
                ),
                const SizedBox(height: 5),
                bar,
                const SizedBox(height: 3),
                Center(child: coins),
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
        const SizedBox(height: KivooSpacing.xs),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: TileMatchPalette.tileEdgeBrown, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.timer_rounded,
                size: 12,
                color: KivooTheme.inkOnDark,
              ),
              const SizedBox(width: KivooSpacing.xs),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: KivooSpacing.sm),
              Text(
                _tutorialMode ? _t('tutorial') : '',
                style: const TextStyle(
                  color: KivooTheme.goldBright,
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

  /// The team HUD: my side against the other side, each with the share of the
  /// level it has cleared and who is on it.
  Widget _buildTeamHud() {
    final other = _myTeam == 'A' ? 'B' : 'A';
    final mine = <double>[_engine.progress];
    for (final mate in _mates) {
      mine.add(mate.progress);
    }
    final myScore = mine.isEmpty
        ? 0.0
        : mine.reduce((a, b) => a + b) / mine.length;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
        child: Row(
          children: [
            Expanded(
              child: _buildTeamBar(
                label: _t('yourTeam'),
                score: myScore,
                color: _teamGreen,
                names: <String>[_t('you'), ..._mates.map((m) => m.name)],
                highlight: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildTeamBar(
                label: _t('otherTeam'),
                score: _teamProgress[other] ?? 0,
                color: _enemyRed,
                names: _opponents.map((o) => o.name).toList(),
                highlight: false,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTeamBar({
    required String label,
    required double score,
    required Color color,
    required List<String> names,
    required bool highlight,
  }) {
    final safe = score.clamp(0.0, 1.0);
    final percent = (safe * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: highlight ? color : color.withValues(alpha: 0.5),
          width: highlight ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: KivooTheme.inkOnDark,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Container(
                  height: 5,
                  width: box.maxWidth,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  height: 5,
                  width: box.maxWidth * safe,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          if (names.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                names.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.inkOnDark.withValues(alpha: 0.75),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: _compact
            ? const EdgeInsets.fromLTRB(8, 0, 8, 2)
            : const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: KivooTheme.goldAmber,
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
        frame: mate.needsHelp ? KivooTheme.error : _teamGreen,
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
        width: _compact ? 48 : 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight
                    ? KivooTheme.successBright
                    : KivooTheme.successLime,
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
              width: _compact ? 32 : 38,
              height: _compact ? 32 : 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[KivooTheme.goldCream, KivooTheme.goldPale]
                      : const <Color>[
                          TileMatchPalette.tileCreamStart,
                          TileMatchPalette.tileCreamEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: KivooTheme.error.withValues(alpha: 0.6),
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
                    ? KivooTheme.error
                    : (TileMatchPalette.inkSoftFor(widget.isDarkMode)),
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
        final double pad = _compact ? 2.0 : 6.0;
        final availW = max(1.0, constraints.maxWidth - pad * 2);
        final availH = max(1.0, constraints.maxHeight - pad * 2);
        final cell = min(min(availW / cols, availH / rows), 96.0);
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
      padding: EdgeInsets.all(cell * (_compact ? 0.012 : 0.04)),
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
                size: cell * (_compact ? 0.99 : 0.92),
                dimmed: !playable,
                glow: hinted,
                dense: _compact,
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
      out.add(
        _FlightView(
          key: ValueKey<int>(f.id),
          flight: f,
          onDone: () => _endFlight(f),
        ),
      );
    }
    final d = _dragTile;
    if (d != null) {
      final c = _dragPos - _dragGrab;
      final size = _boardCell * 1.12;
      out.add(
        Positioned(
          left: c.dx - size / 2,
          top: c.dy - size / 2,
          width: size,
          height: size,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: _dragTilt,
              child: _TileFace(symbol: d.symbol, size: size, lifted: true),
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _buildStorage() {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _compact ? 8 : 16,
        vertical: _compact ? 0 : 2,
      ),
      child: Column(
        crossAxisAlignment: _compact
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.center,
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
              shadows: const <Shadow>[
                Shadow(color: TileMatchPalette.whiteShadow, blurRadius: 2),
              ],
            ),
          ),
          SizedBox(height: _compact ? 1 : 2),
          Container(
            key: _storageKey,
            height: _compact ? 38 : 46,
            padding: const EdgeInsets.all(KivooSpacing.xs),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.blueTileStart,
                  TileMatchPalette.blueTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(KivooTheme.rSm),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.25),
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
                      width: _compact ? 36 : 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[
                                  TileMatchPalette.brownTileStart,
                                  TileMatchPalette.brownTileEnd,
                                ]
                              : (armed
                                    ? const <Color>[
                                        TileMatchPalette.creamTileStart,
                                        TileMatchPalette.creamTileEnd,
                                      ]
                                    : const <Color>[
                                        TileMatchPalette.navyTileStart,
                                        TileMatchPalette.navyTileEnd,
                                      ]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? KivooTheme.goldSoft
                              : TileMatchPalette.navyTileDeep,
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? Text(
                                  '🔒',
                                  style: TextStyle(
                                    fontSize: _compact ? 12 : 15,
                                  ),
                                )
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: TextStyle(
                                          fontSize: _compact ? 15 : 19,
                                        ),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: KivooTheme.inkOnDark
                                              .withValues(alpha: 0.85),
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
                                color: KivooTheme.inkOnDark.withValues(
                                  alpha: 0.75,
                                ),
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
    final double slotSize = _compact ? 30.0 : _traySlotSize;
    final double trayTile = _compact ? 28.0 : _trayTileSize;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _compact ? 8 : 12),
      child: Column(
        children: [
          AnimatedContainer(
            key: _trayKey,
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.all(_compact ? 4 : 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.woodTileStart,
                  _woodMid,
                  TileMatchPalette.woodTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _dragTile != null ? KivooTheme.goldVivid : _woodDark,
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
                if (_dragTile != null)
                  const BoxShadow(
                    color: TileMatchPalette.goldGlow,
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
              ],
            ),
            // Each box is exactly one tile big, so the tray never looks
            // roomier than what sits inside it. On a phone the tray runs the
            // full width instead of shrinking into a short bar: the boxes stay
            // square, the bar just gets longer.
            child: LayoutBuilder(
              builder: (context, trayBox) {
                final double slot = _compact
                    ? max(
                        30.0,
                        min(
                          46.0,
                          (trayBox.maxWidth -
                                  2 * TripleTileEngine.trayLimit) /
                              TripleTileEngine.trayLimit,
                        ),
                      )
                    : slotSize;
                final double face = _compact ? slot - 4 : trayTile;
                final Widget row = Row(
                  mainAxisSize: _compact ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: _compact
                      ? MainAxisAlignment.spaceBetween
                      : MainAxisAlignment.start,
                  children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                    index,
                  ) {
                  final tile =
                      index < _view.tray.length &&
                          !_hiddenTray.contains(_view.tray[index].id)
                      ? _view.tray[index]
                      : null;
                  return Container(
                    key: _traySlotKeys[index],
                    width: slot,
                    height: slot,
                    margin: EdgeInsets.symmetric(
                      horizontal: _compact ? 1 : 2,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[
                          TileMatchPalette.woodDeep,
                          TileMatchPalette.woodBorder,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: TileMatchPalette.woodDeepest,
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
                              size: face,
                              small: true,
                            ),
                          ),
                  );
                  }),
                );
                return _compact
                    ? row
                    : FittedBox(fit: BoxFit.scaleDown, child: row);
              },
            ),
          ),
          SizedBox(height: _compact ? 2 : 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: _compact ? 4 : 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? KivooTheme.error : KivooTheme.violetNeon,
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
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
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
              width: _compact ? 46 : 56,
              height: _compact ? 40 : 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[KivooTheme.goldLight, KivooTheme.goldSoft]
                      : const <Color>[KivooTheme.goldTint, KivooTheme.goldStar],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(KivooTheme.rMd),
                border: Border.all(
                  color: active
                      ? KivooTheme.amberActive
                      : KivooTheme.amberMuted,
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: _compact ? 20 : 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: KivooTheme.inkOnDark, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: KivooTheme.inkOnDark,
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
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    TileMatchPalette.tileCreamStart,
                    TileMatchPalette.overlayCream,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.error, width: 3),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🐪💨', style: TextStyle(fontSize: 34)),
                  const SizedBox(height: KivooSpacing.sm),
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
                      color: TileMatchPalette.overlayText,
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.md),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      backgroundColor: _ink.withValues(alpha: 0.2),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        KivooTheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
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
                        color: KivooTheme.errorBrick,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _won ? KivooTheme.goldWin : KivooTheme.errorBrick,
                  width: 3,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
                      color: TileMatchPalette.inkFor(widget.isDarkMode),
                    ),
                  ),
                  if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                    const SizedBox(height: 6),
                    Text(
                      _endReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KivooTheme.neutralGrey,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildStat(
                        _t('rank'),
                        '${_rank.clamp(1, _finalRanks?.length ?? (_opponents.length + _mates.length + 1))}'
                        ' / '
                        '${_finalRanks?.length ?? (_opponents.length + _mates.length + 1)}',
                      ),
                      _buildStat(_t('score'), '${_engine.score}'),
                      _buildStat(_t('coins'), '${_engine.coins}'),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.lg),
                  if (_finalRanks != null) ...[
                    const SizedBox(height: KivooSpacing.md),
                    Text(
                      _t('standings'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: TileMatchPalette.tileEdgeBrown,
                      ),
                    ),
                    const SizedBox(height: KivooSpacing.xs),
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
                            color: widget.isDarkMode
                                ? KivooTheme.inkOnDark
                                : _ink,
                          ),
                        ),
                      ),
                  ],
                  if (_netActive &&
                      _finalRanks == null &&
                      _opponents.any((b) => b.state == 'playing')) ...[
                    const SizedBox(height: KivooSpacing.lg),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.successBright,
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
                  const SizedBox(height: KivooSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
                      const SizedBox(width: KivooSpacing.sm),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
        border: Border.all(color: KivooTheme.goldBright, width: 1.5),
      ),
      child: Row(
        children: [
          const Text('💡', style: TextStyle(fontSize: 18)),
          const SizedBox(width: KivooSpacing.sm),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                tip,
                key: ValueKey<String>(tip),
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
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
              style: const TextStyle(
                color: KivooTheme.goldBright,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerCard({required List<Widget> children}) {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.6),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.goldWin, width: 3),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialDoneOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    return _centerCard(
      children: [
        Text(
          _t('tutorialDone'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: fg,
          ),
        ),
        const SizedBox(height: KivooSpacing.sm),
        Text(
          _t('tutorialDoneBody'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: fg),
        ),
        const SizedBox(height: KivooSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: KivooTheme.successBright,
              foregroundColor: _ink,
            ),
            onPressed: _afterTutorial,
            child: Text(
              _t('startRace'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWaitingOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    final text = _netActive
        ? '${_t('waitingPlayers')}  $_readyCount/$_readyTotal'
        : _t('connecting');
    return _centerCard(
      children: [
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(height: 14),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ],
    );
  }

  Widget _buildCountdownOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.45),
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(_countdown),
            tween: Tween<double>(begin: 1.6, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$_countdown',
                style: const TextStyle(
                  fontSize: 120,
                  fontWeight: FontWeight.w900,
                  color: KivooTheme.goldBright,
                ),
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
              color: KivooTheme.goldBright,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t('switchHint'),
            style: const TextStyle(color: KivooTheme.inkOnDark70, fontSize: 11),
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
            color: TileMatchPalette.inkFor(widget.isDarkMode),
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: KivooTheme.neutralGrey),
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
        ..shader =
            RadialGradient(
              colors: dark
                  ? const <Color>[
                      TileMatchPalette.mintGlowMid,
                      TileMatchPalette.mintGlowEnd,
                    ]
                  : const <Color>[
                      TileMatchPalette.mintGlowStart,
                      TileMatchPalette.mintGlowEnd,
                    ],
            ).createShader(
              Rect.fromCircle(center: sunCenter, radius: w * 0.30 * pulse),
            ),
    );
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()
        ..color = dark ? TileMatchPalette.mintGlowPaint : KivooTheme.goldCream,
    );

    // Drifting clouds / haze.
    void cloud(
      double speed,
      double offset,
      double y,
      double scale,
      double alpha,
    ) {
      final x = ((time * speed + offset) % 1.4 - 0.2) * w;
      final c = Paint()
        ..color = (dark ? TileMatchPalette.desertLight : KivooTheme.inkOnDark)
            .withValues(alpha: alpha);
      final s = w * 0.10 * scale;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: s * 2.4, height: s * 0.8),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x - s * 0.6, y - s * 0.2),
          width: s * 1.4,
          height: s * 0.8,
        ),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + s * 0.5, y - s * 0.15),
          width: s * 1.2,
          height: s * 0.7,
        ),
        c,
      );
    }

    cloud(0.012, 0.1, h * 0.12, 1.0, dark ? 0.08 : 0.55);
    cloud(0.008, 0.6, h * 0.20, 1.4, dark ? 0.06 : 0.45);
    cloud(0.016, 0.85, h * 0.05, 0.8, dark ? 0.05 : 0.4);

    // Birds crossing the sky, flapping.
    final birdPaint = Paint()
      ..color = dark
          ? TileMatchPalette.palmShadowDark
          : TileMatchPalette.shadowBlack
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
        ..quadraticBezierTo(
          x + s / 2,
          yy - s * (0.5 + 0.4 * flap),
          x + s,
          yy + flap * s * 0.3,
        );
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
        ..quadraticBezierTo(
          w * 0.75 + dx,
          baseY + lift * 0.6,
          w * 1.1 + dx,
          baseY - lift * 0.4,
        )
        ..lineTo(w * 1.1, h)
        ..lineTo(-w * 0.1, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneDarkA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneDarkB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneDarkC, 4);
    } else {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneLightA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneLightB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneLightC, 4);
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark
          ? TileMatchPalette.groundDark
          : TileMatchPalette.groundLight;
    void cactus(double x, double y, double s) {
      RRect r(double l, double tp, double ww, double hh, double rad) =>
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, tp, ww, hh),
            Radius.circular(rad),
          );
      canvas.drawRRect(
        r(x - s * 0.10, y - s, s * 0.20, s, s * 0.10),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42, s * 0.08),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52, s * 0.08),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14),
        cactusPaint,
      );
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // Floating dust / fireflies drifting upward.
    final mote = Paint();
    for (var i = 0; i < 26; i++) {
      final speed = 0.015 + (i % 5) * 0.006;
      final yy = h * (1.05 - ((time * speed + i * 0.137) % 1.1));
      final xx = w * (((i * 61) % 97) / 97) + sin(time * 0.8 + i) * 14;
      final a =
          (0.12 + 0.18 * (0.5 + 0.5 * sin(time * 2 + i))) * (dark ? 1.4 : 0.9);
      mote.color = (dark ? TileMatchPalette.moteGold : KivooTheme.inkOnDark)
          .withValues(alpha: a.clamp(0.0, 0.5));
      canvas.drawCircle(Offset(xx, yy), 1.2 + (i % 3) * 0.7, mote);
    }

    // Soft vignette so the board pops. The shader only depends on the canvas
    // size and the theme, so build it once and reuse it across frames.
    if (_vignetteSize != size || _vignetteShader == null) {
      _vignetteSize = size;
      _vignetteShader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: <Color>[
          Colors.transparent,
          KivooTheme.inkBlack.withValues(alpha: dark ? 0.32 : 0.12),
        ],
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
    this.dense = false,
  });

  final String symbol;
  final double size;
  final bool dimmed;
  final bool lifted;
  final bool glow;
  final bool small;
  final bool dense;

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
                  colors: <Color>[
                    TileMatchPalette.sandstoneStart,
                    TileMatchPalette.sandstoneEnd,
                  ],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(
                      alpha: lifted ? 0.45 : 0.30,
                    ),
                    blurRadius: lifted ? 8 : 4,
                    offset: Offset(0, lifted ? 5 : 2),
                  ),
                  if (glow)
                    const BoxShadow(
                      color: KivooTheme.goldVivid,
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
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
                  colors: <Color>[
                    TileMatchPalette.paperWhite,
                    TileMatchPalette.paperCream,
                    TileMatchPalette.paperSand,
                  ],
                ),
                border: Border.all(
                  color: glow ? KivooTheme.goldSoft : TileMatchPalette.tileEdge,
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
                              KivooTheme.inkOnDark.withValues(alpha: 0.65),
                              KivooTheme.inkOnDark.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      symbol,
                      style: TextStyle(
                        fontSize: size *
                            (dense
                                ? 0.64
                                : (small ? 0.52 : 0.50)),
                        shadows: const <Shadow>[
                          Shadow(
                            color: TileMatchPalette.textShadow,
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    if (dimmed)
                      Positioned.fill(
                        child: ColoredBox(
                          color: KivooTheme.inkBlack.withValues(alpha: 0.30),
                        ),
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

class _FlightViewState extends State<_FlightView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final f = widget.flight;
    _c =
        AnimationController(
            vsync: this,
            duration: Duration(
              milliseconds: f.matched ? 820 : (f.springBack ? 380 : 420),
            ),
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
              final syms = <String>[
                for (final g in f.ghosts) g.symbol,
                f.symbol,
              ];
              for (var i = 0; i < spots.length; i++) {
                final r = spots[i];
                if (i < f.ghosts.length) {
                  children.add(
                    Positioned.fromRect(
                      rect: r,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: TileMatchPalette.woodDeep,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  );
                }
                final sz = r.width * 0.95;
                final tileCenter = (i == spots.length - 1 && pt == 0)
                    ? center
                    : r.center;
                if (pt > 0 || i < f.ghosts.length) {
                  children.add(
                    Positioned(
                      left: tileCenter.dx - sz / 2,
                      top: tileCenter.dy - sz / 2,
                      width: sz,
                      height: sz,
                      child: Opacity(
                        opacity: fade.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: pt > 0 ? scale : 1.0,
                          child: _TileFace(
                            symbol: syms[i],
                            size: sz,
                            small: true,
                          ),
                        ),
                      ),
                    ),
                  );
                }
                if (pt > 0) {
                  children.add(
                    Positioned.fill(
                      child: CustomPaint(painter: _BurstPainter(r.center, pt)),
                    ),
                  );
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

  Widget _flying(
    Offset center,
    double size,
    double angle,
    double arc,
    _Flight f,
  ) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2 - arc,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: angle,
        child: _TileFace(
          symbol: f.symbol,
          size: size,
          lifted: !f.springBack,
          small: size < 48,
        ),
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
        ..color = KivooTheme.goldVivid.withValues(alpha: fade),
    );
    final p = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * 2 * pi / 10 + 0.3;
      final d = 10 + 40 * Curves.easeOut.transform(t);
      p.color =
          (i.isEven
                  ? TileMatchPalette.confettiGold
                  : TileMatchPalette.confettiOrange)
              .withValues(alpha: fade);
      canvas.drawCircle(
        center + Offset(cos(a), sin(a)) * d,
        3.2 * fade + 0.6,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.center != center;
}

/// One reaction in the air: the emoji with the reactor's avatar beside it,
/// rising from near the bottom of the screen to the top while it fades out.
class _Floater {
  const _Floater(this.id, this.emoji, this.name);
  final int id;
  final String emoji;
  final String name;
}

class _FloatingEmote extends StatefulWidget {
  const _FloatingEmote({
    super.key,
    required this.emoji,
    required this.name,
    required this.onDone,
  });

  final String emoji;
  final String name;
  final VoidCallback onDone;

  @override
  State<_FloatingEmote> createState() => _FloatingEmoteState();
}

class _FloatingEmoteState extends State<_FloatingEmote>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? '?'
        : widget.name.trim().characters.first.toUpperCase();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final fade = _c.value < 0.7 ? 1.0 : (1 - (_c.value - 0.7) / 0.3);
        return Align(
          alignment: Alignment(0.55, 0.95 - 1.75 * t),
          child: Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: RepaintBoundary(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(widget.emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 6),
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          KivooTheme.violetBright,
                          KivooTheme.violetDark,
                        ],
                      ),
                      border: Border.all(
                        color: KivooTheme.inkOnDark70,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: KivooTheme.inkOnDark,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}


  final bool isDarkMode;

  /// Pins the screen's own Random (bot speeds, helper timing, emotes) so
  /// screenshot tests are deterministic. Null keeps the current behaviour:
  /// an unseeded Random. The board itself is dealt by the engine from
  /// [_raceSeed], which is already deterministic offline.
  final int? randomSeed;

  const TileMatchGameScreen({
    super.key,
    this.roomCode = '',
    required this.currentLanguage,
    required this.isDarkMode,
    this.randomSeed,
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
  static const Color _sand = TileMatchPalette.sand;
  static const Color _sandDeep = TileMatchPalette.sandDeep;
  static const Color _woodDark = TileMatchPalette.woodDark;
  static const Color _woodMid = TileMatchPalette.woodMid;
  static const Color _ink = TileMatchPalette.ink;
  static const Color _teamGreen = TileMatchPalette.teamGreen;
  static const Color _enemyRed = TileMatchPalette.enemyRed;

  late final Random _rng = Random(widget.randomSeed);

  // ---- motion state
  late final AnimationController _bg = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 40),
  )..repeat();
  final GlobalKey _stackKey = GlobalKey();
  final GlobalKey _boardKey = GlobalKey();
  final GlobalKey _storageKey = GlobalKey();
  final GlobalKey _trayKey = GlobalKey();
  final List<GlobalKey> _traySlotKeys = List<GlobalKey>.generate(
    TripleTileEngine.trayLimit,
    (_) => GlobalKey(),
  );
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
  // Narrow screens (phones) get a tighter chrome so the board keeps the
  // space: same widgets, smaller sizes. Wide screens are untouched.
  bool _compact = false;
  int _secondsLeft = 0;
  Timer? _clock;
  // Bumped by the 1 s clock and the 850 ms race tick so only the clock /
  // race-progress subtree rebuilds (_buildOpponentRow, _buildMateStrip and
  // the stuck overlay, via ValueListenableBuilder), instead of the whole
  // screen — background, board, storage and tray — on every tick.
  final ValueNotifier<int> _clockTick = ValueNotifier<int>(0);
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
  // A solo online room has no human opponents: bots fill the empty seats so
  // the race still has an opponent and a real win path (UNO does the same).
  bool _soloBots = false;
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

  /// The room's team split, straight from the server: which side each player
  /// is on and my own side. Empty when the server sent no teams.
  Map<String, String> _teamOf = <String, String>{};
  String _myTeam = '';
  /// Both sides' scores as the server sends them with every progress message.
  /// My own side is computed on this screen instead, so it moves the moment a
  /// tile clears; the other side follows the server.
  Map<String, double> _teamProgress = <String, double>{};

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
    'otherTeam': 'فريق الخصم',
    'opponents': 'الخصوم',
    'rescues': 'مساعدات',
    'rank': 'المركز',
    'score': 'النقاط',
    'coins': 'العملات',
    'teamCoins': 'عملات الفريق',
    'won': 'كسبت! 🏆',
    'lost': 'خسرت',
    'timeUp': 'خلص الوقت',
    'timeUpWin': 'خلص الوقت وتقدمك كان الأعلى، كسبت! 🏆',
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
    'storageHint':
        'اضغط على خانة في المستودع بعدين اختار بلاطة، أو اضغط مطوّل على البلاطة',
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
    'tutorialDoneBody':
        'The big level has loads of stacked tiles. Let us start!',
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
    'otherTeam': 'Other team',
    'opponents': 'Opponents',
    'rescues': 'Rescues',
    'rank': 'Rank',
    'score': 'Score',
    'coins': 'Coins',
    'teamCoins': 'Team coins',
    'won': 'You won! 🏆',
    'lost': 'You lost',
    'timeUp': 'Time is up',
    'timeUpWin': 'Time is up - you had the most progress. You won! 🏆',
    'trayFull': 'The tray filled up',
    'noHelpReason': 'The tray filled up',
    'enemyWonReason': 'Someone on the other team cleared their board first',
    'mateWonReason':
        'Your teammate cleared their board first - the whole team wins!',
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
      // The deal seed comes from _rng (not wall-clock time) so a seeded
      // screen — e.g. screenshot tests with randomSeed — deals the same
      // board every run. Unseeded, _rng is random per launch as before.
      _startRound(lvl: TripleTileLevel.grand(), seed: _rng.nextInt(1 << 31));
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
        _teamOf = <String, String>{};
        final teams = m['teams'];
        if (teams is List) {
          for (final t in teams) {
            if (t is! Map) continue;
            final tid = (t['id'] ?? '').toString();
            final ids = t['players'];
            if (tid.isEmpty || ids is! List) continue;
            for (final pid in ids) {
              _teamOf[pid.toString()] = tid;
            }
          }
        }
        _myTeam = _teamOf[(m['me'] ?? '').toString()] ?? '';
        _teamProgress = <String, double>{};
        final tp = m['teamProgress'];
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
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
    // Teammates race on the same board, so their progress has to land on the
    // mate chips too, and the message carries both sides' scores.
    net.onProgressData = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final progress = ((m['progress'] ?? 0) as num).toDouble();
      final tp = m['teamProgress'];
      setState(() {
        for (final b in _opponents) {
          if (b.id == id) b.progress = progress;
        }
        for (final b in _mates) {
          if (b.id == id) b.progress = progress;
        }
        if (tp is Map) {
          for (final e in tp.entries) {
            final v = e.value;
            if (v is num) _teamProgress[e.key.toString()] = v.toDouble();
          }
        }
      });
    };
    net.onPlayerDone = (m) {
      if (!mounted) return;
      final id = (m['id'] ?? '').toString();
      final state = (m['state'] ?? '').toString();
      final bots = <_Bot>[
        ..._opponents.where((b) => b.id == id),
        ..._mates.where((b) => b.id == id),
      ];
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
      // Solo rooms already ranked against the bots on this screen. The server
      // sees one player and would call every solo finish first place.
      if (_soloBots) return;
      final mine = ranks.where((r) => r['id'] == _myId).toList();
      setState(() {
        _finalRanks = ranks;
        if (mine.isNotEmpty)
          _rank = ((mine.first['rank'] ?? _rank) as num).toInt();
        _spectating = false;
        _roundOver = true;
        _tutorialOverlay = false;
        // The server's rank is the single source for both the label and the
        // stats write.
        _won = _rank == 1;
      });
      if (_netActive && !_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: _won);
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
      _addFloater(emoji, name);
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
      if (!mounted || !_spectating || id != _watchId || _specEngine == null)
        return;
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

  /// Reactions float up the screen instead of covering the board: a small
  /// emoji with the reactor's avatar beside it, rising and fading out. They
  /// are drawn in an IgnorePointer layer so taps always reach the tiles, and
  /// several can be in the air at once.
  final List<_Floater> _floaters = <_Floater>[];
  int _floaterSeq = 0;

  void _addFloater(String emoji, String name) {
    if (!mounted) return;
    final f = _Floater(++_floaterSeq, emoji, name);
    setState(() => _floaters.add(f));
  }

  void _removeFloater(int id) {
    if (!mounted) return;
    if (_floaters.every((f) => f.id != id)) return;
    setState(() => _floaters.removeWhere((f) => f.id == id));
  }

  Widget _buildFloaters() {
    return IgnorePointer(
      child: Stack(
        children: [
          for (final f in _floaters)
            Positioned.fill(
              child: _FloatingEmote(
                key: ValueKey<int>(f.id),
                emoji: f.emoji,
                name: f.name,
                onDone: () => _removeFloater(f.id),
              ),
            ),
        ],
      ),
    );
  }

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
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
    _clockTick.dispose();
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
    _soloBots = false;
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
      _mates = <_Bot>[];
    } else if (_netActive) {
      const avatars = <String>['🦊', '🦁', '🐺', '🐼', '🐯', '🦉'];
      final others = _roster
          .where((r) => (r['id'] ?? '').toString() != _myId)
          .toList();
      // The server splits the room into two sides: my side shares the level
      // with me (green chips, the mate strip and the team HUD) and the other
      // side races against me (red chips, the opponent row).
      final mates = <Map<String, dynamic>>[];
      final rivals = <Map<String, dynamic>>[];
      for (final r in others) {
        final team = _teamOf[(r['id'] ?? '').toString()] ?? '';
        if (_myTeam.isNotEmpty && team == _myTeam) {
          mates.add(r);
        } else {
          rivals.add(r);
        }
      }
      var seat = 0;
      _opponents = <_Bot>[
        for (final r in rivals)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      _mates = <_Bot>[
        for (final r in mates)
          _Bot(
            name: (r['name'] ?? '').toString(),
            avatar: avatars[seat++ % avatars.length],
            speed: 0,
          )..id = (r['id'] ?? '').toString(),
      ];
      if (_opponents.isEmpty) {
        // Solo room: fill the other seats with bots paced to still be racing
        // when the clock runs out, so the player can win on progress.
        _soloBots = true;
        _opponents = _buildOpponents(level, paceFactor: 1.9);
      }
    } else {
      _opponents = _buildOpponents(level);
      _mates = <_Bot>[];
    }

    if (!level.tutorial) {
      _clock = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted || _roundOver) {
        timer.cancel();
        return;
      }
      var lostNoHelp = false;
      _secondsLeft -= 1;
      if (_stuckNoMates && _engine.isStuck) {
        _stuckSecondsLeft -= 1;
        if (_stuckSecondsLeft <= 0) {
          _engine.giveUp();
          lostNoHelp = true;
        }
      }
      // Only the clock / race-progress subtree rebuilds (ValueListenableBuilder
      // on _clockTick); the board, background and storage stay untouched.
      // _finish below rebuilds the whole screen when the round ends.
      _clockTick.value++;
      if (lostNoHelp) {
        _finish(won: false, reason: _t('noHelpReason'));
        return;
      }
      if (_secondsLeft <= 0) {
        _finish(won: false, reason: _t('timeUp'));
      }
      });
    }

    if (!level.tutorial && (!_netActive || _soloBots)) {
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

  /// [paceFactor] stretches how long the bots need to clear their board.
  List<_Bot> _buildOpponents(TripleTileLevel level, {double paceFactor = 1.0}) {
    final names = _isArabic
        ? const <String>['ماري', 'شمعة', 'نظرة']
        : const <String>['Marie', 'Sham', 'Nazra'];
    final avatars = const <String>['🦊', '🦁', '🐺'];
    final pace = level.seconds * 1.15 * paceFactor;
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
    // A teammate depositing / taking a tile changes the visible storage, so
    // that still needs a full rebuild — but only when it actually happens.
    final storageBefore = List.of(_engine.storage);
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
    var storageChanged = storageBefore.length != _engine.storage.length;
    if (!storageChanged) {
      for (var i = 0; i < storageBefore.length; i++) {
        if (!identical(storageBefore[i], _engine.storage[i])) {
          storageChanged = true;
          break;
        }
      }
    }
    // Opponent / mate progress lives in a ValueListenableBuilder subtree, so
    // the tick only bumps it instead of rebuilding the whole screen.
    _clockTick.value++;
    if (storageChanged) setState(() {});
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
  /// Runs inside the race tick (no setState of its own — the tick bumps
  /// _clockTick and rebuilds the whole screen only when the storage changed);
  /// returns toast messages.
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
    var rank = (ahead + 1).clamp(1, 6);
    if (_soloBots || !_netActive) {
      // Solo and offline rounds rank against the bots on this screen, because
      // the server only knows about the one human in the room. The same rows
      // feed the standings list, the label and the stats write.
      final rows = <Map<String, dynamic>>[];
      var seat = 0;
      for (final b in everyone) {
        seat += 1;
        rows.add(<String, dynamic>{
          'id': b.id.isEmpty ? 'bot$seat' : b.id,
          'name': b.name,
          'progress': b.progress,
          'state': b.finished ? 'won' : 'playing',
        });
      }
      rows.add(<String, dynamic>{
        'id': _myId,
        'name': '',
        'progress': playerProgress,
        'state': 'playing',
      });
      rows.sort((a, b) => ((b['progress'] as num).toDouble())
          .compareTo((a['progress'] as num).toDouble()));
      for (var i = 0; i < rows.length; i++) {
        rows[i]['rank'] = i + 1;
      }
      final myRow = rows.firstWhere(
        (r) => r['id'] == _myId,
        orElse: () => rows.first,
      );
      rank = ((myRow['rank'] ?? rank) as num).toInt();
      _finalRanks = rows;
      if (!_recordedResult) {
        _recordedResult = true;
        PlayerStats.recordCurrentGame(won: won || rank == 1);
      }
    }
    // The result screen and the stats write both read the rank: first place is
    // a win, whether the board was cleared or the clock ran out with the most
    // progress. One source, so the screen and the profile cannot disagree.
    final isWin = won || rank == 1;
    setState(() {
      _roundOver = true;
      _stuck = false;
      _won = isWin;
      _endReason = isWin && !won ? _t('timeUpWin') : reason;
      _rank = rank;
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
        _toast(
          empty
              ? '${helper.name} ${_t('emptied')}'
              : '${helper.name} ${_t('luckCard')}',
        );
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
    final moved =
        outcome.kind == MoveKind.moved ||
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
    } else if (boardRect != null &&
        center.dy > boardRect.bottom - _boardCell * 0.2) {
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
        _launch(
          _Flight(
            id: _flightSeq++,
            symbol: tile.symbol,
            from: dragRect,
            to: storageRect!.deflate(6),
            matched: false,
            ghosts: const <_Ghost>[],
          ),
        );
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
    if (!mounted) return;
    AppBanner.show(
      context,
      message,
      type: AppBanner.typeFor(message),
      duration: const Duration(milliseconds: 2200),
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
                        ? const <Color>[
                            TileMatchPalette.boardDarkStart,
                            TileMatchPalette.boardDarkEnd,
                          ]
                        : const <Color>[
                            TileMatchPalette.tileFaceLight,
                            _sandDeep,
                          ],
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
              child: LayoutBuilder(
                builder: (context, box) {
                  // Wide screens: the board gets the full height on the left
                  // and the storage, tray and power-ups move into a side
                  // column on the right. Narrow screens keep the stacked
                  // layout unchanged.
                  final bool wide = box.maxWidth >= 900;
                  _compact = !wide;
                  final Widget board = Expanded(
                    child: IgnorePointer(
                      ignoring: _spectating,
                      child: RepaintBoundary(child: _buildBoard()),
                    ),
                  );
                  final Widget side = Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IgnorePointer(
                        ignoring: _spectating,
                        child: _buildStorage(),
                      ),
                      const SizedBox(height: 6),
                      IgnorePointer(ignoring: _spectating, child: _buildTray()),
                      const SizedBox(height: KivooSpacing.sm),
                      _spectating ? _buildSpectateBar() : _buildPowerUps(),
                      const SizedBox(height: KivooSpacing.sm),
                    ],
                  );
                  return Column(
                    children: [
                      _buildHeader(),
                      if (_netActive && _myTeam.isNotEmpty && _raceStarted)
                        ValueListenableBuilder<int>(
                          valueListenable: _clockTick,
                          builder: (context, _, _) => _buildTeamHud(),
                        ),
                      ValueListenableBuilder<int>(
                        valueListenable: _clockTick,
                        builder: (context, _, _) => _buildMateStrip(),
                      ),
                      if (_tutorialMode && !_roundOver) _buildTutorialTip(),
                      if (!wide) ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 2),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _buildOrderCard(horizontal: true),
                          ),
                        ),
                        board,
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildStorage(),
                        ),
                        SizedBox(height: _compact ? 3 : 6),
                        IgnorePointer(
                          ignoring: _spectating,
                          child: _buildTray(),
                        ),
                        SizedBox(height: _compact ? 4 : KivooSpacing.sm),
                        _spectating ? _buildSpectateBar() : _buildPowerUps(),
                        SizedBox(height: _compact ? 2 : KivooSpacing.sm),
                      ] else
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              board,
                              const SizedBox(width: 14),
                              SizedBox(
                                width: 340,
                                child: SingleChildScrollView(child: side),
                              ),
                              const SizedBox(width: 10),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            ..._buildMotionLayer(),
            if (_floaters.isNotEmpty) Positioned.fill(child: _buildFloaters()),
            if (_stuck && !_roundOver)
              ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildStuckOverlay(),
              ),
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
        padding: _compact
            ? const EdgeInsets.fromLTRB(6, 4, 8, 0)
            : const EdgeInsets.fromLTRB(8, 8, 10, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildBackButton(),
            const SizedBox(width: 6),
            if (!_compact) ...[
              _buildOrderCard(),
              const SizedBox(width: KivooSpacing.sm),
            ],
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: _clockTick,
                builder: (context, _, _) => _buildOpponentRow(),
              ),
            ),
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
      color: KivooTheme.inkOnDark,
      elevation: 10,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(KivooTheme.rMd),
      ),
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
          color: KivooTheme.inkOnDark.withValues(alpha: 0.92),
          shape: BoxShape.circle,
          border: Border.all(
            color: TileMatchPalette.woodDark.withValues(alpha: 0.35),
            width: 1.6,
          ),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.18),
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
            color: TileMatchPalette.woodDark,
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
    final Color color = danger
        ? TileMatchPalette.enemyRed
        : TileMatchPalette.ink;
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
            color: on ? TileMatchPalette.teamGreen : KivooTheme.inkOnLight26,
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

  /// Leaving a live race is a resignation: ask first, then tell the server so
  /// the players who stayed get a result instead of watching the clock run down
  /// against someone who is already back on Home.
  Future<void> _leaveRace() async {
    if (!_netActive) {
      Navigator.of(context).maybePop();
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_isArabic ? 'تطلع من المباراة؟' : 'Leave the race?'),
        content: Text(
          _isArabic ? 'الخروج يُحسب انسحاب.' : 'Leaving counts as resignation.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_isArabic ? 'إلغاء' : 'Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_isArabic ? 'اطلع' : 'Leave'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    _net?.leave();
    // The server ends the race for everyone else when this socket goes away.
    // The leave above is the polite path; closing the connection is the proven
    // fallback, because a disconnect runs the same server handler and that one
    // ends the race. Only fall back once the race is really under way: during
    // the countdown or on a slow network the polite path is enough, and a
    // dropped socket there would cost someone a game they never lost.
    if (_raceStarted && !_roundOver) {
      Timer(const Duration(seconds: 2), () {
        _net?.detach();
        SocketService.socket.disconnect();
      });
    } else {
      _net?.detach();
    }
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  Widget _buildBackButton() {
    return GestureDetector(
      onTap: _leaveRace,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[KivooTheme.successLight, KivooTheme.successLeaf],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: KivooTheme.successDark, width: 2),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.inkBlack.withValues(alpha: 0.25),
              blurRadius: 5,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(
          _isArabic
              ? Icons.arrow_forward_ios_rounded
              : Icons.arrow_back_ios_new_rounded,
          size: 15,
          color: KivooTheme.inkOnDark,
        ),
      ),
    );
  }

  /// The order, drawn as a sandstone tag from this game's own world instead
  /// of a borrowed wooden sign: a carved plaque, the tile face itself, and a
  /// slim gold progress line. On phones it sits above the board as a wide
  /// tag; on wide screens it keeps the header slot.
  Widget _buildOrderCard({bool horizontal = false}) {
    final order = _engine.order;
    final progress = (order?.progress ?? 0).clamp(0.0, 1.0);
    final Widget label = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: <Color>[KivooTheme.goldLight, KivooTheme.goldAmber],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: TileMatchPalette.tileBorderGold, width: 1),
      ),
      child: Text(
        _t('orders'),
        style: const TextStyle(
          color: TileMatchPalette.woodBorder,
          fontSize: 8,
          fontWeight: FontWeight.w900,
          letterSpacing: 0.4,
        ),
      ),
    );
    final Widget face = _TileFace(
      symbol: order?.symbol ?? '🍬',
      size: horizontal ? 26 : 32,
      small: true,
    );
    final Widget count = Text(
      order == null ? '—' : '${order.target}×',
      style: TextStyle(
        color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
        fontSize: horizontal ? 15 : 17,
        fontWeight: FontWeight.w900,
      ),
    );
    final Widget bar = ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: progress.toDouble(),
        minHeight: horizontal ? 5 : 6,
        backgroundColor: TileMatchPalette.paperSand,
        valueColor: const AlwaysStoppedAnimation<Color>(KivooTheme.goldVivid),
      ),
    );
    final Widget coins = Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(
          Icons.monetization_on_rounded,
          size: 11,
          color: KivooTheme.goldAmber,
        ),
        const SizedBox(width: 2),
        Text(
          '${_engine.coins}',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w900,
            color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
          ),
        ),
      ],
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontal ? 8 : 7,
        vertical: horizontal ? 5 : 6,
      ),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            TileMatchPalette.paperWhite,
            TileMatchPalette.paperCream,
            TileMatchPalette.paperSand,
          ],
        ),
        borderRadius: BorderRadius.circular(horizontal ? 12 : 14),
        border: Border.all(color: TileMatchPalette.tileEdge, width: 2),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KivooTheme.inkBlack.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: horizontal
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                label,
                const SizedBox(width: 8),
                face,
                const SizedBox(width: 5),
                count,
                const SizedBox(width: 10),
                SizedBox(width: 64, child: bar),
                const SizedBox(width: 8),
                coins,
              ],
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(child: label),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[face, const SizedBox(width: 4), count],
                ),
                const SizedBox(height: 5),
                bar,
                const SizedBox(height: 3),
                Center(child: coins),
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
        const SizedBox(height: KivooSpacing.xs),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: _ink.withValues(alpha: 0.78),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: TileMatchPalette.tileEdgeBrown, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.timer_rounded,
                size: 12,
                color: KivooTheme.inkOnDark,
              ),
              const SizedBox(width: KivooSpacing.xs),
              Text(
                '$minutes:$seconds',
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: KivooSpacing.sm),
              Text(
                _tutorialMode ? _t('tutorial') : '',
                style: const TextStyle(
                  color: KivooTheme.goldBright,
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

  /// The team HUD: my side against the other side, each with the share of the
  /// level it has cleared and who is on it.
  Widget _buildTeamHud() {
    final other = _myTeam == 'A' ? 'B' : 'A';
    final mine = <double>[_engine.progress];
    for (final mate in _mates) {
      mine.add(mate.progress);
    }
    final myScore = mine.isEmpty
        ? 0.0
        : mine.reduce((a, b) => a + b) / mine.length;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 2),
        child: Row(
          children: [
            Expanded(
              child: _buildTeamBar(
                label: _t('yourTeam'),
                score: myScore,
                color: _teamGreen,
                names: <String>[_t('you'), ..._mates.map((m) => m.name)],
                highlight: true,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _buildTeamBar(
                label: _t('otherTeam'),
                score: _teamProgress[other] ?? 0,
                color: _enemyRed,
                names: _opponents.map((o) => o.name).toList(),
                highlight: false,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTeamBar({
    required String label,
    required double score,
    required Color color,
    required List<String> names,
    required bool highlight,
  }) {
    final safe = score.clamp(0.0, 1.0);
    final percent = (safe * 100).round();
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 8, 6),
      decoration: BoxDecoration(
        color: _ink.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(
          color: highlight ? color : color.withValues(alpha: 0.5),
          width: highlight ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: KivooTheme.inkOnDark,
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          LayoutBuilder(
            builder: (context, box) => Stack(
              children: [
                Container(
                  height: 5,
                  width: box.maxWidth,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  height: 5,
                  width: box.maxWidth * safe,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          if (names.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                names.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.inkOnDark.withValues(alpha: 0.75),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildMateStrip() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Padding(
        padding: _compact
            ? const EdgeInsets.fromLTRB(8, 0, 8, 2)
            : const EdgeInsets.fromLTRB(12, 2, 12, 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final mate in _mates.take(1)) _buildMateChip(mate),
            const SizedBox(width: 6),
            _buildPlayerChip(
              name: _t('you'),
              avatar: '😎',
              progress: _engine.progress,
              frame: KivooTheme.goldAmber,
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
        frame: mate.needsHelp ? KivooTheme.error : _teamGreen,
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
        width: _compact ? 48 : 56,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: highlight
                    ? KivooTheme.successBright
                    : KivooTheme.successLime,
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
              width: _compact ? 32 : 38,
              height: _compact ? 32 : 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: highlight
                      ? const <Color>[KivooTheme.goldCream, KivooTheme.goldPale]
                      : const <Color>[
                          TileMatchPalette.tileCreamStart,
                          TileMatchPalette.tileCreamEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                border: Border.all(color: frame, width: 2.5),
                boxShadow: badge != null
                    ? <BoxShadow>[
                        BoxShadow(
                          color: KivooTheme.error.withValues(alpha: 0.6),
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
                    ? KivooTheme.error
                    : (TileMatchPalette.inkSoftFor(widget.isDarkMode)),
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
        final double pad = _compact ? 2.0 : 6.0;
        final availW = max(1.0, constraints.maxWidth - pad * 2);
        final availH = max(1.0, constraints.maxHeight - pad * 2);
        final cell = min(min(availW / cols, availH / rows), 96.0);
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
      padding: EdgeInsets.all(cell * (_compact ? 0.012 : 0.04)),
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
                size: cell * (_compact ? 0.99 : 0.92),
                dimmed: !playable,
                glow: hinted,
                dense: _compact,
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
      out.add(
        _FlightView(
          key: ValueKey<int>(f.id),
          flight: f,
          onDone: () => _endFlight(f),
        ),
      );
    }
    final d = _dragTile;
    if (d != null) {
      final c = _dragPos - _dragGrab;
      final size = _boardCell * 1.12;
      out.add(
        Positioned(
          left: c.dx - size / 2,
          top: c.dy - size / 2,
          width: size,
          height: size,
          child: IgnorePointer(
            child: Transform.rotate(
              angle: _dragTilt,
              child: _TileFace(symbol: d.symbol, size: size, lifted: true),
            ),
          ),
        ),
      );
    }
    return out;
  }

  Widget _buildStorage() {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: _compact ? 8 : 16,
        vertical: _compact ? 0 : 2,
      ),
      child: Column(
        children: [
          Text(
            _t('storage'),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              color: TileMatchPalette.inkSoftFor(widget.isDarkMode),
              shadows: const <Shadow>[
                Shadow(color: TileMatchPalette.whiteShadow, blurRadius: 2),
              ],
            ),
          ),
          SizedBox(height: _compact ? 1 : 2),
          Container(
            key: _storageKey,
            height: _compact ? 32 : 46,
            padding: const EdgeInsets.all(KivooSpacing.xs),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.blueTileStart,
                  TileMatchPalette.blueTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(KivooTheme.rSm),
              border: Border.all(color: _woodDark, width: 3),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.25),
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
                      width: _compact ? 54 : 62,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: locked
                              ? const <Color>[
                                  TileMatchPalette.brownTileStart,
                                  TileMatchPalette.brownTileEnd,
                                ]
                              : (armed
                                    ? const <Color>[
                                        TileMatchPalette.creamTileStart,
                                        TileMatchPalette.creamTileEnd,
                                      ]
                                    : const <Color>[
                                        TileMatchPalette.navyTileStart,
                                        TileMatchPalette.navyTileEnd,
                                      ]),
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: armed
                              ? KivooTheme.goldSoft
                              : TileMatchPalette.navyTileDeep,
                          width: armed ? 2.5 : 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          locked
                              ? Text(
                                  '🔒',
                                  style: TextStyle(
                                    fontSize: _compact ? 12 : 15,
                                  ),
                                )
                              : (tile != null
                                    ? Text(
                                        tile.symbol,
                                        style: TextStyle(
                                          fontSize: _compact ? 15 : 19,
                                        ),
                                      )
                                    : Text(
                                        '+',
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                          color: KivooTheme.inkOnDark
                                              .withValues(alpha: 0.85),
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
                                color: KivooTheme.inkOnDark.withValues(
                                  alpha: 0.75,
                                ),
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
    final double slotSize = _compact ? 30.0 : _traySlotSize;
    final double trayTile = _compact ? 28.0 : _trayTileSize;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _compact ? 8 : 12),
      child: Column(
        children: [
          AnimatedContainer(
            key: _trayKey,
            duration: const Duration(milliseconds: 180),
            padding: EdgeInsets.all(_compact ? 4 : 6),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: <Color>[
                  TileMatchPalette.woodTileStart,
                  _woodMid,
                  TileMatchPalette.woodTileEnd,
                ],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _dragTile != null ? KivooTheme.goldVivid : _woodDark,
                width: 3,
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: KivooTheme.inkBlack.withValues(alpha: 0.28),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
                if (_dragTile != null)
                  const BoxShadow(
                    color: TileMatchPalette.goldGlow,
                    blurRadius: 18,
                    spreadRadius: 2,
                  ),
              ],
            ),
            // Each box is exactly one tile big, so the tray never looks
            // roomier than what sits inside it. On a phone the tray runs the
            // full width instead of shrinking into a short bar: the boxes stay
            // square, the bar just gets longer.
            child: LayoutBuilder(
              builder: (context, trayBox) {
                final double slot = _compact
                    ? max(
                        30.0,
                        min(
                          46.0,
                          (trayBox.maxWidth -
                                  2 * TripleTileEngine.trayLimit) /
                              TripleTileEngine.trayLimit,
                        ),
                      )
                    : slotSize;
                final double face = _compact ? slot - 4 : trayTile;
                final Widget row = Row(
                  mainAxisSize: _compact ? MainAxisSize.max : MainAxisSize.min,
                  mainAxisAlignment: _compact
                      ? MainAxisAlignment.spaceBetween
                      : MainAxisAlignment.start,
                  children: List<Widget>.generate(TripleTileEngine.trayLimit, (
                    index,
                  ) {
                  final tile =
                      index < _view.tray.length &&
                          !_hiddenTray.contains(_view.tray[index].id)
                      ? _view.tray[index]
                      : null;
                  return Container(
                    key: _traySlotKeys[index],
                    width: slot,
                    height: slot,
                    margin: EdgeInsets.symmetric(
                      horizontal: _compact ? 1 : 2,
                    ),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: <Color>[
                          TileMatchPalette.woodDeep,
                          TileMatchPalette.woodBorder,
                        ],
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                      ),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: TileMatchPalette.woodDeepest,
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
                              size: face,
                              small: true,
                            ),
                          ),
                  );
                  }),
                );
                return _compact
                    ? row
                    : FittedBox(fit: BoxFit.scaleDown, child: row);
              },
            ),
          ),
          SizedBox(height: _compact ? 2 : 3),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fill.clamp(0.0, 1.0),
              minHeight: _compact ? 4 : 5,
              backgroundColor: _ink.withValues(alpha: 0.25),
              valueColor: AlwaysStoppedAnimation<Color>(
                fill >= 0.85 ? KivooTheme.error : KivooTheme.violetNeon,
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
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.undo_rounded,
          count: _engine.undoCharges,
          active: false,
          onTap: _pressUndo,
          label: _t('undo'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
        _buildPowerButton(
          icon: Icons.shuffle_rounded,
          count: _engine.shuffleCharges,
          active: false,
          onTap: _pressShuffle,
          label: _t('shuffle'),
        ),
        SizedBox(width: _compact ? 8 : KivooSpacing.md),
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
              width: _compact ? 46 : 56,
              height: _compact ? 40 : 52,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: active
                      ? const <Color>[KivooTheme.goldLight, KivooTheme.goldSoft]
                      : const <Color>[KivooTheme.goldTint, KivooTheme.goldStar],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(KivooTheme.rMd),
                border: Border.all(
                  color: active
                      ? KivooTheme.amberActive
                      : KivooTheme.amberMuted,
                  width: 2.5,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.25),
                    blurRadius: 5,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Icon(icon, size: _compact ? 20 : 24, color: _ink),
            ),
            if (count >= 0)
              Positioned(
                top: -6,
                left: -6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: _ink,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: KivooTheme.inkOnDark, width: 1),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: KivooTheme.inkOnDark,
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
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: <Color>[
                    TileMatchPalette.tileCreamStart,
                    TileMatchPalette.overlayCream,
                  ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.error, width: 3),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
                    blurRadius: 14,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('🐪💨', style: TextStyle(fontSize: 34)),
                  const SizedBox(height: KivooSpacing.sm),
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
                      color: TileMatchPalette.overlayText,
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.md),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      backgroundColor: _ink.withValues(alpha: 0.2),
                      valueColor: const AlwaysStoppedAnimation<Color>(
                        KivooTheme.error,
                      ),
                    ),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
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
                        color: KivooTheme.errorBrick,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildResultOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.55),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(
                  color: _won ? KivooTheme.goldWin : KivooTheme.errorBrick,
                  width: 3,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(alpha: 0.35),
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
                      color: TileMatchPalette.inkFor(widget.isDarkMode),
                    ),
                  ),
                  if (_endReason.isNotEmpty && _endReason != _t('won')) ...[
                    const SizedBox(height: 6),
                    Text(
                      _endReason,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        color: KivooTheme.neutralGrey,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _buildStat(
                        _t('rank'),
                        '${_rank.clamp(1, _finalRanks?.length ?? (_opponents.length + _mates.length + 1))}'
                        ' / '
                        '${_finalRanks?.length ?? (_opponents.length + _mates.length + 1)}',
                      ),
                      _buildStat(_t('score'), '${_engine.score}'),
                      _buildStat(_t('coins'), '${_engine.coins}'),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.lg),
                  if (_finalRanks != null) ...[
                    const SizedBox(height: KivooSpacing.md),
                    Text(
                      _t('standings'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: TileMatchPalette.tileEdgeBrown,
                      ),
                    ),
                    const SizedBox(height: KivooSpacing.xs),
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
                            color: widget.isDarkMode
                                ? KivooTheme.inkOnDark
                                : _ink,
                          ),
                        ),
                      ),
                  ],
                  if (_netActive &&
                      _finalRanks == null &&
                      _opponents.any((b) => b.state == 'playing')) ...[
                    const SizedBox(height: KivooSpacing.lg),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.successBright,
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
                  const SizedBox(height: KivooSpacing.sm),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
                      const SizedBox(width: KivooSpacing.sm),
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark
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
        border: Border.all(color: KivooTheme.goldBright, width: 1.5),
      ),
      child: Row(
        children: [
          const Text('💡', style: TextStyle(fontSize: 18)),
          const SizedBox(width: KivooSpacing.sm),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              child: Text(
                tip,
                key: ValueKey<String>(tip),
                style: const TextStyle(
                  color: KivooTheme.inkOnDark,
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
              style: const TextStyle(
                color: KivooTheme.goldBright,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerCard({required List<Widget> children}) {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.6),
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => Container(
              width: min(290, constraints.maxWidth - 32),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: widget.isDarkMode
                      ? const <Color>[
                          TileMatchPalette.overlayDarkStart,
                          TileMatchPalette.overlayDarkEnd,
                        ]
                      : const <Color>[
                          TileMatchPalette.overlayLightStart,
                          TileMatchPalette.overlayLightEnd,
                        ],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: KivooTheme.goldWin, width: 3),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTutorialDoneOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    return _centerCard(
      children: [
        Text(
          _t('tutorialDone'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: fg,
          ),
        ),
        const SizedBox(height: KivooSpacing.sm),
        Text(
          _t('tutorialDoneBody'),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13, color: fg),
        ),
        const SizedBox(height: KivooSpacing.lg),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: KivooTheme.successBright,
              foregroundColor: _ink,
            ),
            onPressed: _afterTutorial,
            child: Text(
              _t('startRace'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWaitingOverlay() {
    final fg = TileMatchPalette.inkFor(widget.isDarkMode);
    final text = _netActive
        ? '${_t('waitingPlayers')}  $_readyCount/$_readyTotal'
        : _t('connecting');
    return _centerCard(
      children: [
        const SizedBox(
          width: 26,
          height: 26,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        const SizedBox(height: 14),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w800,
            color: fg,
          ),
        ),
      ],
    );
  }

  Widget _buildCountdownOverlay() {
    return Positioned.fill(
      child: ColoredBox(
        color: KivooTheme.inkBlack.withValues(alpha: 0.45),
        child: Center(
          child: TweenAnimationBuilder<double>(
            key: ValueKey<int>(_countdown),
            tween: Tween<double>(begin: 1.6, end: 1.0),
            duration: const Duration(milliseconds: 500),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) =>
                Transform.scale(scale: scale, child: child),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$_countdown',
                style: const TextStyle(
                  fontSize: 120,
                  fontWeight: FontWeight.w900,
                  color: KivooTheme.goldBright,
                ),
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
              color: KivooTheme.goldBright,
              fontSize: 14,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            _t('switchHint'),
            style: const TextStyle(color: KivooTheme.inkOnDark70, fontSize: 11),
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
            color: TileMatchPalette.inkFor(widget.isDarkMode),
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 10, color: KivooTheme.neutralGrey),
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
        ..shader =
            RadialGradient(
              colors: dark
                  ? const <Color>[
                      TileMatchPalette.mintGlowMid,
                      TileMatchPalette.mintGlowEnd,
                    ]
                  : const <Color>[
                      TileMatchPalette.mintGlowStart,
                      TileMatchPalette.mintGlowEnd,
                    ],
            ).createShader(
              Rect.fromCircle(center: sunCenter, radius: w * 0.30 * pulse),
            ),
    );
    canvas.drawCircle(
      sunCenter,
      w * 0.055,
      Paint()
        ..color = dark ? TileMatchPalette.mintGlowPaint : KivooTheme.goldCream,
    );

    // Drifting clouds / haze.
    void cloud(
      double speed,
      double offset,
      double y,
      double scale,
      double alpha,
    ) {
      final x = ((time * speed + offset) % 1.4 - 0.2) * w;
      final c = Paint()
        ..color = (dark ? TileMatchPalette.desertLight : KivooTheme.inkOnDark)
            .withValues(alpha: alpha);
      final s = w * 0.10 * scale;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, y), width: s * 2.4, height: s * 0.8),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x - s * 0.6, y - s * 0.2),
          width: s * 1.4,
          height: s * 0.8,
        ),
        c,
      );
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x + s * 0.5, y - s * 0.15),
          width: s * 1.2,
          height: s * 0.7,
        ),
        c,
      );
    }

    cloud(0.012, 0.1, h * 0.12, 1.0, dark ? 0.08 : 0.55);
    cloud(0.008, 0.6, h * 0.20, 1.4, dark ? 0.06 : 0.45);
    cloud(0.016, 0.85, h * 0.05, 0.8, dark ? 0.05 : 0.4);

    // Birds crossing the sky, flapping.
    final birdPaint = Paint()
      ..color = dark
          ? TileMatchPalette.palmShadowDark
          : TileMatchPalette.shadowBlack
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
        ..quadraticBezierTo(
          x + s / 2,
          yy - s * (0.5 + 0.4 * flap),
          x + s,
          yy + flap * s * 0.3,
        );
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
        ..quadraticBezierTo(
          w * 0.75 + dx,
          baseY + lift * 0.6,
          w * 1.1 + dx,
          baseY - lift * 0.4,
        )
        ..lineTo(w * 1.1, h)
        ..lineTo(-w * 0.1, h)
        ..close();
      canvas.drawPath(path, Paint()..color = color);
    }

    if (dark) {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneDarkA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneDarkB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneDarkC, 4);
    } else {
      dune(h * 0.34, h * 0.05, TileMatchPalette.duneLightA, 0);
      dune(h * 0.52, h * 0.06, TileMatchPalette.duneLightB, 2);
      dune(h * 0.72, h * 0.07, TileMatchPalette.duneLightC, 4);
    }

    // Cactus silhouettes.
    final cactusPaint = Paint()
      ..color = dark
          ? TileMatchPalette.groundDark
          : TileMatchPalette.groundLight;
    void cactus(double x, double y, double s) {
      RRect r(double l, double tp, double ww, double hh, double rad) =>
          RRect.fromRectAndRadius(
            Rect.fromLTWH(l, tp, ww, hh),
            Radius.circular(rad),
          );
      canvas.drawRRect(
        r(x - s * 0.10, y - s, s * 0.20, s, s * 0.10),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x - s * 0.38, y - s * 0.62, s * 0.16, s * 0.42, s * 0.08),
        cactusPaint,
      );
      canvas.drawRRect(
        r(x + s * 0.22, y - s * 0.72, s * 0.16, s * 0.52, s * 0.08),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x - s * 0.38, y - s * 0.30, s * 0.38, s * 0.14),
        cactusPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(x, y - s * 0.40, s * 0.38, s * 0.14),
        cactusPaint,
      );
    }

    cactus(w * 0.10, h * 0.38, h * 0.045);
    cactus(w * 0.92, h * 0.58, h * 0.055);

    // Floating dust / fireflies drifting upward.
    final mote = Paint();
    for (var i = 0; i < 26; i++) {
      final speed = 0.015 + (i % 5) * 0.006;
      final yy = h * (1.05 - ((time * speed + i * 0.137) % 1.1));
      final xx = w * (((i * 61) % 97) / 97) + sin(time * 0.8 + i) * 14;
      final a =
          (0.12 + 0.18 * (0.5 + 0.5 * sin(time * 2 + i))) * (dark ? 1.4 : 0.9);
      mote.color = (dark ? TileMatchPalette.moteGold : KivooTheme.inkOnDark)
          .withValues(alpha: a.clamp(0.0, 0.5));
      canvas.drawCircle(Offset(xx, yy), 1.2 + (i % 3) * 0.7, mote);
    }

    // Soft vignette so the board pops. The shader only depends on the canvas
    // size and the theme, so build it once and reuse it across frames.
    if (_vignetteSize != size || _vignetteShader == null) {
      _vignetteSize = size;
      _vignetteShader = RadialGradient(
        center: Alignment.center,
        radius: 1.15,
        colors: <Color>[
          Colors.transparent,
          KivooTheme.inkBlack.withValues(alpha: dark ? 0.32 : 0.12),
        ],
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
    this.dense = false,
  });

  final String symbol;
  final double size;
  final bool dimmed;
  final bool lifted;
  final bool glow;
  final bool small;
  final bool dense;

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
                  colors: <Color>[
                    TileMatchPalette.sandstoneStart,
                    TileMatchPalette.sandstoneEnd,
                  ],
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: KivooTheme.inkBlack.withValues(
                      alpha: lifted ? 0.45 : 0.30,
                    ),
                    blurRadius: lifted ? 8 : 4,
                    offset: Offset(0, lifted ? 5 : 2),
                  ),
                  if (glow)
                    const BoxShadow(
                      color: KivooTheme.goldVivid,
                      blurRadius: 16,
                      spreadRadius: 2,
                    ),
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
                  colors: <Color>[
                    TileMatchPalette.paperWhite,
                    TileMatchPalette.paperCream,
                    TileMatchPalette.paperSand,
                  ],
                ),
                border: Border.all(
                  color: glow ? KivooTheme.goldSoft : TileMatchPalette.tileEdge,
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
                              KivooTheme.inkOnDark.withValues(alpha: 0.65),
                              KivooTheme.inkOnDark.withValues(alpha: 0.0),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Text(
                      symbol,
                      style: TextStyle(
                        fontSize: size *
                            (dense
                                ? 0.64
                                : (small ? 0.52 : 0.50)),
                        shadows: const <Shadow>[
                          Shadow(
                            color: TileMatchPalette.textShadow,
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                    if (dimmed)
                      Positioned.fill(
                        child: ColoredBox(
                          color: KivooTheme.inkBlack.withValues(alpha: 0.30),
                        ),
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

class _FlightViewState extends State<_FlightView>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    final f = widget.flight;
    _c =
        AnimationController(
            vsync: this,
            duration: Duration(
              milliseconds: f.matched ? 820 : (f.springBack ? 380 : 420),
            ),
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
              final syms = <String>[
                for (final g in f.ghosts) g.symbol,
                f.symbol,
              ];
              for (var i = 0; i < spots.length; i++) {
                final r = spots[i];
                if (i < f.ghosts.length) {
                  children.add(
                    Positioned.fromRect(
                      rect: r,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: TileMatchPalette.woodDeep,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  );
                }
                final sz = r.width * 0.95;
                final tileCenter = (i == spots.length - 1 && pt == 0)
                    ? center
                    : r.center;
                if (pt > 0 || i < f.ghosts.length) {
                  children.add(
                    Positioned(
                      left: tileCenter.dx - sz / 2,
                      top: tileCenter.dy - sz / 2,
                      width: sz,
                      height: sz,
                      child: Opacity(
                        opacity: fade.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: pt > 0 ? scale : 1.0,
                          child: _TileFace(
                            symbol: syms[i],
                            size: sz,
                            small: true,
                          ),
                        ),
                      ),
                    ),
                  );
                }
                if (pt > 0) {
                  children.add(
                    Positioned.fill(
                      child: CustomPaint(painter: _BurstPainter(r.center, pt)),
                    ),
                  );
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

  Widget _flying(
    Offset center,
    double size,
    double angle,
    double arc,
    _Flight f,
  ) {
    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size / 2 - arc,
      width: size,
      height: size,
      child: Transform.rotate(
        angle: angle,
        child: _TileFace(
          symbol: f.symbol,
          size: size,
          lifted: !f.springBack,
          small: size < 48,
        ),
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
        ..color = KivooTheme.goldVivid.withValues(alpha: fade),
    );
    final p = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * 2 * pi / 10 + 0.3;
      final d = 10 + 40 * Curves.easeOut.transform(t);
      p.color =
          (i.isEven
                  ? TileMatchPalette.confettiGold
                  : TileMatchPalette.confettiOrange)
              .withValues(alpha: fade);
      canvas.drawCircle(
        center + Offset(cos(a), sin(a)) * d,
        3.2 * fade + 0.6,
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => old.t != t || old.center != center;
}

/// One reaction in the air: the emoji with the reactor's avatar beside it,
/// rising from near the bottom of the screen to the top while it fades out.
class _Floater {
  const _Floater(this.id, this.emoji, this.name);
  final int id;
  final String emoji;
  final String name;
}

class _FloatingEmote extends StatefulWidget {
  const _FloatingEmote({
    super.key,
    required this.emoji,
    required this.name,
    required this.onDone,
  });

  final String emoji;
  final String name;
  final VoidCallback onDone;

  @override
  State<_FloatingEmote> createState() => _FloatingEmoteState();
}

class _FloatingEmoteState extends State<_FloatingEmote>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2000),
  );

  @override
  void initState() {
    super.initState();
    _c.addStatusListener((status) {
      if (status == AnimationStatus.completed) widget.onDone();
    });
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.name.trim().isEmpty
        ? '?'
        : widget.name.trim().characters.first.toUpperCase();
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(_c.value);
        final fade = _c.value < 0.7 ? 1.0 : (1 - (_c.value - 0.7) / 0.3);
        return Align(
          alignment: Alignment(0.55, 0.95 - 1.75 * t),
          child: Opacity(
            opacity: fade.clamp(0.0, 1.0),
            child: RepaintBoundary(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(widget.emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 6),
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: <Color>[
                          KivooTheme.violetBright,
                          KivooTheme.violetDark,
                        ],
                      ),
                      border: Border.all(
                        color: KivooTheme.inkOnDark70,
                        width: 1.5,
                      ),
                    ),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: KivooTheme.inkOnDark,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}


