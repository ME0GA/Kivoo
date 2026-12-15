import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/startup_init.dart';

/// Who is signed in, as Cubit state — step 3 of the incremental Cubit
/// adoption (2026-12-11), alongside the pool profile.
///
/// This Cubit OBSERVES auth; it does not own the sign-in actions.
/// Kivoo's auth flows are delicate and proven (guest persistence with
/// soft logout, the Google redirect restore, the splash gate), so
/// signing in and out stays in FirebaseAuthService and the screens
/// that drive it. What moves here is the display state: which account
/// is signed in, through which providers — so account rows (the pool
/// settings ACCOUNT section) update live when a sign-in or link
/// completes, instead of showing whatever was true when the screen
/// loaded.
///
/// Provided at the app root with the other app-wide Cubits. Guarded for
/// environments without a Firebase app (widget tests): no app reads as
/// signed out, exactly as the settings screen treated it before.
class AuthState {
  const AuthState({
    this.signedIn = false,
    this.uid,
    this.email,
    this.googleEmail = '',
    this.isAnonymous = false,
    this.providers = const <String>{},
  });

  final bool signedIn;
  final String? uid;
  final String? email;

  /// The Google provider's email when linked (falls back to [email]),
  /// matching what the account rows displayed before.
  final String googleEmail;
  final bool isAnonymous;

  /// Provider ids on the account ('google.com', 'facebook.com',
  /// 'password', 'phone', ...).
  final Set<String> providers;

  bool get googleLinked => providers.contains('google.com');
  bool get facebookLinked => providers.contains('facebook.com');

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AuthState &&
          signedIn == other.signedIn &&
          uid == other.uid &&
          email == other.email &&
          googleEmail == other.googleEmail &&
          isAnonymous == other.isAnonymous &&
          providers.length == other.providers.length &&
          providers.containsAll(other.providers);

  @override
  int get hashCode => Object.hash(
    signedIn,
    uid,
    email,
    googleEmail,
    isAnonymous,
    Object.hashAllUnordered(providers),
  );
}

class AuthCubit extends Cubit<AuthState> {
  AuthCubit() : super(const AuthState()) {
    // CRASH FIX (2026-12-15): this Cubit is created synchronously in
    // MaterialApp.builder on the very first frame, BEFORE the background
    // Firebase init settles. Touching FirebaseAuth in the constructor
    // therefore raced initializeApp: on a slow phone the auth delegate
    // can be half-registered, and the JS-interop conversion throws
    // "Null check operator used on a null value" inside the root build,
    // which replaces the whole app with the error fallback (guest,
    // real account and incognito alike; fast browsers never hit the
    // window). Wait for init to settle first — the same gate the
    // session restore uses. `done` also completes in tests, where
    // StartupInit never starts, so tests still subscribe (and land in
    // the catch below, signed out, as before). This also fixes the
    // side-effect bug where a pre-init throw left this Cubit signed
    // out forever because it never re-attached.
    StartupInit.instance.done.then((_) {
      if (!isClosed) _subscribe();
    });
  }

  StreamSubscription<User?>? _subscription;

  static AuthState _fromUser(User? user) {
    if (user == null) return const AuthState();
    var googleEmail = user.email ?? '';
    for (final info in user.providerData) {
      if (info.providerId == 'google.com' && (info.email ?? '').isNotEmpty) {
        googleEmail = info.email!;
        break;
      }
    }
    return AuthState(
      signedIn: true,
      uid: user.uid,
      email: user.email,
      googleEmail: googleEmail,
      isAnonymous: user.isAnonymous,
      providers: <String>{
        for (final info in user.providerData) info.providerId,
      },
    );
  }

  void _subscribe() {
    try {
      final auth = FirebaseAuth.instance;
      // Seed synchronously so the first frame already knows, then keep
      // following the stream (sign-in, sign-out, provider linking).
      emit(_fromUser(auth.currentUser));
      _subscription = auth.authStateChanges().listen(
        (user) {
          if (!isClosed) emit(_fromUser(user));
        },
        onError: (_) {
          // A stream error must never take the app down; the last known
          // state stands.
        },
      );
    } catch (_) {
      // No Firebase app (widget tests): signed out, as before.
    }
  }

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
