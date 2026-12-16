import 'package:flutter/material.dart';

import 'pool_cues_catalog.dart';

/// The three periods the selector offers. Every number on the screen is read
/// for the selected period; nothing is derived from another period.
enum PoolStatsPeriod { season, allTime, last30 }

/// One period's numbers, exactly as the server would send them.
///
/// Win rate and accuracy are their own fields, not `wins / matches` and not
/// `hit / shots`: the server counts them, the screen prints them. That keeps
/// the screen from becoming a second place where a stat is defined.
@immutable
class PoolStatsTotals {
  const PoolStatsTotals({
    required this.matches,
    required this.wins,
    required this.losses,
    required this.winRatePct,
    required this.bestStreak,
    required this.ballsPotted,
    required this.accuracyPct,
    required this.coinsEarned,
  });

  final int matches;
  final int wins;
  final int losses;
  final int winRatePct;
  final int bestStreak;
  final int ballsPotted;
  final int accuracyPct;
  final int coinsEarned;

  /// A player who has played nothing: every number zero, so the empty state
  /// and the tiles can never disagree about it.
  static const PoolStatsTotals zero = PoolStatsTotals(
    matches: 0,
    wins: 0,
    losses: 0,
    winRatePct: 0,
    bestStreak: 0,
    ballsPotted: 0,
    accuracyPct: 0,
    coinsEarned: 0,
  );

  static PoolStatsTotals fromServer(Map<String, dynamic> raw) {
    int n(String key) => (raw[key] as num?)?.toInt() ?? 0;
    return PoolStatsTotals(
      matches: n('matches'),
      wins: n('wins'),
      losses: n('losses'),
      winRatePct: n('winRatePct'),
      bestStreak: n('bestStreak'),
      ballsPotted: n('ballsPotted'),
      accuracyPct: n('accuracyPct'),
      coinsEarned: n('coinsEarned'),
    );
  }
}

/// The player strip. Display only: no tap on it changes anything.
@immutable
class PoolStatsPlayer {
  const PoolStatsPlayer({
    required this.initial,
    required this.name,
    required this.level,
    required this.levelFrom,
    required this.levelTo,
    required this.levelPct,
    required this.rank,
    required this.rankOf,
    required this.trophies,
  });

  final String initial;
  final String name;
  final int level;
  final int levelFrom;
  final int levelTo;

  /// The level bar's percentage as the server counts it. It is printed as sent,
  /// not worked out from [levelFrom] and [levelTo].
  final int levelPct;
  final int rank;
  final int rankOf;
  final int trophies;

  /// The level bar's fill. The percentage printed beside it comes from the
  /// server as well; this only draws the bar the two counts imply.
  double get levelProgress =>
      levelTo <= levelFrom ? 0 : ((levelFrom) / (levelTo)).clamp(0.0, 1.0);

  static PoolStatsPlayer fromServer(Map<String, dynamic> raw) {
    int n(String key) => (raw[key] as num?)?.toInt() ?? 0;
    return PoolStatsPlayer(
      initial: '${raw['initial'] ?? ''}',
      name: '${raw['name'] ?? ''}',
      level: n('level'),
      levelFrom: n('levelFrom'),
      levelTo: n('levelTo'),
      levelPct: n('levelPct'),
      rank: n('rank'),
      rankOf: n('rankOf'),
      trophies: n('trophies'),
    );
  }
}

