import 'dart:ui';

/// Every measurement of the Kivoo pool hub, in design units (du).
///
/// The reference app's own rule: a 568 x 320 du canvas (16:9), one du =
/// 1/320 of the screen height, height fitted and width flexing. On the
/// phone the lobby was measured on that is 711 x 320 du, so the rects
/// below are authored on a 711-wide canvas and [rectOn] turns them into
/// pixels off the screen height, never off the width — a fraction of the
/// width stretches the whole hub on a tall screen, which is what the old
/// version did.
///
/// The right-hand cluster (shop, the two currency pills, the pass banner)
/// is authored at its distance from the right edge and keeps that
/// distance when the canvas is narrower or wider than 711 du, so it does
/// not walk off a 16:9 screen.
///
/// Tags: [M] measured off a capture, [E] estimated there.
class PoolHubLayout {
  const PoolHubLayout._();

  /// The reference canvas in du: 568 x 320 is the 16:9 floor, and the
  /// lobby we measured is 711 x 320.
  static const double designWidth = 711;
  static const double designHeight = 320;

  /// The narrowest canvas the hub is ever laid out on: 16:9 at 320 du
  /// tall. Below it the hub scales down as a whole rather than distorting.
  static const double minCanvasWidth = 568;

  /// A design length (du) in pixels for a real screen.
  ///
  /// Height is fitted, the way the reference app does it, but never at the
  /// cost of the canvas' own width. On a screen tall enough that a plain
  /// height fit would leave the canvas narrower than 16:9, the whole hub
  /// scales down instead. Without that clamp a tall window squeezes the
  /// canvas to a third of its designed width, and everything laid out
  /// horizontally collapses: the top bar's badges overlap each other, and
  /// the right-hand cluster - which is placed by its inset from the right
  /// edge - walks back in across them.
  static double lengthOn(double designLength, Size size) {
    final k = designLength / designHeight * size.height;
    if (size.height <= 0 || size.width <= 0) return k;
    final canvasWidth = size.width / (size.height / designHeight);
    if (canvasWidth >= minCanvasWidth) return k;
    return k * (canvasWidth / minCanvasWidth);
  }

  /// Where the right-hand cluster starts, in du. Rects at or past this
  /// keep their inset from the right edge instead of their absolute x.
  static const double rightClusterFrom = 440;

  /// Width reserved on the right for the app's back and settings
  /// buttons, in du, so the currency pills and the pass bar never
  /// sit under them.
  static const double appChromeGutter = 46;

  /// A design rect (du) in pixels for a real screen.
  ///
  /// Height never changes: a du is 1/320 of the screen height, so the hub
  /// keeps its proportions on every phone. Width does two things. On a
  /// canvas narrower than the 711 du we measured (16:9 is 568), the whole
  /// row compresses in x so nothing overlaps; on a wider one the left
  /// cluster stays put and the right-hand cluster keeps its inset from
  /// the right edge instead of drifting inward.
  static Rect rectOn(Rect designRect, Size size) {
    final k = lengthOn(1, size);
    final canvasWidth = size.width / k;
    final narrow = canvasWidth < designWidth;
    double x(double duX) {
      var v = duX;
      if (narrow) {
        v = duX * (canvasWidth / designWidth);
      } else if (designRect.left >= rightClusterFrom) {
        v = duX + (canvasWidth - designWidth);
      }
      // The app's own back and settings buttons sit on the right edge,
      // so the right-hand cluster keeps clear of them.
      if (designRect.left >= rightClusterFrom) v -= appChromeGutter;
      return v * k;
    }

    return Rect.fromLTRB(
      x(designRect.left),
      designRect.top * k,
      x(designRect.right),
      designRect.bottom * k,
    );
  }

  // ---------------------------------------------------------------- type
  static const double typeTitle = 18; // [E]
  static const double typeSection = 15; // [E]
  static const double typeBody = 12; // [E]
  static const double typeCaption = 8; // [E]

  // ---------------------------------------------------------------- top bar
  /// Bar height; everything in the bar is centred on it.
  static const double topBarHeight = 52; // [M]

