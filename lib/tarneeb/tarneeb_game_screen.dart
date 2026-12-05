import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../config/app_theme.dart';
import '../../services/economy_service.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../services/tarneeb_online.dart';
import '../../widgets/app_banner.dart';
import 'tarneeb_engine.dart';

const List<Color> _tarneebSeatColors = [
  KivooTheme.errorAlt,
  KivooTheme.blue,
  KivooTheme.goldCoin,
  KivooTheme.success,
];

const List<Color> _tarneebTeamColors = [
  KivooTheme.violet,
  KivooTheme.cyan,
];

/// Online Tarneeb (4 players, 2 teams), server-authoritative like
/// Domino/Jackaroo: the client renders [TarneebServerState] and sends
/// intents only (sync / bid / trump / play / leave). The server deals,
/// runs the bidding, validates every card and decides the winning team.
class TarneebGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const TarneebGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<TarneebGameScreen> createState() => _TarneebGameScreenState();
}

class _TarneebGameScreenState extends State<TarneebGameScreen> {
  TarneebServerState? _state;
  TarneebOnline? _online;
  bool _busy = false, _recording = false, _finishedHandled = false;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  String _reasonLabel(String reason) {
    switch (reason) {
      case 'target-41':
        return _tr(
          'أول فريق يوصّل ٤١ نقطة',
          'أول فريق يوصل ٤١ نقطة',
          'First team to 41 points',
        );
      case 'last-player':
        return _tr(
          'الفريق التاني انسحب',
          'الفريق الآخر انسحب',
          'The other team left',
        );
      default:
        return '';
    }
  }

  /// Server error codes (partyGames.js tarneebErr) in the room's language.
  String _errorLabel(String code) {
    switch (code) {
      case 'not-your-turn':
        return _tr('مش دورك', 'ليس دورك', 'Not your turn');
      case 'illegal-bid':
        return _tr(
          'المزايدة دي مينفعش — لازم أعلى من الحالية ومن ٧ لـ ١٣',
          'هذه المزايدة غير صالحة — يجب أن تكون أعلى من الحالية ومن ٧ إلى ١٣',
          'That bid is not allowed — it must beat the current bid, 7 to 13',
        );
      case 'must-follow-suit':
        return _tr(
          'لازم تلعب من نفس اللون اللي اتلعب',
          'يجب أن تلعب من نفس اللون الذي لُعب',
          'You must follow the led suit',
        );
      case 'illegal-trump':
        return _tr('الطرنيب ده مينفعش', 'هذا الطرنيب غير صالح', 'That trump is not allowed');
      case 'illegal-card':
        return _tr('الكارت ده مينفعش هنا', 'هذه البطاقة لا تناسب', 'That card cannot be played');
      default:
        return code.isEmpty
            ? _tr('حصلت مشكلة', 'حدثت مشكلة', 'Something went wrong')
            : code;
    }
  }

  String _suitName(String suit) {
    switch (suit) {
      case 'spades':
        return _tr('سبيت ♠', 'سبيد ♠', 'Spades ♠');
      case 'hearts':
        return _tr('هارت ♥', 'هارت ♥', 'Hearts ♥');
      case 'diamonds':
        return _tr('كارو ♦', 'دايموند ♦', 'Diamonds ♦');
      case 'clubs':
        return _tr('تريفل ♣', 'كلوب ♣', 'Clubs ♣');
      default:
        return '—';
    }
  }

  String _suitSymbol(String suit) {
    switch (suit) {
      case 'spades':
        return '♠';
      case 'hearts':
        return '♥';
      case 'diamonds':
        return '♦';
      case 'clubs':
        return '♣';
      default:
        return '';
    }
  }

  bool _suitIsRed(String suit) => suit == 'hearts' || suit == 'diamonds';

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

  int get _myTeam {
    final me = _me;
    if (me < 0 || _state == null) return -1;
    return _state!.players[me].team;
  }

