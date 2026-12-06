import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import 'pool_cues.dart';
import 'pool_leaderboard.dart';

/// Victory Boxes (stage 2, LOCAL ONLY).
///
/// Boxes are earned from Pool Pass rewards, Daily Missions (mission box),
/// Trophy Road milestones and the Shop. The hub has 3 slots: a box sits
/// in a slot while it unlocks (real time), then opens. Opening rolls
/// coins, and sometimes cash, a cue, cue pieces, holiday tokens — and
/// rarely a LEGENDARY roll (double coins + a full cue).
///
/// Box tiers (original Kivoo names, same structure as the video):
/// Wooden 1h, Bronze 3h, Silver 4h, Gold 12h, Kivoo 24h.
/// Instant open costs cash. Premium Pool Pass holders unlock 2x
/// faster. The player's league adds a flat bonus to every box
/// ([PoolLeagueBonus.extraBoxReward]).
class PoolBoxDef {
  const PoolBoxDef({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.unlock,
    required this.instantCash,
    required this.minCoins,
    required this.maxCoins,
    required this.cashChance,
    required this.cueChance,
    required this.legendaryChance,
    required this.pieceChance,
    required this.tokenMin,
    required this.tokenMax,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final Duration unlock;
  final int instantCash;
  final int minCoins;
  final int maxCoins;

  /// Chance the box also pays cash (1–5).
  final double cashChance;

  /// Chance the box also grants a random owned-able cue.
  final double cueChance;

  /// Chance of a LEGENDARY roll: double coins + a full cue.
  final double legendaryChance;

  /// Chance the box also grants cue pieces (for cue upgrades).
  final double pieceChance;

  /// Holiday tokens rolled (min..max, inclusive).
  final int tokenMin;
  final int tokenMax;
}

const List<PoolBoxDef> kPoolBoxDefs = <PoolBoxDef>[
  PoolBoxDef(
    id: 'wooden',
    nameEn: 'Wooden Box',
    nameAr: 'صندوق خشب',
    unlock: Duration(hours: 1),
    instantCash: 10,
    minCoins: 400,
    maxCoins: 800,
    cashChance: 0.10,
    cueChance: 0.05,
    legendaryChance: 0.01,
    pieceChance: 0.10,
    tokenMin: 0,
    tokenMax: 1,
  ),
  PoolBoxDef(
    id: 'bronze',
    nameEn: 'Bronze Box',
    nameAr: 'صندوق برونزي',
    unlock: Duration(hours: 3),
    instantCash: 18,
    minCoins: 800,
    maxCoins: 1500,
    cashChance: 0.15,
    cueChance: 0.08,
    legendaryChance: 0.02,
    pieceChance: 0.15,
    tokenMin: 1,
    tokenMax: 2,
  ),
  PoolBoxDef(
    id: 'silver',
    nameEn: 'Silver Box',
    nameAr: 'صندوق فضي',
    unlock: Duration(hours: 4),
    instantCash: 25,
    minCoins: 1200,
    maxCoins: 2200,
    cashChance: 0.20,
    cueChance: 0.12,
    legendaryChance: 0.02,
    pieceChance: 0.20,
    tokenMin: 1,
    tokenMax: 3,
  ),
  PoolBoxDef(
    id: 'gold',
    nameEn: 'Gold Box',
    nameAr: 'صندوق ذهبي',
    unlock: Duration(hours: 12),
    instantCash: 50,
    minCoins: 3000,
    maxCoins: 6000,
    cashChance: 0.35,
    cueChance: 0.25,
    legendaryChance: 0.03,
    pieceChance: 0.30,
    tokenMin: 2,
    tokenMax: 5,
  ),
  PoolBoxDef(
    id: 'kivoo',
    nameEn: 'Kivoo Box',
    nameAr: 'صندوق كيفو',
    unlock: Duration(hours: 24),
    instantCash: 100,
    minCoins: 8000,
    maxCoins: 15000,
    cashChance: 0.60,
    cueChance: 0.50,
    legendaryChance: 0.05,
    pieceChance: 0.45,
    tokenMin: 4,
    tokenMax: 8,
  ),
];

PoolBoxDef poolBoxDefById(String id) {
  for (final def in kPoolBoxDefs) {
    if (def.id == id) return def;
  }
  return kPoolBoxDefs.first;
}

/// Short label for the hub slot card: the instant-open price, so the
/// player sees it without opening the sheet first.
String poolBoxInstantOpenLabel(PoolBoxDef def) =>
    '⚡ ${def.instantCash} 💎';

/// Surprise Boxes (video 2 shop): bought with pool cash, each one
/// grants a random cue of its rarity tier (BUY 3 grants 3). An
/// already-owned cue pays 500 coins instead — same rule as
/// [PoolProgress.grantReward] (the shop grants through that helper).
enum PoolSurpriseBoxTier { rare, epic, legendary }

class PoolSurpriseBoxDef {
  const PoolSurpriseBoxDef({
    required this.id,
    required this.tier,
    required this.nameEn,
    required this.nameAr,
    required this.taglineEn,
    required this.taglineAr,
    required this.buy1Cash,
    required this.buy3Cash,
  });

  final String id;
  final PoolSurpriseBoxTier tier;
  final String nameEn;
  final String nameAr;
  final String taglineEn;
  final String taglineAr;

  /// Cash price for one box / for three boxes.
  final int buy1Cash;
  final int buy3Cash;

  PoolCueRarity get rarity => switch (tier) {
        PoolSurpriseBoxTier.rare => PoolCueRarity.rare,
        PoolSurpriseBoxTier.epic => PoolCueRarity.epic,
        PoolSurpriseBoxTier.legendary => PoolCueRarity.legendary,
      };
}

/// Cash prices read from the video frames (BUY 1 / BUY 3).
const List<PoolSurpriseBoxDef> kPoolSurpriseBoxDefs =
    <PoolSurpriseBoxDef>[
  PoolSurpriseBoxDef(
    id: 'surprise_rare',
    tier: PoolSurpriseBoxTier.rare,
    nameEn: 'Rare Box',
    nameAr: 'صندوق نادر',
    taglineEn: 'Get Rare Cues with 1 perk!',
    taglineAr: 'اكسب عصاية نادرة بميزة واحدة!',
    buy1Cash: 5,
    buy3Cash: 14,
  ),
  PoolSurpriseBoxDef(
    id: 'surprise_epic',
    tier: PoolSurpriseBoxTier.epic,
    nameEn: 'Epic Box',
    nameAr: 'صندوق ملحمي',
    taglineEn: 'Get Epic Cues with 2 perks!',
    taglineAr: 'اكسب عصاية ملحمية بميزتين!',
    buy1Cash: 16,
    buy3Cash: 44,
  ),
  PoolSurpriseBoxDef(
    id: 'surprise_legendary',
    tier: PoolSurpriseBoxTier.legendary,
    nameEn: 'Legendary Box',
    nameAr: 'صندوق أسطوري',
    taglineEn: 'Get Legendary Cues with 3 perks!',
    taglineAr: 'اكسب عصاية أسطورية بـ 3 مميزات!',
    buy1Cash: 33,
    buy3Cash: 89,
  ),
];

PoolSurpriseBoxDef poolSurpriseBoxDefById(String id) {
  for (final def in kPoolSurpriseBoxDefs) {
    if (def.id == id) return def;
  }
  return kPoolSurpriseBoxDefs.first;
}

/// Cue pieces rolled from a box (for cue upgrades).
class PoolBoxCuePieces {
  const PoolBoxCuePieces({required this.cueId, required this.count});

  final String cueId;
  final int count;
}

/// What opening a box paid out.
class PoolBoxReward {
  const PoolBoxReward({
    required this.coins,
    this.cash = 0,
    this.cueId,
    this.cuePieces,
    this.tokens = 0,
    this.legendary = false,
  });

  final int coins;
  final int cash;
  final String? cueId;

  /// Cue pieces (upgrade material), if any rolled.
  final PoolBoxCuePieces? cuePieces;

  /// Holiday tokens, if any rolled.
  final int tokens;

  /// True when this was a rare LEGENDARY roll (double coins + a cue).
  final bool legendary;
}

/// One of the 3 hub slots. `boxId` is null when the slot is empty.
class PoolBoxSlot {
  const PoolBoxSlot({this.boxId, this.unlockEndsAtMs});

  final String? boxId;
  final int? unlockEndsAtMs;

  bool get isEmpty => boxId == null;

  bool get isReady =>
      boxId != null &&
      unlockEndsAtMs != null &&
      DateTime.now().millisecondsSinceEpoch >= unlockEndsAtMs!;

  Duration get remaining {
    if (unlockEndsAtMs == null) return Duration.zero;
    final ms = unlockEndsAtMs! - DateTime.now().millisecondsSinceEpoch;
    return ms <= 0 ? Duration.zero : Duration(milliseconds: ms);
  }
}

class PoolBoxesService {
  static const _slotPrefix = 'pool_box_slot_';
  static const int slotCount = 3;

  /// Real unlock time for a box: premium Pool Pass holders unlock
  /// 2x faster (half the time).
  static Duration effectiveUnlock(PoolBoxDef def, {bool premium = false}) =>
      premium ? def.unlock ~/ 2 : def.unlock;

  Future<List<PoolBoxSlot>> slots() async {
    final prefs = await SharedPreferences.getInstance();
    return <PoolBoxSlot>[
      for (var i = 0; i < slotCount; i++)
        PoolBoxSlot(
          boxId: prefs.getString(_slotPrefix + '${i}_box'),
          unlockEndsAtMs: prefs.getInt(_slotPrefix + '${i}_ends'),
        ),
    ];
  }

  /// Puts [boxId] into the first empty slot and starts its timer.
  /// Premium pass holders unlock 2x faster. Returns the slot index,
  /// or -1 when every slot is busy.
  Future<int> addBox(String boxId, {bool premium = false}) async {
    final prefs = await SharedPreferences.getInstance();
    final def = poolBoxDefById(boxId);
    for (var i = 0; i < slotCount; i++) {
      if (prefs.getString(_slotPrefix + '${i}_box') == null) {
        await prefs.setString(_slotPrefix + '${i}_box', boxId);
        await prefs.setInt(
          _slotPrefix + '${i}_ends',
          DateTime.now()
              .add(effectiveUnlock(def, premium: premium))
              .millisecondsSinceEpoch,
        );
        return i;
      }
    }
    return -1;
  }

  /// Opens the box in [slot]: rolls the reward, clears the slot.
  /// Returns null when the slot is empty or still locked (use
  /// [instantOpen] to skip the wait).
  Future<PoolBoxReward?> openSlot(int slot) async {
    final prefs = await SharedPreferences.getInstance();
    final boxId = prefs.getString(_slotPrefix + '${slot}_box');
    final ends = prefs.getInt(_slotPrefix + '${slot}_ends');
    if (boxId == null || ends == null) return null;
    if (DateTime.now().millisecondsSinceEpoch < ends) return null;
    final reward = rollReward(poolBoxDefById(boxId));
    await prefs.remove(_slotPrefix + '${slot}_box');
    await prefs.remove(_slotPrefix + '${slot}_ends');
    return reward;
  }

  /// Instant-opens the box in [slot] (caller pays the cash first).
  Future<PoolBoxReward?> instantOpen(int slot) async {
    final prefs = await SharedPreferences.getInstance();
    final boxId = prefs.getString(_slotPrefix + '${slot}_box');
    if (boxId == null) return null;
    final reward = rollReward(poolBoxDefById(boxId));
    await prefs.remove(_slotPrefix + '${slot}_box');
    await prefs.remove(_slotPrefix + '${slot}_ends');
    return reward;
  }

  /// Grants every part of a rolled box reward. Pure function — easy to test, and the screen
  /// grants the coins/cash/cue/pieces/tokens through the wallet, cue
  /// and progress services. League perks apply: coin payouts are
  /// multiplied by [PoolLeagueBonus.coinMultiplier], and the league's
  /// [PoolLeagueBonus.extraBoxReward] adds that many EXTRA bonus rolls
  /// (each re-rolls cash / cue / pieces / tokens).
  static PoolBoxReward rollReward(PoolBoxDef def, {math.Random? random}) {
    final rng = random ?? math.Random();
    final mult = PoolLeagueBonus.coinMultiplier;
    var coins =
        ((def.minCoins + rng.nextInt(def.maxCoins - def.minCoins + 1)) *
                mult)
            .round();
    var cash = 0;
    if (rng.nextDouble() < def.cashChance) {
      cash = 1 + rng.nextInt(5);
    }
    String? cueId;
    if (rng.nextDouble() < def.cueChance) {
      cueId = _boxCuePool[rng.nextInt(_boxCuePool.length)];
    }
    PoolBoxCuePieces? pieces;
    if (rng.nextDouble() < def.pieceChance) {
      pieces = PoolBoxCuePieces(
        cueId: _boxCuePool[rng.nextInt(_boxCuePool.length)],
        count: 1 + rng.nextInt(3),
      );
    }
    var tokens = def.tokenMax <= def.tokenMin
        ? def.tokenMin
        : def.tokenMin + rng.nextInt(def.tokenMax - def.tokenMin + 1);
    // League perk: extra reward rolls (Silver/Gold +1, Platinum +2).
    for (var i = 0; i < PoolLeagueBonus.extraBoxReward; i++) {
      if (rng.nextDouble() < def.cashChance) {
        cash += 1 + rng.nextInt(5);
      }
      if (cueId == null && rng.nextDouble() < def.cueChance) {
        cueId = _boxCuePool[rng.nextInt(_boxCuePool.length)];
      }
      if (rng.nextDouble() < def.pieceChance) {
        final extra = PoolBoxCuePieces(
          cueId: _boxCuePool[rng.nextInt(_boxCuePool.length)],
          count: 1 + rng.nextInt(3),
        );
        pieces = pieces == null
            ? extra
            : PoolBoxCuePieces(
                cueId: pieces.cueId,
                count: pieces.count + extra.count,
              );
      }
      tokens += def.tokenMax <= def.tokenMin
          ? def.tokenMin
          : def.tokenMin + rng.nextInt(def.tokenMax - def.tokenMin + 1);
    }
    // LEGENDARY roll: double coins + a full cue, on top of the rest.
    var legendary = false;
    if (rng.nextDouble() < def.legendaryChance) {
      legendary = true;
      coins *= 2;
      cueId ??= _boxCuePool[rng.nextInt(_boxCuePool.length)];
    }
    return PoolBoxReward(
      coins: coins,
      cash: cash,
      cueId: cueId,
      cuePieces: pieces,
      tokens: tokens,
      legendary: legendary,
    );
  }

  /// Rolls [count] Surprise Box cues of [tier]'s rarity. Pure
  /// function — the shop spends the cash first, then grants each id
  /// through [PoolProgress.grantReward] (duplicate → 500 coins).
  /// With replacement: the same cue can roll twice in a BUY 3.
  static List<String> rollSurpriseBox(
    PoolSurpriseBoxTier tier, {
    int count = 1,
    math.Random? random,
  }) {
    final rng = random ?? math.Random();
    final pool = PoolCueOwnership.byRarity(
      switch (tier) {
        PoolSurpriseBoxTier.rare => PoolCueRarity.rare,
        PoolSurpriseBoxTier.epic => PoolCueRarity.epic,
        PoolSurpriseBoxTier.legendary => PoolCueRarity.legendary,
      },
    );
    if (pool.isEmpty) return const <String>[];
    return <String>[
      for (var i = 0; i < count; i++) pool[rng.nextInt(pool.length)].id,
    ];
  }

  /// Cues a box can grant (must exist in the cue catalog).
  static const List<String> _boxCuePool = <String>[
    'violet',
    'emerald',
    'neon_nights',
    'gold_rush',
    'ocean',
    'shadow',
  ];
}
