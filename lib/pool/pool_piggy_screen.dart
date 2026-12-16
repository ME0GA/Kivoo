import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_landscape.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';
import 'pool_wallet_cubit.dart';

/// The Piggy Bank (الحصالة) in the Hub identity: landscape, frosted-glass
/// panels over the hub plate, gold/violet, Cinzel display + Cairo body.
/// Saved amount hero, progress to the cap, VIP Points earned by breaking
/// it, the 24h "don't lose your coins" countdown, the 3-step info popup,
/// and the BREAK button.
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
  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _softWhite = Color(0xFFF3EFFF);
  static const Color _rose = Color(0xFFFB7185);

  final _vip = PoolVipService();
  // Piggy balance + deadline live in WalletCubit (app root).
  int get _piggy => context.read<WalletCubit>().state.piggy;
  int? get _deadlineMs => context.read<WalletCubit>().state.piggyDeadlineMs;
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
      milliseconds: _deadlineMs! - DateTime.now().millisecondsSinceEpoch,
    );
    return PoolWalletService.formatCountdown(remaining);
  }

  String _comma(int n) {
    final String s = n.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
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
    final expired = await context.read<WalletCubit>().expirePiggyIfNeeded();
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
    final result = await PoolStoreService.instance.buy(kPoolPiggyBreakProduct);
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
              ? _tr(
                  'الشراء فشل، حاول تاني',
                  'فشل الشراء، حاول مرة أخرى',
                  'Purchase failed, try again',
                )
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
          _tr(
            'إزاي الحصالة بتتملي؟',
            'كيف تمتلئ الحصالة؟',
            'How does the Piggy Bank fill?',
          ),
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

  // ---- chrome --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // Watch so the piggy balance/deadline getters stay live.
    context.watch<WalletCubit>();
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.png', fit: BoxFit.cover),
            ColoredBox(color: const Color(0xFF0B0805).withValues(alpha: 0.34)),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(44, 32, 44, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _header(),
                      const SizedBox(height: 24),
                      Expanded(
                        child: _loading
                            ? const Center(
                                child: CircularProgressIndicator(color: _gold),
                              )
                            : _body(),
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

  Widget _header() {
    return Row(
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
              width: 56,
              height: 56,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 20),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'PIGGY BANK',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
                height: 1,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _tr(
                'الحصالة — تحويشة من كل مكسب',
                'الحصالة — ادخار من كل ربح',
                'Savings from every win',
              ),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _gold.withValues(alpha: 0.55)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: _onInfo,
            child: SizedBox(
              width: 56,
              height: 56,
              child: Tooltip(
                message: _tr('معلومات', 'معلومات', 'How it works'),
                child: const Icon(
                  Icons.info_outline_rounded,
                  color: _gold,
                  size: 27,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _panel({required Widget child, EdgeInsets? padding, Color? border}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: border ?? Colors.white.withValues(alpha: 0.14),
              width: border == null ? 1.1 : 1.4,
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  // ---- body ----------------------------------------------------------------

  Widget _body() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(flex: 11, child: _hero()),
        const SizedBox(width: 22),
        Expanded(flex: 9, child: _side()),
      ],
    );
  }

  /// The saved amount, big, over the real coin artwork, with the road to
  /// the cap under it. No piggy artwork exists in the assets, so the coins
  /// themselves are the picture.
  Widget _hero() {
    final double fraction = (_piggy / PoolWalletService.piggyCap).clamp(
      0.0,
      1.0,
    );
    return _panel(
      border: _gold.withValues(alpha: 0.55),
      padding: const EdgeInsets.fromLTRB(40, 30, 40, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: Center(
              child: Container(
                width: 300,
                height: 300,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: _gold, width: 2),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: _gold.withValues(alpha: 0.35),
                      blurRadius: 44,
                      spreadRadius: 4,
                    ),
                  ],
                ),
                child: ClipOval(
                  child: Image.asset(
                    'assets/pool/real_coins.png',
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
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
            style: const TextStyle(
              color: Colors.white,
              fontSize: 25,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (_expired) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              _tr(
                'الحصالة اللي فاتت خلص وقتها والكوينز ضاعت — ابدأ تحويش من جديد!',
                'انتهت صلاحية الحصالة السابقة وضاعت الكوينز — ابدأ الادخار من جديد!',
                'Your last piggy ran out of time and its coins were lost — start saving again!',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: _rose,
                fontSize: 16,
                fontWeight: FontWeight.w800,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 18),
          Text(
            _tr('أنت حوشّت:', 'لقد ادخرت:', 'YOU HAVE SAVED:'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.62),
              fontSize: 16,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                _comma(_piggy),
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 76,
                  fontWeight: FontWeight.w900,
                  height: 1.05,
                ),
              ),
              const SizedBox(width: 14),
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Image.asset(
                  'assets/pool/real_coins.png',
                  width: 44,
                  height: 44,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              height: 16,
              color: Colors.white.withValues(alpha: 0.12),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: fraction,
                  child: Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[Color(0xFFFACC15), _gold],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Text(
                '${_comma(_piggy)} / ${_comma(PoolWalletService.piggyCap)}',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.65),
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              Text(
                '${(fraction * 100).round()}%',
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// VIP, the deadline or the fill hint, how it fills, and the break
  /// button with its real price.
  Widget _side() {
    final int vipForSaved = PoolVipService.vipPointsForPiggy(_piggy);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _panel(
          padding: const EdgeInsets.fromLTRB(30, 24, 30, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 54,
                    height: 54,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _violet.withValues(alpha: 0.22),
                      border: Border.all(color: _violet.withValues(alpha: 0.6)),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_rounded,
                      color: _gold,
                      size: 27,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '+$vipForSaved VIP Points',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            color: Color(0xFFE879F9),
                            fontSize: 28,
                            fontWeight: FontWeight.w900,
                            height: 1.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _tr(
                            'نقاط VIP اللي هتاخدها لما تكسرها',
                            'نقاط VIP التي ستحصل عليها عند كسرها',
                            'VIP Points you get when you break it',
                          ),
                          style: TextStyle(
                            color: _softWhite.withValues(alpha: 0.62),
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                height: 1.2,
                color: Colors.white.withValues(alpha: 0.12),
              ),
              const SizedBox(height: 14),
              Text(
                _tr(
                  'نقاط VIP بتاعتك دلوقتي: $_vipPoints',
                  'نقاط VIP لديك الآن: $_vipPoints',
                  'Your VIP Points now: $_vipPoints',
                ),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.75),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        if (_full && _deadlineMs != null) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
            decoration: BoxDecoration(
              color: _rose.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _rose.withValues(alpha: 0.55)),
            ),
            child: Row(
              children: <Widget>[
                const Icon(Icons.timer_rounded, color: _rose, size: 30),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    _tr(
                      'متضيعش كوينزاتك! الحصالة هتختفي خلال: $_countdown',
                      'لا تخسر كوينزاتك! الحصالة ستختفي خلال: $_countdown',
                      'Don\'t lose your coins! Piggy Bank goes away in: $_countdown',
                    ),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
        ] else if (!_full && _piggy > 0) ...<Widget>[
          _panel(
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
            child: Text(
              _tr(
                'كمّل ماتشات عشان تملاها — كل ما مستواك يعلى، الحصالة بتتملي أسرع!',
                'واصل المباريات لملئها — كلما ارتفع مستواك، امتلأت الحصالة أسرع!',
                'Keep playing to fill it — the higher your tier, the faster it fills!',
              ),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.8),
                fontSize: 17,
                fontWeight: FontWeight.w700,
                height: 1.55,
              ),
            ),
          ),
          const SizedBox(height: 18),
        ],
        Expanded(child: _howItFills()),
        if (_piggy > 0) ...<Widget>[
          const SizedBox(height: 18),
          _breakButton(),
          const SizedBox(height: 10),
          Text(
            _tr(
              'الكسر بفلوس حقيقية من المتجر — السعر اللي فوق هو السعر الحقيقي.',
              'الكسر بأموال حقيقية من المتجر — السعر أعلاه هو السعر الحقيقي.',
              'Breaking is a real-money store purchase — the price above is the real price.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.55),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ],
    );
  }

  Widget _howItFills() {
    Widget step(String number, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: _gold,
            ),
            child: Text(
              number,
              style: const TextStyle(
                color: Color(0xFF201600),
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                text,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.85),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return _panel(
      padding: const EdgeInsets.fromLTRB(30, 24, 30, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            _tr(
              'إزاي الحصالة بتتملي؟',
              'كيف تمتلئ الحصالة؟',
              'How does the Piggy Bank fill?',
            ),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          step(
            '1',
            _tr(
              'العب ماتشات بلياردو واكسب كوينز',
              'العب مباريات بلياردو واربح كوينز',
              'Play pool matches and win coins',
            ),
          ),
          step(
            '2',
            _tr(
              'جزء من كل مكسب بيتحوّش في الحصالة',
              'جزء من كل ربح يُدَّخر في الحصالة',
              'A share of every win goes into the Piggy Bank',
            ),
          ),
          step(
            '3',
            _tr(
              'لما تتملي، اكسرها وخد كل اللي حوشّته + نقاط VIP',
              'عندما تمتلئ، اكسرها واحصل على كل ما ادخرته + نقاط VIP',
              'When it is full, break it and take all your savings + VIP Points',
            ),
          ),
          const Spacer(),
          Text(
            _tr(
              'المستويات الأعلى بتملّي الحصالة أسرع!',
              'المستويات الأعلى تملأ الحصالة أسرع!',
              'Higher tiers fill the Piggy Bank faster!',
            ),
            style: const TextStyle(
              color: _gold,
              fontSize: 16,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _tr(
              'لو الحصالة اتملت ومكسرتهاش خلال 24 ساعة، الكوينز اللي فيها بتضيع.',
              'إذا امتلأت الحصالة ولم تكسرها خلال 24 ساعة، تضيع الكوينز التي فيها.',
              'If the piggy is full and you don\'t break it within 24 hours, the coins inside are lost.',
            ),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.55),
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              height: 1.55,
            ),
          ),
        ],
      ),
    );
  }

  /// The break button: real money only, the store's own price label
  /// (EGP 99.99 before publishing), never a free break.
  Widget _breakButton() {
    return GestureDetector(
      onTap: _buying ? null : _onBreak,
      child: Container(
        height: 76,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _gold,
          borderRadius: BorderRadius.circular(18),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: _gold.withValues(alpha: 0.35),
              blurRadius: 24,
              spreadRadius: 1,
            ),
          ],
        ),
        child: _buying
            ? const SizedBox(
                width: 30,
                height: 30,
                child: CircularProgressIndicator(
                  strokeWidth: 3.5,
                  color: Color(0xFF201600),
                ),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  const Icon(
                    Icons.handyman_rounded,
                    size: 28,
                    color: Color(0xFF201600),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_tr('اكسر الحصالة', 'اكسر الحصالة', 'Break it')} — ${PoolStoreService.instance.priceLabel(kPoolPiggyBreakProduct)}',
                    style: const TextStyle(
                      color: Color(0xFF201600),
                      fontSize: 23,
                      fontWeight: FontWeight.w900,
                    ),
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
