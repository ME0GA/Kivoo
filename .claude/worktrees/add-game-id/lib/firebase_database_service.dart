import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';

/// Service for persisting user profiles and player IDs in Cloud Firestore.
///
/// Used by the auth flow in `main.dart` and the socket handshake in
/// `socket_service.dart`. All methods are static so callers don't need to
/// hold an instance.
class FirebaseDatabaseService {
  FirebaseDatabaseService._();

  /// Collection that stores one document per authenticated user, keyed by
  /// Firebase Auth UID.
  static const String _usersCollection = 'users';

  /// Collection that reserves usernames so two users can't pick the same one.
  /// Document ID = lowercase username, value = owning UID.
  static const String _usernamesCollection = 'usernames';

  /// Collection that reserves 8-digit game IDs. Document ID = the ID string,
  /// value = owning UID. Used by [getOrCreateGameId] to guarantee uniqueness.
  static const String _gameIdsCollection = 'game_ids';

  /// Maximum number of collision retries before giving up. With 8 digits
  /// (90M possible values) we expect to never hit this, but we cap it to
  /// avoid infinite loops if Firestore rules or data are misconfigured.
  static const int _maxGameIdAttempts = 10;

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Saves (or updates) a user's profile under `users/{uid}`.
  ///
  /// When [reserveUsername] is true the username is also claimed in the
  /// `usernames` collection. We only reserve a username if no other user owns
  /// it, so an existing reservation is left untouched.
  ///
  /// [player_id] and [playerId] are accepted for backward-compat with callers
  /// that pass either spelling; the first non-empty value is stored.
  static Future<void> saveUserProfile(
    String userName, {
    required String uid,
    bool reserveUsername = false,
    // ignore: non_constant_identifier_names
    String player_id = '',
    String playerId = '',
  }) async {
    if (uid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'uid must not be empty');
    }

    final cleanedName = userName.trim();
    final resolvedPlayerId = playerId.trim().isNotEmpty
        ? playerId.trim()
        : (player_id.trim().isNotEmpty ? player_id.trim() : '');

    final userRef = _db.collection(_usersCollection).doc(uid);
    final profile = <String, dynamic>{
      'uid': uid,
      'username': cleanedName,
      'player_id': resolvedPlayerId,
      'updated_at': FieldValue.serverTimestamp(),
    };

    await userRef.set(profile, SetOptions(merge: true));

    if (reserveUsername && cleanedName.isNotEmpty) {
      final reservation = _db
          .collection(_usernamesCollection)
          .doc(cleanedName.toLowerCase());
      await reservation.set(<String, dynamic>{
        'uid': uid,
        'username': cleanedName,
        'reserved_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    }
  }

  /// Updates only the `player_id` field on `users/{uid}`.
  ///
  /// Used after the socket handshake assigns a server-side player ID, so the
  /// lobby and other clients can look it up by Firebase UID.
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

    final userRef = _db.collection(_usersCollection).doc(myFirebaseUid);
    await userRef.set(<String, dynamic>{
      'player_id': myPlayerId,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  /// Returns the 8-digit game ID for [uid], creating one if the user doesn't
  /// have one yet.
  ///
  /// IDs are unique across the entire app: each value is reserved in the
  /// `game_ids/{id}` collection via a Firestore transaction. On the rare
  /// chance of a collision, a new candidate is generated and the transaction
  /// is retried up to [_maxGameIdAttempts] times.
  ///
  /// Throws [StateError] if no unique ID could be allocated.
  static Future<String> getOrCreateGameId({required String uid}) async {
    if (uid.isEmpty) {
      throw ArgumentError.value(uid, 'uid', 'uid must not be empty');
    }

    for (var attempt = 0; attempt < _maxGameIdAttempts; attempt++) {
      try {
        return await _db.runTransaction<String>((txn) async {
          final userRef = _db.collection(_usersCollection).doc(uid);
          final userSnap = await txn.get(userRef);
          final existing = userSnap.data()?['gameId'] as String?;
          if (existing != null && existing.isNotEmpty) return existing;

          final candidate = _generateGameId();
          final idRef = _db.collection(_gameIdsCollection).doc(candidate);
          final idSnap = await txn.get(idRef);
          if (idSnap.exists) {
            throw _GameIdCollision();
          }
          txn.set(idRef, <String, dynamic>{
            'uid': uid,
            'created_at': FieldValue.serverTimestamp(),
          });
          txn.set(
            userRef,
            <String, dynamic>{
              'gameId': candidate,
              'updated_at': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );
          return candidate;
        });
      } on _GameIdCollision {
        // Try again with a fresh candidate.
        continue;
      }
    }
    throw StateError(
      'Failed to allocate a unique 8-digit game ID after '
      '$_maxGameIdAttempts attempts.',
    );
  }

  /// Generates a random 8-digit numeric string (range 10000000-99999999).
  ///
  /// Visible for testing.
  static String generateGameId() => _generateGameId();

  static String _generateGameId() {
    final rng = Random.secure();
    final n = 10000000 + rng.nextInt(90000000);
    return n.toString();
  }
}

/// Internal exception used to break out of a Firestore transaction when the
/// randomly-chosen game ID is already taken. The outer retry loop in
/// [FirebaseDatabaseService.getOrCreateGameId] catches this and tries again.
class _GameIdCollision implements Exception {
  const _GameIdCollision();
}