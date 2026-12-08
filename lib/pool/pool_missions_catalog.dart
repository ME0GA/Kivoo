import 'package:flutter/foundation.dart';

/// What a mission counts. The counter lives on the server; the screen only
/// prints it, so a wrong number is a server bug and not a screen bug.
///
/// These are the same counters the stats screen is missing: matches played,
/// matches won, balls potted, and the consecutive days the app was opened.
enum PoolMissionKind { playMatches, winMatches, potBalls, openDays }

/// Where one mission stands today, as the server says. The screen never works
/// this out from the progress and the target: a mission whose counter cannot
/// move today (the open-days row, before tomorrow) is locked by the server, not
/// by a rule the screen invents.
enum PoolMissionState {
  /// Still playable today: the row carries a play button.
  playing,

  /// Target reached and not claimed: the one gold claim button on the screen.
  claimable,

  /// Already claimed: the row says so and has no button.
  claimed,

  /// Cannot advance today: the row is locked until tomorrow.
  tomorrow,
}

/// One row of the daily missions list.
@immutable
class PoolMission {
  const PoolMission({
    required this.id,
    required this.kind,
    required this.titleAr,
    required this.titleEn,
    required this.descAr,
    required this.descEn,
    required this.progress,
    required this.target,
    required this.rewardCoins,
    required this.state,
  });

  final String id;
  final PoolMissionKind kind;
  final String titleAr;
  final String titleEn;
  final String descAr;
  final String descEn;
  final int progress;
  final int target;
  final int rewardCoins;
  final PoolMissionState state;

  String title(String language) => language == 'English' ? titleEn : titleAr;
  String description(String language) => language == 'English' ? descEn : descAr;

  /// The bar's fill. The counts printed beside it are the server's; this only
  /// draws the bar those two counts imply.
  double get fraction => target <= 0 ? 0 : (progress / target).clamp(0.0, 1.0);

  bool get isGold => state == PoolMissionState.claimable || state == PoolMissionState.claimed;

  static PoolMission fromServer(Map<String, dynamic> raw) {
    int n(String key) => (raw[key] as num?)?.toInt() ?? 0;
    return PoolMission(
      id: '${raw['id'] ?? ''}',
      kind: PoolMissionKind.values.firstWhere(
        (PoolMissionKind k) => k.name == '${raw['kind'] ?? ''}',
        orElse: () => PoolMissionKind.playMatches,
      ),
      titleAr: '${raw['titleAr'] ?? raw['title'] ?? ''}',
      titleEn: '${raw['titleEn'] ?? raw['title'] ?? ''}',
      descAr: '${raw['descAr'] ?? ''}',
      descEn: '${raw['descEn'] ?? ''}',
      progress: n('progress'),
      target: n('target'),
      rewardCoins: n('rewardCoins'),
      state: PoolMissionState.values.firstWhere(
        (PoolMissionState s) => s.name == '${raw['state'] ?? ''}',
        orElse: () => PoolMissionState.playing,
      ),
    );
  }
}

/// Everything the missions screen draws, in one value.
///
/// The completion count, the completion reward, the reset instant and the
/// server's own clock all come from the server. Nothing here is counted from
/// the list on the device, and nothing on this screen can move a coin.
@immutable
class PoolMissionsCatalog {
  const PoolMissionsCatalog({
    required this.playerName,
    required this.playerInitial,
    required this.completed,
    required this.total,
    required this.completionRewardCoins,
    required this.completionUnlocked,
    required this.completionClaimed,
    required this.resetAtMs,
    required this.serverNowMs,
    required this.missions,
  });

  final String playerName;
  final String playerInitial;

  /// «2 من 3 مهام»: the day's completion count, as the server counts it. It is
  /// not `missions.where(claimed).length`.
  final int completed;
  final int total;

  /// The all-three bonus and whether it is open.
  final int completionRewardCoins;
  final bool completionUnlocked;
  final bool completionClaimed;

  /// The next daily reset, as an epoch instant the server computed. The screen
  /// counts down to it; it never works out midnight from the device clock.
  final int resetAtMs;

  /// The server's clock when it answered, so the countdown starts from the
  /// server's time and then runs locally instead of trusting the device clock.
  final int serverNowMs;

  final List<PoolMission> missions;

  bool get isEmpty => missions.isEmpty;

  /// How long is left before the reset, measured from the server's clock.
  Duration get untilReset => Duration(milliseconds: resetAtMs - serverNowMs);

