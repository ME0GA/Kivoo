import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_hub_layout.dart';
import 'pool_hub_theme.dart';

/// The pool hub body, laid out to the reference lobby.
///
/// Every position and size comes from [PoolHubLayout], so measured dp
/// values from the APK drop in there and this widget does not change.
/// The widget owns no state and no services: the hub passes in the live
/// numbers and one callback per button, and every button does something
/// real — there are no decorative tiles here.
class _PoolHubBody extends StatelessWidget {
  const _PoolHubBody({
    super.key,
    required this.boxTrayOpen,
    required this.onToggleBoxTray,
    required this.onCollapseTray,
    required this.boxReady,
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

  /// Whether the box tray is open. The wrapper above owns it, because
  /// the practice card has to move when the tray does.
  final bool boxTrayOpen;
  final VoidCallback onToggleBoxTray;
  final VoidCallback onCollapseTray;

  /// One flag per box slot: true when that box has finished unlocking
  /// and is waiting to be opened. The tab's badge counts these, and
  /// shows nothing at all when none are ready.
  final List<bool> boxReady;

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
        // the rest a little more room. It does not shrink type to win
        // space back: a box that cannot hold its own words is laid out
        // at design size and fitted as one piece instead (see atFit),
        // so it gets smaller without breaking a word.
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

        /// A rect inside the top bar's own space: the design's canvas,
        /// scaled as one piece by the bar's FittedBox.
        Widget atBar(Rect design, Widget child) => Positioned(
              left: len(design.left),
              top: len(design.top),
              width: len(design.width),
              height: len(design.height),
              child: child,
            );

        /// A rect whose contents keep their design size and are scaled
        /// as one piece into whatever box the canvas leaves them.
        ///
        /// A box measured in du shrinks with the canvas, but the type
        /// and glyphs inside it are fixed pixels, so on a canvas
        /// narrower than the design the words run out of room and break
        /// mid-word ("Vaul / t"). Laid out at design size and fitted,
        /// the whole tile shrinks together instead, and a word never
        /// breaks.
        Widget atFit(Rect design, Widget child) {
          final rect = r(design);
          return Positioned(
            left: rect.left,
            top: rect.top,
            width: rect.width,
            height: rect.height,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: len(design.width),
                height: len(design.height),
                child: child,
              ),
            ),
          );
        }

        // The box tray: one box that holds both the tab and the three
        // slots, so the slots can slide out of it and be clipped by it.
        final trayRect = r(const Rect.fromLTRB(240, 255, 435, 317));
        Rect inTray(Rect design) {
          final rr = r(design);
          return Rect.fromLTWH(
            rr.left - trayRect.left,
            rr.top - trayRect.top,
            rr.width,
            rr.height,
          );
        }

        Widget trayAt(Rect design, Widget child) {
          final rr = inTray(design);
          return Positioned(
            left: rr.left,
            top: rr.top,
            width: rr.width,
            height: rr.height,
            child: child,
          );
        }

        // The practice card takes the space the tray leaves: wide while
        // the tray is closed, back to its own left edge when it opens.
        final practiceRect = r(
          boxTrayOpen
              ? PoolHubLayout.practiceCard
              : PoolHubLayout.practiceCardCollapsed,
        );
        final readyBoxes = boxReady.where((v) => v).length;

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
        // Harder corners than the reference's 0.12: the row is
        // ours now, and a tighter radius is what makes it read as
        // Kivoo's rather than a copy.
        final cardRadius = cardWidthPx * 0.07;

        Widget cardAt(int index, Widget child) => Positioned(
              left: index * cardPitchPx,
              top: 0,
              width: cardWidthPx,
              height: cardHeightPx,
              child: child,
            );

