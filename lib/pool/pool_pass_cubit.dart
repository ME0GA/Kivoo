import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_pass.dart';

/// The KIVOO PASS state as Cubit state — step 4 of the incremental
/// Cubit adoption (2026-12-11).
///
/// Provided at the app root: the hub header (season countdown), the
/// pass screen, and the premium badge on profile/social all display
/// it. [PoolPassService] stays the persistence layer (same prefs keys,
/// same season/claim rules); reward DELIVERY (granting coins, avatars,
/// tokens into the wallet/collections) stays where it was — the pass
/// screen grants what [claim] returns, exactly as before.
///
/// Freshness: claims and purchases made through this Cubit emit
/// immediately. Points banked without a BuildContext (match-end
/// progress, the store flipping premium on) land in prefs directly,
/// so [load] re-reads everything and display screens call it on entry.
class PassState {
  const PassState({
    this.loading = true,
    this.seasonNumber = 1,
    this.points = 0,
    this.hasPremium = false,
    this.freeClaimed = const <int>{},
    this.premiumClaimed = const <int>{},
    this.finalSegmentClaimed = false,
    this.seasonEndsAt,
    this.pastOfferAvailable = false,
    this.pastOfferLevel = 0,
  });

  final bool loading;
  final int seasonNumber;
  final int points;
  final bool hasPremium;
  final Set<int> freeClaimed;
  final Set<int> premiumClaimed;
  final bool finalSegmentClaimed;
  final DateTime? seasonEndsAt;
  final bool pastOfferAvailable;
  final int pastOfferLevel;

  int get level => PoolPassService.levelForPoints(points);

  PassState copyWith({
    bool? loading,
    int? seasonNumber,
    int? points,
    bool? hasPremium,
    Set<int>? freeClaimed,
    Set<int>? premiumClaimed,
    bool? finalSegmentClaimed,
    DateTime? seasonEndsAt,
    bool? pastOfferAvailable,
    int? pastOfferLevel,
  }) {
    return PassState(
      loading: loading ?? this.loading,
      seasonNumber: seasonNumber ?? this.seasonNumber,
      points: points ?? this.points,
      hasPremium: hasPremium ?? this.hasPremium,
      freeClaimed: freeClaimed ?? this.freeClaimed,
      premiumClaimed: premiumClaimed ?? this.premiumClaimed,
      finalSegmentClaimed: finalSegmentClaimed ?? this.finalSegmentClaimed,
      seasonEndsAt: seasonEndsAt ?? this.seasonEndsAt,
      pastOfferAvailable: pastOfferAvailable ?? this.pastOfferAvailable,
      pastOfferLevel: pastOfferLevel ?? this.pastOfferLevel,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PassState &&
          loading == other.loading &&
          seasonNumber == other.seasonNumber &&
          points == other.points &&
          hasPremium == other.hasPremium &&
          freeClaimed.length == other.freeClaimed.length &&
          freeClaimed.containsAll(other.freeClaimed) &&
          premiumClaimed.length == other.premiumClaimed.length &&
          premiumClaimed.containsAll(other.premiumClaimed) &&
          finalSegmentClaimed == other.finalSegmentClaimed &&
          seasonEndsAt == other.seasonEndsAt &&
          pastOfferAvailable == other.pastOfferAvailable &&
          pastOfferLevel == other.pastOfferLevel;

  @override
  int get hashCode => Object.hash(
    loading,
    seasonNumber,
    points,
    hasPremium,
    Object.hashAllUnordered(freeClaimed),
    Object.hashAllUnordered(premiumClaimed),
    finalSegmentClaimed,
    seasonEndsAt,
    pastOfferAvailable,
    pastOfferLevel,
  );
}

class PassCubit extends Cubit<PassState> {
  PassCubit(this._service) : super(const PassState());

  final PoolPassService _service;

  /// Re-reads the whole pass state (starting the season if needed, as
  /// the hub/pass screen always did) and emits.
  Future<void> load() async {
    final ends = await _service.ensureSeasonStarted();
    final season = await _service.seasonNumber();
    final points = await _service.points();
    final premium = await _service.hasPremium();
    final freeClaimed = await _service.freeClaimed();
    final premiumClaimed = await _service.premiumClaimed();
    final finalClaimed = await _service.finalSegmentClaimed();
    final pastOffer = await _service.pastOfferAvailable();
    final pastLevel = await _service.pastOfferLevel();
    if (isClosed) return;
    emit(
      PassState(
        loading: false,
        seasonNumber: season,
        points: points,
        hasPremium: premium,
        freeClaimed: freeClaimed,
        premiumClaimed: premiumClaimed,
        finalSegmentClaimed: finalClaimed,
        seasonEndsAt: ends,
        pastOfferAvailable: pastOffer,
        pastOfferLevel: pastLevel,
      ),
    );
  }

  /// Claims one level's rewards; the caller grants them (wallet /
  /// collections) exactly as before. Emits the new claimed sets.
  Future<List<PoolPassReward>> claim({
    required int level,
    required bool premium,
  }) async {
    final rewards = await _service.claim(level: level, premium: premium);
    if (rewards.isNotEmpty) await load();
    return rewards;
  }

  Future<List<PoolPassReward>> claimFinalSegment() async {
    final rewards = await _service.claimFinalSegment();
    if (rewards.isNotEmpty) await load();
    return rewards;
  }

  Future<List<PoolPassReward>> buyPastSeasonRewards(int reachedLevel) async {
    final rewards = await _service.buyPastSeasonRewards(reachedLevel);
    await load();
    return rewards;
  }

  Future<void> setPremium(bool value) async {
    await _service.setPremium(value);
    if (!isClosed) emit(state.copyWith(hasPremium: value));
  }

  /// Season transition check (the hub runs it on entry): when the
  /// season ended, the service archives it and returns the unclaimed
  /// free-track rewards; state reloads into the new season.
  Future<List<PoolPassReward>?> rolloverIfEnded() async {
    final unclaimed = await _service.rolloverIfEnded();
    if (unclaimed != null) await load();
    return unclaimed;
  }

  /// Banks pass points (mission claims) and emits the new total.
  Future<int> addPoints(int amount) async {
    final total = await _service.addPoints(amount);
    if (!isClosed) emit(state.copyWith(points: total));
    return total;
  }
}
