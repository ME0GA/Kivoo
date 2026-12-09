import 'package:flutter/material.dart';

/// One of the hub's four mode cards, as a slot rather than a picture.
///
/// A card is two layers at fixed rects inside the card's own box: the plate
/// (Muse's card art, no ball in it) and the ball, which is its own 300x300
/// file with alpha and a soft shadow, drawn at [kPoolModeCardBallRect] on top.
/// Swapping a plate or a ball never moves the card.
class PoolModeCard {
  const PoolModeCard({
    required this.label,
    required this.dest,
    required this.plate,
    required this.ball,
    required this.width,
    required this.gap,
  });

  final String label;
  final String dest;
  final String plate;
  final String ball;

  /// The card's own width in reference px, taken from the row Muse drew.
  ///
  /// Her four plates are not one width (291 to 353 reference px), so the row
  /// is not a fixed pitch and a uniform slot would squeeze three of them.
  final double width;

  /// The space after this card in her row, also in reference px.
  final double gap;
}

/// The row's height in reference px.
///
/// All four plates are 436 px tall at 2x and every card is drawn at the same
/// scale, so one height serves all of them. The hub composes on a 1600x695
/// box that reaches the screen with a 3.4% vertical stretch, so a plate keeps
/// its own aspect at this height rather than at width * 436 / fileWidth.
const double kPoolModeCardHeight = 203.8;

/// Where a ball sits inside that box, in the box's own coordinates.
///
/// Taken off Muse's canvas, on the cue ball, whose disc is the easiest to
/// measure: 82 canvas px across with its left edge 17 px in from the card's
/// left frame and its centre 111 px below the card's top. Converted to
/// reference px that is a body 82.1 px across at a centre of (57.6, 107.3),
/// so the body's top left is (16.5, 66.3) - the ball overlaps the left frame,
/// as hers does.
///
/// Her ball files are 300x300 with the shadow inside them, so the file edge is
/// not the ball edge. Measured alpha: the body (alpha > 12, shadow included)
/// is 226x227 px at (38,26). Scaling that body to 82.1 reference px is a
/// factor of 0.3633, which makes the drawn file 109.0 px square, and the body
/// sits 13.8 x 9.4 px inside the file.
const Rect kPoolModeCardBallRect = Rect.fromLTWH(2.7, 56.9, 109.0, 109.0);

/// The four slots, in the row's own order.
const List<PoolModeCard> kPoolModeCards = <PoolModeCard>[
  PoolModeCard(
    label: '1v1',
    dest: 'duel',
    plate: 'assets/muse/cards/card_1v1.png',
    ball: 'assets/muse/cards/ball_1.png',
    // Her canvas: x 171..490, gap 21 after it.
    width: 320.4,
    gap: 21.0,
  ),
  PoolModeCard(
    label: 'Tournament',
    dest: 'tournament',
    plate: 'assets/muse/cards/card_tournament.png',
    ball: 'assets/muse/cards/ball_8.png',
    // Her canvas: x 512..852, gap 20 after it.
    width: 341.4,
    gap: 20.0,
  ),
  PoolModeCard(
    label: 'Practice',
    dest: 'practice',
    plate: 'assets/muse/cards/card_practice.png',
    ball: 'assets/muse/cards/ball_cue.png',
    // Her canvas: x 873..1213, gap 21 after it.
    width: 341.4,
    gap: 21.0,
  ),
  PoolModeCard(
    label: 'Challenge',
    dest: 'challenge',
    plate: 'assets/muse/cards/card_challenge.png',
    ball: 'assets/muse/cards/ball_9.png',
    // Her canvas: x 1235..1516, the row's last card.
    width: 282.4,
    gap: 0,
  ),
];

/// Draws one slot: the plate, then its ball on top.
///
/// [s] is the hub's own scale, so the two layers are placed in the same
/// reference coordinates whatever the screen size.
class PoolModeCardSlot extends StatelessWidget {
  const PoolModeCardSlot({super.key, required this.card, required this.s});

  final PoolModeCard card;
  final double s;

  @override
  Widget build(BuildContext context) {
    final Color accent = switch (card.dest) {
      'duel' => const Color(0xFF9B5CFF),
      'tournament' => const Color(0xFFFFC64A),
      'practice' => const Color(0xFFB88AFF),
      _ => const Color(0xFFE7D5FF),
    };

    final String subtitle = switch (card.dest) {
      'duel' => 'PLAY ONLINE',
      'tournament' => 'COMPETE & WIN',
      'practice' => 'IMPROVE YOUR SKILLS',
      _ => 'TAKE THE CHALLENGE',
    };

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16 * s),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF302044),
            Color(0xFF170D25),
            Color(0xFF090610),
          ],
        ),
        border: Border.all(
          color: accent.withValues(alpha: 0.75),
          width: 1.3 * s,
        ),
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.20),
            blurRadius: 18 * s,
            spreadRadius: 1 * s,
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.65),
            blurRadius: 12 * s,
            offset: Offset(0, 5 * s),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -35 * s,
            top: -55 * s,
            width: 180 * s,
            height: 180 * s,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    accent.withValues(alpha: 0.30),
                    accent.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 14 * s,
            top: 14 * s,
            child: Container(
              width: 4 * s,
              height: 34 * s,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(5 * s),
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.65),
                    blurRadius: 9 * s,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 128 * s,
            right: 12 * s,
            top: 62 * s,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  card.label.toUpperCase(),
                  maxLines: 1,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 23 * s,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                SizedBox(height: 7 * s),
                Text(
                  subtitle,
                  maxLines: 1,
                  style: TextStyle(
                    color: accent,
                    fontSize: 9.5 * s,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.0,
                  ),
                ),
                SizedBox(height: 15 * s),
                Container(
                  width: 55 * s,
                  height: 2 * s,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: kPoolModeCardBallRect.left * s,
            top: kPoolModeCardBallRect.top * s,
            width: kPoolModeCardBallRect.width * s,
            height: kPoolModeCardBallRect.height * s,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: accent.withValues(alpha: 0.55),
                        blurRadius: 18 * s,
                        spreadRadius: 2 * s,
                      ),
                    ],
                  ),
                ),
                Image.asset(card.ball, fit: BoxFit.fill),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
