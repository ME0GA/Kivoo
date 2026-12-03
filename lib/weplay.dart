import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// WePlay-style extras: presence ("friends playing now"), daily tasks with
/// chests, and the season pass.
///
/// Everything lives on the player's own profile doc (users/{uid}), so the
/// existing rules already cover it: a player writes their own doc and any
/// signed-in user can read profiles.
///   coins / gems                     - soft currency, earned only in app
///   daily  {date, play, win, react, invite, claimed_tasks[], claimed_chests[]}
///   season {xp, claimed_free[]}
///   playing {game, room_code, name, at} - cleared when the player leaves
class Presence {
  Presence._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// How long a "playing now" marker stays believable without an update.
  static const int staleMinutes = 20;

  /// Marks the signed-in player as sitting in a room, so friends see them in
  /// "friends playing now" and can jump straight in.
  static Future<void> setPlaying({
    required String uid,
    required String game,
    required String roomCode,
    String name = '',
  }) async {
    if (uid.isEmpty || roomCode.isEmpty) return;
    try {
      await _db.collection('users').doc(uid).set(<String, dynamic>{
        'playing': <String, dynamic>{
          'game': game,
          'room_code': roomCode,
          'name': name,
          'at': FieldValue.serverTimestamp(),
        },
      }, SetOptions(merge: true));
    } catch (_) {
      // Presence is decoration: never break a room over it.
    }
  }

