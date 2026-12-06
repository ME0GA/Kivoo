import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

/// The Pool Pass (season pass, stage 2, LOCAL ONLY — same reason as
/// [PoolWalletService]: the pool economy is local until the server-side
/// economy lands with Blaze).
///
/// One season: an ORIGINAL Kivoo theme — "Neon Nights" (ليالي النيون).
/// Never "The Naughty List" or any other Miniclip season name. A season
/// lasts 28 days from the player's first pool launch, then rolls over:
/// unclaimed rewards are shown once, the player may buy the past
/// season's premium rewards, and a fresh season starts.
///
/// Two tracks, like the video: a FREE track (top row, everyone) and a
/// PREMIUM Pool Pass track (bottom row, bought once per season with
/// REAL MONEY through the store — the old cash price was removed).
/// 36 levels, 200 Pool Points per level. Points come from Daily
/// Missions and winning matches (see [PoolProgress]).
class PoolPassService {
  static const _seasonKey = 'pool_pass_season';
  static const _pointsKey = 'pool_pass_points';
  static const _premiumKey = 'pool_pass_premium';
  static const _freeClaimedKey = 'pool_pass_free_claimed';
  static const _premiumClaimedKey = 'pool_pass_premium_claimed';
  static const _seasonStartKey = 'pool_pass_season_start_ms';
  static const _pastOfferKey = 'pool_pass_past_offer_available';
  static const _pastOfferBoughtKey = 'pool_pass_past_offer_bought';
  static const _pastOfferLevelKey = 'pool_pass_past_offer_level';

  /// Points needed for one level.
  static const int pointsPerLevel = 200;

  /// Levels in a season.
  static const int levelCount = 36;

  /// Season length.
  static const Duration seasonLength = Duration(days: 28);

  /// LEGACY cash prices — the cash buy path was REMOVED (worker C):
  /// the premium pass and the past-season offer are now REAL-MONEY
  /// only, bought through [PoolStoreService] (kPoolPassProduct /
  /// kPoolPassDealProduct / kPoolPastSeasonProduct, EGP). These consts
  /// stay only so the hub's season-change popup (worker A owns that
  /// file) still compiles — that popup still charges cash and needs a
  /// follow-up edit to buy through the store instead. Do not use them
  /// for any new buy button.
  static const int premiumPriceCash = 200;

  /// LEGACY — see [premiumPriceCash].
  static const int pastSeasonPriceCash = 150;

  /// The current season. The id increments on every rollover; the theme
  /// name is fixed for now (a future season can rotate it).
  static const String seasonId = 'neon-nights';
  static const String seasonName = 'Neon Nights';
  static const String seasonNameAr = 'ليالي النيون';

  /// Level (1-based) for a Pool Points total. Capped at [levelCount].
  static int levelForPoints(int points) =>
      (points ~/ pointsPerLevel + 1).clamp(1, levelCount);

  /// Points already banked inside the current level.
  static int pointsIntoLevel(int points) =>
      (points % pointsPerLevel).clamp(0, pointsPerLevel - 1);

  /// Reward for [level] on the free track. Deterministic, so the screen
  /// and the tests always agree.
  static PoolPassReward freeRewardForLevel(int level) {
    if (level == levelCount) {
      return const PoolPassReward.coins(10000);
    }
    if (level % 12 == 0) return const PoolPassReward.cash(15);
    if (level % 6 == 0) return const PoolPassReward.box('gold');
    if (level % 3 == 0) return const PoolPassReward.box('silver');
    return PoolPassReward.coins(300 + (level % 5) * 100);
  }

  /// Reward for [level] on the premium track.
  static PoolPassReward premiumRewardForLevel(int level) {
    if (level == levelCount) {
      return const PoolPassReward.cue('neon_nights');
    }
    if (level % 9 == 0) return const PoolPassReward.cash(40);
    if (level % 6 == 0) return const PoolPassReward.box('kivoo');
    if (level % 4 == 0) return PoolPassReward.emote('neon_$level');
    if (level % 2 == 0) return const PoolPassReward.box('gold');
    return PoolPassReward.coins(800 + (level % 4) * 200);
  }

