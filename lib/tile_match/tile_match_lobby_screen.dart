import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../widgets/app_banner.dart';
import '../config/app_theme.dart';

import '../config/app_links.dart';
import '../chess/chess_game_screen.dart';
import '../ghamza/ghamza_engine.dart';
import '../ghamza/ghamza_online_screen.dart';
import '../services/firebase_database_service.dart';
import '../services/game_invite_service.dart';
import '../services/ghamza_online.dart';
import '../screens/game_placeholder_screen.dart';
import '../case_file/case_file_screen.dart';
import '../screens/game_screen.dart';
import '../services/socket_service.dart';
import '../uno/uno_game_screen.dart';
import '../services/weplay.dart';
import 'tile_match_game_screen.dart';
import 'tile_match_online.dart';
import '../widgets/profile_photo.dart';

/// The universal pre-game lobby: [TileMatchLobbyScreen] generalized for every
/// game. [GameLobbyScreen] is the name call sites use; the Tile Match name
/// stays so existing imports keep working.
typedef GameLobbyScreen = TileMatchLobbyScreen;

/// Which screen a finished lobby launches, by game. This is the one routing
/// table for every game: UNO and Chess get their own screens, Quiz gets the
/// quiz screen, Tile Match gets the race, and anything else (Ludo, Racing,
/// Word Mystery, Mafia...) gets the placeholder, which forwards Ludo and
/// Racing to their real screens.
Route<void> gameRouteForGame({
  required String game,
  required String roomCode,
  required List<dynamic> players,
  required String currentLanguage,
  required bool isDarkMode,
  required bool isHost,
}) {
  if (game == 'UNO') {
    return MaterialPageRoute<void>(
      builder: (_) => UnoGameScreen(
        roomCode: roomCode,
        initialPlayers: players,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
        isHost: isHost,
      ),
    );
  }
  if (game == 'Tile Match') {
    return MaterialPageRoute<void>(
      builder: (_) => TileMatchGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }
  if (game == 'Chess') {
    return MaterialPageRoute<void>(
      builder: (_) => ChessGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }
  if (game == 'Quiz Game') {
    return MaterialPageRoute<void>(
      builder: (_) => GameScreen(
        roomCode: roomCode,
        gameType: game,
        currentLanguage: currentLanguage,
      ),
    );
  }
  if (game == 'Case File') {
    return MaterialPageRoute<void>(
      builder: (_) => CaseFileScreen(
        roomCode: roomCode,
        isHost: isHost,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }
  if (game == 'Ghamza') {
    return MaterialPageRoute<void>(
      builder: (_) => GhamzaOnlineGameScreen(
        roomCode: roomCode,
        initialPlayers: players,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
        isHost: isHost,
        initialMaxPlayers: players.length.clamp(4, 16),
      ),
    );
  }
  return MaterialPageRoute<void>(
    builder: (_) => GamePlaceholderScreen(
      roomCode: roomCode,
      gameType: game,
      currentLanguage: currentLanguage,
      isDarkMode: isDarkMode,
    ),
  );
}

/// The screen players sit on before a game starts: who is in, how many
/// places are left, and an invite button for friends while the room is not
/// full. The owner starts the game from here.
///
/// The team-boxes lobby, generalized: it is the lobby for every game now.
/// Tile Match rooms speak the Tile Match server protocol (TileMatchOnline:
/// tileMatchLobbyJoin/Start, teams in the lobby state). Every other game
/// speaks the generic game-room protocol (roomCreated/roomJoined/
/// updatePlayers/gameStarted, startGame) that the old generic lobby used.
/// A voice room opens it as a gathering page only ([onStartRequested]) and
/// owns the launch itself. The team boxes still show only when the server
/// sends 2 teams and at least 2 players are in — solo play never forces
/// them.
class TileMatchLobbyScreen extends StatefulWidget {
  final String roomCode;
  final String roomName;
  final String playerName;
  final bool isHost;
  final String currentLanguage;
  final bool isDarkMode;
  final String firebaseUid;

  /// The game this lobby gathers for ('UNO', 'Chess', 'Tile Match',
  /// 'Quiz Game', 'Ludo', 'Racing', ...). Empty means "read it from
  /// [initialRoomConfig]'s gameType, or 'Tile Match' when nobody says".
  final String game;

  /// The room config the server sent with the join (gameType, maxPlayers,
  /// ...). Create/join flows pass it; the game is read from it when [game]
  /// is empty.
  final Map<String, dynamic>? initialRoomConfig;

  /// When set, the lobby asks the caller to start the match instead of
  /// emitting its own socket start. Voice rooms use this: the lobby is only
  /// a gathering page there and the room owns the launch. The options map
  /// carries the host's per-game settings (Ghamza: killerCount and
  /// roundMinutes); every other game sends an empty map.
  final void Function(Map<String, dynamic> gameOptions)? onStartRequested;

  /// The room members we already know about, shown until the server answers
  /// so the lobby never flashes an empty grid.
  final List<Map<String, dynamic>> initialPlayers;
  final String initialHostId;

  /// How many seats the leader chose for this game (2 to 8). The server sends
  /// the real number with the lobby state; this is only the first frame.
  final int initialMaxPlayers;

  const TileMatchLobbyScreen({
    super.key,
    required this.roomCode,
    this.roomName = '',
    required this.playerName,
    this.isHost = false,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
    this.firebaseUid = '',
    this.game = '',
    this.initialRoomConfig,
    this.onStartRequested,
    this.initialPlayers = const [],
    this.initialHostId = '',
    this.initialMaxPlayers = 4,
  });

  @override
  State<TileMatchLobbyScreen> createState() => _TileMatchLobbyScreenState();
}

class _TileMatchLobbyScreenState extends State<TileMatchLobbyScreen> {
  int _maxPlayers = 4;

  /// Ghamza host settings (host only, picked in this lobby): how many
  /// killers, and how long the round may run (null = no clock). The server
  /// re-validates both at start, so a stale pick can only refuse the start,
  /// never break the round.
  int _ghamzaKillers = 1;
  int? _ghamzaRoundMinutes = 10;

  /// The player count the killer cap is computed from (never below the
  /// 4-player minimum, so an empty lobby still shows a sane cap).
  int get _ghamzaPlayerCount => _players.length < GhamzaGame.minPlayers
      ? GhamzaGame.minPlayers
      : _players.length;

  /// The killer cap for the table as it stands right now (online table:
  /// 4-5: 1, 6-8: 2, 9-10: 3, 11-12: 4, 13-16: 5).
  int get _ghamzaKillerCap => ghamzaOnlineMaxKillersFor(_ghamzaPlayerCount);

  /// The killer counts the host may pick for this table: the cap, or the
  /// one below it. A one-killer table offers only [1].
  List<int> get _ghamzaKillerChoices =>
      ghamzaOnlineKillerChoices(_ghamzaPlayerCount);

  /// The fewest killers this table may have (the cap minus one, never
  /// below one).
  int get _ghamzaKillerMin => _ghamzaKillerCap == 1 ? 1 : _ghamzaKillerCap - 1;

  /// The options the start request carries. Empty for every game but
  /// Ghamza; the server reads killerCount / roundMinutes from it.
  Map<String, dynamic> get _ghamzaOptions => _game == 'Ghamza'
      ? <String, dynamic>{
          'killerCount':
              _ghamzaKillers.clamp(_ghamzaKillerMin, _ghamzaKillerCap),
          'roundMinutes': _ghamzaRoundMinutes,
        }
      : <String, dynamic>{};

  TileMatchOnline? _net;
  Timer? _poll;
  DateTime _pollStartedAt = DateTime.now();
  List<Map<String, dynamic>> _players = <Map<String, dynamic>>[];
  /// The server's team split: [{id: 'A', players: [ids]}, {id: 'B', ...}].
  /// It is the same on every phone in the room.
  List<Map<String, dynamic>> _teams = <Map<String, dynamic>>[];
  String _hostId = '';
  String _status = 'lobby';
  bool _ready = false;
  bool _enteredGame = false;
  bool _sendingInvite = false;

  /// Set while a start request is waiting for the server to answer, so a
  /// "no lobby" error that is harmless background noise during polling still
  /// surfaces when it answers the leader's own start tap.
  bool _startInFlight = false;
  Timer? _startWatchdog;

  /// The room code, mutable: the generic protocol learns the real code from
  /// the server's roomCreated/roomJoined answer when the lobby opened with
  /// a placeholder ('----').
  late String _roomCode;

  /// The room config the server sent (gameType, maxPlayers, ...).
  Map<String, dynamic>? _roomConfig;

  /// The game this lobby gathers for. Set by the caller, or read from the
  /// room config the server sent with the join, or 'Tile Match' when nobody
  /// says otherwise.
  String get _game {
    if (widget.game.isNotEmpty) return widget.game;
    final fromConfig = _roomConfig?['gameType']?.toString() ?? '';
    if (fromConfig.isNotEmpty) return fromConfig;
    return 'Tile Match';
  }

  /// Seats the lobby may show: every game keeps the 2..8 clamp, except
  /// Ghamza, whose tables hold 4..16.
  int _clampSeats(int n) =>
      _game == 'Ghamza' ? n.clamp(4, 16) : n.clamp(2, 8);

  /// Decided once in initState from the same sources: the lobby never
  /// switches protocols mid-life even if a late server message updates the
  /// room config.
  late final bool _isTileMatch;

  /// Voice-room gathering mode: the lobby is only a waiting page and the
  /// voice room owns the launch (see [onStartRequested]). No lobby protocol
  /// is attached in this mode.
  bool get _isVoiceGathering => widget.onStartRequested != null;

  /// A generic room with no live server session (offline, or a ROOM- /
  /// empty code): Start launches locally, like the old generic lobby did.
  /// Uses [SocketService.maybeSocket] on purpose: checking this must never
  /// spin a fresh socket up.
  bool get _isLocalFallback =>
      !(SocketService.maybeSocket?.connected ?? false) ||
      _roomCode.startsWith('ROOM-') ||
      _roomCode.isEmpty;

  /// My socket id for the generic protocol, or '' when there is no socket
  /// yet. Never creates one (see [_isLocalFallback]).
  String get _myGenericId => SocketService.maybeSocket?.id ?? '';

  // The generic game-room protocol (UNO, Chess, Quiz, Ludo, Racing...):
  // the server's game-room events, the same ones the old generic lobby
  // listened to. Tile Match rooms use TileMatchOnline instead and never
  // come here.
  bool _gameLaunching = false;
  bool _countdownOpen = false;
  Timer? _countdownTimer;
  BuildContext? _countdownDialogContext;
  final Map<String, void Function(dynamic)> _genericHandlers =
      <String, void Function(dynamic)>{};

  /// One player shape for both protocols: the Tile Match server sends
  /// {id, name, ready, isHost, team}; the generic server sends
  /// {id, name, isReady, isHost}. Both land here.
  static Map<String, dynamic> _normalizePlayer(dynamic m) {
    final map = m is Map ? Map<String, dynamic>.from(m) : <String, dynamic>{};
    final isHost = map['isHost'] == true;
    return <String, dynamic>{
      'id': map['id']?.toString() ?? '',
      'name': (map['name'] ?? 'Player').toString(),
      'ready': map['ready'] == true || map['isReady'] == true || isHost,
      'isHost': isHost,
      if ((map['team'] ?? '').toString().isNotEmpty)
        'team': (map['team'] ?? '').toString(),
    };
  }

  static String _hostIdFromPlayers(List<Map<String, dynamic>> players) {
    for (final p in players) {
      if (p['isHost'] == true) return (p['id'] ?? '').toString();
    }
    return '';
  }

  bool get _isArabic => widget.currentLanguage == 'العربية';
  bool get _isHost {
    if (_hostId.isEmpty) return widget.isHost;
    final myId = _isTileMatch ? _myLobbyId : _myGenericId;
    if (myId.isEmpty) return widget.isHost;
    return _hostId == myId;
  }

  String get _uid =>
      widget.firebaseUid.isNotEmpty
      ? widget.firebaseUid
      : (FirebaseAuth.instance.currentUser?.uid ?? '');

  Color get _background =>
      widget.isDarkMode ? KivooTheme.scaffoldDark : KivooTheme.scaffoldLight;
  Color get _textColor =>
      widget.isDarkMode ? Colors.white : KivooTheme.inkLight;
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  /// A is cyan and B is orange: the same two colours in the lobby and in the
  /// race, so a player reads their side at a glance.
  Color _teamColor(String id) =>
      id == 'B' ? KivooTheme.orangeAccent : KivooTheme.cyanBright;

  String _teamLabel(String id) => _isArabic
      ? (id == 'B' ? 'فريق ب' : 'فريق أ')
      : (id == 'B' ? 'Team B' : 'Team A');

  String get _myLobbyId => SocketService.socket.id ?? '';

  String get _myTeamId {
    for (final p in _players) {
      if (p['id']?.toString() != _myLobbyId) continue;
      return (p['team'] ?? '').toString();
    }
    return '';
  }

  List<Map<String, dynamic>> _teamPlayers(String id) {
    for (final t in _teams) {
      if ((t['id'] ?? '').toString() != id) continue;
      final ids = (t['players'] is List)
          ? (t['players'] as List).where((e) => e != null).map((e) => e.toString()).toList()
          : <String>[];
      return _players
          .where((p) => ids.contains(p['id']?.toString()))
          .toList();
    }
    return <Map<String, dynamic>>[];
  }

  @override
  void initState() {
    super.initState();
    _roomCode = widget.roomCode;
    _roomConfig = widget.initialRoomConfig != null
        ? Map<String, dynamic>.from(widget.initialRoomConfig!)
        : null;
    _hostId = widget.initialHostId;
    _maxPlayers = _clampSeats(widget.initialMaxPlayers);
    _players = widget.initialPlayers
        .take(_maxPlayers)
        .map(_normalizePlayer)
        .toList();
    if (_hostId.isEmpty) _hostId = _hostIdFromPlayers(_players);
    final seats = (_roomConfig?['maxPlayers'] as num?)?.toInt();
    if (seats != null && seats > 0) _maxPlayers = _clampSeats(seats);
    // The server can answer with the room code after the screen opens, and
    // sometimes the answer arrives before the screen starts listening. If
    // the code is still a placeholder, take it from the last answer kept.
    if (_roomCode == '----') {
      final cached = SocketService.lastRoomSnapshot;
      if (cached != null) {
        final code = (cached['roomCode'] ?? '').toString();
        if (code.isNotEmpty && code != '----') {
          _roomCode = code;
          if (cached['players'] is List) {
            _players = (cached['players'] as List)
                .map(_normalizePlayer)
                .toList();
          }
          if (cached['roomConfig'] is Map) {
            _roomConfig = Map<String, dynamic>.from(
              cached['roomConfig'] as Map,
            );
          }
          SocketService.lastRoomSnapshot = null;
        }
      }
    }
    _isTileMatch = _game == 'Tile Match';
    if (_isVoiceGathering) {
      // Gathering page only: the voice room owns the launch, so no lobby
      // protocol is attached and no lobby join is emitted.
      return;
    }
    if (_isTileMatch) {
      _attachTileLobby();
    } else if (!_isLocalFallback) {
      _attachGenericLobby();
    }
    // A local-fallback room has no server session to hear from, so nothing
    // is attached: Start launches the game locally.
  }

  /// The Tile Match server protocol: lobby state, teams, ready and start
  /// over the tileMatch* events.
  void _attachTileLobby() {
    final net = TileMatchOnline(
      roomCode: _roomCode,
      socket: SocketService.socket,
    );
    _net = net;
    if (widget.firebaseUid.isNotEmpty) {
      unawaited(
        Presence.setPlaying(
          uid: widget.firebaseUid,
          game: _game,
          roomCode: _roomCode,
          name: widget.playerName,
        ),
      );
    }
    net.onLobby = _applyLobby;
    // Everyone hears it when someone walks out, and when the host badge moves
    // to the next player in join order, so nobody sits waiting on a ghost.
    net.onNotice = (m) {
      if (!mounted) return;
      final kind = (m['kind'] ?? '').toString();
      final name = (m['name'] ?? '').toString();
      if (name.isEmpty) return;
      if (kind == 'left') {
        _toast(_isArabic ? '$name خرج من الغرفة' : '$name left the room');
      } else if (kind == 'host') {
        _toast(_isArabic ? '$name بقى هو الهوست' : '$name is now the host');
      }
    };
    net.onStart = _enterGame;
    net.onError = (message) {
      if (!mounted) return;
      if (message == 'no lobby' || message == 'no race') {
        if (_startInFlight) {
          _startInFlight = false;
          _toast(
            _isArabic
                ? 'اللوبي اتقفل من عند السيرفر. ارجع للغرفة وافتح اللعبة تاني.'
                : 'The lobby is gone on the server. Go back to the room and open the game again.',
          );
        }
        return;
      }
      if (message == 'only host') {
        _toast(
          _isArabic
              ? 'بس مالك الغرفة يقدر يبدأ اللعبة'
              : 'Only the room owner can start the game',
        );
        return;
      }
      if (message == 'already started') {
        // The race began while we were looking elsewhere: pull the start
        // signal instead of complaining.
        _net?.lobbyJoin();
        return;
      }
      _toast(message);
    };
    net.attach();
    SocketService.ensureConnected();
    net.lobbyJoin();
    // The start signal is a one-shot event; asking again keeps a player who
    // joined late (or reconnected) from being left behind in the room.
    // Chatty by design at first (4 s), then backs off to 10 s after the
    // first minute: a lobby that has sat for a minute is not about to start
    // without a socket event, and the join is re-issued on reconnect anyway.
    _pollStartedAt = DateTime.now();
    _startLobbyPoll(const Duration(seconds: 4));
  }

  void _startLobbyPoll(Duration interval) {
    _poll?.cancel();
    _poll = Timer.periodic(interval, (_) {
      if (!mounted || _enteredGame) return;
      if (interval.inSeconds < 10 &&
          DateTime.now().difference(_pollStartedAt) >
              const Duration(minutes: 1)) {
        _startLobbyPoll(const Duration(seconds: 10));
        return;
      }
      _net?.lobbyJoin();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _startWatchdog?.cancel();
    _countdownTimer?.cancel();
    _net?.detach();
    _detachGenericLobby();
    if (widget.firebaseUid.isNotEmpty) {
      unawaited(Presence.clear(widget.firebaseUid));
    }
    super.dispose();
  }

  void _applyLobby(Map<String, dynamic> data) {
    if (!mounted || _enteredGame) return;
    final players = (data['players'] is List)
        ? (data['players'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    final me = players.where(
      (p) => p['id']?.toString() == SocketService.socket.id,
    );
    final teams = (data['teams'] is List)
        ? (data['teams'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : <Map<String, dynamic>>[];
    setState(() {
      _players = players;
      _teams = teams;
      _hostId = (data['hostId'] ?? '').toString();
      _status = (data['status'] ?? 'lobby').toString();
      final seats = (data['maxPlayers'] as num?)?.toInt();
      if (seats != null && seats > 0) _maxPlayers = _clampSeats(seats);
      _ready = me.isNotEmpty && me.first['ready'] == true;
    });
    if (_status == 'started') {
      _enterGame(data);
    }
  }

  void _enterGame(Map<String, dynamic> data) {
    if (!mounted || _enteredGame) return;
    _enteredGame = true;
    _startInFlight = false;
    _startWatchdog?.cancel();
    _poll?.cancel();
    Navigator.of(context).pushReplacement(
      gameRouteForGame(
        game: _game,
        roomCode: _roomCode,
        players: _players,
        currentLanguage: widget.currentLanguage,
        isDarkMode: widget.isDarkMode,
        isHost: _isHost,
      ),
    );
  }

  // ------------------------------------------------------- generic protocol
  // (UNO, Chess, Quiz, Ludo, Racing...): the server's game-room events,
  // the same ones the old generic lobby listened to. Tile Match rooms use
  // TileMatchOnline above instead and never come here.

  void _attachGenericLobby() {
    final socket = SocketService.socket;
    void on(String event, void Function(dynamic) handler) {
      _genericHandlers[event] = handler;
      socket.on(event, handler);
    }

    on('roomCreated', _handleGenericRoom);
    on('roomJoined', _handleGenericRoom);
    on('updatePlayers', _handleGenericPlayers);
    on('gameStarted', _handleGameStarted);
    on('error', _handleGenericError);
  }

  void _detachGenericLobby() {
    final socket = SocketService.maybeSocket;
    if (socket == null) return;
    for (final entry in _genericHandlers.entries) {
      socket.off(entry.key, entry.value);
    }
    _genericHandlers.clear();
  }

  void _handleGenericRoom(dynamic data) {
    if (!mounted || _enteredGame || data is! Map) return;
    final m = Map<String, dynamic>.from(data);
    final code = (m['roomCode'] ?? '').toString();
    final players = (m['players'] is List)
        ? (m['players'] as List).map(_normalizePlayer).toList()
        : <Map<String, dynamic>>[];
    setState(() {
      if (code.isNotEmpty) _roomCode = code;
      if (players.isNotEmpty) _players = players;
      if (m['roomConfig'] is Map) {
        _roomConfig = Map<String, dynamic>.from(m['roomConfig'] as Map);
      }
      final seats = (_roomConfig?['maxPlayers'] as num?)?.toInt();
      if (seats != null && seats > 0) _maxPlayers = _clampSeats(seats);
      _hostId = _hostIdFromPlayers(_players);
      final me = _players.where((p) => p['id'] == _myGenericId);
      _ready = me.isNotEmpty && me.first['ready'] == true;
    });
  }

  void _handleGenericPlayers(dynamic data) {
    if (!mounted || _enteredGame) return;
    List<dynamic> raw = <dynamic>[];
    Map<String, dynamic>? config;
    if (data is Map && data.containsKey('players')) {
      raw = List<dynamic>.from(data['players'] as List);
      if (data['roomConfig'] is Map) {
        config = Map<String, dynamic>.from(data['roomConfig'] as Map);
      }
    } else if (data is List) {
      raw = List<dynamic>.from(data);
    } else {
      return;
    }
    final players = raw.map(_normalizePlayer).toList();
    setState(() {
      _players = players;
      if (config != null) _roomConfig = config;
      _hostId = _hostIdFromPlayers(players);
      final me = players.where((p) => p['id'] == _myGenericId);
      _ready = me.isNotEmpty && me.first['ready'] == true;
    });
  }

  void _handleGameStarted(dynamic data) {
    // KIVOO_HOST_START_FIX: the host sets _gameLaunching before it emits
    // startGame as a double-tap guard, and that guard then rejected the
    // server's own confirmation, so the host stayed in the lobby while the
    // joiner entered the game. Clear the guard when the server confirms.
    // (Ported from the old generic lobby, which this screen replaces.)
    if (!mounted) return;
    _gameLaunching = false;
    _startCountdownAndLaunchGame();
  }

  void _handleGenericError(dynamic msg) {
    if (!mounted) return;
    _toast(_errorText(msg));
  }

  /// The server can refuse a start with a plain string or with a structured
  /// refusal ({code, game, min, max, message}). Read the code so the reason
  /// is in the room's own language, and fall back to whatever text arrived
  /// so a server that has not been updated yet still shows a reason.
  String _errorText(dynamic msg) {
    if (msg is Map) {
      final code = (msg['code'] ?? '').toString();
      final game = (msg['game'] ?? '').toString();
      final min = (msg['min'] ?? 2).toString();
      final max = (msg['max'] ?? 4).toString();
      if (code == 'needPlayers') {
        return _isArabic
            ? '${_gameNameAr(game)} محتاج من $min لـ $max لاعبين'
            : '$game needs $min to $max players';
      }
      if (code == 'needTwo') {
        return _isArabic
            ? '${_gameNameAr(game)} محتاج لاعبين اتنين بالظبط'
            : '$game needs exactly two players';
      }
      final message = (msg['message'] ?? '').toString();
      if (message.isNotEmpty) return message;
      return code.isNotEmpty ? code : msg.toString();
    }
    return msg.toString();
  }

  String _gameNameAr(String game) {
    switch (game) {
      case 'Ludo':
        return 'لودو';
      case 'Racing':
        return 'سباق';
      case 'Chess':
        return 'شطرنج';
      case 'UNO':
        return 'أونو';
      case 'Ghamza':
        return 'غمزة';
      case 'Tile Match':
        return 'مباراة البلاطات';
      case 'Case File':
        return 'ملف القضية';
      default:
        return game;
    }
  }

  /// Guards the launch so a repeated `gameStarted` from the server cannot run
  /// the countdown twice: the second timer used to pop the lobby and then
  /// replace it, which left an empty stack and a white screen on back.
  void _startCountdownAndLaunchGame() {
    if (_gameLaunching) return;
    _gameLaunching = true;
    // One timer, created once outside the dialog builder: the old code
    // created a new Timer.periodic on every rebuild (every tick re-ran
    // the builder), so timers multiplied for the whole countdown.
    final countNotifier = ValueNotifier<int>(3);
    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (countNotifier.value > 1) {
        countNotifier.value--;
      } else {
        timer.cancel();
      }
    });
    _countdownOpen = true;
    unawaited(
      showDialog(
        context: context,
        barrierDismissible: false,
        barrierColor: Colors.black.withValues(alpha: 0.8),
        builder: (BuildContext dialogContext) {
          // Keep the dialog's own context: its pop must go through the
          // navigator that owns the route, not the root one. The countdown
          // itself stays on the single Timer.periodic created outside the
          // builder — the old StatefulBuilder recreated it on every rebuild.
          _countdownDialogContext = dialogContext;
          return ValueListenableBuilder<int>(
            valueListenable: countNotifier,
            builder: (context, count, _) {
              return Dialog(
                backgroundColor: UnoPalette.tableStart,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: const BorderSide(
                    color: KivooTheme.violetLight,
                    width: 1.5,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 30,
                    horizontal: 20,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _isArabic ? 'اللعبة ستبدأ خلال' : 'Game starts in',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 16),
                      AnimatedSwitcher(
                        duration: const Duration(milliseconds: 300),
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: Text(
                          '$count',
                          key: ValueKey<int>(count),
                          style: const TextStyle(
                            color: KivooTheme.violetLight,
                            fontSize: 60,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ).then((_) {
        // The dialog closed (countdown finished or popped early):
        // stop the timer and drop the notifier.
        _countdownTimer?.cancel();
        _countdownTimer = null;
        countNotifier.dispose();
      }),
    );
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
      // Only close the countdown dialog, and only while it is still there.
      final dialogCtx = _countdownDialogContext;
      _countdownDialogContext = null;
      if (dialogCtx != null && dialogCtx.mounted) {
        Navigator.of(dialogCtx).pop();
      }
      _countdownOpen = false;
      _enteredGame = true;
      Navigator.pushReplacement(
        context,
        gameRouteForGame(
          game: _game,
          roomCode: _roomCode,
          players: _players,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          isHost: _isHost,
        ),
      );
    });
  }

  void _toggleReady() {
    final next = !_ready;
    setState(() => _ready = next);
    if (_isVoiceGathering) return; // Gathering only: no server ready state.
    if (_isTileMatch) {
      _net?.lobbyReady(ready: next);
      return;
    }
    if (_isLocalFallback) return;
    SocketService.socket.emit('toggleReady', {'roomCode': _roomCode});
  }

  /// Most games are built for a full lobby (4 players), so starting
  /// short-handed asks first. Starting anyway stays allowed, which keeps
  /// two-player testing possible.
  Future<void> _confirmStart() async {
    // Voice-room gathering: the room owns the player-count rules, so the
    // host's Start goes straight through with no short-handed question.
    if (_isVoiceGathering) {
      _sendStart();
      return;
    }
    final fullCount = _maxPlayers < 4 ? _maxPlayers : 4;
    if (_players.length >= fullCount) {
      _sendStart();
      return;
    }
    final startAnyway = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_isArabic ? 'لسه ناقص لاعيبة ⚠️' : 'Players missing ⚠️'),
        content: Text(
          _isArabic
              ? 'انتم ${_players.length} بس من $fullCount. اللعبة أحلى بالعدد كامل، بس تقدر تبدأ دلوقتي لو عايز.'
              : 'Only ${_players.length} of $fullCount players are in. The game is best with a full lobby, but you can start now if you want.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_isArabic ? 'استنى شوية' : 'Not yet'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_isArabic ? 'ابدأ برضو 🚀' : 'Start anyway 🚀'),
          ),
        ],
      ),
    );
    if (startAnyway == true && mounted) {
      _sendStart();
    }
  }

  void _sendStart() {
    // Voice-room gathering: the room owns the launch; the lobby only asks.
    if (widget.onStartRequested != null) {
      widget.onStartRequested!(_ghamzaOptions);
      return;
    }
    if (_isTileMatch) {
      _startInFlight = true;
      _startWatchdog?.cancel();
      _startWatchdog = Timer(const Duration(seconds: 6), () {
        _startInFlight = false;
      });
      _net?.lobbyStart();
      return;
    }
    // Ghamza has no local engine: it only runs on the server.
    if (_game == 'Ghamza' && _isLocalFallback) {
      _toast(
        _isArabic
            ? 'غمزة أونلاين محتاجة اتصال بالسيرفر.'
            : 'Ghamza online needs a server connection.',
      );
      return;
    }
    // Generic rooms with no live server session start locally, like the old
    // generic lobby did (offline / ROOM- codes).
    if (_isLocalFallback) {
      _startCountdownAndLaunchGame();
      return;
    }
    // Guard the socket path too: a double-tap used to emit startGame twice.
    // The button is disabled while launching; if the server never answers,
    // the guard releases after 10s. The server's gameStarted clears the
    // guard at once (see _handleGameStarted).
    if (_gameLaunching) return;
    setState(() => _gameLaunching = true);
    SocketService.socket.emit('startGame', {
      'roomCode': _roomCode,
      'gameOptions': _ghamzaOptions,
    });
    Future<void>.delayed(const Duration(seconds: 10), () {
      if (mounted && !_countdownOpen) {
        setState(() => _gameLaunching = false);
      }
    });
  }

  void _leave() {
    if (_isVoiceGathering) {
      // The voice room owns membership; leaving the gathering page must not
      // emit a game-room leave for the voice room's code.
      Navigator.of(context).pop();
      return;
    }
    if (_isTileMatch) {
      _net?.lobbyLeave();
    } else if (!_isLocalFallback) {
      SocketService.socket.emit('leaveRoom', {'roomCode': _roomCode});
    }
    _poll?.cancel();
    _countdownTimer?.cancel();
    Navigator.of(context).pop();
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
  }

  // ------------------------------------------------------------------ invite

  Future<void> _openInviteSheet() async {
    var friends = const <Map<String, dynamic>>[];
    var myName = widget.playerName;
    if (_uid.isNotEmpty) {
      await FirebaseDatabaseService.refreshBlocked(_uid);
      friends = (await FirebaseDatabaseService.getFriends(_uid, limit: 100))
          .where(
            (f) => !FirebaseDatabaseService.isBlocked(
              (f['uid'] ?? f['id'] ?? '').toString(),
            ),
          )
          .toList();
      if (!mounted) return;
      final name = await FirebaseDatabaseService.getUsernameForUid(_uid);
      if (!mounted) return;
      if (name.isNotEmpty) myName = name;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      isScrollControlled: true,
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 6),
              child: Row(
                children: [
                  Icon(
                    Icons.group_add_rounded,
                    color: KivooTheme.violet,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _isArabic ? 'ابعت دعوة لصاحبك' : 'Invite a friend',
                      style: TextStyle(
                        color: _textColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: Text(
                _isArabic
                    ? 'ابعت اللينك على واتساب أو ماسنجر، أو دعوة جوه التطبيق توصل في رسايل اللعبة.'
                    : 'Share the link on WhatsApp or Messenger, or invite a friend inside the app.',
                style: TextStyle(color: _mutedColor, fontSize: 12),
              ),
            ),
            const SizedBox(height: 10),
            _buildShareRow(),
            const SizedBox(height: 4),
            Divider(color: Colors.white.withValues(alpha: 0.08), height: 18),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
              child: Row(
                children: [
                  Icon(Icons.people_alt_rounded, size: 16, color: _mutedColor),
                  const SizedBox(width: 8),
                  Text(
                    _isArabic ? 'أصدقاؤك في التطبيق' : 'Your friends in the app',
                    style: TextStyle(
                      color: _mutedColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (friends.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 10),
                child: Text(
                  _isArabic
                      ? 'مفيش أصدقاء في القائمة. ضيف صاحبك من تبويب الأصدقاء، أو ابعت اللينك فوق.'
                      : 'No friends yet. Add one from the Friends tab, or send the link above.',
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
              )
            else
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: friends.length,
                itemBuilder: (context, index) {
                  final friend = friends[index];
                  final name = (friend['username'] ?? 'Player').toString();
                  final friendUid =
                      (friend['uid'] ?? friend['id'] ?? '').toString();
                  return ListTile(
                    leading: UserAvatar(
                      uid: friendUid,
                      name: name,
                      size: 40,
                      background: KivooTheme.violet.withValues(alpha: 0.2),
                      textStyle: const TextStyle(
                        color: KivooTheme.violet,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    title: Text(name, style: TextStyle(color: _textColor)),
                    trailing: TextButton(
                      onPressed: () => _sendInvite(
                        friendUid: friendUid,
                        friendName: name,
                        myName: myName.isNotEmpty ? myName : widget.playerName,
                      ),
                      child: Text(_isArabic ? 'دعوة' : 'Invite'),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// WhatsApp / Messenger / Telegram / copy, all carrying the room link.
  Widget _buildShareRow() {
    final text = AppLinks.shareText(
      roomCode: _roomCode,
      roomName: widget.roomName,
      arabic: _isArabic,
    );
    final link = AppLinks.roomLink(
      roomCode: _roomCode,
      roomName: widget.roomName,
    ).toString();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          _shareChip(
            _isArabic ? 'واتساب' : 'WhatsApp',
            Icons.chat_rounded,
            KivooTheme.whatsappGreen,
            () => _shareTo(AppLinks.whatsapp(text), text),
          ),
          _shareChip(
            _isArabic ? 'ماسنجر' : 'Messenger',
            Icons.messenger_rounded,
            KivooTheme.messengerBlue,
            () => _shareTo(AppLinks.messenger(link), text),
          ),
          _shareChip(
            _isArabic ? 'تليجرام' : 'Telegram',
            Icons.send_rounded,
            KivooTheme.telegramBlue,
            () => _shareTo(AppLinks.telegram(text, link), text),
          ),
          _shareChip(
            _isArabic ? 'نسخ اللينك' : 'Copy link',
            Icons.copy_rounded,
            KivooTheme.violet,
            () async {
              await AppLinks.copy(text);
              _toast(_isArabic ? 'اللينك اتنسخ' : 'Link copied');
            },
          ),
        ],
      ),
    );
  }

  Future<void> _shareTo(Uri uri, String fallbackText) async {
    final opened = await AppLinks.open(uri);
    if (opened || !mounted) return;
    await AppLinks.copy(fallbackText);
    if (!mounted) return;
    _toast(
      _isArabic
          ? 'التطبيق مفتحش، بس اللينك اتنسخ — ابعته لأي حد'
          : 'That app did not open, so the link is copied - send it anywhere',
    );
  }

  Widget _shareChip(
    String label,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) {
    return Material(
      color: color.withValues(alpha: 0.14),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 17, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: _textColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _sendInvite({
    required String friendUid,
    required String friendName,
    required String myName,
  }) async {
    if (_sendingInvite || friendUid.isEmpty) return;
    setState(() => _sendingInvite = true);
    try {
      await GameInviteService.sendInvite(
        fromUid: _uid,
        fromName: myName,
        toUid: friendUid,
        toName: friendName,
        roomCode: _roomCode,
        roomName: widget.roomName,
        gameType: _game,
      );
      _toast(
        _isArabic
            ? 'اتبعتت الدعوة لـ $friendName'
            : 'Invite sent to $friendName',
      );
    } catch (e) {
      _toast(_isArabic ? 'الدعوة مابعتتش: $e' : 'Could not send the invite: $e');
    } finally {
      if (mounted) setState(() => _sendingInvite = false);
    }
  }

  // --------------------------------------------------------------------- UI

  @override
  Widget build(BuildContext context) {
    final full = _players.length >= _maxPlayers;
    // System back must run the same cleanup as the back button: _leave()
    // sends lobbyLeave() before popping (m4).
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildCountCard(full),
                      if (_teams.length == 2 && _players.length >= 2) ...[
                        const SizedBox(height: 12),
                        _buildTeamHud(),
                      ],
                      const SizedBox(height: 16),
                      _buildPlayerGrid(),
                      const SizedBox(height: 16),
                      if (!full) _buildInviteButton(),
                      if (!full) const SizedBox(height: 10),
                      Text(
                        full
                            ? (_isArabic
                                  ? 'الغرفة كاملة. ابدأ اللعبة لما تكونوا جاهزين.'
                                  : 'The lobby is full. Start when everyone is ready.')
                            : (_isArabic
                                  ? 'أقل من $_maxPlayers لاعبين؟ ابعت دعوة لصاحبك وهيدخل مكانه هنا.'
                                  : 'Fewer than $_maxPlayers players? Invite a friend and they show up here.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: _mutedColor, fontSize: 12),
                      ),
                      if (_game == 'Ghamza' && _isHost) ...[
                        _buildGhamzaSettings(),
                        const SizedBox(height: 16),
                      ],
                      const SizedBox(height: 22),
                      _buildActionButton(),
                    ],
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

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
      child: Row(
        children: [
          IconButton(
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back_rounded),
            color: _textColor,
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _game,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  widget.roomName.isEmpty
                      ? (_isArabic ? 'غرفة صوتية' : 'Voice room')
                      : widget.roomName,
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _isArabic ? 'ابعت اللينك' : 'Share link',
            onPressed: _sendingInvite ? null : _openInviteSheet,
            icon: const Icon(Icons.ios_share_rounded, size: 20),
            color: KivooTheme.cyanBright,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: KivooTheme.cyanBright.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${_isArabic ? 'كود' : 'Code'} $_roomCode',
              style: const TextStyle(
                color: KivooTheme.cyanBright,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.1,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCountCard(bool full) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: widget.isDarkMode
              ? const <Color>[Color(0xFF241640), Color(0xFF101C33)]
              : const <Color>[Color(0xFFF3E9FF), Color(0xFFE6F8FF)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: KivooTheme.violet.withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: KivooTheme.violet.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.grid_view_rounded,
              color: KivooTheme.violet,
              size: 27,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isArabic ? 'عدد اللاعبين' : 'Players',
                  style: TextStyle(color: _mutedColor, fontSize: 12),
                ),
                const SizedBox(height: 4),
                Text(
                  '${_players.length} / $_maxPlayers',
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: full
                  ? KivooTheme.error.withValues(alpha: 0.16)
                  : KivooTheme.successBright.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              full
                  ? (_isArabic ? 'مكتملة' : 'Full')
                  : (_isArabic
                        ? '${_maxPlayers - _players.length} أماكن'
                        : '${_maxPlayers - _players.length} left'),
              style: TextStyle(
                color: full ? KivooTheme.error : KivooTheme.successMaterial,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Who is on which side before the race starts. The split is the server's,
  /// so both phones show the same two teams, and my own side is the one with
  /// the gold ring around it.
  Widget _buildTeamHud() {
    final myTeam = _myTeamId;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final id in const <String>['A', 'B']) ...[
          if (id == 'B') const SizedBox(width: 10),
          Expanded(child: _buildTeamCard(id, myTeam)),
        ],
      ],
    );
  }

  Widget _buildTeamCard(String id, String myTeam) {
    final color = _teamColor(id);
    final players = _teamPlayers(id);
    final isMine = myTeam.isNotEmpty && id == myTeam;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: widget.isDarkMode ? 0.16 : 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isMine ? KivooTheme.goldBright : color.withValues(alpha: 0.5),
          width: isMine ? 2 : 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _teamLabel(id),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '${players.length}',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          if (isMine)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _isArabic ? 'فريقك' : 'Your team',
                style: const TextStyle(
                  color: KivooTheme.goldBright,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          const SizedBox(height: 6),
          if (players.isEmpty)
            Text(
              _isArabic ? 'مكان فاضي' : 'Empty seat',
              style: TextStyle(color: _mutedColor, fontSize: 11),
            )
          else
            for (final p in players)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  _playerLine(p),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p['id']?.toString() == _myLobbyId
                        ? _textColor
                        : _mutedColor,
                    fontSize: 12,
                    fontWeight: p['id']?.toString() == _myLobbyId
                        ? FontWeight.w800
                        : FontWeight.w600,
                  ),
                ),
              ),
        ],
      ),
    );
  }

  String _playerLine(Map<String, dynamic> player) {
    final name = (player['name'] ?? 'Player').toString();
    if (player['id']?.toString() != _myLobbyId) return name;
    return _isArabic ? '$name (أنت)' : '$name (you)';
  }

  Widget _buildPlayerGrid() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 12) / 2;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: List<Widget>.generate(_maxPlayers, (index) {
            final player = index < _players.length ? _players[index] : null;
            return SizedBox(
              width: width,
              child: player == null
                  ? _buildEmptySlot()
                  : _buildPlayerCard(player),
            );
          }),
        );
      },
    );
  }

  Widget _buildPlayerCard(Map<String, dynamic> player) {
    final name = (player['name'] ?? 'Player').toString();
    final isHost = player['isHost'] == true || player['id']?.toString() == _hostId;
    final ready = player['ready'] == true;
    final team = (player['team'] ?? '').toString();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.isDarkMode
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: team.isNotEmpty
              ? _teamColor(team).withValues(alpha: 0.6)
              : (ready
                    ? KivooTheme.successBright.withValues(alpha: 0.5)
                    : Colors.white.withValues(
                        alpha: widget.isDarkMode ? 0.08 : 0,
                      )),
          width: team.isNotEmpty ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              UserAvatar(
                name: name,
                size: 42,
                background: KivooTheme.violet.withValues(alpha: 0.2),
                textStyle: const TextStyle(
                  color: KivooTheme.violet,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (isHost)
                Positioned(
                  left: -4,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFFC93C),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.star_rounded,
                      size: 12,
                      color: TileMatchPalette.woodDeep,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  isHost
                      ? (_isArabic ? 'المالك' : 'Owner')
                      : ready
                      ? (_isArabic ? 'جاهز' : 'Ready')
                      : (_isArabic ? 'بيستنى' : 'Waiting'),
                  style: TextStyle(
                    color: ready || isHost
                        ? KivooTheme.successBright
                        : _mutedColor,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptySlot() {
    return Container(
      height: 68,
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _mutedColor.withValues(alpha: 0.35),
          width: 1.4,
        ),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.person_add_alt_1_rounded, color: _mutedColor, size: 22),
            const SizedBox(height: 4),
            Text(
              _isArabic ? 'مكان فاضي' : 'Empty seat',
              style: TextStyle(color: _mutedColor, fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteButton() {
    return OutlinedButton.icon(
      onPressed: _sendingInvite ? null : _openInviteSheet,
      icon: const Icon(Icons.person_add_alt_1_rounded),
      label: Text(
        _isArabic ? 'ابعت دعوة لصاحب' : 'Invite a friend',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      style: OutlinedButton.styleFrom(
        foregroundColor: KivooTheme.violet,
        side: const BorderSide(color: KivooTheme.violet, width: 1.6),
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  /// Ghamza host settings: killer count (the cap, or one below it, for
  /// this table) and the round clock (5 / 10 / 15 / 20 minutes, or off,
  /// default 10). The server re-validates both at start.
  Widget _buildGhamzaSettings() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(
        color: KivooTheme.panelDark.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.tune_rounded,
                size: 18,
                color: KivooTheme.violetLight,
              ),
              const SizedBox(width: 8),
              Text(
                _isArabic ? 'إعدادات غمزة' : 'Ghamza settings',
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _isArabic ? 'عدد القتلة' : 'Killers',
            style: TextStyle(color: _mutedColor, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final int i in _ghamzaKillerChoices)
                _GhamzaChoiceChip(
                  label: '$i',
                  selected: _ghamzaKillers
                          .clamp(_ghamzaKillerMin, _ghamzaKillerCap) ==
                      i,
                  onTap: () => setState(() => _ghamzaKillers = i),
                ),
              if (_ghamzaKillerCap == 1)
                Text(
                  _isArabic ? 'من ٦ لاعبين تقدر تزود قاتل تاني' : '6+ players unlock a second killer',
                  style: TextStyle(color: _mutedColor, fontSize: 11.5),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _isArabic ? 'وقت الدور' : 'Round time',
            style: TextStyle(color: _mutedColor, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final int minutes in <int>[5, 10, 15, 20])
                _GhamzaChoiceChip(
                  label: '$minutes',
                  selected: _ghamzaRoundMinutes == minutes,
                  onTap: () => setState(() => _ghamzaRoundMinutes = minutes),
                ),
              _GhamzaChoiceChip(
                label: _isArabic ? 'بدون وقت' : 'No clock',
                selected: _ghamzaRoundMinutes == null,
                onTap: () => setState(() => _ghamzaRoundMinutes = null),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _isArabic
                ? 'لما الوقت يخلص القاتل يكسب. آخر دقيقة العد بتحمرّ.'
                : 'When the clock runs out the killers win. It turns red in the last minute.',
            style: TextStyle(color: _mutedColor, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton() {
    if (_isHost) {
      return FilledButton.icon(
        onPressed: _players.isEmpty ? null : _confirmStart,
        icon: const Icon(Icons.play_arrow_rounded, size: 24),
        label: Text(
          _isArabic ? 'ابدأ اللعبة' : 'Start the game',
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: KivooTheme.successBright,
          foregroundColor: ChatPalette.bubbleText,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      );
    }
    return FilledButton.icon(
      onPressed: _toggleReady,
      icon: Icon(
        _ready ? Icons.check_circle_rounded : Icons.hourglass_bottom_rounded,
      ),
      label: Text(
        _ready
            ? (_isArabic ? 'جاهز — استنى المالك يبدأ' : 'Ready — waiting for the owner')
            : (_isArabic ? 'أنا جاهز' : "I'm ready"),
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: _ready
            ? const Color(0xFF3F8F3A)
            : KivooTheme.violet,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
      ),
    );
  }
}


/// One selectable chip in the Ghamza lobby settings (killer count, round
/// clock). Same look as the pass-the-phone setup chips, in the lobby's own
/// palette.
class _GhamzaChoiceChip extends StatelessWidget {
  const _GhamzaChoiceChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? KivooTheme.violet
          : Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? KivooTheme.violet
                  : Colors.white.withValues(alpha: 0.18),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }
}
