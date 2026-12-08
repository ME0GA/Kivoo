import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_rewards_view.dart';
import 'pool_shell.dart';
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
class PoolRewardsScreen extends StatefulWidget {
  const PoolRewardsScreen({
    super.key,
    required this.myUid,
    required this.myName,
    this.currentLanguage = 'en',
    this.isDarkMode = true,
    this.glow = PoolRewardsGlow.restrained,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Which of the two neon takes this screen wears: the restrained rim, or
  /// the loud one. The layout is the same either way.
  final PoolRewardsGlow glow;

  @override
  State<PoolRewardsScreen> createState() => _PoolRewardsScreenState();
}

class _PoolRewardsScreenState extends State<PoolRewardsScreen> {
  PoolGiftState _state = const PoolGiftState(day: 1, claimedToday: false);
  int _coins = 0;
  bool _loading = true;
  bool _busy = false;

  bool get _ar => widget.currentLanguage.toLowerCase().startsWith('ar');

  String _t(String ar, String en) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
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
    setState(() => _busy = true);
    final int? paid = await PoolDailyGiftService().claim();
    await _load();
    if (!mounted) return;
    setState(() => _busy = false);
    if (paid == null) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(_t('+$paid 🪙 في محفظتك', '+$paid 🪙 added to your wallet')),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    final double k = kitScale(metrics);
    return PoolScreenShell(
      metrics: metrics,
      // Her chrome, the hub's own widgets rather than copies of them.
      hubChrome: true,
      headerBand: 'header_band_rewards',
      hubCoins: _coins,
      dark: widget.isDarkMode,
      title: _t('المكافآت', 'Rewards'),
      onBack: () => Navigator.of(context).maybePop(),
      // Both built against the shell's own chrome scale, so the strip and the
      // panels sit on the same geometry as the band and the bar.
      chromeStripBuilder: (double ck) => PoolGiftWeekStrip(
        k: ck,
        day: _state.day,
        claimedToday: _state.claimedToday,
        glow: widget.glow,
      ),
      showBottomBar: true,
      currentDest: 'rewards',
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      chromeBodyBuilder: _loading
          ? null
          : (double ck) => PoolRewardsView(
              k: ck,
              day: _state.day,
              claimedToday: _state.claimedToday,
              busy: _busy,
              onClaim: _claim,
              glow: widget.glow,
            ),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink(),
    );
  }
}
