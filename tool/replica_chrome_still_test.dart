import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/pool/pool_practice_replica.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
  });
  testWidgets('replica chrome still 844x390', (tester) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: PoolPracticeReplica(
            table: Container(color: const Color(0xFF2A1240)),
            playerName: 'MEGA',
            level: 100,
            remainingBalls: const [1, 2, 3, 4, 5, 6, 8],
            statusText: 'You are Solids!',
            power: 0.72,
            avatarInitial: 'M',
            avatarColors: const [Color(0xFFF7C95C), Color(0xFFB45309)],
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump(const Duration(milliseconds: 100));
    await expectLater(
      find.byType(PoolPracticeReplica),
      matchesGoldenFile('replica_stills/chrome_844x390.png'),
    );
  });
}
