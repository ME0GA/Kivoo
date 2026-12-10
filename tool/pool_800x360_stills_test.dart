import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_fit_canvas.dart';
import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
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
    // Material's icon font, so the header icons, bell and rewards gift
    // render as icons instead of tofu boxes. The SDK lives at /tmp/fl on
    // the machine these stills were first recorded on, and under
    // ~/.flutter-sdk on this VM; try both.
    File? iconFile;
    for (final candidate in <String>[
      '/home/hatch/workspace/.flutter-sdk/flutter/bin/cache/artifacts/'
          'material_fonts/MaterialIcons-Regular.otf',
      '/tmp/fl/flutter/bin/cache/artifacts/material_fonts/'
          'MaterialIcons-Regular.otf',
    ]) {
      final f = File(candidate);
      if (f.existsSync()) {
        iconFile = f;
        break;
      }
    }
    if (iconFile != null) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(
          ByteData.sublistView(iconFile.readAsBytesSync()),
        ));
      await l.load();
    }
    // The HUD's numerals and display words are not set in Cairo; without
    // these two the still drew empty pills where the labels belong.
    final serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader(
      'ClubhouseSerif',
    )..addFont(Future<ByteData>.value(serif))).load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader(
      'Cinzel',
    )..addFont(Future<ByteData>.value(cinzel))).load();
  });

  Future<void> setSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  /// The hub paints its scene as about seventy PNGs through Image.asset. A
  /// widget test runs on a fake clock, so the codecs never run and the still
  /// comes out almost blank: the shooter was writing an empty frame and
  /// calling it the hub. Precache on the real event loop, then pump the
  /// frames that use the art.
  Future<void> settleArt(WidgetTester tester, Finder root) async {
    final BuildContext ctx = tester.element(root.first);
    await tester.runAsync(() async {
      final Directory dir = Directory('assets/hub');
      if (!dir.existsSync()) return;
      for (final FileSystemEntity f in dir.listSync()) {
        if (!f.path.endsWith('.png')) continue;
        await precacheImage(
          AssetImage('assets/hub/${f.uri.pathSegments.last}'),
          ctx,
        );
      }
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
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
        // The stage on its own, with the design's own sample values: the
        // hub screen computes its two header timers from the wall clock, so
        // shooting the screen made this golden drift on the minute.
        home: const PoolHubStage(
          stage: 4,
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'en',
          isDarkMode: true,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settleArt(tester, find.byType(PoolHubStage));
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
          body: PoolFitCanvas(
            child: PoolPracticeReplica(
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
                    // The harness loaded the shipped texture and never passed
                    // it on, so the still drew the no-texture fallback (the old
                    // violet cloth) instead of the table that ships.
                    tableImage: image,
                    balls: balls,
                    aimAngle: 0,
                    power: 0.4,
                    pulling: false,
                    guide: poolAimGuide(balls, 0),
                    showCueStick: true,
                    // The painter gained ball-in-hand placement after this
                    // harness was written. Nothing is being placed in a still,
                    // so the two coordinates stay null and the flag is off.
                    placeX: null,
                    placeY: null,
                    ballInHand: false,
                  ),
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
