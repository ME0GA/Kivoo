import 'dart:async';
import '../widgets/offline_overlay.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_rewards_view.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_landscape.dart';
import 'pool_wallet.dart';

/// Where the player is in the week of gifts.
class PoolGiftState {
  const PoolGiftState({required this.day, required this.claimedToday});

  /// The day that can be claimed now, 1..7.
  final int day;
  final bool claimedToday;

  int get coins => kPoolGiftWeek[(day - 1).clamp(0, 6)].coins;
  bool get isBigPrize => kPoolGiftWeek[(day - 1).clamp(0, 6)].bigPrize;
}

/// The week of gifts, kept on the device the same way the shop's daily
/// rewards are: one claim per calendar day, the day after the one claimed
/// becomes claimable, and a missed day starts the week again.
///
/// The claim pays the day's coins into the real wallet, so the number on the
/// chip and the number in the wallet are the same fact.
class PoolDailyGiftService {
  static const String _lastClaimKey = 'pool_gift_last_claim_ms';
  static const String _claimedDayKey = 'pool_gift_claimed_day';

  static const int _dayMs = Duration.millisecondsPerDay;

  static int _midnight(DateTime t) =>
      DateTime(t.year, t.month, t.day).millisecondsSinceEpoch;

  Future<PoolGiftState> state({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    final int? lastMs = prefs.getInt(_lastClaimKey);
    final int claimedDay = prefs.getInt(_claimedDayKey) ?? 0;
    if (lastMs == null || claimedDay < 1) {
      return const PoolGiftState(day: 1, claimedToday: false);
    }
    final DateTime current = now ?? DateTime.now();
    final int today = _midnight(current);
    final int last = _midnight(DateTime.fromMillisecondsSinceEpoch(lastMs));
    final int days = ((today - last) / _dayMs).round();
    if (days <= 0) {
      // Already claimed today.
      return PoolGiftState(day: claimedDay, claimedToday: true);
    }
    if (days == 1) {
      return PoolGiftState(day: claimedDay % 7 + 1, claimedToday: false);
    }
    // A day went by with nothing claimed: the week starts over.
    return const PoolGiftState(day: 1, claimedToday: false);
  }

  /// Claims the day that is claimable now and pays its coins into the wallet.
  /// Null when today is already claimed, so a double tap cannot pay twice.
  Future<int?> claim({DateTime? now}) async {
    final DateTime current = now ?? DateTime.now();
    final PoolGiftState s = await state(now: current);
    if (s.claimedToday) {
      return null;
    }
    final PoolGiftDay gift = kPoolGiftWeek[(s.day - 1).clamp(0, 6)];
    await PoolWalletService().addCoins(gift.coins);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_lastClaimKey, current.millisecondsSinceEpoch);
    await prefs.setInt(_claimedDayKey, s.day);
    return gift.coins;
  }
}

