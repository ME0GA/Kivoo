import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_pass.dart';
import 'pool_progress.dart';
import 'pool_store.dart';
import 'pool_widgets.dart';

/// The Pool Pass screen: the season ("Neon Nights"), its two tracks
/// (free on top, premium below), per-level rewards and claims, the
/// premium promo, and the season countdown.
///
/// Season theme is ORIGINAL Kivoo ("Neon Nights") — never a copied
/// season name from another game.
class PoolPassScreen extends StatefulWidget {
  const PoolPassScreen({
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
  State<PoolPassScreen> createState() => _PoolPassScreenState();
}

class _PoolPassScreenState extends State<PoolPassScreen> {
  final _pass = PoolPassService();
  int _points = 0;
  bool _premium = false;
  Set<int> _freeClaimed = <int>{};
  Set<int> _premiumClaimed = <int>{};
  DateTime? _endsAt;
  bool _dealUsed = false;
  bool _pastOffer = false;
  int _pastOfferLevel = 0;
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
  }

  Future<void> _load() async {
    final ends = await _pass.ensureSeasonStarted();
    final points = await _pass.points();
    final premium = await _pass.hasPremium();
    final freeClaimed = await _pass.freeClaimed();
    final premiumClaimed = await _pass.premiumClaimed();
    final dealUsed = await PoolStoreService.instance.hasUsedPassDeal();
    final pastOffer = await _pass.pastOfferAvailable();
    final pastOfferLevel = await _pass.pastOfferLevel();
    if (!mounted) return;
    setState(() {
      _endsAt = ends;
      _points = points;
      _premium = premium;
      _freeClaimed = freeClaimed;
      _premiumClaimed = premiumClaimed;
      _dealUsed = dealUsed;
      _pastOffer = pastOffer;
      _pastOfferLevel = pastOfferLevel;
      _loading = false;
    });
  }

  Future<void> _claim(int level, bool premium) async {
    SoundManager.playClick();
    final reward = await _pass.claim(level: level, premium: premium);
    if (reward == null) return;
    final summary = await PoolProgress.grantReward(passReward: reward);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr('استلمت: $summary', 'استلمت: $summary', 'Claimed: $summary'),
      type: AppBannerType.success,
    );
    await _load();
  }

  /// Premium is REAL MONEY only (the old 200-cash buy path was
  /// removed): first purchase ever uses the deal (EGP 124.99), later
  /// purchases the full pass (EGP 249.99). The store grants premium
  /// itself on a completed purchase; before publishing it reports
  /// unavailable and nothing is granted. Existing premium owners keep
  /// their flag untouched — this button only shows when !_premium.
  Future<void> _buyPremium() async {
    SoundManager.playClick();
    final product = _dealUsed ? kPoolPassProduct : kPoolPassDealProduct;
    final result = await PoolStoreService.instance.buy(product);
    if (!mounted) return;
    switch (result.outcome) {
      case PoolStoreOutcome.granted:
        AppBanner.show(
          context,
          _tr(
            'مبروك! بقى معاك Pool Pass 🎉',
            'مبروك! أصبح لديك Pool Pass 🎉',
            'Congrats! You now have the Pool Pass 🎉',
          ),
          type: AppBannerType.success,
        );
        await _load();
      case PoolStoreOutcome.storeUnavailable:
        AppBanner.show(
          context,
          result.message.isEmpty
              ? 'Available after publishing — the store is not active yet'
              : result.message,
          type: AppBannerType.info,
        );
      case PoolStoreOutcome.cancelled:
      case PoolStoreOutcome.error:
        AppBanner.show(
          context,
          result.message.isEmpty ? 'Purchase failed' : result.message,
          type: AppBannerType.error,
        );
    }
  }

