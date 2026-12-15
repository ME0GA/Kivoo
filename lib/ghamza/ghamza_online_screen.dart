import 'package:flutter/material.dart';
import 'package:kivoo/services/sound_manager.dart';

import '../services/firebase_database_service.dart';
import '../services/ghamza_online.dart';
import '../services/socket_service.dart';
import '../tile_match/tile_match_lobby_screen.dart';
import '../utils/kivoo_log.dart';
import '../widgets/app_banner.dart';
import 'ghamza_theme.dart';
import 'ghamza_widgets.dart';

/// The online غمزة round: same table, same hood, same faces as the
/// pass-the-phone game — but every phone is its own seat and Mega_Server
/// owns the round (see Mega_Server/ghamzaOnline.js).
///
/// The screen holds no roles and no rules: it renders the per-viewer state
/// the server broadcasts ([GhamzaOnline]) and sends intents only
/// (sync / wink / undo / accuseStart / accusePick / accuseCancel / leave /
/// rematch). The role card is a local overlay — the server dealt the roles
/// when the host started the game, this screen only asks for the state.
///
/// How online play differs from pass-the-phone, and why:
///  * the wink is a real eye movement no server can see, so the winked
///    player reports it themself with "أنا خرجت" — the killer never touches
///    another player's phone, exactly like the pass-and-play rule where the
///    winked player takes the phone and taps their own name;
///  * the accusation is a two-step exchange across two phones: the first
///    accuser names the second, then each of them points at a target on
///    their own phone, and the server resolves the moment both picks are in.
///    Two vote together, no count to three;
///  * the round clock is the server's: this screen only displays the
///    remaining time the state carries, and the server ends the round when
///    it runs out.
class GhamzaOnlineGameScreen extends StatefulWidget {
  const GhamzaOnlineGameScreen({
    super.key,
    required this.roomCode,
    required this.initialPlayers,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.isHost,
    this.initialMaxPlayers = 4,
  });

  final String roomCode;
  final List<dynamic> initialPlayers;
  final String currentLanguage;
  final bool isDarkMode;
  final bool isHost;
  final int initialMaxPlayers;

  @override
  State<GhamzaOnlineGameScreen> createState() =>
      _GhamzaOnlineGameScreenState();
}

class _GhamzaOnlineGameScreenState extends State<GhamzaOnlineGameScreen> {
  GhamzaOnline? _net;
  GhamzaServerState? _state;
  bool _initializing = true;

  /// My role card is a local overlay: once I have seen my role I hide it
  /// and sit at the table. The server already dealt; this hides nothing
  /// from anyone else.
  bool _roleHidden = false;

  /// The last server event this screen already announced, so a re-sync
  /// never replays an old accusation result or wink.
  int _lastAnnouncedEventId = 0;
  bool _eventsPrimed = false;

  /// The pending accusation this screen already opened the target picker
  /// for, keyed by its accusers + expiry, so a re-sync never re-opens it.
  String _pickerForPending = '';
  bool _targetSheetOpen = false;

  bool _leavingRoom = false;
  bool _hasLeftRoom = false;
  bool _rematchOpening = false;
  String _myName = '';

  /// Stored once so removeReconnectListener gets the same closure that
  /// addReconnectListener got.
  late final void Function() _reconnectListener = _sync;

  bool get _isArabic => widget.currentLanguage != 'English';

  @override
  void initState() {
    super.initState();
    SoundManager.stopMusic();
    // The server dealt the roles when the host started the game
    // (startGame / launchGame); this screen only asks for the state.
    SocketService.ensureConnected();
    final net = GhamzaOnline(
      roomCode: widget.roomCode,
      socket: SocketService.socket,
    );
    _net = net;
    net.onState = _handleState;
    net.onRematch = (_) {
      if (!_rematchOpening) _openRoomLobby();
    };
    net.onError = (message) {
      if (!mounted || _state != null) return;
      if (message == 'no room' || message == 'not in room') {
        // No engine room for this code (old server, or the game was never
        // started): stop spinning and show the not-ready fallback, whose
        // Retry re-syncs.
        setState(() => _initializing = false);
      } else if (message.isNotEmpty) {
        _toast(message);
      }
    };
    net.attach();
    SocketService.addReconnectListener(_reconnectListener);
    _sync();
    FirebaseDatabaseService.getUsernameForUid(SocketService.myFirebaseUid)
        .then((name) {
          if (mounted && name.trim().isNotEmpty) _myName = name.trim();
        })
        .catchError((e) {
          kivooLogError('GhamzaOnlineGameScreen username lookup', e);
        });
  }

