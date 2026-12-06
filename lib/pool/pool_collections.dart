import 'package:shared_preferences/shared_preferences.dart';

import 'pool_cues.dart';
import 'pool_wallet.dart';

/// Cue collections, cue levels / pieces / upgrades and cue charges
/// (gap-close round, audit items 20–22).
///
/// Collections are Kivoo-original (Starter Set, Neon Shadow, Neon
/// Nights, Desert Sun, Ocean Deep, Royal Court, Cosmic, Winter Frost,
/// Shadow Line, World Tour). Every cue in [kPoolCues] belongs to
/// exactly one collection; each collection has a mission ("own N
/// cues") that pays pool coins once, and a Collection Power — the sum
/// of its owned cues' effective (level-adjusted) stats.
///
/// Levels: a cue starts at level 1. Upgrading costs coins + cue pieces
/// (pieces come from boxes / missions / Trophy Road) and raises
/// Force / Aim / Spin by +3 per level (Time is shown, not upgraded —
/// it is a stage 3 shot-clock stat). Max level is 10.
///
/// Charges: every cue has 5 charges. Playing a match consumes one
/// charge of the equipped cue (match screens call
/// [PoolCueCharges.consumeEquipped]). Charges recharge 1 per 30 min,
/// can be refilled with coins, or auto-refilled when Auto-Recharge is
/// on. Nothing here touches Firestore — the pool wallet is local.
class PoolCueCollectionDef {
  const PoolCueCollectionDef({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.cueIds,
    required this.missionTarget,
    required this.missionRewardCoins,
  });

  final String id;
  final String nameEn;
  final String nameAr;

  /// Cue ids in this collection (display order).
  final List<String> cueIds;

  /// Own this many cues from the collection to complete its mission.
  final int missionTarget;

  /// Coins paid once when the mission is claimed.
  final int missionRewardCoins;
}

/// All cue collections, in display order.
const List<PoolCueCollectionDef> kPoolCueCollections =
    <PoolCueCollectionDef>[
  PoolCueCollectionDef(
    id: 'starter',
    nameEn: 'Starter Set',
    nameAr: 'مجموعة البداية',
    cueIds: <String>['maple', 'violet', 'emerald', 'crimson'],
    missionTarget: 4,
    missionRewardCoins: 1000,
  ),
  PoolCueCollectionDef(
    id: 'neon_shadow',
    nameEn: 'Neon Shadow',
    nameAr: 'ظل النيون',
    cueIds: <String>['neon_shadow', 'mono_shadow'],
    missionTarget: 2,
    missionRewardCoins: 3000,
  ),
  PoolCueCollectionDef(
    id: 'neon',
    nameEn: 'Neon Nights',
    nameAr: 'ليالي النيون',
    cueIds: <String>[
      'neon_nights',
      'neon_pulse',
      'neon_dream',
      'neon_storm',
      'neon_blaze',
    ],
    missionTarget: 3,
    missionRewardCoins: 2000,
  ),
  PoolCueCollectionDef(
    id: 'desert',
    nameEn: 'Desert Sun',
    nameAr: 'شمس الصحراء',
    cueIds: <String>[
      'desert',
      'desert_dune',
      'desert_mirage',
      'oasis',
      'golden_hour',
    ],
    missionTarget: 3,
    missionRewardCoins: 2000,
  ),
  PoolCueCollectionDef(
    id: 'ocean',
    nameEn: 'Ocean Deep',
    nameAr: 'المحيط العميق',
    cueIds: <String>[
      'ocean',
      'ocean_wave',
      'ocean_abyss',
      'coral_reef',
      'deep_tide',
    ],
    missionTarget: 3,
    missionRewardCoins: 2500,
  ),
  PoolCueCollectionDef(
    id: 'royal',
    nameEn: 'Royal Court',
    nameAr: 'البلاط الملكي',
    cueIds: <String>[
      'royal_crown',
      'royal_scepter',
      'royal_velvet',
      'gold_rush',
      'kivoo_gold',
    ],
    missionTarget: 3,
    missionRewardCoins: 3000,
  ),
  PoolCueCollectionDef(
    id: 'cosmic',
    nameEn: 'Cosmic',
    nameAr: 'الكون',
    cueIds: <String>[
      'galaxy',
      'galaxy_nova',
      'cosmos',
      'starfall',
      'lunar_eclipse',
    ],
    missionTarget: 3,
    missionRewardCoins: 3000,
  ),
  PoolCueCollectionDef(
    id: 'frost',
    nameEn: 'Winter Frost',
    nameAr: 'صقيع الشتاء',
    cueIds: <String>[
      'frost',
      'frost_glacier',
      'snow_queen',
      'ice_crystal',
    ],
    missionTarget: 3,
    missionRewardCoins: 2000,
  ),
  PoolCueCollectionDef(
    id: 'shadow',
    nameEn: 'Shadow Line',
    nameAr: 'خط الظل',
    cueIds: <String>[
      'shadow',
      'shadow_eclipse',
      'midnight',
      'phantom',
    ],
    missionTarget: 3,
    missionRewardCoins: 2000,
  ),
  PoolCueCollectionDef(
    id: 'country',
    nameEn: 'World Tour',
    nameAr: 'جولة العالم',
    cueIds: <String>[
      'egypt_pharaoh',
      'brazil_samba',
      'japan_sakura',
      'france_eiffel',
    ],
    missionTarget: 2,
    missionRewardCoins: 2500,
  ),
];

