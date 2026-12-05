import 'dart:async';

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../services/economy_service.dart';
import '../../services/socket_service.dart';
import '../../config/app_theme.dart';

const List<List<int>> _ludoPath = [
  [6, 1],
  [6, 2],
  [6, 3],
  [6, 4],
  [6, 5],
  [5, 6],
  [4, 6],
  [3, 6],
  [2, 6],
  [1, 6],
  [0, 6],
  [0, 7],
  [0, 8],
  [1, 8],
  [2, 8],
  [3, 8],
  [4, 8],
  [5, 8],
  [6, 9],
  [6, 10],
  [6, 11],
  [6, 12],
  [6, 13],
  [6, 14],
  [7, 14],
  [8, 14],
  [8, 13],
  [8, 12],
  [8, 11],
  [8, 10],
  [8, 9],
  [9, 8],
  [10, 8],
  [11, 8],
  [12, 8],
  [13, 8],
  [14, 8],
  [14, 7],
  [14, 6],
  [13, 6],
  [12, 6],
  [11, 6],
  [10, 6],
  [9, 6],
  [8, 5],
  [8, 4],
  [8, 3],
  [8, 2],
  [8, 1],
  [8, 0],
  [7, 0],
  [6, 0],
];
const List<int> _ludoStarts = [0, 13, 26, 39];
const List<List<List<int>>> _ludoHomeColumn = [
  [
    [7, 1],
    [7, 2],
    [7, 3],
    [7, 4],
    [7, 5],
  ],
  [
    [1, 7],
    [2, 7],
    [3, 7],
    [4, 7],
    [5, 7],
  ],
  [
    [7, 13],
    [7, 12],
    [7, 11],
    [7, 10],
    [7, 9],
  ],
  [
    [13, 7],
    [12, 7],
    [11, 7],
    [10, 7],
    [9, 7],
  ],
];
const List<List<List<int>>> _ludoYards = [
  [
    [2, 2],
    [2, 4],
    [4, 2],
    [4, 4],
  ],
  [
    [2, 10],
    [2, 12],
    [4, 10],
    [4, 12],
  ],
  [
    [10, 10],
    [10, 12],
    [12, 10],
    [12, 12],
  ],
  [
    [10, 2],
    [10, 4],
    [12, 2],
    [12, 4],
  ],
];
const List<Color> _ludoColors = [
  KivooTheme.errorAlt,
  KivooTheme.success,
  KivooTheme.goldCoin,
  KivooTheme.blue,
];

/// Deep end of each player colour, for the yard / home-column gradients.
const List<Color> _ludoDeep = [
  KivooTheme.errorDeep,
  KivooTheme.successDeep,
  KivooTheme.goldDark,
  KivooTheme.blueDeep,
];
const Set<int> _ludoSafe = {0, 8, 13, 21, 26, 34, 39, 47};

class LudoGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const LudoGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<LudoGameScreen> createState() => _LudoGameScreenState();
}

class _LudoGameScreenState extends State<LudoGameScreen> {
  Map<String, dynamic>? _state;
  bool _busy = false, _recording = false;
  /// The server already says why a game ended ('last-player' when the other
  /// player left, 'all-home' when someone brought every token home). Show it so
  /// a Ludo result reads like the Chess and Racing ones instead of a bare win.
  String _reasonLabel(String reason) {
    switch (reason) {
      case 'last-player':
        return _tr('خصمك انسحب', 'خصمك انسحب', 'Your opponent resigned');
      case 'all-home':
        return _tr('كل القطع وصلت', 'كل القطع وصلت', 'All tokens home');
      default:
        return '';
    }
  }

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

  @override
  void initState() {
    super.initState();
    SocketService.socket.on('ludoState', _onState);
    SocketService.socket.on('connect', _onConnect);
    _sync();
  }

