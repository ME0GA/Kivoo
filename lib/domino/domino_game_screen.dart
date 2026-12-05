import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../config/app_theme.dart';
import '../../services/domino_online.dart';
import '../../services/economy_service.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'domino_engine.dart';

const List<Color> _dominoColors = [
  KivooTheme.errorAlt,
  KivooTheme.success,
  KivooTheme.goldCoin,
  KivooTheme.blue,
];

/// Online block Dominoes (double-six, 2-4 players), server-authoritative
/// like Ludo: the client renders [DominoServerState] and sends intents only
/// (sync / play / pass / leave). The server deals, validates, auto-plays
/// the opening tile and decides the winner.
class DominoGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const DominoGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<DominoGameScreen> createState() => _DominoGameScreenState();
}

class _DominoGameScreenState extends State<DominoGameScreen> {
  DominoServerState? _state;
  DominoOnline? _online;
  bool _busy = false, _recording = false;
  final ScrollController _boardScroll = ScrollController();

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  String _reasonLabel(String reason) {
    switch (reason) {
      case 'empty-hand':
        return _tr('خلّص إيده الأول', 'خلّص يده الأول', 'Emptied their hand');
      case 'blocked':
        return _tr(
          'اتقفلت، أقل نقط كسب',
          'تقفلت، أقل نقاط فاز',
          'Blocked — fewest pips wins',
        );
      case 'last-player':
        return _tr('خصمك انسحب', 'خصمك انسحب', 'Your opponent resigned');
      default:
        return '';
    }
  }

  /// Server error codes (partyGames.js dominoErr) in the room's language.
  String _errorLabel(String code) {
    switch (code) {
      case 'not-your-turn':
        return _tr('مش دورك', 'ليس دورك', 'Not your turn');
      case 'pass-with-move':
        return _tr(
          'عندك بلاطة تنفع، مينفعش تعدّي',
          'لديك بلاطة صالحة، لا يمكنك التمرير',
          'You have a playable tile — you cannot pass',
        );
      case 'illegal-tile':
        return _tr('البلاطة دي متنفعش هنا', 'هذه البلاطة لا تناسب', 'That tile does not fit');
      default:
        return code.isEmpty
            ? _tr('حصلت مشكلة', 'حدثت مشكلة', 'Something went wrong')
            : code;
    }
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
  }

  int get _me {
    final players = _state?.players;
    if (players == null) return -1;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    for (var i = 0; i < players.length; i++) {
      if (players[i].id == SocketService.socket.id ||
          (uid != null && players[i].uid == uid)) {
        return i;
      }
    }
    return -1;
  }

  @override
  void initState() {
    super.initState();
    _online = DominoOnline(
      roomCode: widget.roomCode,
      socket: SocketService.socket,
    );
    _online!.onState = _onState;
    _online!.onError = (message) {
      if (!mounted) return;
      setState(() => _busy = false);
      _toast(_errorLabel(message));
    };
    _online!.attach();
    SocketService.socket.on('connect', _onConnect);
    _online!.sync();
  }

  void _onConnect(dynamic _) => _online?.sync();

