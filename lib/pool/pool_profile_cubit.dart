import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_match.dart';
import 'pool_profile.dart';

/// The pool profile stats as Cubit state — step 3 of the incremental
/// Cubit adoption (2026-12-11).
///
/// Provided at the app root with [SoundCubit]: the hub header and the
/// profile screen display these numbers, and a finished match updates
/// them, so they are app-wide state, not one screen's.
///
/// [PoolProfileService] stays the persistence layer (SharedPreferences,
/// same keys, same format). What is deliberately NOT in this state:
/// the equipped cue and cue charge (match configuration, read one-shot
/// at match start and drained per shot — the ownership service and the
/// match screens own those), and the hub theme (a display preference
/// the hub theme picker owns).
///
/// Freshness: mutations the UI makes go through this Cubit and emit
/// immediately (a recorded match, a country change). Match stats that
/// [PoolProgress] banks without a BuildContext (lifetime winnings,
/// balls potted, streaks) land in prefs directly, so [load] re-reads
/// everything and the display screens call it on entry — the same
/// freshness the screens had reading prefs themselves, plus live
/// updates while they are open.
class ProfileState {
  const ProfileState({
    this.loading = true,
    this.xp = 0,
    this.gamesPlayed = 0,
    this.gamesWon = 0,
    this.lifetimeWinnings = 0,
    this.ballsPotted = 0,
    this.bestWinStreak = 0,
    this.cheersReceived = 0,
    this.cheersSent = 0,
    this.tournamentsWon = 0,
    this.countryCode = PoolProfileService.defaultCountryCode,
  });

  final bool loading;
  final int xp;
  final int gamesPlayed;
  final int gamesWon;
  final int lifetimeWinnings;
  final int ballsPotted;
  final int bestWinStreak;
  final int cheersReceived;
  final int cheersSent;
  final int tournamentsWon;
  final String countryCode;

  int get level => PoolProfileService.levelForXp(xp);

  ProfileState copyWith({
    bool? loading,
    int? xp,
    int? gamesPlayed,
    int? gamesWon,
    int? lifetimeWinnings,
    int? ballsPotted,
    int? bestWinStreak,
    int? cheersReceived,
    int? cheersSent,
    int? tournamentsWon,
    String? countryCode,
  }) {
    return ProfileState(
      loading: loading ?? this.loading,
      xp: xp ?? this.xp,
      gamesPlayed: gamesPlayed ?? this.gamesPlayed,
      gamesWon: gamesWon ?? this.gamesWon,
      lifetimeWinnings: lifetimeWinnings ?? this.lifetimeWinnings,
      ballsPotted: ballsPotted ?? this.ballsPotted,
      bestWinStreak: bestWinStreak ?? this.bestWinStreak,
      cheersReceived: cheersReceived ?? this.cheersReceived,
      cheersSent: cheersSent ?? this.cheersSent,
      tournamentsWon: tournamentsWon ?? this.tournamentsWon,
      countryCode: countryCode ?? this.countryCode,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProfileState &&
          loading == other.loading &&
          xp == other.xp &&
          gamesPlayed == other.gamesPlayed &&
          gamesWon == other.gamesWon &&
          lifetimeWinnings == other.lifetimeWinnings &&
          ballsPotted == other.ballsPotted &&
          bestWinStreak == other.bestWinStreak &&
          cheersReceived == other.cheersReceived &&
          cheersSent == other.cheersSent &&
          tournamentsWon == other.tournamentsWon &&
          countryCode == other.countryCode;

  @override
  int get hashCode => Object.hash(
    loading,
    xp,
    gamesPlayed,
    gamesWon,
    lifetimeWinnings,
    ballsPotted,
    bestWinStreak,
    cheersReceived,
    cheersSent,
    tournamentsWon,
    countryCode,
  );
}

class ProfileCubit extends Cubit<ProfileState> {
  ProfileCubit(this._service) : super(const ProfileState());

  final PoolProfileService _service;

  /// Re-reads every stat from the service and emits. Display screens
  /// call this on entry (see the freshness note above).
  Future<void> load() async {
    final xp = await _service.xp();
    final games = await _service.gamesPlayed();
    final wins = await _service.gamesWon();
    final lifetime = await _service.lifetimeWinnings();
    final balls = await _service.ballsPotted();
    final bestStreak = await _service.bestWinStreak();
    final cheersIn = await _service.cheersReceived();
    final cheersOut = await _service.cheersSent();
    final tournaments = await _service.tournamentsWon();
    final country = await _service.countryCode();
    if (isClosed) return;
    emit(
      ProfileState(
        loading: false,
        xp: xp,
        gamesPlayed: games,
        gamesWon: wins,
        lifetimeWinnings: lifetime,
        ballsPotted: balls,
        bestWinStreak: bestStreak,
        cheersReceived: cheersIn,
        cheersSent: cheersOut,
        tournamentsWon: tournaments,
        countryCode: country,
      ),
    );
  }

  /// Banks a finished match (XP + game/win counts) and emits, so the
  /// hub header and profile reflect it without a reload. Returns the
  /// gain for the result screen's level-up celebration, as before.
  Future<PoolXpGain> recordMatch(PoolMatchResult result) async {
    final gain = await _service.recordMatch(result);
    final games = await _service.gamesPlayed();
    final wins = await _service.gamesWon();
    if (!isClosed) {
      emit(
        state.copyWith(
          loading: false,
          xp: gain.xp,
          gamesPlayed: games,
          gamesWon: wins,
        ),
      );
    }
    return gain;
  }

  Future<void> setCountryCode(String code) async {
    await _service.setCountryCode(code);
    if (!isClosed) emit(state.copyWith(countryCode: code));
  }
}