  void _onConnect(dynamic _) => _sync();
  void _sync() =>
      SocketService.socket.emit('ludoSync', {'roomCode': widget.roomCode});
  void _onState(dynamic d) {
    if (d is! Map || d['roomCode'] != widget.roomCode || !mounted) return;
    setState(() {
      _state = Map<String, dynamic>.from(d);
      _busy = false;
    });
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
    // `daily` and `season` are server-only, and `recent_ludo_results`
    // is not in the safe-fields allowlist). The `recordGameResult`
    // Cloud Function applies them server-side, deduped by this game id,
    // and feeds the daily tasks + season XP in the same call. The outcome
    // itself is still untrusted until the server verifies game outcomes.
    final won = (_state?['result'] as Map?)?['winner'] == _me;
    try {
      await EconomyService.recordGameResult(
        game: 'ludo',
        gameId: id,
        won: won,
      );
    } catch (_) {
      _recording = false;
    }
  }

  @override
  void dispose() {
    final socket = SocketService.maybeSocket;
    socket?.off('ludoState', _onState);
    socket?.off('connect', _onConnect);
    super.dispose();
  }

  Future<void> _leave() async {
    if (_state?['result'] == null) {
      final yes = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(
            _tr('تخرج من اللعبة؟', 'تطلع من اللعبة؟', 'Leave the game?'),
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

  void _roll() {
    if (_busy) return;
    setState(() => _busy = true);
    SocketService.socket.emit('ludoRoll', {'roomCode': widget.roomCode});
  }

  void _move(int token) {
    if (_busy) return;
    setState(() => _busy = true);
    SocketService.socket.emit('ludoMove', {
      'roomCode': widget.roomCode,
      'token': token,
    });
  }

  List<double> _cell(int color, int token, int p, double u) {
    if (p < 0) {
      final y = _ludoYards[color][token];
      return [y[1] * u, y[0] * u];
    }
    if (p <= 50) {
      final c = _ludoPath[(_ludoStarts[color] + p) % 52];
      return [c[1] * u, c[0] * u];
    }
    if (p < 56) {
      final c = _ludoHomeColumn[color][p - 51];
      return [c[1] * u, c[0] * u];
    }
    return [
      7 * u + (token % 2 - 0.5) * u * 0.5,
      7 * u + (token ~/ 2 - 0.5) * u * 0.5,
    ];
  }

  Widget _board(double size) {
    final u = size / 15;
    final players = (_state!['players'] as List).cast<Map>();
    final tokens = Map<String, dynamic>.from(_state!['tokens'] as Map);
    final turn = (_state!['turn'] as num).toInt();
    final legal = ((_state!['legal'] as List?) ?? [])
        .cast<num>()
        .map((e) => e.toInt())
        .toList();
    final myTurn = turn == _me && _state!['result'] == null;
    final kids = <Widget>[
      CustomPaint(size: Size(size, size), painter: _LudoBoardPainter()),
    ];
    for (var s = 0; s < players.length; s++) {
      final color = (players[s]['color'] as num).toInt();
      final list = (tokens['$color'] as List?)?.cast<num>() ?? const <num>[];
      for (var t = 0; t < list.length; t++) {
        final pos = _cell(color, t, list[t].toInt(), u);
        final canMove = myTurn && s == _me && legal.contains(t);
        kids.add(
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            left: pos[0],
            top: pos[1],
            width: u,
            height: u,
            child: GestureDetector(
              onTap: canMove ? () => _move(t) : null,
              child: Container(
                margin: EdgeInsets.all(u * 0.12),
                decoration: BoxDecoration(
                  // BUG 12 FIX: pawns were flat colour discs. A radial
                  // highlight makes them read as glossy tokens, with a
                  // permanent soft shadow so they lift off the board.
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.4),
                    radius: 0.95,
                    colors: [
                      Color.lerp(_ludoColors[color], Colors.white, 0.45)!,
                      _ludoColors[color],
                      _ludoDeep[color],
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: canMove
                        ? KivooTheme.inkOnDark
                        : KivooTheme.inkOnLight54,
                    width: canMove ? 3 : 1.5,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                    if (canMove)
                      const BoxShadow(
                        color: KivooTheme.inkOnDark70,
                        blurRadius: 8,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      }
    }
    // BUG 12 FIX: the board sits in a turn-colour frame glow, so the
    // current player is visible at a glance and the board reads as one
    // premium panel instead of a loose slab.
    final turnColor = _ludoColors[(players[turn]['color'] as num).toInt()];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: turnColor.withValues(alpha: 0.65),
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: turnColor.withValues(alpha: 0.28),
            blurRadius: 18,
            spreadRadius: 1,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: size,
          height: size,
          child: Stack(children: kids),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    final result = st?['result'];
    final players = st == null ? <Map>[] : (st['players'] as List).cast<Map>();
    final turn = st == null ? 0 : (st['turn'] as num).toInt();
    final dice = st == null ? 0 : (st['dice'] as num).toInt();
    final legal = st == null
        ? <int>[]
        : ((st['legal'] as List?) ?? [])
              .cast<num>()
              .map((e) => e.toInt())
              .toList();
    final myTurn = st != null && result == null && turn == _me;
    final title = result is Map
        ? (result['winner'] == _me
              ? _tr('كسبت!', 'فزت!', 'You won!')
              : _tr(
                  'خسرت اللعبة',
                  'خسرت اللعبة',
                  '${players[(result['winner'] as num).toInt()]['name']} won',
                ))
        : st == null
        ? _tr('بنحمّل اللعبة...', 'جاري تحميل اللعبة...', 'Loading game...')
        : myTurn
        ? (dice == 0
              ? _tr(
                  'دورك، ارمي النرد',
                  'دورك، ارمِ النرد',
                  'Your turn, roll the dice',
                )
              : legal.isEmpty
              ? _tr('مفيش حركة', 'لا توجد حركة', 'No move')
              : _tr('اختار حجر', 'اختر حجراً', 'Pick a token'))
        : _tr(
            'دور ${players[turn]['name']}',
            'دور ${players[turn]['name']}',
            "${players[turn]['name']}'s turn",
          );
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
          title: Text(_tr('لودو', 'لودو', 'Ludo')),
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
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      children: [
                        Text(
                          title,
                          style: const TextStyle(
                            color: KivooTheme.inkOnDark,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (result is Map &&
                            (result['reason']?.toString() ?? '').isNotEmpty &&
                            _reasonLabel(
                                  result['reason'].toString(),
                                ).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _reasonLabel(result['reason'].toString()),
                              style: const TextStyle(
                                color: KivooTheme.inkOnDark70,
                                fontSize: 14,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var i = 0; i < players.length; i++)
                        Chip(
                          avatar: CircleAvatar(
                            backgroundColor:
                                _ludoColors[(players[i]['color'] as num)
                                    .toInt()],
                          ),
                          label: Text(
                            '${players[i]['name']}${players[i]['gone'] == true ? ' ✕' : ''}',
                            style: TextStyle(
                              fontWeight: i == turn
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          side: BorderSide(
                            color: i == turn && result == null
                                ? KivooTheme.inkOnDark
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  if (st != null)
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final size =
                              (box.maxWidth < box.maxHeight
                                  ? box.maxWidth
                                  : box.maxHeight) -
                              16;
                          return Center(child: _board(size < 150 ? 150 : size));
                        },
                      ),
                    )
                  else
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(KivooSpacing.md),
                    child: result != null
                        ? FilledButton(
                            onPressed: _leave,
                            child: Text(_tr('خروج', 'خروج', 'Exit')),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _DieFace(value: dice),
                              const SizedBox(width: KivooSpacing.lg),
                              FilledButton.icon(
                                onPressed: myTurn && dice == 0 && !_busy
                                    ? _roll
                                    : null,
                                icon: const Icon(Icons.casino_rounded),
                                label: Text(
                                  _tr('ارمي النرد', 'ارمِ النرد', 'Roll dice'),
                                ),
                              ),
                            ],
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

/// Drawn die face (m28): real pips instead of a bare number in a box.
/// Value 0 means "not rolled yet" and renders an empty die.
class _DieFace extends StatelessWidget {
  const _DieFace({required this.value});

  final int value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        // BUG 12 FIX: the die was a flat white square. A soft gradient,
        // a hairline border and a shadow make it a real die.
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFDDE1EC)],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rSm),
        border: Border.all(color: KivooTheme.inkOnLight26),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: CustomPaint(painter: _DiePipsPainter(value)),
    );
  }
}

class _DiePipsPainter extends CustomPainter {
  _DiePipsPainter(this.value);

  final int value;

  static const Map<int, List<Offset>> _pips = {
    1: [Offset(0.5, 0.5)],
    2: [Offset(0.28, 0.28), Offset(0.72, 0.72)],
    3: [Offset(0.28, 0.28), Offset(0.5, 0.5), Offset(0.72, 0.72)],
    4: [
      Offset(0.28, 0.28),
      Offset(0.72, 0.28),
      Offset(0.28, 0.72),
      Offset(0.72, 0.72),
    ],
    5: [
      Offset(0.28, 0.28),
      Offset(0.72, 0.28),
      Offset(0.5, 0.5),
      Offset(0.28, 0.72),
      Offset(0.72, 0.72),
    ],
    6: [
      Offset(0.28, 0.28),
      Offset(0.28, 0.5),
      Offset(0.28, 0.72),
      Offset(0.72, 0.28),
      Offset(0.72, 0.5),
      Offset(0.72, 0.72),
    ],
  };

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = KivooTheme.inkOnLight87;
    final r = size.shortestSide * 0.09;
    for (final p in _pips[value] ?? const <Offset>[]) {
      canvas.drawCircle(
        Offset(p.dx * size.width, p.dy * size.height),
        r,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DiePipsPainter old) => old.value != value;
}

class _LudoBoardPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 15;
    final boardRect = Offset.zero & size;
    // BUG 12 FIX (2026-12-05): the board was a flat light slab with flat
    // colour fills — "cheap". It is now neon dark glass: a deep gradient
    // slab, gradient yards with token spots, inset rounded track tiles,
    // gradient home columns and a seamed centre. No logic changed — the
    // path, starts, safe cells and home columns are the same data.
    final boardPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [LudoPalette.boardDarkTop, LudoPalette.boardDarkBottom],
      ).createShader(boardRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(boardRect, const Radius.circular(16)),
      boardPaint,
    );
    Rect cell(int r, int c) => Rect.fromLTWH(c * u, r * u, u, u);
    RRect rounded(Rect r, double radius) =>
        RRect.fromRectAndRadius(r, Radius.circular(radius));
    final yardRects = [
      [0, 0],
      [0, 9],
      [9, 9],
      [9, 0],
    ];
    for (var i = 0; i < 4; i++) {
      final r = yardRects[i];
      final yardRect = Rect.fromLTWH(r[1] * u, r[0] * u, 6 * u, 6 * u);
      // Yard: player colour fading into its deep variant.
      final yardPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_ludoColors[i], _ludoDeep[i]],
        ).createShader(yardRect);
      canvas.drawRRect(rounded(yardRect, 12), yardPaint);
      // Dark inset where the tokens sit, so the yard reads as a tray.
      final innerRect = Rect.fromLTWH(
        (r[1] + 1) * u,
        (r[0] + 1) * u,
        4 * u,
        4 * u,
      );
      canvas.drawRRect(
        rounded(innerRect, 10),
        Paint()..color = LudoPalette.yardInner.withValues(alpha: 0.85),
      );
      // Token spots: one soft ring per starting token.
      final spotFill = Paint()
        ..color = Colors.white.withValues(alpha: 0.08);
      final spotRing = Paint()
        ..color = _ludoColors[i].withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5;
      for (final spot in _ludoYards[i]) {
        final centre = Offset((spot[1] + 0.5) * u, (spot[0] + 0.5) * u);
        canvas.drawCircle(centre, u * 0.34, spotFill);
        canvas.drawCircle(centre, u * 0.34, spotRing);
      }
    }
    final line = Paint()
      ..color = LudoPalette.trackLine
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (var i = 0; i < _ludoPath.length; i++) {
      final c = _ludoPath[i];
      final start = _ludoStarts.indexOf(i);
      final tile = cell(c[0], c[1]).deflate(1);
      final tilePaint = Paint()
        ..shader = start >= 0
            ? LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_ludoColors[start], _ludoDeep[start]],
              ).createShader(tile)
            : null
        ..color = start >= 0 ? _ludoColors[start] : LudoPalette.trackDark;
      canvas.drawRRect(rounded(tile, 4), tilePaint);
      canvas.drawRRect(rounded(tile, 4), line);
      if (_ludoSafe.contains(i) && start < 0) {
        final tp = TextPainter(
          text: TextSpan(
            text: '★',
            style: TextStyle(
              fontSize: u * 0.55,
              color: LudoPalette.star.withValues(alpha: 0.9),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(c[1] * u + (u - tp.width) / 2, c[0] * u + (u - tp.height) / 2),
        );
      }
    }
    for (var i = 0; i < 4; i++) {
      for (final c in _ludoHomeColumn[i]) {
        final tile = cell(c[0], c[1]).deflate(1);
        final homePaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [_ludoColors[i], _ludoDeep[i]],
          ).createShader(tile);
        canvas.drawRRect(rounded(tile, 4), homePaint);
        canvas.drawRRect(rounded(tile, 4), line);
      }
    }
    // Centre: one dark plate, four seamed colour triangles, one star.
    final centreRect = Rect.fromLTWH(6 * u, 6 * u, 3 * u, 3 * u);
    canvas.drawRRect(
      rounded(centreRect, 6),
      Paint()..color = LudoPalette.yardInner,
    );
    final centre = Offset(7.5 * u, 7.5 * u);
    for (var i = 0; i < 4; i++) {
      final path = Path()..moveTo(centre.dx, centre.dy);
      final corners = [
        [Offset(6 * u, 6 * u), Offset(6 * u, 9 * u)],
        [Offset(6 * u, 6 * u), Offset(9 * u, 6 * u)],
        [Offset(9 * u, 6 * u), Offset(9 * u, 9 * u)],
        [Offset(6 * u, 9 * u), Offset(9 * u, 9 * u)],
      ][i];
      path.lineTo(corners[0].dx, corners[0].dy);
      path.lineTo(corners[1].dx, corners[1].dy);
      path.close();
      final triPaint = Paint()
        ..shader = LinearGradient(
          // Gradient runs from the outer corner of the triangle to the
          // centre: each corner maps to its Alignment on the centre rect.
          begin: const <Alignment>[
            Alignment.topLeft,
            Alignment.bottomLeft,
            Alignment.topRight,
            Alignment.bottomRight,
          ][i],
          end: Alignment.center,
          colors: [_ludoColors[i], _ludoDeep[i]],
        ).createShader(centreRect);
      canvas.drawPath(path, triPaint);
      canvas.drawPath(
        path,
        Paint()
          ..color = LudoPalette.trackLine.withValues(alpha: 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    final starPainter = TextPainter(
      text: TextSpan(
        text: '★',
        style: TextStyle(
          fontSize: u * 0.7,
          color: LudoPalette.star.withValues(alpha: 0.95),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    starPainter.paint(
      canvas,
      Offset(centre.dx - starPainter.width / 2, centre.dy - starPainter.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
