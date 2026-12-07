import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/ghamza/ghamza_engine.dart';
import 'package:kivoo/ghamza/ghamza_game_screen.dart';
import 'package:kivoo/ghamza/ghamza_setup_screen.dart';
import 'package:kivoo/ghamza/ghamza_theme.dart';

/// Wiring tests for the غمزة screens: the setup screen hands the names and the
/// options to the game screen, the reveal walks the phone round the circle, and
/// the round screen's two actions reach the engine and the end screen.
void main() {
  const List<String> fourNames = <String>['مي', 'سلمى', 'رامي', 'نور'];

  Future<void> revealAll(
    WidgetTester tester, {
    required List<String> names,
  }) async {
    for (int i = 0; i < names.length; i++) {
      expect(find.text('مرّر الجوال لـ'), findsOneWidget);
      await tester.tap(find.text('اكشف دوري'));
      await tester.pumpAndSettle();
      expect(
        find.text('قاتل').evaluate().isNotEmpty ||
            find.text('بريء').evaluate().isNotEmpty,
        isTrue,
        reason: 'the card must show a role after the tap',
      );
      await tester.tap(
        find.text(i == names.length - 1 ? 'يلا نبدأ' : 'اخفي ومرّر الجوال'),
      );
      await tester.pumpAndSettle();
    }
  }

  testWidgets('setup screen adds players and starts the game', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: GhamzaSetupScreen()));
    expect(find.text('غمزة'), findsOneWidget);

    for (final String name in fourNames) {
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text('ضيف'));
      await tester.pumpAndSettle();
    }
    expect(find.text('مي'), findsOneWidget);

    await tester.tap(find.text('ابدأ اللعبة'));
    await tester.pumpAndSettle();

    expect(find.text('مرّر الجوال لـ'), findsOneWidget);
    expect(find.text('دور 1 من 4'), findsOneWidget);
  });

  testWidgets('setup screen refuses duplicates and keeps the start disabled', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: GhamzaSetupScreen()));
    await tester.enterText(find.byType(TextField), 'مي');
    await tester.tap(find.text('ضيف'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'مي');
    await tester.tap(find.text('ضيف'));
    await tester.pumpAndSettle();

    expect(find.text('الاسم ده موجود بالفعل'), findsOneWidget);
    // One player row plus the text still sitting in the input field.
    expect(find.text('مي'), findsNWidgets(2));
  });

  testWidgets('setup screen offers a second killer only from six players', (
    WidgetTester tester,
  ) async {
    // A tall surface so the settings card is laid out without scrolling.
    tester.view.physicalSize = const Size(900, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: GhamzaSetupScreen()));
    for (final String name in <String>['مي', 'سلمى', 'رامي', 'نور', 'ليلى']) {
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text('ضيف'));
      await tester.pumpAndSettle();
    }
    // Five players: only killer "1" is offered.
    expect(find.byKey(const ValueKey<String>('ghamza-killer-1')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('ghamza-killer-2')), findsNothing);

    await tester.enterText(find.byType(TextField), 'سيف');
    await tester.tap(find.text('ضيف'));
    await tester.pumpAndSettle();
    // Six players: the cap is now two killers.
    expect(find.byKey(const ValueKey<String>('ghamza-killer-2')), findsOneWidget);
  });

  testWidgets('reveal walks every player, then the round screen opens', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: fourNames, random: Random(1)),
      ),
    );
    expect(find.text('دور 1 من 4'), findsOneWidget);
    await revealAll(tester, names: fourNames);

    expect(find.text('الدور'), findsOneWidget);
    expect(find.text('حد اتغمز'), findsOneWidget);
    expect(find.text('اتهام'), findsOneWidget);
    expect(find.text('4 لسه في اللعبة'), findsOneWidget);
  });

  testWidgets('winking a player takes them out of the round', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: fourNames, random: Random(1)),
      ),
    );
    await revealAll(tester, names: fourNames);

    final GhamzaGame reference = GhamzaGame.deal(
      names: fourNames,
      random: Random(1),
    );
    final String innocent = reference.players
        .firstWhere((GhamzaPlayer p) => !p.isKiller)
        .name;

    await tester.tap(find.text('حد اتغمز'));
    await tester.pumpAndSettle();
    expect(find.text('مين اللي اتغمز؟'), findsOneWidget);

    await tester.tap(find.text(innocent).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أيوه، خرج'));
    await tester.pumpAndSettle();

    // Three players are left, so the round continues and undo is offered.
    expect(find.text('3 لسه في اللعبة'), findsOneWidget);
    expect(find.text('تراجع عن آخر واحد خرج'), findsOneWidget);
  });

  testWidgets('the winked picker never offers a killer', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: fourNames, random: Random(1)),
      ),
    );
    await revealAll(tester, names: fourNames);

    final GhamzaGame reference = GhamzaGame.deal(
      names: fourNames,
      random: Random(1),
    );
    final int innocents = reference.players
        .where((GhamzaPlayer p) => !p.isKiller)
        .length;

    // Four blobs on the table before the sheet opens.
    expect(find.byType(GhamzaBlob), findsNWidgets(fourNames.length));

    await tester.tap(find.text('حد اتغمز'));
    await tester.pumpAndSettle();
    expect(find.text('مين اللي اتغمز؟'), findsOneWidget);

    // The table plus one row per name the sheet offers: killers are not
    // offered, so the count is the innocents, not everyone alive.
    expect(
      find.byType(GhamzaBlob),
      findsNWidgets(fourNames.length + innocents),
    );
  });

  testWidgets('catching the killer ends the game with the closing line', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: fourNames, random: Random(1)),
      ),
    );
    await revealAll(tester, names: fourNames);

    final GhamzaGame reference = GhamzaGame.deal(
      names: fourNames,
      random: Random(1),
    );
    final String killer = reference.killer.name;
    final List<String> innocents = reference.players
        .where((GhamzaPlayer p) => !p.isKiller)
        .map((GhamzaPlayer p) => p.name)
        .toList();

    await tester.tap(find.text('اتهام'));
    await tester.pumpAndSettle();
    expect(find.text('مين رفع إيده؟'), findsOneWidget);

    await tester.tap(find.text(innocents[0]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[1]).last);
    await tester.pumpAndSettle();

    expect(find.text('عدّوا لتلاتة... وأشروا سوا.'), findsOneWidget);
    await tester.tap(find.text(killer).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(killer).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أشروا دلوقتي'));
    await tester.pumpAndSettle();

    expect(find.text('مسكتوه!'), findsOneWidget);
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();

    expect(find.text('الأبرياء كسبوا'), findsOneWidget);
    expect(
      find.text('ديروا بالكم، الغمزة الجاية ممكن تكون لك.'),
      findsOneWidget,
    );
    expect(find.text('العبوا تاني'), findsOneWidget);
  });

  testWidgets('a wrong accusation takes both accusers out', (
    WidgetTester tester,
  ) async {
    const List<String> five = <String>['مي', 'سلمى', 'رامي', 'نور', 'ليلى'];
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: five, random: Random(6)),
      ),
    );
    await revealAll(tester, names: five);

    final GhamzaGame reference = GhamzaGame.deal(
      names: five,
      random: Random(6),
    );
    final List<String> innocents = reference.players
        .where((GhamzaPlayer p) => !p.isKiller)
        .map((GhamzaPlayer p) => p.name)
        .toList();

    await tester.tap(find.text('اتهام'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[0]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[1]).last);
    await tester.pumpAndSettle();
    // Both point at a third innocent.
    await tester.tap(find.text(innocents[2]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[2]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أشروا دلوقتي'));
    await tester.pumpAndSettle();

    expect(find.text('أشرتوا على بريء'), findsOneWidget);
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();

    expect(find.text('3 لسه في اللعبة'), findsOneWidget);
    expect(find.text('الأبرياء كسبوا'), findsNothing);
  });

  testWidgets('a killer thrown out with a wrong accusation says so', (
    WidgetTester tester,
  ) async {
    const List<String> four = <String>['مي', 'سلمى', 'رامي', 'نور'];
    await tester.pumpWidget(
      MaterialApp(
        home: GhamzaGameScreen(playerNames: four, random: Random(3)),
      ),
    );
    await revealAll(tester, names: four);

    final GhamzaGame reference = GhamzaGame.deal(
      names: four,
      random: Random(3),
    );
    final String killer = reference.killer.name;
    final List<String> innocents = reference.players
        .where((GhamzaPlayer p) => !p.isKiller)
        .map((GhamzaPlayer p) => p.name)
        .toList();

    await tester.tap(find.text('اتهام'));
    await tester.pumpAndSettle();
    // The killer is one of the two accusers, and both point at an innocent.
    await tester.tap(find.text(killer).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[0]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[1]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(innocents[1]).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أشروا دلوقتي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تمام'));
    await tester.pumpAndSettle();

    expect(find.text('الأبرياء كسبوا'), findsOneWidget);
    expect(find.text('الاتهام الغلط طلّع $killer.'), findsOneWidget);
    expect(find.textContaining('مسكتوا'), findsNothing);
  });
}
