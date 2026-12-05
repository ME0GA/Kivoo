import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../config/app_theme.dart';
import '../../services/economy_service.dart';
import '../../services/jackaroo_online.dart';
import '../../services/socket_service.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'jackaroo_engine.dart';

const List<Color> _jackarooSeatColors = [
  KivooTheme.errorAlt,
  KivooTheme.blue,
  KivooTheme.goldCoin,
  KivooTheme.success,
];

const List<Color> _jackarooTeamColors = [
  KivooTheme.violet,
  KivooTheme.cyan,
];

/// Online Jackaroo (4 players, 2 teams), server-authoritative like
/// Domino: the client renders [JackarooServerState] and sends intents
/// only (sync / play / pass / leave). The server deals, rolls the die,
/// validates every card and decides the winning team.
class JackarooGameScreen extends StatefulWidget {
  final String roomCode, currentLanguage;
  final bool isDarkMode;
  const JackarooGameScreen({
    super.key,
    required this.roomCode,
    required this.currentLanguage,
    required this.isDarkMode,
  });
  @override
  State<JackarooGameScreen> createState() => _JackarooGameScreenState();
}

class _JackarooGameScreenState extends State<JackarooGameScreen> {
  JackarooServerState? _state;
  JackarooOnline? _online;
  bool _busy = false, _recording = false, _finishedHandled = false;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  String _reasonLabel(String reason) {
    switch (reason) {
      case 'all-home':
        return _tr(
          'كل أحجار الفريق وصلت البيت',
          'كل أحجار الفريق وصلت البيت',
          'The whole team got home',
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

  /// Server error codes (partyGames.js jackarooErr) in the room's language.
  String _errorLabel(String code) {
    switch (code) {
      case 'not-your-turn':
        return _tr('مش دورك', 'ليس دورك', 'Not your turn');
      case 'pass-with-move':
        return _tr(
          'عندك كارت ينفع، مينفعش تعدّي',
          'لديك بطاقة صالحة، لا يمكنك التمرير',
          'You have a playable card — you cannot pass',
        );
      case 'illegal-card':
        return _tr('الكارت ده مينفعش هنا', 'هذه البطاقة لا تناسب', 'That card cannot be played');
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

  int get _myTeam {
    final me = _me;
    if (me < 0 || _state == null) return -1;
    return _state!.players[me].team;
  }

  /// My legal plays right now, computed with the shared engine from the
  /// server state. The server re-validates every play; this only drives
  /// the hand highlight, the chooser and the Pass button.
  List<JackarooMove> _myMoves() {
    final st = _state;
    if (st == null || st.isFinished || _me < 0) return const <JackarooMove>[];
    if (st.turn != _me || st.marbles.length != 4) return const <JackarooMove>[];
    return jackarooLegalMoves(
      hand: st.myHand,
      die: st.die,
      marbles: st.marbles,
      seat: _me,
    );
  }

  @override
  void initState() {
    super.initState();
    _online = JackarooOnline(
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

  void _onState(JackarooServerState state) {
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
        game: 'jackaroo',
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
              'الخروج هيحسب انسحاب لفريقك.',
              'الخروج يُحسب انسحابًا لفريقك.',
              'Leaving counts as quitting for your team.',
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

  void _play(JackarooCard card, JackarooMove move) {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.play(card.id, move);
  }

  void _pass() {
    if (_busy) return;
    setState(() => _busy = true);
    SoundManager.playClick();
    _online?.pass();
  }

  String _marbleWhere(int marble) {
    final st = _state;
    if (st == null || st.marbles.length != 4 || _me < 0) return '';
    final p = st.marbles[_me][marble];
    if (p == -1) return _tr('في القاعدة', 'في القاعدة', 'in base');
    if (p >= 51 && p <= 55) return _tr('في البيت', 'في البيت', 'in home');
    if (p == jackarooHome) return _tr('وصل', 'وصل', 'finished');
    return _tr('على الحلبة', 'على الحلبة', 'on the track');
  }

  String _moveLabel(JackarooMove m) {
    if (m.kind == JackarooMoveKind.bringOut) {
      return _tr(
        'أخرِج حجر من القاعدة',
        'أخرج حجرًا من القاعدة',
        'Bring a marble out of base',
      );
    }
    final marbleNo = m.marble + 1;
    if (m.kind == JackarooMoveKind.swap) {
      final st = _state;
      final targetName =
          st != null && m.targetSeat >= 0 && m.targetSeat < st.players.length
          ? st.players[m.targetSeat].name
          : '';
      return _tr(
        'بدّل الحجر $marbleNo مع حجر $targetName رقم ${m.targetMarble + 1}',
        'بدّل الحجر $marbleNo مع حجر $targetName رقم ${m.targetMarble + 1}',
        'Swap marble $marbleNo with $targetName\'s marble ${m.targetMarble + 1}',
      );
    }
    final steps = m.aceChoice != 0 ? m.aceChoice : m.steps;
    if (m.dieBringOut) {
      return _tr(
        'طلّع حجر من القاعدة + حرّك الحجر $marbleNo $steps خطوات',
        'أخرج حجرًا من القاعدة + حرّك الحجر $marbleNo $steps خطوات',
        'Bring a marble out + move marble $marbleNo $steps steps',
      );
    }
    return _tr(
      'حرّك الحجر $marbleNo (${_marbleWhere(m.marble)}) $steps خطوات',
      'حرّك الحجر $marbleNo (${_marbleWhere(m.marble)}) $steps خطوات',
      'Move marble $marbleNo (${_marbleWhere(m.marble)}) $steps steps',
    );
  }

  Future<void> _onCardTap(int cardIndex) async {
    final st = _state;
    if (st == null || st.isFinished) return;
    if (st.turn != _me) {
      _toast(_tr('استنى دورك', 'انتظر دورك', 'Wait for your turn'));
      return;
    }
    SoundManager.playClick();
    final myHand = st.myHand;
    if (cardIndex < 0 || cardIndex >= myHand.length) return;
    final card = myHand[cardIndex];
    final moves = _myMoves()
        .where((m) => m.cardIndex == cardIndex)
        .toList();
    if (moves.isEmpty) {
      _toast(
        _tr(
          'الكارت ده مينفعش دلوقتي',
          'هذه البطاقة لا تناسب الآن',
          'That card cannot be played right now',
        ),
      );
      return;
    }
    if (moves.length == 1) {
      _play(card, moves.first);
      return;
    }
    if (card.isJack) {
      await _showSwapChooser(card, moves);
      return;
    }
    await _showMoveChooser(card, moves);
  }

  /// Chooser for a card with several plays (target marble, A 1-or-11,
  /// Joker move-or-out). When the die allows a bring-out, a switch lets
  /// the player bring a marble out first and then play the card.
  Future<void> _showMoveChooser(
    JackarooCard card,
    List<JackarooMove> moves,
  ) async {
    var bringOutFirst = false;
    final hasDieVariants =
        moves.any((m) => m.dieBringOut) && moves.any((m) => !m.dieBringOut);
    final chosen = await showDialog<JackarooMove>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) {
          final visible = moves
              .where(
                (m) =>
                    m.kind == JackarooMoveKind.bringOut ||
                    m.dieBringOut == bringOutFirst,
              )
              .toList();
          return AlertDialog(
            title: Text(_tr('اختار الحركة', 'اختر الحركة', 'Choose the move')),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (hasDieVariants)
                    SwitchListTile(
                      value: bringOutFirst,
                      onChanged: (v) =>
                          setDialogState(() => bringOutFirst = v),
                      title: Text(
                        _tr(
                          'طلّع حجر من القاعدة الأول (النرد ٦/١)',
                          'أخرج حجرًا من القاعدة أولًا (النرد ٦/١)',
                          'Bring a marble out first (die 6/1)',
                        ),
                      ),
                    ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final m in visible)
                          ListTile(
                            title: Text(_moveLabel(m)),
                            onTap: () => Navigator.pop(c, m),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
              ),
            ],
          );
        },
      ),
    );
    if (chosen != null && mounted) _play(card, chosen);
  }

  /// Two-step chooser for a Jack: pick my marble first, then the
  /// opponent marble to swap with.
  Future<void> _showSwapChooser(
    JackarooCard card,
    List<JackarooMove> moves,
  ) async {
    var bringOutFirst = false;
    final hasDieVariants = moves.any((m) => m.dieBringOut);
    final first = await showDialog<({int marble, bool dieBringOut})>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setDialogState) {
          final myMarbles = <int>{
            for (final m in moves) m.marble,
          }.toList()
            ..sort();
          return AlertDialog(
            title: Text(
              _tr('بدّل أنهي حجر؟', 'بدّل أي حجر؟', 'Swap which marble?'),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasDieVariants)
                  SwitchListTile(
                    value: bringOutFirst,
                    onChanged: (v) =>
                        setDialogState(() => bringOutFirst = v),
                    title: Text(
                      _tr(
                        'طلّع حجر من القاعدة الأول (النرد ٦/١)',
                        'أخرج حجرًا من القاعدة أولًا (النرد ٦/١)',
                        'Bring a marble out first (die 6/1)',
                      ),
                    ),
                  ),
                for (final marble in myMarbles)
                  if (moves.any(
                    (m) =>
                        m.marble == marble &&
                        m.dieBringOut == bringOutFirst,
                  ))
                    ListTile(
                      title: Text(
                        _tr(
                          'الحجر ${marble + 1} (${_marbleWhere(marble)})',
                          'الحجر ${marble + 1} (${_marbleWhere(marble)})',
                          'Marble ${marble + 1} (${_marbleWhere(marble)})',
                        ),
                      ),
                      onTap: () => Navigator.pop(
                        c,
                        (marble: marble, dieBringOut: bringOutFirst),
                      ),
                    ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
              ),
            ],
          );
        },
      ),
    );
    if (first == null || !mounted) return;
    final targets = moves
        .where(
          (m) =>
              m.marble == first.marble &&
              m.dieBringOut == first.dieBringOut,
        )
        .toList();
    final chosen = await showDialog<JackarooMove>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          _tr('بدّل مع أنهي حجر؟', 'بدّل مع أي حجر؟', 'Swap with which marble?'),
        ),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final m in targets)
                ListTile(
                  title: Text(_moveLabel(m)),
                  onTap: () => Navigator.pop(c, m),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
        ],
      ),
    );
    if (chosen != null && mounted) _play(card, chosen);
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
        return _tr('اللعبة بدأت!', 'بدأت اللعبة!', 'Game started!');
      case 'play':
        final killed = (event['killed'] as num?)?.toInt() ?? 0;
        final card = (event['card'] ?? '').toString();
        return killed > 0
            ? _tr(
                '$name لعب $card وقتل $killed',
                '$name لعب $card وقتل $killed',
                '$name played $card and killed $killed',
              )
            : _tr('$name لعب $card', '$name لعب $card', '$name played $card');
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
    final players = st?.players ?? const <JackarooPlayerState>[];
    final turn = st?.turn ?? 0;
    final myTurn = st != null && !st.isFinished && turn == _me;
    final myHand = st?.myHand ?? const <JackarooCard>[];
    final legal = st?.legal ?? const <int>[];
    final myMoves = _myMoves();
    final teamFinished = <int>[0, 0];
    for (final p in players) {
      if (p.team == 0 || p.team == 1) teamFinished[p.team] += p.finished;
    }
    final won =
        st != null && st.isFinished && st.winnerTeam == _myTeam;
    final title = result.isNotEmpty
        ? (won
              ? _tr('كسبتوا!', 'فزتم!', 'Your team won!')
              : _tr(
                  'الفريق التاني كسب',
                  'الفريق الآخر فاز',
                  'The other team won',
                ))
        : st == null
        ? _tr('بنحمّل اللعبة...', 'جاري تحميل اللعبة...', 'Loading game...')
        : myTurn
        ? (myMoves.isEmpty
              ? _tr('مفيش حركة، عدّي', 'لا توجد حركة، مرّر', 'No move — pass')
              : _tr('دورك، العب كارت', 'دورك، العب بطاقة', 'Your turn, play a card'))
        : turn >= 0 && turn < players.length
        ? _tr(
            'دور ${players[turn].name}',
            'دور ${players[turn].name}',
            "${players[turn].name}'s turn",
          )
        : '';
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
          title: Text(_tr('جاكارو', 'جاكارو', 'Jackaroo')),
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
                  // Teams: partners are opposite seats (0&2 vs 1&3).
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var t = 0; t < 2; t++)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Chip(
                            avatar: CircleAvatar(
                              backgroundColor: _jackarooTeamColors[t],
                            ),
                            label: Text(
                              _tr(
                                'الفريق ${t + 1}: ${teamFinished[t]}/8${_myTeam == t ? ' • فريقك' : ''}',
                                'الفريق ${t + 1}: ${teamFinished[t]}/8${_myTeam == t ? ' • فريقك' : ''}',
                                'Team ${t + 1}: ${teamFinished[t]}/8${_myTeam == t ? ' • your team' : ''}',
                              ),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            side: BorderSide(
                              color: _myTeam == t
                                  ? _jackarooTeamColors[t]
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: [
                      for (var i = 0; i < players.length; i++)
                        Chip(
                          avatar: CircleAvatar(
                            backgroundColor:
                                _jackarooSeatColors[players[i].color % 4],
                          ),
                          label: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${players[i].name} • ${_tr('قاعدة', 'قاعدة', 'base')} ${players[i].base} • ${_tr('بيت', 'بيت', 'home')} ${players[i].home}${players[i].gone ? ' ✕' : ''}',
                                style: TextStyle(
                                  fontWeight: i == turn
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                              if (_me >= 0 &&
                                  i != _me &&
                                  players[i].team == _myTeam)
                                Text(
                                  _tr('شريكك', 'شريكك', 'Your partner'),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: _jackarooTeamColors[_myTeam],
                                  ),
                                ),
                            ],
                          ),
                          side: BorderSide(
                            color: i == turn && st != null && !st.isFinished
                                ? KivooTheme.inkOnDark
                                : Colors.transparent,
                            width: 2,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  if (st != null)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _DieFace(value: st.die),
                        const SizedBox(width: 10),
                        Text(
                          st.isFinished
                              ? ''
                              : (st.die == 6 || st.die == 1) && myTurn
                              ? _tr(
                                  'النرد ${st.die} — تقدر تطلّع حجر من القاعدة',
                                  'النرد ${st.die} — يمكنك إخراج حجر من القاعدة',
                                  'Die ${st.die} — you can bring a marble out',
                                )
                              : _tr(
                                  'النرد ${st.die}',
                                  'النرد ${st.die}',
                                  'Die ${st.die}',
                                ),
                          style: const TextStyle(
                            color: KivooTheme.inkOnDark,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: KivooSpacing.sm),
                  if (st != null)
                    Expanded(
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: CustomPaint(
                            painter: _JackarooBoardPainter(
                              marbles: st.marbles,
                            ),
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
                              // My hand: playable cards glow on my turn.
                              SizedBox(
                                height: 100,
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
                                            onTap: () => _onCardTap(i),
                                            child: _JackarooCardWidget(
                                              card: myHand[i],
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
                                onPressed: myTurn && myMoves.isEmpty && !_busy
                                    ? _pass
                                    : null,
                                icon: const Icon(Icons.skip_next_rounded),
                                label: Text(_tr('عدّي', 'مرّر', 'Pass')),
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

/// One playing card: rank + suit, red for hearts/diamonds, a purple
/// face for the joker. The server decides what it does — this is display.
class _JackarooCardWidget extends StatelessWidget {
  const _JackarooCardWidget({required this.card, this.highlight = false});

  final JackarooCard card;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final isJoker = card.isJoker;
    final color = isJoker
        ? KivooTheme.violet
        : card.isRed
        ? KivooTheme.errorAlt
        : KivooTheme.inkOnLight87;
    return Container(
      width: 62,
      height: 92,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isJoker
              ? const [Color(0xFF7C3AED), Color(0xFF4C1D95)]
              : const [Colors.white, Color(0xFFDDE1EC)],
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
      child: isJoker
          ? Center(
              child: Text(
                'JOKER',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 13,
                  letterSpacing: 1,
                ),
              ),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  card.rank,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 22,
                  ),
                ),
                Text(
                  card.suitSymbol,
                  style: TextStyle(color: color, fontSize: 26),
                ),
              ],
            ),
    );
  }
}

/// Drawn die face: real pips instead of a bare number in a box.
/// Value 0 means "not rolled yet" and renders an empty die.
class _DieFace extends StatelessWidget {
  const _DieFace({required this.value});

  final int value;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0xFFDDE1EC)],
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KivooTheme.inkOnLight26, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 6,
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

class _MarblePlacement {
  const _MarblePlacement({
    required this.seat,
    required this.marble,
    required this.center,
  });

  final int seat;
  final int marble;
  final Offset center;
}

/// The board: a 14x14 grid whose perimeter is the 52-cell ring, with a
/// 5-cell home stretch per player, base boxes in the corners and the
/// marbles as glossy numbered tokens. Positions come straight from the
/// server state (progress per marble).
class _JackarooBoardPainter extends CustomPainter {
  _JackarooBoardPainter({required this.marbles});

  final List<List<int>> marbles;

  Rect _baseBox(int seat, double cell) {
    switch (seat) {
      case 0:
        return Rect.fromLTWH(2 * cell, 2 * cell, 2 * cell, 2 * cell);
      case 1:
        return Rect.fromLTWH(10 * cell, 2 * cell, 2 * cell, 2 * cell);
      case 2:
        return Rect.fromLTWH(10 * cell, 10 * cell, 2 * cell, 2 * cell);
      default:
        return Rect.fromLTWH(2 * cell, 10 * cell, 2 * cell, 2 * cell);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / 14;
    final pad = cell * 0.07;

    // Board slab.
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFF171231), Color(0xFF0B0720)],
      ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, size.width, size.height),
        Radius.circular(cell * 0.5),
      ),
      bg,
    );

    RRect cellRect(int row, int col) => RRect.fromRectAndRadius(
      Rect.fromLTWH(
        col * cell + pad,
        row * cell + pad,
        cell - pad * 2,
        cell - pad * 2,
      ),
      Radius.circular(cell * 0.18),
    );

    // Ring cells.
    for (var abs = 0; abs < 52; abs++) {
      final (row, col) = jackarooCellRowCol(abs);
      final seat = jackarooStarts.indexOf(abs);
      final fill = seat >= 0
          ? _jackarooSeatColors[seat].withValues(alpha: 0.55)
          : Colors.white.withValues(alpha: 0.07);
      final border = seat >= 0
          ? _jackarooSeatColors[seat]
          : Colors.white.withValues(alpha: 0.16);
      canvas.drawRRect(
        cellRect(row, col),
        Paint()..color = fill,
      );
      canvas.drawRRect(
        cellRect(row, col),
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }

    // Home stretches + finish pockets.
    for (var seat = 0; seat < 4; seat++) {
      final color = _jackarooSeatColors[seat];
      for (var i = 0; i < 5; i++) {
        final (row, col) = jackarooHomeRowCol(seat, i);
        canvas.drawRRect(
          cellRect(row, col),
          Paint()..color = color.withValues(alpha: 0.4),
        );
      }
      final (frow, fcol) = jackarooFinishRowCol(seat);
      canvas.drawRRect(
        cellRect(frow, fcol),
        Paint()..color = color.withValues(alpha: 0.75),
      );
    }

    // Base boxes.
    for (var seat = 0; seat < 4; seat++) {
      final box = _baseBox(seat, cell);
      final color = _jackarooSeatColors[seat];
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(cell * 0.3)),
        Paint()..color = color.withValues(alpha: 0.12),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, Radius.circular(cell * 0.3)),
        Paint()
          ..color = color.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    // Centre label.
    final centerBox = Rect.fromLTWH(5 * cell, 5 * cell, 4 * cell, 4 * cell);
    canvas.drawRRect(
      RRect.fromRectAndRadius(centerBox, Radius.circular(cell * 0.3)),
      Paint()..color = Colors.white.withValues(alpha: 0.05),
    );
    final label = TextPainter(
      text: const TextSpan(
        text: 'جاكارو',
        style: TextStyle(
          color: Color(0xB3FFFFFF),
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    label.paint(
      canvas,
      Offset(
        centerBox.center.dx - label.width / 2,
        centerBox.center.dy - label.height / 2,
      ),
    );

    // Marble placements.
    final placements = <_MarblePlacement>[];
    for (var seat = 0; seat < 4 && seat < marbles.length; seat++) {
      for (var m = 0; m < 4 && m < marbles[seat].length; m++) {
        final p = marbles[seat][m];
        if (p == -2) continue; // removed (player left)
        late final Offset center;
        if (p == -1) {
          final box = _baseBox(seat, cell);
          final sx = m % 2 == 0 ? 0.28 : 0.72;
          final sy = m < 2 ? 0.28 : 0.72;
          center = Offset(
            box.left + box.width * sx,
            box.top + box.height * sy,
          );
        } else if (p <= 50) {
          final (row, col) = jackarooCellRowCol(
            jackarooAbsoluteCell(seat, p),
          );
          center = Offset((col + 0.5) * cell, (row + 0.5) * cell);
        } else if (p <= 55) {
          final (row, col) = jackarooHomeRowCol(seat, p - 51);
          center = Offset((col + 0.5) * cell, (row + 0.5) * cell);
        } else {
          final (row, col) = jackarooFinishRowCol(seat);
          center = Offset((col + 0.5) * cell, (row + 0.5) * cell);
        }
        placements.add(
          _MarblePlacement(seat: seat, marble: m, center: center),
        );
      }
    }

    // Group marbles sharing a cell so they cluster instead of covering
    // each other.
    final groups = <String, List<_MarblePlacement>>{};
    for (final pl in placements) {
      final key = '${pl.center.dx.round()}_${pl.center.dy.round()}';
      (groups[key] ??= <_MarblePlacement>[]).add(pl);
    }
    for (final group in groups.values) {
      final n = group.length;
      for (var i = 0; i < n; i++) {
        var off = Offset.zero;
        if (n == 2) {
          off = Offset(i == 0 ? -cell * 0.22 : cell * 0.22, 0);
        } else if (n == 3) {
          off = <Offset>[
            Offset(-cell * 0.22, -cell * 0.18),
            Offset(cell * 0.22, -cell * 0.18),
            Offset(0, cell * 0.22),
          ][i];
        } else if (n >= 4) {
          off = <Offset>[
            Offset(-cell * 0.2, -cell * 0.2),
            Offset(cell * 0.2, -cell * 0.2),
            Offset(-cell * 0.2, cell * 0.2),
            Offset(cell * 0.2, cell * 0.2),
          ][i];
        }
        final r = n == 1 ? cell * 0.38 : cell * 0.27;
        _drawMarble(
          canvas,
          group[i].center + off,
          r,
          _jackarooSeatColors[group[i].seat % 4],
          '${group[i].marble + 1}',
        );
      }
    }
  }

  void _drawMarble(
    Canvas canvas,
    Offset center,
    double r,
    Color color,
    String label,
  ) {
    final gradient = Paint()
      ..shader = RadialGradient(
        center: const Alignment(-0.35, -0.35),
        radius: 0.9,
        colors: [Colors.white, color],
        stops: const [0.0, 0.55],
      ).createShader(Rect.fromCircle(center: center, radius: r));
    canvas.drawCircle(center, r, gradient);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: TextStyle(
          color: Colors.white,
          fontSize: r * 0.95,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    text.paint(
      canvas,
      Offset(
        center.dx - text.width / 2,
        center.dy - text.height / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(_JackarooBoardPainter old) => old.marbles != marbles;
}
