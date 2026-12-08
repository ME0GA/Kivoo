import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_hub_stage.dart';
import 'pool_landscape.dart';
import 'pool_clubs_screen.dart';
import 'pool_cues.dart';
import 'pool_cues_hub_screen.dart';
import 'pool_events_screen.dart';
import 'pool_friends_screen.dart';
import 'pool_hub_chrome.dart';
import 'pool_hub_reference.dart';
import 'pool_hub_hall.dart';
import 'pool_hub_layout.dart';
import 'pool_hub_toasts.dart';
import 'pool_inbox_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_local_game_screen.dart';
import 'pool_match.dart';
import 'pool_minigames_screen.dart';
import 'pool_missions.dart';
import 'pool_pass.dart';
import 'pool_piggy_screen.dart';
import 'pool_online_service.dart';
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

/// Small red numbered badge used by the hub's buttons and pills.
Widget _hubBadge(String text, {double fontSize = 10}) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFFE11D48),
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: Colors.white.withValues(alpha: 0.35)),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: Colors.white,
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}

/// Painted red-felt table scene (video hub look, dark mode only):
/// deep red felt with a soft light pool, a darker vignette at the
/// edges, a faint felt nap, wooden rails with a gold pinstripe and
/// diamond sights along the top and bottom edges, and dark corner
/// pockets. No image asset — layered gradients + painted shapes.
/// The scene is a fixed backdrop: the hub content scrolls over it.
class _RedFeltPainter extends CustomPainter {
  const _RedFeltPainter();

  static const _railHeight = 24.0;

  Path _diamond(Offset center, double half) {
    return Path()
      ..moveTo(center.dx, center.dy - half)
      ..lineTo(center.dx + half, center.dy)
      ..lineTo(center.dx, center.dy + half)
      ..lineTo(center.dx - half, center.dy)
      ..close();
  }

