import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_missions_catalog.dart';
import 'package:kivoo/pool/pool_missions_hub_screen.dart';

/// Muse's daily missions screen at 914x411, shot from the real widget tree
/// inside the hub chrome.
///
/// The numbers are the example catalog's; what the stills prove is that every
/// one of them is read from [PoolMissionsCatalog], that the four states (play,
/// claim, claimed, tomorrow) are the screen's own widgets, and that the
/// countdown is the gap between the server's clock and the server's reset
/// instant rather than anything the device works out.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A fixed server clock, so the countdown is not a moving part of the shot.
  const int serverNow = 1765000000000;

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

  Future<void> boot(WidgetTester tester, {PoolMissionsLoader? loader}) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolMissionsHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            loader: loader ?? () async => PoolMissionsCatalog.example(nowMs: serverNow),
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
      matchesGoldenFile('missions_stills/$name.png'),
    );
  }

  testWidgets('missions default 914x411', (tester) async {
    await boot(tester);
    expect(find.text('مهام خلصت النهاردة'), findsOneWidget, reason: 'the count is the server\'s own field');
    expect(find.text('2'), findsOneWidget, reason: 'two of three, in gold');
    expect(find.text('3/5'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('20/20'), findsOneWidget);
    expect(find.text('2/3'), findsOneWidget);
    expect(find.text('العب'), findsNWidgets(2), reason: 'the two playable rows');
    expect(find.text('استلم +150'), findsOneWidget, reason: 'one claim button, the only gold one');
    expect(find.text('غداً'), findsOneWidget, reason: 'the open-days row is locked until tomorrow');
    expect(find.text('07:42:18'), findsOneWidget, reason: 'the countdown starts at the server\'s gap');
    await shoot(tester, 'missions_default_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('missions empty 914x411', (tester) async {
    await boot(tester, loader: () async => PoolMissionsCatalog.empty(nowMs: serverNow));
    expect(find.text('مفيش مهام النهارده'), findsOneWidget);
    expect(find.textContaining('المهام الجديدة بتنزل'), findsOneWidget);
    expect(find.text('العب ماتش'), findsOneWidget);
    expect(find.text('مهام خلصت النهاردة'), findsNothing, reason: 'nothing to progress today');
    await shoot(tester, 'missions_empty_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('missions loading 914x411', (tester) async {
    await boot(tester, loader: () => Completer<PoolMissionsCatalog>().future);
    expect(find.text('المهام اليومية'), findsNothing, reason: 'the body is still the skeleton');
    await shoot(tester, 'missions_loading_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('missions all claimed 914x411', (tester) async {
    await boot(tester, loader: () async => PoolMissionsCatalog.allClaimed(nowMs: serverNow));
    expect(find.text('تم الاستلام ✓'), findsNWidgets(4), reason: 'every row keeps its place and says so');
    expect(find.text('استلم +150'), findsNothing, reason: 'no claim button is left');
    expect(find.text('3'), findsOneWidget, reason: 'three of three done');
    await shoot(tester, 'missions_all_claimed_914x411');
    await tester.pumpWidget(const SizedBox());
  });
}
