import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_database_service.dart';
import 'weplay.dart';

/// Game invites between friends.
///
/// An invite is a small Firestore document. It shows up in the chat thread
/// between the two friends (see FriendChatScreen) and as a popup on the
/// friend's side. Accepting an invite joins that voice room, and the room
/// puts the player straight into the game lobby.
class GameInviteService {
  GameInviteService._();

  static const String _collection = 'game_invites';

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// KIVOO_SECFIX (S8): per (sender, receiver, room) resend cooldown, so a
  /// stuck button or a modified client cannot pile invites into a chat.
  static final Map<String, DateTime> _lastInviteAt = <String, DateTime>{};
  static const Duration inviteCooldown = Duration(seconds: 5);

  static Map<String, dynamic> _doc(DocumentSnapshot<Map<String, dynamic>> d) {
    final data = d.data() ?? <String, dynamic>{};
    return <String, dynamic>{'id': d.id, ...data};
  }

  /// Sends an invite from [fromUid] to [toUid]. Re-sending the same invite for
  /// the same room refreshes the existing pending one instead of piling up
  /// duplicates in the chat.
  static Future<void> sendInvite({
    required String fromUid,
    required String fromName,
    required String toUid,
    required String toName,
    required String roomCode,
    String roomName = '',
    String gameType = 'Tile Match',
  }) async {
    final code = roomCode.trim();
    if (fromUid.isEmpty || toUid.isEmpty || code.isEmpty) {
      throw ArgumentError('invite needs a sender, a receiver and a room code');
    }
    if (fromUid == toUid) return;

    // KIVOO_SECFIX (S5): invites only go to accepted friends. The check
    // fails closed, and every call site already catches the throw and shows
    // a "could not send" notice. All current callers invite from a friends
    // list, so the friends flow is unchanged.
    if (!await FirebaseDatabaseService.isFriend(fromUid, toUid)) {
      throw StateError('Invites only go to friends / الدعوات للأصدقاء بس');
    }

    // KIVOO_SECFIX (S8): at most one invite per (sender, receiver, room)
    // every 5s. The existing-pending refresh below is a resend too, so the
    // cooldown runs before it.
    final inviteKey = '$fromUid|$toUid|$code';
    final lastInvite = _lastInviteAt[inviteKey];
    if (lastInvite != null &&
        DateTime.now().difference(lastInvite) < inviteCooldown) {
      throw StateError('Too fast — wait a moment before inviting again');
    }
    _lastInviteAt[inviteKey] = DateTime.now();

    final existing = await _db
        .collection(_collection)
        .where('from_uid', isEqualTo: fromUid)
        .where('to_uid', isEqualTo: toUid)
        .where('status', isEqualTo: 'pending')
        .limit(10)
        .get();

    for (final doc in existing.docs) {
      if ((doc.data()['room_code'] ?? '').toString() == code) {
        await doc.reference.set(<String, dynamic>{
          'room_name': roomName,
          'game_type': gameType,
          'from_name': fromName,
          'to_name': toName,
          'created_at': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
        return;
      }
    }

    // Counts towards the inviter's daily task.
    WePlayService.record('invite');

    await _db.collection(_collection).add(<String, dynamic>{
      'from_uid': fromUid,
      'from_name': fromName,
      'to_uid': toUid,
      'to_name': toName,
      'room_code': code,
      'room_name': roomName,
      'game_type': gameType,
      'status': 'pending',
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  /// Pending invites waiting for [uid], newest first.
  static Stream<List<Map<String, dynamic>>> incomingInvites(String uid) {
    if (uid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(const []);
    }
    return _db
        .collection(_collection)
        .where('to_uid', isEqualTo: uid)
        .where('status', isEqualTo: 'pending')
        .orderBy('created_at', descending: true)
        .limit(20)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map(_doc)
              .where(
                (invite) => !FirebaseDatabaseService.isBlocked(
                  (invite['from_uid'] ?? '').toString(),
                ),
              )
              .toList(),
        );
  }

  /// The invite history between two friends, oldest first. This is the
  /// "messages" thread the invite lands in.
  static Stream<List<Map<String, dynamic>>> thread(String meUid, String friendUid) {
    if (meUid.isEmpty || friendUid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(const []);
    }
    return _db
        .collection(_collection)
        .where(
          Filter.or(
            Filter.and(
              Filter('from_uid', isEqualTo: meUid),
              Filter('to_uid', isEqualTo: friendUid),
            ),
            Filter.and(
              Filter('from_uid', isEqualTo: friendUid),
              Filter('to_uid', isEqualTo: meUid),
            ),
          ),
        )
        .limit(60)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map(_doc).toList();
          list.sort((a, b) {
            final ta = a['created_at'];
            final tb = b['created_at'];
            final ma = ta is Timestamp ? ta.millisecondsSinceEpoch : 0;
            final mb = tb is Timestamp ? tb.millisecondsSinceEpoch : 0;
            return ma.compareTo(mb);
          });
          return list;
        });
  }

  /// Marks an invite accepted or declined.
  static Future<void> respond(String inviteId, {required bool accepted}) async {
    if (inviteId.isEmpty) return;
    await _db.collection(_collection).doc(inviteId).set(<String, dynamic>{
      'status': accepted ? 'accepted' : 'declined',
      'answered_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Marks a pending invite as accepted when the player walks into the room
  /// some other way (for example from the chat screen).
  static Future<void> acceptForRoom({
    required String uid,
    required String roomCode,
  }) async {
    if (uid.isEmpty || roomCode.isEmpty) return;
    final snap = await _db
        .collection(_collection)
        .where('to_uid', isEqualTo: uid)
        .where('status', isEqualTo: 'pending')
        .limit(20)
        .get();
    for (final doc in snap.docs) {
      if ((doc.data()['room_code'] ?? '').toString() == roomCode) {
        await respond(doc.id, accepted: true);
      }
    }
  }
}
