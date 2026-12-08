import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_header_band.dart';
import 'package:kivoo/pool/pool_rewards_screen.dart';
import 'package:kivoo/pool/pool_rewards_view.dart';
import 'package:kivoo/pool/pool_shell.dart';
import 'package:kivoo/pool/pool_wallet.dart';

/// The week of gifts: the day math, the amounts it pays, and the screen that
/// shows them. Nothing here touches the network or a real wallet file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final DateTime day1 = DateTime(2026, 12, 8, 10, 0);
  DateTime plusDays(DateTime t, int n) =>
      DateTime(t.year, t.month, t.day + n, 10, 0);

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('the week is the design\'s seven amounts', () {
    expect(kPoolGiftWeek.length, 7);
    expect(
      kPoolGiftWeek.map((PoolGiftDay d) => d.coins).toList(),
      <int>[100, 150, 500, 200, 250, 300, 1000],
    );
    expect(kPoolGiftWeek.where((PoolGiftDay d) => d.bigPrize).length, 1);
    expect(kPoolGiftWeek.last.bigPrize, isTrue);
  });

  test('a fresh player starts on day 1 with nothing claimed', () async {
    final PoolGiftState s = await PoolDailyGiftService().state(now: day1);
    expect(s.day, 1);
    expect(s.claimedToday, isFalse);
    expect(s.coins, 100);
  });

  test('claiming pays the day and cannot pay twice in one day', () async {
    final PoolDailyGiftService svc = PoolDailyGiftService();
    final int before = await PoolWalletService().coins();
    expect(await svc.claim(now: day1), 100);
    expect(await PoolWalletService().coins(), before + 100);
    expect(await svc.claim(now: day1), isNull);
    expect(await PoolWalletService().coins(), before + 100);
    final PoolGiftState s = await svc.state(now: day1);
    expect(s.day, 1);
    expect(s.claimedToday, isTrue);
  });

  test('the next day moves on, and a missed day starts the week again',
      () async {
    final PoolDailyGiftService svc = PoolDailyGiftService();
    await svc.claim(now: day1);
    final PoolGiftState next = await svc.state(now: plusDays(day1, 1));
    expect(next.day, 2);
    expect(next.claimedToday, isFalse);
    expect(next.coins, 150);

    // Skipped a day entirely: back to day 1, nothing carried over.
    final PoolGiftState afterGap = await svc.state(now: plusDays(day1, 3));
    expect(afterGap.day, 1);
    expect(afterGap.claimedToday, isFalse);
  });

  test('seven days in a row pays the big prize and wraps to day 1', () async {
    final PoolDailyGiftService svc = PoolDailyGiftService();
    final List<int?> paid = <int?>[];
    for (int i = 0; i < 7; i++) {
      paid.add(await svc.claim(now: plusDays(day1, i)));
    }
    expect(paid, <int>[100, 150, 500, 200, 250, 300, 1000]);
    final PoolGiftState wrapped = await svc.state(now: plusDays(day1, 7));
    expect(wrapped.day, 1);
    expect(wrapped.claimedToday, isFalse);
  });

  testWidgets('the screen shows the design\'s day and pays the claim',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: const PoolRewardsScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
          ),
        ),
      ),
    );
    // Two pumps: one for the build, one for the claim state landing.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('هدايا الأسبوع'), findsOneWidget);
    expect(find.text('استلم هديتك'), findsOneWidget);
    expect(find.text('100'), findsWidgets);

    final int before = await PoolWalletService().coins();
    await tester.tap(find.text('استلم هديتك'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(await PoolWalletService().coins(), before + 100);
    expect(find.text('استلمت هديتك'), findsOneWidget);
  });

  testWidgets('the header coin pill follows a claim without a remount',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: const PoolRewardsScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    Finder pill(String text) => find.descendant(
          of: find.byType(PoolCoinPill),
          matching: find.text(text),
        );
    expect(pill('0'), findsOneWidget);

    await tester.tap(find.text('استلم هديتك'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    // Day 1 pays 100; the pill is the same widget instance as before the
    // tap, so this only passes if it listened to the wallet.
    expect(pill('100'), findsOneWidget);
  });
}
