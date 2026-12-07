import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// What the guest button does with the session that is already signed
/// in. The decision is a pure function of two booleans (see
/// [FirebaseAuthService.guestSignInAction]) so it is unit-testable
/// without a Firebase backend — the app reads the static
/// `FirebaseAuth.instance` everywhere, and no Firebase mocks exist in
/// dev_dependencies.
enum GuestSignInAction {
  /// A soft-logged-out (or still signed-in) guest is already here:
  /// return the SAME account. Do not sign out, do not create a new one.
  reuseCurrentGuest,

  /// A Google/phone/email user is signed in: leave that session first,
  /// then create a FRESH guest (the KIVOO_FRESH_GUEST intent).
  signOutThenFreshGuest,

  /// Nobody is signed in (fresh install, real logout): create a fresh
  /// guest.
  freshGuest,
}

class FirebaseAuthService {
  static const String _webClientId =
      '419256001992-ojct6n6rsvbcng58encs5ik2dtsqugt0.apps.googleusercontent.com';

  static final FirebaseAuth _auth = FirebaseAuth.instance;
  static final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: ['email'],
    clientId: kIsWeb ? _webClientId : null,
  );

  /// Sends Firebase's own password-reset email. No email provider or domain is
  /// needed, and it works for any address the account uses.
  static Future<void> sendPasswordResetEmail(String email) async {
    await _auth.sendPasswordResetEmail(email: email.trim());
  }

  static Future<User?> registerWithEmailAndPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );

      final user = credential.user;
      if (user != null &&
          displayName != null &&
          displayName.trim().isNotEmpty) {
        await user.updateDisplayName(displayName.trim());
        await user.reload();
      }

      return _auth.currentUser ?? user;
    } catch (e, st) {
      debugPrint('Email registration failed: $e');
      debugPrint('$st');
      rethrow;
    }
  }

  static Future<User?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      return credential.user;
    } catch (e, st) {
      debugPrint('Email sign-in failed: $e');
      debugPrint('$st');
      rethrow;
    }
  }

  /// KIVOO_GOOGLE_REDIRECT: true when the last [signInWithGoogle] call
  /// started a web redirect instead of returning a user. The page navigates
  /// away at that point, so the caller must not treat the null result as a
  /// cancelled sign-in.
  static bool googleRedirectStarted = false;

  /// Phones and tablets cannot run the Google popup reliably: some browsers
  /// block it, and the browser built into WhatsApp, Instagram or Facebook
  /// kills it outright. That left a brand-new player stuck on the login page
  /// after the Google registration had already completed. Firebase's own
  /// guidance is that the redirect flow is preferred on mobile devices, so
  /// mobile web takes the redirect and desktop keeps the popup.
  static bool get webUsesGoogleRedirect {
    if (!kIsWeb) return false;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return true;
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return false;
    }
  }

  /// Collects the result of a web Google redirect after the browser comes
  /// back. Safe to call on every start: with no pending redirect it returns
  /// null and changes nothing.
  static Future<User?> completeGoogleRedirect() async {
    if (!kIsWeb) return null;
    try {
      final credential = await _auth.getRedirectResult();
      return credential.user;
    } catch (e, st) {
      debugPrint('Google redirect sign-in failed: $e');
      debugPrint('$st');
      rethrow;
    }
  }

  static Future<User?> signInWithGoogle() async {
    try {
      googleRedirectStarted = false;
      if (kIsWeb) {
        final googleProvider = GoogleAuthProvider();
        googleProvider.addScope('email');
        googleProvider.setCustomParameters({'prompt': 'select_account'});

        // GOOGLE SIGN-IN FIX (2026-12-07): popup first on every web
        // browser, phones included. The redirect flow hands its result
        // back through the authDomain (kivoo-kivoo.firebaseapp.com), and
        // a browser that blocks cross-site storage drops it: the page
        // returns, getRedirectResult finds nothing, no error is raised,
        // and the player lands on the login screen signed out. That is
        // the silent Google failure on phones. The popup returns the
        // result through the window instead, so nothing cross-site is
        // read, and the flow stays on the app's own origin.
        try {
          final userCredential = await _auth.signInWithPopup(googleProvider);
          return userCredential.user;
        } on FirebaseAuthException catch (e) {
          // Only a browser that will not open a popup still needs the
          // redirect. Everything else (cancelled, network, blocked
          // account) is reported to the caller unchanged.
          final needsRedirect = e.code == 'popup-blocked' ||
              e.code == 'operation-not-supported-in-this-environment';
          if (!needsRedirect) rethrow;
          googleRedirectStarted = true;
          await _auth.signInWithRedirect(googleProvider);
          return null;
        }
      }

      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
      if (googleUser == null) return null;

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      final userCredential = await _auth.signInWithCredential(credential);
      return userCredential.user;
    } catch (e, st) {
      debugPrint('Google sign-in failed: $e');
      debugPrint('$st');
      rethrow;
    }
  }

  static Future<void> verifyPhoneNumber({
    required String phoneNumber,
    required void Function(String verificationId, int? resendToken) codeSent,
    required void Function(FirebaseAuthException exception) verificationFailed,
    required void Function(String verificationId) codeAutoRetrievalTimeout,
    required void Function(User user) verificationCompleted,
    int? forceResendingToken,
  }) async {
    try {
      await _auth.verifyPhoneNumber(
        phoneNumber: phoneNumber.trim(),
        verificationCompleted: (PhoneAuthCredential credential) async {
          final userCredential = await _auth.signInWithCredential(credential);
          if (userCredential.user != null) {
            verificationCompleted(userCredential.user!);
          }
        },
        verificationFailed: verificationFailed,
        codeSent: codeSent,
        codeAutoRetrievalTimeout: codeAutoRetrievalTimeout,
        timeout: const Duration(seconds: 60),
        forceResendingToken: forceResendingToken,
      );
    } catch (e, st) {
      debugPrint('Phone verification failed: $e');
      debugPrint('$st');
      rethrow;
    }
  }

  static Future<User?> signInWithPhoneCredential(
    PhoneAuthCredential credential,
  ) async {
    final userCredential = await _auth.signInWithCredential(credential);
    return userCredential.user;
  }

  static Future<void> signOut() async {
    await _googleSignIn.signOut();
    await _auth.signOut();
  }

  /// Pure decision table for the guest button. Drives
  /// [signInAnonymously]; tested in test/guest_persistence_test.dart.
  static GuestSignInAction guestSignInAction({
    required bool hasCurrentUser,
    required bool currentIsAnonymous,
  }) {
    if (hasCurrentUser && currentIsAnonymous) {
      return GuestSignInAction.reuseCurrentGuest;
    }
    if (hasCurrentUser) {
      return GuestSignInAction.signOutThenFreshGuest;
    }
    return GuestSignInAction.freshGuest;
  }

  /// Whether logout must keep the Firebase session alive (soft logout):
  /// only for an anonymous guest. A non-guest logout is always a real
  /// sign-out. Pure, so it is unit-testable; used by `MyApp._logout`.
  static bool useSoftLogout({
    required bool hasCurrentUser,
    required bool currentIsAnonymous,
  }) =>
      hasCurrentUser && currentIsAnonymous;

  /// GUEST PERSISTENCE (2026-12-06): clears the Google plugin session
  /// (so a later Google sign-in still shows the account chooser) but
  /// deliberately does NOT call `_auth.signOut()`. Firebase anonymous
  /// auth cannot re-authenticate as a previous UID after signOut — the
  /// credential lives only in the SDK's persisted session — so a guest
  /// logout must keep the session alive for the guest button to return
  /// the SAME account. Deleting the app wipes the SDK session, so a
  /// reinstall still starts a brand-new guest.
  static Future<void> signOutKeepingGuestSession() async {
    await _googleSignIn.signOut();
  }

  static Future<User?> signInAnonymously() async {
    // GUEST PERSISTENCE (2026-12-06): the guest button returns the
    // SAME guest when one is already signed in (including a
    // soft-logged-out guest whose Firebase session is still alive) —
    // same UID, same coins, same username. The old KIVOO_FRESH_GUEST
    // behaviour (sign out first, always create a new guest) survives
    // only for NON-anonymous sessions: a Google/phone/email user
    // tapping guest still gets a fresh guest, never lands in their
    // own account. With nobody signed in, a fresh guest is created
    // (fresh install, real logout, or app deleted + reinstalled).
    switch (guestSignInAction(
      hasCurrentUser: _auth.currentUser != null,
      currentIsAnonymous: _auth.currentUser?.isAnonymous ?? false,
    )) {
      case GuestSignInAction.reuseCurrentGuest:
        return _auth.currentUser;
      case GuestSignInAction.signOutThenFreshGuest:
        await _auth.signOut();
        break;
      case GuestSignInAction.freshGuest:
        break;
    }
    final userCredential = await _auth.signInAnonymously();
    return userCredential.user;
  }
}

