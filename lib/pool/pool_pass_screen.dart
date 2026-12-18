import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_pass.dart';
import 'pool_pass_cubit.dart';
import 'pool_progress.dart';
import 'pool_sheets.dart';
import 'pool_social.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';
import 'pool_landscape.dart';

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
    this.debugSeeded = false,
    this.debugPremium = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final bool debugPremium;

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
    if (widget.debugSeeded) {
      _loading = false;
      return;
    }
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
                color: const Color(0xFF1A1028),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFFFD477), width: 1.5),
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
                        backgroundColor: const Color(0xFFFFD477),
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
        final ink = dark ? const Color(0xFFF3EFFF) : const Color(0xFF1A1028);
        return AlertDialog(
          backgroundColor: dark ? const Color(0xFF1A1028) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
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
                  color: const Color(0xFFFFD477),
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
                backgroundColor: const Color(0xFFFFD477),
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
        final ink = dark ? const Color(0xFFF3EFFF) : const Color(0xFF1A1028);
        return AlertDialog(
          backgroundColor: dark ? const Color(0xFF1A1028) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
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

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  (IconData, List<Color>) _rewardArt(PoolPassReward r) {
    switch (r.kind) {
      case 'cash':
        return (Icons.diamond_rounded,
            const [Color(0xFF0E4D6E), Color(0xFF1283B8)]);
      case 'box':
        return (Icons.inventory_2_rounded,
            const [Color(0xFF3B1D63), Color(0xFF6D28C9)]);
      case 'cue':
        return (Icons.sports_baseball_rounded,
            const [Color(0xFF6E4A0E), Color(0xFFB8860B)]);
      case 'avatar':
        return (Icons.face_rounded,
            const [Color(0xFF3B1D63), Color(0xFF7C3AED)]);
      case 'frame':
        return (Icons.crop_square_rounded,
            const [Color(0xFF5C3A0E), Color(0xFF9A6B14)]);
      case 'chatPack':
        return (Icons.chat_bubble_rounded,
            const [Color(0xFF2A1A5E), Color(0xFF5B3BC4)]);
      case 'tokens':
        return (Icons.confirmation_number_rounded,
            const [Color(0xFF6E4A0E), Color(0xFFC9971C)]);
      case 'emote':
        return (Icons.emoji_emotions_rounded,
            const [Color(0xFF3B1D63), Color(0xFF7C3AED)]);
      default:
        return (Icons.monetization_on_rounded,
            const [Color(0xFF6E4A0E), Color(0xFFB8860B)]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<PassCubit>().state;
    final points = widget.debugSeeded ? 2350 : state.points;
    final hasPremium = widget.debugSeeded ? widget.debugPremium : state.hasPremium;
    final level = PoolPassService.levelForPoints(points);
    final intoLevel = PoolPassService.pointsIntoLevel(points);
    final freeClaimed =
        widget.debugSeeded ? const <int>{1, 2, 3, 4, 5, 6, 7, 8, 9} : state.freeClaimed;
    final premiumClaimed =
        widget.debugSeeded ? const <int>{1, 2, 3, 4, 5, 6, 7, 8} : state.premiumClaimed;
    final finalClaimed = widget.debugSeeded ? false : state.finalSegmentClaimed;
    final seasonNumber = widget.debugSeeded ? 1 : state.seasonNumber;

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
              color: const Color(0xFF0B0805).withValues(alpha: 0.30),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(34, 24, 34, 24),
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: _gold),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            SizedBox(
                              width: 372,
                              child: _seasonHero(
                                seasonNumber,
                                level,
                                points,
                                intoLevel,
                                hasPremium,
                                state,
                              ),
                            ),
                            const SizedBox(width: 22),
                            Expanded(
                              child: _tracks(
                                level,
                                points,
                                hasPremium,
                                freeClaimed,
                                premiumClaimed,
                                finalClaimed,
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

  // ---- season hero ----

  Widget _seasonHero(
    int seasonNumber,
    int level,
    int points,
    int intoLevel,
    bool hasPremium,
    PassState state,
  ) {
    final daysLeft = state.seasonEndsAt == null
        ? null
        : state.seasonEndsAt!.difference(DateTime.now()).inDays;
    final product = _dealUsed ? kPoolPassProduct : kPoolPassDealProduct;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(26, 24, 26, 24),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.50),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: _gold.withValues(alpha: 0.45)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Material(
                    color: const Color(0xFF1A1028).withValues(alpha: 0.86),
                    shape: CircleBorder(
                      side: BorderSide(color: _violet.withValues(alpha: 0.5)),
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => Navigator.of(context).maybePop(),
                      child: const SizedBox(
                        width: 50,
                        height: 50,
                        child: Icon(Icons.arrow_back_rounded,
                            color: _gold, size: 25),
                      ),
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _showInfoPage,
                    icon: Icon(Icons.info_outline_rounded,
                        color: _softWhite.withValues(alpha: 0.85)),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Center(
                child: Container(
                  width: 118,
                  height: 118,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF42245B), Color(0xFF1A1028)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    border: Border.all(color: _gold, width: 2.5),
                  ),
                  child: const Icon(Icons.workspace_premium_rounded,
                      color: _gold, size: 58),
                ),
              ),
              const SizedBox(height: 18),
              const Text(
                'KIVOO PASS',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: 'Cinzel',
                  color: _softWhite,
                  fontSize: 34,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 3,
                  height: 1,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                '${_tr('ليالي النيون', 'ليالي النيون', 'Neon Nights')} • ${_tr('موسم', 'موسم', 'Season')} $seasonNumber',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _violet,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (daysLeft != null) ...<Widget>[
                const SizedBox(height: 7),
                Text(
                  _tr('فاضل $daysLeft يوم على نهاية الموسم',
                      'تبقى $daysLeft يوم على نهاية الموسم',
                      '$daysLeft days left in the season'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.65),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    '$level',
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 52,
                      fontWeight: FontWeight.w900,
                      height: 1,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 7),
                    child: Text(
                      ' / ${PoolPassService.levelCount}',
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.6),
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _tr('مستواك الحالي', 'مستواك الحالي', 'Your level'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.65),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: intoLevel / PoolPassService.pointsPerLevel,
                  minHeight: 11,
                  backgroundColor: Colors.white.withValues(alpha: 0.10),
                  valueColor: const AlwaysStoppedAnimation<Color>(_gold),
                ),
              ),
              const SizedBox(height: 9),
              Text(
                '$intoLevel/${PoolPassService.pointsPerLevel} ${_tr('نقطة للمستوى الجاي', 'نقطة للمستوى التالي', 'pts to next level')} • $points ${_tr('نقطة بول', 'نقطة بول', 'Pool Points')}',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.75),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (state.pastOfferAvailable) ...<Widget>[
                OutlinedButton.icon(
                  onPressed: _showPastSeasonPopup,
                  icon: const Icon(Icons.history_rounded, size: 19),
                  label: Text(
                    _tr('جوايز الموسم اللي فات', 'جوائز الموسم الماضي',
                        'Past season rewards'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 14.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _softWhite,
                    side: BorderSide(color: _violet.withValues(alpha: 0.65)),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              FilledButton.icon(
                onPressed: _openMissions,
                icon: const Icon(Icons.flag_rounded, size: 20),
                label: Text(
                  _tr('المهام اليومية', 'المهام اليومية', 'Daily Missions'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _violet,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                hasPremium
                    ? _tr('معاك مهمة بريميوم حصرية كل يوم.',
                        'لديك مهمة بريميوم حصرية كل يوم.',
                        'Includes your exclusive daily Premium mission.')
                    : _tr('المهام والفوز بيدّوك Pool Points.',
                        'المهام والفوز يمنحانك نقاط بول.',
                        'Missions and wins earn Pool Points.'),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.6),
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 16),
              if (hasPremium)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 15),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.20),
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: _gold.withValues(alpha: 0.7)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.workspace_premium_rounded,
                          color: _gold, size: 22),
                      const SizedBox(width: 9),
                      Text(
                        _tr('البريميوم معاك ✓', 'البريميوم معك ✓',
                            'Premium owned ✓'),
                        style: const TextStyle(
                          color: _gold,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                )
              else ...<Widget>[
                FilledButton(
                  onPressed: _buyPremium,
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    '${_tr('هات البريميوم', 'احصل على البريميوم', 'Get Premium')} • ${PoolStoreService.instance.priceLabel(product)}',
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        _dealUsed
                            ? _tr('شراء واحد للموسم كله بفلوس حقيقية.',
                                'شراء واحد للموسم كله بأموال حقيقية.',
                                'One real-money purchase for the season.')
                            : _tr(
                                'عرض أول شراء — بعد كده ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}.',
                                'عرض الشراء الأول — بعد ذلك ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}.',
                                'First-purchase deal — then ${PoolStoreService.instance.priceLabel(kPoolPassProduct)}.',
                              ),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.6),
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _showPremiumTooltip,
                      icon: Icon(Icons.help_outline_rounded,
                          size: 20,
                          color: _softWhite.withValues(alpha: 0.7)),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  // ---- tracks ----

  Widget _tracks(
    int level,
    int points,
    bool hasPremium,
    Set<int> freeClaimed,
    Set<int> premiumClaimed,
    bool finalClaimed,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              _tr('جوايز الموسم', 'جوائز الموسم', 'Season rewards'),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.20),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold.withValues(alpha: 0.55)),
              ),
              child: Text(
                '${_tr('استلمت', 'استلمت', 'Claimed')} ${freeClaimed.length + premiumClaimed.length} / ${PoolPassService.levelCount * 2}',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _trackRow(
          label: _tr('المجاني', 'المجاني', 'FREE'),
          labelColor: _softWhite,
          premium: false,
          level: level,
          hasPremium: hasPremium,
          claimed: freeClaimed,
        ),
        const SizedBox(height: 14),
        _levelRail(level),
        const SizedBox(height: 14),
        _trackRow(
          label: _tr('البريميوم', 'البريميوم', 'PREMIUM'),
          labelColor: _gold,
          premium: true,
          level: level,
          hasPremium: hasPremium,
          claimed: premiumClaimed,
        ),
        const Spacer(),
        _finalStrip(points, finalClaimed),
      ],
    );
  }

  Widget _levelRail(int level) {
    return SizedBox(
      height: 54,
      child: ListView.separated(
        padding: const EdgeInsets.only(left: 52),
        scrollDirection: Axis.horizontal,
        itemCount: PoolPassService.levelCount,
        separatorBuilder: (_, __) => const SizedBox(width: 13),
        itemBuilder: (context, i) {
          final lv = i + 1;
          final reached = lv <= level;
          final isCurrent = lv == level;
          return SizedBox(
            width: 196,
            child: Center(
              child: Container(
                width: isCurrent ? 54 : 44,
                height: isCurrent ? 54 : 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: isCurrent
                      ? const LinearGradient(
                          colors: [Color(0xFFFFD477), Color(0xFFB8860B)],
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                        )
                      : null,
                  color: isCurrent
                      ? null
                      : reached
                          ? _violet.withValues(alpha: 0.4)
                          : const Color(0xFF140D22).withValues(alpha: 0.6),
                  border: Border.all(
                    color: isCurrent
                        ? _gold
                        : reached
                            ? _violet
                            : Colors.white.withValues(alpha: 0.22),
                    width: isCurrent ? 2.5 : 1.2,
                  ),
                ),
                child: Center(
                  child: Text(
                    '$lv',
                    style: TextStyle(
                      color: isCurrent
                          ? const Color(0xFF201600)
                          : reached
                              ? _softWhite
                              : _softWhite.withValues(alpha: 0.45),
                      fontSize: isCurrent ? 20 : 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _trackRow({
    required String label,
    required Color labelColor,
    required bool premium,
    required int level,
    required bool hasPremium,
    required Set<int> claimed,
  }) {
    return SizedBox(
      height: 268,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 44,
            child: RotatedBox(
              quarterTurns: 3,
              child: Center(
                child: Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: labelColor,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 3,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: PoolPassService.levelCount,
              separatorBuilder: (_, __) => const SizedBox(width: 13),
              itemBuilder: (context, i) {
                final lv = i + 1;
                final reached = lv <= level;
                if (premium) {
                  return _premiumTile(
                    lv,
                    reached: reached,
                    hasPremium: hasPremium,
                    claimed: claimed.contains(lv),
                  );
                }
                return _freeTile(
                  lv,
                  reached: reached,
                  claimed: claimed.contains(lv),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _tileShell({
    required bool claimable,
    required bool claimed,
    required bool premium,
    required Widget child,
  }) {
    return SizedBox(
      width: 196,
      child: Container(
        padding: const EdgeInsets.fromLTRB(13, 13, 13, 13),
        decoration: BoxDecoration(
          color: claimable
              ? _gold.withValues(alpha: 0.20)
              : const Color(0xFF140D22).withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(17),
          border: Border.all(
            color: claimable
                ? _gold
                : premium
                    ? _gold.withValues(alpha: 0.4)
                    : Colors.white.withValues(alpha: 0.15),
            width: claimable ? 2 : 1.1,
          ),
        ),
        child: child,
      ),
    );
  }

  String _rewardAsset(PoolPassReward r) {
    switch (r.kind) {
      case 'cash':
        return 'assets/hub/pill_cash.png';
      case 'box':
        return 'assets/hub/box_crate.png';
      case 'cue':
        return 'assets/pool/cue_${r.cueId}.png';
      case 'avatar':
        return 'assets/pool/avatar_${r.avatarId}.png';
      case 'frame':
        return 'assets/pool/frame_${r.frameId}.png';
      case 'chatPack':
        return 'assets/pool/chat_${r.chatPackId}.png';
      case 'tokens':
        return 'assets/pool/ic_ticket.png';
      case 'emote':
        return 'assets/pool/ic_8ball.png';
      default:
        return 'assets/hub/pill_coins.png';
    }
  }

  Widget _rewardBadge(PoolPassReward r, {required bool dim, double size = 74}) {
    return Opacity(
      opacity: dim ? 0.45 : 1,
      child: Image.asset(
        _rewardAsset(r),
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) =>
            Icon(_rewardArt(r).$1, color: _gold, size: size * 0.7),
      ),
    );
  }

  Widget _claimButton(VoidCallback onClaim) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: onClaim,
        style: FilledButton.styleFrom(
          backgroundColor: _gold,
          foregroundColor: const Color(0xFF201600),
          padding: const EdgeInsets.symmetric(vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(
          _tr('استلم', 'استلم', 'Claim'),
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14.5,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Widget _stateText(String text, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: color,
          fontSize: 13.5,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }

  Widget _freeTile(int lv, {required bool reached, required bool claimed}) {
    final reward = PoolPassService.freeRewardForLevel(lv);
    final claimable = reached && !claimed;
    return _tileShell(
      claimable: claimable,
      claimed: claimed,
      premium: false,
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: Container(
                width: 118,
                height: 118,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: <Color>[
                      _rewardArt(reward).$2[1].withValues(alpha: 0.55),
                      Colors.transparent,
                    ],
                  ),
                ),
                child: Center(
                  child: _rewardBadge(reward, dim: !reached, size: 92),
                ),
              ),
            ),
          ),
          const SizedBox(height: 13),
          Text(
            reward.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: reached ? _softWhite : _softWhite.withValues(alpha: 0.55),
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          if (claimable)
            _claimButton(() => _claim(lv, false))
          else
            _stateText(
              claimed
                  ? _tr('استلمتها ✓', 'استلمتها ✓', 'Claimed ✓')
                  : _tr('مقفولة', 'مغلقة', 'Locked'),
              claimed ? _gold : _softWhite.withValues(alpha: 0.45),
            ),
        ],
      ),
    );
  }

  Widget _premiumTile(
    int lv, {
    required bool reached,
    required bool hasPremium,
    required bool claimed,
  }) {
    final rewards = PoolPassService.premiumRewardsForLevel(lv);
    final claimable = reached && hasPremium && !claimed;
    return _tileShell(
      claimable: claimable,
      claimed: claimed,
      premium: true,
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  _rewardBadge(rewards[0],
                      dim: !reached || !hasPremium, size: 76),
                  const SizedBox(width: 12),
                  _rewardBadge(rewards[1],
                      dim: !reached || !hasPremium, size: 76),
                ],
              ),
            ),
          ),
          const SizedBox(height: 13),
          Text(
            rewards.map((r) => r.label).join(' + '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: reached && hasPremium
                  ? _softWhite
                  : _softWhite.withValues(alpha: 0.55),
              fontSize: 14.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 10),
          if (claimable)
            _claimButton(() => _claim(lv, true))
          else if (!hasPremium)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.lock_rounded,
                    size: 16, color: _gold.withValues(alpha: 0.8)),
                const SizedBox(width: 6),
                _stateText(
                  _tr('بريميوم', 'بريميوم', 'Premium'),
                  _gold.withValues(alpha: 0.85),
                ),
              ],
            )
          else
            _stateText(
              claimed
                  ? _tr('استلمتها ✓', 'استلمتها ✓', 'Claimed ✓')
                  : _tr('مقفولة', 'مغلقة', 'Locked'),
              claimed ? _gold : _softWhite.withValues(alpha: 0.45),
            ),
        ],
      ),
    );
  }

  Widget _finalStrip(int points, bool claimed) {
    final into = PoolPassService.pointsIntoFinalSegment(points);
    final reached = PoolPassService.finalSegmentReached(points);
    final claimable = reached && !claimed;
    final rewards = PoolPassService.finalSegmentRewards();
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 17, 24, 17),
      decoration: BoxDecoration(
        color: _gold.withValues(alpha: claimable ? 0.14 : 0.07),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _gold.withValues(alpha: claimable ? 1 : 0.55),
          width: claimable ? 2 : 1.2,
        ),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.emoji_events_rounded, color: _gold, size: 42),
          const SizedBox(width: 18),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _tr('الجايزة الكبرى — الجزء الأخير',
                    'الجائزة الكبرى — الجزء الأخير',
                    'Grand Prize — final segment'),
                style: const TextStyle(
                  color: _gold,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                rewards.map((r) => r.label).join(' + '),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.8),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(width: 30),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: into / PoolPassService.finalSegmentPoints,
                    minHeight: 10,
                    backgroundColor: Colors.white.withValues(alpha: 0.10),
                    valueColor: const AlwaysStoppedAnimation<Color>(_gold),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '$into/${PoolPassService.finalSegmentPoints} ${_tr('نقطة بعد المستوى 36', 'نقطة بعد المستوى 36', 'points after level 36')}',
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.75),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 26),
          if (claimable)
            FilledButton(
              onPressed: _claimFinalSegment,
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF201600),
                padding:
                    const EdgeInsets.symmetric(horizontal: 26, vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text(
                _tr('استلم الجايزة الكبرى', 'استلم الجائزة الكبرى',
                    'Claim Grand Prize'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 15.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            )
          else
            Text(
              claimed
                  ? _tr('استلمتها ✓', 'استلمتها ✓', 'Claimed ✓')
                  : _tr('مقفولة', 'مغلقة', 'Locked'),
              style: TextStyle(
                color: claimed ? _gold : _softWhite.withValues(alpha: 0.55),
                fontSize: 15,
                fontWeight: FontWeight.w900,
              ),
            ),
        ],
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
        children: <Widget>[
          const Icon(Icons.check_circle_rounded,
              color: Color(0xFFFFD477), size: 19),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: dark
                    ? const Color(0xFFF3EFFF).withValues(alpha: 0.9)
                    : const Color(0xFF1A1028),
                fontSize: 14,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
