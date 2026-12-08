import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_rewards_screen.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a second claim on the same day pays nothing', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 0,
      'pool_wallet_starter_granted': true,
    });
    final PoolDailyGiftService service = PoolDailyGiftService();
    final DateTime now = DateTime(2026, 12, 8, 12);

    final int before = await PoolWalletService().coins();
    final int? first = await service.claim(now: now);
    final int afterFirst = await PoolWalletService().coins();
    final int? second = await service.claim(now: now);
    final int afterSecond = await PoolWalletService().coins();

    expect(first, isNotNull, reason: 'the first claim of the day must pay');
    expect(afterFirst, before + first!,
        reason: 'the wallet must move by exactly the day gift');
    expect(second, isNull, reason: 'a second claim must return nothing');
    expect(afterSecond, afterFirst,
        reason: 'a second claim must not move the wallet');

    final PoolGiftState after = await service.state(now: now);
    expect(after.claimedToday, isTrue);
    expect(after.day, 1, reason: 'the first claim of a fresh week is day 1');
  });

  test('a claim the next day pays again and moves to day 2', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 0,
      'pool_wallet_starter_granted': true,
    });
    final PoolDailyGiftService service = PoolDailyGiftService();
    final DateTime day1 = DateTime(2026, 12, 8, 12);
    final DateTime day2 = DateTime(2026, 12, 9, 12);

    final int? first = await service.claim(now: day1);
    final int afterFirst = await PoolWalletService().coins();
    final int? second = await service.claim(now: day2);
    final int afterSecond = await PoolWalletService().coins();

    expect(first, isNotNull);
    expect(second, isNotNull);
    expect(afterSecond, afterFirst + second!);
    expect((await service.state(now: day2)).day, 2);
  });
}
