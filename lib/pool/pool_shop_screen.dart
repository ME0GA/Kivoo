// The four tab bodies Muse has not drawn yet are kept in place (with the
// bundle, box and cue flows they own) until she draws those tabs; only the
// drawn tab is wired into the body right now.
// ignore_for_file: unused_element, unused_local_variable, unused_field
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import 'pool_club_view.dart';
import 'pool_shop_offers_view.dart';
import 'pool_shell.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_cues.dart';
import 'pool_cues_hub_screen.dart';
import 'pool_pass.dart';
import 'pool_pass_screen.dart';
import 'pool_progress.dart';
import 'pool_social.dart';
import 'pool_social_screen.dart';
import 'pool_store.dart';
import 'pool_vip.dart';
import 'pool_wallet.dart';
import 'pool_wallet_cubit.dart';
import 'pool_widgets.dart';

// ---------------------------------------------------------------------------
// Free Rewards (shop tab). 50 coins instant, then 1500 / 2000 / 3000
// coins + a season Video Box — each Collect once per 24h period.
// Claims live in SharedPreferences under `pool_shop_free_*`.
// ---------------------------------------------------------------------------

class PoolFreeRewardDef {
  const PoolFreeRewardDef({
    required this.id,
    required this.coins,
    required this.nameEn,
    required this.nameAr,
    this.boxId,
  });

  final String id;

  /// Coins granted (0 for the Video Box row).
  final int coins;
  final String nameEn;
  final String nameAr;

  /// Box granted into a hub slot (null for the coin rows).
  final String? boxId;
}

const List<PoolFreeRewardDef> kPoolFreeRewards = <PoolFreeRewardDef>[
  PoolFreeRewardDef(
    id: 'instant50',
    coins: 50,
    nameEn: 'Instant Coins',
    nameAr: 'كوينز فورية',
  ),
  PoolFreeRewardDef(
    id: 'coins1500',
    coins: 1500,
    nameEn: '1,500 coins',
    nameAr: '1,500 كوين',
  ),
  PoolFreeRewardDef(
    id: 'coins2000',
    coins: 2000,
    nameEn: '2,000 coins',
    nameAr: '2,000 كوين',
  ),
  PoolFreeRewardDef(
    id: 'coins3000',
    coins: 3000,
    nameEn: '3,000 coins',
    nameAr: '3,000 كوين',
  ),
  PoolFreeRewardDef(
    id: 'video_box',
    coins: 0,
    nameEn: 'Video Box',
    nameAr: 'صندوق الفيديو',
    boxId: 'wooden',
  ),
];

class PoolFreeRewardsService {
  static const _resetKey = 'pool_shop_free_reset_ms';
  static const _claimedPrefix = 'pool_shop_free_claimed_';

  /// One claim period (24h, like the video's daily reset).
  static const Duration resetPeriod = Duration(hours: 24);

  /// Pure reset math (testable): end of the current period for [nowMs].
  /// A missing or already-ended stored reset starts a fresh 24h period.
  static int resetEndsAtMs({required int nowMs, int? storedResetMs}) {
    if (storedResetMs == null || nowMs >= storedResetMs) {
      return nowMs + resetPeriod.inMilliseconds;
    }
    return storedResetMs;
  }

  static Duration timeUntilReset({required int nowMs, int? storedResetMs}) {
    final ms = resetEndsAtMs(nowMs: nowMs, storedResetMs: storedResetMs) - nowMs;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  /// Ensures the current period exists (rolls it over, clearing last
  /// period's claims, when it ended). Returns the period's end.
  Future<DateTime> _ensurePeriod({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final nowMs = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final stored = prefs.getInt(_resetKey);
    if (stored == null || nowMs >= stored) {
      final ends = nowMs + resetPeriod.inMilliseconds;
      await prefs.setInt(_resetKey, ends);
      for (final def in kPoolFreeRewards) {
        await prefs.remove(_claimedPrefix + def.id);
      }
      return DateTime.fromMillisecondsSinceEpoch(ends);
    }
    return DateTime.fromMillisecondsSinceEpoch(stored);
  }

  Future<DateTime> resetEndsAt({DateTime? now}) => _ensurePeriod(now: now);

  Future<Duration> timeUntilResetNow({DateTime? now}) async {
    final ends = await _ensurePeriod(now: now);
    final current = now ?? DateTime.now();
    final d = ends.difference(current);
    return d.isNegative ? Duration.zero : d;
  }

  Future<Set<String>> claimedIds({DateTime? now}) async {
    await _ensurePeriod(now: now);
    final prefs = await SharedPreferences.getInstance();
    return <String>{
      for (final def in kPoolFreeRewards)
        if (prefs.getBool(_claimedPrefix + def.id) ?? false) def.id,
    };
  }

  Future<bool> isClaimed(String id, {DateTime? now}) async =>
      (await claimedIds(now: now)).contains(id);

  /// Claims [id] for this period. False when already claimed.
  Future<bool> claim(String id, {DateTime? now}) async {
    await _ensurePeriod(now: now);
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_claimedPrefix + id) ?? false) return false;
    await prefs.setBool(_claimedPrefix + id, true);
    return true;
  }
}

// ---------------------------------------------------------------------------
// Elite Shop (shop tab, Special Offers). Elite membership itself is
// bought with real money through the store (kPoolEliteProduct, EGP
// 249.99). Everything below is gated on [PoolEliteService].
//
// ADAPTATIONS (documented, worker C):
// - "Victory Cue Piece x4": no cue-piece system exists in stage 2, so
//   the 4 pieces are BANKED in a counter (`pool_elite_cue_pieces`)
//   for a future cue-piece redemption — the coins (200–450) are real
//   and paid out now. Cancun Pro Box is 1 per day.
// - "Snowball Fight Sticker" (id `snowball`) and "The Locksmith"
//   avatar (id `locksmith`) are granted into the social collection,
//   but their CATALOG entries live in pool_social.dart (worker B's
//   file) — until worker B adds them, the grants are stored as owned
//   ids and will show as owned once the entries exist.
// - The Locksmith price (2,000 cash) is ESTIMATED from the frame edge
//   ("2…"): the video frame cuts the price off after the leading 2.
// ---------------------------------------------------------------------------

