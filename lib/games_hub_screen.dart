import 'package:flutter/material.dart';

import 'app_theme.dart';
import 'coin_shop_screen.dart';
import 'kivoo_responsive.dart';
import 'messages_screen.dart';
import 'player_stats.dart';
import 'weplay.dart';
import 'localization.dart';

/// One card in the games hub.
class HubGame {
  final String game;
  final String ar;
  final String en;
  final String arSub;
  final String enSub;
  final IconData icon;
  final Color color;

  /// Key of the WebP art in assets/icons/ (M37). Falls back to [icon]
  /// only when the asset cannot be loaded.
  final String iconKey;

  const HubGame({
    required this.game,
    required this.ar,
    required this.en,
    required this.arSub,
    required this.enSub,
    required this.icon,
    required this.color,
    required this.iconKey,
  });
}

const List<HubGame> kHubGames = <HubGame>[
  HubGame(
    game: 'UNO',
    ar: 'أونو',
    en: 'UNO',
    arSub: 'العب كوتشينة مع أصحابك',
    enSub: 'Cards with your friends',
    icon: Icons.style,
    color: KivooTheme.violet,
    iconKey: 'uno',
  ),
  HubGame(
    game: 'Tile Match',
    ar: 'تطابق البلاطات',
    en: 'Tile Match',
    arSub: 'لعبة سريعة أونلاين',
    enSub: 'Fast online matching',
    icon: Icons.grid_3x3_rounded,
    color: KivooTheme.glassViolet,
    iconKey: 'tile',
  ),
  HubGame(
    game: 'Quiz Game',
    ar: 'كويز',
    en: 'Quiz',
    arSub: 'أسئلة ومعلومات',
    enSub: 'Questions and answers',
    icon: Icons.quiz_rounded,
    color: KivooTheme.indigo,
    iconKey: 'quiz',
  ),
  HubGame(
    game: 'Chess',
    ar: 'شطرنج',
    en: 'Chess',
    arSub: 'مبارزة عقل',
    enSub: 'A duel of minds',
    icon: Icons.casino,
    color: KivooTheme.violetLight,
    iconKey: 'chess',
  ),
  HubGame(
    game: 'Ludo',
    ar: 'لودو',
    en: 'Ludo',
    arSub: 'اللي يخلص الأول يكسب',
    enSub: 'First one home wins',
    icon: Icons.grid_on,
    color: KivooTheme.violetDeep,
    iconKey: 'ludo',
  ),
  HubGame(
    game: 'Racing',
    ar: 'سباق',
    en: 'Racing',
    arSub: 'سرعة وسباق',
    enSub: 'Speed and racing',
    icon: Icons.directions_car,
    color: KivooTheme.indigoDeep,
    iconKey: 'racing',
  ),
];

/// The "all games" page: every game as a card, plus the shortcuts players use
/// most (voice rooms, daily rewards, messages, shop, leaderboard).
class GamesHubScreen extends StatelessWidget {
  final bool isArabic;
  final bool isDarkMode;
  final String myUid;
  final String myName;
  final void Function(String game) onCreateRoom;
  final VoidCallback onJoinRoom;
  final VoidCallback? onOpenVoiceRooms;

  const GamesHubScreen({
    super.key,
    required this.onCreateRoom,
    required this.onJoinRoom,
    this.onOpenVoiceRooms,
    this.isArabic = true,
    this.isDarkMode = true,
    this.myUid = '',
    this.myName = '',
  });

