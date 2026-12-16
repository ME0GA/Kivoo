// Cache-busting for web deploys lives in web/flutter_bootstrap.js +
// firebase.json (2026-12-16): main.dart.js must never be immutable-cached
// at an unversioned URL, or phones stay pinned to a stale bundle.
import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:wakelock_plus/wakelock_plus.dart'; // BUG 18: screen stays awake
import 'package:shared_preferences/shared_preferences.dart';

import 'tile_match/tile_match_lobby_screen.dart';
import 'config/app_routes.dart';
import 'services/socket_service.dart';
import 'services/auth_cubit.dart';
import 'services/sound_cubit.dart';
import 'services/sound_manager.dart';

import 'screens/splash_screen.dart';
import 'widgets/uno_card_styles.dart'; // KIVOO_CARD_STYLES

import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_app_check/firebase_app_check.dart'; // KIVOO_APP_CHECK
import 'package:google_sign_in/google_sign_in.dart';

import 'screens/login_register_screen.dart';
import 'services/firebase_auth_service.dart';
import 'services/firebase_database_service.dart';
import 'config/localization.dart';
import 'services/player_actions.dart';
import 'services/player_stats.dart';
import 'models/room_memory.dart';
import 'services/weplay.dart';
import 'config/app_theme.dart';
import 'screens/voice_room_setup_screen.dart';
import 'screens/voice_room_screen.dart';
import 'screens/friend_chat_screen.dart';
import 'services/game_invite_service.dart';
import 'config/app_links.dart';
import 'services/chat_service.dart';
import 'services/account_deletion.dart';
import 'screens/games_hub_screen.dart';
import 'pool/pool_loading_screen.dart';
import 'pool/pool_profile.dart';
import 'pool/pool_leaderboard.dart';
import 'pool/pool_leaderboard_cubit.dart';
import 'pool/pool_missions.dart';
import 'pool/pool_missions_cubit.dart';
import 'pool/pool_pass.dart';
import 'pool/pool_pass_cubit.dart';
import 'pool/pool_profile_cubit.dart';
import 'pool/pool_social.dart';
import 'pool/pool_social_cubit.dart';
import 'pool/pool_wallet.dart';
import 'pool/pool_wallet_cubit.dart';
import 'screens/messages_screen.dart';
import 'screens/public_voice_rooms.dart';
import 'services/notification_service.dart';
import 'screens/notifications_screen.dart';
import 'utils/kivoo_log.dart';
import 'services/error_reporter.dart'; // KIVOO_ERRFIX P1: uncaught-error logging
import 'services/economy_service.dart'; // GUEST-CRASH FIX: stringListOf
import 'screens/account_protection_screen.dart';
import 'widgets/home_game_tile.dart';
import 'widgets/unread_count.dart';
import 'utils/kivoo_responsive.dart';
import 'screens/profile_screen.dart';
import 'services/push_service.dart';
import 'widgets/app_banner.dart';
import 'widgets/profile_photo.dart';
import 'config/startup_init.dart';
import 'services/username_change.dart';
import 'services/launcher_icon_service.dart';
import 'utils/web_splash_ready.dart'; // BUG 13: lifts the web splash cover
import 'pool/kivoo_animated_switch.dart';

/// BUG 13 follow-up (2026-12-05): on web, the splash cover in
/// `web/index.html` lifts only when the app is actually ready — not on
/// Flutter's first frame, which is the `_StartupShell` ("Kivoo" +
/// spinner) while Firebase init finishes. [dispatchKivooAppReady] (from
/// `utils/web_splash_ready.dart`, web-only via conditional import) calls
/// the `kivooAppReady` function the page defines, which dispatches the
/// `kivoo-app-ready` event the cover listens for. Non-web builds get a
/// no-op stub, so no `dart:js_interop` import is needed here — and the
/// cover's 20 s timeout in `index.html` still releases it if the event
/// is ever missed.

/// Lets the home screen know when a screen pushed on top of it closes, so the
/// background music can come back.
final RouteObserver<ModalRoute<void>> routeObserver =
    RouteObserver<ModalRoute<void>>();

/// CRASH FIX (2026-12-15): the signed-in user, or null when Firebase is
/// not ready yet. Build methods must never read `FirebaseAuth.instance`
/// directly: if init settled by failing/timing out (or is still in
/// flight on a slow phone), that read can throw inside build and the
/// whole screen becomes the error fallback. Degrading to "nobody
/// signed in" for one frame is always safe — the auth-state listener
/// rebuilds with the real user once init lands.
User? kivooCurrentUserSafe() {
  try {
    return FirebaseAuth.instance.currentUser;
  } catch (_) {
    return null;
  }
}

void main() async {
  // KIVOO_ERROR_FALLBACK: a build error must never leave a dead grey screen.
  // Phase 2: this builder is global — it covers every screen in the app,
  // not just the ones that already handled errors.
  ErrorWidget.builder = (FlutterErrorDetails details) {
    return KivooErrorFallback(details: details);
  };

  WidgetsFlutterBinding.ensureInitialized();

  // KIVOO_ERRFIX P1: log every uncaught error (Crashlytics on mobile,
  // Firestore `app_errors` on web — see lib/error_reporter.dart). The
  // reporter dedups per session and never throws, so wiring it here can
  // neither spam the log nor break startup. presentError keeps the
  // previous console output for framework errors.
  FlutterError.onError = (FlutterErrorDetails details) {
    unawaited(
      ErrorReporter.instance.report(details.exception, details.stack),
    );
    FlutterError.presentError(details);
  };
  // Async errors that escape every zone handler land here; returning true
  // marks them handled after logging, instead of killing the app.
  WidgetsBinding.instance.platformDispatcher.onError =
      (Object error, StackTrace stack) {
        unawaited(ErrorReporter.instance.report(error, stack));
        return true;
      };

  // runZonedGuarded is the last net: any uncaught async error from init
  // (Firebase init, SoundManager, the delayed socket connect) is reported
  // here. It does NOT change behaviour — errors are only logged, never
  // swallowed silently: the reporter keeps them visible in Crashlytics /
  // app_errors, and fixing the bug itself is still required.
  await runZonedGuarded(() async {
    await _runApp();
  }, (Object error, StackTrace stack) {
    unawaited(ErrorReporter.instance.report(error, stack));
  });
}

Future<void> _runApp() async {
  // A shared invite link (?join=CODE) must survive the splash and a
  // possible login detour, so capture it before anything else runs.
  AppLinks.captureLaunchJoinCode();
  // KIVOO_SPEED (K2): the first frame must not wait on the network. runApp
  // runs FIRST; Firebase init, App Check and sound init all run in the
  // background (see StartupInit). The app content stays behind a branded
  // shell until Firebase settles (MyApp), so no screen can touch Firebase
  // before it is ready — the shell, not a blank page, is the first paint.
  runApp(const MyApp());
  // LAUNCHER ICON THEME (2026-12-05): on Android the launcher icon
  // follows the device colour scheme — light icon on dark, dark icon on
  // light — via the LauncherDark/LauncherLight activity aliases. No-op on
  // web and other platforms; never throws.
  unawaited(LauncherIconService.syncWithSystemBrightness());
  unawaited(
    StartupInit.instance.start(
      afterFirebase: () async {
        // KIVOO_STARTUP_GUARD: App Check activation must never gate the
        // first frame. It runs in the background with a bounded wait; the
        // app is drawn whether it finished, threw, or never completed.
        await _activateAppCheck()
            .timeout(const Duration(seconds: 10))
            .catchError((Object e) {
              debugPrint(
                'App Check activation failed or timed out: ' + e.toString(),
              );
            });
        try {
          await SoundManager.init().timeout(const Duration(seconds: 5));
        } catch (e) {
          debugPrint('SoundManager.init failed: ' + e.toString());
        }
      },
    ),
  );

  Future.delayed(const Duration(milliseconds: 500), () async {
    try {
      SocketService.connectToServer();
    } catch (e) {
      if (kDebugMode) print("Error in background init: $e");
    }
  });
}

/// KIVOO_SPEED (K2): the first paint while the background Firebase init
/// runs. Branded and static — no Firebase, no network, no animation
/// controller — so it can draw the moment the first Flutter frame lands.
class _StartupShell extends StatelessWidget {
  const _StartupShell();