  /// (Re-)asks the server for this room's state. The socket may not be
  /// connected yet when the screen opens; the reconnect listener covers
  /// that case, and the not-ready fallback offers a manual Retry.
  void _sync() {
    if (!mounted) return;
    _net?.sync();
  }

  /// The key the server knows this player by: the verified Firebase uid
  /// when signed in, else the live socket id (the same key the server
  /// deals to a guest).
  String get _myUid => SocketService.myFirebaseUid;

  String get _myKey {
    if (_myUid.isNotEmpty) return _myUid;
    return SocketService.maybeSocket?.id ?? '';
  }

  GhamzaOnlinePlayer? get _me => _state?.playerByKey(_myKey);

  void _handleState(GhamzaServerState state) {
    if (!mounted) return;
    setState(() {
      _state = state;
      _initializing = false;
    });
    if (!_eventsPrimed) {
      // The first state carries history (the 'started' event): prime the
      // announcer on it instead of replaying the whole round.
      _eventsPrimed = true;
      _lastAnnouncedEventId = state.lastEventId;
    } else if (state.lastEventId > _lastAnnouncedEventId) {
      _lastAnnouncedEventId = state.lastEventId;
      _announceEvent(state);
    }
    _maybeOpenTargetPicker(state);
    if (state.isOver) {
      // The round is decided: the end screen replaces the table, and any
      // open picker is out of date.
      if (_targetSheetOpen && mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
      }
    }
  }

