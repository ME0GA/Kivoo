// KIVOO_UNO_TABLE: the UNO game surface.
//
// Presentation only. Every value and every action comes from UnoGameScreen;
// this widget draws the table: opponent hand as fanned backs, discard pile
// with the real top card, draw stack, the current colour washing the felt,
// and a fanned hand along the bottom.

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
  final bool Function(Map<String, dynamic>) isPlayable;
  final void Function(Map<String, dynamic>) onPlay;
  final VoidCallback onDraw;
  final void Function(String) onReaction;
  final VoidCallback onRematch;
  final VoidCallback onLeave;
  final List<String> reactions;

  Color get _ink => isDarkMode ? Colors.white : const Color(0xFF101828);
  Color get _inkSoft =>
      isDarkMode ? Colors.white70 : const Color(0xFF475467);

  String get _yourTurn => isArabic ? 'Ø¯ÙØ±Ù' : 'Your turn';
  String get _theirTurn => isArabic ? 'Ø¯ÙØ± Ø§ÙØ®ØµÙ' : 'Opponent\'s turn';
  String get _cardsWord => isArabic ? 'ÙØ§Ø±Øª' : 'cards';
  String get _drawWord => isArabic ? 'Ø§ÙØ³Ø­Ø¨' : 'Draw';

  @override
  Widget build(BuildContext context) {
    final tint = UnoFaceColors.of(currentColor);
    final finished = status == 'finished';
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: isDarkMode
              ? const <Color>[
                  Color(0xFF12233A),
                  Color(0xFF0C1727),
                  Color(0xFF070F1A),
                ]
              : const <Color>[
                  Color(0xFFEDF4FC),
                  Color(0xFFDDE9F7),
                  Color(0xFFD2E1F2),
                ],
        ),
      ),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 1.05,
                    colors: <Color>[
                      tint.withValues(alpha: isDarkMode ? 0.34 : 0.26),
                      tint.withValues(alpha: 0.06),
                      Colors.transparent,
                    ],
                    stops: const <double>[0.0, 0.55, 1.0],
                  ),
                ),
              ),
            ),
          ),
          Column(
            children: <Widget>[
              _opponentStrip(),
              Expanded(child: _centre(context)),
              _turnPill(),
              _handFan(),
              _bottomBar(),
            ],
          ),
          if (finished) _resultOverlay(),
          if (opponentLeft && !finished) _notice(),
        ],
      ),
    );
  }

  Widget _opponentStrip() {
    final backs = math.min(opponentCount, 7);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 2),
      child: Row(
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                opponentName,
                style: TextStyle(
                  color: _ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '$opponentCount $_cardsWord',
                style: TextStyle(
                  color: _inkSoft,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const Spacer(),
          SizedBox(
            height: 46,
            width: 36.0 + (backs - 1) * 14.0,
            child: Stack(
              children: <Widget>[
                for (var i = 0; i < backs; i++)
                  Positioned(
                    left: i * 14.0,
                    top: 4,
                    child: Transform.rotate(
                      angle: (i - (backs - 1) / 2) * 0.05,
                      child: const UnoCardBack(width: 30),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _centre(BuildContext context) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final big = math.min(c.maxWidth * 0.30, 108.0);
        final small = big * 0.72;
        return Center(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              GestureDetector(
                onTap: canAct ? onDraw : null,
                child: Stack(
                  children: <Widget>[
                    for (var i = 2; i >= 0; i--)
                      Positioned(
                        left: i * 4.0,
                        top: i * 4.0,
                        child: UnoCardBack(width: small),
                      ),
                    SizedBox(
                      width: small + 10,
                      height: small * 1.42 + 10,
                      child: Align(
                        alignment: Alignment.bottomRight,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.55),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '$drawCount',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(width: big * 0.34),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (Widget child, Animation<double> a) {
                  return FadeTransition(
                    opacity: a,
                    child: ScaleTransition(
                      scale: Tween<double>(begin: 0.86, end: 1).animate(a),
                      child: child,
                    ),
                  );
                },
                child: Transform.rotate(
                  key: ValueKey<String>('$topColor-$topValue'),
                  angle: 0.05,
                  child: UnoCardFace(
                    color: topColor,
                    value: topValue,
                    width: big,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _turnPill() {
    final mine = canAct;
    return TweenAnimationBuilder<double>(
      key: ValueKey<bool>(mine),
      tween: Tween<double>(begin: 0.82, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutBack,
      builder: (BuildContext context, double v, Widget? child) {
        return Transform.scale(scale: v, child: child);
      },
      child: Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        decoration: BoxDecoration(
          color: mine
              ? const Color(0xFF2FA84F).withValues(alpha: 0.22)
              : Colors.black.withValues(alpha: 0.20),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: mine
                ? const Color(0xFF2FA84F).withValues(alpha: 0.7)
                : Colors.white.withValues(alpha: 0.10),
          ),
        ),
        child: Text(
          mine ? _yourTurn : _theirTurn,
          style: TextStyle(
            color: mine ? const Color(0xFF34D399) : _inkSoft,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      ),
    );
  }

  Widget _handFan() {
    return SizedBox(
      height: 132,
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints c) {
          final n = myHand.length;
          if (n == 0) {
            return Center(
              child: Text(
                isArabic ? 'ÙØ§ ÙØ±ÙØª' : 'No cards',
                style: TextStyle(color: _inkSoft),
              ),
            );
          }
          final cardW = n > 8 ? 52.0 : (n > 6 ? 58.0 : 66.0);
          final usable = math.max(c.maxWidth - 32 - cardW, 0.0);
          final step = n <= 1 ? 0.0 : math.min(cardW * 0.66, usable / (n - 1));
          final total = cardW + step * (n - 1);
          final startX = math.max((c.maxWidth - total) / 2, 8.0);
          return TweenAnimationBuilder<double>(
            key: ValueKey<int>(n),
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            builder: (BuildContext context, double v, Widget? child) {
              return Opacity(
                opacity: v,
                child: Transform.translate(
                  offset: Offset(0, (1 - v) * 34),
                  child: child,
                ),
              );
            },
            child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              for (var i = 0; i < n; i++)
                Positioned(
                  left: startX + step * i,
                  top: 14,
                  child: Transform.rotate(
                    angle: (i - (n - 1) / 2) * 0.022,
                    child: _handCard(myHand[i], cardW),
                  ),
                ),
            ],
            ),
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
        opacity: playable ? 1 : 0.74,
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
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
      child: Row(
        children: <Widget>[
          for (final emoji in reactions.take(4))
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => onReaction(emoji),
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.22),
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
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFE5322D),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Text(
                'UNO!',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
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
        color: Colors.black.withValues(alpha: 0.62),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                isArabic
                    ? 'Ø§ÙØªÙØª Ø§ÙÙØ¹Ø¨Ø©'
                    : 'Game over',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isArabic ? 'Ø§ÙÙØ§Ø¦Ø²: $winnerName' : 'Winner: $winnerName',
                style: const TextStyle(
                  color: Color(0xFF34D399),
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  ElevatedButton(
                    onPressed: onRematch,
                    child: Text(isArabic ? 'ÙØ¹Ø¨Ø© Ø¬Ø¯ÙØ¯Ø©' : 'Rematch'),
                  ),
                  const SizedBox(width: 10),
                  TextButton(
                    onPressed: onLeave,
                    child: Text(
                      isArabic ? 'Ø®Ø±ÙØ¬' : 'Leave',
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
      top: 72,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          isArabic ? 'Ø®ØµÙÙ Ø®Ø±Ø¬ ÙÙ Ø§ÙØºØ±ÙØ©' : 'Your opponent left the room',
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
}