/// Muse's Rewards screen: the week of gifts under the header, today's gift
/// and the week's big prize beside the one button that pays.
/// Daily rewards in the Hub identity: the week of gifts as seven glass
/// day cards over the hub background, today's gift highlighted, the
/// day-7 big prize in gold. Same service and amounts as before.
class PoolRewardsScreen extends StatefulWidget {
  const PoolRewardsScreen({
    super.key,
    required this.myUid,
    required this.myName,
    this.currentLanguage = 'en',
    this.isDarkMode = true,
    this.glow = PoolRewardsGlow.restrained,
    this.debugSeeded = false,
    this.debugDay = 3,
    this.debugClaimed = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Kept for call-site compatibility; the glass design has one look.
  final PoolRewardsGlow glow;

  /// Render/test seams.
  final bool debugSeeded;
  final int debugDay;
  final bool debugClaimed;

  @override
  State<PoolRewardsScreen> createState() => _PoolRewardsScreenState();
}

class _PoolRewardsScreenState extends State<PoolRewardsScreen> {
  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  PoolGiftState _state = const PoolGiftState(day: 1, claimedToday: false);
  int _coins = 0;
  bool _loading = true;
  bool _busy = false;

  bool get _ar => widget.currentLanguage.toLowerCase().startsWith('ar') ||
      widget.currentLanguage.contains('عرب');

  String _t(String ar, String en) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
    if (widget.debugSeeded) {
      _state = PoolGiftState(
        day: widget.debugDay,
        claimedToday: widget.debugClaimed,
      );
      _coins = 12500;
      _loading = false;
      return;
    }
    unawaited(_load());
  }

  Future<void> _load() async {
    final PoolGiftState s = await PoolDailyGiftService().state();
    final int coins = await PoolWalletService().coins();
    if (!mounted) return;
    setState(() {
      _state = s;
      _coins = coins;
      _loading = false;
    });
  }

  Future<void> _claim() async {
    if (_busy) return;
    if (coinsNeedNet(context)) return;
    SoundManager.playClick();
    setState(() => _busy = true);
    final int? paid = await PoolDailyGiftService().claim();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (paid == null) return;
    AppBanner.show(
      context,
      _t('+$paid كوين في محفظتك 🎉', '+$paid coins added to your wallet 🎉'),
      type: AppBannerType.success,
    );
  }

  String _fmt(int v) {
    final s = '$v';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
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
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 34),
                  child: Column(
                    children: <Widget>[
                      _topBar(),
                      const SizedBox(height: 30),
                      Expanded(
                        child: _loading ? _skeleton() : _body(),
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

  Widget _topBar() {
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
              'REWARDS',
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
              _t('هدايا كل يوم', 'Daily gifts'),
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
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset('assets/hub/pill_coins.png', width: 24, height: 24),
              const SizedBox(width: 8),
              Text(
                _fmt(_coins),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _body() {
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              _t('أسبوع الهدايا', 'Gift week'),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 23,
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
            const SizedBox(width: 16),
            Text(
              _t('ادخل كل يوم وخد هديتك — لو فوّت يوم الأسبوع بيبدأ من الأول',
                  'Come back every day — miss a day and the week restarts'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < kPoolGiftWeek.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 16),
                Expanded(child: _dayCard(kPoolGiftWeek[i])),
              ],
            ],
          ),
        ),
        const SizedBox(height: 30),
        _claimBar(),
      ],
    );
  }

  Widget _dayCard(PoolGiftDay gift) {
    final today = gift.day == _state.day;
    final claimed = gift.day < _state.day ||
        (today && _state.claimedToday);
    final big = gift.bigPrize;
    return Opacity(
      opacity: claimed && !today ? 0.62 : 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 20),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22)
                  .withValues(alpha: today ? 0.52 : 0.42),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: today
                    ? _gold
                    : big
                        ? _gold.withValues(alpha: 0.55)
                        : Colors.white.withValues(alpha: 0.14),
                width: today ? 2 : 1,
              ),
            ),
            child: Column(
              children: <Widget>[
                Text(
                  _t('اليوم ${gift.day}', 'Day ${gift.day}'),
                  style: TextStyle(
                    color: today
                        ? _gold
                        : _softWhite.withValues(alpha: 0.65),
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const Spacer(),
                if (big)
                  Image.asset('assets/hub/mission_chest.png',
                      width: 150, height: 150)
                else
                  Image.asset('assets/hub/pill_coins.png',
                      width: 150, height: 150),
                const SizedBox(height: 22),
                Text(
                  _fmt(gift.coins),
                  style: TextStyle(
                    color: big ? _gold : _softWhite,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                Text(
                  _t('كوين', 'coins'),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.6),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (big) ...<Widget>[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: _gold.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(999),
                      border:
                          Border.all(color: _gold.withValues(alpha: 0.65)),
                    ),
                    child: Text(
                      _t('الجايزة الكبيرة', 'BIG PRIZE'),
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
                const Spacer(),
                if (claimed)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: <Widget>[
                      const Icon(Icons.check_circle_rounded,
                          color: _gold, size: 21),
                      const SizedBox(width: 7),
                      Text(
                        _t('استلمتها', 'Claimed'),
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.8),
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  )
                else if (today)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 6),
                    decoration: BoxDecoration(
                      color: _gold.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                      border:
                          Border.all(color: _gold.withValues(alpha: 0.8)),
                    ),
                    child: Text(
                      _t('النهاردة', 'TODAY'),
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.lock_rounded,
                    color: _softWhite.withValues(alpha: 0.4),
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _claimBar() {
    final claimed = _state.claimedToday;
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.fromLTRB(30, 22, 30, 22),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            children: <Widget>[
              Image.asset('assets/hub/box_crate.png', width: 64, height: 64),
              const SizedBox(width: 20),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      claimed
                          ? _t('استلمت هدية النهاردة ✓',
                              "Today's gift claimed ✓")
                          : _t(
                              'هدية النهاردة: ${_fmt(_state.coins)} كوين',
                              "Today's gift: ${_fmt(_state.coins)} coins",
                            ),
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      claimed
                          ? _t('تعالَ بكرة عشان هدية اليوم اللي بعده.',
                              'Come back tomorrow for the next day\'s gift.')
                          : _state.isBigPrize
                              ? _t('دي الجايزة الكبيرة بتاعة الأسبوع!',
                                  "This is the week's big prize!")
                              : _t('كمّل الأسبوع لحد الجايزة الكبيرة في اليوم السابع.',
                                  'Keep the streak to the big prize on day 7.'),
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.7),
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 280,
                child: FilledButton(
                  onPressed: claimed || _busy ? null : _claim,
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    disabledBackgroundColor:
                        Colors.white.withValues(alpha: 0.08),
                    disabledForegroundColor: _softWhite.withValues(alpha: 0.45),
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    claimed
                        ? _t('استلمتها ✓', 'Claimed ✓')
                        : _t('استلم الهدية', 'Claim gift'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 17,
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
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < 7; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: 16),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: BackdropFilter(
                      filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: const Color(0xFF140D22)
                              .withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                              color: Colors.white.withValues(alpha: 0.14)),
                        ),
                        child: Column(
                          children: <Widget>[
                            bar(80, 18),
                            const SizedBox(height: 30),
                            bar(84, 84),
                            const SizedBox(height: 24),
                            bar(90, 26),
                            const Spacer(),
                            bar(100, 20),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 30),
        bar(1528, 96),
      ],
    );
  }
}
