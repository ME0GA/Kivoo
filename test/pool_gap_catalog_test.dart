import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_collections.dart';
import 'package:kivoo/pool/pool_cues.dart';
import 'package:kivoo/pool/pool_leaderboard.dart';
import 'package:kivoo/pool/pool_profile.dart';
import 'package:kivoo/pool/pool_progress.dart';
import 'package:kivoo/pool/pool_social.dart';
import 'package:kivoo/pool/pool_spin.dart';
import 'package:kivoo/pool/pool_tables.dart';
import 'package:kivoo/services/firebase_database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('cue catalogue depth (audit item 21: 13 -> 40+)', () {
    test('41 original cues, unique ids, every cue in exactly one collection',
        () {
      expect(kPoolCues.length, 41);
      final ids = kPoolCues.map((c) => c.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(kPoolCueCollections.length, 9);
      final inCollections = <String>[];
      for (final def in kPoolCueCollections) {
        expect(def.cueIds.toSet().length, def.cueIds.length);
        inCollections.addAll(def.cueIds);
      }
      expect(inCollections.toSet().length, inCollections.length);
      expect(inCollections.toSet(), ids.toSet());
    });

    test('stats stay in 0..100 and prices are never negative', () {
      for (final cue in kPoolCues) {
        expect(cue.force, inInclusiveRange(0, 100));
        expect(cue.aim, inInclusiveRange(0, 100));
        expect(cue.spin, inInclusiveRange(0, 100));
        expect(cue.time, inInclusiveRange(0, 100));
        expect(cue.priceCoins, greaterThanOrEqualTo(0));
        expect(cue.priceCash, greaterThanOrEqualTo(0));
      }
      // Starter cue is free and owned from the start.
      expect(poolCueById('maple').isFree, isTrue);
      expect(poolCueById('no-such-cue').id, 'maple');
    });
  });

  group('collections: levels, pieces, upgrades (audit item 20)', () {
    test('upgrade costs grow with level; stats cap at 100', () {
      expect(PoolCueCollection.piecesNeededForLevel(1), 5);
      expect(PoolCueCollection.piecesNeededForLevel(9), 45);
      expect(PoolCueCollection.upgradeCoinCost(1), 500);
      expect(PoolCueCollection.upgradeCoinCost(5), 2500);
      expect(PoolCueCollection.statBonus(1), 0);
      expect(PoolCueCollection.statBonus(10), 27);
      expect(PoolCueCollection.effectiveStat(95, 10), 100);
      expect(PoolCueCollection.maxLevel, 10);
    });

    test('pieces accumulate and upgrade spends pieces + coins', () async {
      await PoolCueCollection.addPieces('violet', 5);
      expect(await PoolCueCollection.piecesOf('violet'), 5);
      // No coins in the mock wallet, so the upgrade must fail cleanly
      // and spend nothing.
      expect(await PoolCueCollection.upgrade('violet'), isFalse);
      expect(await PoolCueCollection.piecesOf('violet'), 5);
      expect(await PoolCueCollection.levelOf('violet'), 1);
    });

    test('collection power counts owned cues only, level-adjusted', () {
      final def = poolCueCollectionById('starter')!;
      expect(
        PoolCueCollection.powerOfCollection(def, {'maple'}, levels: {'maple': 1}),
        PoolCueCollection.totalStats(poolCueById('maple'), 1),
      );
      expect(PoolCueCollection.powerOfCollection(def, {}), 0);
      expect(
        PoolCueCollection.globalCuePower({'maple'}, levels: {'maple': 2}),
        greaterThan(
          PoolCueCollection.globalCuePower({'maple'}, levels: {'maple': 1}),
        ),
      );
    });

    test('search matches name/id; sorts put stats first', () {
      final hits = PoolCueCollection.search(kPoolCues, 'neon');
      expect(hits.length, 5);
      expect(hits.every((c) => c.id.contains('neon')), isTrue);
      expect(PoolCueCollection.search(kPoolCues, '').length, 41);
      final sorted = PoolCueCollection.sort(
        kPoolCues,
        PoolCueSort.byStats,
        owned: {'maple'},
        levels: const {},
      );
      expect(sorted.first.id, 'kivoo_gold');
      final byName = PoolCueCollection.sort(
        kPoolCues,
        PoolCueSort.byName,
        owned: {},
      );
      expect(byName.first.name, 'Brazil Samba');
    });
  });

  group('cue charges: recharge + auto-recharge (audit item 20)', () {
    test('regen math: 1 charge per 30 min, capped at 5', () {
      const now = 1000000000000;
      expect(
        PoolCueCharges.chargesAfter(
          stored: 3,
          storedTsMs: now - 60 * 60 * 1000,
          nowMs: now,
        ),
        5,
      );
      expect(
        PoolCueCharges.chargesAfter(
          stored: 4,
          storedTsMs: now - 15 * 60 * 1000,
          nowMs: now,
        ),
        4,
      );
      expect(
        PoolCueCharges.millisToNextCharge(
          stored: 5,
          storedTsMs: now,
          nowMs: now,
        ),
        0,
      );
      expect(
        PoolCueCharges.millisToNextCharge(
          stored: 4,
          storedTsMs: now - 15 * 60 * 1000,
          nowMs: now,
        ),
        15 * 60 * 1000,
      );
      expect(PoolCueCharges.maxCharges, 5);
      expect(PoolCueCharges.rechargeMinutes, 30);
    });

    test('auto-recharge is off by default', () async {
      expect(await PoolCueCharges.autoRechargeEnabled(), isFalse);
    });
  });

  group('social depth (audit item 23)', () {
    test('24 portrait avatars with initials + accessory', () {
      expect(kPoolAvatars.length, 24);
      final ids = kPoolAvatars.map((a) => a.id).toSet();
      expect(ids.length, 24);
      for (final avatar in kPoolAvatars) {
        expect(avatar.initials.length, 2);
        expect(avatar.gradient.length, 2);
      }
    });

    test('6 chat packs x 6 phrases; 8 frames, 2 pass-gated', () {
      expect(kPoolChatPacks.length, 6);
      for (final pack in kPoolChatPacks) {
        expect(pack.phrases.length, 6);
        expect(pack.phrases.toSet().length, 6);
      }
      expect(kPoolAvatarFrames.length, 8);
      expect(
        kPoolAvatarFrames.where((f) => f.requiresPass).length,
        2,
      );
    });

    test('PoolSocialGrants statics grant without an instance', () async {
      await PoolSocialGrants.grantAvatar('shark');
      await PoolSocialGrants.grantChatPack('taunt');
      await PoolSocialGrants.grantFrame('gold');
      final social = PoolSocialService();
      expect((await social.ownedAvatars()).contains('shark'), isTrue);
      expect((await social.ownedChats()).contains('taunt'), isTrue);
      expect((await social.ownedFrames()).contains('gold'), isTrue);
    });
  });

  group('trophy road (audit item 25)', () {
    test('12 milestones with every prize kind incl. tables/spins/pieces/gems',
        () {
      expect(kPoolTrophyRoad.length, 12);
      final labels = kPoolTrophyRoad.map((m) => m.reward.label).toList();
      expect(labels.every((l) => l.isNotEmpty), isTrue);
      expect(
        kPoolTrophyRoad.any((m) => m.reward.tableId != null),
        isTrue,
      );
      expect(
        kPoolTrophyRoad.any((m) => m.reward.spins > 0),
        isTrue,
      );
      expect(
        kPoolTrophyRoad.any((m) => m.reward.piecesCueId != null),
        isTrue,
      );
      expect(
        kPoolTrophyRoad.any((m) => m.reward.cash > 0),
        isTrue,
      );
      // Milestones strictly increase.
      for (var i = 1; i < kPoolTrophyRoad.length; i++) {
        expect(
          kPoolTrophyRoad[i].trophies,
          greaterThan(kPoolTrophyRoad[i - 1].trophies),
        );
      }
    });

    test('grantReward really grants the new kinds (not silently dropped)',
        () async {
      var summary = await PoolProgress.grantReward(
        trophyReward: const PoolTrophyReward.table('midnight'),
      );
      expect(summary, contains('Midnight Purple'));
      expect((await PoolTables.ownedIds()).contains('midnight'), isTrue);

      summary = await PoolProgress.grantReward(
        trophyReward: const PoolTrophyReward.spins(3),
      );
      expect(summary, contains('3 free spins'));
      expect(await PoolSpinService.bankedSpins(), 3);
      // The contract alias banks the same way.
      await PoolSpinService.grantFreeSpins(2);
      expect(await PoolSpinService.bankedSpins(), 5);

      summary = await PoolProgress.grantReward(
        trophyReward: const PoolTrophyReward.pieces('violet', 10),
      );
      expect(summary, contains('10'));
      expect(await PoolCueCollection.piecesOf('violet'), 10);
    });
  });

  group('table designs', () {
    test('7 designs, Neon World default + classic free, ids unique', () {
      expect(kPoolTables.length, 7);
      expect(
        kPoolTables.map((t) => t.id).toSet().length,
        kPoolTables.length,
      );
      expect(poolTableById('classic').isFree, isTrue);
      expect(poolTableById('neon_world').isFree, isTrue);
      expect(poolTableById('neon_world').nameEn, 'Neon World');
      expect(poolTableById('neon_world').nameAr, 'عالم النيون');
      expect(kPoolTables.first.id, 'neon_world');
      expect(poolTableById('nope').id, 'neon_world');
    });

    test('grant + equip round-trips through the cache', () async {
      await PoolTables.init();
      expect(PoolTables.equipped.id, 'neon_world');
      await PoolTables.grant('ocean');
      expect(await PoolTables.equip('ocean'), isTrue);
      expect(PoolTables.equipped.id, 'ocean');
      expect(await PoolTables.equip('nope'), isFalse);
    });
  });

  group('profile: rename + country (audit item 24)', () {
    test('rename costs 50 cash; dice names are username-valid', () {
      expect(PoolProfileService.renameCashCost, 50);
      for (var i = 0; i < 50; i++) {
        final name = PoolProfileService.randomPoolName();
        expect(
          FirebaseDatabaseService.isValidUsername(
            FirebaseDatabaseService.normalizeUsername(name),
          ),
          isTrue,
          reason: 'dice rolled an invalid name: $name',
        );
      }
    });

    test('12 pickable countries incl. EG default', () {
      expect(PoolProfileService.poolCountries.length, 12);
      expect(PoolProfileService.poolCountries['EG']!.$2, 'Egypt');
      expect(PoolProfileService.defaultCountryCode, 'EG');
    });
  });
}
