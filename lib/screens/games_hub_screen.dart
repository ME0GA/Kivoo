import 'package:flutter/material.dart';

import '../../config/app_routes.dart';
import '../../config/app_theme.dart';
import '../../services/firebase_database_service.dart';
import '../../services/sound_manager.dart';
import 'coin_shop_screen.dart';
import '../pool/pool_loading_screen.dart';
import '../../utils/kivoo_responsive.dart';
import 'messages_screen.dart';
import '../../services/player_stats.dart';
import '../../services/weplay.dart';
import '../../config/localization.dart';
import '../ghamza/ghamza_theme.dart';

/// One card in the games hub.
class HubGame {
  final String game;
  final String ar;
  final String en;
  final String arSub;

  /// Saudi Arabic description — game names are the same in Egyptian and
  /// Saudi, but the description sentences differ (2026-12-05).
  final String saSub;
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
    required this.saSub,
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
    saSub: 'العب ورق مع أصحابك',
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
    saSub: 'لعبة مطابقة سريعة أونلاين',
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
    saSub: 'أسئلة ومعلومات عامة',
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
    saSub: 'مبارزة عقول',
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
    saSub: 'اللي يخلص أول يفوز',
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
    saSub: 'سباق وسرعة',
    enSub: 'Speed and racing',
    icon: Icons.directions_car,
    color: KivooTheme.indigoDeep,
    iconKey: 'racing',
  ),
  // BUG 20a (2026-12-05): Case File was never registered here, so it showed
  // nowhere on the home screen even though the room flow (create dialog,
  // lobby route, voice-room picker) already knew it. Appended last so the
  // existing order is untouched. No case.webp asset exists yet, so the tile
  // falls back to the folder icon by design.
  HubGame(
    game: 'Case File',
    ar: 'ملف القضية',
    en: 'Case File',
    arSub: 'حلّ القضية مع أصحابك',
    saSub: 'حل القضية مع أصحابك',
    enSub: 'Solve the case together',
    icon: Icons.folder_special_rounded,
    color: KivooTheme.amber,
    iconKey: 'case',
  ),
  // Domino (2026-12-05): appended last so the existing order is untouched.
  // The tile shows the domino.webp icon (same as Case File above).
  HubGame(
    game: 'Domino',
    ar: 'دومينو',
    en: 'Domino',
    arSub: 'ركّب البلاطات وخلّص إيدك الأول',
    saSub: 'ركّب البلاطات وخلّص يدك أول',
    enSub: 'Match the tiles, empty your hand first',
    icon: Icons.view_column_rounded,
    color: KivooTheme.success,
    iconKey: 'domino',
  ),
  // Jackaroo (2026-12-05): appended last so the existing order is
  // untouched. The tile shows the jackaroo.webp icon (same as Domino above).
  HubGame(
    game: 'Jackaroo',
    ar: 'جاكارو',
    en: 'Jackaroo',
    arSub: 'أحجار وورق مع شريكك',
    saSub: 'العب بالأحجار والورق مع شريكك',
    enSub: 'Marbles and cards with your partner',
    icon: Icons.casino_rounded,
    color: KivooTheme.orangeAccent,
    iconKey: 'jackaroo',
  ),
  // Tarneeb (2026-12-05): appended last so the existing order is
  // untouched. The tile shows the tarneeb.webp icon (same as Domino above).
  HubGame(
    game: 'Tarneeb',
    ar: 'ترنيب',
    en: 'Tarneeb',
    arSub: 'مزايدة وطرنيب مع شريكك',
    saSub: 'مزايدة وترنيب مع شريكك',
    enSub: 'Bid, trump and take tricks with your partner',
    icon: Icons.style_rounded,
    color: KivooTheme.blue,
    iconKey: 'tarneeb',
  ),
  // Backgammon (2026-12-05): appended last so the existing order is
  // untouched. The tile shows the backgammon.webp icon (same as Domino
  // above).
  HubGame(
    game: 'Backgammon',
    ar: 'طاولة',
    en: 'Backgammon',
    arSub: 'زهر وطاولة وحظ وذكاء',
    saSub: 'نرد وطاولة وحظ وذكاء',
    enSub: 'Dice, checkers and tactics',
    icon: Icons.casino_rounded,
    color: KivooTheme.goldCoin,
    iconKey: 'backgammon',
  ),
  // 8 Ball Pool (2026-12-05): appended last so the existing order is
  // untouched. The tile shows the pool.webp icon (same as Domino above).
  HubGame(
    game: '8 Ball Pool',
    ar: 'بلياردو',
    en: '8 Ball Pool',
    arSub: 'صوّب واضرب وكسّر الطاولة',
    saSub: 'صوّب والعب وخلّص الطاولة',
    enSub: 'Aim, shoot and clear the table',
    icon: Icons.album_rounded,
    color: KivooTheme.violet,
    iconKey: 'pool',
  ),
];