  void _maybeOpenTargetPicker(GhamzaServerState state) {
    if (!mounted || _targetSheetOpen || state.isOver) return;
    final pending = state.pendingAccusation;
    if (pending == null || !pending.involves(_myKey)) return;
    if (pending.hasPicked(_myKey)) return;
    final key =
        '${pending.firstAccuserKey}:${pending.secondAccuserKey}:${pending.expiresAtMs}';
    if (key == _pickerForPending) return;
    _pickerForPending = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _pickTarget(state);
    });
  }

  void _announceEvent(GhamzaServerState state) {
    final event = state.lastEvent;
    final type = (event['type'] ?? '').toString();
    switch (type) {
      case 'accusation':
        _showAccusationResult(event);
      case 'winked':
        final id = (event['id'] ?? '').toString();
        if (id.isNotEmpty && id != _myKey) {
          _toast(
            _isArabic
                ? '${_playerName(id)} اتغمز وخرج'
                : '${_playerName(id)} was winked out',
          );
        }
      case 'undone':
        final id = (event['id'] ?? '').toString();
        if (id.isNotEmpty && id != _myKey) {
          _toast(
            _isArabic
                ? '${_playerName(id)} رجع اللعبة'
                : '${_playerName(id)} is back in',
          );
        }
      case 'left':
        final id = (event['id'] ?? '').toString();
        if (id.isNotEmpty && id != _myKey) {
          _toast(
            _isArabic
                ? '${_playerName(id)} ساب اللعبة'
                : '${_playerName(id)} left the game',
          );
        }
      case 'accusationExpired':
        _toast(
          _isArabic ? 'الاتهام خلص من غير تصويت' : 'The accusation expired',
        );
      case 'timeUp':
        _toast(
          _isArabic ? 'خلص الوقت — القتلة كسبوا' : 'Time up — the killers win',
        );
    }
  }

  Future<void> _showAccusationResult(Map<String, dynamic> event) async {
    if (!mounted) return;
    final kind = (event['kind'] ?? '').toString();
    final outKeys = event['outKeys'] is List
        ? (event['outKeys'] as List).where((e) => e != null).map((e) => e.toString()).toList()
        : const <String>[];
    final String title;
    final String body;
    switch (kind) {
      case 'caught':
        title = 'مسكتوه!';
        body =
            '${(event['targetName'] ?? '').toString()} قاتل. الأبرياء كسبوا.';
      case 'wrongTarget':
        title = 'أشرتوا على بريء';
        body = '${outKeys.map(_playerName).join(' و ')} برا اللعبة.';
      default:
        title = 'اختلفتوا';
        body =
            'أشرتوا على ناس مختلفة، فالاتنين برا اللعبة: '
            '${outKeys.map(_playerName).join(' و ')}.';
    }
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: title,
        body: body,
        confirmLabel: 'تمام',
        danger: kind != 'caught',
      ),
    );
  }

  String _playerName(String key, {bool isArabic = true}) {
    if (key == _myKey) return isArabic ? 'أنت' : 'You';
    final name = _state?.playerByKey(key)?.name.trim() ?? '';
    if (name.isNotEmpty) return name;
    return isArabic ? 'لاعب آخر' : 'Another player';
  }

  @override
  void dispose() {
    _net?.detach();
    SocketService.removeReconnectListener(_reconnectListener);
    // The music stays off here: it only comes back on the home screen, which
    // resumes it when the screens above it have closed.
    super.dispose();
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted || message.trim().isEmpty) return;
    AppBanner.auto(context, message);
  }

  List<GhamzaSeatView> get _seats {
    final state = _state;
    if (state == null) return const <GhamzaSeatView>[];
    final List<GhamzaSeatView> seats = <GhamzaSeatView>[];
    for (int i = 0; i < state.playerOrder.length; i++) {
      final GhamzaOnlinePlayer? player = state.playerByKey(
        state.playerOrder[i],
      );
      if (player == null) continue;
      seats.add(
        GhamzaSeatView(
          id: player.key,
          name: player.name,
          color: GhamzaColors.seatColor(i),
          isOut: player.isOut,
        ),
      );
    }
    return seats;
  }

  Future<bool> _confirmQuit() async {
    final bool? quit = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: 'تسيبوا اللعبة؟',
        body: 'الدور الحالي هيضيع، وهتتحسب عليك خسارة.',
        confirmLabel: 'اسيب اللعبة',
        cancelLabel: 'كمل',
        danger: true,
      ),
    );
    return quit ?? false;
  }

  Future<void> _quit() async {
    // The round is already decided: leaving needs no warning.
    if (_state?.isOver == true) {
      await _leaveRoom();
      if (mounted) Navigator.of(context).maybePop();
      return;
    }
    if (await _confirmQuit() && mounted) {
      await _leaveRoom();
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  /// Leaves the game screen. Leaving mid-game is a resignation: the
  /// server drops the seat and settles the table. The socket room itself
  /// is left too, so the lobby seat frees. The rematch path sets
  /// _hasLeftRoom, so it never reaches here.
  Future<void> _leaveRoom() async {
    if (_myKey.isEmpty || _leavingRoom || _hasLeftRoom) return;
    _leavingRoom = true;
    try {
      _net?.leave();
      try {
        SocketService.socket.emit('leaveRoom', {'roomCode': widget.roomCode});
      } catch (_) {
        // The socket may already be gone; the server's disconnect grace
        // resigns the seat instead.
      }
      _hasLeftRoom = true;
    } finally {
      _leavingRoom = false;
    }
  }

  void _openRoomLobby() {
    _rematchOpening = true;
    _hasLeftRoom = true; // keep the room and the player doc intact
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => GameLobbyScreen(
          roomCode: widget.roomCode,
          game: 'Ghamza',
          playerName: _myName,
          isHost: widget.isHost,
          initialPlayers: widget.initialPlayers
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(),
          initialRoomConfig: <String, dynamic>{
            'gameType': 'Ghamza',
            'maxPlayers': widget.initialMaxPlayers,
          },
          initialMaxPlayers: widget.initialMaxPlayers,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  void _rematch() {
    if (_rematchOpening) return;
    _rematchOpening = true;
    _net?.rematch();
    _openRoomLobby();
  }

  Future<void> _askWink() async {
    final me = _me;
    if (me == null || !me.isAlive) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: 'اتغمزت؟',
        body: 'هتطلع من اللعبة وتكتّف إيديك وتتفرج.',
        confirmLabel: 'أيوه، خرجت',
        cancelLabel: 'لأ',
      ),
    );
    if (confirmed ?? false) _net?.wink();
  }

  void _undo() => _net?.undo();

  /// The accusation flow, step 1: pick the second accuser. The server
  /// pends the accusation, and the target picker opens for both accusers
  /// from the state (see _maybeOpenTargetPicker) — each of them points on
  /// their own phone.
  Future<void> _accusationFlow() async {
    final state = _state;
    if (state == null || !state.isPlaying) return;
    if (state.pendingAccusation != null) {
      _toast(
        _isArabic ? 'في اتهام شغال دلوقتي' : 'An accusation is already open',
      );
      return;
    }
    final List<GhamzaSeatView> options = _seats
        .where((s) => s.id != _myKey && !s.isOut)
        .toList(growable: false);
    if (options.isEmpty) return;
    final GhamzaSeatView? picked =
        await showModalBottomSheet<GhamzaSeatView>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          builder: (BuildContext context) => GhamzaPlayerPickerSheet(
            title: 'مين رفع إيده معاك؟',
            subtitle: 'اختاروا الاتنين اللي رفعوا إيدهم مع بعض.',
            players: options,
          ),
        );
    if (picked != null && mounted) _net?.accuseStart(picked.id);
  }

  /// The accusation flow, step 2: point at a target on my own phone. The
  /// targets are the alive players except the two accusers — the same
  /// choice the pass-the-phone screen offers.
  Future<void> _pickTarget(GhamzaServerState state) async {
    final pending = state.pendingAccusation;
    if (pending == null || !mounted) return;
    final List<GhamzaSeatView> options = _seats
        .where(
          (s) =>
              !s.isOut &&
              s.id != pending.firstAccuserKey &&
              s.id != pending.secondAccuserKey,
        )
        .toList(growable: false);
    if (options.isEmpty) return;
    _targetSheetOpen = true;
    final GhamzaSeatView? picked =
        await showModalBottomSheet<GhamzaSeatView>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          enableDrag: true,
          builder: (BuildContext context) => GhamzaPlayerPickerSheet(
            title: 'بتشير على مين؟',
            subtitle: pending.firstAccuserKey == _myKey
                ? '${pending.secondAccuserName} بيشير على مين؟ أشروا سوا في نفس اللحظة.'
                : '${pending.firstAccuserName} رفع إيده معاك — أشروا سوا في نفس اللحظة.',
            players: options,
          ),
        );
    _targetSheetOpen = false;
    if (picked != null && mounted) _net?.accusePick(picked.id);
  }

  @override
  Widget build(BuildContext context) {
    final GhamzaServerState? state = _state;
    Widget body;
    if (_initializing || state == null) {
      body = _NotReadyView(onRetry: _sync, isArabic: _isArabic);
    } else if (state.isAbandoned) {
      body = _AbandonedView(onExit: () => Navigator.of(context).maybePop());
    } else if (state.isOver) {
      body = _EndViewOnline(
        state: state,
        onPlayAgain: _rematch,
        onExit: () async {
          await _leaveRoom();
          if (context.mounted) Navigator.of(context).maybePop();
        },
      );
    } else if (!_roleHidden && state.myRole.isNotEmpty) {
      body = _RoleView(
        state: state,
        onDone: () => setState(() => _roleHidden = true),
        onQuit: _quit,
      );
    } else {
      body = _RoundViewOnline(
        state: state,
        seats: _seats,
        myKey: _myKey,
        onQuit: _quit,
        onWink: _askWink,
        onUndo: _canUndo ? _undo : null,
        onAccuse: _accusationFlow,
        onAccuseCancel: _canCancelAccusation ? () => _net?.accuseCancel() : null,
        onOpenTargetPicker: () => _pickTarget(state),
      );
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? result) async {
          if (didPop) return;
          await _quit();
        },
        child: Scaffold(
          backgroundColor: GhamzaColors.bgTop,
          body: GhamzaBackdrop(
            child: SafeArea(child: body),
          ),
        ),
      ),
    );
  }

  /// Undo is offered only while the most recent event is my own wink-out:
  /// the server only undoes the last exit, and only when it was a wink.
  bool get _canUndo {
    final state = _state;
    final me = _me;
    if (state == null || me == null) return false;
    if (!me.isOut || me.exit != 'winked') return false;
    final event = state.lastEvent;
    return event['type'] == 'winked' && event['id'] == _myKey;
  }

  bool get _canCancelAccusation {
    final pending = _state?.pendingAccusation;
    return pending != null && pending.involves(_myKey);
  }
}

