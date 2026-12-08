import 'package:flutter/material.dart';

/// One of the hub's four mode cards, as a slot rather than a picture.
///
/// A card is two layers at fixed rects inside the card's own box: the plate
/// (the card's art) and the ball. The ball is its own asset, drawn on top of
/// the plate at [kPoolModeCardBallRect], so a replacement plate that does not
/// carry a ball still shows one, in the same place, without the card moving.
/// Today's plates still have the ball painted into them; the separate ball
/// covers that one exactly, so the slot can be wired now and the art swapped
/// later without touching anything else.
class PoolModeCard {
  const PoolModeCard({
    required this.label,
    required this.dest,
    required this.plate,
    required this.ball,
  });

  final String label;
  final String dest;
  final String plate;
  final String ball;
}

/// The card's own box, in the reference pixels the hub composes in.
const double kPoolModeCardWidth = 315;
const double kPoolModeCardHeight = 221;

/// Where the ball sits inside that box.
///
/// Measured off mount_card_1..4.png, which are 312x220, as a 95px circle whose
/// top-left corner is (37, 61), then scaled into the 315x221 box the hub draws
/// them in. The four cards share one template, so the four balls share this
/// rect; ball_1..4.png are that 95x95 crop, masked to the circle, so the layer
/// draws the plate's own ball pixels back over the same pixels.
const Rect kPoolModeCardBallRect = Rect.fromLTWH(37.36, 61.28, 95.91, 95.41);

/// The four slots, in the row's own order.
const List<PoolModeCard> kPoolModeCards = <PoolModeCard>[
  PoolModeCard(
    label: '1v1',
    dest: 'duel',
    plate: 'assets/hub/mount_card_1.png',
    ball: 'assets/hub/ball_1.png',
  ),
  PoolModeCard(
    label: 'Tournament',
    dest: 'tournament',
    plate: 'assets/hub/mount_card_2.png',
    ball: 'assets/hub/ball_2.png',
  ),
  PoolModeCard(
    label: 'Practice',
    dest: 'practice',
    plate: 'assets/hub/mount_card_3.png',
    ball: 'assets/hub/ball_3.png',
  ),
  PoolModeCard(
    label: 'Challenge',
    dest: 'challenge',
    plate: 'assets/hub/mount_card_4.png',
    ball: 'assets/hub/ball_4.png',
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
