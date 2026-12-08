import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_stats_catalog.dart';
import 'package:kivoo/pool/pool_stats_hub_screen.dart';

/// The empty state and the tiles are one fact: a player who has played nothing
/// has no numbers. These tests hold the two together, so the empty message can
/// never sit on top of the example set again.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the empty catalog is zeros in every period', () {
    final PoolStatsCatalog catalog = PoolStatsCatalog.empty();
    for (final PoolStatsPeriod period in PoolStatsPeriod.values) {
      final PoolStatsTotals? totals = catalog.totalsFor(period);
      expect(totals, isNotNull, reason: 'every period is answered, not just the season');
      expect(
        <int>[
          totals!.matches,
          totals.wins,
          totals.losses,
          totals.winRatePct,
          totals.bestStreak,
          totals.ballsPotted,
          totals.accuracyPct,
          totals.coinsEarned,
        ],
        everyElement(0),
        reason: 'nothing has been played in ${period.name}',
      );
      expect(catalog.matchesFor(period), isEmpty);
    }
    expect(catalog.player.trophies, 0);
    expect(catalog.player.rank, 0);
    expect(catalog.player.rankOf, 0);
    expect(catalog.player.levelFrom, 0);
    expect(catalog.player.levelPct, 0);
    expect(catalog.player.levelProgress, 0, reason: 'the level bar has nothing to fill');
    expect(catalog.favouriteCue, isNull, reason: 'no cue has been played with yet');
    expect(catalog.achievements, isEmpty);
  });

  testWidgets('the empty screen shows zeros, not the example set', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolStatsHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            loader: () async => PoolStatsCatalog.empty(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    while (tester.takeException() != null) {}

    // The message and the numbers are on screen together.
    expect(find.text('لسه ملعبتش أي ماتش'), findsOneWidget);
    for (final String example in <String>[
      '248', '142', '106', '57%', '1,834', '74%', '86,400', '12,480', '12 / 256', 'نيون شادو',
    ]) {
      expect(find.text(example), findsNothing, reason: 'the empty state must not carry $example');
    }
    // Eight tiles, each reading zero; the two percentage tiles carry the sign.
    expect(find.text('0'), findsWidgets);
    expect(find.text('0%'), findsWidgets);
    // Nothing has been ranked and nothing has been levelled, so those read as
    // absent rather than as "0 / 0".
    expect(find.text('—'), findsNWidgets(2));

    await tester.pumpWidget(const SizedBox());
  });
}
