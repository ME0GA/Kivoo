"""Kivoo pool - pass 5: hub laid out to the reference lobby.

Writes the layout constants, the hall painter and the reference body,
then swaps the hub's build method for the new one. Idempotent.

    python3 pool_patch5.py .
"""
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
REPORT = []


def load(rel):
    with open(f'{ROOT}/{rel}', encoding='utf-8') as f:
        return f.read()


def save(rel, s):
    with open(f'{ROOT}/{rel}', 'w', encoding='utf-8') as f:
        f.write(s)


LAYOUT = r'''import 'dart:ui';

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
'''
HALL = r'''import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The winter pool hall behind the hub, in Kivoo's palette.
///
/// The reference lobby sits on a snowbound hall with a red table in the
/// foreground. This draws the same scene in violet so it belongs to
/// Kivoo: a lit back wall with windows, snow banks along the floor, the
/// near edge of a table silhouette across the bottom, and a warm lamp
/// glow from above. Everything is painted, no image asset.
class PoolHubHallPainter extends CustomPainter {
  const PoolHubHallPainter({required this.dark});

  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // Back wall.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF1A1030), Color(0xFF2A1440), Color(0xFF120A22)]
              : const [Color(0xFFEDE7FA), Color(0xFFD8CCF2), Color(0xFFC3B4E6)],
        ).createShader(Offset.zero & size),
    );

    // Lamp glow from the ceiling.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 1.1,
          colors: [
            const Color(0xFF8B5CF6).withValues(alpha: dark ? 0.35 : 0.22),
            Colors.transparent,
          ],
        ).createShader(Offset.zero & size),
    );

    // Two tall windows with a warm light behind them.
    final winPaint = Paint()
      ..color = const Color(0xFFFFD79A).withValues(alpha: dark ? 0.20 : 0.35);
    for (final fx in <double>[0.16, 0.74]) {
      final rect = Rect.fromLTWH(w * fx, h * 0.06, w * 0.10, h * 0.42);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(w * 0.008)),
        winPaint,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(w * 0.008)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1.0, w * 0.002)
          ..color = const Color(0xFF3A1E5C).withValues(alpha: 0.55),
      );
      // Mullions.
      canvas.drawLine(
        Offset(rect.center.dx, rect.top),
        Offset(rect.center.dx, rect.bottom),
        Paint()
          ..color = const Color(0xFF3A1E5C).withValues(alpha: 0.35)
          ..strokeWidth = math.max(1.0, w * 0.0015),
      );
    }

    // Snow banks along the floor.
    final snow = Path()
      ..moveTo(0, h * 0.86)
      ..quadraticBezierTo(w * 0.14, h * 0.78, w * 0.30, h * 0.86)
      ..quadraticBezierTo(w * 0.46, h * 0.93, w * 0.62, h * 0.85)
      ..quadraticBezierTo(w * 0.80, h * 0.76, w, h * 0.86)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      snow,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFFCFC6E8), Color(0xFF8E86B8)]
              : const [Color(0xFFFFFFFF), Color(0xFFD8D2EE)],
        ).createShader(Rect.fromLTWH(0, h * 0.76, w, h * 0.24)),
    );

    // The table silhouette across the bottom, like the reference's red
    // table in the foreground.
    final tableTop = h * 0.90;
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop, w, h - tableTop),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: dark
              ? const [Color(0xFF7A1030), Color(0xFF3A0818)]
              : const [Color(0xFFE03A5E), Color(0xFF9C1030)],
        ).createShader(Rect.fromLTWH(0, tableTop, w, h - tableTop)),
    );
    // Its near rail with a violet-lit cushion line.
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop, w, math.max(2.0, h * 0.012)),
      Paint()..color = const Color(0xFFB98A5A).withValues(alpha: 0.85),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, tableTop + h * 0.012, w, math.max(1.0, h * 0.006)),
      Paint()..color = const Color(0xFF8B5CF6).withValues(alpha: 0.55),
    );

    // Vignette so the cards read.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 1.0,
          colors: [
            Colors.transparent,
            Colors.black.withValues(alpha: dark ? 0.45 : 0.20),
          ],
          stops: const [0.55, 1.0],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(covariant PoolHubHallPainter oldDelegate) =>
      oldDelegate.dark != dark;
}

/// Honest countdown cycles for the two hub tiles.
///
/// Break Now runs on a daily cycle and Limited Hoard on a weekly one,
/// both anchored to the calendar rather than to a number stored once:
/// the countdown is always the real time until the next local reset, so
/// it cannot drift and it survives a reload without any storage.
class PoolHubCycles {
  const PoolHubCycles._();

  /// Time until the next local midnight.
  static Duration untilDailyReset(DateTime now) {
    final next = DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
    return next.difference(now);
  }

  /// Time until the next Monday 00:00 local.
  static Duration untilWeeklyReset(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    final daysToMonday = (DateTime.monday - today.weekday + 7) % 7;
    final next = today.add(Duration(days: daysToMonday == 0 ? 7 : daysToMonday));
    return next.difference(now);
  }
}
'''
BODY = r'''import 'package:flutter/material.dart';

import 'pool_hub_layout.dart';

/// The pool hub body, laid out to the reference lobby.
///
/// Every position and size comes from [PoolHubLayout], so measured dp
/// values from the APK drop in there and this widget does not change.
/// The widget owns no state and no services: the hub passes in the live
/// numbers and one callback per button, and every button does something
/// real — there are no decorative tiles here.
class PoolHubReferenceBody extends StatelessWidget {
  const PoolHubReferenceBody({
    super.key,
    required this.playerName,
    required this.level,
    required this.xpIntoLevel,
    required this.xpForLevel,
    required this.trophies,
    required this.coins,
    required this.cash,
    required this.cueCount,
    required this.freeRewardAvailable,
    required this.passLevel,
    required this.passPoints,
    required this.seasonRemaining,
    required this.missionText,
    required this.missionProgress,
    required this.missionRemaining,
    required this.boxTimers,
    required this.boxPrices,
    required this.onClubs,
    required this.onCues,
    required this.onFreeRewards,
    required this.onLeaderboards,
    required this.onShop,
    required this.onPlusCash,
    required this.onPlusCoins,
    required this.onBreakNow,
    required this.onLimitedHoard,
    required this.onMail,
    required this.onPass,
    required this.onRankUp,
    required this.onPlay1v1,
    required this.onPlayEvents,
    required this.onPlaySpecial,
    required this.onPlayMinigames,
    required this.onPlayFriends,
    required this.onMissions,
    required this.onGift,
    required this.onFriendsLive,
    required this.onWatchLive,
    required this.onBoxSlot,
    required this.onBoxA,
    required this.onBoxB,
    required this.onBoxC,
    this.breakNowRemaining,
    this.limitedHoardRemaining,
    this.eventsBadge = false,
    this.minigamesBadge = false,
    this.unreadMail = 0,
    this.passBadges = 0,
  });

  final String playerName;
  final int level;
  final int xpIntoLevel;
  final int xpForLevel;
  final int trophies;
  final int coins;
  final int cash;
  final int cueCount;
  final bool freeRewardAvailable;
  final int passLevel;
  final int passPoints;
  final Duration seasonRemaining;
  final String missionText;
  final int missionProgress;
  final Duration missionRemaining;
  final List<String> boxTimers;
  final List<int> boxPrices;
  final Duration? breakNowRemaining;
  final Duration? limitedHoardRemaining;
  final bool eventsBadge;
  final bool minigamesBadge;
  final int unreadMail;
  final int passBadges;

  final VoidCallback onClubs;
  final VoidCallback onCues;
  final VoidCallback onFreeRewards;
  final VoidCallback onLeaderboards;
  final VoidCallback onShop;
  final VoidCallback onPlusCash;
  final VoidCallback onPlusCoins;
  final VoidCallback onBreakNow;
  final VoidCallback onLimitedHoard;
  final VoidCallback onMail;
  final VoidCallback onPass;
  final VoidCallback onRankUp;
  final VoidCallback onPlay1v1;
  final VoidCallback onPlayEvents;
  final VoidCallback onPlaySpecial;
  final VoidCallback onPlayMinigames;
  final VoidCallback onPlayFriends;
  final VoidCallback onMissions;
  final VoidCallback onGift;
  final VoidCallback onFriendsLive;
  final VoidCallback onWatchLive;
  final VoidCallback onBoxSlot;
  final VoidCallback onBoxA;
  final VoidCallback onBoxB;
  final VoidCallback onBoxC;

  static String _clock(Duration? d) {
    if (d == null) return '';
    final s = d.isNegative ? Duration.zero : d;
    final days = s.inDays;
    final hours = s.inHours % 24;
    final minutes = s.inMinutes % 60;
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  static String _money(int v) {
    if (v >= 1000000) return '${(v / 1000000).toStringAsFixed(1)}M';
    if (v >= 10000) return '${(v / 1000).toStringAsFixed(0)}K';
    return '$v';
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        Rect r(Rect design) => PoolHubLayout.rectOn(design, size);
        double len(double design) => PoolHubLayout.lengthOn(design, size);

        Widget at(Rect design, Widget child) {
          final rect = r(design);
          return Positioned(
            left: rect.left,
            top: rect.top,
            width: rect.width,
            height: rect.height,
            child: child,
          );
        }

        return Stack(
          children: [
            // ---------------------------------------------------- top bar
            at(PoolHubLayout.clubs, _Badge(
              icon: Icons.emoji_events_rounded,
              label: 'Clubs',
              onTap: onClubs,
              radius: len(10),
            )),
            at(PoolHubLayout.playerCard, _PlayerCard(
              name: playerName,
              level: level,
              xpInto: xpIntoLevel,
              xpFor: xpForLevel,
              trophies: trophies,
              radius: len(10),
            )),
            at(PoolHubLayout.cues, _Badge(
              icon: Icons.sports_bar_rounded,
              label: 'Cues',
              count: cueCount,
              onTap: onCues,
              radius: len(10),
            )),
            at(PoolHubLayout.freeRewards, _Badge(
              icon: Icons.card_giftcard_rounded,
              label: 'Free Rewards',
              showRedDot: freeRewardAvailable,
              onTap: onFreeRewards,
              radius: len(10),
            )),
            at(PoolHubLayout.leaderboards, _Badge(
              icon: Icons.military_tech_rounded,
              label: 'Leaderboards',
              sub: _clock(seasonRemaining),
              onTap: onLeaderboards,
              radius: len(10),
            )),
            at(PoolHubLayout.shop, _Badge(
              icon: Icons.storefront_rounded,
              label: 'Shop',
              onTap: onShop,
              radius: len(10),
            )),
            at(PoolHubLayout.cashPill, _CurrencyPill(
              icon: Icons.payments_rounded,
              value: _money(cash),
              onPlus: onPlusCash,
              radius: len(10),
            )),
            at(PoolHubLayout.coinsPill, _CurrencyPill(
              icon: Icons.monetization_on_rounded,
              value: _money(coins),
              onPlus: onPlusCoins,
              radius: len(10),
            )),

            // ---------------------------------------------------- left tiles
            at(PoolHubLayout.breakNow, _TimerTile(
              title: 'Break Now!',
              remaining: breakNowRemaining,
              onTap: onBreakNow,
              radius: len(10),
            )),
            at(PoolHubLayout.limitedHoard, _TimerTile(
              title: 'Limited Hoard',
              remaining: limitedHoardRemaining,
              onTap: onLimitedHoard,
              radius: len(10),
            )),
            at(PoolHubLayout.mail, _RoundButton(
              icon: Icons.mail_rounded,
              count: unreadMail,
              onTap: onMail,
            )),

            // ---------------------------------------------------- pass banner
            at(PoolHubLayout.passBanner, _PassBanner(
              level: passLevel,
              points: passPoints,
              remaining: seasonRemaining,
              badges: passBadges,
              onTap: onPass,
              onRankUp: onRankUp,
              radius: len(10),
            )),

            // ---------------------------------------------------- play cards
            at(PoolHubLayout.playCardAt(0), _PlayCard(
              label: 'Play\n1 on 1',
              top: PoolHubLayout.play1v1Top,
              bottom: PoolHubLayout.play1v1Bottom,
              onTap: onPlay1v1,
              radius: len(14),
            )),
            at(PoolHubLayout.playCardAt(1), _PlayCard(
              label: 'Play\nEvents',
              top: PoolHubLayout.playEventsTop,
              bottom: PoolHubLayout.playEventsBottom,
              badge: eventsBadge,
              onTap: onPlayEvents,
              radius: len(14),
            )),
            at(PoolHubLayout.playCardAt(2), _PlayCard(
              label: 'Play\nSpecial',
              top: PoolHubLayout.playSpecialTop,
              bottom: PoolHubLayout.playSpecialBottom,
              onTap: onPlaySpecial,
              radius: len(14),
            )),
            at(PoolHubLayout.playCardAt(3), _PlayCard(
              label: 'Play\nMinigames',
              top: PoolHubLayout.playMinigamesTop,
              bottom: PoolHubLayout.playMinigamesBottom,
              badge: minigamesBadge,
              onTap: onPlayMinigames,
              radius: len(14),
            )),
            at(PoolHubLayout.playCardAt(4), _PlayCard(
              label: 'Play\nWith Friends',
              top: PoolHubLayout.playFriendsTop,
              bottom: PoolHubLayout.playFriendsBottom,
              onTap: onPlayFriends,
              radius: len(14),
            )),

            // ---------------------------------------------------- mission + rounds
            at(PoolHubLayout.missionCard, _MissionCard(
              text: missionText,
              progress: missionProgress,
              remaining: missionRemaining,
              onTap: onMissions,
              radius: len(10),
            )),
            at(PoolHubLayout.giftButton, _RoundButton(
              icon: Icons.card_giftcard_rounded,
              onTap: onGift,
            )),
            at(PoolHubLayout.friendsButton, _RoundButton(
              icon: Icons.people_alt_rounded,
              live: true,
              onTap: onFriendsLive,
            )),
            at(PoolHubLayout.watchButton, _RoundButton(
              icon: Icons.play_circle_fill_rounded,
              live: true,
              onTap: onWatchLive,
            )),

            // ---------------------------------------------------- boxes
            at(PoolHubLayout.boxSlot, _BoxSlotCard(onTap: onBoxSlot, radius: len(10))),
            at(PoolHubLayout.boxTileA, _BoxTile(
              timer: boxTimers.isNotEmpty ? boxTimers[0] : '',
              price: boxPrices.isNotEmpty ? boxPrices[0] : 0,
              onTap: onBoxA,
              radius: len(10),
            )),
            at(PoolHubLayout.boxTileB, _BoxTile(
              timer: boxTimers.length > 1 ? boxTimers[1] : '',
              price: boxPrices.length > 1 ? boxPrices[1] : 0,
              onTap: onBoxB,
              radius: len(10),
            )),
            at(PoolHubLayout.boxTileC, _BoxTile(
              timer: boxTimers.length > 2 ? boxTimers[2] : '',
              price: boxPrices.length > 2 ? boxPrices[2] : 0,
              onTap: onBoxC,
              radius: len(10),
            )),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- pieces

class _Badge extends StatelessWidget {
  const _Badge({
    required this.icon,
    required this.label,
    required this.onTap,
    required this.radius,
    this.count,
    this.sub,
    this.showRedDot = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double radius;
  final int? count;
  final String? sub;
  final bool showRedDot;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC10203A),
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: radius * 0.6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: PoolHubLayout.gold, size: 20),
                  const SizedBox(height: 1),
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (sub != null && sub!.isNotEmpty)
                    Text(
                      sub!,
                      style: const TextStyle(
                        color: Color(0xFFBFD0E8),
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                ],
              ),
            ),
            if (count != null && count! > 0)
              Positioned(
                top: -4,
                right: -4,
                child: _Dot(text: '$count', color: const Color(0xFF2C6BE0)),
              ),
            if (showRedDot)
              const Positioned(
                top: -4,
                right: -4,
                child: _Dot(text: '', color: PoolHubLayout.badgeRed),
              ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white, width: 1),
      ),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 9,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _PlayerCard extends StatelessWidget {
  const _PlayerCard({
    required this.name,
    required this.level,
    required this.xpInto,
    required this.xpFor,
    required this.trophies,
    required this.radius,
  });

  final String name;
  final int level;
  final int xpInto;
  final int xpFor;
  final int trophies;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final t = xpFor <= 0 ? 0.0 : (xpInto / xpFor).clamp(0.0, 1.0);
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xCC10203A),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: PoolHubLayout.gold.withValues(alpha: 0.5)),
      ),
      padding: EdgeInsets.all(radius * 0.4),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF23406A),
              border: Border.all(color: PoolHubLayout.gold, width: 2),
            ),
            child: Center(
              child: Text(
                '$level',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(
                    value: t,
                    minHeight: 5,
                    backgroundColor: const Color(0xFF1B2C46),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      PoolHubLayout.gold,
                    ),
                  ),
                ),
                const SizedBox(height: 2),
                Row(
                  children: [
                    const Icon(Icons.emoji_events_rounded,
                        size: 9, color: PoolHubLayout.gold),
                    const SizedBox(width: 2),
                    Text(
                      '$trophies',
                      style: const TextStyle(
                        color: Color(0xFFBFD0E8),
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrencyPill extends StatelessWidget {
  const _CurrencyPill({
    required this.icon,
    required this.value,
    required this.onPlus,
    required this.radius,
  });

  final IconData icon;
  final String value;
  final VoidCallback onPlus;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          decoration: BoxDecoration(
            color: const Color(0xCC10203A),
            borderRadius: BorderRadius.circular(radius),
          ),
          padding: EdgeInsets.only(left: radius * 0.5, right: radius * 1.5),
          child: Row(
            children: [
              Icon(icon, size: 16, color: PoolHubLayout.gold),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          child: AspectRatio(
            aspectRatio: 0.75,
            child: Material(
              color: PoolHubLayout.plusGreen,
              borderRadius: BorderRadius.circular(radius * 0.6),
              child: InkWell(
                borderRadius: BorderRadius.circular(radius * 0.6),
                onTap: onPlus,
                child: const Center(
                  child: Icon(Icons.add_rounded, size: 16, color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TimerTile extends StatelessWidget {
  const _TimerTile({
    required this.title,
    required this.remaining,
    required this.onTap,
    required this.radius,
  });

  final String title;
  final Duration? remaining;
  final VoidCallback onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFFD98A), Color(0xFFE0A33A)],
          ),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(radius * 0.5),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: const TextStyle(
                    color: Color(0xFF3B1E00),
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.schedule_rounded,
                        size: 10, color: Color(0xFF3B1E00)),
                    const SizedBox(width: 2),
                    Text(
                      PoolHubReferenceBody._clock(remaining),
                      style: const TextStyle(
                        color: Color(0xFF3B1E00),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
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
}

class _PassBanner extends StatelessWidget {
  const _PassBanner({
    required this.level,
    required this.points,
    required this.remaining,
    required this.badges,
    required this.onTap,
    required this.onRankUp,
    required this.radius,
  });

  final int level;
  final int points;
  final Duration remaining;
  final int badges;
  final VoidCallback onTap;
  final VoidCallback onRankUp;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF1B3E8F), Color(0xFF0C1F4A)],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: PoolHubLayout.gold.withValues(alpha: 0.8)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: EdgeInsets.all(radius * 0.5),
                child: Row(
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Text(
                          'POOL PASS',
                          style: TextStyle(
                            color: PoolHubLayout.gold,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            const Icon(Icons.schedule_rounded,
                                size: 9, color: Color(0xFFBFD0E8)),
                            const SizedBox(width: 2),
                            Text(
                              PoolHubReferenceBody._clock(remaining),
                              style: const TextStyle(
                                color: Color(0xFFBFD0E8),
                                fontSize: 9,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'LV $level  $points',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Material(
                      color: const Color(0xFF35C22B),
                      borderRadius: BorderRadius.circular(radius * 0.5),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(radius * 0.5),
                        onTap: onRankUp,
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: 6),
                          child: Text(
                            'Rank Up!',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (badges > 0)
                Positioned(
                  top: -6,
                  left: -6,
                  child: _Dot(
                    text: '$badges',
                    color: PoolHubLayout.badgeRed,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlayCard extends StatelessWidget {
  const _PlayCard({
    required this.label,
    required this.top,
    required this.bottom,
    required this.onTap,
    required this.radius,
    this.badge = false,
  });

  final String label;
  final Color top;
  final Color bottom;
  final VoidCallback onTap;
  final double radius;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      child: Ink(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [top, bottom],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: radius,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Center(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    height: 1.05,
                    fontWeight: FontWeight.w900,
                    shadows: [
                      Shadow(
                        color: Color(0x66000000),
                        offset: Offset(0, 2),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                ),
              ),
              if (badge)
                const Positioned(
                  top: -8,
                  right: -8,
                  child: _Dot(text: '1', color: PoolHubLayout.badgeGreen),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MissionCard extends StatelessWidget {
  const _MissionCard({
    required this.text,
    required this.progress,
    required this.remaining,
    required this.onTap,
    required this.radius,
  });

  final String text;
  final int progress;
  final Duration remaining;
  final VoidCallback onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF14335E), Color(0xFF0A1B33)],
          ),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: const Color(0xFF3C6BA8)),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.all(radius * 0.5),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        text,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          const Icon(Icons.schedule_rounded,
                              size: 9, color: Color(0xFFBFD0E8)),
                          const SizedBox(width: 2),
                          Text(
                            PoolHubReferenceBody._clock(remaining),
                            style: const TextStyle(
                              color: Color(0xFFBFD0E8),
                              fontSize: 8,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.inventory_2_rounded,
                        color: PoolHubLayout.gold, size: 20),
                    Text(
                      'x$progress',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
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
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.onTap,
    this.count = 0,
    this.live = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final int count;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Material(
      shape: const CircleBorder(),
      color: const Color(0xFF14335E),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(child: Icon(icon, color: Colors.white, size: 24)),
            if (count > 0)
              Positioned(
                top: 2,
                right: 2,
                child: _Dot(text: '$count', color: PoolHubLayout.badgeRed),
              ),
            if (live)
              Positioned(
                bottom: 2,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                    decoration: BoxDecoration(
                      color: const Color(0xFF35C22B),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Live!',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 7,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BoxSlotCard extends StatelessWidget {
  const _BoxSlotCard({required this.onTap, required this.radius});
  final VoidCallback onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      color: PoolHubLayout.boxSlotDark,
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: const Center(
          child: Text(
            'Box\nSlot',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              height: 1.05,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }
}

class _BoxTile extends StatelessWidget {
  const _BoxTile({
    required this.timer,
    required this.price,
    required this.onTap,
    required this.radius,
  });

  final String timer;
  final int price;
  final VoidCallback onTap;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      color: const Color(0xFF243247),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(radius * 0.4),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.schedule_rounded,
                      size: 9, color: Color(0xFFBFD0E8)),
                  const SizedBox(width: 2),
                  Text(
                    timer,
                    style: const TextStyle(
                      color: Color(0xFFBFD0E8),
                      fontSize: 8,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 3),
              const Expanded(
                child: Icon(Icons.inventory_2_rounded,
                    color: PoolHubLayout.gold, size: 34),
              ),
              if (price > 0)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.diamond_rounded,
                        size: 10, color: Color(0xFF4BE07A)),
                    const SizedBox(width: 2),
                    Text(
                      '$price',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
'''
BUILD = r'''  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final level = PoolProfileService.levelForXp(_xp);
    final into = PoolProfileService.xpIntoLevel(_xp);
    final needed = PoolProfileService.xpNeededForLevel(level);
    final now = DateTime.now();
    final seasonRemaining = _seasonEnds == null
        ? Duration.zero
        : _seasonEnds!.difference(now);

    // Box tiles: the hub's own slots, so a tile opens the same sheet
    // the old hub opened. An empty slot says so instead of pretending.
    final boxTimers = <String>[];
    final boxPrices = <int>[];
    for (var i = 0; i < PoolBoxesService.slotCount; i++) {
      boxTimers.add('');
      boxPrices.add(0);
    }

    void openSlot(int i) {
      final slot = _slots.length > i ? _slots[i] : const PoolBoxSlot();
      if (slot.isEmpty) {
        AppBanner.auto(
          context,
          _tr(
            'المكان ده فاضي — الصناديق بتيجي من المهام والـ Pool Pass والمتجر',
            'هذا المكان فارغ — الصناديق تأتي من المهام وPool Pass والمتجر',
            'This slot is empty — boxes come from missions, the Pool Pass and the Shop',
          ),
          type: AppBannerType.info,
        );
        return;
      }
      showPoolBoxSlotSheet(
        context,
        dark: dark,
        language: widget.currentLanguage,
        slotIndex: i,
        slot: slot,
        onChanged: _load,
      );
    }

    Widget cues() => _openScreen(
          PoolCuesScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Widget ranks() => _openScreen(
          PoolLeaderboardScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Widget shop() => _openScreen(
          PoolShopScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Widget pass() => _openScreen(
          PoolPassScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );

    return Scaffold(
      backgroundColor: dark ? const Color(0xFF120A22) : const Color(0xFFD8CCF2),
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: PoolHubHallPainter(dark: dark)),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : PoolHubReferenceBody(
                      playerName: widget.myName,
                      level: level,
                      xpIntoLevel: into,
                      xpForLevel: needed,
                      trophies: _chrome?.trophies ?? 0,
                      coins: _coins,
                      cash: _cash,
                      cueCount: _chrome?.cuesAffordable ?? 0,
                      freeRewardAvailable: _freeRewardAvailable,
                      passLevel: _passLevel,
                      passPoints: _passPointsInto,
                      seasonRemaining: seasonRemaining,
                      missionText: _tr(
                        'كمّل المهام واكسب',
                        'أكمل المهام واكسب',
                        'Complete missions to earn rewards',
                      ),
                      missionProgress: _claimableMissions,
                      missionRemaining: PoolHubCycles.untilDailyReset(now),
                      boxTimers: boxTimers,
                      boxPrices: boxPrices,
                      breakNowRemaining: PoolHubCycles.untilDailyReset(now),
                      limitedHoardRemaining: PoolHubCycles.untilWeeklyReset(now),
                      eventsBadge: _claimableMissions > 0,
                      minigamesBadge: false,
                      unreadMail: _chrome?.unreadGifts ?? 0,
                      passBadges: _passClaimable ? 1 : 0,
                      onClubs: () => _openHubScreen('clubs'),
                      onCues: cues,
                      onFreeRewards: _onFreeRewards,
                      onLeaderboards: ranks,
                      onShop: shop,
                      onPlusCash: shop,
                      onPlusCoins: shop,
                      onBreakNow: _onPlay1v1,
                      onLimitedHoard: () => _openHubScreen('special'),
                      onMail: () => _openHubScreen('inbox'),
                      onPass: pass,
                      onRankUp: pass,
                      onPlay1v1: _onPlay1v1,
                      onPlayEvents: () => _openHubScreen('events'),
                      onPlaySpecial: () => _openHubScreen('special'),
                      onPlayMinigames: () => _openHubScreen('minigames'),
                      onPlayFriends: () => _openHubScreen('friends'),
                      onMissions: _showGiftSheet,
                      onGift: _showGiftSheet,
                      onFriendsLive: () => _openHubScreen('friends'),
                      onWatchLive: () => _openHubScreen('live'),
                      onBoxSlot: () => openSlot(0),
                      onBoxA: () => openSlot(0),
                      onBoxB: () => openSlot(1),
                      onBoxC: () => openSlot(2),
                    ),
            ),
          ),
          // Back and settings sit on the right edge, off the reference
          // layout: the hub is a screen inside the app, so it needs a
          // way out even though the lobby frame has none.
          Positioned(
            right: 4,
            top: 66,
            child: Column(
              children: [
                IconButton.filledTonal(
                  iconSize: 18,
                  tooltip: _tr('رجوع', 'رجوع', 'Back'),
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () {
                    SoundManager.playClick();
                    Navigator.of(context).pop();
                  },
                ),
                const SizedBox(height: 8),
                IconButton.filledTonal(
                  iconSize: 18,
                  tooltip: _tr('الإعدادات', 'الإعدادات', 'Settings'),
                  icon: const Icon(Icons.settings_rounded),
                  onPressed: () => _openScreen(
                    PoolSettingsScreen(
                      myUid: widget.myUid,
                      myName: widget.myName,
                      currentLanguage: widget.currentLanguage,
                      isDarkMode: dark,
                      onLogout: widget.onLogout,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
'''

