import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../services/player_stats.dart';
import '../../services/sound_manager.dart';
import '../../services/socket_service.dart';
import '../../utils/kivoo_log.dart';

class GameScreen extends StatefulWidget {
  final String? roomCode;
  final String? gameType;

  const GameScreen({
    super.key,
    this.roomCode,
    this.gameType,
    this.currentLanguage = 'العربية',
  });
  final String currentLanguage;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  String _ar(String ar, String en) =>
      widget.currentLanguage == 'العربية' ? ar : en;
  Map<String, dynamic>? currentQuestion;
  int? selectedAnswerIndex;
  int? correctAnswerIndex;
  bool answered = false;
  Timer? _timer;
  /// Guards _onLeaveGame so the back button and the PopScope cannot
  /// emit leaveRoom twice (m12).
  bool _left = false;
  int _startTimer = 30;
  int _maxTimer = 30;

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    _listenToGameEvents();
  }

  void _startCountdown(int seconds) {
    _timer?.cancel();
    if (!mounted) return;

    setState(() {
      _startTimer = seconds;
      _maxTimer = seconds > 0 ? seconds : 30;
    });

    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_startTimer > 0) {
        setState(() {
          _startTimer--;
        });
      } else {
        _timer?.cancel();
        if (!answered) {
          _sendAnswer(-1);
        }
      }
    });
  }

  void _listenToGameEvents() {
    final socket = SocketService.socket;
    socket.on('nextQuestion', _handleNextQuestion);
    socket.on('answerResult', _handleAnswerResult);
    socket.on('gameOver', _handleGameOver);
  }

  void _handleNextQuestion(dynamic data) {
    if (!mounted) return;
    setState(() {
      currentQuestion = data;
      selectedAnswerIndex = null;
      correctAnswerIndex = null;
      answered = false;
    });

    int timeLimit = data['timeLimit'] ?? 30;
    _startCountdown(timeLimit);
  }

  void _handleAnswerResult(dynamic data) {
    if (!mounted) return;
    _timer?.cancel();
    setState(() {
      correctAnswerIndex = data['correctIndex'];
      answered = true;
    });
    if (selectedAnswerIndex == correctAnswerIndex) {
      SoundManager.playSound('correct.mp3');
    } else {
      SoundManager.playSound('wrong.mp3');
    }
  }

  void _handleGameOver(dynamic data) {
    if (!mounted) return;
    _timer?.cancel();
    _recordQuizResult(data['scores']);
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => ScoreboardScreen(
          finalScores: data['scores'] ?? [],
          currentLanguage: widget.currentLanguage,
        ),
      ),
    );
  }

  /// Feeds the leaderboard and the daily tasks: the quiz had no stats hook.
  /// The server sends names only, so the player is matched by username.
  Future<void> _recordQuizResult(dynamic scores) async {
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isEmpty || scores is! List || scores.isEmpty) return;
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final me = (doc.data()?['username'] ?? '').toString().trim();
      if (me.isEmpty) return;
      final top = scores.first;
      final topScore = top is Map && top['score'] is num ? top['score'] as num : 0;
      final won = top is Map && top['name'] == me && topScore > 0;
      await PlayerStats.recordCurrentGame(won: won, game: 'quiz');
    } catch (e) {
      kivooLogError('GameScreen._recordQuizResult', e);
    }
  }

  void _removeGameListeners() {
    // Always pass the specific handler: off(event) with no handler clears
    // every listener for that event on the shared socket, including other
    // screens' listeners.
    final socket = SocketService.socket;
    socket.off('nextQuestion', _handleNextQuestion);
    socket.off('answerResult', _handleAnswerResult);
    socket.off('gameOver', _handleGameOver);
  }

  void _sendAnswer(int index) {
    if (answered) return;

    _timer?.cancel();
    SoundManager.playSound('click.mp3');

    setState(() {
      selectedAnswerIndex = index;
      answered = true;
    });
    SocketService.socket.emit('submitAnswer', {
      'roomCode': widget.roomCode,
      'answerIndex': index,
    });
  }

  void _onLeaveGame() {
    if (_left) return;
    _left = true;
    _timer?.cancel();
    if (widget.roomCode != null) {
      SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _removeGameListeners();
    // The music stays off here: it only comes back on the home screen, which
    // resumes it when the screens above it have closed.
    super.dispose();
  }
  Color _getButtonColor(int index) {
    if (correctAnswerIndex != null) {
      if (index == correctAnswerIndex) return Colors.green.shade700;
      if (index == selectedAnswerIndex) return Colors.red.shade700;
    }
    if (selectedAnswerIndex == index) {
      return const Color(0xFF6C38FF);
    }
    return UnoPalette.tableStart;
  }

  Color _getBorderColor(int index) {
    if (correctAnswerIndex != null) {
      if (index == correctAnswerIndex) return Colors.greenAccent;
      if (index == selectedAnswerIndex) return Colors.redAccent;
    }
    if (selectedAnswerIndex == index) {
      return KivooTheme.violetLight;
    }
    return KivooTheme.panelPurple;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) {
          _onLeaveGame();
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFF080A13),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            // PopScope owns the leave: calling _onLeaveGame here too
            // emitted leaveRoom twice.
            onPressed: () {
              Navigator.pop(context);
            },
          ),
          title: Text(
            widget.gameType ?? 'Game Screen',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          centerTitle: true,
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF080A13), Color(0xFF101A2D), Color(0xFF17102B)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
          child: currentQuestion == null
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const CircularProgressIndicator(color: KivooTheme.violetLight),
                      const SizedBox(height: 16),
                      Text(
                        _ar('غرفة: ${widget.roomCode ?? "----"}', 'Room: ${widget.roomCode ?? "----"}'),
                        style: const TextStyle(
                          color: Colors.grey,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _ar('في انتظار بدء السؤال الأول...', 'Waiting for the first question...'),
                        style: TextStyle(color: Colors.white70, fontSize: 14),
                      ),
                    ],
                  ),
                )
              : Padding(
                  padding: const EdgeInsets.all(20.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _ar('الوقت المتبقي: $_startTimer ثانية', 'Time left: $_startTimer s'),
                            style: TextStyle(
                              color: _startTimer <= 5
                                  ? Colors.red
                                  : Colors.grey,
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                            ),
                          ),
                          Icon(
                            Icons.timer,
                            color: _startTimer <= 5
                                ? Colors.red
                                : KivooTheme.violetLight,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _maxTimer > 0 ? (_startTimer / _maxTimer) : 0,
                        backgroundColor: UnoPalette.tableStart,
                        color: _startTimer <= 5
                            ? Colors.red
                            : KivooTheme.violetLight,
                      ),
                      const SizedBox(height: 16),
                      TweenAnimationBuilder<double>(
                        key: ValueKey(currentQuestion!['question']),
                        duration: const Duration(milliseconds: 500),
                        curve: Curves.easeOutBack,
                        tween: Tween(begin: 0.88, end: 1),
                        builder: (context, scale, child) =>
                            Transform.scale(scale: scale, child: child),
                        child: Container(
                          padding: const EdgeInsets.all(22),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              colors: [Color(0xFF1C2740), Color(0xFF21163C)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: const Color(
                                0xFF8B7CFF,
                              ).withValues(alpha: .45),
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(
                                  0xFF7C5CFF,
                                ).withValues(alpha: .18),
                                blurRadius: 24,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: Text(
                            currentQuestion!['question'] ?? '',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              height: 1.35,
                              fontWeight: FontWeight.w800,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),

                      const SizedBox(height: 24),
                      Expanded(
                        child: ListView.builder(
                          itemCount:
                              (currentQuestion!['options'] as List? ?? [])
                                  .length,
                          itemBuilder: (context, index) {
                            final optionText =
                                currentQuestion!['options'][index];

                            return TweenAnimationBuilder<double>(
                              duration: Duration(
                                milliseconds: 280 + index * 80,
                              ),
                              curve: Curves.easeOutCubic,
                              tween: Tween(begin: 0.0, end: 1.0),
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: Transform.translate(
                                  offset: Offset(0, (1 - value) * 18),
                                  child: child,
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12.0),
                                child: ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: _getButtonColor(index),
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 17,
                                    ),
                                    elevation: selectedAnswerIndex == index
                                        ? 10
                                        : 0,
                                    shadowColor: const Color(
                                      0xFF7C5CFF,
                                    ).withValues(alpha: .45),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(18),
                                      side: BorderSide(
                                        color: _getBorderColor(index),
                                        width: selectedAnswerIndex == index
                                            ? 1.8
                                            : 1,
                                      ),
                                    ),
                                  ),
                                  onPressed: answered
                                      ? null
                                      : () => _sendAnswer(index),
                                  child: Text(
                                    optionText,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
class ScoreboardScreen extends StatelessWidget {
  final List<dynamic> finalScores;

  const ScoreboardScreen({
    super.key,
    required this.finalScores,
    this.currentLanguage = 'العربية',
  });
  final String currentLanguage;
  String _ar(String ar, String en) =>
      currentLanguage == 'العربية' ? ar : en;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivooTheme.bgDark,
      appBar: AppBar(
        title: Text(
          _ar('النتائج النهائية 🏆', 'Final results 🏆'),
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
        backgroundColor: Colors.transparent,
        automaticallyImplyLeading: false,
        centerTitle: true,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                itemCount: finalScores.length,
                itemBuilder: (context, index) {
                  final player = finalScores[index];
                  return Card(
                    color: UnoPalette.tableStart,
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: KivooTheme.panelPurple),
                    ),
                    child: ListTile(
                      leading: Text(
                        '#${index + 1}',
                        style: TextStyle(
                          color: index == 0
                              ? Colors.amber
                              : (index == 1 ? Colors.grey[300] : Colors.brown),
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                      title: Text(
                        player['name'] ?? _ar('لاعب', 'Player'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      trailing: Text(
                        _ar('${player['score'] ?? 0} نقطة', '${player['score'] ?? 0} pts'),
                        style: const TextStyle(
                          color: KivooTheme.violetLight,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF6C38FF),
                minimumSize: const Size(double.infinity, 54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: () {
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: Text(
                _ar('العودة للقائمة الرئيسية', 'Back to main menu'),
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
