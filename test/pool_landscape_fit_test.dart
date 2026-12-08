import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/services.dart';

import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_loading_screen.dart';

/// The pool is landscape-only, and it has to fit the phones it runs on.
///
/// Mega opened the pool on a 1080x2400 phone (800x360 logical in
/// landscape at a device pixel ratio of 3) and both the splash and the
/// hub painted "BOTTOM OVERFLOWED" stripes: the splash by 98 px, the
/// hub's player card by 2 px. The splash was 68 px too tall even on the
/// 844x390 canvas the design was drawn at.
///
/// These are the sizes that matter: 800x360 is his phone, 844x390 is the
/// design canvas, 915x412 is a wider handset. Nothing here may overflow.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const landscape = <String, Size>{
    '800x360': Size(800, 360),
    '844x390': Size(844, 390),
    '915x412': Size(915, 412),
  };

  /// Pumps [screen] at [size] and returns every Flutter error it raised
  /// while laying out. A RenderFlex overflow arrives here as a
  /// FlutterError, which is exactly what painted the stripes Mega saw.
  Future<List<String>> pumpAt(
    WidgetTester tester,
    Widget screen,
    Size size,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <String>[];
    final original = FlutterError.onError!;
    FlutterError.onError = (details) => errors.add(details.exceptionAsString());
    try {
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: screen,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    } finally {
      FlutterError.onError = original;
    }
    return errors;
  }

  Widget hub() => PoolHubScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
      );

  Widget splash() => PoolLoadingScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
      );

  for (final entry in landscape.entries) {
    testWidgets('pool hub fits ${entry.key}', (tester) async {
      final errors = await pumpAt(tester, hub(), entry.value);
      expect(errors, isEmpty, reason: 'hub overflowed at ${entry.key}');
    });

    testWidgets('pool splash fits ${entry.key}', (tester) async {
      final errors = await pumpAt(tester, splash(), entry.value);
      expect(errors, isEmpty, reason: 'splash overflowed at ${entry.key}');
      // Let the entry timer run out so the test does not leave it
      // pending; the screen replaces itself with the hub, which is
      // allowed to do whatever it does offline.
      await tester.pump(const Duration(seconds: 4));
      await tester.pump(const Duration(seconds: 4));
    });
  }

  // The pool is landscape-only: the screens ask the platform to lock
  // landscape through SystemChrome, so a portrait window never shows a
  // portrait layout. The rotate gate that used to stand in front of the hub
  // is gone; what has to hold now is that the lock is asked for and the
  // stage is what gets built.
  for (final size in const <Size>[Size(360, 800), Size(390, 844)]) {
    testWidgets(
        'portrait asks for the landscape lock and builds the stage '
        '(${size.width.toInt()}x${size.height.toInt()})', (tester) async {
      final List<MethodCall> calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          calls.add(call);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final errors = await pumpAt(tester, hub(), size);
      expect(errors, isEmpty, reason: 'the stage itself overflowed');
      expect(find.text('لفّ الموبايل'), findsNothing);
      expect(find.byType(PoolHubStage), findsOneWidget);
      final List<MethodCall> locks = calls
          .where((MethodCall c) => c.method == 'SystemChrome.setPreferredOrientations')
          .toList();
      expect(locks, isNotEmpty,
          reason: 'the pool must ask the platform to lock landscape');
      expect((locks.last.arguments as List<Object?>).length, 2,
          reason: 'both landscape orientations are requested');
    });
  }
}
