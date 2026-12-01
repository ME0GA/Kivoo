import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'lobby_screen.dart';
import 'tile_match/tile_match_lobby_screen.dart';
import 'game_icon_data.dart';
import 'socket_service.dart';
import 'sound_manager.dart';

import 'dart:ui';

import 'splash_screen.dart';

import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import 'login_register_screen.dart';
import 'firebase_auth_service.dart';
import 'firebase_database_service.dart';
import 'localization.dart';
import 'player_actions.dart';
import 'player_stats.dart';
import 'room_memory.dart';
import 'weplay.dart';
import 'app_theme.dart';
import 'voice_room_setup_screen.dart';
import 'voice_room_screen.dart';
import 'friend_chat_screen.dart';
import 'game_invite_service.dart';
import 'app_links.dart';
import 'chat_service.dart';
import 'account_deletion.dart';
import 'games_hub_screen.dart';
import 'messages_screen.dart';
import 'notification_service.dart';
import 'notifications_screen.dart';
import 'profile_screen.dart';
import 'push_service.dart';
import 'app_banner.dart';
import 'profile_photo.dart';

/// Lets the home screen know when a screen pushed on top of it closes, so the
/// background music can come back.
final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A shared invite link (?join=CODE) must survive the splash and a
  // possible login detour, so capture it before anything else runs.
  AppLinks.captureLaunchJoinCode();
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
  await SoundManager.init();
  runApp(const MyApp());

  Future.delayed(const Duration(milliseconds: 500), () async {
    try {
      SocketService.connectToServer();
    } catch (e) {
      if (kDebugMode) print("Error in background init: $e");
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
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  ThemeMode _themeMode = ThemeMode.dark;
  _AppPage _currentPage = _AppPage.splash;
  String _currentUserName = 'Guest';
  late String _currentLanguage = AppLocalizations.detectDeviceLanguage();

  @override
  void initState() {
    super.initState();
    _restorePersistedSession();
    _restorePersistedLanguage();
  }

  Future<void> _restorePersistedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('kivoo_language');
      if (saved == null || saved.isEmpty) return;
      final migrated = saved == 'العربية' ? 'العربية (مصر)' : saved;
      if (!mounted) return;
      setState(() {
        _currentLanguage = migrated;
      });
    } catch (_) {}
  }

  Future<String> _resolveStoredUsername(String uid) async {
    final storedUsername = await FirebaseDatabaseService.getUsernameForUid(uid);
    return FirebaseDatabaseService.isValidUsername(storedUsername)
        ? storedUsername
        : 'Guest';
  }

  Future<void> _restorePersistedSession() async {
    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null) {
      return;
    }

    SocketService.myFirebaseUid = currentUser.uid;
    String restoredName = 'Guest';
    try {
      restoredName = await _resolveStoredUsername(currentUser.uid);
    } catch (_) {
      restoredName = 'Guest';
    }

    if (!mounted) return;
    // Only preload the session here. The splash owns the move to home/login;
    // switching pages this early disposed the splash mid-intro, which cut the
    // intro music and skipped the background music start.
    setState(() {
      _currentUserName = restoredName;
    });
  }

  /// Cancels a pending 14 day deletion when the player signs in again and
  /// tells them in the app.
  Future<void> _cancelPendingDeletion(String uid) async {
    if (AccountDeletion.openedFromDeleteLink) return;
    final cancelled = await AccountDeletion.cancelIfPending(uid);
    if (!cancelled || !mounted) return;
    AccountDeletion.cancelledNotice.value = true;
  }

  Future<void> _logout() async {
    try {
      await FirebaseAuthService.signOut();
    } catch (_) {}

    SocketService.myFirebaseUid = '';
    SocketService.myPlayerId = '';
    SocketService.myPlayerIdNotifier.value = '';
    unawaited(SocketService.refreshIdentity());

    if (!mounted) return;
    setState(() {
      _currentUserName = 'Guest';
      _currentPage = _AppPage.login;
    });
  }

  void _updateThemeMode(ThemeMode newMode) {
    setState(() {
      _themeMode = newMode;
    });
  }

  void _setLanguage(String language) {
    setState(() {
      _currentLanguage = language;
    });
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.setString('kivoo_language', language);
        })
        .catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Kivoo',
      theme: KivooTheme.light,
      darkTheme: KivooTheme.dark,
      navigatorKey: _navigatorKey,
      themeMode: _themeMode,
      navigatorObservers: [routeObserver],
      builder: (context, child) {
        return Listener(
          behavior: HitTestBehavior.translucent,
          // Browsers only allow audio after a user gesture; retry the background
          // music on the first tap if it could not start on its own.
          onPointerDown: (_) => SoundManager.retryBgmAfterGesture(),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: switch (_currentPage) {
        _AppPage.splash => SplashScreen(
          onComplete: () async {
            final currentUser = FirebaseAuth.instance.currentUser;
            if (currentUser != null) {
              final resolvedUsername = await _resolveStoredUsername(
                currentUser.uid,
              );
              if (!mounted) return;
              setState(() {
                SocketService.myFirebaseUid = currentUser.uid;
                _currentUserName = resolvedUsername;
                _currentPage = _AppPage.home;
              });
              _cancelPendingDeletion(currentUser.uid);
            } else if (mounted) {
              setState(() {
                _currentPage = _AppPage.login;
              });
            }
            SoundManager.playBGM('bg_music.mp3');
          },
        ),
        _AppPage.login => LoginRegisterScreen(
          onLogin: (data) async {
            if (kDebugMode) print('onLogin callback data: $data');
            final rawUserName = (data['name'] ?? '').toString();
            final uid = data['uid'] ?? '';
            final reserveUsername = data['reserveUsername'] as bool? ?? false;
            final needsUsername = data['needsUsername'] as bool? ?? false;
            if (kDebugMode)
              print(
                'Login callback uid: $uid, userName: $rawUserName, needsUsername: $needsUsername',
              );
            if (uid.isEmpty) {
              if (mounted) {
                final l10n = AppLocalizations(_currentLanguage);
                AppBanner.show(
                  context,
                  l10n.translate('login_failed_retry'),
                  type: AppBannerType.error,
                );
              }
              return;
            }
            SocketService.myFirebaseUid = uid;
            unawaited(SocketService.refreshIdentity());

            try {
              var userName = rawUserName.trim();
              if (!FirebaseDatabaseService.isValidUsername(userName)) {
                userName = await FirebaseDatabaseService.getUsernameForUid(uid);
              }

              final shouldSaveUsername =
                  reserveUsername ||
                  (userName.trim().isNotEmpty &&
                      FirebaseDatabaseService.isValidUsername(userName));
              if (shouldSaveUsername) {
                await FirebaseDatabaseService.saveUserProfile(
                  userName,
                  uid: uid,
                  reserveUsername: reserveUsername,
                );
              }

              final existingId =
                  await FirebaseDatabaseService.getPlayerIdForUid(uid);
              if (FirebaseDatabaseService.isValidPlayerId(existingId) &&
                  FirebaseDatabaseService.isModernPlayerId(existingId)) {
                SocketService.myPlayerId = existingId;
                SocketService.myPlayerIdNotifier.value = existingId;
              } else {
                final generatedId =
                    await FirebaseDatabaseService.ensureStablePlayerIdForUid(
                      uid,
                      fallbackPlayerId: existingId,
                    );
                SocketService.myPlayerId = generatedId;
                SocketService.myPlayerIdNotifier.value = generatedId;
              }

              await SocketService.syncPlayerIdToFirebase();
            } catch (e) {
              if (!mounted) return;
              AppBanner.show(
                context,
                _currentLanguage == 'English'
                    ? 'Saving the profile failed: $e'
                    : 'حفظ الملف الشخصي فشل: $e',
                type: AppBannerType.error,
              );
              return;
            }
            final resolvedUserName =
                FirebaseDatabaseService.isValidUsername(rawUserName)
                ? rawUserName.trim()
                : await _resolveStoredUsername(uid);
            setState(() {
              _currentUserName = resolvedUserName;
              _currentPage = _AppPage.home;
            });
            _cancelPendingDeletion(uid);
          },
          language: _currentLanguage,
          onLanguageChanged: _setLanguage,
        ),
        _AppPage.home => HomeScreen.name(
          currentThemeMode: _themeMode,
          onThemeChanged: _updateThemeMode,
          userName: _currentUserName,
          currentLanguage: _currentLanguage,
          onLanguageChanged: _setLanguage,
          firebaseUid: SocketService.myFirebaseUid,
          onLogout: _logout,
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
  final ValueChanged<String> onLanguageChanged;
  final String firebaseUid;
  final Future<void> Function() onLogout;

  const HomeScreen.name({
    super.key,
    required this.currentThemeMode,
    required this.onThemeChanged,
    required this.userName,
    required this.currentLanguage,
    required this.onLanguageChanged,
    required this.firebaseUid,
    required this.onLogout,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin, RouteAware {
  int _currentIndex = 0;

  late String userName;
  bool isLoggedIn = false;
  late String selectedLanguage;
  final TextEditingController _friendIdController = TextEditingController();
  final TextEditingController _joinGameCodeController =
      TextEditingController();
  final List<Map<String, dynamic>> _friends = [];

  /// Today's first unfinished task, shown on the home challenge card. Filled
  /// from the player's own doc by [_loadDailyProgress].
  String _dailyTaskLabel = '';
  String _dailyProgressLabel = '';
  String _dailyRewardLabel = '';
  double _dailyProgress = 0;

  /// Level shown in the header chip. Read from the same season XP the profile
  /// screen uses, so the two never disagree.
  int _xp = 0;
  final List<Map<String, dynamic>> _friendRequests = [];
  bool _isAddingFriend = false;
  StreamSubscription<List<Map<String, dynamic>>>? _inviteSub;
  StreamSubscription<List<Map<String, dynamic>>>? _notifSub;
  int _unreadNotifications = 0;
  bool _invitesPrimed = false;
  String _joiningRoom = '';

  late final AnimationController _controller;
  Animation<double> _glowAnimation = const AlwaysStoppedAnimation<double>(2.0);

  @override
  void initState() {
    super.initState();

    SoundManager.resumeMusic();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handleDeleteLink();
      _onDeletionCancelled();
    });
    AccountDeletion.cancelledNotice.addListener(_onDeletionCancelled);

    userName = widget.userName;
    selectedLanguage = widget.currentLanguage;
    isLoggedIn = widget.firebaseUid.isNotEmpty;

    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 2.0, end: 10.0).animate(_controller);
    _ensureValidPlayerId();
    _loadFriendsAndRequests();
    _listenFriends();
    FirebaseDatabaseService.blockedNotifier.addListener(_onBlockedChanged);
    _listenGameInvites();
    _listenNotifications();
    _loadXp();
    PushService.start(widget.firebaseUid);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _handleJoinLink();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Give the socket a moment to connect before walking back into the room,
      // and wait for the signed-in uid: an empty uid used to end the attempt
      // for good, so a reload never took the player back to their room.
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!mounted || widget.firebaseUid.isNotEmpty) break;
      }
      if (mounted) _autoRejoinLastRoom();
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.firebaseUid.isNotEmpty &&
          (widget.userName == 'Guest' ||
              !FirebaseDatabaseService.isValidUsername(widget.userName))) {
        _showUsernameSetupDialog();
      }
    });
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.firebaseUid != widget.firebaseUid) {
      setState(() {
        isLoggedIn = widget.firebaseUid.isNotEmpty;
      });
      if (widget.firebaseUid.isNotEmpty) {
        _autoRejoinLastRoom();
        _loadXp();
      }
    }
    if (oldWidget.userName != widget.userName) {
      setState(() {
        userName = widget.userName;
      });
    }
    if (oldWidget.currentLanguage != widget.currentLanguage) {
      setState(() {
        selectedLanguage = widget.currentLanguage;
      });
      _loadDailyProgress();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.subscribe(this, route);
    }
  }

  @override
  void didPopNext() {
    // Back on the home screen: bring the music back after a game, the game
    // lobby or a voice room closed, and refresh what may have changed while
    // we were away (a block, a new friend, today's task progress).
    SoundManager.resumeMusic();
    _loadFriendsAndRequests();
    _loadDailyProgress();
    _loadXp();
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _friendsSub?.cancel();
    AccountDeletion.cancelledNotice.removeListener(_onDeletionCancelled);
    FirebaseDatabaseService.blockedNotifier.removeListener(_onBlockedChanged);
    _inviteSub?.cancel();
    _notifSub?.cancel();
    _friendIdController.dispose();
    _joinGameCodeController.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _ensureValidPlayerId() async {
    if (widget.firebaseUid.isEmpty) return;

    final storedId = await FirebaseDatabaseService.getPlayerIdForUid(
      widget.firebaseUid,
    );

    if (FirebaseDatabaseService.isValidPlayerId(storedId)) {
      SocketService.myPlayerId = storedId;
      SocketService.myPlayerIdNotifier.value = storedId;
      await SocketService.syncPlayerIdToFirebase();
      return;
    }

    final generatedId =
        await FirebaseDatabaseService.ensureStablePlayerIdForUid(
          widget.firebaseUid,
          fallbackPlayerId: SocketService.myPlayerId,
        );

    if (!mounted) return;

    SocketService.myPlayerId = generatedId;
    SocketService.myPlayerIdNotifier.value = generatedId;
    await SocketService.syncPlayerIdToFirebase();
  }

  /// Reads today's tasks and puts the first unfinished one on the home card,
  /// so the card matches what the rewards screen shows.
  /// Reads the player's season XP so the header level chip matches the level
  /// the profile screen shows (level = 1 + xp ~/ 100, bar = xp % 100).
  Future<void> _loadXp() async {
    final uid = widget.firebaseUid;
    if (uid.isEmpty) return;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final season = doc.data()?['season'];
      final xp = season is Map && season['xp'] is num
          ? (season['xp'] as num).toInt()
          : 0;
      if (!mounted || xp == _xp) return;
      setState(() => _xp = xp);
    } catch (_) {
      // Keep the last known level when the read fails.
    }
  }

  Future<void> _loadDailyProgress() async {
    if (widget.firebaseUid.isEmpty) return;
    final isArabic = selectedLanguage != 'English';
    final state = await WePlayService.load(widget.firebaseUid);
    if (!mounted) return;
    final daily =
        (state['daily'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    int asInt(dynamic value) => value is num ? value.toInt() : 0;
    final claimed = (daily['claimed_tasks'] as List? ?? const [])
        .map((e) => e.toString())
        .toSet();
    DailyTask? current;
    for (final task in kDailyTasks) {
      if (claimed.contains(task.id)) continue;
      if (asInt(daily[task.counter]) < task.target) {
        current = task;
        break;
      }
    }
    if (current == null) {
      setState(() {
        _dailyTaskLabel = _tr(
          'خلصت مهام النهاردة',
          'خلصت مهام اليوم',
          'All tasks done',
        );
        _dailyProgressLabel = _tr('١٠٠٪', '١٠٠٪', '100%');
        _dailyRewardLabel = _tr(
          'بكرة مهام جديدة',
          'باجر مهام جديدة',
          'New tasks tomorrow',
        );
        _dailyProgress = 1;
      });
      return;
    }
    final task = current;
    final progress = asInt(daily[task.counter]);
    setState(() {
      _dailyTaskLabel = isArabic ? task.ar : task.en;
      _dailyProgressLabel = '$progress ${_tr('من', 'من', 'of')} ${task.target}';
      _dailyRewardLabel = '🪙 ${task.coins}';
      _dailyProgress = (progress / task.target).clamp(0.0, 1.0).toDouble();
    });
  }

  Future<void> _loadFriendsAndRequests() async {
    if (widget.firebaseUid.isEmpty) return;

    // Blocked players never show up in the friends list or in requests.
    await FirebaseDatabaseService.refreshBlocked(widget.firebaseUid);
    unawaited(_loadDailyProgress());

    final results = await Future.wait([
      FirebaseDatabaseService.getFriends(widget.firebaseUid),
      FirebaseDatabaseService.getIncomingFriendRequests(widget.firebaseUid),
    ]);
    if (!mounted) return;

    setState(() {
      _friends.clear();
      _friends.addAll(
        (results[0] as List<Map<String, dynamic>>).where(
          (f) => !FirebaseDatabaseService.isBlocked(
            (f['uid'] ?? f['id'] ?? '').toString(),
          ),
        ),
      );
      _friendRequests.clear();
      _friendRequests.addAll(
        (results[1] as List<Map<String, dynamic>>).where(
          (r) => !FirebaseDatabaseService.isBlocked(
            (r['uid'] ?? r['from_uid'] ?? r['id'] ?? '').toString(),
          ),
        ),
      );
    });
  }

  Future<void> _saveUsernameForCurrentUser(String enteredUsername) async {
    final cleanedName = FirebaseDatabaseService.normalizeUsername(
      enteredUsername,
    );
    if (!FirebaseDatabaseService.isValidUsername(cleanedName)) {
      _showSnackBar(
        _tr(
          'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز',
          'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز',
          'Username may only contain English letters, numbers and _, with no spaces or symbols',
        ),
      );
      return;
    }

    final taken = await FirebaseDatabaseService.isUsernameTaken(cleanedName);
    if (taken) {
      _showSnackBar(
        _tr(
          'الاسم ده متاخد، اختار اسم تاني',
          'الاسم هذا محجوز، اختر اسم ثاني',
          'This username is already taken, choose another one',
        ),
      );
      return;
    }

    await FirebaseDatabaseService.saveUserProfile(
      cleanedName,
      uid: widget.firebaseUid,
      reserveUsername: true,
    );

    if (!mounted) return;
    setState(() {
      userName = cleanedName;
    });
    _showSnackBar(
      _tr('اسم المستخدم اتحفظ', 'تم حفظ اسم المستخدم', 'Username saved'),
    );
  }

  void _showUsernameSetupDialog() {
    if (!mounted || widget.firebaseUid.isEmpty) return;

    final controller = TextEditingController();
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            _tr('اختر اسم المستخدم', 'اختر اسم المستخدم', 'Choose a username'),
          ),
          content: TextField(
            controller: controller,
            maxLength: 20,
            inputFormatters: [
              FilteringTextInputFormatter.allow(
                FirebaseDatabaseService.usernameCharPattern,
              ),
            ],
            textCapitalization: TextCapitalization.none,
            autocorrect: false,
            decoration: InputDecoration(
              hintText: _tr(
                'اكتب اسم المستخدم (حروف إنجليزية وأرقام و _ فقط)',
                'اكتب اسم المستخدم (حروف إنجليزية وأرقام و _ بس)',
                'Type a username (English letters, numbers and _ only)',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  _showSnackBar(
                    _tr(
                      'اكتب اسم المستخدم الأول',
                      'اكتب اسم المستخدم أول',
                      'Please enter a username',
                    ),
                  );
                  return;
                }
                // The save can throw (network or Firestore) and this dialog is
                // barrierDismissible: false, so a failed save left the route up
                // and its barrier swallowed every tap on the screen behind it.
                // Always pop: the name can be set again from the profile.
                try {
                  await _saveUsernameForCurrentUser(value);
                } catch (_) {
                  // Dismissal below must still run.
                }
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              child: Text(_tr('حفظ', 'حفظ', 'Save')),
            ),
          ],
        );
      },
    );
  }

  Future<void> _addFriend() async {
    final rawId = _friendIdController.text.trim();
    if (!FirebaseDatabaseService.isModernPlayerId(rawId)) {
      _showSnackBar(
        _tr(
          'اكتب ID صحيح من 12 رقم بيبدأ بـ 50',
          'اكتب ID صحيح من 12 رقم يبدأ بـ 50',
          'Enter a valid 12-digit ID starting with 50',
        ),
      );
      return;
    }

    if (SocketService.myPlayerId.trim() == rawId) {
      _showSnackBar(
        _tr(
          'مينفعش تضيف نفسك كصديق',
          'ما تقدر تضيف نفسك كصديق',
          'You cannot add yourself as a friend',
        ),
      );
      return;
    }

    final friendUid = await FirebaseDatabaseService.findUidByPlayerId(rawId);
    if (friendUid == null) {
      _showSnackBar(
        _tr(
          'الـ ID ده مش موجود',
          'الـ ID هذا مو موجود',
          'This ID does not exist',
        ),
      );
      return;
    }

    if (friendUid == widget.firebaseUid) {
      _showSnackBar(
        _tr('مينفعش تضيف نفسك', 'ما تقدر تضيف نفسك', 'You cannot add yourself'),
      );
      return;
    }

    final friendDoc = await FirebaseFirestore.instance
        .collection('users')
        .doc(friendUid)
        .get();

    if (!friendDoc.exists) {
      _showSnackBar(
        _tr(
          'ملف اللاعب ده مش موجود',
          'ملف اللاعب مو موجود',
          'Player profile not found',
        ),
      );
      return;
    }

    setState(() => _isAddingFriend = true);
    try {
      await FirebaseDatabaseService.sendFriendRequest(
        widget.firebaseUid,
        friendUid: friendUid,
        senderPlayerId: SocketService.myPlayerId,
        senderName: userName,
      );
      _friendIdController.clear();
      _showSnackBar(
        _tr('طلب الصداقة اتبعت', 'انرسل طلب الصداقة', 'Friend request sent'),
      );
      await NotificationService.send(
        toUid: friendUid,
        kind: 'friend_request',
        title: userName,
        body: 'طلب صداقة جديد',
        fromUid: widget.firebaseUid,
        fromName: userName,
      );
    } catch (e) {
      _showSnackBar(
        _tr(
          'فشل إضافة الصديق: $e',
          'فشل إضافة الصديق: $e',
          'Failed to add friend: $e',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isAddingFriend = false);
      }
    }
  }

  Future<void> _acceptFriendRequest(String requesterUid) async {
    try {
      await FirebaseDatabaseService.acceptFriendRequest(
        currentUid: widget.firebaseUid,
        requesterUid: requesterUid,
      );
      await NotificationService.send(
        toUid: requesterUid,
        kind: 'friend_accept',
        title: userName,
        body: 'قبل طلب الصداقة',
        fromUid: widget.firebaseUid,
        fromName: userName,
      );
      await _loadFriendsAndRequests();
      _showSnackBar(_tr('الصديق اتضاف', 'انضاف الصديق', 'Friend added'));
    } catch (e) {
      _showSnackBar(
        _tr(
          'فشل قبول الطلب: $e',
          'فشل قبول الطلب: $e',
          'Failed to accept the request: $e',
        ),
      );
    }
  }

  Future<void> _rejectFriendRequest(String requesterUid) async {
    try {
      await FirebaseDatabaseService.rejectFriendRequest(
        currentUid: widget.firebaseUid,
        requesterUid: requesterUid,
      );
      await _loadFriendsAndRequests();
      _showSnackBar(_tr('الطلب اترفض', 'انرفض الطلب', 'Request declined'));
    } catch (e) {
      _showSnackBar(
        _tr(
          'فشل رفض الطلب: $e',
          'فشل رفض الطلب: $e',
          'Failed to decline the request: $e',
        ),
      );
    }
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    AppBanner.auto(context, message);
  }

  final Map<String, Map<String, String>> _localizedStrings = {
    'العربية (مصر)': {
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
      'daily_challenge': 'تحدي اليوم',
      'daily_task': 'العب ٣ جولات من أي لعبة',
      'daily_progress': '٢ من ٣',
      'daily_reward': '+٥٠',
      'play': 'العب',
      'music': 'الموسيقى',
      'sound_fx': 'المؤثرات الصوتية',
      'cancel': 'إلغاء',
      'save': 'حفظ',
      'your_games': 'ألعابك',
      'friends_online': 'الأصدقاء المتاحون',
      'recent_activity': 'النشاط الأخير',
      'see_all': 'عرض الكل',
      'play_again': 'العب مجدداً',
      'tournament_soon': 'البطولة هتفتح قريب 🏆',
      'join_room': 'الانضمام لغرفة',
      'weekly_tournament': 'البطولة الأسبوعية',
      'join_and_win': 'اشترك واكسب',
      'banner_sub': 'العب مع أصدقائك واكسب جوائز حماسية!',
      'chess': 'شطرنج',
      'ludo': 'لودو',
      'uno': 'أونو',
      'tile_match': 'مباراة البلاطات',
      'racing': 'سباق',
      'online': 'متصل',
      'you_played': 'لعبت سباق',
      'time_ago': 'منذ ساعتين',
      'nav_home': 'الرئيسية',
      'nav_create_room': 'إنشاء',
      'nav_join_room': 'انضمام',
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
    'العربية (السعودية)': {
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
      'daily_challenge': 'تحدي اليوم',
      'daily_task': 'العب ٣ جولات من أي لعبة',
      'daily_progress': '٢ من ٣',
      'daily_reward': '+٥٠',
      'play': 'العب',
      'music': 'الموسيقى',
      'sound_fx': 'المؤثرات الصوتية',
      'cancel': 'إلغاء',
      'save': 'حفظ',
      'your_games': 'ألعابك',
      'friends_online': 'الأصدقاء المتصلين',
      'recent_activity': 'النشاط الأخير',
      'see_all': 'عرض الكل',
      'play_again': 'العب مرة ثانية',
      'tournament_soon': 'البطولة بتفتح قريب 🏆',
      'join_room': 'الانضمام لغرفة',
      'weekly_tournament': 'البطولة الأسبوعية',
      'join_and_win': 'شارك واكسب',
      'banner_sub': 'العب مع أصحابك واكسب جوائز حماسية!',
      'chess': 'شطرنج',
      'ludo': 'لودو',
      'uno': 'أونو',
      'tile_match': 'مباراة البلاطات',
      'racing': 'سباق',
      'online': 'متصل',
      'you_played': 'لعبت سباق',
      'time_ago': 'قبل ساعتين',
      'nav_home': 'الرئيسية',
      'nav_create_room': 'إنشاء',
      'nav_join_room': 'انضمام',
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
      'daily_challenge': 'Daily Challenge',
      'daily_task': 'Play 3 rounds of any game',
      'daily_progress': '2 of 3',
      'daily_reward': '+50',
      'play': 'Play',
      'music': 'Music',
      'sound_fx': 'Sound FX',
      'cancel': 'Cancel',
      'save': 'Save',
      'your_games': 'Your Games',
      'friends_online': 'Friends Online',
      'recent_activity': 'Recent Activity',
      'see_all': 'See All',
      'play_again': 'Play Again',
      'tournament_soon': 'The tournament opens soon 🏆',
      'join_room': 'Join Room',
      'weekly_tournament': 'Weekly Tournament',
      'join_and_win': 'Join & Win',
      'banner_sub': 'Play with friends and win exciting prizes!',
      'chess': 'Chess',
      'ludo': 'Ludo',
      'uno': 'UNO',
      'tile_match': 'Tile Match',
      'racing': 'Racing',
      'online': 'Online',
      'you_played': 'You played Racing',
      'time_ago': '2h ago',
      'nav_home': 'Home',
      'nav_create_room': 'Create',
      'nav_join_room': 'Join',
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

  String _tr(String eg, String sa, String en) {
    if (selectedLanguage == 'English') return en;
    if (selectedLanguage == 'العربية (السعودية)') return sa;
    return eg;
  }

  Widget _buildVoiceRoomsCard(bool isDarkMode, bool isArabic) {
    final textColor = isDarkMode ? Colors.white : const Color(0xFF172033);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDarkMode
              ? const [Color(0xFF0D2A38), Color(0xFF1A1140)]
              : const [Color(0xFFE6FBFF), Color(0xFFF2EDFF)],
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: KivooTheme.cyan.withValues(alpha: isDarkMode ? .32 : .35),
        ),
        boxShadow: [
          BoxShadow(
            color: KivooTheme.cyan.withValues(alpha: isDarkMode ? .20 : .12),
            blurRadius: 26,
            spreadRadius: 1,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: const Color(0xFF19C5D8).withValues(alpha: .17),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.mic_rounded,
              color: isDarkMode
                  ? const Color(0xFF67E8F9)
                  : KivooTheme.glassCyan,
              size: 29,
            ),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _tr('الغرف الصوتية', 'الغرف الصوتية', 'Voice rooms'),
                  style: TextStyle(
                    color: textColor,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _tr(
                    'اعمل غرفة واتكلم مع أصحابك',
                    'أنشئ غرفة وسولف مع أصحابك',
                    'Create a room and talk with friends',
                  ),
                  style: TextStyle(color: mutedColor, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: _tr(
              'إنشاء غرفة صوتية',
              'إنشاء غرفة صوتية',
              'Create voice room',
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => VoiceRoomSetupScreen(
                  playerName: userName,
                  currentLanguage: selectedLanguage,
                  isDarkMode: isDarkMode,
                ),
              ),
            ),
            icon: Icon(
              Icons.add_circle_rounded,
              color: isDarkMode
                  ? const Color(0xFF67E8F9)
                  : KivooTheme.glassCyan,
              size: 39,
            ),
          ),
        ],
      ),
    );
  }

  StreamSubscription<List<Map<String, dynamic>>>? _friendsSub;

  /// Keeps the friends list live: accepting a request, or being removed,
  /// shows up without switching tabs.
  void _listenFriends() {
    if (widget.firebaseUid.isEmpty) return;
    _friendsSub?.cancel();
    _friendsSub = FirebaseDatabaseService.friendsStream(widget.firebaseUid)
        .listen((friends) {
          if (!mounted) return;
          setState(() {
            _friends
              ..clear()
              ..addAll(friends);
          });
        });
  }

  void _onBlockedChanged() {
    if (!mounted) return;
    setState(() {});
  }

  /// The bell badge and the notifications page.
  void _listenNotifications() {
    if (widget.firebaseUid.isEmpty) return;
    _notifSub?.cancel();
    _notifSub = NotificationService.stream(widget.firebaseUid).listen((rows) {
      if (!mounted) return;
      final count = NotificationService.unreadCount(rows);
      if (count != _unreadNotifications) {
        setState(() => _unreadNotifications = count);
      }
    });
  }

  void _openNotifications() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NotificationsScreen(
          myUid: widget.firebaseUid,
          language: selectedLanguage,
          isDarkMode: Theme.of(context).brightness == Brightness.dark,
          onJoinRoom: (code) => _joinRoomFromInvite(code, ''),
        onJoinGameRoom: (code) => _joinGameRoomFromInvite(code),
          onOpenChat: _openChatById,
        ),
      ),
    );
  }

  /// Opens a conversation from a notification. The members are read first so
  /// the thread knows who else is in the chat.
  Future<void> _openChatById(String chatId) async {
    final isArabic = selectedLanguage != 'English';
    final isDark = Theme.of(context).brightness == Brightness.dark;
    var title = _tr('محادثة', 'محادثة', 'Chat');
    var others = <String>[];
    try {
      final doc = await FirebaseFirestore.instance
          .collection('chats')
          .doc(chatId)
          .get();
      final data = doc.data() ?? <String, dynamic>{};
      title = ChatService.titleFor(<String, dynamic>{
        'id': chatId,
        ...data,
      }, widget.firebaseUid);
      final members = data['members'];
      if (members is List) {
        others = members
            .map((e) => e.toString())
            .where((uid) => uid != widget.firebaseUid)
            .toList();
      }
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadScreen(
          chatId: chatId,
          title: title,
          myUid: widget.firebaseUid,
          myName: userName,
          otherUids: others,
          isArabic: isArabic,
          isDarkMode: isDark,
        ),
      ),
    );
  }

  void _openProfile() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(
          uid: widget.firebaseUid,
          isMe: true,
          myUid: widget.firebaseUid,
          myName: userName,
          myPlayerId: SocketService.myPlayerId,
          isArabic: selectedLanguage != 'English',
          isDarkMode: Theme.of(context).brightness == Brightness.dark,
        ),
      ),
    );
  }

  void _openOtherProfile(String uid) {
    if (uid.isEmpty || uid == widget.firebaseUid) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(
          uid: uid,
          isMe: false,
          myUid: widget.firebaseUid,
          myName: userName,
          myPlayerId: SocketService.myPlayerId,
          isArabic: selectedLanguage != 'English',
          isDarkMode: Theme.of(context).brightness == Brightness.dark,
        ),
      ),
    );
  }

  /// Watches for game invites coming from friends. A new one pops up right
  /// away; accepting it walks into the room, which puts the player into the
  /// Tile Match lobby.
  void _listenGameInvites() {
    if (widget.firebaseUid.isEmpty) return;
    _inviteSub?.cancel();
    _inviteSub = GameInviteService.incomingInvites(widget.firebaseUid).listen((
      invites,
    ) {
      if (!mounted) return;
      if (!_invitesPrimed) {
        // Skip the backlog from earlier sessions: only fresh invites pop up.
        _invitesPrimed = true;
        return;
      }
      for (final invite in invites) {
        _showGameInvite(invite);
      }
    });
  }

  Future<void> _showGameInvite(Map<String, dynamic> invite) async {
    final fromName = (invite['from_name'] ?? 'Player').toString();
    final code = (invite['room_code'] ?? '').toString();
    final game = (invite['game_type'] ?? 'Tile Match').toString();
    final inviteId = (invite['id'] ?? '').toString();
    if (inviteId.isEmpty || code.isEmpty) return;
    final isArabic = selectedLanguage != 'English';
    final accepted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_tr('دعوة للعب', 'دعوة لعب', 'Game invite')),
        content: Text(
          _tr(
            '$fromName بيدعوك تلعب $game في غرفة $code',
            '$fromName يدعوك تلعب $game في غرفة $code',
            '$fromName invited you to play $game in room $code',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_tr('رفض', 'رفض', 'Decline')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_tr('موافق', 'موافق', 'Accept')),
          ),
        ],
      ),
    );
    if (accepted == null) return;
    await GameInviteService.respond(inviteId, accepted: accepted);
    if (!accepted || !mounted) return;
    // A game invite always lands in the game lobby, never in a voice room.
    if (game.toLowerCase().contains('tile')) {
      _openTileMatchInvite(code);
    } else {
      _joinGameRoomFromInvite(code);
    }
  }

  bool _joinLinkHandled = false;

  /// A shared invite opens the app with `?join=CODE`. Ask once, then walk into
  /// the room exactly like an accepted invite does.
  bool _autoRejoinTried = false;

  /// Coming back to the app (a reload, a closed tab) should put the player
  /// back in the room they were in, on the same seat. The server keeps that
  /// seat by firebase uid for a minute after the socket drops.
  /// A room that was closed while the app was away must not be retried on
  /// every load: ask the server whether it still exists before rejoining.
  Future<bool> _voiceRoomExists(String code) async {
    SocketService.ensureConnected();
    final socket = SocketService.socket;
    final done = Completer<bool>();
    void onStatus(dynamic raw) {
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      if (data['roomCode']?.toString() != code) return;
      if (!done.isCompleted) done.complete(data['exists'] == true);
    }

    socket.on('voiceRoomStatus', onStatus);
    socket.emit('checkVoiceRoom', {'roomCode': code});
    // No answer means we cannot prove the room is gone: keep the old behaviour
    // and let the join decide.
    final exists = await done.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => true,
    );
    socket.off('voiceRoomStatus', onStatus);
    return exists;
  }

  Future<void> _autoRejoinLastRoom() async {
    if (_autoRejoinTried) return;
    if (widget.firebaseUid.isEmpty) return; // try again once the uid is known
    _autoRejoinTried = true;
    if (_joiningRoom.isNotEmpty) return; // a link or an invite got there first
    final last = await RoomMemory.last();
    final code = (last['code'] ?? '').trim();
    if (code.isEmpty || !mounted) return;
    // The room may have been closed since the last session. Forget it here so
    // the player is not left half-joined to a room that no longer exists.
    if (!await _voiceRoomExists(code)) {
      await RoomMemory.forget();
      return;
    }
    if (!mounted) return;
    _joinRoomFromInvite(
      code,
      last['name'] ?? '',
      password: last['password'] ?? '',
    );
  }

  Future<void> _handleJoinLink() async {
    if (_joinLinkHandled) return;
    _joinLinkHandled = true;
    final code =
        AppLinks.pendingJoinCode ?? AppLinks.joinCodeFrom(Uri.base) ?? '';
    AppLinks.pendingJoinCode = null;
    // A profile code (the QR on the profile page) opens that player instead.
    final playerUid =
        AppLinks.pendingPlayerUid ?? AppLinks.playerUidFrom(Uri.base) ?? '';
    AppLinks.pendingPlayerUid = null;
    if (code.isEmpty) {
      if (playerUid.isNotEmpty) _openOtherProfile(playerUid);
      return;
    }
    // A game invite names its game in the link (?join=CODE&game=Tile+Match).
    // That code belongs to a game lobby, not to a voice room, so route it to
    // the right screen instead of letting the voice-room join take over.
    final gameType = (Uri.base.queryParameters['game'] ?? '')
        .trim()
        .toLowerCase();
    if (gameType.contains('tile')) {
      _openTileMatchInvite(code);
      return;
    }
    // Any other named game (UNO, Ludo, Chess...) is a game-room code too.
    if (gameType.isNotEmpty && !gameType.contains('voice')) {
      _joinGameRoomFromInvite(code);
      return;
    }
    // Opening a shared link is already the answer: walk straight into the
    // room instead of asking again. The room code stays on screen while the
    // join runs, and a failure lands back on the home screen with a message.
    _joinRoomFromInvite(code, '');
  }

  /// A Tile Match invite opens that game's lobby with the code filled in.
  /// The lobby itself joins the room and shows the seats, so the link lands
  /// the player where the invite says, not on a voice room with the same code.
  void _openTileMatchInvite(String code) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => TileMatchLobbyScreen(
          roomCode: code,
          playerName: userName,
          isHost: false,
          currentLanguage: selectedLanguage,
          isDarkMode: Theme.of(context).brightness == Brightness.dark,
          firebaseUid: widget.firebaseUid,
        ),
      ),
    );
  }

  void _joinRoomFromInvite(
    String code,
    String roomName, {
    String password = '',
  }) {
    if (code.isEmpty || _joiningRoom == code) return;
    setState(() => _joiningRoom = code);
    _showSnackBar(
      _tr('بندخلك الغرفة...', 'بدخلك الغرفة...', 'Joining the room...'),
    );
    SocketService.ensureConnected();
    SocketService.socket.once('voiceRoomJoined', (raw) {
      if (!mounted) return;
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      setState(() => _joiningRoom = '');
      RoomMemory.remember(
        code: data['roomCode']?.toString() ?? code,
        name: data['roomName']?.toString() ?? roomName,
        password: password,
      );
      Navigator.of(context).push(
        VoiceRoomRoute(
          builder: (_) => VoiceRoomScreen(
            roomCode: data['roomCode']?.toString() ?? code,
            roomName: data['roomName']?.toString() ?? roomName,
            roomType: data['roomType']?.toString() ?? 'عادي',
            isHost: false,
            playerName: userName,
            initialMembers: (data['members'] is List)
                ? (data['members'] as List)
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList()
                : const <Map<String, dynamic>>[],
            currentLanguage: selectedLanguage,
            isDarkMode: Theme.of(context).brightness == Brightness.dark,
            initialGameOpen: data['gameOpen'] == true,
            initialMaxMembers: (data['maxMembers'] as num?)?.toInt() ?? 8,
            initialGamePlayers: (data['gamePlayers'] as num?)?.toInt() ?? 4,
          ),
        ),
      );
    });
    SocketService.socket.once('voiceRoomError', (message) {
      if (!mounted) return;
      setState(() => _joiningRoom = '');
      RoomMemory.forget();
      // A numeric code that is not a voice room may be a game room (UNO,
      // Ludo...). Try the game-room join before showing the error.
      final text = message?.toString() ?? '';
      if (RegExp(r'^\d+$').hasMatch(code) &&
          (text.contains('غير موجودة') ||
              text.toLowerCase().contains('not found'))) {
        _joinGameRoomFromInvite(code);
        return;
      }
      _showSnackBar(
        message?.toString() ??
            (_tr(
              'مش قادر أدخل الغرفة',
              'ما أقدر أدخل الغرفة',
              'Could not join the room',
            )),
      );
    });
    SocketService.joinVoiceRoom(
      roomCode: code,
      playerName: userName,
      password: password,
    );
  }

  /// A friend sitting in a game room advertises that room's code, which is not
  /// a voice room code. Joining has to use the game-room socket event and land
  /// on the lobby, or the voice-room join looks for a room that never existed.
  void _joinGameRoomFromInvite(String code) {
    if (code.isEmpty) return;
    setState(() => _joiningRoom = code);
    _showSnackBar(
      _tr('بندخلك الغرفة...', 'بدخلك الغرفة...', 'Joining the room...'),
    );
    SocketService.ensureConnected();
    final timeout = Timer(const Duration(seconds: 15), () {
      if (!mounted) return;
      setState(() => _joiningRoom = '');
      _showSnackBar(
        _tr(
          'انتهت مهلة دخول الغرفة، جرب تاني.',
          'انتهت مهلة دخول الغرفة، جرّب مرة ثانية.',
          'Join room timed out. Please try again.',
        ),
      );
    });
    SocketService.socket.once('roomJoined', (raw) {
      timeout.cancel();
      if (!mounted) return;
      setState(() => _joiningRoom = '');
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      final players = data['players'] is List
          ? List<dynamic>.from(data['players'] as List)
          : <dynamic>[];
      _openLobbyRoute(
        sourceContext: context,
        roomCode: data['roomCode']?.toString() ?? code,
        isHost: false,
        players: players,
        roomConfig: data['roomConfig'] is Map
            ? Map<String, dynamic>.from(data['roomConfig'] as Map)
            : null,
      );
    });
    SocketService.socket.once('error', (msg) {
      timeout.cancel();
      if (!mounted) return;
      setState(() => _joiningRoom = '');
      _showSnackBar(
        msg?.toString() ??
            (_tr(
              'مش قادر أدخل الغرفة',
              'ما أقدر أدخل الغرفة',
              'Could not join the room',
            )),
      );
    });
    SocketService.socket.emit('joinRoom', {
      'roomCode': code,
      'playerName': userName,
      'uid': widget.firebaseUid,
    });
  }

  void _openFriendChat(Map<String, dynamic> friend) {
    final friendUid = (friend['uid'] ?? friend['id'] ?? '').toString();
    if (friendUid.isEmpty) return;
    final friendName = (friend['username'] ?? 'Player').toString();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FriendChatScreen(
          friendUid: friendUid,
          friendName: friendName,
          myUid: widget.firebaseUid,
          myName: userName,
          currentLanguage: selectedLanguage,
          isDarkMode: Theme.of(context).brightness == Brightness.dark,
        ),
      ),
    );
  }

  Future<void> _removeFriend(String friendUid, String friendName) async {
    if (widget.firebaseUid.isEmpty) return;

    try {
      await FirebaseDatabaseService.removeFriend(widget.firebaseUid, friendUid);
      await _loadFriendsAndRequests();
      _showSnackBar(
        _tr(
          '$friendName اتحذف من الأصدقاء',
          'انحذف $friendName من الأصدقاء',
          'Removed $friendName from friends',
        ),
      );
    } catch (e) {
      _showSnackBar(
        _tr(
          'فشل حذف الصديق: $e',
          'فشل حذف الصديق: $e',
          'Failed to remove friend: $e',
        ),
      );
    }
  }

  /// Friends the player has not blocked. Blocked players vanish from every
  /// list the moment the block lands.
  List<Map<String, dynamic>> get _visibleFriends => _friends
      .where(
        (f) => !FirebaseDatabaseService.isBlocked(
          (f['uid'] ?? f['id'] ?? '').toString(),
        ),
      )
      .toList();

  Widget _buildFriendsTab(bool isDarkMode, bool isArabic) {
    final Color textColor = isDarkMode ? Colors.white : Colors.black87;
    final Color subTextColor = isDarkMode
        ? Colors.grey[400]!
        : Colors.grey[600]!;
    final Color cardColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.white;
    final Color cardBorder = isDarkMode
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);

    const Color accent = Color(0xFF8B5CF6);
    const List<List<Color>> avatarGradients = <List<Color>>[
      <Color>[Color(0xFF8B5CF6), Color(0xFFEC4899)],
      <Color>[Color(0xFF6366F1), Color(0xFF22D3EE)],
      <Color>[Color(0xFFA855F7), Color(0xFF6366F1)],
      <Color>[Color(0xFF7C3AED), Color(0xFFF472B6)],
      <Color>[Color(0xFF4F46E5), Color(0xFF8B5CF6)],
    ];

    Widget roundAvatar(String name, String uid, {double size = 46}) {
      final trimmed = name.trim();
      final letter = trimmed.isEmpty
          ? '?'
          : trimmed.substring(0, 1).toUpperCase();
      final hash = uid.isEmpty
          ? 0
          : uid.codeUnits.fold<int>(0, (sum, unit) => sum + unit);
      final gradient = avatarGradients[hash % avatarGradients.length];
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          shape: BoxShape.circle,
        ),
        alignment: Alignment.center,
        child: Text(
          letter,
          style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: size * 0.42,
          ),
        ),
      );
    }

    Widget iconPill({
      required IconData icon,
      required Color color,
      required VoidCallback onTap,
      String? tooltip,
    }) {
      return Material(
        color: color.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: IconButton(
          onPressed: onTap,
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(8),
          constraints: const BoxConstraints(),
          icon: Icon(icon, size: 19, color: color),
        ),
      );
    }

    Widget sectionHeader(String title, IconData icon, int count) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 18, color: accent),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: textColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            if (count > 0) ...<Widget>[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    color: accent,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget emptyCard(String text, IconData icon) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 18),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, color: subTextColor, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                style: TextStyle(color: subTextColor, fontSize: 13),
              ),
            ),
          ],
        ),
      );
    }

    Widget friendCard(Map<String, dynamic> friend) {
      final friendName = (friend['username'] ?? '').toString().trim();
      final friendId = (friend['player_id'] ?? '').toString().trim();
      final friendUid = (friend['uid'] ?? friend['id'] ?? '').toString();
      final display = friendName.isNotEmpty
          ? friendName
          : (friendId.isNotEmpty ? 'Player $friendId' : 'Player');

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardBorder),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => _openFriendChat(friend),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Row(
                children: <Widget>[
                  roundAvatar(display, friendUid),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                'ID: ${friendId.isEmpty ? '—' : friendId}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: subTextColor,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            if (friendId.isNotEmpty)
                              InkWell(
                                onTap: () {
                                  Clipboard.setData(
                                    ClipboardData(text: friendId),
                                  );
                                  _showSnackBar(
                                    _tr(
                                      'تم نسخ الـ ID',
                                      'تم نسخ الـ ID',
                                      'Player ID copied',
                                    ),
                                  );
                                },
                                borderRadius: BorderRadius.circular(8),
                                child: Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Icon(
                                    Icons.copy_rounded,
                                    size: 13,
                                    color: subTextColor,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  iconPill(
                    icon: Icons.chat_bubble_rounded,
                    color: accent,
                    tooltip: _tr('رسايل', 'رسائل', 'Messages'),
                    onTap: () => _openFriendChat(friend),
                  ),
                  PopupMenuButton<String>(
                    tooltip: _tr('خيارات', 'خيارات', 'Options'),
                    icon: Icon(
                      Icons.more_vert_rounded,
                      color: subTextColor,
                      size: 20,
                    ),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(),
                    onSelected: (String value) {
                      if (value == 'report') {
                        if (friendUid.isEmpty) return;
                        showPlayerActions(
                          context,
                          uid: friendUid,
                          name: display,
                          isArabic: isArabic,
                          isDarkMode: isDarkMode,
                        );
                      } else if (value == 'remove') {
                        if (friendUid.isEmpty) return;
                        _removeFriend(friendUid, display);
                      }
                    },
                    itemBuilder: (BuildContext menuContext) =>
                        <PopupMenuEntry<String>>[
                          PopupMenuItem<String>(
                            value: 'report',
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.flag_rounded,
                                  size: 18,
                                  color: Colors.orangeAccent,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _tr(
                                    'بلاغ / حظر',
                                    'بلاغ / حظر',
                                    'Report / Block',
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuItem<String>(
                            value: 'remove',
                            child: Row(
                              children: <Widget>[
                                const Icon(
                                  Icons.person_remove_rounded,
                                  size: 18,
                                  color: Colors.redAccent,
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _tr('حذف صديق', 'حذف صديق', 'Remove friend'),
                                ),
                              ],
                            ),
                          ),
                        ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    Widget requestCard(Map<String, dynamic> request) {
      final requesterUid = (request['uid'] ?? request['id'] ?? '').toString();
      final requesterName = (request['username'] ?? '').toString().trim();
      final requesterId = (request['player_id'] ?? '').toString().trim();
      final display = requesterName.isNotEmpty
          ? requesterName
          : (requesterId.isNotEmpty ? 'Player $requesterId' : 'Player');

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: cardBorder),
        ),
        child: Row(
          children: <Widget>[
            roundAvatar(display, requesterUid),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    _tr(
                      'عايز يبقى صاحبك',
                      'يبي يصير صديقك',
                      'Wants to be friends',
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: subTextColor, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            iconPill(
              icon: Icons.check_rounded,
              color: Colors.greenAccent,
              tooltip: _tr('قبول', 'قبول', 'Accept'),
              onTap: requesterUid.isEmpty
                  ? () {}
                  : () => _acceptFriendRequest(requesterUid),
            ),
            const SizedBox(width: 6),
            iconPill(
              icon: Icons.close_rounded,
              color: Colors.redAccent,
              tooltip: _tr('رفض', 'رفض', 'Reject'),
              onTap: requesterUid.isEmpty
                  ? () {}
                  : () => _rejectFriendRequest(requesterUid),
            ),
          ],
        ),
      );
    }

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: <Widget>[
          Row(
            children: <Widget>[
              IconButton(
                onPressed: () => setState(() => _currentIndex = 4),
                icon: const Icon(Icons.arrow_back_rounded),
                color: textColor,
                visualDensity: VisualDensity.compact,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  _tr('الأصدقاء', 'الأصدقاء', 'Friends'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 22,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFF8B5CF6), Color(0xFFEC4899)],
                    ),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Icon(Icons.person, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _tr('معرفك الشخصي', 'الـ ID حقك', 'Your player ID'),
                        style: TextStyle(color: subTextColor, fontSize: 12),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        SocketService.myPlayerId.isEmpty
                            ? (_tr(
                                'جاري تجهيز الـ ID...',
                                'جاري تجهيز الـ ID...',
                                'Generating ID...',
                              ))
                            : SocketService.myPlayerId,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 19,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                iconPill(
                  icon: Icons.copy_rounded,
                  color: accent,
                  tooltip: _tr('نسخ', 'نسخ', 'Copy'),
                  onTap: SocketService.myPlayerId.isEmpty
                      ? () {}
                      : () {
                          Clipboard.setData(
                            ClipboardData(text: SocketService.myPlayerId),
                          );
                          _showSnackBar(
                            _tr(
                              'تم نسخ الـ ID',
                              'تم نسخ الـ ID',
                              'Player ID copied',
                            ),
                          );
                        },
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          sectionHeader(
            _tr('إضافة صديق', 'إضافة صديق', 'Add friend'),
            Icons.person_add_alt_1_rounded,
            0,
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: cardBorder),
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    controller: _friendIdController,
                    keyboardType: TextInputType.number,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.digitsOnly,
                    ],
                    maxLength: 12,
                    style: TextStyle(color: textColor, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: _tr(
                        'أدخل ID اللاعب',
                        'اكتب ID اللاعب',
                        'Enter player ID',
                      ),
                      hintStyle: TextStyle(color: subTextColor, fontSize: 13),
                      counterText: '',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      filled: true,
                      fillColor: isDarkMode
                          ? Colors.white.withValues(alpha: 0.06)
                          : Colors.grey[100],
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton(
                  onPressed: _isAddingFriend ? null : _addFriend,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: _isAddingFriend
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _tr('إضافة', 'إضافة', 'Add'),
                          style: const TextStyle(color: Colors.white),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          sectionHeader(
            _tr('طلبات الصداقة', 'طلبات الصداقة', 'Friend requests'),
            Icons.mark_email_unread_rounded,
            _friendRequests.length,
          ),
          if (_friendRequests.isEmpty)
            emptyCard(
              _tr(
                'لا توجد طلبات جديدة',
                'ما في طلبات جديدة',
                'No new requests',
              ),
              Icons.inbox_rounded,
            )
          else
            ..._friendRequests.map(requestCard),
          const SizedBox(height: 20),
          sectionHeader(
            _tr('قائمة الأصدقاء', 'قائمة الأصدقاء', 'Friends list'),
            Icons.groups_rounded,
            _visibleFriends.length,
          ),
          if (_visibleFriends.isEmpty)
            emptyCard(
              _tr(
                'لا يوجد أصدقاء مضافين بعد. ابعت ID بتاعك لصاحبك أو ضيفه من فوق.',
                'ما في أصدقاء مضافين بعد. أرسل الـ ID حقك لصديقك أو أضفه من فوق.',
                'No friends yet. Share your ID or add a friend above.',
              ),
              Icons.person_search_rounded,
            )
          else
            ..._visibleFriends.map(friendCard),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    AppLocalizations.currentLanguage = selectedLanguage;
    bool isArabic = selectedLanguage != 'English';
    bool isDarkMode = Theme.of(context).brightness == Brightness.dark;

    Color bgColor = Theme.of(context).scaffoldBackgroundColor;
    Color textColor = isDarkMode ? Colors.white : Colors.black87;

    if (_currentIndex != 0) {
      return Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          backgroundColor: bgColor,
          body: _currentIndex == 2
              ? MessagesScreen(
                  myUid: widget.firebaseUid,
                  myName: userName,
                  isArabic: isArabic,
                  isDarkMode: isDarkMode,
                )
              : _currentIndex == 5
              ? _buildFriendsTab(isDarkMode, isArabic)
              : _currentIndex == 3
              ? WePlayHubScreen(isArabic: isArabic, isDarkMode: isDarkMode)
              : SafeArea(
                  child: _currentIndex == 1
                      ? _buildVoiceTab(isDarkMode, isArabic)
                      : _buildMeTab(isDarkMode, isArabic),
                ),
          bottomNavigationBar: _buildMainNavBar(isDarkMode),
        ),
      );
    }

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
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
                tooltip: _tr('الإشعارات', 'الإشعارات', 'Notifications'),
                onPressed: _openNotifications,
                icon: Badge.count(
                  count: _unreadNotifications,
                  isLabelVisible: _unreadNotifications > 0,
                  backgroundColor: const Color(0xFFEF4444),
                  child: Icon(Icons.notifications_rounded, color: textColor),
                ),
              ),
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
                  _buildVoiceRoomsCard(isDarkMode, isArabic),
                  const SizedBox(height: 14),
                  Card(
                    color: isDarkMode ? const Color(0xFF171320) : Colors.white,
                    child: ListTile(
                      leading: const Icon(
                        Icons.people_alt_rounded,
                        color: Color(0xFFA855F7),
                      ),
                      title: Text(
                        _tr(
                          'الأصدقاء وطلبات الصداقة',
                          'الأصدقاء وطلبات الصداقة',
                          'Friends and requests',
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: () => setState(() {
                        _currentIndex = 5;
                        _loadFriendsAndRequests();
                      }),
                    ),
                  ),
                  const SizedBox(height: 18),
                  DailyChallengeCard(
                    isDark: isDarkMode,
                    title: _t('daily_challenge'),
                    task: _dailyTaskLabel.isEmpty
                        ? _t('daily_task')
                        : _dailyTaskLabel,
                    progressLabel: _dailyProgressLabel.isEmpty
                        ? _t('daily_progress')
                        : _dailyProgressLabel,
                    rewardLabel: _dailyRewardLabel.isEmpty
                        ? _t('daily_reward')
                        : _dailyRewardLabel,
                    playLabel: _t('play'),
                    progress: _dailyProgress,
                    onPlay: () => _showCreateRoomDialog(context, isDarkMode),
                  ),
                  const SizedBox(height: 22),
                  _buildJoinGameCodeCard(isDarkMode, isArabic),
                  const SizedBox(height: 22),
                  _buildSectionHeader(
                    _t('your_games'),
                    textColor,
                    () => _openAllGames(isDarkMode, isArabic),
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final itemSize = constraints.maxWidth < 340
                          ? 58.0
                          : constraints.maxWidth < 390
                          ? 64.0
                          : 70.0;

                      return Wrap(
                        alignment: WrapAlignment.start,
                        spacing: 10,
                        runSpacing: 16,
                        children: [
                          _buildSquareGameItem(
                            _t('chess'),
                            Icons.casino,
                            const Color(0xFF8B5CF6),
                            isDarkMode,
                            boxSize: itemSize,
                            iconSize: itemSize * 0.46,
                            onTap: () => _showCreateRoomDialog(
                              context,
                              isDarkMode,
                              initialGame: 'Chess',
                            ),
                            iconKey: 'chess',
                          ),
                          _buildSquareGameItem(
                            _t('ludo'),
                            Icons.grid_on,
                            const Color(0xFF7C3AED),
                            isDarkMode,
                            boxSize: itemSize,
                            iconSize: itemSize * 0.46,
                            onTap: () => _showCreateRoomDialog(
                              context,
                              isDarkMode,
                              initialGame: 'Ludo',
                            ),
                            iconKey: 'ludo',
                          ),
                          _buildSquareGameItem(
                            _t('uno'),
                            Icons.style,
                            const Color(0xFF6366F1),
                            isDarkMode,
                            boxSize: itemSize,
                            iconSize: itemSize * 0.46,
                            onTap: () => _showCreateRoomDialog(
                              context,
                              isDarkMode,
                              initialGame: 'UNO',
                            ),
                            iconKey: 'uno',
                          ),
                          _buildSquareGameItem(
                            _t('tile_match'),
                            Icons.grid_3x3_rounded,
                            const Color(0xFFA855F7),
                            isDarkMode,
                            boxSize: itemSize,
                            iconSize: itemSize * 0.46,
                            onTap: () => _showCreateRoomDialog(
                              context,
                              isDarkMode,
                              initialGame: 'Tile Match',
                            ),
                            iconKey: 'tile',
                          ),
                          _buildSquareGameItem(
                            _t('racing'),
                            Icons.directions_car,
                            const Color(0xFF4F46E5),
                            isDarkMode,
                            boxSize: itemSize,
                            iconSize: itemSize * 0.46,
                            onTap: () => _showCreateRoomDialog(
                              context,
                              isDarkMode,
                              initialGame: 'Racing',
                            ),
                            iconKey: 'racing',
                          ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  _buildSectionHeader(
                    _tr(
                      'أصدقاؤك بيلعبوا دلوقتي',
                      'أصدقاءك يلعبون الحين',
                      'Friends playing now',
                    ),
                    textColor,
                    () => setState(() {
                      _currentIndex = 2;
                      _loadFriendsAndRequests();
                    }),
                  ),
                  const SizedBox(height: 12),
                  FriendsPlayingRow(
                    friendUids: _friends
                        .map((f) => (f['uid'] ?? f['id'] ?? '').toString())
                        .where((uid) => uid.isNotEmpty)
                        .toList(),
                    isArabic: isArabic,
                    isDarkMode: isDarkMode,
                    onJoin: (code, game) => _joinGameRoomFromInvite(code),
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
                child: _buildMainNavBarInner(isDarkMode),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _openAllGames(bool isDarkMode, bool isArabic) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: Container(
            decoration: KivooTheme.background(isDarkMode),
            child: Scaffold(
              backgroundColor: Colors.transparent,
              appBar: AppBar(
                elevation: 0,
                backgroundColor: Colors.transparent,
                title: Text(_tr('كل الألعاب', 'كل الألعاب', 'All games')),
              ),
              body: SafeArea(
                child: GamesHubScreen(
                  isArabic: isArabic,
                  isDarkMode: isDarkMode,
                  myUid: widget.firebaseUid,
                  myName: userName,
                  onCreateRoom: (game) => _showCreateRoomDialog(
                    context,
                    isDarkMode,
                    initialGame: game,
                  ),
                  onJoinRoom: () => _showJoinGameRoomDialog(context, isDarkMode),
                  onOpenVoiceRooms: () => setState(() => _currentIndex = 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMainNavBar(bool isDarkMode) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
      child: buildGlassContainer(
        isDark: isDarkMode,
        borderRadius: 24,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
        child: _buildMainNavBarInner(isDarkMode),
      ),
    );
  }

  Widget _buildMainNavBarInner(bool isDarkMode) {
    return Theme(
      data: Theme.of(context).copyWith(
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
      ),
      child: BottomNavigationBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: KivooTheme.accent(isDarkMode),
        unselectedItemColor: isDarkMode
            ? Colors.white.withValues(alpha: 0.4)
            : Colors.black.withValues(alpha: 0.4),
        selectedFontSize: 10,
        unselectedFontSize: 10,
        selectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.bold,
          height: 1.4,
        ),
        unselectedLabelStyle: const TextStyle(
          fontWeight: FontWeight.normal,
          height: 1.4,
        ),
        currentIndex: _currentIndex > 4 ? 4 : _currentIndex,
        onTap: (index) {
          setState(() {
            _currentIndex = index;
            if (index == 2) _loadFriendsAndRequests();
          });
        },
        items: [
          BottomNavigationBarItem(
            icon: _buildNavIcon(
              Icons.sports_esports_rounded,
              _currentIndex == 0,
            ),
            label: _tr('الألعاب', 'الألعاب', 'Games'),
          ),
          BottomNavigationBarItem(
            icon: _buildNavIcon(Icons.mic_rounded, _currentIndex == 1),
            label: _tr('الغرف الصوتية', 'الغرف الصوتية', 'Voice Rooms'),
          ),
          BottomNavigationBarItem(
            icon: _buildNavIcon(Icons.chat_bubble_rounded, _currentIndex == 2),
            label: _tr('الرسائل', 'الرسائل', 'Messages'),
          ),
          BottomNavigationBarItem(
            icon: _buildNavIcon(
              Icons.card_giftcard_rounded,
              _currentIndex == 3,
            ),
            label: _tr('مكافآت اللعب', 'جوائز اللعب', 'Play Rewards'),
          ),
          BottomNavigationBarItem(
            icon: _buildNavIcon(Icons.person_rounded, _currentIndex >= 4),
            label: _tr('أنا', 'أنا', 'Me'),
          ),
        ],
      ),
    );
  }

  Widget _buildVoiceTab(bool isDarkMode, bool isArabic) {
    final textColor = isDarkMode ? Colors.white : const Color(0xFF172033);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        Text(
          _tr('الغرف الصوتية', 'الغرف الصوتية', 'Voice Rooms'),
          style: TextStyle(
            color: textColor,
            fontSize: 26,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _tr(
            'اتكلموا والعبوا مع بعض في نفس الغرفة',
            'سولفوا والعبوا مع بعض في نفس الغرفة',
            'Talk and play together in the same room',
          ),
          style: TextStyle(color: mutedColor, fontSize: 13),
        ),
        const SizedBox(height: 18),
        _buildVoiceRoomsCard(isDarkMode, isArabic),
        const SizedBox(height: 18),
        SizedBox(
          height: 54,
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF7C3AED),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            icon: const Icon(Icons.add_rounded),
            label: Text(
              _tr('اعمل غرفة صوتية', 'أنشئ غرفة صوتية', 'Create a voice room'),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => VoiceRoomSetupScreen(
                  playerName: userName,
                  currentLanguage: selectedLanguage,
                  isDarkMode: isDarkMode,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 50,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF19C5D8),
              side: const BorderSide(color: Color(0xFF19C5D8)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
              ),
            ),
            icon: const Icon(Icons.meeting_room_rounded),
            label: Text(
              _tr(
                'ادخل غرفة بالكود',
                'ادخل غرفة بالكود',
                'Join a room with code',
              ),
            ),
            onPressed: () => _showJoinRoomDialog(context, isDarkMode),
          ),
        ),
      ],
    );
  }

  Widget _buildMeTab(bool isDarkMode, bool isArabic) {
    final textColor = isDarkMode ? Colors.white : const Color(0xFF172033);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    final cardColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white;
    Widget tile(
      IconData icon,
      String title,
      VoidCallback onTap, {
      Widget? trailing,
    }) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
          ),
        ),
        child: ListTile(
          leading: Icon(icon, color: const Color(0xFFA78BFA)),
          title: Text(
            title,
            style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
          ),
          trailing:
              trailing ??
              Icon(
                isArabic
                    ? Icons.chevron_left_rounded
                    : Icons.chevron_right_rounded,
                color: mutedColor,
              ),
          onTap: onTap,
        ),
      );
    }

    final initial = userName.trim().isEmpty
        ? '?'
        : String.fromCharCode(userName.trim().runes.first);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: _openProfile,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF7C3AED), Color(0xFF4C1D95)],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                UserAvatar(
                  uid: FirebaseAuth.instance.currentUser?.uid ?? '',
                  name: userName,
                  size: 60,
                  background: Colors.white24,
                  textStyle: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        (FirebaseAuth.instance.currentUser?.email ?? '')
                                .isNotEmpty
                            ? FirebaseAuth.instance.currentUser!.email!
                            : _tr(
                                'افتح ملفك الشخصي',
                                'افتح ملفك الشخصي',
                                'Open your profile',
                              ),
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 18),
        tile(
          Icons.notifications_rounded,
          _tr('الإشعارات', 'الإشعارات', 'Notifications'),
          _openNotifications,
          trailing: _unreadNotifications > 0
              ? Badge.count(count: _unreadNotifications)
              : null,
        ),
        tile(
          Icons.emoji_events_rounded,
          _tr('الترتيب', 'الترتيب', 'Leaderboard'),
          () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => LeaderboardScreen(
                currentLanguage: selectedLanguage,
                isDarkMode: isDarkMode,
              ),
            ),
          ),
        ),
        tile(
          Icons.grid_view_rounded,
          _tr('كل الألعاب', 'كل الألعاب', 'All games'),
          () => _openAllGames(isDarkMode, isArabic),
        ),
        tile(
          Icons.lock_rounded,
          _tr('حماية الحساب', 'حماية الحساب', 'Account protection'),
          () => _openAccountProtection(isDarkMode, isArabic),
        ),
        tile(
          Icons.logout_rounded,
          _tr('تسجيل الخروج', 'تسجيل الخروج', 'Log out'),
          () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: Text(_tr('تسجيل الخروج؟', 'بتسجل خروج؟', 'Log out?')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, false),
                    child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext, true),
                    child: Text(_tr('خروج', 'خروج', 'Log out')),
                  ),
                ],
              ),
            );
            if (ok == true) await widget.onLogout();
          },
        ),
      ],
    );
  }

  Widget _buildNavIcon(IconData icon, bool isSelected) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: isSelected
            ? KivooTheme.accent(true).withValues(alpha: 0.18)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        border: isSelected
            ? Border.all(
                color: KivooTheme.accent(true).withValues(alpha: 0.45),
                width: 1,
              )
            : null,
      ),
      child: Icon(icon),
    );
  }

  Widget _buildHeader(Color textColor, bool isDarkMode) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _openProfile,
      child: Row(
        children: [
          AnimatedBuilder(
            animation: _glowAnimation,
            builder: (context, child) {
              return DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: isDarkMode
                      ? KivooTheme.glow(
                          KivooTheme.cyan,
                          alpha: 0.30,
                          blur: _glowAnimation.value * 2,
                        )
                      : const <BoxShadow>[],
                ),
                child: child,
              );
            },
            child: ClipOval(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: [
                        KivooTheme.cyan.withValues(alpha: 0.9),
                        KivooTheme.violet.withValues(alpha: 0.9),
                      ],
                    ),
                  ),
                  child: CircleAvatar(
                    radius: 24,
                    backgroundColor: isDarkMode
                        ? const Color(0xFF1E1B2E).withValues(alpha: 0.7)
                        : Colors.white.withValues(alpha: 0.7),
                    child: UserAvatar(
                      uid: FirebaseAuth.instance.currentUser?.uid ?? '',
                      name: userName,
                      size: 44,
                      background: Colors.transparent,
                    ),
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
                  const Icon(
                    Icons.verified,
                    color: Color(0xFF8B5CF6),
                    size: 16,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Text(
                    _tr(
                      'المستوى ${1 + _xp ~/ 100}',
                      'المستوى ${1 + _xp ~/ 100}',
                      'Level ${1 + _xp ~/ 100}',
                    ),
                    style: TextStyle(
                      color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(width: 8),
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
                      widthFactor: (_xp % 100) / 100.0,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: isDarkMode
                                ? const [KivooTheme.cyan, KivooTheme.violet]
                                : const [
                                    KivooTheme.glassViolet,
                                    KivooTheme.glassCyan,
                                  ],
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
      ),
    );
  }

  Widget _buildBanner(BuildContext context, bool isDarkMode) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;

        final content = buildGlassContainer(
          isDark: isDarkMode,
          borderRadius: 24,
          padding: const EdgeInsets.all(20),
          child: compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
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
                                  color: isDarkMode
                                      ? Colors.white
                                      : Colors.black,
                                  fontSize: 18,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _t('banner_sub'),
                                style: TextStyle(
                                  color: isDarkMode
                                      ? Colors.grey[400]
                                      : Colors.grey[600],
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Icon(
                          Icons.emoji_events_rounded,
                          size: 52,
                          color: Color(0xFFA78BFA),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7C3AED)
                                .withValues(alpha: 0.4),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF7C3AED)
                              .withValues(alpha: 0.85),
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
                        onPressed: () => _showSnackBar(_t('tournament_soon')),
                        child: Text(
                          _tr('اشترك دلوقتي', 'اشترك الحين', 'Join Now'),
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : Row(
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
                              color: isDarkMode
                                  ? Colors.grey[400]
                                  : Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF7C3AED)
                                      .withValues(alpha: 0.4),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF7C3AED)
                                    .withValues(alpha: 0.85),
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
                              onPressed: () =>
                                  _showSnackBar(_t('tournament_soon')),
                              child: Text(
                                _tr('اشترك دلوقتي', 'اشترك الحين', 'Join Now'),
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

        return content;
      },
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
        Text(
          title,
          style: TextStyle(
            color: textColor,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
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
                children: [
                  Text(
                    _t('see_all'),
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
            decoration: KivooTheme.cardDecoration(
              isDark: isDark,
              radius: borderRadius,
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
    bool isDarkMode, {
    VoidCallback? onTap,
    double boxSize = 70,
    double iconSize = 32,
    String? iconKey,
  }) {
    final tile = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        buildGlassContainer(
          isDark: isDarkMode,
          borderRadius: 20,
          padding: EdgeInsets.zero,
          child: Container(
            width: boxSize,
            height: boxSize,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  color.withValues(alpha: isDarkMode ? 0.30 : 0.16),
                  color.withValues(alpha: isDarkMode ? 0.10 : 0.05),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: color.withValues(alpha: isDarkMode ? 0.45 : 0.28),
              ),
              boxShadow: isDarkMode
                  ? KivooTheme.glow(color, alpha: 0.35, blur: 18)
                  : null,
            ),
            child: Center(
              child: iconKey == null
                  ? Icon(icon, color: color, size: iconSize)
                  : Image.memory(
                      kGameIconBytes[iconKey]!,
                      width: boxSize * 0.82,
                      height: boxSize * 0.82,
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.medium,
                    ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: boxSize,
          child: Text(
            name,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: isDarkMode ? Colors.white : Colors.black87,
              fontSize: boxSize < 62 ? 10 : 12,
              fontWeight: FontWeight.bold,
            ),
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
              _t('online'),
              style: TextStyle(
                color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                fontSize: 9,
              ),
            ),
          ],
        ),
      ],
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: tile,
      ),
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
              ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: const EdgeInsets.all(2.5),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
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
            onPressed: () => _showCreateRoomDialog(context, isDarkMode),
            child: Text(
              _t('play_again'),
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  void _openLobbyRoute({
    required BuildContext sourceContext,
    required String roomCode,
    required bool isHost,
    required List<dynamic> players,
    required Map<String, dynamic>? roomConfig,
  }) {
    final route = MaterialPageRoute(
      builder: (context) => LobbyScreen(
        roomCode: roomCode,
        isHost: isHost,
        initialPlayers: players,
        initialRoomConfig: roomConfig,
        currentLanguage: selectedLanguage,
        isDarkMode: Theme.of(sourceContext).brightness == Brightness.dark,
      ),
    );

    // Push, never replace: replacing the Home route left the guest with a
    // one-route stack, so leaving the game (popUntil first route) was a no-op
    // and the result screen had no way back.
    Navigator.of(sourceContext, rootNavigator: true).push(route);
  }

  /// Home games tab: type a game-room code and walk straight into the game
  /// lobby. Game rooms (UNO, Ludo, Chess, Racing...) are not voice rooms, so
  /// this uses the game-room join and never opens the voice room screen.
  Widget _buildJoinGameCodeCard(bool isDarkMode, bool isArabic) {
    final textColor = isDarkMode ? Colors.white : const Color(0xFF172033);
    return buildGlassContainer(
      isDark: isDarkMode,
      borderRadius: 24,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _tr(
              'عندك كود غرفة لعبة؟',
              'عندك كود غرفة لعبة؟',
              'Have a game room code?',
            ),
            style: TextStyle(
              color: textColor,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _joinGameCodeController,
                  keyboardType: TextInputType.number,
                  maxLength: 8,
                  style: TextStyle(
                    color: textColor,
                    letterSpacing: 3,
                    fontWeight: FontWeight.bold,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: _tr('اكتب الكود', 'اكتب الكود', 'Enter the code'),
                    hintStyle: TextStyle(
                      color: textColor.withValues(alpha: 0.4),
                    ),
                    filled: true,
                    fillColor: isDarkMode
                        ? Colors.white.withValues(alpha: 0.06)
                        : Colors.black.withValues(alpha: 0.04),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  onSubmitted: (_) => _joinGameCodeFromCard(),
                ),
              ),
              const SizedBox(width: 10),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _joinGameCodeFromCard,
                child: Text(_tr('دخول', 'دخول', 'Join')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _joinGameCodeFromCard() {
    final code = _joinGameCodeController.text.trim();
    if (!RegExp(r'^\d{4,8}$').hasMatch(code)) {
      _showSnackBar(
        _tr(
          'اكتب كود الغرفة بالأرقام',
          'اكتب كود الغرفة بالأرقام',
          'Enter the numeric room code',
        ),
      );
      return;
    }
    _joinGameCodeController.clear();
    SoundManager.stopMusic();
    _joinGameRoomFromInvite(code);
  }

  /// The same code join as a dialog, used from the All games screen.
  void _showJoinGameRoomDialog(BuildContext context, bool isDarkMode) {
    showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: selectedLanguage != 'English'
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
                    Icons.sports_esports_rounded,
                    color: isDarkMode
                        ? const Color(0xFFA78BFA)
                        : const Color(0xFF7C3AED),
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _tr(
                    'دخول غرفة لعبة',
                    'دخول غرفة لعبة',
                    'Join a game room',
                  ),
                  style: TextStyle(
                    color: isDarkMode ? Colors.white : Colors.black,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            content: TextField(
              controller: _joinGameCodeController,
              keyboardType: TextInputType.number,
              maxLength: 8,
              style: TextStyle(color: isDarkMode ? Colors.white : Colors.black),
              decoration: InputDecoration(
                counterText: '',
                hintText: _tr('اكتب الكود', 'اكتب الكود', 'Enter the code'),
                hintStyle: const TextStyle(color: Colors.grey),
                filled: true,
                fillColor: isDarkMode
                    ? const Color(0xFF201A33).withValues(alpha: 0.6)
                    : Colors.grey[200]?.withValues(alpha: 0.8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
              onSubmitted: (_) {
                Navigator.pop(dialogContext);
                _joinGameCodeFromCard();
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(
                  _t('cancel'),
                  style: const TextStyle(color: Colors.grey),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF7C3AED),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.pop(dialogContext);
                  _joinGameCodeFromCard();
                },
                child: Text(
                  _tr('دخول', 'دخول', 'Join'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showJoinRoomDialog(BuildContext context, bool isDarkMode) {
    TextEditingController codeController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: selectedLanguage != 'English'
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
                    backgroundColor: const Color(0xFF7C3AED)
                        .withValues(alpha: 0.85),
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
                    if (roomCode.isEmpty) {
                      return;
                    }

                    SoundManager.stopMusic();
                    Navigator.pop(dialogContext);
                    _joinRoomFromInvite(roomCode, '');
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

  void _showCreateRoomDialog(
    BuildContext context,
    bool isDarkMode, {
    String initialGame = 'Quiz Game',
  }) {
    String selectedGame = initialGame;
    int maxPlayers = initialGame == 'Chess' ? 2 : 4;
    bool allowChat = true;
    bool allowMic = false;
    bool isPublic = true;

    String tGame(String game) {
      if (game == 'Quiz Game') return _t('quiz_game');
      if (game == 'Chess') return _t('chess');
      if (game == 'Ludo') return _t('ludo');
      if (game == 'UNO') return _t('uno');
      if (game == 'Tile Match') return _t('tile_match');
      if (game == 'Racing') return _t('racing');
      if (game == 'Word Mystery') return _t('word_mystery');
      if (game == 'Mafia Game') return _t('mafia_game');
      return game;
    }

    showDialog(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: selectedLanguage != 'English'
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
                        items:
                            [
                                  'Quiz Game',
                                  'Chess',
                                  'Ludo',
                                  'UNO',
                                  'Tile Match',
                                  'Racing',
                                  'Word Mystery',
                                  'Mafia Game',
                                ]
                                .map(
                                  (game) => DropdownMenuItem(
                                    value: game,
                                    child: Text(tGame(game)),
                                  ),
                                )
                                .toList(),
                        onChanged: (val) => setState(() {
                          selectedGame = val!;
                          if (selectedGame == 'Chess') maxPlayers = 2;
                        }),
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
                              items:
                                  (selectedGame == 'Chess'
                                          ? [2]
                                          : [2, 3, 4, 5, 6, 7, 8])
                                      .map(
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
                          color: const Color(0xFF7C3AED)
                              .withValues(alpha: 0.35),
                          blurRadius: 12,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF7C3AED)
                            .withValues(alpha: 0.85),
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
                        SoundManager.stopMusic();
                        Navigator.pop(dialogContext);

                        if (kDebugMode) {
                          print('🎯 [Main] ===== CREATE ROOM START =====');
                        }
                        if (kDebugMode) {
                          print(
                            '🎯 [Main] Socket.connected=${SocketService.socket.connected}, Socket.disconnected=${SocketService.socket.disconnected}',
                          );
                        }
                        if (!SocketService.isConnected) {
                          if (kDebugMode) {
                            print(
                              '⚠️ [Main] Socket not connected, calling ensureConnected()...',
                            );
                          }
                          SocketService.ensureConnected();
                          Future.delayed(const Duration(milliseconds: 500), () {
                            if (kDebugMode) {
                              print(
                                '🎯 [Main] After ensureConnected: connected=${SocketService.isConnected}',
                              );
                            }
                          });
                        }

                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (kDebugMode) {
                            print('🎯 [Main] Navigating to LobbyScreen');
                          }
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => LobbyScreen(
                                roomCode: "----",
                                isHost: true,
                                initialPlayers: const [],
                                initialRoomConfig: {
                                  'gameType': selectedGame,
                                  'maxPlayers': maxPlayers,
                                  'allowChat': allowChat,
                                  'allowMic': allowMic,
                                  'isPublic': isPublic,
                                },
                                currentLanguage: selectedLanguage,
                                isDarkMode: isDarkMode,
                              ),
                            ),
                          );

                          if (kDebugMode) {
                            print(
                              '🎯 [Main] Emitting createRoom: playerName=$userName, gameType=$selectedGame, maxPlayers=$maxPlayers',
                            );
                          }
                          SocketService.socket.emit('createRoom', {
                            'playerName': userName,
                            'uid': widget.firebaseUid,
                            'gameType': selectedGame,
                            'maxPlayers': maxPlayers,
                            'allowChat': allowChat,
                            'allowMic': allowMic,
                            'isPublic': isPublic,
                          });

                          if (kDebugMode) {
                            print('🎯 [Main] createRoom emitted successfully');
                          }
                        });
                        if (kDebugMode) {
                          print('🎯 [Main] ===== CREATE ROOM END =====');
                        }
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

  /// Firebase asks for a fresh sign-in before a password change or an account
  /// delete. One dialog collects the current password for both.
  Future<bool> _confirmPassword() async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user == null || email == null || email.isEmpty) {
      _showSnackBar(
        _tr(
          'الحساب ده مش مربوط بإيميل، سجّل دخول بإيميل الأول',
          'الحساب هذا ما عليه إيميل، سجّل دخول بإيميل أول',
          'This account has no email. Sign in with an email first.',
        ),
      );
      return false;
    }
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _tr('أكد كلمة المرور', 'أكّد كلمة المرور', 'Confirm your password'),
        ),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _tr(
              'كلمة المرور الحالية',
              'كلمة المرور الحالية',
              'Current password',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(_tr('تأكيد', 'تأكيد', 'Confirm')),
          ),
        ],
      ),
    );
    if (password == null || password.isEmpty) return false;
    try {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: password),
      );
      return true;
    } on FirebaseAuthException catch (e) {
      if (!mounted) return false;
      _showSnackBar(
        e.code == 'wrong-password'
            ? _tr('كلمة المرور غلط', 'كلمة المرور غلط', 'Wrong password')
            : _tr(
                'تعذر التأكيد، جرب تاني',
                'ما تم التأكيد، جرّب مرة ثانية',
                'Could not confirm, try again',
              ),
      );
      return false;
    }
  }

  Future<void> _changePassword(bool isDarkMode, bool isArabic) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnackBar(_tr('سجّل دخول الأول', 'سجّل دخول أول', 'Sign in first'));
      return;
    }
    if (!await _confirmPassword()) return;
    if (!mounted) return;
    final controller = TextEditingController();
    final next = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_tr('كلمة مرور جديدة', 'كلمة مرور جديدة', 'New password')),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _tr(
              '٦ حروف على الأقل',
              '٦ خانات على الأقل',
              'At least 6 characters',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(_tr('حفظ', 'حفظ', 'Save')),
          ),
        ],
      ),
    );
    if (next == null) return;
    if (next.trim().length < 6) {
      _showSnackBar(
        _tr(
          'كلمة المرور قصيرة، ٦ حروف على الأقل',
          'كلمة المرور قصيرة، ٦ خانات على الأقل',
          'Password is too short, use at least 6 characters',
        ),
      );
      return;
    }
    try {
      await user.updatePassword(next.trim());
      if (!mounted) return;
      _showSnackBar(
        _tr('تم تغيير كلمة المرور', 'تم تغيير كلمة المرور', 'Password changed'),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e.code == 'requires-recent-login'
            ? _tr(
                'سجّل دخول تاني وحاول',
                'سجّل دخول مرة ثانية وحاول',
                'Sign in again and retry',
              )
            : _tr(
                'تعذر تغيير كلمة المرور',
                'ما تم تغيير كلمة المرور',
                'Could not change the password',
              ),
      );
    }
  }

  /// Orange banner when a sign-in cancelled a pending account deletion.
  void _onDeletionCancelled() {
    if (!AccountDeletion.cancelledNotice.value || !mounted) return;
    AccountDeletion.cancelledNotice.value = false;
    AppBanner.show(
      context,
      _tr(
        'تم إلغاء حذف حسابك لأنك سجّلت دخول تاني. حسابك رجع زي ما كان.',
        'انلغى حذف حسابك لأنك سجّلت دخول مرة ثانية. حسابك رجع مثل ما كان.',
        'Your account deletion was cancelled because you signed in again. Your account is back as it was.',
      ),
      type: AppBannerType.warning,
      duration: const Duration(seconds: 8),
    );
  }

  /// Runs when the app opens from the deletion confirmation email link.
  Future<void> _handleDeleteLink() async {
    if (!AccountDeletion.openedFromDeleteLink) return;
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final done = await AccountDeletion.completeFromLink();
      if (!done || !mounted) return;
      _showSnackBar(
        _tr(
          'تم تأكيد حذف الحساب. هيتمسح بعد ${AccountDeletion.graceDays} يوم، ولو سجّلت دخول قبلها الحذف بيتلغي.',
          'تم تأكيد حذف الحساب. بينحذف بعد ${AccountDeletion.graceDays} يوم، وإذا سجّلت دخول قبلها ينلغي الحذف.',
          'Account deletion confirmed. It will be removed after ${AccountDeletion.graceDays} days, and signing in before then cancels it.',
        ),
      );
      await widget.onLogout();
    } on FirebaseAuthException {
      if (!mounted) return;
      _showSnackBar(
        _tr(
          'رابط التأكيد مش صالح أو اتستخدم قبل كده',
          'رابط التأكيد مو صالح أو انستخدم قبل',
          'The confirmation link is not valid or was already used',
        ),
      );
    } catch (_) {
      if (!mounted) return;
      _showSnackBar(
        _tr(
          'تعذر تأكيد الحذف',
          'ما تم تأكيد الحذف',
          'Could not confirm the deletion',
        ),
      );
    }
  }

  Future<void> _deleteAccount(bool isDarkMode, bool isArabic) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      _showSnackBar(_tr('سجّل دخول الأول', 'سجّل دخول أول', 'Sign in first'));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_tr('حذف الحساب؟', 'بتحذف الحساب؟', 'Delete account?')),
        content: Text(
          _tr(
            'لو مسحت الحساب مش هيرجع، وبياناتك هتتمسح ومستواك وعملاتك هيتصرفوا. الحساب بيتحط في سلة المحذوفات ${AccountDeletion.graceDays} يوم، ولو سجّلت دخول فيهم الحذف بيتلغي. بعد كده بيتمسح نهائي.',
            'إذا حذفت الحساب ما يرجع، وبياناتك بتنحذف ومستواك وعملاتك بتروح. الحساب ينحط في سلة المحذوفات ${AccountDeletion.graceDays} يوم، وإذا سجّلت دخول فيها ينلغي الحذف. بعدها ينحذف نهائي.',
            'If you delete your account it cannot come back. Your data will be erased and your level and coins are lost. The account stays in a trash for ${AccountDeletion.graceDays} days, and signing in during that time cancels the deletion. After that it is removed for good.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_tr('متابعة', 'متابعة', 'Continue')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    if (!await _confirmPassword()) return;
    try {
      await AccountDeletion.sendConfirmationEmail(user);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            _tr('اتبعتلك إيميل', 'أرسلنا لك إيميل', 'Check your email'),
          ),
          content: Text(
            _tr(
              'بعتنالك رابط على ${user.email}. افتح الرابط من نفس المتصفح عشان تأكد حذف الحساب. من غير الرابط مش هيتحذف حاجة.',
              'أرسلنا لك رابط على ${user.email}. افتح الرابط من نفس المتصفح عشان تأكد حذف الحساب. بدون الرابط ما بينحذف شي.',
              'We sent a link to ${user.email}. Open it in this browser to confirm the deletion. Nothing is deleted without it.',
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(_tr('تمام', 'تمام', 'OK')),
            ),
          ],
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      _showSnackBar(
        e.code == 'requires-recent-login'
            ? _tr(
                'سجّل دخول تاني وحاول',
                'سجّل دخول مرة ثانية وحاول',
                'Sign in again and retry',
              )
            : _tr(
                'تعذر إرسال إيميل التأكيد',
                'ما تم إرسال إيميل التأكيد',
                'Could not send the confirmation email',
              ),
      );
    }
  }

  /// Asks where the new profile picture comes from, then saves it with the
  /// existing Firestore pipeline (no Storage).
  Future<void> _changeProfilePhoto() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_rounded),
              title: Text(
                _tr('اختار من الموبايل', 'اختر من الجوال', 'Choose from phone'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded),
              title: Text(_tr('خد صورة', 'خذ صورة', 'Take a photo')),
              onTap: () => Navigator.pop(sheetContext, 'camera'),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    try {
      final picked = await ProfilePhoto.pickCompressed(
        camera: source == 'camera',
      );
      if (picked == null) return;
      await FirebaseDatabaseService.savePhoto(uid, picked);
      ProfilePhoto.setCached(uid, picked);
      if (!mounted) return;
      setState(() {});
      AppBanner.show(
        context,
        _tr(
          'تم تحديث صورة الحساب',
          'تم تحديث صورة الحساب',
          'Profile picture updated',
        ),
        type: AppBannerType.success,
      );
    } catch (_) {
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr(
          'تعذر تحديث الصورة',
          'ما تم تحديث الصورة',
          'Could not update the picture',
        ),
        type: AppBannerType.error,
      );
    }
  }

  /// Lets the player choose between English, Egyptian Arabic and Saudi Arabic.
  Future<void> _pickLanguage() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        Widget option(String value, String label) {
          final selected = selectedLanguage == value;
          return ListTile(
            title: Text(label),
            trailing: selected
                ? const Icon(Icons.check_rounded, color: Color(0xFFFF5A1F))
                : null,
            onTap: () => Navigator.pop(dialogContext, value),
          );
        }

        return AlertDialog(
          title: Text(_tr('اختر اللغة', 'اختر اللغة', 'Choose language')),
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              option('English', 'English'),
              option('العربية (مصر)', 'العربية (مصر)'),
              option('العربية (السعودية)', 'العربية (السعودية)'),
            ],
          ),
        );
      },
    );
    if (picked == null || !mounted || picked == selectedLanguage) return;
    setState(() => selectedLanguage = picked);
    widget.onLanguageChanged(picked);
    _loadDailyProgress();
  }

  /// Turns the guest (anonymous) account into a real one: the email and
  /// password are linked to the same uid, so progress, friends and coins stay.
  Future<void> _linkEmailToGuest() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || !user.isAnonymous) return;
    final emailController = TextEditingController();
    final passController = TextEditingController();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _tr(
            'اربط حسابك بإيميل',
            'اربط حسابك بإيميل',
            'Link an email to your account',
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: emailController,
              keyboardType: TextInputType.emailAddress,
              autofocus: true,
              decoration: InputDecoration(
                labelText: _tr('الإيميل', 'الإيميل', 'Email'),
              ),
            ),
            TextField(
              controller: passController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: _tr(
                  'كلمة المرور (٦ حروف على الأقل)',
                  'كلمة المرور (٦ خانات على الأقل)',
                  'Password (at least 6 characters)',
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, [
              emailController.text.trim(),
              passController.text.trim(),
            ]),
            child: Text(_tr('اربط', 'اربط', 'Link')),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    final email = result[0];
    final password = result[1];
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      AppBanner.show(
        context,
        _tr(
          'الإيميل مش صحيح',
          'الإيميل غير صحيح',
          'That email address is not valid',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    if (password.length < 6) {
      AppBanner.show(
        context,
        _tr(
          'كلمة المرور قصيرة، ٦ حروف على الأقل',
          'كلمة المرور قصيرة، ٦ خانات على الأقل',
          'Password is too short, use at least 6 characters',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    try {
      await user.linkWithCredential(
        EmailAuthProvider.credential(email: email, password: password),
      );
      try {
        await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
          'email': email,
        }, SetOptions(merge: true));
      } catch (_) {}
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr(
          'تم ربط الإيميل. حسابك بقى حساب حقيقي وتقدر تدخل بيه من أي جهاز.',
          'تم ربط الإيميل. حسابك صار حساب حقيقي وتقدر تدخل فيه من أي جهاز.',
          'Email linked. Your account is now a full account and you can sign in with it on any device.',
        ),
        type: AppBannerType.success,
        duration: const Duration(seconds: 6),
      );
      Navigator.of(context).maybePop();
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      final msg =
          e.code == 'email-already-in-use' ||
              e.code == 'credential-already-in-use'
          ? _tr(
              'الإيميل ده مستخدم في حساب تاني',
              'هذا الإيميل مستخدم في حساب ثاني',
              'This email is already used by another account',
            )
          : e.code == 'invalid-email'
          ? _tr(
              'الإيميل مش صحيح',
              'الإيميل غير صحيح',
              'That email address is not valid',
            )
          : e.code == 'weak-password' ||
                e.code == 'password-does-not-meet-requirements'
          ? _tr(
              'كلمة المرور ضعيفة، استخدم حروف كبيرة وصغيرة ورقم ورمز',
              'كلمة المرور ضعيفة، استخدم حروف كبيرة وصغيرة ورقم ورمز',
              'Password too weak: use upper and lower case letters, a number and a symbol',
            )
          : _tr(
              'تعذر ربط الإيميل، جرب تاني (${e.code})',
              'ما تم ربط الإيميل، جرّب مرة ثانية (${e.code})',
              'Could not link the email, try again (${e.code})',
            );
      AppBanner.show(context, msg, type: AppBannerType.error);
    }
  }

  /// One entry that groups change password and delete account on their own page.
  Future<void> _openAccountProtection(bool isDarkMode, bool isArabic) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AccountProtectionScreen(
          isDarkMode: isDarkMode,
          isArabic: isArabic,
          onLinkEmail: (FirebaseAuth.instance.currentUser?.isAnonymous ?? false)
              ? () => _linkEmailToGuest()
              : null,
          onChangePassword: () => _changePassword(isDarkMode, isArabic),
          onDeleteAccount: () => _deleteAccount(isDarkMode, isArabic),
        ),
      ),
    );
  }

  void _showSettingsDialog(BuildContext context, bool isDarkMode) {
    double tempMusicVolume = SoundManager.musicVolume;
    bool tempSoundEnabled = SoundManager.isSfxEnabled;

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
              textDirection: selectedLanguage != 'English'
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
                                                  Flexible(
                                                    child: ValueListenableBuilder<String>(
                                                      valueListenable:
                                                          SocketService
                                                              .myPlayerIdNotifier,
                                                      builder:
                                                          (
                                                            context,
                                                            id,
                                                            _,
                                                          ) => Text(
                                                            id.isNotEmpty
                                                                ? 'ID: $id'
                                                                : 'ID: -',
                                                            maxLines: 1,
                                                            softWrap: false,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color:
                                                                  currentIsDark
                                                                  ? Colors
                                                                        .white70
                                                                  : Colors
                                                                        .black54,
                                                              fontSize: 11,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w500,
                                                            ),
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
                                                      AppBanner.show(
                                                        context,
                                                        _tr(
                                                          'تم نسخ الـ ID بنجاح!',
                                                          'تم نسخ الـ ID!',
                                                          'Player ID copied!',
                                                        ),
                                                        type: AppBannerType
                                                            .success,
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
                                          onPressed: () async {
                                            if (isLoggedIn) {
                                              await widget.onLogout();
                                              if (!mounted ||
                                                  !dialogContext.mounted) {
                                                return;
                                              }
                                              setDialogState(() {
                                                isLoggedIn = false;
                                                userName = 'Guest';
                                              });
                                              Navigator.pop(dialogContext);
                                              return;
                                            }

                                            setDialogState(() {
                                              isLoggedIn = true;
                                              userName =
                                                  widget.userName.isNotEmpty
                                                  ? widget.userName
                                                  : 'Guest';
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
                                          children:
                                              [
                                                'English',
                                                'العربية (مصر)',
                                                'العربية (السعودية)',
                                              ].map((lang) {
                                                bool isSelected =
                                                    selectedLanguage == lang;
                                                return GestureDetector(
                                                  onTap: () {
                                                    setDialogState(() {
                                                      selectedLanguage = lang;
                                                    });
                                                    widget.onLanguageChanged(
                                                      lang,
                                                    );
                                                    AppLocalizations
                                                            .currentLanguage =
                                                        lang;
                                                    setState(() {});
                                                    _loadDailyProgress();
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
                                                          ? const Color(
                                                              0xFFA855F7,
                                                            )
                                                          : Colors.transparent,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            9,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      lang,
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
                                                      widget.onThemeChanged(
                                                        mode,
                                                      );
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
                                              color: const Color(0xFFA855F7)
                                                  .withValues(alpha: 0.2),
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
                                      overlayColor: const Color(0xFFA855F7)
                                          .withValues(alpha: 0.2),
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
                                            _t('sound_fx'),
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
                                            SoundManager.setSfxEnabled(val);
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
}

/// Full page that groups the security actions: change password and delete account.
class AccountProtectionScreen extends StatelessWidget {
  final bool isDarkMode;
  final bool isArabic;
  final VoidCallback onChangePassword;
  final VoidCallback onDeleteAccount;
  final VoidCallback? onLinkEmail;

  const AccountProtectionScreen({
    super.key,
    this.onLinkEmail,
    required this.isDarkMode,
    required this.isArabic,
    required this.onChangePassword,
    required this.onDeleteAccount,
  });

  String _ar(String ar, String en) => isArabic ? ar : en;

  @override
  Widget build(BuildContext context) {
    final textColor = isDarkMode ? Colors.white : const Color(0xFF172033);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    final cardColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.07)
        : Colors.white;

    Widget row(
      IconData icon,
      Color iconColor,
      String title,
      VoidCallback onTap,
    ) {
      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF7C3AED).withValues(alpha: 0.25),
          ),
        ),
        child: ListTile(
          leading: Icon(icon, color: iconColor),
          title: Text(
            title,
            style: TextStyle(color: textColor, fontWeight: FontWeight.w600),
          ),
          trailing: Icon(
            isArabic ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            color: mutedColor,
          ),
          onTap: onTap,
        ),
      );
    }

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          elevation: 0,
          backgroundColor: Colors.transparent,
          title: Text(
            _ar('حماية الحساب', 'Account protection'),
            style: TextStyle(color: textColor, fontWeight: FontWeight.bold),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
            children: [
              if (onLinkEmail != null)
                row(
                  Icons.mark_email_read_rounded,
                  const Color(0xFF34D399),
                  _ar('اربط حسابك بإيميل', 'Link an email to your account'),
                  onLinkEmail!,
                ),
              row(
                Icons.lock_reset_rounded,
                const Color(0xFFA78BFA),
                _ar('تغيير كلمة المرور', 'Change password'),
                onChangePassword,
              ),
              row(
                Icons.delete_forever_rounded,
                const Color(0xFFEF4444),
                _ar('حذف الحساب', 'Delete account'),
                onDeleteAccount,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
