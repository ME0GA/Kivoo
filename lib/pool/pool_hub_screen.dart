import 'dart:async';

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_clubs_screen.dart';
import 'pool_cues.dart';
import 'pool_cues_screen.dart';
import 'pool_events_screen.dart';
import 'pool_friends_screen.dart';
import 'pool_hub_chrome.dart';
import 'pool_hub_toasts.dart';
import 'pool_inbox_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_minigames_screen.dart';
import 'pool_missions.dart';
import 'pool_pass.dart';
import 'pool_piggy_screen.dart';
import 'pool_profile.dart';
import 'pool_profile_screen.dart';
import 'pool_pass_screen.dart';
import 'pool_season_launch.dart';
import 'pool_settings.dart';
import 'pool_settings_screen.dart';
import 'pool_sheets.dart';
import 'pool_shop_screen.dart';
import 'pool_social.dart';
import 'pool_special_screen.dart';
import 'pool_store.dart';
import 'pool_streaks.dart';
import 'pool_venues_screen.dart';
import 'pool_vip.dart';
import 'pool_vip_online.dart';
import 'pool_wallet.dart';
import 'pool_watch_screen.dart';
import 'pool_welcome_back.dart';
import 'pool_widgets.dart';

/// The pool world's home (stage 2): the full hub from the video, in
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
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// GUEST PERSISTENCE (2026-12-06): the app-root logout, threaded
  /// through to the pool settings screen. Passed on to
  /// [PoolSettingsScreen].
  final Future<void> Function() onLogout;

  @override
  State<PoolHubScreen> createState() => _PoolHubScreenState();
}

class _PoolHubScreenState extends State<PoolHubScreen> {
  final _wallet = PoolWalletService();
  final _pass = PoolPassService();
  final _boxes = PoolBoxesService();
  final _missions = PoolMissionsService();
  final _social = PoolSocialService();
  final _profile = PoolProfileService();

  String _selectedCueId = 'maple';
  int _coins = 0;
  int _cash = 0;
  int _piggy = 0;
  int _xp = 0;
  int _passLevel = 1;
  int _passPointsInto = 0;
  DateTime? _seasonEnds;
  bool _premium = false;
  List<PoolBoxSlot> _slots = const <PoolBoxSlot>[];
  int _claimableMissions = 0;
  String _avatarId = 'mega';
  String _frameId = 'none';
  bool _freeRewardAvailable = false;
  bool _passNotifications = true;
  bool _passClaimable = false;
  bool _loading = true;
  // Hub chrome (audit item 30): trophies / rank / streaks / count
  // badges / reset + timed-mission countdowns, loaded by
  // PoolHubChrome (see pool_hub_chrome.dart).
  PoolHubChromeData? _chrome;
  // Welcome Back Bonus (audit item 16): true when today's bonus is
  // still unclaimed and its banner should stay visible.
  bool _welcomeBackAvailable = false;
  List<PoolCue> _welcomeBackOffers = const <PoolCue>[];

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
    await _wallet.grantStarterIfNeeded();
    // VIP (integration): refresh the cached multiplier so spin/match
    // payouts use the current level, and mirror the server balance.
    // sync() never throws and never blocks (offline = silent no-op).
    await PoolVip.refresh();
    unawaited(PoolVipOnlineSync.sync());
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
    final piggy = await _wallet.piggy();
    final xp = await _profile.xp();
    final cueId = await PoolCueOwnership().equippedId();
    final ends = await _pass.ensureSeasonStarted();
    final points = await _pass.points();
    final premium = await _pass.hasPremium();
    // Pool Pass claimable banner (Settings toggle): a reward is
    // claimable when any reached level is still unclaimed (premium
    // track only counts for premium owners).
    final passNotifications =
        await PoolSettingsService().passNotifications();
    final freeUnclaimed = await _pass.unclaimedLevels(premium: false);
    final premUnclaimed = premium
        ? await _pass.unclaimedLevels(premium: true)
        : const <int>[];
    final passClaimable =
        freeUnclaimed.isNotEmpty || premUnclaimed.isNotEmpty;
    final autoRotate = await PoolSettingsService().autoRotate();
    final slots = await _boxes.slots();
    final missions = await _missions.todaysMissions();
    final avatarId = await _social.equippedAvatarId();
    final frameId = await _social.equippedFrameId();
    final freeAvailable = await poolFreeRewardAvailable();
    if (!mounted) return;
    setState(() {
      _coins = coins;
      _cash = cash;
      _piggy = piggy;
      _xp = xp;
      _selectedCueId = cueId;
      _seasonEnds = ends;
      _passLevel = PoolPassService.levelForPoints(points);
      _passPointsInto = PoolPassService.pointsIntoLevel(points);
      _premium = premium;
      _slots = slots;
      _claimableMissions =
          missions.where((m) => m.claimable).length;
      _avatarId = avatarId;
      _frameId = frameId;
      _freeRewardAvailable = freeAvailable;
      _passNotifications = passNotifications;
      _passClaimable = passClaimable;
      _loading = false;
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
    final seasonNumber = await _pass.seasonNumber();
    final chrome = await PoolHubChrome.load(seasonNumber: seasonNumber);
    if (!mounted) return;
    setState(() => _chrome = chrome);

    // "Collection missions unlocked!" — fires once per collection,
    // when its mission first becomes complete (PoolHubChrome marks
    // each id toasted as it returns it).
    if (chrome.newCollectionMissions.isNotEmpty) {
      PoolHubToasts.showCollectionMissionsUnlocked(context);
    }

    // Season-launch popup ("Now Open!") — once per season.
    if (await PoolSeasonLaunch.shouldShow(seasonNumber)) {
      final ends = _seasonEnds;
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
      setState(() => _welcomeBackOffers = offers);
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
      setState(() => _welcomeBackAvailable = true);
      return;
    }
    final claimed = await PoolWelcomeBackService.claim(cueId: picked);
    if (!mounted) return;
    setState(() => _welcomeBackAvailable = false);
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
    final unclaimed = await _pass.rolloverIfEnded();
    if (unclaimed == null || !mounted) return;
    final offer = await _pass.pastOfferAvailable();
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
        for (var l = 1;
            l <= levelBefore.clamp(1, PoolPassService.levelCount);
            l++)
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
              final rewards = await _pass.buyPastSeasonRewards(
                levelBefore,
              );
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
                result.message.isEmpty
                    ? 'Purchase failed'
                    : result.message,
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
    if (reward.coins > 0) await _wallet.addCoins(reward.coins);
    if (reward.cash > 0) await _wallet.addCash(reward.cash);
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

  void _openScreen(Widget screen) {
    SoundManager.playClick();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen))
        .then((_) => _load());
  }

