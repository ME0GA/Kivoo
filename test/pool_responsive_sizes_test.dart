import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_hub_screen.dart';
import 'package:kivoo/pool/pool_hub_stage.dart';
import 'package:kivoo/pool/pool_mode_card.dart';
import 'package:kivoo/pool/pool_shell.dart';
import 'package:kivoo/pool/pool_tournament_catalog.dart';
import 'package:kivoo/pool/pool_tournament_screen.dart';

/// The two sizes the brief names that had no widget tests at all: 914x411
/// is Mega's own handset, 700x320 is the smallest landscape the pool must
/// still hold. The fit test covers 800x360 / 844x390 / 915x412; the
/// tournament screen test covers 914x411 only.
///
/// At each size, for the hub and for the Tournament screen: nothing may
/// overflow, the chrome (header, tabs, bottom bar) must sit whole inside
/// the window, and every button the user can see must be whole and
/// tappable — a button half off the edge is a button that cannot be used.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const sizes = <String, Size>{
    '914x411': Size(914, 411),
    '700x320': Size(700, 320),
  };

  /// Pumps [screen] at [size] and returns every Flutter error it raised
  /// while laying out. A RenderFlex overflow arrives here as a
  /// FlutterError, which is exactly what painted the stripes Mega saw.
  Future<List<String>> pumpAt(
    WidgetTester tester,
    Widget screen,
    Size size,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 12450,
    });
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <String>[];
    final original = FlutterError.onError!;
    FlutterError.onError = (details) => errors.add(details.exceptionAsString());
    try {
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: screen,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
    } finally {
      FlutterError.onError = original;
    }
    return errors;
  }

  Widget hub() => PoolHubScreen(
        myUid: 'test-uid',
        myName: 'MEGA',
        currentLanguage: 'en',
        isDarkMode: true,
        onLogout: () async {},
      );

  Future<void> pumpTournament(WidgetTester tester, Size size) async {
    await pumpAt(
      tester,
      Directionality(
        textDirection: TextDirection.rtl,
        child: PoolTournamentScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
          loader: () async => kPoolTournamentPreview,
        ),
      ),
      size,
    );
    // The preview loader resolves on a future; let it land.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// The widget's whole rect must sit inside the window: nothing half
  /// off an edge, nothing under a frame.
  void expectInsideScreen(
    WidgetTester tester,
    Finder finder,
    Size size,
    String label,
  ) {
    final Rect rect = tester.getRect(finder);
    final Rect screen = Offset.zero & size;
    expect(
      screen.contains(rect.topLeft) && screen.contains(rect.bottomRight),
      isTrue,
      reason: '$label is off-screen at ${size.width.toInt()}x'
          '${size.height.toInt()}: $rect',
    );
  }

  for (final entry in sizes.entries) {
    final String label = entry.key;
    final Size size = entry.value;

    testWidgets('pool hub fits $label, bar whole, cards tappable', (
      tester,
    ) async {
      final errors = await pumpAt(tester, hub(), size);
      expect(errors, isEmpty, reason: 'hub overflowed at $label');
      expect(tester.takeException(), isNull);

      expect(find.byType(PoolHubStage), findsOneWidget);
      // The bar is one authored strip on the stage's canvas, so the bar
      // widget itself is wider than the window by design (cover fit crops
      // it). What must sit whole inside the window are its buttons.
      expect(
        find.byType(PoolHubBottomBar),
        findsOneWidget,
        reason: 'bottom bar must be built',
      );
      for (final String place in <String>['Shop', 'Club', 'Rewards']) {
        final Finder button = find.text(place);
        expect(button, findsOneWidget, reason: '$place button must show');
        expectInsideScreen(tester, button, size, '$place button');
        expect(
          button.hitTestable(),
          findsOneWidget,
          reason: '$place must be tappable at $label',
        );
      }
      // The missions plate: its label and its live count, both on the
      // bar and both tappable through the plate.
      final Finder missionsLabel = find.text('DAILY MISSIONS');
      expect(
        missionsLabel,
        findsOneWidget,
        reason: 'missions plate must show',
      );
      expectInsideScreen(tester, missionsLabel, size, 'missions plate');
      expect(
        missionsLabel.hitTestable(),
        findsOneWidget,
        reason: 'missions plate must be tappable at $label',
      );
      // Empty-state count in the test env: the hub loads 5 missions,
      // 0 done, from empty preferences.
      final Finder missionsCount = find.text('0/5 COMPLETE');
      expect(missionsCount, findsOneWidget, reason: 'missions count');
      expectInsideScreen(tester, missionsCount, size, 'missions count');

      // The carousel scrolls, so only the cards on screen can be hit —
      // but every card on screen must be whole and tappable.
      final Finder visibleCards = find.byType(PoolModeCardSlot).hitTestable();
      expect(
        visibleCards,
        findsWidgets,
        reason: 'at least one mode card must be visible at $label',
      );
      for (final Element card in visibleCards.evaluate()) {
        expectInsideScreen(
          tester,
          find.byElementPredicate((Element e) => e == card),
          size,
          'mode card',
        );
      }
    });

    testWidgets(
        'tournament fits $label: tabs, featured join, rows, bar all inside',
        (tester) async {
      await pumpTournament(tester, size);
      expect(tester.takeException(), isNull, reason: 'screen overflowed');

      expect(find.byType(PoolScreenShell), findsOneWidget);
      for (final String tab in <String>['الحالية', 'القادمة', 'المنتهية']) {
        final Finder f = find.text(tab);
        expect(f, findsOneWidget, reason: 'tab $tab must show');
        expectInsideScreen(tester, f, size, 'tab $tab');
      }
      expect(find.text('بطولة الموسم 3'), findsOneWidget);
      final Finder featuredJoin = find.text('اشترك الآن');
      expect(featuredJoin, findsOneWidget);
      expectInsideScreen(tester, featuredJoin, size, 'featured join');
      expect(
        featuredJoin.hitTestable(),
        findsOneWidget,
        reason: 'featured join must be tappable at $label',
      );

      // Rows below the fold scroll, so only the join buttons on screen
      // can be hit — but every one on screen must be whole and tappable.
      final Finder visibleJoins = find.text('اشترك').hitTestable();
      expect(
        visibleJoins,
        findsWidgets,
        reason: 'at least one join button must be visible at $label',
      );
      for (final Element join in visibleJoins.evaluate()) {
        expectInsideScreen(
          tester,
          find.byElementPredicate((Element e) => e == join),
          size,
          'join button',
        );
      }

      // The shell draws the hub's own bar here (hubChrome), not the kit
      // bar — same authored strip as the hub, so the same rule applies:
      // the bar widget is wider than the window by design, its buttons
      // must sit whole inside it.
      expect(
        find.byType(PoolHubBottomBar),
        findsOneWidget,
        reason: 'bottom bar must be built',
      );
      for (final String place in <String>['Shop', 'Club', 'Rewards']) {
        final Finder button = find.text(place);
        expect(button, findsOneWidget, reason: '$place button must show');
        expectInsideScreen(tester, button, size, '$place button');
        expect(
          button.hitTestable(),
          findsOneWidget,
          reason: '$place must be tappable at $label',
        );
      }
    });

    testWidgets('tournament join dialog opens and fits at $label', (
      tester,
    ) async {
      await pumpTournament(tester, size);

      await tester.tap(find.text('اشترك').hitTestable().first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull, reason: 'dialog overflowed');
      expect(find.text('تأكيد الاشتراك'), findsOneWidget);
      final Finder confirm = find.text('تأكيد الاشتراك').hitTestable();
      expect(confirm, findsOneWidget, reason: 'confirm must be tappable');
      expectInsideScreen(tester, confirm, size, 'confirm button');

      await tester.tap(find.text('إلغاء'));
      await tester.pump();
      // Let the dialog's exit animation finish: one pump leaves it
      // mid-exit and still in the tree.
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('تأكيد الاشتراك'), findsNothing);
    });
  }
}