enum PoolEliteBuyResult { ok, notElite, notEnoughCash, alreadyOwned, limitReached }

class PoolEliteShopService {
  static const _gemsDayKey = 'pool_elite_gems_day';
  static const _cancunDayKey = 'pool_elite_cancun_day';
  static const _piecesKey = 'pool_elite_cue_pieces';

  /// Cancun Pro Box: 25 cash, 1 per day.
  static const int cancunPriceCash = 25;

  /// Cancun Pro Box coins: "up to 450" — rolled 200–450.
  static const int cancunMinCoins = 200;
  static const int cancunMaxCoins = 450;

  /// Victory Cue Pieces banked per Cancun Pro Box.
  static const int cancunCuePieces = 4;

  /// Bunch of Gems: Elite members claim +500 cash once per day.
  static const int gemsDailyCash = 500;

  /// Snowball Fight Sticker: 3,000 cash (Elite only).
  static const int snowballPriceCash = 3000;
  static const String snowballStickerId = 'snowball';

  /// The Locksmith avatar: 2,000 cash (Elite only).
  /// ESTIMATED price — see the adaptation note above.
  static const int locksmithPriceCash = 2000;
  static const String locksmithAvatarId = 'locksmith';

  static String _dayString(DateTime now) =>
      '${now.year}-${now.month}-${now.day}';

  Future<bool> isElite() => PoolEliteService().isEliteMember();

  /// Banked Victory Cue Pieces (see adaptation note above).
  Future<int> cuePieces() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_piecesKey) ?? 0;
  }

  Future<bool> canClaimGems({DateTime? now}) async {
    if (!await isElite()) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_gemsDayKey) != _dayString(now ?? DateTime.now());
  }

  /// Claims the daily +500 cash. Only for Elite members, once a day.
  Future<PoolEliteBuyResult> claimGems({DateTime? now}) async {
    if (!await isElite()) return PoolEliteBuyResult.notElite;
    final day = _dayString(now ?? DateTime.now());
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_gemsDayKey) == day) {
      return PoolEliteBuyResult.limitReached;
    }
    await PoolWalletService().addCash(gemsDailyCash);
    await prefs.setString(_gemsDayKey, day);
    return PoolEliteBuyResult.ok;
  }

  Future<bool> canBuyCancun({DateTime? now}) async {
    if (!await isElite()) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_cancunDayKey) != _dayString(now ?? DateTime.now());
  }

  /// Buys the Cancun Pro Box: 25 cash, 1 per day. Grants 200–450
  /// coins and banks 4 Victory Cue Pieces.
  Future<PoolEliteBuyResult> buyCancun({
    DateTime? now,
    math.Random? random,
  }) async {
    if (!await isElite()) return PoolEliteBuyResult.notElite;
    final day = _dayString(now ?? DateTime.now());
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_cancunDayKey) == day) {
      return PoolEliteBuyResult.limitReached;
    }
    if (!await PoolWalletService().spendCash(cancunPriceCash)) {
      return PoolEliteBuyResult.notEnoughCash;
    }
    final rng = random ?? math.Random();
    final coins = cancunMinCoins +
        rng.nextInt(cancunMaxCoins - cancunMinCoins + 1);
    await PoolWalletService().addCoins(coins);
    await prefs.setInt(
      _piecesKey,
      (prefs.getInt(_piecesKey) ?? 0) + cancunCuePieces,
    );
    await prefs.setString(_cancunDayKey, day);
    return PoolEliteBuyResult.ok;
  }

  /// Buys the Snowball Fight Sticker for 3,000 cash (Elite only).
  Future<PoolEliteBuyResult> buySnowball() async {
    if (!await isElite()) return PoolEliteBuyResult.notElite;
    final social = PoolSocialService();
    if ((await social.ownedStickers()).contains(snowballStickerId)) {
      return PoolEliteBuyResult.alreadyOwned;
    }
    if (!await PoolWalletService().spendCash(snowballPriceCash)) {
      return PoolEliteBuyResult.notEnoughCash;
    }
    await social.grantStickers(snowballStickerId);
    return PoolEliteBuyResult.ok;
  }

  /// Buys The Locksmith avatar for 2,000 cash (Elite only).
  /// Price is estimated — see the adaptation note above.
  Future<PoolEliteBuyResult> buyLocksmith() async {
    if (!await isElite()) return PoolEliteBuyResult.notElite;
    final social = PoolSocialService();
    if ((await social.ownedAvatars()).contains(locksmithAvatarId)) {
      return PoolEliteBuyResult.alreadyOwned;
    }
    if (!await PoolWalletService().spendCash(locksmithPriceCash)) {
      return PoolEliteBuyResult.notEnoughCash;
    }
    await social.grantAvatar(locksmithAvatarId);
    return PoolEliteBuyResult.ok;
  }
}

// ---------------------------------------------------------------------------
// The pool Shop: 5 tabs — Special Offers / Coins & Cash / Free Rewards /
// Minigames / Cues & Social. Real-money packs show their REAL EGP price
// (from the store when live, otherwise the coded price) and buy through
// the store; before publishing the store reports unavailable and the
// button says so plainly instead of granting anything.
// ---------------------------------------------------------------------------

class PoolShopScreen extends StatefulWidget {
  const PoolShopScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  @override
  State<PoolShopScreen> createState() => _PoolShopScreenState();
}

enum _ShopTab { offers, coinsCash, free, minigames, cuesSocial }

