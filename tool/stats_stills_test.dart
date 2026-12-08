import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_stats_catalog.dart';
import 'package:kivoo/pool/pool_stats_hub_screen.dart';

/// Muse's stats screen at 914x411, shot from the real widget tree inside the
/// hub chrome.
///
/// The numbers are the example catalog's: matches, wins, accuracy, rank and the
/// rest are placeholders the server will own. What the stills prove is that
/// every one of them is read from [PoolStatsCatalog] for the selected period,
/// and that the tabs, the period selector, the empty state and the match rows
/// are the screen's own widgets.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final ByteData bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final String fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final FontLoader l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    final File iconFile = File(
      '/tmp/fl/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (iconFile.existsSync()) {
      final FontLoader l = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(ByteData.sublistView(iconFile.readAsBytesSync())));
      await l.load();
    }
    final ByteData serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')..addFont(Future<ByteData>.value(serif))).load();
    final ByteData cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
  });

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  Future<void> boot(WidgetTester tester, {PoolStatsCatalog? catalog}) async {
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
            loader: () async => catalog ?? PoolStatsCatalog.example(),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    while (tester.takeException() != null) {}
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 250));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('stats_stills/$name.png'),
    );
  }

  testWidgets('stats default 914x411', (tester) async {
    await boot(tester);
    expect(find.text('248'), findsOneWidget, reason: 'the season matches count is the model\'s');
    expect(find.text('57%'), findsOneWidget, reason: 'the win rate is the model\'s own field');
    expect(find.text('86,400'), findsOneWidget, reason: 'coins earned come from the model');
    expect(find.text('12480'), findsNothing, reason: 'counts are grouped for reading');
    expect(find.text('12,480'), findsOneWidget, reason: 'trophies are grouped');
    expect(find.text('نيون شادو'), findsOneWidget, reason: 'the favourite cue is named');
    expect(find.text('فوز'), findsWidgets, reason: 'won rows are marked');
    expect(find.text('خسارة'), findsOneWidget, reason: 'the lost row is marked');
    await shoot(tester, 'stats_default_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stats empty 914x411', (tester) async {
    await boot(tester, catalog: PoolStatsCatalog.empty());
    expect(find.text('لسه ملعبتش أي ماتش'), findsOneWidget, reason: 'the empty state is hers');
    expect(find.text('العب دلوقتي'), findsOneWidget);
    // A player who played nothing has no example numbers anywhere on screen.
    for (final String example in <String>['248', '142', '106', '57%', '1,834', '74%', '86,400', '12,480', '12 / 256', 'نيون شادو']) {
      expect(find.text(example), findsNothing, reason: 'the empty state must not carry $example');
    }
    // Three on the screen (win rate, accuracy, the level bar) and one in the
    // hub strip's own progress run, which is not this screen's number.
    expect(find.text('0%'), findsNWidgets(4), reason: 'win rate, accuracy and the level bar read zero');
    expect(find.text('—'), findsNWidgets(2), reason: 'no rank and no level progress yet');
    await shoot(tester, 'stats_empty_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stats matches tab 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('stats-tab-matches')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('كابتن رامي'), findsOneWidget, reason: 'the opponents are the model\'s');
    expect(find.text('العملات المكتسبة'), findsNothing, reason: 'the tiles belong to the overview');
    expect(find.text('آخر 4 من 248 ماتش'), findsOneWidget, reason: 'the panel says how much of the period it shows');
    await shoot(tester, 'stats_matches_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stats all time period 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.text('هذا الموسم'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.tap(find.text('كل الوقت').last);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('612'), findsOneWidget, reason: 'the whole period set swaps, nothing is recomputed');
    expect(find.text('248'), findsNothing, reason: 'the season count is gone');
    expect(find.text('سلطان'), findsOneWidget, reason: 'the match list follows the period too');
    await shoot(tester, 'stats_all_time_914x411');
    await tester.pumpWidget(const SizedBox());
  });
}
