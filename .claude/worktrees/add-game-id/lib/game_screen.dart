import 'dart:async';
import 'package:flutter/material.dart';
import 'sound_manager.dart'; // 👈 استيراد مشغل الصوت
import 'socket_service.dart'; // 👈 استيراد الـ Socket

class GameScreen extends StatefulWidget {
  final String? roomCode;
  final String? gameType;

  const GameScreen({super.key, this.roomCode, this.gameType});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  Map<String, dynamic>? currentQuestion;
  int? selectedAnswerIndex;
  int? correctAnswerIndex; // 👈 لمعرفة الإجابة الصحيحة بعد الكشف
  bool answered = false;

  // ⏱️ متغيرات العداد التنازلي
  Timer? _timer;
  int _startTimer = 30;
  int _maxTimer = 30;

  @override
  void initState() {
    super.initState();
    // 🛑 إيقاف موسيقى خلفية اللوبي عند بداية اللعبة
    SoundManager.stopMusic();

    // 🎧 الاستماع لأحداث الـ Socket الخاصة باللعبة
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
        // ⌛ انتهى الوقت ولم يجب اللاعب
        if (!answered) {
          _sendAnswer(-1); // إرسال -1 للدلالة على انتهاء الوقت
        }
      }
    });
  }

  void _listenToGameEvents() {
    // 1. استقبال السؤال الجديد من السيرفر
    SocketService.socket.on('nextQuestion', (data) {
      if (mounted) {
        setState(() {
          currentQuestion = data;
          selectedAnswerIndex = null;
          correctAnswerIndex = null;
          answered = false;
        });

        int timeLimit = data['timeLimit'] ?? 30;
        _startCountdown(timeLimit); // إعادة تشغيل العداد للسؤال الجديد
      }
    });

    // 2. استقبال النتيجة والكشف عن الإجابة الصحيحة
    SocketService.socket.on('answerResult', (data) {
      if (mounted) {
        _timer?.cancel(); // إيقاف العداد
        setState(() {
          correctAnswerIndex = data['correctIndex'];
          answered = true; // التأكيد على قفل الخيارات
        });

        // 🎵 تشغيل صوت النتيجة (صحيحة / خاطئة)
        if (selectedAnswerIndex == correctAnswerIndex) {
          SoundManager.playSound('correct.mp3');
        } else {
          SoundManager.playSound('wrong.mp3');
        }
      }
    });

    // 3. استقبال نهاية اللعبة والانتقال للنتائج
    SocketService.socket.on('gameOver', (data) {
      if (mounted) {
        _timer?.cancel();
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (context) =>
                ScoreboardScreen(finalScores: data['scores'] ?? []),
          ),
        );
      }
    });
  }

  void _removeGameListeners() {
    SocketService.socket.off('nextQuestion');
    SocketService.socket.off('answerResult');
    SocketService.socket.off('gameOver');
  }

  void _sendAnswer(int index) {
    if (answered) return;

    _timer?.cancel(); // إيقاف العداد عند الإجابة
    SoundManager.playSound('click.mp3'); // صوت الضغط

    setState(() {
      selectedAnswerIndex = index;
      answered = true;
    });

    // إرسال إجابة اللاعب للسيرفر عبر الـ Socket
    SocketService.socket.emit('submitAnswer', {
      'roomCode': widget.roomCode,
      'answerIndex': index,
    });
  }

  void _onLeaveGame() {
    _timer?.cancel();
    if (widget.roomCode != null) {
      SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    }
  }

  @override
  void dispose() {
    _timer?.cancel(); // إلغاء العداد لمنع Memory Leaks
    _removeGameListeners();

    // 🎵 إعادة تشغيل موسيقى اللوبي عند الخروج من شاشة اللعبة
    SoundManager.playBGM('bg_music.mp3');
    super.dispose();
  }

  // 🎨 تحديد لون زر الاختيار بناءً على حالة الإجابة
  Color _getButtonColor(int index) {
    if (correctAnswerIndex != null) {
      if (index == correctAnswerIndex) return Colors.green.shade700;
      if (index == selectedAnswerIndex) return Colors.red.shade700;
    }
    if (selectedAnswerIndex == index) {
      return const Color(0xFF6C38FF);
    }
    return const Color(0xFF13111E);
  }

  Color _getBorderColor(int index) {
    if (correctAnswerIndex != null) {
      if (index == correctAnswerIndex) return Colors.greenAccent;
      if (index == selectedAnswerIndex) return Colors.redAccent;
    }
    if (selectedAnswerIndex == index) {
      return const Color(0xFFA855F7);
    }
    return const Color(0xFF3B1E54);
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
        backgroundColor: const Color(0xFF090810),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back, color: Colors.white),
            onPressed: () {
              _onLeaveGame();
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
        body: currentQuestion == null
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const CircularProgressIndicator(color: Color(0xFFA855F7)),
                    const SizedBox(height: 16),
                    Text(
                      'غرفة: ${widget.roomCode ?? "----"}',
                      style: const TextStyle(color: Colors.grey, fontSize: 16),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'في انتظار بدء السؤال الأول...',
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
                    // ⏱️ شريط العداد التنازلي
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'الوقت المتبقي: $_startTimer ثانية',
                          style: TextStyle(
                            color: _startTimer <= 5 ? Colors.red : Colors.grey,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Icon(
                          Icons.timer,
                          color: _startTimer <= 5
                              ? Colors.red
                              : const Color(0xFFA855F7),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: _maxTimer > 0 ? (_startTimer / _maxTimer) : 0,
                      backgroundColor: const Color(0xFF13111E),
                      color: _startTimer <= 5
                          ? Colors.red
                          : const Color(0xFFA855F7),
                    ),
                    const SizedBox(height: 16),

                    // 1. بطاقة السؤال
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF13111E),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFF3B1E54)),
                      ),
                      child: Text(
                        currentQuestion!['question'] ?? '',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),

                    const SizedBox(height: 24),

                    // 2. قائمة الخيارات
                    Expanded(
                      child: ListView.builder(
                        itemCount:
                            (currentQuestion!['options'] as List? ?? []).length,
                        itemBuilder: (context, index) {
                          final optionText = currentQuestion!['options'][index];

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12.0),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _getButtonColor(index),
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(
                                    color: _getBorderColor(index),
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
    );
  }
}

// 🏆 شاشة لوحة النتائج (Scoreboard)
class ScoreboardScreen extends StatelessWidget {
  final List<dynamic> finalScores;

  const ScoreboardScreen({super.key, required this.finalScores});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF090810),
      appBar: AppBar(
        title: const Text(
          'النتائج النهائية 🏆',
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
                    color: const Color(0xFF13111E),
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: Color(0xFF3B1E54)),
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
                        player['name'] ?? 'لاعب',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      trailing: Text(
                        '${player['score'] ?? 0} نقطة',
                        style: const TextStyle(
                          color: Color(0xFFA855F7),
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
                // العودة إلى القائمة الرئيسية وإغلاق كافة الشاشات
                Navigator.of(context).popUntil((route) => route.isFirst);
              },
              child: const Text(
                'العودة للقائمة الرئيسية',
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
