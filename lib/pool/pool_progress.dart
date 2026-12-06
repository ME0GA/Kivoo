import 'pool_boxes.dart';
import 'pool_collections.dart';
import 'pool_cues.dart';
import 'pool_leaderboard.dart';
import 'pool_match.dart';
import 'pool_missions.dart';
import 'pool_pass.dart';
import 'pool_profile.dart';
import 'pool_spin.dart';
import 'pool_tables.dart';
import 'pool_wallet.dart';

/// The glue between a finished match and every stage 2 system.
///
/// Called once from [PoolLocalGameScreen._endGame] (after the XP is
/// banked). It is idempotent per call and never throws: the economy is
/// local, so a failure must never block the result screen.
///
/// Rewards (vs AI, stage 2):
/// - Win: +200 coins (Easy) / +300 (Normal); loss: +25 consolation.
/// - Trophies: win +30, loss −15 (floor 0).
/// - Pool Points: win +20, loss +5.
/// - Missions: balls potted by you, matches played, matches won.
/// - Piggy Bank: a tier-based share of the coins earned (via the
///   wallet — 5% Bronze, 7% Silver, 10% Gold, 15% Platinum).
/// - Player Stats (profile): lifetime winnings, balls potted, win
///   streaks — recorded here, exactly once per finished match.
/// - Season winnings tracker (Platinum top-prize rule).
class PoolProgress {
  /// What one match paid out — shown on the result screen.
  static Future<PoolMatchPayout> recordMatchEnd({
    required PoolMatchResult result,
    required int ballsPottedByYou,
    required PoolDifficulty difficulty,
  }) async {
    final payout = PoolMatchPayout.empty();
    if (result.winnerSeat == -1) return payout; // practice quit: nothing
    try {
      final wallet = PoolWalletService();
      final missions = PoolMissionsService();
      final pass = PoolPassService();
      final board = PoolLeaderboardService();

      final won = result.youWon;
      final winCoins = won ? (difficulty == PoolDifficulty.easy ? 200 : 300) : 25;
      final coins = await wallet.addCoins(winCoins);
      payout.coins = winCoins;
      payout.balanceAfter = coins;
      // Player Stats (profile screen): lifetime winnings, balls potted,
      // win streaks. Recorded here only — PoolProfileService.recordMatch
      // (XP) must not do it, or a match would count twice.
      await PoolProfileService().recordMatchStats(
        won: won,
        coinsEarned: winCoins,
        ballsPotted: ballsPottedByYou,
      );
      await board.addWinnings(won ? winCoins : 0);
      payout.trophies = await board.applyMatchResult(won);
      // Points stored on the payout are the GAIN this match (the
      // result screen shows "+20 ⭐", not the running total).
      final pointsGain = won ? 20 : 5;
      await pass.addPoints(pointsGain);
      payout.points = pointsGain;

      await missions.recordEvent(PoolMissionKind.potBalls, ballsPottedByYou);
      await missions.recordEvent(PoolMissionKind.playMatches, 1);
      if (won) {
        await missions.recordEvent(PoolMissionKind.winMatches, 1);
      }
      payout.piggy = await wallet.piggy();
    } catch (_) {
      // Local economy must never break the result screen.
    }
    return payout;
  }

  /// Grants a Pool Pass / Trophy Road / box reward into the wallet and
  /// the cue collection. Returns a short human-readable summary of what
  /// was granted (for the claim toast). Cue grants are idempotent: an
  /// already-owned cue pays 500 coins instead.
  static Future<String> grantReward({
    PoolPassReward? passReward,
    PoolTrophyReward? trophyReward,
    PoolBoxReward? boxReward,
  }) async {
    final wallet = PoolWalletService();
    final cues = PoolCueOwnership();
    final parts = <String>[];
    var coins = 0;
    var cash = 0;
    String? cueId;
    String? boxId;
    if (passReward != null) {
      coins += passReward.coins;
      cash += passReward.cash;
      cueId = passReward.cueId;
      boxId = passReward.boxId;
    }
    if (trophyReward != null) {
      coins += trophyReward.coins;
      cash += trophyReward.cash;
      cueId ??= trophyReward.cueId;
      boxId ??= trophyReward.boxId;
    }
    if (boxReward != null) {
      coins += boxReward.coins;
      cash += boxReward.cash;
      cueId ??= boxReward.cueId;
    }
    if (coins > 0) {
      await wallet.addCoins(coins);
      parts.add('+$coins 🪙');
    }
    if (cash > 0) {
      await wallet.addCash(cash);
      parts.add('+$cash 💎');
    }
    if (cueId != null) {
      if (await cues.isOwned(cueId)) {
        await wallet.addCoins(500);
        parts.add('+500 🪙 (cue already owned)');
      } else {
        await cues.grant(cueId);
        parts.add('New cue: ${poolCueById(cueId).name} 🎱');
      }
    }
    if (boxId != null) {
      final slot = await PoolBoxesService().addBox(boxId);
      parts.add(
        slot >= 0 ? 'Box added to slot ${slot + 1} 📦' : 'Box earned (slots full!) 📦',
      );
    }
    if (trophyReward != null) {
      // Trophy Road-only kinds (coins / cash / cue / box are handled
      // above). Each is granted for real — a claimed milestone must
      // never silently drop its reward.
      if (trophyReward.tableId != null) {
        final design = poolTableById(trophyReward.tableId);
        await PoolTables.grant(design.id);
        parts.add('Table unlocked: ${design.nameEn} 🎱');
      }
      if (trophyReward.spins > 0) {
        await PoolSpinService.grantFreeSpins(trophyReward.spins);
        parts.add(
          '+${trophyReward.spins} free spin${trophyReward.spins == 1 ? '' : 's'} 🎡',
        );
      }
      if (trophyReward.piecesCueId != null &&
          trophyReward.piecesCount > 0) {
        await PoolCueCollection.addPieces(
          trophyReward.piecesCueId!,
          trophyReward.piecesCount,
        );
        parts.add(
          '+${trophyReward.piecesCount} ${poolCueById(trophyReward.piecesCueId).name} pieces 🧩',
        );
      }
    }
    return parts.join(' • ');
  }
}

/// What a finished match paid out (for the result screen).
class PoolMatchPayout {
  PoolMatchPayout.empty()
      : coins = 0,
        balanceAfter = 0,
        trophies = 0,
        points = 0,
        piggy = 0;

  int coins;
  int balanceAfter;
  int trophies;
  int points;
  int piggy;
}
