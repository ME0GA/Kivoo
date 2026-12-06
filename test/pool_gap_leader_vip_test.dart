import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_leaderboard.dart';
import 'package:kivoo/pool/pool_rings.dart';
import 'package:kivoo/pool/pool_vip.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('PoolLeagueBonus (audit item 26 — league perks)', () {
    test('perks grow with league', () {
      expect(PoolLeagueBonus.coinMultiplierFor('bronze'), 1.0);
      expect(PoolLeagueBonus.extraBoxRewardFor('bronze'), 0);
      expect(PoolLeagueBonus.coinMultiplierFor('silver'), 1.25);
      expect(PoolLeagueBonus.extraBoxRewardFor('silver'), 1);
      expect(PoolLeagueBonus.coinMultiplierFor('gold'), 1.5);
      expect(PoolLeagueBonus.extraBoxRewardFor('gold'), 1);
      expect(PoolLeagueBonus.coinMultiplierFor('platinum'), 2.0);
      expect(PoolLeagueBonus.extraBoxRewardFor('platinum'), 2);
    });

    test('unknown league id falls back to Bronze', () {
      expect(PoolLeagueBonus.coinMultiplierFor('diamond'), 1.0);
      expect(PoolLeagueBonus.extraBoxRewardFor('diamond'), 0);
    });

    test('sync getters follow the cached league', () async {
      SharedPreferences.setMockInitialValues(
        <String, Object>{'pool_trophies': 600},
      );
      await PoolLeagueBonus.refresh();
      expect(PoolLeagueBonus.leagueId, 'gold');
      expect(PoolLeagueBonus.coinMultiplier, 1.5);
      expect(PoolLeagueBonus.extraBoxReward, 1);
      PoolLeagueBonus.updateFromTrophies(1200);
      expect(PoolLeagueBonus.coinMultiplier, 2.0);
      expect(PoolLeagueBonus.extraBoxReward, 2);
      PoolLeagueBonus.updateFromTrophies(0);
      expect(PoolLeagueBonus.coinMultiplier, 1.0);
      expect(PoolLeagueBonus.extraBoxReward, 0);
    });

    test('perks label', () {
      expect(
        PoolLeagueBonus.perksLabelFor('silver'),
        '×1.25 coins • +1 in boxes',
      );
      expect(
        PoolLeagueBonus.perksLabelFor('platinum'),
        '×2 coins • +2 in boxes',
      );
    });
  });

  group('Weekly reset (audit item 26)', () {
    test('next reset is always a Monday at midnight', () {
      for (var day = 1; day <= 7; day++) {
        // 2026-12-07 is a Monday; day offsets cover the whole week.
        final now = DateTime(2026, 12, 6 + day, 15, 30);
        final reset = PoolWeeklyReset.nextReset(now);
        expect(reset.weekday, DateTime.monday);
        expect(reset.hour, 0);
        expect(reset.minute, 0);
        expect(reset.isAfter(now), true);
      }
    });

    test('Monday morning resets next Monday, not today', () {
      final monday = DateTime(2026, 12, 7, 10, 0); // a Monday
      final reset = PoolWeeklyReset.nextReset(monday);
      expect(reset, DateTime(2026, 12, 14));
    });

    test('countdown formatting', () {
      expect(
        PoolWeeklyReset.formatCountdown(
          const Duration(days: 2, hours: 4, minutes: 30),
        ),
        '2d 4h',
      );
      expect(
        PoolWeeklyReset.formatCountdown(
          const Duration(hours: 4, minutes: 12),
        ),
        '4h 12m',
      );
      expect(
        PoolWeeklyReset.formatCountdown(const Duration(minutes: 9)),
        '9m',
      );
    });

    test('last-week archive only writes when the Monday rolls over',
        () async {
      final board = PoolLeaderboardService();
      expect(await board.lastWeekResult(), isNull);
      // First call in a fresh week: nothing to archive yet.
      expect(
        await board.archiveWeekIfNeeded(
          rank: 5,
          trophies: 300,
          seasonWinnings: 1000,
          now: DateTime(2026, 12, 7, 10, 0),
        ),
        false,
      );
      expect(await board.lastWeekResult(), isNull);
      // Same week again: still nothing.
      expect(
        await board.archiveWeekIfNeeded(
          rank: 4,
          trophies: 350,
          seasonWinnings: 2000,
          now: DateTime(2026, 12, 9, 10, 0),
        ),
        false,
      );
      // Next Monday: the passed-in standing is archived as last week.
      expect(
        await board.archiveWeekIfNeeded(
          rank: 3,
          trophies: 400,
          seasonWinnings: 3000,
          now: DateTime(2026, 12, 14, 10, 0),
        ),
        true,
      );
      final last = await board.lastWeekResult();
      expect(last, isNotNull);
      expect(last!.rank, 3);
      expect(last.trophies, 400);
      expect(last.seasonWinnings, 3000);
      expect(last.weekMonday, '2026-12-07');
    });
  });

  group('Leaderboard rows (audit item 26)', () {
    test('flag emoji for country codes', () {
      expect(flagEmojiForCountry('EG'), '🇪🇬');
      expect(flagEmojiForCountry('us'), '🇺🇸');
      expect(flagEmojiForCountry(''), '🌍');
      expect(flagEmojiForCountry('E1'), '🌍');
    });

    test('rank prizes', () {
      expect(poolPrizeCoinsForRank(1), 50000);
      expect(poolPrizeCoinsForRank(2), 30000);
      expect(poolPrizeCoinsForRank(3), 20000);
      expect(poolPrizeCoinsForRank(10), 10000);
      expect(poolPrizeCoinsForRank(11), 0);
      expect(poolPrizeLabelForRank(1), '50,000 🪙');
      expect(poolPrizeLabelForRank(11), '');
    });

    test('local ladder rows carry level, flag, club, winnings, prize',
        () {
      final ladder = PoolLeaderboardService.localLadder(
        myName: 'Mega',
        myTrophies: 650,
        myWeeklyWinnings: 123456,
        myLevel: 7,
      );
      expect(ladder.length, 21);
      final me = ladder.firstWhere((e) => e.isYou);
      expect(me.level, 7);
      expect(me.weeklyWinnings, 123456);
      expect(me.prizeLabel, poolPrizeLabelForRank(me.rank));
      for (final e in ladder) {
        expect(e.level, greaterThanOrEqualTo(1));
        expect(e.flag, isNotEmpty);
        expect(e.weeklyWinnings, greaterThanOrEqualTo(0));
      }
      final top = ladder.first;
      expect(top.rank, 1);
      expect(top.prizeLabel, '50,000 🪙');
    });

    test('friends ladder and club standings are honestly empty for now',
        () async {
      expect(await PoolLeaderboardService.friendsLadder(), isEmpty);
      expect(await PoolLeaderboardService.clubStandings(), isEmpty);
    });
  });

  group('PoolVip (audit item 18)', () {
    test('level math: VIP 1 at 0, +1 per 1000 points', () {
      expect(PoolVip.levelForPoints(0), 1);
      expect(PoolVip.levelForPoints(999), 1);
      expect(PoolVip.levelForPoints(1000), 2);
      expect(PoolVip.levelForPoints(2500), 3);
      expect(PoolVip.levelForPoints(26000), 27);
    });

    test('multiplier tiers: L1 x1.0, L2-4 x1.1, L5+ x1.25', () {
      expect(PoolVip.multiplierForLevel(1), 1.0);
      expect(PoolVip.multiplierForLevel(2), 1.1);
      expect(PoolVip.multiplierForLevel(4), 1.1);
      expect(PoolVip.multiplierForLevel(5), 1.25);
      expect(PoolVip.multiplierForLevel(27), 1.25);
    });

    test('sync vipMultiplier follows the cached points', () async {
      SharedPreferences.setMockInitialValues(
        <String, Object>{'pool_vip_points': 4500},
      );
      expect(PoolVip.vipMultiplier, 1.0); // cache starts empty
      await PoolVip.refresh();
      // 4500 points -> VIP 5 -> x1.25.
      expect(PoolVip.vipMultiplier, 1.25);
    });

    test('purchase points match the store pack table', () {
      expect(PoolVip.pointsForPurchase(49.99), 260);
      expect(PoolVip.pointsForPurchase(124.99), 728);
      expect(PoolVip.pointsForPurchase(249.99), 1664);
      expect(PoolVip.pointsForPurchase(2499.99), 26000);
      // Unknown amount: base rate ~5.2 per EGP.
      expect(PoolVip.pointsForPurchase(100.0), 520);
    });

    test('recordMatch: win +20 (+coin bonus), loss +5', () async {
      await PoolVip.recordMatch(won: true, coinsWon: 12000);
      expect(await PoolVip.points, 22); // 20 + 2 per 5000 coins
      await PoolVip.recordMatch(won: false, coinsWon: 0);
      expect(await PoolVip.points, 27);
      await PoolVip.recordMatch(won: true, coinsWon: 100000);
      expect(await PoolVip.points, 27 + 30); // 20 + 10 (capped)
    });

    test('recordPurchase adds the pack points', () async {
      await PoolVip.recordPurchase(49.99);
      expect(await PoolVip.points, 260);
      await PoolVip.recordPurchase(249.99);
      expect(await PoolVip.points, 260 + 1664);
    });

    test('level-up rewards exist for every level', () {
      for (var level = 2; level <= 12; level++) {
        final reward = PoolVip.vipRewardForLevel(level);
        expect(
          reward.coins + reward.cash,
          greaterThan(0),
          reason: 'VIP $level has no reward',
        );
      }
    });

    testWidgets('checkLevelUp grants the reward and shows the popup',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pool_vip_points': 2500, // VIP 3
        'pool_wallet_coins': 0,
      });
      var levelUpCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () async {
                  await PoolVip.checkLevelUp(context);
                  levelUpCalled = true;
                },
                child: const Text('level up'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('level up'));
      await tester.pumpAndSettle();
      expect(levelUpCalled, true);
      expect(find.textContaining('VIP 3'), findsOneWidget);
      expect(find.textContaining('×1.1'), findsOneWidget);
      // VIP 2 reward (2,500) + VIP 3 reward (5,000) = 7,500 coins.
      expect(await PoolWalletService().coins(), 7500);
      // Second call: no popup, no double grant.
      await tester.tap(find.textContaining('Awesome'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('level up'));
      await tester.pumpAndSettle();
      expect(find.textContaining('VIP 3'), findsNothing);
      expect(await PoolWalletService().coins(), 7500);
    });

    testWidgets('checkLevelUp is a no-op at VIP 1', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pool_vip_points': 50,
      });
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              return ElevatedButton(
                onPressed: () => PoolVip.checkLevelUp(context),
                child: const Text('level up'),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('level up'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('PoolRings (audit item 19)', () {
    test('all six venues exist with the exact ids', () {
      expect(
        kPoolRingVenues.map((v) => v.id).toList(),
        <String>['london', 'sydney', 'tokyo', 'cairo', 'dubai', 'jakarta'],
      );
    });

    test('a ranked win earns the venue ring; a loss does not', () async {
      await PoolRings.recordMatch(won: true, venueId: 'london');
      expect(await PoolRings.hasRing('london'), true);
      expect(await PoolRings.ownedRings, <String>['london']);
      await PoolRings.recordMatch(won: false, venueId: 'cairo');
      expect(await PoolRings.hasRing('cairo'), false);
      expect(await PoolRings.ownedRings, <String>['london']);
    });

    test('unknown venue ids are ignored', () async {
      await PoolRings.recordMatch(won: true, venueId: 'atlantis');
      expect(await PoolRings.ownedRings, isEmpty);
      expect(await PoolRings.winsAt('atlantis'), 0);
    });

    test('winsPerVenue counts wins and lists every venue', () async {
      await PoolRings.recordMatch(won: true, venueId: 'tokyo');
      await PoolRings.recordMatch(won: true, venueId: 'tokyo');
      await PoolRings.recordMatch(won: true, venueId: 'dubai');
      final wins = await PoolRings.winsPerVenue;
      expect(wins.length, 6);
      expect(wins['tokyo'], 2);
      expect(wins['dubai'], 1);
      expect(wins['sydney'], 0);
      final owned = await PoolRings.ownedRings;
      expect(owned.toSet(), <String>{'tokyo', 'dubai'});
    });

    test('ringStatus lists every venue with owned/locked state', () async {
      await PoolRings.recordMatch(won: true, venueId: 'cairo');
      final statuses = await PoolRings.ringStatus();
      expect(statuses.length, 6);
      final cairo = statuses.firstWhere((s) => s.venue.id == 'cairo');
      expect(cairo.owned, true);
      expect(cairo.wins, 1);
      final sydney = statuses.firstWhere((s) => s.venue.id == 'sydney');
      expect(sydney.owned, false);
      expect(sydney.wins, 0);
    });
  });
}
