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
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: Image.asset(card.plate, fit: BoxFit.fill),
        ),
        Positioned(
          left: kPoolModeCardBallRect.left * s,
          top: kPoolModeCardBallRect.top * s,
          width: kPoolModeCardBallRect.width * s,
          height: kPoolModeCardBallRect.height * s,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: const Color(0x889B5CFF),
                      blurRadius: 18 * s,
                      spreadRadius: 2 * s,
                    ),
                    BoxShadow(
                      color: const Color(0x66FFC64A),
                      blurRadius: 7 * s,
                      spreadRadius: 0.5 * s,
                    ),
                  ],
                ),
              ),
              Image.asset(
                card.ball,
                fit: BoxFit.fill,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
