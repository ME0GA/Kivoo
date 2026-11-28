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
}
