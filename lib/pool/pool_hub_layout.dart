import 'dart:ui';

/// Every measurement of the Kivoo pool hub, in one place.
///
/// The layout is authored on the reference lobby's design canvas
/// (1280 x 576, landscape) and scaled to whatever the screen gives us,
/// so a measurement sheet in dp can be dropped in here without touching
/// the widget tree: each [Rect] is a fraction of the design canvas, and
/// [rectOn] turns it into pixels for the real size.
///
/// Colours are the five card colours from the reference, sampled off the
/// lobby frames.
class PoolHubLayout {
  const PoolHubLayout._();

  /// The design canvas the fractions below are measured on.
  static const double designWidth = 1280;
  static const double designHeight = 576;

  /// Scale a design-space rect onto a real canvas.
  static Rect rectOn(Rect designRect, Size size) => Rect.fromLTRB(
        designRect.left / designWidth * size.width,
        designRect.top / designHeight * size.height,
        designRect.right / designWidth * size.width,
        designRect.bottom / designHeight * size.height,
      );

  /// Scale a design-space length (padding, radius, font size).
  static double lengthOn(double designLength, Size size) =>
      designLength / designWidth * size.width;

  // ---------------------------------------------------------------- top bar
  static const double topBarHeight = 60;

  /// Clubs badge with its level ring.
  static const Rect clubs = Rect.fromLTRB(46, 6, 118, 58);

  /// Player card: avatar in a frame, name, XP bar, trophies.
  static const Rect playerCard = Rect.fromLTRB(190, 4, 322, 58);

  /// Cues, with the owned-count badge.
  static const Rect cues = Rect.fromLTRB(336, 4, 470, 58);

  /// Free Rewards, with the red claim badge.
  static const Rect freeRewards = Rect.fromLTRB(480, 4, 600, 58);

  /// Leaderboards, with the season timer.
  static const Rect leaderboards = Rect.fromLTRB(614, 4, 760, 58);

  /// Shop.
  static const Rect shop = Rect.fromLTRB(806, 4, 878, 58);

  /// Banknotes pill, then its green plus button.
  static const Rect cashPill = Rect.fromLTRB(892, 12, 1032, 52);
  static const Rect cashPlus = Rect.fromLTRB(1032, 8, 1074, 56);

  /// Coins pill, then its green plus button.
  static const Rect coinsPill = Rect.fromLTRB(1088, 12, 1240, 52);
  static const Rect coinsPlus = Rect.fromLTRB(1240, 8, 1280, 56);

  // ---------------------------------------------------------------- left tiles
  /// "Break Now!" tile with its countdown.
  static const Rect breakNow = Rect.fromLTRB(60, 82, 176, 156);

  /// "Limited Hoard" tile with its countdown.
  static const Rect limitedHoard = Rect.fromLTRB(178, 82, 286, 156);

  /// Mail.
  static const Rect mail = Rect.fromLTRB(300, 84, 360, 146);

  // ---------------------------------------------------------------- centre top
  /// The game mark and the publisher line under it.
  static const Rect logo = Rect.fromLTRB(520, 72, 760, 158);

  /// Pool Pass banner: title, timer, Rank Up button, badge counter.
  static const Rect passBanner = Rect.fromLTRB(1012, 66, 1258, 152);

  // ---------------------------------------------------------------- play cards
  /// The five big play cards, in the reference's order. Each is 218 wide
  /// with a 12 gap, starting at x=44.
  static const double playCardTop = 196;
  static const double playCardBottom = 348;
  static const double playCardWidth = 218;
  static const double playCardGap = 12;
  static const double playCardsLeft = 44;

  static Rect playCardAt(int index) => Rect.fromLTRB(
        playCardsLeft + index * (playCardWidth + playCardGap),
        playCardTop,
        playCardsLeft + index * (playCardWidth + playCardGap) + playCardWidth,
        playCardBottom,
      );

  /// Green "1" notification dot, top-right corner of a card.
  static const double playCardBadge = 30;

  // ---------------------------------------------------------------- bottom row
  /// Mission card: "Pot balls in 25k+ entry cost tables 0/2", timer, x25 chest.
  static const Rect missionCard = Rect.fromLTRB(58, 400, 246, 486);

  /// The three round buttons under the mission card: gift, friends, watch.
  static const Rect giftButton = Rect.fromLTRB(58, 492, 122, 556);
  static const Rect friendsButton = Rect.fromLTRB(128, 492, 192, 556);
  static const Rect watchButton = Rect.fromLTRB(198, 492, 262, 556);

  /// Dark "Box Slot" card.
  static const Rect boxSlot = Rect.fromLTRB(432, 434, 532, 556);

  /// The three box tiles: rarity art, price or countdown under it.
  static const Rect boxTileA = Rect.fromLTRB(540, 434, 638, 556);
  static const Rect boxTileB = Rect.fromLTRB(648, 434, 746, 556);
  static const Rect boxTileC = Rect.fromLTRB(756, 434, 854, 556);

  // ---------------------------------------------------------------- colours
  /// Card colours, sampled off the lobby frames: base, top highlight,
  /// bottom shade.
  static const Color play1v1Top = Color(0xFF74C93F);
  static const Color play1v1Bottom = Color(0xFF2E7D1E);
  static const Color playEventsTop = Color(0xFF8B3BDE);
  static const Color playEventsBottom = Color(0xFF52209B);
  static const Color playSpecialTop = Color(0xFF2A86DF);
  static const Color playSpecialBottom = Color(0xFF12508F);
  static const Color playMinigamesTop = Color(0xFF25B3A9);
  static const Color playMinigamesBottom = Color(0xFF116C67);
  static const Color playFriendsTop = Color(0xFFF7B23B);
  static const Color playFriendsBottom = Color(0xFFD07A12);

  /// The green notification dot.
  static const Color badgeGreen = Color(0xFF3BC22B);
  /// The red claim badge.
  static const Color badgeRed = Color(0xFFE23B2E);
  /// The green plus button on a currency pill.
  static const Color plusGreen = Color(0xFF3BC22B);
  /// The dark card behind the boxes.
  static const Color boxSlotDark = Color(0xFF2A1114);
  /// The gold used for the pass banner and the chest.
  static const Color gold = Color(0xFFFFC64A);
}
