import '../../chess/chess_game_screen.dart';

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import 'package:flutter/services.dart';
import 'package:kivoo/services/sound_manager.dart';

import '../../services/socket_service.dart';
import '../../services/weplay.dart';
import '../../config/app_links.dart';
import '../../services/firebase_database_service.dart';
import '../../services/game_invite_service.dart';
import '../../services/notification_service.dart';
import 'game_screen.dart';
import '../../domino/domino_game_screen.dart';
import '../../jackaroo/jackaroo_game_screen.dart';
import '../../tarneeb/tarneeb_game_screen.dart';
import '../../backgammon/backgammon_game_screen.dart';
import '../../pool/pool_game_screen.dart';
import '../../uno/uno_game_screen.dart';
import '../../tile_match/tile_match_game_screen.dart';
import 'game_placeholder_screen.dart';
import '../case_file/case_file_screen.dart';
import '../../services/player_actions.dart';
import '../../widgets/app_banner.dart';
import '../../widgets/profile_photo.dart';

class LobbyScreen extends StatefulWidget {
  final String roomCode;
  final bool isHost;
  final List<dynamic> initialPlayers;
  final Map<String, dynamic>? initialRoomConfig;
  final String currentLanguage;
  final bool isDarkMode;

  /// When set, the lobby asks the caller to start the match instead of
  /// emitting its own socket start. Voice rooms use this.
  final VoidCallback? onStartRequested;

