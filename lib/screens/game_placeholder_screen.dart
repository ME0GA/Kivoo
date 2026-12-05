import 'package:flutter/material.dart';

import '../../config/localization.dart';
import '../../domino/domino_game_screen.dart';
import '../../jackaroo/jackaroo_game_screen.dart';
import '../../tarneeb/tarneeb_game_screen.dart';
import '../../backgammon/backgammon_game_screen.dart';
import '../../pool/pool_game_screen.dart';
import '../../ludo/ludo_game_screen.dart';
import '../../racing/racing_game_screen.dart';
import '../../config/app_theme.dart';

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
    if (gameType == 'Domino') {
      return DominoGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    if (gameType == 'Jackaroo') {
      return JackarooGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    if (gameType == 'Tarneeb') {
      return TarneebGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    if (gameType == 'Backgammon') {
      return BackgammonGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    if (gameType == '8 Ball Pool') {
      return PoolGameScreen(
        roomCode: roomCode,
        currentLanguage: currentLanguage,
        isDarkMode: isDarkMode,
      );
    }
    final dark = isDarkMode || Theme.of(context).brightness == Brightness.dark;
    final textColor = KivooTheme.ink(dark);

    return Directionality(
      textDirection: currentLanguage != 'English'
          ? TextDirection.rtl
          : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: KivooTheme.backgroundFor(dark),
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            gameType,
            style: KivooTheme.titleSmallStyle.copyWith(color: textColor),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(KivooSpacing.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Branded empty-state art (m28) instead of a stock
                // construction icon.
                Image.asset(
                  'assets/images/empty_state.png',
                  width: 160,
                  height: 160,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => Icon(
                    Icons.sports_esports_rounded,
                    size: 84,
                    color: KivooTheme.deepPurpleAccent.withValues(alpha: 0.9),
                  ),
                ),
                const SizedBox(height: KivooSpacing.lg),
                Text(
                  AppLocalizations.translateWith(
                    'under_construction',
                    currentLanguage,
                  ),
                  textAlign: TextAlign.center,
                  style: KivooTheme.titleStyle.copyWith(color: textColor),
                ),
                const SizedBox(height: KivooSpacing.sm),
                Text(
                  'Room: $roomCode',
                  style: KivooTheme.bodyStyle.copyWith(
                    color: textColor.withValues(alpha: 0.7),
                  ),
                ),
                const SizedBox(height: KivooSpacing.xl),
                ElevatedButton(
                  onPressed: () => Navigator.pop(context),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: KivooTheme.glassViolet,
                    foregroundColor: KivooTheme.inkOnDark,
                  ),
                  child: Text(
                    AppLocalizations.translateWith('back', currentLanguage),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
