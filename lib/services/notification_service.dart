import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'firebase_database_service.dart';
import '../../utils/kivoo_log.dart';

/// The in-app notification centre. Every entry is a document under
/// `users/{uid}/notifications`, which the player reads and clears themselves.
///
/// This is the free route: it needs no Cloud Functions and no paid plan, and it
/// works the same on web and Android. The catch, which is worth knowing: the
/// entry is written when something happens (a friend request, an invite, a
/// message) and it shows up the next time the app is open or comes back to the
/// foreground. Nothing is pushed to a phone whose app is closed - that needs
/// Firebase Cloud Messaging, and on iPhone a paid Apple developer account.
class NotificationService {
  NotificationService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static const String collection = 'notifications';

  /// KIVOO_SECFIX (S4): the only kinds the app itself ever sends. Anything
  /// else is dropped here, before the write — a forged/unknown kind never
  /// reaches the bell, so [_open] in the notifications screen never has to
  /// act on it. Matches the kinds sent from chat, invites and friend flows:
  /// 'message', 'invite', 'friend_request', 'friend_accept'.
  static const Set<String> knownKinds = <String>{
    'message',
    'invite',
    'friend_request',
    'friend_accept',
  };

  /// KIVOO_SECFIX (S4/S8): voice rooms use 4-8 digit codes, game rooms use
  /// exactly 6. A room_code that does not look like either is stripped, so
  /// the entry can never carry a victim into an attacker's room.
  static final RegExp roomCodePattern = RegExp(r'^\d{4,8}$');

  /// KIVOO_SECFIX (S8): identical bell entries (same recipient, kind,
  /// sender, title, body, room and chat) are written at most once every
  /// 10s, so a burst cannot flood a bell. The map is bounded and cleared
  /// when it grows past 500 keys.
  static final Map<String, DateTime> _lastIdenticalAt = <String, DateTime>{};
  static const Duration identicalCooldown = Duration(seconds: 10);

  /// How many entries the app keeps in view.
  static const int pageSize = 60;

  /// Writes one entry into [toUid]'s own list. Called by whoever caused the
  /// event (the sender of an invite or a message), so it never needs a server.
  static Future<void> send({
    required String toUid,
    required String kind,
    required String title,
    required String body,
    String fromUid = '',
    String fromName = '',
    String roomCode = '',
    String chatId = '',
  }) async {
    if (toUid.isEmpty) return;
    // KIVOO_SECFIX (S4): unknown kinds are dropped — see [knownKinds].
    final cleanKind = kind.trim();
    if (!knownKinds.contains(cleanKind)) return;
    final me = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (toUid == me) return;
    // KIVOO_SECFIX (S16): the sender-supplied title/body go through the
    // shared sanitizer (control/bidi marks stripped) and are capped, so a
    // forged entry cannot smuggle display tricks into the bell. NOTE: the
    // embedded from_name is still untrusted — screens must prefer the
    // username resolved from users/{from_uid} (S5) and treat from_name as
    // an unverified fallback.
    final cleanTitle = cleanText(title, maxLength: 120);
    final cleanBody = cleanText(body, maxLength: 500);
    // KIVOO_SECFIX (S4): a malformed room_code is stripped, not stored.
    final cleanRoomCode = roomCode.trim();
    final storedRoomCode =
        roomCodePattern.hasMatch(cleanRoomCode) ? cleanRoomCode : '';
    final dedupeKey =
        '$toUid|$cleanKind|${fromUid.isEmpty ? me : fromUid}|$cleanTitle|$cleanBody|$storedRoomCode|${chatId.trim()}';
    final lastIdentical = _lastIdenticalAt[dedupeKey];
    if (lastIdentical != null &&
        DateTime.now().difference(lastIdentical) < identicalCooldown) {
      return;
    }
    if (_lastIdenticalAt.length > 500) _lastIdenticalAt.clear();
    _lastIdenticalAt[dedupeKey] = DateTime.now();
    try {
      await _db
          .collection('users')
          .doc(toUid)
          .collection(collection)
          .add(<String, dynamic>{
            'kind': cleanKind,
            'title': cleanTitle,
            'body': cleanBody,
            'from_uid': fromUid.isEmpty ? me : fromUid,
            'from_name': fromName.trim(),
            'room_code': storedRoomCode,
            'chat_id': chatId.trim(),
            'read': false,
            'created_at': FieldValue.serverTimestamp(),
          });
    } catch (e) {
      kivooLogError('NotificationService.send', e);
      // A missed bell entry must never break the action that caused it.
    }
  }

