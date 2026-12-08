import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_hub_screen.dart';

/// LOOK test for the video-style hub (red felt scene, video play-button
/// colours, navy panels, gold accents). Run with --update-goldens to
/// (re)generate the reference PNG, then view it under test/goldens/.
/// A human reads the PNG and judges it against the video hub frames.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// The hub draws its whole scene as about seventy PNGs through
  /// Image.asset. A widget test runs on a fake clock, so the codecs never
  /// run and every one of those images paints as nothing: the two hub
  /// goldens came out almost black, which is why they "failed" by 100%
  /// while the screen itself was fine. Precache them on the real event
  /// loop, then pump the frames that use them.
  Future<void> settle(WidgetTester tester) async {
    final BuildContext ctx = tester.element(find.byType(PoolHubScreen).first);
    await tester.runAsync(() async {
      final Directory dir = Directory('assets/hub');
      if (!dir.existsSync()) return;
      for (final FileSystemEntity f in dir.listSync()) {
        if (!f.path.endsWith('.png')) continue;
        final String name = f.uri.pathSegments.last;
        await precacheImage(AssetImage('assets/hub/$name'), ctx);
      }
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('hub: red felt scene + video play buttons (dark, 844x390)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    await settle(tester);
    await expectLater(
      find.byType(PoolHubScreen).first,
      matchesGoldenFile('goldens/pool_hub_red_scene_844x390.png'),
    );
  });

  testWidgets('hub: play buttons scrolled into view (dark, 844x390)', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
    await settle(tester);
    await tester.drag(find.byType(PoolHubScreen), const Offset(0, -600));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(PoolHubScreen).first,
      matchesGoldenFile('goldens/pool_hub_red_scene_play_844x390.png'),
    );
  });
}
