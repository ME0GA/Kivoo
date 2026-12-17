import 'package:shared_preferences/shared_preferences.dart';

/// Leagues, trophies and the Trophy Road (stage 2, LOCAL ONLY).
///
/// Trophies come from vs-AI matches for now (win +30, loss −15, floor
/// 0); online 1v1 (stage 3) is what really moves the ladder. The
/// leaderboard itself is a LOCAL PREVIEW in stage 2: the ladder is
/// generated deterministically around the player's trophies, and the
/// Friends / Country / World tabs say so — the live ladder arrives with
/// the server in stage 3.
///
/// Leagues by trophies: Bronze 0–199, Silver 200–499, Gold 500–999,
/// Platinum 1000+. The video's promotion rule is kept as the long-term
/// goal: when the player's SEASON WINNINGS reach 3,000,000 coins, they
/// get the Platinum top prize (the Kivoo Gold cue + 100 cash).
class PoolLeague {
  const PoolLeague({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.minTrophies,
  });

  final String id;
  final String nameEn;
  final String nameAr;
  final int minTrophies;
}

const List<PoolLeague> kPoolLeagues = <PoolLeague>[
  PoolLeague(id: 'bronze', nameEn: 'Bronze', nameAr: 'برونزي', minTrophies: 0),
  PoolLeague(
    id: 'silver',
    nameEn: 'Silver',
    nameAr: 'فضي',
    minTrophies: 200,
  ),
  PoolLeague(id: 'gold', nameEn: 'Gold', nameAr: 'ذهبي', minTrophies: 500),
  PoolLeague(
    id: 'platinum',
    nameEn: 'Platinum',
    nameAr: 'بلاتيني',
    minTrophies: 1000,
  ),
];

PoolLeague poolLeagueForTrophies(int trophies) {
  var league = kPoolLeagues.first;
  for (final l in kPoolLeagues) {
    if (trophies >= l.minTrophies) league = l;
  }
  return league;
}

/// League perks (audit item 26 — V2 [01:36–02:12]).
///
/// The exact API other workers read: [coinMultiplier] and
/// [extraBoxReward] are synchronous getters backed by a cached league
/// id (the ladder's trophies live in SharedPreferences, which is
/// async). Call [refresh] once on hub/leaderboard load, or
/// [updateFromTrophies] after a match, to keep the cache current;
/// until then the getters report Bronze (×1.0 / +0).
///
/// Perks grow with league — the video's top end is "×2 coins, +2 in
/// boxes" (Platinum):
///
/// * Bronze ×1.0 / +0 — Gold ×1.5 / +1 — Platinum ×2.0 / +2.
/// * Silver ×1.25 / +1.
///
/// [coinMultiplier] multiplies coin payouts (match wins, boxes,
/// missions — the match/boxes workers apply it); [extraBoxReward]
/// is the number of EXTRA reward rolls a box grants.
class PoolLeagueBonus {
  static String _cachedLeagueId = 'bronze';

  /// Pure perk math (testable): coin multiplier for a league id.
  /// Unknown ids fall back to Bronze.
  static double coinMultiplierFor(String leagueId) {
    switch (leagueId) {
      case 'silver':
        return 1.25;
      case 'gold':
        return 1.5;
      case 'platinum':
        return 2.0;
      case 'bronze':
      default:
        return 1.0;
    }
  }

  /// Pure perk math (testable): extra box reward rolls for a league.
  static int extraBoxRewardFor(String leagueId) {
    switch (leagueId) {
      case 'silver':
        return 1;
      case 'gold':
        return 1;
      case 'platinum':
        return 2;
      case 'bronze':
      default:
        return 0;
    }
  }

  /// Short perks label for the UI, e.g. "×1.25 coins • +1 in boxes".
  static String perksLabelFor(String leagueId) {
    final mult = coinMultiplierFor(leagueId);
    final extra = extraBoxRewardFor(leagueId);
    final multText = mult == mult.truncateToDouble()
        ? '×${mult.toInt()}'
        : '×$mult';
    return '$multText coins • +$extra in boxes';
  }