        return Stack(
          children: [
            // The world behind the hub: one still, one controller, and
            // every moving thing painted on its own layer above the
            // still, so the cards above it never rebuild for a beam.
            const Positioned.fill(child: PoolHubBackdrop()),

            // The hub's own canvas, centred in the window. The world
            // fills whatever the window is; the hub keeps its 16:9 floor
            // and sits in the middle of the screen instead of hugging
            // the top with the world's floor running away under it.
            Positioned.fill(
              child: Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: size.width,
                  height: len(PoolHubLayout.designHeight),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      // A tap anywhere on the hub closes the tray. It
                      // sits under everything else, so every badge, card
                      // and slot still gets its own tap first.
                      if (boxTrayOpen)
                        Positioned.fill(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onCollapseTray,
                            child: const SizedBox.expand(),
                          ),
                        ),
                // ---------------------------------------------------- top bar
                // One bar, laid out in the design's own space and scaled as a
                // group when the screen cannot hold it.
                //
                // These used to be absolute rects on the outer canvas. That
                // only works while the canvas is at least as wide as the
                // design: a few design units short, the right-hand cluster
                // shifted left, landed on Leaderboards and painted over the
                // end of its label, and on a tall canvas the whole bar
                // collapsed. Laid out here instead, the badges cannot reach
                // each other at any size, and when there is not enough room
                // the bar shrinks rather than colliding.
                Positioned(
                  left: 0,
                  top: 0,
                  // The app's back and settings buttons sit on the right edge,
                  // so the bar ends where they begin and the whole bar scales
                  // into what is left, rather than having its right-hand
                  // badges slid left over the ones before them.
                  right: len(PoolHubLayout.appChromeGutter),
                  height: len(PoolHubLayout.topBarHeight + 6),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: SizedBox(
                      // The design's width plus the gutter the app's own back
                      // and settings buttons need on the right.
                      width: len(
                        PoolHubLayout.designWidth + PoolHubLayout.appChromeGutter,
                      ),
                      height: len(PoolHubLayout.topBarHeight + 6),
                      child: Stack(
                        children: [
                          atBar(PoolHubLayout.clubs, _Badge(
                            emblem: 'assets/hub/badge_clubs.png',
                            label: 'Clubs',
                            onTap: onClubs,
                            radius: len(10),
                            compact: compact,
                          )),
                          // The side menu. 9 Ball and No Guideline keep the
                          // routes they had as cards in the row; Tournament
                          // and Lucky Shot are in the reference's menu and
                          // have no screen yet, so they are drawn inert
                          // rather than wired to a fake action.
                          atBar(PoolHubLayout.menuButton, _Badge(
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
                          atBar(PoolHubLayout.playerCard, GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: onProfile,
                            // Clipped to its own box, so the name and the coin
                            // value cannot bleed over the badge beside it.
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
                          atBar(PoolHubLayout.cues, _Badge(
                            emblem: 'assets/hub/badge_cues.png',
                            accent: const Color(0xFFFFC98A),
                            label: 'Cues',
                            count: cueCount,
                            onTap: onCues,
                            radius: len(10),
                            compact: compact,
                          )),
                          atBar(PoolHubLayout.freeRewards, _Badge(
                            emblem: 'assets/hub/badge_rewards.png',
                            accent: const Color(0xFF7BE495),
                            label: 'Free Rewards',
                            showRedDot: freeRewardAvailable,
                            onTap: onFreeRewards,
                            radius: len(10),
                            compact: compact,
                          )),
                          atBar(PoolHubLayout.leaderboards, _Badge(
                            emblem: 'assets/hub/badge_leaderboards.png',
                            accent: const Color(0xFFD7E2F2),
                            label: 'Leaderboards',
                            sub: _clock(seasonRemaining),
                            onTap: onLeaderboards,
                            radius: len(10),
                            compact: compact,
                          )),
                          atBar(PoolHubLayout.shop, _Badge(
                            emblem: 'assets/hub/badge_shop.png',
                            accent: const Color(0xFFFF9B7A),
                            label: 'Shop',
                            onTap: onShop,
                            radius: len(10),
                            compact: compact,
                          )),
                          atBar(PoolHubLayout.cashPill, _CurrencyPill(
                            emblem: 'assets/hub/pill_cash.png',
                            value: _money(cash),
                            onPlus: onPlusCash,
                            radius: len(10),
                            compact: compact,
                          )),
                          atBar(PoolHubLayout.coinsPill, _CurrencyPill(
                            emblem: 'assets/hub/pill_coins.png',
                            value: _money(coins),
                            onPlus: onPlusCoins,
                            radius: len(10),
                            compact: compact,
                          )),
                        ],
                      ),
                    ),
                  ),
                ),

                // ---------------------------------------------------- left tiles
                atFit(PoolHubLayout.breakNow, _TimerTile(
                  title: 'Open Table',
                  remaining: breakNowRemaining,
                  emblem: _ChipEmblemKind.tableLamp,
                  accent: PoolHubLayout.gold,
                  onTap: onBreakNow,
                  radius: len(10),
                  compact: compact,
                )),
                atFit(PoolHubLayout.limitedHoard, _TimerTile(
                  title: 'Vault Run',
                  remaining: limitedHoardRemaining,
                  emblem: _ChipEmblemKind.vault,
                  accent: const Color(0xFFFF8A5C),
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
                // channel and reads as a grey square on this dark hall, and
                // the reference's own mark is not ours to copy.
                // Restored on top of patch68, whose copy predates it.
                at(PoolHubLayout.logo, const _HubLogo()),

                // ---------------------------------------------------- pass banner
                atFit(PoolHubLayout.passBanner, _PassBanner(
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
                              label: 'Blitz',
                              emblem: 'assets/hub/hub_blitz.png',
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
                              label: 'Cup Run',
                              emblem: 'assets/hub/hub_cuprun.png',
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
                              label: 'Trials',
                              emblem: 'assets/hub/hub_trials.png',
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
                              label: 'Arcade',
                              emblem: 'assets/hub/hub_arcade.png',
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
                              label: 'Squad',
                              emblem: 'assets/hub/hub_squad.png',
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
                  emblem: 'assets/hub/nav_events.png',
                  accent: const Color(0xFFFF8A5C),
                  onTap: onGift,
                )),
                at(PoolHubLayout.friendsButton, _RoundButton(
                  emblem: 'assets/hub/nav_friends.png',
                  accent: const Color(0xFF5CE0D0),
                  live: true,
                  onTap: onFriendsLive,
                )),
                at(PoolHubLayout.watchButton, _RoundButton(
                  emblem: 'assets/hub/nav_leader.png',
                  live: true,
                  onTap: onWatchLive,
                )),

                // ---------------------------------------------------- box tray
                // The boxes are a drawer, collapsed every time the hub
                // opens. The crate is the tab; the three slots slide out
                // of the space to its right, flat and fast, no overshoot.
                Positioned(
                  left: trayRect.left,
                  top: trayRect.top,
                  width: trayRect.width,
                  height: trayRect.height,
                  child: ClipRect(
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: IgnorePointer(
                            ignoring: !boxTrayOpen,
                            child: AnimatedSlide(
                              offset: boxTrayOpen
                                  ? Offset.zero
                                  : const Offset(-1, 0),
                              duration: const Duration(milliseconds: 170),
                              curve: Curves.easeOut,
                              child: AnimatedOpacity(
                                opacity: boxTrayOpen ? 1 : 0,
                                duration: const Duration(milliseconds: 130),
                                curve: Curves.easeOut,
                                child: Stack(
                                  children: [
                                    trayAt(
                                      PoolHubLayout.boxTileA,
                                      _BoxTile(
                                        timer: boxTimers.isNotEmpty
                                            ? boxTimers[0]
                                            : '',
                                        price: boxPrices.isNotEmpty
                                            ? boxPrices[0]
                                            : 0,
                                        onTap: onBoxA,
                                        radius: len(10),
                                        compact: compact,
                                      ),
                                    ),
                                    trayAt(
                                      PoolHubLayout.boxTileB,
                                      _BoxTile(
                                        timer: boxTimers.length > 1
                                            ? boxTimers[1]
                                            : '',
                                        price: boxPrices.length > 1
                                            ? boxPrices[1]
                                            : 0,
                                        onTap: onBoxB,
                                        radius: len(10),
                                        compact: compact,
                                      ),
                                    ),
                                    trayAt(
                                      PoolHubLayout.boxTileC,
                                      _BoxTile(
                                        timer: boxTimers.length > 2
                                            ? boxTimers[2]
                                            : '',
                                        price: boxPrices.length > 2
                                            ? boxPrices[2]
                                            : 0,
                                        onTap: onBoxC,
                                        radius: len(10),
                                        compact: compact,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        trayAt(
                          PoolHubLayout.boxSlot,
                          _BoxTab(
                            onTap: onToggleBoxTray,
                            radius: len(10),
                            open: boxTrayOpen,
                            ready: readyBoxes,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // -------------------------------------------------- practice
                // The band's right third was empty at every size. This is
                // the one mode with a screen behind it and no way in from
                // the hub, so it takes the space rather than a filler
                // panel: the player can warm up without touching rank.
                // With the tray closed it runs from the tab to the same
                // right edge, and it moves back when the tray opens.
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 170),
                  curve: Curves.easeOut,
                  left: practiceRect.left,
                  top: practiceRect.top,
                  width: practiceRect.width,
                  height: practiceRect.height,
                  child: _PracticeCard(
                    onTap: onPlayPractice,
                    radius: len(10),
                    compact: compact,
                  ),
                ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- pieces

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.onTap,
    required this.radius,
    this.icon,
    this.emblem,
    this.accent = PoolHubLayout.gold,
    this.count,
    this.sub,
    this.showRedDot = false,
    this.compact = false,
  });

  final String label;
  final VoidCallback onTap;
  final double radius;

  /// A drawn glyph, for the controls that are not illustrated (the side
  /// menu). Exactly one of [icon] and [emblem] is set.
  final IconData? icon;

  /// The badge's own picture, shipped in assets/hub/. The badge is that
  /// picture on a plate, not a word on a coloured box.
  final String? emblem;

  /// The badge's accent: it lights the rim and the glow behind the
  /// picture, and it is never the plate's fill.
  final Color accent;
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
            // The plate: accent rim, a gloss across the top and an
            // inner shadow along the bottom, so the badge has depth
            // instead of being a flat rounded rectangle.
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _PlatePainter(accent: accent, radius: radius),
                ),
              ),
            ),
            // Laid out against the badge's own box, so every part of it
            // is bounded in pixels: the picture follows the height, and
            // the label gets an explicit width and height instead of an
            // unbounded line. A FittedBox handed no width lays the text
            // out at its natural size, so the overflow lands on whatever
            // is beside the badge.
            LayoutBuilder(
              builder: (context, box) {
                final double h = box.maxHeight.isFinite ? box.maxHeight : 30;
                final double w = box.maxWidth.isFinite ? box.maxWidth : 60;
                final double pad = radius * 0.6;
                final double labelW = math.max(1.0, w - pad * 2);
                final double iconSize = math.max(9.0, math.min(20.0, h * 0.56));
                final double labelH =
                    math.max(6.0, math.min(13.0, h - iconSize - 1));
                final bool showSub = !compact && sub != null && sub!.isNotEmpty;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: pad),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        width: iconSize,
                        height: iconSize,
                        child: emblem != null
                            ? Image.asset(
                                emblem!,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.high,
                              )
                            : Icon(icon,
                                color: PoolHubLayout.gold, size: iconSize),
                      ),
                      const SizedBox(height: 1),
                      // Shrinks to its box rather than ending in an
                      // ellipsis: a badge that reads "Leaderbo." is
                      // broken, and one that reads a point smaller is not.
                      SizedBox(
                        width: labelW,
                        height: labelH,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      if (showSub)
                        SizedBox(
                          width: labelW,
                          height: 9,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              sub!,
                              maxLines: 1,
                              softWrap: false,
                              style: const TextStyle(
                                color: Color(0xFFBFD0E8),
                                fontSize: 8,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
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
    required this.emblem,
    required this.value,
    required this.onPlus,
    required this.radius,
    this.compact = false,
  });

  /// The coin or note stack shipped in assets/hub/.
  final String emblem;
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
          child: Stack(
            children: [
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: _PlatePainter(
                      accent: PoolHubLayout.gold,
                      radius: radius,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.only(
                  left: radius * 0.5,
                  right: radius * 1.5,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 17,
                      height: 17,
                      child: Image.asset(
                        emblem,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                      ),
                    ),
                    const SizedBox(width: 4),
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
    required this.emblem,
    required this.accent,
    required this.onTap,
    required this.radius,
    this.compact = false,
  });

  final String title;
  final Duration? remaining;
  final _ChipEmblemKind emblem;
  final Color accent;
  final VoidCallback onTap;
  final double radius;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: radius * 1.2,
            offset: Offset(0, radius * 0.35),
          ),
          BoxShadow(
            color: accent.withValues(alpha: 0.22),
            blurRadius: radius * 1.8,
            offset: Offset(0, radius * 0.3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              // A deep plate in the chip's own hue, with its emblem lit on
              // it: the chip is a small scene now, not a coloured box.
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(accent, Colors.black, 0.74)!,
                  Color.lerp(accent, Colors.black, 0.90)!,
                ],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: accent.withValues(alpha: 0.55),
                width: radius * 0.10,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: radius * (compact ? 0.32 : 0.45),
                  vertical: radius * 0.22,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: radius * (compact ? 1.5 : 1.9),
                      height: radius * (compact ? 1.5 : 1.9),
                      child: CustomPaint(
                        painter: _ChipEmblemPainter(
                          kind: emblem,
                          color: accent,
                        ),
                      ),
                    ),
                    SizedBox(width: radius * 0.28),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          // The label wraps to its two lines before
                          // anything is cut.
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.clip,
                              style: TextStyle(
                                color: const Color(0xFFFFF1DC),
                                fontSize: compact ? 8.5 : 10,
                                height: 1.0,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          SizedBox(height: radius * 0.12),
                          Row(
                            children: [
                              // The clock glyph is the first thing to go
                              // when the tile is tight: the time itself is
                              // the information, the icon is not.
                              if (!compact) ...[
                                Icon(
                                  Icons.schedule_rounded,
                                  size: 10,
                                  color: accent,
                                ),
                                const SizedBox(width: 2),
                              ],
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    _PoolHubBody._clock(remaining),
                                    maxLines: 1,
                                    softWrap: false,
                                    style: TextStyle(
                                      color: accent,
                                      fontSize: compact ? 8.5 : 9.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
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
    final gold = PoolHubLayout.gold;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: radius * 1.2,
            offset: Offset(0, radius * 0.35),
          ),
          BoxShadow(
            color: gold.withValues(alpha: 0.18),
            blurRadius: radius * 1.9,
            offset: Offset(0, radius * 0.3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Material(
          color: Colors.transparent,
          child: Ink(
            decoration: BoxDecoration(
              // A dark plate, not a blue block: the gold is the accent,
              // the plate is the night the accent sits in.
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF171A2E), Color(0xFF08090F)],
              ),
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(
                color: gold.withValues(alpha: 0.55),
                width: radius * 0.10,
              ),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onTap,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Padding(
                    // Tighter than the plate's border on a tall canvas:
                    // three lines at design size are taller than the
                    // inner box, and the last line was sitting on the
                    // border. The words fit now instead of hanging
                    // over the edge.
                    padding: EdgeInsets.all(radius * (compact ? 0.28 : 0.42)),
                    child: Row(
                      children: [
                        SizedBox(
                          width: radius * (compact ? 1.7 : 2.2),
                          height: radius * (compact ? 1.7 : 2.2),
                          child: CustomPaint(
                            painter: _ChipEmblemPainter(
                              kind: _ChipEmblemKind.lane,
                              color: gold,
                            ),
                          ),
                        ),
                        SizedBox(width: radius * 0.3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // The lane's name keeps its whole width:
                              // the plate gives it room and the button
                              // gives up its own.
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  'SEASON LANE',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: TextStyle(
                                    color: gold,
                                    fontSize: compact ? 8.5 : 10,
                                    height: 1.05,
                                    letterSpacing: compact ? 0.2 : 0.6,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                              if (!compact) const SizedBox(height: 1),
                              if (!compact)
                                // The countdown gets the same bound as the
                                // label. In a plain Row its text is laid
                                // out at its natural width and runs on
                                // under the Climb button, which is what
                                // was cutting the last character off
                                // "27d 22h".
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment:
                                      AlignmentDirectional.centerStart,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(Icons.schedule_rounded,
                                          size: 9,
                                          color: const Color(0xFFBFD0E8)),
                                      const SizedBox(width: 2),
                                      Text(
                                        _PoolHubBody._clock(remaining),
                                        maxLines: 1,
                                        softWrap: false,
                                        style: const TextStyle(
                                          color: Color(0xFFBFD0E8),
                                          fontSize: 9,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 1),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: AlignmentDirectional.centerStart,
                                child: Text(
                                  'LV $level  $points',
                                  maxLines: 1,
                                  softWrap: false,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 9,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        SizedBox(width: radius * 0.3),
                        Material(
                          color: Colors.transparent,
                          child: Ink(
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF46D63A), Color(0xFF1E8A17)],
                              ),
                              borderRadius: BorderRadius.circular(radius * 0.6),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.55),
                                width: radius * 0.08,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(radius * 0.6),
                              onTap: onRankUp,
                              child: Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: radius * (compact ? 0.32 : 0.55),
                                  vertical: radius * (compact ? 0.28 : 0.35),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox(
                                      width: radius * (compact ? 1.0 : 1.2),
                                      height: radius * (compact ? 1.0 : 1.2),
                                      child: const CustomPaint(
                                        painter: _ChipEmblemPainter(
                                          kind: _ChipEmblemKind.climb,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: radius * 0.2),
                                    Text(
                                      'Climb',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: compact ? 9 : 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ],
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
        ),
      ),
    );
  }
}

class _PlayCard extends StatelessWidget {
  const _PlayCard({
    required this.label,
    required this.emblem,
    required this.top,
    required this.bottom,
    required this.onTap,
    required this.radius,
    this.badge = false,
    this.peak,
  });

  final String label;

  /// The card's face: a square scene shipped in assets/hub/. The card is
  /// that scene, not a colour with a word on it.
  final String emblem;

  final Color top;
  final Color bottom;

  /// The card's own accent, sampled off the reference. It lights the rim
  /// and the label's scrim; it is never the card's fill.
  final Color? peak;
  final VoidCallback onTap;
  final double radius;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    final accent = peak ?? Color.lerp(top, bottom, 0.5)!;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          // The contact shadow, then the card's own bloom: the row reads
          // as five lit objects standing in the hall, not five stickers.
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.55),
            blurRadius: radius * 1.7,
            offset: Offset(0, radius * 0.55),
          ),
          BoxShadow(
            color: accent.withValues(alpha: 0.30),
            blurRadius: radius * 2.6,
            offset: Offset(0, radius * 0.45),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // The scene, riding high so the foot of the card is free.
            Image.asset(
              emblem,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -0.22),
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
            // The label's scrim, the inner shadow and the rim light.
            CustomPaint(
              painter: PoolCardSurfacePainter(accent: accent, radius: radius),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                child: Stack(
                  children: [
                    // The label is the last thing on the card, not the
                    // design: small, low, and it never grows to fill.
                    Positioned(
                      left: radius * 0.62,
                      right: radius * 0.62,
                      bottom: radius * 0.52,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          label.toUpperCase(),
                          maxLines: 1,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: radius * 1.08,
                            height: 1.0,
                            letterSpacing: radius * 0.11,
                            fontWeight: FontWeight.w800,
                            shadows: const [
                              Shadow(
                                color: Color(0xCC000000),
                                offset: Offset(0, 1),
                                blurRadius: 3,
                              ),
                            ],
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
          ],
        ),
      ),
    );
  }
}

/// The face of a play card, over the scene: the label's scrim, the inner
/// shadow that sits the card into the row, and the rim light along the
/// edge the light comes from.
class PoolCardSurfacePainter extends CustomPainter {
  const PoolCardSurfacePainter({required this.accent, required this.radius});

  final Color accent;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    final s = size.shortestSide;

    canvas.save();
    canvas.clipRRect(rrect);

    // The foot of the card: a scrim in the card's own accent, dark enough
    // for the label to sit on whatever the art does down there.
    final scrim = Rect.fromLTRB(0, size.height * 0.50, size.width, size.height);
    canvas.drawRect(
      scrim,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.0),
            accent.withValues(alpha: 0.30),
            Color.lerp(accent, Colors.black, 0.80)!.withValues(alpha: 0.88),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(scrim),
    );

    // A sheen across the top third, so the card has a lit side.
    final sheen = Rect.fromLTRB(0, 0, size.width, size.height * 0.42);
    canvas.drawRect(
      sheen,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(sheen),
    );

    // Inner shadow: the card sits in the row rather than on it.
    canvas.drawRRect(
      rrect.deflate(s * 0.02),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.10
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.055)
        ..color = Colors.black.withValues(alpha: 0.55),
    );
    canvas.restore();

    // Rim light: bright on the lit corner, the card's accent along the
    // side, almost gone on the shadow side.
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.012
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          Colors.white.withValues(alpha: 0.70),
          accent.withValues(alpha: 0.55),
          Colors.white.withValues(alpha: 0.12),
        ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(edge.strokeWidth / 2),
        Radius.circular(radius * 0.94),
      ),
      edge,
    );
  }

  @override
  bool shouldRepaint(PoolCardSurfacePainter old) =>
      old.accent != accent || old.radius != radius;
}

/// The small emblems: the two timer chips and the pair on the pass plate.
/// Drawn rather than shipped as art, because at eighteen pixels a raster
/// emblem turns to mush and these shapes stay sharp at any size.
enum _ChipEmblemKind { tableLamp, vault, lane, climb }

class _ChipEmblemPainter extends CustomPainter {
  const _ChipEmblemPainter({required this.kind, required this.color});

  final _ChipEmblemKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final solid = Paint()..color = color;

    // Every emblem sits in its own light.
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: 0.40), color.withValues(alpha: 0.0)],
        ).createShader(
          Rect.fromCircle(center: Offset(w * 0.5, h * 0.55), radius: w * 0.55),
        ),
    );

    switch (kind) {
      case _ChipEmblemKind.tableLamp:
        // A pendant over its pool of light.
        canvas.drawRect(
          Rect.fromLTWH(w * 0.48, h * 0.02, w * 0.04, h * 0.12),
          solid,
        );
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.50, h * 0.12)
            ..lineTo(w * 0.16, h * 0.50)
            ..lineTo(w * 0.84, h * 0.50)
            ..close(),
          solid,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.18, h * 0.50, w * 0.64, h * 0.06),
          Paint()..color = Colors.white.withValues(alpha: 0.80),
        );
        canvas.drawOval(
          Rect.fromLTWH(w * 0.16, h * 0.60, w * 0.68, h * 0.18),
          Paint()..color = color.withValues(alpha: 0.55),
        );
        break;
      case _ChipEmblemKind.vault:
        // A vault door: a ring, a hub, four spokes.
        final centre = Offset(w * 0.5, h * 0.5);
        final r = w * 0.38;
        canvas.drawCircle(
          centre,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w * 0.12
            ..color = color,
        );
        canvas.drawCircle(centre, w * 0.11, solid);
        for (var i = 0; i < 4; i++) {
          final a = i * 1.5707963267948966 + 0.7853981633974483;
          canvas.drawLine(
            centre,
            centre + Offset(math.cos(a), math.sin(a)) * r,
            Paint()
              ..color = color
              ..strokeWidth = w * 0.07
              ..strokeCap = StrokeCap.round,
          );
        }
        break;
      case _ChipEmblemKind.lane:
        // A lane flag over its track.
        canvas.drawRect(
          Rect.fromLTWH(w * 0.30, h * 0.10, w * 0.07, h * 0.64),
          solid,
        );
        canvas.drawPath(
          Path()
            ..moveTo(w * 0.37, h * 0.12)
            ..lineTo(w * 0.84, h * 0.26)
            ..lineTo(w * 0.37, h * 0.42)
            ..close(),
          solid,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.14, h * 0.80, w * 0.72, h * 0.10),
          Paint()..color = color.withValues(alpha: 0.55),
        );
        break;
      case _ChipEmblemKind.climb:
        // Two chevrons rising.
        for (var i = 0; i < 2; i++) {
          final y = h * (0.34 + i * 0.30);
          canvas.drawPath(
            Path()
              ..moveTo(w * 0.14, y)
              ..lineTo(w * 0.50, y - h * 0.20)
              ..lineTo(w * 0.86, y)
              ..lineTo(w * 0.86, y + h * 0.14)
              ..lineTo(w * 0.50, y - h * 0.06)
              ..lineTo(w * 0.14, y + h * 0.14)
              ..close(),
            solid,
          );
        }
        break;
    }
  }

  @override
  bool shouldRepaint(_ChipEmblemPainter old) =>
      old.kind != kind || old.color != color;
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
    final r = radius;
    return Material(
      borderRadius: BorderRadius.circular(r),
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFF0B1526),
      child: InkWell(
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _PlatePainter(
                    accent: PoolHubLayout.gold,
                    radius: r,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(r * 0.32, r * 0.3, r * 0.38, r * 0.3),
              child: Row(
                children: [
                  // The chest is the card's face, and the reward count
                  // sits on its corner rather than beside it: the art
                  // carries the number, the number does not float over
                  // a flat rectangle.
                  SizedBox(
                    width: r * 3.0,
                    height: r * 3.0,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: Image.asset(
                            'assets/hub/mission_chest.png',
                            fit: BoxFit.contain,
                            filterQuality: FilterQuality.high,
                          ),
                        ),
                        Positioned(
                          right: -r * 0.15,
                          bottom: -r * 0.15,
                          child: Container(
                            padding: EdgeInsets.symmetric(
                              horizontal: r * 0.28,
                              vertical: r * 0.10,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xE60B1526),
                              borderRadius: BorderRadius.circular(r * 0.4),
                              border: Border.all(
                                color: PoolHubLayout.gold.withValues(alpha: 0.7),
                              ),
                            ),
                            child: Text(
                              'x$progress',
                              style: TextStyle(
                                color: PoolHubLayout.gold,
                                fontSize: r * 0.72,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: r * 0.3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Wrapped, not scaled. A FittedBox around the
                        // whole line lays it out at its natural width and
                        // shrinks the result to fit, which took this line
                        // to about a third of its size and smeared the
                        // glyphs into each other. At the timer's own size
                        // it wraps onto three short lines and stays
                        // readable, and the two lines match.
                        //
                        // The card was also carrying a third of its width
                        // in chest and padding, which is what left the
                        // line nowhere to go. The chest gives up a little
                        // and the padding a little, and the words fit at
                        // full size instead of being shrunk to fit.
                        Text(
                          text,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 8,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: r * 0.22),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.schedule_rounded,
                                  size: 9, color: Color(0xFFBFD0E8)),
                              const SizedBox(width: 2),
                              Text(
                                _PoolHubBody._clock(remaining),
                                maxLines: 1,
                                softWrap: false,
                                style: const TextStyle(
                                  color: Color(0xFFBFD0E8),
                                  fontSize: 8,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.onTap,
    this.icon,
    this.emblem,
    this.accent = PoolHubLayout.gold,
    this.count = 0,
    this.live = false,
  });

  final VoidCallback onTap;

  /// A drawn glyph, for the controls that are not illustrated (mail).
  final IconData? icon;

  /// The badge's picture, shipped in assets/hub/.
  final String? emblem;

  final Color accent;
  final int count;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return Material(
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFF12294B),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: _RoundBadgePainter(accent: accent)),
              ),
            ),
            Center(
              child: FractionallySizedBox(
                widthFactor: 0.62,
                heightFactor: 0.62,
                child: emblem != null
                    ? Image.asset(
                        emblem!,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                      )
                    : Icon(icon, color: Colors.white, size: 24),
              ),
            ),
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

/// The box tray's tab: the crate and a chevron, nothing beside it.
///
/// It is all the collapsed tray shows. When a box has finished unlocking
/// it carries the count of boxes waiting to be opened; when none are, it
/// carries nothing at all, because a dot that is always lit says nothing.
class _BoxTab extends StatelessWidget {
  const _BoxTab({
    required this.onTap,
    required this.radius,
    required this.open,
    required this.ready,
  });

  final VoidCallback onTap;
  final double radius;
  final bool open;
  final int ready;

  @override
  Widget build(BuildContext context) {
    return Material(
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFF0B1526),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GlowPainter(
                    color: PoolHubLayout.gold,
                    centre: const Alignment(0, -0.2),
                    strength: open ? 0.30 : 0.22,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(radius * 0.22),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Expanded(
                    child: Image.asset(
                      'assets/hub/box_crate.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                  SizedBox(height: radius * 0.1),
                  Icon(
                    open
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    size: radius * 1.15,
                    color: PoolHubLayout.gold,
                  ),
                ],
              ),
            ),
            // Inside the tab, not hung off its corner: the tray clips
            // to its own box, and a badge outside it would be cut in
            // half at the top edge.
            if (ready > 0)
              Positioned(
                top: 1,
                right: 1,
                child: _Dot(text: '$ready', color: PoolHubLayout.badgeRed),
              ),
          ],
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
    final locked = price <= 0;
    return Material(
      borderRadius: BorderRadius.circular(radius),
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFF1A2436),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _PlatePainter(
                    accent:
                        locked ? const Color(0xFF7C8AA0) : PoolHubLayout.gold,
                    radius: radius,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(radius * 0.34),
              child: Column(
                children: [
                  if (timer.isNotEmpty)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        timer,
                        maxLines: 1,
                        softWrap: false,
                        style: const TextStyle(
                          color: Color(0xFFBFD0E8),
                          fontSize: 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  Expanded(
                    child: Image.asset(
                      locked
                          ? 'assets/hub/box_locked.png'
                          : 'assets/hub/box_crate.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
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
          ],
        ),
      ),
    );
  }
}

class _PracticeCard extends StatelessWidget {
  const _PracticeCard({
    required this.onTap,
    required this.radius,
    this.compact = false,
  });

  final VoidCallback onTap;
  final double radius;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final r = radius;
    const accent = Color(0xFF5CE0D0);
    return Material(
      borderRadius: BorderRadius.circular(r),
      clipBehavior: Clip.antiAlias,
      color: const Color(0xFF0B1526),
      child: InkWell(
        borderRadius: BorderRadius.circular(r),
        onTap: onTap,
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _PlatePainter(accent: accent, radius: r),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.all(r * 0.3),
              child: Row(
                children: [
                  SizedBox(
                    width: r * 3.1,
                    height: r * 3.1,
                    child: Image.asset(
                      'assets/hub/practice_cue.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                  SizedBox(width: r * 0.45),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            'Practice',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: r * 1.05,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                        SizedBox(height: r * 0.16),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                            'Free table, no rank',
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: accent.withValues(alpha: 0.85),
                              fontSize: r * 0.72,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: r * 1.4,
                    color: accent.withValues(alpha: 0.9),
                  ),
                ],
              ),
            ),
          ],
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

/// The face of a small hub plate: an accent rim, a gloss across the top,
/// an inner shadow along the bottom, and a soft accent glow behind
/// whatever sits at the top of the plate.
///
/// Drawn rather than shipped, so it scales with the box it is in and can
/// take the badge's own accent colour. The picture on it is a real
/// asset; the plate it sits on is this.
class _PlatePainter extends CustomPainter {
  const _PlatePainter({required this.accent, required this.radius});

  final Color accent;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    canvas.save();
    canvas.clipRRect(rrect);

    final gloss = Rect.fromLTWH(0, 0, size.width, size.height * 0.52);
    canvas.drawRect(
      gloss,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.10),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(gloss),
    );

    final shade = Rect.fromLTWH(
      0,
      size.height * 0.60,
      size.width,
      size.height * 0.40,
    );
    canvas.drawRect(
      shade,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0),
            Colors.black.withValues(alpha: 0.30),
          ],
        ).createShader(shade),
    );

    final glow = Rect.fromCircle(
      center: Offset(size.width * 0.5, size.height * 0.34),
      radius: size.shortestSide * 0.70,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.22),
            accent.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
    canvas.restore();

    canvas.drawRRect(
      rrect.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.55),
            accent.withValues(alpha: 0.10),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_PlatePainter oldDelegate) =>
      oldDelegate.accent != accent || oldDelegate.radius != radius;
}

/// The same treatment for a round badge: a lit rim, a gloss on the top
/// half and a glow behind the picture.
class _RoundBadgePainter extends CustomPainter {
  const _RoundBadgePainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: centre, radius: radius)),
    );

    final gloss = Rect.fromLTWH(0, 0, size.width, size.height * 0.55);
    canvas.drawRect(
      gloss,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.14),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(gloss),
    );

    final glow = Rect.fromCircle(
      center: centre.translate(0, -radius * 0.15),
      radius: radius,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.26),
            accent.withValues(alpha: 0),
          ],
        ).createShader(glow),
    );
    canvas.restore();

    canvas.drawCircle(
      centre,
      radius - 0.75,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: 0.85),
            accent.withValues(alpha: 0.22),
          ],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RoundBadgePainter oldDelegate) =>
      oldDelegate.accent != accent;
}

