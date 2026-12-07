import 'package:flutter/material.dart';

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
    required this.onPlayNineBall,
    required this.onPlaySpecial,
    required this.onPlayNoGuidelines,
    required this.onPlayMinigames,
    required this.onPlayFriends,
    required this.onPlayPractice,
    required this.onProfile,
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
  final VoidCallback onPlayNineBall;
  final VoidCallback onPlaySpecial;
  final VoidCallback onPlayNoGuidelines;
  final VoidCallback onPlayMinigames;
  final VoidCallback onPlayFriends;
  final VoidCallback onPlayPractice;
  final VoidCallback onProfile;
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
        // Two compositions, one breakpoint. At 600 px of height and
        // above, the hub is exactly the layout it has always been. Below
        // that - a phone in landscape is about 390 - the boxes are
        // sized in design units off that short height while the type
        // inside them is a fixed pixel, so the boxes come out smaller
        // than their own content and eleven of them overflow. The
        // compact version drops the lines that will not fit and gives
        // the rest a little more room; it never scales the type down,
        // because unreadable type is not a trade worth a tidier screen.
        final compact = size.height < 600;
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

        // Play cards are sized off the row's real width, not off the
        // design-unit pitch: the row is six cards across at every
        // screen, with a gap of 0.17 of a card between them. A fixed
        // 133 du pitch is 818 du for six, which is wider than a narrow
        // canvas, and the old code answered that by making two huge
        // cards and hiding the rest behind a scroll.
        final rowLeftPx = len(PoolHubLayout.playCardLeft);
        final rowWidthPx = (size.width - rowLeftPx).clamp(1.0, 1e6);
        const gapFactor = 0.17;
        final cardWidthPx =
            rowWidthPx / (PoolHubLayout.playCardCount +
                (PoolHubLayout.playCardCount - 1) * gapFactor);
        final cardGapPx = cardWidthPx * gapFactor;
        final cardPitchPx = cardWidthPx + cardGapPx;
        final cardHeightPx = cardWidthPx *
            (PoolHubLayout.playCardHeight / PoolHubLayout.playCardWidth);
        // One radius drives every inside measurement of the card (icon,
        // label, badge, padding), so the card scales as a unit.
        final cardRadius = cardWidthPx * 0.12;

        Widget cardAt(int index, Widget child) => Positioned(
              left: index * cardPitchPx,
              top: 0,
              width: cardWidthPx,
              height: cardHeightPx,
              child: child,
            );

        return Stack(
          children: [
            // ---------------------------------------------------- top bar
            at(PoolHubLayout.clubs, _Badge(
              icon: Icons.emoji_events_rounded,
              label: 'Clubs',
              onTap: onClubs,
              radius: len(10),
              compact: compact,
            )),
            // The side menu. 9 Ball and No Guideline keep the routes
            // they had as cards in the row; Tournament and Lucky Shot
            // are in the reference's menu and have no screen yet, so
            // they are drawn inert rather than wired to a fake action.
            at(PoolHubLayout.menuButton, _Badge(
              icon: Icons.menu_rounded,
              label: 'Menu',
              onTap: () => _openPoolSideMenu(
                context,
                onNineBall: onPlayNineBall,
                onNoGuidelines: onPlayNoGuidelines,
              ),
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.playerCard, GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onProfile,
              // Clipped to its own box, so the name and the coin value
              // cannot bleed over the badge beside it.
              child: ClipRect(
                child: _PlayerCard(
                  name: playerName,
                  level: level,
                  xpInto: xpIntoLevel,
                  xpFor: xpForLevel,
                  trophies: trophies,
                  radius: len(10),
                  compact: compact,
                ),
              ),
            )),
            at(PoolHubLayout.cues, _Badge(
              icon: Icons.sports_bar_rounded,
              label: 'Cues',
              count: cueCount,
              onTap: onCues,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.freeRewards, _Badge(
              icon: Icons.card_giftcard_rounded,
              label: 'Free Rewards',
              showRedDot: freeRewardAvailable,
              onTap: onFreeRewards,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.leaderboards, _Badge(
              icon: Icons.military_tech_rounded,
              label: 'Leaderboards',
              sub: _clock(seasonRemaining),
              onTap: onLeaderboards,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.shop, _Badge(
              icon: Icons.storefront_rounded,
              label: 'Shop',
              onTap: onShop,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.cashPill, _CurrencyPill(
              icon: Icons.payments_rounded,
              value: _money(cash),
              onPlus: onPlusCash,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.coinsPill, _CurrencyPill(
              icon: Icons.monetization_on_rounded,
              value: _money(coins),
              onPlus: onPlusCoins,
              radius: len(10),
              compact: compact,
            )),

            // ---------------------------------------------------- left tiles
            at(PoolHubLayout.breakNow, _TimerTile(
              title: 'Break Now!',
              remaining: breakNowRemaining,
              onTap: onBreakNow,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.limitedHoard, _TimerTile(
              title: 'Limited Hoard',
              remaining: limitedHoardRemaining,
              onTap: onLimitedHoard,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.mail, _RoundButton(
              icon: Icons.mail_rounded,
              count: unreadMail,
              onTap: onMail,
            )),

            // ---------------------------------------------------- logo
            // The reference's game logo sits centred above the play row,
            // in the slot the layout measures for it. Drawn here rather
            // than shipped as art: the bundled logo asset has no alpha
            // channel and reads as a grey square on this dark hall.
            at(PoolHubLayout.logo, const _HubLogo()),

            // ---------------------------------------------------- pass banner
            at(PoolHubLayout.passBanner, _PassBanner(
              level: passLevel,
              points: passPoints,
              remaining: seasonRemaining,
              badges: passBadges,
              onTap: onPass,
              onRankUp: onRankUp,
              radius: len(10),
              compact: compact,
            )),

            // ---------------------------------------------------- play cards
            // Exactly the reference's five, in its order. They are sized
            // off the row's width, so the count is what makes them the
            // reference's size; the row's own height follows the cards.
            Positioned(
              left: len(PoolHubLayout.playCardLeft),
              right: 0,
              top: len(PoolHubLayout.playCardTop),
              height: cardHeightPx,
              child: Align(
                alignment: Alignment.centerLeft,
                child: SizedBox(
                  width: rowWidthPx,
                  height: cardHeightPx,
                  child: Stack(
                    children: [
                      cardAt(
                        0,
                        _PlayCard(
                          label: 'Play\n1 on 1',
                          top: PoolHubLayout.play1v1Top,
                          peak: PoolHubLayout.play1v1Peak,
                          bottom: PoolHubLayout.play1v1Bottom,
                          onTap: onPlay1v1,
                          radius: cardRadius,
                        ),
                      ),
                      cardAt(
                        1,
                        _PlayCard(
                          label: 'Play\nEvents',
                          top: PoolHubLayout.playEventsTop,
                          peak: PoolHubLayout.playEventsPeak,
                          bottom: PoolHubLayout.playEventsBottom,
                          badge: eventsBadge,
                          onTap: onPlayEvents,
                          radius: cardRadius,
                        ),
                      ),
                      cardAt(
                        2,
                        _PlayCard(
                          label: 'Play\nSpecial',
                          top: PoolHubLayout.playSpecialTop,
                          peak: PoolHubLayout.playSpecialPeak,
                          bottom: PoolHubLayout.playSpecialBottom,
                          onTap: onPlaySpecial,
                          radius: cardRadius,
                        ),
                      ),
                      cardAt(
                        3,
                        _PlayCard(
                          label: 'Play\nMinigames',
                          top: PoolHubLayout.playMinigamesTop,
                          peak: PoolHubLayout.playMinigamesPeak,
                          bottom: PoolHubLayout.playMinigamesBottom,
                          badge: minigamesBadge,
                          onTap: onPlayMinigames,
                          radius: cardRadius,
                        ),
                      ),
                      cardAt(
                        4,
                        _PlayCard(
                          label: 'Play\nWith Friends',
                          top: PoolHubLayout.playFriendsTop,
                          peak: PoolHubLayout.playFriendsPeak,
                          bottom: PoolHubLayout.playFriendsBottom,
                          onTap: onPlayFriends,
                          radius: cardRadius,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // ---------------------------------------------------- mission + rounds
            at(PoolHubLayout.missionCard, _MissionCard(
              text: missionText,
              progress: missionProgress,
              remaining: missionRemaining,
              onTap: onMissions,
              radius: len(10),
              compact: compact,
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
              compact: compact,
            )),
            at(PoolHubLayout.boxTileB, _BoxTile(
              timer: boxTimers.length > 1 ? boxTimers[1] : '',
              price: boxPrices.length > 1 ? boxPrices[1] : 0,
              onTap: onBoxB,
              radius: len(10),
              compact: compact,
            )),
            at(PoolHubLayout.boxTileC, _BoxTile(
              timer: boxTimers.length > 2 ? boxTimers[2] : '',
              price: boxPrices.length > 2 ? boxPrices[2] : 0,
              onTap: onBoxC,
              radius: len(10),
              compact: compact,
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
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final double radius;
  final int? count;
  final String? sub;
  final bool showRedDot;
  final bool compact;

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
                  if (!compact && sub != null && sub!.isNotEmpty)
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
    this.compact = false,
  });

  final String name;
  final int level;
  final int xpInto;
  final int xpFor;
  final int trophies;
  final double radius;
  final bool compact;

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
            // The avatar is the tallest thing in this card. On a short
            // screen the card is 30 du tall, under 34 px of real
            // height, so the avatar would set the overflow on its own.
            width: compact ? 22 : 34,
            height: compact ? 22 : 34,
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
                if (!compact) const SizedBox(height: 2),
                if (!compact)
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
    this.compact = false,
  });

  final IconData icon;
  final String value;
  final VoidCallback onPlus;
  final double radius;
  final bool compact;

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
    this.compact = false,
  });

  final String title;
  final Duration? remaining;
  final VoidCallback onTap;
  final double radius;
  final bool compact;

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
            padding: EdgeInsets.all(radius * (compact ? 0.30 : 0.5)),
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
    this.compact = false,
  });

  final int level;
  final int points;
  final Duration remaining;
  final int badges;
  final VoidCallback onTap;
  final VoidCallback onRankUp;
  final double radius;
  final bool compact;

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
                padding: EdgeInsets.all(radius * (compact ? 0.28 : 0.5)),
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
                        if (!compact) const SizedBox(height: 2),
                        if (!compact)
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
    this.peak,
  });

  final String label;
  final Color top;
  final Color bottom;

  /// The lit band of the card, sampled off the reference. Null on cards
  /// the reference's row does not carry, and the painter then derives a
  /// peak from [top] so every card still reads as a lit capsule.
  final Color? peak;
  final VoidCallback onTap;
  final double radius;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          // A contact shadow under the card, then a coloured bloom in the
          // card's own hue: light comes from above, so the shadow sits
          // straight down and the bloom spreads below the card.
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: radius * 1.7,
            offset: Offset(0, radius * 0.5),
          ),
          BoxShadow(
            color: bottom.withValues(alpha: 0.30),
            blurRadius: radius * 2.4,
            offset: Offset(0, radius * 0.35),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: PoolCardSurfacePainter(
                  top: top,
                  bottom: bottom,
                  peak: peak,
                ),
              ),
            ),
            // The mode icon: 40 du, centred in the card's upper half,
            // drawn from assets/pool/ at the size the set was made for.
            Positioned(
              top: radius * 0.55,
              left: 0,
              right: 0,
              child: Center(
                child: SizedBox(
                  width: radius * 2.87,
                  height: radius * 2.87,
                  child: _iconFor(label) != null
                      ? Image.asset(
                          _iconFor(label)!,
                          fit: BoxFit.contain,
                          filterQuality: FilterQuality.medium,
                        )
                      : _drawnIcon(label) ?? const SizedBox.shrink(),
                ),
              ),
            ),
            Positioned.fill(
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onTap,
                  child: Stack(
                    children: [
                      // The label sits low in the card, as in the
                      // reference, so the icon has the upper half.
                      Align(
                        alignment: const Alignment(0, 0.6),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: radius * 0.5,
                          ),
                          // Scale down rather than overflow: a longer label
                          // shrinks to the card's inner width, so it cannot
                          // crowd or run past the edge on a narrow phone.
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: radius * 1.7,
                                height: 1.05,
                                fontWeight: FontWeight.w900,
                                shadows: const [
                                  Shadow(
                                    color: Color(0x99000000),
                                    offset: Offset(0, 2),
                                    blurRadius: 4,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (badge)
                        Positioned(
                          top: radius * 0.5,
                          right: radius * 0.5,
                          child: Container(
                            width: radius * 1.2,
                            height: radius * 1.2,
                            decoration: BoxDecoration(
                              color: PoolHubLayout.badgeGreen,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 1),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The mode icon, from assets/pool/. Practice Offline has none, as in
  /// the reference.
  /// Cards whose glyph is drawn rather than shipped as an asset. Same
  /// optical size as the asset icons (2.87 radii square) and the same
  /// white-on-card ink, so it reads as one family.
  static Widget? _drawnIcon(String label) {
    if (label.contains('No Guidelines')) return const _NoGuideGlyph();
    if (label.contains('9 Ball')) return const _NineBallGlyph();
    // 1 on 1 is drawn too: at the 40 px the card gives its icon, the
    // shipped crossed-cues art is two thin diagonals that read as a
    // stray X over the label, so the card gets a cue and a ball instead.
    if (label.contains('1 on 1')) return const _CueGlyph();
    return null;
  }

  static String? _iconFor(String label) {
    if (label.contains('Events')) return 'assets/pool/ic_ticket.png';
    if (label.contains('Special')) return 'assets/pool/ic_8ball.png';
    if (label.contains('Minigames')) return 'assets/pool/ic_dice.png';
    if (label.contains('Friends')) return 'assets/pool/ic_friends.png';
    return null;
  }
}

/// The 9 Ball glyph: a ball disc with a 9 on it, drawn so the card
/// carries a mode mark without a new asset. Same ink as the others.
class _NineBallGlyph extends StatelessWidget {
  const _NineBallGlyph();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _NineBallGlyphPainter());
  }
}

class _NineBallGlyphPainter extends CustomPainter {
  const _NineBallGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.shortestSide * 0.42;
    canvas.drawCircle(c, r, Paint()..color = Colors.white.withValues(alpha: 0.94));
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()..color = const Color(0xFF8E2A22),
    );
    final tp = TextPainter(
      text: TextSpan(
        text: '9',
        style: TextStyle(
          color: Colors.white,
          fontSize: size.shortestSide * 0.34,
          fontWeight: FontWeight.w900,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(
      canvas,
      Offset(c.dx - tp.width / 2, c.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _NineBallGlyphPainter oldDelegate) => false;
}

/// The No Guidelines glyph: a cue line with a diagonal slash through
/// it, drawn rather than shipped as an asset. A short tapered cue on
/// the horizontal, a slash corner to corner, and a soft dark outline so
/// it holds against the card's red.
class _NoGuideGlyph extends StatelessWidget {
  const _NoGuideGlyph();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _NoGuideGlyphPainter());
  }
}

class _NoGuideGlyphPainter extends CustomPainter {
  const _NoGuideGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final ink = Colors.white.withValues(alpha: 0.94);
    final shade = const Color(0xFF5A140F).withValues(alpha: 0.55);
    final cy = h * 0.5;

    // The cue: a tapered bar, thin at the tip on the left, wide at the
    // butt on the right, with a small collar a third of the way in.
    final cue = Path()
      ..moveTo(w * 0.08, cy - h * 0.060)
      ..lineTo(w * 0.92, cy - h * 0.140)
      ..lineTo(w * 0.92, cy + h * 0.140)
      ..lineTo(w * 0.08, cy + h * 0.060)
      ..close();
    canvas.drawPath(cue, Paint()..color = ink);
    canvas.drawLine(
      Offset(w * 0.66, cy - h * 0.125),
      Offset(w * 0.66, cy + h * 0.125),
      Paint()
        ..color = shade
        ..strokeWidth = h * 0.05,
    );

    // The slash: a thin bar corner to corner, with a dark edging so it
    // stays readable where it crosses the cue.
    final a = Offset(w * 0.20, h * 0.86);
    final b = Offset(w * 0.80, h * 0.14);
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = shade
        ..strokeWidth = h * 0.20
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = ink
        ..strokeWidth = h * 0.11
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _NoGuideGlyphPainter oldDelegate) => false;
}

/// The surface of a card: a vertical gradient that darkens toward the
/// bottom, a gloss sheen across the upper third, a light inner edge along
/// the top, and a shade along the bottom. The reference's cards read as
/// raised because of that light edge and the sheen, not because of a
/// fill.
class PoolCardSurfacePainter extends CustomPainter {
  const PoolCardSurfacePainter({
    required this.top,
    required this.bottom,
    this.peak,
  });

  final Color top;
  final Color bottom;
  final Color? peak;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide * 0.10));

    // Body: a lit capsule, not a card that fades darker downwards. The
    // reference's cards are deep at the rim, brightest in a band just
    // below the middle, and deeper again at the foot. [peak] is that
    // band, sampled per card; where a card has no sampled peak the
    // painter lifts its own top colour so the shape still holds.
    final lit = peak ?? Color.lerp(top, Colors.white, 0.28)!;
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            top,
            Color.lerp(top, lit, 0.60)!,
            lit,
            Color.lerp(lit, bottom, 0.55)!,
            bottom,
          ],
          stops: const [0.0, 0.20, 0.50, 0.80, 1.0],
        ).createShader(rect),
    );

    // Gloss: the reference's light sits on the middle of the card, not on
    // its top edge, so the sheen is centred there and fades both ways.
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.0),
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0.0),
          ],
          stops: const [0.15, 0.50, 0.82],
        ).createShader(rect),
    );

    // Bottom shade, so the card sits on its shadow.
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.78, size.width, size.height * 0.22),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Colors.black.withValues(alpha: 0.0), Colors.black.withValues(alpha: 0.20)],
        ).createShader(Rect.fromLTWH(0, size.height * 0.78, size.width, size.height * 0.22)),
    );
    canvas.restore();

    // Light inner edge along the top and down the left, the way a bevel
    // catches the light.
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.016
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.65),
          Colors.white.withValues(alpha: 0.10),
        ],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(edge.strokeWidth / 2),
        Radius.circular(size.shortestSide * 0.09),
      ),
      edge,
    );
  }

  @override
  bool shouldRepaint(PoolCardSurfacePainter old) =>
      old.top != top || old.bottom != bottom || old.peak != peak;
}


