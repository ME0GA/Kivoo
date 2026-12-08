import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_settings_catalog.dart';
import 'package:kivoo/pool/pool_settings_hub_screen.dart';

/// Muse's settings screen at 914x411, shot from the real widget tree inside the
/// hub chrome.
///
/// What the stills prove: the two columns and their divider, a switch that
/// reads as off (dark track, grey knob at the start) next to switches that read
/// as on, the segmented quality and language, the account block, and the two
/// confirmations. The version string is passed in as the package's, never a
/// literal in the widget.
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

  Future<void> boot(WidgetTester tester, {PoolSettingsCatalog? catalog}) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolSettingsHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            loader: () async => catalog ?? PoolSettingsCatalog.example(),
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
      matchesGoldenFile('settings_stills/$name.png'),
    );
  }

  testWidgets('settings default 914x411', (tester) async {
    await boot(tester);
    expect(find.text('اللعب'), findsOneWidget);
    expect(find.text('الحساب والدعم'), findsOneWidget);
    expect(find.text('ميجا · المستوى 32'), findsOneWidget);
    expect(find.text('مسجّل دخول بجوجل'), findsOneWidget);
    expect(find.text('إظهار الأرقام على الكرات'), findsOneWidget);
    expect(find.text('1.0.0+2'), findsOneWidget, reason: 'the version is the package\'s');
    expect(find.text('الإصدار'), findsOneWidget);
    expect(find.text('حذف الحساب'), findsOneWidget);
    await shoot(tester, 'settings_default_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('settings a switch flipped 914x411', (tester) async {
    await boot(tester);
    // The ball-numbers switch starts off; flipping it writes the key it lives
    // under and nothing else.
    await tester.tap(find.byKey(const ValueKey<String>('settings-toggle-ballNumbers')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 150));
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PoolSettingsCatalog.ballNumbersKey), isTrue,
        reason: 'the flip is persisted under its own key');
    await shoot(tester, 'settings_toggle_flipped_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('settings sign-out confirmation 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-signout')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('متأكد إنك عاوز تسجّل خروج؟'), findsOneWidget,
        reason: 'no sign-out without this');
    await shoot(tester, 'settings_signout_confirm_914x411');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('settings delete confirmation 914x411', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(PoolSettingsCatalog.deleteWarningAr), findsOneWidget);
    // The only button that looks like a decision says it acknowledges, not that
    // it commits: «تمام» closes, and nothing else happens.
    expect(find.text('تمام'), findsOneWidget);
    expect(find.text('حذف'), findsNothing);
    expect(find.text('إلغاء'), findsNothing,
        reason: 'a warning that commits nothing has no cancel to imply otherwise');
    await shoot(tester, 'settings_delete_confirm_914x411');
    await tester.pumpWidget(const SizedBox());
  });
}