  /// Clubs badge with its level ring.
  static const Rect clubs = Rect.fromLTRB(26, 3, 66, 32); // [M]

  /// Player card: avatar in a frame, name, XP bar, trophies. 92 du wide
  /// so the name and the coin line have room; the three badges after it
  /// shift right to pay for that, and the shop keeps its measured x.
  static const Rect playerCard = Rect.fromLTRB(106, 2, 198, 32);

  /// Cues, with the owned-count badge.
  static const Rect cues = Rect.fromLTRB(205, 2, 279, 32);

  /// Free Rewards, with the red claim badge.
  static const Rect freeRewards = Rect.fromLTRB(285, 2, 351, 32);

  /// Leaderboards, with the season timer.
  static const Rect leaderboards = Rect.fromLTRB(359, 2, 440, 32);

  /// Shop.
  static const Rect shop = Rect.fromLTRB(448, 2, 488, 32); // [M]

  /// Banknotes pill, then its green plus button.
  static const Rect cashPill = Rect.fromLTRB(496, 8, 579, 27); // [E]
  static const Rect cashPlus = Rect.fromLTRB(579, 8, 598, 27); // [E]

  /// Coins pill, then its green plus button.
  static const Rect coinsPill = Rect.fromLTRB(604, 8, 687, 27); // [E]
  static const Rect coinsPlus = Rect.fromLTRB(687, 8, 706, 27); // [E]

  // ---------------------------------------------------------------- left tiles
  /// "Break Now!" tile with its countdown: 48 du tall so the title and
  /// the timer line both fit inside the card.
  static const Rect breakNow = Rect.fromLTRB(33, 46, 98, 94);

  /// "Limited Hoard" tile with its countdown.
  static const Rect limitedHoard = Rect.fromLTRB(99, 46, 159, 94);

  /// Mail.
  static const Rect mail = Rect.fromLTRB(167, 47, 200, 81); // [M]

  // ---------------------------------------------------------------- centre top
  /// The Kivoo wordmark slot; the reference's logo lives here.
  static const Rect logo = Rect.fromLTRB(289, 40, 422, 88); // [M]

  /// Pool Pass bar: 112 x 32, 43 du in from the right edge.
  static const Rect passBanner = Rect.fromLTRB(556, 49, 668, 81); // [M]

  // ---------------------------------------------------------------- side menu
  /// The side menu's hamburger. It sits in the gap between the Clubs
  /// badge, which ends at 66, and the player card, which starts at 106,
  /// because every other slot in the top bar is taken.
  static const Rect menuButton = Rect.fromLTRB(68, 3, 104, 32); // [E]

  /// How wide the side menu is when it slides in, in du.
  static const double sideMenuWidth = 196; // [E]

  // ---------------------------------------------------------------- play cards
  /// The play cards: 113 x 81 du, 19 du gap, 133 du pitch, row top 116.
  static const double playCardLeft = 49; // [M]
  static const double playCardTop = 112.3; // [M]
  static const double playCardWidth = 113; // [M]
  static const double playCardHeight = 84.6; // [M]
  static const double playCardGap = 19; // [M]
  static const double playCardPitch = 133; // [M]

  /// Exactly the five cards the reference's row carries: 1 on 1,
  /// Events, Special, Minigames, With Friends. 9 Ball, No Guideline,
  /// Tournament and Lucky Shot live in the side menu, and Practice
  /// Offline is a shortcut on the loading page, so none of them is a
  /// card here. Five is what makes the cards the reference's size: the
  /// row divides its width by this count plus the gaps, so eight cards
  /// came out at 72 du wide against the reference's 113.
  static const int playCardCount = 5;

  static Rect playCardAt(int index) => Rect.fromLTRB(
        playCardLeft + index * playCardPitch,
        playCardTop,
        playCardLeft + index * playCardPitch + playCardWidth,
        playCardTop + playCardHeight,
      );

  /// Green "1" notification dot, top-right corner of a card.
  static const double playCardBadge = 17; // [E]

