import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart';

import 'economy_service.dart';
import '../../config/kivoo_env.dart';

/// KIVOO_SECFIX (S16): shared sanitizer, mirroring the Mega_Server clean()
/// approach: strips control characters and bidi/isolate/invisible marks,
/// trims, and caps the length. Use it for every free-text field a player
/// types (chat text, room names, group names) — never for usernames, which
/// are already restricted to [A-Za-z0-9_].
/// Stripped: U+0000-U+001F, U+007F-U+009F, U+202A-U+202E, U+2066-U+2069,
/// U+200B-U+200F, U+061C, U+00AD.
String cleanText(String value, {int maxLength = 800}) {
  final stripped = value.replaceAll(
    RegExp(
      r'[\u0000-\u001F\u007F-\u009F\u202A-\u202E\u2066-\u2069\u200B-\u200F\u061C\u00AD]',
    ),
    '',
  );
  final trimmed = stripped.trim();
  if (trimmed.length <= maxLength) return trimmed;
  return trimmed.substring(0, maxLength).trimRight();
}

class FirebaseDatabaseService {
  FirebaseDatabaseService._();
  static const String _usersCollection = 'users';
  static const String _usernamesCollection = 'usernames';
  static const String _friendRequestsCollection = 'friend_requests';

  /// KIVOO_SCALE: default page size for the friends list, incoming
  /// friend requests and the live friends stream. Callers that truly
  /// need a longer list (invite pickers) must pass a larger explicit
  /// limit — nothing reads these collections unbounded by default.
  static const int friendsPageSize = 20;
  // KIVOO_ECONOMY (S2): the public half of a profile — readable by any
  // signed-in user. The owner writes the display fields here whenever
  // they change (see saveUserProfile / updatePlayerId / savePhoto); the
  // `mirrorPublicProfile` Cloud Function mirrors them too, so a missed
  // client write heals itself.
  static const String _publicProfilesCollection = 'public_profiles';

  static CollectionReference<Map<String, dynamic>> _publicProfiles() =>
      _db.collection(_publicProfilesCollection);

  static bool _isSelf(String uid) {
    if (uid.isEmpty) return false;
    return FirebaseAuth.instance.currentUser?.uid == uid;
  }

  /// The doc to read display fields from: the private doc for the
  /// signed-in player (always fresh), the public profile for anyone else
  /// (the private doc is owner-only now, so any other-player read from
  /// `users/{uid}` gets permission-denied).
  static DocumentReference<Map<String, dynamic>> _displayDoc(String uid) =>
      _isSelf(uid)
          ? _db.collection(_usersCollection).doc(uid)
          : _publicProfiles().doc(uid);

  /// Writes the display fields into the caller's own public profile.
  /// Best-effort: the server trigger mirrors the same fields, so a
  /// failure here never blocks the profile save it follows.
  static Future<void> _mirrorPublicProfile(
    String uid, {
    String? username,
    String? playerId,
    String? photo,
  }) async {
    if (uid.isEmpty) return;
    try {
      final patch = <String, dynamic>{
        'updated_at': FieldValue.serverTimestamp(),
      };
      if (username != null) patch['username'] = username;
      if (playerId != null) patch['player_id'] = playerId;
      if (photo != null) patch['photo'] = photo;
      await _publicProfiles().doc(uid).set(patch, SetOptions(merge: true));
    } catch (_) {}
    // The display fields just changed (or may have — the callers above
    // write the private doc first), so the cached read is stale.
    _invalidateProfileCache(uid);
  }

  /// KIVOO_SECFIX (S8): after a friend request is rejected, the same pair
  /// cannot re-send for this long. Enforced from the rejected tombstone
  /// [rejectFriendRequest] leaves behind (see [sendFriendRequest]).
  static const Duration friendRequestRejectCooldown = Duration(hours: 1);
  static const String _reportsCollection = 'reports';

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// KIVOO_SPEED (K7): tiny TTL cache for display-profile reads
  /// (username / photo / player id). The same docs are re-read on every
  /// screen visit (chat threads, notifications, friends); a 60s cache
  /// keeps the name shown while the player navigates without a fresh read
  /// on every visit. Keyed by doc path, so the private doc (self) and the
  /// public profile (others) never share an entry. Writes invalidate the
  /// entry — see [_invalidateProfileCache].
  static const Duration _profileCacheTtl = Duration(seconds: 60);
  static final Map<String, _CachedProfile> _profileCache =
      <String, _CachedProfile>{};

  static String _profileCacheKey(String uid) =>
      '${_isSelf(uid) ? 'users' : 'public_profiles'}/$uid';