  /// Current coin multiplier (cached league — see class docs).
  static double get coinMultiplier => coinMultiplierFor(_cachedLeagueId);

  /// Current extra box reward rolls (cached league — see class docs).
  static int get extraBoxReward => extraBoxRewardFor(_cachedLeagueId);

  /// Current cached league id (Bronze until refreshed).
  static String get leagueId => _cachedLeagueId;

  /// Updates the cache from a trophy count (synchronous — call after
  /// a match result, when the trophies are already known).
  static void updateFromTrophies(int trophies) {
    _cachedLeagueId = poolLeagueForTrophies(trophies).id;
  }

  /// Reloads the cache from stored trophies.
  static Future<void> refresh() async {
    final prefs = await SharedPreferences.getInstance();
    updateFromTrophies(prefs.getInt('pool_trophies') ?? 0);
  }
}

/// Weekly leaderboard reset: Mondays at 00:00 local time.
class PoolWeeklyReset {
  /// The next Monday 00:00 after [now] (defaults to now).
  static DateTime nextReset([DateTime? now]) {
    final current = now ?? DateTime.now();
    var candidate = DateTime(
      current.year,
      current.month,
      current.day,
    ).add(Duration(days: (8 - current.weekday) % 7));
    if (!candidate.isAfter(current)) {
      candidate = candidate.add(const Duration(days: 7));
    }
    return candidate;
  }

  /// Short countdown text: "2d 4h", "4h 12m" or "12m".
  static String formatCountdown(Duration remaining) {
    if (remaining.isNegative) return '0m';
    final days = remaining.inDays;
    final hours = remaining.inHours % 24;
    final minutes = remaining.inMinutes % 60;
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${minutes}m';
    return '${minutes}m';
  }

  /// Key for the week starting on [now]'s Monday ("yyyy-MM-dd").
  static String mondayKey([DateTime? now]) {
    final current = now ?? DateTime.now();
    final monday = DateTime(
      current.year,
      current.month,
      current.day,
    ).subtract(Duration(days: current.weekday - 1));
    final m = monday.month.toString().padLeft(2, '0');
    final d = monday.day.toString().padLeft(2, '0');
    return '${monday.year}-$m-$d';
  }
}

/// The player's result from the previous leaderboard week, if one was
/// recorded (see [PoolLeaderboardService.archiveWeekIfNeeded]).
class PoolLastWeekResult {
  const PoolLastWeekResult({
    required this.weekMonday,
    required this.rank,
    required this.trophies,
    required this.seasonWinnings,
  });

  /// Monday key ("yyyy-MM-dd") of the week the result is from.
  final String weekMonday;
  final int rank;
  final int trophies;
  final int seasonWinnings;
}

/// Flag emoji for a 2-letter country code ("EG" → 🇪🇬). Unknown or
/// empty codes get 🌍.
String flagEmojiForCountry(String code) {
  final upper = code.toUpperCase();
  if (upper.length != 2) return '🌍';
  final units = upper.codeUnits;
  if (units.any((c) => c < 0x41 || c > 0x5A)) return '🌍';
  return String.fromCharCodes(
    units.map((c) => 0x1F1E6 + c - 0x41),
  );
}

/// Weekly prize for a ladder rank (coins — Kivoo-original values; the
/// video shows rank prizes exist but never shows the table).
int poolPrizeCoinsForRank(int rank) {
  if (rank <= 1) return 50000;
  if (rank == 2) return 30000;
  if (rank == 3) return 20000;
  if (rank <= 10) return 10000;
  return 0;
}

String poolPrizeLabelForRank(int rank) {
  final coins = poolPrizeCoinsForRank(rank);
  return coins > 0 ? '${poolFormatCoins(coins)} 🪙' : '';
}

/// Formats a coin amount with thousands separators ("50,000"), like
/// the video's prize labels. Plain manual grouping — no intl dep.
String poolFormatCoins(int coins) {
  final digits = coins.toString();
  final buf = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buf.write(',');
    buf.write(digits[i]);
  }
  return buf.toString();
}

