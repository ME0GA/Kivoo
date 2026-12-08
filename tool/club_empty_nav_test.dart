import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_clubs_screen.dart';

/// With no club the card carries two buttons, and until now neither of them
/// moved the tab strip. Muse's answer: the secondary one switches to بحث,
/// because searching is how a player finds a club.
void main() {
  testWidgets('بحث عن نادٍ leaves the empty card and opens search', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: PoolClubsScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'ar',
            isDarkMode: true,
          ),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('ليس لديك نادٍ بعد'), findsOneWidget);

    await tester.tap(find.text('بحث عن نادٍ'));
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('ليس لديك نادٍ بعد'), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
  });
}
