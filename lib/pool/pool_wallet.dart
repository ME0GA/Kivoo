import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/connectivity_service.dart';

/// The pool world's own wallet (stage 2, LOCAL ONLY).
///
/// Pool coins (🪙) and pool cash (💎) live in SharedPreferences, NOT in
/// the Kivoo Firestore economy. Reason: the live firestore.rules deny
/// client writes to `coins` / `gems` on `users/{uid}` except through the
/// bounded direct-fallback transactions in EconomyService, and the pool
/// shop would need a whole new bounded-write shape in the rules. That
/// shape lands with the server-side economy (Blaze, just before
/// publishing) — until then the pool wallet is local, fully playable,
/// and the hub says so in the report. Nothing here ever touches
/// Firestore, so nothing here can break the live economy.
///
/// Sources (stage 2): match wins vs AI, Daily Missions, Pool Pass
/// rewards, Victory Boxes, Trophy Road milestones, Free Rewards, the
/// Piggy Bank. Sinks: cues, boxes (instant open / buy), social items,
/// Pool Pass premium, unlocking the 4th mission slot.
/// Broadcasts this device's coin total every time it changes, so a pill that
/// shows the total follows a claim or a purchase on the same screen instead
/// of waiting for the screen to be rebuilt.
class PoolWalletTicker extends ChangeNotifier {
  int? _coins;

  /// The last total this device published, or null before anything has.
  int? get coins => _coins;

  void publish(int coins) {
    _coins = coins;
    notifyListeners();
  }
}

class PoolWalletService {
  PoolWalletService({ConnectivityService? connectivity})
    : _connectivity = connectivity ?? ConnectivityService.instance;

  final ConnectivityService _connectivity;
  static const _coinsKey = 'pool_wallet_coins';

  /// The one channel the coin total is published on; anything showing the
  /// total listens here rather than polling.
  static final PoolWalletTicker ticker = PoolWalletTicker();
  static const _cashKey = 'pool_wallet_cash';
  static const _piggyKey = 'pool_wallet_piggy';
  static const _tokensKey = 'pool_wallet_holiday_tokens';
  static const _grantedKey = 'pool_wallet_starter_granted';

  /// Deadline (ms since epoch) after which a FULL Piggy Bank goes away.
  /// Set the first time the piggy becomes full; cleared on claim/expiry.
  static const _piggyDeadlineKey = 'pool_wallet_piggy_deadline_ms';

  /// Starter grant for a first-time pool player, so the economy is
  /// playable immediately (enough for a cue or two, not a fortune).
  static const int starterCoins = 5000;
  /// Hardening caps (2026-12-21 security round): no single grant may
  /// exceed the largest legitimate grant (2.5M store pack), and a
  /// tampered/negative stored balance is clamped on read. This bounds
  /// local tampering; it is NOT server authority (see docs/security).
  static const int maxSingleGrant = 10000000;
  static const int maxBalance = 100000000;
  static const int starterCash = 25;

  /// A full Piggy Bank must be broken within this long, or its coins
  /// are lost — the video's rule ("Don't lose your coins! Piggy Bank
  /// goes away in: …").
  static const Duration piggyFullLifetime = Duration(hours: 24);

  /// Piggy Bank: this share of every coin earning goes to the piggy.
  /// Base rate (Bronze league); higher leagues fill faster — see
  /// [piggyShareForTrophies].
  static const double piggyShare = 0.05;

  /// Piggy Bank capacity; the hub shows "FULL!" at this amount.
  /// Raised 10,000 → 175,000: the videos show 152k/175k saved, so the
  /// old cap made the video's numbers unreachable.
  static const int piggyCap = 175000;

  /// Piggy share by league (trophies — same thresholds as
  /// [poolLeagueForTrophies]: Bronze <200, Silver <500, Gold <1000,
  /// Platinum 1000+). The thresholds are duplicated here on purpose so
  /// this file stays import-free of the leaderboard (no import cycle).
  /// "Higher tiers fill the Piggy Bank faster!" (video rule).
  static double piggyShareForTrophies(int trophies) {
    if (trophies >= 1000) return 0.15; // Platinum: 5% + 10%
    if (trophies >= 500) return 0.10; // Gold: 5% + 5%
    if (trophies >= 200) return 0.07; // Silver: 5% + 2%
    return piggyShare; // Bronze: 5%
  }

