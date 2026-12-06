import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_table_view.dart';

/// Render checks for the realistic (photo-base) match table.
/// Run with --update-goldens to (re)generate the reference PNGs, then
/// view them under test/goldens/. These are LOOK tests, not behaviour
/// tests: a human reads the PNGs and judges them against the Neon
/// World v2 table — the London table re-coloured violet (violet felt,
/// plum rails, plain black pockets with silver brackets, navy hall).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> renderTable(
    WidgetTester tester,
    PoolTablePainter painter, {
    required String golden,
  }) async {
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        // The test render must not include the DEBUG banner.
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF1E2B3C),
          body: Center(
            child: SizedBox(
              width: 844,
              height: 390,
              child: CustomPaint(size: const Size(844, 390), painter: painter),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(CustomPaint).first,
      matchesGoldenFile('goldens/$golden'),
    );
  }

  testWidgets('realistic match: racked table, cue + aim guide', (tester) async {
    // Real-async asset decode must run outside fake async.
    final image = await tester.runAsync(loadPoolTableImage);
    expect(image, isNotNull, reason: 'table photo asset must load in tests');
    final balls = poolRackedBalls();
    await renderTable(
      tester,
      PoolTablePainter(
        balls: balls,
        aimAngle: 0,
        power: 0.35,
        pulling: false,
        guide: poolAimGuide(balls, 0),
        showCueStick: true,
        placeX: null,
        placeY: null,
        ballInHand: false,
        tableImage: image,
      ),
      golden: 'pool_table_realistic_rack.png',
    );
  });

  testWidgets('realistic match: broken balls, pulled cue, called pocket',
      (tester) async {
    final image = await tester.runAsync(loadPoolTableImage);
    final balls = <PoolBall>[
      PoolBall(n: 0, x: 20, y: 25),
      PoolBall(n: 1, x: 62, y: 18),
      PoolBall(n: 2, x: 70, y: 31),
      PoolBall(n: 3, x: 55, y: 38),
      PoolBall(n: 8, x: 75, y: 25),
      PoolBall(n: 9, x: 80, y: 20),
      PoolBall(n: 11, x: 68, y: 14),
      PoolBall(n: 13, x: 45, y: 12),
      PoolBall(n: 15, x: 88, y: 40),
    ];
    // Aim from the cue ball at the 8-ball.
    final angle = _angleTo(balls[0], balls[4]);
    await renderTable(
      tester,
      PoolTablePainter(
        balls: balls,
        aimAngle: angle,
        power: 0.8,
        pulling: true,
        guide: poolAimGuide(balls, angle),
        showCueStick: true,
        placeX: null,
        placeY: null,
        ballInHand: false,
        tableImage: image,
        highlightPocket: 2,
      ),
      golden: 'pool_table_realistic_broken.png',
    );
  });

  testWidgets('fallback: no image still draws a violet Neon World table', (tester) async {
    final balls = poolRackedBalls();
    await renderTable(
      tester,
      PoolTablePainter(
        balls: balls,
        aimAngle: 0,
        power: 0.35,
        pulling: false,
        guide: poolAimGuide(balls, 0),
        showCueStick: true,
        placeX: null,
        placeY: null,
        ballInHand: false,
        tableImage: null,
      ),
      golden: 'pool_table_realistic_fallback.png',
    );
  });
}

double _angleTo(PoolBall from, PoolBall to) =>
    math.atan2(to.y - from.y, to.x - from.x);