/// Kivoo-original club names used for the local-preview ladder rows.
/// A real club system (stage 3) replaces these with the player's
/// actual club.
const List<String> kPoolPreviewClubs = <String>[
  '',
  'Neon Sharks',
  'Cairo Kings',
  'Pocket Aces',
  '',
  'Golden Break',
  'Night Owls',
  '',
  'Spin Masters',
  'Kivoo Legends',
];

/// One Trophy Road milestone.
class PoolTrophyMilestone {
  const PoolTrophyMilestone({
    required this.trophies,
    required this.reward,
  });

  final int trophies;
  final PoolTrophyReward reward;
}

/// A Trophy Road reward: coins, cash (gems), a box, a cue, a table
/// design, free spins, or cue pieces.
class PoolTrophyReward {
  const PoolTrophyReward.coins(this.coins)
      : cash = 0,
        boxId = null,
        cueId = null,
        tableId = null,
        spins = 0,
        piecesCueId = null,
        piecesCount = 0;

  const PoolTrophyReward.cash(this.cash)
      : coins = 0,
        boxId = null,
        cueId = null,
        tableId = null,
        spins = 0,
        piecesCueId = null,
        piecesCount = 0;

  /// Gems are the pool cash (💎) — same wallet as [cash].
  const PoolTrophyReward.gems(int gems)
      : this.cash(gems);

  const PoolTrophyReward.box(this.boxId)
      : coins = 0,
        cash = 0,
        cueId = null,
        tableId = null,
        spins = 0,
        piecesCueId = null,
        piecesCount = 0;

  const PoolTrophyReward.cue(this.cueId)
      : coins = 0,
        cash = 0,
        boxId = null,
        tableId = null,
        spins = 0,
        piecesCueId = null,
        piecesCount = 0;

  /// Unlocks a table design (granted via [PoolTables.grant]).
  const PoolTrophyReward.table(this.tableId)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        spins = 0,
        piecesCueId = null,
        piecesCount = 0;

  /// Free spins (granted via `PoolSpinService.grantFreeSpins`).
  const PoolTrophyReward.spins(this.spins)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        tableId = null,
        piecesCueId = null,
        piecesCount = 0;

  /// Cue pieces for upgrading (granted via
  /// `PoolCueCollection.addPieces`).
  const PoolTrophyReward.pieces(this.piecesCueId, this.piecesCount)
      : coins = 0,
        cash = 0,
        boxId = null,
        cueId = null,
        tableId = null,
        spins = 0;

  final int coins;
  final int cash;
  final String? boxId;
  final String? cueId;

  /// Table design id unlocked by this reward (see [PoolTables]).
  final String? tableId;

  /// Free spins granted by this reward.
  final int spins;

  /// Cue pieces granted: [piecesCount] pieces of [piecesCueId].
  final String? piecesCueId;
  final int piecesCount;

  String get label {
    if (coins > 0) return '$coins 🪙';
    if (cash > 0) return '$cash 💎';
    if (boxId != null) return 'Box';
    if (cueId != null) return 'Cue';
    if (tableId != null) return 'Table';
    if (spins > 0) return '$spins free spin${spins == 1 ? '' : 's'} 🎡';
    if (piecesCueId != null) return '$piecesCount cue pieces 🧩';
    return 'Prize';
  }
}

const List<PoolTrophyMilestone> kPoolTrophyRoad = <PoolTrophyMilestone>[
  PoolTrophyMilestone(
    trophies: 100,
    reward: PoolTrophyReward.coins(2000),
  ),
  PoolTrophyMilestone(
    trophies: 200,
    reward: PoolTrophyReward.box('silver'),
  ),
  PoolTrophyMilestone(
    trophies: 300,
    reward: PoolTrophyReward.pieces('violet', 10),
  ),
  PoolTrophyMilestone(
    trophies: 400,
    reward: PoolTrophyReward.spins(1),
  ),
  PoolTrophyMilestone(
    trophies: 500,
    reward: PoolTrophyReward.box('gold'),
  ),
  PoolTrophyMilestone(
    trophies: 600,
    reward: PoolTrophyReward.table('midnight'),
  ),
  PoolTrophyMilestone(
    trophies: 700,
    reward: PoolTrophyReward.cue('ocean'),
  ),
  PoolTrophyMilestone(
    trophies: 800,
    reward: PoolTrophyReward.gems(50),
  ),
  PoolTrophyMilestone(
    trophies: 900,
    reward: PoolTrophyReward.box('kivoo'),
  ),
  PoolTrophyMilestone(
    trophies: 1000,
    reward: PoolTrophyReward.cue('kivoo_gold'),
  ),
  PoolTrophyMilestone(
    trophies: 1200,
    reward: PoolTrophyReward.spins(3),
  ),
  PoolTrophyMilestone(
    trophies: 1500,
    reward: PoolTrophyReward.table('royal'),
  ),
];

