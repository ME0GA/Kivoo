import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'lobby_screen.dart';
import 'socket_service.dart';
import 'sound_manager.dart';
import 'dart:ui';
import 'splash_screen.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'login_register_screen.dart'; // استيراد صفحة تسجيل الدخول بتاعتك بالاسم المضبوط
import 'firebase_database_service.dart';
import 'localization.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kIsWeb) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'AIzaSyA7CWAnmuXnZenlt6IqUy7crZnYg0BIpxg',
        authDomain: 'kivoo-kivoo.firebaseapp.com',
        projectId: 'kivoo-kivoo',
        storageBucket: 'kivoo-kivoo.firebasestorage.app',
        messagingSenderId: '419256001992',
        appId: '1:419256001992:web:3a6ab459070f9b8c3f0cfd',
        measurementId: 'G-ZSQKVKK2SM',
      ),
    );
  } else {
    await Firebase.initializeApp();
  }
  runApp(const MyApp());

  Future.delayed(const Duration(milliseconds: 500), () async {
    try {
      await SoundManager.init();
      SocketService.connectToServer();
    } catch (e) {
      // ignore: avoid_print
      print("Error in background init: $e");
    }
  });
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

enum _AppPage { splash, login, home }

class _MyAppState extends State<MyApp> {
  final GlobalKey<ScaffoldMessengerState> _scaffoldMessengerKey =
      GlobalKey<ScaffoldMessengerState>();
  ThemeMode _themeMode = ThemeMode.dark;
  _AppPage _currentPage = _AppPage.splash;
  String _currentUserName = 'Guest';
<<<<<<< Updated upstream
  late String _currentLanguage = AppLocalizations.detectDeviceLanguage();
=======
  String _currentGameId = '';
>>>>>>> Stashed changes

  void _updateThemeMode(ThemeMode newMode) {
    setState(() {
      _themeMode = newMode;
    });
  }

  void _setLanguage(String language) {
    setState(() {
      _currentLanguage = language;
    });
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Kivoo',
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF3F4F6),
        cardColor: Colors.white,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.black,
        ),
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF040307),
        cardColor: const Color(0xFF161224).withValues(alpha: 0.7),
        canvasColor: const Color(0xFF040307),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          elevation: 0,
        ),
        cardTheme: CardThemeData(
          color: Colors.white.withValues(alpha: 0.05),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(
              color: Colors.white.withValues(alpha: 0.15),
              width: 1.5,
            ),
          ),
        ),
        dialogTheme: DialogThemeData(backgroundColor: const Color(0xFF161224)),
      ),
      scaffoldMessengerKey: _scaffoldMessengerKey,
      themeMode: _themeMode,
      // تم توجيه البداية لصفحة تسجيل الدخول بتاعتك مباشرة
      home: switch (_currentPage) {
        _AppPage.splash => SplashScreen(
          onComplete: () {
            setState(() => _currentPage = _AppPage.login);
            SoundManager.playBGM('bg_music.mp3');
          },
        ),
        _AppPage.login => LoginRegisterScreen(
          onLogin: (data) async {
            // ignore: avoid_print
            print('onLogin callback data: $data');
            final userName = data['name'] ?? 'Guest';
            final uid = data['uid'] ?? '';
            final reserveUsername = data['reserveUsername'] as bool? ?? false;
            final messenger = _scaffoldMessengerKey.currentState;
            // ignore: avoid_print
            print('Login callback uid: $uid, userName: $userName');
            if (uid.isEmpty) {
              if (mounted) {
                final l10n = AppLocalizations(_currentLanguage);
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text(l10n.translate('login_failed_retry')),
                  ),
                );
              }
              return;
            }
            SocketService.myFirebaseUid = uid;

            try {
              await FirebaseDatabaseService.saveUserProfile(
                userName,
                uid: uid,
                reserveUsername: reserveUsername,
                player_id: '',
                playerId: '',
              );
              await SocketService.syncPlayerIdToFirebase();
            } catch (e) {
              if (!mounted) return;
              messenger?.showSnackBar(
                SnackBar(content: Text('حفظ الملف الشخصي فشل: $e')),
              );
              return;
            }
            setState(() {
              _currentUserName = userName;
              _currentPage = _AppPage.home;
            });
          },
          language: _currentLanguage,
          onLanguageChanged: _setLanguage,
        ),
        _AppPage.home => HomeScreen.name(
          currentThemeMode: _themeMode,
          onThemeChanged: _updateThemeMode,
          userName: _currentUserName,
          currentLanguage: _currentLanguage,
        ),
      },
    );
  }
}

class HomeScreen extends StatefulWidget {
  final ThemeMode currentThemeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String userName;
  final String currentLanguage;

