import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'ghamza_engine.dart';
import 'ghamza_theme.dart';
import 'ghamza_widgets.dart';

/// The pass-the-phone round: reveal roles one player at a time, then the table
/// where the killer winks, then the end screen with the closing line.
///
/// One route, three phases, one [GhamzaGame]. Everything the players see is
/// driven by the engine in `ghamza_engine.dart`.
class GhamzaGameScreen extends StatefulWidget {
  const GhamzaGameScreen({
    super.key,
    required this.playerNames,
    this.killerCount = 1,
    this.roundLimit,
    this.random,
  });

  final List<String> playerNames;

  /// How many killers the host chose (1..GhamzaGame.maxKillersFor).
  final int killerCount;

  /// How long a round may run, or null when the host turned the clock off.
  final Duration? roundLimit;

  /// Injected in tests so a round is reproducible.
  final Random? random;

  @override
  State<GhamzaGameScreen> createState() => _GhamzaGameScreenState();
}

enum _Phase { reveal, round, end }

class _GhamzaGameScreenState extends State<GhamzaGameScreen> {
  late GhamzaGame _game;
  _Phase _phase = _Phase.reveal;
  int _revealRound = 0;

  @override
  void initState() {
    super.initState();
    _game = GhamzaGame.deal(
      names: widget.playerNames,
      killerCount: widget.killerCount,
      roundLimit: widget.roundLimit,
      random: widget.random,
    );
  }

  void _startRound() {
    setState(() => _phase = _Phase.round);
  }

  void _afterChange() {
    setState(() {
      if (_game.isOver) _phase = _Phase.end;
    });
  }

  void _wink(String id) {
    if (!_game.wink(id)) return;
    _afterChange();
  }

  /// The round clock hit zero: the killers win and the round closes.
  void _timeUp() {
    if (_game.isOver) return;
    _game.timeUp();
    setState(() => _phase = _Phase.end);
  }

  GhamzaAccusation _accuse(
    String firstAccuser,
    String secondAccuser,
    String firstTarget,
    String secondTarget,
  ) {
    final GhamzaAccusation result = _game.accuse(
      firstAccuserId: firstAccuser,
      secondAccuserId: secondAccuser,
      firstTargetId: firstTarget,
      secondTargetId: secondTarget,
    );
    setState(() {});
    return result;
  }

  void _undo() {
    _game.undoLast();
    setState(() => _phase = _Phase.round);
  }

  void _playAgain() {
    setState(() {
      _game = _game.redeal(random: widget.random);
      _revealRound += 1;
      _phase = _Phase.reveal;
    });
  }

