import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/chess/chess_game_screen.dart';
import 'package:kivoo/screens/game_placeholder_screen.dart';
import 'package:kivoo/screens/game_screen.dart';
import 'package:kivoo/tile_match/tile_match_game_screen.dart';
import 'package:kivoo/tile_match/tile_match_lobby_screen.dart';
import 'package:kivoo/uno/uno_game_screen.dart';

/// Locks in the universal-lobby host-start path (KIVOO_HOST_START_FIX, moved
/// here from the old generic lobby): the host taps Start and the game
/// launches — the host is never left sitting in the lobby.
///
/// The widget test runs the local-fallback leg (a ROOM- code has no live
/// server session, so Start launches locally through the same countdown the
/// server-confirmed path uses). The route-table test covers the launch
/// destination for every game without pumping the real game screens.
void main() {
  group('universal lobby host start', () {
    testWidgets('host taps Start and the game launches (local room)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GameLobbyScreen(
            roomCode: 'ROOM-0001',
            game: 'Mafia Game',
            playerName: 'mega',
            isHost: true,
            currentLanguage: 'العربية',
            isDarkMode: true,
            initialPlayers: const [
              {'id': 'host', 'name': 'mega', 'isHost': true, 'ready': true},
              {'id': 'p2', 'name': 'Salma', 'isHost': false, 'ready': true},
              {'id': 'p3', 'name': 'Omar', 'isHost': false, 'ready': true},
              {'id': 'p4', 'name': 'Laila', 'isHost': false, 'ready': true},
            ],
            initialMaxPlayers: 4,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // The host sees the Start button, not the Ready button.
      expect(find.text('ابدأ اللعبة'), findsOneWidget);
      await tester.tap(find.text('ابدأ اللعبة'));
      await tester.pump();

      // The 3-2-1 countdown opens...
      expect(find.text('اللعبة ستبدأ خلال'), findsOneWidget);

      // ...and when it finishes the lobby is replaced by the game screen:
      // the host is not stuck in the lobby.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.text('ابدأ اللعبة'), findsNothing);
      expect(find.byType(GamePlaceholderScreen), findsOneWidget);
    });

    testWidgets('non-host sees Ready, not Start', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: GameLobbyScreen(
            roomCode: 'ROOM-0001',
            game: 'UNO',
            playerName: 'Salma',
            isHost: false,
            currentLanguage: 'العربية',
            isDarkMode: true,
            initialPlayers: const [
              {'id': 'host', 'name': 'mega', 'isHost': true, 'ready': true},
              {'id': 'p2', 'name': 'Salma', 'isHost': false, 'ready': false},
            ],
            initialHostId: 'host',
            initialMaxPlayers: 4,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ابدأ اللعبة'), findsNothing);
      expect(find.text('أنا جاهز'), findsOneWidget);
    });
  });

  group('gameRouteForGame', () {
    Future<Type> routeScreenType(
      WidgetTester tester, {
      required String game,
    }) async {
      var builtType = Object;
      final route = gameRouteForGame(
        game: game,
        roomCode: 'ROOM-0001',
        players: const <dynamic>[],
        currentLanguage: 'العربية',
        isDarkMode: true,
        isHost: true,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              final widget = (route as MaterialPageRoute<void>).builder(
                context,
              );
              builtType = widget.runtimeType;
              return const SizedBox();
            },
          ),
        ),
      );
      return builtType;
    }

    testWidgets('maps every game to its screen', (tester) async {
      expect(
        await routeScreenType(tester, game: 'UNO'),
        UnoGameScreen,
      );
      expect(
        await routeScreenType(tester, game: 'Chess'),
        ChessGameScreen,
      );
      expect(
        await routeScreenType(tester, game: 'Tile Match'),
        TileMatchGameScreen,
      );
      expect(
        await routeScreenType(tester, game: 'Quiz Game'),
        GameScreen,
      );
      // Ludo, Racing and anything unknown go through the placeholder,
      // which forwards Ludo and Racing to their real screens.
      expect(
        await routeScreenType(tester, game: 'Ludo'),
        GamePlaceholderScreen,
      );
      expect(
        await routeScreenType(tester, game: 'Racing'),
        GamePlaceholderScreen,
      );
      expect(
        await routeScreenType(tester, game: 'Word Mystery'),
        GamePlaceholderScreen,
      );
    });
  });
}
