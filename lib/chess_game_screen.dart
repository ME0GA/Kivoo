import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'socket_service.dart';
import 'weplay.dart';
import 'app_theme.dart';

class ChessGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const ChessGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<ChessGameScreen> createState() => _ChessGameScreenState();
}

class _ChessGameScreenState extends State<ChessGameScreen> {
  Map<String, dynamic>? _state;
  String? _selected;
  bool _sending = false, _recording = false;
  Timer? _resultWatchdog;
  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;
  String _reasonLabel(String reason) {
    switch (reason) {
      case 'resign':
        return _tr('انسحاب', 'انسحاب', 'Resigned');
      case 'checkmate':
        return _tr('كش مات', 'كش مات', 'Checkmate');
      case 'timeout':
        return _tr('انتهى الوقت', 'انتهى الوقت', 'Time out');
      case 'stalemate':
        return _tr('تعادل', 'تعادل', 'Stalemate');
      default:
        return reason;
    }
  }

  /// Cburnett piece art (Wikimedia Commons, GFDL/BSD licensed) bundled in
  /// assets/chess/ — replaces the Unicode glyphs, whose coverage varies by
  /// device font (m28). `l` = light/white, `d` = dark/black.
  static const Map<String, String> _pieces = {
    'wk': 'assets/chess/Chess_klt45.png',
    'wq': 'assets/chess/Chess_qlt45.png',
    'wr': 'assets/chess/Chess_rlt45.png',
    'wb': 'assets/chess/Chess_blt45.png',
    'wn': 'assets/chess/Chess_nlt45.png',
    'wp': 'assets/chess/Chess_plt45.png',
    'bk': 'assets/chess/Chess_kdt45.png',
    'bq': 'assets/chess/Chess_qdt45.png',
    'br': 'assets/chess/Chess_rdt45.png',
    'bb': 'assets/chess/Chess_bdt45.png',
    'bn': 'assets/chess/Chess_ndt45.png',
    'bp': 'assets/chess/Chess_pdt45.png',
  };
  String get _me {
    final p = _state?['players'];
    if (p is! Map) return '';
    final uid = FirebaseAuth.instance.currentUser?.uid;
    for (final c in ['w', 'b']) {
      final v = p[c];
      if (v is Map &&
          (v['id'] == SocketService.socket.id ||
              (uid != null && v['uid'] == uid)))
        return c;
    }
    return '';
  }

  @override
  void initState() {
    super.initState();
    SocketService.socket.on('chessState', _onState);
    SocketService.socket.on('connect', _onConnect);
    _sync();
  }

  void _onConnect(dynamic _) => _sync();
  void _sync() =>
      SocketService.socket.emit('chessSync', {'roomCode': widget.roomCode});
  void _onState(dynamic d) {
    if (d is! Map || d['roomCode'] != widget.roomCode || !mounted) return;
    setState(() {
      _state = Map<String, dynamic>.from(d);
      _selected = null;
      _sending = false;
    });
    if (d['result'] != null) {
      _record();
      // Safety net: a stray route can leave a barrier that swallows taps, so if
      // the result screen is still up after this long, force a route reset.
      _resultWatchdog ??= Timer(const Duration(seconds: 25), () {
        if (!mounted) return;
        _goHome();
      });
    }
  }

  Future<void> _record() async {
    if (_recording || _me.isEmpty) return;
    _recording = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final id = _state?['gameId']?.toString() ?? '';
    if (id.isEmpty) return;
        // KIVOO_SECFIX (S1/S7): `won` is client-declared — it comes from the
    // room state this client received, and the points/wins/XP written below
    // are untrusted until the server verifies game outcomes. This write is
    // already the strongest client-side shape (one runTransaction, deduped
    // per game id via recent_*_results), so nothing about the flow changes
    // here; the server-side fix is out of scope for this worker.
final won = (_state?['result'] as Map?)?['winner'] == _me;
    try {
      final ref = FirebaseFirestore.instance.collection('users').doc(uid);
      await FirebaseFirestore.instance.runTransaction<bool>((tx) async {
        final d = (await tx.get(ref)).data() ?? {};
        final ids = List<String>.from(d['recent_chess_results'] as List? ?? []);
        if (ids.contains(id)) return false;
        ids.add(id);
        if (ids.length > 30) ids.removeRange(0, ids.length - 30);
        tx.set(ref, {
          'recent_chess_results': ids,
          'stats': {
            'games': FieldValue.increment(1),
            'points': FieldValue.increment(won ? 10 : 1),
            if (won) 'wins': FieldValue.increment(1),
            'updated_at': FieldValue.serverTimestamp(),
          },
        }, SetOptions(merge: true));
        WePlayService.recordInTransaction(tx, ref, d, won ? 'win' : 'play');
        return true;
      });
    } catch (_) {
      _recording = false;
    }
  }