PoolCueCollectionDef? poolCueCollectionById(String id) {
  for (final c in kPoolCueCollections) {
    if (c.id == id) return c;
  }
  return null;
}

/// Which collection a cue belongs to (every cue is in exactly one).
PoolCueCollectionDef? poolCollectionOfCue(String cueId) {
  for (final c in kPoolCueCollections) {
    if (c.cueIds.contains(cueId)) return c;
  }
  return null;
}

/// How a cue list is sorted on the cues screen.
enum PoolCueSort { byStats, upgradableFirst, byName }

/// Cue pieces, levels, upgrades and collection missions.
///
/// Pieces and levels live in SharedPreferences, keyed per cue, so
/// other systems (boxes, missions, Trophy Road, Pool Pass) can grant
/// pieces through [addPieces] without knowing the storage shape.
class PoolCueCollection {
  static const _piecesPrefix = 'pool_cue_pieces_';
  static const _levelPrefix = 'pool_cue_level_';
  static const _missionClaimedKey = 'pool_collection_missions_claimed';

  /// Highest cue level. Level 1 is the base cue.
  static const int maxLevel = 10;

  /// Stat points gained per level above 1 (Force / Aim / Spin).
  static const int statBonusPerLevel = 3;

  /// Pieces needed to go from [level] to [level + 1].
  static int piecesNeededForLevel(int level) => 5 * level;

  /// Coins needed to go from [level] to [level + 1].
  static int upgradeCoinCost(int level) => 500 * level;

  /// Bonus stat points at [level] (0 at level 1).
  static int statBonus(int level) => statBonusPerLevel * (level - 1);

  /// A cue's stat at [level] (base + bonus, capped at 100).
  static int effectiveStat(int base, int level) =>
      (base + statBonus(level)).clamp(0, 100);

  /// Total effective stats of a cue at [level] (Force + Aim + Spin +
  /// Time) — the number the Stats sort uses.
  static int totalStats(PoolCue cue, int level) =>
      effectiveStat(cue.force, level) +
      effectiveStat(cue.aim, level) +
      effectiveStat(cue.spin, level) +
      cue.time;

