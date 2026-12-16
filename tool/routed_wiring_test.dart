import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_clubs_screen.dart';
import 'package:kivoo/pool/pool_cues_screen.dart';
import 'package:kivoo/pool/pool_tournament_screen.dart';
import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_leaderboard_screen.dart';
import 'package:kivoo/pool/pool_minigames_hub_screen.dart';
import 'package:kivoo/pool/pool_profile_screen.dart';
import 'package:kivoo/pool/pool_settings_screen.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';

/// The screen the pool route actually builds, tapped for real. The stage test
/// proves the stage's own wiring; this one proves the route hands the player a
/// hub whose controls work, which is what he found was not true.
void main() {
  void Function(FlutterErrorDetails)? previous;
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {};
  });
  tearDown(() {
    FlutterError.onError = previous;
  });

  const double w = 914;
  const double h = 411;
  // The stage scales its 1600x695 composition to cover the screen, so a
  // reference coordinate lands at scale * ref minus the cropped margin. Using
  // w/1600 alone taps the wrong place, which is what made this look unwired.
  final double s = w / 1600 > h / 695 ? w / 1600 : h / 695;
  final double dx = -(1600 * s - w) / 2;
  final double dy = -(695 * s - h) / 2;

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: PoolHubScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
        bonusRemaining: const Duration(hours: 20, minutes: 24),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(PoolHubStage), findsOneWidget);
    // The hub opens with its own modal popup on top of it. Dismiss it, the
    // way a player must before any control on the hub can be tapped.
    var guard = 0;
    while (find.byType(Dialog).evaluate().isNotEmpty && guard++ < 4) {
      final NavigatorState nav =
          tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      while (tester.takeException() != null) {}
    }
    expect(find.byType(Dialog), findsNothing,
        reason: 'the startup popup has to be dismissable');
  }

  Future<void> tapAt(WidgetTester tester, double x, double y) async {
    await tester.tapAt(Offset(x * s + dx, y * s + dy));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    while (tester.takeException() != null) {}
  }

  Future<void> back(WidgetTester tester) async {
    final NavigatorState nav =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> check(
    WidgetTester tester,
    String name,
    double x,
    double y,
    Type screen,
  ) async {
    await tapAt(tester, x, y);
    expect(find.byType(screen), findsOneWidget, reason: '$name did not open');
    await back(tester);
    expect(find.byType(PoolHubStage), findsOneWidget,
        reason: 'the hub was gone after $name');
  }

  testWidgets('rail opens real screens', (tester) async {
    await boot(tester);
    // Rail tiles sit at 183 + 70*i, so Home is first and is a placeholder.
    await check(tester, 'cues', 160, 253, PoolCuesScreen);
    await check(tester, 'ranks', 160, 323, PoolLeaderboardScreen);
    await check(tester, 'stats', 160, 393, PoolProfileScreen);
    await check(tester, 'settings', 160, 463, PoolSettingsScreen);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('cards open real screens', (tester) async {
    await boot(tester);
    // Cards at 402 + 349*i: 0 is the 1v1 placeholder, so start at 1.
    await check(tester, 'tournament', 751, 350, PoolTournamentScreen);
    await check(tester, 'practice', 1100, 350, PoolMinigamesHubScreen);
    await check(tester, 'challenge', 1449, 350, PoolClubsScreen);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('home leaves the hub', (tester) async {
    // In the app the hub is pushed on top of the games list, so home pops
    // back to it. Here that means the hub has to be pushed, not be home.
    tester.view.physicalSize = const Size(w, h);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext ctx) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => PoolHubScreen(
                    myUid: 'test-uid',
                    myName: 'MEGA',
                    currentLanguage: 'en',
                    isDarkMode: true,
                    onLogout: () async {},
                    bonusRemaining: const Duration(hours: 20, minutes: 24),
                  ),
                ),
              ),
              child: const Text('open hub'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open hub'));
    await tester.pumpAndSettle();
    expect(find.byType(PoolHubStage), findsOneWidget);
    var guard = 0;
    while (find.byType(Dialog).evaluate().isNotEmpty && guard++ < 4) {
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      while (tester.takeException() != null) {}
    }
    await tapAt(tester, 160, 183);
    expect(find.byType(PoolHubScreen), findsNothing,
        reason: 'home must leave the hub instead of saying it is not built');
    expect(find.text('open hub'), findsOneWidget);
  });

  testWidgets('bar opens real screens', (tester) async {
    await boot(tester);
    await check(tester, 'shop', 1197, 600, PoolShopScreen);
    await check(tester, 'club', 1292, 600, PoolClubsScreen);
    await tester.pumpWidget(const SizedBox());
  });
}
