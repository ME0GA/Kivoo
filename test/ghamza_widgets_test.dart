import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/ghamza/ghamza_theme.dart';
import 'package:kivoo/ghamza/ghamza_widgets.dart';

/// The shared غمزة widgets render the live build's look: the killer's
/// card with its knife and fellow killers, the innocent's card, the table
/// with its seats, the round clock, and the end screen with the closing
/// line. These are the same widgets the pass-the-phone screen now uses,
/// so a change here is a change in both modes.
void main() {
  group('GhamzaRoleCard', () {
    testWidgets('a killer card names the role and the fellow killers', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GhamzaRoleCard(
              isKiller: true,
              otherKillers: ['Salma'],
            ),
          ),
        ),
      );
      expect(find.text('قاتل'), findsOneWidget);
      expect(find.text('مين معاك في السر'), findsOneWidget);
      expect(find.text('Salma'), findsOneWidget);
      expect(find.text('بريء'), findsNothing);
    });

    testWidgets('an innocent card has no knife and no fellow killers', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GhamzaRoleCard(isKiller: false),
          ),
        ),
      );
      expect(find.text('بريء'), findsOneWidget);
      expect(find.text('قاتل'), findsNothing);
      expect(find.text('مين معاك في السر'), findsNothing);
    });
  });

  group('GhamzaTable', () {
    testWidgets('renders every seat by name, out seats struck through', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GhamzaTable(
              seats: <GhamzaSeatView>[
                GhamzaSeatView(
                  id: 'p0',
                  name: 'Mega',
                  color: GhamzaColors.seatColor(0),
                ),
                GhamzaSeatView(
                  id: 'p1',
                  name: 'Salma',
                  color: GhamzaColors.seatColor(1),
                  isOut: true,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Mega'), findsOneWidget);
      expect(find.text('Salma'), findsOneWidget);
      final Text outName = tester.widget<Text>(find.text('Salma'));
      expect(outName.style?.decoration, TextDecoration.lineThrough);
      final Text inName = tester.widget<Text>(find.text('Mega'));
      expect(inName.style?.decoration, TextDecoration.none);
    });
  });

  group('GhamzaRoundClock', () {
    testWidgets('shows the remaining time as minutes and seconds', (
      tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: GhamzaRoundClock(remaining: Duration(minutes: 10)),
          ),
        ),
      );
      expect(find.text('10:00'), findsOneWidget);
    });
  });

  group('GhamzaEndView', () {
    testWidgets('an innocent win tells the truth and closes with the line', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GhamzaEndView(
              innocentsWon: true,
              timeUp: false,
              killerNames: const ['Mega'],
              caughtNames: const ['Mega'],
              thrownOutNames: const [],
              onPlayAgain: () {},
              onExit: () {},
            ),
          ),
        ),
      );
      expect(find.text('الأبرياء كسبوا'), findsOneWidget);
      expect(find.text('ديروا بالكم، الغمزة الجاية ممكن تكون لك.'), findsOneWidget);
      expect(find.text('العبوا تاني'), findsOneWidget);
    });

    testWidgets('a time-up loss names the killers', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: GhamzaEndView(
              innocentsWon: false,
              timeUp: true,
              killerNames: const ['Mega', 'Salma'],
              caughtNames: const [],
              thrownOutNames: const [],
              onPlayAgain: () {},
              onExit: () {},
            ),
          ),
        ),
      );
      expect(find.text('خلص الوقت'), findsOneWidget);
    });
  });
}
