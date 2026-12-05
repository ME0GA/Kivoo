import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../services/economy_service.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../config/app_theme.dart';

const List<Color> _raceColors = [
  KivooTheme.errorAlt,
  KivooTheme.success,
  KivooTheme.goldCoin,
  KivooTheme.blue,
];

class RacingGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const RacingGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<RacingGameScreen> createState() => _RacingGameScreenState();
}

class _RacingGameScreenState extends State<RacingGameScreen> {
  Map<String, dynamic>? _state;
  DateTime _stateAt = DateTime.now();
  Timer? _ticker;
  // KIVOO_SPEED (K8): the countdown clock. The 200ms ticker writes here
  // instead of calling setState on the whole screen, so only the number
  // (and the TAP button's enabled state) rebuilds, 5x/s.
  final ValueNotifier<int> _countdownMs = ValueNotifier<int>(0);
  bool _recording = false;
  // KIVOO_SECFIX (S7): last accepted race tap, for the client-side throttle
  // in [_tap]. A modified client spamming taps still needs the server to
  // enforce its own rate limit.
  DateTime? _lastRaceTapAt;
  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  int get _me {
    final p = _state?['players'];
    if (p is! List) return -1;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    for (var i = 0; i < p.length; i++) {
      final v = p[i];
      if (v is Map &&
          (v['id'] == SocketService.socket.id ||
              (uid != null && v['uid'] == uid))) {
        return i;
      }
    }
    return -1;
  }

  int get _startsInMs {
    final s = _state;
    if (s == null) return 0;
    final left =
        (s['startsInMs'] as num).toInt() -
        DateTime.now().difference(_stateAt).inMilliseconds;
    return left < 0 ? 0 : left;
  }

