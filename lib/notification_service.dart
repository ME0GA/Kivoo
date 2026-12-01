import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'kivoo_log.dart';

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
    final me = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (toUid == me) return;
    try {
      await _db
          .collection('users')
          .doc(toUid)
          .collection(collection)
          .add(<String, dynamic>{
            'kind': kind.trim(),
            'title': title.trim(),
            'body': body.trim(),
            'from_uid': fromUid.isEmpty ? me : fromUid,
            'from_name': fromName.trim(),
            'room_code': roomCode.trim(),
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
