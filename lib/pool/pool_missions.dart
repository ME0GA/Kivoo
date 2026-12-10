import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'pool_pass.dart';

/// Daily Missions (stage 2, LOCAL ONLY).
///
/// Every day the player gets 3 missions, picked deterministically from
/// the rotation pool by the date, plus a 4th slot that unlocks once with
/// pool cash (4 cash, like the video). A bonus mission arrives mid-day
/// (12:00 local) with a "New Mission in: Xh Ym" countdown, and Pool
/// Pass owners get a locked-until-premium "Pool Pass Exclusive" row.
/// Each mission pays pool coins + Pool Points. Completing a mission
/// also fills the mission box: 3 completions = one Victory Box
/// (see [PoolBoxesService]).
///
/// Trackable events (stage 2): balls potted in vs-AI matches, matches
/// won, matches played. The match screen reports them through the two
/// public statics [recordPot] (every pot, with whether spin was used)
/// and [recordMatchEnd] (match result + entry fee). The "play with
/// friends" missions exist in the rotation but stay LOCKED until stage
/// 3 brings live friends play — the UI says so instead of showing an
/// impossible 0/2 forever.
class PoolMissionDef {
  const PoolMissionDef({
    required this.id,
    required this.kind,
    required this.target,
    required this.coins,
    required this.points,
    required this.titleEn,
    required this.titleAr,
    this.premiumOnly = false,
  });

  final String id;
  final PoolMissionKind kind;
  final int target;
  final int coins;
  final int points;
  final String titleEn;
  final String titleAr;

  /// True for the "Pool Pass Exclusive" mission: visible to everyone,
  /// claimable only by premium pass owners.
  final bool premiumOnly;
}

/// What a mission counts.
enum PoolMissionKind {
  potBalls,
  winMatches,
  playMatches,
  playWithFriends,
  potInARow,
  spinPots,
  highEntryWin,
}

/// The rotation pool. Deterministic daily picks come from the date.
const List<PoolMissionDef> kPoolMissionPool = <PoolMissionDef>[
  PoolMissionDef(
    id: 'pot_12',
    kind: PoolMissionKind.potBalls,
    target: 12,
    coins: 3500,
    points: 450,
    titleEn: 'Pot 12 balls',
    titleAr: 'دخّل 12 كورة',
  ),
  PoolMissionDef(
    id: 'pot_20',
    kind: PoolMissionKind.potBalls,
    target: 20,
    coins: 5000,
    points: 150,
    titleEn: 'Pot 20 balls',
    titleAr: 'دخّل 20 كورة',
  ),
  PoolMissionDef(
    id: 'pot_2_row',
    kind: PoolMissionKind.potInARow,
    target: 2,
    coins: 2500,
    points: 150,
    titleEn: 'Pot 2 balls in a row',
    titleAr: 'دخّل كورتين ورا بعض',
  ),
  PoolMissionDef(
    id: 'spin_6',
    kind: PoolMissionKind.spinPots,
    target: 6,
    coins: 6000,
    points: 200,
    titleEn: 'Pot 6 balls using spin',
    titleAr: 'دخّل 6 كور باللفّة',
  ),
  PoolMissionDef(
    id: 'win_2',
    kind: PoolMissionKind.winMatches,
    target: 2,
    coins: 8000,
    points: 200,
    titleEn: 'Win 2 matches',
    titleAr: 'اكسب ماتشين',
  ),
  PoolMissionDef(
    id: 'win_1',
    kind: PoolMissionKind.winMatches,
    target: 1,
    coins: 4000,
    points: 100,
    titleEn: 'Win 1 match',
    titleAr: 'اكسب ماتش',
  ),
  PoolMissionDef(
    id: 'high_entry_25k',
    kind: PoolMissionKind.highEntryWin,
    target: 1,
    coins: 15000,
    points: 300,
    titleEn: 'Win a match with entry fee 25,000+',
    titleAr: 'اكسب ماتش دخوله 25,000+',
  ),
  PoolMissionDef(
    id: 'play_3',
    kind: PoolMissionKind.playMatches,
    target: 3,
    coins: 3000,
    points: 100,
    titleEn: 'Play 3 matches',
    titleAr: 'العب 3 ماتشات',
  ),
  PoolMissionDef(
    id: 'play_5',
    kind: PoolMissionKind.playMatches,
    target: 5,
    coins: 6000,
    points: 150,
    titleEn: 'Play 5 matches',
    titleAr: 'العب 5 ماتشات',
  ),
  PoolMissionDef(
    id: 'friends_2',
    kind: PoolMissionKind.playWithFriends,
    target: 2,
    coins: 11000,
    points: 300,
    titleEn: 'Challenge and play with 2 different friends',
    titleAr: 'العب مع صاحبَين مختلفين',
  ),
];

