import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_club_view.dart';
import 'package:kivoo/pool/pool_shell.dart';
import 'package:kivoo/pool/pool_shop_offers_view.dart';
import 'package:kivoo/pool/pool_shop_screen.dart';

/// The Shop screen, shot on the phone canvas (2400x1080 at 2.625) in RTL.
///
/// The numbers in the stills are the Shop design's own, so the shot can be
/// held against Muse's file; the screen binds the live ones.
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

  // The shop's three art plates are decoded off the fake clock, or they paint
  // as nothing at all.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      final BuildContext ctx = tester.element(find.byType(MaterialApp));
      for (final String p in <String>[
        'assets/shop/starter_bundle.png',
        'assets/shop/offer_coins.png',
        'assets/shop/offer_gems.png',
      ]) {
        await precacheImage(AssetImage(p), ctx);
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('shop_stills/$name.png'),
    );
  }

  Widget shop({
    required double k,
    required PoolMetrics metrics,
    required Widget body,
    int selected = 0,
  }) {
    return PoolScreenShell(
      metrics: metrics,
      dark: true,
      title: 'المتجر',
      onBack: () {},
      trailing: <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * k),
          child: SizedBox(
            width: 112 * k,
            child: PoolKitCountPill(text: '👑 VIP 4', k: k),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: 2 * k),
          child: SizedBox(
            width: 92 * k,
            child: PoolKitCountPill(text: '💎 850', k: k),
          ),
        ),
      ],
      headerBottom: PoolKitSegmented<int>(
        items: const <(int, String)>[
          (0, 'العروض الخاصة'),
          (1, 'العملات والنقود'),
          (2, 'المكافآت المجانية'),
          (3, 'الألعاب المصغّرة'),
          (4, 'العصي والتواصل'),
        ],
        selected: selected,
        onSelected: (_) {},
      ),
      showBottomBar: true,
      currentDest: 'shop',
      myUid: 'test-uid',
      myName: 'MEGA',
      child: body,
    );
  }

  testWidgets('shop offers 2400x1080', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final PoolMetrics metrics = PoolMetrics.of(context);
            final double k = kitScale(metrics);
            return shop(
              k: k,
              metrics: metrics,
              body: PoolShopOffersView(
                k: k,
                featuredTitle: 'حزمة المبتدئين',
                featuredWasPrice: '299.99',
                featuredPrice: '99.99',
                countdown: '03:12:44',
                onBuyFeatured: () {},
                coinsTitle: 'عرض العملات',
                coinsPrice: '49.99',
                onBuyCoins: () {},
                gemsTitle: 'عرض الجواهر',
                gemsPrice: '24.99',
                onBuyGems: () {},
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'shop_offers_2400x1080');
  });

  testWidgets('shop empty tab 2400x1080', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (BuildContext context) {
            final PoolMetrics metrics = PoolMetrics.of(context);
            final double k = kitScale(metrics);
            return shop(
              k: k,
              metrics: metrics,
              selected: 1,
              body: PoolKitPanel(
                panel: PoolPanel.wide,
                k: k,
                child: Center(
                  child: Text(
                    'لا يوجد محتوى في التاب ده لسه',
                    style: TextStyle(
                      color: kShopMuted,
                      fontSize: 12 * k < 8 ? 8 : 12 * k,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'shop_empty_tab_2400x1080');
  });

  testWidgets('shop screen as wired 2400x1080', (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        const PoolShopScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
        ),
      ),
    );
    await settle(tester);
    await shoot(tester, 'shop_screen_2400x1080');
  });
}
