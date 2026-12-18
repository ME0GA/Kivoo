import 'dart:async';
import '../widgets/offline_overlay.dart';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_cue_art.dart';
import 'pool_cues.dart';
import 'pool_landscape.dart';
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
    this.debugSeeded = false,
    this.debugTab = 0,
    this.debugElite = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final int debugTab;
  final bool debugElite;

  @override
  State<PoolShopScreen> createState() => _PoolShopScreenState();
}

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
    if (widget.debugSeeded) {
      _loading = false;
      _tabIndex = widget.debugTab;
      _eliteMember = widget.debugElite;
      _vipLevel = 3;
      _vipPoints = 1240;
      _freeResetEnds = DateTime.now().add(const Duration(hours: 7, minutes: 24));
      _seasonEnds = DateTime.now().add(const Duration(days: 12, hours: 5));
      _gemsClaimable = true;
      _cancunBuyable = true;
      return;
    }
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
    if (coinsNeedNet(context)) return;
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
    if (coinsNeedNet(context)) return;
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
    if (coinsNeedNet(context)) return;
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
    if (coinsNeedNet(context)) return;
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

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  static const _coinBundles = <(int cash, int coins)>[
    (10, 2000),
    (25, 6000),
    (50, 15000),
    (100, 35000),
  ];
  static const _boxPrices = <String, int>{
    'wooden': 1000,
    'silver': 3000,
    'gold': 8000,
    'kivoo': 20000,
  };

  String _fmt(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  Widget _panel({required Widget child, EdgeInsets? padding, Color? border}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: border ?? Colors.white.withValues(alpha: 0.14),
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final walletState = context.watch<WalletCubit>().state;
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 30),
                  child: Column(
                    children: <Widget>[
                      _topBar(walletState.coins, walletState.cash),
                      const SizedBox(height: 18),
                      _tabsRow(),
                      const SizedBox(height: 18),
                      Expanded(
                        child: _loading ? _skeleton() : _tabBody(),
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

  Widget _topBar(int coins, int cash) {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).pop(),
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'SHOP',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
                height: 1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _tr('متجر Kivoo', 'متجر Kivoo', 'Kivoo Boutique'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _gold.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.workspace_premium_rounded,
                  color: _gold, size: 20),
              const SizedBox(width: 7),
              Text(
                'VIP $_vipLevel • ${_fmt(_vipPoints)}',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        _currencyPill('assets/hub/pill_coins.png', coins),
        const SizedBox(width: 12),
        _currencyPill('assets/hub/pill_cash.png', cash),
      ],
    );
  }

  Widget _currencyPill(String emblem, int value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF140D22).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Image.asset(emblem, width: 24, height: 24),
          const SizedBox(width: 8),
          Text(
            _fmt(value),
            style: const TextStyle(
              color: _softWhite,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabsRow() {
    final labels = <String>[
      _tr('العروض الخاصة', 'العروض الخاصة', 'Special Offers'),
      _tr('العملات والنقود', 'العملات والنقود', 'Coins & Cash'),
      _tr('المكافآت المجانية', 'المكافآت المجانية', 'Free Rewards'),
      _tr('الألعاب المصغّرة', 'الألعاب المصغّرة', 'Minigames'),
      _tr('العصي والتواصل', 'العصي والتواصل', 'Cues & Social'),
    ];
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xFF140D22).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        children: <Widget>[
          for (var i = 0; i < labels.length; i++)
            Expanded(child: _tabButton(i, labels[i])),
        ],
      ),
    );
  }

  Widget _tabButton(int index, String label) {
    final selected = _tabIndex == index;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          SoundManager.playClick();
          setState(() => _tabIndex = index);
        },
        child: selected
            ? ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(10),
                      border:
                          Border.all(color: _gold.withValues(alpha: 0.85)),
                    ),
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(vertical: 13),
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.65),
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
      ),
    );
  }

  Widget _tabBody() {
    switch (_tabIndex) {
      case 1:
        return _coinsCashTab();
      case 2:
        return _freeTab();
      case 3:
        return _minigamesTab();
      case 4:
        return _cuesSocialTab();
      default:
        return _offersTab();
    }
  }

  Widget _sectionTitle(String title, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 6),
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: _softWhite,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Container(
              height: 1,
              color: _gold.withValues(alpha: 0.35),
            ),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 16),
            Text(
              trailing,
              style: const TextStyle(
                color: _gold,
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _goldButton(String label, VoidCallback? onTap) {
    return FilledButton(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        backgroundColor: _gold,
        foregroundColor: const Color(0xFF201600),
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
        disabledForegroundColor: _softWhite.withValues(alpha: 0.45),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 15.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _priceChip(String emblem, String amount) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Image.asset(emblem, width: 21, height: 21),
        const SizedBox(width: 6),
        Text(
          amount,
          style: const TextStyle(
            color: _gold,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  // ---- Special Offers ----

  Widget _offersTab() {
    final dealProduct = _dealUsed ? kPoolPassProduct : kPoolPassDealProduct;
    return ListView(
      children: <Widget>[
        _sectionTitle(
          _tr('عروض لفترة محدودة', 'عروض لفترة محدودة', 'Limited Time Offers'),
          trailing: _seasonEnds == null
              ? null
              : _tr(
                  'بتخلص مع الموسم بعد ${_seasonCountdownText()}',
                  'تنتهي مع الموسم بعد ${_seasonCountdownText()}',
                  'Ends with the season in ${_seasonCountdownText()}',
                ),
        ),
        IntrinsicHeight(
          child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 3,
              child: _panel(
                border: _gold.withValues(alpha: 0.55),
                padding: const EdgeInsets.all(28),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _gold.withValues(alpha: 0.12),
                        border: Border.all(
                            color: _gold.withValues(alpha: 0.6), width: 1.5),
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: _gold,
                        size: 54,
                      ),
                    ),
                    const SizedBox(width: 26),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            _tr('عرض الـ KIVOO PASS', 'عرض KIVOO PASS',
                                'KIVOO PASS deal'),
                            style: const TextStyle(
                              color: _softWhite,
                              fontSize: 27,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _dealUsed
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
                            style: TextStyle(
                              color: _softWhite.withValues(alpha: 0.72),
                              fontSize: 16,
                              height: 1.5,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: <Widget>[
                              if (!_dealUsed) ...<Widget>[
                                Text(
                                  PoolStoreService.instance
                                      .priceLabel(kPoolPassProduct),
                                  style: TextStyle(
                                    color: _softWhite.withValues(alpha: 0.45),
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    decoration: TextDecoration.lineThrough,
                                  ),
                                ),
                                const SizedBox(width: 12),
                              ],
                              _goldButton(
                                '${_tr('شوف الـ KIVOO PASS', 'شاهد KIVOO PASS', 'View KIVOO PASS')} • '
                                '${PoolStoreService.instance.priceLabel(dealProduct)}',
                                () {
                                  SoundManager.playClick();
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => PoolPassScreen(
                                        myUid: widget.myUid,
                                        myName: widget.myName,
                                        currentLanguage:
                                            widget.currentLanguage,
                                        isDarkMode: widget.isDarkMode,
                                      ),
                                    ),
                                  );
                                },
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
            const SizedBox(width: 18),
            Expanded(
              flex: 2,
              child: _eliteBanner(),
            ),
          ],
          ),
        ),
        const SizedBox(height: 24),
        _sectionTitle(
          _tr('متجر Elite', 'متجر Elite', 'Elite Shop'),
          trailing: _eliteMember
              ? null
              : _tr('مقفولة — دوس Go Elite عشان تفتحها!',
                  'مقفولة — اضغط Go Elite لفتحها!', 'Go Elite to Unlock!'),
        ),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 1.28,
          children: <Widget>[
            _eliteItem(
              asset: 'assets/hub/box_crate.png',
              title: 'Cancun Pro Box',
              subtitle: _tr(
                'Victory Cue Piece x4 + لحد 450 كوين • مرة في اليوم',
                'قطعة عصا النصر x4 + حتى 450 عملة • مرة في اليوم',
                'Victory Cue Piece x4 + up to 450 coins • once a day',
              ),
              action: _cancunBuyable
                  ? _priceChip('assets/hub/pill_cash.png', '25')
                  : _tomorrowChip(),
              onTap: !_eliteMember || !_cancunBuyable
                  ? null
                  : () async {
                      final r = await _elite.buyCancun();
                      _eliteResultBanner(
                        r,
                        _tr('استلمت صندوق Cancun Pro 🎉',
                            'استلمت صندوق Cancun Pro 🎉',
                            'Claimed the Cancun Pro Box 🎉'),
                      );
                      await _load();
                    },
            ),
            _eliteItem(
              asset: 'assets/shop/offer_gems.png',
              title: _tr('حزمة كاش', 'حزمة كاش', 'Bunch of Gems'),
              subtitle: _tr(
                '+500 كاش مرة في اليوم للأعضاء',
                '+500 كاش مرة في اليوم للأعضاء',
                '+500 cash once a day for members',
              ),
              action: _gemsClaimable
                  ? Text(
                      _tr('استلم!', 'استلم!', 'Claim!'),
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    )
                  : _tomorrowChip(),
              onTap: !_eliteMember || !_gemsClaimable
                  ? null
                  : () async {
                      final r = await _elite.claimGems();
                      _eliteResultBanner(
                        r,
                        _tr('استلمت 500 💎', 'استلمت 500 💎',
                            'Claimed 500 💎'),
                      );
                      await _load();
                    },
            ),
            _eliteItem(
              asset: 'assets/pool/chat_taunt.png',
              title: 'Snowball Fight Sticker',
              subtitle: _tr(
                'ستيكر معركة التلج — للشات في الماتشات',
                'ملصق معركة الثلج — للدردشة في المباريات',
                'Snowball fight sticker — for match chat',
              ),
              action: _priceChip('assets/hub/pill_cash.png', '3,000'),
              onTap: !_eliteMember
                  ? null
                  : () async {
                      final r = await _elite.buySnowball();
                      _eliteResultBanner(
                        r,
                        _tr('اشتريت ستيكر Snowball Fight ⛄',
                            'اشتريت ملصق Snowball Fight ⛄',
                            'Bought the Snowball Fight Sticker ⛄'),
                      );
                      await _load();
                    },
            ),
            _eliteItem(
              asset: 'assets/pool/avatar_lion.png',
              title: 'The Locksmith',
              subtitle: _tr(
                'أفاتار The Locksmith',
                'أفاتار The Locksmith',
                'The Locksmith avatar',
              ),
              action: _priceChip('assets/hub/pill_cash.png', '2,000'),
              onTap: !_eliteMember
                  ? null
                  : () async {
                      final r = await _elite.buyLocksmith();
                      _eliteResultBanner(
                        r,
                        _tr('اشتريت أفاتار The Locksmith 🔐',
                            'اشتريت أفاتار The Locksmith 🔐',
                            'Bought The Locksmith avatar 🔐'),
                      );
                      await _load();
                    },
            ),
          ],
        ),
        if (_eliteMember && _cuePieces > 0) ...<Widget>[
          const SizedBox(height: 16),
          Text(
            _tr(
              'معاك $_cuePieces Victory Cue Pieces متخزّنة',
              'لديك $_cuePieces من قطع عصا النصر مخزّنة',
              'You have $_cuePieces banked Victory Cue Pieces',
            ),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.65),
              fontSize: 14,
            ),
          ),
        ],
        const SizedBox(height: 14),
        Text(
          _tr(
            'العب في طاولات Lounge وElite عشان تكسب كاش أكتر! (طاولات Elite لسه في المرحلة 3)',
            'العب في طاولات Lounge وElite لكسب المزيد من الكاش! (طاولات Elite ما زالت في المرحلة 3)',
            'Play in Lounge and Elite Tables to get more Gems! (Elite tables are stage 3)',
          ),
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.55),
            fontSize: 13.5,
          ),
        ),
      ],
    );
  }

  Widget _tomorrowChip() {
    return Text(
      _tr('بكرة', 'غدًا', 'Tomorrow'),
      style: TextStyle(
        color: _softWhite.withValues(alpha: 0.55),
        fontSize: 15,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  Widget _eliteBanner() {
    return _panel(
      border: _violet.withValues(alpha: 0.65),
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Row(
            children: <Widget>[
              Image.asset('assets/shop/offer_gems.png', width: 44, height: 44),
              const SizedBox(width: 12),
              Text(
                _eliteMember
                    ? _tr('إنت عضو Elite', 'أنت عضو Elite', 'You are Elite')
                    : _tr('انضم لـ Elite', 'انضم إلى Elite', 'Join the Elite'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (_eliteMember) ...<Widget>[
                const SizedBox(width: 10),
                const Icon(Icons.check_circle_rounded,
                    color: _gold, size: 24),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _tr(
              'افتح كل الجوايز الحصرية! اكسب كاش أكتر مع دخول غير محدود لطاولات Elite Lounge!',
              'افتح كل الجوائز الحصرية! اكسب كاشًا أكثر مع دخول غير محدود إلى طاولات Elite Lounge!',
              'Unlock all the exclusive rewards! Earn more Gems with unlimited access to Elite Lounge Tables!',
            ),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.72),
              fontSize: 15.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          if (!_eliteMember)
            _goldButton(
              'Go Elite! • ${PoolStoreService.instance.priceLabel(kPoolEliteProduct)}',
              () => _buyRealMoney(kPoolEliteProduct),
            ),
        ],
      ),
    );
  }

  Widget _eliteItem({
    required String asset,
    required String title,
    required String subtitle,
    required Widget action,
    required VoidCallback? onTap,
  }) {
    final locked = !_eliteMember;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Opacity(
          opacity: locked ? 0.62 : 1,
          child: _panel(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Image.asset(asset, width: 84, height: 84),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 9, vertical: 3),
                      decoration: BoxDecoration(
                        color: _violet.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                            color: _violet.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (locked) ...<Widget>[
                            const Icon(Icons.lock_rounded,
                                color: _violet, size: 13),
                            const SizedBox(width: 4),
                          ],
                          const Text(
                            'ELITE',
                            style: TextStyle(
                              color: _violet,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Text(
                    subtitle,
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.65),
                      fontSize: 13.5,
                      height: 1.45,
                    ),
                  ),
                ),
                action,
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---- Coins & Cash ----

  Widget _coinsCashTab() {
    final walletState = context.watch<WalletCubit>().state;
    return ListView(
      children: <Widget>[
        _sectionTitle(
            _tr('كوينز بفلوس حقيقية', 'عملات بأموال حقيقية', 'Coins — real money')),
        _packGrid(kPoolCoinPacks, 'assets/hub/pill_coins.png'),
        const SizedBox(height: 22),
        _sectionTitle(
            _tr('كاش بفلوس حقيقية', 'كاش بأموال حقيقية', 'Cash — real money')),
        _packGrid(kPoolCashPacks, 'assets/hub/pill_cash.png'),
        const SizedBox(height: 14),
        Text(
          _tr(
            'الأسعار دي فلوس حقيقية (جنيه). الشراء بيكمل بعد النشر لما المنتجات تتفعّل في المتجر — قبل كده الزرار هيقولك كده ومش هيخصم حاجة.',
            'هذه الأسعار أموال حقيقية (جنيه). يكتمل الشراء بعد النشر عند تفعيل المنتجات في المتجر — قبل ذلك سيخبرك الزر بذلك ولن يخصم شيئًا.',
            'These are real-money prices (EGP). Purchases complete after publishing, once the products are live in the store — before that the button tells you so and charges nothing.',
          ),
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.55),
            fontSize: 13.5,
          ),
        ),
        const SizedBox(height: 22),
        _sectionTitle(_tr('كوينز بالكاش', 'عملات بالكاش', 'Coins for cash')),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 1.75,
          children: <Widget>[
            for (final b in _coinBundles)
              _simpleTile(
                emblem: 'assets/hub/pill_coins.png',
                title: _fmt(b.$2),
                action: _priceChip('assets/hub/pill_cash.png', '${b.$1}'),
                onTap: () => _buyCoins(b.$1, b.$2),
              ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionTitle(_tr('صناديق النصر', 'صناديق النصر', 'Victory Boxes')),
        GridView.count(
          crossAxisCount: 4,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 16,
          crossAxisSpacing: 16,
          childAspectRatio: 1.75,
          children: <Widget>[
            for (final def in kPoolBoxDefs)
              _simpleTile(
                icon: Icons.inventory_2_rounded,
                title: widget.currentLanguage == 'English'
                    ? def.nameEn
                    : def.nameAr,
                subtitle: _tr(
                  'يفتح بعد ${def.unlock.inHours} ساعة',
                  'يُفتح بعد ${def.unlock.inHours} ساعة',
                  'Opens in ${def.unlock.inHours}h',
                ),
                action: _priceChip(
                    'assets/hub/pill_coins.png', _fmt(_boxPrices[def.id] ?? 0)),
                onTap: () {
                  if (_boxPrices.containsKey(def.id)) {
                    _buyBox(def, _boxPrices[def.id]!);
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 22),
        _sectionTitle(
            _tr('صناديق مفاجأة', 'صناديق مفاجأة', 'Surprise Boxes')),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (var i = 0; i < kPoolSurpriseBoxDefs.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(width: 16),
              Expanded(
                child: _surpriseCard(kPoolSurpriseBoxDefs[i], walletState.cash),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _packGrid(List<PoolStoreProduct> packs, String emblem) {
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 16,
      crossAxisSpacing: 16,
      childAspectRatio: 2.35,
      children: <Widget>[
        for (final p in packs)
          _simpleTile(
            emblem: emblem,
            title: widget.currentLanguage == 'English' ? p.titleEn : p.titleAr,
            subtitle: '+${_fmt(p.vipPoints)} VIP',
            action: Text(
              PoolStoreService.instance.priceLabel(p),
              style: const TextStyle(
                color: _gold,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
            onTap: () => _buyRealMoney(p),
          ),
      ],
    );
  }

  Widget _simpleTile({
    String? emblem,
    IconData? icon,
    required String title,
    String? subtitle,
    required Widget action,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Row(
            children: <Widget>[
              if (emblem != null)
                Image.asset(emblem, width: 46, height: 46)
              else
                Icon(icon, color: _violet, size: 42),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.6),
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              action,
            ],
          ),
        ),
      ),
    );
  }

  Widget _surpriseCard(PoolSurpriseBoxDef def, int cash) {
    final name = widget.currentLanguage == 'English' ? def.nameEn : def.nameAr;
    final tagline =
        widget.currentLanguage == 'English' ? def.taglineEn : def.taglineAr;
    return _panel(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Image.asset('assets/hub/box_crate.png', width: 48, height: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      tagline,
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.65),
                        fontSize: 13.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: <Widget>[
              Expanded(
                child: _goldButton(
                  'BUY 1 • ${def.buy1Cash}',
                  cash < def.buy1Cash ? null : () => _buySurprise(def, 1),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed:
                      cash < def.buy3Cash ? null : () => _buySurprise(def, 3),
                  style: FilledButton.styleFrom(
                    backgroundColor: _violet,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor:
                        Colors.white.withValues(alpha: 0.08),
                    disabledForegroundColor: _softWhite.withValues(alpha: 0.45),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'BUY 3 • ${def.buy3Cash}',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- Free Rewards ----

  Widget _freeTab() {
    return Column(
      children: <Widget>[
        _sectionTitle(
          _tr('جوايز مجانية كل يوم', 'جوائز مجانية كل يوم',
              'Free rewards every day'),
          trailing: _tr(
            'التصفير بعد: ${_resetCountdownText()}',
            'إعادة التعيين بعد: ${_resetCountdownText()}',
            'Resets in: ${_resetCountdownText()}',
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < kPoolFreeRewards.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: _freeCard(kPoolFreeRewards[i])),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          _tr(
            'كل جايزة تتاخد مرة واحدة بس لحد ما العدّاد يصفّر كل 24 ساعة.',
            'كل جائزة تُؤخذ مرة واحدة فقط حتى تنتهي فترة الـ 24 ساعة.',
            'Each reward can be claimed once until the 24h timer resets.',
          ),
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.55),
            fontSize: 13.5,
          ),
        ),
      ],
    );
  }

  Widget _freeCard(PoolFreeRewardDef def) {
    final claimed = _freeClaimed.contains(def.id);
    final title = def.id == 'video_box'
        ? '${PoolPassService.seasonName} Video Box'
        : (widget.currentLanguage == 'English' ? def.nameEn : def.nameAr);
    return Opacity(
      opacity: claimed ? 0.62 : 1,
      child: _panel(
        border: claimed ? null : _gold.withValues(alpha: 0.45),
        padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
        child: Column(
          children: <Widget>[
            if (def.boxId != null)
              Image.asset('assets/hub/box_crate.png', width: 96, height: 96)
            else
              Image.asset('assets/hub/pill_coins.png', width: 78, height: 78),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _softWhite,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              def.boxId != null
                  ? _tr(
                      'صندوق خشب يروح لمكان في الهَب — يفتح بعد ساعة',
                      'صندوق خشبي يذهب إلى مكان في الـ Hub — يُفتح بعد ساعة',
                      'A Wooden Box goes to a hub slot — opens in 1h',
                    )
                  : '${_fmt(def.coins)} ${_tr('كوين', 'عملة', 'coins')}',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 14,
                height: 1.45,
              ),
            ),
            const Spacer(),
            SizedBox(
              width: double.infinity,
              child: claimed
                  ? Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: Colors.white.withValues(alpha: 0.16)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const Icon(Icons.check_rounded,
                              color: _gold, size: 19),
                          const SizedBox(width: 7),
                          Text(
                            _tr('استلمتها', 'استلمتها', 'Claimed'),
                            style: TextStyle(
                              color: _softWhite.withValues(alpha: 0.75),
                              fontSize: 15.5,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    )
                  : _goldButton(
                      _tr('استلم', 'استلم', 'Collect'),
                      () => _claimFree(def),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---- Minigames ----

  Widget _minigamesTab() {
    return Center(
      child: SizedBox(
        width: 760,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(48, 42, 48, 42),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset('assets/hub/live_bonus.png', width: 96, height: 96),
              const SizedBox(height: 22),
              Text(
                _tr(
                  'الألعاب المصغّرة لسه متبنتش',
                  'الألعاب المصغّرة لم تُبنَ بعد',
                  'Minigames are not built yet',
                ),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                _tr(
                  'Spin & Win وScratch & Win هييجوا في المرحلة 3 مع اللعب أونلاين. مفيش هنا لعبة وهمية — لما تتبني هتظهر هنا وتشتغل بجد.',
                  'ستأتي Spin & Win وScratch & Win في المرحلة 3 مع اللعب أونلاين. لا توجد لعبة وهمية هنا — عند بنائها ستظهر هنا وتعمل فعليًا.',
                  'Spin & Win and Scratch & Win arrive in stage 3, with online play. There is no fake game here — when they are built they will show up here and really work.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.72),
                  fontSize: 16,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 24),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _gold.withValues(alpha: 0.6)),
                ),
                child: Text(
                  _tr('قريباً', 'قريباً', 'COMING SOON'),
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- Cues & Social ----

  Widget _cuesSocialTab() {
    final cue = poolCueById('gold_rush');
    return ListView(
      children: <Widget>[
        _sectionTitle(_tr('عصاية مميزة', 'عصا مميزة', 'Featured cue')),
        _panel(
          border: _gold.withValues(alpha: 0.5),
          padding: const EdgeInsets.fromLTRB(30, 24, 30, 24),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 520,
                height: 150,
                child: PoolCueSprite(cue: cue, scale: 1.25, angle: -0.12),
              ),
              const SizedBox(width: 30),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.currentLanguage == 'English'
                          ? cue.name
                          : cue.nameAr,
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 28,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        _cueStat(_tr('القوة', 'القوة', 'Force'), cue.force),
                        _cueStat(_tr('التصويب', 'التصويب', 'Aim'), cue.aim),
                        _cueStat(_tr('الدوران', 'الدوران', 'Spin'), cue.spin),
                        _cueStat(_tr('الوقت', 'الوقت', 'Time'), cue.time),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                children: <Widget>[
                  _priceChip('assets/hub/pill_coins.png', '20,000'),
                  const SizedBox(height: 14),
                  _goldButton(
                    _tr('اشتري وجهّز', 'اشترِ وجهّز', 'Buy & Equip'),
                    _buyFeaturedCue,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        IntrinsicHeight(
          child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: _openCard(
                icon: Icons.sports_bar_rounded,
                title: _tr('العصيان', 'العصي', 'Cues'),
                body: _tr(
                  'شوف كل العصيان — العادية والمنتصرة والمفاجأة — واشتري وجهّز اللي يعجبك.',
                  'شاهد كل العصي — العادية والمنتصرة والمفاجأة — واشترِ وجهّز ما يعجبك.',
                  'Browse every cue — Standard, Victory and Surprise — buy and equip the ones you like.',
                ),
                action: _tr('افتح العصيان', 'افتح العصي', 'Open Cues'),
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
            ),
            const SizedBox(width: 18),
            Expanded(
              child: _openCard(
                icon: Icons.face_rounded,
                title: _tr('السوشيال', 'السوشيال', 'Social'),
                body: _tr(
                  'أفاتار وإطارات وحزم شات وستيكرات — اشتري وجهّز اللي يعبّر عنك.',
                  'أفاتار وإطارات وحزم دردشة وملصقات — اشترِ وجهّز ما يعبّر عنك.',
                  'Avatars, frames, chat packs and stickers — buy and equip what fits you.',
                ),
                action: _tr('افتح السوشيال', 'افتح السوشيال', 'Open Social'),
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
            ),
          ],
          ),
        ),
      ],
    );
  }

  Widget _cueStat(String label, int value) {
    return Padding(
      padding: const EdgeInsets.only(left: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '$value',
            style: const TextStyle(
              color: _gold,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _openCard({
    required IconData icon,
    required String title,
    required String body,
    required String action,
    required VoidCallback onTap,
  }) {
    return _panel(
      padding: const EdgeInsets.all(26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, color: _violet, size: 40),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              color: _softWhite,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.7),
              fontSize: 15.5,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 20),
          _goldButton(action, onTap),
        ],
      ),
    );
  }

  Widget _skeleton() {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Column(
      children: <Widget>[
        _panel(
          padding: const EdgeInsets.all(28),
          child: Row(
            children: <Widget>[
              bar(104, 104),
              const SizedBox(width: 26),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  bar(340, 28),
                  const SizedBox(height: 14),
                  bar(560, 18),
                  const SizedBox(height: 10),
                  bar(460, 18),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Expanded(
          child: GridView.count(
            crossAxisCount: 4,
            mainAxisSpacing: 16,
            crossAxisSpacing: 16,
            childAspectRatio: 1.28,
            physics: const NeverScrollableScrollPhysics(),
            children: <Widget>[
              for (var i = 0; i < 8; i++)
                _panel(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      bar(40, 40),
                      const SizedBox(height: 18),
                      bar(180, 22),
                      const SizedBox(height: 12),
                      bar(240, 16),
                      const Spacer(),
                      bar(90, 20),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