  void _onPractice() {
    _startGame(
      PoolMatchConfig(mode: PoolMatchMode.practice, cueId: _selectedCueId),
    );
  }

  void _onPlay1v1() {
    SoundManager.playClick();
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        final muted = KivooTheme.mutedFor(dark);
        var difficulty = PoolDifficulty.normal;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF14102A) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 5,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _tr('العب 1 ضد 1', 'العب 1 ضد 1', 'Play 1 on 1'),
                    style: TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _DifficultyRow(
                    dark: dark,
                    selected: difficulty,
                    onSelect: (d) => setSheetState(() => difficulty = d),
                    easyLabel: _tr('سهل', 'سهل', 'Easy'),
                    normalLabel: _tr('عادي', 'عادي', 'Normal'),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _startGame(
                          PoolMatchConfig(
                            mode: PoolMatchMode.vsAi,
                            difficulty: difficulty,
                            cueId: _selectedCueId,
                          ),
                        );
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF22C55E),
                        foregroundColor: Colors.white,
                      ),
                      icon: const Icon(Icons.smart_toy_rounded),
                      label: Text(
                        _tr('العب ضد الكمبيوتر', 'العب ضد الكمبيوتر', 'Play vs AI'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 48,
                    child: OutlinedButton.icon(
                      // INTEGRATION (§2a/§2d): online 1v1 is real now —
                      // opens the venues screen. If the queue times out
                      // the venues screen pops 'play_vs_ai' and we fall
                      // back to a labelled vs-AI game at the difficulty
                      // picked in this sheet; any other return just
                      // reloads the hub.
                      onPressed: () async {
                        Navigator.of(sheetContext).pop();
                        final result =
                            await Navigator.of(this.context).push<String>(
                          MaterialPageRoute<String>(
                            builder: (_) => PoolVenuesScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: widget.isDarkMode,
                            ),
                          ),
                        );
                        if (!mounted) return;
                        if (result == 'play_vs_ai') {
                          _startGame(
                            PoolMatchConfig(
                              mode: PoolMatchMode.vsAi,
                              difficulty: difficulty,
                              cueId: _selectedCueId,
                            ),
                          );
                        } else {
                          _load();
                        }
                      },
                      icon: const Icon(Icons.people_rounded),
                      label: Text(
                        _tr(
                          'أونلاين 1 ضد 1',
                          'أونلاين 1 ضد 1',
                          'Online 1v1',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        side: BorderSide(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.2)
                              : Colors.black.withValues(alpha: 0.15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// Opens one of the hub's sub-screens. All of these are REAL
  /// screens now (the old coming-soon sheets are gone): Events,
  /// Special (local modes), Minigames (Spin & Win + Scratch & Win),
  /// With Friends, Clubs and Watch Live. Live data inside each
  /// screen still shows its honest offline banner until stage 3 —
  /// opening the screen is not a claim that live play works.
  void _openHubScreen(String kind) {
    final Widget screen = switch (kind) {
      'events' => PoolEventsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'special' => PoolSpecialScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'minigames' => PoolMinigamesScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'friends' => PoolFriendsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'clubs' => PoolClubsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'live' => PoolWatchScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      'inbox' => PoolInboxScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      _ => PoolMinigamesScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
    };
    _openScreen(screen);
  }

  /// Total claimable things the bottom gift button's badge counts:
  /// claimable missions + a claimable Pool Pass reward + today's
  /// free gift.
  int get _giftClaimCount =>
      _claimableMissions +
      (_passClaimable ? 1 : 0) +
      (_freeRewardAvailable ? 1 : 0);

  /// Bottom gift button sheet (audit item 30): everything claimable
  /// right now in one place — today's free gift, claimable missions,
  /// Pool Pass rewards — each jumping to its own screen / claim.
  void _showGiftSheet() {
    SoundManager.playClick();
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final chrome = _chrome;
    final rows = <(String, String, VoidCallback)>[
      (
        _freeRewardAvailable
            ? _tr('هدية اليوم: +1,000 🪙 🎁', 'هدية اليوم: +1,000 🪙 🎁',
                'Today\'s gift: +1,000 🪙 🎁')
            : _tr('هدية اليوم اتاخدت خلاص 🎁', 'هدية اليوم استُلمت 🎁',
                'Today\'s gift already claimed 🎁'),
        _tr('هدية مجانية كل يوم', 'هدية مجانية كل يوم',
            'One free gift every day'),
        () {
          Navigator.of(context).pop();
          _onFreeRewards();
        },
      ),
      (
        _tr('المهام 🎯', 'المهام 🎯', 'Missions 🎯'),
        _claimableMissions > 0
            ? _tr('$_claimableMissions مهمة جاهزة للاستلام',
                '$_claimableMissions مهمة جاهزة للاستلام',
                '$_claimableMissions missions ready to claim')
            : _tr('شوف مهام النهاردة', 'اعرض مهام اليوم',
                'See today\'s missions'),
        () {
          Navigator.of(context).pop();
          showPoolMissionsSheet(
            context,
            dark: dark,
            language: widget.currentLanguage,
            onChanged: _load,
          );
        },
      ),
      (
        _tr('جوايز الـ Pool Pass 🎫', 'جوائز Pool Pass 🎫',
            'Pool Pass rewards 🎫'),
        _passClaimable
            ? _tr('في جايزة جاهزة للاستلام!',
                'توجد جائزة جاهزة للاستلام!',
                'A reward is ready to claim!')
            : _tr('شوف الـ Pool Pass', 'اعرض Pool Pass',
                'See the Pool Pass'),
        () {
          Navigator.of(context).pop();
          _openScreen(
            PoolPassScreen(
              myUid: widget.myUid,
              myName: widget.myName,
              currentLanguage: widget.currentLanguage,
              isDarkMode: dark,
            ),
          );
        },
      ),
      if (chrome != null && chrome.minigamePlaysLeft > 0)
        (
          _tr('لفّات وألعاب مجانية 🎡', 'لفّات وألعاب مجانية 🎡',
              'Free spins & games 🎡'),
          _tr('${chrome.minigamePlaysLeft} محاولة مجانية النهاردة',
              '${chrome.minigamePlaysLeft} محاولة مجانية اليوم',
              '${chrome.minigamePlaysLeft} free plays left today'),
          () {
            Navigator.of(context).pop();
            _openHubScreen('minigames');
          },
        ),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF14102A) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: muted.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _tr('استلم جوايزك! 🎁', 'استلم جوائزك! 🎁',
                    'Claim your Rewards! 🎁'),
                style: TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: row.$3,
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    row.$1,
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 14,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    row.$2,
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _onFreeRewards() async {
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

  /// Piggy Bank banner tap: opens the real-money Piggy Bank screen
  /// (break costs EGP 99.99 via the store). The old free-claim path
  /// is gone — no free break anymore.
  void _onPiggyTap() {
    SoundManager.playClick();
    Navigator.of(context)
        .push(
      MaterialPageRoute<void>(
        builder: (_) => PoolPiggyScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    )
        .then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolProfileService.levelForXp(_xp);
    final into = PoolProfileService.xpIntoLevel(_xp);
    final needed = PoolProfileService.xpNeededForLevel(level);
    final avatar = poolAvatarById(_avatarId);
    final frame = poolFrameById(_frameId);
    final seasonRemaining = _seasonEnds == null
        ? Duration.zero
        : _seasonEnds!.difference(DateTime.now());
    final piggyFull = _piggy >= PoolWalletService.piggyCap;

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () {
            SoundManager.playClick();
            Navigator.of(context).pop();
          },
          tooltip: _tr('رجوع', 'رجوع', 'Back'),
        ),
        title: Text(
          _tr('بلياردو كيفو', 'بلياردو كيفو', 'Kivoo Pool'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          // Mail / inbox icon (audit item 30): opens the gift inbox.
          // The badge is the live unread-gift count — 0 (hidden)
          // offline, since the inbox only has labelled preview gifts
          // until the server is connected.
          IconButton(
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(Icons.mail_rounded, color: ink),
                if ((_chrome?.unreadGifts ?? 0) > 0)
                  Positioned(
                    top: -4,
                    right: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: const BoxDecoration(
                        color: Colors.red,
                        borderRadius: BorderRadius.all(
                          Radius.circular(8),
                        ),
                      ),
                      child: Text(
                        '${_chrome!.unreadGifts}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            tooltip: _tr('البريد والهدايا', 'البريد والهدايا', 'Inbox'),
            onPressed: () => _openHubScreen('inbox'),
          ),
          IconButton(
            icon: Icon(Icons.settings_rounded, color: ink),
            tooltip: _tr('الإعدادات', 'الإعدادات', 'Settings'),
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
      // Bottom gift button (audit item 30): "Claim your Rewards!"
      // — opens the sheet with everything claimable right now.
      floatingActionButton: FloatingActionButton(
        onPressed: _showGiftSheet,
        backgroundColor: KivooTheme.goldCoin,
        foregroundColor: const Color(0xFF201600),
        tooltip: _tr(
          'استلم جوايزك!',
          'استلم جوائزك!',
          'Claim your Rewards!',
        ),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Icon(Icons.card_giftcard_rounded, size: 26),
            if (_giftClaimCount > 0)
              Positioned(
                top: -8,
                right: -10,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.all(Radius.circular(9)),
                  ),
                  child: Text(
                    '$_giftClaimCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
      body: Container(
        width: double.infinity,
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // ---- Top bar, row 1: actions ----
                    Row(
                      children: [
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.groups_rounded,
                          label: _tr('نوادي', 'نوادي', 'Clubs'),
                          onTap: () => _openHubScreen('clubs'),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ProfileChip(
                            dark: dark,
                            avatar: avatar,
                            frame: frame,
                            name: widget.myName,
                            level: level,
                            language: widget.currentLanguage,
                            onTap: () => _openScreen(
                              PoolProfileScreen(
                                myUid: widget.myUid,
                                myName: widget.myName,
                                currentLanguage: widget.currentLanguage,
                                isDarkMode: dark,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.sports_rounded,
                          label: _tr('عصيان', 'عصي', 'Cues'),
                          // Count badge: unowned cues the player can
                          // get right now (free or affordable).
                          count: _chrome?.cuesAffordable ?? 0,
                          onTap: () => _openScreen(
                            PoolCuesScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.card_giftcard_rounded,
                          label: _tr('هدايا', 'هدايا', 'Free'),
                          badge: _freeRewardAvailable,
                          count: _freeRewardAvailable ? 1 : 0,
                          onTap: _onFreeRewards,
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.leaderboard_rounded,
                          label: _tr('ترتيب', 'ترتيب', 'Ranks'),
                          onTap: () => _openScreen(
                            PoolLeaderboardScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _TopBarButton(
                          dark: dark,
                          icon: Icons.store_rounded,
                          label: _tr('متجر', 'متجر', 'Shop'),
                          onTap: () => _openScreen(
                            PoolShopScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // ---- Top bar, row 2: wallet + pass ----
                    Row(
                      children: [
                        PoolPill(dark: dark, icon: '💎', text: '$_cash',
                            color: const Color(0xFF38BDF8)),
                        const SizedBox(width: 8),
                        PoolPill(dark: dark, icon: '🪙', text: '$_coins'),
                        const Spacer(),
                        _PassBadge(
                          dark: dark,
                          premium: _premium,
                          level: _passLevel,
                          into: _passPointsInto,
                          remaining: seasonRemaining,
                          onTap: () => _openScreen(
                            PoolPassScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // ---- XP bar ----
                    Row(
                      children: [
                        Text(
                          'LV $level',
                          style: TextStyle(
                            color: KivooTheme.goldCoin,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(5),
                            child: LinearProgressIndicator(
                              value: needed == 0 ? 0 : into / needed,
                              minHeight: 6,
                              backgroundColor:
                                  Colors.white.withValues(alpha: 0.12),
                              valueColor: AlwaysStoppedAnimation<Color>(
                                KivooTheme.violet,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$into / $needed XP',
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),

                    // ---- Trophy / rank / streak chrome (audit item
                    // 30): trophy count + rank title + league, the
                    // daily-play flame, the win streak, and the
                    // leaderboard reset countdown.
                    if (_chrome != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.10)
                                : Colors.black.withValues(alpha: 0.08),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Text(
                              '🏆',
                              style: TextStyle(fontSize: 15),
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                '${_chrome!.trophies} • ${_chrome!.rankTitle} • ${widget.currentLanguage == 'English' ? _chrome!.league.nameEn : _chrome!.league.nameAr}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: ink,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (_chrome!.dailyStreak > 0) ...[
                              const SizedBox(width: 10),
                              Text(
                                PoolStreaks.flameLabel(
                                  _chrome!.dailyStreak,
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                            if (_chrome!.currentStreak > 0) ...[
                              const SizedBox(width: 8),
                              Text(
                                '🔥 ${_chrome!.currentStreak} ${_tr('فوز متتالي', 'فوز متتالي', 'win streak')}',
                                style: TextStyle(
                                  color: muted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                            const Spacer(),
                            Text(
                              '⏳ ${poolCountdownText(_chrome!.leaderboardResetIn)}',
                              style: TextStyle(
                                color: muted,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (_chrome != null) const SizedBox(height: 10),

                    // ---- Welcome Back Bonus banner (audit item 16):
                    // shown when today's bonus is still unclaimed and
                    // the popup was dismissed — tap reopens the
                    // cue-picker.
                    if (_welcomeBackAvailable)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () =>
                              _showWelcomeBack(_welcomeBackOffers),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.violet.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: KivooTheme.violet.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '🎁',
                                  style: TextStyle(fontSize: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _tr(
                                      'رجعت تاني! اختار عصاية وخد +500 🪙 هدية رجوعك',
                                      'عُدت من جديد! اختر عصًا واحصل على +500 🪙 هدية عودتك',
                                      'Welcome back! Pick a cue and take +500 🪙',
                                    ),
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_welcomeBackAvailable) const SizedBox(height: 10),

                    // ---- Pool Pass reward ready (Settings toggle) ----
                    if (_passNotifications && _passClaimable)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _openScreen(
                            PoolPassScreen(
                              myUid: widget.myUid,
                              myName: widget.myName,
                              currentLanguage: widget.currentLanguage,
                              isDarkMode: dark,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.goldCoin.withValues(
                                alpha: 0.14,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: KivooTheme.goldCoin.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '🎫',
                                  style: TextStyle(fontSize: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _tr(
                                      'في جايزة من الـ Pool Pass جاهزة للاستلام!',
                                      'توجد جائزة من Pool Pass جاهزة للاستلام!',
                                      'A Pool Pass reward is ready to claim!',
                                    ),
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_passNotifications && _passClaimable)
                      const SizedBox(height: 10),

                    // ---- Piggy Bank ----
                    if (_piggy > 0)
                      _PiggyBanner(
                        dark: dark,
                        piggy: _piggy,
                        full: piggyFull,
                        onClaim: _onPiggyTap,
                        fullLabel: _tr(
                          'حصالتك مليانة! دوس عشان تكسرها 🐷',
                          'حصالتك ممتلئة! اضغط لكسرها 🐷',
                          'Your Piggy Bank is FULL! Tap to break it 🐷',
                        ),
                        label: _tr(
                          'الحصالة: $_piggy 🪙 — دوس عشان تكسرها',
                          'الحصالة: $_piggy 🪙 — اضغط لكسرها',
                          'Piggy Bank: $_piggy 🪙 — tap to break it',
                        ),
                      ),
                    if (_piggy > 0) const SizedBox(height: 10),

                    // ---- Season event banner (seasonal hub skin,
                    // audit item 30): the gradient + emoji come from
                    // the current season's skin, so the banner always
                    // matches the season the pass is running.
                    _EventBanner(
                      dark: dark,
                      emoji: PoolSeasonSkin.forSeasonId(
                        PoolPassService.seasonId,
                      ).emoji,
                      gradient: [
                        Color(
                          PoolSeasonSkin.forSeasonId(
                            PoolPassService.seasonId,
                          ).gradientTop,
                        ),
                        Color(
                          PoolSeasonSkin.forSeasonId(
                            PoolPassService.seasonId,
                          ).gradientBottom,
                        ),
                      ],
                      title: _tr(
                        '${PoolSeasonSkin.forSeasonId(PoolPassService.seasonId).nameAr} — الموسم شغال!',
                        '${PoolSeasonSkin.forSeasonId(PoolPassService.seasonId).nameAr} — الموسم جارٍ!',
                        '${PoolSeasonSkin.forSeasonId(PoolPassService.seasonId).name} — season live!',
                      ),
                      subtitle: _tr(
                        'المستوى $_passLevel • ينتهي خلال ${poolCountdownText(seasonRemaining)}',
                        'المستوى $_passLevel • ينتهي خلال ${poolCountdownText(seasonRemaining)}',
                        'Level $_passLevel • ends in ${poolCountdownText(seasonRemaining)}',
                      ),
                      onTap: () => _openScreen(
                        PoolPassScreen(
                          myUid: widget.myUid,
                          myName: widget.myName,
                          currentLanguage: widget.currentLanguage,
                          isDarkMode: dark,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // ---- Timed-mission banner (audit item 30): the
                    // noon bonus mission has not arrived yet — shows
                    // its countdown and jumps to the Missions sheet.
                    if (_chrome != null && !_chrome!.bonusMissionArrived)
                      Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () {
                            showPoolMissionsSheet(
                              context,
                              dark: dark,
                              language: widget.currentLanguage,
                              onChanged: _load,
                            );
                          },
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 11,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.accent(dark).withValues(
                                alpha: 0.12,
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: KivooTheme.accent(dark).withValues(
                                  alpha: 0.45,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Text(
                                  '⏰',
                                  style: TextStyle(fontSize: 20),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _tr(
                                      'مهمة جديدة بعد: ${poolCountdownText(_chrome!.bonusMissionIn)}',
                                      'مهمة جديدة بعد: ${poolCountdownText(_chrome!.bonusMissionIn)}',
                                      'New Mission in: ${poolCountdownText(_chrome!.bonusMissionIn)}',
                                    ),
                                    style: TextStyle(
                                      color: ink,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (_chrome != null && !_chrome!.bonusMissionArrived)
                      const SizedBox(height: 6),
                    const SizedBox(height: 16),

                    // ---- Five big play buttons ----
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.sports_score_rounded,
                      title: _tr('العب 1 ضد 1', 'العب 1 ضد 1', 'Play 1 on 1'),
                      subtitle: _tr(
                        'ماتش 8-ball ضد الكمبيوتر (أونلاين قريباً)',
                        'مباراة 8-ball ضد الكمبيوتر (أونلاين قريبًا)',
                        '8-ball match vs AI (online soon)',
                      ),
                      gradient: const [Color(0xFF22C55E), Color(0xFF16A34A)],
                      onTap: _onPlay1v1,
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.celebration_rounded,
                      title: _tr('العب الفعاليات', 'العب الفعاليات', 'Play Events'),
                      subtitle: _tr(
                        'فعاليات الموسم — جوايز ومراكز',
                        'فعاليات الموسم — جوائز ومراكز',
                        'Season events — prizes and standings',
                      ),
                      gradient: const [Color(0xFF8B5CF6), Color(0xFF6D28D9)],
                      onTap: () => _openHubScreen('events'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.star_rounded,
                      title: _tr('العب المميز', 'العب المميز', 'Play Special'),
                      subtitle: _tr(
                        'وضع الإبداع • العب وعدّي • الضربة السريعة',
                        'وضع الإبداع • العب ومرّر • الضربة السريعة',
                        'Creator Mode • Pass n\' Play • Quick Fire',
                      ),
                      gradient: const [Color(0xFF3B82F6), Color(0xFF1D4ED8)],
                      onTap: () => _openHubScreen('special'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.casino_rounded,
                      title: _tr('العب ألعاب صغيرة', 'العب ألعاب صغيرة', 'Play Minigames'),
                      subtitle: _tr(
                        'لفّة وحظ — Spin & Win و Scratch & Win',
                        'لفّة وحظ — Spin & Win و Scratch & Win',
                        'Spin & Win + Scratch & Win',
                      ),
                      gradient: const [Color(0xFF14B8A6), Color(0xFF0F766E)],
                      // Count badge: free minigame plays left today
                      // (daily free spin + scratch plays).
                      countBadge: _chrome?.minigamePlaysLeft ?? 0,
                      onTap: () => _openHubScreen('minigames'),
                    ),
                    const SizedBox(height: 10),
                    _BigPlayButton(
                      dark: dark,
                      icon: Icons.group_rounded,
                      title: _tr('العب مع صحابك', 'العب مع أصدقائك', 'Play With Friends'),
                      subtitle: _tr(
                        'تحدي صحابك ودعوات الماتشات',
                        'تحدّي أصدقائك ودعوات المباريات',
                        'Challenge friends and match invites',
                      ),
                      gradient: const [Color(0xFFF97316), Color(0xFFEA580C)],
                      onTap: () => _openHubScreen('friends'),
                    ),
                    const SizedBox(height: 14),

                    // ---- Break Now + Watch Live + Friends Live! ----
                    Row(
                      children: [
                        Expanded(
                          child: _SmallBannerButton(
                            dark: dark,
                            icon: Icons.bolt_rounded,
                            label: _tr('اكسر دلوقتي!', 'اكسر الآن!', 'Break Now!'),
                            onTap: _onPractice,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _SmallBannerButton(
                            dark: dark,
                            icon: Icons.live_tv_rounded,
                            label: _tr('شاهد مباشر', 'شاهد مباشر', 'Watch Live!'),
                            onTap: () => _openHubScreen('live'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _SmallBannerButton(
                            dark: dark,
                            icon: Icons.group_rounded,
                            label: _tr('صحابك Live!', 'أصدقاؤك Live!', 'Friends Live!'),
                            // Badge: friends online right now
                            // (server count — hidden offline).
                            count: _chrome?.onlineFriends ?? 0,
                            onTap: () => _openHubScreen('friends'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ---- Victory Box slots ----
                    Row(
                      children: [
                        PoolSectionTitle(
                          dark: dark,
                          title: _tr('صناديق النصر', 'صناديق النصر', 'Victory Boxes'),
                        ),
                        const Spacer(),
                        GestureDetector(
                          onTap: () {
                            showPoolMissionsSheet(
                              context,
                              dark: dark,
                              language: widget.currentLanguage,
                              onChanged: _load,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.accent(dark)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '🎯 ${_tr('المهام', 'المهام', 'Missions')}',
                                  style: TextStyle(
                                    color: KivooTheme.accent(dark),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                if (_claimableMissions > 0) ...[
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: const BoxDecoration(
                                      color: Colors.red,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '$_claimableMissions',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (var i = 0; i < PoolBoxesService.slotCount; i++)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: i < PoolBoxesService.slotCount - 1
                                    ? 10
                                    : 0,
                              ),
                              child: _BoxSlotCard(
                                dark: dark,
                                slot: _slots.length > i
                                    ? _slots[i]
                                    : const PoolBoxSlot(),
                                onTap: () {
                                  final slot = _slots.length > i
                                      ? _slots[i]
                                      : const PoolBoxSlot();
                                  if (slot.isEmpty) {
                                    AppBanner.show(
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
                                },
                                language: widget.currentLanguage,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),

                    // ---- How to play ----
                    PoolSectionTitle(
                      dark: dark,
                      title: _tr('إزاي تلعب؟', 'كيف تلعب؟', 'How to play'),
                    ),
                    const SizedBox(height: 10),
                    _HowToRow(
                      dark: dark,
                      icon: Icons.touch_app_rounded,
                      text: _tr(
                        'اسحب عشان توجّه التصويبة',
                        'اسحب للتوجيه',
                        'Drag to aim',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HowToRow(
                      dark: dark,
                      icon: Icons.swipe_down_alt_rounded,
                      text: _tr(
                        'شدّ العصاية لورا وسيبها عشان تضرب',
                        'اسحب العصا للخلف وأفلتها للتسديد',
                        'Pull the cue back and release to shoot',
                      ),
                    ),
                    const SizedBox(height: 8),
                    _HowToRow(
                      dark: dark,
                      iconWidget: const _CueBallDiagram(),
                      text: _tr(
                        'دوس على رسمة كورة الكيو عشان تظبط اللفّة',
                        'اضغط على رسم كرة الكيو لضبط اللفّة',
                        'Tap the cue-ball diagram for spin',
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _tr(
                        'الاقتصاد هنا محلي لحد ما السيرفر يشتغل — الكوينز والكاش والجوايز بتتحفظ على جهازك.',
                        'الاقتصاد هنا محلي حتى يعمل الخادم — العملات والكاش والجوائز تُحفظ على جهازك.',
                        'The economy is local until the server lands — coins, cash and prizes are saved on your device.',
                      ),
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _TopBarButton extends StatelessWidget {
  const _TopBarButton({
    required this.dark,
    required this.icon,
    required this.label,
    required this.onTap,
    this.badge = false,
    this.count = 0,
  });

  final bool dark;
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool badge;

  /// Count badge (0 = hidden). When > 0 it replaces the dot with a
  /// numbered red badge; [badge] alone still shows the plain dot.
  final int count;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, color: KivooTheme.ink(dark), size: 20),
                  const SizedBox(height: 2),
                  Text(
                    label,
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (badge && count <= 0)
                Positioned(
                  top: -4,
                  right: -6,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              if (count > 0)
                Positioned(
                  top: -6,
                  right: -8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      borderRadius: BorderRadius.all(
                        Radius.circular(9),
                      ),
                    ),
                    child: Text(
                      '$count',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileChip extends StatelessWidget {
  const _ProfileChip({
    required this.dark,
    required this.avatar,
    required this.frame,
    required this.name,
    required this.level,
    required this.language,
    required this.onTap,
  });

  final bool dark;
  final PoolAvatar avatar;
  final PoolAvatarFrame frame;
  final String name;
  final int level;
  final String language;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              PoolAvatarDisc(
                emoji: avatar.emoji,
                gradient: avatar.gradient,
                size: 30,
                ring: frame.ring == Colors.transparent ? null : frame.ring,
                inner: frame.inner == Colors.transparent ? null : frame.inner,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name.isEmpty
                          ? (language == 'English' ? 'Player' : 'لاعب')
                          : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'LV $level',
                      style: const TextStyle(
                        color: KivooTheme.goldCoin,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PassBadge extends StatelessWidget {
  const _PassBadge({
    required this.dark,
    required this.premium,
    required this.level,
    required this.into,
    required this.remaining,
    required this.onTap,
  });

  final bool dark;
  final bool premium;
  final int level;
  final int into;
  final Duration remaining;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: KivooTheme.glow(
              const Color(0xFF8B5CF6),
              alpha: 0.35,
              blur: 12,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                premium ? '👑' : '🎫',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(width: 4),
              Text(
                'Pass LV $level • $into/${PoolPassService.pointsPerLevel} • ${poolCountdownText(remaining)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PiggyBanner extends StatelessWidget {
  const _PiggyBanner({
    required this.dark,
    required this.piggy,
    required this.full,
    required this.onClaim,
    required this.fullLabel,
    required this.label,
  });

  final bool dark;
  final int piggy;
  final bool full;
  final VoidCallback onClaim;
  final String fullLabel;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onClaim,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: full
                ? KivooTheme.goldCoin.withValues(alpha: 0.18)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: full
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
            ),
          ),
          child: Row(
            children: [
              const Text('🐷', style: TextStyle(fontSize: 22)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  full ? fullLabel : label,
                  style: TextStyle(
                    color: KivooTheme.ink(dark),
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EventBanner extends StatelessWidget {
  const _EventBanner({
    required this.dark,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.emoji = '🌃',
    this.gradient = const [Color(0xFF1E1B4B), Color(0xFF6D28D9)],
  });

  final bool dark;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Seasonal hub skin: the season's emoji + gradient.
  final String emoji;
  final List<Color> gradient;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradient,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            boxShadow: KivooTheme.glow(
              const Color(0xFF8B5CF6),
              alpha: 0.3,
              blur: 16,
            ),
          ),
          child: Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BigPlayButton extends StatelessWidget {
  const _BigPlayButton({
    required this.dark,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.gradient,
    required this.onTap,
    this.soonLabel,
    this.countBadge = 0,
  });

  final bool dark;
  final IconData icon;
  final String title;
  final String subtitle;
  final List<Color> gradient;
  final VoidCallback onTap;
  final String? soonLabel;

  /// Numbered count badge (0 = hidden), e.g. free minigame plays.
  final int countBadge;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rXl),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradient,
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(KivooTheme.rXl),
            boxShadow: KivooTheme.glow(gradient.first, alpha: 0.35, blur: 20),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.22),
                ),
                child: Icon(icon, color: Colors.white, size: 25),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              if (countBadge > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                  child: Text(
                    '$countBadge',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              if (soonLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.25),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    soonLabel!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SmallBannerButton extends StatelessWidget {
  const _SmallBannerButton({
    required this.dark,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count = 0,
  });

  final bool dark;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Numbered count badge (0 = hidden), e.g. friends online now.
  final int count;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: KivooTheme.accent(dark), size: 20),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: KivooTheme.ink(dark),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (count > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.red,
                    borderRadius: BorderRadius.all(Radius.circular(9)),
                  ),
                  child: Text(
                    '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DifficultyRow extends StatelessWidget {
  const _DifficultyRow({
    required this.dark,
    required this.selected,
    required this.onSelect,
    required this.easyLabel,
    required this.normalLabel,
  });

  final bool dark;
  final PoolDifficulty selected;
  final ValueChanged<PoolDifficulty> onSelect;
  final String easyLabel;
  final String normalLabel;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _DifficultyChip(
            dark: dark,
            label: easyLabel,
            icon: Icons.sentiment_satisfied_rounded,
            selected: selected == PoolDifficulty.easy,
            onTap: () => onSelect(PoolDifficulty.easy),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _DifficultyChip(
            dark: dark,
            label: normalLabel,
            icon: Icons.sentiment_neutral_rounded,
            selected: selected == PoolDifficulty.normal,
            onTap: () => onSelect(PoolDifficulty.normal),
          ),
        ),
      ],
    );
  }
}

class _DifficultyChip extends StatelessWidget {
  const _DifficultyChip({
    required this.dark,
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(dark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.18)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? accent
                  : (dark
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.10)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected ? accent : KivooTheme.mutedFor(dark),
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: selected ? accent : KivooTheme.ink(dark),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoxSlotCard extends StatelessWidget {
  const _BoxSlotCard({
    required this.dark,
    required this.slot,
    required this.onTap,
    required this.language,
  });

  final bool dark;
  final PoolBoxSlot slot;
  final VoidCallback onTap;
  final String language;

  @override
  Widget build(BuildContext context) {
    final def = slot.boxId == null ? null : poolBoxDefById(slot.boxId!);
    final name = def == null
        ? ''
        : (language == 'English' ? def.nameEn : def.nameAr);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: slot.isReady
                ? KivooTheme.goldCoin.withValues(alpha: 0.14)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: slot.isReady
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: slot.isReady ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Text(
                slot.isEmpty ? '📭' : '📦',
                style: const TextStyle(fontSize: 30),
              ),
              const SizedBox(height: 6),
              Text(
                slot.isEmpty
                    ? (language == 'English' ? 'Empty' : 'فاضي')
                    : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                slot.isEmpty
                    ? ''
                    : slot.isReady
                        ? (language == 'English' ? 'Ready! 🎉' : 'جاهز! 🎉')
                        : poolCountdownText(slot.remaining),
                style: TextStyle(
                  color: slot.isReady
                      ? KivooTheme.goldCoin
                      : KivooTheme.mutedFor(dark),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              // Instant-open price on the hub card (W3b patch): the
              // cash cost to open right now, shown under the timer
              // while the box is still unlocking.
              if (def != null && !slot.isReady)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    poolBoxInstantOpenLabel(def),
                    style: const TextStyle(
                      color: KivooTheme.goldCoin,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HowToRow extends StatelessWidget {
  const _HowToRow({required this.dark, this.icon, this.iconWidget, required this.text})
      : assert(icon != null || iconWidget != null);

  final bool dark;
  final IconData? icon;
  final Widget? iconWidget;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: KivooTheme.accent(dark).withValues(alpha: 0.15),
          ),
          alignment: Alignment.center,
          child: iconWidget ??
              Icon(icon, color: KivooTheme.accent(dark), size: 19),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              text,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 14,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CueBallDiagram extends StatelessWidget {
  const _CueBallDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: Colors.black26, width: 1),
      ),
      alignment: const Alignment(0.45, -0.45),
      child: Container(
        width: 6,
        height: 6,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFFE53935),
        ),
      ),
    );
  }
}
