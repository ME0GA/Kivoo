import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_pass.dart';
import 'pool_pass_cubit.dart';
import 'pool_progress.dart';
import 'pool_sheets.dart';
import 'pool_social.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The Pool Pass screen: the season ("Neon Nights"), its two tracks
/// (free on top, premium below — premium gives TWO rewards per level,
/// like the video), the numbered segment bar + the final "0/1500"
/// segment, per-level rewards and claims, the premium promo, and the
/// season countdown.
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
  // Pass state (points, premium, claimed tracks, season) lives in
  // PassCubit at the app root; this screen reads it through
  // BlocBuilder. Local leftovers: the store deal flag and the promo
  // one-shot check.
  final _pass = PoolPassService();
  bool _dealUsed = false;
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
    final pass = context.read<PassCubit>();
    await pass.load();
    final dealUsed = await PoolStoreService.instance.hasUsedPassDeal();
    if (!mounted) return;
    setState(() {
      _dealUsed = dealUsed;
      _loading = false;
    });
    // Full-screen premium promo, once per season, for non-owners.
    if (!pass.state.hasPremium && !await _pass.promoShownThisSeason()) {
      await _pass.markPromoShown();
      if (mounted) _showPromoPopup();
    }
  }

  /// Grants pass rewards into the wallet / cue collection / social
  /// collection. Returns a summary for the toast.
  Future<String> _grantRewards(List<PoolPassReward> rewards) async {
    final parts = <String>[];
    final wallet = PoolWalletService();
    for (final r in rewards) {
      switch (r.kind) {
        case 'avatar':
          await PoolSocialGrants.grantAvatar(r.avatarId!);
          parts.add(
            '${poolAvatarById(r.avatarId).nameEn} 😎',
          );
        case 'frame':
          await PoolSocialGrants.grantFrame(r.frameId!);
          parts.add(
            '${poolFrameById(r.frameId).nameEn} 🖼️',
          );
        case 'chatPack':
          await PoolSocialGrants.grantChatPack(r.chatPackId!);
          parts.add(
            '${poolChatPackNameEn(r.chatPackId)} 💬',
          );
        case 'tokens':
          await wallet.addTokens(r.tokens);
          parts.add('+${r.tokens} 🎟️');
        default:
          final summary = await PoolProgress.grantReward(passReward: r);
          if (summary.isNotEmpty) parts.add(summary);
      }
    }
    return parts.join(' • ');
  }

  Future<void> _claim(int level, bool premium) async {
    SoundManager.playClick();
    final rewards =
        await context.read<PassCubit>().claim(level: level, premium: premium);
    if (rewards.isEmpty) return;
    final summary = await _grantRewards(rewards);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr('استلمت: $summary', 'استلمت: $summary', 'Claimed: $summary'),
      type: AppBannerType.success,
    );
    await _load();
  }

  Future<void> _claimFinalSegment() async {
    SoundManager.playClick();
    final rewards = await context.read<PassCubit>().claimFinalSegment();
    if (rewards.isEmpty) return;
    final summary = await _grantRewards(rewards);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr(
        'الجايزة الكبرى! $summary 🏆',
        'الجائزة الكبرى! $summary 🏆',
        'Grand prize! $summary 🏆',
      ),
      type: AppBannerType.success,
    );
    await _load();
  }

  /// Premium is REAL MONEY only (the old 200-cash buy path was
  /// removed): first purchase ever uses the deal (EGP 124.99), later
  /// purchases the full pass (EGP 249.99). The store grants premium
  /// itself on a completed purchase; before publishing it reports
  /// unavailable and nothing is granted. Existing premium owners keep
  /// their flag untouched — this button only shows when !passState.hasPremium.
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
            'مبروك! بقى معاك KIVOO PASS 🎉',
            'مبروك! أصبح لديك KIVOO PASS 🎉',
            'Congrats! You now have the KIVOO PASS 🎉',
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
  /// Called from the past-season popup's Buy button. Returns true
  /// when the purchase was granted (so the popup can close).
  Future<bool> _buyPastSeason() async {
    SoundManager.playClick();
    final result =
        await PoolStoreService.instance.buy(kPoolPastSeasonProduct);
    if (!mounted) return false;
    switch (result.outcome) {
      case PoolStoreOutcome.granted:
        final rewards = await context
            .read<PassCubit>()
            .buyPastSeasonRewards(
              context.read<PassCubit>().state.pastOfferLevel,
            );
        await _grantRewards(rewards);
        if (!mounted) return true;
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
  }

  Future<void> _showPastSeasonPopup() async {
    final pastOfferLevel =
        context.read<PassCubit>().state.pastOfferLevel;
    final rewards = <PoolPassReward>[
      for (var l = 1; l <= pastOfferLevel; l++)
        ...PoolPassService.premiumRewardsForLevel(l),
    ];
    await showPoolPastSeasonPopup(
      context,
      dark: widget.isDarkMode,
      language: widget.currentLanguage,
      seasonName: PoolPassService.seasonName,
      reachedLevel: pastOfferLevel,
      rewards: rewards,
      onBuy: _buyPastSeason,
    );
    await _load();
  }

  Future<void> _openMissions() async {
    await showPoolMissionsSheet(
      context,
      dark: widget.isDarkMode,
      language: widget.currentLanguage,
      onChanged: _load,
    );
    await _load();
  }

  void _showPromoPopup() {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0.85, end: 1),
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutBack,
            builder: (context, scale, child) => Transform.scale(
              scale: scale,
              child: child,
            ),
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(KivooTheme.rXl),
                boxShadow: KivooTheme.glow(
                  const Color(0xFF8B5CF6),
                  alpha: 0.45,
                  blur: 28,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('👑', style: TextStyle(fontSize: 56)),
                  const SizedBox(height: 8),
                  Text(
                    _tr(
                      'KIVOO PASS — ليالي النيون',
                      'KIVOO PASS — ليالي النيون',
                      'KIVOO PASS — Neon Nights',
                    ),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _tr(
                      'جايزتين في كل مستوى، صناديق بتتفتح أسرع 2x، مهمة حصرية كل يوم، وعصاية Neon Nights في المستوى 36!',
                      'جائزتان في كل مستوى، صناديق تُفتح أسرع 2x، مهمة حصرية كل يوم، وعصا Neon Nights في المستوى 36!',
                      'Two rewards at every level, boxes unlock 2x faster, an exclusive mission every day, and the Neon Nights cue at level 36!',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                      fontSize: 13,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton(
                      onPressed: () {
                        Navigator.of(dialogContext).pop();
                        _buyPremium();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: KivooTheme.goldCoin,
                        foregroundColor: const Color(0xFF201600),
                        textStyle: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      child: Text(
                        _tr(
                          'اشتريه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}',
                          'اشترِه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}',
                          'Buy for ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}',
                        ),
                      ),
                    ),
                  ),
                  if (!_dealUsed) ...[
                    const SizedBox(height: 6),
                    Text(
                      _tr(
                        'عرض أول شراء — بعد كده بـ ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}',
                        'عرض الشراء الأول — بعد ذلك بـ ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}',
                        'First-purchase deal — afterwards ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}',
                      ),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.85),
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: Text(
                      _tr('مش دلوقتي', 'ليس الآن', 'Not now'),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _showPremiumTooltip() {
    SoundManager.playClick();
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        return AlertDialog(
          backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KivooTheme.rXl),
          ),
          title: Text(
            _tr('إيه هو الـ KIVOO PASS؟', 'ما هو الـ KIVOO PASS؟',
                'What is the KIVOO PASS?'),
            style: TextStyle(color: ink, fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _TooltipLine(
                dark: dark,
                text: _tr(
                  'جايزتين في كل مستوى بدل جايزة واحدة',
                  'جائزتان في كل مستوى بدل جائزة واحدة',
                  'Two rewards at every level instead of one',
                ),
              ),
              _TooltipLine(
                dark: dark,
                text: _tr(
                  'صناديق النصر بتتفتح أسرع 2x',
                  'صناديق النصر تُفتح أسرع 2x',
                  'Victory Boxes unlock 2x faster',
                ),
              ),
              _TooltipLine(
                dark: dark,
                text: _tr(
                  'مهمة "KIVOO PASS Exclusive" كل يوم بجوايز أكبر',
                  'مهمة "KIVOO PASS Exclusive" كل يوم بجوائز أكبر',
                  'A "KIVOO PASS Exclusive" mission every day with bigger rewards',
                ),
              ),
              _TooltipLine(
                dark: dark,
                text: _tr(
                  'جوايز حصرية: أفاتارات، إطارات، حزم شات، وعصاية Neon Nights',
                  'جوائز حصرية: أفاتارات، إطارات، حزم شات، وعصا Neon Nights',
                  'Exclusive rewards: avatars, frames, chat packs, and the Neon Nights cue',
                ),
              ),
              _TooltipLine(
                dark: dark,
                text: _tr(
                  'شراء واحد للموسم كله — بفلوس حقيقية من المتجر',
                  'شراء واحد للموسم كله — بأموال حقيقية من المتجر',
                  'One purchase for the whole season — real money from the store',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _tr(
                  'السعر: ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}${_dealUsed ? '' : ' (عرض أول شراء — بعد كده ${PoolStoreService.instance.priceLabel(kPoolPassProduct)})'}',
                  'السعر: ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}${_dealUsed ? '' : ' (عرض الشراء الأول — بعد ذلك ${PoolStoreService.instance.priceLabel(kPoolPassProduct)})'}',
                  'Price: ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)}${_dealUsed ? '' : ' (first-purchase deal — afterwards ${PoolStoreService.instance.priceLabel(kPoolPassProduct)})'}',
                ),
                style: TextStyle(
                  color: KivooTheme.goldCoin,
                  fontWeight: FontWeight.w800,
                  fontSize: 13,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                _tr('تمام', 'تمام', 'Got it'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _buyPremium();
              },
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(_tr('اشتريه', 'اشترِه', 'Get it')),
            ),
          ],
        );
      },
    );
  }

  void _showInfoPage() {
    SoundManager.playClick();
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final dark = widget.isDarkMode;
        final ink = KivooTheme.ink(dark);
        return AlertDialog(
          backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(KivooTheme.rXl),
          ),
          title: Text(
            _tr('عن الـ KIVOO PASS', 'عن الـ KIVOO PASS', 'About the KIVOO PASS'),
            style: TextStyle(color: ink, fontWeight: FontWeight.w900),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _TooltipLine(
                  dark: dark,
                  text: _tr(
                    'اجمع Pool Points من المهام اليومية والفوز في الماتشات',
                    'اجمع نقاط البول من المهام اليومية والفوز بالمباريات',
                    'Earn Pool Points from Daily Missions and match wins',
                  ),
                ),
                _TooltipLine(
                  dark: dark,
                  text: _tr(
                    'كل مستوى محتاج 200 نقطة — 36 مستوى في الموسم',
                    'كل مستوى يحتاج 200 نقطة — 36 مستوى في الموسم',
                    'Each level needs 200 points — 36 levels per season',
                  ),
                ),
                _TooltipLine(
                  dark: dark,
                  text: _tr(
                    'بعد المستوى 36 فيه جزء أخير: 1,500 نقطة للجايزة الكبرى (عصاية Kivoo Gold + أفاتار Diamond + إطار Royal)',
                    'بعد المستوى 36 يوجد جزء أخير: 1,500 نقطة للجائزة الكبرى (عصا Kivoo Gold + أفاتار Diamond + إطار Royal)',
                    'After level 36 there is a final segment: 1,500 points for the grand prize (Kivoo Gold cue + Diamond avatar + Royal frame)',
                  ),
                ),
                _TooltipLine(
                  dark: dark,
                  text: _tr(
                    'الموسم 28 يوم — الجوايز اللي مستلمتهاش بتظهرلك مرة واحدة في نهايته',
                    'الموسم 28 يومًا — الجوائز غير المستلمة تظهر مرة واحدة في نهايته',
                    'A season lasts 28 days — unclaimed rewards show once at its end',
                  ),
                ),
                _TooltipLine(
                  dark: dark,
                  text: _tr(
                    'لو كان معاك KIVOO PASS الموسم اللي فات، تقدر تشتري جوايزه بفلوس حقيقية بعد ما يخلص',
                    'إذا كان لديك KIVOO PASS في الموسم الماضي، يمكنك شراء جوائزه بأموال حقيقية بعد انتهائه',
                    'If you had the KIVOO PASS last season, you can buy its rewards for real money after it ends',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(
                _tr('تمام', 'تمام', 'Got it'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PassCubit, PassState>(
      builder: (context, passState) => _buildShell(context, passState),
    );
  }

  Widget _buildShell(BuildContext context, PassState passState) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final level = PoolPassService.levelForPoints(passState.points);
    final into = PoolPassService.pointsIntoLevel(passState.points);
    final finalInto = PoolPassService.pointsIntoFinalSegment(passState.points);
    final finalReached =
        PoolPassService.finalSegmentReached(passState.points);
    final remaining = passState.seasonEndsAt == null
        ? Duration.zero
        : passState.seasonEndsAt!.difference(DateTime.now());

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
          _tr('KIVOO PASS', 'KIVOO PASS', 'KIVOO PASS'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.info_outline_rounded, color: ink),
            tooltip: _tr('معلومات', 'معلومات', 'About the KIVOO PASS'),
            onPressed: _showInfoPage,
          ),
        ],
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: (_loading || passState.loading)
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
                  const SizedBox(height: 12),

                  // ---- Numbered segment bar (36 levels + final 1500) ----
                  _SegmentBar(
                    dark: dark,
                    level: level,
                    finalInto: finalInto,
                    finalReached: finalReached,
                    finalClaimed: passState.finalSegmentClaimed,
                  ),
                  const SizedBox(height: 12),

                  // ---- Missions + Past-Season buttons ----
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _openMissions,
                          icon: const Text('🎯', style: TextStyle(fontSize: 16)),
                          label: Text(
                            _tr('المهام', 'المهام', 'Missions'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ink,
                            side: BorderSide(
                              color: KivooTheme.violet.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: passState.pastOfferAvailable ? _showPastSeasonPopup : null,
                          icon: const Text('👑', style: TextStyle(fontSize: 16)),
                          label: Text(
                            _tr('الموسم اللي فات', 'الموسم الماضي', 'Past Season'),
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: ink,
                            side: BorderSide(
                              color:
                                  KivooTheme.goldCoin.withValues(alpha: 0.5),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // ---- Premium promo (real money, not cash) ----
                  if (!passState.hasPremium)
                    _PromoCard(
                      dark: dark,
                      cash: 0,
                      onBuy: _buyPremium,
                      onShowPopup: _showPromoPopup,
                      title: _dealUsed
                          ? _tr(
                              'خد الـ KIVOO PASS',
                              'احصل على KIVOO PASS',
                              'Get the KIVOO PASS',
                            )
                          : _tr(
                              'خد الـ KIVOO PASS — عرض أول شراء!',
                              'احصل على KIVOO PASS — عرض الشراء الأول!',
                              'Get the KIVOO PASS — first-purchase deal!',
                            ),
                      body: _tr(
                        'افتح صندوق النصر أسرع، وجوايز حصرية منها توكنز الموسم، وعصاية Neon Nights في المستوى الأخير!',
                        'افتح صناديق النصر أسرع، وجوائز حصرية منها توكنز الموسم، وعصا Neon Nights في المستوى الأخير!',
                        'Open Victory Boxes faster, exclusive rewards including season tokens, and the Neon Nights cue at the final level!',
                      ),
                      priceLabel: _tr(
                        'اشتريه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (فلوس حقيقية)',
                        'اشترِه بـ ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (أموال حقيقية)',
                        'Buy for ${PoolStoreService.instance.priceLabel(_dealUsed ? kPoolPassProduct : kPoolPassDealProduct)} (real money)',
                      ),
                    ),
                  if (passState.hasPremium)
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
                                'معاك KIVOO PASS للموسم ده — كل الجوايز المميزة مفتوحة',
                                'لديك KIVOO PASS لهذا الموسم — كل الجوائز المميزة مفتوحة',
                                'You have the KIVOO PASS this season — all premium rewards unlocked',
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

                  // ---- Tracks ----
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('جوايز مجانية', 'جوائز مجانية', 'Free rewards'),
                  ),
                  const SizedBox(height: 10),
                  _TrackRow(
                    dark: dark,
                    level: level,
                    claimed: passState.freeClaimed,
                    premium: false,
                    onClaim: (l) => _claim(l, false),
                    claimLabel: _tr('استلم', 'استلم', 'Collect'),
                    claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
                    lockedLabel: _tr('لسه', 'لم تصل بعد', 'Locked'),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: PoolSectionTitle(
                          dark: dark,
                          title: _tr(
                            'جوايز الـ KIVOO PASS',
                            'جوائز الـ KIVOO PASS',
                            'KIVOO PASS rewards',
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.info_outline_rounded,
                          color: KivooTheme.goldCoin,
                          size: 20,
                        ),
                        tooltip: _tr(
                          'إيه هو الـ KIVOO PASS؟',
                          'ما هو الـ KIVOO PASS؟',
                          'What is the KIVOO PASS?',
                        ),
                        onPressed: _showPremiumTooltip,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _TrackRow(
                    dark: dark,
                    level: level,
                    claimed: passState.premiumClaimed,
                    premium: true,
                    hasPremium: passState.hasPremium,
                    onClaim: (l) => _claim(l, true),
                    claimLabel: _tr('استلم', 'استلم', 'Collect'),
                    claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
                    lockedLabel: _tr('لسه', 'لم تصل بعد', 'Locked'),
                  ),
                  const SizedBox(height: 20),

                  // ---- Final segment: 0/1500 grand prize ----
                  _FinalSegmentCard(
                    dark: dark,
                    into: finalInto,
                    reached: finalReached,
                    claimed: passState.finalSegmentClaimed,
                    onClaim: _claimFinalSegment,
                    title: _tr(
                      'الجايزة الكبرى',
                      'الجائزة الكبرى',
                      'Grand Prize',
                    ),
                    claimLabel: _tr('استلم', 'استلم', 'Collect'),
                    claimedLabel: _tr('✓ استلمتها', '✓ استلمتها', '✓ Claimed'),
                    lockedLabel: _tr(
                      'كمّل 1,500 نقطة بعد المستوى 36',
                      'أكمل 1,500 نقطة بعد المستوى 36',
                      'Earn 1,500 points past level 36',
                    ),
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

class _TooltipLine extends StatelessWidget {
  const _TooltipLine({required this.dark, required this.text});

  final bool dark;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('•  ', style: TextStyle(color: KivooTheme.goldCoin)),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Numbered segment bar: one numbered cell per level (1..36) plus the
/// final "1500" segment, like the video's bar.
class _SegmentBar extends StatelessWidget {
  const _SegmentBar({
    required this.dark,
    required this.level,
    required this.finalInto,
    required this.finalReached,
    required this.finalClaimed,
  });

  final bool dark;
  final int level;
  final int finalInto;
  final bool finalReached;
  final bool finalClaimed;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 30,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: PoolPassService.levelCount + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 4),
            itemBuilder: (context, index) {
              final isFinal = index == PoolPassService.levelCount;
              final reached =
                  isFinal ? finalReached : level >= index + 1;
              final isCurrent =
                  !isFinal && level == index + 1;
              final claimed = isFinal ? finalClaimed : false;
              return Container(
                width: isFinal ? 62 : 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: claimed
                      ? KivooTheme.goldCoin.withValues(alpha: 0.25)
                      : reached
                          ? KivooTheme.goldCoin.withValues(alpha: 0.35)
                          : (dark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.04)),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isCurrent
                        ? KivooTheme.goldCoin
                        : (dark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.08)),
                    width: isCurrent ? 2 : 1,
                  ),
                ),
                child: Text(
                  isFinal
                      ? '$finalInto/1500'
                      : '${index + 1}',
                  style: TextStyle(
                    color: reached ? ink : muted,
                    fontSize: isFinal ? 9 : 11,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '36 levels • 200 points each • final segment 1,500 points',
          style: TextStyle(color: muted, fontSize: 11),
        ),
      ],
    );
  }
}

/// The final segment card: the grand prize after level 36.
class _FinalSegmentCard extends StatelessWidget {
  const _FinalSegmentCard({
    required this.dark,
    required this.into,
    required this.reached,
    required this.claimed,
    required this.onClaim,
    required this.title,
    required this.claimLabel,
    required this.claimedLabel,
    required this.lockedLabel,
  });

  final bool dark;
  final int into;
  final bool reached;
  final bool claimed;
  final VoidCallback onClaim;
  final String title;
  final String claimLabel;
  final String claimedLabel;
  final String lockedLabel;

  @override
  Widget build(BuildContext context) {
    final rewards = PoolPassService.finalSegmentRewards();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF8B5CF6), Color(0xFFEC4899)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rXl),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.6),
          width: reached && !claimed ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('🏆', style: TextStyle(fontSize: 24)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Text(
                '$into / ${PoolPassService.finalSegmentPoints} ⭐',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in rewards)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    r.label,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (into / PoolPassService.finalSegmentPoints)
                  .clamp(0.0, 1.0),
              minHeight: 8,
              backgroundColor: Colors.white.withValues(alpha: 0.25),
              valueColor: const AlwaysStoppedAnimation<Color>(
                Color(0xFFFACC15),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            height: 42,
            child: FilledButton(
              onPressed: reached && !claimed ? onClaim : null,
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
                disabledBackgroundColor: Colors.white.withValues(alpha: 0.15),
                disabledForegroundColor:
                    Colors.white.withValues(alpha: 0.7),
                textStyle: const TextStyle(fontWeight: FontWeight.w900),
              ),
              child: Text(
                claimed ? claimedLabel : !reached ? lockedLabel : claimLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PromoCard extends StatelessWidget {
  const _PromoCard({
    required this.dark,
    required this.cash,
    required this.onBuy,
    required this.onShowPopup,
    required this.title,
    required this.body,
    required this.priceLabel,
  });

  final bool dark;
  final int cash;
  final VoidCallback onBuy;
  final VoidCallback onShowPopup;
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
              IconButton(
                icon: Icon(
                  Icons.open_in_full_rounded,
                  color: KivooTheme.mutedFor(dark),
                  size: 18,
                ),
                tooltip: 'View offer',
                onPressed: onShowPopup,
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

/// One track row: horizontal scroll of level cards. Premium cards show
/// BOTH rewards of the level (main + bonus), like the video.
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
      height: premium ? 168 : 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: PoolPassService.levelCount,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          final lv = index + 1;
          final rewards = premium
              ? PoolPassService.premiumRewardsForLevel(lv)
              : <PoolPassReward>[
                  PoolPassService.freeRewardForLevel(lv),
                ];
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
                      _rewardIcon(rewards.first),
                      style: const TextStyle(fontSize: 18),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final r in rewards)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            _rewardText(r),
                            style: TextStyle(
                              color: KivooTheme.mutedFor(dark),
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              height: 1.3,
                            ),
                          ),
                        ),
                    ],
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
      case 'avatar':
        return '😎';
      case 'chatPack':
        return '💬';
      case 'frame':
        return '🖼️';
      case 'tokens':
        return '🎟️';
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
      case 'avatar':
        return 'Avatar';
      case 'chatPack':
        return 'Chat Pack';
      case 'frame':
        return 'Frame';
      case 'tokens':
        return '${r.tokens} tokens';
      default:
        return 'Neon emote';
    }
  }
}
