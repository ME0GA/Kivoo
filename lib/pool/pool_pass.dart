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
///
/// Premium gives TWO rewards per level, like the video (a main reward
/// plus a bonus: avatars, chat packs, frames, holiday tokens or extra
/// coins). After level 36 there is one final segment: 1,500 more Pool
/// Points for the grand prize (the Kivoo Gold cue + Diamond avatar +
/// Royal frame).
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
  static const _finalClaimedKey = 'pool_pass_final_claimed';
  static const _promoShownKey = 'pool_pass_promo_shown_season';

  /// Points needed for one level.
  static const int pointsPerLevel = 200;

  /// Levels in a season.
  static const int levelCount = 36;

  /// Points for the final segment after level 36 (the video's
  /// "0/1500" segment).
  static const int finalSegmentPoints = 1500;

  /// Total points to finish everything (36 levels + final segment).
  static const int maxPoints = levelCount * pointsPerLevel + finalSegmentPoints;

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

  /// Points banked into the final segment (0 until level 36 is done,
  /// then 0..[finalSegmentPoints]).
  static int pointsIntoFinalSegment(int points) {
    final into = points - levelCount * pointsPerLevel;
    return into.clamp(0, finalSegmentPoints);
  }

  /// True when the final segment is fully filled (1,500 points past
  /// level 36).
  static bool finalSegmentReached(int points) =>
      points >= levelCount * pointsPerLevel + finalSegmentPoints;

  /// The grand prize at the end of the final segment.
  static List<PoolPassReward> finalSegmentRewards() =>
      const <PoolPassReward>[
        PoolPassReward.cue('kivoo_gold'),
        PoolPassReward.avatar('diamond'),
        PoolPassReward.frame('royal'),
      ];

  /// Reward for [level] on the free track. Deterministic, so the screen
  /// and the tests always agree.
  static PoolPassReward freeRewardForLevel(int level) {
    if (level == levelCount) {
      return const PoolPassReward.coins(10000);
    }
    // Social + token rewards sprinkled through the free track, like
    // the video (avatars, frames, chat packs, holiday tokens).
    switch (level) {
      case 5:
        return const PoolPassReward.tokens(5);
      case 8:
        return const PoolPassReward.avatar('shark');
      case 14:
        return const PoolPassReward.tokens(10);
      case 16:
        return const PoolPassReward.frame('gold');
      case 20:
        return const PoolPassReward.chatPack('taunt');
      case 26:
        return const PoolPassReward.avatar('lion');
      case 32:
        return const PoolPassReward.frame('neon');
      case 34:
        return const PoolPassReward.tokens(15);
    }
    if (level % 12 == 0) return const PoolPassReward.cash(15);
    if (level % 6 == 0) return const PoolPassReward.box('gold');
    if (level % 3 == 0) return const PoolPassReward.box('silver');
    return PoolPassReward.coins(300 + (level % 5) * 100);
  }

  /// BOTH rewards for [level] on the premium track: a main reward plus
  /// a bonus reward, like the video (premium shows 2 rewards/level).
  static List<PoolPassReward> premiumRewardsForLevel(int level) {
    if (level == levelCount) {
      return const <PoolPassReward>[
        PoolPassReward.cue('neon_nights'),
        PoolPassReward.coins(5000),
      ];
    }
    final PoolPassReward main;
    if (level % 9 == 0) {
      main = const PoolPassReward.cash(40);
    } else if (level % 6 == 0) {
      main = const PoolPassReward.box('kivoo');
    } else if (level % 4 == 0) {
      // Holiday tokens: Kivoo has no emote inventory (yet), so the
      // seasonal-token reward stands in for the video's emote slot —
      // unlike an emote id, tokens are actually granted on claim
      // (see _grantRewards on the pass screen).
      main = const PoolPassReward.tokens(10);
    } else if (level % 2 == 0) {
      main = const PoolPassReward.box('gold');
    } else {
      main = PoolPassReward.coins(800 + (level % 4) * 200);
    }
    return <PoolPassReward>[main, _premiumBonusForLevel(level)];
  }

  /// The premium bonus reward for a level: rotates avatars, frames,
  /// chat packs, holiday tokens and extra coins.
  static PoolPassReward _premiumBonusForLevel(int level) {
    const avatars = <String>[
      'shark',
      'lion',
      'panda',
      'fox',
      'robot',
      'ghost',
      'king',
      'alien',
      'fire',
      'neon',
    ];
    const frames = <String>['gold', 'neon', 'fire', 'ice', 'royal'];
    const chats = <String>['taunt', 'kivoo'];
    switch (level % 5) {
      case 0:
        return PoolPassReward.avatar(avatars[(level ~/ 5 - 1) % avatars.length]);
      case 1:
        return PoolPassReward.frame(frames[(level ~/ 5) % frames.length]);
      case 2:
        return PoolPassReward.chatPack(chats[(level ~/ 5) % chats.length]);
      case 3:
        return const PoolPassReward.tokens(5);
      default:
        return const PoolPassReward.coins(1000);
    }
  }

  /// The FIRST (main) premium reward for [level]. Kept for callers
  /// that only show one icon — the screen claims the full list from
  /// [premiumRewardsForLevel].
  static PoolPassReward premiumRewardForLevel(int level) =>
      premiumRewardsForLevel(level).first;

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

  Future<bool> finalSegmentClaimed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_finalClaimedKey) ?? false;
  }

  /// True when the full-screen premium promo popup was already shown
  /// this season (so it pops once per season, not on every visit).
  Future<bool> promoShownThisSeason() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_promoShownKey) == (prefs.getInt(_seasonKey) ?? 1);
  }

  Future<void> markPromoShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_promoShownKey, prefs.getInt(_seasonKey) ?? 1);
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

  /// Claims the rewards for [level] on one track. Returns the granted
  /// rewards (premium claims grant BOTH rewards of the level), or an
  /// empty list when the level is not reached yet / already claimed /
  /// the track needs premium.
  Future<List<PoolPassReward>> claim({
    required int level,
    required bool premium,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final pts = prefs.getInt(_pointsKey) ?? 0;
    if (levelForPoints(pts) < level) return const <PoolPassReward>[];
    if (premium && !(prefs.getBool(_premiumKey) ?? false)) {
      return const <PoolPassReward>[];
    }
    final key = premium ? _premiumClaimedKey : _freeClaimedKey;
    final claimed = _toIntSet(prefs.getStringList(key));
    if (claimed.contains(level)) return const <PoolPassReward>[];
    claimed.add(level);
    await prefs.setStringList(
      key,
      claimed.map((e) => e.toString()).toList(),
    );
    return premium
        ? premiumRewardsForLevel(level)
        : <PoolPassReward>[freeRewardForLevel(level)];
  }

  /// Claims the final-segment grand prize. Returns the rewards, or an
  /// empty list when the segment is not full yet / already claimed.
  /// The grand prize is on the FREE track (everyone who fills the
  /// segment gets it).
  Future<List<PoolPassReward>> claimFinalSegment() async {
    final prefs = await SharedPreferences.getInstance();
    final pts = prefs.getInt(_pointsKey) ?? 0;
    if (!finalSegmentReached(pts)) return const <PoolPassReward>[];
    if (prefs.getBool(_finalClaimedKey) ?? false) {
      return const <PoolPassReward>[];
    }
    await prefs.setBool(_finalClaimedKey, true);
    return finalSegmentRewards();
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
    await prefs.remove(_finalClaimedKey);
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

  /// Buys the past season's premium rewards (BOTH premium rewards of
  /// the levels the player reached last season). The caller pays first
  /// — real money through the store on the pass screen, or the legacy
  /// cash price from the hub popup — this only marks it bought and
  /// returns the rewards to grant.
  Future<List<PoolPassReward>> buyPastSeasonRewards(int reachedLevel) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await pastOfferAvailable()) return const <PoolPassReward>[];
    await prefs.setBool(_pastOfferBoughtKey, true);
    await prefs.setBool(_pastOfferKey, false);
    return <PoolPassReward>[
      for (var l = 1; l <= reachedLevel.clamp(1, levelCount); l++)
        ...premiumRewardsForLevel(l),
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
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.cash(this.cash)
      : coins = 0,
        boxId = null,
        cueId = null,
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.box(this.boxId)
      : coins = 0,
        cash = 0,
        cueId = null,
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.cue(this.cueId)
      : coins = 0,
        cash = 0,
        boxId = null,
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.emote(this.emoteId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.avatar(this.avatarId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        emoteId = null,
        chatPackId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.chatPack(this.chatPackId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        emoteId = null,
        avatarId = null,
        frameId = null,
        tokens = 0;

  const PoolPassReward.frame(this.frameId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        tokens = 0;

  const PoolPassReward.tokens(this.tokens)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        emoteId = null,
        avatarId = null,
        chatPackId = null,
        frameId = null;

  final int coins;
  final int cash;
  final String? boxId;
  final String? cueId;
  final String? emoteId;
  final String? avatarId;
  final String? chatPackId;
  final String? frameId;
  final int tokens;

  String get kind {
    if (coins > 0) return 'coins';
    if (cash > 0) return 'cash';
    if (boxId != null) return 'box';
    if (cueId != null) return 'cue';
    if (avatarId != null) return 'avatar';
    if (chatPackId != null) return 'chatPack';
    if (frameId != null) return 'frame';
    if (tokens > 0) return 'tokens';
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
      case 'avatar':
        return 'Avatar';
      case 'chatPack':
        return 'Chat Pack';
      case 'frame':
        return 'Frame';
      case 'tokens':
        return '$tokens 🎟️';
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
