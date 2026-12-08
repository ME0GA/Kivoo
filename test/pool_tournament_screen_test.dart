import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:kivoo/pool/pool_tournament_catalog.dart';
import 'package:kivoo/pool/pool_tournament_screen.dart';

/// The Tournament screen at 914x411: the featured banner, the four rows,
/// the three tabs, the join flow and the empty + loading states — one fact
/// each, so a regression in any of them fails here first.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(914, 411);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget wrap(Widget child) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Directionality(textDirection: TextDirection.rtl, child: child),
  );

  Future<void> pumpScreen(
    WidgetTester tester, {
    PoolTournamentLoader? loader,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'pool_wallet_coins': 12450,
    });
    await phone(tester);
    await tester.pumpWidget(
      wrap(
        PoolTournamentScreen(
          myUid: 'test-uid',
          myName: 'MEGA',
          currentLanguage: 'ar',
          isDarkMode: true,
          loader: loader ?? () async => kPoolTournamentPreview,
        ),
      ),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  void expectNoOverflow(WidgetTester tester) {
    expect(
      tester.takeException(),
      isNull,
      reason: 'the screen must not overflow at 914x411',
    );
  }

  testWidgets('current tab shows the featured banner and all four rows', (
    tester,
  ) async {
    await pumpScreen(tester);
    expectNoOverflow(tester);

    expect(find.text('بطولة الموسم 3'), findsOneWidget);
    expect(find.text('SEASON 3 · ELIMINATION'), findsOneWidget);
    expect(find.text('اشترك الآن'), findsOneWidget);
    for (final String name in <String>[
      'بطولة النخبة',
      'دوري الأبطال',
      'بطولة السرعة',
      'كأس المبتدئين',
    ]) {
      expect(find.text(name), findsOneWidget, reason: '$name must be listed');
    }
    // The example balance the reference carries.
    expect(find.text('12,450'), findsOneWidget);
    // Three joinable rows, one full row.
    expect(find.text('اشترك'), findsNWidgets(3));
    expect(find.text('ممتلئة'), findsNWidgets(2));
    // The full row's pill and its dead button share the word.
    expect(find.text('مفتوحة'), findsNWidgets(2));
    expect(find.text('تبدأ قريباً'), findsOneWidget);
    expect(find.text('مجاني'), findsOneWidget);
  });

  testWidgets('the tabs switch: upcoming lists, finished is empty', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.byKey(const ValueKey<String>('tournament-tab-upcoming')));
    await tester.pump();
    expectNoOverflow(tester);
    expect(find.text('بطولة القاهرة الكبرى'), findsOneWidget);
    expect(find.text('كأس النجوم'), findsOneWidget);
    expect(find.text('بطولة النخبة'), findsNothing);

    await tester.tap(find.byKey(const ValueKey<String>('tournament-tab-finished')));
    await tester.pump();
    expectNoOverflow(tester);
    expect(find.text('لسه ملعبتش أي بطولة'), findsOneWidget);
    expect(find.text('اشترك في واحدة من الحالية'), findsOneWidget);

    // The empty state's button goes back to the current tab.
    await tester.tap(find.text('شوف البطولات الحالية'));
    await tester.pump();
    expect(find.text('بطولة النخبة'), findsOneWidget);
  });

  testWidgets('join confirms, then records a preview join and charges nothing', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('اشترك').first);
    await tester.pump();
    expect(find.text('تأكيد الاشتراك'), findsOneWidget);
    expect(find.textContaining('دي نسخة معاينة'), findsOneWidget);

    await tester.tap(find.text('تأكيد الاشتراك'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('مشترك ✓'), findsOneWidget);
    expect(find.textContaining('مفيش رسوم اتخصمت'), findsOneWidget);
    // The wallet never moved: the join is a preview, not a purchase.
    expect(find.text('12,450'), findsOneWidget);
    // Let the banner's own dismiss timer fire, or the test ends with a
    // timer still pending.
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('the full row cannot be joined', (tester) async {
    await pumpScreen(tester);

    await tester.tap(
      find.byKey(const ValueKey<String>('tournament-join-champions-league')),
    );
    await tester.pump();
    expect(find.text('تأكيد الاشتراك'), findsNothing);
    expect(find.text('مشترك ✓'), findsNothing);
  });

  testWidgets('an empty list shows the generic empty state', (tester) async {
    await pumpScreen(tester, loader: () async => <PoolTournamentInfo>[]);
    expectNoOverflow(tester);
    expect(find.text('مفيش بطولات دلوقتي'), findsOneWidget);
    expect(
      find.text('ارجع تاني قريب — بطولات جديدة بتنزل كل أسبوع'),
      findsOneWidget,
    );
    expect(find.text('شوف البطولات القادمة'), findsOneWidget);
  });

  testWidgets('while loading, the tabs stay up and no numbers show', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      loader: () => Completer<List<PoolTournamentInfo>>().future,
    );
    await tester.pump(const Duration(milliseconds: 300));
    expectNoOverflow(tester);
    expect(find.text('الحالية'), findsOneWidget);
    expect(find.text('القادمة'), findsOneWidget);
    expect(find.text('المنتهية'), findsOneWidget);
    for (final String text in <String>[
      'بطولة الموسم 3',
      'بطولة النخبة',
      '12,450',
      '500',
      '50,000',
    ]) {
      expect(find.text(text), findsNothing, reason: '$text must not show yet');
    }
  });
}