/// The All-games list order (2026-12-05): the home order first, then the
/// rest. Quiz Game is not a room game, so it stays out of this list.
const List<String> kHubListOrder = <String>[
  'Chess',
  'Ludo',
  'UNO',
  'Tile Match',
  'Racing',
  'Case File',
  'Domino',
  'Jackaroo',
  'Tarneeb',
  'Backgammon',
  '8 Ball Pool',
];

/// The "all games" page: every game as a row (icon, name, short
/// description), plus the shortcuts players use most (voice rooms, daily
/// rewards, messages, shop, leaderboard).
class GamesHubScreen extends StatefulWidget {
  final bool isArabic;
  final bool isDarkMode;
  final String myUid;
  final String myName;
  final String currentLanguage;
  final void Function(String game) onCreateRoom;
  final VoidCallback onJoinRoom;
  final VoidCallback? onOpenVoiceRooms;

  /// GUEST PERSISTENCE (2026-12-06): the app-root logout, threaded
  /// through to the pool loading screen and on to the pool settings
  /// screen. Passed on to [PoolLoadingScreen].
  final Future<void> Function() onLogout;

  const GamesHubScreen({
    super.key,
    required this.onCreateRoom,
    required this.onJoinRoom,
    this.onOpenVoiceRooms,
    required this.onLogout,
    this.isArabic = true,
    this.isDarkMode = true,
    this.myUid = '',
    this.myName = '',
    this.currentLanguage = '',
  });

  @override
  State<GamesHubScreen> createState() => _GamesHubScreenState();
}

class _GamesHubScreenState extends State<GamesHubScreen> {
  /// Friends of the signed-in player, for the "friends playing" badges.
  List<String> _friendUids = const <String>[];

  @override
  void initState() {
    super.initState();
    _loadFriendUids();
  }

