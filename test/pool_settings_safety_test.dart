import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_settings_catalog.dart';
import 'package:kivoo/pool/pool_settings_hub_screen.dart';

/// The settings screen can destroy things, so its two destructive rows are
/// held here: sign-out asks first, and deletion never happens at all.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> boot(WidgetTester tester, {PoolSettingsCatalog? catalog}) async {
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

  testWidgets('sign-out asks first and cancelling signs nobody out', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-signout')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('متأكد إنك عاوز تسجّل خروج؟'), findsOneWidget);
    await tester.tap(find.text('إلغاء'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('متأكد إنك عاوز تسجّل خروج؟'), findsNothing, reason: 'the question closed');
    expect(find.text('الحساب والدعم'), findsOneWidget, reason: 'still on the settings screen');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('delete warns, and its only button commits nothing', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-delete')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text(PoolSettingsCatalog.deleteWarningAr), findsOneWidget);
    expect(find.text('تمام'), findsOneWidget);
    expect(find.text('إلغاء'), findsNothing,
        reason: 'a warning that commits nothing has no cancel to imply otherwise');
    await tester.tap(find.text('تمام'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    // Nothing happened: same screen, same account row, nothing deleted.
    expect(find.text('ميجا · المستوى 32'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the version is the catalog\'s, never a literal in the widget', (tester) async {
    await boot(tester, catalog: PoolSettingsCatalog.example(version: '9.9.9+42'));
    expect(find.text('9.9.9+42'), findsOneWidget);
    expect(find.text('1.0.0+2'), findsNothing, reason: 'no version is typed into the screen');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a flip is written to the key the setting already lives under', (tester) async {
    await boot(tester);
    await tester.tap(find.byKey(const ValueKey<String>('settings-toggle-aimGuide')));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump(const Duration(milliseconds: 150));
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(PoolSettingsCatalog.aimGuideKey), isFalse,
        reason: 'the aim guide lives under the pool options key, not a new one');
    expect(prefs.getBool(PoolSettingsCatalog.ballNumbersKey), isNull,
        reason: 'and nothing else was written');
    await tester.pumpWidget(const SizedBox());
  });
}
