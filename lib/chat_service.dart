import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_database_service.dart';
import 'notification_service.dart';
import 'push_service.dart';

/// Text messages between players: one-to-one chats between friends and group
/// chats. Everything lives in two places:
///
///   chats/{chatId}                      members, names, is_group, title,
///                                       last_message, last_sender, updated_at
///   chats/{chatId}/messages/{messageId} sender, sender_name, text, created_at
///
/// A direct chat id is built from the two uids, so opening the same friend
/// twice lands in the same conversation. Groups get a random id and a title.
///
/// The same word filter that guards usernames runs on every outgoing message,
/// and a player never sees messages from someone they blocked.
class ChatService {
  ChatService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// KIVOO_SECFIX (S8): per-chat send cooldown (1s) and per-recipient push
  /// cooldown (5s). The server already caps pushes per sender-recipient
  /// pair; this only stops one client hammering it. [lastSendRejection] tells
  /// the caller why [send] refused, so the UI can say "too fast" instead of
  /// the generic blocked-word notice. Values: 'too_fast' | 'blocked' | 'empty'.
  static final Map<String, DateTime> _lastSendAt = <String, DateTime>{};
  static final Map<String, DateTime> _lastPushAt = <String, DateTime>{};
  static const Duration sendCooldown = Duration(seconds: 1);
  static const Duration pushCooldown = Duration(seconds: 5);
  static String? lastSendRejection;

  static const String chatsCollection = 'chats';

  /// One fixed id per pair of players, whatever order they open the chat in.
  static String dmId(String a, String b) {
    final ids = <String>[a.trim(), b.trim()]..sort();
    return 'dm_${ids.join('_')}';
  }

  /// Opens (or creates) the direct chat with [otherUid] and returns its id.
  static Future<String> ensureDm({
    required String myUid,
    required String myName,
    required String otherUid,
    required String otherName,
  }) async {
    if (myUid.isEmpty || otherUid.isEmpty) {
      throw StateError('chat needs two players');
    }
    // KIVOO_SECFIX (S5): a DM only opens between accepted friends. The
    // check fails closed: an unreadable friends list refuses the chat
    // instead of opening it for a stranger.
    if (!await FirebaseDatabaseService.isFriend(myUid, otherUid)) {
      throw StateError('DMs only open with friends / المحادثة للأصدقاء بس');
    }
    final id = dmId(myUid, otherUid);
    final ref = _db.collection(chatsCollection).doc(id);
    // A get() on a chat that does not exist yet is refused by the security
    // rules (the read rule needs the members field, and a missing document has
    // none), so a denied read here means "no chat yet": we create it below.
    bool exists = false;
    try {
      exists = (await ref.get()).exists;
    } catch (error) {
      if (!error.toString().contains('permission-denied')) rethrow;
    }
    if (!exists) {
      await ref.set(<String, dynamic>{
        'members': <String>[myUid, otherUid],
        'names': <String, String>{myUid: myName, otherUid: otherName},
        'is_group': false,
        'title': '',
        'owner': myUid,
        'last_message': '',
        'last_sender': '',
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      });
    }
    return id;
  }

  /// Creates a group chat. [members] maps uid to display name and may leave the
  /// creator out (they are added anyway).
  static Future<String> createGroup({
    required String ownerUid,
    required String ownerName,
    required String title,
    required Map<String, String> members,
  }) async {
    if (ownerUid.isEmpty) throw StateError('group needs an owner');
    final names = <String, String>{ownerUid: ownerName};
    members.forEach((uid, name) {
      if (uid.trim().isNotEmpty && uid != ownerUid) {
        names[uid] = name.trim().isEmpty ? 'Player' : name.trim();
      }
    });
    if (names.length < 2) throw StateError('group needs two players');
    // KIVOO_SECFIX (S16): group names go through the shared sanitizer
    // (control/bidi marks stripped, capped at 40 chars).
    final cleanTitleRaw = cleanText(title, maxLength: 40);
    final cleanTitle = cleanTitleRaw.isEmpty ? 'Group chat' : cleanTitleRaw;
    final ref = _db.collection(chatsCollection).doc();
    await ref.set(<String, dynamic>{
      'members': names.keys.toList(),
      'names': names,
      'is_group': true,
      'title': cleanTitle,
      'owner': ownerUid,
      'last_message': '',
      'last_sender': '',
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });
    return ref.id;
  }

  /// Leaves a group chat (S11): removes ONLY myself from the members list.
  /// The rules (firestore.rules chatLeave) allow exactly this update —
  /// members + updated_at, nothing else — so my name stays in `names` and
  /// no other member can be removed through this call. After it returns the
  /// caller should close the thread: the leaver can no longer read the chat.
  static Future<void> leaveGroup({
    required String chatId,
    required String myUid,
  }) async {
    if (chatId.isEmpty || myUid.isEmpty) {
      throw StateError('leaving a group needs a chat and a player');
    }
    await _db.collection(chatsCollection).doc(chatId).update(<String, dynamic>{
      'members': FieldValue.arrayRemove(<String>[myUid]),
      'updated_at': FieldValue.serverTimestamp(),
    });
  }

