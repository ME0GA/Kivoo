import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../utils/kivoo_log.dart';
import '../../services/weplay.dart';

/// Remembers the room the player was in, so a reload (or coming back to the
/// app) drops them straight back into the same room and seat instead of the
/// home screen.
class RoomMemory {
  RoomMemory._();

  static const String _codeKey = 'kivoo_last_room';
  static const String _nameKey = 'kivoo_last_room_name';
  static const String _passKey = 'kivoo_last_room_pass';
  static const String _miniPlayerSideKey = 'kivoo_mini_player_left';

  static Future<void> remember({
    required String code,
    String name = '',
    String password = '',
  }) async {
    if (code.trim().isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_codeKey, code.trim());
      await prefs.setString(_nameKey, name);
      await prefs.setString(_passKey, password);
    } catch (e) {
      kivooLogError('RoomMemory.remember', e);
      // Remembering the room is a convenience; never break a join over it.
    }
    // KIVOO_PRESENCE: a player sitting in a room shows as "playing now" to
    // their friends, so a friend can see them and jump straight in. The Tile
    // Match lobby marks itself the same way; voice rooms had no marker.
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isNotEmpty) {
        await Presence.setPlaying(
          uid: uid,
          game: 'Voice Room',
          roomCode: code.trim(),
          name: name,
        );
      }
    } catch (_) {
      // Presence is decoration: never break a join over it.
    }
  }

  static Future<void> forget() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_codeKey);
      await prefs.remove(_nameKey);
      await prefs.remove(_passKey);
    } catch (e) {
      kivooLogError('RoomMemory.forget', e);
    }
    // KIVOO_PRESENCE: leaving the room clears the "playing now" marker.
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
      if (uid.isNotEmpty) await Presence.clear(uid);
    } catch (_) {
      // Presence is decoration: never break a leave over it.
    }
  }

  static Future<Map<String, String>> last() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return <String, String>{
        'code': prefs.getString(_codeKey) ?? '',
        'name': prefs.getString(_nameKey) ?? '',
        'password': prefs.getString(_passKey) ?? '',
      };
    } catch (e) {
      kivooLogError('RoomMemory.last', e);
      return <String, String>{'code': '', 'name': '', 'password': ''};
    }
  }

  /// Which screen edge the floating mini-player capsule snaps to (item 8c).
  /// `true` = left edge, `false` = right edge (the historical default).
  static Future<void> rememberMiniPlayerSide({required bool left}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_miniPlayerSideKey, left);
    } catch (e) {
      kivooLogError('RoomMemory.rememberMiniPlayerSide', e);
      // The snap side is a convenience; never break the room over it.
    }
  }

  /// Last snapped edge of the mini-player capsule; `false` (right) when
  /// nothing was stored yet.
  static Future<bool> miniPlayerSideLeft() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_miniPlayerSideKey) ?? false;
    } catch (e) {
      kivooLogError('RoomMemory.miniPlayerSideLeft', e);
      return false;
    }
  }
}
