import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_missions.dart';
import 'package:kivoo/pool/pool_sheets.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:kivoo/widgets/app_banner.dart';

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
    // Nothing stored: a first run, so the wallet takes its starter purse and
    // today's free reward is still there, which is the state the CLAIM BONUS
    // pill turns into a button for.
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
          // The countdown runs off the real clock, so without a pinned value
          // the seconds digit moves between runs and the golden can never
          // match itself. The glow is pinned the same way: the waiting pill
          // pulses, and a still must not catch it mid-beat.
          bonusRemaining: const Duration(hours: 6, minutes: 50, seconds: 33),
          bonusPulse: 0.5,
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
      // Today's free reward already taken, so the pill is back to counting
      // down. The key is today's, computed the same way the claim computes
      // it, so the still does not depend on the day it is recorded.
      'pool_free_reward_date': PoolMissionsService.dateKeyFor(DateTime.now()),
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

  testWidgets('hub: the bonus pill pays once, not twice', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // The hub's own design canvas, so the header sits 1:1 and the pill is a
    // plain on-screen target with no scaling between it and the pointer.
    tester.view.physicalSize = const Size(1600, 695);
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
          bonusRemaining: const Duration(hours: 6, minutes: 50, seconds: 33),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));

    // A first run can also put the season-launch card over the header.
    final NavigatorState nav = tester.state<NavigatorState>(
      find.byType(Navigator),
    );
    if (nav.canPop()) {
      nav.pop();
      await tester.pump(const Duration(milliseconds: 400));
    }

    final int before =
        (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ??
        0;
    expect(before, PoolWalletService.starterCoins);

    final Finder pill = find.byKey(const Key('hub_claim_bonus'));
    expect(pill, findsOneWidget);
    expect(find.text('+1,000'), findsOneWidget);
    final Offset spot = tester.getCenter(pill);

    await tester.tap(pill);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final int afterOne =
        (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ??
        0;
    expect(afterOne - before, 1000, reason: 'the first tap pays the gift');

    // The pill is back to its countdown, so the second tap lands on a pill
    // with no claim behind it and must not pay again.
    expect(find.text('+1,000'), findsNothing);
    await tester.tapAt(spot);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final int afterTwo =
        (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ??
        0;
    expect(afterTwo, afterOne, reason: 'a second tap cannot pay twice');

    // Two things outlive the tap: the banner's own dismiss timer, and the
    // timeouts SoundManager wraps around the click (there is no audio plugin
    // here, so its error path leaves a stop() timeout behind). Step the clock
    // past them in stages, because each stage can schedule the next.
    for (int i = 0; i < 5; i++) {
      AppBanner.dismiss();
      await tester.pump(const Duration(seconds: 3));
    }
    AppBanner.dismiss();
    await tester.pump();
  });

  testWidgets('a sub-screen header cannot pay the gift twice', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(1600, 695);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // Claim it once, from the hub.
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: PoolHubScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'en',
          isDarkMode: true,
          onLogout: () async {},
          bonusRemaining: const Duration(hours: 6, minutes: 50, seconds: 33),
          bonusPulse: 0.5,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    final NavigatorState nav = tester.state<NavigatorState>(
      find.byType(Navigator),
    );
    if (nav.canPop()) {
      nav.pop();
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.tap(find.byKey(const Key('hub_claim_bonus')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final int afterHub =
        (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ??
        0;
    expect(afterHub, PoolWalletService.starterCoins + 1000);
    AppBanner.dismiss();
    await tester.pump();

    // Now the same shared header, carried on its own the way a sub-screen
    // carries it, asking the same question the hub asks.
    final bool available = await poolFreeRewardAvailable();
    expect(available, isFalse, reason: 'today is already taken');
    int tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Stack(
            children: <Widget>[
              PoolHubHeaderBand(
                s: 1,
                coins: afterHub,
                bonus: const Duration(hours: 6, minutes: 50, seconds: 33),
                bonusClaimable: available,
                onClaimBonus: () async {
                  tapped++;
                  await claimPoolFreeReward();
                },
                bonusPulse: 0.5,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('+1,000'), findsNothing);
    await tester.tapAt(
      tester.getCenter(find.byKey(const Key('hub_claim_bonus'))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(tapped, 0, reason: 'a taken gift is not a button on any header');
    expect(
      (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ?? 0,
      afterHub,
    );

    // And the claim itself refuses a second payment for the same day.
    expect(await claimPoolFreeReward(), isFalse);
    expect(
      (await SharedPreferences.getInstance()).getInt('pool_wallet_coins') ?? 0,
      afterHub,
    );

    // The hub's tap left the click's own timeouts behind; step past them.
    for (int i = 0; i < 5; i++) {
      AppBanner.dismiss();
      await tester.pump(const Duration(seconds: 3));
    }
    AppBanner.dismiss();
    await tester.pump();
  });
}
