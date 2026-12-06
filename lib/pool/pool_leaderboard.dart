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

/// One Trophy Road milestone.
class PoolTrophyMilestone {
  const PoolTrophyMilestone({
    required this.trophies,
    required this.reward,
  });

  final int trophies;
  final PoolTrophyReward reward;
}

/// A Trophy Road reward: coins, cash, a box, or a cue.
class PoolTrophyReward {
  const PoolTrophyReward.coins(this.coins)
      : cash = 0,
        boxId = null,
        cueId = null;

  const PoolTrophyReward.cash(this.cash)
      : coins = 0,
        boxId = null,
        cueId = null;

  const PoolTrophyReward.box(this.boxId)
      : coins = 0,
        cash = 0,
        cueId = null;

  const PoolTrophyReward.cue(this.cueId)
      : coins = 0,
        cash = 0,
        boxId = null;

  final int coins;
  final int cash;
  final String? boxId;
  final String? cueId;

  String get label {
    if (coins > 0) return '$coins 🪙';
    if (cash > 0) return '$cash 💎';
    if (boxId != null) return 'Box';
    return 'Cue';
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
    reward: PoolTrophyReward.coins(5000),
  ),
  PoolTrophyMilestone(
    trophies: 400,
    reward: PoolTrophyReward.cash(20),
  ),
  PoolTrophyMilestone(
    trophies: 500,
    reward: PoolTrophyReward.box('gold'),
  ),
  PoolTrophyMilestone(
    trophies: 600,
    reward: PoolTrophyReward.coins(10000),
  ),
  PoolTrophyMilestone(
    trophies: 700,
    reward: PoolTrophyReward.cue('ocean'),
  ),
  PoolTrophyMilestone(
    trophies: 800,
    reward: PoolTrophyReward.cash(50),
  ),
  PoolTrophyMilestone(
    trophies: 900,
    reward: PoolTrophyReward.box('kivoo'),
  ),
  PoolTrophyMilestone(
    trophies: 1000,
    reward: PoolTrophyReward.cue('kivoo_gold'),
  ),
];

/// One ladder row. `isYou` marks the player's own row.
class PoolLadderEntry {
  const PoolLadderEntry({
    required this.rank,
    required this.name,
    required this.trophies,
    required this.isYou,
    this.country = 'EG',
  });

  final int rank;
  final String name;
  final int trophies;
  final bool isYou;
  final String country;
}

class PoolLeaderboardService {
  static const _trophiesKey = 'pool_trophies';
  static const _winningsKey = 'pool_season_winnings';
  static const _milestonesKey = 'pool_trophy_claimed';
  static const _platinumPrizeKey = 'pool_platinum_prize_claimed';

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

  /// Local-preview ladder: deterministic opponents around the player's
  /// trophies, with the player slotted in by trophy count. Same input
  /// always produces the same ladder, so the screen is stable.
  static List<PoolLadderEntry> localLadder({
    required String myName,
    required int myTrophies,
    int size = 20,
  }) {
    final entries = <PoolLadderEntry>[
      for (var i = 0; i < size; i++)
        PoolLadderEntry(
          rank: 0, // assigned after sorting
          name: _ladderNames[i % _ladderNames.length],
          trophies: _ladderTrophies(i, myTrophies),
          isYou: false,
          country: _ladderCountries[i % _ladderCountries.length],
        ),
      PoolLadderEntry(
        rank: 0,
        name: myName,
        trophies: myTrophies,
        isYou: true,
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
        ),
    ];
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
