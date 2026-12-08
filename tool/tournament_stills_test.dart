import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_tournament_screen.dart';

/// The Tournament screen, shot on the phone canvas (2400x1080 at 2.625,
/// which is 914x411 logical) in RTL, with the reference image's own
/// example balance in the coin capsule.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    final bytes = await rootBundle.load('assets/fonts/Cairo-Variable.ttf');
    for (final fam in <String>['Cairo', 'Roboto', 'CupertinoSystemText']) {
      final l = FontLoader(fam)..addFont(Future<ByteData>.value(bytes));
      await l.load();
    }
    final iconFile = File(
      '/home/hatch/workspace/.flutter-sdk/flutter/bin/cache/artifacts/'
      'material_fonts/MaterialIcons-Regular.otf',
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

  // The art is decoded off the fake clock, or it paints as nothing.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      final BuildContext ctx = tester.element(find.byType(MaterialApp));
      for (final String asset in <String>[
        'assets/muse/rewards/header_band_rewards.png',
        'assets/muse/pack/logo_circle.png',
        'assets/muse/pack/tile_coins.png',
        'assets/hub/pill_coins.png',
        'assets/muse/cards/ball_8.png',
        'assets/muse/pack/rail_tile.png',
        'assets/muse/pack/icon_home.png',
        'assets/muse/pack/icon_cues.png',
        'assets/muse/pack/icon_trophy.png',
        'assets/muse/pack/icon_list.png',
        'assets/muse/pack/icon_gear.png',
        'assets/hub/kit/panel_wide@3x.png',
      ]) {
        await precacheImage(AssetImage(asset), ctx);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 600));
  }

  testWidgets('tournament 914x411', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 12450,
    });
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        const PoolTournamentScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
        ),
      ),
    );
    await tester.pump();
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('tournament_stills/tournament_914x411.png'),
    );
  });
}
