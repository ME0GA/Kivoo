import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Account deletion with a grace period.
///
/// Deleting an account never removes anything right away. The player confirms
/// with the password and with a link sent to the account email. Then the user
/// document gets `deletionRequestedAt` and `deletionPurgeAfter` (14 days
/// later). The server purges accounts past that date. Signing in again inside
/// the 14 days cancels the deletion.
class AccountDeletion {
  AccountDeletion._();

  static const int graceDays = 14;

  /// Set when a sign-in cancelled a pending deletion; the home screen shows
  /// the banner and clears it.
  static final ValueNotifier<bool> cancelledNotice = ValueNotifier<bool>(false);
  static const String _marker = 'kivooDelete';

  /// Where the email link brings the player back to. Web only for now.
  static const String continueUrl = 'https://kivoo-kivoo.web.app/?$_marker=1';

  /// Sends the confirmation link to the signed-in account email.
  static Future<void> sendConfirmationEmail(User user) async {
    final email = user.email ?? '';
    if (email.isEmpty) {
      throw FirebaseAuthException(code: 'invalid-email');
    }
    await FirebaseAuth.instance.sendSignInLinkToEmail(
      email: email,
      actionCodeSettings: ActionCodeSettings(
        url: continueUrl,
        handleCodeInApp: true,
      ),
    );
  }

  /// True when the app was opened from the deletion confirmation link.
  static bool get openedFromDeleteLink {
    if (!kIsWeb) return false;
    final link = Uri.base.toString();
    if (!link.contains(_marker)) return false;
    try {
      return FirebaseAuth.instance.isSignInWithEmailLink(link);
    } catch (_) {
      return false;
    }
  }

  static bool _linkHandled = false;

  /// Confirms the link for the signed-in account and records the deletion
  /// request. Returns false when there is nothing to do or the link is not
  /// valid for this account (used, expired, other account).
  static Future<bool> completeFromLink() async {
    if (_linkHandled) return false;
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email ?? '';
    if (user == null || email.isEmpty) return false;
    _linkHandled = true;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credentialWithLink(
        email: email,
        emailLink: Uri.base.toString(),
      ),
    );
    await FirebaseFirestore.instance.collection('users').doc(user.uid).set({
      'deletionRequestedAt': FieldValue.serverTimestamp(),
      'deletionPurgeAfter': Timestamp.fromDate(
        DateTime.now().toUtc().add(const Duration(days: graceDays)),
      ),
    }, SetOptions(merge: true));
    return true;
  }

  /// Called after a sign-in. When the account was waiting to be deleted, the
  /// request is removed and true is returned so the app can tell the player.
  static Future<bool> cancelIfPending(String uid) async {
    if (uid.isEmpty) return false;
    try {
      final ref = FirebaseFirestore.instance.collection('users').doc(uid);
      final doc = await ref.get();
      final data = doc.data();
      if (data == null || data['deletionRequestedAt'] == null) return false;
      await ref.update({
        'deletionRequestedAt': FieldValue.delete(),
        'deletionPurgeAfter': FieldValue.delete(),
      });
      return true;
    } catch (_) {
      return false;
    }
  }
}
