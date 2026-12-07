import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'ghamza_theme.dart';

/// Shared غمزة widgets: the ones the pass-the-phone screen and the online
/// screen both render, in one place, so the two modes can never drift apart
/// visually. Every painter and layout here is the live build's own code
/// (lib/ghamza/ghamza_game_screen.dart), moved, not redrawn: the hood, the
/// faces, the knife, the table, the role card, the clock and the end screen
/// are the frames Salma shipped on main.
///
/// The widgets are generalized over [GhamzaSeatView] instead of the local
/// engine's player type, so the online screen can feed them from the
/// server state without ever touching the local engine.

/// One seat on the table: the smallest thing the table and the picker both
/// render. The colour is the seat colour ([GhamzaColors.seatColor]), never
/// the role: the killer is NOT colour-coded.
class GhamzaSeatView {
  const GhamzaSeatView({
    required this.id,
    required this.name,
    required this.color,
    this.isOut = false,
  });

  final String id;
  final String name;
  final Color color;
  final bool isOut;

  @override
  bool operator ==(Object other) =>
      other is GhamzaSeatView && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// The revealed role: innocent or killer, with the knife above the killer
/// and the fellow killers named on a killer's card (killers know each
/// other). The innocent card is the success green, the killer card is the
/// danger red — the same gradients the live build ships.
class GhamzaRoleCard extends StatelessWidget {
  const GhamzaRoleCard({
    super.key,
    required this.isKiller,
    this.otherKillers = const <String>[],
  });

  final bool isKiller;

  /// The other killers, when the round has more than one. Killers know each
  /// other, so a killer's card names them.
  final List<String> otherKillers;