  /// Grants [n] pieces of [cueId] (boxes / missions / Trophy Road /
  /// Pool Pass call this). Idempotent in the additive sense: pieces
  /// only ever increase here, never decrease except by [upgrade].
  static Future<void> addPieces(String cueId, int n) async {
    if (n <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    final key = _piecesPrefix + cueId;
    await prefs.setInt(key, (prefs.getInt(key) ?? 0) + n);
  }

  /// Pieces currently held for [cueId].
  static Future<int> piecesOf(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_piecesPrefix + cueId) ?? 0;
  }

  /// Current level of [cueId] (1 when never upgraded).
  static Future<int> levelOf(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getInt(_levelPrefix + cueId) ?? 1).clamp(1, maxLevel);
  }

  /// Levels for many cues at once (one prefs read).
  static Future<Map<String, int>> levelsOf(Iterable<String> cueIds) async {
    final prefs = await SharedPreferences.getInstance();
    return <String, int>{
      for (final id in cueIds)
        id: (prefs.getInt(_levelPrefix + id) ?? 1).clamp(1, maxLevel),
    };
  }

  /// Pieces for many cues at once (one prefs read).
  static Future<Map<String, int>> piecesOfMany(
    Iterable<String> cueIds,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    return <String, int>{
      for (final id in cueIds) id: prefs.getInt(_piecesPrefix + id) ?? 0,
    };
  }

  /// True when [cueId] can be upgraded right now (owned is the
  /// caller's check — this only checks level, pieces and coins).
  static Future<bool> canUpgrade(String cueId) async {
    final level = await levelOf(cueId);
    if (level >= maxLevel) return false;
    final pieces = await piecesOf(cueId);
    if (pieces < piecesNeededForLevel(level)) return false;
    return (await PoolWalletService().coins()) >= upgradeCoinCost(level);
  }

  /// Upgrades [cueId] one level: spends the pieces + coins, raises the
  /// level. Returns false (spending nothing) when the cue is maxed or
  /// the player lacks pieces / coins.
  static Future<bool> upgrade(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    final level = (prefs.getInt(_levelPrefix + cueId) ?? 1).clamp(1, maxLevel);
    if (level >= maxLevel) return false;
    final piecesKey = _piecesPrefix + cueId;
    final pieces = prefs.getInt(piecesKey) ?? 0;
    final needPieces = piecesNeededForLevel(level);
    final needCoins = upgradeCoinCost(level);
    if (pieces < needPieces) return false;
    if (!await PoolWalletService().spendCoins(needCoins)) return false;
    await prefs.setInt(piecesKey, pieces - needPieces);
    await prefs.setInt(_levelPrefix + cueId, level + 1);
    return true;
  }

  /// Collection Power of one collection: sum of the effective stats
  /// (Force + Aim + Spin + Time, level-adjusted) of its owned cues.
  static int powerOfCollection(
    PoolCueCollectionDef def,
    Set<String> ownedCues, {
    Map<String, int> levels = const <String, int>{},
  }) {
    var power = 0;
    for (final id in def.cueIds) {
      if (!ownedCues.contains(id)) continue;
      power += totalStats(poolCueById(id), levels[id] ?? 1);
    }
    return power;
  }

  /// Global cue Collection Power: sum over every owned cue's effective
  /// stats. (The profile's global power adds +10 per owned social
  /// item on top — see [PoolCollectionCompletion.collectionPower].)
  static int globalCuePower(
    Set<String> ownedCues, {
    Map<String, int> levels = const <String, int>{},
  }) {
    var power = 0;
    for (final cue in kPoolCues) {
      if (ownedCues.contains(cue.id)) {
        power += totalStats(cue, levels[cue.id] ?? 1);
      }
    }
    return power;
  }

  /// How many cues of [def] the player owns.
  static int ownedCount(PoolCueCollectionDef def, Set<String> ownedCues) =>
      def.cueIds.where(ownedCues.contains).length;

  /// True when the collection's mission is complete (owned >= target).
  static bool missionComplete(
    PoolCueCollectionDef def,
    Set<String> ownedCues,
  ) =>
      ownedCount(def, ownedCues) >= def.missionTarget;

  /// Mission reward already claimed for [collectionId].
  static Future<bool> missionClaimed(String collectionId) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_missionClaimedKey) ?? const <String>[])
        .contains(collectionId);
  }

  /// Claims a completed collection mission: pays its coins once.
  /// Returns the coins paid (0 when not complete or already claimed).
  /// Callers show the "Collection missions unlocked!" toast when this
  /// returns > 0 for a mission that has just become complete.
  static Future<int> claimMissionReward(
    String collectionId,
    Set<String> ownedCues,
  ) async {
    final def = poolCueCollectionById(collectionId);
    if (def == null) return 0;
    if (!missionComplete(def, ownedCues)) return 0;
    final prefs = await SharedPreferences.getInstance();
    final claimed =
        prefs.getStringList(_missionClaimedKey)?.toSet() ?? <String>{};
    if (claimed.contains(collectionId)) return 0;
    claimed.add(collectionId);
    await prefs.setStringList(_missionClaimedKey, claimed.toList());
    await PoolWalletService().addCoins(def.missionRewardCoins);
    return def.missionRewardCoins;
  }

  // --- Search / sort (pure, tested) -----------------------------------

  /// Cues whose English / Arabic name or id contains [query]
  /// (case-insensitive). An empty query returns [cues] unchanged.
  static List<PoolCue> search(List<PoolCue> cues, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return List<PoolCue>.from(cues);
    return cues
        .where(
          (c) =>
              c.name.toLowerCase().contains(q) ||
              c.nameAr.contains(query.trim()) ||
              c.id.toLowerCase().contains(q),
        )
        .toList();
  }

  /// Sorts [cues] for the cues screen.
  /// - [PoolCueSort.byStats]: highest total effective stats first.
  /// - [PoolCueSort.upgradableFirst]: cues that can upgrade right now
  ///   first, then owned, then unowned; stats desc inside each group.
  /// - [PoolCueSort.byName]: English name A–Z.
  static List<PoolCue> sort(
    List<PoolCue> cues,
    PoolCueSort sort, {
    required Set<String> owned,
    Map<String, int> levels = const <String, int>{},
    Map<String, int> pieces = const <String, int>{},
  }) {
    final sorted = List<PoolCue>.from(cues);
    int statsOf(PoolCue c) => totalStats(c, levels[c.id] ?? 1);
    bool upgradable(PoolCue c) {
      if (!owned.contains(c.id)) return false;
      final level = levels[c.id] ?? 1;
      if (level >= maxLevel) return false;
      return (pieces[c.id] ?? 0) >= piecesNeededForLevel(level);
    }

    switch (sort) {
      case PoolCueSort.byStats:
        sorted.sort((a, b) => statsOf(b).compareTo(statsOf(a)));
      case PoolCueSort.upgradableFirst:
        sorted.sort((a, b) {
          int rank(PoolCue c) =>
              upgradable(c) ? 2 : (owned.contains(c.id) ? 1 : 0);
          final byRank = rank(b).compareTo(rank(a));
          if (byRank != 0) return byRank;
          return statsOf(b).compareTo(statsOf(a));
        });
      case PoolCueSort.byName:
        sorted.sort((a, b) => a.name.compareTo(b.name));
    }
    return sorted;
  }
}

