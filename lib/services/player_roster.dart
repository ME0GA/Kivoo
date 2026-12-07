import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/kivoo_log.dart';

/// KIVOO_ROSTER: the names typed on a pass-the-phone setup screen (غمزة today)
/// outlive the app, so leaving Kivoo and coming back does not mean typing the
/// same four names again.
///
/// Two layers, both best-effort:
///  * the device: SharedPreferences, keyed by account and game, so a cold
///    start (or a reload of the web build) fills the list back in at once,
///    with no network;
///  * the account: `player_rosters/{uid}/games/{game}` in Firestore, so the
///    same player finds the same names after a reinstall, after clearing the
///    browser, or on another device. firestore.rules lets the owner alone read
///    and write it (KIVOO_ROSTER, 2026-12-07).
///
/// Nothing here may break a game: every failure is logged and swallowed, and
/// an empty list is always a valid answer.
class PlayerRoster {
  PlayerRoster._();

  /// غمزة, the pass-the-phone game whose setup screen types the players in.
  static const String ghamza = 'ghamza';

  /// The table size the غمزة setup screen enforces, applied again before
  /// anything is stored so a bad list can never grow without bound.
  static const int maxNames = 16;

  /// Longer than any typed player name; only there so one pasted paragraph
  /// cannot become a name.
  static const int maxNameLength = 60;

  static const String _collection = 'player_rosters';
  static const String _games = 'games';
  static const String _prefsPrefix = 'kivoo_roster_';
  static const Duration _readTimeout = Duration(seconds: 4);
  static const Duration _writeTimeout = Duration(seconds: 6);

  /// The signed-in player's id, or '' when nobody is signed in, and in a
  /// widget test, where Firebase is not initialised at all.
  static String _uid() {
    try {
      return FirebaseAuth.instance.currentUser?.uid ?? '';
    } catch (e) {
      kivooLogError('PlayerRoster._uid', e);
      return '';
    }
  }

  static String _prefsKey(String game, String uid) =>
      '$_prefsPrefix${game}_${uid.isEmpty ? 'local' : uid}';

  /// The names to show when [game]'s setup screen opens.
  ///
  /// The device copy wins whenever there is one, even an empty one: an empty
  /// saved list means the host removed the players, and the account copy must
  /// not bring them back.
  static Future<List<String>> load(String game) async {
    final String uid = _uid();
    final List<String>? device = await _loadDevice(game, uid);
    if (device != null) return device;
    final List<String>? account = await _loadAccount(game, uid);
    if (account == null) return <String>[];
    await _saveDevice(game, uid, account);
    return account;
  }

  /// Stores [names] on the device and on the account.
  static Future<void> save(String game, List<String> names) async {
    final List<String> clean = sanitize(names);
    final String uid = _uid();
    await _saveDevice(game, uid, clean);
    await _saveAccount(game, uid, clean);
  }

  /// Trims, drops blanks and duplicates (case-insensitively, the way the
  /// setup screen refuses a repeated name) and applies the caps.
  static List<String> sanitize(List<String> names) {
    final List<String> out = <String>[];
    final Set<String> seen = <String>{};
    for (final String raw in names) {
      final String name = raw.trim();
      if (name.isEmpty) continue;
      if (!seen.add(name.toLowerCase())) continue;
      out.add(
        name.length > maxNameLength ? name.substring(0, maxNameLength) : name,
      );
      if (out.length >= maxNames) break;
    }
    return out;
  }

  // ---- the device ----

  /// `null` means nothing is stored here; an empty list is a stored answer.
  static Future<List<String>?> _loadDevice(String game, String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_prefsKey(game, uid));
    } catch (e) {
      kivooLogError('PlayerRoster._loadDevice', e);
      return null;
    }
  }

  static Future<void> _saveDevice(
    String game,
    String uid,
    List<String> names,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey(game, uid), names);
    } catch (e) {
      kivooLogError('PlayerRoster._saveDevice', e);
    }
  }

  // ---- the account ----

  static DocumentReference<Map<String, dynamic>>? _doc(
    String game,
    String uid,
  ) {
    if (uid.isEmpty) return null;
    try {
      return FirebaseFirestore.instance
          .collection(_collection)
          .doc(uid)
          .collection(_games)
          .doc(game);
    } catch (e) {
      kivooLogError('PlayerRoster._doc', e);
      return null;
    }
  }

  /// `null` means there is no copy on the account to fall back on.
  static Future<List<String>?> _loadAccount(String game, String uid) async {
    final DocumentReference<Map<String, dynamic>>? doc = _doc(game, uid);
    if (doc == null) return null;
    try {
      final DocumentSnapshot<Map<String, dynamic>> snap = await doc
          .get()
          .timeout(_readTimeout);
      final Map<String, dynamic>? data = snap.data();
      if (data == null) return null;
      final Object? raw = data['names'];
      if (raw is! List) return null;
      final List<String> names = <String>[];
      for (final Object? name in raw) {
        names.add(name?.toString() ?? '');
      }
      return sanitize(names);
    } catch (e) {
      kivooLogError('PlayerRoster._loadAccount', e);
      return null;
    }
  }

  static Future<void> _saveAccount(
    String game,
    String uid,
    List<String> names,
  ) async {
    final DocumentReference<Map<String, dynamic>>? doc = _doc(game, uid);
    if (doc == null) return;
    try {
      await doc
          .set(<String, dynamic>{
            'game': game,
            'names': names,
            'updated_at': FieldValue.serverTimestamp(),
          })
          .timeout(_writeTimeout);
    } catch (e) {
      kivooLogError('PlayerRoster._saveAccount', e);
    }
  }
}