  Future<void> _loadFriendUids() async {
    if (widget.myUid.isEmpty) return;
    try {
      final friends = await FirebaseDatabaseService.getFriends(widget.myUid);
      if (!mounted) return;
      setState(() {
        _friendUids = friends
            .map((f) => (f['uid'] ?? f['id'] ?? '').toString())
            .where((uid) => uid.isNotEmpty)
            .toList();
      });
    } catch (_) {
      // Badges are decoration: never break the hub over them.
    }
  }


  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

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
          // Ghamza (2026-12-07): pass-the-phone wink murder. It needs no room
          // and no server, so it gets its own card above the room games and
          // its own route instead of a kHubGames entry (that list feeds the
          // create-room dialog and gameRouteForGame).
          _ghamzaCard(context),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Text(
                AppLocalizations.tr3('كل الألعاب', 'كل الألعاب', 'All games'),
                style: KivooTheme.titleSmallStyle.copyWith(color: _textColor),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: widget.onJoinRoom,
                icon: Icon(
                  Icons.login_rounded,
                  size: 18,
                  color: KivooTheme.accent(widget.isDarkMode),
                ),
                label: Text(
                  AppLocalizations.tr3(
                    'دخول بكود',
                    'دخول بكود',
                    'Join with code',
                  ),
                  style: TextStyle(color: KivooTheme.accent(widget.isDarkMode)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          StreamBuilder<List<Map<String, dynamic>>>(
            stream: Presence.friendsPlaying(_friendUids),
            builder: (context, snapshot) {
              final rows = snapshot.data ?? const <Map<String, dynamic>>[];
              final playingCounts = <String, int>{};
              for (final row in rows) {
                final g = (row['game'] ?? '').toString();
                if (g.isEmpty) continue;
                playingCounts[g] = (playingCounts[g] ?? 0) + 1;
              }
              return Column(
                children: kHubListOrder.map((id) {
                  final item = kHubGames.firstWhere(
                    (g) => g.game == id,
                  );
                  return _gameRow(
                    context,
                    item,
                    playingCounts[item.game] ?? 0,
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
              if (widget.onOpenVoiceRooms == null) {
                widget.onJoinRoom();
                return;
              }
              widget.onOpenVoiceRooms!();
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
              'مكافآت',
              'جوائز',
              'Rewards',
            ),
            subtitle: AppLocalizations.tr3(
              'مهام يومية وصناديق وموسم',
              'مهام يومية وصناديق وموسم',
              'Daily tasks, chests and season',
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    WePlayHubScreen(isArabic: widget.isArabic, isDarkMode: widget.isDarkMode),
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
                  myUid: widget.myUid,
                  myName: widget.myName,
                  isArabic: widget.isArabic,
                  isDarkMode: widget.isDarkMode,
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
                    CoinShopScreen(isArabic: widget.isArabic, isDarkMode: widget.isDarkMode),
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
                  isDarkMode: widget.isDarkMode,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The غمزة card: the one game in the hub that plays on a single phone.
  Widget _ghamzaCard(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () {
          SoundManager.playClick();
          Navigator.of(context).push(
            AppRoutes.ghamzaRoute(
              isArabic: widget.isArabic,
              isDarkMode: widget.isDarkMode,
            ),
          );
        },
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: <Color>[
                GhamzaColors.accentEnd,
                GhamzaColors.accentDeep,
              ],
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: GhamzaColors.accentDeep.withValues(alpha: 0.30),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(
                  Icons.visibility_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Text(
                          'غمزة',
                          style: TextStyle(
                            fontFamily: KivooTheme.fontFamily,
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            AppLocalizations.tr3('جديدة', 'جديدة', 'New'),
                            style: const TextStyle(
                              fontFamily: KivooTheme.fontFamily,
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      AppLocalizations.tr3(
                        'لعبة القاتل — كلكم على جوال واحد',
                        'لعبة القاتل — كلكم على جوال واحد',
                        'Wink murder — one phone, whole table',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: KivooTheme.fontFamily,
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_left_rounded,
                color: Colors.white.withValues(alpha: 0.85),
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// One row in the All-games list (2026-12-05): icon, name and a short
  /// description, full width so long names like Backgammon never wrap.
  /// Same tap as the home tile: opens the create-room dialog for the game.
  Widget _gameRow(
    BuildContext context,
    HubGame item,
    int playingCount,
  ) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            SoundManager.playClick();
            if (item.game == '8 Ball Pool') {
              // Stage 1 pool world: the hub row opens the pool loading
              // screen, not a room. The online room path (create-room
              // dialog -> PoolGameScreen) stays for stage 3.
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PoolLoadingScreen(
                    myUid: widget.myUid,
                    myName: widget.myName,
                    currentLanguage: widget.currentLanguage.isNotEmpty
                        ? widget.currentLanguage
                        : widget.isArabic
                            ? 'العربية'
                            : 'English',
                    isDarkMode: widget.isDarkMode,
                    onLogout: widget.onLogout,
                  ),
                ),
              );
              return;
            }
            widget.onCreateRoom(item.game);
          },
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: widget.isDarkMode
                  ? KivooTheme.inkOnDark.withValues(alpha: 0.06)
                  : KivooTheme.inkOnDark,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Image.asset(
                    'assets/icons/${item.iconKey}.webp',
                    width: 48,
                    height: 48,
                    fit: BoxFit.contain,
                    errorBuilder: (context, error, stack) =>
                        Icon(item.icon, color: _textColor, size: 24),
                  ),
                ),
                const SizedBox(width: KivooSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              widget.isArabic ? item.ar : item.en,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: _textColor,
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          if (playingCount > 0) const SizedBox(width: 6),
                          if (playingCount > 0)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.greenAccent.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: Colors.greenAccent.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: const BoxDecoration(
                                      color: Colors.greenAccent,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    widget.isArabic
                                        ? '$playingCount بيلعب'
                                        : '$playingCount playing',
                                    style: const TextStyle(
                                      color: Colors.greenAccent,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        AppLocalizations.tr3(
                          item.arSub,
                          item.saSub,
                          item.enSub,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: _mutedColor, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  color: _mutedColor,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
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
          onTap: () {
            SoundManager.playClick();
            onTap();
          },
          child: Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: widget.isDarkMode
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

