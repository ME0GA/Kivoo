import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_clubs_screen.dart';
import 'package:kivoo/pool/pool_events_screen.dart';
import 'package:kivoo/pool/pool_leaderboard_screen.dart';
import 'package:kivoo/pool/pool_minigames_hub_screen.dart';
import 'package:kivoo/pool/pool_profile_screen.dart';
import 'package:kivoo/pool/pool_settings_screen.dart';
import 'package:kivoo/pool/pool_shell.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';

/// The kit shell and three screens rebuilt inside it, shot on the real phone
/// canvas (2400x1080 at the phone's 2.625 pixel ratio, so the @3x parts are
/// the ones that render).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    final iconFile = File(
      '/tmp/fl/flutter/bin/cache/artifacts/material_fonts/'
      'MaterialIcons-Regular.otf',
    );
    if (iconFile.existsSync()) {
      final l = FontLoader('MaterialIcons')
        ..addFont(Future<ByteData>.value(
          ByteData.sublistView(iconFile.readAsBytesSync()),
        ));
      await l.load();
    }
    final serif =
        await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader('ClubhouseSerif')
          ..addFont(Future<ByteData>.value(serif)))
        .load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader('Cinzel')..addFont(Future<ByteData>.value(cinzel))).load();
  });

  testWidgets('font warm-up', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: Center(child: Text('كمّل المهام واكسب'))),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 100));
  });

  Widget wrap(Widget child) => MaterialApp(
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
      );

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding =
        const FakeViewPadding(top: 24, bottom: 18, left: 40, right: 40);
    tester.view.viewPadding =
        const FakeViewPadding(top: 24, bottom: 18, left: 40, right: 40);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.pump();
    tester.takeException();
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pump(const Duration(milliseconds: 600));
    tester.takeException();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/$name.png'),
    );
  }

  testWidgets('shell alone 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(
      Builder(builder: (context) {
        return PoolScreenShell(
          metrics: PoolMetrics.of(context),
          dark: true,
          title: 'Shell',
          onBack: () {},
          showBottomBar: true,
          currentDest: 'shop',
          panel: PoolPanel.wide,
          child: ListView(
            children: const <Widget>[
              SizedBox(height: 6),
              Text(
                'Body sits inside the carved panel',
                style: TextStyle(color: kKitInk, fontSize: 18),
              ),
              SizedBox(height: 10),
              Text(
                'Scrolled content, no overflow, nothing on the rim.',
                style: TextStyle(color: kKitMuted, fontSize: 14),
              ),
            ],
          ),
        );
      }),
    ));
    await shoot(tester, 'shell_2400x1080');
  });

  testWidgets('shop 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolShopScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'shop_2400x1080');
  });

  testWidgets('settings 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(PoolSettingsScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
      onLogout: () async {},
    )));
    await shoot(tester, 'settings_2400x1080');
  });

  testWidgets('ranks 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolLeaderboardScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'ranks_2400x1080');
  });

  testWidgets('profile 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolProfileScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'profile_2400x1080');
  });

  testWidgets('events 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolEventsScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'events_2400x1080');
  });

  testWidgets('minigames 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolMinigamesHubScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'minigames_2400x1080');
  });

  testWidgets('clubs 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(wrap(const PoolClubsScreen(
      myUid: 'test-uid',
      myName: 'MEGA',
      currentLanguage: 'en',
      isDarkMode: true,
    )));
    await shoot(tester, 'clubs_2400x1080');
  });
}
