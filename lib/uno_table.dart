// KIVOO_UNO_TABLE: the UNO game surface.
//
// Presentation only. Every value and every action comes from UnoGameScreen;
// this widget draws the table: felt with depth and a rim, the opponent plate
// and their hand, the discard pile as the anchor with the current colour
// ringed around it, the draw stack, and a full-width fanned hand.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'uno_card_face.dart';

class UnoTable extends StatelessWidget {
  const UnoTable({
    super.key,
    required this.isArabic,
    required this.isDarkMode,
    required this.myName,
    required this.opponentName,
    required this.opponentCount,
    required this.myHand,
    required this.topColor,
    required this.topValue,
    required this.currentColor,
    required this.drawCount,
    required this.canAct,
    required this.status,
    required this.winnerName,
    required this.opponentLeft,
    required this.isPlayable,
    required this.onPlay,
    required this.onDraw,
    required this.onReaction,
    required this.onRematch,
    required this.onLeave,
    required this.reactions,
    this.opponentGone = false,
    this.onFindNewOpponent,
  });

  final bool isArabic;
  final bool isDarkMode;
  final String myName;
  final String opponentName;
  final int opponentCount;
  final List<Map<String, dynamic>> myHand;
  final String topColor;
  final String topValue;
  final String currentColor;
  final int drawCount;
  final bool canAct;
  final String status;
  final String winnerName;
  final bool opponentLeft;

  /// True once the opponent leaving is confirmed (not a transient stream
  /// lag) or the room status is 'abandoned': the game can no longer
  /// continue, so the board is replaced by the end-state overlay below
  /// instead of sitting stuck on "Your turn".
  final bool opponentGone;

  /// Opens a fresh room search after the opponent left. Null keeps the
  /// overlay's "find new opponent" button hidden.
  final VoidCallback? onFindNewOpponent;
  final bool Function(Map<String, dynamic>) isPlayable;
  final void Function(Map<String, dynamic>) onPlay;
  final VoidCallback onDraw;
  final void Function(String) onReaction;
  final VoidCallback onRematch;
  final VoidCallback onLeave;
  final List<String> reactions;

  Color get _inkSoft => Colors.white70;

  String get _yourTurn => isArabic ? 'دورك' : 'Your turn';
  String get _theirTurn => isArabic ? 'دور الخصم' : 'Their turn';
  String get _cardsWord => isArabic ? 'كارت' : 'cards';

