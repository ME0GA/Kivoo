import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_practice_replica.dart';
import 'package:kivoo/pool/pool_table_view.dart';

/// One still of the whole practice replica at the reference size, with the
/// real table texture in it rather than a flat plate, so the chrome and the
/// cloth can be judged together.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
  });

  testWidgets('replica still 844x390', (tester) async {
    final image = await tester.runAsync(loadPoolTableImage);
    expect(image, isNotNull, reason: 'table texture must load in tests');
    final balls = poolRackedBalls();
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: PoolPracticeReplica(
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
                  placeX: null,
                  placeY: null,
                  ballInHand: false,
                  tableImage: image,
                ),
              ),
            ),
            playerName: 'PLAYER_OFFV2',
            level: 1,
            remainingBalls: const <int>[1, 2, 3, 4, 5, 6, 8],
            statusText: 'Practice \u2014 shoot freely, no fouls',
            power: 0.0,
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
