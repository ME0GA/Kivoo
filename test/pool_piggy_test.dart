import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_store.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('Piggy Bank break math', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('claimPiggy moves the whole piggy into coins', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(1000);
      expect(await wallet.piggy(), 50);
      expect(await wallet.claimPiggy(), 50);
      expect(await wallet.piggy(), 0);
      expect(await wallet.coins(), 1050);
    });

    test('vipPointsForPiggy: 1 point per 250 coins saved', () {
      expect(PoolVipService.vipPointsForPiggy(0), 0);
      expect(PoolVipService.vipPointsForPiggy(249), 0);
      expect(PoolVipService.vipPointsForPiggy(250), 1);
      expect(PoolVipService.vipPointsForPiggy(500), 2);
      expect(PoolVipService.vipPointsForPiggy(152000), 608);
      expect(PoolVipService.vipPointsForPiggy(175000), 700);
    });
  });

  group('Piggy Bank expiry', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('deadline is set when the piggy first becomes full (now + 24h)',
        () async {
      final wallet = PoolWalletService();
      final before = DateTime.now().millisecondsSinceEpoch;
      await wallet.addCoins(3500000); // 5% of 3.5M = 175,000 = cap
      expect(await wallet.piggy(), PoolWalletService.piggyCap);
      final deadline = await wallet.piggyDeadlineMs();
      expect(deadline, isNotNull);
      final after = DateTime.now().millisecondsSinceEpoch;
      // Deadline is now + 24h (within the test's own runtime).
      expect(
        deadline!,
        greaterThanOrEqualTo(
          before + PoolWalletService.piggyFullLifetime.inMilliseconds,
        ),
      );
      expect(
        deadline,
        lessThanOrEqualTo(
          after + PoolWalletService.piggyFullLifetime.inMilliseconds,
        ),
      );
      expect(await wallet.isPiggyExpired(), isFalse);
    });

    test('no deadline while the piggy is not full', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(1000);
      expect(await wallet.piggyDeadlineMs(), isNull);
      expect(await wallet.isPiggyExpired(), isFalse);
    });

    test('countdown math: HH:MM:SS', () {
      expect(
        PoolWalletService.formatCountdown(
          const Duration(hours: 23, minutes: 59, seconds: 5),
        ),
        '23:59:05',
      );
      expect(
        PoolWalletService.formatCountdown(const Duration(hours: 1)),
        '01:00:00',
      );
      expect(
        PoolWalletService.formatCountdown(Duration.zero),
        '00:00:00',
      );
      expect(
        PoolWalletService.formatCountdown(
          const Duration(seconds: -30),
        ),
        '00:00:00',
      );
    });

    test('expired piggy resets to 0 and the deadline clears', () async {
      final past = DateTime.now().millisecondsSinceEpoch - 1000;
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pool_wallet_piggy': 5000,
        'pool_wallet_piggy_deadline_ms': past,
      });
      final wallet = PoolWalletService();
      expect(await wallet.isPiggyExpired(), isTrue);
      expect(await wallet.expirePiggyIfNeeded(), isTrue);
      expect(await wallet.piggy(), 0);
      expect(await wallet.piggyDeadlineMs(), isNull);
      expect(await wallet.isPiggyExpired(), isFalse);
    });

    test('claimPiggy clears the full-piggy deadline', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(3500000);
      expect(await wallet.piggyDeadlineMs(), isNotNull);
      await wallet.claimPiggy();
      expect(await wallet.piggyDeadlineMs(), isNull);
    });
  });

  group('Piggy Bank cap + tier fill rates', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('cap is 175000 (the videos show 152k/175k saved)', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(10000000);
      expect(PoolWalletService.piggyCap, 175000);
      expect(await wallet.piggy(), 175000);
    });

    test('tier shares: Bronze 5%, Silver 7%, Gold 10%, Platinum 15%',
        () {
      expect(PoolWalletService.piggyShareForTrophies(0), 0.05);
      expect(PoolWalletService.piggyShareForTrophies(199), 0.05);
      expect(PoolWalletService.piggyShareForTrophies(200), 0.07);
      expect(PoolWalletService.piggyShareForTrophies(499), 0.07);
      expect(PoolWalletService.piggyShareForTrophies(500), 0.10);
      expect(PoolWalletService.piggyShareForTrophies(999), 0.10);
      expect(PoolWalletService.piggyShareForTrophies(1000), 0.15);
      expect(PoolWalletService.piggyShareForTrophies(5000), 0.15);
    });

    test('Gold tier fills the piggy at 10% of coins earned', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'pool_trophies': 500,
      });
      final wallet = PoolWalletService();
      await wallet.addCoins(1000);
      expect(await wallet.piggy(), 100);
    });

    test('Bronze tier (default) fills at 5%', () async {
      final wallet = PoolWalletService();
      await wallet.addCoins(1000);
      expect(await wallet.piggy(), 50);
    });
  });

  group('Piggy Bank store catalog', () {
    test('piggy break product id + EGP 99.99 label', () {
      expect(kPoolPiggyBreakProduct.id, 'kivoo_pool_piggy_break');
      expect(
        kPoolPiggyBreakProduct.kind,
        PoolStoreProductKind.piggyBreak,
      );
      expect(kPoolPiggyBreakProduct.egpPrice, 99.99);
      // Store unavailable before publishing: the button shows the real
      // coded EGP price, never a free break.
      expect(
        PoolStoreService.instance.priceLabel(kPoolPiggyBreakProduct),
        'EGP 99.99',
      );
      expect(PoolStoreService.instance.isStoreAvailable, isFalse);
    });
  });
}
