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
    required this.plateSlice,
  });

  final String label;
  final String dest;
  final String plate;
  final String ball;

  /// The nine-slice of the plate's own pixels, in source pixels, so the frame
  /// and its corner carving keep their size while the middle stretches. Each
  /// card is authored to its own width, so each carries its own slice.
  final Rect plateSlice;
}

/// The card's own box, in the reference pixels the hub composes in.
const double kPoolModeCardWidth = 315;
const double kPoolModeCardHeight = 221;

/// Where a ball sits inside that box.
///
/// Taken from Muse's mockup, not from the old cards: the visible ball body is
/// about 80 reference px across, its left edge about 30 px in from the frame,
/// and it sits a touch below the card's centre line.
///
/// Her ball files are 300x300 with the shadow inside them, so the file edge is
/// not the ball edge. Measured alpha on the four files: the body (alpha > 12,
/// shadow included) is 226x227 px at (38,26); the hard core (alpha > 200) is
/// 220x220 at (40,28). Scaling the 226 px body to 80 reference px is a factor
/// of 0.354, which makes the drawn file 106.2 px square, and placing the body
/// at x 30, y 76.3 puts the file at (16.5, 67.1).
const Rect kPoolModeCardBallRect = Rect.fromLTWH(16.5, 67.1, 106.2, 106.2);

/// The four slots, in the row's own order.
const List<PoolModeCard> kPoolModeCards = <PoolModeCard>[
  PoolModeCard(
    label: '1v1',
    dest: 'duel',
    plate: 'assets/muse/cards/card_1v1.png',
    ball: 'assets/muse/cards/ball_1.png',
    // 660x436, corner carving to (200,132).
    plateSlice: Rect.fromLTRB(200, 132, 460, 304),
  ),
  PoolModeCard(
    label: 'Tournament',
    dest: 'tournament',
    plate: 'assets/muse/cards/card_tournament.png',
    ball: 'assets/muse/cards/ball_8.png',
    // 706x436, corner carving to (214,132).
    plateSlice: Rect.fromLTRB(214, 132, 492, 304),
  ),
  PoolModeCard(
    label: 'Practice',
    dest: 'practice',
    plate: 'assets/muse/cards/card_practice.png',
    ball: 'assets/muse/cards/ball_cue.png',
    // 702x436, corner carving to (214,132).
    plateSlice: Rect.fromLTRB(214, 132, 488, 304),
  ),
  PoolModeCard(
    label: 'Challenge',
    dest: 'challenge',
    plate: 'assets/muse/cards/card_challenge.png',
    ball: 'assets/muse/cards/ball_9.png',
    // 582x436, corner carving to (177,132).
    plateSlice: Rect.fromLTRB(177, 132, 405, 304),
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
          child: Image.asset(card.ball, fit: BoxFit.fill),
        ),
      ],
    );
  }
}
