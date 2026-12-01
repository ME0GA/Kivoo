import 'package:shared_preferences/shared_preferences.dart';

import 'kivoo_log.dart';

/// Remembers the room the player was in, so a reload (or coming back to the
/// app) drops them straight back into the same room and seat instead of the
/// home screen.
class RoomMemory {
  RoomMemory._();

  static const String _codeKey = 'kivoo_last_room';
  static const String _nameKey = 'kivoo_last_room_name';
  static const String _passKey = 'kivoo_last_room_pass';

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
}