  static PoolMissionsCatalog fromServer(Map<String, dynamic> raw) {
    int n(String key) => (raw[key] as num?)?.toInt() ?? 0;
    return PoolMissionsCatalog(
      playerName: '${raw['playerName'] ?? ''}',
      playerInitial: '${raw['playerInitial'] ?? ''}',
      completed: n('completed'),
      total: n('total'),
      completionRewardCoins: n('completionRewardCoins'),
      completionUnlocked: raw['completionUnlocked'] == true,
      completionClaimed: raw['completionClaimed'] == true,
      resetAtMs: n('resetAtMs'),
      serverNowMs: n('serverNowMs'),
      missions: <PoolMission>[
        for (final dynamic m in (raw['missions'] as List<dynamic>? ?? <dynamic>[]))
          if (m is Map) PoolMission.fromServer(Map<String, dynamic>.from(m)),
      ],
    );
  }

  /// Muse's mock, with her own numbers: 2 of 3 done, one claimable, one locked
  /// until tomorrow, and 7h42m18s to the reset.
  static PoolMissionsCatalog example({int nowMs = 0}) {
    final int now = nowMs == 0 ? DateTime.now().millisecondsSinceEpoch : nowMs;
    return PoolMissionsCatalog(
      playerName: 'ميجا',
      playerInitial: 'م',
      completed: 2,
      total: 3,
      completionRewardCoins: 300,
      completionUnlocked: false,
      completionClaimed: false,
      resetAtMs: now + const Duration(hours: 7, minutes: 42, seconds: 18).inMilliseconds,
      serverNowMs: now,
      missions: const <PoolMission>[
        PoolMission(
          id: 'play5',
          kind: PoolMissionKind.playMatches,
          titleAr: 'العب 5 ماتشات',
          titleEn: 'Play 5 matches',
          descAr: 'أي وضع لعب، الماتش بتتحسب لما تخلص',
          descEn: 'Any mode, a match counts when it ends',
          progress: 3,
          target: 5,
          rewardCoins: 150,
          state: PoolMissionState.playing,
        ),
        PoolMission(
          id: 'win2',
          kind: PoolMissionKind.winMatches,
          titleAr: 'اكسب ماتشين',
          titleEn: 'Win 2 matches',
          descAr: 'الفوز بس هو اللي بيزوّد العداد',
          descEn: 'Only a win moves this counter',
          progress: 1,
          target: 2,
          rewardCoins: 200,
          state: PoolMissionState.playing,
        ),
        PoolMission(
          id: 'pot20',
          kind: PoolMissionKind.potBalls,
          titleAr: 'سدّد 20 كرة',
          titleEn: 'Pot 20 balls',
          descAr: 'أي كرة تدخل الجيب في أي ماتش',
          descEn: 'Any ball in a pocket, in any match',
          progress: 20,
          target: 20,
          rewardCoins: 150,
          state: PoolMissionState.claimable,
        ),
        PoolMission(
          id: 'open3',
          kind: PoolMissionKind.openDays,
          titleAr: 'افتح التطبيق 3 أيام ورا بعض',
          titleEn: 'Open the app 3 days in a row',
          descAr: 'يوم ورا يوم من غير ما تفوت',
          descEn: 'Day after day without a gap',
          progress: 2,
          target: 3,
          rewardCoins: 100,
          state: PoolMissionState.tomorrow,
        ),
      ],
    );
  }

  /// No missions today. Nothing to progress, so the progress row and the
  /// completion chip step aside and the panel says why.
  static PoolMissionsCatalog empty({int nowMs = 0}) {
    final int now = nowMs == 0 ? DateTime.now().millisecondsSinceEpoch : nowMs;
    return PoolMissionsCatalog(
      playerName: 'ميجا',
      playerInitial: 'م',
      completed: 0,
      total: 0,
      completionRewardCoins: 0,
      completionUnlocked: false,
      completionClaimed: false,
      resetAtMs: now + const Duration(hours: 7, minutes: 42, seconds: 18).inMilliseconds,
      serverNowMs: now,
      missions: const <PoolMission>[],
    );
  }

  /// Every mission claimed: the list stays, every row says so, and the
  /// completion chip is open.
  static PoolMissionsCatalog allClaimed({int nowMs = 0}) {
    final PoolMissionsCatalog base = example(nowMs: nowMs);
    return PoolMissionsCatalog(
      playerName: base.playerName,
      playerInitial: base.playerInitial,
      completed: 3,
      total: 3,
      completionRewardCoins: base.completionRewardCoins,
      completionUnlocked: true,
      completionClaimed: false,
      resetAtMs: base.resetAtMs,
      serverNowMs: base.serverNowMs,
      missions: <PoolMission>[
        for (final PoolMission m in base.missions)
          PoolMission(
            id: m.id,
            kind: m.kind,
            titleAr: m.titleAr,
            titleEn: m.titleEn,
            descAr: m.descAr,
            descEn: m.descEn,
            progress: m.target,
            target: m.target,
            rewardCoins: m.rewardCoins,
            state: PoolMissionState.claimed,
          ),
      ],
    );
  }
}