  void _paintRail(Canvas canvas, double width, double top,
      {required bool feltBelow}) {
    final rect = Rect.fromLTWH(0, top, width, _railHeight);
    // Carved dark reddish-brown wood.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF7A4026),
            Color(0xFF4A2415),
            Color(0xFF2E1409),
          ],
        ).createShader(rect),
    );
    // Gold pinstripe on the felt side of the rail.
    final goldY = feltBelow ? top + _railHeight - 2.0 : top + 2.0;
    canvas.drawLine(
      Offset(0, goldY),
      Offset(width, goldY),
      Paint()
        ..color = KivooTheme.goldCoin.withValues(alpha: 0.7)
        ..strokeWidth = 1.5,
    );
    // Diamond sights (gold) spaced along the rail.
    for (final dx in [0.125, 0.375, 0.625, 0.875]) {
      canvas.drawPath(
        _diamond(Offset(width * dx, top + _railHeight / 2), 4.5),
        Paint()..color = KivooTheme.goldCoin.withValues(alpha: 0.85),
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final full = Offset.zero & size;

    // 1. Felt base: deep red, darker at the very top and bottom.
    canvas.drawRect(
      full,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF5C1010),
            Color(0xFF8C1D1D),
            Color(0xFF6E1414),
            Color(0xFF4A0C0C),
          ],
          stops: [0.0, 0.35, 0.7, 1.0],
        ).createShader(full),
    );

    // 2. Light pool: soft radial highlight, upper-middle.
    canvas.drawRect(
      full,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0.0, -0.35),
          radius: 1.5,
          colors: [
            Color(0x99B32A2A),
            Color(0x00B32A2A),
          ],
          stops: [0.0, 1.0],
        ).createShader(full),
    );

    // 3. Felt nap: deterministic speckles + faint horizontal
    //    streaks (same pattern on every paint).
    final rnd = math.Random(20261206);
    for (var i = 0; i < 450; i++) {
      final light = rnd.nextBool();
      canvas.drawCircle(
        Offset(rnd.nextDouble() * w, rnd.nextDouble() * h),
        0.6 + rnd.nextDouble() * 1.4,
        Paint()
          ..color = (light ? Colors.white : Colors.black)
              .withValues(alpha: 0.012 + rnd.nextDouble() * 0.025),
      );
    }
    for (var i = 0; i < 26; i++) {
      final sw = w * (0.25 + rnd.nextDouble() * 0.6);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            rnd.nextDouble() * (w - sw),
            rnd.nextDouble() * h,
            sw,
            2.0 + rnd.nextDouble() * 2.0,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.012),
      );
    }

    // 4. Vignette: darken the corners so the felt reads deep.
    canvas.drawRect(
      full,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment.center,
          radius: 1.9,
          colors: [
            Color(0x00000000),
            Color(0x6B000000),
          ],
          stops: [0.55, 1.0],
        ).createShader(full),
    );

    // 5. Rails, top and bottom, with their shadows on the felt.
    _paintRail(canvas, w, 0, feltBelow: true);
    _paintRail(canvas, w, h - _railHeight, feltBelow: false);
    canvas.drawLine(
      Offset(0, _railHeight + 1),
      Offset(w, _railHeight + 1),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..strokeWidth = 2,
    );
    canvas.drawLine(
      Offset(0, h - _railHeight - 1),
      Offset(w, h - _railHeight - 1),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.45)
        ..strokeWidth = 2,
    );

    // 6. Corner pockets: dark, soft-edged.
    for (final c in [
      Offset(0, 0),
      Offset(w, 0),
      Offset(0, h),
      Offset(w, h),
    ]) {
      canvas.drawCircle(
        c,
        30,
        Paint()..color = Colors.black.withValues(alpha: 0.45),
      );
      canvas.drawCircle(
        c,
        21,
        Paint()..color = Colors.black.withValues(alpha: 0.6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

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
  final _wallet = PoolWalletService();
  final _pass = PoolPassService();
  final _boxes = PoolBoxesService();
  final _missions = PoolMissionsService();
  final _social = PoolSocialService();
  final _profile = PoolProfileService();

  String _selectedCueId = 'neon_shadow';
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
  int _missionsDoneToday = 0;
  int _missionsTotalToday = 0;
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
      _missionsDoneToday = missions.where((m) => m.done).length;
      _missionsTotalToday = missions.length;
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

  Future<void> _openScreen(Widget screen) {
    SoundManager.playClick();
    return Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen))
        .then((_) => _load());
  }

  /// Nine ball: the nine-ball rack and the nine-ball win condition.
  void _onPlayNineBall() {
    _startGame(
      PoolMatchConfig(mode: PoolMatchMode.nineBall, cueId: _selectedCueId),
    );
  }

  /// The recording's No Guidelines tile: the same 8-ball match against
  /// the AI, with the projected guideline and its ghost ring off.
  void _onPlayNoGuidelines() {
    _startGame(
      PoolMatchConfig(
        mode: PoolMatchMode.noGuidelines,
        cueId: _selectedCueId,
      ),
    );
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
        var difficulty = PoolDifficulty.normal;
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF1E2B3C) : Colors.white,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(28)),
                border: Border(
                  top: BorderSide(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.45),
                    width: 1.5,
                  ),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 5,
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    _tr('ماتش سريع', 'مباراة سريعة', 'Quick Match'),
                    style: TextStyle(
                      color: ink,
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _DifficultyRow(
                    dark: dark,
                    selected: difficulty,
                    onSelect: (d) => setSheetState(() => difficulty = d),
                    easyLabel: _tr('مبتدئ', 'مبتدئ', 'Rookie'),
                    normalLabel: _tr('محترف', 'محترف', 'Shark'),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 50,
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
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      icon: const Icon(Icons.smart_toy_rounded),
                      label: Text(
                        _tr('العب ضد Kivoo AI', 'العب ضد Kivoo AI',
                            'Play Kivoo AI'),
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 50,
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
                          'العب أونلاين',
                          'العب أونلاين',
                          'Play Online',
                        ),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: ink,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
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
            color: dark ? const Color(0xFF1E2B3C) : Colors.white,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(
                color: KivooTheme.goldCoin.withValues(alpha: 0.45),
                width: 1.5,
              ),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 48,
                  height: 5,
                  decoration: BoxDecoration(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.65),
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
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              for (final row in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: row.$3,
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.06)
                              : Colors.black.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: dark
                                ? Colors.white.withValues(alpha: 0.12)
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
                                      fontSize: 14.5,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    row.$2,
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: 12.5,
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
    final level = PoolProfileService.levelForXp(_xp);
    final into = PoolProfileService.xpIntoLevel(_xp);
    final needed = PoolProfileService.xpNeededForLevel(level);
    final now = DateTime.now();
    final seasonRemaining = _seasonEnds == null
        ? Duration.zero
        : _seasonEnds!.difference(now);

    // The hub is the new composition. Every control on it routes to the real
    // screen or says out loud that it has nowhere to go yet, and the values
    // printed on it are this screen's own live state, not the design's samples.
    final DateTime nextMidnight = DateTime(now.year, now.month, now.day + 1);
    return PoolHubStage(
      stage: 4,
      myUid: widget.myUid,
      myName: widget.myName,
      currentLanguage: widget.currentLanguage,
      isDarkMode: widget.isDarkMode,
      coins: _coins,
      eventRemaining: seasonRemaining,
      bonusRemaining: widget.bonusRemaining ?? nextMidnight.difference(now),
      bonusClaimable: _freeRewardAvailable,
      onClaimBonus: _onClaimBonus,
      bonusPulse: widget.bonusPulse,
      missionsDone: _missionsDoneToday,
      missionsTotal: _missionsTotalToday,
      practicePct: needed == 0 ? 0 : (into / needed) * 100,
      onChanged: _load,
      // The venues screen pops 'play_vs_ai' when the queue times out and the
      // player takes the AI over waiting; this starts that game, labelled as
      // AI, with the cue the hub has equipped.
      onPlayVsAi: () => _startGame(
        PoolMatchConfig(mode: PoolMatchMode.vsAi, cueId: _selectedCueId),
      ),
    );

    // Box tiles: the hub's own slots, so a tile opens the same sheet
    // the old hub opened. An empty slot says so instead of pretending.
    // Box tiles show the hub's own slots: a countdown while a box is
    // still unlocking, "Open" once it is ready, "Empty" when the slot has
    // nothing in it. Same state openSlot() reads, nothing invented.
    final boxTimers = <String>[];
    final boxPrices = <int>[];
    // The tray's badge counts boxes that have finished unlocking and are
    // waiting to be opened, which is the same isReady the slot sheet
    // reads. Nothing is invented here and nothing is derived from the
    // label text.
    final boxReady = <bool>[];
    for (var i = 0; i < PoolBoxesService.slotCount; i++) {
      final slot = _slots.length > i ? _slots[i] : const PoolBoxSlot();
      boxPrices.add(0);
      boxReady.add(!slot.isEmpty && slot.isReady);
      if (slot.isEmpty) {
        boxTimers.add(_tr('فاضي', 'فارغ', 'Empty'));
      } else if (slot.isReady) {
        boxTimers.add(_tr('افتح', 'افتح', 'Open'));
      } else {
        final r = slot.remaining;
        final h = r.inHours;
        final m = r.inMinutes % 60;
        boxTimers.add(h > 0 ? '${h}h ${m}m' : '${m}m');
      }
    }

    void openSlot(int i) {
      final slot = _slots.length > i ? _slots[i] : const PoolBoxSlot();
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
    }

    Future<void> cues() => _openScreen(
          PoolCuesHubScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Future<void> ranks() => _openScreen(
          PoolLeaderboardScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Future<void> shop() => _openScreen(
          PoolShopScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );
    Future<void> pass() => _openScreen(
          PoolPassScreen(
            myUid: widget.myUid,
            myName: widget.myName,
            currentLanguage: widget.currentLanguage,
            isDarkMode: dark,
          ),
        );

    return PoolLandscape(
      isDark: dark,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
      backgroundColor: dark ? const Color(0xFF120A22) : const Color(0xFFD8CCF2),
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(painter: PoolHubHallPainter(dark: dark)),
          ),
          // Light and depth over the hall: the glow behind the cards, the
          // floor line and the vignette.
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: PoolHubLightingPainter(dark: dark)),
            ),
          ),
          Positioned.fill(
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
                        'خلال أيام واكسب',
                        'خلال أيام واكسب',
                        'Complete missions to earn rewards',
                      ),
                      missionProgress: _claimableMissions,
                      missionRemaining: PoolHubCycles.untilDailyReset(now),
                      boxTimers: boxTimers,
                      boxPrices: boxPrices,
                      boxReady: boxReady,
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
                      onPlayNoGuidelines: _onPlayNoGuidelines,
                      onPlayNineBall: _onPlayNineBall,
                      onPlayMinigames: () => _openHubScreen('minigames'),
                      onPlayFriends: () => _openHubScreen('friends'),
                      onPlayPractice: _onPractice,
                      onProfile: () => _openScreen(
                        PoolProfileScreen(
                          myUid: widget.myUid,
                          myName: widget.myName,
                          currentLanguage: widget.currentLanguage,
                          isDarkMode: dark,
                        ),
                      ),
                      onMissions: _showGiftSheet,
                      onGift: _showGiftSheet,
                      onFriendsLive: () => _openHubScreen('friends'),
                      onWatchLive: () => _openHubScreen('live'),
                      onBoxSlot: () => openSlot(0),
                      onBoxA: () => openSlot(0),
                      onBoxB: () => openSlot(1),
                      onBoxC: () => openSlot(2),
                      onBack: () {
                        SoundManager.playClick();
                        Navigator.of(context).pop();
                      },
                      onSettings: () => _openScreen(
                        PoolSettingsScreen(
                          myUid: widget.myUid,
                          myName: widget.myName,
                          currentLanguage: widget.currentLanguage,
                          isDarkMode: dark,
                          onLogout: widget.onLogout,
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

/// One-line notice banner (Welcome Back / Pass reward / timed
/// mission): tinted panel, emoji in a tinted chip, bold text,
/// chevron. [tint] is the banner's accent colour.
class _HubNoticeBanner extends StatelessWidget {
  const _HubNoticeBanner({
    required this.dark,
    required this.tint,
    required this.emoji,
    required this.text,
    required this.onTap,
  });

  final bool dark;
  final Color tint;
  final String emoji;
  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return HubSurface(
      dark: dark,
      gold: false,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      tint: tint,
      rimColor: tint.withValues(alpha: 0.55),
      rimWidth: 1,
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: tint.withValues(alpha: 0.22),
            ),
            alignment: Alignment.center,
            child: Text(emoji, style: const TextStyle(fontSize: 19)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
                height: 1.3,
              ),
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: KivooTheme.mutedFor(dark),
          ),
        ],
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
    return HubSurface(
      dark: dark,
      gold: false,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      rimColor: dark ? KivooTheme.goldCoin.withValues(alpha: 0.22) : null,
      rimWidth: 1,
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: KivooTheme.ink(dark), size: 21),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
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
                decoration: BoxDecoration(
                  color: const Color(0xFFE11D48),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.4),
                  ),
                ),
              ),
            ),
          if (count > 0)
            Positioned(
              top: -7,
              right: -9,
              child: _hubBadge('$count'),
            ),
        ],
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
    return HubSurface(
      dark: dark,
      gold: false,
      radius: 14,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      tint: null,
      rimColor: KivooTheme.goldCoin.withValues(alpha: 0.25),
      rimWidth: 1,
      onTap: onTap,
      child: Row(
        children: [
          PoolAvatarDisc(
            emoji: avatar.emoji,
            gradient: avatar.gradient,
            size: 32,
            ring: frame.ring == Colors.transparent ? null : frame.ring,
            inner: frame.inner == Colors.transparent ? null : frame.inner,
          ),
          const SizedBox(width: 8),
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
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  'LV $level',
                  style: const TextStyle(
                    color: KivooTheme.goldCoin,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
        ],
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
    return HubSurface(
      dark: dark,
      gold: true,
      radius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      rimColor: const Color(0xFFB45309),
      rimWidth: 1,
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            premium ? '👑' : '🎫',
            style: const TextStyle(fontSize: 14),
          ),
          const SizedBox(width: 5),
          Text(
            'Pass LV $level • $into/${PoolPassService.pointsPerLevel} • ${poolCountdownText(remaining)}',
            style: const TextStyle(
              color: Color(0xFF201600),
              fontSize: 11.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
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
    return HubSurface(
      dark: dark,
      gold: full,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      tint: null,
      rimColor: full ? const Color(0xFFB45309) : null,
      rimWidth: 1,
      onTap: onClaim,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: full
                  ? Colors.white.withValues(alpha: 0.35)
                  : const Color(0xFFEC4899).withValues(alpha: 0.18),
            ),
            alignment: Alignment.center,
            child: const Text('🐷', style: TextStyle(fontSize: 21)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              full ? fullLabel : label,
              style: TextStyle(
                color: full
                    ? const Color(0xFF201600)
                    : KivooTheme.ink(dark),
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
                height: 1.3,
              ),
            ),
          ),
          Icon(
            Icons.chevron_right_rounded,
            color: full
                ? const Color(0xFF201600)
                : KivooTheme.mutedFor(dark),
          ),
        ],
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
    this.accentColor = KivooTheme.goldCoin,
  });

  final bool dark;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// Seasonal hub skin: the season's emoji + gradient.
  final String emoji;
  final List<Color> gradient;

  /// Seasonal hub skin: the season's accent (gold) for the border.
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: gradient,
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: accentColor.withValues(alpha: 0.55),
              width: 1.5,
            ),
            boxShadow: KivooTheme.glow(
              gradient.last,
              alpha: 0.35,
              blur: 18,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.16),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                  ),
                ),
                alignment: Alignment.center,
                child: Text(emoji, style: const TextStyle(fontSize: 25)),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                        height: 1.25,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14),
                ),
                child: const Icon(
                  Icons.chevron_right_rounded,
                  color: Colors.white,
                  size: 20,
                ),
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
    this.large = false,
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

  /// Hero button (Play 1 on 1): taller, bigger icon and title.
  final bool large;

  @override
  Widget build(BuildContext context) {
    // A lighter top stop gives the tile a lit, glossy face instead
    // of a flat slab of colour.
    final top = Color.lerp(gradient.first, Colors.white, 0.20)!;
    final iconSize = large ? 56.0 : 50.0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rXl),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(KivooTheme.rXl),
          child: Container(
            padding: EdgeInsets.symmetric(
              horizontal: 18,
              vertical: large ? 19 : 16,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [top, gradient.first, gradient.last],
                stops: const [0.0, 0.45, 1.0],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.22),
              ),
              boxShadow:
                  KivooTheme.glow(gradient.first, alpha: 0.35, blur: 20),
            ),
            child: Stack(
              children: [
                // Faint decorative rings on the right edge (a nod
                // to the table) — pure decoration, no text.
                Positioned(
                  right: -34,
                  top: -40,
                  child: Container(
                    width: 118,
                    height: 118,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                Positioned(
                  right: -14,
                  top: -20,
                  child: Container(
                    width: 78,
                    height: 78,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                        width: 2,
                      ),
                    ),
                  ),
                ),
                // Gloss: a soft white sheen across the top of the
                // tile, like the video's glossy buttons.
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 34,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.white.withValues(alpha: 0.16),
                          Colors.white.withValues(alpha: 0.0),
                        ],
                      ),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: iconSize,
                      height: iconSize,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withValues(alpha: 0.24),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        icon,
                        color: Colors.white,
                        size: large ? 28 : 25,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: large ? 19 : 17.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.2,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.88),
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (countBadge > 0)
                      _hubBadge('$countBadge', fontSize: 12),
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
                    if (countBadge <= 0 && soonLabel == null)
                      Icon(
                        Icons.chevron_right_rounded,
                        color: Colors.white.withValues(alpha: 0.75),
                        size: 26,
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

class _SmallBannerButton extends StatelessWidget {
  const _SmallBannerButton({
    required this.dark,
    required this.icon,
    required this.label,
    required this.onTap,
    this.count = 0,
    this.tint,
  });

  final bool dark;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Numbered count badge (0 = hidden), e.g. friends online now.
  final int count;

  /// Icon-chip colour (defaults to the theme accent).
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final chip = tint ?? KivooTheme.accent(dark);
    return HubSurface(
      dark: dark,
      gold: false,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      rimColor: dark ? KivooTheme.goldCoin.withValues(alpha: 0.22) : null,
      rimWidth: 1,
      onTap: onTap,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              color: chip.withValues(alpha: 0.18),
            ),
            alignment: Alignment.center,
            child: Icon(icon, color: chip, size: 20),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 13.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (count > 0) ...[
            const SizedBox(width: 6),
            _hubBadge('$count'),
          ],
        ],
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
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.24)
                : (dark
                    ? Colors.white.withValues(alpha: 0.06)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(16),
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
    return HubSurface(
      dark: dark,
      gold: slot.isReady,
      radius: KivooTheme.rLg,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      rimColor: slot.isReady ? KivooTheme.goldCoin : null,
      rimWidth: slot.isReady ? 2.0 : 1.0,
      onTap: onTap,
      child: Column(
        children: [
          Opacity(
            opacity: slot.isEmpty ? 0.65 : 1.0,
            child: Text(
              slot.isEmpty ? '📭' : '📦',
              style: const TextStyle(fontSize: 34),
            ),
          ),
          const SizedBox(height: 7),
          Text(
            slot.isEmpty
                ? (language == 'English' ? 'Empty' : 'فاضي')
                : name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 3),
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
              padding: const EdgeInsets.only(top: 3),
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
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: KivooTheme.goldCoin.withValues(alpha: 0.16),
              border: Border.all(
                color: KivooTheme.goldCoin.withValues(alpha: 0.35),
              ),
            ),
            alignment: Alignment.center,
            child: iconWidget ??
                Icon(icon, color: KivooTheme.goldCoin, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                text,
                style: TextStyle(
                  color: KivooTheme.ink(dark),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                  height: 1.4,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CueBallDiagram extends StatelessWidget {
  const _CueBallDiagram();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Colors.white,
        border: Border.all(color: KivooTheme.goldCoin, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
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


/// The hub's panels: the notice banner, the profile chip, the top-bar
/// pills, the live tiles, the pass bar, the piggy banner and the box
/// tiles. One material language for the whole screen: lit from above, a
/// gloss band across the top, a shaded bottom, a soft inner lip and a
/// contact shadow, with a pressed state. Sizes stay with the caller:
/// [padding] is the widget's own padding, so no hit target changes.
class HubSurface extends StatefulWidget {
  const HubSurface({
    super.key,
    required this.dark,
    required this.radius,
    required this.padding,
    required this.onTap,
    required this.child,
    this.gold = false,
    this.tint,
    this.rimColor,
    this.rimWidth = 1,
  });

  final bool dark;
  final double radius;
  final EdgeInsets padding;
  final VoidCallback onTap;
  final Widget child;

  /// Gold pill (the pass bar, a ready box, a full piggy) instead of the
  /// navy panel.
  final bool gold;

  /// Washes the panel toward this colour, the way the notice banners do.
  final Color? tint;

  /// Rim colour; the panel's hairline when null.
  final Color? rimColor;
  final double rimWidth;

  @override
  State<HubSurface> createState() => _HubSurfaceState();
}

class _HubSurfaceState extends State<HubSurface> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (down) {
          if (down != _pressed) setState(() => _pressed = down);
        },
        borderRadius: BorderRadius.circular(widget.radius),
        // The surface paints its own pressed state.
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: CustomPaint(
          painter: _HubSurfacePainter(
            dark: widget.dark,
            gold: widget.gold,
            pressed: _pressed,
            radius: widget.radius,
            tint: widget.tint,
            rimColor: widget.rimColor,
            rimWidth: widget.rimWidth,
          ),
          child: Padding(
            padding: widget.padding,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _HubSurfacePainter extends CustomPainter {
  const _HubSurfacePainter({
    required this.dark,
    required this.gold,
    required this.pressed,
    required this.radius,
    required this.tint,
    required this.rimColor,
    required this.rimWidth,
  });

  final bool dark;
  final bool gold;
  final bool pressed;
  final double radius;
  final Color? tint;
  final Color? rimColor;
  final double rimWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = Radius.circular(radius);
    final rrect = RRect.fromRectAndRadius(rect, r);

    // Contact shadow: the panel sits on the hub instead of being painted
    // onto it.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.translate(0, 2), r),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.35 : 0.08)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );

    // Gold surfaces carry the same warm bloom the hub's live card uses.
    if (gold) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(1), r),
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: 0.30)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      );
    }

    // Body: lit from above, darker at the bottom, washed toward [tint]
    // when the panel carries one.
    List<Color> colors = gold
        ? const [Color(0xFFFFDD6B), Color(0xFFFFC531), Color(0xFFF59E0B)]
        : (dark
            ? const [Color(0xFF2E425C), Color(0xFF26374F), Color(0xFF1B2738)]
            : const [Color(0xFFFFFFFF), Color(0xFFF7F8FC), Color(0xFFEDEFF6)]);
    final wash = tint;
    if (wash != null) {
      final amount = dark ? 0.35 : 0.25;
      colors = [
        Color.lerp(colors[0], wash, amount)!,
        Color.lerp(colors[1], wash, dark ? 0.22 : 0.15)!,
        Color.lerp(colors[2], wash, dark ? 0.14 : 0.10)!,
      ];
    }
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
          stops: const [0.0, 0.5, 1.0],
        ).createShader(rect),
    );

    // Gloss band over the top half, shade along the bottom, then the
    // pressed wash.
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.46),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: gold ? 0.35 : (dark ? 0.13 : 0.55),
            ),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromLTWH(0, 0, size.width, size.height * 0.46),
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.74, size.width, size.height * 0.26),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(
              alpha: gold ? 0.10 : (dark ? 0.20 : 0.06),
            ),
          ],
        ).createShader(
          Rect.fromLTWH(0, size.height * 0.74, size.width, size.height * 0.26),
        ),
    );
    if (pressed) {
      canvas.drawRect(
        rect,
        Paint()..color = Colors.black.withValues(alpha: dark ? 0.16 : 0.07),
      );
    }
    canvas.restore();

    // Soft inner lip: light along the top edge, falling away down the
    // sides, so the surface has an edge instead of a flat fill.
    final lip = size.height * 0.045 < 1.0 ? 1.0 : size.height * 0.045;
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(lip / 2), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lip
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(
              alpha: gold ? 0.55 : (dark ? 0.22 : 0.85),
            ),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // Rim: the caller's colour, or the panel's hairline.
    final rim = rimColor ??
        (dark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.08));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(rimWidth / 2),
        Radius.circular(radius),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = rimWidth
        ..color = pressed ? rim.withValues(alpha: rim.a * 0.75) : rim,
    );
  }

  @override
  bool shouldRepaint(_HubSurfacePainter old) =>
      old.dark != dark ||
      old.gold != gold ||
      old.pressed != pressed ||
      old.radius != radius ||
      old.tint != tint ||
      old.rimColor != rimColor ||
      old.rimWidth != rimWidth;
}