  /// Every chat this player is in, newest activity first. The sort runs here
  /// instead of in the query so no composite index is needed.
  static Stream<List<Map<String, dynamic>>> myChats(String uid) {
    if (uid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return _db
        .collection(chatsCollection)
        .where('members', arrayContains: uid)
        .snapshots()
        .map((snapshot) {
          final rows = snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList();
          DateTime? when(Map<String, dynamic> row) {
            final value = row['updated_at'] ?? row['created_at'];
            return value is Timestamp ? value.toDate() : null;
          }

          rows.sort((a, b) {
            final atA = when(a);
            final atB = when(b);
            if (atA == null && atB == null) return 0;
            if (atA == null) return 1;
            if (atB == null) return -1;
            return atB.compareTo(atA);
          });
          return rows;
        });
  }

  /// The last 200 messages of a chat, oldest first.
  static Stream<List<Map<String, dynamic>>> messages(String chatId) {
    if (chatId.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return _db
        .collection(chatsCollection)
        .doc(chatId)
        .collection('messages')
        .orderBy('created_at', descending: false)
        .limitToLast(200)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList(),
        );
  }

  /// The name to show for a chat row: the group title, or the other player.
  static String titleFor(Map<String, dynamic> chat, String myUid) {
    final isGroup = chat['is_group'] == true;
    if (isGroup) {
      final title = (chat['title'] ?? '').toString().trim();
      return title.isEmpty ? 'Group chat' : title;
    }
    final names = chat['names'];
    if (names is Map) {
      for (final entry in names.entries) {
        if (entry.key.toString() != myUid) {
          final name = entry.value.toString().trim();
          if (name.isNotEmpty) return name;
        }
      }
    }
    final members = chat['members'];
    if (members is List) {
      for (final member in members) {
        final uid = member.toString();
        if (uid != myUid && uid.isNotEmpty) return uid;
      }
    }
    return 'Chat';
  }

  /// Sends one message. Returns false when the text is empty or blocked by the
  /// word filter, so the caller can show a friendly notice instead of sending.
  static Future<bool> send({
    required String chatId,
    required String uid,
    required String name,
    required String text,
    List<String> otherUids = const <String>[],
  }) async {
    lastSendRejection = null;
    if (chatId.isEmpty || uid.isEmpty) {
      lastSendRejection = 'empty';
      return false;
    }
    // KIVOO_SECFIX (S8): one message per second per chat. Spamming the
    // send button (or a modified client looping) is dropped here, before
    // any write, bell entry or push.
    final now = DateTime.now();
    final lastSent = _lastSendAt[chatId];
    if (lastSent != null && now.difference(lastSent) < sendCooldown) {
      lastSendRejection = 'too_fast';
      return false;
    }
    // KIVOO_SECFIX (S16): chat text goes through the shared sanitizer
    // (control/bidi marks stripped, capped at 800 chars as before).
    final clean = cleanText(text, maxLength: 800);
    if (clean.isEmpty) {
      lastSendRejection = 'empty';
      return false;
    }
    if (FirebaseDatabaseService.containsBannedWord(clean)) {
      lastSendRejection = 'blocked';
      return false;
    }
    final shortened = clean;
    _lastSendAt[chatId] = now;
    final chatRef = _db.collection(chatsCollection).doc(chatId);
    final messageRef = chatRef.collection('messages').doc();
    final batch = _db.batch();
    batch.set(messageRef, <String, dynamic>{
      'sender': uid,
      'sender_name': name.trim().isEmpty ? 'Player' : name.trim(),
      'text': shortened,
      'created_at': FieldValue.serverTimestamp(),
    });
    batch.set(chatRef, <String, dynamic>{
      'last_message': shortened,
      'last_sender': uid,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await batch.commit();
    // A bell entry for everyone else in the chat, so a message is noticed
    // without the chat being open.
    for (final other in otherUids) {
      if (other.isEmpty || other == uid) continue;
      await NotificationService.send(
        toUid: other,
        kind: 'message',
        title: name.trim().isEmpty ? 'Player' : name.trim(),
        body: shortened,
        fromUid: uid,
        fromName: name.trim(),
        chatId: chatId,
      );
      // And a real push, so the phone buzzes with the app closed.
      // KIVOO_SECFIX (S8): at most one push per recipient every 5s from
      // this call site. The bell entry above is never throttled, so the
      // message is still noticed in-app. PushService.notify() itself is
      // untouched (push_service.dart is out of scope for this worker); the
      // server-side 10/hour per sender-recipient cap is the backstop.
      final lastPush = _lastPushAt[other];
      if (lastPush == null ||
          DateTime.now().difference(lastPush) >= pushCooldown) {
        _lastPushAt[other] = DateTime.now();
        await PushService.notify(
          toUid: other,
          title: name.trim().isEmpty ? 'Player' : name.trim(),
          body: shortened,
          kind: 'message',
          chatId: chatId,
        );
      }
    }
    return true;
  }
}