  @override
  void dispose() {
    final socket = SocketService.maybeSocket;
    socket?.off('chessState', _onState);
    socket?.off('connect', _onConnect);
    super.dispose();
  }

  dynamic _piece(String sq) {
    final b = _state?['board'];
    if (b is! List) return null;
    return b[8 - int.parse(sq[1])][sq.codeUnitAt(0) - 97];
  }

  List<String> _legal(String sq) {
    final m = _state?['legal'];
    return m is Map && m[sq] is List ? List<String>.from(m[sq]) : [];
  }

  Future<void> _tap(String sq) async {
    if (_state == null ||
        _state!['result'] != null ||
        _state!['turn'] != _me ||
        _sending)
      return;
    if (_selected != null && _legal(_selected!).contains(sq)) {
      final from = _selected!;
      String promotion = 'q';
      final p = _piece(from);
      if (p is Map &&
          p['type'] == 'p' &&
          (sq.endsWith('1') || sq.endsWith('8'))) {
        final choice = await showDialog<String>(
          context: context,
          builder: (c) => SimpleDialog(
            title: Text(_tr('اختار الترقية', 'اختر الترقية', 'Promote pawn')),
            children: ['q', 'r', 'b', 'n']
                .map(
                  (v) => SimpleDialogOption(
                    onPressed: () => Navigator.pop(c, v),
                    child: Image.asset(
                      _pieces['$_me$v']!,
                      width: 44,
                      height: 44,
                      fit: BoxFit.contain,
                    ),
                  ),
                )
                .toList(),
          ),
        );
        if (!mounted || choice == null) return;
        promotion = choice;
      }
      setState(() => _sending = true);
      SocketService.socket.emit('chessMove', {
        'roomCode': widget.roomCode,
        'from': from,
        'to': sq,
        'promotion': promotion,
        'ply': _state!['ply'],
      });
      return;
    }
    final p = _piece(sq);
    setState(() => _selected = p is Map && p['color'] == _me ? sq : null);
  }

