import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/backgammon_online.dart';
import '../../services/economy_service.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'backgammon_engine.dart';

/// Board geometry shared by the painter and the tap hit-test: 14 columns
/// (6 points, the bar, 6 points, the borne-off tray) and 11 rows tall.
const int _backgammonColumns = 14;
const int _backgammonOffColumn = 13;
const int _backgammonBarColumn = 6;

/// Online Backgammon (2 players), server-authoritative like
/// Domino/Jackaroo/Tarneeb: the client renders [BackgammonServerState]
/// and sends intents only (sync / roll / move / double / double response
/// / leave). The server rolls the dice, validates every move, runs the
/// bar, the bearing off and the doubling cube, and decides the winner.
class BackgammonGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const BackgammonGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<BackgammonGameScreen> createState() => _BackgammonGameScreenState();
}

class _BackgammonGameScreenState extends State<BackgammonGameScreen> {
  BackgammonServerState? _state;
  BackgammonOnline? _online;
  bool _busy = false, _recording = false, _finishedHandled = false;

  /// Selected source point: 0 = the bar, 1..24 = a board point.
  int? _selectedFrom;

  /// Ply of the double offer the accept/decline dialog was last shown
  /// for, so it pops once per offer instead of on every state.
  int _doubleDialogPly = -1;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  String _reasonLabel(String type) {
    switch (type) {
      case 'gammon':
        return _tr(
          'جامون! الخصم مطلعش ولا حجر — نقطتين × المكعب',
          'جامون! الخصم ما طلّع ولا حجر — نقطتان × المكعب',
          'Gammon! The loser bore off nothing — 2x the cube',
        );
      case 'backgammon':
        return _tr(
          'باكجامون! الخصم لسه عنده حجر في البار أو في بيتك — 3 × المكعب',
          'باكجامون! الخصم ما زال لديه حجر في البار أو في بيتك — 3 × المكعب',
          'Backgammon! The loser still has a checker on the bar or in your home — 3x the cube',
        );
      case 'declined-double':
        return _tr(
          'الخصم رفض المضاعفة',
          'الخصم رفض المضاعفة',
          'The opponent declined the double',
        );
      case 'last-player':
        return _tr('الخصم خرج من اللعبة', 'الخصم طلع من اللعبة', 'The opponent left');
      default:
        return _tr('لعبة عادية', 'لعبة عادية', 'Single game');
    }
  }

