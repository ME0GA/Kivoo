import 'package:cloud_firestore/cloud_firestore.dart';

import 'economy_service.dart';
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

  /// KIVOO_SCALE: chat-list page size. The live [myChats] listener and
  /// each [myChatsPage] fetch are capped at this many chats, so a player
  /// with hundreds of conversations no longer downloads (and keeps
  /// listening to) all of them to render the first screenful.
  static const int chatPageSize = 20;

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
  ///
  /// KIVOO_SECFIX (S5): the group is created by the `createGroupChat`
  /// Cloud Function, which checks every member is an accepted friend of
  /// the creator and resolves display names server-side — the client no
  /// longer writes the chat doc directly, because the rules cannot check
  /// friendship per member. The [ownerName] and the names in [members]
  /// are kept in the signature for the call site, but the server ignores
  /// them (it reads names from `public_profiles`). The loop below is only
  /// a fast local pre-check, so a stranger is refused without a round
  /// trip; the function re-checks every member authoritatively. Throws
  /// [StateError] when a member is not a friend or the server refuses.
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
    // (control/bidi marks stripped, capped at 40 chars). The server
    // sanitizes again; this keeps the local error fast and the title the
    // caller sees identical to the one stored.
    final cleanTitleRaw = cleanText(title, maxLength: 40);
    final cleanTitle = cleanTitleRaw.isEmpty ? 'Group chat' : cleanTitleRaw;
    // KIVOO_SECFIX (S5): fast local pre-check — every member must be an
    // accepted friend of the creator. Fails closed, like ensureDm.
    final memberUids = names.keys.toList();
    for (final member in memberUids) {
      if (member == ownerUid) continue;
      if (!await FirebaseDatabaseService.isFriend(ownerUid, member)) {
        throw StateError('Groups only include friends / الجروب للأصدقاء بس');
      }
    }
    final res = await EconomyService.createGroupChat(
      title: cleanTitle,
      memberUids: memberUids,
    );
    if (res == null) throw StateError('group could not be created');
    if (res['ok'] != true) {
      final reason = (res['reason'] ?? '').toString();
      if (reason == 'not-friends') {
        throw StateError('Groups only include friends / الجروب للأصدقاء بس');
      }
      if (reason == 'unknown-member' || reason == 'too-few-members') {
        throw StateError('group needs two players');
      }
      if (reason == 'rate-limited') {
        throw StateError('Too fast — wait a moment before creating a group');
      }
      throw StateError('group could not be created');
    }
    final chatId = (res['chatId'] ?? '').toString();
    if (chatId.isEmpty) throw StateError('group could not be created');
    return chatId;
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

  /// The newest [limit] chats this player is in, newest activity first,
  /// live. KIVOO_SCALE: this used to stream EVERY chat unbounded; the
  /// listener is now capped at one page ([chatPageSize] by default) and
  /// older chats come from [myChatsPage] keyset paging. Ordering runs in
  /// the query (members array-contains + updated_at composite index in
  /// firestore.indexes.json), which also means a chat doc missing
  /// `updated_at` no longer appears here — every chat write path
  /// (ensureDm, send, createGroup, leaveGroup) sets it.
  static Stream<List<Map<String, dynamic>>> myChats(
    String uid, {
    int limit = chatPageSize,
  }) {
    if (uid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return _db
        .collection(chatsCollection)
        .where('members', arrayContains: uid)
        .orderBy('updated_at', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList(),
        );
  }

  /// A page of chats for [uid], newest activity first. Needs the `chats`
  /// composite index (members array-contains + updated_at) declared in
  /// firestore.indexes.json. Pass the previous page's last row snapshot
  /// (see [chatDoc]) as [startAfter] for the next older page.
  static Future<ChatPage> myChatsPage(
    String uid, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = chatPageSize,
  }) async {
    if (uid.isEmpty) {
      return const ChatPage(rows: <Map<String, dynamic>>[], lastDoc: null);
    }
    var query = _db
        .collection(chatsCollection)
        .where('members', arrayContains: uid)
        .orderBy('updated_at', descending: true)
        .limit(limit);
    if (startAfter != null) query = query.startAfterDocument(startAfter);
    final snapshot = await query.get();
    return ChatPage(
      rows: snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
          .toList(),
      lastDoc: snapshot.docs.isEmpty ? null : snapshot.docs.last,
    );
  }

  /// The document snapshot for one chat, for keyset paging: the messages
  /// list holds only row maps from the live [myChats] page, so it fetches
  /// the snapshot of its oldest visible chat and pages from there with
  /// [myChatsPage]. Null when the chat does not exist.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> chatDoc(
    String chatId,
  ) async {
    if (chatId.isEmpty) return null;
    final doc = await _db.collection(chatsCollection).doc(chatId).get();
    return doc.exists ? doc : null;
  }

  /// The latest 50 messages of a chat, oldest first, live. The listener
  /// stays on this capped page only — opening a long thread no longer
  /// downloads its whole history. Older pages come from [messagesPage].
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
        .orderBy('created_at', descending: true)
        .limit(50)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList()
              .reversed
              .toList(),
        );
  }

  /// One page of chat history, oldest first. The first call (no
  /// [startAfter]) returns the newest page; pass the returned [ChatPage]
  /// `lastDoc` back as [startAfter] for the next older page.
  static Future<ChatPage> messagesPage(
    String chatId, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = 50,
  }) async {
    if (chatId.isEmpty) {
      return const ChatPage(rows: <Map<String, dynamic>>[], lastDoc: null);
    }
    var query = _db
        .collection(chatsCollection)
        .doc(chatId)
        .collection('messages')
        .orderBy('created_at', descending: true)
        .limit(limit);
    if (startAfter != null) query = query.startAfterDocument(startAfter);
    final snapshot = await query.get();
    return ChatPage(
      rows: snapshot.docs
          .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
          .toList()
          .reversed
          .toList(),
      lastDoc: snapshot.docs.isEmpty ? null : snapshot.docs.last,
    );
  }

  /// The document snapshot for one message, for keyset scroll-back: the
  /// thread screen holds only row maps, so it fetches the snapshot of its
  /// oldest visible message and pages from there. Null when the message
  /// does not exist.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> messageDoc(
    String chatId,
    String messageId,
  ) async {
    if (chatId.isEmpty || messageId.isEmpty) return null;
    final doc = await _db
        .collection(chatsCollection)
        .doc(chatId)
        .collection('messages')
        .doc(messageId)
        .get();
    return doc.exists ? doc : null;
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

/// One page of a list, oldest first for messages. [lastDoc] is the cursor
/// for the next (older) page — pass it as `startAfter` to the matching page
/// call. Null when the page is empty.
/// KIVOO_SPEED (K1/K4): keyset pagination via `startAfterDocument`, so
/// scroll-back never re-downloads the page it already has.
class ChatPage {
  const ChatPage({required this.rows, required this.lastDoc});

  final List<Map<String, dynamic>> rows;
  final DocumentSnapshot<Map<String, dynamic>>? lastDoc;
}