// ---------------------------------------------------------------------------
// Role
// ---------------------------------------------------------------------------

class _RoleView extends StatelessWidget {
  const _RoleView({
    required this.state,
    required this.onDone,
    required this.onQuit,
  });

  final GhamzaServerState state;
  final VoidCallback onDone;
  final Future<void> Function() onQuit;

  @override
  Widget build(BuildContext context) {
    final bool killer = state.isKiller;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'رجوع',
                onPressed: () async => onQuit(),
                icon: const Icon(Icons.arrow_forward_rounded),
                color: GhamzaColors.textPrimary,
              ),
              const Spacer(),
              const GhamzaBadge(label: 'دورك انت بس', color: GhamzaColors.accent),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Column(
              children: <Widget>[
                Text(
                  'دورك انت بس — محدش يشوف الشاشة معاك',
                  style: GhamzaType.label,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Center(
                    child: GhamzaRoleCard(
                      isKiller: killer,
                      otherKillers: state.fellowKillers,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            children: <Widget>[
              GhamzaPrimaryButton(
                label: 'شفت دوري، يلا نبدأ',
                icon: Icons.visibility_off_rounded,
                onPressed: onDone,
              ),
              const SizedBox(height: 8),
              const Text(
                'شفت دورك؟ محدش يشوف الشاشة معاك.',
                textAlign: TextAlign.center,
                style: GhamzaType.caption,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Round
// ---------------------------------------------------------------------------

class _RoundViewOnline extends StatelessWidget {
  const _RoundViewOnline({
    required this.state,
    required this.seats,
    required this.myKey,
    required this.onQuit,
    required this.onWink,
    required this.onUndo,
    required this.onAccuse,
    required this.onAccuseCancel,
    required this.onOpenTargetPicker,
  });

  final GhamzaServerState state;
  final List<GhamzaSeatView> seats;
  final String myKey;
  final Future<void> Function() onQuit;
  final Future<void> Function() onWink;
  final VoidCallback? onUndo;
  final Future<void> Function() onAccuse;
  final VoidCallback? onAccuseCancel;
  final VoidCallback onOpenTargetPicker;

  @override
  Widget build(BuildContext context) {
    final GhamzaOnlinePlayer? me = state.playerByKey(myKey);
    final bool iAmAlive = me?.isAlive ?? false;
    final GhamzaPendingAccusation? pending = state.pendingAccusation;
    final bool iAmAccuser = pending?.involves(myKey) ?? false;
    final bool iHavePicked = pending != null && pending.hasPicked(myKey);

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'رجوع',
                onPressed: () async => onQuit(),
                icon: const Icon(Icons.arrow_forward_rounded),
                color: GhamzaColors.textPrimary,
              ),
              Text('الدور', style: GhamzaType.subtitle),
              if (state.remainingMs != null) ...<Widget>[
                const SizedBox(width: 8),
                GhamzaRoundClock(
                  key: ValueKey<int>(
                    state.roundLimitMinutes ?? -1,
                  ),
                  remaining: Duration(milliseconds: state.remainingMs!),
                ),
              ],
              const Spacer(),
              GhamzaBadge(
                label: '${state.aliveCount} لسه في اللعبة',
                color: GhamzaColors.accent,
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              children: <Widget>[
                Text(
                  state.isKiller
                      ? 'انت قاتل — غمز على اللي انت عايزه من غير ما حد ياخد باله.'
                      : 'مفيش كلام، عينيكم في عين بعض. راقب اللي حواليك.',
                  textAlign: TextAlign.center,
                  style: GhamzaType.label,
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Center(child: GhamzaTable(seats: seats)),
                ),
                if (pending != null) ...<Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: GhamzaColors.selectedTint,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: GhamzaColors.surfaceEdge),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.front_hand_rounded,
                          size: 16,
                          color: GhamzaColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            iAmAccuser
                                ? (iHavePicked
                                      ? 'مستني ${pending.firstAccuserKey == myKey ? pending.secondAccuserName : pending.firstAccuserName} يشير…'
                                      : 'انت متهم مع ${pending.firstAccuserKey == myKey ? pending.secondAccuserName : pending.firstAccuserName} — اختار اللي بتشير عليه.')
                                : '${pending.firstAccuserName} و${pending.secondAccuserName} بيتهموا…',
                            style: GhamzaType.caption.copyWith(
                              color: GhamzaColors.textPrimary,
                            ),
                          ),
                        ),
                        if (iAmAccuser && !iHavePicked)
                          TextButton(
                            onPressed: onOpenTargetPicker,
                            child: const Text('أشير'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                ],
                Text(
                  'اتغمزت؟ اضغط على اسمك، والقاتل مش محتاج يلمس موبايلك.',
                  textAlign: TextAlign.center,
                  style: GhamzaType.caption,
                ),
                const SizedBox(height: 2),
                Text(
                  'اللي برا يفضل يتفرج ويسمع، وممنوع يتكلم.',
                  textAlign: TextAlign.center,
                  style: GhamzaType.caption,
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
          child: Column(
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: GhamzaPrimaryButton(
                      label: 'اتغمزت؟ أنا خرجت',
                      icon: Icons.visibility_rounded,
                      onPressed: iAmAlive ? () => onWink() : null,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhamzaGhostButton(
                      label: iAmAccuser ? 'إلغاء الاتهام' : 'اتهام',
                      icon: Icons.front_hand_rounded,
                      color: GhamzaColors.danger,
                      onPressed: iAmAlive
                          ? (iAmAccuser ? onAccuseCancel : () => onAccuse())
                          : null,
                    ),
                  ),
                ],
              ),
              if (onUndo != null)
                TextButton.icon(
                  onPressed: onUndo,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: const Text(
                    'تراجع — دوست غلط',
                    style: TextStyle(
                      fontFamily: GhamzaType.family,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: GhamzaColors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// End / not-ready
// ---------------------------------------------------------------------------

class _EndViewOnline extends StatelessWidget {
  const _EndViewOnline({
    required this.state,
    required this.onPlayAgain,
    required this.onExit,
  });

  final GhamzaServerState state;
  final VoidCallback onPlayAgain;
  final Future<void> Function() onExit;

  @override
  Widget build(BuildContext context) {
    return GhamzaEndView(
      innocentsWon: state.innocentsWon,
      timeUp: state.timeUp,
      killerNames: state.killerNames,
      caughtNames: state.caughtKillerNames,
      thrownOutNames: state.thrownOutNames,
      leftNames: state.leftNames,
      onPlayAgain: onPlayAgain,
      onExit: () => onExit(),
    );
  }
}

class _NotReadyView extends StatelessWidget {
  const _NotReadyView({required this.onRetry, required this.isArabic});

  final VoidCallback onRetry;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const GhamzaCharacter(color: GhamzaColors.accent, size: 72),
            const SizedBox(height: 16),
            Text(
              isArabic ? 'اللعبة لسه مبدأتش' : 'The game has not started yet',
              style: GhamzaType.title,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              isArabic
                  ? 'استنى الهوست يبدأ اللعبة، أو جرّب تاني لو السيرفر لسه مرفعش النسخة الجديدة.'
                  : 'Wait for the host to start, or retry if the server has not picked up the new version yet.',
              style: GhamzaType.body,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            GhamzaPrimaryButton(
              label: isArabic ? 'جرّب تاني' : 'Retry',
              icon: Icons.refresh_rounded,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

class _AbandonedView extends StatelessWidget {
  const _AbandonedView({required this.onExit});

  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const GhamzaCharacter(
              color: GhamzaColors.textMuted,
              size: 72,
              isOut: true,
            ),
            const SizedBox(height: 16),
            Text(
              'اللعبة اتلغت',
              style: GhamzaType.title,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'كل اللاعبين خرجوا قبل ما اللعبة تخلص.',
              style: GhamzaType.body,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            GhamzaGhostButton(label: 'ارجع للوبي', onPressed: onExit),
          ],
        ),
      ),
    );
  }
}