/// Cue charges: each cue has 5 charges, 1 recharges every 30 min.
/// Playing a match consumes one charge of the equipped cue.
///
/// Storage: `pool_cue_charges_<id>` (count at [timestamp]) +
/// `pool_cue_charges_ts_<id>` (ms since epoch of the last update).
/// The timer keeps running while the count is below max, so partial
/// progress is never lost.
class PoolCueCharges {
  static const int maxCharges = 5;

  /// Minutes for one charge to recharge.
  static const int rechargeMinutes = 30;

  /// Coins to refill one missing charge.
  static const int refillCoinCostPerCharge = 100;

  static const _countPrefix = 'pool_cue_charges_';
  static const _tsPrefix = 'pool_cue_charges_ts_';
  static const _autoKey = 'pool_cue_auto_recharge';

  static int get rechargeMillis => rechargeMinutes * 60 * 1000;

  /// Pure regen math: charges held after [nowMs], starting from
  /// [stored] charges at [storedTsMs].
  static int chargesAfter({
    required int stored,
    required int storedTsMs,
    required int nowMs,
  }) {
    if (stored >= maxCharges) return maxCharges;
    final elapsed = nowMs - storedTsMs;
    if (elapsed <= 0) return stored.clamp(0, maxCharges);
    return (stored + elapsed ~/ rechargeMillis).clamp(0, maxCharges);
  }