  // ---------------------------------------------------------------- bottom row
  /// Mission card: "Complete missions", timer, chest.
  static const Rect missionCard = Rect.fromLTRB(32, 222, 137, 270); // [M]

  /// The three round buttons under the mission card: 38 x 38 on a 47
  /// pitch, first at x 37, y 277.
  static const Rect giftButton = Rect.fromLTRB(37, 277, 75, 315); // [M]
  static const Rect friendsButton = Rect.fromLTRB(84, 277, 122, 315); // [M]
  static const Rect watchButton = Rect.fromLTRB(131, 277, 169, 315); // [M]

  /// The box band: the crate slot, then the three box tiles, 48 x 62 du
  /// cells on a 49 du pitch, band y 255..317.
  ///
  /// The crate slot is also the tray's tab. The tray is collapsed by
  /// default, and this is the only part of it that shows; the three
  /// tiles slide out of the space to its right.
  static const Rect boxSlot = Rect.fromLTRB(240, 255, 288, 317); // [M]
  static const Rect boxTileA = Rect.fromLTRB(289, 255, 337, 317); // [M]
  static const Rect boxTileB = Rect.fromLTRB(338, 255, 386, 317); // [M]
  static const Rect boxTileC = Rect.fromLTRB(387, 255, 435, 317);

  /// The practice table, in the band's empty right third. It is the one
  /// mode with a real screen behind it and no way in from this layout,
  /// and the right of the bottom bar was the largest dead area on the
  /// hub. Kept left of [rightClusterFrom] on purpose: past it the rect
  /// would take the chrome inset and slide back over the box tiles.
  static const Rect practiceCard = Rect.fromLTRB(439, 255, 687, 317);

  /// The practice card while the box tray is closed: it starts at the
  /// tab's right edge and keeps the same right edge, so the space the
  /// three slots leave is used instead of becoming a hole.
  static const Rect practiceCardCollapsed =
      Rect.fromLTRB(293, 255, 687, 317);

  // ---------------------------------------------------------------- colours
  /// Card colours: Kivoo's own ramp, one per card in the row's order,
  /// violet, magenta, amber, teal, indigo. Three stops each, in the lit
  /// capsule model: a deep rim, a bright band just below the middle, a
  /// deeper foot. These are our hues, not the reference's, and the
  /// family comes from the loading page and the hub's own background.
  static const Color play1v1Top = Color(0xFF3A1A78); // violet
  static const Color play1v1Peak = Color(0xFF8B5CF6);
  static const Color play1v1Bottom = Color(0xFF26104F);
  static const Color playEventsTop = Color(0xFF6B0F45); // magenta
  static const Color playEventsPeak = Color(0xFFE040A0);
  static const Color playEventsBottom = Color(0xFF47092D);
  static const Color playSpecialTop = Color(0xFF6E3B00); // amber
  static const Color playSpecialPeak = Color(0xFFF5A623);
  static const Color playSpecialBottom = Color(0xFF4A2700);
  // 9 Ball: gold, the 9's own colour in the rack. Not in the reference's
  // row, so it carries no sampled peak and the painter derives one.
  static const Color playNineTop = Color(0xFFF5C542);
  static const Color playNineBottom = Color(0xFF9A6A08);
  // No Guidelines: the recording's own tile, its own colour, so it
  // never reads as a second Special.
  static const Color playNoGuideTop = Color(0xFFE0574B);
  static const Color playNoGuideBottom = Color(0xFF8E2A22);
  static const Color playMinigamesTop = Color(0xFF06474A); // teal
  static const Color playMinigamesPeak = Color(0xFF1FBFB0);
  static const Color playMinigamesBottom = Color(0xFF043234);
  static const Color playFriendsTop = Color(0xFF1B2470); // indigo
  static const Color playFriendsPeak = Color(0xFF4A5BE0);
  static const Color playFriendsBottom = Color(0xFF121A4F);

  /// Practice Offline: the reference greys this card out, and it is the
  /// one card that needs no network.
  static const Color playPracticeTop = Color(0xFF6B7280);
  static const Color playPracticeBottom = Color(0xFF3F4652);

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





