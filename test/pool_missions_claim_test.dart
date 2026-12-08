import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_missions_catalog.dart';
import 'package:kivoo/pool/pool_missions_hub_screen.dart';

/// The one rule this screen exists under: it may not credit a coin.
///
/// The claim button is inert. Tapping it explains that the claim is verified on
/// the server and changes nothing: the row keeps its claim button, no row flips
/// to "claimed", and nothing on the screen moves a balance. If this test ever
/// fails, a client-side credit has crept back in.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const int serverNow = 1765000000000;

  Future<void> boot(WidgetTester tester, PoolMissionsCatalog catalog) async {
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
          child: PoolMissionsHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
            loader: () async => catalog,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    while (tester.takeException() != null) {}
  }

  testWidgets('the claim button credits nothing and says the server decides', (tester) async {
    await boot(tester, PoolMissionsCatalog.example(nowMs: serverNow));

    expect(find.text('استلم +150'), findsOneWidget);
    expect(find.text('تم الاستلام ✓'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('mission-claim-pot20')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byKey(const ValueKey<String>('mission-claim-note')), findsOneWidget,
        reason: 'the tap explains, it does not claim');
    expect(find.text('الاستلام بيتأكد من السيرفر'), findsOneWidget);
    // The row is exactly as it was: no local claim, no local coin.
    expect(find.text('استلم +150'), findsOneWidget, reason: 'the claim button is still there');
    expect(find.text('تم الاستلام ✓'), findsNothing, reason: 'nothing was claimed on the device');
    expect(find.text('من 3 مهام'), findsOneWidget, reason: 'the day\'s count did not move either');

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the countdown is the server gap, not the device clock', (tester) async {
    await boot(tester, PoolMissionsCatalog.example(nowMs: serverNow));
    // resetAtMs - serverNowMs is 7h42m18s whatever the device thinks the time is.
    expect(find.text('07:42:18'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a mission with no counter left today cannot be claimed', (tester) async {
    await boot(tester, PoolMissionsCatalog.example(nowMs: serverNow));
    expect(find.text('غداً'), findsOneWidget, reason: 'the open-days row is locked until tomorrow');
    expect(find.byKey(const ValueKey<String>('mission-claim-open3')), findsNothing,
        reason: 'a locked row has no claim path at all');
    await tester.pumpWidget(const SizedBox());
  });
}
