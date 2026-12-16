import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';
import 'pool_wallet_cubit.dart';

/// The Piggy Bank full screen (video 4): golden pig, saved amount,
/// VIP Points earned by breaking it, the 24h "don't lose your coins"
/// countdown, the 3-step info popup, and the BREAK button.
///
/// REAL MONEY ONLY: breaking costs EGP 99.99 ([kPoolPiggyBreakProduct])
/// through the real store. Before publishing the store reports the
/// product unavailable and the button says so plainly — the piggy is
/// NEVER broken for free. When the purchase is granted, the store
/// itself claims the piggy (its `_grant` calls `claimPiggy`), so this
/// screen only reloads and celebrates.
///
/// The screen also handles the not-full case (piggy > 0 but not full:
/// saved amount + "keep playing to fill it" + the break button still
/// available at the same price) and the empty case (no break button —
/// nothing to break yet).
///
/// Opened from the hub's Piggy Bank banner. The hub reloads its piggy
/// amount on its next build; [PoolWalletService.piggy] lazily expires
/// a stale full piggy, so the banner never shows lost coins.
class PoolPiggyScreen extends StatefulWidget {
  const PoolPiggyScreen({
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
  State<PoolPiggyScreen> createState() => _PoolPiggyScreenState();
}

class _PoolPiggyScreenState extends State<PoolPiggyScreen> {
  final _vip = PoolVipService();
  // Piggy balance + deadline live in WalletCubit (app root).
  int get _piggy => context.read<WalletCubit>().state.piggy;
  int? get _deadlineMs =>
      context.read<WalletCubit>().state.piggyDeadlineMs;
  int _vipPoints = 0;
  bool _expired = false;
  bool _loading = true;
  bool _buying = false;
  Timer? _ticker;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  bool get _full => _piggy >= PoolWalletService.piggyCap;

  String get _countdown {
    if (_deadlineMs == null) return '';
    final remaining = Duration(
      milliseconds:
          _deadlineMs! - DateTime.now().millisecondsSinceEpoch,
    );
    return PoolWalletService.formatCountdown(remaining);
  }

  @override
  void initState() {
    super.initState();
    _load();
    // Tick the countdown once a second; if the deadline passes while
    // the screen is open, expire the piggy and reload.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) async {
      if (!mounted || _deadlineMs == null) return;
      if (DateTime.now().millisecondsSinceEpoch > _deadlineMs!) {
        await _load();
      } else {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final expired =
        await context.read<WalletCubit>().expirePiggyIfNeeded();
    final vipPoints = await _vip.vipPoints();
    if (!mounted) return;
    setState(() {
      _expired = expired;
      _vipPoints = vipPoints;
      _loading = false;
    });
  }

  Future<void> _onBreak() async {
    if (_piggy <= 0 || _buying) return;
    SoundManager.playClick();
    final saved = _piggy;
    final vip = PoolVipService.vipPointsForPiggy(saved);
    setState(() => _buying = true);
    final result =
        await PoolStoreService.instance.buy(kPoolPiggyBreakProduct);
    if (!mounted) return;
    setState(() => _buying = false);
    switch (result.outcome) {
      case PoolStoreOutcome.granted:
        // The store already claimed the piggy (its _grant calls
        // claimPiggy) and added the VIP Points — reload and celebrate.
        await _load();
        if (!mounted) return;
        AppBanner.show(
          context,
          _tr(
            'كسرت الحصالة! +$saved 🪙 +$vip VIP 🎉',
            'كسرت الحصالة! +$saved 🪙 +$vip VIP 🎉',
            'You broke the piggy bank! +$saved 🪙 +$vip VIP Points 🎉',
          ),
          type: AppBannerType.success,
        );
      case PoolStoreOutcome.storeUnavailable:
        // Real money only: grant NOTHING, say plainly it comes after
        // publishing.
        AppBanner.show(
          context,
          _tr(
            'متاحة بعد النشر — المتجر لسه مش شغال',
            'متاحة بعد النشر — المتجر ليس نشطًا بعد',
            'Available after publishing — the store is not active yet',
          ),
          type: AppBannerType.info,
        );
      case PoolStoreOutcome.cancelled:
        AppBanner.show(
          context,
          _tr('اتلغى الشراء', 'أُلغي الشراء', 'Purchase cancelled'),
          type: AppBannerType.info,
        );
      case PoolStoreOutcome.error:
        AppBanner.show(
          context,
          result.message.isEmpty
              ? _tr('الشراء فشل، حاول تاني', 'فشل الشراء، حاول مرة أخرى',
                  'Purchase failed, try again')
              : result.message,
          type: AppBannerType.error,
        );
    }
  }

  Future<void> _onInfo() async {
    SoundManager.playClick();
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KivooTheme.rXl),
        ),
        title: Text(
          _tr('إزاي الحصالة بتتملي؟', 'كيف تمتلئ الحصالة؟',
              'How does the Piggy Bank fill?'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w900),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InfoStep(
              dark: dark,
              number: '1',
              text: _tr(
                'العب ماتشات بلياردو واكسب كوينز',
                'العب مباريات بلياردو واربح كوينز',
                'Play pool matches and win coins',
              ),
            ),
            _InfoStep(
              dark: dark,
              number: '2',
              text: _tr(
                'جزء من كل مكسب بيتحوّش في الحصالة',
                'جزء من كل ربح يُدَّخر في الحصالة',
                'A share of every win goes into the Piggy Bank',
              ),
            ),
            _InfoStep(
              dark: dark,
              number: '3',
              text: _tr(
                'لما تتملي، اكسرها وخد كل اللي حوشّته + نقاط VIP',
                'عندما تمتلئ، اكسرها واحصل على كل ما ادخرته + نقاط VIP',
                'When it is full, break it and take all your savings + VIP Points',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _tr(
                'المستويات الأعلى بتملّي الحصالة أسرع!',
                'المستويات الأعلى تملأ الحصالة أسرع!',
                'Higher tiers fill the Piggy Bank faster!',
              ),
              style: TextStyle(
                color: KivooTheme.goldCoin,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _tr(
                'لو الحصالة اتملت ومكسرتهاش خلال 24 ساعة، الكوينز اللي فيها بتضيع.',
                'إذا امتلأت الحصالة ولم تكسرها خلال 24 ساعة، تضيع الكوينز التي فيها.',
                'If the piggy is full and you don\'t break it within 24 hours, the coins inside are lost.',
              ),
              style: TextStyle(color: muted, fontSize: 12, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(
              _tr('تمام', 'تمام', 'Got it'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Watch so the piggy balance/deadline getters stay live.
    context.watch<WalletCubit>();
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final vipForSaved = PoolVipService.vipPointsForPiggy(_piggy);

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
          _tr('الحصالة', 'الحصالة', 'Piggy Bank'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(Icons.info_outline_rounded, color: ink),
            onPressed: _onInfo,
            tooltip: _tr('معلومات', 'معلومات', 'How it works'),
          ),
        ],
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                children: [
                  // ---- Golden pig ----
                  Center(
                    child: Container(
                      width: 132,
                      height: 132,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFFFEF08A),
                            Color(0xFFFACC15),
                            Color(0xFFCA8A04),
                          ],
                        ),
                        boxShadow: KivooTheme.glow(
                          KivooTheme.goldCoin,
                          alpha: 0.45,
                          blur: 28,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Text('🐷', style: TextStyle(fontSize: 64)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    _full
                        ? _tr(
                            'حصالتك اتملت! اكسرها دلوقتي!',
                            'حصالتك امتلأت! اكسرها الآن!',
                            'Your Piggy Bank is full! Break it now!',
                          )
                        : _piggy > 0
                            ? _tr(
                                'حصالتك بتتملي… كمّل لعب!',
                                'حصالتك تمتلئ… واصل اللعب!',
                                'Your Piggy Bank is filling up… keep playing!',
                              )
                            : _tr(
                                'حصالتك فاضية — العب ماتشات عشان تملاها!',
                                'حصالتك فارغة — العب مباريات لملئها!',
                                'Your Piggy Bank is empty — play matches to fill it!',
                              ),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: ink,
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 6),
                  if (_expired)
                    Text(
                      _tr(
                        'الحصالة اللي فاتت خلص وقتها والكوينز ضاعت — ابدأ تحويش من جديد!',
                        'انتهت صلاحية الحصالة السابقة وضاعت الكوينز — ابدأ الادخار من جديد!',
                        'Your last piggy ran out of time and its coins were lost — start saving again!',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFFFB7185),
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.5,
                      ),
                    ),
                  const SizedBox(height: 18),

                  // ---- Saved amount ----
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: dark
                          ? Colors.white.withValues(alpha: 0.05)
                          : Colors.black.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(KivooTheme.rXl),
                      border: Border.all(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          _tr('أنت حوشّت:', 'لقد ادخرت:', 'YOU HAVE SAVED:'),
                          style: TextStyle(
                            color: muted,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '$_piggy 🪙',
                          style: TextStyle(
                            color: KivooTheme.goldCoin,
                            fontSize: 34,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '+$vipForSaved VIP Points',
                          style: const TextStyle(
                            color: Color(0xFFE879F9),
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            'نقاط VIP بتاعتك دلوقتي: $_vipPoints',
                            'نقاط VIP لديك الآن: $_vipPoints',
                            'Your VIP Points now: $_vipPoints',
                          ),
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                        const SizedBox(height: 14),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: (_piggy / PoolWalletService.piggyCap)
                                .clamp(0.0, 1.0),
                            minHeight: 10,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.12),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFFACC15),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _tr(
                            '$_piggy / ${PoolWalletService.piggyCap} 🪙',
                            '$_piggy / ${PoolWalletService.piggyCap} 🪙',
                            '$_piggy / ${PoolWalletService.piggyCap} 🪙',
                          ),
                          style: TextStyle(
                            color: muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // ---- Expiry countdown (full piggy only) ----
                  if (_full && _deadlineMs != null)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFB7185).withValues(alpha: 0.12),
                        borderRadius:
                            BorderRadius.circular(KivooTheme.rLg),
                        border: Border.all(
                          color:
                              const Color(0xFFFB7185).withValues(alpha: 0.4),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Text('⏰', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _tr(
                                'متضيعش كوينزاتك! الحصالة هتختفي خلال: $_countdown',
                                'لا تخسر كوينزاتك! الحصالة ستختفي خلال: $_countdown',
                                'Don\'t lose your coins! Piggy Bank goes away in: $_countdown',
                              ),
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (_full && _deadlineMs != null)
                    const SizedBox(height: 16),
                  if (!_full && _piggy > 0)
                    Text(
                      _tr(
                        'كمّل ماتشات عشان تملاها — كل ما مستواك يعلى، الحصالة بتتملي أسرع!',
                        'واصل المباريات لملئها — كلما ارتفع مستواك، امتلأت الحصالة أسرع!',
                        'Keep playing to fill it — the higher your tier, the faster it fills!',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  if (!_full && _piggy > 0) const SizedBox(height: 16),

                  // ---- Break button (real money only) ----
                  if (_piggy > 0)
                    SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: FilledButton(
                        onPressed: _buying ? null : _onBreak,
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.goldCoin,
                          foregroundColor: const Color(0xFF201600),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(KivooTheme.rLg),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        child: _buying
                            ? const SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 3,
                                  color: Color(0xFF201600),
                                ),
                              )
                            : Text(
                                '🔨 ${_tr('اكسر الحصالة', 'اكسر الحصالة', 'Break it')} — ${PoolStoreService.instance.priceLabel(kPoolPiggyBreakProduct)}',
                              ),
                      ),
                    ),
                  if (_piggy > 0) const SizedBox(height: 8),
                  if (_piggy > 0)
                    Text(
                      _tr(
                        'الكسر بفلوس حقيقية من المتجر — السعر اللي فوق هو السعر الحقيقي.',
                        'الكسر بأموال حقيقية من المتجر — السعر أعلاه هو السعر الحقيقي.',
                        'Breaking is a real-money store purchase — the price above is the real price.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: muted, fontSize: 11),
                    ),
                ],
              ),
      ),
    );
  }
}

class _InfoStep extends StatelessWidget {
  const _InfoStep({
    required this.dark,
    required this.number,
    required this.text,
  });

  final bool dark;
  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: Color(0xFFFACC15),
            ),
            child: Text(
              number,
              style: const TextStyle(
                color: Color(0xFF201600),
                fontSize: 13,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: KivooTheme.ink(dark),
                fontSize: 14,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