/// The mid-day bonus mission: arrives at noon local, every day.
const PoolMissionDef kPoolBonusMissionDef = PoolMissionDef(
  id: 'bonus_noon',
  kind: PoolMissionKind.potBalls,
  target: 8,
  coins: 2000,
  points: 100,
  titleEn: 'Bonus: Pot 8 balls',
  titleAr: 'إضافية: دخّل 8 كور',
);

/// The Pool Pass Exclusive mission: always shown, locked without
/// premium (bigger payout than a normal mission).
const PoolMissionDef kPoolExclusiveMissionDef = PoolMissionDef(
  id: 'pass_exclusive',
  kind: PoolMissionKind.winMatches,
  target: 1,
  coins: 10000,
  points: 250,
  titleEn: 'KIVOO PASS Exclusive: Win 1 match',
  titleAr: 'حصري للـ KIVOO PASS: اكسب ماتش',
  premiumOnly: true,
);

class PoolMissionState {
  const PoolMissionState({
    required this.def,
    required this.progress,
    required this.claimed,
    required this.locked,
    this.exclusive = false,
    this.isBonus = false,
  });

  final PoolMissionDef def;
  final int progress;
  final bool claimed;
  final bool locked;

  /// True for the Pool Pass Exclusive row.
  final bool exclusive;

  /// True for the mid-day bonus mission.
  final bool isBonus;

  bool get done => progress >= def.target;
  bool get claimable => done && !claimed && !locked;
}

class PoolMissionsService {
  static const _dateKey = 'pool_missions_date';
  static const _progressPrefix = 'pool_missions_progress_';
  static const _claimedPrefix = 'pool_missions_claimed_';
  static const _boxProgressKey = 'pool_missions_box_progress';
  static const _slot4Key = 'pool_missions_slot4';
  static const _streakKey = 'pool_missions_streak';

  /// Cash price to unlock the 4th mission slot (once, forever).
  /// The video charges 4 cash, not 20.
  static const int slot4PriceCash = 4;

  /// Completions needed to fill the mission box.
  static const int boxProgressTarget = 3;

  /// Clock seam: everything here reads "now" through this, so a test can pin
  /// the day and the local-noon bonus boundary instead of depending on the
  /// machine's wall clock. Production never changes it.
  static DateTime Function() nowProvider = DateTime.now;

  /// Hour of day (local) when the bonus mission arrives.
  static const int bonusMissionHour = 12;

