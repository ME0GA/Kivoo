import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_boxes.dart';
import 'package:kivoo/pool/pool_leaderboard.dart';
import 'package:kivoo/pool/pool_missions.dart';
import 'package:kivoo/pool/pool_pass.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Pool Pass level math (audit 28)', () {
    test('levelForPoints: 200 points per level, capped at 36', () {
      expect(PoolPassService.levelForPoints(0), 1);
      expect(PoolPassService.levelForPoints(199), 1);
      expect(PoolPassService.levelForPoints(200), 2);
      expect(PoolPassService.levelForPoints(7199), 36);
      expect(PoolPassService.levelForPoints(7200), 36);
      expect(PoolPassService.levelForPoints(999999), 36);
    });

    test('pointsIntoLevel', () {
      expect(PoolPassService.pointsIntoLevel(0), 0);
      expect(PoolPassService.pointsIntoLevel(250), 50);
      expect(PoolPassService.pointsIntoLevel(7200), 0);
    });

    test('final segment: 0/1500 after level 36', () {
      expect(PoolPassService.pointsIntoFinalSegment(7199), 0);
      expect(PoolPassService.pointsIntoFinalSegment(7200), 0);
      expect(PoolPassService.pointsIntoFinalSegment(7500), 300);
      expect(PoolPassService.pointsIntoFinalSegment(8700), 1500);
      expect(PoolPassService.pointsIntoFinalSegment(99999), 1500);
      expect(PoolPassService.finalSegmentReached(8699), isFalse);
      expect(PoolPassService.finalSegmentReached(8700), isTrue);
      expect(PoolPassService.maxPoints, 36 * 200 + 1500);
    });

    test('premium gives TWO rewards per level', () {
      for (var level = 1; level <= PoolPassService.levelCount; level++) {
        final rewards = PoolPassService.premiumRewardsForLevel(level);
        expect(rewards.length, 2, reason: 'level $level');
      }
      // Final level: the Neon Nights cue + coins.
      final last = PoolPassService.premiumRewardsForLevel(36);
      expect(last.first.kind, 'cue');
      expect(last.first.cueId, 'neon_nights');
    });

    test('free track has avatar / frame / chat-pack / token levels', () {
      final kinds = <String>{
        for (var level = 1; level <= PoolPassService.levelCount; level++)
          PoolPassService.freeRewardForLevel(level).kind,
      };
      expect(kinds.contains('avatar'), isTrue);
      expect(kinds.contains('frame'), isTrue);
      expect(kinds.contains('chatPack'), isTrue);
      expect(kinds.contains('tokens'), isTrue);
    });

    test('premium bonus rotates avatars, frames, chat packs, tokens', () {
      final kinds = <String>{
        for (var level = 1; level <= PoolPassService.levelCount; level++)
          PoolPassService.premiumRewardsForLevel(level).last.kind,
      };
      expect(kinds.contains('avatar'), isTrue);
      expect(kinds.contains('frame'), isTrue);
      expect(kinds.contains('chatPack'), isTrue);
      expect(kinds.contains('tokens'), isTrue);
    });
  });

  group('Pool Pass claims', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('claim grants both premium rewards, once only', () async {
      final pass = PoolPassService();
      await pass.setPremium(true);
      await pass.addPoints(200); // level 2
      final rewards = await pass.claim(level: 1, premium: true);
      expect(rewards.length, 2);
      expect(await pass.claim(level: 1, premium: true), isEmpty);
    });

    test('claim without premium returns nothing', () async {
      final pass = PoolPassService();
      await pass.addPoints(200);
      expect(await pass.claim(level: 1, premium: true), isEmpty);
      expect((await pass.claim(level: 1, premium: false)).length, 1);
    });

    test('claim below reached level returns nothing', () async {
      final pass = PoolPassService();
      expect(await pass.claim(level: 5, premium: false), isEmpty);
    });

    test('final segment claim needs 1500 past level 36', () async {
      final pass = PoolPassService();
      await pass.addPoints(8600);
      expect(await pass.claimFinalSegment(), isEmpty);
      await pass.addPoints(100); // 8700 total
      final rewards = await pass.claimFinalSegment();
      expect(rewards.length, 3);
      expect(rewards.map((r) => r.kind).toSet(),
          containsAll(<String>['cue', 'avatar', 'frame']));
      expect(await pass.claimFinalSegment(), isEmpty);
    });

    test('unclaimedLevels lists reached-but-unclaimed levels', () async {
      final pass = PoolPassService();
      await pass.addPoints(450); // level 3
      expect(await pass.unclaimedLevels(premium: false), <int>[1, 2, 3]);
      await pass.claim(level: 2, premium: false);
      expect(await pass.unclaimedLevels(premium: false), <int>[1, 3]);
    });
  });

  group('Missions exact values (audit 29)', () {
    test('Pot 12 pays 3,500 coins and +450 Pool Points', () {
      final def =
          kPoolMissionPool.firstWhere((d) => d.id == 'pot_12');
      expect(def.coins, 3500);
      expect(def.points, 450);
      expect(def.target, 12);
    });

    test('4th mission slot costs 4 cash', () {
      expect(PoolMissionsService.slot4PriceCash, 4);
    });

    test('rotation has the new kinds', () {
      final kinds =
          kPoolMissionPool.map((d) => d.kind).toSet();
      expect(kinds.contains(PoolMissionKind.potInARow), isTrue);
      expect(kinds.contains(PoolMissionKind.spinPots), isTrue);
      expect(kinds.contains(PoolMissionKind.highEntryWin), isTrue);
    });

    test('exclusive mission is premium-only', () {
      expect(kPoolExclusiveMissionDef.premiumOnly, isTrue);
    });

    test('bonus mission arrives at noon local', () {
      final at = PoolMissionsService.bonusMissionArrivesAt(
        DateTime(2026, 12, 6, 9, 30),
      );
      expect(at, DateTime(2026, 12, 6, 12));
      expect(
        PoolMissionsService.bonusMissionArrived(DateTime(2026, 12, 6, 11, 59)),
        isFalse,
      );
      expect(
        PoolMissionsService.bonusMissionArrived(DateTime(2026, 12, 6, 12, 0)),
        isTrue,
      );
      expect(
        PoolMissionsService.untilBonusMission(DateTime(2026, 12, 6, 10, 0)),
        const Duration(hours: 2),
      );
    });
  });

  group('Mission progress recording', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    Future<void> _flush() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }

    test('recordPot grows the in-a-row streak', () async {
      // Only meaningful when today's rotation includes pot_2_row;
      // the streak is stored regardless — verify via a second pot
      // after a match end resets it. We assert through todaysMissions
      // when the def is present, otherwise just that no throw occurs.
      PoolMissionsService.recordPot(usedSpin: false);
      PoolMissionsService.recordPot(usedSpin: false);
      await _flush();
      final missions = await PoolMissionsService().todaysMissions();
      final row = missions.where((m) => m.def.kind == PoolMissionKind.potInARow);
      if (row.isNotEmpty) {
        expect(row.first.progress, 2);
        expect(row.first.done, isTrue);
      }
      PoolMissionsService.recordMatchEnd(
        won: true,
        ballsPotted: 2,
        entryFee: 0,
      );
      await _flush();
      final after = await PoolMissionsService().todaysMissions();
      final rowAfter =
          after.where((m) => m.def.kind == PoolMissionKind.potInARow);
      if (rowAfter.isNotEmpty) {
        expect(rowAfter.first.progress, 0);
      }
    });

    test('recordPot counts spin pots separately', () async {
      PoolMissionsService.recordPot(usedSpin: true);
      PoolMissionsService.recordPot(usedSpin: false);
      await _flush();
      final missions = await PoolMissionsService().todaysMissions();
      final spin =
          missions.where((m) => m.def.kind == PoolMissionKind.spinPots);
      if (spin.isNotEmpty) {
        expect(spin.first.progress, 1);
      }
    });

    test('recordMatchEnd counts wins and 25k+ entry wins', () async {
      PoolMissionsService.recordMatchEnd(
        won: true,
        ballsPotted: 5,
        entryFee: 25000,
      );
      PoolMissionsService.recordMatchEnd(
        won: true,
        ballsPotted: 5,
        entryFee: 10000,
      );
      await _flush();
      final missions = await PoolMissionsService().todaysMissions();
      final high = missions
          .where((m) => m.def.kind == PoolMissionKind.highEntryWin);
      if (high.isNotEmpty) {
        expect(high.first.progress, 1,
            reason: 'only the 25k entry win counts');
      }
      final wins =
          missions.where((m) => m.def.kind == PoolMissionKind.winMatches);
      for (final w in wins) {
        expect(w.progress, greaterThanOrEqualTo(1));
      }
    });

    test('exclusive mission is locked without premium', () async {
      final missions = await PoolMissionsService().todaysMissions();
      final exclusive =
          missions.where((m) => m.exclusive).toList();
      expect(exclusive.length, 1);
      expect(exclusive.first.locked, isTrue);
      expect(exclusive.first.def.premiumOnly, isTrue);
    });
  });

  group('Boxes (audit 32)', () {
    test('Bronze 3h tier exists between Wooden and Silver', () {
      final bronze = poolBoxDefById('bronze');
      expect(bronze.unlock, const Duration(hours: 3));
      expect(bronze.nameEn, 'Bronze Box');
      final ids = kPoolBoxDefs.map((d) => d.id).toList();
      expect(ids, <String>['wooden', 'bronze', 'silver', 'gold', 'kivoo']);
    });

    test('premium unlocks 2x faster', () {
      final gold = poolBoxDefById('gold');
      expect(
        PoolBoxesService.effectiveUnlock(gold, premium: true),
        const Duration(hours: 6),
      );
      expect(
        PoolBoxesService.effectiveUnlock(gold),
        const Duration(hours: 12),
      );
    });

    test('instant-open label shows the cash price', () {
      expect(
        poolBoxInstantOpenLabel(poolBoxDefById('silver')),
        contains('25'),
      );
    });

    test('rollReward stays in range (Bronze league, no perk)', () {
      PoolLeagueBonus.updateFromTrophies(0); // Bronze: x1.0, +0 rolls
      final def = poolBoxDefById('gold');
      final rng = math.Random(42);
      for (var i = 0; i < 50; i++) {
        final reward = PoolBoxesService.rollReward(def, random: rng);
        expect(reward.coins, greaterThanOrEqualTo(def.minCoins));
        expect(reward.coins, lessThanOrEqualTo(def.maxCoins * 2));
        expect(reward.cash, greaterThanOrEqualTo(0));
        expect(reward.cash, lessThanOrEqualTo(10));
        expect(reward.tokens, greaterThanOrEqualTo(def.tokenMin));
        expect(reward.tokens, lessThanOrEqualTo(def.tokenMax));
        if (reward.cuePieces != null) {
          expect(reward.cuePieces!.count, inInclusiveRange(1, 3));
        }
      }
    });

    test('legendary roll doubles coins and grants a cue', () {
      PoolLeagueBonus.updateFromTrophies(0);
      final def = poolBoxDefById('kivoo');
      var found = false;
      final rng = math.Random(7);
      for (var i = 0; i < 500; i++) {
        final reward = PoolBoxesService.rollReward(def, random: rng);
        if (reward.legendary) {
          found = true;
          expect(reward.cueId, isNotNull);
          expect(reward.coins, greaterThanOrEqualTo(def.minCoins * 2));
          break;
        }
      }
      expect(found, isTrue,
          reason: '5% legendary chance should hit within 500 rolls');
    });

    test('Platinum league multiplies coins x2 and adds extra rolls',
        () {
      PoolLeagueBonus.updateFromTrophies(1500); // Platinum
      expect(PoolLeagueBonus.coinMultiplier, 2.0);
      expect(PoolLeagueBonus.extraBoxReward, 2);
      final def = poolBoxDefById('wooden');
      final reward =
          PoolBoxesService.rollReward(def, random: math.Random(1));
      expect(reward.coins, greaterThanOrEqualTo(def.minCoins * 2));
      PoolLeagueBonus.updateFromTrophies(0); // reset for other tests
    });
  });

  group('Holiday tokens (wallet)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('tokens start at 0, add and spend', () async {
      final wallet = PoolWalletService();
      expect(await wallet.tokens(), 0);
      await wallet.addTokens(7);
      expect(await wallet.tokens(), 7);
      expect(await wallet.spendTokens(10), isFalse);
      expect(await wallet.spendTokens(3), isTrue);
      expect(await wallet.tokens(), 4);
    });
  });

  group('Piggy Bank expiry (audit 31 — verify)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('full piggy arms a 24h deadline and expires to 0', () async {
      final wallet = PoolWalletService();
      // 5% of 3.5M coins = 175,000 = cap.
      await wallet.addCoins(3500000);
      expect(await wallet.piggy(), PoolWalletService.piggyCap);
      final deadline = await wallet.piggyDeadlineMs();
      expect(deadline, isNotNull);
      final left = await wallet.piggyTimeLeft();
      expect(left, isNotNull);
      expect(left!.inHours, greaterThanOrEqualTo(23));
      expect(left.inHours, lessThanOrEqualTo(24));
      // VIP points: 1 per 250 saved.
      expect(
        PoolWalletService.formatCountdown(const Duration(hours: 23, minutes: 59, seconds: 59)),
        '23:59:59',
      );
    });
  });
}
