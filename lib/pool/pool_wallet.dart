import 'package:shared_preferences/shared_preferences.dart';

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
class PoolWalletService {
  static const _coinsKey = 'pool_wallet_coins';
  static const _cashKey = 'pool_wallet_cash';
  static const _piggyKey = 'pool_wallet_piggy';
  static const _grantedKey = 'pool_wallet_starter_granted';

  /// Starter grant for a first-time pool player, so the economy is
  /// playable immediately (enough for a cue or two, not a fortune).
  static const int starterCoins = 5000;
  static const int starterCash = 25;

  /// Piggy Bank: this share of every coin earning goes to the piggy.
  static const double piggyShare = 0.05;

  /// Piggy Bank capacity; the hub shows "FULL!" at this amount.
  static const int piggyCap = 10000;

  Future<int> coins() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_coinsKey) ?? 0;
  }

  Future<int> cash() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_cashKey) ?? 0;
  }

  Future<int> piggy() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_piggyKey) ?? 0;
  }

  /// Grants the starter purse once. Returns true when it granted.
  Future<bool> grantStarterIfNeeded() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_grantedKey) ?? false) return false;
    await prefs.setBool(_grantedKey, true);
    await prefs.setInt(
      _coinsKey,
      (prefs.getInt(_coinsKey) ?? 0) + starterCoins,
    );
    await prefs.setInt(_cashKey, (prefs.getInt(_cashKey) ?? 0) + starterCash);
    return true;
  }

  /// Adds coins; a share goes to the Piggy Bank (unless [toPiggy] is
  /// false — e.g. the piggy claim itself, or a refund).
  Future<int> addCoins(int amount, {bool toPiggy = true}) async {
    if (amount <= 0) return coins();
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_coinsKey) ?? 0) + amount;
    await prefs.setInt(_coinsKey, total);
    if (toPiggy) {
      final piggyAmount = (amount * piggyShare).floor();
      final piggyTotal = prefs.getInt(_piggyKey) ?? 0;
      await prefs.setInt(
        _piggyKey,
        (piggyTotal + piggyAmount).clamp(0, piggyCap),
      );
    }
    return total;
  }

  Future<int> addCash(int amount) async {
    if (amount <= 0) return cash();
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_cashKey) ?? 0) + amount;
    await prefs.setInt(_cashKey, total);
    return total;
  }

  /// Spends coins. Returns false (and spends nothing) when the balance
  /// is too low.
  Future<bool> spendCoins(int amount) async {
    if (amount <= 0) return true;
    final prefs = await SharedPreferences.getInstance();
    final balance = prefs.getInt(_coinsKey) ?? 0;
    if (balance < amount) return false;
    await prefs.setInt(_coinsKey, balance - amount);
    return true;
  }

  /// Spends cash. Returns false (and spends nothing) when the balance
  /// is too low.
  Future<bool> spendCash(int amount) async {
    if (amount <= 0) return true;
    final prefs = await SharedPreferences.getInstance();
    final balance = prefs.getInt(_cashKey) ?? 0;
    if (balance < amount) return false;
    await prefs.setInt(_cashKey, balance - amount);
    return true;
  }

  /// Claims the Piggy Bank: moves its whole balance into coins.
  /// Returns the claimed amount (0 when empty).
  Future<int> claimPiggy() async {
    final prefs = await SharedPreferences.getInstance();
    final amount = prefs.getInt(_piggyKey) ?? 0;
    if (amount <= 0) return 0;
    await prefs.setInt(_piggyKey, 0);
    await prefs.setInt(
      _coinsKey,
      (prefs.getInt(_coinsKey) ?? 0) + amount,
    );
    return amount;
  }
}
