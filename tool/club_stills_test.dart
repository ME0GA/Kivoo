import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_club_view.dart';
import 'package:kivoo/pool/pool_clubs_screen.dart';
import 'package:kivoo/pool/pool_shell.dart';

/// The Club screen's three states, shot on the phone canvas (2400x1080 at
/// 2.625, so the @3x parts are the ones that render).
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

  // The app runs Arabic RTL, so the stills do too: without this the header and
  // the tab strip lay out left to right and ناديي lands on the wrong end.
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

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 400)),
    );
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('landscape_stills/$name.png'),
    );
  }

  testWidgets('club populated 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final metrics = PoolMetrics.of(context);
            final k = kitScale(metrics);
            return PoolScreenShell(
              metrics: metrics,
              dark: true,
              title: 'النادي',
              onBack: () {},
              headerBottom: PoolKitSegmented<int>(
                items: const <(int, String)>[
                  (0, 'ناديي'),
                  (1, 'بحث'),
                  (2, 'الشات'),
                ],
                selected: 0,
                onSelected: (_) {},
              ),
              showBottomBar: true,
              currentDest: 'club',
              myUid: 'test-uid',
              myName: 'MEGA',
              child: PoolClubBody(
                k: k,
                // The app's own offline preview club, and the signed-in player
                // plus the preview room's names: no member list is served yet.
                club: const PoolClubSummary(
                  name: 'Cairo Sharks',
                  members: 24,
                  maxMembers: 30,
                  league: 'Gold',
                  questProgress: 62,
                  questTarget: 100,
                ),
                onViewAll: () {},
                rows: const <PoolClubMember>[
                  PoolClubMember(
                    name: 'MEGA',
                    level: 1,
                    trophies: 0,
                    rank: PoolClubRank.leader,
                    online: true,
                  ),
                  PoolClubMember(name: 'CairoShark', online: true, level: 12, trophies: 2480),
                  PoolClubMember(
                    name: 'Mona',
                    level: 15,
                    trophies: 3120,
                    rank: PoolClubRank.vice,
                    online: true,
                  ),
                  PoolClubMember(name: 'PoolFan_99', level: 7, trophies: 640),
                ],
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'club_populated_2400x1080');
  });

  testWidgets('club single member 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final metrics = PoolMetrics.of(context);
            final k = kitScale(metrics);
            return PoolScreenShell(
              metrics: metrics,
              dark: true,
              title: 'النادي',
              onBack: () {},
              headerBottom: PoolKitSegmented<int>(
                items: const <(int, String)>[
                  (0, 'ناديي'),
                  (1, 'بحث'),
                  (2, 'الشات'),
                ],
                selected: 0,
                onSelected: (_) {},
              ),
              showBottomBar: true,
              currentDest: 'club',
              myUid: 'test-uid',
              myName: 'MEGA',
              // Muse's small-n case: one member must not stretch to fill the
              // panel, so the row sits at her height in the middle.
              child: PoolClubBody(
                k: k,
                club: const PoolClubSummary(
                  name: 'Cairo Sharks',
                  members: 1,
                  maxMembers: 30,
                  league: 'Gold',
                  questProgress: 62,
                  questTarget: 100,
                ),
                onViewAll: () {},
                rows: const <PoolClubMember>[
                  PoolClubMember(
                    name: 'MEGA',
                    level: 1,
                    trophies: 0,
                    rank: PoolClubRank.leader,
                    online: true,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'club_single_member_2400x1080');
  });

  testWidgets('club empty 2400x1080', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        const PoolClubsScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'club_empty_2400x1080');
  });

  testWidgets('club loading 2400x1080', (tester) async {
    await phone(tester);
    // The same tree PoolClubsScreen.build returns while _loading: the shell's
    // header, all three tabs with ناديي active, and the skeleton, with the
    // shell adding no second frame. Mocked prefs resolve before the first
    // paint, so the screen itself cannot be photographed mid-load.
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final metrics = PoolMetrics.of(context);
            final k = kitScale(metrics);
            return PoolScreenShell(
              metrics: metrics,
              dark: true,
              title: 'النادي',
              onBack: () {},
              trailing: <Widget>[PoolKitCountPill(text: 'معاينة أوفلاين', k: k)],
              headerBottom: PoolKitSegmented<int>(
                items: const <(int, String)>[
                  (0, 'ناديّ'),
                  (1, 'بحث'),
                  (2, 'الشات'),
                ],
                selected: 0,
                onSelected: (_) {},
              ),
              showBottomBar: true,
              currentDest: 'club',
              myUid: 'test-uid',
              myName: 'MEGA',
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 2 * k),
                child: PoolClubSkeleton(k: k),
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'club_loading_2400x1080');
  });
}
