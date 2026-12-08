import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_hub_screen.dart';

/// LOOK test for the video-style hub (red felt scene, video play-button
/// colours, navy panels, gold accents). Run with --update-goldens to
/// (re)generate the reference PNG, then view it under test/goldens/.
/// A human reads the PNG and judges it against the video hub frames.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The hub title is set in Cinzel. Whether the test environment resolves a
  // pubspec font depends on the Flutter version, which is how these two
  // goldens came to hold empty glyph boxes for «Kivoo Pool» while the screen
  // drew it correctly: the font was simply not there when they were recorded.
  // Loading it here pins the render on every machine.
  setUpAll(() async {
    final ByteData cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader(
      'Cinzel',
    )..addFont(Future<ByteData>.value(cinzel))).load();
  });

  /// The hub draws its whole scene as about seventy PNGs through
  /// Image.asset. A widget test runs on a fake clock, so the codecs never
  /// run and every one of those images paints as nothing: the two hub
  /// goldens came out almost black, which is why they "failed" by 100%
  /// while the screen itself was fine. Precache them on the real event
  /// loop, then pump the frames that use them.
  Future<void> settle(WidgetTester tester) async {
    final BuildContext ctx = tester.element(find.byType(PoolHubScreen).first);
    await tester.pump();

    // Precache every PNG the hub draws, not only the ones under assets/hub:
    // the scene also pulls from assets/muse, and an image that was not
    // precached decodes on a frame the test cannot predict, which is how two
    // runs of this test came out a few thousand pixels apart.
    final Set<String> assets = <String>{};
    for (final Element e in find.byType(Image).evaluate()) {
      final ImageProvider provider = (e.widget as Image).image;
      if (provider is AssetImage) assets.add(provider.assetName);
    }
    for (final String dir in <String>['assets/hub', 'assets/muse']) {
      final Directory d = Directory(dir);
      if (!d.existsSync()) continue;
      for (final FileSystemEntity f in d.listSync()) {
        if (!f.path.endsWith('.png')) continue;
        assets.add('$dir/${f.uri.pathSegments.last}');
      }
    }

    await tester.runAsync(() async {
      for (final String name in assets) {
        await precacheImage(AssetImage(name), ctx);
      }
    });
    for (int i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 300));
    }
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
          // The CLAIM BONUS chip counts down against the real clock, so
          // without a pinned value the seconds digit moves between runs and
          // the golden can never match itself.
          bonusRemaining: const Duration(hours: 6, minutes: 50, seconds: 33),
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

  testWidgets('hub: empty wallet, bonus still counting down (dark, 844x390)', (
    tester,
  ) async {
    // The state a player reaches the moment the starter purse is spent, which
    // no still had looked at: no coins, no cash, and the CLAIM BONUS chip in
    // its waiting countdown. The starter grant is marked as already taken,
    // otherwise the hub hands the account its 5,000 coins on load
    // (PoolWalletService.grantStarterIfNeeded) and the wallet can never read
    // zero here.
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 0,
      'pool_wallet_cash': 0,
      'pool_wallet_starter_granted': true,
    });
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
          // The CLAIM BONUS chip counts down against the real clock, so
          // without a pinned value the seconds digit moves between runs and
          // the golden can never match itself.
          bonusRemaining: const Duration(hours: 6, minutes: 50, seconds: 33),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await settle(tester);
    await expectLater(
      find.byType(PoolHubScreen).first,
      matchesGoldenFile('goldens/pool_hub_red_scene_empty_wallet_844x390.png'),
    );
  });
}