  const LobbyScreen({
    super.key,
    required this.roomCode,
    required this.isHost,
    this.initialPlayers = const [],
    this.initialRoomConfig,
    this.currentLanguage = 'العربية (مصر)',
    this.isDarkMode = true,
    this.onStartRequested,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late List<dynamic> players;
  late String currentRoomCode;
  late bool isHost;
  bool isReady = false;
  final Set<String> _invitedFriendUids = <String>{};
  Map<String, dynamic>? roomConfig;

  final Map<String, Map<String, String>> _localizedStrings = {
    'العربية (مصر)': {
      'game_lobby': 'انتظار اللعبة',
      'quiz_game': 'لعبة الأسئلة',
      'domino': 'دومينو',
      'jackaroo': 'جاكارو',
      'tarneeb': 'ترنيب',
      'backgammon': 'طاولة',
      'pool': 'بلياردو',
      'word_mystery': 'الكلمات الغامضة',
      'mafia_game': 'لعبة المافيا',
      'room_code': 'كود الغرفة',
      'copied': 'تم النسخ! 📋',
      'players': 'اللاعبين',
      'player_default': 'لاعب',
      'player_id': 'الـ ID',
      'uid': 'الـ ID',
      'host': '👑 المضيف',
      'ready': '✅ مستعد',
      'not_ready': '⏳ غير مستعد',
      'start_game': 'ابدأ اللعبة 🚀',
      'is_ready_btn': 'مستعد! 👍',
      'press_ready_btn': 'اضغط مستعد ⏳',
      'host_left': 'غادر المضيف الغرفة',
      'game_starting': 'اللعبة ستبدأ خلال',
      'invite_friends': 'ادعُ أصحابك',
      'invite': 'دعوة',
      'invited': 'اتبعتت ✅',
      'no_friends': 'لسه مفيش أصحاب. ضيف أصحابك من صفحة الأصحاب الأول.',
      'invite_sent': 'الدعوة اتبعتت 🎉',
      'invite_failed': 'الدعوة متبعتتش، جرب تاني',
    },
    'العربية (السعودية)': {
      'game_lobby': 'انتظار اللعبة',
      'quiz_game': 'لعبة الأسئلة',
      'domino': 'دومينو',
      'jackaroo': 'جاكارو',
      'tarneeb': 'ترنيب',
      'backgammon': 'طاولة',
      'pool': 'بلياردو',
      'word_mystery': 'الكلمات الغامضة',
      'mafia_game': 'لعبة المافيا',
      'room_code': 'كود الغرفة',
      'copied': 'تم النسخ! 📋',
      'players': 'اللاعبين',
      'player_default': 'لاعب',
      'player_id': 'الـ ID',
      'uid': 'الـ ID',
      'host': '👑 المضيف',
      'ready': '✅ مستعد',
      'not_ready': '⏳ مو مستعد',
      'start_game': 'ابدأ اللعبة 🚀',
      'is_ready_btn': 'مستعد! 👍',
      'press_ready_btn': 'اضغط مستعد ⏳',
      'host_left': 'طلع المضيف من الغرفة',
      'game_starting': 'اللعبة بتبدأ خلال',
      'invite_friends': 'ادع أصحابك',
      'invite': 'دعوة',
      'invited': 'انرسلت ✅',
      'no_friends': 'ما عندك أصدقاء بعد. أضفهم من صفحة الأصدقاء أول.',
      'invite_sent': 'انرسلت الدعوة 🎉',
      'invite_failed': 'ما انرسلت الدعوة، جرب مرة ثانية',
    },
    'English': {
      'game_lobby': 'Game Lobby',
      'quiz_game': 'Quiz Game',
      'domino': 'Domino',
      'jackaroo': 'Jackaroo',
      'tarneeb': 'Tarneeb',
      'backgammon': 'Backgammon',
      'pool': '8 Ball Pool',
      'word_mystery': 'Word Mystery',
      'mafia_game': 'Mafia Game',
      'room_code': 'ROOM CODE',
      'copied': 'Copied! 📋',
      'players': 'Players',
      'player_default': 'Player',
      'player_id': 'ID',
      'uid': 'ID',
      'host': '👑 HOST',
      'ready': '✅ READY',
      'not_ready': '⏳ NOT READY',
      'start_game': 'Start Game 🚀',
      'is_ready_btn': 'Ready! 👍',
      'press_ready_btn': 'Press Ready ⏳',
      'host_left': 'Host left the room',
      'game_starting': 'Game starts in',
      'invite_friends': 'Invite friends',
      'invite': 'Invite',
      'invited': 'Sent ✅',
      'no_friends': 'No friends yet. Add friends from the Friends page first.',
      'invite_sent': 'Invite sent 🎉',
      'invite_failed': 'Could not send the invite, try again',
    },
  };

  String _t(String key) {
    return _localizedStrings[widget.currentLanguage]?[key] ?? key;
  }

  String _translateGameName(String? rawGameName) {
    if (rawGameName == null) return _t('game_lobby');
    if (rawGameName == 'Quiz Game') return _t('quiz_game');
    if (rawGameName == 'Domino') return _t('domino');
    if (rawGameName == 'Jackaroo') return _t('jackaroo');
    if (rawGameName == 'Tarneeb') return _t('tarneeb');
    if (rawGameName == 'Backgammon') return _t('backgammon');
    if (rawGameName == '8 Ball Pool') return _t('pool');
    if (rawGameName == 'UNO') return 'UNO';
    if (rawGameName == 'Word Mystery') return _t('word_mystery');
    if (rawGameName == 'Mafia Game') return _t('mafia_game');
    return rawGameName;
  }

  /// The server can refuse a start with a plain string or with a structured
  /// refusal ({code, game, min, max, message}). Read the code so the reason is
  /// in the room's own language, and fall back to whatever text arrived so a
  /// server that has not been updated yet still shows a reason.
  String _errorText(dynamic msg) {
    if (msg is Map) {
      final code = (msg['code'] ?? '').toString();
      final game = (msg['game'] ?? '').toString();
      final min = (msg['min'] ?? 2).toString();
      final max = (msg['max'] ?? 4).toString();
      final isEnglish = widget.currentLanguage == 'English';
      if (code == 'needPlayers') {
        return isEnglish
            ? '$game needs $min to $max players'
            : '${_gameNameAr(game)} محتاج من $min لـ $max لاعبين';
      }
      if (code == 'needTwo') {
        return isEnglish
            ? '$game needs exactly two players'
            : '${_gameNameAr(game)} محتاج لاعبين اتنين بالظبط';
      }
      if (code == 'needFour') {
        return isEnglish
            ? '$game needs exactly 4 players'
            : '${_gameNameAr(game)} محتاج 4 لاعبين بالظبط';
      }
      final message = (msg['message'] ?? '').toString();
      if (message.isNotEmpty) return message;
      return code.isNotEmpty ? code : msg.toString();
    }
    return (msg ?? '').toString();
  }

  String _gameNameAr(String game) {
    switch (game) {
      case 'Ludo':
        return 'لودو';
      case 'Domino':
        return 'دومينو';
      case 'Jackaroo':
        return 'جاكارو';
      case 'Tarneeb':
        return 'ترنيب';
      case 'Backgammon':
        return 'طاولة';
      case '8 Ball Pool':
        return 'بلياردو';
      case 'Racing':
        return 'سباق';
      case 'Chess':
        return 'شطرنج';
      case 'UNO':
        return 'أونو';
      case 'Tile Match':
        return 'مباراة البلاطات';
      case 'Case File':
        return 'ملف القضية';
      default:
        return game;
    }
  }

  void _showCenterAlert(String message) {
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (BuildContext dialogContext) {
        Future.delayed(const Duration(seconds: 2), () {
          // Only pop this dialog, and only while it is still the top
          // route: the old code popped whatever route was on top after
          // 2s, which could close the lobby itself if the user had
          // already dismissed the alert.
          if (dialogContext.mounted &&
              ModalRoute.of(dialogContext)?.isCurrent == true &&
              Navigator.of(dialogContext).canPop()) {
            Navigator.of(dialogContext).pop();
          }
        });

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            decoration: BoxDecoration(
              color: UnoPalette.tableStart.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: KivooTheme.violetLight.withValues(alpha: 0.6),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: KivooTheme.violetLight.withValues(alpha: 0.25),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  color: KivooTheme.warning,
                  size: 44,
                ),
                const SizedBox(height: 12),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();

    players = List.from(widget.initialPlayers);
    currentRoomCode = widget.roomCode;
    isHost = widget.isHost;

    if (players.isEmpty) {
      players = [
        <String, dynamic>{'name': 'You', 'isHost': isHost, 'isReady': true},
      ];
    }

    roomConfig = widget.initialRoomConfig != null
        ? Map<String, dynamic>.from(widget.initialRoomConfig!)
        : <String, dynamic>{'gameType': 'Quiz Game', 'maxPlayers': 4};

    // السيرفر بيرد بكود الغرفة بعد ما الشاشة بتتفتح، وساعات الرد بيوصل قبل ما
    // نبدأ نسمع. لو الكود لسه مكانه، ناخده من آخر رد متخزن.
    final cached = SocketService.lastRoomSnapshot;
    if (currentRoomCode == '----' && cached != null) {
      final code = (cached['roomCode'] ?? '').toString();
      if (code.isNotEmpty && code != '----') {
        currentRoomCode = code;
        if (cached['players'] is List) {
          players = List.from(cached['players'] as List);
        }
        if (cached['roomConfig'] is Map) {
          roomConfig = Map<String, dynamic>.from(cached['roomConfig'] as Map);
        }
        SocketService.lastRoomSnapshot = null;
      }
    }

    // Let friends see this player sitting in a joinable room.
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) {
      unawaited(_announcePlaying(uid));
    }

    _setupSocketListeners();
  }

  /// Marks the player as "playing" with their real username, so friends see a
  /// name on the home card instead of "Player".
  Future<void> _announcePlaying(String uid) async {
    String name = '';
    try {
      name = await FirebaseDatabaseService.getUsernameForUid(uid);
    } catch (_) {}
    await Presence.setPlaying(
      uid: uid,
      game: (roomConfig?['gameType'] ?? 'Room').toString(),
      roomCode: currentRoomCode,
      name: name,
    );
  }

  void _setupSocketListeners() {
    _removeSocketListeners();
    final socket = SocketService.socket;
    socket.on('roomCreated', _handleRoomCreated);
    socket.on('roomJoined', _handleRoomJoined);
    socket.on('updatePlayers', _handleUpdatePlayers);
    socket.on('gameStarted', _handleGameStarted);
    socket.on('error', _handleLobbyError);
  }

  void _handleRoomCreated(dynamic data) {
    if (!mounted) return;
    setState(() {
      currentRoomCode = (data['roomCode'] ?? '').toString();
      players = List.from(data['players']);
      roomConfig = data['roomConfig'];
    });
  }

  void _handleRoomJoined(dynamic data) {
    if (!mounted) return;
    setState(() {
      currentRoomCode = (data['roomCode'] ?? '').toString();
      players = List.from(data['players']);
      roomConfig = data['roomConfig'];
    });
  }

  void _handleUpdatePlayers(dynamic data) {
    if (!mounted) return;
    List<dynamic> updatedPlayers = [];
    if (data is Map && data.containsKey('players')) {
      updatedPlayers = List.from(data['players']);
      if (data.containsKey('roomConfig')) {
        roomConfig = data['roomConfig'];
      }
    } else if (data is List) {
      updatedPlayers = List.from(data);
    }

    bool amIHostNow = false;
    for (var p in updatedPlayers) {
      if (p['id'] == SocketService.socket.id && (p['isHost'] ?? false)) {
        amIHostNow = true;
        break;
      }
    }

    setState(() {
      players = updatedPlayers;
      if (amIHostNow) isHost = true;
    });
  }

  void _handleGameStarted(dynamic data) {
    // KIVOO_HOST_START_FIX: the host sets _gameLaunching before it emits
    // startGame as a double-tap guard, and that guard then rejected the
    // server's own confirmation, so the host stayed in the lobby while the
    // joiner entered the game. Clear the guard when the server confirms.
    if (!mounted) return;
    _gameLaunching = false;
    _startCountdownAndLaunchGame();
  }

  void _handleLobbyError(dynamic msg) {
    if (mounted) _showCenterAlert(_errorText(msg));
  }

  /// Guards the launch so a repeated `gameStarted` from the server cannot run
  /// the countdown twice: the second timer used to pop the lobby and then
  /// replace it, which left an empty stack and a white screen on back.
  bool _gameLaunching = false;
  bool _countdownOpen = false;
  Timer? _countdownTimer;
  BuildContext? _countdownDialogContext;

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
        // Keep the dialog's own context: its pop must go through the navigator
        // that owns the route, not the root one (upstream 28111f4fa). The
        // countdown itself stays on the single Timer.periodic created outside
        // the builder (M10) — the old StatefulBuilder recreated it on every
        // rebuild.
        _countdownDialogContext = dialogContext;
        return ValueListenableBuilder<int>(
          valueListenable: countNotifier,
          builder: (context, count, _) {

            return Dialog(
              backgroundColor: UnoPalette.tableStart,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: KivooTheme.violetLight, width: 1.5),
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
                      _t('game_starting'),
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
      if (mounted) {
        // Only close the countdown dialog, and only while it is still there.
        final dialogCtx = _countdownDialogContext;
        _countdownDialogContext = null;
        if (dialogCtx != null && dialogCtx.mounted) {
          Navigator.of(dialogCtx).pop();
        }
        _countdownOpen = false;

        final gameType = roomConfig?['gameType']?.toString() ?? 'Quiz Game';
        final route = gameType == 'UNO'
            ? MaterialPageRoute(
                builder: (context) => UnoGameScreen(
                  roomCode: currentRoomCode,
                  initialPlayers: players,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                  isHost: isHost,
                ),
              )
            : gameType == 'Tile Match'
            ? MaterialPageRoute(
                builder: (context) => TileMatchGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Chess'
            ? MaterialPageRoute(
                builder: (context) => ChessGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Case File'
            ? MaterialPageRoute(
                builder: (context) => CaseFileScreen(
                  roomCode: currentRoomCode,
                  isHost: isHost,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Domino'
            ? MaterialPageRoute(
                builder: (context) => DominoGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Jackaroo'
            ? MaterialPageRoute(
                builder: (context) => JackarooGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Tarneeb'
            ? MaterialPageRoute(
                builder: (context) => TarneebGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Backgammon'
            ? MaterialPageRoute(
                builder: (context) => BackgammonGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == '8 Ball Pool'
            ? MaterialPageRoute(
                builder: (context) => PoolGameScreen(
                  roomCode: currentRoomCode,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              )
            : gameType == 'Quiz Game'
            ? MaterialPageRoute(
                builder: (context) => GameScreen(
                  roomCode: currentRoomCode,
                  gameType: gameType,
                  currentLanguage: widget.currentLanguage,
                ),
              )
            : MaterialPageRoute(
                builder: (context) => GamePlaceholderScreen(
                  roomCode: currentRoomCode,
                  gameType: gameType,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              );

        Navigator.pushReplacement(context, route);
      }
    });
  }

  void _removeSocketListeners() {
    // Always pass the specific handler: off(event) with no handler
    // clears every listener for that event on the shared socket,
    // including other screens' listeners.
    // maybeSocket, not the lazy getter: dispose calls this after a
    // disconnect, and the getter would silently create a fresh socket.
    final socket = SocketService.maybeSocket;
    if (socket == null) return;
    socket.off('roomCreated', _handleRoomCreated);
    socket.off('roomJoined', _handleRoomJoined);
    socket.off('updatePlayers', _handleUpdatePlayers);
    socket.off('gameStarted', _handleGameStarted);
    socket.off('error', _handleLobbyError);
  }

  bool get _isLocalFallback =>
      !SocketService.isConnected ||
      currentRoomCode.startsWith('ROOM-') ||
      currentRoomCode.isEmpty;

  /// Pop-free: the PopScope / back button owns the single pop, so this
  /// only tells the server we left. Popping here too was the double-pop
  /// that could empty the stack and show a white screen (C4).
  void _onLeaveRoom() {
    if (_isLocalFallback) return;

    SocketService.socket.emit('leaveRoom', {'roomCode': currentRoomCode});
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _removeSocketListeners();
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isNotEmpty) unawaited(Presence.clear(uid));
    super.dispose();
  }

  /// Shares a link that drops the friend straight into this room. The link is
  /// the hosted web app with `?join=CODE`, so it works without the app.
  Future<void> _shareRoomLink() async {
    final arabic = widget.currentLanguage != 'English';
    final game = (roomConfig?['gameType'] ?? 'Kivoo').toString();
    final text = AppLinks.shareText(
      roomCode: currentRoomCode,
      gameType: game,
      arabic: arabic,
    );
    final link = AppLinks.roomLink(
      roomCode: currentRoomCode,
      gameType: game,
    ).toString();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.link_rounded),
              title: Text(arabic ? 'لينك الغرفة' : 'Room link'),
              subtitle: Text(
                link,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.chat_bubble_rounded),
              title: Text(arabic ? 'واتساب' : 'WhatsApp'),
              onTap: () async {
                Navigator.pop(sheetContext);
                final opened = await AppLinks.open(AppLinks.whatsapp(text));
                if (!opened) await AppLinks.copy(text);
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(arabic ? 'نسخ اللينك' : 'Copy link'),
              onTap: () async {
                Navigator.pop(sheetContext);
                await AppLinks.copy(text);
                if (!mounted) return;
                AppBanner.show(
                  context,
                  _t('copied'),
                  type: AppBannerType.success,
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// No server ack exists for a ready toggle, so a short debounce is the
  /// guard against double taps (M9).
  bool _readyInFlight = false;

  void _toggleReady() {
    SoundManager.playClick();
    if (_readyInFlight) return;
    _readyInFlight = true;
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      setState(() => _readyInFlight = false);
    });
    setState(() => isReady = !isReady);

    if (_isLocalFallback) {
      return;
    }

    SocketService.socket.emit('toggleReady', {'roomCode': currentRoomCode});
  }

  /// Lists the player's friends with an Invite button each. An online friend
  /// gets the game-invite popup right away; an offline friend sees the invite
  /// in their notifications next time they open the app. The share/copy link
  /// buttons stay untouched next to this one.
  Future<void> _showInviteFriendsSheet() async {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    List<Map<String, dynamic>> friends = const <Map<String, dynamic>>[];
    try {
      friends = await FirebaseDatabaseService.getFriends(myUid);
    } catch (_) {}
    if (!mounted) return;
    final isDark = widget.isDarkMode;
    final textColor = isDark ? Colors.white : Colors.black87;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? KivooTheme.panelDark : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, sheetSetState) {
            return Directionality(
              textDirection: widget.currentLanguage != 'English'
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _t('invite_friends'),
                        style: TextStyle(
                          color: textColor,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (friends.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 20),
                          child: Text(
                            _t('no_friends'),
                            style: TextStyle(
                              color: textColor.withValues(alpha: 0.7),
                            ),
                          ),
                        )
                      else
                        Flexible(
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: friends.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 8),
                            itemBuilder: (_, index) {
                              final friend = friends[index];
                              final friendUid =
                                  (friend['uid'] ?? friend['id'] ?? '')
                                      .toString();
                              final friendName =
                                  (friend['username'] ?? friend['name'] ?? '')
                                      .toString();
                              final invited =
                                  _invitedFriendUids.contains(friendUid);
                              return Row(
                                children: [
                                  UserAvatar(
                                    uid: friendUid,
                                    name: friendName,
                                    size: 36,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      friendName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: textColor,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: invited
                                          ? Colors.green.shade700
                                          : KivooTheme.glassViolet,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                    ),
                                    onPressed: invited
                                        ? null
                                        : () => _inviteFriend(
                                              friend,
                                              sheetSetState,
                                            ),
                                    child: Text(
                                      invited ? _t('invited') : _t('invite'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _inviteFriend(
    Map<String, dynamic> friend,
    void Function(void Function()) sheetSetState,
  ) async {
    final myUid = FirebaseAuth.instance.currentUser?.uid ?? '';
    final friendUid = (friend['uid'] ?? friend['id'] ?? '').toString();
    if (myUid.isEmpty || friendUid.isEmpty) return;
    final friendName =
        (friend['username'] ?? friend['name'] ?? 'Player').toString();
    String myName = '';
    final mySocketId = SocketService.socket.id;
    for (final p in players) {
      if (p is Map && p['id'] == mySocketId) {
        myName = (p['name'] ?? '').toString();
        break;
      }
    }
    if (myName.isEmpty) {
      try {
        myName = await FirebaseDatabaseService.getUsernameForUid(myUid);
      } catch (_) {}
    }
    if (myName.isEmpty) myName = 'Player';
    final gameType = (roomConfig?['gameType'] ?? 'Game').toString();
    final roomName = (roomConfig?['roomName'] ?? '').toString();
    try {
      await GameInviteService.sendInvite(
        fromUid: myUid,
        fromName: myName,
        toUid: friendUid,
        toName: friendName,
        roomCode: currentRoomCode,
        roomName: roomName,
        gameType: gameType,
      );
      await NotificationService.send(
        toUid: friendUid,
        kind: 'invite',
        title: myName,
        body: widget.currentLanguage == 'English'
            ? 'invited you to play $gameType'
            : 'بيدعوك تلعب $gameType',
        fromUid: myUid,
        fromName: myName,
        roomCode: currentRoomCode,
      );
      if (!mounted) return;
      setState(() => _invitedFriendUids.add(friendUid));
      sheetSetState(() {});
      AppBanner.show(
        context,
        _t('invite_sent'),
        type: AppBannerType.success,
      );
    } catch (_) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _t('invite_failed'),
        type: AppBannerType.error,
      );
    }
  }

  void _startGame() {
    SoundManager.playClick();
    if (_gameLaunching) return;
    if (widget.onStartRequested != null) {
      widget.onStartRequested!();
      return;
    }

    if (_isLocalFallback) {
      _startCountdownAndLaunchGame();
      return;
    }

    // Guard the socket path too: a double-tap used to emit startGame
    // twice. The button is disabled while launching; if the server
    // never answers, the guard releases after 10s.
    setState(() => _gameLaunching = true);
    SocketService.socket.emit('startGame', {'roomCode': currentRoomCode});
    Future<void>.delayed(const Duration(seconds: 10), () {
      if (mounted && !_countdownOpen) {
        setState(() => _gameLaunching = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    bool isArabic = widget.currentLanguage != 'English';
    bool isDark = widget.isDarkMode;

    final Color backgroundColor = isDark
        ? KivooTheme.bgDark
        : KivooTheme.bgLight;
    final Color cardBackgroundColor = isDark
        ? UnoPalette.tableStart
        : Colors.white;
    final Color textColor = isDark ? Colors.white : KivooTheme.surfaceDark;
    final Color subTextColor = isDark ? Colors.grey : Colors.grey[600]!;

    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _onLeaveRoom();
        }
      },
      child: Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: backgroundColor,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: textColor),
              onPressed: () {
                Navigator.pop(context);
              },
            ),
            title: Text(
              _translateGameName(roomConfig?['gameType']),
              style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
            ),
            centerTitle: true,
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Padding(
                  padding: EdgeInsets.all(
                    constraints.maxWidth < 360 ? 14.0 : 20.0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutCubic,
                        tween: Tween<double>(begin: 0.92, end: 1),
                        builder: (context, value, child) {
                          return Transform.scale(scale: value, child: child);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(22),
                            gradient: LinearGradient(
                              colors: isDark
                                  ? [
                                      const Color(0xFF1A112C),
                                      const Color(0xFF120F1E),
                                    ]
                                  : [
                                      const Color(0xFFEDE9FE),
                                      const Color(0xFFF5F3FF),
                                    ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.12)
                                  : Colors.deepPurple.withValues(alpha: 0.15),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: KivooTheme.violet
                                    .withValues(alpha: 0.18),
                                blurRadius: 18,
                                spreadRadius: 2,
                                offset: const Offset(0, 8),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      KivooTheme.violet,
                                      KivooTheme.glassViolet,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: const Icon(
                                  Icons.videogame_asset_rounded,
                                  color: Colors.white,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _translateGameName(
                                        roomConfig?['gameType'],
                                      ),
                                      style: TextStyle(
                                        color: textColor,
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _t('game_lobby'),
                                      style: TextStyle(
                                        color: subTextColor,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: KivooTheme.violet
                                      .withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  '${players.length}/${roomConfig?['maxPlayers'] ?? 4}',
                                  style: const TextStyle(
                                    color: KivooTheme.violetSoft,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),
                      TweenAnimationBuilder<double>(
                        duration: const Duration(milliseconds: 550),
                        curve: Curves.easeOutBack,
                        tween: Tween<double>(begin: 0.94, end: 1),
                        builder: (context, value, child) {
                          return Transform.scale(scale: value, child: child);
                        },
                        child: Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: cardBackgroundColor.withValues(
                              alpha: isDark ? 0.62 : 0.92,
                            ),
                            border: Border.all(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.08)
                                  : Colors.black.withValues(alpha: 0.05),
                              width: 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _t('room_code'),
                                      style: TextStyle(
                                        color: subTextColor,
                                        fontSize: 11,
                                        letterSpacing: 1.1,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    currentRoomCode == '----'
                                        ? const Padding(
                                            padding: EdgeInsets.symmetric(
                                              vertical: 6,
                                            ),
                                            child: SizedBox(
                                              height: 28,
                                              width: 28,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.6,
                                              ),
                                            ),
                                          )
                                        : Text(
                                            currentRoomCode,
                                            style: TextStyle(
                                              color: textColor,
                                              fontSize: 32,
                                              fontWeight: FontWeight.w900,
                                              letterSpacing: 2.4,
                                            ),
                                          ),
                                  ],
                                ),
                              ),
                              Container(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      KivooTheme.violet,
                                      KivooTheme.violetRoyal,
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: IconButton(
                                  onPressed: _shareRoomLink,
                                  icon: const Icon(
                                    Icons.ios_share_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    colors: [
                                      KivooTheme.cyanBright,
                                      Color(0xFF0E7490),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: IconButton(
                                  tooltip: _t('invite_friends'),
                                  onPressed: _showInviteFriendsSheet,
                                  icon: const Icon(
                                    Icons.person_add_alt_1_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${_t('players')} (${players.length}/${roomConfig?['maxPlayers'] ?? 4})',
                            style: TextStyle(
                              color: textColor,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (isHost)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.06)
                                    : Colors.black.withValues(alpha: 0.04),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Host',
                                style: TextStyle(
                                  color: subTextColor,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ListView.builder(
                          itemCount: players.length,
                          itemBuilder: (context, index) {
                            final p = players[index];
                            final bool pIsHost = p['isHost'] ?? false;
                            final bool pIsReady = p['isReady'] ?? false;
                            final String playerId =
                                SocketService.resolvePlayerId(
                                  p,
                                  fallbackId: '',
                                ).trim();
                            // The server sends each seat's firebase uid, so a
                            // seat can be reported or blocked from here.
                            final String seatUid =
                                (p['uid'] ?? p['firebaseUid'] ?? '').toString();

                            return TweenAnimationBuilder<double>(
                              duration: const Duration(milliseconds: 420),
                              curve: Curves.easeOutCubic,
                              tween: Tween<double>(begin: 0.9, end: 1),
                              builder: (context, value, child) {
                                return Transform.scale(
                                  scale: value,
                                  child: child,
                                );
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 12,
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    gradient: LinearGradient(
                                      colors: isDark
                                          ? [
                                              KivooTheme.bgDeep,
                                              const Color(0xFF100D1B),
                                            ]
                                          : [
                                              KivooTheme.inkOnDark,
                                              const Color(0xFFF8F7FF),
                                            ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    border: Border.all(
                                      color: pIsHost
                                          ? KivooTheme.amber
                                                .withValues(alpha: 0.45)
                                          : Colors.white.withValues(
                                              alpha: 0.08,
                                            ),
                                      width: 1,
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: KivooTheme.violet
                                            .withValues(alpha: 0.08),
                                        blurRadius: 12,
                                        offset: const Offset(0, 5),
                                      ),
                                    ],
                                  ),
                                  child: Row(
                                    children: [
                                      UserAvatar(
                                        name: (p['name'] ?? '').toString(),
                                        size: 46,
                                        background: KivooTheme.violet,
                                        textStyle: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 18,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    p['name'] ??
                                                        _t('player_default'),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: textColor,
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                if (pIsHost)
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 4,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: const Color(
                                                        0xFFFBBF24,
                                                      ).withValues(alpha: 0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: const Text(
                                                      'HOST',
                                                      style: TextStyle(
                                                        color: Color(
                                                          0xFFFBBF24,
                                                        ),
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.bold,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                            if (playerId.isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                '${_t('player_id')}: $playerId',
                                                style: TextStyle(
                                                  color: subTextColor,
                                                  fontSize: 11,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      if (!pIsHost)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 7,
                                          ),
                                          decoration: BoxDecoration(
                                            color: pIsReady
                                                ? Colors.green.withValues(
                                                    alpha: 0.12,
                                                  )
                                                : Colors.redAccent.withValues(
                                                    alpha: 0.12,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            _t(pIsReady ? 'ready' : 'not_ready'),
                                            style: TextStyle(
                                              color: pIsReady
                                                  ? Colors.green
                                                  : Colors.redAccent,
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ),
                                      if (seatUid.isNotEmpty)
                                        IconButton(
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          tooltip: isArabic
                                              ? 'بلاغ أو حظر'
                                              : 'Report or block',
                                          icon: Icon(
                                            Icons.more_vert_rounded,
                                            size: 18,
                                            color: subTextColor,
                                          ),
                                          onPressed: () => showPlayerActions(
                                            context,
                                            uid: seatUid,
                                            name: (p['name'] ?? '').toString(),
                                            isArabic: isArabic,
                                            isDarkMode: widget.isDarkMode,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 16),

                      if (isHost)
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _gameLaunching ? null : _startGame,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: KivooTheme.violet,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: Text(
                              _t('start_game'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        )
                      else
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _readyInFlight ? null : _toggleReady,
                            style: ElevatedButton.styleFrom(
                              // KIVOO_READY_LABEL_FIX: green only when you
                              // really are ready.
                              backgroundColor: isReady
                                  ? const Color(0xFF2E7D32)
                                  : const Color(0xFF455A64),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            // KIVOO_READY_LABEL_FIX: this used to print the
                            // state you would switch TO, so a ready player read
                            // "NOT READY" and the host and the guest saw two
                            // different truths. It now states what is true and
                            // what the tap does.
                            child: Text(
                              isReady
                                  ? (isArabic
                                      ? 'Ø£ÙØª ÙØ³ØªØ¹Ø¯ â Ø§Ø¶ØºØ· ÙÙØ¥ÙØºØ§Ø¡'
                                      : "You're ready - tap to cancel")
                                  : (isArabic
                                      ? 'Ø§Ø¶ØºØ· ÙÙØ§Ø³ØªØ¹Ø¯Ø§Ø¯'
                                      : 'Tap to get ready'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
