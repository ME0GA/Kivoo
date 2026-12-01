import 'package:flutter/material.dart';

import 'localization.dart';
import 'ludo_game_screen.dart';
import 'racing_game_screen.dart';

class GamePlaceholderScreen extends StatelessWidget {
  final String roomCode;
  final String gameType;
  final String currentLanguage;
  final bool isDarkMode;

  const GamePlaceholderScreen({
    super.key,
    required this.roomCode,
    required this.gameType,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  @override
  Widget build(BuildContext context) {
    if (gameType == 'Ludo') {
      return LudoGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    if (gameType == 'Racing') {
      return RacingGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    final dark = isDarkMode || Theme.of(context).brightness == Brightness.dark;
    final textColor = dark ? Colors.white : Colors.black87;

    return Directionality(
      textDirection: currentLanguage != 'English'
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: dark
            ? const Color(0xFF090810)
            : const Color(0xFFF4F5F9),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            gameType,
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.construction_rounded,
                  size: 84,
                  color: Colors.deepPurpleAccent.withValues(alpha: 0.9),
                ),
                const SizedBox(height: 16),
                Text(
                  AppLocalizations.translateWith('under_construction', currentLanguage),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Room: $roomCode',
                  style: TextStyle(color: textColor.withValues(alpha: 0.7)),
                ),
                const SizedBox(height: 20),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                  ),
                  child: Text(AppLocalizations.translateWith('back', currentLanguage)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