/// One ladder row. `isYou` marks the player's own row.
///
/// Rank-row details (audit item 26): [level] is the pool level,
/// [club] the player's club ('' = no club yet), [weeklyWinnings] the
/// coins won this week, and the weekly prize comes from
/// [poolPrizeCoinsForRank] via [prizeLabel].
class PoolLadderEntry {
  const PoolLadderEntry({
    required this.rank,
    required this.name,
    required this.trophies,
    required this.isYou,
    this.country = 'EG',
    this.level = 1,
    this.club = '',
    this.weeklyWinnings = 0,
    this.uid = '',
    this.status,
    this.lastSeenMs,
  });

  final int rank;
  final String name;
  final int trophies;
  final bool isYou;
  final String country;
  final int level;
  final String club;
  final int weeklyWinnings;

  /// Presence, when the server sends it. Null status = unknown: the
  /// avatar shows no marker and is not dimmed (never fake presence).
  final String uid;
  final String? status;
  final int? lastSeenMs;

  String get flag => flagEmojiForCountry(country);

  String get prizeLabel => poolPrizeLabelForRank(rank);
}

/// One club-league standing row (stage 3 — the live club ladder).
class PoolClubStanding {
  const PoolClubStanding({
    required this.rank,
    required this.name,
    required this.trophies,
    required this.members,
  });

  final int rank;
  final String name;
  final int trophies;
  final int members;
}

class PoolLeaderboardService {
  static const _trophiesKey = 'pool_trophies';
  static const _winningsKey = 'pool_season_winnings';
  static const _milestonesKey = 'pool_trophy_claimed';
  static const _platinumPrizeKey = 'pool_platinum_prize_claimed';
  static const _lastWeekMondayKey = 'pool_leaderboard_last_week_monday';
  // The Monday of the week currently in progress. Kept separate from
  // the archive key above: the archive key must only ever hold a week
  // that actually ended (with a real standing), never the current
  // week — otherwise lastWeekResult() reports an archive that was
  // never written.
  static const _currentWeekMondayKey =
      'pool_leaderboard_current_week_monday';
  static const _lastWeekRankKey = 'pool_leaderboard_last_week_rank';
  static const _lastWeekTrophiesKey = 'pool_leaderboard_last_week_trophies';
  static const _lastWeekWinningsKey = 'pool_leaderboard_last_week_winnings';

  /// Season winnings needed for the Platinum top prize (video rule).
  static const int platinumWinningsTarget = 3000000;

  static const int winTrophies = 30;
  static const int lossTrophies = 15;