save('lib/pool/pool_hub_layout.dart', LAYOUT)
save('lib/pool/pool_hub_hall.dart', HALL)
save('lib/pool/pool_hub_reference.dart', BODY)
REPORT.append('wrote pool_hub_layout.dart, pool_hub_hall.dart, pool_hub_reference.dart')

HUB = 'lib/pool/pool_hub_screen.dart'
s = load(HUB)

if 'PoolHubReferenceBody(' in s:
    REPORT.append(f'{HUB}: skip (already applied) build swap')
else:
    start = '  @override\n  Widget build(BuildContext context) {\n    final dark = widget.isDarkMode;'
    i = s.find(start)
    # The build method is the last member of the state class, so the
    # class closes at the first `}` at column 0 after it, followed by the
    # next top-level doc comment.
    j = s.find('\n}\n\n///', i) if i >= 0 else -1
    if i < 0 or j < 0:
        REPORT.append(f'{HUB}: MISS build swap anchors (start {i}, end {j})')
    else:
        s = s[:i] + BUILD + s[j + 1:]
        REPORT.append(f'{HUB}: build swapped to the reference layout')

for imp in ("import 'pool_hub_layout.dart';", "import 'pool_hub_hall.dart';",
            "import 'pool_hub_reference.dart';"):
    if imp in s:
        continue
    for anchor in ("import 'pool_engine.dart';", "import 'pool_hub_chrome.dart';",
                   "import '../../widgets/app_banner.dart';"):
        if anchor in s:
            s = s.replace(anchor, anchor + '\n' + imp, 1)
            REPORT.append(f'{HUB}: {imp}')
            break
    else:
        REPORT.append(f'{HUB}: could not place {imp}')

save(HUB, s)
print('\n'.join(REPORT))