  /// My hand, sorted by suit for display. Legal indices are computed on
  /// this same order, so they line up with the cards on screen.
  List<TarneebCard> get _myHand {
    final st = _state;
    if (st == null) return const <TarneebCard>[];
    return tarneebSortHand(st.myHand);
  }

  /// Indices into [_myHand] I may play right now (empty unless it is my
  /// turn in the playing phase). The server re-validates every play.
  List<int> get _legalIndices {
    final st = _state;
    if (st == null || st.phase != 'playing' || st.turn != _me) {
      return const <int>[];
    }
    return tarneebLegalIndices(_myHand, st.ledSuit);
  }

  String _playerName(int seat) {
    final st = _state;
    if (st == null || seat < 0 || seat >= st.players.length) return '';
    return st.players[seat].name;
  }

  @override
  void initState() {
    super.initState();
    _online = TarneebOnline(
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

  void _onState(TarneebServerState state) {
    if (state.roomCode != widget.roomCode || !mounted) return;
    setState(() {
      _state = state;
      _busy = false;
    });
    if (state.isFinished && !_finishedHandled) {
      _finishedHandled = true;
      final won = state.winnerTeam != null && state.winnerTeam == _myTeam;
      SoundManager.playSound(won ? 'correct.mp3' : 'wrong.mp3');
      _record();
    }
  }

  Future<void> _record() async {
    if (_recording || _me < 0) return;
    _recording = true;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final id = _state?.gameId ?? '';
    if (id.isEmpty) return;
    final won = _state?.winnerTeam == _myTeam;
    try {
      await EconomyService.recordGameResult(
        game: 'tarneeb',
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
              'الخروج هيحسب انسحاب لفريقك، والفريق التاني هياخد نقط اليد.',
              'الخروج يُحسب انسحابًا لفريقك، والفريق الآخر يأخذ نقاط اليد.',
              'Leaving counts as quitting for your team, and the other team takes the hand points.',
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

  void _bid(int bid) {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.bid(bid: bid);
  }

  void _pass() {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.bid(pass: true);
  }

  void _pickTrump(String suit) {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.trump(suit);
  }

  void _playCard(TarneebCard card) {
    final st = _state;
    if (st == null || st.isFinished || _busy) return;
    if (st.phase != 'playing' || st.turn != _me) {
      _toast(_tr('استنى دورك', 'انتظر دورك', 'Wait for your turn'));
      return;
    }
    final index = _myHand.indexOf(card);
    if (index < 0 || !_legalIndices.contains(index)) {
      _toast(
        _tr(
          'الكارت ده مينفعش دلوقتي — لازم تلعب من نفس اللون',
          'هذه البطاقة لا تناسب الآن — يجب أن تلعب من نفس اللون',
          'That card cannot be played right now — you must follow suit',
        ),
      );
      return;
    }
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.play(card.id);
  }

  String _statusText() {
    final st = _state;
    if (st == null) return '';
    switch (st.phase) {
      case 'bidding':
        if ((st.lastEvent['type'] ?? '') == 'redeal') {
          return _tr(
            'محدش زايد — إعادة توزيع الورق',
            'لم يزايد أحد — إعادة توزيع الورق',
            'Nobody bid — redealing',
          );
        }
        if (st.currentBidder >= 0) {
          return _tr(
            'المزايدة: ${st.currentBid} — ${_playerName(st.currentBidder)}',
            'المزايدة: ${st.currentBid} — ${_playerName(st.currentBidder)}',
            'Bid: ${st.currentBid} — ${_playerName(st.currentBidder)}',
          );
        }
        return _tr(
          'المزايدة شغالة — دور ${_playerName(st.turn)}',
          'المزايدة جارية — دور ${_playerName(st.turn)}',
          'Bidding — ${_playerName(st.turn)}\'s turn',
        );
      case 'trump-pick':
        return _tr(
          '${_playerName(st.currentBidder)} بيختار الطرنيب (${st.currentBid})',
          '${_playerName(st.currentBidder)} يختار الطرنيب (${st.currentBid})',
          '${_playerName(st.currentBidder)} picks the trump (${st.currentBid})',
        );
      case 'playing':
        if (st.currentTrick.isEmpty) {
          return _tr(
            'دور ${_playerName(st.turn)} يلعب',
            'دور ${_playerName(st.turn)} يلعب',
            '${_playerName(st.turn)} to play',
          );
        }
        return _tr(
          'اللّمة شغالة — دور ${_playerName(st.turn)}',
          'الجولة جارية — دور ${_playerName(st.turn)}',
          'Trick in progress — ${_playerName(st.turn)}\'s turn',
        );
      case 'hand-over':
        final hr = st.handResult;
        final team = (hr['scoredTeam'] as num?)?.toInt() ?? 0;
        final points = (hr['points'] as num?)?.toInt() ?? 0;
        return _tr(
          'فريق ${team + 1} خد $points نقطة — اليد الجاية بتبدأ خلال ${st.nextHandInMs ~/ 1000} ثواني',
          'فريق ${team + 1} أخذ $points نقطة — اليد التالية تبدأ خلال ${st.nextHandInMs ~/ 1000} ثوانٍ',
          'Team ${team + 1} scored $points points — next hand in ${st.nextHandInMs ~/ 1000}s',
        );
      case 'match-over':
        final team = st.winnerTeam ?? 0;
        return _tr(
          'فريق ${team + 1} كسب الماتش! ${_reasonLabel(st.reason)}',
          'فريق ${team + 1} كسب المباراة! ${_reasonLabel(st.reason)}',
          'Team ${team + 1} won the match! ${_reasonLabel(st.reason)}',
        );
      default:
        return '';
    }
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
          _tr('ترنيب', 'ترنيب', 'Tarneeb'),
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
                _buildScoreHeader(st, textColor, mutedColor),
                const SizedBox(height: KivooSpacing.sm),
                _buildPlayersRow(st, textColor, mutedColor),
                const SizedBox(height: KivooSpacing.sm),
                Expanded(child: _buildTrickTable(st, textColor, mutedColor)),
                const SizedBox(height: KivooSpacing.sm),
                _buildActionPanel(st, textColor, mutedColor),
                const SizedBox(height: KivooSpacing.sm),
                _buildHand(st),
                const SizedBox(height: KivooSpacing.sm),
              ],
            ),
    );
  }

  Widget _buildScoreHeader(
    TarneebServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    final teamNames = <int, String>{};
    for (var team = 0; team < 2; team++) {
      final seats = team == 0 ? [0, 2] : [1, 3];
      teamNames[team] = seats
          .where((s) => s < st.players.length)
          .map((s) => st.players[s].name)
          .join(' + ');
    }
    final tricks0 = st.tricksTaken.isNotEmpty ? st.tricksTaken[0] : 0;
    final tricks1 = st.tricksTaken.length > 1 ? st.tricksTaken[1] : 0;
    final score0 = st.scores.isNotEmpty ? st.scores[0] : 0;
    final score1 = st.scores.length > 1 ? st.scores[1] : 0;

    Widget teamCard(int team, int score, int tricks) {
      final isMine = _myTeam == team;
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: KivooSpacing.md,
            vertical: KivooSpacing.sm,
          ),
          decoration: BoxDecoration(
            color: _tarneebTeamColors[team].withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isMine
                  ? _tarneebTeamColors[team]
                  : _tarneebTeamColors[team].withValues(alpha: 0.35),
              width: isMine ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                _tr('فريق ${team + 1}', 'فريق ${team + 1}', 'Team ${team + 1}'),
                style: TextStyle(
                  color: _tarneebTeamColors[team],
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                ),
              ),
              Text(
                '$score',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 26,
                ),
              ),
              Text(
                teamNames[team] ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: mutedColor, fontSize: 11),
              ),
              Text(
                _tr(
                  'لمّات اليد: $tricks',
                  'لمّات اليد: $tricks',
                  'Hand tricks: $tricks',
                ),
                style: TextStyle(color: mutedColor, fontSize: 11),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Column(
        children: [
          Row(
            children: [
              teamCard(0, score0, tricks0),
              const SizedBox(width: KivooSpacing.sm),
              Column(
                children: [
                  Text(
                    _tr('الهدف', 'الهدف', 'Target'),
                    style: TextStyle(color: mutedColor, fontSize: 11),
                  ),
                  Text(
                    '$tarneebMatchTarget',
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: KivooSpacing.sm),
              teamCard(1, score1, tricks1),
            ],
          ),
          const SizedBox(height: KivooSpacing.sm),
          Wrap(
            spacing: KivooSpacing.sm,
            runSpacing: KivooSpacing.xs,
            alignment: WrapAlignment.center,
            children: [
              _infoChip(
                _tr(
                  'المزايدة: ${st.currentBidder >= 0 ? '${st.currentBid} — ${_playerName(st.currentBidder)}' : '—'}',
                  'المزايدة: ${st.currentBidder >= 0 ? '${st.currentBid} — ${_playerName(st.currentBidder)}' : '—'}',
                  'Bid: ${st.currentBidder >= 0 ? '${st.currentBid} — ${_playerName(st.currentBidder)}' : '—'}',
                ),
                textColor,
              ),
              _infoChip(
                _tr(
                  'الطرنيب: ${st.trump.isEmpty ? '—' : _suitName(st.trump)}',
                  'الطرنيب: ${st.trump.isEmpty ? '—' : _suitName(st.trump)}',
                  'Trump: ${st.trump.isEmpty ? '—' : _suitName(st.trump)}',
                ),
                textColor,
                color: st.trump.isEmpty
                    ? null
                    : (_suitIsRed(st.trump)
                          ? KivooTheme.errorAlt
                          : textColor),
              ),
              _infoChip(
                _tr(
                  'الموزّع: ${_playerName(st.dealer)}',
                  'الموزّع: ${_playerName(st.dealer)}',
                  'Dealer: ${_playerName(st.dealer)}',
                ),
                textColor,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _infoChip(String label, Color textColor, {Color? color}) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: KivooSpacing.sm,
        vertical: 4,
      ),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color ?? textColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildPlayersRow(
    TarneebServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Row(
        children: [
          for (var seat = 0; seat < 4 && seat < st.players.length; seat++)
            Expanded(child: _playerChip(st, seat, textColor, mutedColor)),
        ],
      ),
    );
  }

  Widget _playerChip(
    TarneebServerState st,
    int seat,
    Color textColor,
    Color mutedColor,
  ) {
    final p = st.players[seat];
    final isMe = seat == _me;
    final isPartner = _me >= 0 && seat != _me && p.team == _myTeam;
    final isTurn = st.turn == seat && !st.isFinished;
    final isDealer = st.dealer == seat;
    final color = _tarneebSeatColors[seat % _tarneebSeatColors.length];
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(
        horizontal: KivooSpacing.sm,
        vertical: KivooSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: p.gone
            ? Colors.white.withValues(alpha: 0.03)
            : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isTurn
              ? KivooTheme.goldCoin
              : color.withValues(alpha: 0.4),
          width: isTurn ? 2 : 1,
        ),
      ),
      child: Opacity(
        opacity: p.gone ? 0.45 : 1,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: color,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              p.gone
                  ? _tr('خرج', 'خرج', 'Left')
                  : _tr(
                      '${p.tricks} لمّة',
                      '${p.tricks} لمّة',
                      '${p.tricks} tricks',
                    ),
              style: TextStyle(color: mutedColor, fontSize: 11),
            ),
            if (isMe)
              Text(
                _tr('أنت', 'أنت', 'You'),
                style: TextStyle(
                  color: _tarneebTeamColors[p.team],
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              )
            else if (isPartner)
              Text(
                _tr('شريكك', 'شريكك', 'Partner'),
                style: TextStyle(
                  color: _tarneebTeamColors[p.team],
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              )
            else if (isDealer)
              Text(
                _tr('موزّع', 'موزّع', 'Dealer'),
                style: TextStyle(color: mutedColor, fontSize: 11),
              )
            else
              const SizedBox(height: 13),
          ],
        ),
      ),
    );
  }

  Widget _buildTrickTable(
    TarneebServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (st.currentTrick.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: KivooSpacing.lg,
                ),
                child: Text(
                  _statusText(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: mutedColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              )
            else
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final play in st.currentTrick)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _TarneebCardView(card: play.card, small: true),
                          const SizedBox(height: 4),
                          SizedBox(
                            width: 56,
                            child: Text(
                              _playerName(play.seat),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: mutedColor,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            if (st.currentTrick.isNotEmpty) ...[
              const SizedBox(height: KivooSpacing.sm),
              Text(
                _statusText(),
                textAlign: TextAlign.center,
                style: TextStyle(color: mutedColor, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActionPanel(
    TarneebServerState st,
    Color textColor,
    Color mutedColor,
  ) {
    if (st.isMatchOver) {
      final won = st.winnerTeam == _myTeam;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(KivooSpacing.md),
          decoration: BoxDecoration(
            color: (won ? KivooTheme.success : KivooTheme.errorAlt)
                .withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: won ? KivooTheme.success : KivooTheme.errorAlt,
            ),
          ),
          child: Column(
            children: [
              Text(
                won
                    ? _tr('كسبتوا الماتش! 🎉', 'كسبتم المباراة! 🎉', 'You won the match! 🎉')
                    : _tr('خسرتوا الماتش', 'خسرتم المباراة', 'You lost the match'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _statusText(),
                textAlign: TextAlign.center,
                style: TextStyle(color: mutedColor, fontSize: 12),
              ),
              const SizedBox(height: KivooSpacing.sm),
              FilledButton(
                onPressed: _leave,
                style: FilledButton.styleFrom(
                  backgroundColor: KivooTheme.cyanBright,
                  foregroundColor: KivooTheme.tealInk,
                ),
                child: Text(_tr('خروج', 'خروج', 'Leave')),
              ),
            ],
          ),
        ),
      );
    }

    if (st.isHandOver) {
      final hr = st.handResult;
      final team = (hr['scoredTeam'] as num?)?.toInt() ?? 0;
      final points = (hr['points'] as num?)?.toInt() ?? 0;
      final forfeit = hr['forfeit'] == true;
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(KivooSpacing.md),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Text(
            forfeit
                ? _tr(
                    'فريق ${team + 1} خد $points نقطة — انسحاب في نص اليد.',
                    'فريق ${team + 1} أخذ $points نقطة — انسحاب أثناء اليد.',
                    'Team ${team + 1} scored $points points — a player quit mid-hand.',
                  )
                : _tr(
                    'خلصت اليد — فريق ${team + 1} خد $points نقطة.',
                    'انتهت اليد — فريق ${team + 1} أخذ $points نقطة.',
                    'Hand over — team ${team + 1} scored $points points.',
                  ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      );
    }

    if (st.phase == 'bidding' && st.turn == _me) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
        child: Column(
          children: [
            Text(
              st.currentBidder >= 0
                  ? _tr(
                      'دورك في المزايدة — الحالية ${st.currentBid}',
                      'دورك في المزايدة — الحالية ${st.currentBid}',
                      'Your bid — current is ${st.currentBid}',
                    )
                  : _tr(
                      'دورك في المزايدة — أقل مزايدة ٧',
                      'دورك في المزايدة — أقل مزايدة ٧',
                      'Your bid — minimum is 7',
                    ),
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: KivooSpacing.sm),
            Wrap(
              spacing: KivooSpacing.sm,
              runSpacing: KivooSpacing.sm,
              alignment: WrapAlignment.center,
              children: [
                for (var bid = tarneebMinBid; bid <= tarneebMaxBid; bid++)
                  _bidButton(bid, st),
                FilledButton.tonal(
                  onPressed: _busy ? null : _pass,
                  child: Text(_tr('عدّي', 'عدّي', 'Pass')),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (st.phase == 'trump-pick' && st.turn == _me) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
        child: Column(
          children: [
            Text(
              _tr(
                'كسبت المزايدة بـ ${st.currentBid} — اختار الطرنيب',
                'كسبت المزايدة بـ ${st.currentBid} — اختر الطرنيب',
                'You won the bid at ${st.currentBid} — pick the trump',
              ),
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.w800,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: KivooSpacing.sm),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final suit in tarneebSuitNames.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FilledButton(
                      onPressed: _busy ? null : () => _pickTrump(suit),
                      style: FilledButton.styleFrom(
                        backgroundColor: _suitIsRed(suit)
                            ? KivooTheme.errorAlt
                            : KivooTheme.panelDeep,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                      ),
                      child: Text(
                        '${_suitSymbol(suit)} ${_suitName(suit).split(' ').first}',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
    }

    // Not my turn (or between phases): a one-line status is enough.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: KivooSpacing.md),
      child: Text(
        _statusText(),
        textAlign: TextAlign.center,
        style: TextStyle(color: mutedColor, fontSize: 13),
      ),
    );
  }

  Widget _bidButton(int bid, TarneebServerState st) {
    final legal = tarneebBidIsLegal(bid, st.currentBid);
    return FilledButton(
      onPressed: (_busy || !legal) ? null : () => _bid(bid),
      style: FilledButton.styleFrom(
        backgroundColor: KivooTheme.cyanBright,
        foregroundColor: KivooTheme.tealInk,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      child: Text(
        '$bid',
        style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
      ),
    );
  }

  Widget _buildHand(TarneebServerState st) {
    final hand = _myHand;
    final legal = _legalIndices;
    final myTurn = st.phase == 'playing' && st.turn == _me;
    return SizedBox(
      height: 108,
      child: hand.isEmpty
          ? Center(
              child: Text(
                st.isFinished
                    ? ''
                    : _tr(
                        'مستني الورق…',
                        'بانتظار الورق…',
                        'Waiting for the cards…',
                      ),
                style: TextStyle(
                  color: KivooTheme.ink(widget.isDarkMode)
                      .withValues(alpha: 0.6),
                ),
              ),
            )
          : ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: KivooSpacing.md,
              ),
              itemCount: hand.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, i) {
                final card = hand[i];
                final playable = myTurn && legal.contains(i);
                return _TarneebCardView(
                  card: card,
                  dimmed: myTurn && !playable,
                  highlighted: playable,
                  onTap: () => _playCard(card),
                );
              },
            ),
    );
  }
}

/// A small playing card: rounded white rect, rank + suit symbol, red for
/// hearts/diamonds, near-black for spades/clubs. Drawn here because no
/// shared playing-card widget exists in the tree (UNO has its own face).
class _TarneebCardView extends StatelessWidget {
  const _TarneebCardView({
    required this.card,
    this.small = false,
    this.dimmed = false,
    this.highlighted = false,
    this.onTap,
  });

  final TarneebCard card;
  final bool small;
  final bool dimmed;
  final bool highlighted;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = card.isRed
        ? const Color(0xFFD32F2F)
        : const Color(0xFF1A1A2E);
    final width = small ? 52.0 : 56.0;
    final height = small ? 76.0 : 96.0;
    final body = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(
          color: highlighted ? KivooTheme.goldCoin : Colors.black12,
          width: highlighted ? 2.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Opacity(
        opacity: dimmed ? 0.4 : 1,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                card.rank,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w900,
                  fontSize: small ? 14 : 16,
                  height: 1,
                ),
              ),
              Text(
                card.suitSymbol,
                style: TextStyle(
                  color: color,
                  fontSize: small ? 13 : 15,
                  height: 1.1,
                ),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    card.suitSymbol,
                    style: TextStyle(
                      color: color.withValues(alpha: 0.85),
                      fontSize: small ? 22 : 26,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (onTap == null) return body;
    return GestureDetector(
      onTap: onTap,
      child: Transform.translate(
        offset: Offset(0, highlighted ? -6 : 0),
        child: body,
      ),
    );
  }
}
