import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../widgets/app_banner.dart';
import 'economy_service.dart';
import '../../widgets/skeleton.dart';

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

  /// Whether the player is currently sitting in a room or game (BUG 19):
  /// set by [setPlaying], cleared by [clear]. The app-lifecycle observer
  /// uses it to mark the player away only when they actually left a room.
  static bool inRoom = false;

  /// Marks the signed-in player as sitting in a room, so friends see them in
  /// "friends playing now" and can jump straight in.
  static Future<void> setPlaying({
    required String uid,
    required String game,
    required String roomCode,
    String name = '',
  }) async {
    if (uid.isEmpty || roomCode.isEmpty) return;
    inRoom = true;
    final marker = <String, dynamic>{
      'game': game,
      'room_code': roomCode,
      'name': name,
      'away': false,
      'at': FieldValue.serverTimestamp(),
    };
    try {
      await _db.collection('users').doc(uid).set(<String, dynamic>{
        'playing': marker,
      }, SetOptions(merge: true));
    } catch (_) {
      // Presence is decoration: never break a room over it.
    }
    // KIVOO_DIRECT_FALLBACK: the same marker on the public profile, so
    // friends can read it without the getFriendsPlaying function.
    try {
      await _db.collection('public_profiles').doc(uid).set(<String, dynamic>{
        'playing': marker,
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Marks the player away (left the app mid-game) or back. Only the
  /// `away` flag (and the timestamp) change — the room itself stays put,
  /// so friends still see where the player is, just that they stepped out.
  /// BUG 19 (2026-12-05).
  static Future<void> setAway(String uid, bool away) async {
    if (uid.isEmpty) return;
    final patch = <String, dynamic>{
      'playing': <String, dynamic>{
        'away': away,
        'at': FieldValue.serverTimestamp(),
      },
    };
    try {
      await _db.collection('users').doc(uid).set(patch, SetOptions(merge: true));
    } catch (_) {}
    try {
      await _db
          .collection('public_profiles')
          .doc(uid)
          .set(patch, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Flips the away flag, but only when the player is actually in a room.
  /// No-op on the home screen: leaving the app from home is not "away
  /// from a game".
  static Future<void> setAwayIfInRoom(String uid, bool away) async {
    if (!inRoom) return;
    await setAway(uid, away);
  }

  /// Removes the marker when the player leaves the room.
  static Future<void> clear(String uid) async {
    if (uid.isEmpty) return;
    inRoom = false;
    try {
      await _db.collection('users').doc(uid).set(<String, dynamic>{
        'playing': FieldValue.delete(),
      }, SetOptions(merge: true));
    } catch (_) {}
    try {
      await _db.collection('public_profiles').doc(uid).set(<String, dynamic>{
        'playing': FieldValue.delete(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }

  /// Friends who are in a room right now, newest first.
  ///
  /// KIVOO_ECONOMY (S2): `playing` lives only on the private `users/{uid}`
  /// doc, so the client cannot read it for other players any more. The
  /// list now comes from the `getFriendsPlaying` Cloud Function, which
  /// reads the caller's own friends list server-side and only returns the
  /// room marker of friends — never the private profile. The uid list
  /// argument is kept for the existing callers; the server derives the
  /// list itself. Polled every 20s (the old live stream is gone with the
  /// direct read), first result immediately.
  static Stream<List<Map<String, dynamic>>> friendsPlaying(
    List<String> friendUids,
  ) {
    final ids = friendUids
        .where((uid) => uid.isNotEmpty)
        .toSet()
        .take(30)
        .toList();
    if (ids.isEmpty) return Stream<List<Map<String, dynamic>>>.value(const []);
    final controller = StreamController<List<Map<String, dynamic>>>();
    var closed = false;
    Future<void> poll() async {
      if (closed) return;
      final rows = await EconomyService.getFriendsPlaying();
      if (!closed) controller.add(rows);
    }
    unawaited(poll());
    final timer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(poll()),
    );
    controller.onCancel = () {
      closed = true;
      timer.cancel();
      unawaited(controller.close());
    };
    return controller.stream;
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
    // The daily counters and claim lists live in their own document (see
    // firestore.rules): the users/{uid} rule cannot check them and the
    // coins together inside the expression budget.
    final dailyDoc = await _db
        .collection('users')
        .doc(uid)
        .collection('daily')
        .doc('current')
        .get();
    int asInt(dynamic value) => value is num ? value.toInt() : 0;
    final daily = dailyDoc.data();
    // The coin rule reads this document with get()/getAfter(), so it has to
    // exist before the first claim on an account. Create it here, once.
    if (!dailyDoc.exists) {
      try {
        await _db
            .collection('users')
            .doc(uid)
            .collection('daily')
            .doc('current')
            .set(_emptyDaily(todayKey()), SetOptions(merge: true));
      } catch (_) {
        // A failed create leaves the claim paths to try again.
      }
    }
    final season = data['season'];
    final today = todayKey();
    final dailyMap = Map<String, dynamic>.from(
      daily ?? const <String, dynamic>{},
    );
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
  ///
  /// KIVOO_ECONOMY (S1): the counters and the season XP live on fields
  /// the rules deny the client (`daily`, `season`), so this now calls the
  /// `recordActivity` Cloud Function, which applies the same fixed
  /// amounts server-side. Game results go through
  /// [PlayerStats.recordCurrentGame] / [EconomyService.recordGameResult]
  /// instead, so one finished game is never counted twice.
  static Future<void> record(String kind) async {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    if (uid.isEmpty) return;
    await EconomyService.recordActivity(kind);
  }

  /// KIVOO_SECFIX (S1): the reward is looked up from the task definition
  /// ([kDailyTasks]) inside this method — it is NEVER taken from a caller
  /// parameter. The old signature took (coins, gems) from whoever called
  /// it, so any caller could claim any amount. An unknown task id claims
  /// nothing. The transaction + claimed_tasks idempotency is unchanged.
  ///
  /// KIVOO_ECONOMY: the claim itself now runs in the `claimTask` Cloud
  /// Function, which owns the same table server-side and also checks the
  /// counter reached the target. The client table stays for the UI only.
  ///
  /// Returns null on success, otherwise the failure reason
  /// (`already-claimed` / `target-not-reached` / `failed`) so the UI can
  /// say what actually happened instead of one generic banner.
  static Future<String?> claimTask(String uid, String taskId) async {
    if (uid.isEmpty) return 'failed';
    DailyTask? task;
    for (final t in kDailyTasks) {
      if (t.id == taskId) task = t;
    }
    if (task == null) return 'failed';
    final coins = task.coins;
    final gems = task.gems;
    if (coins < 0 || gems < 0) return 'failed';
    final res = await EconomyService.claimTaskResult(taskId);
    if (res == null) return 'failed';
    if (res['ok'] == true) return null;
    return (res['reason'] ?? 'failed').toString();
  }

  /// KIVOO_SECFIX (S1): the chest reward is looked up from the chest
  /// definition ([chestThresholds]/[chestCoins]) inside this method — it is
  /// NEVER taken from a caller parameter. An unknown threshold claims
  /// nothing. The transaction + claimed_chests idempotency is unchanged.
  ///
  /// KIVOO_ECONOMY: the claim itself now runs in the `claimChest` Cloud
  /// Function, which owns the same table server-side and also checks the
  /// activity bar reached the threshold.
  ///
  /// Returns null on success, otherwise the failure reason — see
  /// [claimTask].
  static Future<String?> claimChest(String uid, int threshold) async {
    if (uid.isEmpty) return 'failed';
    final index = chestThresholds.indexOf(threshold);
    if (index < 0 || index >= chestCoins.length) return 'failed';
    final coins = chestCoins[index];
    if (coins < 0) return 'failed';
    final res = await EconomyService.claimChestResult(threshold);
    if (res == null) return 'failed';
    if (res['ok'] == true) return null;
    return (res['reason'] ?? 'failed').toString();
  }

  /// The once-a-day login reward: +[dailyLoginCoins] coins, claimable once
  /// per calendar day. Returns false when today's reward was already taken.
  ///
  /// KIVOO_ECONOMY: the claim runs in the `claimDailyLogin` Cloud
  /// Function (server UTC day); the amount stays defined here for the UI.
  ///
  /// Returns null on success, otherwise the failure reason — see
  /// [claimTask].
  static Future<String?> claimDailyLogin(String uid) async {
    if (uid.isEmpty) return 'failed';
    final res = await EconomyService.claimDailyLoginResult();
    if (res == null) return 'failed';
    if (res['ok'] == true) return null;
    return (res['reason'] ?? 'failed').toString();
  }

  static Future<String?> claimSeasonLevel(String uid, int level) async {
    if (uid.isEmpty) return 'failed';
    // L6: the UI disables locked levels, but the service itself never
    // checked progress — any level could be claimed at 0 XP. Enforce it
    // here, in the transaction: reaching level N needs (N-1)*100 XP, from
    // the same level formula the UI uses (level = xp ~/ 100 + 1). Level 1
    // is the starting level, so it is claimable at 0 XP by design.
    //
    // KIVOO_ECONOMY: the claim runs in the `claimSeasonLevel` Cloud
    // Function, which re-checks the XP requirement server-side.
    //
    // Returns null on success, otherwise the failure reason — see
    // [claimTask].
    if (level < 1 || level > seasonLevels) return 'failed';
    final res = await EconomyService.claimSeasonLevelResult(level);
    if (res == null) return 'failed';
    if (res['ok'] == true) return null;
    return (res['reason'] ?? 'failed').toString();
  }

  /// Maps a claim failure reason to the message the UI shows. Kept here
  /// so the daily-tasks view and the season-pass view say the same thing:
  /// "already claimed" only means already claimed — a failed call says
  /// it failed instead of pretending the reward was taken.
  static String claimErrorMessage(String reason, bool isArabic) {
    switch (reason) {
      case 'offline':
        return isArabic ? 'الكوينز محتاجة نت' : 'Coins need internet';
      case 'already-claimed':
        return isArabic ? 'اتاخدت خلاص' : 'Already claimed';
      case 'target-not-reached':
        return isArabic ? 'لسه مخلصتش المطلوب' : 'Not complete yet';
      default:
        return isArabic
            ? 'حصلت مشكلة، حاول تاني'
            : 'Something went wrong, try again';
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
    // BUG 3 FIX (2026-12-05): the reason is shown, not one generic
    // "Already claimed" for every failure.
    final reason = await WePlayService.claimTask(widget.uid, task.id);
    if (!mounted) return;
    if (reason == null) {
      setState(() => _justClaimed.add(task.id));
      await _load();
    } else {
      _toast(WePlayService.claimErrorMessage(reason, widget.isArabic));
    }
  }

  Future<void> _claimDailyLogin() async {
    final reason = await WePlayService.claimDailyLogin(widget.uid);
    if (!mounted) return;
    if (reason == null) {
      await _load();
    } else {
      _toast(WePlayService.claimErrorMessage(reason, widget.isArabic));
    }
  }

  Future<void> _claimChest(int index) async {
    final threshold = WePlayService.chestThresholds[index];
    // KIVOO_SECFIX (S1): the amount is no longer passed in — claimChest
    // looks it up from the chest definition itself.
    final reason = await WePlayService.claimChest(widget.uid, threshold);
    if (!mounted) return;
    if (reason == null) {
      await _load();
    } else {
      _toast(WePlayService.claimErrorMessage(reason, widget.isArabic));
    }
  }

  // KIVOO_SNACKBAR: user messages use the shared top banner (AppBanner),
  // never a bottom SnackBar.
  void _toast(String message) {
    if (!mounted) return;
    AppBanner.auto(context, message);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      // KIVOO_SPEED (K10): skeleton rows instead of a bare spinner.
      return const SkeletonList(rows: 5);
    }
    final daily = _daily;
    final activity = _int(daily['activity']);
    final claimedTasks = (daily['claimed_tasks'] as List? ?? const [])
        .where((e) => e != null)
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
    // BUG 4 FIX (2026-12-05): the reason is shown, not one generic
    // "Already claimed" for every failure.
    final reason = await WePlayService.claimSeasonLevel(widget.uid, level);
    if (!mounted) return;
    if (reason == null) {
      await _load();
    } else {
      AppBanner.auto(
        context,
        WePlayService.claimErrorMessage(reason, widget.isArabic),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      // KIVOO_SPEED (K10): skeleton rows instead of a bare spinner.
      return const SkeletonList(rows: 5);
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
              // BUG 19 (2026-12-05): a friend who stepped out of the app
              // mid-game shows as away instead of "playing".
              final away = row['away'] == true;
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
                      away
                          ? (isArabic ? 'برّه دلوقتي' : 'Away right now')
                          : (game.isEmpty
                                ? (isArabic ? 'بيلعب' : 'Playing')
                                : game),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: away
                            ? Colors.orange.withValues(alpha: 0.9)
                            : textColor.withValues(alpha: 0.7),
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
