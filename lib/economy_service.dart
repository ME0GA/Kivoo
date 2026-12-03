import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// Client side of the Kivoo economy Cloud Functions (S1 follow-up).
///
/// The Firestore rules on main deny every client write that touches
/// `coins`, `gems`, `season`, `stats` or `daily` on `users/{uid}`, so the
/// screens below used to write those fields directly and now call these
/// functions instead. Every amount is decided by the server catalogs in
/// `functions/index.js` — the client only passes ids (task id, gift id,
/// item id, game id), never an amount.
///
/// All methods fail closed and never throw: a failed call returns false /
/// an empty list, so a game or a room never breaks because the economy is
/// unreachable. Callers that need the reason (insufficient coins vs.
/// already claimed) use the `*Result` variants that return the raw map.
class EconomyService {
  EconomyService._();

  /// The functions deploy to us-central1 (see functions/index.js), which
  /// is also the default region of `FirebaseFunctions.instance`.
  static FirebaseFunctions get _functions => FirebaseFunctions.instance;

  static Future<Map<String, dynamic>?> _call(
    String name, [
    Map<String, dynamic> data = const <String, dynamic>{},
  ]) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return null;
    try {
      final result = await _functions.httpsCallable(name).call(data);
      final payload = result.data;
      if (payload is Map) return payload.cast<String, dynamic>();
      return null;
    } on FirebaseFunctionsException {
      return null;
    } catch (_) {
      return null;
    }
  }

  /// True only when the server answered `{ok: true}`.
  static Future<bool> _callOk(
    String name, [
    Map<String, dynamic> data = const <String, dynamic>{},
  ]) async {
    final res = await _call(name, data);
    return res != null && res['ok'] == true;
  }

  // -- daily tasks / chests / login / season (WePlayService) -------------

  static Future<bool> claimTask(String taskId) =>
      _callOk('claimTask', <String, dynamic>{'taskId': taskId});

  static Future<bool> claimChest(int threshold) =>
      _callOk('claimChest', <String, dynamic>{'threshold': threshold});

  static Future<bool> claimDailyLogin() => _callOk('claimDailyLogin');

  static Future<bool> claimSeasonLevel(int level) =>
      _callOk('claimSeasonLevel', <String, dynamic>{'level': level});

  /// Counts one activity event (play / win / react / invite). No coins
  /// move here; the daily counters and the season XP do.
  static Future<void> recordActivity(String kind) async {
    await _call('recordActivity', <String, dynamic>{'kind': kind});
  }

  // -- game results / leaderboard stats (PlayerStats, game screens) ------

  /// Records one finished game: stats + daily counters + season XP, in
  /// one server transaction, deduped by [gameId] where the game has one.
  /// Returns true when the server recorded it (false also covers "already
  /// recorded this game id" — the game itself is unaffected either way).
  static Future<bool> recordGameResult({
    required String game,
    String gameId = '',
    required bool won,
    int? tileMatchSeconds,
  }) async {
    final res = await _call('recordGameResult', <String, dynamic>{
      'game': game,
      'gameId': gameId,
      'won': won,
      // Null is fine here: the server treats a missing/zero time as "no
      // time to record".
      'tileMatchSeconds': tileMatchSeconds,
    });
    if (res == null) return false;
    return res['ok'] == true && res['recorded'] != false;
  }

  /// Saves a faster cleared Tile Match round (best time only).
  static Future<bool> recordTileMatchTime(int seconds) => _callOk(
    'recordTileMatchTime',
    <String, dynamic>{'seconds': seconds},
  );

  // -- shop / gifts --------------------------------------------------------

  /// Buys one shop item at the server catalog price.
  static Future<bool> buyShopItem(String itemId) =>
      _callOk('buyShopItem', <String, dynamic>{'itemId': itemId});

  /// Sends one voice-room gift. The raw result carries `reason`
  /// (`insufficient` vs. a failed call) so the room can show the right
  /// message. The receiver gets no coins — a gift is a chat display.
  /// [toUid] may be empty for a guest recipient (guests have no uid).
  static Future<Map<String, dynamic>?> sendGift({
    required String toUid,
    required String giftId,
  }) => _call('sendGift', <String, dynamic>{
    'toUid': toUid,
    'giftId': giftId,
  });

  // -- username rename (paid ladder) ---------------------------------------

  /// Renames the caller, charging the ladder price server-side. Returns
  /// the raw server result (`{ok, renamed, price, username}` or
  /// `{ok: false, reason: 'insufficient', price, balance}`), or null when
  /// the call itself failed. Throws [FirebaseFunctionsException] through
  /// for `already-exists` / `invalid-argument` so the caller can map them
  /// to the same errors the old transaction threw.
  static Future<Map<String, dynamic>?> renameUser(String newName) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return null;
    final result = await _functions
        .httpsCallable('renameUser')
        .call(<String, dynamic>{'newName': newName});
    final payload = result.data;
    if (payload is Map) return payload.cast<String, dynamic>();
    return null;
  }

  // -- friends playing now (friendship-gated presence) ---------------------

  /// Creates a group chat through the `createGroupChat` Cloud Function
  /// (S5). The server checks every member is an accepted friend of the
  /// caller and resolves display names itself — the client never writes
  /// the chat doc directly any more. Returns the raw server result
  /// (`{ok: true, chatId}` or `{ok: false, reason}`), or null when the
  /// call itself failed. Reasons: `not-friends`, `unknown-member`,
  /// `too-few-members`, `too-many-members`, `bad-members`, `rate-limited`.
  static Future<Map<String, dynamic>?> createGroupChat({
    required String title,
    required List<String> memberUids,
  }) => _call('createGroupChat', <String, dynamic>{
    'title': title,
    'memberUids': memberUids,
  });

  /// Friends of the caller who are in a room right now, newest first.
  /// Each row: `{uid, name, game, room_code, at}` with `at` a [DateTime].
  /// The server derives the friend list itself — no uid list is sent —
  /// and only returns the room marker, never the private profile.
  static Future<List<Map<String, dynamic>>> getFriendsPlaying() async {
    final res = await _call('getFriendsPlaying');
    if (res == null) return const <Map<String, dynamic>>[];
    final raw = res['friends'];
    if (raw is! List) return const <Map<String, dynamic>>[];
    final rows = <Map<String, dynamic>>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final row = entry.cast<String, dynamic>();
      final atRaw = row['at'];
      DateTime? at;
      if (atRaw is String && atRaw.isNotEmpty) {
        at = DateTime.tryParse(atRaw);
      }
      rows.add(<String, dynamic>{
        'uid': (row['uid'] ?? '').toString(),
        'name': (row['name'] ?? '').toString(),
        'game': (row['game'] ?? '').toString(),
        'room_code': (row['room_code'] ?? '').toString(),
        'at': at,
      });
    }
    rows.sort((a, b) {
      final atA = a['at'] as DateTime?;
      final atB = b['at'] as DateTime?;
      if (atA == null || atB == null) return 0;
      return atB.compareTo(atA);
    });
    return rows;
  }
}