  /// Pure math: ms until the next charge arrives (0 when full).
  static int millisToNextCharge({
    required int stored,
    required int storedTsMs,
    required int nowMs,
  }) {
    if (stored >= maxCharges) return 0;
    final elapsed = nowMs - storedTsMs;
    if (elapsed < 0) return rechargeMillis;
    return rechargeMillis - (elapsed % rechargeMillis);
  }

  /// Current charges of [cueId] (regen applied, persisted).
  static Future<int> chargesOf(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final stored = prefs.getInt(_countPrefix + cueId) ?? maxCharges;
    final ts = prefs.getInt(_tsPrefix + cueId) ?? now;
    final current = chargesAfter(stored: stored, storedTsMs: ts, nowMs: now);
    if (current != stored) {
      // Persist the regen, keeping the remainder of the running timer.
      final regenerated = current - stored;
      await prefs.setInt(_countPrefix + cueId, current);
      await prefs.setInt(
        _tsPrefix + cueId,
        ts + regenerated * rechargeMillis,
      );
    }
    return current;
  }

  /// Ms until [cueId] gains its next charge (0 when full).
  static Future<int> millisToNext(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final stored = prefs.getInt(_countPrefix + cueId) ?? maxCharges;
    final ts = prefs.getInt(_tsPrefix + cueId) ?? now;
    return millisToNextCharge(
      stored: stored,
      storedTsMs: ts,
      nowMs: now,
    );
  }

  /// Consumes one charge of [cueId]. Returns false when empty.
  static Future<bool> consume(String cueId) async {
    final current = await chargesOf(cueId);
    if (current <= 0) return false;
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final wasFull = current >= maxCharges;
    await prefs.setInt(_countPrefix + cueId, current - 1);
    if (wasFull) {
      // The timer starts now (it was not running while full).
      await prefs.setInt(_tsPrefix + cueId, now);
    }
    return true;
  }

  /// Consumes one charge of the equipped cue. When it is empty and
  /// Auto-Recharge is on, refills it with coins first. Returns false
  /// when the cue is empty and cannot be refilled — the match screen
  /// shows "out of charges" then (never starts a match on 0 charges).
  static Future<bool> consumeEquipped() async {
    final equipped = await PoolCueOwnership().equippedId();
    if (await consume(equipped)) return true;
    if (!await autoRechargeEnabled()) return false;
    if (!await refillWithCoins(equipped)) return false;
    return consume(equipped);
  }

  /// Refills [cueId] to full with coins (100 per missing charge).
  /// Returns false when the balance is too low.
  static Future<bool> refillWithCoins(String cueId) async {
    final current = await chargesOf(cueId);
    final missing = maxCharges - current;
    if (missing <= 0) return true;
    final cost = missing * refillCoinCostPerCharge;
    if (!await PoolWalletService().spendCoins(cost)) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_countPrefix + cueId, maxCharges);
    await prefs.setInt(
      _tsPrefix + cueId,
      DateTime.now().millisecondsSinceEpoch,
    );
    return true;
  }

  /// Auto-Recharge: when ON, an empty equipped cue is refilled with
  /// coins automatically at match start instead of blocking the match.
  static Future<bool> autoRechargeEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoKey) ?? false;
  }

  static Future<void> setAutoRecharge(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoKey, value);
  }
}