  /// Removes the marker when the player leaves the room.
  static Future<void> clear(String uid) async {
    if (uid.isEmpty) return;
    try {
      await _db.collection('users').doc(uid).set(<String, dynamic>{
        'playing': FieldValue.delete(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Friends who are in a room right now, newest first.
  static Stream<List<Map<String, dynamic>>> friendsPlaying(
    List<String> friendUids,
  ) {
    final ids = friendUids
        .where((uid) => uid.isNotEmpty)
        .toSet()
        .take(30)
        .toList();
    if (ids.isEmpty) return Stream<List<Map<String, dynamic>>>.value(const []);
    return _db
        .collection('users')
        .where(FieldPath.documentId, whereIn: ids)
        .snapshots()
        .map((snapshot) {
          final now = DateTime.now();
          final rows = <Map<String, dynamic>>[];
          for (final doc in snapshot.docs) {
            final data = doc.data();
            final playing = data['playing'];
            if (playing is! Map) continue;
            final code = (playing['room_code'] ?? '').toString();
            if (code.isEmpty) continue;
            final at = playing['at'];
            final when = at is Timestamp ? at.toDate() : null;
            if (when != null && now.difference(when).inMinutes > staleMinutes) {
              continue;
            }
            final marked = (playing['name'] ?? '').toString().trim();
            final name = marked.isNotEmpty
                ? marked
                : (data['username'] ?? data['player_id'] ?? '')
                      .toString()
                      .trim();
            rows.add(<String, dynamic>{
              'uid': doc.id,
              'name': name.isEmpty ? 'Player' : name,
              'game': (playing['game'] ?? '').toString(),
              'room_code': code,
              'at': when,
            });
          }
          rows.sort((a, b) {
            final atA = a['at'] as DateTime?;
            final atB = b['at'] as DateTime?;
            if (atA == null || atB == null) return 0;
            return atB.compareTo(atA);
          });
          return rows;
        });
  }
}

/// Daily tasks, chests and the season pass, all on the player's own doc.
class WePlayService {
  WePlayService._();

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  /// Activity points per finished game, win, reaction and invite. The chest
  /// bar fills from these; the thresholds below are the WePlay ones.
  static const int playPoints = 10;
  static const int winPoints = 15;
  static const int reactPoints = 2;
  static const int invitePoints = 5;

  static const List<int> chestThresholds = <int>[10, 40, 70, 100];
  static const List<int> chestCoins = <int>[20, 40, 70, 120];

  static const int xpPerGame = 40;
  static const int xpPerWin = 30;
  static const int seasonLevels = 30;
  static const int freeLevelCoins = 50;
  /// The once-a-day login reward. Coins only ever come from playing, never
  /// from real money.
  static const int dailyLoginCoins = 25;

  static String todayKey() {
    final now = DateTime.now();
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  static Map<String, dynamic> _emptyDaily(String date) => <String, dynamic>{
    'date': date,
    'play': 0,
    'win': 0,
    'react': 0,
    'invite': 0,
    'claimed_tasks': <String>[],
    'claimed_chests': <int>[],
    'login_claimed': false,
  };

  /// Current coins, gems, daily counters and season progress.
  static Future<Map<String, dynamic>> load(String uid) async {
    if (uid.isEmpty) {
      return <String, dynamic>{
        'coins': 0,
        'gems': 0,
        'daily': _emptyDaily(todayKey()),
        'season': <String, dynamic>{'xp': 0, 'claimed_free': <int>[]},
      };
    }
    final doc = await _db.collection('users').doc(uid).get();
    final data = doc.data() ?? <String, dynamic>{};
    int asInt(dynamic value) => value is num ? value.toInt() : 0;
    final daily = data['daily'];
    final season = data['season'];
    final today = todayKey();
    final dailyMap = daily is Map
        ? Map<String, dynamic>.from(daily)
        : <String, dynamic>{};
    // A new day starts every counter from zero.
    final fresh = (dailyMap['date'] ?? '').toString() != today;
    final seasonMap = season is Map
        ? Map<String, dynamic>.from(season)
        : <String, dynamic>{};
    return <String, dynamic>{
      'coins': asInt(data['coins']),
      'gems': asInt(data['gems']),
      'daily': fresh ? _emptyDaily(today) : dailyMap,
      'season': seasonMap.isEmpty
          ? <String, dynamic>{'xp': 0, 'claimed_free': <int>[]}
          : seasonMap,
    };
  }

  /// Counts one action: kind is play, win, react or invite. Also feeds season
  /// xp, so the pass moves with normal play and needs no extra step.
  /// Adds counters to a caller's existing transaction, so a game result and
  /// its rewards commit once together. All reads must happen before this call.
  static void recordInTransaction(
    Transaction tx,
    DocumentReference<Map<String, dynamic>> ref,
    Map<String, dynamic> data,
    String kind,
  ) {
    final points = switch (kind) {
      'win' => playPoints + winPoints,
      'react' => reactPoints,
      'invite' => invitePoints,
      _ => playPoints,
    };
    final xp = switch (kind) {
      'win' => xpPerGame + xpPerWin,
      'play' => xpPerGame,
      _ => 0,
    };
    final daily = data['daily'];
    final dailyMap = daily is Map
        ? Map<String, dynamic>.from(daily)
        : <String, dynamic>{};
    final today = todayKey();
    final base = (dailyMap['date'] ?? '').toString() == today
        ? dailyMap
        : _emptyDaily(today);
    int asInt(dynamic value) => value is num ? value.toInt() : 0;
    final counter = switch (kind) {
      'win' => 'win',
      'react' => 'react',
      'invite' => 'invite',
      _ => 'play',
    };
    base[counter] = asInt(base[counter]) + 1;
    if (kind == 'win') base['play'] = asInt(base['play']) + 1;
    base['activity'] = (asInt(base['activity']) + points).clamp(0, 100);
    tx.set(ref, <String, dynamic>{
      'daily': base,
      if (xp > 0) 'season': <String, dynamic>{'xp': FieldValue.increment(xp)},
    }, SetOptions(merge: true));
  }

  static Future<void> record(String kind) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    try {
      final ref = _db.collection('users').doc(uid);
      await _db.runTransaction((tx) async {
        final data = (await tx.get(ref)).data() ?? <String, dynamic>{};
        recordInTransaction(tx, ref, data, kind);
      });
    } catch (_) {
      // Rewards must never interrupt the game or message that reported them.
    }
  }

  /// KIVOO_SECFIX (S1): the reward is looked up from the task definition
  /// ([kDailyTasks]) inside this method — it is NEVER taken from a caller
  /// parameter. The old signature took (coins, gems) from whoever called
  /// it, so any caller could claim any amount. An unknown task id claims
  /// nothing. The transaction + claimed_tasks idempotency is unchanged.
  static Future<bool> claimTask(String uid, String taskId) async {
    if (uid.isEmpty) return false;
    DailyTask? task;
    for (final t in kDailyTasks) {
      if (t.id == taskId) task = t;
    }
    if (task == null) return false;
    final coins = task.coins;
    final gems = task.gems;
    if (coins < 0 || gems < 0) return false;
    try {
      final ref = _db.collection('users').doc(uid);
      return await _db.runTransaction<bool>((tx) async {
        final doc = await tx.get(ref);
        final data = doc.data() ?? <String, dynamic>{};
        final daily = data['daily'];
        final dailyMap = daily is Map
            ? Map<String, dynamic>.from(daily)
            : <String, dynamic>{};
        final claimed = (dailyMap['claimed_tasks'] as List? ?? const [])
            .map((e) => e.toString())
            .toSet();
        if (claimed.contains(taskId)) return false;
        tx.set(ref, <String, dynamic>{
          'coins': FieldValue.increment(coins),
          if (gems > 0) 'gems': FieldValue.increment(gems),
          'daily': <String, dynamic>{
            'claimed_tasks': FieldValue.arrayUnion(<String>[taskId]),
          },
        }, SetOptions(merge: true));
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// KIVOO_SECFIX (S1): the chest reward is looked up from the chest
  /// definition ([chestThresholds]/[chestCoins]) inside this method — it is
  /// NEVER taken from a caller parameter. An unknown threshold claims
  /// nothing. The transaction + claimed_chests idempotency is unchanged.
  static Future<bool> claimChest(String uid, int threshold) async {
    if (uid.isEmpty) return false;
    final index = chestThresholds.indexOf(threshold);
    if (index < 0 || index >= chestCoins.length) return false;
    final coins = chestCoins[index];
    if (coins < 0) return false;
    try {
      final ref = _db.collection('users').doc(uid);
      return await _db.runTransaction<bool>((tx) async {
        final doc = await tx.get(ref);
        final data = doc.data() ?? <String, dynamic>{};
        final daily = data['daily'];
        final dailyMap = daily is Map
            ? Map<String, dynamic>.from(daily)
            : <String, dynamic>{};
        final claimed = (dailyMap['claimed_chests'] as List? ?? const [])
            .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
            .toSet();
        if (claimed.contains(threshold)) return false;
        tx.set(ref, <String, dynamic>{
          'coins': FieldValue.increment(coins),
          'daily': <String, dynamic>{
            'claimed_chests': FieldValue.arrayUnion(<int>[threshold]),
          },
        }, SetOptions(merge: true));
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  /// The once-a-day login reward: +[dailyLoginCoins] coins, claimable once
  /// per calendar day. Returns false when today's reward was already taken.
  static Future<bool> claimDailyLogin(String uid) async {
    if (uid.isEmpty) return false;
    try {
      final ref = _db.collection('users').doc(uid);
      return await _db.runTransaction<bool>((tx) async {
        final doc = await tx.get(ref);
        final data = doc.data() ?? <String, dynamic>{};
        final daily = data['daily'];
        final dailyMap = daily is Map
            ? Map<String, dynamic>.from(daily)
            : <String, dynamic>{};
        final today = todayKey();
        final fresh = (dailyMap['date'] ?? '').toString() != today;
        if (!fresh && dailyMap['login_claimed'] == true) return false;
        tx.set(ref, <String, dynamic>{
          'coins': FieldValue.increment(dailyLoginCoins),
          'daily': <String, dynamic>{
            if (fresh) ..._emptyDaily(today),
            'login_claimed': true,
          },
        }, SetOptions(merge: true));
        return true;
      });
    } catch (_) {
      return false;
    }
  }

  static Future<bool> claimSeasonLevel(String uid, int level) async {
    if (uid.isEmpty) return false;
    // L6: the UI disables locked levels, but the service itself never
    // checked progress — any level could be claimed at 0 XP. Enforce it
    // here, in the transaction: reaching level N needs (N-1)*100 XP, from
    // the same level formula the UI uses (level = xp ~/ 100 + 1). Level 1
    // is the starting level, so it is claimable at 0 XP by design.
    if (level < 1 || level > seasonLevels) return false;
    final requiredXp = (level - 1) * 100;
    try {
      final ref = _db.collection('users').doc(uid);
      return await _db.runTransaction<bool>((tx) async {
        final doc = await tx.get(ref);
        final data = doc.data() ?? <String, dynamic>{};
        final season = data['season'];
        final seasonMap = season is Map
            ? Map<String, dynamic>.from(season)
            : <String, dynamic>{};
        final xp = seasonMap['xp'] is num
            ? (seasonMap['xp'] as num).toInt()
            : 0;
        if (xp < requiredXp) return false;
        final claimed = (seasonMap['claimed_free'] as List? ?? const [])
            .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
            .toSet();
        if (claimed.contains(level)) return false;
        tx.set(ref, <String, dynamic>{
          'coins': FieldValue.increment(freeLevelCoins),
          'season': <String, dynamic>{
            'claimed_free': FieldValue.arrayUnion(<int>[level]),
          },
        }, SetOptions(merge: true));
        return true;
      });
    } catch (_) {
      return false;
    }
  }
}

/// One daily task row definition.
class DailyTask {
  final String id;
  final String ar;
  final String en;
  final String counter;
  final int target;
  final int coins;
  final int gems;

  const DailyTask({
    required this.id,
    required this.ar,
    required this.en,
    required this.counter,
    required this.target,
    required this.coins,
    this.gems = 0,
  });
}

const List<DailyTask> kDailyTasks = <DailyTask>[
  DailyTask(
    id: 'play_1',
    ar: 'العب ماتش واحد',
    en: 'Play one match',
    counter: 'play',
    target: 1,
    coins: 30,
  ),
  DailyTask(
    id: 'play_3',
    ar: 'العب 3 ماتشات',
    en: 'Play 3 matches',
    counter: 'play',
    target: 3,
    coins: 60,
    gems: 1,
  ),
  DailyTask(
    id: 'win_1',
    ar: 'اكسب ماتش',
    en: 'Win a match',
    counter: 'win',
    target: 1,
    coins: 50,
    gems: 1,
  ),
  DailyTask(
    id: 'react_3',
    ar: 'ابعت 3 رياكشنز',
    en: 'Send 3 reactions',
    counter: 'react',
    target: 3,
    coins: 20,
  ),
  DailyTask(
    id: 'invite_1',
    ar: 'اعزم صاحب على غرفة',
    en: 'Invite a friend to a room',
    counter: 'invite',
    target: 1,
    coins: 40,
    gems: 1,
  ),
];

/// The WePlay hub: daily tasks with chests, and the season pass.
class WePlayHubScreen extends StatefulWidget {
  final bool isArabic;
  final bool isDarkMode;

  const WePlayHubScreen({
    super.key,
    this.isArabic = true,
    this.isDarkMode = true,
  });

  @override
  State<WePlayHubScreen> createState() => _WePlayHubScreenState();
}

class _WePlayHubScreenState extends State<WePlayHubScreen> {
  String get _uid => FirebaseAuth.instance.currentUser?.uid ?? '';

  @override
  Widget build(BuildContext context) {
    final isArabic = widget.isArabic;
    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            title: Text(isArabic ? 'مكافآت' : 'Rewards'),
            bottom: TabBar(
              tabs: <Widget>[
                Tab(text: isArabic ? 'مهام اليوم' : 'Daily tasks'),
                Tab(text: isArabic ? 'بطاقة الموسم' : 'Season pass'),
              ],
            ),
          ),
          body: TabBarView(
            children: <Widget>[
              DailyTasksView(uid: _uid, isArabic: isArabic),
              SeasonPassView(uid: _uid, isArabic: isArabic),
            ],
          ),
        ),
      ),
    );
  }
}

/// Daily tasks, the activity bar and the four chests.
class DailyTasksView extends StatefulWidget {
  final String uid;
  final bool isArabic;

  const DailyTasksView({super.key, required this.uid, this.isArabic = true});

  @override
  State<DailyTasksView> createState() => _DailyTasksViewState();
}

class _DailyTasksViewState extends State<DailyTasksView> {
  Map<String, dynamic> _state = <String, dynamic>{};
  bool _loading = true;
  final Set<String> _justClaimed = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await WePlayService.load(widget.uid);
    if (!mounted) return;
    setState(() {
      _state = state;
      _loading = false;
    });
  }

  Map<String, dynamic> get _daily =>
      (_state['daily'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};

  int _int(dynamic value) => value is num ? value.toInt() : 0;

  Future<void> _claimTask(DailyTask task) async {
    // KIVOO_SECFIX (S1): the amount is no longer passed in — claimTask
    // looks it up from the task definition itself.
    final ok = await WePlayService.claimTask(widget.uid, task.id);
    if (!mounted) return;
    if (ok) {
      setState(() => _justClaimed.add(task.id));
      await _load();
    } else {
      _toast(widget.isArabic ? 'اتاخدت خلاص' : 'Already claimed');
    }
  }

  Future<void> _claimDailyLogin() async {
    final ok = await WePlayService.claimDailyLogin(widget.uid);
    if (!mounted) return;
    if (ok) {
      await _load();
    } else {
      _toast(
        widget.isArabic ? 'استلمت مكافأة اليوم' : 'Daily reward already claimed',
      );
    }
  }

  Future<void> _claimChest(int index) async {
    final threshold = WePlayService.chestThresholds[index];
    // KIVOO_SECFIX (S1): the amount is no longer passed in — claimChest
    // looks it up from the chest definition itself.
    final ok = await WePlayService.claimChest(widget.uid, threshold);
    if (!mounted) return;
    if (ok) {
      await _load();
    } else {
      _toast(widget.isArabic ? 'اتاخدت خلاص' : 'Already claimed');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final daily = _daily;
    final activity = _int(daily['activity']);
    final claimedTasks = (daily['claimed_tasks'] as List? ?? const [])
        .map((e) => e.toString())
        .toSet();
    final claimedChests = (daily['claimed_chests'] as List? ?? const [])
        .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
        .toSet();
    final loginClaimed = daily['login_claimed'] == true;
    final isArabic = widget.isArabic;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Row(
          children: <Widget>[
            _pill(
              Icons.toll_rounded,
              '${_int(_state['coins'])}',
              Colors.amber.shade700,
            ),
            const SizedBox(width: 8),
            _pill(
              Icons.diamond_rounded,
              '${_int(_state['gems'])}',
              Colors.cyan.shade600,
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFFFFB300), Color(0xFFFF6D00)],
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFFFF8A00).withValues(alpha: 0.35),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: const BoxDecoration(
                  color: Colors.white24,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.card_giftcard_rounded,
                  color: Colors.white,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      isArabic ? 'مكافأة اليوم' : 'Daily reward',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isArabic
                          ? 'كوينز مجانية أول ما تفتح اللعبة كل يوم'
                          : 'Free coins the first time you open the app each day',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (loginClaimed)
                const Icon(
                  Icons.check_circle_rounded,
                  color: Colors.white,
                  size: 26,
                )
              else
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: const Color(0xFFFF6D00),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _claimDailyLogin,
                  child: Text(
                    '+${WePlayService.dailyLoginCoins}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          isArabic
              ? 'نشاط اليوم: $activity / 100'
              : 'Today activity: $activity / 100',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: (activity / 100).clamp(0.0, 1.0).toDouble(),
            minHeight: 10,
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: List<Widget>.generate(4, (index) {
            final threshold = WePlayService.chestThresholds[index];
            final unlocked = activity >= threshold;
            final claimed = claimedChests.contains(threshold);
            return Column(
              children: <Widget>[
                Text(
                  '$threshold',
                  style: TextStyle(
                    fontSize: 11,
                    color: unlocked ? Colors.green : Colors.grey,
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  onTap: unlocked && !claimed ? () => _claimChest(index) : null,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: claimed
                          ? Colors.grey.shade300
                          : unlocked
                          ? Colors.amber.shade100
                          : Colors.grey.shade200,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: unlocked ? Colors.amber.shade600 : Colors.grey,
                        width: 1.5,
                      ),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      claimed ? '✓' : '🎁',
                      style: const TextStyle(fontSize: 24),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '+${WePlayService.chestCoins[index]}',
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            );
          }),
        ),
        const SizedBox(height: 20),
        Text(
          isArabic ? 'مهام اليوم' : 'Daily tasks',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        ...kDailyTasks.map((task) {
          final progress = _int(daily[task.counter]);
          final done = progress >= task.target;
          final claimed =
              claimedTasks.contains(task.id) || _justClaimed.contains(task.id);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              title: Text(isArabic ? task.ar : task.en),
              subtitle: Text(
                '$progress / ${task.target}  ·  🪙 ${task.coins}'
                '${task.gems > 0 ? '  💎 ${task.gems}' : ''}',
              ),
              trailing: claimed
                  ? const Icon(Icons.check_circle, color: Colors.green)
                  : FilledButton(
                      onPressed: done ? () => _claimTask(task) : null,
                      style: FilledButton.styleFrom(
                        disabledBackgroundColor: Colors.grey.withValues(
                          alpha: 0.25,
                        ),
                        disabledForegroundColor: Colors.grey,
                      ),
                      child: Text(isArabic ? 'استلم' : 'Claim'),
                    ),
            ),
          );
        }),
      ],
    );
  }

  Widget _pill(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

/// The season pass: free rewards on every level, premium track shown locked.
class SeasonPassView extends StatefulWidget {
  final String uid;
  final bool isArabic;

  const SeasonPassView({super.key, required this.uid, this.isArabic = true});

  @override
  State<SeasonPassView> createState() => _SeasonPassViewState();
}

class _SeasonPassViewState extends State<SeasonPassView> {
  Map<String, dynamic> _state = <String, dynamic>{};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final state = await WePlayService.load(widget.uid);
    if (!mounted) return;
    setState(() {
      _state = state;
      _loading = false;
    });
  }

  int _int(dynamic value) => value is num ? value.toInt() : 0;

  Future<void> _claim(int level) async {
    final ok = await WePlayService.claimSeasonLevel(widget.uid, level);
    if (!mounted) return;
    if (ok) {
      await _load();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(widget.isArabic ? 'اتاخدت خلاص' : 'Already claimed'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final season =
        (_state['season'] as Map?)?.cast<String, dynamic>() ??
        <String, dynamic>{};
    final xp = _int(season['xp']);
    final level = (xp ~/ 100 + 1).clamp(1, WePlayService.seasonLevels).toInt();
    final claimed = (season['claimed_free'] as List? ?? const [])
        .map((e) => e is num ? e.toInt() : int.tryParse('$e') ?? 0)
        .toSet();
    final isArabic = widget.isArabic;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: <Widget>[
        Text(
          isArabic ? 'المستوى $level من 30' : 'Level $level of 30',
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
        ),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: ((xp % 100) / 100).clamp(0.0, 1.0).toDouble(),
          minHeight: 10,
        ),
        const SizedBox(height: 16),
        Text(
          isArabic
              ? 'المسار المجاني بيفتح كل مستوى. المسار المميز مقفول دلوقتي.'
              : 'The free track unlocks every level. The premium track is '
                    'locked for now.',
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
        const SizedBox(height: 12),
        ...List<Widget>.generate(WePlayService.seasonLevels, (index) {
          final lvl = index + 1;
          final unlocked = level >= lvl;
          final isClaimed = claimed.contains(lvl);
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 34,
                    child: Text(
                      '$lvl',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          '🪙 ${WePlayService.freeLevelCoins}',
                          style: const TextStyle(fontSize: 13),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: <Widget>[
                            const Icon(
                              Icons.lock,
                              size: 14,
                              color: Colors.grey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isArabic
                                  ? 'مميز: 💎 5 (قريباً)'
                                  : 'Premium: 💎 5 (soon)',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  isClaimed
                      ? const Icon(Icons.check_circle, color: Colors.green)
                      : FilledButton(
                          onPressed: unlocked ? () => _claim(lvl) : null,
                          style: FilledButton.styleFrom(
                            disabledBackgroundColor: Colors.grey.withValues(
                              alpha: 0.25,
                            ),
                            disabledForegroundColor: Colors.grey,
                          ),
                          child: Text(isArabic ? 'استلم' : 'Claim'),
                        ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

/// "Friends playing now": friends sitting in a room, with a join button.
class FriendsPlayingRow extends StatelessWidget {
  final List<String> friendUids;
  final bool isArabic;
  final bool isDarkMode;
  final void Function(String roomCode, String game) onJoin;

  const FriendsPlayingRow({
    super.key,
    required this.friendUids,
    required this.onJoin,
    this.isArabic = true,
    this.isDarkMode = true,
  });

  @override
  Widget build(BuildContext context) {
    final textColor = isDarkMode ? Colors.white : Colors.black87;
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: Presence.friendsPlaying(friendUids),
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <Map<String, dynamic>>[];
        if (rows.isEmpty) {
          return Text(
            isArabic
                ? 'مفيش صاحب بيلعب دلوقتي'
                : 'No friends playing right now',
            style: TextStyle(
              color: textColor.withValues(alpha: 0.6),
              fontSize: 13,
            ),
          );
        }
        return SizedBox(
          height: 96,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: rows.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final row = rows[index];
              final name = (row['name'] ?? 'Player').toString();
              final game = (row['game'] ?? '').toString();
              final code = (row['room_code'] ?? '').toString();
              return Container(
                width: 132,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isDarkMode
                      ? Colors.white.withValues(alpha: 0.06)
                      : Colors.black.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      game.isEmpty ? (isArabic ? 'بيلعب' : 'Playing') : game,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor.withValues(alpha: 0.7),
                        fontSize: 11,
                      ),
                    ),
                    const Spacer(),
                    SizedBox(
                      height: 28,
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: code.isEmpty
                            ? null
                            : () => onJoin(code, game),
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                        child: Text(isArabic ? 'انضم' : 'Join'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