  Future<int> seasonNumber() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_seasonKey) ?? 1;
  }

  Future<int> points() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_pointsKey) ?? 0;
  }

  Future<bool> hasPremium() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_premiumKey) ?? false;
  }

  Future<Set<int>> freeClaimed() async {
    final prefs = await SharedPreferences.getInstance();
    return _toIntSet(prefs.getStringList(_freeClaimedKey));
  }

  Future<Set<int>> premiumClaimed() async {
    final prefs = await SharedPreferences.getInstance();
    return _toIntSet(prefs.getStringList(_premiumClaimedKey));
  }

  /// When this season ends (first launch + 28 days, stored so it never
  /// moves). Returns null before the first launch.
  Future<DateTime?> seasonEndsAt() async {
    final prefs = await SharedPreferences.getInstance();
    final startMs = prefs.getInt(_seasonStartKey);
    if (startMs == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(startMs).add(seasonLength);
  }

  /// Starts the season clock on first call (idempotent).
  Future<DateTime> ensureSeasonStarted() async {
    final prefs = await SharedPreferences.getInstance();
    var startMs = prefs.getInt(_seasonStartKey);
    if (startMs == null) {
      startMs = DateTime.now().millisecondsSinceEpoch;
      await prefs.setInt(_seasonStartKey, startMs);
    }
    return DateTime.fromMillisecondsSinceEpoch(startMs).add(seasonLength);
  }

  Future<int> addPoints(int amount) async {
    if (amount <= 0) return points();
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_pointsKey) ?? 0) + amount;
    await prefs.setInt(_pointsKey, total);
    return total;
  }

  Future<void> setPremium(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_premiumKey, value);
  }

  /// Claims the reward for [level] on one track. Returns the reward, or
  /// null when the level is not reached yet / already claimed / the
  /// track needs premium.
  Future<PoolPassReward?> claim({
    required int level,
    required bool premium,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final pts = prefs.getInt(_pointsKey) ?? 0;
    if (levelForPoints(pts) < level) return null;
    if (premium && !(prefs.getBool(_premiumKey) ?? false)) return null;
    final key = premium ? _premiumClaimedKey : _freeClaimedKey;
    final claimed = _toIntSet(prefs.getStringList(key));
    if (claimed.contains(level)) return null;
    claimed.add(level);
    await prefs.setStringList(
      key,
      claimed.map((e) => e.toString()).toList(),
    );
    return premium
        ? premiumRewardForLevel(level)
        : freeRewardForLevel(level);
  }

  /// Levels on [premium] track that are reached but unclaimed.
  Future<List<int>> unclaimedLevels({required bool premium}) async {
    final prefs = await SharedPreferences.getInstance();
    final pts = prefs.getInt(_pointsKey) ?? 0;
    final level = levelForPoints(pts);
    final claimed = _toIntSet(
      prefs.getStringList(premium ? _premiumClaimedKey : _freeClaimedKey),
    );
    final out = <int>[];
    for (var l = 1; l <= level; l++) {
      if (!claimed.contains(l)) out.add(l);
    }
    return out;
  }

  /// Rolls the season over when it ended. Returns the unclaimed free
  /// rewards of the finished season (so the UI can show them once), or
  /// null when the season is still running.
  Future<List<PoolPassReward>?> rolloverIfEnded() async {
    final prefs = await SharedPreferences.getInstance();
    final startMs = prefs.getInt(_seasonStartKey);
    if (startMs == null) return null;
    final endsAt =
        DateTime.fromMillisecondsSinceEpoch(startMs).add(seasonLength);
    if (DateTime.now().isBefore(endsAt)) return null;

    // Collect what the player never claimed on the free track.
    final pts = prefs.getInt(_pointsKey) ?? 0;
    final level = levelForPoints(pts);
    final claimed = _toIntSet(prefs.getStringList(_freeClaimedKey));
    final unclaimed = <PoolPassReward>[];
    for (var l = 1; l <= level; l++) {
      if (!claimed.contains(l)) unclaimed.add(freeRewardForLevel(l));
    }
    final hadPremium = prefs.getBool(_premiumKey) ?? false;

    // Fresh season: points + claims reset, clock restarts, season +1.
    await prefs.setInt(_seasonKey, (prefs.getInt(_seasonKey) ?? 1) + 1);
    await prefs.setInt(_pointsKey, 0);
    await prefs.setBool(_premiumKey, false);
    await prefs.remove(_freeClaimedKey);
    await prefs.remove(_premiumClaimedKey);
    await prefs.setInt(
      _seasonStartKey,
      DateTime.now().millisecondsSinceEpoch,
    );
    // The past-season premium offer exists only when the player had
    // premium last season (there is something to buy back).
    await prefs.setBool(_pastOfferKey, hadPremium);
    await prefs.setBool(_pastOfferBoughtKey, false);
    // Remember the level reached last season: the pass screen (which
    // buys the past-season offer with real money, after the rollover)
    // needs it to know which premium rewards to grant. The hub passes
    // its own levelBefore instead.
    await prefs.setInt(_pastOfferLevelKey, level);
    return unclaimed;
  }

  /// Level reached in the finished season, for the past-season offer
  /// (0 when there was no finished season). Set by [rolloverIfEnded].
  Future<int> pastOfferLevel() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_pastOfferLevelKey) ?? 0;
  }

  Future<bool> pastOfferAvailable() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getBool(_pastOfferKey) ?? false) &&
        !(prefs.getBool(_pastOfferBoughtKey) ?? false);
  }

  /// Buys the past season's premium rewards (the premium rewards of the
  /// levels the player reached last season). The caller pays first —
  /// real money through the store on the pass screen, or the legacy
  /// cash price from the hub popup — this only marks it bought and
  /// returns the rewards to grant.
  Future<List<PoolPassReward>> buyPastSeasonRewards(int reachedLevel) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await pastOfferAvailable()) return const <PoolPassReward>[];
    await prefs.setBool(_pastOfferBoughtKey, true);
    await prefs.setBool(_pastOfferKey, false);
    return <PoolPassReward>[
      for (var l = 1; l <= reachedLevel.clamp(1, levelCount); l++)
        premiumRewardForLevel(l),
    ];
  }

  static Set<int> _toIntSet(List<String>? raw) {
    if (raw == null) return <int>{};
    return raw.map(int.tryParse).whereType<int>().toSet();
  }

  /// Test/debug helper: how many points the next level still needs.
  static int pointsToNextLevel(int points) {
    final level = levelForPoints(points);
    if (level >= levelCount) return 0;
    return level * pointsPerLevel - points;
  }
}