  Future<int> trophies() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_trophiesKey) ?? 0;
  }

  Future<int> seasonWinnings() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_winningsKey) ?? 0;
  }

  Future<void> addWinnings(int coins) async {
    if (coins <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _winningsKey,
      (prefs.getInt(_winningsKey) ?? 0) + coins,
    );
  }

  /// Applies the trophy delta of a finished vs-AI match.
  Future<int> applyMatchResult(bool won) async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getInt(_trophiesKey) ?? 0;
    final next = won
        ? current + winTrophies
        : (current - lossTrophies).clamp(0, 1 << 30);
    await prefs.setInt(_trophiesKey, next);
    return next;
  }

  Future<Set<int>> claimedMilestones() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_milestonesKey) ?? const <String>[])
        .map(int.tryParse)
        .whereType<int>()
        .toSet();
  }

  /// Claims a reached milestone. Returns the reward, or null when the
  /// milestone is not reached / already claimed.
  Future<PoolTrophyReward?> claimMilestone(int trophies) async {
    final prefs = await SharedPreferences.getInstance();
    final current = prefs.getInt(_trophiesKey) ?? 0;
    if (current < trophies) return null;
    final claimed = await claimedMilestones();
    if (claimed.contains(trophies)) return null;
    PoolTrophyReward? reward;
    for (final m in kPoolTrophyRoad) {
      if (m.trophies == trophies) reward = m.reward;
    }
    if (reward == null) return null;
    claimed.add(trophies);
    await prefs.setStringList(
      _milestonesKey,
      claimed.map((e) => e.toString()).toList(),
    );
    return reward;
  }

  Future<bool> platinumPrizeClaimed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_platinumPrizeKey) ?? false;
  }

  /// Claims the Platinum top prize (season winnings ≥ 3M). Returns
  /// true when it was claimable and is now claimed.
  Future<bool> claimPlatinumPrize() async {
    final prefs = await SharedPreferences.getInstance();
    final winnings = prefs.getInt(_winningsKey) ?? 0;
    if (winnings < platinumWinningsTarget) return false;
    if (prefs.getBool(_platinumPrizeKey) ?? false) return false;
    await prefs.setBool(_platinumPrizeKey, true);
    return true;
  }

  /// The player's result from the previous leaderboard week, or null
  /// when no week has rolled over yet since this shipped.
  Future<PoolLastWeekResult?> lastWeekResult() async {
    final prefs = await SharedPreferences.getInstance();
    final monday = prefs.getString(_lastWeekMondayKey);
    if (monday == null) return null;
    return PoolLastWeekResult(
      weekMonday: monday,
      rank: prefs.getInt(_lastWeekRankKey) ?? 0,
      trophies: prefs.getInt(_lastWeekTrophiesKey) ?? 0,
      seasonWinnings: prefs.getInt(_lastWeekWinningsKey) ?? 0,
    );
  }

  /// Archives the player's standing as "last week" when the Monday
  /// has rolled over since the last call (call it on leaderboard
  /// load with the player's CURRENT rank/trophies/winnings — those
  /// are the final numbers of the week that just ended). Returns true
  /// when a new week started and the archive was written.
  Future<bool> archiveWeekIfNeeded({
    required int rank,
    required int trophies,
    required int seasonWinnings,
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final currentMonday = PoolWeeklyReset.mondayKey(now);
    var storedMonday = prefs.getString(_currentWeekMondayKey);
    if (storedMonday == null) {
      // One-time migration from the old single-key scheme, which
      // stored the CURRENT week Monday under the archive key: that was
      // never a real archive (its week was the new week, not the ended
      // one), so drop it and re-derive from its Monday. If that Monday
      // is a past week, the passed-in standing is that week's final
      // one and gets archived below; if it is this week, nothing ended.
      final legacyMonday = prefs.getString(_lastWeekMondayKey);
      await prefs.remove(_lastWeekMondayKey);
      await prefs.remove(_lastWeekRankKey);
      await prefs.remove(_lastWeekTrophiesKey);
      await prefs.remove(_lastWeekWinningsKey);
      if (legacyMonday == null) {
        await prefs.setString(_currentWeekMondayKey, currentMonday);
        return false;
      }
      storedMonday = legacyMonday;
    }
    if (storedMonday == currentMonday) return false;
    // A real week ended: the passed-in standing is its final one, and
    // the archive is stamped with the ENDED week's Monday, not today's.
    await prefs.setString(_lastWeekMondayKey, storedMonday);
    await prefs.setInt(_lastWeekRankKey, rank);
    await prefs.setInt(_lastWeekTrophiesKey, trophies);
    await prefs.setInt(_lastWeekWinningsKey, seasonWinnings);
    await prefs.setString(_currentWeekMondayKey, currentMonday);
    return true;
  }

  /// Friends ladder rows (audit item 26 — Friends tab + Challenge).
  /// No friends data source exists yet in stage 2 (friends + the
  /// With-Friends screen land with the online worker in stage 3), so
  /// this returns an empty list and the screen says so honestly.
  /// The online worker plugs its friends service in here — the row
  /// type and the Challenge button already exist on the screen.
  static Future<List<PoolLadderEntry>> friendsLadder() async =>
      <PoolLadderEntry>[];

  /// Club league standings (audit item 26 — Club Leagues tab).
  /// Clubs don't exist yet (stage 3), so this returns an empty list
  /// and the screen says so honestly. The online worker plugs its
  /// club standings in here.
  static Future<List<PoolClubStanding>> clubStandings() async =>
      <PoolClubStanding>[];

  /// Local-preview ladder: deterministic opponents around the player's
  /// trophies, with the player slotted in by trophy count. Same input
  /// always produces the same ladder, so the screen is stable.
  static List<PoolLadderEntry> localLadder({
    required String myName,
    required int myTrophies,
    int size = 20,
    int myWeeklyWinnings = 0,
    int myLevel = 1,
  }) {
    final entries = <PoolLadderEntry>[
      for (var i = 0; i < size; i++)
        PoolLadderEntry(
          rank: 0, // assigned after sorting
          name: _ladderNames[i % _ladderNames.length],
          trophies: _ladderTrophies(i, myTrophies),
          isYou: false,
          country: _ladderCountries[i % _ladderCountries.length],
          level: _ladderLevel(i, myTrophies),
          club: kPoolPreviewClubs[i % kPoolPreviewClubs.length],
          weeklyWinnings: _ladderWinnings(i, myTrophies),
        ),
      PoolLadderEntry(
        rank: 0,
        name: myName,
        trophies: myTrophies,
        isYou: true,
        weeklyWinnings: myWeeklyWinnings,
        level: myLevel,
      ),
    ];
    entries.sort((a, b) => b.trophies.compareTo(a.trophies));
    return <PoolLadderEntry>[
      for (var i = 0; i < entries.length; i++)
        PoolLadderEntry(
          rank: i + 1,
          name: entries[i].name,
          trophies: entries[i].trophies,
          isYou: entries[i].isYou,
          country: entries[i].country,
          level: entries[i].level,
          club: entries[i].club,
          weeklyWinnings: entries[i].weeklyWinnings,
          uid: entries[i].uid,
          status: entries[i].status,
          lastSeenMs: entries[i].lastSeenMs,
        ),
    ];
  }

  /// Deterministic preview level for opponent [i]: near the player's
  /// level, denser around them.
  static int _ladderLevel(int i, int myTrophies) {
    final level = 1 + (myTrophies + _ladderTrophies(i, myTrophies)) ~/ 150;
    return level.clamp(1, 60);
  }

  /// Deterministic preview weekly winnings for opponent [i]: scales
  /// with trophies, so the top of the ladder wins visibly more.
  static int _ladderWinnings(int i, int myTrophies) {
    final trophies = _ladderTrophies(i, myTrophies);
    return trophies * 1200 + (i * 7919) % 200000;
  }

  static int _ladderTrophies(int i, int myTrophies) {
    // Opponents spread above and below the player, denser near them.
    final offsets = <int>[
      420, 310, 260, 180, 120, 80, 45, 20, -15, -40, -70, -110, -160, -210,
      -280, -350, -430, -520, -640, -780,
    ];
    final t = myTrophies + offsets[i % offsets.length];
    return t < 0 ? 0 : t;
  }

  static const List<String> _ladderNames = <String>[
    'CueMaster',
    'NeonQueen',
    'BreakKing',
    'SpinDoctor',
    'PocketPro',
    'MegaFan',
    'SilentShot',
    'GoldenCue',
    'TableTitan',
    'Lucky8',
    'VioletStorm',
    'CairoShark',
    'RapidRack',
    'SmoothSpin',
    'KivooKid',
    'NightOwl',
    'TopSpin',
    'CoolCue',
    'SharpShooter',
    'PoolWizard',
  ];

  static const List<String> _ladderCountries = <String>[
    'EG',
    'SA',
    'AE',
    'US',
    'GB',
    'EG',
    'SA',
    'DE',
    'EG',
    'FR',
  ];
}
