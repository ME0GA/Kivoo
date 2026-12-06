import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_boxes.dart';
import 'package:kivoo/pool/pool_cues.dart';
import 'package:kivoo/pool/pool_pass.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';
import 'package:kivoo/pool/pool_social.dart';
import 'package:kivoo/pool/pool_store.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('Store catalog prices (from the video frames)', () {
    test('6 coin packs: amounts + EGP prices', () {
      expect(kPoolCoinPacks.length, 6);
      expect(
        kPoolCoinPacks.map((p) => p.amount).toList(),
        <int>[25000, 65000, 140000, 320000, 1000000, 2500000],
      );
      expect(
        kPoolCoinPacks.map((p) => p.egpPrice).toList(),
        <double>[49.99, 124.99, 249.99, 469.99, 1249.99, 2499.99],
      );
      expect(
        kPoolCoinPacks.map((p) => p.vipPoints).toList(),
        <int>[260, 728, 1664, 3848, 11180, 26000],
      );
      for (final p in kPoolCoinPacks) {
        expect(p.kind, PoolStoreProductKind.coins);
      }
    });

    test('6 cash packs: amounts + EGP prices', () {
      expect(kPoolCashPacks.length, 6);
      expect(
        kPoolCashPacks.map((p) => p.amount).toList(),
        <int>[22, 55, 121, 275, 880, 2200],
      );
      expect(
        kPoolCashPacks.map((p) => p.egpPrice).toList(),
        <double>[49.99, 124.99, 249.99, 469.99, 1249.99, 2499.99],
      );
      expect(
        kPoolCashPacks.map((p) => p.vipPoints).toList(),
        <int>[260, 728, 1664, 3848, 11180, 26000],
      );
      for (final p in kPoolCashPacks) {
        expect(p.kind, PoolStoreProductKind.cash);
      }
    });

    test('piggy / pass / deal / past-season / elite EGP prices', () {
      expect(kPoolPiggyBreakProduct.egpPrice, 99.99);
      expect(kPoolPassProduct.egpPrice, 249.99);
      expect(kPoolPassDealProduct.egpPrice, 124.99);
      expect(kPoolPastSeasonProduct.egpPrice, 249.99);
      expect(kPoolEliteProduct.egpPrice, 249.99);
      expect(kPoolStoreProducts.length, 6 + 6 + 5);
    });

    test('priceLabel falls back to the coded EGP price', () {
      expect(
        PoolStoreService.instance.priceLabel(kPoolCoinPacks.first),
        'EGP 49.99',
      );
      expect(
        PoolStoreService.instance.priceLabel(kPoolPassDealProduct),
        'EGP 124.99',
      );
    });
  });

  group('Cue rarity assignment', () {
    test('tiers split the 43-cue catalog, perks 1 / 2 / 3', () {
      for (final rarity in PoolCueRarity.values) {
        final cues = PoolCueOwnership.byRarity(rarity);
        expect(cues.length, greaterThanOrEqualTo(3));
        for (final cue in cues) {
          expect(cue.rarity, rarity);
          expect(cue.perks, rarity.perks);
        }
      }
      expect(PoolCueRarity.rare.perks, 1);
      expect(PoolCueRarity.epic.perks, 2);
      expect(PoolCueRarity.legendary.perks, 3);
      // Current split of the grown 43-cue catalog (was 4/4/4 on the
      // original 12 cues).
      expect(PoolCueOwnership.byRarity(PoolCueRarity.rare).length, 6);
      expect(PoolCueOwnership.byRarity(PoolCueRarity.epic).length, 21);
      expect(
        PoolCueOwnership.byRarity(PoolCueRarity.legendary).length,
        16,
      );
    });

    test('every cue has a rarity and the tiers cover the catalog', () {
      var total = 0;
      for (final rarity in PoolCueRarity.values) {
        total += PoolCueOwnership.byRarity(rarity).length;
      }
      expect(total, kPoolCues.length);
      expect(kPoolCues.length, 43);
    });
  });

  group('Surprise Boxes', () {
    test('defs: cash prices BUY 1 / BUY 3 from the frames', () {
      expect(kPoolSurpriseBoxDefs.length, 3);
      final rare = kPoolSurpriseBoxDefs[0];
      expect(rare.tier, PoolSurpriseBoxTier.rare);
      expect(rare.buy1Cash, 5);
      expect(rare.buy3Cash, 14);
      expect(rare.taglineEn, contains('1 perk'));
      final epic = kPoolSurpriseBoxDefs[1];
      expect(epic.tier, PoolSurpriseBoxTier.epic);
      expect(epic.buy1Cash, 16);
      expect(epic.buy3Cash, 44);
      expect(epic.taglineEn, contains('2 perks'));
      final legendary = kPoolSurpriseBoxDefs[2];
      expect(legendary.tier, PoolSurpriseBoxTier.legendary);
      expect(legendary.buy1Cash, 33);
      expect(legendary.buy3Cash, 89);
      expect(legendary.taglineEn, contains('3 perks'));
    });

    test('roll grants a cue of the correct rarity tier', () {
      for (final tier in PoolSurpriseBoxTier.values) {
        final expected = switch (tier) {
          PoolSurpriseBoxTier.rare => PoolCueRarity.rare,
          PoolSurpriseBoxTier.epic => PoolCueRarity.epic,
          PoolSurpriseBoxTier.legendary => PoolCueRarity.legendary,
        };
        for (var i = 0; i < 50; i++) {
          final ids = PoolBoxesService.rollSurpriseBox(
            tier,
            random: math.Random(i),
          );
          expect(ids.length, 1);
          expect(poolCueById(ids.first).rarity, expected);
        }
      }
    });

    test('BUY 3 grants 3 cues, all of the tier', () {
      for (final tier in PoolSurpriseBoxTier.values) {
        final expected = switch (tier) {
          PoolSurpriseBoxTier.rare => PoolCueRarity.rare,
          PoolSurpriseBoxTier.epic => PoolCueRarity.epic,
          PoolSurpriseBoxTier.legendary => PoolCueRarity.legendary,
        };
        final ids = PoolBoxesService.rollSurpriseBox(
          tier,
          count: 3,
          random: math.Random(7),
        );
        expect(ids.length, 3);
        for (final id in ids) {
          expect(poolCueById(id).rarity, expected);
        }
      }
    });
  });

  group('Free Rewards reset math', () {
    test('resetEndsAtMs: fresh period is now + 24h', () {
      const now = 1000000000000;
      expect(
        PoolFreeRewardsService.resetEndsAtMs(nowMs: now),
        now + const Duration(hours: 24).inMilliseconds,
      );
      expect(
        PoolFreeRewardsService.resetEndsAtMs(
          nowMs: now,
          storedResetMs: now + 3600000,
        ),
        now + 3600000,
      );
      expect(
        PoolFreeRewardsService.resetEndsAtMs(
          nowMs: now,
          storedResetMs: now - 1000,
        ),
        now + const Duration(hours: 24).inMilliseconds,
      );
    });

    test('claim once per period; claimable again after the reset', () async {
      final free = PoolFreeRewardsService();
      final t0 = DateTime(2026, 12, 6, 10);
      expect(await free.claim('instant50', now: t0), true);
      expect(await free.claim('instant50', now: t0), false);
      expect(await free.isClaimed('instant50', now: t0), true);
      expect(await free.isClaimed('coins1500', now: t0), false);
      // 25h later the period rolled over: everything is claimable again.
      final t1 = t0.add(const Duration(hours: 25));
      expect(await free.claim('instant50', now: t1), true);
      expect(await free.isClaimed('instant50', now: t1), true);
    });

    test('timeUntilReset shrinks inside the period', () async {
      final free = PoolFreeRewardsService();
      final t0 = DateTime(2026, 12, 6, 10);
      final first = await free.timeUntilResetNow(now: t0);
      expect(first, const Duration(hours: 24));
      final later = await free.timeUntilResetNow(
        now: t0.add(const Duration(hours: 2)),
      );
      expect(later, const Duration(hours: 22));
    });
  });

  group('Elite Shop gating', () {
    test('non-member cannot buy elite items or claim gems', () async {
      final elite = PoolEliteShopService();
      expect(await elite.isElite(), false);
      expect(await elite.canClaimGems(), false);
      expect(await elite.claimGems(), PoolEliteBuyResult.notElite);
      expect(await elite.canBuyCancun(), false);
      expect(await elite.buyCancun(), PoolEliteBuyResult.notElite);
      expect(await elite.buySnowball(), PoolEliteBuyResult.notElite);
      expect(await elite.buyLocksmith(), PoolEliteBuyResult.notElite);
      expect(await PoolWalletService().cash(), 0);
      expect(await PoolWalletService().coins(), 0);
    });

    test('member claims Bunch of Gems (+500 cash) once per day', () async {
      await PoolEliteService().setEliteMember(true);
      final elite = PoolEliteShopService();
      final day = DateTime(2026, 12, 6, 10);
      expect(await elite.canClaimGems(now: day), true);
      expect(await elite.claimGems(now: day), PoolEliteBuyResult.ok);
      expect(await PoolWalletService().cash(), 500);
      expect(await elite.claimGems(now: day), PoolEliteBuyResult.limitReached);
      expect(await PoolWalletService().cash(), 500);
      // Next day it is claimable again.
      expect(
        await elite.claimGems(now: day.add(const Duration(days: 1))),
        PoolEliteBuyResult.ok,
      );
      expect(await PoolWalletService().cash(), 1000);
    });

    test('member buys Cancun Pro Box once a day: 25 cash, 200-450 coins, 4 pieces',
        () async {
      await PoolEliteService().setEliteMember(true);
      await PoolWalletService().addCash(100);
      final elite = PoolEliteShopService();
      final day = DateTime(2026, 12, 6, 10);
      expect(await elite.canBuyCancun(now: day), true);
      expect(
        await elite.buyCancun(now: day, random: math.Random(3)),
        PoolEliteBuyResult.ok,
      );
      expect(await PoolWalletService().cash(), 75);
      final coins = await PoolWalletService().coins();
      expect(coins, inInclusiveRange(200, 450));
      expect(await elite.cuePieces(), 4);
      expect(
        await elite.buyCancun(now: day),
        PoolEliteBuyResult.limitReached,
      );
      expect(await PoolWalletService().cash(), 75);
    });

    test('member without cash cannot buy Cancun', () async {
      await PoolEliteService().setEliteMember(true);
      final elite = PoolEliteShopService();
      expect(await elite.buyCancun(), PoolEliteBuyResult.notEnoughCash);
    });

    test('member buys Snowball sticker (3000 cash) and Locksmith avatar (2000 cash)',
        () async {
      await PoolEliteService().setEliteMember(true);
      await PoolWalletService().addCash(6000);
      final elite = PoolEliteShopService();
      expect(await elite.buySnowball(), PoolEliteBuyResult.ok);
      expect(await PoolWalletService().cash(), 3000);
      expect(
        await PoolSocialService().ownedStickers(),
        contains(PoolEliteShopService.snowballStickerId),
      );
      expect(await elite.buySnowball(), PoolEliteBuyResult.alreadyOwned);
      expect(await elite.buyLocksmith(), PoolEliteBuyResult.ok);
      expect(await PoolWalletService().cash(), 1000);
      expect(
        await PoolSocialService().ownedAvatars(),
        contains(PoolEliteShopService.locksmithAvatarId),
      );
      expect(await elite.buyLocksmith(), PoolEliteBuyResult.alreadyOwned);
    });

    test('member without enough cash cannot buy Snowball/Locksmith', () async {
      await PoolEliteService().setEliteMember(true);
      final elite = PoolEliteShopService();
      expect(await elite.buySnowball(), PoolEliteBuyResult.notEnoughCash);
      expect(await elite.buyLocksmith(), PoolEliteBuyResult.notEnoughCash);
    });
  });

  group('Pool Pass real-money switch', () {
    test('legacy cash consts are kept, documented, unchanged', () {
      expect(PoolPassService.premiumPriceCash, 200);
      expect(PoolPassService.pastSeasonPriceCash, 150);
    });

    test('rollover remembers the reached level for the past-season offer',
        () async {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      await prefs.setInt(
        'pool_pass_season_start_ms',
        now.subtract(const Duration(days: 29)).millisecondsSinceEpoch,
      );
      await prefs.setInt('pool_pass_points', 450); // level 3
      await prefs.setBool('pool_pass_premium', true);
      final pass = PoolPassService();
      final unclaimed = await pass.rolloverIfEnded();
      expect(unclaimed, isNotNull);
      expect(await pass.pastOfferAvailable(), true);
      expect(await pass.pastOfferLevel(), 3);
      final rewards = await pass.buyPastSeasonRewards(3);
      // Premium grants TWO rewards per level: 3 levels x 2 = 6.
      expect(rewards.length, 6);
      expect(await pass.pastOfferAvailable(), false);
    });
  });
}