class _MissionCard extends StatelessWidget {
  const _MissionCard({
    required this.text,
    required this.progress,
    required this.remaining,
    required this.onTap,
    required this.radius,
    this.compact = false,
  });

  final String text;
  final int progress;
  final Duration remaining;
  final VoidCallback onTap;
  final double radius;
  final bool compact;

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
            padding: EdgeInsets.all(radius * (compact ? 0.30 : 0.5)),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        text,
                        maxLines: compact ? 2 : 3,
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
  const _BoxSlotCard({
    required this.onTap,
    required this.radius,
    this.compact = false,
  });
  final VoidCallback onTap;
  final double radius;
  final bool compact;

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
    this.compact = false,
  });

  final String timer;
  final int price;
  final VoidCallback onTap;
  final double radius;
  final bool compact;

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
              Expanded(
                child: Icon(Icons.inventory_2_rounded,
                    color: PoolHubLayout.gold, size: compact ? 22 : 34),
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

/// The hub's side menu, opened from the hamburger in the top bar.
///
/// 9 Ball and No Guideline are the two entries that do something: they
/// keep the routes they had as cards in the play row. Tournament and
/// Lucky Shot are in the reference's menu and have no screen behind
/// them, so they are drawn dimmed with no tap handler at all: visible,
/// and visibly inert, rather than wired to an action that does nothing.
class _PoolSideMenu extends StatelessWidget {
  const _PoolSideMenu({
    required this.onNineBall,
    required this.onNoGuidelines,
  });

  final VoidCallback onNineBall;
  final VoidCallback onNoGuidelines;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = PoolHubLayout.lengthOn(PoolHubLayout.sideMenuWidth, size);
    final pad = w * 0.06;

    Widget entry(String label, IconData icon, VoidCallback? onTap) {
      final live = onTap != null;
      return Padding(
        padding: EdgeInsets.only(bottom: w * 0.035),
        child: Material(
          color: live ? const Color(0xCC10203A) : const Color(0x4D10203A),
          borderRadius: BorderRadius.circular(w * 0.05),
          child: InkWell(
            borderRadius: BorderRadius.circular(w * 0.05),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: pad,
                vertical: w * 0.055,
              ),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: w * 0.11,
                    color: live
                        ? PoolHubLayout.gold
                        : PoolHubLayout.gold.withValues(alpha: 0.30),
                  ),
                  SizedBox(width: pad),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: live
                            ? Colors.white
                            : Colors.white.withValues(alpha: 0.35),
                        fontSize: w * 0.068,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        width: w,
        height: size.height,
        decoration: BoxDecoration(
          color: const Color(0xF206050E),
          border: Border(
            right: BorderSide(
              color: PoolHubLayout.gold.withValues(alpha: 0.35),
            ),
          ),
        ),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(pad),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: w * 0.05),
                  child: Text(
                    'KIVOO POOL',
                    style: TextStyle(
                      color: PoolHubLayout.gold,
                      fontSize: w * 0.078,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 2,
                    ),
                  ),
                ),
                entry('9 Ball', Icons.sports_baseball_rounded, () {
                  Navigator.of(context).pop();
                  onNineBall();
                }),
                entry('Tournament', Icons.emoji_events_rounded, null),
                entry('No Guideline', Icons.visibility_off_rounded, () {
                  Navigator.of(context).pop();
                  onNoGuidelines();
                }),
                entry('Lucky Shot', Icons.casino_rounded, null),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Opens the hub's side menu over the hub, sliding in from the left.
Future<void> _openPoolSideMenu(
  BuildContext context, {
  required VoidCallback onNineBall,
  required VoidCallback onNoGuidelines,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Side menu',
    barrierColor: Colors.black54,
    transitionDuration: const Duration(milliseconds: 180),
    pageBuilder: (ctx, _, __) => _PoolSideMenu(
      onNineBall: onNineBall,
      onNoGuidelines: onNoGuidelines,
    ),
    transitionBuilder: (ctx, anim, _, child) => SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOutCubic)),
      child: child,
    ),
  );
}

