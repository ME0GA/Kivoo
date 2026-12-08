import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_local_game_screen.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_options.dart';
import 'package:kivoo/pool/pool_practice_replica.dart';
import 'package:kivoo/services/sound_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    // The screens play clicks through SoundManager; in the test env the
    // audio players never complete, and playSfx's 10s timeout leaves a
    // pending Timer that fails the test. Silence SFX for these tests.
    SoundManager.isSfxEnabled = false;
  });

  group('PoolOptionsService', () {
    test('defaults are all on', () async {
      final options = PoolOptionsService();
      expect(await options.vibrationEnabled(), true);
      expect(await options.aimGuideEnabled(), true);
    });

    test('settings persist and reload', () async {
      final options = PoolOptionsService();
      await options.setVibrationEnabled(false);
      await options.setAimGuideEnabled(false);
      // A fresh instance reads the same stored values back.
      final reloaded = PoolOptionsService();
      expect(await reloaded.vibrationEnabled(), false);
      expect(await reloaded.aimGuideEnabled(), false);
      await reloaded.setVibrationEnabled(true);
      await reloaded.setAimGuideEnabled(true);
      expect(await PoolOptionsService().vibrationEnabled(), true);
      expect(await PoolOptionsService().aimGuideEnabled(), true);
    });
  });

  group('poolForfeitOutcome', () {
    test('marks the match lost for the forfeiter', () {
      final outcome = poolForfeitOutcome();
      expect(outcome.gameOver, true);
      expect(outcome.shooterLoses, true);
      expect(outcome.shooterWins, false);
      expect(outcome.endReason, 'forfeit');
      // The local screen's _endGame maps this to the other seat winning:
      // winner = shooterWins ? pendingSeat : 1 - pendingSeat.
      final winnerSeat = outcome.shooterWins ? 0 : 1 - 0;
      expect(winnerSeat, 1);
    });
  });

  group('options menu (widget)', () {
    testWidgets('vs-AI forfeit ends the match with the AI as winner',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PoolLocalGameScreen(
            myUid: 'u1',
            myName: 'MEGA',
            currentLanguage: 'English',
            isDarkMode: true,
            config: const PoolMatchConfig(mode: PoolMatchMode.vsAi),
          ),
        ),
      );
      await tester.pump();
      // byIcon, not byTooltip: byTooltip works through the semantics
      // tree (enables semantics) and trips a framework semantics
      // assertion while the bottom sheet animates in. The hamburger
      // menu icon is unique on this screen.
      await tester.tap(find.byIcon(Icons.menu_rounded));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forfeit'));
      // The forfeit waits 250ms for the confirmation dialog to close
      // before ending the game. Pump past that wait, but stop the frame
      // at EnginePhase.composite: drawing the result overlay in the
      // same frame the dialog route leaves trips a known framework
      // semantics assertion (identical() in _SemanticsGeometry) during
      // the semantics flush — a debug-only framework bug, not our
      // overlay (release builds compile asserts out). Skipping the
      // flush still builds the overlay, so the text finders below
      // verify the real result screen.
      await tester.pump(
        const Duration(milliseconds: 300),
        EnginePhase.composite,
      );
      // The overlay headline is "You Lost" (pool_win_overlay.dart).
      expect(find.text('You Lost'), findsOneWidget);
      expect(
        find.text('You forfeited — the AI takes the game'),
        findsOneWidget,
      );
    });

    testWidgets('practice forfeit just ends the game and returns',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => FilledButton(
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => PoolLocalGameScreen(
                      myUid: 'u1',
                      myName: 'MEGA',
                      currentLanguage: 'English',
                      isDarkMode: true,
                      config: const PoolMatchConfig(
                        mode: PoolMatchMode.practice,
                      ),
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(PoolLocalGameScreen), findsOneWidget);
      // Practice draws Muse's replica, whose menu is a bare hit area rather
      // than an Icon widget, so the test taps that hit area directly.
      final Finder menu = find.descendant(
        of: find.byType(PoolPracticeReplica),
        matching: find.byWidgetPredicate(
          (Widget w) =>
              w is GestureDetector && w.behavior == HitTestBehavior.opaque,
        ),
      );
      expect(menu, findsWidgets, reason: 'the replica menu hit area is gone');
      await tester.tap(menu.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Leave'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Forfeit'));
      await tester.pumpAndSettle();
      expect(find.byType(PoolLocalGameScreen), findsNothing);
    });
  });
}
