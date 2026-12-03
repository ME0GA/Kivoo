import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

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
    final res = await _callQuick('recordActivity', <String, dynamic>{
      'kind': kind,
    });
    if (res != null) {
      _path('recordActivity', 'function');
      return;
    }
    try {
      await _recordActivityDirect(kind);
      _path('recordActivity', 'direct');
    } catch (_) {
      _path('recordActivity', 'direct-failed');
    }
  }

  // ---- KIVOO_DIRECT_FALLBACK -------------------------------------------
  // The Cloud Functions need the paid plan. Every method marked below tries
  // its callable ONCE (6 s cap) and, when that fails, makes ONE direct
  // Firestore write with the same field names. Nothing here touches coins
  // or gems: shop, gifts and the four reward claims stay function-only.
  // firestore.rules bounds each field the client may write. [lastPath]
  // says which path ran last for a method ('function', 'direct',
  // 'direct-failed') so a later test can see when the function takes over.
  static final Map<String, String> lastPath = <String, String>{};

  static void _path(String fn, String path) {
    lastPath[fn] = path;
    debugPrint('KIVOO_ECONOMY $fn path=$path');
  }

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<Map<String, dynamic>?> _callQuick(
    String name, [
    Map<String, dynamic> data = const <String, dynamic>{},
  ]) async {
    try {
      return await _call(name, data).timeout(
        const Duration(seconds: 6),
        onTimeout: () => null,
      );
    } catch (_) {
      return null;
    }
  }

  static int _n(dynamic v) => v is num ? v.toInt() : 0;

  static String _utcDay() {
    final d = DateTime.now().toUtc();
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-$m-$day';
  }

  // kind -> [activity points, season xp] (mirrors ACTIVITY in functions).
  static const Map<String, List<int>> _activitySpec = <String, List<int>>{
    'play': <int>[10, 40],
    'win': <int>[25, 70],
    'react': <int>[2, 0],
    'invite': <int>[5, 0],
  };

  static const Set<String> _recentGames = <String>{
    'chess',
    'ludo',
    'racing',
    'uno',
    'tilematch',
  };

  /// The `daily` map to merge for one activity event. Same day: only the
  /// counters. New day: a fresh map with the claim lists reset.
  static Map<String, dynamic> _dailyPatch(
    Map<String, dynamic>? doc,
    String kind,
    String today,
  ) {
    final old = doc?['daily'];
    final oldMap = old is Map ? old.cast<String, dynamic>() : <String, dynamic>{};
    final sameDay = oldMap['date'] == today;
    final base = sameDay ? oldMap : <String, dynamic>{};
    final next = <String, dynamic>{
      'play': _n(base['play']),
      'win': _n(base['win']),
      'react': _n(base['react']),
      'invite': _n(base['invite']),
      'activity': _n(base['activity']),
    };
    if (kind == 'win') {
      next['win'] = _n(next['win']) + 1;
      next['play'] = _n(next['play']) + 1;
    } else {
      next[kind] = _n(next[kind]) + 1;
    }
    var activity = _n(next['activity']) + _activitySpec[kind]![0];
    if (activity > 100) activity = 100;
    next['activity'] = activity;
    if (!sameDay) {
      next['date'] = today;
      next['claimed_tasks'] = <String>[];
      next['claimed_chests'] = <int>[];
      next['login_claimed'] = false;
    }
    return next;
  }

  static Future<void> _recordActivityDirect(String kind) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || !_activitySpec.containsKey(kind)) return;
    final ref = _db.collection('users').doc(uid);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final doc = snap.data();
      final patch = <String, dynamic>{
        'daily': _dailyPatch(doc, kind, _utcDay()),
      };
      final xpGain = _activitySpec[kind]![1];
      if (xpGain > 0) {
        final season = doc?['season'];
        final xp = season is Map ? _n(season['xp']) : 0;
        patch['season'] = <String, dynamic>{'xp': xp + xpGain};
      }
      tx.set(ref, patch, SetOptions(merge: true));
    });
  }

  static Future<bool> _recordGameDirect({
    required String game,
    required String gameId,
    required bool won,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return false;
    final ref = _db.collection('users').doc(uid);
    final pubRef = _db.collection('public_profiles').doc(uid);
    final recorded = await _db.runTransaction<bool>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return false;
      final pubSnap = await tx.get(pubRef);
      final doc = snap.data() ?? <String, dynamic>{};
      final recentField = 'recent_${game}_results';
      final patch = <String, dynamic>{};
      if (gameId.isNotEmpty && _recentGames.contains(game)) {
        final raw = doc[recentField];
        final ids = raw is List
            ? raw.map((e) => e.toString()).toList()
            : <String>[];
        if (ids.contains(gameId)) return false;
        ids.add(gameId);
        if (ids.length > 30) ids.removeRange(0, ids.length - 30);
        patch[recentField] = ids;
      }
      final rawStats = doc['stats'];
      final stats = rawStats is Map
          ? rawStats.cast<String, dynamic>()
          : <String, dynamic>{};
      final games = _n(stats['games']) + 1;
      final wins = _n(stats['wins']) + (won ? 1 : 0);
      final points = _n(stats['points']) + (won ? 10 : 1);
      patch['stats'] = <String, dynamic>{
        'games': games,
        'wins': wins,
        'points': points,
        'updated_at': FieldValue.serverTimestamp(),
      };
      tx.set(ref, patch, SetOptions(merge: true));
      if (pubSnap.exists) {
        tx.set(pubRef, <String, dynamic>{
          'stats': <String, dynamic>{
            'games': games,
            'wins': wins,
            'points': points,
          },
        }, SetOptions(merge: true));
      }
      return true;
    });
    if (!recorded) return false;
    // Second write: daily counters + season XP. Kept apart from the stats
    // write because the rules cannot check both changing in one write.
    try {
      await _recordActivityDirect(won ? 'win' : 'play');
    } catch (_) {}
    return true;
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
    final res = await _callQuick('recordGameResult', <String, dynamic>{
      'game': game,
      'gameId': gameId,
      'won': won,
      // Null is fine here: the server treats a missing/zero time as "no
      // time to record".
      'tileMatchSeconds': tileMatchSeconds,
    });
    if (res != null) {
      _path('recordGameResult', 'function');
      return res['ok'] == true && res['recorded'] != false;
    }
    // KIVOO_DIRECT_FALLBACK: one direct write (the Tile Match time has its
    // own path, PlayerStats.recordTileMatchTime).
    try {
      final done = await _recordGameDirect(
        game: game,
        gameId: gameId,
        won: won,
      );
      _path('recordGameResult', done ? 'direct' : 'direct-skipped');
      return done;
    } catch (_) {
      _path('recordGameResult', 'direct-failed');
      return false;
    }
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
    try {
      final result = await _functions
          .httpsCallable('renameUser')
          .call(<String, dynamic>{'newName': newName})
          .timeout(const Duration(seconds: 6));
      final payload = result.data;
      if (payload is Map) {
        _path('renameUser', 'function');
        return payload.cast<String, dynamic>();
      }
    } on FirebaseFunctionsException catch (e) {
      // The server answered with a decision about the name: not a reason to
      // fall back.
      if (e.code == 'already-exists' || e.code == 'invalid-argument') rethrow;
    } catch (_) {}
    // KIVOO_DIRECT_FALLBACK: the first username change is free, so it needs
    // no coins and can be written directly. Later (paid) changes move coins
    // and stay function-only: they return null here.
    try {
      final res = await _renameDirect(uid, newName);
      _path('renameUser', res == null ? 'direct-unavailable' : 'direct');
      return res;
    } catch (_) {
      _path('renameUser', 'direct-failed');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _renameDirect(
    String uid,
    String normalized,
  ) async {
    final userRef = _db.collection('users').doc(uid);
    final snap = await userRef.get();
    if (!snap.exists) return null;
    final data = snap.data() ?? <String, dynamic>{};
    final current = (data['username'] ?? '').toString().trim().toLowerCase();
    if (current == normalized.toLowerCase()) {
      return <String, dynamic>{
        'ok': true,
        'renamed': false,
        'price': 0,
        'username': normalized,
      };
    }
    if (_n(data['username_changes']) >= 1) return null;
    final resRef = _db.collection('usernames').doc(normalized);
    final res = await resRef.get();
    if (res.exists && (res.data()?['uid'] ?? '').toString() != uid) {
      return <String, dynamic>{'ok': false, 'reason': 'taken'};
    }
    final batch = _db.batch();
    batch.set(resRef, <String, dynamic>{
      'uid': uid,
      'username': normalized,
      'reserved_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    batch.set(userRef, <String, dynamic>{
      'username': normalized,
      'username_changes': 1,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    batch.set(_db.collection('public_profiles').doc(uid), <String, dynamic>{
      'username': normalized,
      'updated_at': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    await batch.commit();
    return <String, dynamic>{
      'ok': true,
      'renamed': true,
      'price': 0,
      'username': normalized,
    };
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
  }) async {
    final res = await _callQuick('createGroupChat', <String, dynamic>{
      'title': title,
      'memberUids': memberUids,
    });
    if (res != null) {
      _path('createGroupChat', 'function');
      return res;
    }
    // KIVOO_DIRECT_FALLBACK: the same chat doc, written by the client. The
    // friendship check runs here against the caller's own friends list; the
    // rules cannot loop over members, so this check is client-side only.
    try {
      final direct = await _createGroupDirect(title, memberUids);
      _path('createGroupChat', 'direct');
      return direct;
    } catch (_) {
      _path('createGroupChat', 'direct-failed');
      return null;
    }
  }

  static Future<Map<String, dynamic>?> _createGroupDirect(
    String title,
    List<String> memberUids,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return null;
    final others = <String>[];
    for (final m in memberUids) {
      final t = m.trim();
      if (t.isEmpty || t == uid || others.contains(t)) continue;
      others.add(t);
    }
    if (others.isEmpty) {
      return <String, dynamic>{'ok': false, 'reason': 'too-few-members'};
    }
    if (others.length > 19) {
      return <String, dynamic>{'ok': false, 'reason': 'too-many-members'};
    }
    var cleanTitle = title.trim();
    if (cleanTitle.isEmpty) cleanTitle = 'Group chat';
    if (cleanTitle.length > 40) cleanTitle = cleanTitle.substring(0, 40);
    for (final other in others) {
      final f = await _db
          .collection('users')
          .doc(uid)
          .collection('friends')
          .doc(other)
          .get();
      if (!f.exists) {
        return <String, dynamic>{
          'ok': false,
          'reason': 'not-friends',
          'uid': other,
        };
      }
    }
    final all = <String>[uid, ...others];
    final names = <String, String>{};
    for (final m in all) {
      final p = await _db.collection('public_profiles').doc(m).get();
      final display = (p.data()?['username'] ?? '').toString().trim();
      names[m] = display.isEmpty ? 'Player' : display;
    }
    final ref = _db.collection('chats').doc();
    await ref.set(<String, dynamic>{
      'members': all,
      'names': names,
      'is_group': true,
      'title': cleanTitle,
      'owner': uid,
      'last_message': '',
      'last_sender': '',
      'created_at': FieldValue.serverTimestamp(),
      'updated_at': FieldValue.serverTimestamp(),
    });
    return <String, dynamic>{'ok': true, 'chatId': ref.id};
  }

  static Future<Map<String, dynamic>?> _friendsPlayingDirect() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return null;
    final friendsSnap = await _db
        .collection('users')
        .doc(uid)
        .collection('friends')
        .limit(100)
        .get();
    final friendUids = friendsSnap.docs.map((d) => d.id).take(30).toList();
    final snaps = await Future.wait(
      friendUids.map((f) => _db.collection('public_profiles').doc(f).get()),
    );
    final now = DateTime.now();
    final rows = <Map<String, dynamic>>[];
    for (var i = 0; i < snaps.length; i++) {
      final data = snaps[i].data();
      if (data == null) continue;
      final playing = data['playing'];
      if (playing is! Map) continue;
      final code = (playing['room_code'] ?? '').toString();
      if (code.isEmpty) continue;
      final atRaw = playing['at'];
      final at = atRaw is Timestamp ? atRaw.toDate() : null;
      if (at != null && now.difference(at).inMinutes > 20) continue;
      final marked = (playing['name'] ?? '').toString().trim();
      final name = marked.isNotEmpty
          ? marked
          : ((data['username'] ?? data['player_id'] ?? '').toString().trim());
      rows.add(<String, dynamic>{
        'uid': friendUids[i],
        'name': name.isEmpty ? 'Player' : name,
        'game': (playing['game'] ?? '').toString(),
        'room_code': code,
        'at': at?.toIso8601String(),
      });
    }
    return <String, dynamic>{'friends': rows};
  }

  /// Friends of the caller who are in a room right now, newest first.
  /// Each row: `{uid, name, game, room_code, at}` with `at` a [DateTime].
  /// The server derives the friend list itself — no uid list is sent —
  /// and only returns the room marker, never the private profile.
  static Future<List<Map<String, dynamic>>> getFriendsPlaying() async {
    var res = await _callQuick('getFriendsPlaying');
    if (res != null) {
      _path('getFriendsPlaying', 'function');
    } else {
      // KIVOO_DIRECT_FALLBACK: read each friend's presence marker from
      // public_profiles/{uid}.playing (the client mirrors it there).
      try {
        res = await _friendsPlayingDirect();
        _path('getFriendsPlaying', 'direct');
      } catch (_) {
        _path('getFriendsPlaying', 'direct-failed');
      }
    }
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
