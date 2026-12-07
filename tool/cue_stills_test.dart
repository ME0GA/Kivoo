import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_cues_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
  });

  for (final s in <Size>[const Size(844, 390), const Size(844, 800)]) {
    testWidgets('cue grid ${s.width.toInt()}x${s.height.toInt()}',
        (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      tester.view.physicalSize = s;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: PoolCuesScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'English',
            isDarkMode: true,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final tab = find.text('Standard');
      if (tab.evaluate().isNotEmpty) {
        await tester.tap(tab.first, warnIfMissed: false);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }
      await expectLater(
        find.byType(PoolCuesScreen).first,
        matchesGoldenFile(
            'cue_stills/grid_${s.width.toInt()}x${s.height.toInt()}.png'),
      );
    });
  }
}