class _PoolShopScreenState extends State<PoolShopScreen>
    with SingleTickerProviderStateMixin {
  final _boxes = PoolBoxesService();
  final _free = PoolFreeRewardsService();
  final _elite = PoolEliteShopService();
  int _tabIndex = 0;
  Timer? _ticker;

  int _vipLevel = 1;
  int _vipPoints = 0;
  DateTime? _seasonEnds;
  bool _eliteMember = false;
  bool _dealUsed = false;
  Set<String> _freeClaimed = <String>{};
  DateTime? _freeResetEnds;
  bool _gemsClaimable = false;
  bool _cancunBuyable = false;
  int _cuePieces = 0;
  bool _loading = true;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _load();
    // Refresh the free-rewards countdown (and roll the period over
    // when it ends) without the player having to leave the screen.
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) _refreshFree();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    await context.read<WalletCubit>().load();
    final vipPoints = await PoolVip.points;
    final vipLevel = PoolVip.levelForPoints(vipPoints);
    final seasonEnds = await PoolPassService().seasonEndsAt();
    final elite = await _elite.isElite();
    final dealUsed = await PoolStoreService.instance.hasUsedPassDeal();
    final claimed = await _free.claimedIds();
    final resetEnds = await _free.resetEndsAt();
    final gems = await _elite.canClaimGems();
    final cancun = await _elite.canBuyCancun();
    final pieces = await _elite.cuePieces();
    if (!mounted) return;
    setState(() {
      _vipLevel = vipLevel;
      _vipPoints = vipPoints;
      _seasonEnds = seasonEnds;
      _eliteMember = elite;
      _dealUsed = dealUsed;
      _freeClaimed = claimed;
      _freeResetEnds = resetEnds;
      _gemsClaimable = gems;
      _cancunBuyable = cancun;
      _cuePieces = pieces;
      _loading = false;
    });
  }

  Future<void> _refreshFree() async {
    final claimed = await _free.claimedIds();
    final resetEnds = await _free.resetEndsAt();
    if (!mounted) return;
    setState(() {
      _freeClaimed = claimed;
      _freeResetEnds = resetEnds;
    });
  }

  void _banner(String message, AppBannerType type) {
    if (!mounted) return;
    AppBanner.show(context, message, type: type);
  }

  /// One shared real-money buy path: granted → reload + success;
  /// storeUnavailable → "available after publishing", grants NOTHING;
  /// cancelled / error → the store's message.
  Future<void> _buyRealMoney(PoolStoreProduct product) async {
    SoundManager.playClick();
    final result = await PoolStoreService.instance.buy(product);
    if (!mounted) return;
    switch (result.outcome) {
      case PoolStoreOutcome.granted:
        _banner(
          _tr('تم الشراء بنجاح 🎉', 'تم الشراء بنجاح 🎉', 'Purchase complete 🎉'),
          AppBannerType.success,
        );
        await _load();
      case PoolStoreOutcome.storeUnavailable:
        _banner(
          result.message.isEmpty
              ? 'Available after publishing — the store is not active yet'
              : result.message,
          AppBannerType.info,
        );
      case PoolStoreOutcome.cancelled:
      case PoolStoreOutcome.error:
        _banner(
          result.message.isEmpty ? 'Purchase failed' : result.message,
          AppBannerType.error,
        );
    }
  }

  Future<void> _buyCoins(int cashCost, int coinsGain) async {
    SoundManager.playClick();
    if (context.read<WalletCubit>().state.cash < cashCost) {
      _banner(
        _tr('معاكش كاش كفاية', 'ليس لديك كاش كافٍ', 'Not enough cash'),
        AppBannerType.error,
      );
      return;
    }
    if (!await context.read<WalletCubit>().spendCash(cashCost)) return;
    await context.read<WalletCubit>().addCoins(coinsGain, toPiggy: false);
    _banner(
      _tr('اشتريت $coinsGain 🪙', 'اشتريت $coinsGain 🪙', 'Bought $coinsGain 🪙'),
      AppBannerType.success,
    );
    await _load();
  }

  Future<void> _buyBox(PoolBoxDef def, int priceCoins) async {
    SoundManager.playClick();
    if (context.read<WalletCubit>().state.coins < priceCoins) {
      _banner(
        _tr('معاكش كوينز كفاية', 'ليس لديك عملات كافية', 'Not enough coins'),
        AppBannerType.error,
      );
      return;
    }
    final slot = await _boxes.addBox(def.id);
    if (slot < 0) {
      _banner(
        _tr(
          'أماكن الصناديق مليانة — افتح صندوق الأول',
          'أماكن الصناديق ممتلئة — افتح صندوقًا أولًا',
          'Box slots are full — open a box first',
        ),
        AppBannerType.error,
      );
      return;
    }
    if (!await context.read<WalletCubit>().spendCoins(priceCoins)) return;
    _banner(
      _tr(
        'الصندوق في المكان ${slot + 1} — هيتفتح بعد ${def.unlock.inHours} ساعة',
        'الصندوق في المكان ${slot + 1} — يُفتح بعد ${def.unlock.inHours} ساعة',
        'Box in slot ${slot + 1} — opens in ${def.unlock.inHours}h',
      ),
      AppBannerType.success,
    );
    await _load();
  }

  Future<void> _buySurprise(PoolSurpriseBoxDef def, int count) async {
    SoundManager.playClick();
    final price = count == 3 ? def.buy3Cash : def.buy1Cash;
    if (context.read<WalletCubit>().state.cash < price) {
      _banner(
        _tr('معاكش كاش كفاية', 'ليس لديك كاش كافٍ', 'Not enough cash'),
        AppBannerType.error,
      );
      return;
    }
    if (!await context.read<WalletCubit>().spendCash(price)) return;
    final ids = PoolBoxesService.rollSurpriseBox(def.tier, count: count);
    final parts = <String>[];
    for (final id in ids) {
      parts.add(
        await PoolProgress.grantReward(
          passReward: PoolPassReward.cue(id),
        ),
      );
    }
    _banner(
      _tr(
        'فتحت ${def.nameEn}! ${parts.join(' • ')}',
        'فتحت ${def.nameEn}! ${parts.join(' • ')}',
        'Opened ${def.nameEn}! ${parts.join(' • ')}',
      ),
      AppBannerType.success,
    );
    await _load();
  }

  Future<void> _claimFree(PoolFreeRewardDef def) async {
    SoundManager.playClick();
    final ok = await _free.claim(def.id);
    if (!ok) {
      _banner(
        _tr('استلمتها خلاص — تعالَ بكرة', 'تم الاستلام — عُد غدًا', 'Already claimed — come back tomorrow'),
        AppBannerType.info,
      );
      return;
    }
    if (def.boxId != null) {
      final slot = await _boxes.addBox(def.boxId!);
      _banner(
        slot >= 0
            ? _tr(
                'صندوق الفيديو في المكان ${slot + 1} 📦',
                'صندوق الفيديو في المكان ${slot + 1} 📦',
                'Video Box in slot ${slot + 1} 📦',
              )
            : _tr(
                'أماكن الصناديق مليانة — افتح صندوق الأول',
                'أماكن الصناديق ممتلئة — افتح صندوقًا أولًا',
                'Box slots are full — open a box first',
              ),
        slot >= 0 ? AppBannerType.success : AppBannerType.error,
      );
    } else {
      await context.read<WalletCubit>().addCoins(def.coins, toPiggy: false);
      _banner(
        _tr('استلمت ${def.coins} 🪙', 'استلمت ${def.coins} 🪙', 'Claimed ${def.coins} 🪙'),
        AppBannerType.success,
      );
    }
    await _load();
  }

  Future<void> _buyFeaturedCue() async {
    SoundManager.playClick();
    final cue = poolCueById('gold_rush');
    final owned = await PoolCueOwnership().isOwned(cue.id);
    if (owned) {
      _banner(
        _tr('العصاية دي عندك أصلاً', 'هذه العصا لديك أصلًا', 'You already own this cue'),
        AppBannerType.info,
      );
      return;
    }
    if (context.read<WalletCubit>().state.coins < 20000) {
      _banner(
        _tr('معاكش كوينز كفاية', 'ليس لديك عملات كافية', 'Not enough coins'),
        AppBannerType.error,
      );
      return;
    }
    if (!await context.read<WalletCubit>().spendCoins(20000)) return;
    await PoolCueOwnership().grant(cue.id);
    await PoolCueOwnership().equip(cue.id);
    _banner(
      _tr('اشتريت وجهّزت Gold Rush 🎉', 'اشتريت وجهّزت Gold Rush 🎉', 'Bought and equipped Gold Rush 🎉'),
      AppBannerType.success,
    );
    await _load();
  }

  void _eliteResultBanner(PoolEliteBuyResult result, String okMessage) {
    switch (result) {
      case PoolEliteBuyResult.ok:
        _banner(okMessage, AppBannerType.success);
      case PoolEliteBuyResult.notElite:
        _banner(
          _tr('دي لعَضوية Elite بس — دوس Go Elite الأول', 'هذه لعضوية Elite فقط — اضغط Go Elite أولًا', 'Elite members only — tap Go Elite first'),
          AppBannerType.error,
        );
      case PoolEliteBuyResult.notEnoughCash:
        _banner(
          _tr('معاكش كاش كفاية', 'ليس لديك كاش كافٍ', 'Not enough cash'),
          AppBannerType.error,
        );
      case PoolEliteBuyResult.alreadyOwned:
        _banner(
          _tr('دي عندك أصلاً', 'هذه لديك أصلًا', 'You already own this'),
          AppBannerType.info,
        );
      case PoolEliteBuyResult.limitReached:
        _banner(
          _tr('خلصت بتاعة النهاردة — تعالَ بكرة', 'انتهى حد اليوم — عُد غدًا', 'Daily limit reached — come back tomorrow'),
          AppBannerType.info,
        );
    }
  }

  String _resetCountdownText() {
    if (_freeResetEnds == null) return '';
    final d = _freeResetEnds!.difference(DateTime.now());
    if (d.isNegative) return '0m';
    final hours = d.inHours;
    final minutes = d.inMinutes % 60;
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${d.inMinutes}m';
  }

  String _seasonCountdownText() {
    final ends = _seasonEnds;
    if (ends == null) return '';
    final d = ends.difference(DateTime.now());
    if (d.isNegative) return '0m';
    if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
    if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
    return '${d.inMinutes}m';
  }

  @override
  Widget build(BuildContext context) {
    final walletState = context.watch<WalletCubit>().state;
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    const coinBundles = <(int cash, int coins)>[
      (10, 2000),
      (25, 6000),
      (50, 15000),
      (100, 35000),
    ];
    const boxPrices = <String, int>{
      'wooden': 1000,
      'silver': 3000,
      'gold': 8000,
      'kivoo': 20000,
    };

    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      dark: widget.isDarkMode,
      title: _tr('المتجر', 'المتجر', 'Shop'),
      onBack: () => Navigator.of(context).pop(),
      // Gems and VIP are Shop-only; the coin pill is the shell header's job
      // now, on every screen, so it is not repeated here.
      // Muse's call: her pill shape, and the crown and gem the app already
      // uses for these two currencies rather than anything drawn from her file.
      trailing: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * kitScale(PoolMetrics.of(context))),
          child: SizedBox(
            width: 112 * kitScale(PoolMetrics.of(context)),
            child: PoolKitCountPill(
              text: '👑 VIP $_vipLevel',
              k: kitScale(PoolMetrics.of(context)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * kitScale(PoolMetrics.of(context))),
          child: SizedBox(
            width: 92 * kitScale(PoolMetrics.of(context)),
            child: PoolKitCountPill(
              text: '💎 ${walletState.cash}',
              k: kitScale(PoolMetrics.of(context)),
            ),
          ),
        ),
      ],
      headerBottom: PoolKitSegmented<int>(
        items: <(int, String)>[
          (0, _tr('العروض الخاصة', 'العروض الخاصة', 'Special Offers')),
          (1, _tr('العملات والنقود', 'العملات والنقود', 'Coins & Cash')),
          (2, _tr('المكافآت المجانية', 'المكافآت المجانية', 'Free Rewards')),
          (3, _tr('الألعاب المصغّرة', 'الألعاب المصغّرة', 'Minigames')),
          (4, _tr('العصي والتواصل', 'العصي والتواصل', 'Cues & Social')),
        ],
        selected: _tabIndex,
        onSelected: (int i) => setState(() => _tabIndex = i),
      ),
      panel: PoolPanel.wide,
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      currentDest: 'shop',
      child: Container(
        color: Colors.transparent,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : PoolTabBody(
                index: _tabIndex,
                pages: <Widget>[
                  _offersDesignTab(),
                  _undrawnTab('العملات والنقود', 'Coins & Cash'),
                  _undrawnTab('المكافآت المجانية', 'Free Rewards'),
                  _undrawnTab('الألعاب المصغّرة', 'Minigames'),
                  _undrawnTab('العصي والتواصل', 'Cues & Social'),
                ],
              ),
      ),
    );
  }

  /// The Shop body Muse drew: the featured offer in the wide carved panel and
  /// the two offer cards beside it. The layout is hers; the numbers are the
  /// store's own, so a card can only show a price the store can charge.
  Widget _offersDesignTab() {
    final double k = kitScale(PoolMetrics.of(context));
    final PoolStoreProduct deal =
        _dealUsed ? kPoolPassProduct : kPoolPassDealProduct;
    final PoolStoreProduct coins = kPoolCoinPacks.first;
    final PoolStoreProduct gems = kPoolCashPacks.first;
    String amount(PoolStoreProduct p) {
      final String label = PoolStoreService.instance.priceLabel(p);
      return label.startsWith('EGP ') ? label.substring(4) : label;
    }

    return PoolShopOffersView(
      k: k,
      featuredTitle: _tr(deal.titleAr, deal.titleAr, deal.titleEn),
      featuredWasPrice: _dealUsed ? null : amount(kPoolPassProduct),
      featuredPrice: amount(deal),
      countdown: _seasonCountdownText(),
      onBuyFeatured: () => _buyRealMoney(deal),
      coinsTitle: _tr('عرض العملات', 'عرض العملات', 'Coins offer'),
      coinsPrice: amount(coins),
      onBuyCoins: () => _buyRealMoney(coins),
      gemsTitle: _tr('عرض الجواهر', 'عرض الجواهر', 'Gems offer'),
      gemsPrice: amount(gems),
      onBuyGems: () => _buyRealMoney(gems),
    );
  }

  /// A tab Muse has not drawn yet: it exists and holds its place, and says so
  /// rather than showing content nobody designed.
  Widget _undrawnTab(String ar, String en) {
    final double k = kitScale(PoolMetrics.of(context));
    return PoolKitPanel(
      panel: PoolPanel.wide,
      k: k,
      child: Center(
        child: Text(
          _tr(
            'التاب ده لسه من غير محتوى',
            'هذا التبويب بلا محتوى بعد',
            'This tab has no content yet',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: kShopMuted,
            fontSize: math.max(13 * k, 9),
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  // ---- Tab 1: Special Offers -------------------------------------------

  Widget _offersTab(bool dark, Color ink) {
    final dealProduct =
        _dealUsed ? kPoolPassProduct : kPoolPassDealProduct;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        PoolSectionTitle(
          dark: dark,
          title: _tr('عروض لفترة محدودة', 'عروض لفترة محدودة', 'Limited Time Offers'),
        ),
        if (_seasonEnds != null) ...[
          const SizedBox(height: 6),
          Text(
            _tr(
              '⏰ العروض دي بتخلص مع نهاية الموسم بعد: ${_seasonCountdownText()}',
              '⏰ تنتهي هذه العروض مع نهاية الموسم بعد: ${_seasonCountdownText()}',
              '⏰ These offers end with the season in: ${_seasonCountdownText()}',
            ),
            style: TextStyle(
              color: KivooTheme.goldCoin,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
        const SizedBox(height: 10),
        _OfferCard(
          dark: dark,
          icon: '👑',
          title: _tr('عرض الـ KIVOO PASS', 'عرض KIVOO PASS', 'KIVOO PASS deal'),
          body: _dealUsed
              ? _tr(
                  'الـ KIVOO PASS بفلوس حقيقية — افتح جوايز حصرية منها عصاية Neon Nights.',
                  'الـ KIVOO PASS بأموال حقيقية — افتح جوائز حصرية منها عصا Neon Nights.',
                  'The KIVOO PASS, for real money — unlock exclusive rewards including the Neon Nights cue.',
                )
              : _tr(
                  'عرض أول شراء! الـ KIVOO PASS بنص التمن — افتح جوايز حصرية منها عصاية Neon Nights.',
                  'عرض الشراء الأول! الـ KIVOO PASS بنصف الثمن — افتح جوائز حصرية منها عصا Neon Nights.',
                  'First-purchase deal! The KIVOO PASS at half price — unlock exclusive rewards including the Neon Nights cue.',
                ),
          actionLabel:
              '${_tr('شوف الـ KIVOO PASS', 'شاهد KIVOO PASS', 'View KIVOO PASS')} • ${PoolStoreService.instance.priceLabel(dealProduct)}',
          onTap: () {
            SoundManager.playClick();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PoolPassScreen(
                  myUid: widget.myUid,
                  myName: widget.myName,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('متجر Elite', 'متجر Elite', 'Elite Shop'),
        ),
        const SizedBox(height: 10),
        _OfferCard(
          dark: dark,
          icon: '💎',
          title: _tr('انضم لـ Elite', 'انضم إلى Elite', 'Join the Elite'),
          body: _tr(
            'افتح كل الجوايز الحصرية! اكسب كاش أكتر مع دخول غير محدود لطاولات Elite Lounge!',
            'افتح كل الجوائز الحصرية! اكسب كاشًا أكثر مع دخول غير محدود إلى طاولات Elite Lounge!',
            'Unlock all the exclusive rewards! Earn more Gems with unlimited access to Elite Lounge Tables!',
          ),
          actionLabel: _eliteMember
              ? _tr('👑 إنت عضو Elite', '👑 أنت عضو Elite', '👑 You are Elite')
              : '${_tr('Go Elite!', 'Go Elite!', 'Go Elite!')} • ${PoolStoreService.instance.priceLabel(kPoolEliteProduct)}',
          onTap: _eliteMember
              ? null
              : () => _buyRealMoney(kPoolEliteProduct),
        ),
        const SizedBox(height: 12),
        _EliteItemTile(
          dark: dark,
          locked: !_eliteMember,
          icon: '📦',
          title: 'Cancun Pro Box',
          subtitle: _tr(
            'Victory Cue Piece x4 + لحد 450 كوين • مرة في اليوم',
            'قطعة عصا النصر x4 + حتى 450 عملة • مرة في اليوم',
            'Victory Cue Piece x4 + up to 450 coins • once a day',
          ),
          action: _cancunBuyable
              ? '25 💎'
              : _tr('بكرة', 'غدًا', 'Tomorrow'),
          onTap: !_eliteMember || !_cancunBuyable
              ? null
              : () async {
                  final r = await _elite.buyCancun();
                  _eliteResultBanner(
                    r,
                    _tr('استلمت صندوق Cancun Pro 🎉', 'استلمت صندوق Cancun Pro 🎉', 'Claimed the Cancun Pro Box 🎉'),
                  );
                  await _load();
                },
        ),
        const SizedBox(height: 10),
        _EliteItemTile(
          dark: dark,
          locked: !_eliteMember,
          icon: '💎',
          title: _tr('حزمة كاش', 'حزمة كاش', 'Bunch of Gems'),
          subtitle: _tr(
            '+500 كاش مرة في اليوم للأعضاء',
            '+500 كاش مرة في اليوم للأعضاء',
            '+500 cash once a day for members',
          ),
          action: _gemsClaimable
              ? _tr('استلم!', 'استلم!', 'Claim!')
              : _tr('بكرة', 'غدًا', 'Tomorrow'),
          onTap: !_eliteMember || !_gemsClaimable
              ? null
              : () async {
                  final r = await _elite.claimGems();
                  _eliteResultBanner(
                    r,
                    _tr('استلمت 500 💎', 'استلمت 500 💎', 'Claimed 500 💎'),
                  );
                  await _load();
                },
        ),
        const SizedBox(height: 10),
        _EliteItemTile(
          dark: dark,
          locked: !_eliteMember,
          icon: '⛄',
          title: 'Snowball Fight Sticker',
          subtitle: _tr(
            'ستيكر معركة التلج — للشات في الماتشات',
            'ملصق معركة الثلج — للدردشة في المباريات',
            'Snowball fight sticker — for match chat',
          ),
          action: '3,000 💎',
          onTap: !_eliteMember
              ? null
              : () async {
                  final r = await _elite.buySnowball();
                  _eliteResultBanner(
                    r,
                    _tr('اشتريت ستيكر Snowball Fight ⛄', 'اشتريت ملصق Snowball Fight ⛄', 'Bought the Snowball Fight Sticker ⛄'),
                  );
                  await _load();
                },
        ),
        const SizedBox(height: 10),
        _EliteItemTile(
          dark: dark,
          locked: !_eliteMember,
          icon: '🔐',
          title: 'The Locksmith',
          subtitle: _tr(
            'أفاتار The Locksmith — السعر تقديري من الفيديو',
            'أفاتار The Locksmith — السعر تقديري من الفيديو',
            'The Locksmith avatar — price estimated from the video',
          ),
          action: '2,000 💎',
          onTap: !_eliteMember
              ? null
              : () async {
                  final r = await _elite.buyLocksmith();
                  _eliteResultBanner(
                    r,
                    _tr('اشتريت أفاتار The Locksmith 🔐', 'اشتريت أفاتار The Locksmith 🔐', 'Bought The Locksmith avatar 🔐'),
                  );
                  await _load();
                },
        ),
        if (!_eliteMember) ...[
          const SizedBox(height: 10),
          Text(
            _tr(
              'مقفولة — دوس Go Elite عشان تفتحها!',
              'مقفولة — اضغط Go Elite لفتحها!',
              'Go Elite to Unlock!',
            ),
            style: TextStyle(
              color: KivooTheme.goldCoin,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ],
        if (_eliteMember && _cuePieces > 0) ...[
          const SizedBox(height: 10),
          Text(
            _tr(
              'معاك $_cuePieces Victory Cue Pieces متخزّنة',
              'لديك $_cuePieces من قطع عصا النصر مخزّنة',
              'You have $_cuePieces banked Victory Cue Pieces',
            ),
            style: TextStyle(color: KivooTheme.mutedFor(dark), fontSize: 12),
          ),
        ],
        const SizedBox(height: 16),
        Text(
          _tr(
            'العب في طاولات Lounge وElite عشان تكسب كاش أكتر! (طاولات Elite لسه في المرحلة 3)',
            'العب في طاولات Lounge وElite لكسب المزيد من الكاش! (طاولات Elite ما زالت في المرحلة 3)',
            'Play in Lounge and Elite Tables to get more Gems! (Elite tables are stage 3)',
          ),
          style: TextStyle(color: KivooTheme.mutedFor(dark), fontSize: 12),
        ),
      ],
    );
  }

  // ---- Tab 2: Coins & Cash ----------------------------------------------

  Widget _coinsCashTab(
    bool dark,
    List<(int cash, int coins)> coinBundles,
    Map<String, int> boxPrices,
  ) {
    final walletState = context.watch<WalletCubit>().state;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        PoolSectionTitle(
          dark: dark,
          title: _tr('كوينز بفلوس حقيقية', 'عملات بأموال حقيقية', 'Coins — real money'),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            for (final p in kPoolCoinPacks)
              _ShopTile(
                dark: dark,
                icon: '🪙',
                title: p.titleEn,
                subtitle: '+${p.vipPoints} VIP',
                action: PoolStoreService.instance.priceLabel(p),
                onTap: () => _buyRealMoney(p),
              ),
          ],
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('كاش بفلوس حقيقية', 'كاش بأموال حقيقية', 'Cash — real money'),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            for (final p in kPoolCashPacks)
              _ShopTile(
                dark: dark,
                icon: '💎',
                title: p.titleEn,
                subtitle: '+${p.vipPoints} VIP',
                action: PoolStoreService.instance.priceLabel(p),
                onTap: () => _buyRealMoney(p),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          _tr(
            'الأسعار دي فلوس حقيقية (جنيه). الشراء بيكمل بعد النشر لما المنتجات تتفعّل في المتجر — قبل كده الزرار هيقولك كده ومش هيخصم حاجة.',
            'هذه الأسعار أموال حقيقية (جنيه). يكتمل الشراء بعد النشر عند تفعيل المنتجات في المتجر — قبل ذلك سيخبرك الزر بذلك ولن يخصم شيئًا.',
            'These are real-money prices (EGP). Purchases complete after publishing, once the products are live in the store — before that the button tells you so and charges nothing.',
          ),
          style: TextStyle(color: KivooTheme.mutedFor(dark), fontSize: 12),
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('كوينز بالكاش', 'عملات بالكاش', 'Coins for cash'),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            for (final b in coinBundles)
              _ShopTile(
                dark: dark,
                icon: '🪙',
                title: '${b.$2} 🪙',
                action: '${b.$1} 💎',
                onTap: () => _buyCoins(b.$1, b.$2),
              ),
          ],
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('صناديق النصر', 'صناديق النصر', 'Victory Boxes'),
        ),
        const SizedBox(height: 10),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.9,
          children: [
            for (final def in kPoolBoxDefs)
              _ShopTile(
                dark: dark,
                icon: '📦',
                title: widget.currentLanguage == 'English'
                    ? def.nameEn
                    : def.nameAr,
                subtitle: _tr(
                  'يفتح بعد ${def.unlock.inHours} ساعة',
                  'يُفتح بعد ${def.unlock.inHours} ساعة',
                  'Opens in ${def.unlock.inHours}h',
                ),
                action: '${boxPrices[def.id] ?? 0} 🪙',
                onTap: () {
                  if (boxPrices.containsKey(def.id)) {
                    _buyBox(def, boxPrices[def.id]!);
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('صناديق مفاجأة', 'صناديق مفاجأة', 'Surprise Boxes'),
        ),
        const SizedBox(height: 10),
        for (final def in kPoolSurpriseBoxDefs) ...[
          _SurpriseBoxCard(
            dark: dark,
            def: def,
            cash: walletState.cash,
            language: widget.currentLanguage,
            onBuy: (count) => _buySurprise(def, count),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  // ---- Tab 3: Free Rewards ----------------------------------------------

  Widget _freeTab(bool dark, Color ink) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                _tr(
                  'جوايز مجانية كل يوم',
                  'جوائز مجانية كل يوم',
                  'Free rewards every day',
                ),
                style: TextStyle(
                  color: ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: KivooTheme.goldCoin.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.45),
                ),
              ),
              child: Text(
                _tr(
                  'التصفير بعد: ${_resetCountdownText()}',
                  'إعادة التعيين بعد: ${_resetCountdownText()}',
                  'Resets in: ${_resetCountdownText()}',
                ),
                style: const TextStyle(
                  color: KivooTheme.goldCoin,
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final def in kPoolFreeRewards) ...[
          _FreeRewardRow(
            dark: dark,
            title: def.id == 'video_box'
                ? '${PoolPassService.seasonName} Video Box'
                : (widget.currentLanguage == 'English' ? def.nameEn : def.nameAr),
            subtitle: def.boxId != null
                ? _tr(
                    'صندوق خشب يروح لمكان في الهَب — يفتح بعد ساعة',
                    'صندوق خشبي يذهب إلى مكان في الـ Hub — يُفتح بعد ساعة',
                    'A Wooden Box goes to a hub slot — opens in 1h',
                  )
                : '${def.coins} 🪙',
            claimed: _freeClaimed.contains(def.id),
            onClaim: () => _claimFree(def),
            claimLabel: _tr('استلم', 'استلم', 'Collect'),
            claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 8),
        Text(
          _tr(
            'كل جايزة تتاخد مرة واحدة بس لحد ما العدّاد يصفّر كل 24 ساعة.',
            'كل جائزة تُؤخذ مرة واحدة فقط حتى تنتهي فترة الـ 24 ساعة.',
            'Each reward can be claimed once until the 24h timer resets.',
          ),
          style: TextStyle(color: KivooTheme.mutedFor(dark), fontSize: 12),
        ),
      ],
    );
  }

  // ---- Tab 4: Minigames ---------------------------------------------------

  Widget _minigamesTab(bool dark, Color ink) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('🎡', style: TextStyle(fontSize: 30)),
              const SizedBox(height: 10),
              Text(
                _tr(
                  'الألعاب المصغّرة لسه متبنتش',
                  'الألعاب المصغّرة لم تُبنَ بعد',
                  'Minigames are not built yet',
                ),
                style: TextStyle(
                  color: ink,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _tr(
                  'Spin & Win وScratch & Win هييجوا في المرحلة 3 مع اللعب أونلاين. مفيش هنا لعبة وهمية — لما تتبني هتظهر هنا وتشتغل بجد.',
                  'ستأتي Spin & Win وScratch & Win في المرحلة 3 مع اللعب أونلاين. لا توجد لعبة وهمية هنا — عند بنائها ستظهر هنا وتعمل فعليًا.',
                  'Spin & Win and Scratch & Win arrive in stage 3, with online play. There is no fake game here — when they are built they will show up here and really work.',
                ),
                style: TextStyle(
                  color: KivooTheme.mutedFor(dark),
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- Tab 5: Cues & Social ----------------------------------------------

  Widget _cuesSocialTab(bool dark) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      children: [
        _OfferCard(
          dark: dark,
          icon: '🎱',
          title: _tr('العصيان', 'العصي', 'Cues'),
          body: _tr(
            'شوف كل العصيان — العادية والمنتصرة والمفاجأة — واشتري وجهّز اللي يعجبك.',
            'شاهد كل العصي — العادية والمنتصرة والمفاجأة — واشترِ وجهّز ما يعجبك.',
            'Browse every cue — Standard, Victory and Surprise — buy and equip the ones you like.',
          ),
          actionLabel: _tr('افتح العصيان', 'افتح العصي', 'Open Cues'),
          onTap: () {
            SoundManager.playClick();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PoolCuesHubScreen(
                  myUid: widget.myUid,
                  myName: widget.myName,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        _OfferCard(
          dark: dark,
          icon: '😼',
          title: _tr('السوشيال', 'السوشيال', 'Social'),
          body: _tr(
            'أفاتار وإطارات وحزم شات وستيكرات — اشتري وجهّز اللي يعبّر عنك.',
            'أفاتار وإطارات وحزم دردشة وملصقات — اشترِ وجهّز ما يعبّر عنك.',
            'Avatars, frames, chat packs and stickers — buy and equip what fits you.',
          ),
          actionLabel: _tr('افتح السوشيال', 'افتح السوشيال', 'Open Social'),
          onTap: () {
            SoundManager.playClick();
            Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => PoolSocialScreen(
                  myUid: widget.myUid,
                  myName: widget.myName,
                  currentLanguage: widget.currentLanguage,
                  isDarkMode: widget.isDarkMode,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 20),
        PoolSectionTitle(
          dark: dark,
          title: _tr('عصاية مميزة', 'عصا مميزة', 'Featured cue'),
        ),
        const SizedBox(height: 10),
        _ShopTile(
          dark: dark,
          icon: '🎱',
          title: widget.currentLanguage == 'English' ? 'Gold Rush' : 'ذهب',
          subtitle: _tr(
            'Force 80 • Aim 74 • Spin 68 • Time 72',
            'Force 80 • Aim 74 • Spin 68 • Time 72',
            'Force 80 • Aim 74 • Spin 68 • Time 72',
          ),
          action: '20,000 🪙',
          onTap: _buyFeaturedCue,
        ),
      ],
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.dark,
    required this.icon,
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onTap,
  });

  final bool dark;
  final String icon;
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.5),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(icon, style: const TextStyle(fontSize: 26)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: KivooTheme.ink(dark),
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              color: KivooTheme.mutedFor(dark),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                actionLabel,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EliteItemTile extends StatelessWidget {
  const _EliteItemTile({
    required this.dark,
    required this.locked,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.onTap,
  });

  final bool dark;
  final bool locked;
  final String icon;
  final String title;
  final String subtitle;
  final String action;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: locked ? 0.55 : 1.0,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: dark
              ? Colors.white.withValues(alpha: 0.05)
              : Colors.black.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(KivooTheme.rLg),
          border: Border.all(
            color: dark
                ? Colors.white.withValues(alpha: 0.10)
                : Colors.black.withValues(alpha: 0.08),
          ),
        ),
        child: Row(
          children: [
            Text(icon, style: const TextStyle(fontSize: 26)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            color: KivooTheme.ink(dark),
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      if (locked)
                        const Text('🔒', style: TextStyle(fontSize: 14)),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: locked
                    ? Colors.white.withValues(alpha: 0.08)
                    : KivooTheme.goldCoin,
                foregroundColor: locked
                    ? KivooTheme.mutedFor(dark)
                    : const Color(0xFF201600),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
              child: Text(locked ? '🔒 $action' : action),
            ),
          ],
        ),
      ),
    );
  }
}

class _SurpriseBoxCard extends StatelessWidget {
  const _SurpriseBoxCard({
    required this.dark,
    required this.def,
    required this.cash,
    required this.language,
    required this.onBuy,
  });

  final bool dark;
  final PoolSurpriseBoxDef def;
  final int cash;
  final String language;
  final ValueChanged<int> onBuy;

  @override
  Widget build(BuildContext context) {
    final tagline = language == 'English' ? def.taglineEn : def.taglineAr;
    final name = language == 'English' ? def.nameEn : def.nameAr;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🎁', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      tagline,
                      style: TextStyle(
                        color: KivooTheme.mutedFor(dark),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: cash < def.buy1Cash ? null : () => onBuy(1),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.goldCoin,
                    foregroundColor: const Color(0xFF201600),
                  ),
                  child: Text(
                    'BUY 1 • ${def.buy1Cash} 💎',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: cash < def.buy3Cash ? null : () => onBuy(3),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF8B5CF6),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(
                    'BUY 3 • ${def.buy3Cash} 💎',
                    style: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FreeRewardRow extends StatelessWidget {
  const _FreeRewardRow({
    required this.dark,
    required this.title,
    required this.subtitle,
    required this.claimed,
    required this.onClaim,
    required this.claimLabel,
    required this.claimedLabel,
  });

  final bool dark;
  final String title;
  final String subtitle;
  final bool claimed;
  final VoidCallback onClaim;
  final String claimLabel;
  final String claimedLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: dark
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.black.withValues(alpha: 0.08),
        ),
      ),
      child: Row(
        children: [
          const Text('🎁', style: TextStyle(fontSize: 24)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: KivooTheme.ink(dark),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: KivooTheme.mutedFor(dark),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton(
            onPressed: claimed ? null : onClaim,
            style: FilledButton.styleFrom(
              backgroundColor: claimed
                  ? Colors.white.withValues(alpha: 0.08)
                  : KivooTheme.goldCoin,
              foregroundColor: claimed
                  ? KivooTheme.mutedFor(dark)
                  : const Color(0xFF201600),
              textStyle: const TextStyle(fontWeight: FontWeight.w900),
            ),
            child: Text(claimed ? claimedLabel : claimLabel),
          ),
        ],
      ),
    );
  }
}

class _ShopTile extends StatelessWidget {
  const _ShopTile({
    required this.dark,
    required this.icon,
    required this.title,
    required this.action,
    required this.onTap,
    this.subtitle,
  });

  final bool dark;
  final String icon;
  final String title;
  final String action;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(icon, style: const TextStyle(fontSize: 22)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: KivooTheme.mutedFor(dark),
                    fontSize: 11,
                  ),
                ),
              ],
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  action,
                  style: const TextStyle(
                    color: KivooTheme.goldCoin,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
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
