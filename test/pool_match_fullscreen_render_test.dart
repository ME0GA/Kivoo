import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_engine.dart';
import 'package:kivoo/pool/pool_local_game_screen.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_table_view.dart';

/// Full-screen look tests for the real match screen (exact-match
/// round): the REAL [PoolLocalGameScreen] — same table painter, header,
/// player cards, left power bar and right balls rail the player sees —
/// pumped at 844x390 landscape and compared against the video frame
/// match-t300.jpg. Run with --update-goldens to (re)generate the
/// reference PNGs, then view them under test/goldens/ next to the frame.
///
/// Why the LOCAL screen and not the online one: the online screen's
/// initState touches FirebaseAuth + a live SocketService (20s
/// reconnect timer), which trips the test invariant; the local screen
/// is the same match UI (same painter, same chrome) with no Firebase
/// or socket dependency — its initState only loads the table photo,
/// reads SharedPreferences settings and stops music. What is real
/// here: the whole widget tree, the photo table, the vignette, the
/// 3D balls, the cue and the guide. What is stood-in: the match is
/// Pass n' Play (names MEGA / Susan, like the frame) instead of an
/// online match, and the balls are the opening rack, not mid-game.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The match screen's initState calls SoundManager.stopMusic(),
  /// whose AudioPlayer opens the audioplayers global channels; no
  /// platform plugin exists in tests, so the uncaught
  /// MissingPluginException from the global event channel would fail
  /// the test. Mock both global channels (method + events) to
  /// no-ops before pumping — production audio is untouched.
  void mockAudioChannels(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (MethodCall call) async => null,
    );
    // The global events channel is an EventChannel, but it speaks
    // the method codec: a MethodChannel mock answering 'listen'
    // with null opens the broadcast stream silently.
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global/events'),
      (MethodCall call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (MethodCall call) async {
        // The player id is a Dart-side UUID: the platform 'create'
        // call carries it, and the per-player event channel
        // (xyz.luan/audioplayers/events/<id>) is subscribed right
        // after create returns — so install its mock here, from the
        // call's own arguments, before returning.
        if (call.method == 'create') {
          final args = call.arguments;
          final playerId = args is Map
              ? args['playerId'] as String?
              : args as String?;
          if (playerId != null) {
            messenger.setMockMethodCallHandler(
              MethodChannel('xyz.luan/audioplayers/events/$playerId'),
              (MethodCall c) async => null,
            );
          }
        }
        return null;
      },
    );
  }

  Future<void> pumpMatch(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    mockAudioChannels(tester);
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PoolLocalGameScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'English',
          isDarkMode: true,
          // Perfect rack: goldens must not depend on the match seed.
          variationSeed: 0,
          config: const PoolMatchConfig(
            mode: PoolMatchMode.passNPlay,
            player1Name: 'MEGA',
            player2Name: 'Susan',
          ),
        ),
      ),
    );
    await tester.pump();
    // The screen loads the table photo in initState on real async;
    // let that finish, then apply the setState.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(seconds: 1));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('full match screen, 844x390 landscape (vs frame t300)',
      (tester) async {
    await pumpMatch(tester);
    await expectLater(
      find.byType(PoolLocalGameScreen).first,
      matchesGoldenFile('goldens/pool_match_fullscreen.png'),
    );
  });

  testWidgets('full match screen, aim dragged down-right: cue follows guide',
      (tester) async {
    await pumpMatch(tester);
    // Aim by dragging on the table, away from the cue ball: the
    // drag starts right of the cue ball and ends down-right, so the
    // aim angle (and with it the cue + the guide) rotates to ~+17°.
    // The drag stays on open felt: starting it on the top-right
    // spin button swallows the gesture (the button's tap
    // recogniser wins the arena), so the start point is kept
    // below/right of the button.
    final table = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is PoolTablePainter,
    );
    // The reworked table draws two painter layers (art + cue), so the
    // predicate matches twice; the geometry is the same on both.
    final center = tester.getCenter(table.first);
    final size = tester.getSize(table.first);
    // Cue ball sits at table (25, 25): px offset ((25+4)/108,
    // (25+4)/58) of the table size from its top-left.
    final topLeft = center - Offset(size.width / 2, size.height / 2);
    final cuePx = topLeft +
        Offset(size.width * 29 / 108, size.height * 29 / 58);
    final gesture = await tester.startGesture(cuePx + const Offset(60, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(20, 15));
    await tester.pump();
    await gesture.moveBy(const Offset(20, 15));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(PoolLocalGameScreen).first,
      matchesGoldenFile('goldens/pool_match_fullscreen_aim.png'),
    );
  });

  test('aim coupling: cue direction == guide direction, all angles', () {
    // Geometry proof for the coupling invariant: the cue stick is
    // drawn along (cos a, sin a) from the cue ball, and the aim
    // guide from poolAimGuide(balls, a) must point the same way —
    // otherwise the stick and the line would visibly disagree.
    final balls = <PoolBall>[
      PoolBall(n: 0, x: 25, y: 25),
      PoolBall(n: 1, x: 62, y: 18),
      PoolBall(n: 8, x: 75, y: 25),
    ];
    for (var deg = -170; deg <= 170; deg += 10) {
      final a = deg * math.pi / 180;
      final guide = poolAimGuide(balls, a);
      final cueDir = Offset(math.cos(a), math.sin(a));
      final wall = Offset(guide.wallX, guide.wallY) - const Offset(25, 25);
      final guideDir = wall / wall.distance;
      final dot = cueDir.dx * guideDir.dx + cueDir.dy * guideDir.dy;
      expect(
        dot,
        closeTo(1.0, 1e-9),
        reason: 'cue and guide must agree at $deg° (dot=$dot)',
      );
    }
  });

  testWidgets('painter: cue still drawn when the guideline is off',
      (tester) async {
    // Regression for the coupling bug: the cue used to be drawn
    // only inside the `guide != null` block, so switching the
    // guideline off hid the stick too. With guide null and
    // showCueStick true the cue must still be visible (no guide
    // line in this golden, cue present, pivoting on the cue ball).
    final image = await tester.runAsync(loadPoolTableImage);
    expect(image, isNotNull);
    final balls = <PoolBall>[
      PoolBall(n: 0, x: 25, y: 25),
      PoolBall(n: 4, x: 62, y: 18),
      PoolBall(n: 8, x: 75, y: 25),
    ];
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFF1E2B3C),
          body: Center(
            child: SizedBox(
              width: 844,
              height: 390,
              child: CustomPaint(
                size: const Size(844, 390),
                painter: PoolTablePainter(
                  balls: balls,
                  aimAngle: -0.6,
                  power: 0.35,
                  pulling: false,
                  guide: null,
                  showCueStick: true,
                  placeX: null,
                  placeY: null,
                  ballInHand: false,
                  tableImage: image,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(CustomPaint).first,
      matchesGoldenFile('goldens/pool_table_realistic_no_guide_cue.png'),
    );
  });
}