  Future<bool> _confirmQuit() async {
    final bool? quit = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: 'تسيبوا اللعبة؟',
        body: 'الدور الحالي هيضيع.',
        confirmLabel: 'اسيب اللعبة',
        cancelLabel: 'كمل',
        danger: true,
      ),
    );
    return quit ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final Widget body = switch (_phase) {
      _Phase.reveal => _RevealView(
        key: ValueKey<int>(_revealRound),
        game: _game,
        onDone: _startRound,
        onQuit: _confirmQuit,
      ),
      _Phase.round => _RoundView(
        game: _game,
        roundLimit: _game.roundLimit,
        onTimeUp: _timeUp,
        onWink: _wink,
        onAccuse: _accuse,
        onUndo: _game.canUndo ? _undo : null,
        onQuit: _confirmQuit,
        onAccusationClosed: () {
          if (_game.isOver) setState(() => _phase = _Phase.end);
        },
      ),
      _Phase.end => GhamzaEndView(
        innocentsWon: _game.outcome == GhamzaOutcome.innocentsWin,
        timeUp: _game.outcome == GhamzaOutcome.timeUp,
        killerNames: _game.killers
            .map((GhamzaPlayer p) => p.name)
            .toList(growable: false),
        caughtNames: _game.caughtKillers
            .map((GhamzaPlayer p) => p.name)
            .toList(growable: false),
        thrownOutNames: _game.thrownOutKillers
            .map((GhamzaPlayer p) => p.name)
            .toList(growable: false),
        onPlayAgain: _playAgain,
        // The game is over, so leaving needs no quit dialog. pop() rather
        // than maybePop(): the PopScope below has canPop: false, so
        // maybePop() is swallowed and the button does nothing.
        onExit: () => Navigator.of(context).pop(),
      ),
    };

    return Directionality(
      textDirection: TextDirection.rtl,
      child: PopScope<Object?>(
        canPop: false,
        onPopInvokedWithResult: (bool didPop, Object? result) async {
          if (didPop) return;
          if (await _confirmQuit() && context.mounted) {
            // pop() leaves even though canPop is false; maybePop() would
            // re-enter this handler and only reopen the dialog.
            Navigator.of(context).pop();
          }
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
}

// ---------------------------------------------------------------------------
// Reveal
// ---------------------------------------------------------------------------

class _RevealView extends StatefulWidget {
  const _RevealView({
    super.key,
    required this.game,
    required this.onDone,
    required this.onQuit,
  });

  final GhamzaGame game;
  final VoidCallback onDone;
  final Future<bool> Function() onQuit;

  @override
  State<_RevealView> createState() => _RevealViewState();
}

class _RevealViewState extends State<_RevealView> {
  int _index = 0;
  bool _revealed = false;

  bool get _isLast => _index == widget.game.players.length - 1;
  GhamzaPlayer get _player => widget.game.players[_index];

  void _reveal() => setState(() => _revealed = true);

  void _next() {
    if (_isLast) {
      widget.onDone();
      return;
    }
    setState(() {
      _index += 1;
      _revealed = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'رجوع',
                onPressed: () async {
                  if (await widget.onQuit() && context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                icon: const Icon(Icons.arrow_forward_rounded),
                color: GhamzaColors.textPrimary,
              ),
              const Spacer(),
              GhamzaBadge(
                label: 'دور ${_index + 1} من ${widget.game.players.length}',
                color: GhamzaColors.accent,
              ),
            ],
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
            child: Column(
              children: <Widget>[
                Text(
                  _revealed ? 'دورك انت بس' : 'مرّر الجوال لـ',
                  style: GhamzaType.label,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                Text(
                  _player.name,
                  style: GhamzaType.title,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: Center(
                    child: GestureDetector(
                      onTap: _revealed ? null : _reveal,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 260),
                        transitionBuilder: (
                          Widget child,
                          Animation<double> animation,
                        ) {
                          return FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.92, end: 1)
                                  .animate(animation),
                              child: child,
                            ),
                          );
                        },
                        child: _revealed
                            ? GhamzaRoleCard(
                                isKiller: _player.isKiller,
                                otherKillers: widget.game.killers
                                    .where(
                                      (GhamzaPlayer p) => p.id != _player.id,
                                    )
                                    .map((GhamzaPlayer p) => p.name)
                                    .toList(growable: false),
                              )
                            : GhamzaHiddenCard(
                                playerName: _player.name,
                                seatColor: GhamzaColors.seatColor(_index),
                              ),
                      ),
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
                label: _revealed
                    ? (_isLast ? 'يلا نبدأ' : 'اخفي ومرّر الجوال')
                    : 'اكشف دوري',
                icon: _revealed
                    ? (_isLast ? Icons.play_arrow_rounded : Icons.visibility_off_rounded)
                    : Icons.visibility_rounded,
                onPressed: _revealed ? _next : _reveal,
              ),
              const SizedBox(height: 8),
              Text(
                _revealed
                    ? 'شفت دورك؟ محدش يشوف الشاشة معاك.'
                    : 'خلي الشاشة ليك انت بس، وبعدها مرّرها للي بعدك.',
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

class _RoundView extends StatelessWidget {
  const _RoundView({
    required this.game,
    required this.roundLimit,
    required this.onTimeUp,
    required this.onWink,
    required this.onAccuse,
    required this.onUndo,
    required this.onQuit,
    required this.onAccusationClosed,
  });

  final GhamzaGame game;
  final Duration? roundLimit;
  final VoidCallback onTimeUp;
  final void Function(String id) onWink;
  final GhamzaAccusation Function(
    String firstAccuser,
    String secondAccuser,
    String firstTarget,
    String secondTarget,
  )
  onAccuse;
  final VoidCallback? onUndo;
  final Future<bool> Function() onQuit;
  final VoidCallback onAccusationClosed;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(
            children: <Widget>[
              IconButton(
                tooltip: 'رجوع',
                onPressed: () async {
                  if (await onQuit() && context.mounted) {
                    Navigator.of(context).pop();
                  }
                },
                icon: const Icon(Icons.arrow_forward_rounded),
                color: GhamzaColors.textPrimary,
              ),
              Text('الدور', style: GhamzaType.subtitle),
              if (roundLimit != null) ...<Widget>[
                const SizedBox(width: 8),
                GhamzaRoundClock(
                  remaining: roundLimit!,
                  onTimeUp: onTimeUp,
                ),
              ],
              const Spacer(),
              GhamzaBadge(
                label: '${game.alivePlayers.length} لسه في اللعبة',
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
                  'الجوال في نص الطاولة. مفيش كلام، عينيكم في عين بعض.',
                  textAlign: TextAlign.center,
                  style: GhamzaType.label,
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: Center(
                    child: GhamzaTable(
                      seats: <GhamzaSeatView>[
                        for (int i = 0; i < game.players.length; i++)
                          GhamzaSeatView(
                            id: game.players[i].id,
                            name: game.players[i].name,
                            color: GhamzaColors.seatColor(i),
                            isOut: game.players[i].isOut,
                          ),
                      ],
                      onTapSeat: (GhamzaSeatView seat) => _askWink(
                        context,
                        game.players.firstWhere(
                          (GhamzaPlayer p) => p.id == seat.id,
                        ),
                      ),
                    ),
                  ),
                ),
                Text(
                  'اتغمزت؟ خد الجوال، اضغط على اسمك، ورجّعه. '
                  'القاتل مش محتاج يلمس الجوال.',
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
                      label: 'حد اتغمز',
                      icon: Icons.visibility_rounded,
                      onPressed: () => _pickWinked(context),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhamzaGhostButton(
                      label: 'اتهام',
                      icon: Icons.front_hand_rounded,
                      color: GhamzaColors.danger,
                      onPressed: () => _accusationFlow(context),
                    ),
                  ),
                ],
              ),
              if (onUndo != null)
                TextButton.icon(
                  onPressed: onUndo,
                  icon: const Icon(Icons.undo_rounded, size: 16),
                  label: const Text(
                    'تراجع عن آخر واحد خرج',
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

  Future<void> _askWink(BuildContext context, GhamzaPlayer player) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: '${player.name} اتغمز؟',
        body: 'هيطلع من اللعبة ويكتّف إيديه.',
        confirmLabel: 'أيوه، خرج',
        cancelLabel: 'لأ',
      ),
    );
    if (confirmed ?? false) onWink(player.id);
  }

  Future<void> _pickWinked(BuildContext context) async {
    final GhamzaSeatView? picked =
        await showModalBottomSheet<GhamzaSeatView>(
          context: context,
          backgroundColor: Colors.transparent,
          isScrollControlled: true,
          builder: (BuildContext context) => GhamzaPlayerPickerSheet(
            title: 'مين اللي اتغمز؟',
            subtitle: 'اللي اتغمز يضغط على اسمه، أو حد يضغط بدله.',
            players: game.winkablePlayers
                .map(
                  (GhamzaPlayer p) => GhamzaSeatView(
                    id: p.id,
                    name: p.name,
                    color: GhamzaColors.seatColor(game.players.indexOf(p)),
                    isOut: p.isOut,
                  ),
                )
                .toList(growable: false),
          ),
        );
    if (picked != null && context.mounted) {
      await _askWink(
        context,
        game.players.firstWhere((GhamzaPlayer p) => p.id == picked.id),
      );
    }
  }

  Future<void> _accusationFlow(BuildContext context) async {
    final List<GhamzaPlayer> alive = game.alivePlayers;
    final List<GhamzaSeatView> accusers = <GhamzaSeatView>[];
    final List<GhamzaSeatView> targets = <GhamzaSeatView>[];

    List<GhamzaSeatView> seatOf(GhamzaPlayer p) => <GhamzaSeatView>[
      GhamzaSeatView(
        id: p.id,
        name: p.name,
        color: GhamzaColors.seatColor(game.players.indexOf(p)),
        isOut: p.isOut,
      ),
    ];

    final bool? done = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final int step = targets.length;
            final bool pickingAccusers = accusers.length < 2;
            final List<GhamzaSeatView> options = alive
                .where((GhamzaPlayer p) => !accusers.any((s) => s.id == p.id))
                .expand(seatOf)
                .toList();
            return GhamzaPlayerPickerSheet(
              title: pickingAccusers
                  ? 'مين رفع إيده؟'
                  : step == 0
                  ? '${accusers[0].name} بيشير على مين؟'
                  : '${accusers[1].name} بيشير على مين؟',
              subtitle: pickingAccusers
                  ? 'اختاروا الاتنين اللي رفعوا إيدهم مع بعض.'
                  : 'أشروا سوا في نفس اللحظة.',
              players: options,
              selected: accusers,
              onPick: (GhamzaSeatView seat) {
                if (pickingAccusers) {
                  setSheetState(() => accusers.add(seat));
                  return;
                }
                setSheetState(() => targets.add(seat));
              },
              onDone: targets.length == 2
                  ? () => Navigator.of(context).pop(true)
                  : null,
            );
          },
        );
      },
    );

    if (!(done ?? false) || accusers.length != 2 || targets.length != 2) {
      return;
    }
    final GhamzaAccusation result = onAccuse(
      accusers[0].id,
      accusers[1].id,
      targets[0].id,
      targets[1].id,
    );
    if (!context.mounted) return;

    final String title;
    final String body;
    switch (result.kind) {
      case GhamzaAccusationKind.caught:
        title = 'مسكتوه!';
        body = '${targets[0].name} قاتل. الأبرياء كسبوا.';
      case GhamzaAccusationKind.wrongTarget:
        title = 'أشرتوا على بريء';
        body =
            '${accusers[0].name} و${accusers[1].name} برا اللعبة.';
      case GhamzaAccusationKind.disagreement:
        title = 'اختلفتوا';
        body =
            'أشرتوا على ناس مختلفة، فالاتنين برا اللعبة: '
            '${accusers[0].name} و${accusers[1].name}.';
    }

    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => GhamzaDialog(
        title: title,
        body: body,
        confirmLabel: 'تمام',
        danger: result.kind != GhamzaAccusationKind.caught,
      ),
    );
    onAccusationClosed();
  }
}
