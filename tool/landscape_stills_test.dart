import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_leaderboard_screen.dart';
import 'package:kivoo/pool/pool_cues_screen.dart';
import 'package:kivoo/pool/pool_friends_screen.dart';
import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/services/sound_manager.dart';
import 'package:kivoo/pool/pool_rewards_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_mount_screen.dart';
import 'package:kivoo/pool/pool_mission_strip.dart';
import 'package:kivoo/pool/pool_settings_screen.dart';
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

/// One still per pool screen at each phone size the layout has to survive,
/// rendered from the real widget tree, so a screen that only works at the
/// design canvas shows up as the broken frame it is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    // Material's icon font, so the rail and every icon renders as an icon
    // in the still instead of a missing-glyph box.
    // The SDK lives at /tmp/fl on the machine these stills were first
    // recorded on, and under ~/.flutter-sdk on this VM; try both so the
    // icons render as icons instead of tofu boxes in the goldens.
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

    // Design D's gold display face.
    final serifBytes = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')..addFont(Future<ByteData>.value(serifBytes))).load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
  });

  // The first frame in a widget test is laid out before the loaded font is
  // in the shaper's hands, which shows Arabic as unjoined, reversed glyphs
  // in whichever still is captured first. This warm-up is that frame.
  testWidgets('font warm-up', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('كمّل المهام واكسب — العصيان كيفو ١٢٣'),
        ),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 200),
        ));
    await tester.pump(const Duration(milliseconds: 100));
  });

  const sizes = <Size>[
    Size(914, 411),
    Size(800, 360),
  ];

  // Cairo is the default family for the whole still, not a per-widget
  // choice: a size that falls back to another family draws Arabic unjoined,
  // which is what made the 800x360 still wrong while 914x411 was right.
  Widget wrap(Widget child) => MultiBlocProvider(
        // App-wide state, provided the way the app root provides it.
        // No load() calls: the defaults are what the screens read in a
        // still, exactly as before the Cubits. AuthCubit guards itself
        // (no Firebase app in tests reads as signed out).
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
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(fontFamily: 'Cairo'),
          // The app runs Arabic RTL. A still shot LTR is a mirror, not evidence:
          // it put the first tab at the left and pointed the back arrow the
          // wrong way, and those stills were being reviewed as if they were the
          // app.
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: child,
          ),
        ),
      );

  // The hub's chrome on its own, with both countdowns live, so the two timer
  // pills and the coin pill can be judged against the new dark ground.
  testWidgets('hub chrome with both timers 914x411', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(
      top: 28,
      bottom: 24,
      left: 16,
      right: 16,
    );
    tester.view.viewPadding = const FakeViewPadding(
      top: 28,
      bottom: 24,
      left: 16,
      right: 16,
    );
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(
      wrap(
        const PoolHubStage(
          stage: 4,
          coins: 5000,
          eventRemaining: Duration(hours: 3, minutes: 12, seconds: 44),
          bonusRemaining: Duration(hours: 1, minutes: 22),
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/hub_chrome_914x411.png'),
    );
  });

  testWidgets('1v1 card tap 914x411', (tester) async {
    // The live hub's 1v1 card, and the venues list it opens. The tap lands on
    // the card's own reference rect (245..245+320 wide, 350 tall at 914).
    const double s = 914 / 1600;
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 4, coins: 2480)));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/hub_1v1_card_914x411.png'),
    );
    // The 1v1 card now opens the duel screen, so the second still is that
    // screen on top of the hub. Tap the hero's centre (ref 571, 316 in
    // AUDIT geometry: hero 438..708, 128..497); the old tap (345, 350)
    // sat 0.5 px inside the hero's new left edge and could miss it.
    await tester.tapAt(Offset(492 * s, 327 * s));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump(const Duration(milliseconds: 500));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/duel_after_1v1_tap_914x411.png'),
    );
  });

  testWidgets('vs AI from the 1v1 queue timeout 914x411', (tester) async {
    // The real hub screen: tap the 1v1 card, then the venues screen pops
    // 'play_vs_ai' the way it does when the queue times out and the player
    // takes the AI over waiting. The still is the game that starts.
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // The click sound reaches a platform plugin that is not there in a test,
    // and its async failure would fail the shot.
    final bool sfx = SoundManager.isSfxEnabled;
    final bool music = SoundManager.isMusicEnabled;
    SoundManager.isSfxEnabled = false;
    SoundManager.isMusicEnabled = false;
    addTearDown(() {
      SoundManager.isSfxEnabled = sfx;
      SoundManager.isMusicEnabled = music;
    });
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
      onLogout: () async {},
    )));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 700));
    for (final String label in <String>['بعدين', 'لاحقًا', 'Later']) {
      final Finder f = find.text(label);
      if (f.evaluate().isNotEmpty) {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 300));
        break;
      }
    }
    await tester.tap(find.bySemanticsLabel('1v1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    tester.takeException();
    final NavigatorState nav =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.pop('play_vs_ai');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 900)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/vs_ai_from_hub_914x411.png'),
    );
  });

  // Ranks in the app's own direction. The rest of this file shoots LTR, which
  // is why Ranks' chips read backwards and its back arrow pointed left in
  // those stills: the app runs RTL.
  testWidgets('ranks rtl 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      wrap(
        const PoolLeaderboardScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
        ),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/ranks_rtl_2400x1080.png'),
    );
  });

  testWidgets('hub 914x411 with a gesture bar', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    // A phone whose gesture bar overlaps the app: 24 logical points of
    // bottom inset, 28 of top for the cutout.
    tester.view.padding = const FakeViewPadding(top: 28, bottom: 24, left: 16, right: 16);
    tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24, left: 16, right: 16);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await tester.pumpWidget(wrap(PoolHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
      onLogout: () async {},
      bonusRemaining: const Duration(hours: 20, minutes: 24),
    )));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 300),
        ));
    await tester.pump(const Duration(milliseconds: 700));
    for (final label in <String>['بعدين', 'لاحقًا', 'Later']) {
      final f = find.text(label);
      if (f.evaluate().isNotEmpty) {
        await tester.tap(f.first);
        await tester.pump(const Duration(milliseconds: 200));
        break;
      }
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/hub_914x411_insets.png'),
    );
  });

  for (final size in sizes) {
    final tag = '${size.width.toInt()}x${size.height.toInt()}';

    Future<void> setSize(WidgetTester tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    Future<void> shoot(WidgetTester tester, String name) async {
      await tester.pump();
      // Screens that read Firebase on load throw here (no Firebase app in a
      // widget test); the still is still the real layout, so the error is
      // taken rather than failing the shot.
      tester.takeException();
      // Give the asset images a real frame to decode in, then pump again:
      // a still with missing art is not the screen Mega sees.
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 300),
          ));
      // Long enough for the hub's own seasonal notice to open, so it can be
      // dismissed: the screen being judged is the one underneath it.
      await tester.pump(const Duration(milliseconds: 700));
      // The hub opens a seasonal notice on load; the screen being judged is
      // the one under it, so the notice is dismissed before the shot.
      // The promo can open a beat after the first frame, so look twice.
      for (var pass = 0; pass < 2; pass++) {
        var tapped = false;
        for (final label in <String>['بعدين', 'لاحقًا', 'Later', 'Not now']) {
          final f = find.text(label);
          if (f.evaluate().isNotEmpty) {
            await tester.tap(f.first);
            await tester.pump(const Duration(milliseconds: 200));
            tapped = true;
            break;
          }
        }
        if (!tapped) await tester.pump(const Duration(milliseconds: 300));
      }
      tester.takeException();
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('landscape_stills/${name}_$tag.png'),
      );
    }

    testWidgets('hub $tag', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await setSize(tester);
      await tester.pumpWidget(wrap(PoolHubScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
      bonusRemaining: const Duration(hours: 20, minutes: 24),
      )));
      await shoot(tester, 'hub');
    });

    testWidgets('cues $tag', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await setSize(tester);
      await tester.pumpWidget(wrap(PoolCuesScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
      )));
      await shoot(tester, 'cues');
    });

    testWidgets('friends $tag', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await setSize(tester);
      await tester.pumpWidget(wrap(PoolFriendsScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
      )));
      await shoot(tester, 'friends');
    });

    testWidgets('settings $tag', (tester) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await setSize(tester);
      await tester.pumpWidget(wrap(PoolSettingsScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
      )));
      // Settings reads the signed-in account on load; with no Firebase app
      // in a widget test that throws, and the throw is taken so the still
      // can still be judged.
      await tester.pump(const Duration(seconds: 1));
      tester.takeException();
      await shoot(tester, 'settings');
    });
  }

  testWidgets('rewards sheet over the hub 914x411', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
      onLogout: () async {},
      bonusRemaining: const Duration(hours: 20, minutes: 24),
    )));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 800));
    for (var pass = 0; pass < 2; pass++) {
      for (final label in <String>['بعدين', 'لاحقًا', 'Later', 'Not now']) {
        final f = find.text(label);
        if (f.evaluate().isNotEmpty) {
          await tester.tap(f.first);
          await tester.pump(const Duration(milliseconds: 250));
          break;
        }
      }
    }
    final strip = find.byType(PoolMissionStrip);
    if (strip.evaluate().isNotEmpty) {
      await tester.tap(strip.first, warnIfMissed: false);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 500),
          ));
      await tester.pump(const Duration(milliseconds: 600));
      tester.takeException();
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/rewards_914x411.png'),
    );
  });




  testWidgets('rewards screen 914x411', (tester) async {
    // Day 3 of the week, days 1 and 2 already claimed, so the still matches
    // the state Muse drew: "النهاردة" lit on day 3 with two ticks behind it.
    final DateTime yesterday = DateTime.now()
        .subtract(const Duration(days: 1));
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_gift_last_claim_ms':
          DateTime(yesterday.year, yesterday.month, yesterday.day)
              .millisecondsSinceEpoch,
      'pool_gift_claimed_day': 2,
      'pool_wallet_coins': 2480,
      'pool_wallet_starter_granted': true,
    });
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolRewardsScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 500),
        ));
    await tester.pump(const Duration(milliseconds: 600));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/rewards_screen_914x411.png'),
    );
  });

  for (final size in <Size>[Size(914, 411), Size(800, 360)]) {
    testWidgets('mount frame ${size.width.toInt()}x${size.height.toInt()}',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(wrap(const PoolMountScreen()));
      await tester.runAsync(() => Future<void>.delayed(
            const Duration(milliseconds: 400),
          ));
      await tester.pump(const Duration(milliseconds: 200));
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(
          'landscape_stills/mount_${size.width.toInt()}x${size.height.toInt()}.png',
        ),
      );
    });
  }

  testWidgets('mount dragged 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolMountScreen()));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.drag(find.byType(SingleChildScrollView), const Offset(-60, 0));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/mount_dragged_914x411.png'),
    );
  });

  testWidgets('stage 1 header 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage()));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/stage1_914x411.png'),
    );
  });

  testWidgets('stage 2 rail 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 2)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/stage2_914x411.png'),
    );
  });

  testWidgets('stage 3 carousel 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 3)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 500),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/stage3_914x411.png'),
    );
  });

  testWidgets('stage 3 dragged 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 3)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 500),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    final g = await tester.startGesture(const Offset(400, 220));
    await g.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await g.moveBy(const Offset(-120, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/stage3_dragged_914x411.png'),
    );
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets('stage 4 bottom bar 914x411', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 4)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 500),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/stage4_914x411.png'),
    );
  });

  testWidgets('final 2400x1080', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 4)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 600),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/hub_2400x1080.png'),
    );
  });

  // Dragged hard to the end: the row must stop with the last card at the
  // panel's inner edge, with no empty panel and no bounce past it.
  testWidgets('carousel clamped 2400x1080', (tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(const PoolHubStage(stage: 4)));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 3; i++) {
      await tester.drag(find.byType(ListView), const Offset(-600, 0));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pump(const Duration(seconds: 1));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/carousel_clamped_2400x1080.png'),
    );
  });

  // The still that matters: not the stage widget in isolation but the screen
  // the pool route actually builds, so a route that lands somewhere else
  // fails here instead of in his hands.
  testWidgets('routed hub 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(PoolHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
      onLogout: () async {},
      bonusRemaining: const Duration(hours: 20, minutes: 24),
    )));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 500),
        ));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(PoolHubStage), findsOneWidget,
        reason: 'the pool route must build the new hub');
    expect(find.text('Blitz'), findsNothing,
        reason: 'the old hub body must not be what the route builds');
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/routed_hub_2400x1080.png'),
    );
  });

  testWidgets('plates probe', (tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(wrap(Scaffold(
      backgroundColor: const Color(0xFF16100A),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final n in <String>['live_coin', 'live_event', 'live_bonus', 'live_missions'])
              Padding(
                padding: const EdgeInsets.all(10),
                child: Image.asset('assets/hub/$n.png', scale: 1.6),
              ),
          ],
        ),
      ),
    )));
    await tester.runAsync(() => Future<void>.delayed(
          const Duration(milliseconds: 400),
        ));
    await tester.pump(const Duration(milliseconds: 200));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/plates_probe.png'),
    );
  });
}
