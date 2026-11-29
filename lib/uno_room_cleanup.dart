import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Deletes UNO rooms that nobody has touched for 48 hours.
///
/// This project runs on the free Spark plan, where Firebase's server-side TTL
/// deletion is not available, so nothing cleans old rooms by itself. The app
/// does it instead: every write to an UNO room or to a player doc pushes
/// expires_at 48 hours ahead (see uno_game_screen.dart), and the next signed-in
/// user to open the app deletes whatever has passed expires_at.
///
/// Best effort by design: it runs at most once every 30 minutes, deletes in
/// small batches, and swallows every error (offline, rules, a room another
/// player just removed) so it can never break the screen that calls it.
class UnoRoomCleanup {
  static const String roomsCollection = 'uno_rooms';
  static const String playersCollection = 'players';

  /// Extra wait past expires_at before deleting. Firestore rules compare
  /// against the server's clock while the query uses the phone's, so this
  /// keeps a slow clock from making a room look expired too early.
  static const Duration _clockSkewMargin = Duration(hours: 1);

  /// Small batches: this is background housekeeping, not a migration.
  static const int _maxRoomsPerSweep = 10;

  static const Duration _minTimeBetweenSweeps = Duration(minutes: 30);

  static bool _sweeping = false;
  static DateTime? _lastSweepAt;

  /// Deletes expired rooms in the background. Never throws, so it is safe to
  /// call from initState or a post-frame callback.
  static Future<void> sweep() async {
    if (_sweeping) return;
    if (FirebaseAuth.instance.currentUser == null) return;

    final now = DateTime.now();
    final lastSweep = _lastSweepAt;
    if (lastSweep != null &&
        now.difference(lastSweep) < _minTimeBetweenSweeps) {
      return;
    }

    _sweeping = true;
    _lastSweepAt = now;
    try {
      final expired = await FirebaseFirestore.instance
          .collection(roomsCollection)
          .where(
            'expires_at',
            isLessThan: Timestamp.fromDate(now.subtract(_clockSkewMargin)),
          )
          .limit(_maxRoomsPerSweep)
          .get();

      for (final room in expired.docs) {
        try {
          await _deleteRoom(room.reference);
        } catch (_) {
          // Another player may have deleted it first, or the rules may not
          // allow this user to clean it up. Leave it for the next sweep.
        }
      }
    } catch (_) {
      // Offline, or reading rooms is not allowed right now: try again later.
    } finally {
      _sweeping = false;
    }
  }

  static Future<void> _deleteRoom(
    DocumentReference<Map<String, dynamic>> roomRef,
  ) async {
    // Players first. Once the room doc is gone, a rule that checks the parent
    // room can no longer approve the delete, and the player docs would be left
    // behind for good.
    final players = await roomRef.collection(playersCollection).get();
    if (players.docs.isNotEmpty) {
      final batch = FirebaseFirestore.instance.batch();
      for (final player in players.docs) {
        batch.delete(player.reference);
      }
      await batch.commit();
    }
    await roomRef.delete();
  }
}
