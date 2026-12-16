import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_hub_stage.dart';
import 'pool_cues.dart';
import 'pool_hub_chrome.dart';
import 'pool_hub_toasts.dart';
import 'pool_landscape.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_missions_cubit.dart';
import 'pool_pass.dart';
import 'pool_pass_cubit.dart';
import 'pool_online_service.dart';
import 'pool_profile.dart';
import 'pool_profile_cubit.dart';
import 'pool_pass_screen.dart';
import 'pool_season_launch.dart';
import 'pool_settings.dart';
import 'pool_settings_screen.dart';
import 'pool_sheets.dart';
import 'pool_store.dart';
import 'pool_vip.dart';
import 'pool_vip_online.dart';
import 'pool_wallet_cubit.dart';
import 'pool_welcome_back.dart';

/// ---- Hub restyle (look only, 2026-12-06) ----
///
/// Video-frame look in Kivoo's system: the hub sits on a painted
/// red-felt table scene (deep red felt, light pool, vignette,
/// wooden rails with a gold pinstripe + diamond sights, corner
/// pockets), the five play buttons are glossy in the video's
/// colours (1v1 green, Events blue, Special purple, Minigames
/// teal, With Friends red), panels and sheets are dark navy
/// #1E2B3C with gold accents, and the top bar / profile chip /
/// XP bar / currency pills keep Kivoo's own colours. No logic
/// lives here — only shared decoration helpers used by the hub
/// widgets below. Every onTap / navigation / dialog / data flow
/// in this file is unchanged. No Miniclip logo or trademark is
/// used anywhere — the AppBar keeps Kivoo's own "Kivoo Pool"
/// wordmark.

/// The pool hub's home (stage 2): the full hub from the video, in
/// Kivoo's system and colours.
///
/// Top to bottom: top bar (Clubs, profile, Cues, Free Rewards,
/// Leaderboards, Shop, cash + coins, Pool Pass badge with the season
/// countdown), trophy / rank / streak chrome with the leaderboard
/// reset countdown, the Piggy Bank banner, the season event banner
/// (seasonal skin) and the timed-mission banner, five big play
/// buttons (1 on 1, Events, Special, Minigames, With Friends),
/// the Break Now / Watch Live / Friends Live! row, the 3 Victory Box
/// slots, and a short "How to play" section. The bottom gift button
/// opens the "Claim your Rewards!" sheet.
///
/// Playable in stage 2: Practice and Play vs AI (inside the 1 on 1
/// button), Special local modes, and Minigames (Spin & Win +
/// Scratch & Win). Online 1v1, live Events, live Friends challenges,
/// Clubs and Watch Live open their real screens, which show their
/// honest offline banner until stage 3 — never a fake game.
class PoolHubScreen extends StatefulWidget {
  const PoolHubScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.onLogout,
    this.bonusRemaining,
    this.bonusPulse,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// GUEST PERSISTENCE (2026-12-06): the app-root logout, threaded
  /// through to the pool settings screen. Passed on to
  /// [PoolSettingsScreen].
  final Future<void> Function() onLogout;

  /// Test seam for the CLAIM BONUS countdown. Left null the hub derives it
  /// from the clock, which is what the app uses; a test passes a fixed value
  /// so its still cannot drift by a second.
  final Duration? bonusRemaining;

  /// Test seam for the waiting pill's glow phase, the same idea as
  /// [bonusRemaining]: a still pins it so the pulse cannot land mid-beat.
  final double? bonusPulse;

  @override
  State<PoolHubScreen> createState() => _PoolHubScreenState();
}

class _PoolHubScreenState extends State<PoolHubScreen> {
  final _boxes = PoolBoxesService();
  // XP/level live in ProfileCubit and the pass season in PassCubit
  // (both app root); build watches them.

  String _selectedCueId = 'neon_shadow';
  bool _freeRewardAvailable = false;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  @override
  void initState() {
    super.initState();
    // The real-money store must be ready before any buy button can be
    // tapped (prices come from the store when it is live).
    PoolStoreService.instance.init();
    _load();
  }

  @override
  void dispose() {
    // Leaving the pool world gives orientation control back to the
    // system (the auto-rotate lock only ever applied to pool screens).
    PoolSettingsService.restoreOrientation();
    super.dispose();
  }