  @override
  Widget build(BuildContext context) {
    final tint = UnoFaceColors.of(currentColor);
    final finished = status == 'finished';
    return Container(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(0, -0.1),
          radius: 1.1,
          colors: <Color>[
            Color(0xFF1B6B4A),
            Color(0xFF12503A),
            Color(0xFF08281E),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: _FeltPainter(tint: tint)),
            ),
          ),
          Column(
            children: <Widget>[
              _opponentPlate(),
              Expanded(child: _playArea(tint)),
              _handFan(),
              _bottomBar(),
            ],
          ),
          if (finished) _resultOverlay(),
          if (opponentLeft && !finished) _notice(),
          if (opponentGone && !finished) _opponentLeftOverlay(),
        ],
      ),
    );
  }

  Widget _opponentPlate() {
    final backs = math.min(opponentCount, 7);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 16, 6),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.30),
              borderRadius: BorderRadius.circular(40),
              border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFFE5322D), Color(0xFF1C86D6)],
                    ),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Center(
                    child: Text(
                      opponentName.isEmpty
                          ? '?'
                          : opponentName.substring(0, 1).toUpperCase(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      opponentName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '$opponentCount $_cardsWord',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Spacer(),
          SizedBox(
            height: 66,
            width: 52.0 + (backs - 1) * 20.0,
            child: Stack(
              children: <Widget>[
                for (var i = 0; i < backs; i++)
                  Positioned(
                    left: i * 20.0,
                    top: 4,
                    child: Transform.rotate(
                      angle: (i - (backs - 1) / 2) * 0.06,
                      child: const UnoCardBack(width: 48),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _playArea(Color tint) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final big = math.min(c.maxWidth * 0.34, c.maxHeight * 0.62);
        final card = math.max(big, 96.0);
        final small = card * 0.74;
        return Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Positioned.fill(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(28),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.10),
                      width: 2,
                    ),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.05),
                        Colors.black.withValues(alpha: 0.10),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Container(
              width: card * 1.5,
              height: card * 1.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: <Color>[
                    tint.withValues(alpha: 0.34),
                    tint.withValues(alpha: 0.10),
                    Colors.transparent,
                  ],
                  stops: const <double>[0.55, 0.80, 1.0],
                ),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                GestureDetector(
                  onTap: canAct ? onDraw : null,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey<int>(opponentCount),
                    tween: Tween<double>(begin: 0.92, end: 1),
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutBack,
                    builder: (
                      BuildContext context,
                      double v,
                      Widget? child,
                    ) {
                      return Transform.scale(scale: v, child: child);
                    },
                    child: Stack(
                    children: <Widget>[
                      for (var i = 2; i >= 0; i--)
                        Positioned(
                          left: i * 5.0,
                          top: i * 5.0,
                          child: UnoCardBack(width: small),
                        ),
                      SizedBox(
                        width: small + 12,
                        height: small * 1.42 + 12,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.60),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              '$drawCount',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  ),
                ),
                SizedBox(width: card * 0.30),
                _KivooDrop(
                  key: ValueKey<String>('play-$topColor-$topValue'),
                  durationMs: 320,
                  builder: (
                    BuildContext context,
                    double v,
                    Widget? child,
                  ) {
                    final double spin = topColor == 'wild' ? 0.60 : 0.22;
                    return Opacity(
                      opacity: v.clamp(0.0, 1.0),
                      child: Transform.translate(
                        offset: Offset(0, (1 - v) * 220),
                        child: Transform.rotate(
                          angle: (1 - v) * -spin,
                          child: Transform.scale(
                            scale: 0.84 + 0.16 * v,
                            child: child,
                          ),
                        ),
                      ),
                    );
                  },
                  child: Transform.rotate(
                    angle: 0.05,
                    child: UnoCardFace(
                      color: topColor,
                      value: topValue,
                      width: card,
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              bottom: 10,
              child: _turnBanner(),
            ),
          ],
        );
      },
    );
  }

  Widget _turnBanner() {
    final mine = canAct;
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(mine),
      tween: Tween<double>(begin: 0.84, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      builder: (BuildContext context, double v, Widget? child) {
        return Transform.scale(scale: v, child: child);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 9),
        decoration: BoxDecoration(
          color: mine
              ? const Color(0xFF2FA84F).withValues(alpha: 0.30)
              : Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: mine
                ? const Color(0xFF34D399).withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.14),
            width: 1.5,
          ),
          boxShadow: mine
              ? <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFF34D399).withValues(alpha: 0.35),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Text(
          mine ? _yourTurn : _theirTurn,
          style: TextStyle(
            color: mine ? const Color(0xFF9BF6C0) : Colors.white70,
            fontSize: 15,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.4,
          ),
        ),
      ),
    );
  }

  Widget _handFan() {
    return SizedBox(
      height: 190,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final n = myHand.length;
          if (n == 0) {
            return Center(
              child: Text(
                isArabic ? 'لا كروت' : 'No cards',
                style: TextStyle(color: _inkSoft),
              ),
            );
          }
          final cardW = math.min(
            math.max(c.maxWidth / (n <= 4 ? 4.4 : 6.2), 56.0),
            96.0,
          );
          final usable = math.max(c.maxWidth - 24 - cardW, 0.0);
          final step = n <= 1 ? 0.0 : math.min(cardW * 0.70, usable / (n - 1));
          final total = cardW + step * (n - 1);
          final startX = math.max((c.maxWidth - total) / 2, 12.0);
          // KIVOO_UNO_ANIM_DEAL: every card drops out of the deck into its
          // slot in the fan, staggered left to right, so a deal reads as cards
          // being dealt and a single draw reads as one card arriving.
          return Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              for (var i = 0; i < n; i++)
                Positioned(
                  left: startX + step * i,
                  top: 26 - (canAct && isPlayable(myHand[i]) ? 10 : 0),
                  child: _KivooDrop(
                    key: ValueKey<String>(
                      'hand-$i-${myHand[i]['color']}-${myHand[i]['value']}',
                    ),
                    durationMs: 230,
                    delayMs: i * 45,
                    builder: (
                      BuildContext context,
                      double v,
                      Widget? child,
                    ) {
                      return Opacity(
                        opacity: v,
                        child: Transform.translate(
                          offset: Offset(0, (1 - v) * -170),
                          child: Transform.rotate(
                            angle: (1 - v) * 0.30,
                            child: child,
                          ),
                        ),
                      );
                    },
                    child: Transform.rotate(
                      angle: (i - (n - 1) / 2) * 0.028,
                      child: _handCard(myHand[i], cardW),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _handCard(Map<String, dynamic> card, double width) {
    final playable = canAct && isPlayable(card);
    return GestureDetector(
      onTap: playable ? () => onPlay(card) : null,
      child: Opacity(
        opacity: playable ? 1 : 0.76,
        child: UnoCardFace(
          color: card['color']?.toString() ?? 'wild',
          value: card['value']?.toString() ?? '',
          width: width,
          lifted: playable,
        ),
      ),
    );
  }

  Widget _bottomBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 10),
      child: Row(
        children: <Widget>[
          for (final emoji in reactions.take(4))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => onReaction(emoji),
                child: Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(emoji, style: const TextStyle(fontSize: 15)),
                ),
              ),
            ),
          const Spacer(),
          GestureDetector(
            onTap: () => onReaction('\u{1F525}'),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFE5322D),
                borderRadius: BorderRadius.circular(18),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: const Color(0xFFE5322D).withValues(alpha: 0.45),
                    blurRadius: 16,
                  ),
                ],
              ),
              child: const Text(
                'UNO!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _resultOverlay() {
    return Positioned.fill(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: 1),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
        builder: (BuildContext context, double v, Widget? child) {
          return Opacity(
            opacity: v,
            child: Transform.scale(scale: 0.92 + 0.08 * v, child: child),
          );
        },
        child: Container(
          color: Colors.black.withValues(alpha: 0.66),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  isArabic ? 'انتهت اللعبة' : 'Game over',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isArabic ? 'الفائز: $winnerName' : 'Winner: $winnerName',
                  style: const TextStyle(
                    color: Color(0xFF34D399),
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    ElevatedButton(
                      onPressed: onRematch,
                      child: Text(isArabic ? 'لعبة جديدة' : 'Rematch'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: onLeave,
                      child: Text(
                        isArabic ? 'خروج' : 'Leave',
                        style: const TextStyle(color: Colors.white70),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _notice() {
    return Positioned(
      left: 16,
      right: 16,
      top: 84,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          isArabic ? 'خصمك خرج من الغرفة' : 'Your opponent left the room',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  /// End state for a game the opponent abandoned mid-play. The old
  /// behaviour showed only the small _notice() banner above while the
  /// board stayed on "Your turn" forever, with no way forward. This
  /// overlay covers the board and offers the three ways out: rematch in
  /// this room (the host can start again when someone joins), find a new
  /// opponent, or leave. It is additive: _notice() and the result
  /// overlay are untouched.
  Widget _opponentLeftOverlay() {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.person_off_rounded,
                  size: 52,
                  color: Colors.white70,
                ),
                const SizedBox(height: 14),
                Text(
                  isArabic ? 'خصمك خرج من الغرفة' : 'Your opponent left',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  isArabic
                      ? 'ماينفعش تكمل اللعبة بلاعب واحد. العب تاني في نفس الغرفة، أو دوّر على خصم جديد.'
                      : 'The game can\u2019t continue with one player. Rematch in this room or find a new opponent.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: onRematch,
                    icon: const Icon(Icons.refresh_rounded),
                    label: Text(isArabic ? 'لعبة جديدة' : 'Rematch'),
                  ),
                ),
                const SizedBox(height: 10),
                if (onFindNewOpponent != null)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: onFindNewOpponent,
                      icon: const Icon(Icons.person_search_rounded),
                      label: Text(
                        isArabic ? 'خصم جديد' : 'Find new opponent',
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: const BorderSide(color: Colors.white54),
                      ),
                    ),
                  ),
                if (onFindNewOpponent != null) const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: onLeave,
                  icon: const Icon(Icons.logout_rounded),
                  label: Text(
                    isArabic ? 'خروج' : 'Leave to lobby',
                    style: const TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FeltPainter extends CustomPainter {
  _FeltPainter({required this.tint});

  final Color tint;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.022)
      ..strokeWidth = 1;
    const gap = 26.0;
    for (var x = -size.height; x < size.width; x += gap) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), grid);
    }
    final vignette = Paint()
      ..shader = RadialGradient(
        center: Alignment.center,
        radius: 0.95,
        colors: <Color>[
          Colors.transparent,
          Colors.black.withValues(alpha: 0.34),
        ],
        stops: const <double>[0.55, 1.0],
      ).createShader(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, vignette);
  }

  @override
  bool shouldRepaint(_FeltPainter old) => old.tint != tint;
}


class _KivooDrop extends StatefulWidget {
  const _KivooDrop({
    super.key,
    required this.durationMs,
    this.delayMs = 0,
    required this.builder,
    this.child,
  });

  final int durationMs;
  final int delayMs;
  final Widget Function(BuildContext, double, Widget?) builder;
  final Widget? child;

  @override
  State<_KivooDrop> createState() => _KivooDropState();
}

class _KivooDropState extends State<_KivooDrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.durationMs),
  );

  @override
  void initState() {
    super.initState();
    if (widget.delayMs <= 0) {
      _c.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
        if (mounted) {
          _c.forward();
        }
      });
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (BuildContext context, Widget? child) {
        return widget.builder(
          context,
          Curves.easeOutCubic.transform(_c.value),
          child,
        );
      },
      child: widget.child,
    );
  }
}