/// One Pool Pass reward. Exactly one kind is set.
class PoolPassReward {
  const PoolPassReward.coins(this.coins)
      : cash = 0,
        boxId = null,
        cueId = null,
        emoteId = null;

  const PoolPassReward.cash(this.cash)
      : coins = 0,
        boxId = null,
        cueId = null,
        emoteId = null;

  const PoolPassReward.box(this.boxId)
      : coins = 0,
        cash = 0,
        cueId = null,
        emoteId = null;

  const PoolPassReward.cue(this.cueId)
      : coins = 0,
        cash = 0,
        boxId = null,
        emoteId = null;

  const PoolPassReward.emote(this.emoteId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null;

  final int coins;
  final int cash;
  final String? boxId;
  final String? cueId;
  final String? emoteId;

  String get kind {
    if (coins > 0) return 'coins';
    if (cash > 0) return 'cash';
    if (boxId != null) return 'box';
    if (cueId != null) return 'cue';
    return 'emote';
  }

  /// Short English label for the reward chip.
  String get label {
    switch (kind) {
      case 'coins':
        return '$coins 🪙';
      case 'cash':
        return '$cash 💎';
      case 'box':
        return 'Box';
      case 'cue':
        return 'Cue';
      default:
        return 'Emote';
    }
  }
}

/// Small helper the hub uses for the pass badge countdown.
String poolCountdownText(Duration remaining) {
  if (remaining.isNegative) return '0d 0h';
  final days = remaining.inDays;
  final hours = remaining.inHours % 24;
  if (days >= 7) {
    final weeks = days ~/ 7;
    return '${weeks}w ${days % 7}d';
  }
  if (days > 0) return '${days}d ${hours}h';
  final minutes = remaining.inMinutes % 60;
  if (hours > 0) return '${hours}h ${minutes}m';
  return '${math.max(remaining.inMinutes, 0)}m';
}