  /// "HH:MM:SS" countdown text for the piggy screen.
  static String formatCountdown(Duration remaining) {
    final total = remaining.inSeconds < 0 ? 0 : remaining.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}';
  }

  Future<int> coins() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_coinsKey) ?? 0).clamp(0, maxBalance);
  }

  Future<int> cash() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_cashKey) ?? 0;
  }

  /// Holiday tokens (seasonal event currency): earned from Victory
  /// Boxes and events, spent in the seasonal shop. Local only, like
  /// coins/cash — never touched by Firestore.
  Future<int> tokens() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_tokensKey) ?? 0;
  }

  Future<int> addTokens(int amount) async {
    if (amount <= 0) return tokens();
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_tokensKey) ?? 0) + amount;
    await prefs.setInt(_tokensKey, total);
    return total;
  }

  Future<bool> spendTokens(int amount) async {
    if (amount <= 0) return true;
    final prefs = await SharedPreferences.getInstance();
    final balance = prefs.getInt(_tokensKey) ?? 0;
    if (balance < amount) return false;
    await prefs.setInt(_tokensKey, balance - amount);
    return true;
  }

  Future<int> piggy() async {
    await expirePiggyIfNeeded();
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_piggyKey) ?? 0;
  }

  /// The full-piggy deadline (ms since epoch), or null when the piggy
  /// is not full / has no deadline yet.
  Future<int?> piggyDeadlineMs() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_piggyDeadlineKey);
  }

  /// Time left before a full piggy goes away, or null when no deadline
  /// is running.
  Future<Duration?> piggyTimeLeft() async {
    final deadline = await piggyDeadlineMs();
    if (deadline == null) return null;
    return Duration(
      milliseconds: deadline - DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// True when a full piggy's deadline has passed (coins about to be
  /// lost). Does not mutate — call [expirePiggyIfNeeded] to apply it.
  Future<bool> isPiggyExpired() async {
    final deadline = await piggyDeadlineMs();
    if (deadline == null) return false;
    return DateTime.now().millisecondsSinceEpoch > deadline;
  }

  /// Applies the expiry rule: when a full piggy's deadline has passed,
  /// the piggy resets to 0 (coins lost — the video's rule) and the
  /// deadline clears. Also backfills a deadline for a piggy that is
  /// already full but has none (e.g. filled before this rule existed).
  /// Returns true when the piggy expired and was reset. Call this from
  /// the piggy screen and on hub load; [piggy] also calls it, so any
  /// read sees the post-expiry value.
  Future<bool> expirePiggyIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    final amount = prefs.getInt(_piggyKey) ?? 0;
    final deadline = prefs.getInt(_piggyDeadlineKey);
    final now = DateTime.now().millisecondsSinceEpoch;
    if (deadline != null && now > deadline) {
      await prefs.setInt(_piggyKey, 0);
      await prefs.remove(_piggyDeadlineKey);
      return true;
    }
    if (amount >= piggyCap && deadline == null) {
      await prefs.setInt(
        _piggyDeadlineKey,
        now + piggyFullLifetime.inMilliseconds,
      );
    }
    return false;
  }

  /// Arms the full-piggy deadline the first time the piggy becomes
  /// full (called from [addCoins]).
  Future<void> _armDeadlineIfFull(SharedPreferences prefs) async {
    final amount = prefs.getInt(_piggyKey) ?? 0;
    if (amount >= piggyCap &&
        prefs.getInt(_piggyDeadlineKey) == null) {
      await prefs.setInt(
        _piggyDeadlineKey,
        DateTime.now().millisecondsSinceEpoch +
            piggyFullLifetime.inMilliseconds,
      );
    }
  }

  /// Grants the starter purse once. Returns true when it granted.
  Future<bool> grantStarterIfNeeded() async {
    // Economy guard: no coin grant while offline (deferred, not lost:
    // the granted flag is not set, so it lands on a later online launch).
    if (!_connectivity.isOnline) return false;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_grantedKey) ?? false) return false;
    await prefs.setBool(_grantedKey, true);
    final int total = (prefs.getInt(_coinsKey) ?? 0) + starterCoins;
    await prefs.setInt(_coinsKey, total);
    await prefs.setInt(_cashKey, (prefs.getInt(_cashKey) ?? 0) + starterCash);
    ticker.publish(total);
    return true;
  }

  /// Adds coins; a share goes to the Piggy Bank (unless [toPiggy] is
  /// false — e.g. the piggy claim itself, or a refund). The share is
  /// tier-based: the player's league (read from the same `pool_trophies`
  /// prefs key the leaderboard uses — no import, no cycle) fills the
  /// piggy faster at higher tiers (see [piggyShareForTrophies]).
  Future<int> addCoins(
    int amount, {
    bool toPiggy = true,
    bool allowOffline = false,
  }) async {
    if (amount <= 0 || amount > maxSingleGrant) return coins();
    // Economy guard: coins are never awarded or queued offline.
    // allowOffline is only for paid grants that must land (IAP/piggy).
    if (!allowOffline && !_connectivity.isOnline) {
      return coins();
    }
    final prefs = await SharedPreferences.getInstance();
    final total = ((prefs.getInt(_coinsKey) ?? 0).clamp(0, maxBalance) + amount).clamp(0, maxBalance);
    await prefs.setInt(_coinsKey, total);
    ticker.publish(total);
    if (toPiggy) {
      final share = piggyShareForTrophies(prefs.getInt('pool_trophies') ?? 0);
      final piggyAmount = (amount * share).floor();
      final piggyTotal = prefs.getInt(_piggyKey) ?? 0;
      await prefs.setInt(
        _piggyKey,
        (piggyTotal + piggyAmount).clamp(0, piggyCap),
      );
      await _armDeadlineIfFull(prefs);
    }
    return total;
  }

  Future<int> addCash(int amount, {bool allowOffline = false}) async {
    if (amount <= 0) return cash();
    if (!allowOffline && !_connectivity.isOnline) {
      return cash();
    }
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_cashKey) ?? 0) + amount;
    await prefs.setInt(_cashKey, total);
    return total;
  }

  /// Spends coins. Returns false (and spends nothing) when the balance
  /// is too low.
  Future<bool> spendCoins(int amount) async {
    if (amount <= 0) return true;
    if (!_connectivity.isOnline) return false;
    final prefs = await SharedPreferences.getInstance();
    final balance = prefs.getInt(_coinsKey) ?? 0;
    if (balance < amount) return false;
    await prefs.setInt(_coinsKey, balance - amount);
    ticker.publish(balance - amount);
    return true;
  }

  /// Spends cash. Returns false (and spends nothing) when the balance
  /// is too low.
  Future<bool> spendCash(int amount) async {
    if (amount <= 0) return true;
    if (!_connectivity.isOnline) return false;
    final prefs = await SharedPreferences.getInstance();
    final balance = prefs.getInt(_cashKey) ?? 0;
    if (balance < amount) return false;
    await prefs.setInt(_cashKey, balance - amount);
    return true;
  }

  /// Claims the Piggy Bank: moves its whole balance into coins.
  /// Returns the claimed amount (0 when empty). Also clears the
  /// full-piggy deadline (a broken piggy has nothing left to expire).
  Future<int> claimPiggy() async {
    final prefs = await SharedPreferences.getInstance();
    final amount = prefs.getInt(_piggyKey) ?? 0;
    if (amount <= 0) return 0;
    await prefs.setInt(_piggyKey, 0);
    await prefs.remove(_piggyDeadlineKey);
    final int total = (prefs.getInt(_coinsKey) ?? 0) + amount;
    await prefs.setInt(_coinsKey, total);
    ticker.publish(total);
    return amount;
  }
}