  Future<void> _load() async {
    final wallet = context.read<WalletCubit>();
    await wallet.grantStarterIfNeeded();
    await wallet.load();
    // VIP (integration): refresh the cached multiplier so spin/match
    // payouts use the current level, and mirror the server balance.
    // sync() never throws and never blocks (offline = silent no-op).
    await PoolVip.refresh();
    unawaited(PoolVipOnlineSync.sync());
    // Refresh the profile state (a match just played banks stats
    // directly in prefs) and read XP from it.
    final profile = context.read<ProfileCubit>();
    await profile.load();
    final xp = profile.state.xp;
    // The server has no XP of its own: it prints the level we report, and the
    // club roster shows it to players who never open the club screen. Display
    // only, on both sides.
    if (PoolOnlineService.instance.isOnline) {
      unawaited(
        PoolOnlineService.instance.reportProfile(
          level: PoolProfileService.levelForXp(xp),
        ),
      );
    }
    final cueId = await PoolCueOwnership().equippedId();
    final pass = context.read<PassCubit>();
    await pass.load();
    final points = pass.state.points;
    final autoRotate = await PoolSettingsService().autoRotate();
    await context.read<MissionsCubit>().load();
    final freeAvailable = await poolFreeRewardAvailable();
    if (!mounted) return;
    setState(() {
      _selectedCueId = cueId;
      _freeRewardAvailable = freeAvailable;
    });
    // Auto-rotate (Settings): ON allows landscape on pool menus, OFF
    // locks the pool world to portrait. Restored on leaving the pool
    // world (dispose).
    await PoolSettingsService.applyOrientation(autoRotate: autoRotate);
    // Season rollover (once per season end): show the unclaimed
    // rewards popup + the past-season offer.
    await _maybeRollover(points);
    // Hub chrome + entry popups (audit items 16, 29, 30, 33).
    await _afterLoadChrome();
    // VIP level-up popup (integration): the hub is the one place that
    // sees both matches and purchases — it reloads after every
    // sub-screen returns — so a level reached by a purchase is caught
    // here. checkLevelUp only ever shows once per level.
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(PoolVip.checkLevelUp(context));
      });
    }
  }

  /// Loads the hub-chrome numbers, then shows the once-per-season /
  /// once-per-return popups in order: season launch ("Now Open!"),
  /// Welcome Back Bonus, and the "Collection missions unlocked!"
  /// toast. Each popup guards itself so it never repeats.
  Future<void> _afterLoadChrome() async {
    final passState = context.read<PassCubit>().state;
    final seasonNumber = passState.seasonNumber;
    final chrome = await PoolHubChrome.load(seasonNumber: seasonNumber);
    if (!mounted) return;

    // "Collection missions unlocked!" — fires once per collection,
    // when its mission first becomes complete (PoolHubChrome marks
    // each id toasted as it returns it).
    if (chrome.newCollectionMissions.isNotEmpty) {
      PoolHubToasts.showCollectionMissionsUnlocked(context);
    }

    // Season-launch popup ("Now Open!") — once per season.
    if (await PoolSeasonLaunch.shouldShow(seasonNumber)) {
      final ends = passState.seasonEndsAt;
      if (ends != null && mounted) {
        final goToPass = await showPoolSeasonLaunchPopup(
          context,
          dark: widget.isDarkMode,
          language: widget.currentLanguage,
          seasonNumber: seasonNumber,
          seasonEnds: ends,
        );
        if (goToPass && mounted) {
          _openScreen(
            PoolPassScreen(
              myUid: widget.myUid,
              myName: widget.myName,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
            ),
          );
          return;
        }
      }
    }

    // Welcome Back Bonus — returning after >= 1 day away. Read
    // shouldShow BEFORE markVisit (markVisit records today).
    final welcomeBack = await PoolWelcomeBackService.shouldShow();
    await PoolWelcomeBackService.markVisit();
    if (welcomeBack && mounted) {
      final offers = await PoolWelcomeBackService.offers();
      if (!mounted) return;
      await _showWelcomeBack(offers);
    }
  }

  /// Opens the Welcome Back cue-picker popup. A pick claims +500
  /// coins and equips the cue; a dismiss leaves the banner up so the
  /// player can reopen it from the hub.
  Future<void> _showWelcomeBack(List<PoolCue> offers) async {
    if (offers.isEmpty || !mounted) return;
    final picked = await showPoolWelcomeBackPopup(
      context,
      dark: widget.isDarkMode,
      language: widget.currentLanguage,
      offers: offers,
    );
    if (!mounted) return;
    if (picked == null) {
      return;
    }
    final claimed = await PoolWelcomeBackService.claim(cueId: picked);
    if (!mounted) return;
    if (claimed) {
      AppBanner.show(
        context,
        _tr(
          'أهلاً برجوعك! +500 🪙 والعصاية اتجهزت 🎱',
          'أهلًا بعودتك! +500 🪙 وتم تجهيز العصا 🎱',
          'Welcome back! +500 🪙 and your cue is equipped 🎱',
        ),
        type: AppBannerType.success,
      );
      await _load();
    }
  }

  Future<void> _maybeRollover(int pointsBefore) async {
    final levelBefore = PoolPassService.levelForPoints(pointsBefore);
    final pass = context.read<PassCubit>();
    final unclaimed = await pass.rolloverIfEnded();
    if (unclaimed == null || !mounted) return;
    final offer = pass.state.pastOfferAvailable;
    if (!mounted) return;
    // Season-change rewards as CARDS (W3b patch): the unclaimed
    // free-track rewards of the finished season in the
    // PoolRewardCard grid, not a text list. The sheet only displays
    // — the hub still grants the rewards when it closes, exactly
    // like the old dialog's Continue button did.
    await showPoolSeasonChangeSheet(
      context,
      dark: widget.isDarkMode,
      language: widget.currentLanguage,
      seasonName: PoolPassService.seasonName,
      rewards: unclaimed,
    );
    if (!mounted) return;
    for (final r in unclaimed) {
      await _grantPassReward(r);
    }
    if (!mounted) return;
    if (unclaimed.isNotEmpty) {
      AppBanner.show(
        context,
        _tr(
          'استلمت جوايز الموسم اللي فات 🎉',
          'استلمت جوائز الموسم الماضي 🎉',
          'Claimed last season\'s rewards 🎉',
        ),
        type: AppBannerType.success,
      );
    }
    // Past-season offer, AFTER the season-change sheet: the
    // standalone popup with the season name, a card preview of its
    // premium rewards, the real-money price and a "No, thanks"
    // button. Past-season rewards are REAL MONEY only (via the
    // store): before publishing the store reports unavailable and
    // nothing is granted.
    if (offer) {
      final preview = <PoolPassReward>[
        for (
          var l = 1;
          l <= levelBefore.clamp(1, PoolPassService.levelCount);
          l++
        )
          ...PoolPassService.premiumRewardsForLevel(l),
      ];
      final bought = await showPoolPastSeasonPopup(
        context,
        dark: widget.isDarkMode,
        language: widget.currentLanguage,
        seasonName: PoolPassService.seasonName,
        reachedLevel: levelBefore,
        rewards: preview,
        onBuy: () async {
          final result = await PoolStoreService.instance.buy(
            kPoolPastSeasonProduct,
          );
          if (!mounted) return false;
          switch (result.outcome) {
            case PoolStoreOutcome.granted:
              final rewards =
                  await pass.buyPastSeasonRewards(levelBefore);
              for (final r in rewards) {
                await _grantPassReward(r);
              }
              return true;
            case PoolStoreOutcome.storeUnavailable:
              AppBanner.show(
                context,
                result.message.isEmpty
                    ? 'Available after publishing — the store is not active yet'
                    : result.message,
                type: AppBannerType.info,
              );
              return false;
            case PoolStoreOutcome.cancelled:
            case PoolStoreOutcome.error:
              AppBanner.show(
                context,
                result.message.isEmpty ? 'Purchase failed' : result.message,
                type: AppBannerType.error,
              );
              return false;
          }
        },
      );
      if (!mounted) return;
      if (bought) {
        AppBanner.show(
          context,
          _tr(
            'استلمت جوايز الموسم اللي فات 🎉',
            'استلمت جوائز الموسم الماضي 🎉',
            'Claimed last season\'s rewards 🎉',
          ),
          type: AppBannerType.success,
        );
      }
    }
    await _load();
  }

  Future<void> _grantPassReward(PoolPassReward reward) async {
    // Local grant helper (same shape as PoolProgress.grantReward).
    final wallet = context.read<WalletCubit>();
    if (reward.coins > 0) await wallet.addCoins(reward.coins);
    if (reward.cash > 0) await wallet.addCash(reward.cash);
    if (reward.cueId != null) {
      await PoolCueOwnership().grant(reward.cueId!);
    }
    if (reward.boxId != null) await _boxes.addBox(reward.boxId!);
  }

  void _startGame(PoolMatchConfig config) {
    SoundManager.playClick();
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => PoolLocalGameScreen(
              myUid: widget.myUid,
              myName: widget.myName,
              currentLanguage: widget.currentLanguage,
              isDarkMode: widget.isDarkMode,
              config: config,
            ),
          ),
        )
        .then((_) => _load());
  }

  Future<void> _openScreen(Widget screen) {
    SoundManager.playClick();
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen))
        .then((_) => _load());
  }

  /// The header's CLAIM BONUS pill, tapped while the free reward is waiting.
  /// It claims through claimPoolFreeReward(), the same call and the same
  /// prefs key the settings row uses, so taking it in one place cannot pay
  /// the player twice for the same day.
  Future<void> _onClaimBonus() async {
    SoundManager.playClick();
    final granted = await claimPoolFreeReward();
    if (!mounted) return;
    AppBanner.show(
      context,
      granted
          ? _tr(
              'هدية اليوم: +1,000 🪙 🎁',
              'هدية اليوم: +1,000 🪙 🎁',
              'Today\'s gift: +1,000 🪙 🎁',
            )
          : _tr(
              'استلمت هدية النهاردة خلاص — تعال بكرة 🎁',
              'استلمت هدية اليوم بالفعل — عُد غدًا 🎁',
              'Already claimed today\'s gift — come back tomorrow 🎁',
            ),
      type: granted ? AppBannerType.success : AppBannerType.info,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final profileState = context.watch<ProfileCubit>().state;
    final passState = context.watch<PassCubit>().state;
    final missionsState = context.watch<MissionsCubit>().state;
    final walletState = context.watch<WalletCubit>().state;
    final level = profileState.level;
    final into = PoolProfileService.xpIntoLevel(profileState.xp);
    final needed = PoolProfileService.xpNeededForLevel(level);
    final now = DateTime.now();
    final seasonEnds = passState.seasonEndsAt;
    final seasonRemaining =
        seasonEnds == null ? Duration.zero : seasonEnds.difference(now);

    // The hub is the new composition. Every control on it routes to the real
    // screen or says out loud that it has nowhere to go yet, and the values
    // printed on it are this screen's own live state, not the design's samples.
    final DateTime nextMidnight = DateTime(now.year, now.month, now.day + 1);
    // The pool world is landscape by force: on the web a portrait window
    // gets the full-screen rotate gate, and on the app the orientation lock
    // turns the phone. The hub used to skip this wrapper (the match and
    // loading screens have it), so in portrait it rendered cropped and in
    // landscape on a short phone viewport the bottom buttons fell off the
    // screen. fitToDesignCanvas is off: the hub lays itself out for the
    // real viewport and scales its own frame. Layout fix 2026-12-11.
    return PoolLandscape(
      isDark: widget.isDarkMode,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: PoolHubStage(
        stage: 4,
        myUid: widget.myUid,
        myName: widget.myName,
        currentLanguage: widget.currentLanguage,
        isDarkMode: widget.isDarkMode,
        coins: walletState.coins,
        eventRemaining: seasonRemaining,
        bonusRemaining:
            widget.bonusRemaining ?? nextMidnight.difference(now),
        bonusClaimable: _freeRewardAvailable,
        onClaimBonus: _onClaimBonus,
        bonusPulse: widget.bonusPulse,
        missionsDone: missionsState.doneCount,
        missionsTotal: missionsState.totalCount,
        practicePct: needed == 0 ? 0 : (into / needed) * 100,
        onChanged: _load,
        // The venues screen pops 'play_vs_ai' when the queue times out and the
        // player takes the AI over waiting; this starts that game, labelled as
        // AI, with the cue the hub has equipped.
        onPlayVsAi: () => _startGame(
          PoolMatchConfig(mode: PoolMatchMode.vsAi, cueId: _selectedCueId),
        ),
      ),
    );
  }
}
