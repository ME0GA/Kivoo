import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:game_hub/sound_manager.dart';
import 'socket_service.dart';
import 'game_screen.dart';
import 'dart:ui';

class LobbyScreen extends StatefulWidget {
  final String roomCode;
  final bool isHost;
  final List<dynamic> initialPlayers;
  final String currentLanguage;
  final bool isDarkMode;

  const LobbyScreen({
    super.key,
    required this.roomCode,
    required this.isHost,
    this.initialPlayers = const [],
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
  });

  @override
  State<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends State<LobbyScreen> {
  late List<dynamic> players;
  late String currentRoomCode;
  late bool isHost;
  bool isReady = false;
  Map<String, dynamic>? roomConfig;

  final Map<String, Map<String, String>> _localizedStrings = {
    'العربية': {
      'game_lobby': 'انتظار اللعبة',
      'quiz_game': 'لعبة الأسئلة',
      'word_mystery': 'الكلمات الغامضة',
      'mafia_game': 'لعبة المافيا',
      'room_code': 'كود الغرفة',
      'copied': 'تم النسخ! 📋',
      'players': 'اللاعبين',
      'player_default': 'لاعب',
      'player_id': 'الـ ID',
      'host': '👑 المضيف',
      'ready': '✅ مستعد',
      'not_ready': '⏳ غير مستعد',
      'start_game': 'ابدأ اللعبة 🚀',
      'is_ready_btn': 'مستعد! 👍',
      'press_ready_btn': 'اضغط مستعد ⏳',
      'host_left': 'غادر المضيف الغرفة',
      'game_starting': 'اللعبة ستبدأ خلال',
    },
    'English': {
      'game_lobby': 'Game Lobby',
      'quiz_game': 'Quiz Game',
      'word_mystery': 'Word Mystery',
      'mafia_game': 'Mafia Game',
      'room_code': 'ROOM CODE',
      'copied': 'Copied! 📋',
      'players': 'Players',
      'player_default': 'Player',
      'player_id': 'ID',
      'host': '👑 HOST',
      'ready': '✅ READY',
      'not_ready': '⏳ NOT READY',
      'start_game': 'Start Game 🚀',
      'is_ready_btn': 'Ready! 👍',
      'press_ready_btn': 'Press Ready ⏳',
      'host_left': 'Host left the room',
      'game_starting': 'Game starts in',
    },
  };

  String _t(String key) {
    return _localizedStrings[widget.currentLanguage]?[key] ?? key;
  }

  String _translateGameName(String? rawGameName) {
    if (rawGameName == null) return _t('game_lobby');
    if (rawGameName == 'Quiz Game') return _t('quiz_game');
    if (rawGameName == 'Word Mystery') return _t('word_mystery');
    if (rawGameName == 'Mafia Game') return _t('mafia_game');
    return rawGameName;
  }

  void _showCenterAlert(String message) {
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.5),
      builder: (BuildContext context) {
        Future.delayed(const Duration(seconds: 2), () {
          if (context.mounted && Navigator.canPop(context)) {
            Navigator.of(context).pop();
          }
        });

        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            decoration: BoxDecoration(
              color: const Color(0xFF13111E).withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: const Color(0xFFA855F7).withValues(alpha: 0.6),
                width: 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFA855F7).withValues(alpha: 0.25),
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
                  color: Color(0xFFF59E0B),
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
    // 🎵 شغل موسيقى الخلفية مع استخدام try/catch آمن
    try {
      SoundManager.playBGM('bg_music.mp3');
    } catch (_) {}

    players = List.from(widget.initialPlayers);
    currentRoomCode = widget.roomCode;
    isHost = widget.isHost;

    _setupSocketListeners();
  }

  void _setupSocketListeners() {
    _removeSocketListeners();

    SocketService.socket.on('roomCreated', (data) {
      if (mounted) {
        setState(() {
          currentRoomCode = data['roomCode'].toString();
          players = List.from(data['players']);
          roomConfig = data['roomConfig'];
        });
      }
    });

    SocketService.socket.on('roomJoined', (data) {
      if (mounted) {
        setState(() {
          currentRoomCode = data['roomCode'].toString();
          players = List.from(data['players']);
          roomConfig = data['roomConfig'];
        });
      }
    });

    SocketService.socket.on('updatePlayers', (data) {
      if (mounted) {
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
    });

    SocketService.socket.on('gameStarted', (data) {
      if (mounted) {
        _startCountdownAndLaunchGame();
      }
    });

    SocketService.socket.on('error', (msg) {
      if (mounted) {
        _showCenterAlert(msg.toString());
      }
    });
  }

  // ⏱️ التايمر قبل بداية الجيم
  void _startCountdownAndLaunchGame() {
    int count = 3;
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black.withValues(alpha: 0.8),
      builder: (BuildContext dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            Timer.periodic(const Duration(seconds: 1), (timer) {
              if (count > 1) {
                if (mounted) setDialogState(() => count--);
              } else {
                timer.cancel();
              }
            });

            return Dialog(
              backgroundColor: const Color(0xFF13111E),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: Color(0xFFA855F7), width: 1.5),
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
                          color: Color(0xFFA855F7),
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
    );

    // الانتقال للشاشة الرئيسية بعد 3 ثواني
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        // إغلاق أي Dialog مفتوح أولاً
        if (Navigator.canPop(context)) {
          Navigator.of(context, rootNavigator: true).pop();
        }

        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) => GameScreen(
              roomCode: currentRoomCode,
              gameType: roomConfig?['gameType'] ?? 'Quiz Game',
            ),
          ),
        );
      }
    });
  }

  void _removeSocketListeners() {
    SocketService.socket.off('roomCreated');
    SocketService.socket.off('roomJoined');
    SocketService.socket.off('updatePlayers');
    SocketService.socket.off('gameStarted');
    SocketService.socket.off('error');
  }

  void _onLeaveRoom() {
    SocketService.socket.emit('leaveRoom', {'roomCode': currentRoomCode});
  }

  @override
  void dispose() {
    _removeSocketListeners();
    super.dispose();
  }

  void _toggleReady() {
    setState(() => isReady = !isReady);
    SocketService.socket.emit('toggleReady', {'roomCode': currentRoomCode});
  }

  void _startGame() {
    SocketService.socket.emit('startGame', {'roomCode': currentRoomCode});
  }

  @override
  Widget build(BuildContext context) {
    bool isArabic = widget.currentLanguage == 'العربية';
    bool isDark = widget.isDarkMode;

    final Color backgroundColor = isDark
        ? const Color(0xFF090810)
        : const Color(0xFFF4F5F9);
    final Color cardBackgroundColor = isDark
        ? const Color(0xFF13111E)
        : Colors.white;
    final Color textColor = isDark ? Colors.white : const Color(0xFF1E1B2E);
    final Color subTextColor = isDark ? Colors.grey : Colors.grey[600]!;
    final Color cardBorderColor = isDark
        ? const Color(0xFF3B1E54)
        : Colors.grey[300]!;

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
                _onLeaveRoom();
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
            child: Padding(
              padding: const EdgeInsets.all(20.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. ROOM CODE & INFO (Glass Design)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: cardBackgroundColor.withValues(
                            alpha: isDark ? 0.45 : 0.65,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : cardBorderColor.withValues(alpha: 0.5),
                            width: 1.2,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              _t('room_code'),
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  currentRoomCode,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 28,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 3,
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.copy,
                                    color: Color(0xFFA855F7),
                                  ),
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(text: currentRoomCode),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(_t('copied'))),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 2. PLAYERS LIST
                  Text(
                    '${_t('players')} (${players.length}/${roomConfig?['maxPlayers'] ?? 4})',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 12),

                  Expanded(
                    child: ListView.builder(
                      itemCount: players.length,
                      itemBuilder: (context, index) {
                        final p = players[index];
                        final bool pIsHost = p['isHost'] ?? false;
                        final bool pIsReady = p['isReady'] ?? false;
                        final String playerId = SocketService.resolvePlayerId(
                          p,
                          fallbackId: '',
                        ).trim();

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: BackdropFilter(
                              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: cardBackgroundColor.withValues(
                                    alpha: isDark ? 0.4 : 0.65,
                                  ),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white.withValues(alpha: 0.12)
                                        : cardBorderColor.withValues(
                                            alpha: 0.4,
                                          ),
                                    width: 1.0,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.person,
                                      color: Color(0xFFA855F7),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p['name'] ?? _t('player_default'),
                                            style: TextStyle(
                                              color: textColor,
                                              fontSize: 16,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          if (playerId.isNotEmpty) ...[
                                            const SizedBox(height: 4),
                                            Text(
                                              '${_t('uid')}: $playerId',
                                              style: TextStyle(
                                                color: subTextColor,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    if (pIsHost)
                                      Text(
                                        _t('host'),
                                        style: const TextStyle(
                                          color: Colors.amber,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      )
                                    else
                                      Text(
                                        pIsReady
                                            ? _t('ready')
                                            : _t('not_ready'),
                                        style: TextStyle(
                                          color: pIsReady
                                              ? Colors.green
                                              : Colors.redAccent,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),

                  // 3. ACTION BUTTON (Glass Design)
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: isHost
                        ? Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(
                                    0xFF6C38FF,
                                  ).withValues(alpha: 0.35),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(
                                  0xFF6C38FF,
                                ).withValues(alpha: 0.85),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.25),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                              onPressed: _startGame,
                              child: Text(
                                _t('start_game'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          )
                        : Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color:
                                      (isReady
                                              ? Colors.green
                                              : const Color(0xFF8B5CF6))
                                          .withValues(alpha: 0.3),
                                  blurRadius: 16,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor:
                                    (isReady
                                            ? Colors.green
                                            : (isDark
                                                  ? const Color(0xFF3B1E54)
                                                  : const Color(0xFF8B5CF6)))
                                        .withValues(alpha: 0.85),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: Colors.white.withValues(alpha: 0.25),
                                    width: 1.2,
                                  ),
                                ),
                              ),
                              onPressed: _toggleReady,
                              child: Text(
                                isReady
                                    ? _t('is_ready_btn')
                                    : _t('press_ready_btn'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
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
}
