import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import 'pool_profile.dart';
import 'pool_store.dart';
import 'pool_wallet.dart';

/// VIP system (audit item 18 — V1 [10:49–10:50], V2 [00:03–00:11]).
///
/// VIP Points live in SharedPreferences under `pool_vip_points` — the
/// SAME key [PoolVipService] in pool_store.dart writes to, so points
/// from real-money packs and points from matches are one balance.
///
/// Levels follow the convention [PoolProfileService] already defines:
/// VIP 1 at 0 points, +1 level per 1,000 points (VIP 2 at 1,000,
/// VIP 3 at 2,000, … — no cap). The multiplier is the video's:
///
/// * Level 1 → ×1.0 (no bonus yet)
/// * Levels 2–4 → ×1.1 (the video's "250 × 1.1 VIP = 275" free spin)
/// * Level 5+ → ×1.25
///
/// Match-based points are a trickle on purpose (win +20, loss +5):
/// real-money purchases stay the main VIP driver — VIP is never a
/// free path to paid rewards. Purchase points come from
/// [recordPurchase], which the COORDINATOR wires into the store's
/// purchase-success path at integration (see the note on that method).
///
/// The hub calls [checkLevelUp] after matches/purchases; it grants the
/// level-up reward once per level and shows the level-up popup.
class PoolVip {
  /// Points key — deliberately the same literal [PoolVipService] uses
  /// (`pool_vip_points`), so both classes share one balance.
  static const _pointsKey = 'pool_vip_points';

  /// Highest VIP level the level-up popup + reward were already shown
  /// for. Defaults to 1 (a player who already banked points before
  /// this system existed gets their earned level rewards once, on the
  /// first [checkLevelUp] call after this ships).
  static const _highestLevelKey = 'pool_vip_highest_level';

  /// In-memory cache of the points balance, so the synchronous
  /// [vipMultiplier] getter always has a value. Refreshed by
  /// [refresh] and by every method that writes points. Starts at 0
  /// (VIP 1, ×1.0) until the first refresh — callers that need the
  /// exact value should `await PoolVip.refresh()` first (the hub does
  /// this on load).
  static int _cachedPoints = 0;

  /// Reloads the cached points from storage.
  static Future<void> refresh() async {
    final prefs = await SharedPreferences.getInstance();
    _cachedPoints = prefs.getInt(_pointsKey) ?? 0;
  }

