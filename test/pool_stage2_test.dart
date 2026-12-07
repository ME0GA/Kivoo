import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_boxes.dart';
import 'package:kivoo/pool/pool_cues.dart';
import 'package:kivoo/pool/pool_leaderboard.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_missions.dart';
import 'package:kivoo/pool/pool_pass.dart';
import 'package:kivoo/pool/pool_progress.dart';
import 'package:kivoo/pool/pool_social.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PoolWalletService', () {
    test('starter grant is once-only', () async {
      final wallet = PoolWalletService();
      expect(await wallet.grantStarterIfNeeded(), true);
      expect(await wallet.coins(), PoolWalletService.starterCoins);
      expect(await wallet.cash(), PoolWalletService.starterCash);
      expect(await wallet.grantStarterIfNeeded(), false);
      expect(await wallet.coins(), PoolWalletService.starterCoins);
    });

    test('spending fails closed when broke', () async {
      final wallet = PoolWalletService();
      expect(await wallet.spendCoins(100), false);
      expect(await wallet.spendCash(10), false);
      expect(await wallet.coins(), 0);
    });

    test('addCoins feeds the piggy bank at 5%', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(1000);
      expect(await wallet.coins(), 1000);
      expect(await wallet.piggy(), 50);
      final claimed = await wallet.claimPiggy();
      expect(claimed, 50);
      expect(await wallet.piggy(), 0);
      expect(await wallet.coins(), 1050);
    });

    test('piggy bank caps at 175000 (video numbers: 152k/175k saved)', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(10000000); // 5% = 500,000 -> clamped to cap
      expect(await wallet.piggy(), PoolWalletService.piggyCap);
    });
  });

  group('PoolPassService', () {
    test('level thresholds are 200 points each', () {
      expect(PoolPassService.levelForPoints(0), 1);
      expect(PoolPassService.levelForPoints(199), 1);
      expect(PoolPassService.levelForPoints(200), 2);
      expect(PoolPassService.levelForPoints(7000), 36);
      expect(PoolPassService.levelForPoints(999999), 36);
      expect(PoolPassService.pointsIntoLevel(250), 50);
      expect(PoolPassService.pointsToNextLevel(250), 150);
    });

    test('free rewards are deterministic per level', () {
      expect(
        PoolPassService.freeRewardForLevel(1).coins,
        PoolPassService.freeRewardForLevel(1).coins,
      );
      expect(PoolPassService.freeRewardForLevel(36).coins, 10000);
      expect(PoolPassService.freeRewardForLevel(12).cash, 15);
      expect(PoolPassService.freeRewardForLevel(6).boxId, 'gold');
    });

    test('premium final level grants the Neon Nights cue', () {
      final reward = PoolPassService.premiumRewardForLevel(36);
      expect(reward.cueId, 'neon_nights');
    });

    test('claim requires the level and is once-only', () async {
      final pass = PoolPassService();
      await pass.addPoints(450); // level 3
      // claim() returns the granted rewards, or an empty list when the
      // level is not reached / already claimed / the track needs premium.
      expect(await pass.claim(level: 3, premium: false), isNotEmpty);
      expect(await pass.claim(level: 3, premium: false), isEmpty);
      expect(await pass.claim(level: 4, premium: false), isEmpty);
      // Premium track is locked without premium.
      expect(await pass.claim(level: 1, premium: true), isEmpty);
      await pass.setPremium(true);
      expect(await pass.claim(level: 1, premium: true), isNotEmpty);
    });

    test('countdown text formats weeks/days/hours', () {
      expect(poolCountdownText(const Duration(days: 10)), '1w 3d');
      expect(poolCountdownText(const Duration(days: 3, hours: 5)), '3d 5h');
      expect(poolCountdownText(const Duration(hours: 2, minutes: 30)), '2h 30m');
      expect(poolCountdownText(const Duration(minutes: 45)), '45m');
    });
  });

  group('PoolMissionsService', () {
    test('daily missions are deterministic by date', () {
      final day = DateTime(2026, 12, 6);
      final a = PoolMissionsService.todaysDefs(day);
      final b = PoolMissionsService.todaysDefs(day);
      expect(a.map((d) => d.id).toList(), b.map((d) => d.id).toList());
      expect(a.length, 3);
      final other = PoolMissionsService.todaysDefs(DateTime(2026, 12, 7));
      expect(other.map((d) => d.id).toList(), isNot(a.map((d) => d.id).toList()));
    });

    test('recordEvent clamps progress at the target', () async {
      final missions = PoolMissionsService();
      final defs = PoolMissionsService.todaysDefs(DateTime.now());
      // Always at least two non-friends missions in the daily three.
      final target = defs.firstWhere(
        (d) => d.kind != PoolMissionKind.playWithFriends,
      );
      await missions.recordEvent(target.kind, 999);
      final states = await missions.todaysMissions();
      final state = states.firstWhere((s) => s.def.id == target.id);
      expect(state.progress, target.target);
      expect(state.done, true);
    });

    test('claiming fills the mission box at 3 completions', () async {
      // Pin the clock. This service reads the real local clock, and what is
      // claimable depends on it twice over: the daily rotation is seeded by
      // the date, and the noon bonus mission only exists after 12:00 local.
      // Read live, this test claimed 3 missions before local noon and 4 after
      // it, while the box stops at its 3-completion target either way - so it
      // failed in Cairo at 16:00 and passed on CI only because CI ran before
      // noon UTC. Pinned to 2026-12-07 09:00 local: that day's rotation is
      // win_1 / pot_12 / spin_6 (all unlocked, all recordable) and 09:00 is
      // before the bonus arrives, so exactly three missions are claimable in
      // every timezone.
      PoolMissionsService.nowProvider = () => DateTime(2026, 12, 7, 9);
      addTearDown(() => PoolMissionsService.nowProvider = DateTime.now);

      final missions = PoolMissionsService();
      final states = await missions.todaysMissions();
      var claimed = 0;
      for (final s in states) {
        if (s.locked) continue;
        await missions.recordEvent(s.def.kind, s.def.target);
        final def = await missions.claim(s.def.id);
        if (def != null) claimed++;
      }
      expect(claimed, 3);
      expect(await missions.boxProgress(), claimed);
      expect(await missions.isBoxReady(), true);
      expect(await missions.takeBox(), true);
      expect(await missions.isBoxReady(), false);
      // An empty box cannot be taken.
      expect(await missions.takeBox(), false);
    });

    test('friends missions are locked in stage 2', () async {
      final missions = PoolMissionsService();
      final states = await missions.todaysMissions();
      for (final s in states) {
        if (s.def.kind == PoolMissionKind.playWithFriends) {
          expect(s.locked, true);
          expect(s.claimable, false);
        }
      }
    });
  });

  group('PoolBoxesService', () {
    test('three slots; adding fills them in order', () async {
      final boxes = PoolBoxesService();
      expect(await boxes.addBox('wooden'), 0);
      expect(await boxes.addBox('silver'), 1);
      expect(await boxes.addBox('gold'), 2);
      expect(await boxes.addBox('kivoo'), -1);
      final slots = await boxes.slots();
      expect(slots.length, 3);
      expect(slots[0].boxId, 'wooden');
      expect(slots[0].isReady, false);
    });

    test('opening a locked box returns null; roll stays in range', () async {
      // The league cache is a process-wide static; pin it to Bronze so the
      // asserted range is the Bronze one (x1.0 coins, +0 extra rolls).
      PoolLeagueBonus.updateFromTrophies(0);
      expect(PoolLeagueBonus.coinMultiplier, 1.0);
      final boxes = PoolBoxesService();
      await boxes.addBox('wooden');
      expect(await boxes.openSlot(0), isNull);
      final def = poolBoxDefById('gold');
      for (var i = 0; i < 50; i++) {
        final r = PoolBoxesService.rollReward(def, random: math.Random(i));
        // A legendary roll doubles the coins on top of the normal roll.
        expect(
          r.coins,
          inInclusiveRange(
            def.minCoins * (r.legendary ? 2 : 1),
            def.maxCoins * (r.legendary ? 2 : 1),
          ),
        );
        expect(r.cash, inInclusiveRange(0, 5));
      }
    });

    test('box defs have increasing unlock times', () {
      expect(kPoolBoxDefs[0].unlock < kPoolBoxDefs[1].unlock, true);
      expect(kPoolBoxDefs[1].unlock < kPoolBoxDefs[2].unlock, true);
      expect(kPoolBoxDefs[2].unlock < kPoolBoxDefs[3].unlock, true);
    });
  });

  group('PoolLeaderboardService', () {
    test('league thresholds', () {
      expect(poolLeagueForTrophies(0).id, 'bronze');
      expect(poolLeagueForTrophies(199).id, 'bronze');
      expect(poolLeagueForTrophies(200).id, 'silver');
      expect(poolLeagueForTrophies(500).id, 'gold');
      expect(poolLeagueForTrophies(1000).id, 'platinum');
    });

    test('win +30, loss -15 with floor 0', () async {
      final board = PoolLeaderboardService();
      expect(await board.applyMatchResult(true), 30);
      expect(await board.applyMatchResult(false), 15);
      expect(await board.applyMatchResult(false), 0);
      expect(await board.applyMatchResult(false), 0);
    });

    test('local ladder is sorted and contains the player', () {
      final ladder = PoolLeaderboardService.localLadder(
        myName: 'Mega',
        myTrophies: 250,
      );
      expect(ladder.length, 21);
      expect(ladder.firstWhere((e) => e.isYou).name, 'Mega');
      for (var i = 0; i < ladder.length - 1; i++) {
        expect(ladder[i].trophies >= ladder[i + 1].trophies, true);
        expect(ladder[i].rank, i + 1);
      }
    });

    test('milestone claim requires trophies and is once-only', () async {
      final board = PoolLeaderboardService();
      expect(await board.claimMilestone(100), isNull);
      await board.applyMatchResult(true); // 30
      await board.applyMatchResult(true); // 60
      await board.applyMatchResult(true); // 90
      await board.applyMatchResult(true); // 120
      expect(await board.claimMilestone(100), isNotNull);
      expect(await board.claimMilestone(100), isNull);
    });

    test('platinum prize needs 3M season winnings', () async {
      final board = PoolLeaderboardService();
      expect(await board.claimPlatinumPrize(), false);
      await board.addWinnings(3000000);
      expect(await board.claimPlatinumPrize(), true);
      expect(await board.claimPlatinumPrize(), false);
    });
  });

  group('PoolCueOwnership + stats', () {
    test('maple is always owned; grant/equip persist', () async {
      final ownership = PoolCueOwnership();
      expect(await ownership.isOwned('maple'), true);
      expect(await ownership.isOwned('violet'), false);
      await ownership.grant('violet');
      expect(await ownership.isOwned('violet'), true);
      await ownership.equip('violet');
      expect(await ownership.equippedId(), 'violet');
    });

    test('force/spin multipliers are neutral at 50', () {
      final maple = poolCueById('maple');
      expect(maple.forceMultiplier, closeTo(1.01, 0.001));
      expect(maple.spinMultiplier, closeTo(1.0, 0.001));
      final best = poolCueById('kivoo_gold');
      expect(best.forceMultiplier, greaterThan(maple.forceMultiplier));
      expect(best.spinMultiplier, greaterThan(maple.spinMultiplier));
    });

    test('every cue id in the box pool exists in the catalog', () {
      for (final id in <String>[
        'violet',
        'emerald',
        'neon_nights',
        'gold_rush',
        'ocean',
        'shadow',
      ]) {
        expect(poolCueById(id).id, id);
      }
    });

    test('unknown cue id falls back to maple', () {
      expect(poolCueById('nope').id, 'maple');
      expect(poolCueById(null).id, 'maple');
    });
  });

  group('PoolSocialService', () {
    test('free items are owned by default; equip persists', () async {
      final social = PoolSocialService();
      expect(await social.ownedAvatars(), contains('mega'));
      expect(await social.ownedFrames(), contains('none'));
      expect(await social.ownedChats(), contains('classic'));
      expect(await social.ownedStickers(), contains('faces'));
      await social.grantAvatar('lion');
      await social.equipAvatar('lion');
      expect(await social.equippedAvatarId(), 'lion');
      await social.equipFrame('gold');
      expect(await social.equippedFrameId(), 'gold');
    });

    test('catalog lookups fall back safely', () {
      expect(poolAvatarById('nope').id, 'mega');
      expect(poolFrameById('nope').id, 'none');
    });
  });

  group('PoolProgress.recordMatchEnd', () {
    PoolMatchResult result(bool won) => PoolMatchResult(
          winnerSeat: won ? 0 : 1,
          reason: 'eight',
          ballsPottedByWinner: 7,
          duration: const Duration(minutes: 4),
          xpEarned: 0,
        );

    test('win pays coins, trophies and pass points', () async {
      final payout = await PoolProgress.recordMatchEnd(
        result: result(true),
        ballsPottedByYou: 7,
        difficulty: PoolDifficulty.normal,
      );
      expect(payout.coins, 300);
      expect(payout.trophies, 30);
      expect(payout.points, 20);
      expect(await PoolWalletService().coins(), 300);
    });

    test('easy win pays less; loss pays consolation', () async {
      final easy = await PoolProgress.recordMatchEnd(
        result: result(true),
        ballsPottedByYou: 7,
        difficulty: PoolDifficulty.easy,
      );
      expect(easy.coins, 200);
      final loss = await PoolProgress.recordMatchEnd(
        result: result(false),
        ballsPottedByYou: 3,
        difficulty: PoolDifficulty.normal,
      );
      expect(loss.coins, 25);
      expect(loss.points, 5);
      expect(loss.trophies, 15); // 30 from the win, minus 15 for the loss
    });

    test('practice quit pays nothing', () async {
      const practice = PoolMatchResult(
        winnerSeat: -1,
        reason: 'practice',
        ballsPottedByWinner: 0,
        duration: Duration.zero,
        xpEarned: 0,
      );
      final payout = await PoolProgress.recordMatchEnd(
        result: practice,
        ballsPottedByYou: 5,
        difficulty: PoolDifficulty.normal,
      );
      expect(payout.coins, 0);
      expect(await PoolWalletService().coins(), 0);
    });

    test('grantReward handles an already-owned cue with coins', () async {
      final summary = await PoolProgress.grantReward(
        passReward: const PoolPassReward.cue('maple'),
      );
      expect(summary, contains('500'));
      expect(await PoolWalletService().coins(), 500);
    });
  });
}