  static String dateKeyFor(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// Today's 3 mission defs, deterministic by date.
  static List<PoolMissionDef> todaysDefs(DateTime day) {
    final seed = day.year * 10000 + day.month * 100 + day.day;
    final pool = List<PoolMissionDef>.from(kPoolMissionPool);
    // Deterministic shuffle: same date -> same missions.
    var s = seed;
    for (var i = pool.length - 1; i > 0; i--) {
      s = (s * 1103515245 + 12345) & 0x7fffffff;
      final j = s % (i + 1);
      final tmp = pool[i];
      pool[i] = pool[j];
      pool[j] = tmp;
    }
    return pool.take(3).toList();
  }

  /// When today's bonus mission arrives (noon local).
  static DateTime bonusMissionArrivesAt([DateTime? now]) {
    final day = now ?? nowProvider();
    return DateTime(day.year, day.month, day.day, bonusMissionHour);
  }

  /// True when today's bonus mission has arrived.
  static bool bonusMissionArrived([DateTime? now]) {
    final at = now ?? nowProvider();
    return !at.isBefore(bonusMissionArrivesAt(at));
  }

  /// Time until the next bonus mission arrives (today noon if it has
  /// not arrived yet, otherwise tomorrow noon).
  static Duration untilBonusMission([DateTime? now]) {
    final at = now ?? nowProvider();
    var next = bonusMissionArrivesAt(at);
    if (!at.isBefore(next)) {
      next = next.add(const Duration(days: 1));
    }
    return next.difference(at);
  }

  /// Records one potted ball, called by the match screen on every pot.
  /// Counts the pot for potBalls / spinPots missions and grows the
  /// in-a-row streak (reset by [recordMatchEnd]).
  static void recordPot({required bool usedSpin}) {
    unawaited(PoolMissionsService()._recordPot(usedSpin));
  }

  /// Records a finished match, called by the match screen at the end
  /// of every match (vs AI now, online in stage 3). Counts the match
  /// for play/win missions, the 25k+ entry-cost mission (online wins
  /// only — entry fees are 0 vs AI), and resets the in-a-row streak.
  ///
  /// [ballsPotted] is accepted for the match screen's call shape; pot
  /// progress itself comes from [recordPot] per pot (recording it here
  /// too would double-count every ball).
  static void recordMatchEnd({
    required bool won,
    required int ballsPotted,
    required int entryFee,
  }) {
    unawaited(
      PoolMissionsService()._recordMatchEnd(
        won: won,
        entryFee: entryFee,
      ),
    );
  }

  Future<void> _recordPot(bool usedSpin) async {
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(nowProvider());
    await _resetIfNewDay(prefs, today);
    await _addToKind(prefs, today, PoolMissionKind.potBalls, 1);
    if (usedSpin) {
      await _addToKind(prefs, today, PoolMissionKind.spinPots, 1);
    }
    // In-a-row streak: one more consecutive pot. The streak value IS
    // the progress of potInARow missions (set, not incremented).
    final streakKey = _streakKey + '_' + today;
    final streak = (prefs.getInt(streakKey) ?? 0) + 1;
    await prefs.setInt(streakKey, streak);
    await _setForKind(prefs, today, PoolMissionKind.potInARow, streak);
    // The 4th slot / bonus mission share the same progress when their
    // kind matches (handled inside _addToKind/_setForKind).
    if (prefs.getBool(_slot4Key) ?? false) {
      final bonus = todaysDefs(nowProvider()).first;
      if (bonus.kind == PoolMissionKind.potInARow) {
        await prefs.setInt(
          _progressPrefix + today + '_bonus',
          streak.clamp(0, bonus.target),
        );
      }
    }
  }

  Future<void> _recordMatchEnd({
    required bool won,
    required int entryFee,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(nowProvider());
    await _resetIfNewDay(prefs, today);
    await _addToKind(prefs, today, PoolMissionKind.playMatches, 1);
    if (won) {
      await _addToKind(prefs, today, PoolMissionKind.winMatches, 1);
      if (entryFee >= 25000) {
        await _addToKind(prefs, today, PoolMissionKind.highEntryWin, 1);
      }
    }
    // The streak only lives inside one match.
    await prefs.setInt(_streakKey + '_' + today, 0);
    await _setForKind(prefs, today, PoolMissionKind.potInARow, 0);
  }

  /// Increments progress for every today mission (daily 3 + bonus +
  /// exclusive + slot-4) whose kind is [kind].
  Future<void> _addToKind(
    SharedPreferences prefs,
    String today,
    PoolMissionKind kind,
    int amount,
  ) async {
    for (final def in _allTodayDefs()) {
      if (def.kind != kind) continue;
      final key = _progressKey(today, def.id);
      final current = prefs.getInt(key) ?? 0;
      await prefs.setInt(key, (current + amount).clamp(0, def.target));
    }
  }

  /// Sets progress (absolute value) for every today mission whose kind
  /// is [kind] — used for the in-a-row streak.
  Future<void> _setForKind(
    SharedPreferences prefs,
    String today,
    PoolMissionKind kind,
    int value,
  ) async {
    for (final def in _allTodayDefs()) {
      if (def.kind != kind) continue;
      await prefs.setInt(
        _progressKey(today, def.id),
        value.clamp(0, def.target),
      );
    }
  }

  /// Every mission def that can be live today (daily 3 + noon bonus +
  /// exclusive). The slot-4 bonus reuses the day's first def under the
  /// id '…_bonus' and is handled by callers that know it.
  List<PoolMissionDef> _allTodayDefs() {
    final defs = todaysDefs(nowProvider());
    final out = <PoolMissionDef>[...defs];
    if (bonusMissionArrived()) out.add(kPoolBonusMissionDef);
    out.add(kPoolExclusiveMissionDef);
    return out;
  }

  String _progressKey(String today, String missionId) =>
      _progressPrefix + today + '_' + missionId;

  Future<List<PoolMissionState>> todaysMissions() async {
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(nowProvider());
    await _resetIfNewDay(prefs, today);
    final defs = todaysDefs(nowProvider());
    final hasPremium = await PoolPassService().hasPremium();
    final slot4 = prefs.getBool(_slot4Key) ?? false;
    final states = <PoolMissionState>[
      for (final def in defs) _stateFor(prefs, today, def),
    ];
    // Mid-day bonus mission (arrives at noon, countdown until then).
    if (bonusMissionArrived()) {
      states.add(
        PoolMissionState(
          def: kPoolBonusMissionDef,
          progress:
              prefs.getInt(_progressKey(today, kPoolBonusMissionDef.id)) ?? 0,
          claimed:
              prefs.getBool(_claimedPrefix + today + '_' + kPoolBonusMissionDef.id) ??
                  false,
          locked: false,
          isBonus: true,
        ),
      );
    }
    // Pool Pass Exclusive row: always visible, locked without premium.
    states.add(
      PoolMissionState(
        def: kPoolExclusiveMissionDef,
        progress: prefs.getInt(
              _progressKey(today, kPoolExclusiveMissionDef.id),
            ) ??
            0,
        claimed:
            prefs.getBool(_claimedPrefix + today + '_' + kPoolExclusiveMissionDef.id) ??
                false,
        locked: !hasPremium,
        exclusive: true,
      ),
    );
    if (slot4) {
      // The 4th slot repeats the day's first mission as a bonus round
      // with doubled rewards — simple, and it never blocks.
      final bonus = defs.first;
      states.add(
        PoolMissionState(
          def: PoolMissionDef(
            id: '${bonus.id}_bonus',
            kind: bonus.kind,
            target: bonus.target,
            coins: bonus.coins * 2,
            points: bonus.points * 2,
            titleEn: '${bonus.titleEn} (Bonus)',
            titleAr: '${bonus.titleAr} (إضافية)',
          ),
          progress: prefs.getInt(_progressPrefix + today + '_bonus') ?? 0,
          claimed: prefs.getBool(_claimedPrefix + today + '_bonus') ?? false,
          locked: bonus.kind == PoolMissionKind.playWithFriends,
        ),
      );
    }
    return states;
  }

  PoolMissionState _stateFor(
    SharedPreferences prefs,
    String today,
    PoolMissionDef def,
  ) {
    return PoolMissionState(
      def: def,
      progress: prefs.getInt(_progressPrefix + today + '_' + def.id) ?? 0,
      claimed: prefs.getBool(_claimedPrefix + today + '_' + def.id) ?? false,
      locked: def.kind == PoolMissionKind.playWithFriends,
    );
  }

  Future<void> _resetIfNewDay(SharedPreferences prefs, String today) async {
    if (prefs.getString(_dateKey) == today) return;
    await prefs.setString(_dateKey, today);
    // Old progress keys are date-stamped, so they simply stop being
    // read; the box progress resets with the new day.
    await prefs.setInt(_boxProgressKey, 0);
  }

  /// Records a countable event (balls potted / match won / match played).
  /// Friends progress is never recorded in stage 2 (locked). The
  /// streak kind (potInARow) is driven by [recordPot], not by this.
  Future<void> recordEvent(PoolMissionKind kind, int amount) async {
    if (amount <= 0) return;
    if (kind == PoolMissionKind.playWithFriends) return;
    if (kind == PoolMissionKind.potInARow) return;
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(nowProvider());
    await _resetIfNewDay(prefs, today);
    await _addToKind(prefs, today, kind, amount);
    if (prefs.getBool(_slot4Key) ?? false) {
      final bonus = todaysDefs(nowProvider()).first;
      if (bonus.kind == kind) {
        final key = _progressPrefix + today + '_bonus';
        final current = prefs.getInt(key) ?? 0;
        await prefs.setInt(key, (current + amount).clamp(0, bonus.target));
      }
    }
  }

  /// Claims a finished mission. Returns the reward, or null when it is
  /// not claimable. Claiming also fills the mission box by 1.
  Future<PoolMissionDef?> claim(String missionId) async {
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(nowProvider());
    await _resetIfNewDay(prefs, today);
    final missions = await todaysMissions();
    PoolMissionState? state;
    for (final m in missions) {
      if (m.def.id == missionId) state = m;
    }
    if (state == null || !state.claimable) return null;
    await prefs.setBool(_claimedPrefix + today + '_' + missionId, true);
    final box = (prefs.getInt(_boxProgressKey) ?? 0) + 1;
    await prefs.setInt(_boxProgressKey, box.clamp(0, boxProgressTarget));
    return state.def;
  }

  Future<int> boxProgress() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_boxProgressKey) ?? 0;
  }

  /// True when the mission box is full (3 completions) and claimable.
  Future<bool> isBoxReady() async =>
      (await boxProgress()) >= boxProgressTarget;

  /// Takes the full mission box (resets progress). Returns false when
  /// it was not full.
  Future<bool> takeBox() async {
    final prefs = await SharedPreferences.getInstance();
    if ((prefs.getInt(_boxProgressKey) ?? 0) < boxProgressTarget) {
      return false;
    }
    await prefs.setInt(_boxProgressKey, 0);
    return true;
  }

  Future<bool> hasSlot4() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_slot4Key) ?? false;
  }

  /// Unlocks the 4th slot (caller pays [slot4PriceCash] first).
  Future<void> unlockSlot4() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_slot4Key, true);
  }

  /// When the next missions arrive (tomorrow, midnight local).
  static DateTime nextResetAt() {
    final now = nowProvider();
    return DateTime(now.year, now.month, now.day + 1);
  }
}
