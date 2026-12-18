import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import 'firebase_options.dart';

/// KIVOO_SPEED (K2/K7): the app used to await Firebase init (up to 12s) and
/// SoundManager init (up to 5s) BEFORE the first frame, so a slow network
/// meant up to ~17s of nothing on screen. Now `runApp` runs first and this
/// runs in the background.
///
/// Nothing in the app may touch Firebase before [firebaseReady] fires: the
/// home content stays behind a branded shell in `MyApp` until [settled]
/// fires, and `_restorePersistedSession` awaits [done] before reading
/// `FirebaseAuth.instance`. In tests (where `start()` is never called) the
/// gate is open — see `MyApp` — so widget tests are unaffected.
///
/// [done] completes when Firebase init settles (ready or failed), never
/// later: App Check / sound init run after it via [afterFirebase] and never
/// gate the first frame either.
class StartupInit {
  StartupInit._();

  /// Finite Firestore offline-cache cap (50 MB). The old unlimited cache
  /// could grow without bound on low-storage phones; 50 MB still holds
  /// far more profile/chat docs than the app re-reads, and Firestore
  /// evicts least-recently-used docs past the cap.
  static const int firestoreCacheSizeBytes = 50 * 1024 * 1024;

  static final StartupInit instance = StartupInit._();

  /// True once `Firebase.initializeApp` has succeeded and the Firestore
  /// settings below are applied.
  final ValueNotifier<bool> firebaseReady = ValueNotifier<bool>(false);

  /// True once Firebase init has settled, successfully or not. The app
  /// content renders when this fires; on failure the app still renders
  /// (same as the old behaviour — Firebase calls then fail the way they
  /// always did when init failed).
  final ValueNotifier<bool> settled = ValueNotifier<bool>(false);

  bool get started => _started;

  bool _started = false;
  Future<void>? _done;
  Future<void> Function()? _afterFirebase;

  /// Completes when Firebase init settles (ready or failed), never later.
  ///
  /// GOOGLE SIGN-IN LOOP ROOT CAUSE (2026-12-06): `_MyAppState.initState`
  /// reads `done` BEFORE `_runApp` calls `start()`, so the old
  /// `_done ?? Future.value()` returned an already-completed future and
  /// the session restore ran BEFORE `Firebase.initializeApp` — every
  /// `FirebaseAuth` touch threw, the Google redirect result was never
  /// collected, and the rescue listener never attached, so every return
  /// from Google landed on the login page. A pre-start read now waits
  /// one event-loop turn first: `start()` runs synchronously right after
  /// `runApp`, so `_done` is the real init future by then, and this
  /// awaits it. When `start()` is never called (tests) the fallback
  /// still completes immediately, so this never hangs.
  Future<void> get done {
    final inFlight = _done;
    if (inFlight != null) return inFlight;
    return Future<void>.delayed(Duration.zero).then(
      (_) => _done ?? Future<void>.value(),
    );
  }

  /// Starts the background init. Safe to call twice; the second call is a
  /// no-op returning the same future. [afterFirebase] runs (unawaited)
  /// after Firebase settles — App Check activation and SoundManager init
  /// live there, so neither can delay the first frame.
  Future<void> start({Future<void> Function()? afterFirebase}) {
    if (_started) return _done ?? Future<void>.value();
    _started = true;
    _afterFirebase = afterFirebase;
    _done = _init();
    return _done!;
  }

  Future<void> _init() async {
    try {
      if (kIsWeb) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.web,
        ).timeout(const Duration(seconds: 12));
      } else {
        await Firebase.initializeApp().timeout(const Duration(seconds: 12));
      }
      // KIVOO_SPEED (K7): persistence + cache size, set BEFORE the first
      // Firestore use anywhere (this runs before any screen renders, and
      // changing settings after first use throws). Persistence keeps reads
      // working offline and serves repeat visits from the local cache.
      // KIVOO_SCALE: the cache is capped at [firestoreCacheSizeBytes]
      // instead of unlimited, so it cannot grow without bound on
      // low-storage phones; Firestore evicts LRU docs past the cap.
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: firestoreCacheSizeBytes,
      );
      firebaseReady.value = true;
    } catch (e) {
      debugPrint('StartupInit: Firebase init failed: $e');
    } finally {
      settled.value = true;
    }
    final hook = _afterFirebase;
    if (hook != null) {
      unawaited(
        hook().catchError((Object e) {
          debugPrint('StartupInit: post-Firebase init failed: $e');
        }),
      );
    }
  }
}