/// The cue card at the bottom: which cue, what tier, and whether it is worn.
@immutable
class PoolStatsCue {
  const PoolStatsCue({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.rarity,
    required this.equipped,
    required this.shaftTop,
    required this.shaftBottom,
    required this.butt,
    required this.accent,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final PoolCueRarityTier rarity;
  final bool equipped;
  final Color shaftTop;
  final Color shaftBottom;
  final Color butt;
  final Color accent;

  String name(String language) => language == 'English' ? nameEn : nameAr;

  /// The cues screen draws this entry, so the two screens share one type.
  PoolCueEntry asCueEntry() => PoolCueEntry(
        id: id,
        nameAr: nameAr,
        nameEn: nameEn,
        group: PoolCueGroup.victory,
        rarity: rarity,
        stats: const PoolCueStats(force: 0, aim: 0, spin: 0, time: 0),
        state: PoolCueState.owned,
        collectionId: '',
        shaftTop: shaftTop,
        shaftBottom: shaftBottom,
        butt: butt,
        accent: accent,
      );
}

/// One row of the last-matches list.
@immutable
class PoolMatchRow {
  const PoolMatchRow({
    required this.id,
    required this.opponent,
    required this.won,
    required this.scoreFor,
    required this.scoreAgainst,
    required this.hasDetail,
  });

  final String id;
  final String opponent;
  final bool won;
  final int scoreFor;
  final int scoreAgainst;

  /// Whether the server carries a detail screen for this match. When it does
  /// not, the row is display only and the sheet says so instead of inventing a
  /// breakdown.
  final bool hasDetail;

  static PoolMatchRow fromServer(Map<String, dynamic> raw) => PoolMatchRow(
        id: '${raw['id'] ?? ''}',
        opponent: '${raw['opponent'] ?? ''}',
        won: raw['won'] == true,
        scoreFor: (raw['scoreFor'] as num?)?.toInt() ?? 0,
        scoreAgainst: (raw['scoreAgainst'] as num?)?.toInt() ?? 0,
        hasDetail: raw['hasDetail'] == true,
      );
}

/// An achievement row. Muse did not list achievements among the facts the
/// server owns, so these are example rows only; the tab says as much.
@immutable
class PoolAchievement {
  const PoolAchievement({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.progress,
    required this.target,
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final int progress;
  final int target;

  String name(String language) => language == 'English' ? nameEn : nameAr;
  bool get unlocked => target > 0 && progress >= target;
  double get fraction => target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0);
}

/// Everything the stats screen draws, in one value.
@immutable
class PoolStatsCatalog {
  const PoolStatsCatalog({
    required this.player,
    required this.totals,
    required this.favouriteCue,
    required this.matches,
    this.achievements = const <PoolAchievement>[],
    this.hasMatchDetail = false,
  });

  final PoolStatsPlayer player;
  final Map<PoolStatsPeriod, PoolStatsTotals> totals;
  final PoolStatsCue? favouriteCue;

  /// The match list follows the period selector too: the rows and the totals
  /// beside them always describe the same period, so a footer can say how many
  /// of that period's matches the list is showing.
  final Map<PoolStatsPeriod, List<PoolMatchRow>> matches;
  final List<PoolAchievement> achievements;

  /// Whether the server carries match detail at all. False means every row is
  /// display only, and the screen says so rather than opening an empty sheet.
  final bool hasMatchDetail;

  PoolStatsTotals? totalsFor(PoolStatsPeriod period) => totals[period];
  List<PoolMatchRow> matchesFor(PoolStatsPeriod period) =>
      matches[period] ?? const <PoolMatchRow>[];

  /// The seam the server fills. Nothing calls it yet; the example below is what
  /// the screen draws until the stats endpoints exist.
  static PoolStatsCatalog fromServer(Map<String, dynamic> raw) {
    final Map<PoolStatsPeriod, PoolStatsTotals> totals =
        <PoolStatsPeriod, PoolStatsTotals>{};
    final Map<String, dynamic> periods =
        Map<String, dynamic>.from(raw['totals'] as Map? ?? const <String, dynamic>{});
    for (final PoolStatsPeriod period in PoolStatsPeriod.values) {
      final dynamic value = periods[period.name];
      if (value is Map) {
        totals[period] = PoolStatsTotals.fromServer(Map<String, dynamic>.from(value));
      }
    }
    // Matches arrive per period. A flat list is still accepted and applied to
    // every period, so an older server cannot leave the tab blank.
    final Map<String, dynamic> matchMap = raw['matches'] is Map
        ? Map<String, dynamic>.from(raw['matches'] as Map)
        : const <String, dynamic>{};
    final List<dynamic> flatMatches =
        raw['matches'] is List ? raw['matches'] as List<dynamic> : const <dynamic>[];
    final Map<PoolStatsPeriod, List<PoolMatchRow>> matchesByPeriod =
        <PoolStatsPeriod, List<PoolMatchRow>>{};
    for (final PoolStatsPeriod period in PoolStatsPeriod.values) {
      final dynamic value = matchMap[period.name] ?? (flatMatches.isEmpty ? null : flatMatches);
      matchesByPeriod[period] = <PoolMatchRow>[
        if (value is List)
          for (final dynamic m in value)
            if (m is Map) PoolMatchRow.fromServer(Map<String, dynamic>.from(m)),
      ];
    }
    final Map<String, dynamic>? cue = raw['favouriteCue'] is Map
        ? Map<String, dynamic>.from(raw['favouriteCue'] as Map)
        : null;
    return PoolStatsCatalog(
      player: PoolStatsPlayer.fromServer(
        Map<String, dynamic>.from(raw['player'] as Map? ?? const <String, dynamic>{}),
      ),
      totals: totals,
      favouriteCue: cue == null
          ? null
          : PoolStatsCue(
              id: '${cue['id'] ?? ''}',
              nameAr: '${cue['nameAr'] ?? cue['name'] ?? ''}',
              nameEn: '${cue['nameEn'] ?? cue['name'] ?? ''}',
              rarity: PoolCueRarityTier.values.firstWhere(
                (PoolCueRarityTier r) => r.name == '${cue['rarity'] ?? ''}',
                orElse: () => PoolCueRarityTier.common,
              ),
              equipped: cue['equipped'] == true,
              shaftTop: const Color(0xFFB98CFF),
              shaftBottom: const Color(0xFF2A1650),
              butt: const Color(0xFF120A22),
              accent: const Color(0xFF8B5CF6),
            ),
      matches: matchesByPeriod,
      hasMatchDetail: raw['hasMatchDetail'] == true,
    );
  }

  /// Muse's mock. Every number here is an example that the server will own;
  /// none of it is computed from anything on the device.
  static PoolStatsCatalog example() => const PoolStatsCatalog(
        player: PoolStatsPlayer(
          initial: 'م',
          name: 'ميجا',
          level: 32,
          levelFrom: 2450,
          levelTo: 3600,
          levelPct: 68,
          rank: 12,
          rankOf: 256,
          trophies: 12480,
        ),
        totals: <PoolStatsPeriod, PoolStatsTotals>{
          PoolStatsPeriod.season: PoolStatsTotals(
            matches: 248,
            wins: 142,
            losses: 106,
            winRatePct: 57,
            bestStreak: 9,
            ballsPotted: 1834,
            accuracyPct: 74,
            coinsEarned: 86400,
          ),
          PoolStatsPeriod.allTime: PoolStatsTotals(
            matches: 612,
            wins: 358,
            losses: 254,
            winRatePct: 58,
            bestStreak: 12,
            ballsPotted: 4210,
            accuracyPct: 71,
            coinsEarned: 218500,
          ),
          PoolStatsPeriod.last30: PoolStatsTotals(
            matches: 41,
            wins: 26,
            losses: 15,
            winRatePct: 63,
            bestStreak: 6,
            ballsPotted: 322,
            accuracyPct: 77,
            coinsEarned: 14200,
          ),
        },
        favouriteCue: PoolStatsCue(
          id: 'neon_shadow',
          nameAr: 'نيون شادو',
          nameEn: 'Neon Shadow',
          rarity: PoolCueRarityTier.legendary,
          equipped: true,
          shaftTop: Color(0xFFB98CFF),
          shaftBottom: Color(0xFF2A1650),
          butt: Color(0xFF120A22),
          accent: Color(0xFF8B5CF6),
        ),
        matches: <PoolStatsPeriod, List<PoolMatchRow>>{
          PoolStatsPeriod.season: <PoolMatchRow>[
            PoolMatchRow(id: 'm1', opponent: 'كابتن رامي', won: true, scoreFor: 7, scoreAgainst: 4, hasDetail: false),
            PoolMatchRow(id: 'm2', opponent: 'شادو', won: false, scoreFor: 3, scoreAgainst: 7, hasDetail: false),
            PoolMatchRow(id: 'm3', opponent: 'أمير الطاولة', won: true, scoreFor: 7, scoreAgainst: 5, hasDetail: false),
            PoolMatchRow(id: 'm4', opponent: 'نور', won: true, scoreFor: 7, scoreAgainst: 2, hasDetail: false),
          ],
          PoolStatsPeriod.allTime: <PoolMatchRow>[
            PoolMatchRow(id: 'm5', opponent: 'سلطان', won: true, scoreFor: 7, scoreAgainst: 6, hasDetail: false),
            PoolMatchRow(id: 'm1', opponent: 'كابتن رامي', won: true, scoreFor: 7, scoreAgainst: 4, hasDetail: false),
            PoolMatchRow(id: 'm2', opponent: 'شادو', won: false, scoreFor: 3, scoreAgainst: 7, hasDetail: false),
            PoolMatchRow(id: 'm3', opponent: 'أمير الطاولة', won: true, scoreFor: 7, scoreAgainst: 5, hasDetail: false),
            PoolMatchRow(id: 'm4', opponent: 'نور', won: true, scoreFor: 7, scoreAgainst: 2, hasDetail: false),
          ],
          PoolStatsPeriod.last30: <PoolMatchRow>[
            PoolMatchRow(id: 'm1', opponent: 'كابتن رامي', won: true, scoreFor: 7, scoreAgainst: 4, hasDetail: false),
            PoolMatchRow(id: 'm2', opponent: 'شادو', won: false, scoreFor: 3, scoreAgainst: 7, hasDetail: false),
          ],
        },
        achievements: <PoolAchievement>[
          PoolAchievement(id: 'a1', nameAr: 'أول 100 ماتش', nameEn: 'First 100 matches', progress: 100, target: 100),
          PoolAchievement(id: 'a2', nameAr: 'سلسلة 10', nameEn: 'Streak of 10', progress: 9, target: 10),
          PoolAchievement(id: 'a3', nameAr: 'دقة 80%', nameEn: '80% accuracy', progress: 74, target: 80),
        ],
      );

  /// A player who has played nothing. Every tile, the level bar, the rank, the
  /// trophies and the match list are zero or absent, so the empty state cannot
  /// sit beside the example numbers again.
  static PoolStatsCatalog empty() => const PoolStatsCatalog(
        player: PoolStatsPlayer(
          initial: 'م',
          name: 'ميجا',
          level: 1,
          levelFrom: 0,
          levelTo: 0,
          levelPct: 0,
          rank: 0,
          rankOf: 0,
          trophies: 0,
        ),
        totals: <PoolStatsPeriod, PoolStatsTotals>{
          PoolStatsPeriod.season: PoolStatsTotals.zero,
          PoolStatsPeriod.allTime: PoolStatsTotals.zero,
          PoolStatsPeriod.last30: PoolStatsTotals.zero,
        },
        favouriteCue: null,
        matches: <PoolStatsPeriod, List<PoolMatchRow>>{},
        achievements: <PoolAchievement>[],
      );
}
