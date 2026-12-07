import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'ghamza_engine.dart';
import 'ghamza_theme.dart';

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
      builder: (BuildContext context) => _GhamzaDialog(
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
      _Phase.end => _EndView(
        game: _game,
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
                            ? _RoleCard(
                                player: _player,
                                otherKillers: widget.game.killers
                                    .where(
                                      (GhamzaPlayer p) => p.id != _player.id,
                                    )
                                    .map((GhamzaPlayer p) => p.name)
                                    .toList(growable: false),
                              )
                            : _HiddenCard(
                                player: _player,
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

/// Face-down role card: the player's name and the tap prompt.
class _HiddenCard extends StatelessWidget {
  const _HiddenCard({required this.player, required this.seatColor});

  final GhamzaPlayer player;
  final Color seatColor;

  @override
  Widget build(BuildContext context) {
    return GhamzaPaper(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
      radius: 32,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          GhamzaCharacter(color: seatColor, size: 92),
          const SizedBox(height: 16),
          Text(
            player.name,
            style: GhamzaType.title,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: GhamzaColors.surfaceSunk,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: GhamzaColors.surfaceEdge),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.touch_app_rounded,
                  size: 16,
                  color: GhamzaColors.accent,
                ),
                const SizedBox(width: 6),
                Text(
                  'اضغط للكشف على دورك',
                  style: GhamzaType.label.copyWith(color: GhamzaColors.accent),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The revealed role: innocent (mint) or killer (red).
class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.player, this.otherKillers = const <String>[]});

  final GhamzaPlayer player;

  /// The other killers, when the round has more than one. Killers know each
  /// other, so a killer's card names them.
  final List<String> otherKillers;

  @override
  Widget build(BuildContext context) {
    final bool killer = player.isKiller;
    final Color base = killer ? GhamzaColors.danger : GhamzaColors.accent;
    final String title = killer ? 'قاتل' : 'بريء';
    final String body = killer
        ? 'غمز على اللي انت عايزه من غير ما حد ياخد باله. الشطارة إنك ما تنكشفش.'
        : 'متغمزش حد. راقب عيون اللي حواليك، وارفع إيدك لو عرفت القاتل.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: killer
              ? GhamzaColors.dangerGradient
              : GhamzaColors.successGradient,
        ),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: base.withValues(alpha: 0.35),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (killer) ...<Widget>[
            SizedBox(
              width: 54,
              height: 54,
              child: CustomPaint(painter: _KnifePainter()),
            ),
            const SizedBox(height: 6),
          ],
          GhamzaCharacter(
            color: Colors.white,
            size: killer ? 74 : 84,
            isKiller: killer,
            onDark: true,
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: GhamzaType.display.copyWith(
              color: Colors.white,
              fontSize: 42,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            body,
            textAlign: TextAlign.center,
            style: GhamzaType.body.copyWith(
              color: Colors.white.withValues(alpha: 0.92),
              fontSize: 14,
            ),
          ),
          if (killer && otherKillers.isNotEmpty) ...<Widget>[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 10,
              ),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
              ),
              child: Column(
                children: <Widget>[
                  Text(
                    'مين معاك في السر',
                    style: GhamzaType.caption.copyWith(
                      color: Colors.white.withValues(alpha: 0.8),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    otherKillers.join(' و '),
                    textAlign: TextAlign.center,
                    style: GhamzaType.subtitle.copyWith(
                      color: Colors.white,
                      fontSize: 15,
                    ),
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
                _RoundClock(limit: roundLimit!, onTimeUp: onTimeUp),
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
                    child: _Table(
                      game: game,
                      onTapPlayer: (GhamzaPlayer player) =>
                          _askWink(context, player),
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
      builder: (BuildContext context) => _GhamzaDialog(
        title: '${player.name} اتغمز؟',
        body: 'هيطلع من اللعبة ويكتّف إيديه.',
        confirmLabel: 'أيوه، خرج',
        cancelLabel: 'لأ',
      ),
    );
    if (confirmed ?? false) onWink(player.id);
  }

  Future<void> _pickWinked(BuildContext context) async {
    final GhamzaPlayer? picked = await showModalBottomSheet<GhamzaPlayer>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => _PlayerPickerSheet(
        title: 'مين اللي اتغمز؟',
        subtitle: 'اللي اتغمز يضغط على اسمه، أو حد يضغط بدله.',
        players: game.winkablePlayers,
        colorOf: (GhamzaPlayer p) => GhamzaColors.seatColor(
          game.players.indexOf(p),
        ),
      ),
    );
    if (picked != null && context.mounted) await _askWink(context, picked);
  }

  Future<void> _accusationFlow(BuildContext context) async {
    final List<GhamzaPlayer> alive = game.alivePlayers;
    final List<GhamzaPlayer> accusers = <GhamzaPlayer>[];
    final List<GhamzaPlayer> targets = <GhamzaPlayer>[];

    final bool? done = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setSheetState) {
            final int step = targets.length;
            final bool pickingAccusers = accusers.length < 2;
            final List<GhamzaPlayer> options = pickingAccusers
                ? alive.where((GhamzaPlayer p) => !accusers.contains(p)).toList()
                : alive
                      .where((GhamzaPlayer p) => !accusers.contains(p))
                      .toList();
            return _PlayerPickerSheet(
              title: pickingAccusers
                  ? 'مين رفع إيده؟'
                  : step == 0
                  ? '${accusers[0].name} بيشير على مين؟'
                  : '${accusers[1].name} بيشير على مين؟',
              subtitle: pickingAccusers
                  ? 'اختاروا الاتنين اللي رفعوا إيدهم مع بعض.'
                  : 'أشروا سوا في نفس اللحظة.',
              players: options,
              colorOf: (GhamzaPlayer p) =>
                  GhamzaColors.seatColor(game.players.indexOf(p)),
              selected: accusers,
              onPick: (GhamzaPlayer player) {
                if (pickingAccusers) {
                  setSheetState(() => accusers.add(player));
                  return;
                }
                setSheetState(() => targets.add(player));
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
      builder: (BuildContext context) => _GhamzaDialog(
        title: title,
        body: body,
        confirmLabel: 'تمام',
        danger: result.kind != GhamzaAccusationKind.caught,
      ),
    );
    onAccusationClosed();
  }
}

/// The circle: a warm mat in the middle, one cushion and blob per player.
class _Table extends StatelessWidget {
  const _Table({required this.game, required this.onTapPlayer});

  final GhamzaGame game;
  final void Function(GhamzaPlayer player) onTapPlayer;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final double size = min(constraints.maxWidth, constraints.maxHeight);
        final double radius = size * 0.355;
        final double matSize = size * 0.40;
        const double seatW = 74;
        const double seatH = 88;
        final Offset center = Offset(size / 2, size / 2);

        return SizedBox(
          width: size,
          height: size,
          child: Stack(
            children: <Widget>[
              Positioned(
                left: center.dx - matSize / 2,
                top: center.dy - matSize / 2,
                child: _Mat(size: matSize),
              ),
              for (int i = 0; i < game.players.length; i++)
                _seat(
                  game.players[i],
                  i,
                  center,
                  radius,
                  seatW,
                  seatH,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _seat(
    GhamzaPlayer player,
    int index,
    Offset center,
    double radius,
    double seatW,
    double seatH,
  ) {
    final double angle = -pi / 2 + (2 * pi * index) / game.players.length;
    final double x = center.dx + radius * cos(angle) - seatW / 2;
    final double y = center.dy + radius * sin(angle) - seatH / 2;
    final Color color = GhamzaColors.seatColor(index);

    return Positioned(
      left: x,
      top: y,
      child: GestureDetector(
        onTap: player.isAlive ? () => onTapPlayer(player) : null,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: seatW,
          height: seatH,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GhamzaCharacter(
                color: color,
                size: 44,
                isOut: player.isOut,
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: player.isOut
                      ? GhamzaColors.surfaceSunk
                      : GhamzaColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: GhamzaColors.surfaceEdge),
                ),
                child: Text(
                  player.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GhamzaType.caption.copyWith(
                    fontSize: 10.5,
                    color: player.isOut
                        ? GhamzaColors.textMuted
                        : GhamzaColors.textPrimary,
                    decoration: player.isOut
                        ? TextDecoration.lineThrough
                        : TextDecoration.none,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mat extends StatelessWidget {
  const _Mat({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.12),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[GhamzaColors.mat, GhamzaColors.matDeep],
        ),
        border: Border.all(color: GhamzaColors.matEdge, width: 2),
        boxShadow: GhamzaColors.softShadow,
      ),
      child: Center(
        child: Container(
          width: size * 0.74,
          height: size * 0.74,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(size * 0.09),
            border: Border.all(
              color: GhamzaColors.accentGlow.withValues(alpha: 0.22),
              width: 1.4,
            ),
          ),
          child: Center(
            child: Icon(
              Icons.visibility_rounded,
              size: size * 0.22,
              color: GhamzaColors.accentGlow.withValues(alpha: 0.30),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// End
// ---------------------------------------------------------------------------

class _EndView extends StatelessWidget {
  const _EndView({
    required this.game,
    required this.onPlayAgain,
    required this.onExit,
  });

  final GhamzaGame game;
  final VoidCallback onPlayAgain;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final bool innocents = game.outcome == GhamzaOutcome.innocentsWin;
    final List<String> killerNames = game.killers
        .map((GhamzaPlayer p) => p.name)
        .toList(growable: false);
    final String names = killerNames.join(' و ');
    final bool timeUp = game.outcome == GhamzaOutcome.timeUp;
    final String title = innocents
        ? 'الأبرياء كسبوا'
        : timeUp
        ? 'خلص الوقت'
        : killerNames.length > 1
        ? 'القتلة كسبوا'
        : 'القاتل كسب';
    // A killer caught by the accusation and a killer thrown out with the wrong
    // one are not the same story, so the line says which happened.
    final List<String> caught = game.caughtKillers
        .map((GhamzaPlayer p) => p.name)
        .toList(growable: false);
    final List<String> thrownOut = game.thrownOutKillers
        .map((GhamzaPlayer p) => p.name)
        .toList(growable: false);
    final String caughtLine = <String>[
      if (caught.isNotEmpty)
        'مسكتوا ${caught.join(' و ')}، '
            '${caught.length > 1 ? 'القتلة' : 'القاتل'}.',
      if (thrownOut.isNotEmpty) 'الاتهام الغلط طلّع ${thrownOut.join(' و ')}.',
    ].join(' ');
    final String subtitle = innocents
        ? (caughtLine.isEmpty
              ? 'مسكتوا $names، ${killerNames.length > 1 ? 'القتلة' : 'القاتل'}.'
              : caughtLine)
        : timeUp
        ? 'الوقت خلص قبل ما حد ينكشف، '
              '${killerNames.length > 1 ? 'والقتلة كانوا' : 'والقاتل كان'} $names.'
        : '${killerNames.length > 1 ? 'القتلة كانوا' : 'القاتل كان'} $names.';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
      child: Column(
        children: <Widget>[
          const Spacer(),
          GhamzaCharacter(
            color: innocents ? GhamzaColors.accent : GhamzaColors.danger,
            size: 96,
            isKiller: !innocents,
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: GhamzaType.display.copyWith(fontSize: 34),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: GhamzaType.body,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 22),
          GhamzaPaper(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
            child: Row(
              children: <Widget>[
                const Icon(
                  Icons.visibility_rounded,
                  color: GhamzaColors.accent,
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'ديروا بالكم، الغمزة الجاية ممكن تكون لك.',
                    style: GhamzaType.subtitle.copyWith(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
          const Spacer(),
          GhamzaPrimaryButton(
            label: 'العبوا تاني',
            icon: Icons.refresh_rounded,
            onPressed: onPlayAgain,
          ),
          const SizedBox(height: 10),
          GhamzaGhostButton(
            label: 'لاعبين جدد',
            icon: Icons.group_add_rounded,
            onPressed: onExit,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared bits
// ---------------------------------------------------------------------------

/// A titled dialog in غمزة's paper look.
class _GhamzaDialog extends StatelessWidget {
  const _GhamzaDialog({
    required this.title,
    required this.body,
    required this.confirmLabel,
    this.cancelLabel,
    this.danger = false,
  });

  final String title;
  final String body;
  final String confirmLabel;
  final String? cancelLabel;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 26),
        child: GhamzaPaper(
          padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(title, style: GhamzaType.title, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(body, style: GhamzaType.body, textAlign: TextAlign.center),
              const SizedBox(height: 18),
              GhamzaPrimaryButton(
                label: confirmLabel,
                color: danger
                    ? GhamzaColors.danger
                    : GhamzaColors.accent,
                onPressed: () => Navigator.of(context).pop(true),
              ),
              if (cancelLabel != null) ...<Widget>[
                const SizedBox(height: 8),
                GhamzaGhostButton(
                  label: cancelLabel!,
                  onPressed: () => Navigator.of(context).pop(false),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A bottom sheet that lists players to pick from.
class _PlayerPickerSheet extends StatelessWidget {
  const _PlayerPickerSheet({
    required this.title,
    required this.subtitle,
    required this.players,
    required this.colorOf,
    this.selected = const <GhamzaPlayer>[],
    this.onPick,
    this.onDone,
  });

  final String title;
  final String subtitle;
  final List<GhamzaPlayer> players;
  final Color Function(GhamzaPlayer player) colorOf;
  final List<GhamzaPlayer> selected;
  final void Function(GhamzaPlayer player)? onPick;
  final VoidCallback? onDone;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Container(
        margin: const EdgeInsets.all(10),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        decoration: BoxDecoration(
          color: GhamzaColors.surface,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: GhamzaColors.surfaceEdge),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(title, style: GhamzaType.title.copyWith(fontSize: 20)),
            const SizedBox(height: 4),
            Text(subtitle, style: GhamzaType.body.copyWith(fontSize: 13)),
            const SizedBox(height: 12),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.5,
              ),
              child: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    for (final GhamzaPlayer player in players)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: selected.contains(player)
                              ? GhamzaColors.selectedTint
                              : GhamzaColors.surfaceSunk,
                          borderRadius: BorderRadius.circular(18),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () {
                              if (onPick != null) {
                                onPick!(player);
                              } else {
                                Navigator.of(context).pop(player);
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              child: Row(
                                children: <Widget>[
                                  GhamzaCharacter(
                                    color: colorOf(player),
                                    size: 30,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      player.name,
                                      style: GhamzaType.body.copyWith(
                                        color: GhamzaColors.textPrimary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  if (selected.contains(player))
                                    const Icon(
                                      Icons.check_circle_rounded,
                                      size: 20,
                                      color: GhamzaColors.accent,
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (onDone != null) ...<Widget>[
              const SizedBox(height: 6),
              GhamzaPrimaryButton(label: 'أشروا دلوقتي', onPressed: onDone),
            ],
          ],
        ),
      ),
    );
  }
}

/// The knife over the killer's card.
class _KnifePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double w = size.width;
    final double h = size.height;
    final Paint blade = Paint()..color = GhamzaColors.knifeBlade;
    final Path bladePath = Path()
      ..moveTo(w * 0.12, h * 0.62)
      ..lineTo(w * 0.66, h * 0.16)
      ..quadraticBezierTo(w * 0.80, h * 0.10, w * 0.74, h * 0.28)
      ..lineTo(w * 0.34, h * 0.74)
      ..close();
    canvas.drawPath(bladePath, blade);
    final Paint handle = Paint()
      ..color = GhamzaColors.knifeHandle
      ..strokeWidth = w * 0.11
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.30, h * 0.72),
      Offset(w * 0.12, h * 0.90),
      handle,
    );
    canvas.drawPath(
      bladePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.02
        ..color = GhamzaColors.knifeShadow,
    );
  }

  @override
  bool shouldRepaint(_KnifePainter oldDelegate) => false;
}

/// The round clock. It ticks in the round header, turns red with the seconds
/// showing in the last minute, and hands the round to the killers at zero.
class _RoundClock extends StatefulWidget {
  const _RoundClock({required this.limit, required this.onTimeUp});

  final Duration limit;
  final VoidCallback onTimeUp;

  @override
  State<_RoundClock> createState() => _RoundClockState();
}

class _RoundClockState extends State<_RoundClock> {
  late int _remaining = widget.limit.inSeconds;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
      if (!mounted) return;
      setState(() {
        if (_remaining > 0) _remaining -= 1;
      });
      if (_remaining <= 0) {
        timer.cancel();
        widget.onTimeUp();
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int minutes = _remaining ~/ 60;
    final int seconds = _remaining % 60;
    final bool urgent = _remaining <= 60;
    final Color color = urgent ? GhamzaColors.danger : GhamzaColors.accent;
    final String label =
        '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: urgent ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.timer_outlined, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: GhamzaType.label.copyWith(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