  @override
  Widget build(BuildContext context) {
    final Color base = isKiller ? GhamzaColors.danger : GhamzaColors.accent;
    final String title = isKiller ? 'قاتل' : 'بريء';
    final String body = isKiller
        ? 'غمز على اللي انت عايزه من غير ما حد ياخد باله. الشطارة إنك ما تنكشفش.'
        : 'متغمزش حد. راقب عيون اللي حواليك، وارفع إيدك لو عرفت القاتل.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isKiller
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
          if (isKiller) ...<Widget>[
            SizedBox(
              width: 54,
              height: 54,
              child: CustomPaint(painter: GhamzaKnifePainter()),
            ),
            const SizedBox(height: 6),
          ],
          GhamzaCharacter(
            color: Colors.white,
            size: isKiller ? 74 : 84,
            isKiller: isKiller,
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
          if (isKiller && otherKillers.isNotEmpty) ...<Widget>[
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

/// Face-down role card: the player's name and the tap prompt.
class GhamzaHiddenCard extends StatelessWidget {
  const GhamzaHiddenCard({
    super.key,
    required this.playerName,
    required this.seatColor,
  });

  final String playerName;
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
            playerName,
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

/// The circle: a mat in the middle, one hooded seat per player around it.
/// Out players slump grey with X eyes and a struck-through name; tapping a
/// live seat calls [onTapSeat] (the pass-the-phone screen asks "اتغمز؟",
/// the online screen never taps another player's seat).
class GhamzaTable extends StatelessWidget {
  const GhamzaTable({super.key, required this.seats, this.onTapSeat});

  final List<GhamzaSeatView> seats;
  final void Function(GhamzaSeatView seat)? onTapSeat;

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
                child: GhamzaMat(size: matSize),
              ),
              for (int i = 0; i < seats.length; i++)
                _seat(seats[i], i, center, radius, seatW, seatH),
            ],
          ),
        );
      },
    );
  }

  Widget _seat(
    GhamzaSeatView seat,
    int index,
    Offset center,
    double radius,
    double seatW,
    double seatH,
  ) {
    final double angle = -pi / 2 + (2 * pi * index) / seats.length;
    final double x = center.dx + radius * cos(angle) - seatW / 2;
    final double y = center.dy + radius * sin(angle) - seatH / 2;

    return Positioned(
      left: x,
      top: y,
      child: GestureDetector(
        onTap: seat.isOut || onTapSeat == null
            ? null
            : () => onTapSeat!(seat),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: seatW,
          height: seatH,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GhamzaCharacter(
                color: seat.color,
                size: 44,
                isOut: seat.isOut,
              ),
              const SizedBox(height: 3),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: seat.isOut
                      ? GhamzaColors.surfaceSunk
                      : GhamzaColors.surface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: GhamzaColors.surfaceEdge),
                ),
                child: Text(
                  seat.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: GhamzaType.caption.copyWith(
                    fontSize: 10.5,
                    color: seat.isOut
                        ? GhamzaColors.textMuted
                        : GhamzaColors.textPrimary,
                    decoration: seat.isOut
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

/// The mat in the middle of the table.
class GhamzaMat extends StatelessWidget {
  const GhamzaMat({super.key, required this.size});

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

/// A titled dialog in غمزة's paper look.
class GhamzaDialog extends StatelessWidget {
  const GhamzaDialog({
    super.key,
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
                color: danger ? GhamzaColors.danger : GhamzaColors.accent,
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

/// A bottom sheet that lists players to pick from. With [onPick] every tap
/// reports the seat and the sheet stays open (the accusation flow collects
/// two picks); without it, a tap pops the picked seat (the winked-player
/// picker). [onDone] adds the confirm button once the picks are complete.
class GhamzaPlayerPickerSheet extends StatelessWidget {
  const GhamzaPlayerPickerSheet({
    super.key,
    required this.title,
    required this.subtitle,
    required this.players,
    this.selected = const <GhamzaSeatView>[],
    this.onPick,
    this.onDone,
    this.doneLabel = 'أشروا دلوقتي',
  });

  final String title;
  final String subtitle;
  final List<GhamzaSeatView> players;
  final List<GhamzaSeatView> selected;
  final void Function(GhamzaSeatView player)? onPick;
  final VoidCallback? onDone;
  final String doneLabel;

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
                    for (final GhamzaSeatView player in players)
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
                                    color: player.color,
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
              GhamzaPrimaryButton(label: doneLabel, onPressed: onDone),
            ],
          ],
        ),
      ),
    );
  }
}

/// The knife over the killer's card.
class GhamzaKnifePainter extends CustomPainter {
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
  bool shouldRepaint(GhamzaKnifePainter oldDelegate) => false;
}

/// The round clock. It ticks in the round header, turns red with the seconds
/// showing in the last minute, and hands the round to the killers at zero.
///
/// Pass-the-phone passes [onTimeUp]: the local engine decides the round.
/// Online passes nothing: the server owns the clock and the state flips to
/// finished on its own — this clock is display only, and it re-syncs to the
/// server's remaining time whenever a fresh state arrives (a drift of more
/// than 2s resets the local count).
class GhamzaRoundClock extends StatefulWidget {
  const GhamzaRoundClock({super.key, required this.remaining, this.onTimeUp});

  /// Time left when this clock (re)starts.
  final Duration remaining;
  final VoidCallback? onTimeUp;

  @override
  State<GhamzaRoundClock> createState() => _GhamzaRoundClockState();
}

class _GhamzaRoundClockState extends State<GhamzaRoundClock> {
  late int _remaining = widget.remaining.inSeconds;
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
        widget.onTimeUp?.call();
      }
    });
  }

  @override
  void didUpdateWidget(GhamzaRoundClock oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The server's remaining time is the truth: re-sync when it disagrees
    // with the local count by more than a tick, and restart the ticker if
    // a fresh round handed us time after a zero.
    final int fresh = widget.remaining.inSeconds;
    if ((fresh - _remaining).abs() > 2) {
      setState(() => _remaining = fresh);
      if (fresh > 0 && _ticker?.isActive != true) {
        _ticker?.cancel();
        _ticker = Timer.periodic(const Duration(seconds: 1), (Timer timer) {
          if (!mounted) return;
          setState(() {
            if (_remaining > 0) _remaining -= 1;
          });
          if (_remaining <= 0) {
            timer.cancel();
            widget.onTimeUp?.call();
          }
        });
      }
    }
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

/// The end screen: who won, which killers were caught and which went out
/// with a wrong accusation, and the closing line. The same screen in both
/// modes; online also names the players who left mid-game.
class GhamzaEndView extends StatelessWidget {
  const GhamzaEndView({
    super.key,
    required this.innocentsWon,
    required this.timeUp,
    required this.killerNames,
    required this.caughtNames,
    required this.thrownOutNames,
    this.leftNames = const <String>[],
    required this.onPlayAgain,
    required this.onExit,
  });

  final bool innocentsWon;
  final bool timeUp;
  final List<String> killerNames;
  final List<String> caughtNames;
  final List<String> thrownOutNames;
  final List<String> leftNames;
  final VoidCallback onPlayAgain;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final String names = killerNames.join(' و ');
    final String title = innocentsWon
        ? 'الأبرياء كسبوا'
        : timeUp
        ? 'خلص الوقت'
        : killerNames.length > 1
        ? 'القتلة كسبوا'
        : 'القاتل كسب';
    // A killer caught by the accusation and a killer thrown out with the
    // wrong one are not the same story, so the line says which happened.
    final String caughtLine = <String>[
      if (caughtNames.isNotEmpty)
        'مسكتوا ${caughtNames.join(' و ')}، '
            '${caughtNames.length > 1 ? 'القتلة' : 'القاتل'}.',
      if (thrownOutNames.isNotEmpty)
        'الاتهام الغلط طلّع ${thrownOutNames.join(' و ')}.',
      if (leftNames.isNotEmpty) 'ساب اللعبة: ${leftNames.join(' و ')}.',
    ].join(' ');
    final String subtitle = innocentsWon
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
            color: innocentsWon ? GhamzaColors.accent : GhamzaColors.danger,
            size: 96,
            isKiller: !innocentsWon,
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
