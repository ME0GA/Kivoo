import 'package:flutter/material.dart';

import '../tile_match/tile_match_lobby_screen.dart';
import '../../tile_match/tile_match_game_screen.dart';
import '../ghamza/ghamza_setup_screen.dart';

/// Named-route constants and the route builders for the navigations the
/// home screen owns. Screens are still pushed with [MaterialPageRoute], but
/// every destination has one name and one builder here instead of a fresh
/// inline route at each call site, so a caller can never silently drop a
/// required handler (the old All-Games voice shortcut fell back to the
/// join-room dialog when its handler was null).
class AppRoutes {
  AppRoutes._();

  static const String home = '/';
  static const String voiceRooms = '/voice-rooms';
  static const String messages = '/messages';
  static const String rewards = '/rewards';
  static const String me = '/me';
  static const String friends = '/friends';
  static const String notifications = '/notifications';
  static const String allGames = '/all-games';
  static const String gameLobby = '/game-lobby';
  static const String tileMatchSolo = '/tile-match-solo';
  static const String ghamza = '/ghamza';

  /// The multiplayer game lobby — the universal team-boxes lobby, for every
  /// game. The game comes from the room config the server sent; the lobby
  /// reads it from there and speaks the right server protocol for it.
  /// Always a normal push: the lobby must never replace the home route away,
  /// or backing out of it leaves an empty stack and a white screen.
  static Route<void> lobbyRoute({
    required String roomCode,
    required bool isHost,
    required String playerName,
    required List<dynamic> players,
    required Map<String, dynamic>? roomConfig,
    required String currentLanguage,
    required bool isDarkMode,
  }) {
    return MaterialPageRoute<void>(
      settings: const RouteSettings(name: gameLobby),
      builder: (context) => GameLobbyScreen(
        roomCode: roomCode,
        game: (roomConfig?['gameType'] ?? '').toString(),
        playerName: playerName,
        isHost: isHost,
        initialPlayers: players
            .whereType<Map>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList(),
        initialRoomConfig: roomConfig,
        roomName: (roomConfig?['roomName'] ?? '').toString(),
        initialMaxPlayers: (roomConfig?['maxPlayers'] as num?)?.toInt() ?? 4,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }

  /// غمزة (pass-the-phone wink murder): one phone, no room and no server, so
  /// it has its own route instead of the lobby.
  static Route<void> ghamzaRoute({
    required bool isArabic,
    required bool isDarkMode,
  }) {
    return MaterialPageRoute<void>(
      settings: const RouteSettings(name: ghamza),
      builder: (context) =>
          GhamzaSetupScreen(isArabic: isArabic, isDarkMode: isDarkMode),
    );
  }

  /// Solo Tile Match: an empty room code means the local engine plays the
  /// race against bots with no room and no server.
  static Route<void> tileMatchSoloRoute({
    required String currentLanguage,
    required bool isDarkMode,
  }) {
    return MaterialPageRoute<void>(
      settings: const RouteSettings(name: tileMatchSolo),
      builder: (context) => TileMatchGameScreen(
        roomCode: '',
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }
}