  @override
  Widget build(BuildContext context) {
    return const Material(
      color: Color(0xFF040307),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              'Kivoo',
              style: TextStyle(
                color: Colors.white,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
              ),
            ),
            SizedBox(height: 18),
            SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

enum _AppPage { splash, login, home }

/// GUEST PERSISTENCE (2026-12-06): the mandatory-username dialog opens
/// only for an account with no usable username yet. A returning guest
/// whose username is already stored resolves to that name before home
/// builds (see `_goHomeAs` / the login `onLogin` callback), so the
/// dialog must NOT open again for them — only a guest who never picked
/// a name sees it. Pure, so it is unit-testable; used by
/// `_HomeScreenState.initState`.
bool kivooShouldShowUsernameSetup({
  required String uid,
  required String userName,
}) =>
    uid.isNotEmpty &&
    (userName == 'Guest' ||
        !FirebaseDatabaseService.isValidUsername(userName));

/// GUEST PERSISTENCE (2026-12-06): whether the splash / auth-state
/// rescue may take a signed-in user straight home. After a soft logout
/// the Firebase session is still alive, so a restart must NOT auto-log
/// the guest back in — the player explicitly logged out, and only an
/// explicit sign-in (guest button, Google, phone) brings them home.
/// Pure, so it is unit-testable; used by the splash `onComplete`.
bool kivooShouldAutoGoHome({
  required bool hasCurrentUser,
  required bool softLoggedOut,
}) =>
    hasCurrentUser && !softLoggedOut;

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  ThemeMode _themeMode = ThemeMode.dark;
  _AppPage _currentPage = _AppPage.splash;
  String _currentUserName = 'Guest';
  // GOOGLE SIGN-IN LOOP FIX (2026-12-05): the splash used to decide
  // home-vs-login from a synchronous `currentUser` read on the first frame,
  // before the Google redirect result / persisted-user restore had finished
  // — so every return from Google landed on the login screen. The restore
  // future is stored here so `SplashScreen.onComplete` can await the SAME
  // future (`getRedirectResult` can only be consumed once) before deciding.
  late final Future<void> _sessionRestoreFuture;
  // Belt-and-braces: a late restore (e.g. after the onComplete wait timed
  // out) still moves login -> home when Firebase reports a signed-in user.
  StreamSubscription<User?>? _authStateSubscription;
  // GUEST PERSISTENCE (2026-12-06): true after a SOFT logout (guest).
  // The Firebase session is still alive, but the player explicitly
  // logged out — the splash and the auth-state rescue must NOT take
  // them home again until they explicitly sign in (which clears this,
  // in memory and in prefs). Loaded from prefs in
  // _restorePersistedSession, before the splash decides.
  static const String _softLoggedOutPrefsKey = 'kivoo_soft_logged_out';
  bool _softLoggedOut = false;
  // KIVOO_SPEED (K2): true once the background Firebase init settles.
  bool _startupReady = false;
  late String _currentLanguage = AppLocalizations.detectDeviceLanguage();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // BUG 18 (2026-12-05): while the app is open the screen never turns
    // off, whatever the user's screen-timeout setting is. No-op on web.
    unawaited(WakelockPlus.enable().catchError((_) {}));
    // M17: the app locale is the single source of truth; keep it in sync
    // with the detected/persisted language from the start.
    appLocale.setLanguageSilently(_currentLanguage);
    appLocale.addListener(_onLocaleChanged);
    // KIVOO_SPEED (K2): the shell lifts once the background Firebase init
    // settles; a rebuild then shows the splash / login / home as usual.
    _startupReady = StartupInit.instance.settled.value;
    StartupInit.instance.settled.addListener(_onStartupSettled);
    if (_startupReady && kIsWeb) {
      // BUG 13 follow-up: init already settled before this listener was
      // attached, so _onStartupSettled will never fire — lift the web
      // splash cover now instead.
      try {
        dispatchKivooAppReady();
      } catch (_) {}
    }
    _sessionRestoreFuture = _restorePersistedSession();
    // GOOGLE SIGN-IN LOOP FIX (2026-12-05), part 2: watch for a user who
    // arrives after the splash already decided (see _onAuthStateChanged).
    // NULL-CRASH FIX (2026-12-05): initState runs inside runApp, BEFORE
    // StartupInit.start() — Firebase is not initialized yet here, so
    // touching FirebaseAuth can throw before the first frame and kill the
    // whole app with the red error screen. The attach is guarded, and the
    // restore (which genuinely waits for init now) re-attaches it after
    // init settles, so a late restore is still rescued.
    _attachAuthStateListener();
    _restorePersistedLanguage();
    _restorePersistedTheme();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    StartupInit.instance.settled.removeListener(_onStartupSettled);
    appLocale.removeListener(_onLocaleChanged);
    unawaited(_authStateSubscription?.cancel());
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    // Device colour scheme changed while the app runs: re-sync the
    // launcher icon so the launcher shows the matching one next.
    unawaited(LauncherIconService.syncWithSystemBrightness());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // BUG 18: release the wakelock when the app leaves the foreground so
    // the phone can sleep normally; re-enable on return. BUG 19: a player
    // who leaves the app mid-game shows as away until they come back.
    // CRASH FIX (2026-12-15): a lifecycle event can land while the
    // background Firebase init is still in flight; reading
    // FirebaseAuth then can throw. Guard it — no uid yet just means
    // no presence update this time.
    String uid = '';
    try {
      uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    } catch (_) {}
    if (state == AppLifecycleState.resumed) {
      unawaited(WakelockPlus.enable().catchError((_) {}));
      if (uid.isNotEmpty) {
        unawaited(Presence.setAwayIfInRoom(uid, false));
        SocketService.emitAway(false);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(WakelockPlus.disable().catchError((_) {}));
      if (uid.isNotEmpty) {
        unawaited(Presence.setAwayIfInRoom(uid, true));
        SocketService.emitAway(true);
      }
    }
  }

  void _onStartupSettled() {
    if (!mounted || _startupReady) return;
    setState(() {
      _startupReady = true;
    });
    // BUG 13 follow-up: the startup gate just opened, so the app content
    // is really about to render — tell the web splash cover to lift now.
    // (Without this, the cover lifted on the first frame, which is the
    // _StartupShell, and Youssef still saw "Kivoo" + spinner after the
    // video.) The 20 s timeout in index.html is the fallback.
    if (kIsWeb) {
      try {
        dispatchKivooAppReady();
      } catch (_) {}
    }
  }

  /// A language switch anywhere in the app (Settings, login screen) rebuilds
  /// the whole app, including already-open screens (M17).
  void _onLocaleChanged() {
    final language = appLocale.language;
    if (language == _currentLanguage || !mounted) return;
    setState(() {
      _currentLanguage = language;
    });
  }

  Future<void> _restorePersistedLanguage() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('kivoo_language');
      if (saved == null || saved.isEmpty) return;
      final migrated = saved == 'العربية' ? 'العربية (مصر)' : saved;
      if (!mounted) return;
      // Notifies [_onLocaleChanged], which updates [_currentLanguage].
      appLocale.setLanguage(migrated);
    } catch (e) {
      kivooLogError('KivooApp._restorePersistedLanguage', e);
    }
  }

  Future<void> _restorePersistedTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString('kivoo_theme_mode');
      if (saved == null || saved.isEmpty || !mounted) return;
      final mode = saved == 'light'
          ? ThemeMode.light
          : saved == 'dark'
              ? ThemeMode.dark
              : saved == 'system'
                  ? ThemeMode.system
                  : null;
      if (mode == null || mode == _themeMode) return;
      setState(() {
        _themeMode = mode;
      });
    } catch (e) {
      kivooLogError('KivooApp._restorePersistedTheme', e);
    }
  }

  Future<String> _resolveStoredUsername(String uid) async {
    final storedUsername = await FirebaseDatabaseService.getUsernameForUid(uid);
    return FirebaseDatabaseService.isValidUsername(storedUsername)
        ? storedUsername
        : 'Guest';
  }

  Future<void> _restorePersistedSession() async {
    // NULL-CRASH FIX (2026-12-05): this future must NEVER complete with
    // an error and must NEVER read FirebaseAuth before init settles.
    // GOOGLE LOOP FIX (2026-12-06): `StartupInit.instance.done` is now
    // race-proof — a read before `start()` waits one event-loop turn
    // and then awaits the real init future (see startup_init.dart), so
    // the `await` below genuinely waits for init instead of completing
    // immediately on the `Future.value()` fallback. `done` is still a
    // completed future when init never started (tests), so awaiting it
    // unconditionally never hangs; a failed init still settles. The whole
    // body is guarded so a failed restore degrades to "nobody signed in"
    // (login screen) instead of ever crashing the app.
    try {
      await StartupInit.instance.done;
      // GUEST PERSISTENCE: load the soft-logout flag before anything
      // decides home-vs-login. The read is local and instant in
      // production, but it is capped at 2 s so a hung platform call
      // can never trap the restore (and the splash) — a timeout
      // degrades to false (auto-home as before). In widget tests the
      // platform call never settles at all, so the cap is what keeps
      // the fresh-load test reaching the login screen.
      try {
        final prefs = await SharedPreferences.getInstance()
            .timeout(const Duration(seconds: 2));
        _softLoggedOut = prefs.getBool(_softLoggedOutPrefsKey) ?? false;
      } catch (e) {
        kivooLogError('KivooApp._restoreSoftLoggedOut', e);
      }
      // Init has settled now, so the auth-state rescue listener can be
      // attached safely even if initState could not attach it. HOTFIX
      // (2026-12-06): force a re-attach — an initState attach made while
      // initializeApp was still in flight can leave the app listening to
      // a stream that never emits the returning Google user, which is
      // what looped Google sign-in back to the login screen.
      _attachAuthStateListener(force: true);
      // KIVOO_GOOGLE_REDIRECT: on a phone browser the Google flow leaves the
      // page and comes back here. The result has to be collected before the
      // current user is read, or the app sees nobody and drops the player back
      // on the login screen.
      if (kIsWeb) {
        try {
          await FirebaseAuthService.completeGoogleRedirect();
        } catch (e) {
          kivooLogError('KivooApp.completeGoogleRedirect', e);
        }
      }
      final currentUser = FirebaseAuth.instance.currentUser;
      if (currentUser == null) {
        return;
      }

      SocketService.myFirebaseUid = currentUser.uid;
      String restoredName = 'Guest';
      try {
        restoredName = await _resolveStoredUsername(currentUser.uid);
      } catch (e) {
        kivooLogError('KivooApp._restorePersistedSession', e);
        restoredName = 'Guest';
      }

      if (!mounted) return;
      // Only preload the session here. The splash owns the move to home/login;
      // switching pages this early disposed the splash mid-intro, which cut the
      // intro music and skipped the background music start.
      setState(() {
        _currentUserName = restoredName;
      });
    } catch (e) {
      // A restore failure is never fatal: treat it as "nobody signed in"
      // and let the splash fall through to the login screen.
      kivooLogError('KivooApp._restorePersistedSession', e);
    }
  }

  /// Attaches the auth-state rescue listener, if it is not already
  /// attached. Never throws: called from initState, where Firebase may
  /// not be initialized yet, and again after the restore (once init has
  /// settled), so a late restore is still rescued.
  ///
  /// HOTFIX (2026-12-06, Google sign-in loop): the initState attach runs
  /// while `initializeApp` is still in flight. On web that attach can
  /// succeed against a not-yet-ready auth backend and leave the app
  /// listening to a stream that never emits the returning Google user —
  /// and the old `if (_authStateSubscription != null) return` then
  /// refused to re-attach after init settled, so the rescue never fired
  /// and every return from Google landed back on the login screen.
  /// [force] (used by the restore, after init settles) cancels any
  /// pre-init subscription and re-attaches to a live stream. The listen
  /// also carries an onError now: a stream error used to go unhandled
  /// and could take the rescue down with it.
  void _attachAuthStateListener({bool force = false}) {
    if (_authStateSubscription != null) {
      if (!force) return;
      unawaited(_authStateSubscription!.cancel());
      _authStateSubscription = null;
    }
    try {
      _authStateSubscription = FirebaseAuth.instance.authStateChanges().listen(
        _onAuthStateChanged,
        onError: (Object e) {
          kivooLogError('KivooApp.authStateStream', e);
        },
      );
    } catch (e) {
      kivooLogError('KivooApp.authStateSubscribe', e);
    }
  }

  /// GOOGLE SIGN-IN LOOP FIX (2026-12-05), part 2: belt-and-braces rescue.
  /// If the session restore finishes after the splash already decided (e.g.
  /// the onComplete wait timed out), Firebase still reports the signed-in
  /// user here and the login page moves to home. A null event never
  /// navigates by itself — logout sets login explicitly — and the listener
  /// never re-navigates when already on home.
  void _onAuthStateChanged(User? user) {
    if (user == null) return;
    if (!mounted || _currentPage != _AppPage.login) return;
    // GUEST PERSISTENCE: after a soft logout the session is still
    // alive — a late auth event (e.g. the SDK re-emitting the restored
    // guest after a restart) must NOT bounce the player back home.
    // Only an explicit sign-in (which clears the flag in onLogin)
    // brings them home.
    if (_softLoggedOut) return;
    // NULL-CRASH FIX: a listener callback must never throw out of the
    // stream — a late restore rescues to home or stays on login, never
    // crashes.
    try {
      unawaited(_goHomeAs(user));
    } catch (e) {
      kivooLogError('KivooApp.authStateChanged', e);
    }
  }

  /// Moves the app to home as [currentUser], resolving the stored username
  /// first — the same home move the splash onComplete used to do inline.
  /// Shared by the splash onComplete and the auth-state rescue listener.
  Future<void> _goHomeAs(User currentUser) async {
    // NULL-CRASH FIX (2026-12-05): the home move must NEVER throw. A
    // missing/null profile, username, email or player doc degrades to
    // 'Guest' (see _resolveStoredUsername); any other failure here falls
    // back to the login screen instead of the red error screen. In
    // particular the BGM start is guarded — a signed-in user must never
    // be bounced to login just because audio failed to start.
    try {
      if (!mounted || _currentPage == _AppPage.home) return;
      var resolvedUsername = 'Guest';
      try {
        resolvedUsername = await _resolveStoredUsername(currentUser.uid);
      } catch (e) {
        kivooLogError('KivooApp.goHomeAs', e);
        resolvedUsername = 'Guest';
      }
      if (!mounted || _currentPage == _AppPage.home) return;
      // M14: complete a deletion confirmation link on every app start, not
      // only after reaching Home. The home screen shows the result (see
      // _HomeScreenState._handleDeleteLink).
      if (AccountDeletion.openedFromDeleteLink) {
        try {
          if (await AccountDeletion.completeFromLink()) {
            AccountDeletion.linkCompletedNotice.value = true;
          }
        } catch (_) {}
      }
      if (!mounted || _currentPage == _AppPage.home) return;
      setState(() {
        SocketService.myFirebaseUid = currentUser.uid;
        _currentUserName = resolvedUsername;
        _currentPage = _AppPage.home;
      });
      unawaited(_cancelPendingDeletion(currentUser.uid).catchError((_) {}));
      // BUG 17 FIX (2026-12-05): the music used to start here for EVERYONE —
      // including a signed-out user landing on the login page. BGM plays only
      // inside the app, never on login.
      try {
        SoundManager.playBGM('bg_music.mp3');
      } catch (e) {
        kivooLogError('KivooApp.goHomeAs.bgm', e);
      }
    } catch (e) {
      kivooLogError('KivooApp.goHomeAs', e);
      if (mounted && _currentPage != _AppPage.home) {
        setState(() {
          _currentPage = _AppPage.login;
        });
      }
    }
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
    // Stop the push listeners (bound to the old uid) before signing out,
    // so the next sign-in re-registers them for the new uid (M11).
    await PushService.stop();
    // GUEST PERSISTENCE (2026-12-06): a guest logout is a SOFT logout —
    // the Firebase anonymous session stays alive so the guest button
    // returns the SAME account (same UID, same coins, same username).
    // Firebase anonymous auth cannot re-authenticate as a previous UID
    // after signOut, so a real sign-out here would orphan the guest's
    // data forever. A non-guest logout is still a REAL sign-out.
    final currentUser = FirebaseAuth.instance.currentUser;
    final isGuest = currentUser?.isAnonymous ?? false;
    final softLogout = FirebaseAuthService.useSoftLogout(
      hasCurrentUser: currentUser != null,
      currentIsAnonymous: isGuest,
    );
    // Remember the choice across restarts: a soft-logged-out guest
    // must land on the login screen after a restart too (the session
    // is alive, but the player explicitly logged out). A real logout
    // clears it — the session is gone anyway. The in-memory flag is
    // what the splash/rescue read; the prefs write is best-effort
    // (a failure only degrades the restart case).
    _softLoggedOut = softLogout;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_softLoggedOutPrefsKey, softLogout);
    } catch (e) {
      kivooLogError('KivooApp._logout.softLoggedOut', e);
    }
    // KIVOO_SECFIX S10: delete this device's FCM token and remove it from
    // the OLD account's fcm_tokens BEFORE signing out, so the next account
    // on this device does not also receive the old account's pushes. The
    // token is re-registered under the new account on the next sign-in
    // (PushService.start, arrayUnion). Runs for BOTH logout kinds: a
    // soft-logged-out guest re-registers under the SAME uid on the next
    // guest entry, and a guest who then signs in with Google must not
    // keep receiving the guest account's pushes. Wrapped in try/catch
    // on purpose: sign-out must never be blocked by push cleanup.
    final oldUid = currentUser?.uid ?? '';
    try {
      await PushService.deleteTokenForLogout(oldUid);
    } catch (e) {
      kivooLogError('KivooApp._logout', e);
    }
    try {
      if (softLogout) {
        // Soft logout: clear the Google plugin session only. The
        // Firebase anonymous session is deliberately left untouched.
        await FirebaseAuthService.signOutKeepingGuestSession();
      } else {
        await FirebaseAuthService.signOut();
      }
    } catch (e) {
      kivooLogError('KivooApp._logout', e);
    }

    SocketService.myFirebaseUid = '';
    SocketService.myPlayerId = '';
    SocketService.myPlayerIdNotifier.value = '';
    if (softLogout) {
      // The Firebase session is still alive, so refreshIdentity()
      // would reconnect the socket AS the guest and leave them sitting
      // in their rooms (and visible as online) while "logged out".
      // Tear the socket down instead; the next guest entry rebuilds
      // it for the same UID (onLogin -> refreshIdentity -> the socket
      // getter lazily runs connectToServer).
      SocketService.disconnect();
    } else {
      unawaited(SocketService.refreshIdentity());
    }

    // BUG 17 FIX (2026-12-05): signing out lands on the login page, where
    // the music must not play. Stop it here; signing in again resumes it
    // from the home screen.
    await SoundManager.stopMusic();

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
    // M23: persist the choice so the next launch opens with it.
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.setString(
            'kivoo_theme_mode',
            newMode == ThemeMode.light
                ? 'light'
                : newMode == ThemeMode.dark
                    ? 'dark'
                    : 'system',
          );
        })
        .catchError((e) {
          kivooLogError('KivooApp._updateThemeMode', e);
        });
  }

  void _setLanguage(String language) {
    if (language == _currentLanguage) return;
    // Notifies [_onLocaleChanged], which updates [_currentLanguage] and
    // rebuilds the app (M17).
    appLocale.setLanguage(language);
    SharedPreferences.getInstance()
        .then((prefs) {
          prefs.setString('kivoo_language', language);
        })
        .catchError((e) {
          kivooLogError('KivooApp._setLanguage', e);
        });
  }

  @override
  Widget build(BuildContext context) {
    // KIVOO_SPEED (K2): until Firebase init settles, the first paint is a
    // branded shell, not a screen — no screen may touch Firebase before it
    // is ready. In tests StartupInit never starts, so the gate stays open
    // there and widget tests are unaffected.
    final startupGateOpen =
        !StartupInit.instance.started || _startupReady;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Kivoo',
      theme: KivooTheme.light,
      darkTheme: KivooTheme.dark,
      navigatorKey: _navigatorKey,
      themeMode: _themeMode,
      // M17: one locale for the whole app, driven by [appLocale]; a switch
      // rebuilds every open screen.
      locale: AppLocale.localeFor(_currentLanguage),
      supportedLocales: const [Locale('en'), Locale('ar')],
      // Without these delegates MaterialLocalizations never loads for
      // Arabic (the default delegate is English-only) and every Material
      // widget that reads it (TextField, BottomNavigationBar) crashes
      // with a null-check error on Arabic devices.
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      navigatorObservers: [routeObserver],
      builder: (context, child) {
        // M21: clamp the system text scale so huge OS font sizes cannot
        // break the fixed-size game layouts.
        final mediaQuery = MediaQuery.of(context);
        final textScaler = mediaQuery.textScaler.clamp(
          minScaleFactor: 0.85,
          maxScaleFactor: 1.3,
        );
        return MultiBlocProvider(
          // App-wide state lives at the root, above the Navigator —
          // every route and dialog shares the one instance of each.
          // Sound (step 2), pool profile + auth observation (step 3),
          // pass/missions/leaderboard/social (step 4).
          // lazy: false so saved state loads from the first frame, not
          // on first read.
          providers: [
            BlocProvider<SoundCubit>(
              lazy: false,
              create: (_) => SoundCubit()..load(),
            ),
            BlocProvider<ProfileCubit>(
              lazy: false,
              create: (_) => ProfileCubit(PoolProfileService())..load(),
            ),
            BlocProvider<AuthCubit>(
              lazy: false,
              create: (_) => AuthCubit(),
            ),
            BlocProvider<PassCubit>(
              lazy: false,
              create: (_) => PassCubit(PoolPassService())..load(),
            ),
            BlocProvider<MissionsCubit>(
              lazy: false,
              create: (_) => MissionsCubit(PoolMissionsService())..load(),
            ),
            BlocProvider<LeaderboardCubit>(
              lazy: false,
              create: (_) =>
                  LeaderboardCubit(PoolLeaderboardService())..load(),
            ),
            BlocProvider<SocialCubit>(
              lazy: false,
              create: (_) => SocialCubit(PoolSocialService())..load(),
            ),
            // Step 5 (last): the pool wallet. Observes the service's
            // coin ticker; grant/spend rules stay in the service.
            BlocProvider<WalletCubit>(
              lazy: false,
              create: (_) => WalletCubit(PoolWalletService())..load(),
            ),
          ],
          child: Listener(
            behavior: HitTestBehavior.translucent,
            // Browsers only allow audio after a user gesture; retry the background
            // music on the first tap if it could not start on its own.
            onPointerDown: (_) => SoundManager.retryBgmAfterGesture(),
            child: MediaQuery(
              data: mediaQuery.copyWith(textScaler: textScaler),
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        );
      },
      // KIVOO_CARD_STYLES: debug-only preview, reachable only via ?cardstyles.
      // KIVOO_SECFIX S15: this screen can NEVER open in a release build —
      // kReleaseMode is true in release, so production always takes the
      // normal home below. The screen itself stays for developers in
      // debug/profile builds.
      home: !startupGateOpen
          ? const _StartupShell()
          : !kReleaseMode &&
                  (Uri.base.queryParameters.containsKey('cardstyles') ||
                      Uri.base.fragment.contains('cardstyles'))
              ? const UnoCardStylesPreviewScreen()
              : switch (_currentPage) {
        _AppPage.splash => SplashScreen(
          onComplete: () async {
            // GOOGLE SIGN-IN LOOP FIX (2026-12-05), part 1: wait for the
            // session restore (Google redirect result + persisted user)
            // before reading currentUser — on a slow phone the restore
            // finishes after the first frame, and reading too early
            // dropped every return from Google back on the login screen.
            // This awaits the SAME future started in initState:
            // getRedirectResult can only be consumed once. The 20 s
            // timeout (same as the web splash-cover fallback) means a
            // hung restore can never trap the user on the splash; the
            // auth-state listener still rescues a late restore
            // afterwards. The splash video/poster keeps showing while
            // waiting — it IS the loading screen, so nothing visual
            // changes.
            // NULL-CRASH FIX (2026-12-05): the splash decision must NEVER
            // throw — any failure here (Firebase not ready, restore error,
            // null user/profile) falls through to the login screen. The
            // restore now genuinely waits for init, so this read happens
            // after initializeApp settles.
            try {
              await _sessionRestoreFuture.timeout(
                const Duration(seconds: 20),
              );
            } catch (e) {
              kivooLogError('KivooApp.splash.sessionRestoreWait', e);
            }
            try {
              final currentUser = FirebaseAuth.instance.currentUser;
              // GUEST PERSISTENCE: after a soft logout the session is
              // still alive, but the player explicitly logged out — do
              // NOT auto-home them; fall through to the login screen
              // and let the guest button bring the SAME account back.
              // currentUser! is safe here: the helper only returns
              // true when hasCurrentUser is true.
              if (kivooShouldAutoGoHome(
                hasCurrentUser: currentUser != null,
                softLoggedOut: _softLoggedOut,
              )) {
                await _goHomeAs(currentUser!);
              }
            } catch (e) {
              kivooLogError('KivooApp.splash.onComplete', e);
            }
            // Land on login unless the home move (or the rescue listener)
            // already took us home. Never override home, never leave the
            // app stuck on the splash.
            if (mounted && _currentPage != _AppPage.home) {
              setState(() {
                _currentPage = _AppPage.login;
              });
            }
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
              // KIVOO_FIRST_RUN: make sure the profile document exists even for
              // a brand-new guest with no username yet, so no screen ever reads
              // a missing document.
              await FirebaseDatabaseService.ensureProfileDocument(uid);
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
            var resolvedUserName = rawUserName.trim();
            if (!FirebaseDatabaseService.isValidUsername(resolvedUserName)) {
              try {
                resolvedUserName = await _resolveStoredUsername(uid);
              } catch (e) {
                kivooLogError('KivooApp.onLogin.resolveName', e);
                resolvedUserName = 'Guest';
              }
            }
            // GUEST PERSISTENCE: an explicit sign-in clears the
            // soft-logout flag (memory + persisted) — the player chose
            // to come back in, so later restarts may auto-home again.
            // Cleared only on a successful login (after the profile
            // block above): a failed sign-in leaves the flag set.
            _softLoggedOut = false;
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool(_softLoggedOutPrefsKey, false);
            } catch (e) {
              kivooLogError('KivooApp.onLogin.softLoggedOut', e);
            }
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
  // Visual order of the bottom bar. Friends and Me trade places in the
  // bar, while every tab keeps the index the rest of the screen uses.
  static const List<int> _navSlotToTab = <int>[0, 1, 2, 3, 5, 4];

  /// Where the Friends tab was opened from, so its back button returns
  /// there instead of always landing on the Me tab (L3).
  int _friendsReturnIndex = 0;

  /// didChangeDependencies can run more than once; the route observer
  /// must only be subscribed once (m39).
  bool _routeSubscribed = false;

  late String userName;
  bool isLoggedIn = false;
  late String selectedLanguage;
  final TextEditingController _friendIdController = TextEditingController();
  final TextEditingController _joinGameCodeController = TextEditingController();
  final List<Map<String, dynamic>> _friends = [];

  /// Bumped by [_listenFriends] when the live friends list changes, so only
  /// the two subtrees that read [_friends] rebuild (FriendsPlayingRow on
  /// home, the friends list tab) instead of the whole home screen.
  final ValueNotifier<int> _friendsVersion = ValueNotifier<int>(0);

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
  /// The player found by the Add friend ID search, shown as a result
  /// card first, so the request goes to the right person.
  Map<String, dynamic>? _foundFriend;
  StreamSubscription<List<Map<String, dynamic>>>? _inviteSub;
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
      _showPendingDeletionBanner();
    });
    AccountDeletion.cancelledNotice.addListener(_onDeletionCancelled);

    userName = widget.userName;
    selectedLanguage = widget.currentLanguage;
    isLoggedIn = widget.firebaseUid.isNotEmpty;
    // M17: follow the single app locale so a switch in Settings (or
    // anywhere else) rebuilds this screen even while it is open.
    appLocale.addListener(_onAppLocaleChanged);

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
      if (kivooShouldShowUsernameSetup(
        uid: widget.firebaseUid,
        userName: widget.userName,
      )) {
        // NULL-CRASH FIX (2026-12-05): the mandatory-username dialog opens
        // for a signed-in user with a missing/null profile — a failure to
        // open it must never crash the home screen; the player can set
        // their name later from Settings.
        try {
          _showUsernameSetupDialog();
        } catch (e) {
          kivooLogError('HomeScreen.usernameDialog', e);
        }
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
        unawaited(
          PushService.stop().then((_) => PushService.start(widget.firebaseUid)),
        );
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
    if (_routeSubscribed) return;
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.subscribe(this, route);
      _routeSubscribed = true;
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
    if (_routeSubscribed) routeObserver.unsubscribe(this);
    appLocale.removeListener(_onAppLocaleChanged);
    _friendsSub?.cancel();
    AccountDeletion.cancelledNotice.removeListener(_onDeletionCancelled);
    FirebaseDatabaseService.blockedNotifier.removeListener(_onBlockedChanged);
    _inviteSub?.cancel();
    _friendsVersion.dispose();
    _friendIdController.dispose();
    _joinGameCodeController.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// M17: the app locale changed somewhere else — mirror it here so the
  /// whole home screen (and its dialogs) switch language without being
  /// re-opened.
  void _onAppLocaleChanged() {
    if (!mounted || appLocale.language == selectedLanguage) return;
    setState(() {
      selectedLanguage = appLocale.language;
    });
    _loadDailyProgress();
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
    final claimed = EconomyService.stringListOf(
      daily['claimed_tasks'],
    ).toSet();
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
        results[0].where(
          (f) => !FirebaseDatabaseService.isBlocked(
            (f['uid'] ?? f['id'] ?? '').toString(),
          ),
        ),
      );
      _friendRequests.clear();
      _friendRequests.addAll(
        results[1].where(
          (r) => !FirebaseDatabaseService.isBlocked(
            (r['uid'] ?? r['from_uid'] ?? r['id'] ?? '').toString(),
          ),
        ),
      );
    });
  }

  /// Saves the username and returns null when it was saved, or the reason it
  /// was not. The setup dialog shows that reason next to the field and keeps
  /// Continue as the retry, so a failed save neither traps the user (C3) nor
  /// lets them past the screen.
  Future<String?> _saveUsernameForCurrentUser(String enteredUsername) async {
    final cleanedName = FirebaseDatabaseService.normalizeUsername(
      enteredUsername,
    );
    if (!FirebaseDatabaseService.isValidUsername(cleanedName)) {
      return _tr(
        'اسم المستخدم لازم يكون حروف إنجليزي وأرقام و _ بس، بدون مسافات أو رموز',
        'اسم المستخدم لازم يكون حروف إنجليزية وأرقام و _ بس، بدون مسافات أو رموز',
        'Username may only contain English letters, numbers and _, with no spaces or symbols',
      );
    }

    try {
      final taken = await FirebaseDatabaseService.isUsernameTaken(cleanedName);
      if (taken) {
        return _tr(
          'الاسم ده متاخد، اختار اسم تاني',
          'الاسم هذا محجوز، اختر اسم ثاني',
          'This username is already taken, choose another one',
        );
      }

      await FirebaseDatabaseService.saveUserProfile(
        cleanedName,
        uid: widget.firebaseUid,
        reserveUsername: true,
      );
    } catch (_) {
      return _tr(
        'مقدرناش نحفظ الاسم، اتأكد من النت وجرب تاني.',
        'ما قدرنا نحفظ الاسم، تأكد من النت وجرّب مرة ثانية.',
        'Could not save the username. Check your connection and try again.',
      );
    }

    // M16: a rename frees the old name so someone else can take it.
    // Best-effort: the name is already saved at this point, so a failure
    // to release the old reservation must not report the save as failed.
    if (userName != cleanedName) {
      try {
        await FirebaseDatabaseService.releaseUsernameReservation(
          userName,
          widget.firebaseUid,
        );
      } catch (_) {
        debugPrint('releaseUsernameReservation failed for $userName');
      }
    }

    if (!mounted) return null;
    setState(() {
      userName = cleanedName;
    });
    _showSnackBar(
      _tr('اسم المستخدم اتحفظ', 'تم حفظ اسم المستخدم', 'Username saved'),
    );
    return null;
  }

  /// Pre-fill for the required-username dialog: the account's display name
  /// normalized to the username rules (English letters, numbers and _),
  /// or a placeholder built from the uid when the account has no usable
  /// name (phone, guest, or a name the rules strip to nothing).
  String _suggestedUsername() {
    final authUser = FirebaseAuth.instance.currentUser;
    var suggested = FirebaseDatabaseService.normalizeUsername(
      authUser?.displayName ?? '',
    );
    // KIVOO_USERNAME_PREFILL: an account with no display name still has a
    // handle of its own - the part of its email before the @ - so a Google
    // or email account is greeted with something that looks like its name
    // instead of a random player_ id. The uid placeholder stays the last
    // resort, for phone and guest accounts, which have no email at all.
    if (suggested.isEmpty) {
      final email = (authUser?.email ?? '').trim();
      final at = email.indexOf('@');
      if (at > 0) {
        suggested = FirebaseDatabaseService.normalizeUsername(
          email.substring(0, at),
        );
      }
    }
    if (suggested.isEmpty) {
      final uid = authUser?.uid ?? widget.firebaseUid;
      final tail = uid.length > 6 ? uid.substring(uid.length - 6) : uid;
      suggested = 'player_${FirebaseDatabaseService.normalizeUsername(tail)}';
    }
    // The setup field caps input at 20 characters.
    if (suggested.length > 20) suggested = suggested.substring(0, 20);
    return suggested;
  }

  // KIVOO_USERNAME_REQUIRED: a signed-in account must pick a username before
  // using the app. There is no Skip and no dismiss (barrier and back button
  // are both blocked): the field is pre-filled and the only way out is
  // saving a valid username. A failed save keeps this same screen open with
  // the reason next to the field and Continue as the retry, so "no way past
  // it" never turns into "trapped here".
  void _showUsernameSetupDialog() {
    if (!mounted || widget.firebaseUid.isEmpty) return;

    final controller = TextEditingController(text: _suggestedUsername());
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        var saving = false;
        // The reason a save failed, shown under the field where the user can
        // act on it, and cleared as soon as they edit the name.
        String? errorText;
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return PopScope(
              canPop: false,
              child: AlertDialog(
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
            onChanged: (_) {
              if (errorText != null) {
                setDialogState(() => errorText = null);
              }
            },
            decoration: InputDecoration(
              errorText: errorText,
              hintText: _tr(
                'اكتب اسم المستخدم (حروف إنجليزية وأرقام و _ فقط)',
                'اكتب اسم المستخدم (حروف إنجليزية وأرقام و _ بس)',
                'Type a username (English letters, numbers and _ only)',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving
                  ? null
                  : () async {
                final value = controller.text.trim();
                if (value.isEmpty) {
                  setDialogState(
                    () => errorText = _tr(
                      'اكتب اسم المستخدم الأول',
                      'اكتب اسم المستخدم أول',
                      'Please enter a username',
                    ),
                  );
                  return;
                }
                setDialogState(() {
                  saving = true;
                  errorText = null;
                });
                // _saveUsernameForCurrentUser returns null when the name is
                // saved, or the reason it was not; the try/catch is a
                // backstop so a throw can never leave the spinner running.
                String? failure;
                try {
                  failure = await _saveUsernameForCurrentUser(value);
                } catch (_) {
                  failure = _tr(
                    'مقدرناش نحفظ الاسم، جرب تاني.',
                    'ما قدرنا نحفظ الاسم، جرّب مرة ثانية.',
                    'Could not save the username, try again.',
                  );
                }
                if (!dialogContext.mounted) return;
                // Only a real save closes this screen. On failure the reason
                // sits next to the field and Continue is the retry.
                if (failure == null) {
                  Navigator.of(dialogContext).pop();
                } else {
                  setDialogState(() {
                    saving = false;
                    errorText = failure;
                  });
                }
              },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(_tr('متابعة', 'متابعة', 'Continue')),
            ),
          ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _addFriend() async {
    final rawId = _friendIdController.text.trim();
    if (!FirebaseDatabaseService.isModernPlayerId(rawId)) {
      _showSnackBar(
        _tr(
          'اكتب الـ ID الصحيح (حروف وأرقام)',
          'اكتب معرّفاً صحيحاً (حروف وأرقام)',
          'Enter a valid player ID (letters and digits)',
        ),
      );
      return;
    }

    if (FirebaseDatabaseService.normalizePlayerId(SocketService.myPlayerId) ==
        FirebaseDatabaseService.normalizePlayerId(rawId)) {
      _showSnackBar(
        _tr(
          'مينفعش تضيف نفسك كصديق',
          'ما تقدر تضيف نفسك كصديق',
          'You cannot add yourself as a friend',
        ),
      );
      return;
    }

    setState(() {
      _isAddingFriend = true;
      _foundFriend = null;
    });
    try {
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
          _tr(
            'مينفعش تضيف نفسك',
            'ما تقدر تضيف نفسك',
            'You cannot add yourself',
          ),
        );
        return;
      }

      // KIVOO_ECONOMY (S2): the friend's public profile — the users doc
      // is owner-only now.
      final friendDoc = await FirebaseFirestore.instance
          .collection('public_profiles')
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

      final data = friendDoc.data() ?? <String, dynamic>{};
      setState(() {
        _foundFriend = <String, dynamic>{
          'uid': friendUid,
          'username': (data['username'] ?? '').toString(),
          'player_id': (data['player_id'] ?? rawId).toString(),
        };
      });
    } catch (e) {
      _showSnackBar(
        _tr(
          'فشل البحث عن اللاعب: $e',
          'فشل البحث عن اللاعب: $e',
          'Failed to find player: $e',
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isAddingFriend = false);
      }
    }
  }

  Future<void> _sendFriendRequestToFound() async {
    final found = _foundFriend;
    if (found == null) return;
    final friendUid = (found['uid'] ?? '').toString();
    if (friendUid.isEmpty) return;

    setState(() => _isAddingFriend = true);
    try {
      await FirebaseDatabaseService.sendFriendRequest(
        widget.firebaseUid,
        friendUid: friendUid,
        senderPlayerId: SocketService.myPlayerId,
        senderName: userName,
      );
      _friendIdController.clear();
      setState(() => _foundFriend = null);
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
      'join_room': 'الانضمام لغرفة',
      'weekly_tournament': 'البطولة الأسبوعية',
      'join_and_win': 'اشترك واكسب',
      'banner_sub': 'العب مع أصدقائك واكسب جوائز حماسية!',
      'chess': 'شطرنج',
      'ludo': 'لودو',
      'uno': 'أونو',
      'tile_match': 'مباراة البلاطات',
      'racing': 'سباق',
      'domino': 'دومينو',
      'jackaroo': 'جاكارو',
      'tarneeb': 'ترنيب',
      'backgammon': 'طاولة',
      'pool': 'بلياردو',
      'online': 'متصل',
      'offline': 'أوفلاين',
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
      'join_room': 'الانضمام لغرفة',
      'weekly_tournament': 'البطولة الأسبوعية',
      'join_and_win': 'شارك واكسب',
      'banner_sub': 'العب مع أصحابك واكسب جوائز حماسية!',
      'chess': 'شطرنج',
      'ludo': 'لودو',
      'uno': 'أونو',
      'tile_match': 'مباراة البلاطات',
      'racing': 'سباق',
      'domino': 'دومينو',
      'jackaroo': 'جاكارو',
      'tarneeb': 'ترنيب',
      'backgammon': 'طاولة',
      'pool': 'بلياردو',
      'online': 'متصل',
      'offline': 'أوفلاين',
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
      'join_room': 'Join Room',
      'weekly_tournament': 'Weekly Tournament',
      'join_and_win': 'Join & Win',
      'banner_sub': 'Play with friends and win exciting prizes!',
      'chess': 'Chess',
      'ludo': 'Ludo',
      'uno': 'UNO',
      'tile_match': 'Tile Match',
      'racing': 'Racing',
      'domino': 'Domino',
      'jackaroo': 'Jackaroo',
      'tarneeb': 'Tarneeb',
      'backgammon': 'Backgammon',
      'pool': '8 Ball Pool',
      'online': 'Online',
      'offline': 'Offline',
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

  // M17: both translators read the screen's language, which mirrors the
  // single app locale ([appLocale]) via [_onAppLocaleChanged] and
  // [didUpdateWidget] — a switch anywhere rebuilds this screen too, while
  // the widget's own currentLanguage still wins at construction.
  String _t(String key) {
    return _localizedStrings[selectedLanguage]?[key] ?? key;
  }

  String _tr(String eg, String sa, String en) {
    if (selectedLanguage == 'English') return en;
    if (selectedLanguage == 'العربية (السعودية)') return sa;
    return eg;
  }

  Widget _buildVoiceRoomsCard(bool isDarkMode, bool isArabic) {
    final textColor = KivooTheme.ink(isDarkMode);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 12, 18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isDarkMode
              ? const [KivooTheme.tealGradientDark, KivooTheme.violetGradientDark]
              : const [KivooTheme.cyanTint, KivooTheme.violetTint],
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
              color: KivooTheme.cyanBright.withValues(alpha: .17),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.mic_rounded,
              color: isDarkMode
                  ? KivooTheme.cyanPale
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
                  ? KivooTheme.cyanPale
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
  /// shows up without switching tabs. Deliberately no setState: the list
  /// feeds only two small subtrees (FriendsPlayingRow on home, the friends
  /// list tab), which listen to [_friendsVersion] and rebuild on their own.
  void _listenFriends() {
    if (widget.firebaseUid.isEmpty) return;
    _friendsSub?.cancel();
    _friendsSub = FirebaseDatabaseService.friendsStream(widget.firebaseUid)
        .listen((friends) {
          if (!mounted) return;
          _friends
            ..clear()
            ..addAll(friends);
          _friendsVersion.value++;
        });
  }

  void _onBlockedChanged() {
    if (!mounted) return;
    setState(() {});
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
          // BUG 7 FIX (2026-12-05): friend request / accepted entries
          // open the Friends tab, where the request itself lives.
          onOpenFriends: () {
            Navigator.of(context).pop();
            setState(() => _currentIndex = 5);
          },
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
    var isGroup = false;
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
      isGroup = data['is_group'] == true;
      final members = data['members'];
      if (members is List) {
        others = EconomyService.stringListOf(members)
            .where((uid) => uid != widget.firebaseUid)
            .toList();
      }
    } catch (e) {
      kivooLogError('HomeScreen._openChatById', e);
    }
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
          isGroup: isGroup,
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
    // KIVOO_SECFIX S5: the name shown comes from the sender's trusted
    // profile (users/{from_uid}.username via getUsernameForUid), never from
    // the invite itself — from_name is free text the sender writes, so it
    // can impersonate anyone. Fall back to the embedded name only when the
    // lookup is unavailable; that fallback is UNVERIFIED, do not trust it
    // for anything but display.
    final fromUid = (invite['from_uid'] ?? '').toString();
    var fromName = (invite['from_name'] ?? 'Player').toString();
    try {
      final trustedName =
          await FirebaseDatabaseService.getUsernameForUid(fromUid);
      if (FirebaseDatabaseService.isValidUsername(trustedName)) {
        fromName = trustedName;
      }
    } catch (_) {
      // Keep the embedded name as an unverified fallback.
    }
    final code = (invite['room_code'] ?? '').toString();
    final game = (invite['game_type'] ?? 'Tile Match').toString();
    final inviteId = (invite['id'] ?? '').toString();
    if (inviteId.isEmpty || code.isEmpty) return;
    // KIVOO_SECFIX (S5): the lookup above awaits — re-check mounted before
    // touching the context.
    if (!mounted) return;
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
    if (accepted == null) {
      // Dismissed without answering: treat it as a decline so the invite
      // does not stay pending (and re-pop) forever.
      await GameInviteService.respond(inviteId, accepted: false);
      return;
    }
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
      unawaited(RoomMemory.forget());
      // A numeric code that is not a voice room may be a game room (UNO,
      // Ludo...). Try the game-room join before showing the error.
      // KIVOO_SECFIX S9: the same fall-through applies to the new 8+
      // alphanumeric game-room codes, not only to numeric codes.
      final text = message?.toString() ?? '';
      if (RegExp(r'^[A-Za-z0-9]+$').hasMatch(code) &&
          (text.contains('غير موجودة') ||
              text.toLowerCase().contains('not found'))) {
        _joinGameRoomFromInvite(code);
        return;
      }
      // A locked room rejects a password-less join with the wrong-password
      // message. When this attempt carried no password, that rejection is how
      // the client learns the room is locked: ask for the password with the
      // same prompt the open-room list uses, then retry with it. When a typed
      // password fails, the message is real: show it instead of looping.
      if (password.isEmpty && text.contains('كلمة مرور')) {
        _promptVoiceRoomPassword(code);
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

  /// Join-by-code against a locked room: the server's first answer to a
  /// password-less join is the wrong-password error, which is how the client
  /// learns the room needs a password. Ask with the same wording the open-room
  /// list uses, then retry the join with what the player typed.
  Future<void> _promptVoiceRoomPassword(String code) async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _tr('الغرفة دي بباسورد', 'الغرفة دي بباسورد', 'This room has a password'),
        ),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(
            hintText: _tr('الباسورد', 'الباسورد', 'Password'),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(_tr('ادخل', 'ادخل', 'Join')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || password == null || password.isEmpty) return;
    SoundManager.stopMusic();
    _joinRoomFromInvite(code, '', password: password);
  }

  /// A friend sitting in a game room advertises that room's code, which is not
  /// a voice room code. Joining has to use the game-room socket event and land
  /// on the lobby, or the voice-room join looks for a room that never existed.
  void _joinGameRoomFromInvite(String code, {String password = ''}) {
    if (code.isEmpty || _joiningRoom == code) return;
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
      final text = msg?.toString() ?? '';
      // KIVOO_SECFIX S9: a locked game room rejects a password-less join
      // with the wrong-password message — same pattern as voice rooms
      // (_promptVoiceRoomPassword): ask for the password, then retry
      // with it. When a typed password fails, the message is real: show
      // it instead of looping.
      if (password.isEmpty && text.contains('كلمة مرور')) {
        _promptGameRoomPassword(code);
        return;
      }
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
      // KIVOO_SECFIX S9: empty for open rooms; the server enforces it
      // when the room has a password.
      'password': password,
    });
  }

  /// Join-by-code against a locked game room: mirrors
  /// [_promptVoiceRoomPassword] — ask with the same wording, then retry the
  /// join with what the player typed.
  Future<void> _promptGameRoomPassword(String code) async {
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _tr('الغرفة دي بباسورد', 'الغرفة دي بباسورد', 'This room has a password'),
        ),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(
            hintText: _tr('الباسورد', 'الباسورد', 'Password'),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(_tr('ادخل', 'ادخل', 'Join')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (!mounted || password == null || password.isEmpty) return;
    SoundManager.stopMusic();
    _joinGameRoomFromInvite(code, password: password);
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

    const Color accent = KivooTheme.violet;
    const List<List<Color>> avatarGradients = <List<Color>>[
      <Color>[KivooTheme.violet, KivooTheme.pinkAccent],
      <Color>[KivooTheme.indigo, KivooTheme.cyan],
      <Color>[KivooTheme.violetLight, KivooTheme.indigo],
      <Color>[KivooTheme.glassViolet, KivooTheme.pinkLight],
      <Color>[KivooTheme.indigoDeep, KivooTheme.violet],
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
      bool enabled = true,
    }) {
      final shownColor = enabled ? color : color.withValues(alpha: 0.35);
      return Material(
        color: shownColor.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: IconButton(
          onPressed: enabled ? onTap : null,
          tooltip: tooltip,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.all(8),
          constraints: const BoxConstraints(),
          icon: Icon(icon, size: 19, color: shownColor),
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
              enabled: requesterUid.isNotEmpty,
              onTap: () => _acceptFriendRequest(requesterUid),
            ),
            const SizedBox(width: 6),
            iconPill(
              icon: Icons.close_rounded,
              color: Colors.redAccent,
              tooltip: _tr('رفض', 'رفض', 'Reject'),
              enabled: requesterUid.isNotEmpty,
              onTap: () => _rejectFriendRequest(requesterUid),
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
                onPressed: () =>
                    setState(() => _currentIndex = _friendsReturnIndex),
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
                      colors: <Color>[KivooTheme.violet, KivooTheme.pinkAccent],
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
                  enabled: SocketService.myPlayerId.isNotEmpty,
                  onTap: () {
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
                    keyboardType: TextInputType.text,
                    textCapitalization: TextCapitalization.characters,
                    inputFormatters: <TextInputFormatter>[
                      FilteringTextInputFormatter.allow(
                        RegExp(r'[A-Za-z0-9\- ]'),
                      ),
                    ],
                    maxLength: 16,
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
          if (_foundFriend != null) ...<Widget>[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: accent.withValues(alpha: 0.45)),
              ),
              child: Row(
                children: <Widget>[
                  roundAvatar(
                    (_foundFriend!['username'] ?? '').toString(),
                    (_foundFriend!['uid'] ?? '').toString(),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          (_foundFriend!['username'] ?? '')
                                  .toString()
                                  .trim()
                                  .isEmpty
                              ? 'Player ${(_foundFriend!['player_id'] ?? '')}'
                              : (_foundFriend!['username'] ?? '').toString(),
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
                          'ID: ${(_foundFriend!['player_id'] ?? '')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: subTextColor, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  iconPill(
                    icon: Icons.close_rounded,
                    color: subTextColor,
                    tooltip: _tr('إلغاء', 'إلغاء', 'Cancel'),
                    onTap: () => setState(() => _foundFriend = null),
                  ),
                  const SizedBox(width: 6),
                  ElevatedButton(
                    onPressed: _isAddingFriend
                        ? null
                        : _sendFriendRequestToFound,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _isAddingFriend
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(
                            _tr('ابعت طلب', 'أرسل طلب', 'Send request'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          ValueListenableBuilder<int>(
            valueListenable: _friendsVersion,
            builder: (context, _, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                sectionHeader(
                  _tr('بيلعبوا دلوقتي', 'يلعبون الحين', 'Playing now'),
                  Icons.play_circle_fill_rounded,
                  0,
                ),
                FriendsPlayingRow(
                  friendUids: _visibleFriends
                      .map((f) => (f['uid'] ?? f['id'] ?? '').toString())
                      .where((uid) => uid.isNotEmpty)
                      .toList(),
                  isArabic: isArabic,
                  isDarkMode: isDarkMode,
                  onJoin: (code, game) => _joinGameRoomFromInvite(code),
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
          ValueListenableBuilder<int>(
            valueListenable: _friendsVersion,
            builder: (context, _, _) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    bool isArabic = selectedLanguage != 'English';
    bool isDarkMode = Theme.of(context).brightness == Brightness.dark;

    Color bgColor = Theme.of(context).scaffoldBackgroundColor;
    Color textColor = isDarkMode ? Colors.white : Colors.black87;

    if (_currentIndex != 0) {
      // System back on a non-home tab goes back to the Games tab
      // instead of exiting the app (M4).
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) setState(() => _currentIndex = 0);
        },
        child: Directionality(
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
            // Header (2026-12-05): the wordmark only — Youssef asked to
            // remove the K logo image from the top bar. The logo stays on
            // the splash, the login screen and the app icon.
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
                icon: UnreadCount(
                  uid: widget.firebaseUid,
                  builder: (context, unread) => Badge.count(
                    count: unread,
                    isLabelVisible: unread > 0,
                    backgroundColor: KivooTheme.errorAlt,
                    child: Icon(Icons.notifications_rounded, color: textColor),
                  ),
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
            child: KivooResponsive.centered(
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
                      color: isDarkMode ? KivooTheme.bgDeep : Colors.white,
                      child: ListTile(
                        leading: const Icon(
                          Icons.people_alt_rounded,
                          color: KivooTheme.violetLight,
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
                          _friendsReturnIndex = _currentIndex;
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
                            SquareGameItem(
                              _t('chess'),
                              Icons.casino,
                              KivooTheme.violet,
                              isDarkMode,
                              boxSize: itemSize,
                              iconSize: itemSize * 0.46,
                              onTap: () => _showCreateRoomDialog(
                                context,
                                isDarkMode,
                                initialGame: 'Chess',
                              ),
                              iconKey: 'chess',
                            onlineLabel: _t('online'),
                            ),
                            SquareGameItem(
                              _t('ludo'),
                              Icons.grid_on,
                              KivooTheme.glassViolet,
                              isDarkMode,
                              boxSize: itemSize,
                              iconSize: itemSize * 0.46,
                              onTap: () => _showCreateRoomDialog(
                                context,
                                isDarkMode,
                                initialGame: 'Ludo',
                              ),
                              iconKey: 'ludo',
                            onlineLabel: _t('online'),
                            ),
                            SquareGameItem(
                              _t('uno'),
                              Icons.style,
                              KivooTheme.indigo,
                              isDarkMode,
                              boxSize: itemSize,
                              iconSize: itemSize * 0.46,
                              onTap: () => _showCreateRoomDialog(
                                context,
                                isDarkMode,
                                initialGame: 'UNO',
                              ),
                              iconKey: 'uno',
                            onlineLabel: _t('online'),
                            ),
                            SquareGameItem(
                              _t('tile_match'),
                              Icons.grid_3x3_rounded,
                              KivooTheme.violetLight,
                              isDarkMode,
                              boxSize: itemSize,
                              iconSize: itemSize * 0.46,
                              onTap: () => _showCreateRoomDialog(
                                context,
                                isDarkMode,
                                initialGame: 'Tile Match',
                              ),
                              iconKey: 'tile',
                            onlineLabel: _t('online'),
                            ),
                            SquareGameItem(
                              _t('pool'),
                              Icons.album_rounded,
                              KivooTheme.success,
                              isDarkMode,
                              boxSize: itemSize,
                              iconSize: itemSize * 0.46,
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => PoolLoadingScreen(
                                    myUid: widget.firebaseUid,
                                    myName: userName,
                                    currentLanguage: widget.currentLanguage,
                                    isDarkMode: isDarkMode,
                                    // GUEST PERSISTENCE (2026-12-06): the
                                    // pool settings logout must go through
                                    // the same _logout as home, so a guest
                                    // logging out from pool settings gets
                                    // the soft logout (same guest back),
                                    // not a real sign-out.
                                    onLogout: widget.onLogout,
                                  ),
                                ),
                              ),
                              iconKey: 'pool',
                              onlineLabel: _t('offline'),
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
                        _friendsReturnIndex = _currentIndex;
                        _currentIndex = 5;
                        _loadFriendsAndRequests();
                      }),
                    ),
                    const SizedBox(height: 12),
                    ValueListenableBuilder<int>(
                      valueListenable: _friendsVersion,
                      builder: (context, _, _) => FriendsPlayingRow(
                        friendUids: _friends
                            .map((f) => (f['uid'] ?? f['id'] ?? '').toString())
                            .where((uid) => uid.isNotEmpty)
                            .toList(),
                        isArabic: isArabic,
                        isDarkMode: isDarkMode,
                        onJoin: (code, game) => _joinGameRoomFromInvite(code),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          bottomNavigationBar: Padding(
            padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
            child: _buildFloatingNavShell(
              isDarkMode,
              Theme(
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
                  currentLanguage: widget.currentLanguage,
                  // GUEST PERSISTENCE (2026-12-06): see PoolLoadingScreen
                  // above — the pool settings logout goes through _logout.
                  onLogout: widget.onLogout,
                  onCreateRoom: (game) => _showCreateRoomDialog(
                    context,
                    isDarkMode,
                    initialGame: game,
                  ),
                  onJoinRoom: () =>
                      _showJoinGameRoomDialog(context, isDarkMode),
                  onOpenVoiceRooms: () => setState(() => _currentIndex = 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Floating nav shell (item 8a): the bar hovers over the page on a plain
  /// translucent surface with one small soft shadow — no KivooCard frosted
  /// gradient and no 26px glow blur around it. Destinations, icons, labels
  /// and tap handling live in [_buildMainNavBarInner] and are unchanged.
  Widget _buildFloatingNavShell(bool isDarkMode, Widget child) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
      decoration: BoxDecoration(
        color: isDarkMode
            ? KivooTheme.surfaceDark.withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: isDarkMode
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.black.withValues(alpha: 0.08),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDarkMode ? 0.25 : 0.12),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: child,
    );
  }

  Widget _buildMainNavBar(bool isDarkMode) {
    return Padding(
      padding: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
      child: _buildFloatingNavShell(
        isDarkMode,
        _buildMainNavBarInner(isDarkMode),
      ),
    );
  }

  Widget _buildMainNavBarInner(bool isDarkMode) {
    // CRASH FIX (2026-12-15): the 16:10 preview crash decoded (source map
    // of the v51 bundle) to Flutter's own BottomNavigationBar:
    // _BottomNavigationBarState._createTiles / _pushCircle throwing the
    // null-check ("Cannot read properties of null (reading 'toString')" is
    // dart2js's compiled `!` on State._element/_widget, and
    // MaterialLocalizations.of(context)! sits on the same first line).
    // The bar is now plain Kivoo widgets — same destinations, icons,
    // labels, colours and tap handling — so no framework nav state or
    // localization lookup can take the home screen down.
    final selectedColor = KivooTheme.accent(isDarkMode);
    final unselectedColor = isDarkMode
        ? Colors.white.withValues(alpha: 0.4)
        : Colors.black.withValues(alpha: 0.4);
    final items = <(IconData, int, String)>[
      (Icons.sports_esports_rounded, 0, _tr('الألعاب', 'الألعاب', 'Games')),
      (
        Icons.mic_rounded,
        1,
        _tr('الغرف الصوتية', 'الغرف الصوتية', 'Voice Rooms'),
      ),
      (Icons.chat_bubble_rounded, 2, _tr('الرسائل', 'الرسائل', 'Messages')),
      (
        Icons.card_giftcard_rounded,
        3,
        _tr('مكافآت', 'جوائز', 'Rewards'),
      ),
      (Icons.people_rounded, 5, _tr('الأصدقاء', 'الأصدقاء', 'Friends')),
      (Icons.person_rounded, 4, _tr('أنا', 'أنا', 'Me')),
    ];
    return Row(
      children: [
        for (var slot = 0; slot < items.length; slot++)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                SoundManager.playClick();
                final index = _navSlotToTab[slot];
                setState(() {
                  if (index == 5) _friendsReturnIndex = _currentIndex;
                  _currentIndex = index;
                  if (index == 2 || index == 5) _loadFriendsAndRequests();
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconTheme(
                      data: IconThemeData(
                        color: _currentIndex == items[slot].$2
                            ? selectedColor
                            : unselectedColor,
                      ),
                      child: _buildNavIcon(
                        items[slot].$1,
                        _currentIndex == items[slot].$2,
                      ),
                    ),
                    Text(
                      items[slot].$3,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        height: 1.4,
                        color: _currentIndex == items[slot].$2
                            ? selectedColor
                            : unselectedColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildVoiceTab(bool isDarkMode, bool isArabic) {
    final textColor = KivooTheme.ink(isDarkMode);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    return KivooResponsive.centered(
      child: ListView(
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
              backgroundColor: KivooTheme.glassViolet,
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
              foregroundColor: KivooTheme.cyanBright,
              side: const BorderSide(color: KivooTheme.cyanBright),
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
        const SizedBox(height: 12),
        // Every open voice room, with its name, who is in it and how many.
        PublicVoiceRooms(
          isDarkMode: isDarkMode,
          isArabic: isArabic,
          onJoin: (code, password) {
            SoundManager.stopMusic();
            _joinRoomFromInvite(code, '', password: password);
          },
        ),
      ],
    ),
    );
  }

  Widget _buildMeTab(bool isDarkMode, bool isArabic) {
    final textColor = KivooTheme.ink(isDarkMode);
    final mutedColor = isDarkMode ? Colors.white60 : Colors.black54;
    // HOTFIX (2026-12-06, guest crash): read the signed-in user's email
    // ONCE. The old code read `FirebaseAuth.instance.currentUser` twice
    // and force-unwrapped it the second time (`currentUser!.email!`) —
    // a guest has a null email, and a sign-out landing between the two
    // reads would throw the exact "Null check operator used on a null
    // value" the guest hit. A null email now falls back to the
    // "Open your profile" line, never a crash.
    final profileEmail = kivooCurrentUserSafe()?.email ?? '';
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
            color: KivooTheme.glassViolet.withValues(alpha: 0.25),
          ),
        ),
        child: ListTile(
          leading: Icon(icon, color: KivooTheme.violetSoft),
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

    return KivooResponsive.centered(
      child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 24),
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: _openProfile,
          child: Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [KivooTheme.glassViolet, KivooTheme.violetInk],
              ),
              borderRadius: BorderRadius.circular(24),
            ),
            child: Row(
              children: [
                UserAvatar(
                  uid: kivooCurrentUserSafe()?.uid ?? '',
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
                        profileEmail.isNotEmpty
                            ? profileEmail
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
          trailing: UnreadCount(
            uid: widget.firebaseUid,
            builder: (context, unread) => unread > 0
                ? Badge.count(count: unread)
                : const SizedBox.shrink(),
          ),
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
            if (await _confirmLogout()) await widget.onLogout();
          },
        ),
      ],
    ),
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
                    ? KivooTheme.surfaceDark.withValues(alpha: 0.7)
                    : Colors.white.withValues(alpha: 0.7),
                child: UserAvatar(
                  uid: kivooCurrentUserSafe()?.uid ?? '',
                  name: userName,
                  size: 44,
                  background: Colors.transparent,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        userName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.verified,
                      color: KivooTheme.violet,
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
          ),
          // SIGNIN-ENTRY: guests have no Sign In button anywhere on home
          // (the login screen only appears after Me -> Log out). Show a
          // compact Sign In button here, only for anonymous users. It
          // reuses the Me tab's login path: widget.onLogout() signs out
          // the guest session and shows the existing LoginRegisterScreen
          // (Google / phone / email / guest), so no new auth flow.
          if (kivooCurrentUserSafe()?.isAnonymous ?? false) ...[
            const SizedBox(width: 10),
            FilledButton.icon(
              onPressed: () async {
                await widget.onLogout();
              },
              icon: const Icon(Icons.login_rounded, size: 16),
              label: Text(
                _t('login'),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.violet,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBanner(BuildContext context, bool isDarkMode) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 360;

        final content = KivooCard(
          isDark: isDarkMode,
          radius: 24,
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
                                  color: KivooTheme.violetSoft,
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
                          color: KivooTheme.violetSoft,
                        ),
                      ],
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
                              color: KivooTheme.violetSoft,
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
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.emoji_events_rounded,
                      size: 70,
                      color: KivooTheme.violetSoft,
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
                color: KivooTheme.violetLight.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: KivooTheme.violetLight.withValues(alpha: 0.3),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _t('see_all'),
                    style: TextStyle(
                      color: KivooTheme.violetSoft,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  SizedBox(width: 4),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: KivooTheme.violetSoft,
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

  void _openLobbyRoute({
    required BuildContext sourceContext,
    required String roomCode,
    required bool isHost,
    required List<dynamic> players,
    required Map<String, dynamic>? roomConfig,
  }) {
    // A normal push, never pushReplacement: replacing home away leaves
    // the lobby as the only route, so backing out shows a white screen.
    Navigator.of(sourceContext, rootNavigator: true).push(
      AppRoutes.lobbyRoute(
        roomCode: roomCode,
        isHost: isHost,
        playerName: userName,
        players: players,
        roomConfig: roomConfig,
        currentLanguage: selectedLanguage,
        isDarkMode: Theme.of(sourceContext).brightness == Brightness.dark,
      ),
    );
  }

  /// Home games tab: type a game-room code and walk straight into the game
  /// lobby. Game rooms (UNO, Ludo, Chess, Racing...) are not voice rooms, so
  /// this uses the game-room join and never opens the voice room screen.
  Widget _buildJoinGameCodeCard(bool isDarkMode, bool isArabic) {
    final textColor = KivooTheme.ink(isDarkMode);
    return KivooCard(
      isDark: isDarkMode,
      radius: 24,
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
                  backgroundColor: KivooTheme.glassViolet,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: _joiningRoom.isNotEmpty
                    ? null
                    : _joinGameCodeFromCard,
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
    // KIVOO_SECFIX S9: accept the old numeric codes (4-8 digits) and the
    // new 8+ alphanumeric game-room codes; old codes keep working.
    if (!RegExp(r'^(\d{4,8}|[A-Za-z0-9]{8,})$').hasMatch(code)) {
      _showSnackBar(
        _tr(
          'اكتب كود الغرفة (أرقام أو 8 حروف وأرقام)',
          'اكتب كود الغرفة (أرقام أو 8 حروف وأرقام)',
          'Enter the room code (digits, or 8+ letters and digits)',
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
                ? KivooTheme.panelDark.withValues(alpha: 0.85)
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
                    color: KivooTheme.glassViolet.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.sports_esports_rounded,
                    color: isDarkMode
                        ? KivooTheme.violetSoft
                        : KivooTheme.glassViolet,
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  _tr('دخول غرفة لعبة', 'دخول غرفة لعبة', 'Join a game room'),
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
                    ? KivooTheme.panelDeep.withValues(alpha: 0.6)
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
                  backgroundColor: KivooTheme.glassViolet,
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
                ? KivooTheme.panelDark.withValues(alpha: 0.85)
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
                    color: KivooTheme.glassViolet.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.meeting_room,
                    color: isDarkMode
                        ? KivooTheme.violetSoft
                        : KivooTheme.glassViolet,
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
                    ? KivooTheme.panelDeep.withValues(alpha: 0.6)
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
                    color: KivooTheme.glassViolet,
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
                      color: KivooTheme.glassViolet.withValues(alpha: 0.35),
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
                    if (roomCode.isEmpty) {
                      _showSnackBar(
                        _tr(
                          'اكتب كود الغرفة الأول',
                          'اكتب كود الغرفة أول',
                          'Enter the room code first',
                        ),
                      );
                      return;
                    }

                    // KIVOO_SECFIX S9: room codes are no longer 6 digits only.
                    // New game-room codes are 8+ alphanumeric characters
                    // (server-generated, crypto random); old 6-digit codes
                    // still join existing rooms. Voice-room codes stay
                    // numeric. A shorter entry can only miss, and the miss
                    // surfaces as a confusing not-found or wrong-room error,
                    // so say what is wrong with the code itself before
                    // sending anything.
                    if (!RegExp(
                      r'^(\d{6}|[A-Za-z0-9]{8,})$',
                    ).hasMatch(roomCode)) {
                      _showSnackBar(
                        _tr(
                          'كود الغرفة 6 أرقام أو 8 حروف وأرقام',
                          'كود الغرفة 6 أرقام أو 8 حروف وأرقام',
                          'Room codes are 6 digits, or 8+ letters and digits',
                        ),
                      );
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
    int maxPlayers = initialGame == 'Chess' || initialGame == 'Backgammon' || initialGame == '8 Ball Pool'
        ? 2
        : 4;
    bool allowChat = true;
    bool allowMic = false;
    bool isPublic = true;
    // KIVOO_SECFIX S9: optional game-room password (empty = open room).
    String roomPassword = '';
    bool creating = false;

    String tGame(String game) {
      if (game == 'Quiz Game') return _t('quiz_game');
      if (game == 'Chess') return _t('chess');
      if (game == 'Ludo') return _t('ludo');
      if (game == 'UNO') return _t('uno');
      if (game == 'Tile Match') return _t('tile_match');
      if (game == 'Case File') {
        return selectedLanguage == 'English' ? 'Case File' : 'ملف القضية';
      }
      if (game == 'Domino') return _t('domino');
      if (game == 'Jackaroo') return _t('jackaroo');
      if (game == 'Tarneeb') return _t('tarneeb');
      if (game == 'Backgammon') return _t('backgammon');
      if (game == '8 Ball Pool') return _t('pool');
      if (game == 'Ghamza') {
        return selectedLanguage == 'English' ? 'Ghamza' : 'غمزة';
      }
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
                    ? KivooTheme.panelDark.withValues(alpha: 0.88)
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
                        color: KivooTheme.glassViolet.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.settings_rounded,
                        color: isDarkMode
                            ? KivooTheme.violetSoft
                            : KivooTheme.glassViolet,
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
                            ? KivooTheme.panelDeep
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
                              ? KivooTheme.panelDeep.withValues(alpha: 0.6)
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
                              color: KivooTheme.glassViolet,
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
                                  'Case File',
                                  'Racing',
                                  'Domino',
                                  'Jackaroo',
                                  'Tarneeb',
                                  'Backgammon',
                                  '8 Ball Pool',
                                  'Ghamza',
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
                          if (selectedGame == 'Backgammon') maxPlayers = 2;
                          if (selectedGame == '8 Ball Pool') maxPlayers = 2;
                          if (selectedGame == 'Jackaroo') maxPlayers = 4;
                          if (selectedGame == 'Tarneeb') maxPlayers = 4;
                          if (selectedGame == 'Ghamza') maxPlayers = 4;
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
                              ? KivooTheme.panelDeep.withValues(alpha: 0.4)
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
                                  ? KivooTheme.panelDeep
                                  : Colors.white,
                              value: maxPlayers,
                              underline: const SizedBox(),
                              style: TextStyle(
                                color: isDarkMode ? Colors.white : Colors.black,
                                fontWeight: FontWeight.bold,
                              ),
                              items:
                                  (selectedGame == 'Chess' ||
                                              selectedGame == 'Backgammon' ||
                                              selectedGame == '8 Ball Pool'
                                          ? [2]
                                          : selectedGame == 'Jackaroo' ||
                                                  selectedGame == 'Tarneeb'
                                          ? [4]
                                          : selectedGame == 'Ghamza'
                                          ? [
                                              4,
                                              5,
                                              6,
                                              7,
                                              8,
                                              9,
                                              10,
                                              11,
                                              12,
                                              13,
                                              14,
                                              15,
                                              16,
                                            ]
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
                        activeColor: KivooTheme.glassViolet,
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
                        activeColor: KivooTheme.glassViolet,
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
                        activeColor: KivooTheme.glassViolet,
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
                      // KIVOO_SECFIX S9: optional game-room password, mirroring
                      // the voice-room password field (voice_room_setup_screen):
                      // empty means an open room. The password itself is only
                      // sent with createRoom, never stored in roomConfig.
                      TextField(
                        onChanged: (v) => roomPassword = v.trim(),
                        obscureText: true,
                        style: TextStyle(
                          color: isDarkMode ? Colors.white : Colors.black,
                          fontSize: 14,
                        ),
                        decoration: InputDecoration(
                          hintText: _tr(
                            'كلمة مرور الغرفة (اختياري)',
                            'كلمة مرور الغرفة (اختياري)',
                            'Room password (optional)',
                          ),
                          prefixIcon: const Icon(
                            Icons.lock_outline_rounded,
                          ),
                        ),
                      ),
                      // Tile Match has a local engine, so it can be played
                      // alone against bots with no room and no server.
                      // The other games need the server, so they stay
                      // room-only (L1).
                      if (selectedGame == 'Tile Match') ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(dialogContext);
                              _playTileMatchSolo(isDarkMode);
                            },
                            icon: const Icon(Icons.person_rounded),
                            label: Text(
                              _tr(
                                'العب لوحدك',
                                'العب لحالك',
                                'Play alone',
                              ),
                            ),
                          ),
                        ),
                      ],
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
                      onPressed: creating
                          ? null
                          : () async {
                              // Wait for the server's roomCreated ack before
                              // opening the lobby: a failed create used to
                              // land the player in a lobby with code "----".
                              SoundManager.stopMusic();
                              setState(() => creating = true);
                              // KIVOO_AUTHFIX P78: creating a room needs
                              // the account identity on the socket, not
                              // just an open connection.
                              final authedUid =
                                  FirebaseAuth.instance.currentUser?.uid ??
                                  '';
                              await SocketService.ensureAuthed();
                              if (!mounted) return;
                              var done = false;
                              Timer? timeout;
                              void fail(String message) {
                                if (done) return;
                                done = true;
                                timeout?.cancel();
                                // The user may have cancelled the dialog
                                // while the create was still in flight.
                                if (dialogContext.mounted) {
                                  setState(() => creating = false);
                                }
                                _showSnackBar(message);
                              }

                              SocketService.socket.once(
                                'roomCreated',
                                (raw) {
                                  if (done) return;
                                  done = true;
                                  timeout?.cancel();
                                  if (!mounted) return;
                                  if (!dialogContext.mounted) return;
                                  final data = raw is Map
                                      ? Map<String, dynamic>.from(raw)
                                      : <String, dynamic>{};
                                  final code = (data['roomCode'] ?? '')
                                      .toString();
                                  if (code.isEmpty || code == '----') {
                                    fail(
                                      _tr(
                                        'مقدرناش نعمل الغرفة، جرب تاني.',
                                        'ما قدرنا ننشئ الغرفة، جرّب مرة ثانية.',
                                        'Could not create the room. Try again.',
                                      ),
                                    );
                                    return;
                                  }
                                  Navigator.pop(dialogContext);
                                  Navigator.push(
                                    context,
                                    AppRoutes.lobbyRoute(
                                      roomCode: code,
                                      isHost: true,
                                      playerName: userName,
                                      players: data['players'] is List
                                          ? List<dynamic>.from(
                                              data['players'] as List,
                                            )
                                          : const <dynamic>[],
                                      roomConfig: <String, dynamic>{
                                        'gameType': selectedGame,
                                        'maxPlayers': maxPlayers,
                                        'allowChat': allowChat,
                                        'allowMic': allowMic,
                                        'isPublic': isPublic,
                                        // KIVOO_SECFIX S9: flag only — the
                                        // password itself never goes here.
                                        'hasPassword':
                                            roomPassword.isNotEmpty,
                                      },
                                      currentLanguage: selectedLanguage,
                                      isDarkMode: isDarkMode,
                                    ),
                                  );
                                },
                              );
                              SocketService.socket.once('error', (msg) {
                                fail(
                                  msg?.toString() ??
                                      _tr(
                                        'مقدرناش نعمل الغرفة، جرب تاني.',
                                        'ما قدرنا ننشئ الغرفة، جرّب مرة ثانية.',
                                        'Could not create the room. Try again.',
                                      ),
                                );
                              });
                              timeout = Timer(
                                const Duration(seconds: 10),
                                () => fail(
                                  _tr(
                                    'السيرفر مردش، جرب تاني.',
                                    'السيرفر ما رد، جرّب مرة ثانية.',
                                    'The server did not answer. Try again.',
                                  ),
                                ),
                              );
                              SocketService.socket.emit('createRoom', {
                                'playerName': userName,
                                'uid': authedUid.isNotEmpty
                                    ? authedUid
                                    : widget.firebaseUid,
                                'gameType': selectedGame,
                                'maxPlayers': maxPlayers,
                                'allowChat': allowChat,
                                'allowMic': allowMic,
                                'isPublic': isPublic,
                                // KIVOO_SECFIX S9: empty = open room; the
                                // server stores and enforces it on join.
                                'password': roomPassword,
                                // POOL INTEGRATION (§6): the server's
                                // call-pocket patch reads these for
                                // '8 Ball Pool' rooms. The dialog has no
                                // picker for them yet, so pool rooms send
                                // the defaults (no venue, 8-only
                                // call-pocket); the server treats missing
                                // values the same. Other games omit them.
                                if (selectedGame == '8 Ball Pool')
                                  'venueId': '',
                                if (selectedGame == '8 Ball Pool')
                                  'gameOptions': const {
                                    'callPocketAllShots': false,
                                  },
                              });
                            },
                      child: creating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Text(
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

  /// Solo Tile Match: the local engine plays a full race against bots
  /// with no room and no server (an empty room code means offline).
  void _playTileMatchSolo(bool isDarkMode) {
    SoundManager.stopMusic();
    Navigator.of(context).push(
      AppRoutes.tileMatchSoloRoute(
        currentLanguage: selectedLanguage,
        isDarkMode: isDarkMode,
      ),
    );
  }

  /// Firebase asks for a fresh sign-in before a password change or an account
  /// delete. One dialog collects the current password for both.
  /// Firebase asks for a fresh sign-in before a password change or an account
  /// delete. C5: the re-authentication branches by provider — password
  /// accounts use the email+password dialog, Google accounts re-authenticate
  /// with Google, phone accounts with a new SMS code. Guest accounts have
  /// no credential to re-authenticate with: the delete flow handles them
  /// separately (delete now, no email link) and the change-password row is
  /// hidden for them.
  Future<bool> _confirmPassword() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    final providers = user.providerData.map((p) => p.providerId).toSet();
    if (providers.contains('password')) {
      return _confirmPasswordWithEmail(user);
    }
    if (providers.contains('google.com')) {
      return _confirmPasswordWithGoogle(user);
    }
    if (providers.contains('phone')) {
      return _confirmPasswordWithPhone(user);
    }
    _showSnackBar(
      _tr(
        'الحساب ده مفيهوش كلمة مرور، اربطه بإيميل الأول',
        'الحساب هذا ما عليه كلمة مرور، اربطه بإيميل أول',
        'This account has no password. Link an email first.',
      ),
    );
    return false;
  }

  Future<bool> _confirmPasswordWithEmail(User user) async {
    final email = user.email;
    if (email == null || email.isEmpty) {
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

  Future<bool> _confirmPasswordWithGoogle(User user) async {
    try {
      if (kIsWeb) {
        await user.reauthenticateWithProvider(GoogleAuthProvider());
      } else {
        final googleUser = await GoogleSignIn(scopes: const ['email']).signIn();
        if (googleUser == null) return false;
        final googleAuth = await googleUser.authentication;
        await user.reauthenticateWithCredential(
          GoogleAuthProvider.credential(
            accessToken: googleAuth.accessToken,
            idToken: googleAuth.idToken,
          ),
        );
      }
      return true;
    } on FirebaseAuthException {
      if (!mounted) return false;
      _showSnackBar(
        _tr(
          'تعذر التأكيد، جرب تاني',
          'ما تم التأكيد، جرّب مرة ثانية',
          'Could not confirm, try again',
        ),
      );
      return false;
    }
  }

  Future<bool> _confirmPasswordWithPhone(User user) async {
    final phone = user.phoneNumber ?? '';
    if (phone.isEmpty) {
      _showSnackBar(
        _tr(
          'الحساب ده مش مربوط برقم تليفون',
          'الحساب هذا ما عليه رقم جوال',
          'This account has no phone number.',
        ),
      );
      return false;
    }
    final verificationIdCompleter = Completer<String>();
    var autoReauthed = false;
    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (PhoneAuthCredential credential) async {
          try {
            await user.reauthenticateWithCredential(credential);
            autoReauthed = true;
          } catch (_) {}
          if (!verificationIdCompleter.isCompleted) {
            verificationIdCompleter.complete('');
          }
        },
        verificationFailed: (FirebaseAuthException e) {
          if (!verificationIdCompleter.isCompleted) {
            verificationIdCompleter.completeError(e);
          }
        },
        codeSent: (String verificationId, int? _) {
          if (!verificationIdCompleter.isCompleted) {
            verificationIdCompleter.complete(verificationId);
          }
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          if (!verificationIdCompleter.isCompleted) {
            verificationIdCompleter.complete(verificationId);
          }
        },
        timeout: const Duration(seconds: 60),
      );
    } on FirebaseAuthException {
      if (!mounted) return false;
      _showSnackBar(
        _tr(
          'تعذر إرسال كود التأكيد، جرب تاني',
          'ما تم إرسال كود التأكيد، جرّب مرة ثانية',
          'Could not send the confirmation code, try again',
        ),
      );
      return false;
    }
    String verificationId;
    try {
      verificationId = await verificationIdCompleter.future;
    } catch (_) {
      if (!mounted) return false;
      _showSnackBar(
        _tr(
          'تعذر إرسال كود التأكيد، جرب تاني',
          'ما تم إرسال كود التأكيد، جرّب مرة ثانية',
          'Could not send the confirmation code, try again',
        ),
      );
      return false;
    }
    if (autoReauthed) return true;
    if (verificationId.isEmpty || !mounted) return false;
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_tr('كود التأكيد', 'كود التأكيد', 'Confirmation code')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(
            labelText: _tr(
              'الكود اللي وصلك على $phone',
              'الكود اللي وصلك على $phone',
              'The code sent to $phone',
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
    if (code == null || code.trim().isEmpty) return false;
    try {
      await user.reauthenticateWithCredential(
        PhoneAuthProvider.credential(
          verificationId: verificationId,
          smsCode: code.trim(),
        ),
      );
      return true;
    } on FirebaseAuthException {
      if (!mounted) return false;
      _showSnackBar(
        _tr(
          'الكود غلط، جرب تاني',
          'الكود غير صحيح، جرّب مرة ثانية',
          'Wrong code, try again',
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
    // L5 / C5: Google and phone accounts have no password to change. Only
    // password accounts reach the change dialog; the others are told to
    // link an email first. Guests never see the row at all.
    final providers = user.providerData.map((p) => p.providerId).toSet();
    if (!providers.contains('password')) {
      _showSnackBar(
        _tr(
          'الحساب ده بيدخل بجوجل أو بالموبايل ومفيهوش كلمة مرور تتغير. اربطه بإيميل الأول عشان يبقى ليه كلمة مرور.',
          'الحساب هذا يدخل بجوجل أو بالجوال وما عليه كلمة مرور تتغير. اربطه بإيميل أول عشان يصير له كلمة مرور.',
          'This account signs in with Google or phone and has no password to change. Link an email first to set one.',
        ),
      );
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

  /// M13: surface a pending deletion in the UI, with a way to cancel it
  /// from Account protection.
  Future<void> _showPendingDeletionBanner() async {
    final uid = widget.firebaseUid;
    if (uid.isEmpty) return;
    final purgeAfter = await AccountDeletion.pendingPurgeAfter(uid);
    if (purgeAfter == null || !mounted) return;
    final date =
        '${purgeAfter.year}-${purgeAfter.month.toString().padLeft(2, '0')}-${purgeAfter.day.toString().padLeft(2, '0')}';
    AppBanner.show(
      context,
      _tr(
        'طلب حذف حسابك اتسجّل: حسابك هيفضل موجود لحد يوم $date، وتقدر تلغيه من حماية الحساب. الحذف بيكمل خلال 30 يوم من طلبك.',
        'تم تسجيل طلب حذف حسابك: يبقى حسابك حتى يوم $date، وتستطيع إلغاءه من حماية الحساب. ويكتمل الحذف خلال 30 يوماً من طلبك.',
        'Your deletion request is recorded: your account stays until $date, and you can cancel it from Account protection. Deletion is completed within 30 days of your request.',
      ),
      type: AppBannerType.warning,
      duration: const Duration(seconds: 8),
    );
  }

  /// Runs when the app opens from the deletion confirmation email link.
  Future<void> _handleDeleteLink() async {
    // M14: the link was already completed at app start (splash) before
    // Home mounted — show the result and sign out here.
    if (AccountDeletion.linkCompletedNotice.value) {
      AccountDeletion.linkCompletedNotice.value = false;
      if (FirebaseAuth.instance.currentUser == null) return;
      _showSnackBar(
        _tr(
          'تم تأكيد حذف الحساب. طلبك اتسجّل: حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول قبلها الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
          'تم تأكيد حذف الحساب. تم تسجيل طلبك: يبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول قبلها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
          'Account deletion confirmed. Your request is recorded: your account stays for a ${AccountDeletion.graceDays}-day grace period, and signing in before then cancels it. Deletion is completed within 30 days of your request.',
        ),
      );
      await widget.onLogout();
      return;
    }
    if (!AccountDeletion.openedFromDeleteLink) return;
    if (FirebaseAuth.instance.currentUser == null) return;
    try {
      final done = await AccountDeletion.completeFromLink();
      if (!done || !mounted) return;
      _showSnackBar(
        _tr(
          'تم تأكيد حذف الحساب. طلبك اتسجّل: حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول قبلها الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
          'تم تأكيد حذف الحساب. تم تسجيل طلبك: يبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول قبلها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
          'Account deletion confirmed. Your request is recorded: your account stays for a ${AccountDeletion.graceDays}-day grace period, and signing in before then cancels it. Deletion is completed within 30 days of your request.',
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
            'لو مسحت الحساب مش هيرجع، وبياناتك هتتمسح ومستواك وعملاتك هيتصرفوا. طلبك هيتسجّل وحسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول فيهم الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
            'إذا حذفت الحساب ما يرجع، وبياناتك بتنحذف ومستواك وعملاتك بتروح. يتم تسجيل طلبك ويبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول فيها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
            'If you delete your account it cannot come back. Your data will be erased and your level and coins are lost. Your request is recorded and your account stays for a ${AccountDeletion.graceDays}-day grace period; signing in during that time cancels the deletion. Deletion is completed within 30 days of your request.',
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
    if (!mounted) return;
    // C5: guests have no email and no password, so the old flow (password
    // re-auth + confirmation email) could never work for them. They get a
    // "delete now" path that needs no email link.
    if (user.isAnonymous) {
      final now = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            _tr('حذف حساب الضيف؟', 'تحذف حساب الضيف؟', 'Delete guest account?'),
          ),
          content: Text(
            _tr(
              'حساب الضيف مفيهوش إيميل، فالطلب هيتسجّل فورًا من غير رابط تأكيد. حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول فيهم الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
              'حساب الضيف ما عليه إيميل، فيتم تسجيل الطلب فوراً بدون رابط تأكيد. يبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول فيها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
              'A guest account has no email, so the request is recorded right away with no confirmation link. Your account stays for a ${AccountDeletion.graceDays}-day grace period; signing in during that time cancels the deletion. Deletion is completed within 30 days of your request.',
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
              child: Text(_tr('احذف دلوقتي', 'احذف الحين', 'Delete now')),
            ),
          ],
        ),
      );
      if (now != true) return;
      try {
        await AccountDeletion.requestDeletionNow(user);
      } catch (_) {
        if (!mounted) return;
        _showSnackBar(
          _tr(
            'تعذر طلب حذف الحساب، جرب تاني',
            'ما تم طلب حذف الحساب، جرّب مرة ثانية',
            'Could not request the deletion, try again',
          ),
        );
        return;
      }
      if (!mounted) return;
      _showSnackBar(
        _tr(
          'تم طلب حذف الحساب. طلبك اتسجّل: حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم، ولو سجّلت دخول الحذف بيتلغي. الحذف بيكمل خلال 30 يوم.',
          'تم طلب حذف الحساب. تم تسجيل طلبك: يبقى حسابك ${AccountDeletion.graceDays} يوماً، وإذا سجّلت دخول ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً.',
          'Account deletion requested. Your request is recorded: your account stays for ${AccountDeletion.graceDays} days, and signing in cancels it. Deletion is completed within 30 days.',
        ),
      );
      await widget.onLogout();
      return;
    }
    // C5: re-authentication branches by provider (Google / phone / password).
    if (!await _confirmPassword()) return;
    final email = user.email ?? '';
    // No email (for example a phone-only account): there is no address to
    // send a link to, so confirm inside the app instead (M14).
    if (email.isEmpty) {
      try {
        await AccountDeletion.requestDeletionNow(user);
      } catch (_) {
        if (!mounted) return;
        _showSnackBar(
          _tr(
            'تعذر تأكيد الحذف، جرب تاني',
            'ما تم تأكيد الحذف، جرّب مرة ثانية',
            'Could not confirm the deletion, try again',
          ),
        );
        return;
      }
      if (!mounted) return;
      _showSnackBar(
        _tr(
          'تم تأكيد حذف الحساب. طلبك اتسجّل: حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول قبلها الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
          'تم تأكيد حذف الحساب. تم تسجيل طلبك: يبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول قبلها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
          'Account deletion confirmed. Your request is recorded: your account stays for a ${AccountDeletion.graceDays}-day grace period, and signing in before then cancels it. Deletion is completed within 30 days of your request.',
        ),
      );
      await widget.onLogout();
      return;
    }
    try {
      await AccountDeletion.sendConfirmationEmail(user);
      if (!mounted) return;
      // M14: the emailed link only works on web. Offer the in-app
      // confirmation right here too, so mobile users can finish the
      // deletion without ever opening the link.
      final choice = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(
            _tr('اتبعتلك إيميل', 'أرسلنا لك إيميل', 'Check your email'),
          ),
          content: Text(
            _tr(
              'بعتنالك رابط على $email. افتح الرابط من نفس المتصفح عشان تأكد حذف الحساب. أو أكّد الحذف من هنا على طول — من غير الرابط مش هيتحذف حاجة.',
              'أرسلنا لك رابط على $email. افتح الرابط من نفس المتصفح عشان تأكد حذف الحساب. أو أكّد الحذف من هنا على طول — بدون الرابط ما بينحذف شي.',
              'We sent a link to $email. Open it in this browser to confirm the deletion. Or confirm the deletion right here instead — nothing is deleted without it.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'confirm_now'),
              child: Text(
                _tr('أكّد الحذف دلوقتي', 'أكّد الحذف الحين', 'Confirm now'),
              ),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, 'ok'),
              child: Text(_tr('تمام', 'تمام', 'OK')),
            ),
          ],
        ),
      );
      if (choice == 'confirm_now' && mounted) {
        try {
          await AccountDeletion.requestDeletionNow(user);
        } catch (_) {
          if (!mounted) return;
          _showSnackBar(
            _tr(
              'تعذر تأكيد الحذف، جرب تاني',
              'ما تم تأكيد الحذف، جرّب مرة ثانية',
              'Could not confirm the deletion, try again',
            ),
          );
          return;
        }
        if (!mounted) return;
        _showSnackBar(
          _tr(
            'تم تأكيد حذف الحساب. طلبك اتسجّل: حسابك هيفضل موجود ${AccountDeletion.graceDays} يوم فترة سماح، ولو سجّلت دخول قبلها الحذف بيتلغي. الحذف بيكمل خلال 30 يوم من طلبك.',
            'تم تأكيد حذف الحساب. تم تسجيل طلبك: يبقى حسابك ${AccountDeletion.graceDays} يوماً فترة سماح، وإذا سجّلت دخول قبلها ينلغي الحذف. ويكتمل الحذف خلال 30 يوماً من طلبك.',
            'Account deletion confirmed. Your request is recorded: your account stays for a ${AccountDeletion.graceDays}-day grace period, and signing in before then cancels it. Deletion is completed within 30 days of your request.',
          ),
        );
        await widget.onLogout();
      }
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
        // KIVOO_SECFIX S2: this writes only the signed-in owner's OWN email
        // into their own users doc (owner writing their own email is
        // legitimate). The doc is now self-only-read by the Firestore rules,
        // so no other player can read this email from here. No other-user
        // email reads exist in this file: profile lookups read username /
        // player_id only.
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
    final user = FirebaseAuth.instance.currentUser;
    final isGuest = user?.isAnonymous ?? false;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AccountProtectionScreen(
          isDarkMode: isDarkMode,
          isArabic: isArabic,
          uid: user?.uid ?? '',
          onLinkEmail: isGuest ? () => _linkEmailToGuest() : null,
          // L5: a guest account has no password — hide the row instead of
          // offering a change-password flow that cannot work.
          onChangePassword: isGuest
              ? null
              : () => _changePassword(isDarkMode, isArabic),
          onDeleteAccount: () => _deleteAccount(isDarkMode, isArabic),
        ),
      ),
    );
  }

  /// The one logout confirmation (m17): the Me tab and the settings dialog
  /// both use it, so logging out always asks first.
  Future<bool> _confirmLogout() async {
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
    return ok == true;
  }

  // KIVOO_SETTINGS_REDESIGN: one shared look for every settings row —
  // a 38px rounded tile with a translucent violet wash and a rounded
  // icon. Look only: no behavior, no background change.
  Widget _settingsIconTile(IconData icon) {
    return Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFFA855F7).withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: const Color(0xFFA855F7).withValues(alpha: 0.22),
          width: 1,
        ),
      ),
      child: Icon(icon, color: KivooTheme.violetLight, size: 20),
    );
  }

  // KIVOO_SETTINGS_REDESIGN: small muted caption above each group of
  // rows, so the panel reads as organized sections.
  Widget _settingsSectionLabel(String text, bool isDark) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: isDark ? Colors.white38 : Colors.black38,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Future<void> _showSettingsDialog(
    BuildContext context,
    bool isDarkMode,
  ) async {
    // Music/SFX state lives in SoundCubit (app root); this dialog reads
    // and toggles it through BlocBuilder below — no temp copies.
    bool tempNotificationsEnabled = await PushService.notificationsEnabled();
    if (!context.mounted) return;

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

            return BlocBuilder<SoundCubit, SoundState>(
              builder: (context, soundState) {
                final sound = context.read<SoundCubit>();
                return Directionality(
              textDirection: selectedLanguage != 'English'
                  ? TextDirection.rtl
                  : TextDirection.ltr,
              child: Dialog(
                // KIVOO_SETTINGS_SPACING: narrower insets than Dialog's
                // 40px default — on phones the panel was squeezed so the
                // rows inside ran out of room and crowded each other.
                // Spacing only: background/elevation/shape untouched.
                insetPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 24,
                ),
                backgroundColor: Colors.transparent,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Container(
                  width: min(MediaQuery.of(context).size.width * 0.92, 420),
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: currentIsDark
                        ? KivooTheme.panelDark.withValues(alpha: 0.65)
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
                        children: [
                          Flexible(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _settingsIconTile(Icons.tune_rounded),
                                const SizedBox(width: 10),
                                Flexible(
                                  child: Text(
                                    _t('settings'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: currentIsDark
                                          ? Colors.white
                                          : Colors.black,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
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

                      // BUG 8 FIX (2026-12-05): the scrollable content used
                      // to sit in a Flexible inside this min-sized Column —
                      // a flex child under an unbounded main-axis constraint
                      // throws the RenderFlex assertion on every build, so
                      // the dialog never opened and the terminal filled with
                      // repeated assertion failures. A ConstrainedBox caps
                      // the height instead; the scroll view handles the rest.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight:
                              MediaQuery.of(context).size.height * 0.7,
                        ),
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
                                // KIVOO_SETTINGS_REDESIGN: two stacked
                                // rows — identity on top, actions below —
                                // so Change username and Logout can never
                                // collide. Spacing fixes kept.
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        CircleAvatar(
                                      backgroundColor: const Color(
                                        0xFF3B1E54,
                                      ).withValues(alpha: 0.8),
                                      child: Icon(
                                        isLoggedIn
                                            ? Icons.how_to_reg_rounded
                                            : Icons.person_rounded,
                                        color: KivooTheme.violetLight,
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
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            softWrap: false,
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
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        if (isLoggedIn)
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              onPressed: () async {
                                                final newName =
                                                    await showUsernameChangeDialog(
                                                      dialogContext,
                                                      uid: widget.firebaseUid,
                                                      currentName: userName,
                                                    );
                                                if (newName != null &&
                                                    mounted) {
                                                  setState(
                                                    () =>
                                                        userName = newName,
                                                  );
                                                  setDialogState(() {});
                                                }
                                              },
                                              icon: const Icon(
                                                Icons.edit_rounded,
                                                size: 14,
                                                color: Color(0xFFA855F7),
                                              ),
                                              label: Text(
                                                _tr(
                                                  'تغيير اسم المستخدم',
                                                  'تغيير اسم المستخدم',
                                                  'Change username',
                                                ),
                                                maxLines: 1,
                                                overflow:
                                                    TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: currentIsDark
                                                      ? Colors.white70
                                                      : Colors.black54,
                                                  fontSize: 12,
                                                  fontWeight:
                                                      FontWeight.w600,
                                                ),
                                              ),
                                              style: OutlinedButton.styleFrom(
                                                side: BorderSide(
                                                  color: const Color(
                                                    0xFFA855F7,
                                                  ).withValues(alpha: 0.5),
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius:
                                                      BorderRadius.circular(
                                                        10,
                                                      ),
                                                ),
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        if (isLoggedIn)
                                          const SizedBox(width: 10),
                                        Expanded(
                                          child: ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: isLoggedIn
                                                  ? Colors.redAccent
                                                        .withValues(
                                                          alpha: 0.8,
                                                        )
                                                  : KivooTheme.glassViolet,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 12,
                                                    vertical: 6,
                                                  ),
                                            ),
                                            onPressed: () async {
                                              if (isLoggedIn) {
                                                // m17: same confirmation as
                                                // the Me tab.
                                                if (!await _confirmLogout()) {
                                                  return;
                                                }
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

                                              // m15: the old branch faked a
                                              // logged-in state with no
                                              // authentication. Go to the real
                                              // login screen instead.
                                              Navigator.pop(dialogContext);
                                              await widget.onLogout();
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
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),

                              const SizedBox(height: 15),
                              // KIVOO_SETTINGS_REDESIGN: grouped sections
                              // with a small caption above each group.
                              _settingsSectionLabel(
                                _tr(
                                  'التفضيلات',
                                  'التفضيلات',
                                  'Preferences',
                                ),
                                currentIsDark,
                              ),
                              // KIVOO_SETTINGS_SPACING: label on its own
                              // line, chips wrap below it — the three chips
                              // never fit beside the label on a phone, so
                              // they clipped it ("Lan_uage").
                              Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _settingsIconTile(
                                        Icons.language_rounded,
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          _t('language'),
                                          maxLines: 1,
                                          overflow:
                                              TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: currentIsDark
                                                ? Colors.white
                                                : Colors.black,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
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
                                    child: Wrap(
                                      spacing: 2,
                                      runSpacing: 4,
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
                                                child: Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    if (isSelected)
                                                      const Icon(
                                                        Icons.check_rounded,
                                                        size: 14,
                                                        color: Colors.white,
                                                      ),
                                                    if (isSelected)
                                                      const SizedBox(
                                                        width: 4,
                                                      ),
                                                    Flexible(
                                                      child: Text(
                                                        lang,
                                                        maxLines: 1,
                                                        overflow:
                                                            TextOverflow
                                                                .ellipsis,
                                                        softWrap: false,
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
                                                  ],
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
                                      _settingsIconTile(
                                        widget.currentThemeMode ==
                                                ThemeMode.system
                                            ? Icons.brightness_auto_rounded
                                            : (currentIsDark
                                                  ? Icons.dark_mode_rounded
                                                  : Icons
                                                        .light_mode_rounded),
                                      ),
                                      const SizedBox(width: 10),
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
                                            IconData modeIcon =
                                                mode == ThemeMode.system
                                                ? Icons.brightness_auto_rounded
                                                : (mode == ThemeMode.dark
                                                      ? Icons.dark_mode_rounded
                                                      : Icons
                                                          .light_mode_rounded);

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
                                                  child: Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        modeIcon,
                                                        size: 14,
                                                        color: isSelected
                                                            ? Colors.white
                                                            : (currentIsDark
                                                                  ? Colors
                                                                        .white60
                                                                  : Colors
                                                                        .black54),
                                                      ),
                                                      const SizedBox(
                                                        width: 4,
                                                      ),
                                                      Flexible(
                                                        child: Text(
                                                          label,
                                                          textAlign:
                                                              TextAlign.center,
                                                          // KIVOO_SETTINGS_SPACING:
                                                          // long labels ("System
                                                          // Default") ellipsize
                                                          // instead of crowding.
                                                          maxLines: 1,
                                                          overflow:
                                                              TextOverflow
                                                                  .ellipsis,
                                                          softWrap: false,
                                                          style: TextStyle(
                                                            color: isSelected
                                                                ? Colors.white
                                                                : (currentIsDark
                                                                      ? Colors
                                                                            .white60
                                                                      : Colors
                                                                            .black54),
                                                            fontWeight: isSelected
                                                                ? FontWeight
                                                                      .bold
                                                                : FontWeight
                                                                      .normal,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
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
                              _settingsSectionLabel(
                                _tr('الصوت', 'الصوت', 'Sound'),
                                currentIsDark,
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      _settingsIconTile(
                                        Icons.music_note_rounded,
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          _t('music'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: currentIsDark
                                                ? Colors.white
                                                : Colors.black,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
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
                                          "${(soundState.musicVolume * 100).round()}%",
                                          style: const TextStyle(
                                            color: KivooTheme.violetLight,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  IconButton(
                                    onPressed: () => sound.toggleMute(),
                                    icon: Icon(
                                      soundState.musicVolume > 0
                                          ? Icons.volume_up_rounded
                                          : Icons.volume_off_rounded,
                                      color: KivooTheme.violetLight,
                                    ),
                                  ),
                                ],
                              ),
                              SliderTheme(
                                data: SliderThemeData(
                                  activeTrackColor: KivooTheme.violet,
                                  inactiveTrackColor: currentIsDark
                                      ? Colors.white12
                                      : Colors.black12,
                                  thumbColor: KivooTheme.violetLight,
                                  overlayColor: const Color(
                                    0xFFA855F7,
                                  ).withValues(alpha: 0.2),
                                  trackHeight: 4,
                                ),
                                child: Slider(
                                  // BUG 8 FIX: the Slider asserts
                                  // 0.0 <= value <= 1.0 on every build — a
                                  // stale out-of-range stored volume broke
                                  // the whole dialog. Clamped here too, so
                                  // even a bad value can never break it.
                                  value: soundState.musicVolume.clamp(0.0, 1.0),
                                  min: 0.0,
                                  max: 1.0,
                                  onChanged: sound.setMusicVolume,
                                ),
                              ),

                              const SizedBox(height: 10),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      _settingsIconTile(
                                        Icons.graphic_eq_rounded,
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          _t('sound_fx'),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: currentIsDark
                                                ? Colors.white
                                                : Colors.black,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  KivooAnimatedSwitch(
                                    width: 76,
                                    height: 38,
                                    value: soundState.sfxEnabled,
                                    onChanged: sound.setSfxEnabled,
                                  ),
                                ],
                              ),

                              const SizedBox(height: 10),
                              // M15: notifications on/off, persisted.
                              // Off deletes this device's FCM token; on
                              // re-registers it.
                              _settingsSectionLabel(
                                _tr('عام', 'عام', 'General'),
                                currentIsDark,
                              ),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      _settingsIconTile(
                                        Icons.notifications_rounded,
                                      ),
                                      const SizedBox(width: 10),
                                      Flexible(
                                        child: Text(
                                          _tr(
                                            'الإشعارات',
                                            'الإشعارات',
                                            'Notifications',
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: currentIsDark
                                                ? Colors.white
                                                : Colors.black,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  KivooAnimatedSwitch(
                                    width: 76,
                                    height: 38,
                                    value: tempNotificationsEnabled,
                                    onChanged: (val) async {
                                      setDialogState(() {
                                        tempNotificationsEnabled = val;
                                      });
                                      await PushService.setNotificationsEnabled(
                                        val,
                                        uid: widget.firebaseUid,
                                      );
                                      if (val) {
                                        await PushService.start(
                                          widget.firebaseUid,
                                        );
                                      }
                                    },
                                  ),
                                ],
                              ),

                              Divider(
                                height: 24,
                                color: currentIsDark
                                    ? Colors.white12
                                    : Colors.black12,
                              ),
                              // M18: privacy policy, terms and support.
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                  TextButton(
                                    onPressed: () async {
                                      await AppLinks.open(
                                        AppLinks.privacyPolicy,
                                      );
                                    },
                                    child: Text(
                                      _tr(
                                        'سياسة الخصوصية',
                                        'سياسة الخصوصية',
                                        'Privacy policy',
                                      ),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () async {
                                      await AppLinks.open(
                                        AppLinks.termsOfService,
                                      );
                                    },
                                    child: Text(
                                      _tr(
                                        'شروط الاستخدام',
                                        'شروط الاستخدام',
                                        'Terms of service',
                                      ),
                                      style: const TextStyle(fontSize: 12),
                                    ),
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
                );
              },
            );
          },
        );
      },
    );
  }
}

/// Full page that groups the security actions: change password and delete account.
/// Also shows a pending deletion (M13, with a Cancel option) and the blocked
/// users list (m18, wired to the existing unblockUser).


class KivooErrorFallback extends StatelessWidget {
  const KivooErrorFallback({super.key, required this.details});

  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFF040307),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'Kivoo hit an error while drawing this screen.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  details.exceptionAsString(),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Reload the page to try again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                ),
                // CRASH DIAGNOSIS (2026-12-15): the first stack frames,
                // small and selectable, so a phone screenshot of this
                // screen names the exact call site. The full stack is
                // already reported to Firestore app_errors/guest_errors;
                // this is the fallback for when that write cannot land
                // (e.g. the crash happens before Firebase init settles,
                // which is precisely the recurring case).
                if ((details.stack?.toString() ?? '').isNotEmpty) ...[
                  const SizedBox(height: 16),
                  SelectableText(
                    details.stack!
                        .toString()
                        .split('\n')
                        .take(6)
                        .join('\n'),
                    textAlign: TextAlign.left,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 9,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}



// KIVOO_APP_CHECK: بيمنع أي حد بره التطبيق من استخدام مشروع Firebase بتاعنا.
// على الموبايل بيشتغل بـ Play Integrity / App Attest. على الويب محتاج
// reCAPTCHA Enterprise site key من Firebase Console -> App Check؛ سيبها فاضية
// لحد ما تتسجل، وساعتها الويب هيبدأ ياخد توكنات من غير أي تغيير تاني.
// الإنفاذ (Enforce) في الكونسول لسه مقفول: الكود ده بيسجل بس ومش بيمنع حاجة.
const String kAppCheckWebSiteKey = '6LdPZjwuAAAAAIFHdQTF6thAYauLjPeyqp01QLEr';

Future<void> _activateAppCheck() async {
  try {
    if (kIsWeb) {
      if (kAppCheckWebSiteKey.isEmpty) return;
      await FirebaseAppCheck.instance.activate(
        webProvider: ReCaptchaEnterpriseProvider(kAppCheckWebSiteKey),
      );
      return;
    }
    await FirebaseAppCheck.instance.activate(
      androidProvider:
          kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
      appleProvider: kDebugMode
          ? AppleProvider.debug
          : AppleProvider.appAttestWithDeviceCheckFallback,
    );
  } catch (e) {
    // App Check must never stop the app from starting.
    debugPrint('App Check activation failed: ' + e.toString());
  }
}