  /// Past-season premium rewards, also real money (EGP 249.99).
  /// The store marks the offer bought; the rewards granted are the
  /// premium rewards of the levels reached last season.
  Future<void> _buyPastSeason() async {
    SoundManager.playClick();
    final result =
        await PoolStoreService.instance.buy(kPoolPastSeasonProduct);
    if (!mounted) return;
    switch (result.outcome) {
      case PoolStoreOutcome.granted:
        final rewards =
            await _pass.buyPastSeasonRewards(_pastOfferLevel);
        for (final r in rewards) {
          await PoolProgress.grantReward(passReward: r);
        }
        if (!mounted) return;
        AppBanner.show(
          context,
          _tr(
            'استلمت جوايز الموسم اللي فات 🎉',
            'استلمت جوائز الموسم الماضي 🎉',
            'Claimed last season\'s rewards 🎉',
          ),
          type: AppBannerType.success,
        );
        await _load();
      case PoolStoreOutcome.storeUnavailable:
        AppBanner.show(
          context,
          result.message.isEmpty
              ? 'Available after publishing — the store is not active yet'
              : result.message,
          type: AppBannerType.info,
        );
      case PoolStoreOutcome.cancelled:
      case PoolStoreOutcome.error:
        AppBanner.show(
          context,
          result.message.isEmpty ? 'Purchase failed' : result.message,
          type: AppBannerType.error,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolPassService.levelForPoints(_points);
    final into = PoolPassService.pointsIntoLevel(_points);
    final remaining = _endsAt == null
        ? Duration.zero
        : _endsAt!.difference(DateTime.now());

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _tr('Pool Pass', 'Pool Pass', 'Pool Pass'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  // ---- Season header ----
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                      borderRadius: BorderRadius.circular(KivooTheme.rXl),
                      boxShadow: KivooTheme.glow(
                        const Color(0xFF8B5CF6),
                        alpha: 0.35,
                        blur: 20,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _tr(
                                  'ليالي النيون',
                                  'ليالي النيون',
                                  'Neon Nights',
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.22),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                _tr(
                                  'الموسم ينتهي خلال ${poolCountdownText(remaining)}',
                                  'الموسم ينتهي خلال ${poolCountdownText(remaining)}',
                                  'Season ends in ${poolCountdownText(remaining)}',
                                ),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            'اجمع Pool Points من المهام اليومية والفوز في الماتشات عشان تفتح جوايز',
                            'اجمع نقاط البول من المهام اليومية والفوز بالمباريات لفتح الجوائز',
                            'Earn Pool Points from Daily Missions and match wins to unlock rewards',
                          ),
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              _tr('المستوى $level', 'المستوى $level', 'Level $level'),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              '$into / ${PoolPassService.pointsPerLevel} ⭐',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: into / PoolPassService.pointsPerLevel,
                            minHeight: 8,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.25),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFFACC15),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Premium promo (real money, not cash) ----
                  if (!_premium)
                    _PromoCard(
                      dark: dark,
                      cash: 0,
                      onBuy: _buyPremium,
                      title: _dealUsed
                          ? _tr(
                              'خد الـ Pool Pass',
                              'احصل على Pool Pass',
                              'Get the Pool Pass',
                            )
                          : _tr(
                              'خد الـ Pool Pass — عرض أول شراء!',
                              'احصل على Pool Pass — عرض الشراء الأول!',
                              'Get the Pool Pass — first-purchase deal!',
                            ),
                      body: _tr(
                        'افتح صندوق النصر أسرع، وجوايز حصرية منها إيموتات متحركة، وعصاية Neon Nights في المستوى الأخير!',
                        'افتح صناديق النصر أسرع، وجوائز حصرية منها إيموتات متحركة، وعصا Neon Nights في المستوى الأخير!',
                        'Open Victory Boxes faster, exclusive rewards including animated emotes, and the Neon Nights cue at the final level!',
                      ),
                      priceLabel: _tr(
                        'اشتريه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (فلوس حقيقية)',
                        'اشترِه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (أموال حقيقية)',
                        'Buy for ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (real money)',
                      ),
                    ),
                  if (_premium)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Text('👑', style: TextStyle(fontSize: 22)),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _tr(
                                'معاك Pool Pass للموسم ده — كل الجوايز المميزة مفتوحة',
                                'لديك Pool Pass لهذا الموسم — كل الجوائز المميزة مفتوحة',
                                'You have the Pool Pass this season — all premium rewards unlocked',
                              ),
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),

                  // ---- Past-season offer (real money, EGP 249.99) ----
                  if (_pastOffer)
                    _PromoCard(
                      dark: dark,
                      cash: 0,
                      onBuy: _buyPastSeason,
                      title: _tr(
                        'جوايز الموسم اللي فات',
                        'جوائز الموسم الماضي',
                        'Last season\'s rewards',
                      ),
                      body: _tr(
                        'الموسم اللي فات خلص، بس لسه تقدر تاخد جوايز الـ Pool Pass بتاعته لحد المستوى $_pastOfferLevel — بفلوس حقيقية.',
                        'انتهى الموسم الماضي، لكن ما زلت تستطيع الحصول على جوائز Pool Pass الخاصة به حتى المستوى $_pastOfferLevel — بأموال حقيقية.',
                        'Last season is over, but you can still get its Pool Pass rewards up to level $_pastOfferLevel — for real money.',
                      ),
                      priceLabel: _tr(
                        'اشتريها بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (فلوس حقيقية)',
                        'اشترِها بـ ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (أموال حقيقية)',
                        'Buy them for ${PoolStoreService.instance.priceLabel(kPoolPastSeasonProduct)} (real money)',
                      ),
                    ),
                  if (_pastOffer) const SizedBox(height: 20),

                  // ---- Tracks ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('جوايز مجانية', 'جوائز مجانية', 'Free rewards'),
                  ),
                  const SizedBox(height: 10),
                  _TrackRow(
                    dark: dark,
                    level: level,
                    claimed: _freeClaimed,
                    premium: false,
                    onClaim: (l) => _claim(l, false),
                    claimLabel: _tr('استلم', 'استلم', 'Collect'),
                    claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
                    lockedLabel: _tr('لسه', 'لم تصل بعد', 'Locked'),
                  ),
                  const SizedBox(height: 20),
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr(
                      'جوايز الـ Pool Pass',
                      'جوائز الـ Pool Pass',
                      'Pool Pass rewards',
                    ),
                  ),
                  const SizedBox(height: 10),
                  _TrackRow(
                    dark: dark,
                    level: level,
                    claimed: _premiumClaimed,
                    premium: true,
                    hasPremium: _premium,
                    onClaim: (l) => _claim(l, true),
                    claimLabel: _tr('استلم', 'استلم', 'Collect'),
                    claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
                    lockedLabel: _tr('لسه', 'لم تصل بعد', 'Locked'),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _tr(
                      'الجوايز بتتفتح لما توصل لمستواها. الجوايز اللي مستلمتهاش قبل نهاية الموسم هتظهرلك مرة واحدة في نهايته.',
                      'تُفتح الجوائز عند الوصول لمستواها. الجوائز غير المستلمة تظهر مرة واحدة عند نهاية الموسم.',
                      'Rewards unlock when you reach their level. Unclaimed rewards show once at the end of the season.',
                    ),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
      ),
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({
    required this.dark,
    required this.cash,
    required this.onBuy,
    required this.title,
    required this.body,
    required this.priceLabel,
  });

  final bool dark;
  final int cash;
  final VoidCallback onBuy;
  final String title;
  final String body;
  final String priceLabel;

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
              const Text('👑', style: TextStyle(fontSize: 26)),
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
              onPressed: onBuy,
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                priceLabel,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One track row: horizontal scroll of level cards.
class _TrackRow extends StatelessWidget {
  const _TrackRow({
    required this.dark,
    required this.level,
    required this.claimed,
    required this.premium,
    required this.onClaim,
    required this.claimLabel,
    required this.claimedLabel,
    required this.lockedLabel,
    this.hasPremium = true,
  });