/// A soft light behind whatever is drawn on top of it: the one live
/// crate slot is the one that is lit.
class _GlowPainter extends CustomPainter {
  const _GlowPainter({
    required this.color,
    this.centre = Alignment.center,
    this.strength = 0.3,
  });

  final Color color;
  final Alignment centre;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Rect.fromCircle(
      center: centre.alongSize(size),
      radius: size.shortestSide * 0.9,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = RadialGradient(
          colors: [
            color.withValues(alpha: strength),
            color.withValues(alpha: 0),
          ],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlowPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.strength != strength ||
      oldDelegate.centre != centre;
}

/// The hub body, with the one piece of state the layout owns: the box
/// tray.
///
/// Collapsed every time the hub opens, as Mega asked: the boxes are a
/// drawer behind a tab, not a permanent row of empty slots. The tab
/// toggles it, and a tap anywhere else on the hub closes it again.
class PoolHubReferenceBody extends StatefulWidget {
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
    required this.boxReady,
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

  /// One flag per box slot, from the hub's own slot state.
  final List<bool> boxReady;

  @override
  State<PoolHubReferenceBody> createState() => _PoolHubReferenceBodyState();
}

class _PoolHubReferenceBodyState extends State<PoolHubReferenceBody> {
  bool _trayOpen = false;

  @override
  Widget build(BuildContext context) {
    return _PoolHubBody(
      playerName: widget.playerName,
      level: widget.level,
      xpIntoLevel: widget.xpIntoLevel,
      xpForLevel: widget.xpForLevel,
      trophies: widget.trophies,
      coins: widget.coins,
      cash: widget.cash,
      cueCount: widget.cueCount,
      freeRewardAvailable: widget.freeRewardAvailable,
      passLevel: widget.passLevel,
      passPoints: widget.passPoints,
      seasonRemaining: widget.seasonRemaining,
      missionText: widget.missionText,
      missionProgress: widget.missionProgress,
      missionRemaining: widget.missionRemaining,
      boxTimers: widget.boxTimers,
      boxPrices: widget.boxPrices,
      onClubs: widget.onClubs,
      onCues: widget.onCues,
      onFreeRewards: widget.onFreeRewards,
      onLeaderboards: widget.onLeaderboards,
      onShop: widget.onShop,
      onPlusCash: widget.onPlusCash,
      onPlusCoins: widget.onPlusCoins,
      onBreakNow: widget.onBreakNow,
      onLimitedHoard: widget.onLimitedHoard,
      onMail: widget.onMail,
      onPass: widget.onPass,
      onRankUp: widget.onRankUp,
      onPlay1v1: widget.onPlay1v1,
      onPlayEvents: widget.onPlayEvents,
      onPlayNineBall: widget.onPlayNineBall,
      onPlaySpecial: widget.onPlaySpecial,
      onPlayNoGuidelines: widget.onPlayNoGuidelines,
      onPlayMinigames: widget.onPlayMinigames,
      onPlayFriends: widget.onPlayFriends,
      onPlayPractice: widget.onPlayPractice,
      onProfile: widget.onProfile,
      onMissions: widget.onMissions,
      onGift: widget.onGift,
      onFriendsLive: widget.onFriendsLive,
      onWatchLive: widget.onWatchLive,
      onBoxSlot: widget.onBoxSlot,
      onBoxA: widget.onBoxA,
      onBoxB: widget.onBoxB,
      onBoxC: widget.onBoxC,
      breakNowRemaining: widget.breakNowRemaining,
      limitedHoardRemaining: widget.limitedHoardRemaining,
      eventsBadge: widget.eventsBadge,
      minigamesBadge: widget.minigamesBadge,
      unreadMail: widget.unreadMail,
      passBadges: widget.passBadges,
      boxTrayOpen: _trayOpen,
      onToggleBoxTray: () => setState(() => _trayOpen = !_trayOpen),
      onCollapseTray: () => setState(() => _trayOpen = false),
      boxReady: widget.boxReady,
    );
  }
}
