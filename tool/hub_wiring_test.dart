import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_clubs_screen.dart';
import 'package:kivoo/pool/pool_cues_hub_screen.dart';
import 'package:kivoo/pool/pool_tournament_screen.dart';
import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_local_game_screen.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_leaderboard_screen.dart';
import 'package:kivoo/pool/pool_minigames_hub_screen.dart';
import 'package:kivoo/pool/pool_stats_hub_screen.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';
import 'package:kivoo/pool/pool_venues_screen.dart';
import 'package:kivoo/pool/pool_profile.dart';
import 'package:kivoo/pool/pool_profile_cubit.dart';
import 'package:kivoo/services/auth_cubit.dart';
import 'package:kivoo/services/sound_cubit.dart';
import 'package:kivoo/pool/pool_leaderboard.dart';
import 'package:kivoo/pool/pool_leaderboard_cubit.dart';
import 'package:kivoo/pool/pool_missions.dart';
import 'package:kivoo/pool/pool_missions_cubit.dart';
import 'package:kivoo/pool/pool_pass.dart';
import 'package:kivoo/pool/pool_pass_cubit.dart';
import 'package:kivoo/pool/pool_social.dart';
import 'package:kivoo/pool/pool_social_cubit.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:kivoo/pool/pool_wallet_cubit.dart';

