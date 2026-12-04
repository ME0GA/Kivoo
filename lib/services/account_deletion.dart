import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// Account deletion with a grace period.
///
/// Deleting an account never removes anything right away. The player confirms
/// (with a fresh sign-in, and — for email accounts — a link sent to the
/// account email, or an in-app confirmation). Then the user document gets
/// `deletionRequestedAt` and `deletionPurgeAfter` (14 days later). Signing
/// in again inside the 14 days cancels the deletion.
///
/// M13 — HONEST PARTIAL FIX: the 14-day purge itself is NOT implemented in
/// this repo. Nothing here deletes the Auth user or the user document after
/// the grace period: there is no Cloud Function, server job, or Firestore
/// rule that purges flagged accounts, and this Flutter repo cannot create
/// one. Until the server-side purge job exists, flagged accounts sit in
/// Firestore past their purge date. The UI now surfaces the pending state
/// ([pendingPurgeAfter]) with a Cancel option, and the privacy policy
/// (web/privacy.html) says the same. What is still required: a server job
/// (Cloud Function / scheduled job) that deletes the Auth user and the user
/// document when `deletionPurgeAfter` has passed.
class AccountDeletion {
  AccountDeletion._();

  static const int graceDays = 14;

  /// Set when a sign-in cancelled a pending deletion; the home screen shows
  /// the banner and clears it.
  static final ValueNotifier<bool> cancelledNotice = ValueNotifier<bool>(false);

  /// Set when a deletion link was completed at app start (before the home
  /// screen mounted); the home screen shows the confirmation and signs out.
  static final ValueNotifier<bool> linkCompletedNotice = ValueNotifier<bool>(
    false,
  );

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
  /// Web only: on mobile the emailed link cannot complete deletion in-app
  /// (no App Links plugin is wired yet), so mobile users confirm inside
  /// the app instead — see [requestDeletionNow].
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

  /// The purge date of a pending deletion request, or null when the account
  /// is not waiting to be deleted. The UI shows this with a Cancel option.
  static Future<DateTime?> pendingPurgeAfter(String uid) async {
    if (uid.isEmpty) return null;
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();
      final raw = doc.data()?['deletionPurgeAfter'];
      if (raw is Timestamp) return raw.toDate();
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Records a deletion request for [uid]: the flags the (still missing,
  /// see the class doc) server purge job reads.
  static Future<void> _recordDeletionRequest(String uid) async {
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'deletionRequestedAt': FieldValue.serverTimestamp(),
      'deletionPurgeAfter': Timestamp.fromDate(
        DateTime.now().toUtc().add(const Duration(days: graceDays)),
      ),
    }, SetOptions(merge: true));
  }

  /// Confirms a deletion inside the app, without the email link. Call this
  /// only after the player has just re-authenticated in-app (the delete
  /// flow does that first) — the fresh sign-in IS the confirmation. This
  /// is the path that works on mobile, where the emailed link cannot
  /// complete deletion. Guest accounts (no email at all) use this too.
  static Future<void> requestDeletionNow(User user) async {
    await _recordDeletionRequest(user.uid);
  }

  /// Confirms the link for the signed-in account and records the deletion
  /// request. Returns false when there is nothing to do or the link is not
  /// valid for this account (used, expired, other account). A failed attempt
  /// can be retried: the link is only marked handled after a successful
  /// re-authentication.
  static Future<bool> completeFromLink() async {
    if (_linkHandled) return false;
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email ?? '';
    if (user == null || email.isEmpty) return false;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credentialWithLink(
        email: email,
        emailLink: Uri.base.toString(),
      ),
    );
    _linkHandled = true;
    await _recordDeletionRequest(user.uid);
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