  Color get _textColor => KivooTheme.ink(isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(isDarkMode);

  @override
  Widget build(BuildContext context) {
    return KivooResponsive.centered(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(
          KivooSpacing.lg,
          KivooSpacing.sm,
          KivooSpacing.lg,
          26,
        ),
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                AppLocalizations.tr3('كل الألعاب', 'كل الألعاب', 'All games'),
                style: KivooTheme.titleSmallStyle.copyWith(color: _textColor),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: onJoinRoom,
                icon: Icon(
                  Icons.login_rounded,
                  size: 18,
                  color: KivooTheme.accent(isDarkMode),
                ),
                label: Text(
                  AppLocalizations.tr3(
                    'دخول بكود',
                    'دخول بكود',
                    'Join with code',
                  ),
                  style: TextStyle(color: KivooTheme.accent(isDarkMode)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = KivooResponsive.hubColumns(constraints.maxWidth);
              final width =
                  (constraints.maxWidth - KivooSpacing.md * (columns - 1)) /
                  columns;
              return Wrap(
                spacing: KivooSpacing.md,
                runSpacing: KivooSpacing.md,
                children: kHubGames.map((item) {
                  return SizedBox(
                    width: width,
                    child: _gameCard(context, item),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 20),
          Text(
            AppLocalizations.tr3('زيارات سريعة', 'اختصارات', 'Shortcuts'),
            style: KivooTheme.titleSmallStyle.copyWith(
              color: _textColor,
              fontSize: 16,
            ),
          ),
          const SizedBox(height: 10),
          _shortcut(
            context,
            icon: Icons.mic_rounded,
            color: KivooTheme.violet,
            title: AppLocalizations.tr3(
              'الغرف الصوتية',
              'الغرف الصوتية',
              'Voice rooms',
            ),
            subtitle: AppLocalizations.tr3(
              'اقعد مع أصحابك واتكلموا',
              'اجلس مع أصحابك وسولفوا',
              'Sit with friends and talk',
            ),
            onTap: () {
              if (onOpenVoiceRooms == null) {
                onJoinRoom();
                return;
              }
              onOpenVoiceRooms!();
              final ModalRoute<Object?>? route = ModalRoute.of(context);
              if (route != null && route.canPop) {
                Navigator.of(context).pop();
              }
            },
          ),
          _shortcut(
            context,
            icon: Icons.card_giftcard_rounded,
            color: KivooTheme.amber,
            title: AppLocalizations.tr3(
              'مكافآت اللعب',
              'جوائز اللعب',
              'Play rewards',
            ),
            subtitle: AppLocalizations.tr3(
              'مهام يومية وصناديق وموسم',
              'مهام يومية وصناديق وموسم',
              'Daily tasks, chests and season',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    WePlayHubScreen(isArabic: isArabic, isDarkMode: isDarkMode),
              ),
            ),
          ),
          _shortcut(
            context,
            icon: Icons.chat_bubble_rounded,
            color: KivooTheme.cyan,
            title: AppLocalizations.tr3('الرسائل', 'الرسائل', 'Messages'),
            subtitle: AppLocalizations.tr3(
              'كلام خاص وجروبات',
              'كلام خاص وقروبات',
              'Direct and group chats',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MessagesScreen(
                  myUid: myUid,
                  myName: myName,
                  isArabic: isArabic,
                  isDarkMode: isDarkMode,
                ),
              ),
            ),
          ),
          _shortcut(
            context,
            icon: Icons.monetization_on_rounded,
            color: KivooTheme.warning,
            title: AppLocalizations.tr3(
              'متجر الكوينز',
              'متجر الكوينز',
              'Coin shop',
            ),
            subtitle: AppLocalizations.tr3(
              'إطارات وألوان بالكوينز بس',
              'إطارات وألوان بالكوينز بس',
              'Frames and colours, coins only',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    CoinShopScreen(isArabic: isArabic, isDarkMode: isDarkMode),
              ),
            ),
          ),
          _shortcut(
            context,
            icon: Icons.emoji_events_rounded,
            color: KivooTheme.success,
            title: AppLocalizations.tr3('الترتيب', 'الترتيب', 'Leaderboard'),
            subtitle: AppLocalizations.tr3(
              'أحسن اللاعبين',
              'أفضل اللاعبين',
              'Top players',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => LeaderboardScreen(
                  currentLanguage: AppLocalizations.currentLanguage,
                  isDarkMode: isDarkMode,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _gameCard(BuildContext context, HubGame item) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            item.color.withValues(alpha: 0.55),
            item.color.withValues(alpha: 0.22),
          ],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(color: item.color.withValues(alpha: 0.45)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: item.color.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 40,
                height: 40,
                child: Image.asset(
                  'assets/icons/${item.iconKey}.webp',
                  width: 40,
                  height: 40,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) =>
                      Icon(item.icon, color: KivooTheme.inkOnDark, size: 20),
                ),
              ),
              const Spacer(),
              Icon(
                Icons.chevron_right_rounded,
                color: KivooTheme.inkOnDark.withValues(alpha: 0.7),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            isArabic ? item.ar : item.en,
            style: const TextStyle(
              color: KivooTheme.inkOnDark,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            isArabic ? item.arSub : item.enSub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: KivooTheme.inkOnDark.withValues(alpha: 0.85),
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.inkOnDark,
                foregroundColor: item.color,
                padding: const EdgeInsets.symmetric(vertical: 9),
              ),
              onPressed: () => onCreateRoom(item.game),
              child: Text(
                AppLocalizations.tr3('العب', 'العب', 'Play'),
                style: TextStyle(
                  color: item.color,
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _shortcut(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: isDarkMode
                  ? KivooTheme.inkOnDark.withValues(alpha: 0.06)
                  : KivooTheme.inkOnDark,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(KivooTheme.rSm),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: KivooSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _mutedColor, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: _mutedColor, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