  /// The display doc's data, cached for [_profileCacheTtl]. Null when the
  /// doc does not exist (not cached — a missing profile may appear).
  static Future<Map<String, dynamic>?> _displayDocData(String uid) async {
    if (uid.isEmpty) return null;
    final key = _profileCacheKey(uid);
    final cached = _profileCache[key];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _profileCacheTtl) {
      return cached.data;
    }
    final doc = await _displayDoc(uid).get();
    final data = doc.data();
    if (data != null) {
      if (_profileCache.length > 500) _profileCache.clear();
      _profileCache[key] = _CachedProfile(data, DateTime.now());
    }
    return data;
  }

  static void _invalidateProfileCache(String uid) {
    if (uid.isEmpty) return;
    _profileCache.remove('users/$uid');
    _profileCache.remove('public_profiles/$uid');
  }
  static Future<void> saveUserProfile(
    String userName, {
    required String uid,
    bool reserveUsername = false,
    String player_id = '',
    String playerId = '',
    String idempotencyKey = '',
  }) async {
    if (uid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'uid must not be empty');
    }

    final rawName = userName.trim();
    if (!isValidUsername(rawName)) {
      throw ArgumentError.value(
        userName,
        'userName',
        'Username must contain only English letters, numbers and underscores, and cannot be empty.',
      );
    }

    final normalizedName = normalizeUsername(rawName);

    if (containsBannedWord(normalizedName)) {
      throw StateError('الاسم فيه كلمة ممنوعة. اختار اسم تاني.');
    }

    final userRef = _db.collection(_usersCollection).doc(uid);
    final existingDoc = await userRef.get();
    final existingPlayerId = existingDoc.data()?['player_id'];

    // A brand word is refused like a taken name. An account that already holds
    // one keeps it: only a new name is blocked.
    if (containsReservedBrandWord(normalizedName)) {
      final storedName = (existingDoc.data()?['username'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (storedName != normalizedName) {
        throw StateError('Username is already taken.');
      }
    }

    final explicitPlayerId = playerId.trim().isNotEmpty
        ? playerId.trim()
        : (player_id.trim().isNotEmpty ? player_id.trim() : '');

    final resolvedPlayerId = explicitPlayerId.isNotEmpty
        ? normalizePlayerId(explicitPlayerId)
        : (existingPlayerId is String && existingPlayerId.trim().isNotEmpty
              ? existingPlayerId.trim()
              : '');

    final profile = <String, dynamic>{
      'uid': uid,
      'username': normalizedName,
      'player_id': resolvedPlayerId,
      'updated_at': FieldValue.serverTimestamp(),
      // Offline first-run sync: the same client-generated key is sent
      // on every retry, so a retried profile create is recognisably
      // the same create and cannot duplicate the account/reservation.
      if (idempotencyKey.isNotEmpty) 'idempotency_key': idempotencyKey,
    };

    final reservationRef = _db
        .collection(_usernamesCollection)
        .doc(normalizedName.toLowerCase());

    await _db.runTransaction((transaction) async {
      if (reserveUsername && normalizedName.isNotEmpty) {
        final reservationDoc = await transaction.get(reservationRef);
        if (reservationDoc.exists) {
          final reservedBy = reservationDoc.data()?['uid']?.toString().trim();
          if (reservedBy != uid) {
            throw StateError('Username is already taken.');
          }
        }
      }

      transaction.set(userRef, profile, SetOptions(merge: true));

      if (reserveUsername && normalizedName.isNotEmpty) {
        transaction.set(reservationRef, <String, dynamic>{
          'uid': uid,
          'username': normalizedName,
          'reserved_at': FieldValue.serverTimestamp(),
          if (idempotencyKey.isNotEmpty) 'idempotency_key': idempotencyKey,
        }, SetOptions(merge: true));
      }
    });

    // KIVOO_ECONOMY (S2): mirror the display fields into the public
    // profile right away, so friend lookup and the leaderboard see the new
    // name/id without waiting for the server trigger.
    await _mirrorPublicProfile(
      uid,
      username: normalizedName,
      playerId: resolvedPlayerId,
    );
  }

  static Future<void> updatePlayerId(
    String myPlayerId,
    String myFirebaseUid,
  ) async {
    if (myFirebaseUid.isEmpty) {
      throw ArgumentError.value(
        myFirebaseUid,
        'myFirebaseUid',
        'uid must not be empty',
      );
    }
    if (myPlayerId.isEmpty) return;

    final normalized = normalizePlayerId(myPlayerId);
    if (normalized.isEmpty) return;

    final userRef = _db.collection(_usersCollection).doc(myFirebaseUid);
    await userRef.set(<String, dynamic>{
      'player_id': normalized,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _mirrorPublicProfile(myFirebaseUid, playerId: normalized);
  }

  // الحروف المسموحة في اسم المستخدم: إنجليزي (A-Z, a-z) وأرقام (0-9) و _ بس، بدون مسافات أو رموز.
  static final RegExp usernameCharPattern = RegExp(r'[A-Za-z0-9_]');
  static final RegExp _usernameDisallowed = RegExp(r'[^A-Za-z0-9_]');

  static String normalizeUsername(String value) {
    return value.trim().replaceAll(_usernameDisallowed, '').toLowerCase();
  }

  /// Words that may not appear inside a username. Usernames are English
  /// letters, numbers and underscores only, so English words are enough here.
  static const List<String> bannedUsernameWords = <String>[
    'fuck',
    'fuk',
    'shit',
    'bitch',
    'bastard',
    'asshole',
    'dickhead',
    'pussy',
    'cunt',
    'whore',
    'slut',
    'nigga',
    'nigger',
    'faggot',
    'rape',
    'porn',
    'nazi',
    'hitler',
    'kys',
  ];

  /// True when the name contains one of [bannedUsernameWords]. The check runs
  /// on the normalized name, so "FuCk_99" is caught too.
  static bool containsBannedWord(String value) {
    final normalized = normalizeUsername(value);
    if (normalized.isEmpty) return false;
    for (final word in bannedUsernameWords) {
      if (normalized.contains(word)) return true;
    }
    return false;
  }

  /// Brand words nobody else may take. A name that contains one of them is
  /// refused exactly like a taken name, so the rule never shows up as a
  /// special error. Names that already hold one (the owner's own accounts)
  /// keep working; the check only blocks new ones.
  static const List<String> reservedBrandWords = <String>['kivoo', 'mega'];

  /// True when the name contains a reserved brand word, ignoring case and any
  /// digits, underscores or dots around it, so "xKivoo", "mega_99" and
  /// "MEGA2" all count.
  static bool containsReservedBrandWord(String value) {
    final lowered = value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    if (lowered.isEmpty) return false;
    for (final word in reservedBrandWords) {
      if (lowered.contains(word)) return true;
    }
    return false;
  }

  /// Sends a report about another player. Reports are only read from the
  /// Firebase console (the rules allow create and deny read).
  static Future<void> reportPlayer({
    required String reporterUid,
    required String reportedUid,
    required String reason,
    String reportedName = '',
  }) async {
    if (reporterUid.isEmpty || reportedUid.isEmpty) {
      throw ArgumentError('reportPlayer needs both uids');
    }
    await _db.collection(_reportsCollection).add(<String, dynamic>{
      'reporter_uid': reporterUid,
      'reported_uid': reportedUid,
      'reported_name': reportedName.trim(),
      'reason': reason.trim(),
      'created_at': FieldValue.serverTimestamp(),
    });
  }

  /// Blocks a player: the uid goes into this player's own profile, so only
  /// the owner can write it and it needs no extra collection.
  static Future<void> blockUser(String myUid, String otherUid) async {
    if (myUid.isEmpty || otherUid.isEmpty || myUid == otherUid) return;
    await _db.collection(_usersCollection).doc(myUid).set(<String, dynamic>{
      'blocked_uids': FieldValue.arrayUnion(<String>[otherUid]),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await refreshBlocked(myUid);
  }

  static Future<void> unblockUser(String myUid, String otherUid) async {
    if (myUid.isEmpty || otherUid.isEmpty) return;
    await _db.collection(_usersCollection).doc(myUid).set(<String, dynamic>{
      'blocked_uids': FieldValue.arrayRemove(<String>[otherUid]),
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await refreshBlocked(myUid);
  }

  /// Cached copy of the signed-in player's blocked list, so lists and invite
  /// streams can filter without another read each time. Refreshed whenever the
  /// home screen loads.
  static Set<String> _blockedCache = <String>{};

  /// Screens listen to this so a block hides the player right away, without
  /// waiting for a reload.
  static final ValueNotifier<Set<String>> blockedNotifier =
      ValueNotifier<Set<String>>(<String>{});

  static Set<String> get blockedCache => _blockedCache;

  static bool isBlocked(String uid) =>
      uid.isNotEmpty && _blockedCache.contains(uid);

  static Future<void> refreshBlocked(String myUid) async {
    try {
      final list = await blockedUids(myUid);
      _blockedCache = list.toSet();
      blockedNotifier.value = _blockedCache;
    } catch (_) {
      // Keep the previous cache: blocking is a filter, not a hard dependency.
    }
  }

  static Future<List<String>> blockedUids(String myUid) async {
    if (myUid.isEmpty) return <String>[];
    final doc = await _db.collection(_usersCollection).doc(myUid).get();
    final raw = doc.data()?['blocked_uids'];
    if (raw is! List) return <String>[];
    return raw.where((e) => e != null).map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
  }

  /// Frees a username reservation after a rename, so the old name can be
  /// taken again. Only deletes the reservation when it still belongs to
  /// [uid]; a name taken over by someone else is left alone.
  static Future<void> releaseUsernameReservation(
    String oldName,
    String uid,
  ) async {
    final normalized = normalizeUsername(oldName).toLowerCase();
    if (normalized.isEmpty || uid.isEmpty) return;
    try {
      final ref = _db.collection(_usernamesCollection).doc(normalized);
      final doc = await ref.get();
      if (!doc.exists) return;
      if ((doc.data()?['uid'] ?? '').toString().trim() != uid) return;
      await ref.delete();
    } catch (_) {}
  }

  /// Price ladder for changing the username (KIVOO_USERNAME_PRICE, agreed
  /// with Youssef on 2026-12-02): the first change is free, then 6000,
  /// 9000, 12000, 16000, and every further change costs 5000 more than the
  /// last one (21000, 26000, ...). Keep the whole table here so changing a
  /// number is a one-line edit.
  static const List<int> usernameChangePrices = <int>[6000, 9000, 12000, 16000];
  static const int usernameChangePriceStep = 5000;

  /// Price of username change number [changeNumber] (1-based: the first
  /// change is free).
  static int priceForUsernameChange(int changeNumber) {
    if (changeNumber <= 1) return 0;
    final index = changeNumber - 2;
    if (index < usernameChangePrices.length) {
      return usernameChangePrices[index];
    }
    return usernameChangePrices.last +
        usernameChangePriceStep * (index - usernameChangePrices.length + 1);
  }

  /// Raw profile document for [uid] (username, coins, username_changes, ...).
  static Future<Map<String, dynamic>?> getUserProfileData(String uid) async {
    if (uid.isEmpty) return null;
    final doc = await _db.collection(_usersCollection).doc(uid).get();
    return doc.data();
  }

  /// Changes the username and charges the ladder price for it in ONE
  /// transaction, so the coins and the new name never end up half-written:
  /// balance check, uniqueness reservation, coin charge, change counter and
  /// the new name either all land or nothing does.
  ///
  /// Throws [InsufficientCoinsException] when the balance does not cover the
  /// price, [StateError] when the name is taken or banned.
  static Future<void> changeUsernameWithCoins({
    required String uid,
    required String newName,
  }) async {
    if (uid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'uid must not be empty');
    }
    final normalized = normalizeUsername(newName);
    if (normalized.isEmpty || !isValidUsername(newName)) {
      throw ArgumentError.value(
        newName,
        'newName',
        'Username must contain only English letters, numbers and underscores, and cannot be empty.',
      );
    }
    if (containsBannedWord(normalized)) {
      throw StateError('الاسم فيه كلمة ممنوعة. اختار اسم تاني.');
    }
    if (containsReservedBrandWord(normalized)) {
      throw StateError('Username is already taken.');
    }

    // KIVOO_ECONOMY (S1): the charge writes `coins` and
    // `username_changes`, which the rules deny the client, so the rename +
    // charge run in the `renameUser` Cloud Function, which owns the same
    // ladder and reservation checks server-side. The errors below are the
    // same ones the old transaction threw, so callers are unchanged.
    try {
      final result = await EconomyService.renameUser(normalized);
      if (result == null) {
        throw StateError('Could not change the username, try again');
      }
      if (result['ok'] != true) {
        if (result['reason'] == 'insufficient') {
          throw InsufficientCoinsException(
            price: (result['price'] as num?)?.toInt() ?? 0,
            balance: (result['balance'] as num?)?.toInt() ?? 0,
          );
        }
        throw StateError('Username is already taken.');
      }
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'already-exists') {
        throw StateError('Username is already taken.');
      }
      if (e.code == 'invalid-argument') {
        throw StateError('الاسم فيه كلمة ممنوعة. اختار اسم تاني.');
      }
      rethrow;
    }
    // The old reservation is NOT deleted here on purpose: the Firestore
    // rules deny deletes on usernames/, and a denied delete would roll the
    // whole transaction back. releaseUsernameReservation stays a
    // best-effort call outside the transaction until the rules allow
    // owner deletes.
  }

  static bool isValidUsername(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return false;
    return trimmed.replaceAll(_usernameDisallowed, '') == trimmed;
  }

  /// Asks the server whether a username is free. The Firestore rules keep
  /// usernames unreadable before sign-in, so the availability check runs on the
  /// server; null means the server could not answer and the caller should fall
  /// back to the Firestore read. Uses the canonical server URL (M20):
  /// [KivooEnv.serverUrl], the same value [SocketService.serverUrl] returns
  /// (read directly here to avoid an import cycle with SocketService).
  static Future<bool?> serverUsernameAvailable(String value) async {
    final normalized = normalizeUsername(value);
    if (normalized.isEmpty) return false;
    try {
      final uri = Uri.parse(
        '${KivooEnv.serverUrl}/username-available',
      ).replace(queryParameters: {'name': normalized});
      final response = await http.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['available'] is bool) {
        return decoded['available'] as bool;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> isUsernameTaken(String value) async {
    final normalized = normalizeUsername(value).toLowerCase();
    if (normalized.isEmpty) return true;
    if (containsReservedBrandWord(normalized)) return true;

    final doc = await _db
        .collection(_usernamesCollection)
        .doc(normalized)
        .get();
    return doc.exists;
  }

  /// Player IDs are 8 characters from an unambiguous alphabet (no 0, O, 1 or
  /// I), so an id can be said out loud and typed by hand without confusion.
  static const String _playerIdAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
  static final RegExp _playerIdPattern = RegExp(
    r'^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{8}$',
  );

  /// A few ids are set by hand instead of generated, for example a player who
  /// is given his name as his id. They can be shorter or longer than the
  /// generated ones and may use any letter or digit, but they still have to
  /// look like an id: 3 to 16 characters of A-Z and 0-9 with at least one
  /// letter, so an old numeric id can never pass as a hand-set one and get
  /// kept by mistake. Generated ids stay exactly 8 characters.
  static final RegExp _customPlayerIdPattern = RegExp(
    r'^(?=.*[A-Z])[A-Z0-9]{3,16}$',
  );

  /// Uppercases and strips the spaces and dashes people add when typing an id
  /// by hand, so "kx7p-4q2m" and "KX7P 4Q2M" find the same player.
  static String normalizePlayerId(String value) {
    return value.trim().toUpperCase().replaceAll(RegExp(r'[\s\-]+'), '');
  }

  static bool isValidPlayerId(String value) {
    final normalized = normalizePlayerId(value);
    return _playerIdPattern.hasMatch(normalized) ||
        _customPlayerIdPattern.hasMatch(normalized);
  }

  static bool isModernPlayerId(String value) {
    return isValidPlayerId(value);
  }

  static Future<String?> findUidByPlayerId(String playerId) async {
    final normalized = normalizePlayerId(playerId);
    if (!isValidPlayerId(normalized)) return null;

    // KIVOO_ECONOMY (S2): player ids are public, so the lookup runs on
    // public_profiles — the users collection is owner-only now.
    final snapshot = await _db
        .collection(_publicProfilesCollection)
        .where('player_id', isEqualTo: normalized)
        .limit(1)
        .get();

    if (snapshot.docs.isEmpty) return null;
    return snapshot.docs.first.id;
  }

  /// The uid that owns this username, or '' when nobody does.
  ///
  /// The socket lobby only sends player names, so UNO uses this to turn a
  /// lobby player into the Firebase uid that Firestore rules check.
  static Future<String> findUidByUsername(String username) async {
    final trimmed = username.trim();
    if (trimmed.isEmpty) return '';

    final normalized = normalizeUsername(trimmed);
    if (normalized.isNotEmpty) {
      final reservation = await _db
          .collection(_usernamesCollection)
          .doc(normalized)
          .get();
      if (reservation.exists) {
        final uid = (reservation.data()?['uid'] ?? '').toString().trim();
        if (uid.isNotEmpty) return uid;
      }
    }

    // KIVOO_ECONOMY (S2): usernames are public, so the fallback lookup
    // runs on public_profiles — the users collection is owner-only now.
    // KIVOO_SPEED (K7): the two candidate lookups are independent, so they
    // run together instead of one after the other.
    final snapshots = await Future.wait(<Future<QuerySnapshot<Map<String, dynamic>>>>[
      for (final candidate in <String>{trimmed, trimmed.toLowerCase()})
        _db
            .collection(_publicProfilesCollection)
            .where('username', isEqualTo: candidate)
            .limit(1)
            .get(),
    ]);
    for (final snapshot in snapshots) {
      if (snapshot.docs.isNotEmpty) return snapshot.docs.first.id;
    }
    return '';
  }

  /// KIVOO_SPEED (K6): the old loop checked ONE candidate per read, up to
  /// 250 reads for a single id. Each round now checks up to 10 candidates
  /// in ONE `whereIn` query (3 rounds max = 3 reads), and the first unused
  /// candidate wins. The 8-char alphabet still holds ~2^40 ids, so a
  /// 10-candidate round collides only under absurd contention. The
  /// [excludeUid] rule is unchanged: the caller's own id stays theirs.
  static Future<String> generateUniquePlayerId({String? excludeUid}) async {
    const maxRounds = 3;
    const perRound = 10;
    final random = Random.secure();
    for (var round = 0; round < maxRounds; round++) {
      final candidates = <String>{};
      while (candidates.length < perRound) {
        final candidate = List.generate(
          8,
          (_) => _playerIdAlphabet[random.nextInt(_playerIdAlphabet.length)],
        ).join();
        // A generated id never carries a brand word either.
        if (!containsReservedBrandWord(candidate)) candidates.add(candidate);
      }
      final snapshot = await _db
          .collection(_publicProfilesCollection)
          .where('player_id', whereIn: candidates.toList())
          .limit(perRound)
          .get();
      final taken = snapshot.docs
          .map((doc) => (doc.data()['player_id'] ?? '').toString())
          .toSet();
      for (final candidate in candidates) {
        if (!taken.contains(candidate)) return candidate;
        if (excludeUid != null &&
            await findUidByPlayerId(candidate) == excludeUid) {
          return candidate;
        }
      }
    }

    throw StateError('Unable to generate a unique 8-character player ID.');
  }

  static Future<String> ensureStablePlayerIdForUid(
    String uid, {
    String? fallbackPlayerId,
  }) async {
    if (uid.isEmpty) return '';

    final existing = await getPlayerIdForUid(uid);
    if (isModernPlayerId(existing)) {
      return existing;
    }

    final generated =
        ((fallbackPlayerId != null && isModernPlayerId(fallbackPlayerId))
                ? fallbackPlayerId
                : await generateUniquePlayerId(excludeUid: uid))
            .trim();

    await updatePlayerId(generated, uid);
    return generated;
  }

  static Future<String> getPlayerIdForUid(String uid) async {
    if (uid.isEmpty) return '';

    // KIVOO_SPEED (K7): served from the TTL profile cache.
    final value = (await _displayDocData(uid))?['player_id'];
    if (value == null) return '';
    return value.toString().trim();
  }

  /// Saves the player picture. It is a small data URI, or the Google photo
  /// URL, because Firebase Storage needs the paid plan.
  static Future<void> savePhoto(String uid, String photo) async {
    if (uid.isEmpty) return;
    await _db.collection(_usersCollection).doc(uid).set(<String, dynamic>{
      'photo': photo,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await _mirrorPublicProfile(uid, photo: photo);
  }

  static Future<String> getPhotoForUid(String uid) async {
    if (uid.isEmpty) return '';
    // KIVOO_SPEED (K7): served from the TTL profile cache.
    return ((await _displayDocData(uid))?['photo'] ?? '').toString();
  }

  /// KIVOO_FIRST_RUN: makes sure the user document exists with safe defaults.
  /// Idempotent and never throws: provisioning must not block sign-in.
  static Future<void> ensureProfileDocument(String uid) async {
    if (uid.isEmpty) return;
    try {
      final ref = _db.collection(_usersCollection).doc(uid);
      final doc = await ref.get();
      if (doc.exists) return;
      await ref.set(<String, dynamic>{
        'created_at': FieldValue.serverTimestamp(),
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      // KIVOO_ECONOMY (S2): bootstrap the public profile too, so the
      // player is findable before any later profile edit (the server
      // trigger also creates it, this just does not wait for a deploy).
      await _mirrorPublicProfile(uid);
    } catch (e) {
      debugPrint('ensureProfileDocument failed: ' + e.toString());
    }
  }

  static Future<String> getUsernameForUid(String uid) async {
    if (uid.isEmpty) return '';

    // KIVOO_SPEED (K7): served from the TTL profile cache.
    final value = (await _displayDocData(uid))?['username'];
    if (value == null) return '';

    return value.toString().trim();
  }

  /// KIVOO_SECFIX (S5): true when [otherUid] is an accepted friend of
  /// [myUid] — i.e. a doc exists under users/{myUid}/friends/{otherUid},
  /// written by [acceptFriendRequest] for both sides. Fails closed (false)
  /// on any read error, so invites and DMs never open for strangers when
  /// the check itself cannot run.
  static Future<bool> isFriend(String myUid, String otherUid) async {
    if (myUid.isEmpty || otherUid.isEmpty || myUid == otherUid) return false;
    try {
      final doc = await _db
          .collection(_usersCollection)
          .doc(myUid)
          .collection('friends')
          .doc(otherUid)
          .get();
      return doc.exists;
    } catch (_) {
      return false;
    }
  }

  static Future<void> sendFriendRequest(
    String currentUid, {
    required String friendUid,
    required String senderPlayerId,
    required String senderName,
  }) async {
    if (currentUid.isEmpty || friendUid.isEmpty) {
      return;
    }

    final currentUserRef = _db.collection(_usersCollection).doc(currentUid);
    final friendUserRef = _db.collection(_usersCollection).doc(friendUid);
    final currentFriendRef = currentUserRef
        .collection('friends')
        .doc(friendUid);
    final friendFriendRef = friendUserRef.collection('friends').doc(currentUid);
    final requestRef = friendUserRef
        .collection(_friendRequestsCollection)
        .doc(currentUid);
    final reverseRequestRef = currentUserRef
        .collection(_friendRequestsCollection)
        .doc(friendUid);

    // KIVOO_SPEED (K7): the four existence checks are independent, so they
    // run together instead of one after the other.
    final docs = await Future.wait(<
      Future<DocumentSnapshot<Map<String, dynamic>>>
    >[
      currentFriendRef.get(),
      friendFriendRef.get(),
      requestRef.get(),
      reverseRequestRef.get(),
    ]);
    final currentFriendDoc = docs[0];
    final friendFriendDoc = docs[1];
    final existingRequestDoc = docs[2];
    final reverseRequestDoc = docs[3];

    if (currentFriendDoc.exists) {
      throw StateError('هذا اللاعب مضاف بالفعل.');
    }

    if (friendFriendDoc.exists) {
      throw StateError('هذا اللاعب مضاف بالفعل.');
    }

    if (existingRequestDoc.exists) {
      // KIVOO_SECFIX (S8): a rejected request stays as a tombstone with a
      // rejected_at stamp instead of vanishing, so a re-send right after a
      // rejection can be refused. Once the cooldown has passed the tombstone
      // is overwritten below with a fresh pending request.
      final existingData = existingRequestDoc.data();
      if ((existingData?['status'] ?? '').toString() == 'rejected') {
        final rejectedAt = existingData?['rejected_at'];
        final when = rejectedAt is Timestamp ? rejectedAt.toDate() : null;
        final withinCooldown = when == null ||
            DateTime.now().difference(when) < friendRequestRejectCooldown;
        if (withinCooldown) {
          throw StateError('استنى شوية قبل ما تبعت طلب صداقة تاني لنفس اللاعب.');
        }
      } else {
        throw StateError('يوجد طلب صداقة بالفعل.');
      }
    }

    // BUG 5 FIX (2026-12-05): a rejected tombstone in MY incoming list is
    // not a live request from this player — I already deleted/rejected it
    // — so it must not block sending a fresh request. Only a live pending
    // request blocks the send (accept that one instead). The old code threw
    // on ANY existing doc, so a rejected request blocked re-sends forever.
    if (reverseRequestDoc.exists) {
      final reverseStatus =
          (reverseRequestDoc.data()?['status'] ?? 'pending').toString();
      if (reverseStatus != 'rejected') {
        throw StateError('لديك طلب صداقة وارد من هذا اللاعب.');
      }
    }

    // Clear my rejected tombstone for this player so the deleted request is
    // really gone. Best-effort: a failed delete must never block the send
    // (the status check above already ignores tombstones).
    if (reverseRequestDoc.exists) {
      try {
        await reverseRequestRef.delete();
      } catch (_) {}
    }

    await requestRef.set(<String, dynamic>{
      'uid': currentUid,
      'player_id': senderPlayerId,
      'username': senderName,
      'status': 'pending',
      'sent_at': FieldValue.serverTimestamp(),
    });
  }

  /// KIVOO_SPEED (K4): keyset pagination. [startAfter] is the snapshot of
  /// the last row of the previous page (see [friendRequestDoc]).
  /// KIVOO_SCALE: [limit] defaults to [friendsPageSize] instead of
  /// uncapped — pass a larger explicit limit (with [startAfter] paging)
  /// to walk a longer list. Same single-field order as before, so no
  /// new index is needed.
  static Future<List<Map<String, dynamic>>> getIncomingFriendRequests(
    String currentUid, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = friendsPageSize,
  }) async {
    if (currentUid.isEmpty) return const [];

    var query = _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection(_friendRequestsCollection)
        .orderBy('sent_at', descending: true);
    if (startAfter != null) query = query.startAfterDocument(startAfter);
    query = query.limit(limit);
    final snapshot = await query.get();

    return snapshot.docs
        .map((doc) => {'id': doc.id, ...doc.data()})
        // KIVOO_SECFIX (S8): rejected tombstones live in the same collection
        // so the cooldown can be enforced; they are not incoming requests.
        .where((row) => (row['status'] ?? 'pending').toString() != 'rejected')
        .toList();
  }

  /// The document snapshot for one incoming friend request, for keyset
  /// scroll-back (see [getIncomingFriendRequests]). Null when it is gone.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> friendRequestDoc(
    String currentUid,
    String requesterUid,
  ) async {
    if (currentUid.isEmpty || requesterUid.isEmpty) return null;
    final doc = await _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection(_friendRequestsCollection)
        .doc(requesterUid)
        .get();
    return doc.exists ? doc : null;
  }

  static Future<void> acceptFriendRequest({
    required String currentUid,
    required String requesterUid,
  }) async {
    if (currentUid.isEmpty || requesterUid.isEmpty) return;

    final currentUserRef = _db.collection(_usersCollection).doc(currentUid);
    final requesterUserRef = _db.collection(_usersCollection).doc(requesterUid);
    final requestRef = currentUserRef
        .collection(_friendRequestsCollection)
        .doc(requesterUid);
    final currentFriendRef = currentUserRef
        .collection('friends')
        .doc(requesterUid);
    final requesterFriendRef = requesterUserRef
        .collection('friends')
        .doc(currentUid);
    final reverseRequestRef = requesterUserRef
        .collection(_friendRequestsCollection)
        .doc(currentUid);

    await _db.runTransaction((transaction) async {
      final requestDoc = await transaction.get(requestRef);
      if (!requestDoc.exists) {
        throw StateError('طلب الصداقة غير موجود.');
      }
      // KIVOO_SECFIX (S8): a rejected tombstone is not an open request.
      if ((requestDoc.data()?['status'] ?? '').toString() == 'rejected') {
        throw StateError('طلب الصداقة غير موجود.');
      }

      final currentUserDoc = await transaction.get(currentUserRef);
      // BUG 1 FIX (2026-12-05): the requester's users/{uid} doc must NOT
      // be read here. users/{uid} is owner-only readable (S2), so this
      // read denied the whole transaction with permission-denied every
      // time. The request doc already carries the sender's username and
      // player_id (written by sendFriendRequest), so they are the source
      // of truth; missing values fall back to 'Player' / '' below.
      final currentUsername = (currentUserDoc.data()?['username'] ?? 'Player')
          .toString()
          .trim();
      final currentPlayerId = (currentUserDoc.data()?['player_id'] ?? '')
          .toString()
          .trim();
      final senderUsername =
          (requestDoc.data()?['username'] ?? 'Player').toString().trim();
      final senderPlayerId =
          (requestDoc.data()?['player_id'] ?? '').toString().trim();

      transaction.set(currentFriendRef, <String, dynamic>{
        'uid': requesterUid,
        'player_id': senderPlayerId,
        'username': senderUsername,
        'added_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      transaction.set(requesterFriendRef, <String, dynamic>{
        'uid': currentUid,
        'player_id': currentPlayerId,
        'username': currentUsername,
        'added_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      transaction.delete(requestRef);
      transaction.delete(reverseRequestRef);
    });
  }

  static Future<void> rejectFriendRequest({
    required String currentUid,
    required String requesterUid,
  }) async {
    if (currentUid.isEmpty || requesterUid.isEmpty) return;

    // KIVOO_SECFIX (S8): leave a rejected tombstone (status + rejected_at)
    // instead of deleting outright, so [sendFriendRequest] can refuse a
    // re-send until [friendRequestRejectCooldown] has passed.
    final ref = _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection(_friendRequestsCollection)
        .doc(requesterUid);
    try {
      await ref.set(<String, dynamic>{
        'uid': requesterUid,
        'status': 'rejected',
        'rejected_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {
      // Rules that only allow deletes on this collection: fall back to the
      // old delete so rejecting still works (the cooldown is then lost).
      await ref.delete();
    }
  }

  /// KIVOO_SPEED (K4): keyset pagination — see
  /// [getIncomingFriendRequests]. KIVOO_SCALE: [limit] defaults to
  /// [friendsPageSize]; invite pickers that need a longer list must
  /// pass a larger explicit limit (or page with [startAfter]).
  static Future<List<Map<String, dynamic>>> getFriends(
    String currentUid, {
    DocumentSnapshot<Map<String, dynamic>>? startAfter,
    int limit = friendsPageSize,
  }) async {
    if (currentUid.isEmpty) return const [];

    var query = _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection('friends')
        .orderBy('added_at', descending: true);
    if (startAfter != null) query = query.startAfterDocument(startAfter);
    query = query.limit(limit);
    final snapshot = await query.get();

    return snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
  }

  /// The document snapshot for one friend entry, for keyset scroll-back
  /// (see [getFriends]). Null when it is gone.
  static Future<DocumentSnapshot<Map<String, dynamic>>?> friendDoc(
    String currentUid,
    String friendUid,
  ) async {
    if (currentUid.isEmpty || friendUid.isEmpty) return null;
    final doc = await _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection('friends')
        .doc(friendUid)
        .get();
    return doc.exists ? doc : null;
  }

  /// The newest [limit] friends as the list changes, so accepting a
  /// request shows up without switching tabs. KIVOO_SCALE: the listener
  /// is capped at [friendsPageSize] by default instead of streaming the
  /// whole friends collection; a surface that must show more (lobby
  /// invite picker) passes a larger explicit [limit].
  static Stream<List<Map<String, dynamic>>> friendsStream(
    String currentUid, {
    int limit = friendsPageSize,
  }) {
    if (currentUid.isEmpty) {
      return Stream<List<Map<String, dynamic>>>.value(
        const <Map<String, dynamic>>[],
      );
    }
    return _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection('friends')
        .orderBy('added_at', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => <String, dynamic>{'id': doc.id, ...doc.data()})
              .toList(),
        );
  }

  static Future<void> removeFriend(String currentUid, String friendUid) async {
    if (currentUid.isEmpty || friendUid.isEmpty) return;

    await _db
        .collection(_usersCollection)
        .doc(currentUid)
        .collection('friends')
        .doc(friendUid)
        .delete();
  }
}

/// Thrown by [FirebaseDatabaseService.changeUsernameWithCoins] when the
/// balance does not cover the ladder price of this change.
class InsufficientCoinsException implements Exception {
  InsufficientCoinsException({required this.price, required this.balance});

  final int price;
  final int balance;

  @override
  String toString() =>
      'InsufficientCoinsException(price: $price, balance: $balance)';
}

/// KIVOO_SPEED (K7): one cached display-profile read with its fetch time.
class _CachedProfile {
  const _CachedProfile(this.data, this.at);

  final Map<String, dynamic> data;
  final DateTime at;
}
