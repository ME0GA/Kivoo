import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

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

        if (webUsesGoogleRedirect) {
          // The page leaves for Google here and comes back signed in;
          // [completeGoogleRedirect] picks the result up on the next start.
          // There is no user to return on this page.
          googleRedirectStarted = true;
          await _auth.signInWithRedirect(googleProvider);
          return null;
        }

        final userCredential = await _auth.signInWithPopup(googleProvider);
        return userCredential.user;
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

  static Future<User?> signInAnonymously() async {
    // KIVOO_FRESH_GUEST: Firebase returns the session that is
    // already signed in instead of creating a new account, so the
    // guest button landed in whatever test account the browser
    // still had. A guest is a fresh guest: leave the old session
    // first, then sign in anonymously.
    if (_auth.currentUser != null) {
      await _auth.signOut();
    }
    final userCredential = await _auth.signInAnonymously();
    return userCredential.user;
  }
}

