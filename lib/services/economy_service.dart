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
/// KIVOO_DIRECT_FALLBACK (2026-12-05): the functions are NOT deployed —
/// the project is on the free plan and Blaze is deferred until just before
/// publishing — so the four reward claims and the shop purchase fell
/// through to nothing: `_call` returned null, the claim returned false,
/// and the UI showed "Already claimed" for every failure. The claim/shop
/// methods below now fall back to ONE direct Firestore transaction each,
/// mirroring the server logic (same catalogs, same eligibility checks,
/// same field names), and firestore.rules bounds the client write the same
/// way the server would: coins/gems move only together with the claim or
/// purchase that earns/spends them, and only by the catalog amount (see
/// the KIVOO_DIRECT_FALLBACK block in firestore.rules). The callable stays
/// the first path for the day Blaze lands.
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
  //
  // Each claim tries its callable ONCE (6 s cap) and, when the functions
  // are unreachable (not deployed), runs ONE direct Firestore transaction
  // mirroring the server logic in functions/index.js (same catalogs, same
  // eligibility checks, same field names). The `*Result` variants return
  // the raw map (`{ok, reason, coins, gems}`) so the UI can tell
  // already-claimed apart from not-ready apart from a failed call.

  static Future<Map<String, dynamic>?> claimTaskResult(String taskId) async {
    final res = await _callQuick('claimTask', <String, dynamic>{
      'taskId': taskId,
    });
    if (res != null) {
      _path('claimTask', 'function');
      return res;
    }
    try {
      final direct = await _claimTaskDirect(taskId);
      _path('claimTask', direct == null ? 'direct-failed' : 'direct');
      return direct;
    } catch (e) {
      // KIVOO_CLAIM_DEBUG: log the real failure (permission-denied vs
      // unavailable) — the banner only says "failed", logcat needs the code.
      debugPrint('KIVOO_ECONOMY claimTask direct failed: $e');
      _path('claimTask', 'direct-failed');
      return null;
    }
  }

  static Future<bool> claimTask(String taskId) async {
    final res = await claimTaskResult(taskId);
    return res != null && res['ok'] == true;
  }

  static Future<Map<String, dynamic>?> claimChestResult(
    int threshold,
  ) async {
    final res = await _callQuick('claimChest', <String, dynamic>{
      'threshold': threshold,
    });
    if (res != null) {
      _path('claimChest', 'function');
      return res;
    }
    try {
      final direct = await _claimChestDirect(threshold);
      _path('claimChest', direct == null ? 'direct-failed' : 'direct');
      return direct;
    } catch (e) {
      debugPrint('KIVOO_ECONOMY claimChest direct failed: $e');
      _path('claimChest', 'direct-failed');
      return null;
    }
  }

  static Future<bool> claimChest(int threshold) async {
    final res = await claimChestResult(threshold);
    return res != null && res['ok'] == true;
  }

  static Future<Map<String, dynamic>?> claimDailyLoginResult() async {
    final res = await _callQuick('claimDailyLogin');
    if (res != null) {
      _path('claimDailyLogin', 'function');
      return res;
    }
    try {
      final direct = await _claimDailyLoginDirect();
      _path('claimDailyLogin', direct == null ? 'direct-failed' : 'direct');
      return direct;
    } catch (e) {
      debugPrint('KIVOO_ECONOMY claimDailyLogin direct failed: $e');
      _path('claimDailyLogin', 'direct-failed');
      return null;
    }
  }

  static Future<bool> claimDailyLogin() async {
    final res = await claimDailyLoginResult();
    return res != null && res['ok'] == true;
  }

  static Future<Map<String, dynamic>?> claimSeasonLevelResult(
    int level,
  ) async {
    final res = await _callQuick('claimSeasonLevel', <String, dynamic>{
      'level': level,
    });
    if (res != null) {
      _path('claimSeasonLevel', 'function');
      return res;
    }
    try {
      final direct = await _claimSeasonLevelDirect(level);
      _path('claimSeasonLevel', direct == null ? 'direct-failed' : 'direct');
      return direct;
    } catch (e) {
      debugPrint('KIVOO_ECONOMY claimSeasonLevel direct failed: $e');
      _path('claimSeasonLevel', 'direct-failed');
      return null;
    }
  }

  static Future<bool> claimSeasonLevel(int level) async {
    final res = await claimSeasonLevelResult(level);
    return res != null && res['ok'] == true;
  }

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
  // Firestore write with the same field names. The four reward claims and
  // the shop purchase joined the fallback on 2026-12-05 (bugs 3/4/9): the
  // functions are not deployed, so without a direct path every claim and
  // purchase failed silently. firestore.rules bounds each field the client
  // may write — coins/gems move only together with the claim or purchase
  // that earns/spends them, and only by the catalog amount — so a direct
  // claim cannot mint coins on its own. [lastPath] says which path ran
  // last for a method ('function', 'direct', 'direct-failed') so a later
  // test can see when the function takes over.
  static final Map<String, String> lastPath = <String, String>{};

  static void _path(String fn, String path) {
    lastPath[fn] = path;
    debugPrint('KIVOO_ECONOMY $fn path=$path');
  }

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// The daily counters and claim lists live in their own document, not on
  /// users/{uid}: the rules have to check them on every write, and on the
  /// users document that check plus the coins check does not fit in
  /// Firestore's 1,000-expression budget (see firestore.rules).
  static DocumentReference<Map<String, dynamic>> _dailyRef(String uid) =>
      _db.collection('users').doc(uid).collection('daily').doc('current');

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

  /// GUEST-CRASH FIX (2026-12-06): stringifies a Firestore list, skipping
  /// null elements. A bare `e.toString()` on a dynamic null throws
  /// "Cannot read properties of null (reading 'toString')" in dart2js
  /// (dynamic dispatch compiles to a direct JS property read on null),
  /// which crashed guest sign-in — stack wkr0Om2WvuOR1ITPMPxY, first
  /// frame `_buyShopItemDirect` reading `shop['owned']`. Every stored
  /// list read through this helper, never a bare `.map((e) => e.toString())`.
  static List<String> stringListOf(dynamic raw) =>
      raw is List
          ? raw.where((e) => e != null).map((e) => e.toString()).toList()
          : <String>[];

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
    'backgammon',
    'chess',
    'domino',
    'jackaroo',
    'ludo',
    'pool',
    'racing',
    'tarneeb',
    'uno',
    'tilematch',
  };

  /// The `daily` map to merge for one activity event. Same day: only the
  /// counters. New day: a fresh map with the claim lists reset.
  static Map<String, dynamic> _dailyPatch(
    Map<String, dynamic>? daily,
    String kind,
    String today,
  ) {
    final oldMap = daily ?? <String, dynamic>{};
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
      // A new day starts with no game results claimed: the credit path reads
      // these to decide what it may pay, and yesterday's ids would both block
      // today's games and outlive the rules' 40-a-day cap.
      next['claimed_plays'] = <String>[];
      next['claimed_wins'] = <String>[];
      next['login_claimed'] = false;
    }
    return next;
  }

  static Future<void> _recordActivityDirect(String kind) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || !_activitySpec.containsKey(kind)) return;
    final ref = _db.collection('users').doc(uid);
    final dailyRef = _dailyRef(uid);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return;
      final dailySnap = await tx.get(dailyRef);
      final doc = snap.data();
      tx.set(
        dailyRef,
        _dailyPatch(dailySnap.data(), kind, _utcDay()),
        SetOptions(merge: true),
      );
      final xpGain = _activitySpec[kind]![1];
      if (xpGain > 0) {
        final season = doc?['season'];
        final xp = season is Map ? _n(season['xp']) : 0;
        tx.set(
          ref,
          <String, dynamic>{
            'season': <String, dynamic>{'xp': xp + xpGain},
          },
          SetOptions(merge: true),
        );
      }
    });
  }

  // -- direct claim / shop catalogs (mirror functions/index.js) ---------
  // Amounts are looked up here, never taken from a caller — exactly like
  // the server catalogs. The rules enforce the same amounts (see
  // firestore.rules KIVOO_DIRECT_FALLBACK), so a tampered client cannot
  // claim more than the catalog pays.
  static const Map<String, int> _taskCoins = <String, int>{
    'play_1': 30,
    'play_3': 60,
    'win_1': 50,
    'react_3': 20,
    'invite_1': 40,
  };
  static const Map<String, int> _taskGems = <String, int>{
    'play_1': 0,
    'play_3': 1,
    'win_1': 1,
    'react_3': 0,
    'invite_1': 1,
  };
  static const Map<String, String> _taskCounter = <String, String>{
    'play_1': 'play',
    'play_3': 'play',
    'win_1': 'win',
    'react_3': 'react',
    'invite_1': 'invite',
  };
  static const Map<String, int> _taskTarget = <String, int>{
    'play_1': 1,
    'play_3': 3,
    'win_1': 1,
    'react_3': 3,
    'invite_1': 1,
  };
  static const Map<int, int> _chestCoins = <int, int>{
    10: 20,
    40: 40,
    70: 70,
    100: 120,
  };
  static const int _dailyLoginCoins = 25;

  // What one finished game pays. The rules carry the same three numbers in
  // coinsDeltaOk/gemsDeltaOk, so a change here must be mirrored there or the
  // write is denied.
  static const int _playCoins = 25;
  static const int _winCoins = 75;
  static const int _winGems = 1;

  /// A day credits at most this many finished games, which is the bound that
  /// keeps the reward path from being a coin faucet.
  static const int _maxResultsPerDay = 40;
  static const int _seasonLevels = 30;
  static const int _seasonXpPerLevel = 100;
  static const int _freeLevelCoins = 50;
  static const Map<String, int> _shopPrices = <String, int>{
    'frame_bronze': 100,
    'frame_silver': 250,
    'frame_gold': 500,
    'frame_neon': 800,
    'frame_rose': 650,
    'frame_obsidian': 900,
    'chat_violet': 150,
    'chat_green': 150,
    'emote_fire': 80,
    'emote_crown': 120,
  };
  static const Map<String, String> _shopKinds = <String, String>{
    'frame_bronze': 'frame',
    'frame_silver': 'frame',
    'frame_gold': 'frame',
    'frame_neon': 'frame',
    'frame_rose': 'frame',
    'frame_obsidian': 'frame',
    'chat_violet': 'chat_color',
    'chat_green': 'chat_color',
    'emote_fire': 'emote',
    'emote_crown': 'emote',
  };

  /// The stored daily map for today, or a fresh one when the day rolled
  /// over — mirrors `dailyForToday` in functions/index.js. The claim
  /// lists are copied (never shared) so the transaction can append.
  static Map<String, dynamic> _dailyForToday(
    Map<String, dynamic>? daily,
    String today,
  ) {
    final old = daily ?? <String, dynamic>{};
    if (old['date'] == today) {
      final claimedTasks = old['claimed_tasks'];
      final claimedChests = old['claimed_chests'];
      return <String, dynamic>{
        'date': today,
        'play': _n(old['play']),
        'win': _n(old['win']),
        'react': _n(old['react']),
        'invite': _n(old['invite']),
        'activity': _n(old['activity']),
        'claimed_tasks': stringListOf(claimedTasks),
        'claimed_chests': claimedChests is List
            ? claimedChests.map((e) => _n(e)).toList()
            : <int>[],
        'claimed_plays': stringListOf(old['claimed_plays']),
        'claimed_wins': stringListOf(old['claimed_wins']),
        'login_claimed': old['login_claimed'] == true,
      };
    }
    return <String, dynamic>{
      'date': today,
      'play': 0,
      'win': 0,
      'react': 0,
      'invite': 0,
      'activity': 0,
      'claimed_tasks': <String>[],
      'claimed_chests': <int>[],
      'claimed_plays': <String>[],
      'claimed_wins': <String>[],
      'login_claimed': false,
    };
  }

  /// Direct claim of one daily task. Returns the server-shaped result:
  /// `{ok: true, coins, gems}` or `{ok: false, reason}` with reason
  /// `already-claimed` / `target-not-reached` / `failed`.
  static Future<Map<String, dynamic>?> _claimTaskDirect(
    String taskId,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || !_taskCoins.containsKey(taskId)) return null;
    final ref = _db.collection('users').doc(uid);
    final dailyRef = _dailyRef(uid);
    return _db.runTransaction<Map<String, dynamic>>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return <String, dynamic>{'ok': false, 'reason': 'failed'};
      final dailySnap = await tx.get(dailyRef);
      final daily = _dailyForToday(dailySnap.data(), _utcDay());
      final claimed = (daily['claimed_tasks'] as List).cast<String>();
      if (claimed.contains(taskId)) {
        return <String, dynamic>{'ok': false, 'reason': 'already-claimed'};
      }
      if (_n(daily[_taskCounter[taskId]!]) < _taskTarget[taskId]!) {
        return <String, dynamic>{'ok': false, 'reason': 'target-not-reached'};
      }
      final coins = _taskCoins[taskId]!;
      final gems = _taskGems[taskId]!;
      claimed.add(taskId);
      daily['claimed_tasks'] = claimed;
      final patch = <String, dynamic>{
        'coins': FieldValue.increment(coins),
      };
      if (gems > 0) patch['gems'] = FieldValue.increment(gems);
      tx.set(ref, patch, SetOptions(merge: true));
      tx.set(dailyRef, daily, SetOptions(merge: true));
      return <String, dynamic>{'ok': true, 'coins': coins, 'gems': gems};
    });
  }

  /// Direct claim of one activity chest. Same result shape as
  /// [_claimTaskDirect].
  static Future<Map<String, dynamic>?> _claimChestDirect(
    int threshold,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || !_chestCoins.containsKey(threshold)) return null;
    final ref = _db.collection('users').doc(uid);
    final dailyRef = _dailyRef(uid);
    return _db.runTransaction<Map<String, dynamic>>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return <String, dynamic>{'ok': false, 'reason': 'failed'};
      final dailySnap = await tx.get(dailyRef);
      final daily = _dailyForToday(dailySnap.data(), _utcDay());
      final claimed = (daily['claimed_chests'] as List).cast<int>();
      if (claimed.contains(threshold)) {
        return <String, dynamic>{'ok': false, 'reason': 'already-claimed'};
      }
      if (_n(daily['activity']) < threshold) {
        return <String, dynamic>{'ok': false, 'reason': 'target-not-reached'};
      }
      final coins = _chestCoins[threshold]!;
      claimed.add(threshold);
      daily['claimed_chests'] = claimed;
      tx.set(ref, <String, dynamic>{
        'coins': FieldValue.increment(coins),
      }, SetOptions(merge: true));
      tx.set(dailyRef, daily, SetOptions(merge: true));
      return <String, dynamic>{'ok': true, 'coins': coins};
    });
  }

  /// Direct claim of the once-a-day login reward (+25 coins).
  static Future<Map<String, dynamic>?> _claimDailyLoginDirect() async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return null;
    final ref = _db.collection('users').doc(uid);
    final dailyRef = _dailyRef(uid);
    return _db.runTransaction<Map<String, dynamic>>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return <String, dynamic>{'ok': false, 'reason': 'failed'};
      final dailySnap = await tx.get(dailyRef);
      final daily = _dailyForToday(dailySnap.data(), _utcDay());
      if (daily['login_claimed'] == true) {
        return <String, dynamic>{'ok': false, 'reason': 'already-claimed'};
      }
      daily['login_claimed'] = true;
      tx.set(ref, <String, dynamic>{
        'coins': FieldValue.increment(_dailyLoginCoins),
      }, SetOptions(merge: true));
      tx.set(dailyRef, daily, SetOptions(merge: true));
      return <String, dynamic>{'ok': true, 'coins': _dailyLoginCoins};
    });
  }

  /// Direct claim of one free season-pass level. Level N needs (N-1)*100
  /// XP, same as the server.
  static Future<Map<String, dynamic>?> _claimSeasonLevelDirect(
    int level,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || level < 1 || level > _seasonLevels) return null;
    final ref = _db.collection('users').doc(uid);
    return _db.runTransaction<Map<String, dynamic>>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return <String, dynamic>{'ok': false, 'reason': 'failed'};
      final doc = snap.data() ?? <String, dynamic>{};
      final rawSeason = doc['season'];
      final season = rawSeason is Map
          ? rawSeason.cast<String, dynamic>()
          : <String, dynamic>{};
      final xp = _n(season['xp']);
      if (xp < (level - 1) * _seasonXpPerLevel) {
        return <String, dynamic>{'ok': false, 'reason': 'target-not-reached'};
      }
      final claimedRaw = season['claimed_free'];
      final claimed = claimedRaw is List
          ? claimedRaw.map((e) => _n(e)).toList()
          : <int>[];
      if (claimed.contains(level)) {
        return <String, dynamic>{'ok': false, 'reason': 'already-claimed'};
      }
      claimed.add(level);
      tx.set(ref, <String, dynamic>{
        'coins': FieldValue.increment(_freeLevelCoins),
        'season': <String, dynamic>{'xp': xp, 'claimed_free': claimed},
      }, SetOptions(merge: true));
      return <String, dynamic>{'ok': true, 'coins': _freeLevelCoins};
    });
  }

  /// Direct shop purchase. Mirrors `buyShopItem` in functions/index.js:
  /// the price comes from the catalog, never the caller; the balance and
  /// ownership are re-read inside the transaction, so a double tap cannot
  /// spend twice. Returns `{ok: true, price}` or `{ok: false, reason}`
  /// with reason `already-owned` / `insufficient` / `failed`.
  static Future<Map<String, dynamic>?> _buyShopItemDirect(
    String itemId,
  ) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty || !_shopPrices.containsKey(itemId)) return null;
    final ref = _db.collection('users').doc(uid);
    return _db.runTransaction<Map<String, dynamic>>((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) return <String, dynamic>{'ok': false, 'reason': 'failed'};
      final doc = snap.data() ?? <String, dynamic>{};
      final coins = _n(doc['coins']);
      final rawShop = doc['shop'];
      final shop = rawShop is Map
          ? rawShop.cast<String, dynamic>()
          : <String, dynamic>{};
      final ownedRaw = shop['owned'];
      final owned = stringListOf(ownedRaw);
      if (owned.contains(itemId)) {
        return <String, dynamic>{'ok': false, 'reason': 'already-owned'};
      }
      final price = _shopPrices[itemId]!;
      if (coins < price) {
        return <String, dynamic>{
          'ok': false,
          'reason': 'insufficient',
          'price': price,
          'balance': coins,
        };
      }
      owned.add(itemId);
      final nextShop = <String, dynamic>{'owned': owned};
      if (_shopKinds[itemId] == 'frame') nextShop['frame'] = itemId;
      tx.set(ref, <String, dynamic>{
        'coins': FieldValue.increment(-price),
        'shop': nextShop,
      }, SetOptions(merge: true));
      return <String, dynamic>{'ok': true, 'price': price};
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
        final ids = stringListOf(raw);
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
      // The reward rides on the direct path only: when the server function
      // runs it credits on its own, and crediting here as well would pay
      // every game twice the day functions are deployed.
      if (done) {
        await creditGameResultReward(game: game, gameId: gameId, won: won);
      }
      return done;
    } catch (_) {
      _path('recordGameResult', 'direct-failed');
      return false;
    }
  }

  /// Credits what a finished game pays: 25 coins for playing, +75 and 1 gem
  /// for winning, once per game id, at most 40 games a day.
  ///
  /// This is the production path while Cloud Functions are not deployed. The
  /// rules allow the coin and gem move only when the same transaction adds
  /// exactly one new id to `claimed_plays` (and to `claimed_wins` for a win)
  /// in users/{uid}/daily/current, so the client cannot mint more than the
  /// fixed reward and cannot take it twice. Returns the coins credited, 0
  /// when nothing was credited.
  static Future<int> creditGameResultReward({
    required String game,
    String gameId = '',
    required bool won,
  }) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return 0;
    final id = gameId.isNotEmpty
        ? gameId
        : '$game-${DateTime.now().millisecondsSinceEpoch}';
    final ref = _db.collection('users').doc(uid);
    final dailyRef = _dailyRef(uid);
    try {
      final credited = await _db.runTransaction<int>((tx) async {
        final snap = await tx.get(ref);
        if (!snap.exists) return 0;
        final dailySnap = await tx.get(dailyRef);
        final daily = _dailyForToday(dailySnap.data(), _utcDay());
        final plays = (daily['claimed_plays'] as List).cast<String>();
        final wins = (daily['claimed_wins'] as List).cast<String>();
        if (plays.contains(id)) return 0;
        if (plays.length >= _maxResultsPerDay) return 0;
        plays.add(id);
        daily['claimed_plays'] = plays;
        var coins = _playCoins;
        var gems = 0;
        if (won) {
          wins.add(id);
          daily['claimed_wins'] = wins;
          coins += _winCoins;
          gems = _winGems;
        }
        final patch = <String, dynamic>{
          'coins': FieldValue.increment(coins),
        };
        if (gems > 0) patch['gems'] = FieldValue.increment(gems);
        tx.set(ref, patch, SetOptions(merge: true));
        tx.set(dailyRef, daily, SetOptions(merge: true));
        return coins;
      });
      _path('creditGameResultReward', credited > 0 ? 'direct' : 'direct-skipped');
      return credited;
    } catch (_) {
      _path('creditGameResultReward', 'direct-failed');
      return 0;
    }
  }

  /// Saves a faster cleared Tile Match round (best time only).
  static Future<bool> recordTileMatchTime(int seconds) => _callOk(
    'recordTileMatchTime',
    <String, dynamic>{'seconds': seconds},
  );

  // -- shop / gifts --------------------------------------------------------

  /// Buys one shop item at the server catalog price. Returns the raw
  /// result (`{ok: true, price}` or `{ok: false, reason}` with reason
  /// `already-owned` / `insufficient` / `failed`), or null when the call
  /// itself failed. BUG 9 FIX (2026-12-05): when the callable is
  /// unreachable (functions not deployed) the purchase runs as ONE direct
  /// Firestore transaction mirroring the server — the old code returned
  /// false silently, so the button spun and nothing happened.
  static Future<Map<String, dynamic>?> buyShopItemResult(
    String itemId,
  ) async {
    final res = await _callQuick('buyShopItem', <String, dynamic>{
      'itemId': itemId,
    });
    if (res != null) {
      _path('buyShopItem', 'function');
      return res;
    }
    try {
      final direct = await _buyShopItemDirect(itemId);
      _path('buyShopItem', direct == null ? 'direct-failed' : 'direct');
      return direct;
    } catch (_) {
      _path('buyShopItem', 'direct-failed');
      return null;
    }
  }

  /// Buys one shop item at the server catalog price.
  static Future<bool> buyShopItem(String itemId) async {
    final res = await buyShopItemResult(itemId);
    return res != null && res['ok'] == true;
  }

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
        'away': playing['away'] == true,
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
