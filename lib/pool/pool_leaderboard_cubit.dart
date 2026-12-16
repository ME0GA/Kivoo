import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_leaderboard.dart';

/// The player's ladder standing as Cubit state — step 4 of the
/// incremental Cubit adoption (2026-12-11).
///
/// Provided at the app root: the profile Trophy Road and the
/// leaderboard screen display it. [PoolLeaderboardService] stays the
/// persistence/rules layer (same prefs, same weekly archive); the
/// ladder entries themselves (friends/clubs/local demo ladder) are
/// read one-shot by the leaderboard screen, not state.
///
/// Freshness: milestone/platinum claims through this Cubit emit
/// immediately. Trophies banked without a BuildContext (match-end
/// recording) land in prefs directly, so [load] re-reads and display
/// screens call it on entry.
class LeaderboardState {
  const LeaderboardState({
    this.loading = true,
    this.trophies = 0,
    this.seasonWinnings = 0,
    this.claimedMilestones = const <int>{},
    this.platinumClaimed = false,
  });

  final bool loading;
  final int trophies;
  final int seasonWinnings;
  final Set<int> claimedMilestones;
  final bool platinumClaimed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LeaderboardState &&
          loading == other.loading &&
          trophies == other.trophies &&
          seasonWinnings == other.seasonWinnings &&
          platinumClaimed == other.platinumClaimed &&
          claimedMilestones.length == other.claimedMilestones.length &&
          claimedMilestones.containsAll(other.claimedMilestones);

  @override
  int get hashCode => Object.hash(
    loading,
    trophies,
    seasonWinnings,
    platinumClaimed,
    Object.hashAllUnordered(claimedMilestones),
  );
}

class LeaderboardCubit extends Cubit<LeaderboardState> {
  LeaderboardCubit(this._service) : super(const LeaderboardState());

  final PoolLeaderboardService _service;

  Future<void> load() async {
    final trophies = await _service.trophies();
    final winnings = await _service.seasonWinnings();
    final claimed = await _service.claimedMilestones();
    final platinum = await _service.platinumPrizeClaimed();
    if (isClosed) return;
    emit(
      LeaderboardState(
        loading: false,
        trophies: trophies,
        seasonWinnings: winnings,
        claimedMilestones: claimed,
        platinumClaimed: platinum,
      ),
    );
  }

  /// Claims a Trophy Road milestone; the caller grants the reward.
  Future<PoolTrophyReward?> claimMilestone(int trophies) async {
    final reward = await _service.claimMilestone(trophies);
    if (reward != null) await load();
    return reward;
  }

  Future<bool> claimPlatinumPrize() async {
    final ok = await _service.claimPlatinumPrize();
    if (ok) await load();
    return ok;
  }
}