  /// Server error codes (partyGames.js backgammonErr) in the room's language.
  String _errorLabel(String code) {
    switch (code) {
      case 'not-your-turn':
        return _tr('مش دورك', 'ليس دورك', 'Not your turn');
      case 'illegal-move':
        return _tr('الحركة دي مينفعش', 'هذه الحركة غير صالحة', 'That move is not allowed');
      case 'must-enter-first':
        return _tr(
          'عندك حجر على البار — لازم تدخله الأول',
          'لديك حجر على البار — يجب أن تدخله أولًا',
          'You have a checker on the bar — you must enter it first',
        );
      case 'must-use-higher-die':
        return _tr(
          'لازم تلعب النرد الأعلى الأول',
          'يجب أن تلعب النرد الأعلى أولًا',
          'You must play the higher die first',
        );
      case 'not-rolled':
        return _tr('ارمي النرد الأول', 'ارمِ النرد أولًا', 'Roll the dice first');
      case 'already-rolled':
        return _tr('رميت خلاص', 'رميت بالفعل', 'Already rolled');
      case 'no-double':
        return _tr(
          'مينفعش تضاعف دلوقتي',
          'لا يمكنك المضاعفة الآن',
          'You cannot double right now',
        );
      case 'double-pending':
        return _tr(
          'في مضاعفة مستنية رد',
          'هناك مضاعفة بانتظار الرد',
          'A double is waiting for an answer',
        );
      case 'no-double-pending':
        return _tr('مفيش مضاعفة مستنية', 'لا توجد مضاعفة معلّقة', 'No double is pending');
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

  String _playerName(int seat) {
    final st = _state;
    if (st == null || seat < 0 || seat >= st.players.length) return '';
    return st.players[seat].name;
  }

  bool get _myTurn {
    final st = _state;
    return st != null && !st.isFinished && st.turn == _me && _me >= 0;
  }

  /// My legal moves right now (empty unless it is my turn after rolling).
  List<BackgammonMove> get _myLegalMoves {
    final st = _state;
    if (st == null || !_myTurn || !st.hasRolled || st.doublePending >= 0) {
      return const <BackgammonMove>[];
    }
    return st.legalMovesFor(_me);
  }

  /// Destinations (0 = bear off) for the selected source point.
  Set<int> get _destinations {
    final from = _selectedFrom;
    if (from == null) return const <int>{};
    return _myLegalMoves
        .where((m) => m.fromPoint == from)
        .map((m) => m.toPoint)
        .toSet();
  }

  @override
  void initState() {
    super.initState();
    _online = BackgammonOnline(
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

  void _onState(BackgammonServerState state) {
    if (state.roomCode != widget.roomCode || !mounted) return;
    setState(() {
      _state = state;
      _busy = false;
      _selectedFrom = null;
    });
    if (state.isFinished && !_finishedHandled) {
      _finishedHandled = true;
      final won = state.winnerSeat == _me;
      SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
      _record();
      return;
    }
    // The opponent doubled: ask me once per offer.
    if (state.doublePending >= 0 &&
        state.doublePending != _me &&
        _me >= 0 &&
        state.ply != _doubleDialogPly) {
      _doubleDialogPly = state.ply;
      _showDoubleDialog(state);
    }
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
        game: 'backgammon',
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
              'الخروج هيحسب انسحاب، والخصم هيكسب بنقط المكعب الحالية.',
              'الخروج يُحسب انسحابًا، والخصم يكسب بنقاط المكعب الحالية.',
              'Leaving counts as quitting, and the opponent wins at the current cube value.',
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
    if (_busy || !_myTurn) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.roll();
  }

  void _double() {
    if (_busy || !_myTurn) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.double();
  }

  Future<void> _showDoubleDialog(BackgammonServerState st) async {
    final offered = st.cubeValue * 2;
    final accept = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (c) => AlertDialog(
        title: Text(
          _tr('خصمك عاوز يضاعف!', 'خصمك يريد المضاعفة!', 'Your opponent wants to double!'),
        ),
        content: Text(
          _tr(
            'المكعب هيبقى ×$offered. لو قبلت، اللعبة تكمل والمكعب يبقى معاك. لو رفضت، تخسر بنقط المكعب الحالية (×${st.cubeValue}).',
            'المكعب سيصبح ×$offered. إذا قبلت تستمر اللعبة ويصبح المكعب معك. إذا رفضت تخسر بنقاط المكعب الحالية (×${st.cubeValue}).',
            'The cube goes to ×$offered. If you accept, the game goes on and the cube is yours. If you decline, you lose at the current cube value (×${st.cubeValue}).',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(_tr('ارفض', 'ارفض', 'Decline')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(_tr('اقبل', 'اقبل', 'Accept')),
          ),
        ],
      ),
    );
    if (accept == null || !mounted) return;
    SoundManager.playClick();
    _online?.doubleResponse(accept);
  }

  void _sendMove(BackgammonMove move) {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.move(from: move.fromWire, to: move.toWire);
  }

  /// Board point (1..24) at column [col] and row [isTop], or -1 for the
  /// bar / off-tray columns.
  int _pointAt(int col, bool isTop) {
    if (col < 0 || col > 12 || col == _backgammonBarColumn) return -1;
    if (col < _backgammonBarColumn) {
      return isTop ? 13 + col : 12 - col;
    }
    final c = col - _backgammonBarColumn - 1;
    return isTop ? 19 + c : 6 - c;
  }

  void _onBoardTap(Offset local, Size size) {
    final st = _state;
    if (st == null || st.isFinished || !_myTurn || !st.hasRolled) return;
    if (st.doublePending >= 0) return;
    final colW = size.width / _backgammonColumns;
    final col = (local.dx / colW).floor();
    if (col < 0 || col >= _backgammonColumns) return;
    SoundManager.playClick();
    // Borne-off tray: a selected checker bears off here.
    if (col == _backgammonOffColumn) {
      final from = _selectedFrom;
      if (from != null && _destinations.contains(0)) {
        final move = _myLegalMoves.firstWhere(
          (m) => m.fromPoint == from && m.toPoint == 0,
        );
        _sendMove(move);
      }
      return;
    }
    // The bar: select one of my bar checkers.
    if (col == _backgammonBarColumn) {
      setState(() {
        _selectedFrom = st.board.bar[_me] > 0 &&
                _myLegalMoves.any((m) => m.isBarEntry)
            ? 0
            : null;
      });
      return;
    }
    final point = _pointAt(col, local.dy < size.height / 2);
    if (point < 0) return;
    final selected = _selectedFrom;
    if (selected != null && _destinations.contains(point)) {
      final move = _myLegalMoves.firstWhere(
        (m) => m.fromPoint == selected && m.toPoint == point,
      );
      _sendMove(move);
      return;
    }
    // Otherwise select one of my checkers on this point, if it can move.
    setState(() {
      _selectedFrom =
          st.board.owner[point - 1] == _me &&
                  _myLegalMoves.any((m) => m.fromPoint == point)
              ? point
              : null;
    });
  }

  String _statusText() {
    final st = _state;
    if (st == null) return '';
    if (st.isFinished) {
      final w = st.winnerSeat;
      return _tr(
        '${_playerName(w ?? -1)} كسب! ${_reasonLabel(st.resultType)} — ${st.resultPoints} نقطة',
        '${_playerName(w ?? -1)} كسب! ${_reasonLabel(st.resultType)} — ${st.resultPoints} نقطة',
        '${_playerName(w ?? -1)} won! ${_reasonLabel(st.resultType)} — ${st.resultPoints} points',
      );
    }
    final lastType = (st.lastEvent['type'] ?? '').toString();
    if (lastType == 'no-move') {
      return _tr(
        'مفيش حركة ممكنة — الدور هيعدي',
        'لا توجد حركة ممكنة — سيمرّ الدور',
        'No move is possible — the turn passes',
      );
    }
    if (st.doublePending >= 0) {
      if (st.doublePending == _me) {
        return _tr(
          'مستني الخصم يرد على المضاعفة',
          'بانتظار رد الخصم على المضاعفة',
          'Waiting for the opponent to answer the double',
        );
      }
      return _tr(
        'خصمك عاوز يضاعف — اقبل ولا ارفض؟',
        'خصمك يريد المضاعفة — تقبل أم ترفض؟',
        'Your opponent wants to double — accept or decline?',
      );
    }
    if (lastType == 'opening-roll') {
      final starter = (st.lastEvent['seat'] as num?)?.toInt() ?? 0;
      final rolls = st.lastEvent['rolls'];
      final r = rolls is List && rolls.length == 2
          ? '${rolls[0]} - ${rolls[1]}'
          : '';
      return _tr(
        'القرعة: ${_playerName(starter)} يبدأ ($r)',
        'القرعة: ${_playerName(starter)} يبدأ ($r)',
        'Opening roll: ${_playerName(starter)} starts ($r)',
      );
    }
    if (st.turn == _me) {
      if (!st.hasRolled) {
        return _tr(
          'دورك — ارمي النرد أو ضاعف الأول',
          'دورك — ارمِ النرد أو ضاعف أولًا',
          'Your turn — roll the dice, or double first',
        );
      }
      if (st.board.bar[_me] > 0) {
        return _tr(
          'عندك حجر على البار — لازم تدخله الأول',
          'لديك حجر على البار — يجب أن تدخله أولًا',
          'You have a checker on the bar — enter it first',
        );
      }
      if (st.remaining.isEmpty) {
        return _tr('خلصت حركاتك', 'انتهت حركاتك', 'Your moves are done');
      }
      return _tr(
        'دورك — اختار حجر والعب (باقي ${st.remaining.length})',
        'دورك — اختر حجرًا والعب (المتبقي ${st.remaining.length})',
        'Your turn — pick a checker and play (${st.remaining.length} left)',
      );
    }
    return _tr(
      'دور ${_playerName(st.turn)}',
      'دور ${_playerName(st.turn)}',
      '${_playerName(st.turn)}\'s turn',
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final textColor = KivooTheme.ink(dark);
    final mutedColor = textColor.withValues(alpha: 0.65);
    final st = _state;

    return Scaffold(
      backgroundColor: KivooTheme.backgroundFor(dark),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tr('طاولة', 'طاولة', 'Backgammon'),
          style: KivooTheme.titleSmallStyle.copyWith(color: textColor),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.exit_to_app_rounded),
            tooltip: _tr('خروج', 'خروج', 'Leave'),
            onPressed: _leave,
          ),
        ],
      ),
      body: st == null
          ? Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: KivooSpacing.md),
                  Text(
                    _tr(
                      'مستني حالة اللعبة…',
                      'بانتظار حالة اللعبة…',
                      'Waiting for the game state…',
                    ),
                    style: TextStyle(color: mutedColor),
                  ),
                ],
              ),
            )
          : Column(
              children: [
                _buildPlayersRow(st, textColor, mutedColor),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: KivooSpacing.md,
                    vertical: KivooSpacing.sm,
                  ),
                  child: Text(
                    _statusText(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: mutedColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final w = box.maxWidth - 16;
                      final h = box.maxHeight - 8;
                      var width = w;
                      var height = width * 11 / _backgammonColumns;
                      if (height > h) {
                        height = h;
                        width = height * _backgammonColumns / 11;
                      }
                      if (width < 150) width = 150;
                      if (height < 100) height = 100;
                      final size = Size(width, height);
                      return Center(
                        child: GestureDetector(
                          onTapDown: (d) => _onBoardTap(d.localPosition, size),
                          child: CustomPaint(
                            size: size,
                            painter: _BackgammonBoardPainter(
                              state: st,
                              mySeat: _me,
                              selectedFrom: _selectedFrom,
                              destinations: _destinations,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                _buildDiceRow(st, textColor, mutedColor),
                const SizedBox(height: KivooSpacing.sm),
              ],
            ),
    );
  }

  Widget _buildPlayersRow(
    BackgammonServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    Widget seatCard(int seat) {
      final isMe = seat == _me;
      final isTurn = st.turn == seat && !st.isFinished;
      final isCubeOwner = st.cubeOwner == seat;
      final name = _playerName(seat);
      final barCount = st.board.bar.length > seat ? st.board.bar[seat] : 0;
      final offCount = st.board.off.length > seat ? st.board.off[seat] : 0;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KivooSpacing.md,
            vertical: KivooSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: (seat == 0 ? Colors.white : Colors.black)
                .withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isTurn
                  ? KivooTheme.goldCoin
                  : Colors.white.withValues(alpha: 0.12),
              width: isTurn ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    center: const Alignment(-0.35, -0.35),
                    radius: 0.9,
                    colors: seat == 0
                        ? const [Colors.white, Color(0xFFB9C0CE)]
                        : const [Color(0xFF5A5A66), Color(0xFF0A0A12)],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.35),
                  ),
                ),
              ),
              const SizedBox(width: KivooSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${isMe ? '👤 ' : ''}$name${isTurn ? ' • ${_tr('دوره', 'دوره', 'to play')}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w900,
                        fontSize: 13,
                      ),
                    ),
                    Text(
                      _tr(
                        'بار: $barCount • طالع: $offCount/15',
                        'بار: $barCount • طالع: $offCount/15',
                        'Bar: $barCount • Off: $offCount/15',
                      ),
                      style: TextStyle(color: mutedColor, fontSize: 11),
                    ),
                  ],
                ),
              ),
              if (isCubeOwner)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                    ),
                  ),
                  child: Text(
                    '×${st.cubeValue}',
                    style: const TextStyle(
                      color: KivooTheme.goldCoin,
                      fontWeight: FontWeight.w900,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Row(
        children: [
          seatCard(0),
          const SizedBox(width: KivooSpacing.sm),
          seatCard(1),
        ],
      ),
    );
  }

  Widget _buildDiceRow(
    BackgammonServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    final finished = st.isFinished;
    final canRoll =
        _myTurn && !st.hasRolled && st.doublePending < 0 && !_busy;
    final canDouble =
        _myTurn &&
        !st.hasRolled &&
        st.doublePending < 0 &&
        st.cubeValue < backgammonMaxCube &&
        st.cubeOwner != _me &&
        !_busy;
    // Dice still to play; when none are left, show the rolled pair dimmed.
    final shown = st.remaining.isNotEmpty ? st.remaining : st.dice;
    final dimmed = st.remaining.isEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(
                opacity: dimmed ? 0.35 : 1.0,
                child: Row(
                  children: shown
                      .where((d) => d > 0)
                      .map(
                        (d) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3),
                          child: _DieFace(value: d, size: 44),
                        ),
                      )
                      .toList(),
                ),
              ),
              if (shown.where((d) => d > 0).isEmpty)
                Row(
                  children: const [
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: _DieFace(value: 0, size: 44),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 3),
                      child: _DieFace(value: 0, size: 44),
                    ),
                  ],
                ),
              const SizedBox(width: KivooSpacing.md),
              FilledButton.icon(
                onPressed: canRoll ? _roll : null,
                icon: const Icon(Icons.casino_rounded),
                label: Text(_tr('ارمي النرد', 'ارمِ النرد', 'Roll dice')),
              ),
              const SizedBox(width: KivooSpacing.sm),
              OutlinedButton(
                onPressed: canDouble ? _double : null,
                child: Text(
                  _tr(
                    'ضاعف ×${st.cubeValue * 2}',
                    'ضاعف ×${st.cubeValue * 2}',
                    'Double ×${st.cubeValue * 2}',
                  ),
                ),
              ),
            ],
          ),
          if (finished) ...[
            const SizedBox(height: KivooSpacing.md),
            Container(
              padding: const EdgeInsets.all(KivooSpacing.md),
              decoration: BoxDecoration(
                color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                ),
              ),
              child: Column(
                children: [
                  Text(
                    _tr(
                      '${_playerName(st.winnerSeat ?? -1)} كسب ${st.resultPoints} نقطة',
                      '${_playerName(st.winnerSeat ?? -1)} كسب ${st.resultPoints} نقطة',
                      '${_playerName(st.winnerSeat ?? -1)} won ${st.resultPoints} points',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 16,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _reasonLabel(st.resultType),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: mutedColor),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  FilledButton(
                    onPressed: _leave,
                    child: Text(_tr('خروج', 'خروج', 'Exit')),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Drawn die face (same idea as Ludo's _DieFace): real pips instead of a
/// bare number in a box. Value 0 means "not rolled yet" and renders an
/// empty die.
class _DieFace extends StatelessWidget {
  const _DieFace({required this.value, this.size = 56});

  final int value;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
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

/// The board: 24 point triangles (top row 13..24 left to right, bottom
/// row 12..1 left to right), the bar in the middle column and the
/// borne-off tray in the right column. Seat 0 (White) moves 24 -> 1,
/// seat 1 (Black) moves 1 -> 24.
class _BackgammonBoardPainter extends CustomPainter {
  _BackgammonBoardPainter({
    required this.state,
    required this.mySeat,
    required this.selectedFrom,
    required this.destinations,
  });

  final BackgammonServerState state;
  final int mySeat;
  final int? selectedFrom;

  /// Destination points for the selected source (0 = bear off).
  final Set<int> destinations;

  static const Color _pointLight = Color(0xFFE8D3A1);
  static const Color _pointDark = Color(0xFF7C5CD6);
  static const Color _barColor = Color(0xFF17122B);
  static const Color _trayColor = Color(0xFF1D1836);

  /// Board point (1..24) at column [col] and row [isTop].
  int _pointAt(int col, bool isTop) {
    if (col < _backgammonBarColumn) {
      return isTop ? 13 + col : 12 - col;
    }
    final c = col - _backgammonBarColumn - 1;
    return isTop ? 19 + c : 6 - c;
  }

  double _checkerRadius(Size size) {
    final colW = size.width / _backgammonColumns;
    final halfH = size.height / 2;
    final r = colW * 0.44;
    final r2 = (halfH - 14) / 10;
    final v = r < r2 ? r : r2;
    return v < 6 ? 6 : v;
  }

  void _drawChecker(Canvas canvas, Offset center, double r, int seat) {
    final rect = Rect.fromCircle(center: center, radius: r);
    final paint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.95,
        colors: seat == 0
            ? const [Colors.white, Color(0xFFB9C0CE)]
            : const [Color(0xFF5A5A66), Color(0xFF0A0A12)],
      ).createShader(rect);
    canvas.drawCircle(center, r, paint);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
    // Gloss dot.
    canvas.drawCircle(
      center + Offset(-r * 0.3, -r * 0.3),
      r * 0.18,
      Paint()..color = Colors.white.withValues(alpha: 0.5),
    );
  }

  void _drawCountBadge(Canvas canvas, Offset center, double r, int count) {
    final tp = TextPainter(
      text: TextSpan(
        text: '$count',
        style: TextStyle(
          color: Colors.white,
          fontSize: r * 0.85,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // Dark disc behind the number so it reads on a white checker.
    canvas.drawCircle(
      center,
      r * 0.62,
      Paint()..color = Colors.black.withValues(alpha: 0.65),
    );
    tp.paint(
      canvas,
      center - Offset(tp.width / 2, tp.height / 2),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final boardRect = Offset.zero & size;
    final boardPaint = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF12102A), Color(0xFF0B0720)],
      ).createShader(boardRect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(boardRect, const Radius.circular(16)),
      boardPaint,
    );

    final colW = size.width / _backgammonColumns;
    final halfH = size.height / 2;
    final triH = halfH * 0.86;
    final r = _checkerRadius(size);

    Rect colRect(int col) => Rect.fromLTWH(col * colW, 0, colW, size.height);

    // Point triangles.
    for (var col = 0; col < 12; col++) {
      final c = col < _backgammonBarColumn ? col : col + 1;
      final x0 = c * colW;
      final isLight = col.isEven;
      final paint = Paint()
        ..color = (isLight ? _pointLight : _pointDark).withValues(
          alpha: 0.9,
        );
      // Top triangle (apex down).
      canvas.drawPath(
        Path()
          ..moveTo(x0, 0)
          ..lineTo(x0 + colW, 0)
          ..lineTo(x0 + colW / 2, triH)
          ..close(),
        paint,
      );
      // Bottom triangle (apex up).
      canvas.drawPath(
        Path()
          ..moveTo(x0, size.height)
          ..lineTo(x0 + colW, size.height)
          ..lineTo(x0 + colW / 2, size.height - triH)
          ..close(),
        paint,
      );
    }

    // Bar strip.
    canvas.drawRect(
      colRect(_backgammonBarColumn),
      Paint()..color = _barColor,
    );
    canvas.drawLine(
      Offset(_backgammonBarColumn * colW, 0),
      Offset(_backgammonBarColumn * colW, size.height),
      Paint()..color = Colors.white.withValues(alpha: 0.12),
    );
    canvas.drawLine(
      Offset((_backgammonBarColumn + 1) * colW, 0),
      Offset((_backgammonBarColumn + 1) * colW, size.height),
      Paint()..color = Colors.white.withValues(alpha: 0.12),
    );
    // Off tray strip.
    canvas.drawRect(
      colRect(_backgammonOffColumn),
      Paint()..color = _trayColor,
    );
    canvas.drawLine(
      Offset(_backgammonOffColumn * colW, 0),
      Offset(_backgammonOffColumn * colW, size.height),
      Paint()..color = Colors.white.withValues(alpha: 0.12),
    );
    // Middle divider.
    canvas.drawLine(
      Offset(0, halfH),
      Offset(size.width, halfH),
      Paint()..color = Colors.white.withValues(alpha: 0.10),
    );

    // Point numbers at the outer edges.
    for (var col = 0; col < 12; col++) {
      final c = col < _backgammonBarColumn ? col : col + 1;
      final cx = (c + 0.5) * colW;
      for (final isTop in [true, false]) {
        final point = _pointAt(col, isTop);
        final tp = TextPainter(
          text: TextSpan(
            text: '$point',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(
          canvas,
          Offset(
            cx - tp.width / 2,
            isTop ? 2 : size.height - tp.height - 2,
          ),
        );
      }
    }

    final board = state.board;

    // Checkers on the points, stacked from the outer edge inward.
    for (var col = 0; col < 12; col++) {
      final c = col < _backgammonBarColumn ? col : col + 1;
      final cx = (c + 0.5) * colW;
      for (final isTop in [true, false]) {
        final point = _pointAt(col, isTop);
        final owner = board.owner[point - 1];
        final count = board.count[point - 1];
        if (owner < 0 || count == 0) continue;
        final shown = count > 5 ? 5 : count;
        for (var k = 0; k < shown; k++) {
          final cy = isTop
              ? (k + 0.5) * 2 * r + 10
              : size.height - (k + 0.5) * 2 * r - 10;
          _drawChecker(canvas, Offset(cx, cy), r, owner);
        }
        if (count > 5) {
          final cy = isTop ? (4 + 0.5) * 2 * r + 10 : size.height - (4 + 0.5) * 2 * r - 10;
          _drawCountBadge(canvas, Offset(cx, cy), r, count);
        }
        // Selection ring on the top checker of the selected point.
        if (selectedFrom == point) {
          final cy = isTop
              ? (shown - 1 + 0.5) * 2 * r + 10
              : size.height - (shown - 1 + 0.5) * 2 * r - 10;
          canvas.drawCircle(
            Offset(cx, cy),
            r + 2.5,
            Paint()
              ..color = KivooTheme.goldCoin
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5,
          );
        }
        // Destination ring on the top checker of a highlighted point.
        if (destinations.contains(point)) {
          final cy = isTop
              ? (shown - 1 + 0.5) * 2 * r + 10
              : size.height - (shown - 1 + 0.5) * 2 * r - 10;
          canvas.drawCircle(
            Offset(cx, cy),
            r + 2.5,
            Paint()
              ..color = KivooTheme.goldCoin.withValues(alpha: 0.9)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2,
          );
        }
      }
    }

    // Empty-point destinations: a gold dot at the triangle tip.
    for (var col = 0; col < 12; col++) {
      final c = col < _backgammonBarColumn ? col : col + 1;
      final cx = (c + 0.5) * colW;
      for (final isTop in [true, false]) {
        final point = _pointAt(col, isTop);
        if (!destinations.contains(point)) continue;
        if (board.owner[point - 1] >= 0 && board.count[point - 1] > 0) {
          continue;
        }
        final cy = isTop ? triH - 10 : size.height - triH + 10;
        canvas.drawCircle(
          Offset(cx, cy),
          6,
          Paint()..color = KivooTheme.goldCoin,
        );
        canvas.drawCircle(
          Offset(cx, cy),
          9,
          Paint()
            ..color = KivooTheme.goldCoin.withValues(alpha: 0.4)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
    }

    // Bar checkers, stacked toward the middle.
    final barCx = (_backgammonBarColumn + 0.5) * colW;
    for (var seat = 0; seat < 2; seat++) {
      final n = board.bar[seat];
      if (n == 0) continue;
      final shown = n > 5 ? 5 : n;
      for (var k = 0; k < shown; k++) {
        final cy = seat == 1
            ? halfH - (k + 0.5) * 2 * r - 4
            : halfH + (k + 0.5) * 2 * r + 4;
        _drawChecker(canvas, Offset(barCx, cy), r, seat);
      }
      if (n > 5) {
        final cy = seat == 1
            ? halfH - (4 + 0.5) * 2 * r - 4
            : halfH + (4 + 0.5) * 2 * r + 4;
        _drawCountBadge(canvas, Offset(barCx, cy), r, n);
      }
      if (selectedFrom == 0 && seat == mySeat) {
        final cy = halfH + (shown - 1 + 0.5) * 2 * r + 4;
        canvas.drawCircle(
          Offset(barCx, cy),
          r + 2.5,
          Paint()
            ..color = KivooTheme.goldCoin
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.5,
        );
      }
    }

    // Borne-off tray: seat 1 on top, seat 0 at the bottom.
    final offCx = (_backgammonOffColumn + 0.5) * colW;
    for (var seat = 0; seat < 2; seat++) {
      final n = board.off[seat];
      if (n == 0) continue;
      final shown = n > 5 ? 5 : n;
      for (var k = 0; k < shown; k++) {
        final cy = seat == 1
            ? (k + 0.5) * 2 * r + 10
            : size.height - (k + 0.5) * 2 * r - 10;
        _drawChecker(canvas, Offset(offCx, cy), r * 0.9, seat);
      }
      if (n > 5) {
        final cy = seat == 1
            ? (4 + 0.5) * 2 * r + 10
            : size.height - (4 + 0.5) * 2 * r - 10;
        _drawCountBadge(canvas, Offset(offCx, cy), r * 0.9, n);
      }
    }
    // Bear-off destination highlight on the tray.
    if (destinations.contains(0)) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          colRect(_backgammonOffColumn),
          const Radius.circular(8),
        ),
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.25)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }

    // Last move destination, from the server event.
    final last = state.lastEvent;
    if (last['type'] == 'move') {
      final to = last['to'];
      if (to is num) {
        final point = to.toInt();
        if (point >= 1 && point <= 24) {
          final isTop = point >= 13;
          final col = _columnOf(point, isTop);
          final c = col < _backgammonBarColumn ? col : col + 1;
          final cx = (c + 0.5) * colW;
          final count = board.count[point - 1];
          if (count > 0) {
            final shown = count > 5 ? 5 : count;
            final cy = isTop
                ? (shown - 1 + 0.5) * 2 * r + 10
                : size.height - (shown - 1 + 0.5) * 2 * r - 10;
            canvas.drawCircle(
              Offset(cx, cy),
              r + 5,
              Paint()
                ..color = Colors.white.withValues(alpha: 0.5)
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1.5,
            );
          }
        }
      }
    }
  }

  /// Point-column index (0..11, bar column skipped) for a point number.
  int _columnOf(int point, bool isTop) {
    if (isTop) {
      return point <= 18 ? point - 13 : point - 19 + 6;
    }
    return point >= 7 ? 12 - point : 6 - point + 6;
  }

  @override
  bool shouldRepaint(_BackgammonBoardPainter old) =>
      old.state != state ||
      old.mySeat != mySeat ||
      old.selectedFrom != selectedFrom ||
      old.destinations != destinations;
}
