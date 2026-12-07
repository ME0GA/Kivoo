import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_loading_screen.dart';
import 'package:kivoo/pool/pool_practice_replica.dart';
import 'package:kivoo/pool/pool_table_view.dart';

/// Stills of the pool at Mega's phone size, 800x360 landscape, so the
/// splash, the hub and the practice table can be judged at the size he
/// actually runs rather than the 844x390 design canvas.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
  });

  Future<void> setSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('splash 800x360', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await setSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PoolLoadingScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'en',
          isDarkMode: true,
          onLogout: () async {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('stills800/splash_800x360.png'),
    );
  });

  testWidgets('hub 800x360', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await setSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PoolHubScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'en',
          isDarkMode: true,
          onLogout: () async {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('stills800/hub_800x360.png'),
    );
  });

  testWidgets('practice table 800x360', (tester) async {
    final image = await tester.runAsync(loadPoolTableImage);
    expect(image, isNotNull, reason: 'table texture must load in tests');
    final balls = poolRackedBalls();
    await setSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: PoolPracticeReplica(
            playerName: 'MEGA',
            level: 1,
            remainingBalls: const <int>[1, 2, 3, 4, 5, 6, 8],
            statusText: 'Practice - shoot freely, no fouls',
            power: 0.4,
            table: SizedBox(
              width: kReplicaTableRect.width,
              height: kReplicaTableRect.height,
              child: CustomPaint(
                size: kReplicaTableRect.size,
                painter: PoolTablePainter(
                  balls: balls,
                  aimAngle: 0,
                  power: 0.4,
                  pulling: false,
                  guide: poolAimGuide(balls, 0),
                  showCueStick: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('stills800/practice_800x360.png'),
    );
  });
}
