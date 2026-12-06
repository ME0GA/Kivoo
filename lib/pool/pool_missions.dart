import 'package:shared_preferences/shared_preferences.dart';

/// Daily Missions (stage 2, LOCAL ONLY).
///
/// Every day the player gets 3 missions, picked deterministically from
/// the rotation pool by the date, plus a 4th slot that unlocks once with
/// pool cash. Each mission pays pool coins + Pool Points. Completing a
/// mission also fills the mission box: 3 completions = one Victory Box
/// (see [PoolBoxesService]).
///
/// Trackable events (stage 2): balls potted in vs-AI matches, matches
/// won, matches played. The "play with friends" missions exist in the
/// rotation but stay LOCKED until stage 3 brings live friends play —
/// the UI says so instead of showing an impossible 0/2 forever.
class PoolMissionDef {
  const PoolMissionDef({
    required this.id,
    required this.kind,
    required this.target,
    required this.coins,
    required this.points,
    required this.titleEn,
    required this.titleAr,
  });

  final String id;
  final PoolMissionKind kind;
  final int target;
  final int coins;
  final int points;
  final String titleEn;
  final String titleAr;
}

/// What a mission counts.
enum PoolMissionKind { potBalls, winMatches, playMatches, playWithFriends }

/// The rotation pool. Deterministic daily picks come from the date.
const List<PoolMissionDef> kPoolMissionPool = <PoolMissionDef>[
  PoolMissionDef(
    id: 'pot_12',
    kind: PoolMissionKind.potBalls,
    target: 12,
    coins: 3000,
    points: 100,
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

class PoolMissionState {
  const PoolMissionState({
    required this.def,
    required this.progress,
    required this.claimed,
    required this.locked,
  });

  final PoolMissionDef def;
  final int progress;
  final bool claimed;
  final bool locked;

  bool get done => progress >= def.target;
  bool get claimable => done && !claimed && !locked;
}

class PoolMissionsService {
  static const _dateKey = 'pool_missions_date';
  static const _progressPrefix = 'pool_missions_progress_';
  static const _claimedPrefix = 'pool_missions_claimed_';
  static const _boxProgressKey = 'pool_missions_box_progress';
  static const _slot4Key = 'pool_missions_slot4';

  /// Cash price to unlock the 4th mission slot (once, forever).
  static const int slot4PriceCash = 20;

  /// Completions needed to fill the mission box.
  static const int boxProgressTarget = 3;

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

  Future<List<PoolMissionState>> todaysMissions() async {
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(DateTime.now());
    await _resetIfNewDay(prefs, today);
    final defs = todaysDefs(DateTime.now());
    final slot4 = prefs.getBool(_slot4Key) ?? false;
    final states = <PoolMissionState>[
      for (final def in defs) _stateFor(prefs, today, def),
    ];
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
  /// Friends progress is never recorded in stage 2 (locked).
  Future<void> recordEvent(PoolMissionKind kind, int amount) async {
    if (amount <= 0) return;
    if (kind == PoolMissionKind.playWithFriends) return;
    final prefs = await SharedPreferences.getInstance();
    final today = dateKeyFor(DateTime.now());
    await _resetIfNewDay(prefs, today);
    for (final def in todaysDefs(DateTime.now())) {
      if (def.kind != kind) continue;
      final key = _progressPrefix + today + '_' + def.id;
      final current = prefs.getInt(key) ?? 0;
      await prefs.setInt(key, (current + amount).clamp(0, def.target));
    }
    if (prefs.getBool(_slot4Key) ?? false) {
      final bonus = todaysDefs(DateTime.now()).first;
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
    final today = dateKeyFor(DateTime.now());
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
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1);
  }
}
