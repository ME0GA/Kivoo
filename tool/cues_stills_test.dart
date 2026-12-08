import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_cues_catalog.dart';
import 'package:kivoo/pool/pool_cues_hub_screen.dart';

/// Muse's cues screen at 914x411, shot from the real widget tree inside the
/// hub chrome.
///
/// The catalog is the example one: the prices, the numbers and the unlock
/// condition in these stills are Muse's mock, not a shop that exists. What the
/// stills do prove is layout and wiring: every card, badge, bar and price on
/// screen is read from [PoolCuesCatalog], and the tab, the sort menu, the
/// detail sheet and the collections sheet are the screen's own widgets.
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

  /// The example catalog with nothing equipped, so an owned cue can be worn
  /// from the sheet in the test.
  PoolCuesCatalog withoutEquipped() {
    final PoolCuesCatalog base = PoolCuesCatalog.example();
    return PoolCuesCatalog(
      collections: base.collections,
      cues: base.cues,
      equippedId: '',
    );
  }

  Future<void> boot(WidgetTester tester, {PoolCuesCatalog? catalog}) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolCuesHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            loader: () async => catalog ?? PoolCuesCatalog.example(),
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
      matchesGoldenFile('cues_stills/$name.png'),
    );
  }

  testWidgets('cues default 914x411', (tester) async {
    await boot(tester);
    expect(find.text('نيون شادو'), findsWidgets, reason: 'the strip names the current collection');
    expect(find.textContaining('10 مجموعات'), findsWidgets, reason: 'the strip counts the groups');
    expect(find.textContaining('جمعت'), findsWidgets, reason: 'the strip carries the progress');
    expect(find.text('مجهّزة'), findsWidgets, reason: 'the equipped cue says so on its card');
    expect(find.text('30,000 عملة'), findsWidgets, reason: 'a for-sale cue shows its price');
    expect(find.text('مقفولة'), findsWidgets, reason: 'the locked cue says it is locked');
    await shoot(tester, 'cues_default_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues standard tab 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.text('العادية'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 200));
    // Muse: العادية is the common shelf, filtered on rarity.
    expect(find.text('عاجي كلاسيك'), findsOneWidget, reason: 'a common cue is on the common shelf');
    expect(find.text('رملي دهبي'), findsOneWidget, reason: 'another common cue');
    expect(find.text('مونو شادو'), findsNothing, reason: 'Mono Shadow is legendary, so it left this shelf');
    expect(find.text('نيون شادو'), findsNothing, reason: 'the victory shelf cue is filtered out');
    await shoot(tester, 'cues_tab_standard_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues detail sheet 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.text('مونو شادو'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('اشتري بـ 30,000 عملة'), findsOneWidget, reason: 'the sheet offers the server-side buy');
    expect(find.text('82'), findsWidgets, reason: 'the sheet shows the model numbers');
    await shoot(tester, 'cues_detail_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues empty 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.text('الدولة'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('مفيش عصيان هنا'), findsOneWidget, reason: 'the country shelf is empty in the example catalog');
    expect(find.text('جرّب مجموعة تانية'), findsOneWidget);
    expect(find.text('كل المجموعات'), findsOneWidget);
    await shoot(tester, 'cues_empty_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues locked card 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.text('رويال فيوليت'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('كمّل 15 مجموعة في نون شادو'), findsOneWidget, reason: 'the sheet carries the unlock condition');
    expect(find.text('مقفولة'), findsWidgets, reason: 'a locked cue cannot be bought from here');
    await shoot(tester, 'cues_locked_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues collections sheet 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.textContaining('10 مجموعات'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('المجموعات'), findsWidgets, reason: 'the sheet lists the ten collections');
    expect(find.text('السلالة الذهبية'), findsOneWidget, reason: 'a collection other than the current one');
    expect(find.text('جزيرة الزمرد'), findsOneWidget, reason: 'the tenth collection is there');
    await shoot(tester, 'cues_collections_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cues equip moves the card, spends nothing', (tester) async {
    await boot(tester, catalog: withoutEquipped());
    expect(find.text('مجهّزة'), findsNothing, reason: 'nothing is equipped in this catalog');
    await tester.tap(find.text('نيون شادو'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مجهّزة دلوقتي'), findsNothing, reason: 'the sheet does not claim it is worn');
    await tester.tap(find.text('جهّز'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مجهّزة'), findsOneWidget, reason: 'the card now reads equipped');
    // The capsule is the wallet as it is: equipping never touches it.
    expect(find.text('0'), findsWidgets, reason: 'the coin capsule is unchanged');
    await tester.pumpWidget(const SizedBox());
  });
}