  final bool dark;
  final int level;
  final Set<int> claimed;
  final bool premium;
  final ValueChanged<int> onClaim;
  final String claimLabel;
  final String claimedLabel;
  final String lockedLabel;
  final bool hasPremium;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: PoolPassService.levelCount,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final lv = index + 1;
          final reward = premium
              ? PoolPassService.premiumRewardForLevel(lv)
              : PoolPassService.freeRewardForLevel(lv);
          final reached = level >= lv;
          final isClaimed = claimed.contains(lv);
          final claimable = reached && !isClaimed && (!premium || hasPremium);
          return Container(
            width: 118,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: claimable
                  ? KivooTheme.goldCoin.withValues(alpha: 0.14)
                  : (dark
                      ? Colors.white.withValues(alpha: 0.05)
                      : Colors.black.withValues(alpha: 0.04)),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: claimable
                    ? KivooTheme.goldCoin
                    : (dark
                        ? Colors.white.withValues(alpha: 0.10)
                        : Colors.black.withValues(alpha: 0.08)),
                width: claimable ? 2 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      'LV $lv',
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _rewardIcon(reward),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Text(
                    _rewardText(reward),
                    style: TextStyle(
                      color: KivooTheme.mutedFor(dark),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                SizedBox(
                  height: 30,
                  child: FilledButton(
                    onPressed: claimable ? () => onClaim(lv) : null,
                    style: FilledButton.styleFrom(
                      backgroundColor: claimable
                          ? KivooTheme.goldCoin
                          : Colors.white.withValues(alpha: 0.08),
                      foregroundColor: claimable
                          ? const Color(0xFF201600)
                          : KivooTheme.mutedFor(dark),
                      padding: EdgeInsets.zero,
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    child: Text(
                      isClaimed
                          ? claimedLabel
                          : !reached
                              ? lockedLabel
                              : claimLabel,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _rewardIcon(PoolPassReward r) {
    switch (r.kind) {
      case 'coins':
        return '🪙';
      case 'cash':
        return '💎';
      case 'box':
        return '📦';
      case 'cue':
        return '🎱';
      default:
        return '✨';
    }
  }

  String _rewardText(PoolPassReward r) {
    switch (r.kind) {
      case 'coins':
        return '${r.coins} coins';
      case 'cash':
        return '${r.cash} cash';
      case 'box':
        return '${poolBoxDefById(r.boxId!).nameEn}';
      case 'cue':
        return 'Neon Nights cue';
      default:
        return 'Neon emote';
    }
  }
}