  const HomeScreen.name({
    super.key,
    required this.currentThemeMode,
    required this.onThemeChanged,
    required this.userName,
    required this.currentLanguage,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  int _currentIndex = 0;

  late String userName;
  bool isLoggedIn = false;
  late String selectedLanguage;
  bool soundEnabled = true;

  late final AnimationController _controller;
  // ignore: unused_field
  Animation<double> _glowAnimation = const AlwaysStoppedAnimation<double>(2.0);

  @override
  void initState() {
    super.initState();

    userName = widget.userName;
    selectedLanguage = widget.currentLanguage;

    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 2.0, end: 10.0).animate(_controller);
  }

  @override
  void dispose() {
    _controller.dispose(); // تنظيف الـ Controller لمنع استهلاك الذاكرة
    super.dispose();
  }

  final Map<String, Map<String, String>> _localizedStrings = {
    'العربية': {
      'Kivoo': 'Kivoo',
      'settings': 'الإعدادات',
      'welcome': 'مرحباً، ',
      'not_logged_in': 'لم يتم تسجيل الدخول',
      'login': 'دخول',
      'logout': 'خروج',
      'language': 'اللغة',
      'theme_mode': 'مظهر التطبيق',
      'theme_system': 'تلقائي (حسب النظام)',
      'theme_dark': 'الوضع الليلي (Dark)',
      'theme_light': 'الوضع الفاتح (Light)',
      'music': 'الموسيقى',
      'sound_fx': 'المؤثرات الصوتية',
      'cancel': 'إلغاء',
      'save': 'حفظ',
      'your_games': 'ألعابك',
      'friends_online': 'الأصدقاء المتاحون',
      'recent_activity': 'النشاط الأخير',
      'see_all': 'عرض الكل',
      'play_again': 'العب مجدداً',
      'join_room': 'الانضمام لغرفة',
      'weekly_tournament': 'البطولة الأسبوعية',
      'join_and_win': 'اشترك واكسب',
      'banner_sub': 'العب مع أصدقائك واكسب جوائز حماسية!',
      'chess': 'شطرنج',
      'ludo': 'لودو',
      'uno': 'أونو',
      'racing': 'سباق',
      'online': 'متصل',
      'you_played': 'لعبت سباق',
      'time_ago': 'منذ ساعتين',
      'nav_home': 'الرئيسية',
      'nav_create_room': 'إنشاء غرفة',
      'nav_join_room': 'انضمام لغرفة',
      'nav_all_games': 'كل الألعاب',
      'nav_Friends': 'الأصدقاء',
      'room_settings': 'إعدادات الغرفة',
      'game_label': 'اللعبة',
      'quiz_game': 'لعبة الأسئلة',
      'word_mystery': 'الكلمات الغامضة',
      'mafia_game': 'لعبة المافيا',
      'max_players': 'الحد الأقصى للاعبين:',
      'allow_chat': 'السماح بالدردشة',
      'allow_mic': 'السماح بالمايك',
      'public_room': 'غرفة عامة',
      'create': 'إنشاء',
      'enter_code': 'أدخل كود الغرفة',
      'join': 'انضمام',
    },
    'English': {
      'Kivoo': 'Kivoo',
      'settings': 'Settings',
      'welcome': 'Welcome, ',
      'not_logged_in': 'Not logged in',
      'login': 'Login',
      'logout': 'Logout',
      'language': 'Language',
      'theme_mode': 'App Theme',
      'theme_system': 'System Default',
      'theme_dark': 'Dark Mode',
      'theme_light': 'Light Mode',
      'music': 'Music',
      'sound_fx': 'Sound FX',
      'cancel': 'Cancel',
      'save': 'Save',
      'your_games': 'Your Games',
      'friends_online': 'Friends Online',
      'recent_activity': 'Recent Activity',
      'see_all': 'See All',
      'play_again': 'Play Again',
      'join_room': 'Join Room',
      'weekly_tournament': 'Weekly Tournament',
      'join_and_win': 'Join & Win',
      'banner_sub': 'Play with friends and win exciting prizes!',
      'chess': 'Chess',
      'ludo': 'Ludo',
      'uno': 'UNO',
      'racing': 'Racing',
      'online': 'Online',
      'you_played': 'You played Racing',
      'time_ago': '2h ago',
      'nav_home': 'Home',
      'nav_create_room': 'Create Room',
      'nav_join_room': 'Join Room',
      'nav_all_games': 'All Games',
      'nav_Friends': 'Friends',
      'room_settings': 'Room Settings',
      'game_label': 'Game',
      'quiz_game': 'Quiz Game',
      'word_mystery': 'Word Mystery',
      'mafia_game': 'Mafia Game',
      'max_players': 'Max Players:',
      'allow_chat': 'Allow Chat',
      'allow_mic': 'Allow Mic',
      'public_room': 'Public Room',
      'create': 'Create',
      'enter_code': 'Enter Room Code',
      'join': 'Join',
    },
  };

  String _t(String key) {
    return _localizedStrings[selectedLanguage]?[key] ?? key;
  }

  @override
  Widget build(BuildContext context) {
    bool isArabic = selectedLanguage == 'العربية';
    bool isDarkMode = Theme.of(context).brightness == Brightness.dark;

    Color bgColor = Theme.of(context).scaffoldBackgroundColor;
    Color textColor = isDarkMode ? Colors.white : Colors.black87;

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: bgColor,
        appBar: AppBar(
          elevation: 0,
          title: Text(
            _t('Kivoo'),
            style: TextStyle(
              color: textColor,
              fontWeight: FontWeight.bold,
              fontSize: 22,
            ),
          ),
          actions: [
            IconButton(
              icon: Icon(Icons.settings, color: textColor),
              onPressed: () {
                _showSettingsDialog(context, isDarkMode);
              },
            ),
          ],
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: 16.0,
              vertical: 12.0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _buildHeader(textColor, isDarkMode),
                const SizedBox(height: 20),
                _buildBanner(context, isDarkMode),
                const SizedBox(height: 22),
                _buildSectionHeader(_t('your_games'), textColor, () {}),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildSquareGameItem(
                      _t('chess'),
                      Icons.casino,
                      Colors.amber[700]!,
                      isDarkMode,
                    ),
                    _buildSquareGameItem(
                      _t('ludo'),
                      Icons.grid_on,
                      Colors.green[600]!,
                      isDarkMode,
                    ),
                    _buildSquareGameItem(
                      _t('uno'),
                      Icons.style,
                      Colors.red[700]!,
                      isDarkMode,
                    ),
                    _buildSquareGameItem(
                      _t('racing'),
                      Icons.directions_car,
                      Colors.blue[600]!,
                      isDarkMode,
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                _buildSectionHeader(_t('friends_online'), textColor, () {}),
                const SizedBox(height: 12),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFriendAvatar(
                        'ShadowX',
                        true,
                        textColor,
                        isDarkMode,
                        const Color(0xFF8B5CF6),
                      ),
                      _buildFriendAvatar(
                        'GamerGirl',
                        true,
                        textColor,
                        isDarkMode,
                        const Color(0xFFEC4899),
                      ),
                      _buildFriendAvatar(
                        'ProGamer',
                        true,
                        textColor,
                        isDarkMode,
                        const Color(0xFF3B82F6),
                      ),
                      _buildFriendAvatar(
                        'AceKing',
                        true,
                        textColor,
                        isDarkMode,
                        const Color(0xFFEF4444),
                      ),
                      _buildFriendAvatar(
                        'NightHawk',
                        true,
                        textColor,
                        isDarkMode,
                        const Color(0xFF06B6D4),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  _t('recent_activity'),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                _buildRecentActivity(textColor, isDarkMode),
              ],
            ),
          ),
        ),
        bottomNavigationBar: Padding(
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
          child: buildGlassContainer(
            isDark: isDarkMode,
            borderRadius: 24,
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
            child: Theme(
              data: Theme.of(context).copyWith(
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
              ),
              child: BottomNavigationBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                type: BottomNavigationBarType.fixed,
                selectedItemColor: const Color(0xFFA78BFA),
                unselectedItemColor: isDarkMode
                    ? Colors.white.withValues(alpha: 0.4)
                    : Colors.black.withValues(alpha: 0.4),
                selectedFontSize: 12,
                unselectedFontSize: 11,
                selectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  height: 1.5,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontWeight: FontWeight.normal,
                  height: 1.5,
                ),
                currentIndex: _currentIndex,
                onTap: (index) {
                  if (index == 1) {
                    _showCreateRoomDialog(context, isDarkMode);
                  } else if (index == 2) {
                    _showJoinRoomDialog(context, isDarkMode);
                  } else {
                    setState(() {
                      _currentIndex = index;
                    });
                  }
                },
                items: [
                  BottomNavigationBarItem(
                    icon: _buildNavIcon(Icons.home_rounded, _currentIndex == 0),
                    label: _t('nav_home'),
                  ),
                  BottomNavigationBarItem(
                    icon: _buildNavIcon(
                      Icons.sports_esports_rounded,
                      _currentIndex == 1,
                    ),
                    label: _t('nav_create_room'),
                  ),
                  BottomNavigationBarItem(
                    icon: _buildNavIcon(
                      Icons.meeting_room_rounded,
                      _currentIndex == 2,
                    ),
                    label: _t('nav_join_room'),
                  ),
                  BottomNavigationBarItem(
                    icon: _buildNavIcon(
                      Icons.people_alt_rounded,
                      _currentIndex == 3,
                    ),
                    label: _t('nav_Friends'),
                  ),
                  BottomNavigationBarItem(
                    icon: _buildNavIcon(
                      Icons.grid_view_rounded,
                      _currentIndex == 4,
                    ),
                    label: _t('nav_all_games'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavIcon(IconData icon, bool isSelected) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: isSelected
            ? const Color(0xFF8B5CF6).withValues(alpha: 0.2)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isSelected
            ? Border.all(
                color: const Color(0xFFA78BFA).withValues(alpha: 0.3),
                width: 1,
              )
            : null,
      ),
      child: Icon(icon),
    );
  }

  Widget _buildHeader(Color textColor, bool isDarkMode) {
    return Row(
      children: [
        // أفتار زجاجي بإطار جرافينت ناعم
        ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              padding: const EdgeInsets.all(2.5),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF8B5CF6).withValues(alpha: 0.8),
                    const Color(0xFFEC4899).withValues(alpha: 0.8),
                  ],
                ),
              ),
              child: CircleAvatar(
                radius: 24,
                backgroundColor: isDarkMode
                    ? const Color(0xFF1E1B2E).withValues(alpha: 0.7)
                    : Colors.white.withValues(alpha: 0.7),
                child: Icon(
                  Icons.person,
                  color: isDarkMode ? Colors.white : Colors.black87,
                  size: 28,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  userName,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(Icons.verified, color: Color(0xFF8B5CF6), size: 16),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(
                  'Level 1',
                  style: TextStyle(
                    color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 8),
                // شريط المستوى بخلفية زجاجية شفافة
                Container(
                  width: 80,
                  height: 6,
                  decoration: BoxDecoration(
                    color: isDarkMode
                        ? Colors.white.withValues(alpha: 0.1)
                        : Colors.black.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: 0.6,
                    child: Container(
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF8B5CF6), Color(0xFFF59E0B)],
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildBanner(BuildContext context, bool isDarkMode) {
    return buildGlassContainer(
      isDark: isDarkMode,
      borderRadius: 24,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('weekly_tournament'),
                  style: const TextStyle(
                    color: Color(0xFFA78BFA),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _t('join_and_win'),
                  style: TextStyle(
                    color: isDarkMode ? Colors.white : Colors.black,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  _t('banner_sub'),
                  style: TextStyle(
                    color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 14),
                // Zircon/Glass Glowing Button
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.4),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(
                        0xFF7C3AED,
                      ).withValues(alpha: 0.85),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.3),
                          width: 1.2,
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () {},
                    child: const Text(
                      'Join Now',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.emoji_events_rounded,
            size: 70,
            color: Color(0xFFA78BFA),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    Color textColor,
    VoidCallback onSeeAll,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        // عنوان القسم
        Text(
          title,
          style: TextStyle(
            color: textColor,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),

        // زر See All العصري
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onSeeAll,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFFA855F7).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: const Color(0xFFA855F7).withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Text(
                    'See All',
                    style: TextStyle(
                      color: Color(0xFFA78BFA),
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: Color(0xFFA78BFA),
                    size: 10,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  // دالة لتغليف أي كارت وتحويله لزجاج (Glassmorphism)
  Widget buildGlassContainer({
    required Widget child,
    required bool isDark,
    double borderRadius = 20,
    EdgeInsetsGeometry? padding,
    EdgeInsetsGeometry? margin,
  }) {
    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: padding ?? const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF161224).withValues(alpha: 0.55)
                  : Colors.white.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.white.withValues(alpha: 0.6),
                width: 1.5,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _buildSquareGameItem(
    String name,
    IconData icon,
    Color color,
    bool isDarkMode,
  ) {
    return Column(
      children: [
        // المربع الزجاجي الخارجي وبداخله الأيقونة
        buildGlassContainer(
          isDark: isDarkMode,
          borderRadius: 20,
          padding: EdgeInsets.zero,
          child: Container(
            width: 70,
            height: 70,
            decoration: BoxDecoration(
              // نغمة لون اللعبة بخلفية شبه شفافة مع إضاءة خفيفة
              color: color.withValues(alpha: 0.18),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Icon(
              icon,
              color: color, // الأيقونة بنفس لون اللعبة الأصلية
              size: 32,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          name,
          style: TextStyle(
            color: isDarkMode ? Colors.white : Colors.black87,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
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
              'Online',
              style: TextStyle(
                color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                fontSize: 10,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFriendAvatar(
    String name,
    bool isOnline,
    Color textColor,
    bool isDarkMode,
    Color borderGradientColor,
  ) {
    return Padding(
      padding: const EdgeInsets.only(right: 14.0),
      child: Column(
        children: [
          Stack(
            children: [
              // إطار زجاجي دائري ناعم
              ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      // لون زجاجي مع إطار بلون الصديق المخصص
                      color: isDarkMode
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.white.withValues(alpha: 0.4),
                      border: Border.all(
                        color: borderGradientColor.withValues(alpha: 0.6),
                        width: 1.5,
                      ),
                    ),
                    child: CircleAvatar(
                      radius: 26,
                      backgroundColor: isDarkMode
                          ? const Color(0xFF1E1B2E).withValues(alpha: 0.6)
                          : Colors.grey[200]!.withValues(alpha: 0.6),
                      child: Icon(
                        Icons.person,
                        color: isDarkMode ? Colors.white : Colors.black87,
                      ),
                    ),
                  ),
                ),
              ),
              if (isOnline)
                Positioned(
                  bottom: 2,
                  right: 2,
                  child: Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: Colors.greenAccent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isDarkMode
                            ? const Color(0xFF0D0B14)
                            : Colors.white,
                        width: 2,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            name,
            style: TextStyle(
              color: textColor,
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentActivity(Color textColor, bool isDarkMode) {
    return buildGlassContainer(
      isDark: isDarkMode,
      borderRadius: 18,
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              color: Colors.blue[600]?.withValues(alpha: 0.85),
              boxShadow: [
                BoxShadow(
                  color: Colors.blue[600]!.withValues(alpha: 0.3),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: const Icon(Icons.directions_car, color: Colors.white),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _t('you_played'),
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _t('time_ago'),
                  style: TextStyle(
                    color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                    fontSize: 11,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7C3AED),
              elevation: 2,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            ),
            onPressed: () {},
            child: Text(
              _t('play_again'),
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  void _showJoinRoomDialog(BuildContext context, bool isDarkMode) {
    TextEditingController codeController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: selectedLanguage == 'العربية'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: AlertDialog(
            backgroundColor: isDarkMode
                ? const Color(0xFF161224).withValues(alpha: 0.85)
                : Colors.white.withValues(alpha: 0.9),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(
                color: Colors.white.withValues(alpha: 0.2),
                width: 1.2,
              ),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.meeting_room,
                    color: isDarkMode
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF7C3AED),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _t('join_room'),
                  style: TextStyle(
                    color: isDarkMode ? Colors.white : Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: TextField(
              controller: codeController,
              style: TextStyle(color: isDarkMode ? Colors.white : Colors.black),
              decoration: InputDecoration(
                hintText: _t('enter_code'),
                hintStyle: const TextStyle(color: Colors.grey),
                filled: true,
                fillColor: isDarkMode
                    ? const Color(0xFF201A33).withValues(alpha: 0.6)
                    : Colors.grey[200]?.withValues(alpha: 0.8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                    color: Colors.white.withValues(alpha: 0.1),
                    width: 1,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: Color(0xFF7C3AED),
                    width: 1.5,
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  _t('cancel'),
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF7C3AED).withValues(alpha: 0.35),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(
                      0xFF7C3AED,
                    ).withValues(alpha: 0.85),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1.2,
                      ),
                    ),
                  ),
                  onPressed: () {
                    String roomCode = codeController.text.trim();
                    if (roomCode.isNotEmpty) {
                      Navigator.pop(dialogContext);

                      SocketService.socket.emit('joinRoom', {
                        'roomCode': roomCode,
                        'playerName': userName,
                      });

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => LobbyScreen(
                            roomCode: roomCode,
                            isHost: false,
                            initialPlayers: const [],
                            currentLanguage: selectedLanguage,
                          ),
                        ),
                      );
                    }
                  },
                  child: Text(
                    _t('join'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showCreateRoomDialog(BuildContext context, bool isDarkMode) {
    String selectedGame = 'Quiz Game';
    int maxPlayers = 4;
    bool allowChat = true;
    bool allowMic = false;
    bool isPublic = true;

    String tGame(String game) {
      if (game == 'Quiz Game') return _t('quiz_game');
      if (game == 'Word Mystery') return _t('word_mystery');
      if (game == 'Mafia Game') return _t('mafia_game');
      return game;
    }

    showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: selectedLanguage == 'العربية'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: StatefulBuilder(
            builder: (context, setState) {
              return AlertDialog(
                backgroundColor: isDarkMode
                    ? const Color(0xFF161224).withValues(alpha: 0.88)
                    : Colors.white.withValues(alpha: 0.92),
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.2),
                    width: 1.2,
                  ),
                ),
                title: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.settings_rounded,
                        color: isDarkMode
                            ? const Color(0xFFA78BFA)
                            : const Color(0xFF7C3AED),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _t('room_settings'),
                      style: TextStyle(
                        color: isDarkMode ? Colors.white : Colors.black,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DropdownButtonFormField<String>(
                        dropdownColor: isDarkMode
                            ? const Color(0xFF201A33)
                            : Colors.white,
                        initialValue: selectedGame,
                        style: TextStyle(
                          color: isDarkMode ? Colors.white : Colors.black,
                        ),
                        decoration: InputDecoration(
                          labelText: _t('game_label'),
                          labelStyle: const TextStyle(color: Colors.grey),
                          filled: true,
                          fillColor: isDarkMode
                              ? const Color(0xFF201A33).withValues(alpha: 0.6)
                              : Colors.grey[100],
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.1),
                              width: 1,
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: const BorderSide(
                              color: Color(0xFF7C3AED),
                              width: 1.5,
                            ),
                          ),
                        ),
                        items: ['Quiz Game', 'Word Mystery', 'Mafia Game']
                            .map(
                              (game) => DropdownMenuItem(
                                value: game,
                                child: Text(tGame(game)),
                              ),
                            )
                            .toList(),
                        onChanged: (val) => setState(() => selectedGame = val!),
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: isDarkMode
                              ? const Color(0xFF201A33).withValues(alpha: 0.4)
                              : Colors.grey[100],
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.08),
                            width: 1,
                          ),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _t('max_players'),
                              style: TextStyle(
                                color: isDarkMode ? Colors.white : Colors.black,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            DropdownButton<int>(
                              dropdownColor: isDarkMode
                                  ? const Color(0xFF201A33)
                                  : Colors.white,
                              value: maxPlayers,
                              underline: const SizedBox(),
                              style: TextStyle(
                                color: isDarkMode ? Colors.white : Colors.black,
                                fontWeight: FontWeight.bold,
                              ),
                              items: [2, 4, 6, 8, 10]
                                  .map(
                                    // ignore: avoid_types_as_parameter_names
                                    (num) => DropdownMenuItem(
                                      value: num,
                                      child: Text('$num'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) =>
                                  setState(() => maxPlayers = val!),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        // ignore: deprecated_member_use
                        activeColor: const Color(0xFF7C3AED),
                        activeThumbColor: Colors.white,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _t('allow_chat'),
                          style: TextStyle(
                            color: isDarkMode ? Colors.white : Colors.black,
                            fontSize: 14,
                          ),
                        ),
                        value: allowChat,
                        onChanged: (val) => setState(() => allowChat = val),
                      ),
                      SwitchListTile(
                        // ignore: deprecated_member_use
                        activeColor: const Color(0xFF7C3AED),
                        activeThumbColor: Colors.white,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _t('allow_mic'),
                          style: TextStyle(
                            color: isDarkMode ? Colors.white : Colors.black,
                            fontSize: 14,
                          ),
                        ),
                        value: allowMic,
                        onChanged: (val) => setState(() => allowMic = val),
                      ),
                      SwitchListTile(
                        // ignore: deprecated_member_use
                        activeColor: const Color(0xFF7C3AED),
                        activeThumbColor: Colors.white,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          _t('public_room'),
                          style: TextStyle(
                            color: isDarkMode ? Colors.white : Colors.black,
                            fontSize: 14,
                          ),
                        ),
                        value: isPublic,
                        onChanged: (val) => setState(() => isPublic = val),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text(
                      _t('cancel'),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(
                            0xFF7C3AED,
                          ).withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(
                          0xFF7C3AED,
                        ).withValues(alpha: 0.85),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.25),
                            width: 1.2,
                          ),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(dialogContext);

                        SocketService.socket.emit('createRoom', {
                          'playerName': userName,
                          'gameType': selectedGame,
                          'maxPlayers': maxPlayers,
                          'allowChat': allowChat,
                          'allowMic': allowMic,
                          'isPublic': isPublic,
                        });

                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => LobbyScreen(
                              roomCode: "----",
                              isHost: true,
                              initialPlayers: const [],
                              currentLanguage: selectedLanguage,
                            ),
                          ),
                        );
                      },
                      child: Text(
                        _t('create'),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  // --- نافذة الإعدادات المعافاة والمحدثة تماماً ---

  void _showSettingsDialog(BuildContext context, bool isDarkMode) {
    double tempMusicVolume = SoundManager.musicVolume;
    bool tempSoundEnabled = soundEnabled;

    showDialog(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            bool currentIsDark =
                widget.currentThemeMode == ThemeMode.dark ||
                (widget.currentThemeMode == ThemeMode.system &&
                    MediaQuery.of(context).platformBrightness ==
                        Brightness.dark);

            return Directionality(
              textDirection: selectedLanguage == 'العربية'
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Dialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(28),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                    child: Container(
                      width: 380,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: currentIsDark
                            ? const Color(0xFF161224).withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(
                          color: currentIsDark
                              ? Colors.white.withValues(alpha: 0.15)
                              : Colors.white.withValues(alpha: 0.4),
                          width: 1.5,
                        ),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // --- Header: العنوان وزر الإغلاق ---
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.settings_rounded,
                                    color: Color(0xFFA855F7),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    _t('settings'),
                                    style: TextStyle(
                                      color: currentIsDark
                                          ? Colors.white
                                          : Colors.black,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                ],
                              ),
                              IconButton(
                                onPressed: () => Navigator.pop(dialogContext),
                                icon: Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: currentIsDark
                                        ? Colors.white.withValues(alpha: 0.1)
                                        : Colors.black.withValues(alpha: 0.05),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: currentIsDark
                                        ? Colors.white70
                                        : Colors.black54,
                                    size: 18,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 15),

                          Flexible(
                            child: SingleChildScrollView(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // --- 1. كارت الحساب مع الـ ID وزر النسخ ---
                                  Container(
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: currentIsDark
                                          ? Colors.white.withValues(alpha: 0.06)
                                          : Colors.black.withValues(
                                              alpha: 0.04,
                                            ),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.1,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: const Color(
                                            0xFF3B1E54,
                                          ).withValues(alpha: 0.8),
                                          child: Icon(
                                            isLoggedIn
                                                ? Icons.how_to_reg
                                                : Icons.person_outline,
                                            color: const Color(0xFFA855F7),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                isLoggedIn
                                                    ? '${_t('welcome')}$userName'
                                                    : _t('not_logged_in'),
                                                style: TextStyle(
                                                  color: currentIsDark
                                                      ? Colors.white
                                                      : Colors.black,
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  ValueListenableBuilder<
                                                    String
                                                  >(
                                                    valueListenable:
                                                        SocketService
                                                            .myPlayerIdNotifier,
                                                    builder: (context, id, _) =>
                                                        Text(
                                                          id.isNotEmpty
                                                              ? 'ID: $id'
                                                              : 'ID: -',
                                                          style: TextStyle(
                                                            color: currentIsDark
                                                                ? Colors.white70
                                                                : Colors
                                                                      .black54,
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                          ),
                                                        ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  InkWell(
                                                    onTap: () {
                                                      Clipboard.setData(
                                                        ClipboardData(
                                                          text: SocketService
                                                              .myPlayerId,
                                                        ),
                                                      );
                                                      ScaffoldMessenger.of(
                                                        context,
                                                      ).showSnackBar(
                                                        const SnackBar(
                                                          content: Text(
                                                            "تم نسخ الـ ID بنجاح!",
                                                          ),
                                                          duration: Duration(
                                                            seconds: 1,
                                                          ),
                                                        ),
                                                      );
                                                    },
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          4,
                                                        ),
                                                    child: const Padding(
                                                      padding: EdgeInsets.all(
                                                        2.0,
                                                      ),
                                                      child: Icon(
                                                        Icons.copy_rounded,
                                                        size: 13,
                                                        color: Color(
                                                          0xFFA855F7,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        ElevatedButton(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: isLoggedIn
                                                ? Colors.redAccent.withValues(
                                                    alpha: 0.8,
                                                  )
                                                : const Color(0xFF7C3AED),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
                                              vertical: 6,
                                            ),
                                          ),
                                          onPressed: () {
                                            setDialogState(() {
                                              isLoggedIn = !isLoggedIn;
                                              userName = isLoggedIn
                                                  ? "MEGA"
                                                  : "Guest";
                                            });
                                            setState(() {});
                                          },
                                          child: Text(
                                            isLoggedIn
                                                ? _t('logout')
                                                : _t('login'),
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 12,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  const SizedBox(height: 15),

                                  // --- 2. اختيار اللغة ---
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.language_rounded,
                                            color: Color(0xFFA855F7),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _t('language'),
                                            style: TextStyle(
                                              color: currentIsDark
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: BoxDecoration(
                                          color: currentIsDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.08,
                                                )
                                              : Colors.black.withValues(
                                                  alpha: 0.05,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                        ),
                                        child: Row(
                                          children: ['العربية', 'English'].map((
                                            lang,
                                          ) {
                                            bool isSelected =
                                                selectedLanguage == lang;
                                            return GestureDetector(
                                              onTap: () {
                                                setDialogState(() {
                                                  selectedLanguage = lang;
                                                });
                                                setState(() {});
                                              },
                                              child: AnimatedContainer(
                                                duration: const Duration(
                                                  milliseconds: 200,
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 6,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: isSelected
                                                      ? const Color(0xFFA855F7)
                                                      : Colors.transparent,
                                                  borderRadius:
                                                      BorderRadius.circular(9),
                                                ),
                                                child: Text(
                                                  lang,
                                                  style: TextStyle(
                                                    color: isSelected
                                                        ? Colors.white
                                                        : (currentIsDark
                                                              ? Colors.white60
                                                              : Colors.black54),
                                                    fontWeight: isSelected
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                    fontSize: 12,
                                                  ),
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                        ),
                                      ),
                                    ],
                                  ),

                                  Divider(
                                    height: 24,
                                    color: currentIsDark
                                        ? Colors.white12
                                        : Colors.black12,
                                  ),

                                  // --- 3. الوضع المظلم / الفاتح ---
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            widget.currentThemeMode ==
                                                    ThemeMode.system
                                                ? Icons.brightness_auto_rounded
                                                : (currentIsDark
                                                      ? Icons.dark_mode_rounded
                                                      : Icons
                                                            .light_mode_rounded),
                                            color: const Color(0xFFA855F7),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _t('theme_mode'),
                                            style: TextStyle(
                                              color: currentIsDark
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: currentIsDark
                                              ? Colors.white.withValues(
                                                  alpha: 0.08,
                                                )
                                              : Colors.black.withValues(
                                                  alpha: 0.05,
                                                ),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Row(
                                          children:
                                              [
                                                ThemeMode.system,
                                                ThemeMode.dark,
                                                ThemeMode.light,
                                              ].map((mode) {
                                                bool isSelected =
                                                    widget.currentThemeMode ==
                                                    mode;
                                                String label =
                                                    mode == ThemeMode.system
                                                    ? _t('theme_system')
                                                    : (mode == ThemeMode.dark
                                                          ? _t('theme_dark')
                                                          : _t('theme_light'));

                                                return Expanded(
                                                  child: GestureDetector(
                                                    onTap: () {
                                                      try {
                                                        (widget as dynamic)
                                                            .onThemeModeChanged(
                                                              mode,
                                                            );
                                                      } catch (_) {
                                                        try {
                                                          (widget as dynamic)
                                                              .onThemeChanged(
                                                                mode,
                                                              );
                                                        } catch (_) {}
                                                      }
                                                      setDialogState(() {});
                                                    },
                                                    child: AnimatedContainer(
                                                      duration: const Duration(
                                                        milliseconds: 200,
                                                      ),
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            vertical: 8,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: isSelected
                                                            ? const Color(
                                                                0xFFA855F7,
                                                              )
                                                            : Colors
                                                                  .transparent,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              10,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        label,
                                                        textAlign:
                                                            TextAlign.center,
                                                        style: TextStyle(
                                                          color: isSelected
                                                              ? Colors.white
                                                              : (currentIsDark
                                                                    ? Colors
                                                                          .white60
                                                                    : Colors
                                                                          .black54),
                                                          fontWeight: isSelected
                                                              ? FontWeight.bold
                                                              : FontWeight
                                                                    .normal,
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                );
                                              }).toList(),
                                        ),
                                      ),
                                    ],
                                  ),

                                  Divider(
                                    height: 24,
                                    color: currentIsDark
                                        ? Colors.white12
                                        : Colors.black12,
                                  ),

                                  // --- 4. التحكم في الموسيقى ---
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.music_note_rounded,
                                            color: Color(0xFFA855F7),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _t('music'),
                                            style: TextStyle(
                                              color: currentIsDark
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(
                                                0xFFA855F7,
                                              ).withValues(alpha: 0.2),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              "${(tempMusicVolume * 100).round()}%",
                                              style: const TextStyle(
                                                color: Color(0xFFA855F7),
                                                fontSize: 11,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      IconButton(
                                        onPressed: () async {
                                          await SoundManager.toggleMute();
                                          if (!dialogContext.mounted) return;
                                          setDialogState(() {
                                            tempMusicVolume =
                                                SoundManager.musicVolume;
                                          });
                                        },
                                        icon: Icon(
                                          tempMusicVolume > 0
                                              ? Icons.volume_up_rounded
                                              : Icons.volume_off_rounded,
                                          color: const Color(0xFFA855F7),
                                        ),
                                      ),
                                    ],
                                  ),
                                  SliderTheme(
                                    data: SliderThemeData(
                                      activeTrackColor: const Color(0xFF8B5CF6),
                                      inactiveTrackColor: currentIsDark
                                          ? Colors.white12
                                          : Colors.black12,
                                      thumbColor: const Color(0xFFA855F7),
                                      overlayColor: const Color(
                                        0xFFA855F7,
                                      ).withValues(alpha: 0.2),
                                      trackHeight: 4,
                                    ),
                                    child: Slider(
                                      value: tempMusicVolume,
                                      min: 0.0,
                                      max: 1.0,
                                      onChanged: (val) {
                                        setDialogState(() {
                                          tempMusicVolume = val;
                                          SoundManager.setMusicVolume(val);
                                        });
                                      },
                                    ),
                                  ),

                                  const SizedBox(height: 10),

                                  // --- 5. التحكم في المؤثرات الصوتية (SFX) ---
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.graphic_eq_rounded,
                                            color: Color(0xFFA855F7),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            _t('sound_effects'),
                                            style: TextStyle(
                                              color: currentIsDark
                                                  ? Colors.white
                                                  : Colors.black,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Switch(
                                        value: tempSoundEnabled,
                                        activeTrackColor: const Color(
                                          0xFFA855F7,
                                        ),
                                        onChanged: (val) {
                                          setDialogState(() {
                                            tempSoundEnabled = val;
                                            soundEnabled = val;
                                          });
                                        },
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  MainAxisSize mySizeFits(BuildContext context) => MainAxisSize.min;
}