  /// The newest entries first. The home screen listens to this to draw the
  /// unread badge.
  static Stream<List<Map<String, dynamic>>> stream(String uid) {
    if (uid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .orderBy('created_at', descending: true)
        .limit(pageSize)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList(),
        );
  }

  /// A page of notifications beyond the live first page in [stream].
  /// Pass the returned `lastDoc` back as [startAfter] for the next page.
  /// Same single-field order as the stream, so no new index is needed.
  static Future<NotificationPage> page(
    String uid, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = pageSize,
  }) async {
    if (uid.isEmpty) {
      return const NotificationPage(
        rows: <Map<String, dynamic>>[],
        lastDoc: null,
      );
    }
    var query = _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .orderBy('created_at', descending: true)
        .limit(limit);
    if (startAfter != null) query = query.startAfterDocument(startAfter);
    final snapshot = await query.get();
    return NotificationPage(
      rows: snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
          .toList(),
      lastDoc: snapshot.docs.isEmpty ? null : snapshot.docs.last,
    );
  }

  /// The document snapshot for one notification, for keyset scroll-back:
  /// the screen holds only row maps, so it fetches the snapshot of its
  /// oldest visible entry and pages from there. Null when it is gone.
  static Future<DocumentSnapshot<Map<String, dynamic>>?>
  notificationDoc(String uid, String notificationId) async {
    if (uid.isEmpty || notificationId.isEmpty) return null;
    final doc = await _db
        .collection('users')
        .doc(uid)
        .collection(collection)
        .doc(notificationId)
        .get();
    return doc.exists ? doc : null;
  }

  static int unreadCount(List<Map<String, dynamic>> rows) =>
      rows.where((row) => row['read'] != true).length;

  /// Marks everything currently unread as read.
  static Future<void> markAllRead(String uid) async {
    if (uid.isEmpty) return;
    try {
      // Loop in pageSize batches: the stream shows pageSize entries, so a
      // single batch of 50 could leave the badge standing with 51-60
      // unread items.
      for (var round = 0; round < 10; round++) {
        final snapshot = await _db
            .collection('users')
            .doc(uid)
            .collection(collection)
            .where('read', isEqualTo: false)
            .limit(pageSize)
            .get();
        if (snapshot.docs.isEmpty) return;
        final batch = _db.batch();
        for (final doc in snapshot.docs) {
          batch.update(doc.reference, <String, dynamic>{'read': true});
        }
        await batch.commit();
        if (snapshot.docs.length < pageSize) return;
      }
    } catch (e) {
      kivooLogError('NotificationService.markAllRead', e);
    }
  }

  /// Marks one entry read. BUG 7 FIX (2026-12-05): tapping a notification
  /// marks it seen instead of deleting it. The rules allow the owner to
  /// flip `read` only, so this update is rule-allowed.
  static Future<void> markRead(String uid, String notificationId) async {
    if (uid.isEmpty || notificationId.isEmpty) return;
    try {
      await _db
          .collection('users')
          .doc(uid)
          .collection(collection)
          .doc(notificationId)
          .update(<String, dynamic>{'read': true});
    } catch (e) {
      kivooLogError('NotificationService.markRead', e);
    }
  }

  /// Clears one entry.
  static Future<void> remove(String uid, String notificationId) async {
    if (uid.isEmpty || notificationId.isEmpty) return;
    try {
      await _db
          .collection('users')
          .doc(uid)
          .collection(collection)
          .doc(notificationId)
          .delete();
    } catch (e) {
      kivooLogError('NotificationService.remove', e);
    }
  }
}

/// One page of notifications, newest first, plus the cursor for the next
/// (older) page. KIVOO_SPEED (K4): keyset pagination via
/// `startAfterDocument`, so scrolling back never re-downloads the page it
/// already has.
class NotificationPage {
  const NotificationPage({required this.rows, required this.lastDoc});

  final List<Map<String, dynamic>> rows;
  final DocumentSnapshot<Map<String, dynamic>>? lastDoc;
}