  Future<void> _leave() async {
    if (_state?['result'] == null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _tr('تخرج من الماتش؟', 'تطلع من المباراة؟', 'Leave the match?'),
          ),
          content: Text(
            _tr(
              'الخروج هيحسب انسحاب.',
              'الخروج يُحسب انسحاب.',
              'Leaving counts as resignation.',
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
      // Resigning has to land on the result screen. Ask the server to finish
      // the game and stay on the board so the result state arrives and the
      // loss is recorded; popping straight away skipped both. If no result
      // comes back, fall through to the old exit so nobody is stuck.
      SocketService.socket.emit('chessResign', {'roomCode': widget.roomCode});
      Timer(const Duration(seconds: 6), () {
        if (!mounted || _state?['result'] != null) return;
        SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
        _goHome();
      });
      return;
    }
    SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
    _goHome();
  }

  /// Leaving has to land on the app root whichever navigator the game was
  /// pushed on: popping the nearest one is a no-op when the game route is its
  /// first route, which is what left players stuck on the result screen.
  void _goHome() {
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final result = _state?['result'];
    final black = _me == 'b';
    final title = result is Map
        ? (result['winner'] == ''
              ? _tr('تعادل', 'تعادل', 'Draw')
              : result['winner'] == _me
              ? _tr('كسبت!', 'فزت!', 'You won!')
              : _tr('خسرت الماتش', 'خسرت المباراة', 'You lost'))
        : _state == null
        ? _tr('بنحمّل الرقعة...', 'جاري تحميل الرقعة...', 'Loading board...')
        : _state!['turn'] == _me
        ? _tr('دورك', 'دورك', 'Your turn')
        : _tr('دور صاحبك', 'دور خصمك', 'Opponent\'s turn');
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
          title: Text(_tr('شطرنج', 'شطرنج', 'Chess')),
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
                    padding: const EdgeInsets.all(KivooSpacing.md),
                    child: Text(
                      title,
                      style: const TextStyle(
                        color: KivooTheme.inkOnDark,
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (_state?['check'] == true && result == null)
                    Text(
                      _tr('كش!', 'كش!', 'Check!'),
                      style: const TextStyle(
                        color: KivooTheme.warningMaterial,
                        fontSize: 18,
                      ),
                    ),
                  if (result is Map)
                    Text(
                      _reasonLabel('${result['reason']}'),
                      style: const TextStyle(color: KivooTheme.inkOnDark70),
                    ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, c) {
                        final size =
                            (c.maxHeight < c.maxWidth
                                    ? c.maxHeight
                                    : c.maxWidth)
                                .clamp(0.0, 560.0);
                        return Center(
                          child: SizedBox(
                            width: size,
                            height: size,
                            child: Directionality(
                              textDirection: TextDirection.ltr,
                              child: GridView.builder(
                                physics: const NeverScrollableScrollPhysics(),
                                padding: EdgeInsets.zero,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 8,
                                    ),
                                itemCount: 64,
                                itemBuilder: (c, i) {
                                  final row = i ~/ 8, col = i % 8;
                                  final file = black ? 7 - col : col,
                                      rank = black ? row + 1 : 8 - row;
                                  final sq =
                                      '${String.fromCharCode(97 + file)}$rank';
                                  final p = _state == null ? null : _piece(sq);
                                  final selected = _selected == sq;
                                  final legal =
                                      _selected != null &&
                                      _legal(_selected!).contains(sq);
                                  return GestureDetector(
                                    onTap: () => _tap(sq),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? KivooTheme.violetSoft
                                            : (file + rank) % 2 == 0
                                            ? ChessPalette.lightSquare
                                            : ChessPalette.darkSquare,
                                        border:
                                            _state?['lastMove'] is Map &&
                                                ((_state!['lastMove']
                                                            as Map)['from'] ==
                                                        sq ||
                                                    (_state!['lastMove']
                                                            as Map)['to'] ==
                                                        sq)
                                            ? Border.all(
                                                color: KivooTheme.amberMaterial,
                                                width: 2,
                                              )
                                            : null,
                                      ),
                                      child: Stack(
                                        children: [
                                          if (row == 7 || col == 0)
                                            Positioned(
                                              left: 2,
                                              top: 1,
                                              child: Text(
                                                row == 7 ? sq : sq[1],
                                                style: const TextStyle(
                                                  fontSize: 9,
                                                  color:
                                                      KivooTheme.inkOnLight54,
                                                ),
                                              ),
                                            ),
                                          Center(
                                            child: p is Map
                                                ? Padding(
                                                    padding:
                                                        const EdgeInsets.all(
                                                          KivooSpacing.xs,
                                                        ),
                                                    child: Image.asset(
                                                      _pieces['${p['color']}${p['type']}'] ??
                                                          '',
                                                      fit: BoxFit.contain,
                                                      errorBuilder:
                                                          (
                                                            context,
                                                            error,
                                                            stack,
                                                          ) => const SizedBox(),
                                                    ),
                                                  )
                                                : legal
                                                ? Container(
                                                    width: 14,
                                                    height: 14,
                                                    decoration:
                                                        const BoxDecoration(
                                                          color: KivooTheme
                                                              .inkOnLight26,
                                                          shape:
                                                              BoxShape.circle,
                                                        ),
                                                  )
                                                : const SizedBox(),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(KivooSpacing.md),
                    child: Text(
                      _tr(
                        'إنت ${black ? 'الأسود' : 'الأبيض'} • دوس على القطعة وبعدين المربع',
                        'أنت ${black ? 'الأسود' : 'الأبيض'} • اختر القطعة ثم المربع',
                        'You are ${black ? 'Black' : 'White'} • Select a piece, then a square',
                      ),
                      style: const TextStyle(color: KivooTheme.inkOnDark70),
                    ),
                  ),
                  if (result != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: FilledButton(
                        onPressed: _leave,
                        child: Text(_tr('الرئيسية', 'الرئيسية', 'Home')),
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
