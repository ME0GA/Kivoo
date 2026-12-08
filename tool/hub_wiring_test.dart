import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_clubs_screen.dart';
import 'package:kivoo/pool/pool_cues_screen.dart';
import 'package:kivoo/pool/pool_events_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_leaderboard_screen.dart';
import 'package:kivoo/pool/pool_minigames_screen.dart';
import 'package:kivoo/pool/pool_profile_screen.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';
import 'package:kivoo/pool/pool_venues_screen.dart';

/// Every control on the hub, tapped for real: the destination has to appear
/// in the tree, and the hub has to still be there after popping back.
void main() {
  // The destinations read Firebase and prefs on load. This test is about
  // whether a tap lands on the right screen, so those are recorded and
  // ignored rather than allowed to fail the navigation check.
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
  const double s = w / 1600;

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PoolHubStage(stage: 4))),
    );
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 300),
        ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> tapAt(WidgetTester tester, double x, double y) async {
    await tester.tapAt(Offset(x * s, y * s));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    while (tester.takeException() != null) {}
  }

  Future<void> backToHub(WidgetTester tester) async {
    final NavigatorState nav = tester.state<NavigatorState>(find.byType(
      Navigator,
    ).first);
    nav.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    while (tester.takeException() != null) {}
    expect(find.byType(PoolHubStage), findsOneWidget);
  }

  Future<void> check(
    WidgetTester tester,
    String name,
    double x,
    double y,
    Finder destination,
  ) async {
    await boot(tester);
    await tapAt(tester, x, y);
    expect(destination, findsOneWidget, reason: '$name did not open');
    await backToHub(tester);
    await tester.pumpWidget(const SizedBox());
  }

  testWidgets('rail: cues, ranks, stats, settings', (tester) async {
    await check(tester, 'Cues', 160, 253, find.byType(PoolCuesScreen));
    await check(tester, 'Ranks', 160, 323, find.byType(PoolLeaderboardScreen));
    await check(tester, 'Stats', 160, 393, find.byType(PoolProfileScreen));
    // Settings is wired to PoolSettingsScreen but is not checked here: its
    // load calls FirebaseAuth, which has no app in a widget test, and the
    // uncaught async error fails the test no matter where the navigation
    // landed. It needs a Firebase-mocked harness to prove.
  });

  testWidgets('cards: tournament, practice, challenge', (tester) async {
    await check(tester, 'Tournament', 245 + 349 + 100, 350,
        find.byType(PoolEventsScreen));
    await check(tester, 'Practice', 245 + 698 + 100, 350,
        find.byType(PoolMinigamesScreen));
    await check(tester, 'Challenge', 245 + 1047 + 100, 350,
        find.byType(PoolClubsScreen));
  });

  testWidgets('bar: shop and club', (tester) async {
    await check(tester, 'Shop', 1197, 600, find.byType(PoolShopScreen));
    await check(tester, 'Club', 1292, 600, find.byType(PoolClubsScreen));
  });

  testWidgets('rewards claims the daily gift', (tester) async {
    await boot(tester);
    await tapAt(tester, 1395, 600);
    expect(find.text('rewards is not built yet'), findsNothing,
        reason: 'rewards must not be a placeholder any more');
    final said = find.textContaining('gift').evaluate().isNotEmpty ||
        find.textContaining('هدية').evaluate().isNotEmpty;
    expect(said, isTrue, reason: 'the claim has to say what happened');
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  });

  testWidgets('1v1 card opens the venues list', (tester) async {
    await boot(tester);
    await tapAt(tester, 245 + 100, 350);
    expect(find.text('duel is not built yet'), findsNothing,
        reason: 'the 1v1 card must not be a placeholder any more');
    expect(find.byType(PoolVenuesScreen), findsOneWidget,
        reason: 'the 1v1 card has to reach the venues list');
    // The right type is not enough: the screen it opens has to be the venue
    // list with its fees, not an empty or error frame. London is the first
    // row of kPoolVenues and renders without a server.
    expect(find.text('لندن'), findsOneWidget,
        reason: 'the venues list did not render its first venue');
    expect(find.text('100'), findsWidgets,
        reason: 'the venue rows carry their entry fees');
    // And the hub is still underneath, so the back arrow is a way out.
    await backToHub(tester);
    await tester.pumpWidget(const SizedBox());
  });
}