  @override
  void initState() {
    super.initState();
    // BUG 16 FIX (2026-12-05): entering any game stops the music — see
    // chess_game_screen.dart. Racing is entered from the placeholder
    // screen, which never stopped it.
    SoundManager.stopMusic();
    SocketService.socket.on('raceState', _onState);
    SocketService.socket.on('connect', _onConnect);
    _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted) return;
      final st = _state;
      if (st == null || st['result'] != null) return;
      // Only the countdown number moves — see [_countdownMs]. The
      // ValueNotifier skips the notify when the value did not change.
      _countdownMs.value = _startsInMs;
    });
    _sync();
  }

  void _onConnect(dynamic _) => _sync();
  void _sync() =>
      SocketService.socket.emit('raceSync', {'roomCode': widget.roomCode});
  void _onState(dynamic d) {
    if (d is! Map || d['roomCode'] != widget.roomCode || !mounted) return;
    setState(() {
      _state = Map<String, dynamic>.from(d);
      _stateAt = DateTime.now();
    });
    _countdownMs.value = _startsInMs;
    if (d['result'] != null) _record();
  }

  Future<void> _record() async {
    if (_recording || _me < 0) return;
    _recording = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final id = _state?['gameId']?.toString() ?? '';
    if (id.isEmpty) return;
    // KIVOO_SECFIX (S1/S7): `won` is client-declared — it comes from the
    // room state this client received. The points/wins/XP below used to be
    // written by a client transaction (denied by the rules now: `stats`,
    // `daily` and `season` are server-only, and `recent_racing_results`
    // is not in the safe-fields allowlist). The `recordGameResult`
    // Cloud Function applies them server-side, deduped by this game id,
    // and feeds the daily tasks + season XP in the same call. The outcome
    // itself is still untrusted until the server verifies game outcomes.
    final won = (_state?['result'] as Map?)?['winner'] == _me;
    try {
      await EconomyService.recordGameResult(
        game: 'racing',
        gameId: id,
        won: won,
      );
    } catch (_) {
      _recording = false;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _countdownMs.dispose();
    SocketService.socket.off('raceState', _onState);
    SocketService.socket.off('connect', _onConnect);
    super.dispose();
  }

  Future<void> _leave() async {
    if (_state?['result'] == null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _tr('تخرج من السباق؟', 'تطلع من السباق؟', 'Leave the race?'),
          ),
          content: Text(
            _tr(
              'الخروج هيحسب انسحاب.',
              'الخروج يُحسب انسحاب.',
              'Leaving counts as quitting.',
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
    SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  void _tap() {
    if (_state == null || _state!['result'] != null || _startsInMs > 0) return;
    // KIVOO_SECFIX (S7): client-side tap throttle — at most one raceTap per
    // 80ms; excess taps are dropped. A human cannot tap faster usefully, so
    // gameplay is unchanged.
    final now = DateTime.now();
    final lastTap = _lastRaceTapAt;
    if (lastTap != null &&
        now.difference(lastTap) < const Duration(milliseconds: 80)) {
      return;
    }
    _lastRaceTapAt = now;
    SocketService.socket.emit('raceTap', {'roomCode': widget.roomCode});
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    final result = st?['result'];
    final players = st == null ? <Map>[] : (st['players'] as List).cast<Map>();
    final length = st == null ? 80 : (st['length'] as num).toInt();
    final wait = _startsInMs;
    // KIVOO_SPEED (K8): the countdown number is null here — it renders
    // live through [_countdownMs] below instead of rebuilding the screen.
    final String? staticTitle = result is Map
        ? (result['winner'] == _me
              ? _tr('كسبت السباق!', 'فزت بالسباق!', 'You won the race!')
              : _tr(
                  'خسرت السباق',
                  'خسرت السباق',
                  '${players[(result['winner'] as num).toInt()]['name']} won',
                ))
        : st == null
        ? _tr('بنحمّل السباق...', 'جاري تحميل السباق...', 'Loading race...')
        : wait > 0
        ? null
        : _tr('دوس بسرعة!', 'اضغط بسرعة!', 'Tap fast!');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) _leave();
      },
      child: Scaffold(
        backgroundColor: KivooTheme.boardBg,
        appBar: AppBar(
          backgroundColor: KivooTheme.boardAppBar,
          foregroundColor: KivooTheme.inkOnDark,
          leading: IconButton(
            onPressed: _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(_tr('سباق', 'سباق', 'Racing')),
          actions: [
            Padding(
              padding: const EdgeInsets.all(KivooSpacing.lg),
              child: Text(widget.roomCode),
            ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: staticTitle != null
                        ? Text(
                            staticTitle,
                            style: const TextStyle(
                              color: KivooTheme.inkOnDark,
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        : ValueListenableBuilder<int>(
                            valueListenable: _countdownMs,
                            builder: (context, ms, _) => Text(
                              ms > 0
                                  ? '${(ms / 1000).ceil()}'
                                  : _tr(
                                      'دوس بسرعة!',
                                      'اضغط بسرعة!',
                                      'Tap fast!',
                                    ),
                              style: const TextStyle(
                                color: KivooTheme.inkOnDark,
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                  ),
                  for (var i = 0; i < players.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${players[i]['name']}${i == _me ? ' (${_tr('أنت', 'أنت', 'you')})' : ''}${players[i]['gone'] == true ? ' ✕' : ''}',
                            style: const TextStyle(
                              color: KivooTheme.inkOnDark70,
                            ),
                          ),
                          const SizedBox(height: KivooSpacing.xs),
                          LayoutBuilder(
                            builder: (context, box) {
                              final p = (players[i]['progress'] as num).toInt();
                              final x = (box.maxWidth - 28) * p / length;
                              return SizedBox(
                                height: 30,
                                child: Stack(
                                  children: [
                                    Positioned(
                                      left: 0,
                                      right: 0,
                                      top: 13,
                                      child: Container(
                                        height: 4,
                                        color: KivooTheme.inkOnDark24,
                                      ),
                                    ),
                                    AnimatedPositioned(
                                      duration: const Duration(
                                        milliseconds: 90,
                                      ),
                                      left: x,
                                      child: Icon(
                                        Icons.directions_car_rounded,
                                        size: 28,
                                        color: _raceColors[i % 4],
                                      ),
                                    ),
                                    Positioned(
                                      right: 0,
                                      top: 3,
                                      child: Image.asset(
                                        'assets/images/checkered_flag.png',
                                        width: 24,
                                        height: 24,
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  const Spacer(),
                  Padding(
                    padding: const EdgeInsets.all(KivooSpacing.lg),
                    child: result != null
                        ? FilledButton(
                            onPressed: _leave,
                            child: Text(_tr('خروج', 'خروج', 'Exit')),
                          )
                        : SizedBox(
                            width: double.infinity,
                            height: 120,
                            child: ValueListenableBuilder<int>(
                              valueListenable: _countdownMs,
                              builder: (context, ms, _) => FilledButton(
                                onPressed: ms == 0 && st != null ? _tap : null,
                                style: FilledButton.styleFrom(
                                  backgroundColor: KivooTheme.glassViolet,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      KivooTheme.rXl,
                                    ),
                                  ),
                                ),
                                child: Text(
                                  _tr('دوس', 'اضغط', 'TAP'),
                                  style: const TextStyle(
                                    fontSize: 34,
                                    fontWeight: FontWeight.bold,
                                  ),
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