/// The pool hub's own mark, centred above the play row.
class _HubLogo extends StatelessWidget {
  const _HubLogo();

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.contain,
        child: Text(
          'KIVOO POOL',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: 26,
            height: 1.0,
            fontWeight: FontWeight.w900,
            letterSpacing: 3,
            shadows: [
              Shadow(
                color: const Color(0xFF7C3AED).withValues(alpha: 0.85),
                blurRadius: 16,
              ),
              const Shadow(
                color: Color(0x99000000),
                offset: Offset(0, 2),
                blurRadius: 4,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The 1 on 1 card's glyph: a cue aimed at a ball, drawn instead of the
/// shipped crossed-cues art. Same white ink and the same optical box as
/// the asset icons, so it reads as one family with the other four.
class _CueGlyph extends StatelessWidget {
  const _CueGlyph();

  @override
  Widget build(BuildContext context) {
    return CustomPaint(painter: _CueGlyphPainter());
  }
}

class _CueGlyphPainter extends CustomPainter {
  const _CueGlyphPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    if (s <= 0) return;
    final ink = Paint()..color = Colors.white.withValues(alpha: 0.94);
    // The ball, low and to the left.
    final ball = Offset(s * 0.32, s * 0.70);
    final ballR = s * 0.19;
    canvas.drawCircle(ball, ballR, ink);
    // The cue: a tapered stick from the upper right down to the ball.
    final tip = Offset(s * 0.94, s * 0.06);
    final butt = Offset(ball.dx + ballR * 0.85, ball.dy - ballR * 0.85);
    final dir = butt - tip;
    final u = dir / dir.distance;
    final n = Offset(-u.dy, u.dx);
    final wTip = s * 0.028;
    final wButt = s * 0.070;
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx + n.dx * wTip, tip.dy + n.dy * wTip)
        ..lineTo(butt.dx + n.dx * wButt, butt.dy + n.dy * wButt)
        ..lineTo(butt.dx - n.dx * wButt, butt.dy - n.dy * wButt)
        ..lineTo(tip.dx - n.dx * wTip, tip.dy - n.dy * wTip)
        ..close(),
      ink,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