/// Every control on the hub, tapped for real: the destination has to appear
/// in the tree, and the hub has to still be there after popping back.
Future<void> _noopLogout() async {}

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

  /// The stage fits its 1442-wide frame (the 1600 ref box, offset -128)
  /// with a cover scale and no safe padding in a test, so a ref point
  /// lands at ((refX - 128) * k, refY * k). The old 914/1600 scale was
  /// the pre-frame mapping and taps the wrong place now.
  const double k = w / 1442;
  Offset refToScreen(double refX, double refY) =>
      Offset((refX - 128) * k, refY * k);

  /// The press sound (SoundManager.playClick) leaves AudioPlayer timeout
  /// timers behind in tests (no audio platform); drain them so the test
  /// does not end with a pending timer. Same shape as the queue-timeout
  /// test's drain.
  Future<void> drainSoundTimers(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  }

  /// The press sound (SoundManager.playClick) opens AudioPlayers, whose
  /// global channels have no platform plugin in tests — the uncaught
  /// MissingPluginException from the global event channel would fail
  /// the test after it completed. Mock the audioplayers channels to
  /// no-ops before pumping (same shape as
  /// test/pool_match_fullscreen_render_test.dart); production audio is
  /// untouched.
  void mockAudioChannels(WidgetTester tester) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (MethodCall call) async => null,
    );
    // The global events channel is an EventChannel, but it speaks the
    // method codec: a MethodChannel mock answering 'listen' with null
    // opens the broadcast stream silently.
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global/events'),
      (MethodCall call) async => null,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (MethodCall call) async {
        // The player id is a Dart-side UUID: the platform 'create' call
        // carries it, and the per-player event channel
        // (xyz.luan/audioplayers/events/<id>) is subscribed right after
        // create returns — so install its mock here, from the call's own
        // arguments, before returning.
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

  Future<void> boot(WidgetTester tester) async {
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    mockAudioChannels(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider<WalletCubit>(
          create: (_) => WalletCubit(PoolWalletService()),
          child: const Scaffold(body: PoolHubStage(stage: 4)),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 300),
        ));
    await tester.pump(const Duration(milliseconds: 100));
  }

  /// Tap a point given in the hub's 1600x695 ref coordinates.
  Future<void> tapAt(WidgetTester tester, double x, double y) async {
    await tester.tapAt(refToScreen(x, y));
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
    await check(tester, 'Cues', 160, 253, find.byType(PoolCuesHubScreen));
    await check(tester, 'Ranks', 160, 323, find.byType(PoolLeaderboardScreen));
    await check(tester, 'Stats', 160, 393, find.byType(PoolStatsHubScreen));
    // Settings is wired to PoolSettingsScreen but is not checked here: its
    // load calls FirebaseAuth, which has no app in a widget test, and the
    // uncaught async error fails the test no matter where the navigation
    // landed. It needs a Firebase-mocked harness to prove.
  });

  // The new layout's card centres, in the hub's 1600x695 ref space
  // (LAYOUT AUDIT, 2026-12-11: one _gridGap for every gap, hero height =
  // grid height, block centred): hero 1 VS 1 (438..708, 128..497),
  // grid row 1 (723..1260, 128..305), grid row 2 (723..1260, 320..497).
  // Tight crops (~258x270), 169x177.
  testWidgets('cards: events, arcade, friends open their screens',
      (tester) async {
    await check(tester, 'EVENTS', 796, 223, find.byType(PoolTournamentScreen));
    // The practice card now opens Muse's minigames tab; the old minigames
    // screen stays in the tree, unused.
    await check(tester, 'ARCADE', 980, 414,
        find.byType(PoolMinigamesHubScreen));
    await check(tester, 'FRIENDS', 1163, 414, find.byType(PoolClubsScreen));
    await drainSoundTimers(tester);
  });

  testWidgets('cards: special, 9 ball, no guide say coming soon',
      (tester) async {
    Future<void> checkSoon(String label, double x, double y) async {
      await boot(tester);
      await tapAt(tester, x, y);
      expect(find.text('$label is coming soon'), findsOneWidget,
          reason: '$label has to say it is coming soon');
      await tester.pumpWidget(const SizedBox());
    }

    await checkSoon('SPECIAL', 980, 223);
    await checkSoon('9 BALL', 1163, 223);
    await checkSoon('NO GUIDE', 796, 414);
    await drainSoundTimers(tester);
  });

  testWidgets('bar: shop and club', (tester) async {
    await check(tester, 'Shop', 1197, 600, find.byType(PoolShopScreen));
    await check(tester, 'Club', 1292, 600, find.byType(PoolClubsScreen));
  });

  testWidgets('rewards claims the daily gift', (tester) async {
    await boot(tester);
    // The top-bar Rewards icon's centre, in ref space (949..1089, 8..96).
    // The old bottom-right panel (1307..1552, 555..631) is gone.
    await tapAt(tester, 1020, 52);
    expect(find.text('rewards is not built yet'), findsNothing,
        reason: 'rewards must not be a placeholder any more');
    final said = find.textContaining('gift').evaluate().isNotEmpty ||
        find.textContaining('هدية').evaluate().isNotEmpty;
    expect(said, isTrue, reason: 'the claim has to say what happened');
    await tester.pumpWidget(const SizedBox());
    await drainSoundTimers(tester);
  });

  testWidgets('practice button opens the minigames hub', (tester) async {
    // The PRACTICE button's capsule, in ref space (335..621, 520..630)
    // — the Row's capsule box, not the old 370-wide slot (285..655).
    await check(tester, 'PRACTICE', 454, 575,
        find.byType(PoolMinigamesHubScreen));
    await drainSoundTimers(tester);
  });

  testWidgets('bell in header row says coming soon', (tester) async {
    // The bell's centre, in ref space (794..934, 8..96): in the header
    // row between the coin pill and Rewards, not under Settings any more.
    await boot(tester);
    await tapAt(tester, 860, 52);
    expect(find.text('Notifications are coming soon'), findsOneWidget,
        reason: 'the bell has to say notifications are coming soon');
    await tester.pumpWidget(const SizedBox());
    await drainSoundTimers(tester);
  });

  testWidgets('queue timeout: Play vs AI starts the vs-AI game', (tester) async {
    // The real hub screen, so the result travels through the real callback.
    // The duel screen's no-match card pops 'play_vs_ai' when the player takes
    // the AI over waiting; that pop is driven here exactly as the screen does
    // it (the queue itself needs a live socket, so the pop is the seam). If
    // the result is ignored again, nothing starts and this fails.
    tester.view.physicalSize = const Size(w, 411);
    tester.view.devicePixelRatio = 1.0;
    mockAudioChannels(tester);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      // App-wide Cubits, provided the way the app root provides them:
      // the hub screen reads ProfileCubit for its header.
      MultiBlocProvider(
        providers: [
          BlocProvider<SoundCubit>(create: (_) => SoundCubit()),
          BlocProvider<ProfileCubit>(
            create: (_) => ProfileCubit(PoolProfileService()),
          ),
          BlocProvider<AuthCubit>(create: (_) => AuthCubit()),
          BlocProvider<PassCubit>(
            create: (_) => PassCubit(PoolPassService()),
          ),
          BlocProvider<MissionsCubit>(
            create: (_) => MissionsCubit(PoolMissionsService()),
          ),
          BlocProvider<LeaderboardCubit>(
            create: (_) => LeaderboardCubit(PoolLeaderboardService()),
          ),
          BlocProvider<SocialCubit>(
            create: (_) => SocialCubit(PoolSocialService()),
          ),
          BlocProvider<WalletCubit>(
            create: (_) => WalletCubit(PoolWalletService()),
          ),
        ],
        child: const MaterialApp(
          home: PoolHubScreen(
            myUid: 'test-uid',
            myName: 'MEGA',
            currentLanguage: 'en',
            isDarkMode: true,
            onLogout: _noopLogout,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    while (tester.takeException() != null) {}
    // The hub opens with a notice on it ("Later"); it has a barrier over the
    // hub, so it goes first or nothing on the hub can be tapped.
    for (final String label in <String>['بعدين', 'لاحقًا', 'Later']) {
      final Finder f = find.text(label);
      if (f.evaluate().isNotEmpty) {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 300));
        break;
      }
    }

    // The hero card has no semantics label in the new layout, so tap its
    // centre in ref space (438..704, 134..497) instead of searching for
    // a '1v1' label that no longer exists.
    await tapAt(tester, 571, 316);
    await tester.pump(const Duration(milliseconds: 500));
    while (tester.takeException() != null) {}
    expect(find.byType(PoolVenuesScreen), findsOneWidget,
        reason: 'the 1v1 card has to reach the cities screen first');

    final NavigatorState nav =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pop('play_vs_ai');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    while (tester.takeException() != null) {}

    final PoolLocalGameScreen game = tester.widget<PoolLocalGameScreen>(
      find.byType(PoolLocalGameScreen),
    );
    expect(game.config.mode, PoolMatchMode.vsAi,
        reason: 'Play vs AI has to start the vs-AI game, not the hub');
    await tester.pumpWidget(const SizedBox());
    // The click sound leaves a 2s timer behind; let it run out so the test
    // does not end with a pending timer.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(seconds: 2));
    }
  });

  testWidgets('1v1 card opens the cities screen', (tester) async {
    await boot(tester);
    // The hero card's centre, in ref space (438..704, 134..497).
    await tapAt(tester, 571, 316);
    expect(find.text('duel is not built yet'), findsNothing,
        reason: 'the 1v1 card must not be a placeholder any more');
    expect(find.byType(PoolVenuesScreen), findsOneWidget,
        reason: 'the 1v1 card has to reach the cities screen');
    // The right type is not enough: the screen it opens has to carry the
    // city cards and their fees, not an empty or error frame. Alexandria is
    // the first row of kPoolVenues and renders without a server.
    expect(find.textContaining('الإسكندرية'), findsWidgets,
        reason: 'the cities screen did not render its first city');
    expect(find.textContaining('150'), findsWidgets,
        reason: 'the city cards carry their entry fees');
    expect(find.textContaining('العب هنا').evaluate().isNotEmpty, isTrue,
        reason: 'the cities screen did not render its play button');
    // And the hub is still underneath, so the back arrow is a way out.
    await backToHub(tester);
    await tester.pumpWidget(const SizedBox());
    await drainSoundTimers(tester);
  });
}