  /// Current VIP Points balance.
  static Future<int> get points async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getInt(_pointsKey) ?? 0;
    _cachedPoints = value;
    return value;
  }

  /// Current VIP level (1 + points ~/ 1000 — the shared convention).
  static Future<int> get level async =>
      PoolProfileService.vipLevelForPoints(await points);

  /// Pure level math (testable): same formula as
  /// [PoolProfileService.vipLevelForPoints], kept here so callers of
  /// this file don't need the profile import for the formula.
  static int levelForPoints(int vipPoints) =>
      PoolProfileService.vipLevelForPoints(vipPoints);

  /// Pure multiplier math (testable).
  static double multiplierForLevel(int vipLevel) {
    if (vipLevel >= 5) return 1.25;
    if (vipLevel >= 2) return 1.1;
    return 1.0;
  }

  /// The player's current coin multiplier (×1.0 / ×1.1 / ×1.25).
  /// Synchronous by design — other workers read it in hot paths
  /// (match payout, free-spin result). It reflects the cached points;
  /// call [refresh] (or any [recordMatch]/[recordPurchase]) to update
  /// the cache after the balance changes elsewhere.
  static double get vipMultiplier =>
      multiplierForLevel(levelForPoints(_cachedPoints));

  /// VIP Points a real-money purchase of [egpAmount] is worth.
  /// Matches the store's own pack table exactly when the amount is a
  /// known pack price (260 @ 49.99 … 26,000 @ 2,499.99 — bigger packs
  /// pay more points per EGP); unknown amounts fall back to the base
  /// rate of ~5.2 points per EGP.
  static int pointsForPurchase(double egpAmount) {
    for (final p in kPoolStoreProducts) {
      if ((p.egpPrice - egpAmount).abs() < 0.001 && p.vipPoints > 0) {
        return p.vipPoints;
      }
    }
    return (egpAmount * 5.2).round();
  }

  /// Records a finished match's VIP Points: win +20, loss +5, plus
  /// +1 per 5,000 coins won (max +10) on a win.
  static Future<void> recordMatch({
    required bool won,
    required int coinsWon,
  }) async {
    var gained = won ? 20 : 5;
    if (won && coinsWon > 0) {
      gained += (coinsWon ~/ 5000).clamp(0, 10);
    }
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_pointsKey) ?? 0) + gained;
    await prefs.setInt(_pointsKey, total);
    _cachedPoints = total;
  }

  /// Records the VIP Points for a completed real-money purchase.
  ///
  /// COORDINATOR NOTE — wire this in exactly ONCE, and do NOT stack
  /// it on top of the store's own grant: [PoolStoreService._grant]
  /// already adds `product.vipPoints` for coin/cash packs. At
  /// integration, replace that `addVipPoints` call with
  /// `PoolVip.recordPurchase(product.egpPrice)` (same totals — this
  /// method reads the same pack table), or leave the store as-is and
  /// don't call this from the purchase path. Calling both would grant
  /// every purchase's VIP Points twice.
  static Future<void> recordPurchase(double egpAmount) async {
    if (egpAmount <= 0) return;
    final gained = pointsForPurchase(egpAmount);
    final total = await PoolVipService().addVipPoints(gained);
    _cachedPoints = total;
  }

  /// The level-up reward for reaching [vipLevel] (Kivoo-original
  /// values — the video shows VIP rewards exist but never shows the
  /// per-level table, so these are ours).
  static PoolVipReward vipRewardForLevel(int vipLevel) {
    switch (vipLevel) {
      case 2:
        return const PoolVipReward(coins: 2500);
      case 3:
        return const PoolVipReward(coins: 5000);
      case 4:
        return const PoolVipReward(cash: 10);
      case 5:
        return const PoolVipReward(coins: 10000);
      case 6:
        return const PoolVipReward(cash: 25);
      case 7:
        return const PoolVipReward(coins: 25000);
      case 8:
        return const PoolVipReward(cash: 50);
      case 9:
        return const PoolVipReward(coins: 50000);
      case 10:
        return const PoolVipReward(cash: 100);
      default:
        // Level 11+: a steady reward, never nothing.
        return const PoolVipReward(coins: 10000, cash: 10);
    }
  }

  /// Checks for a VIP level-up: grants the level-up reward once per
  /// newly reached level and shows the level-up popup. Safe to call
  /// after every match and purchase — a no-op when the level hasn't
  /// changed. Called from the hub by another worker.
  static Future<void> checkLevelUp(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final currentPoints = prefs.getInt(_pointsKey) ?? 0;
    _cachedPoints = currentPoints;
    final currentLevel = levelForPoints(currentPoints);
    final shownLevel = prefs.getInt(_highestLevelKey) ?? 1;
    if (currentLevel <= shownLevel) return;

    var rewardCoins = 0;
    var rewardCash = 0;
    for (var l = shownLevel + 1; l <= currentLevel; l++) {
      final reward = vipRewardForLevel(l);
      rewardCoins += reward.coins;
      rewardCash += reward.cash;
    }
    final wallet = PoolWalletService();
    if (rewardCoins > 0) {
      await wallet.addCoins(rewardCoins, toPiggy: false);
    }
    if (rewardCash > 0) await wallet.addCash(rewardCash);
    await prefs.setInt(_highestLevelKey, currentLevel);
    if (!context.mounted) return;
    // Fire-and-forget: the reward is already granted above, and the
    // caller must not block until the player dismisses the popup —
    // checkLevelUp returns once the grant is done, with the popup
    // showing on top. (Awaiting the dialog here left callers hanging
    // behind an open popup.)
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E1B2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KivooTheme.rLg),
          side: const BorderSide(color: Color(0xFF8B5CF6), width: 2),
        ),
        title: Text(
          '👑 VIP $currentLevel!',
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 22,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'You leveled up your VIP!',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.85),
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'مبروك! مستواك في الـ VIP زاد 🎉',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              'Coin multiplier: ×${multiplierForLevel(currentLevel)}',
              style: const TextStyle(
                color: Color(0xFFFACC15),
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Level reward: ${_rewardLabel(rewardCoins, rewardCash)}',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B5CF6),
              foregroundColor: Colors.white,
            ),
            child: const Text(
              'Awesome! • تمام 👑',
              style: TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
      ),
    );
  }

  static String _rewardLabel(int coins, int cash) {
    final parts = <String>[];
    if (coins > 0) parts.add('$coins 🪙');
    if (cash > 0) parts.add('$cash 💎');
    return parts.isEmpty ? '—' : parts.join(' + ');
  }
}

/// A VIP level-up reward: coins and/or cash.
class PoolVipReward {
  const PoolVipReward({this.coins = 0, this.cash = 0});

  final int coins;
  final int cash;

  String get label {
    final parts = <String>[];
    if (coins > 0) parts.add('$coins 🪙');
    if (cash > 0) parts.add('$cash 💎');
    return parts.isEmpty ? '—' : parts.join(' + ');
  }
}