  void _onState(DominoServerState state) {
    if (state.roomCode != widget.roomCode || !mounted) return;
    setState(() {
      _state = state;
      _busy = false;
    });
    // New tiles land on the right end: keep the fresh end in view.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_boardScroll.hasClients) {
        _boardScroll.animateTo(
          _boardScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
    if (state.isFinished) _record();
  }

  Future<void> _record() async {
    if (_recording || _me < 0) return;
    _recording = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final id = _state?.gameId ?? '';
    if (id.isEmpty) return;
    final won = _state?.winnerSeat == _me;
    try {
      await EconomyService.recordGameResult(
        game: 'domino',
        gameId: id,
        won: won,
      );
    } catch (_) {
      _recording = false;
    }
  }

  @override
  void dispose() {
    _online?.detach();
    SocketService.maybeSocket?.off('connect', _onConnect);
    _boardScroll.dispose();
    super.dispose();
  }

  Future<void> _leave() async {
    if (_state?.isFinished != true) {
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

  void _play(DominoTile tile, String end) {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.play(tile, end);
  }

  void _pass() {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.pass();
  }

  Future<void> _onTileTap(DominoTile tile) async {
    final st = _state;
    if (st == null || st.isFinished) return;
    if (st.turn != _me) {
      _toast(_tr('استنى دورك', 'انتظر دورك', 'Wait for your turn'));
      return;
    }
    SoundManager.playClick();
    final ends = dominoFittingEnds(tile, st.left, st.right);
    if (ends.isEmpty) {
      _toast(
        _tr(
          'البلاطة دي متنفعش على الطرفين',
          'هذه البلاطة لا تناسب أي طرف',
          'That tile fits neither end',
        ),
      );
      return;
    }
    if (ends.length == 1) {
      _play(tile, ends.first);
      return;
    }
    final chosen = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_tr('تحطها فين؟', 'تضعها أين؟', 'Play it where?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, 'left'),
            child: Text(
              _tr(
                'الشمال (${st.left})',
                'اليسار (${st.left})',
                'Left (${st.left})',
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, 'right'),
            child: Text(
              _tr(
                'اليمين (${st.right})',
                'اليمين (${st.right})',
                'Right (${st.right})',
              ),
            ),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) _play(tile, chosen);
  }

  String _eventText() {
    final st = _state;
    if (st == null) return '';
    final event = st.lastEvent;
    if (event.isEmpty) return '';
    final seat = (event['seat'] as num?)?.toInt() ?? -1;
    final name = seat >= 0 && seat < st.players.length
        ? st.players[seat].name
        : '';
    switch (event['type']?.toString()) {
      case 'start':
        final tile = event['tile'];
        return _tr(
          'البداية: $tile',
          'البداية: $tile',
          'Opening tile: $tile',
        );
      case 'play':
        return _tr(
          '$name لعب ${event['tile']}',
          '$name لعب ${event['tile']}',
          '$name played ${event['tile']}',
        );
      case 'pass':
        return _tr('$name عدّى', '$name مرّر', '$name passed');
      case 'left':
        return _tr('$name خرج', '$name خرج', '$name left');
      default:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = _state;
    final result = st?.result ?? const <String, dynamic>{};
    final players = st?.players ?? const <DominoPlayerState>[];
    final turn = st?.turn ?? 0;
    final myTurn = st != null && !st.isFinished && turn == _me;
    final myHand = st?.myHand ?? const <DominoTile>[];
    final legal = st?.legal ?? const <int>[];
    final boardTiles = st?.boardTiles ?? const <List<int>>[];
    final title = result.isNotEmpty
        ? (st!.winnerSeat == _me
              ? _tr('كسبت!', 'فزت!', 'You won!')
              : _tr(
                  'خسرت اللعبة',
                  'خسرت اللعبة',
                  '${players[st.winnerSeat ?? 0].name} won',
                ))
        : st == null
        ? _tr('بنحمّل اللعبة...', 'جاري تحميل اللعبة...', 'Loading game...')
        : myTurn
        ? (legal.isEmpty
              ? _tr('مفيش بلاطة تنفع، عدّي', 'لا توجد بلاطة، مرّر', 'No tile fits — pass')
              : _tr('دورك، اختار بلاطة', 'دورك، اختر بلاطة', 'Your turn, pick a tile'))
        : _tr(
            'دور ${players[turn].name}',
            'دور ${players[turn].name}',
            "${players[turn].name}'s turn",
          );
    final eventText = _eventText();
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
          title: Text(_tr('دومينو', 'دومينو', 'Domino')),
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
                        if (result.isNotEmpty &&
                            _reasonLabel(st!.reason).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _reasonLabel(st.reason),
                              style: const TextStyle(
                                color: KivooTheme.inkOnDark70,
                                fontSize: 14,
                              ),
                            ),
                          )
                        else if (eventText.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              eventText,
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
                            backgroundColor: _dominoColors[players[i].color % 4],
                          ),
                          label: Text(
                            '${players[i].name} • ${players[i].tiles}${players[i].gone ? ' ✕' : ''}',
                            style: TextStyle(
                              fontWeight: i == turn
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                          side: BorderSide(
                            color: i == turn && !st!.isFinished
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
                      child: Container(
                        margin: const EdgeInsets.symmetric(horizontal: 12),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: KivooTheme.inkOnDark.withValues(alpha: 0.06),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: _dominoColors[players[turn].color % 4]
                                .withValues(alpha: 0.65),
                            width: 2,
                          ),
                        ),
                        child: boardTiles.isEmpty
                            ? Center(
                                child: Text(
                                  _tr(
                                    'لسه مفيش بلاطات',
                                    'لا توجد بلاطات بعد',
                                    'No tiles yet',
                                  ),
                                  style: const TextStyle(
                                    color: KivooTheme.inkOnDark70,
                                  ),
                                ),
                              )
                            : SingleChildScrollView(
                                controller: _boardScroll,
                                scrollDirection: Axis.horizontal,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  children: [
                                    for (final pair in boardTiles)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 2,
                                        ),
                                        child: _DominoTileWidget(
                                          tile: DominoTile(pair[0], pair[1]),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                      ),
                    )
                  else
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(KivooSpacing.md),
                    child: result.isNotEmpty
                        ? FilledButton(
                            onPressed: _leave,
                            child: Text(_tr('خروج', 'خروج', 'Exit')),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // My hand: playable tiles glow on my turn.
                              SizedBox(
                                height: 96,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      for (var i = 0; i < myHand.length; i++)
                                        Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 3,
                                          ),
                                          child: GestureDetector(
                                            onTap: () =>
                                                _onTileTap(myHand[i]),
                                            child: _DominoTileWidget(
                                              tile: myHand[i],
                                              highlight:
                                                  myTurn &&
                                                  legal.contains(i),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: KivooSpacing.sm),
                              FilledButton.icon(
                                onPressed:
                                    myTurn && legal.isEmpty && !_busy
                                    ? _pass
                                    : null,
                                icon: const Icon(Icons.skip_next_rounded),
                                label: Text(
                                  _tr('عدّي', 'مرّر', 'Pass'),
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

/// One domino tile: a rounded ivory rect split in two halves with real
/// pips. Doubles are placed crosswise (wide instead of tall), visual only —
/// the server decides placement.
class _DominoTileWidget extends StatelessWidget {
  const _DominoTileWidget({required this.tile, this.highlight = false});

  final DominoTile tile;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final isDouble = tile.isDouble;
    final width = isDouble ? 88.0 : 44.0;
    final height = isDouble ? 44.0 : 88.0;
    // Seam between the two halves.
    final divider = Container(
      width: isDouble ? 1.5 : double.infinity,
      height: isDouble ? double.infinity : 1.5,
      color: KivooTheme.inkOnLight26,
    );
    final halves = <Widget>[
      Expanded(child: _DominoHalfPips(value: tile.a)),
      divider,
      Expanded(child: _DominoHalfPips(value: tile.b)),
    ];
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFDDE1EC)],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rSm),
        border: Border.all(
          color: highlight
              ? KivooTheme.goldCoin
              : KivooTheme.inkOnLight26,
          width: highlight ? 3 : 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: highlight ? 10 : 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: isDouble
          ? Row(children: halves)
          : Column(children: halves),
    );
  }
}

class _DominoHalfPips extends StatelessWidget {
  const _DominoHalfPips({required this.value});

  final int value;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _DominoPipsPainter(value));
  }
}

class _DominoPipsPainter extends CustomPainter {
  _DominoPipsPainter(this.value);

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
  bool shouldRepaint(_DominoPipsPainter old) => old.value != value;
}
