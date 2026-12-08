import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_rewards_screen.dart';
import 'package:kivoo/pool/pool_rewards_view.dart';
import 'package:kivoo/pool/pool_shell.dart';

/// The Rewards screen, shot on the phone canvas (2400x1080 at 2.625, which is
/// 914x411 logical) in RTL, once per neon take, plus the real screen as
/// wired.
///
/// The body shots pass the design's own day (day 3, with days 1 and 2
/// claimed) so the numbers in the picture are the ones her file carries; the
/// wired shot runs the real screen against the real claim state.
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
        ..addFont(
          Future<ByteData>.value(
            ByteData.sublistView(iconFile.readAsBytesSync()),
          ),
        );
      await l.load();
    }
    final serif = await rootBundle.load('assets/fonts/ClubhouseSerif-Bold.ttf');
    await (FontLoader(
      'ClubhouseSerif',
    )..addFont(Future<ByteData>.value(serif))).load();
    final cinzel = await rootBundle.load('assets/fonts/Cinzel.ttf');
    await (FontLoader(
      'Cinzel',
    )..addFont(Future<ByteData>.value(cinzel))).load();
  });

  Widget wrap(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(fontFamily: 'Cairo'),
    home: Directionality(textDirection: TextDirection.rtl, child: child),
  );

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.625;
    tester.view.padding = const FakeViewPadding(
      top: 24,
      bottom: 18,
      left: 40,
      right: 40,
    );
    tester.view.viewPadding = const FakeViewPadding(
      top: 24,
      bottom: 18,
      left: 40,
      right: 40,
    );
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
  }

  // The coin art is decoded off the fake clock, or it paints as nothing.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      final BuildContext ctx = tester.element(find.byType(MaterialApp));
      await precacheImage(
        const AssetImage('assets/hub/pill_coins.png'),
        ctx,
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('rewards_stills/$name.png'),
    );
  }

  Future<void> body(WidgetTester tester, PoolRewardsGlow glow) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final PoolMetrics metrics = PoolMetrics.of(context);
            final double k = kitScale(metrics);
            return PoolScreenShell(
              metrics: metrics,
              dark: true,
              title: 'المكافآت',
              onBack: () {},
              headerBottom: PoolGiftWeekStrip(
                k: k,
                day: 3,
                claimedToday: false,
                glow: glow,
              ),
              showBottomBar: true,
              currentDest: 'rewards',
              myUid: 'test-uid',
              myName: 'MEGA',
              child: PoolRewardsView(
                k: k,
                day: 3,
                claimedToday: false,
                onClaim: () {},
                glow: glow,
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('rewards body, restrained 2400x1080', (
    WidgetTester tester,
  ) async {
    await body(tester, PoolRewardsGlow.restrained);
    await shoot(tester, 'rewards_soft_2400x1080');
  });

  testWidgets('rewards body, loud 2400x1080', (WidgetTester tester) async {
    await body(tester, PoolRewardsGlow.loud);
    await shoot(tester, 'rewards_loud_2400x1080');
  });

  testWidgets('rewards screen as wired 2400x1080', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        const PoolRewardsScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
        ),
      ),
    );
    await tester.pump();
    await settle(tester);
    await shoot(tester, 'rewards_wired_soft_2400x1080');
  });
}
