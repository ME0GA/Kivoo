import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_missions.dart';

/// Today's daily missions as Cubit state — step 4 of the incremental
/// Cubit adoption (2026-12-11).
///
/// Provided at the app root: the hub mission counts and the mission
/// strip display it, the missions sheet claims through it.
/// [PoolMissionsService] stays the persistence/rules layer (same prefs,
/// same daily reset, same slot-4/box rules); reward delivery (coins,
/// pass points) stays with the sheet that claims, as before.
///
/// Freshness: claims/unlocks/box takes through this Cubit emit
/// immediately. Progress banked without a BuildContext (match-end
/// recording) lands in prefs directly, so [load] re-reads and display
/// screens call it on entry.
class MissionsState {
  const MissionsState({
    this.loading = true,
    this.missions = const <PoolMissionState>[],
    this.boxProgress = 0,
    this.hasSlot4 = false,
  });

  final bool loading;
  final List<PoolMissionState> missions;
  final int boxProgress;
  final bool hasSlot4;

  int get doneCount => missions.where((m) => m.done).length;
  int get totalCount => missions.length;
  bool get boxReady => boxProgress >= PoolMissionsService.boxProgressTarget;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MissionsState &&
          loading == other.loading &&
          boxProgress == other.boxProgress &&
          hasSlot4 == other.hasSlot4 &&
          missions.length == other.missions.length &&
          _sameMissions(missions, other.missions);

  static bool _sameMissions(
    List<PoolMissionState> a,
    List<PoolMissionState> b,
  ) {
    for (var i = 0; i < a.length; i++) {
      if (a[i].def.id != b[i].def.id ||
          a[i].progress != b[i].progress ||
          a[i].claimed != b[i].claimed ||
          a[i].locked != b[i].locked) {
        return false;
      }
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    loading,
    boxProgress,
    hasSlot4,
    Object.hashAll(
      missions.map((m) => Object.hash(m.def.id, m.progress, m.claimed)),
    ),
  );
}

class MissionsCubit extends Cubit<MissionsState> {
  MissionsCubit(this._service) : super(const MissionsState());

  final PoolMissionsService _service;

  Future<void> load() async {
    final missions = await _service.todaysMissions();
    final box = await _service.boxProgress();
    final slot4 = await _service.hasSlot4();
    if (isClosed) return;
    emit(
      MissionsState(
        loading: false,
        missions: missions,
        boxProgress: box,
        hasSlot4: slot4,
      ),
    );
  }

  /// Claims a finished mission; the caller grants the coins/points.
  Future<PoolMissionDef?> claim(String missionId) async {
    final def = await _service.claim(missionId);
    if (def != null) await load();
    return def;
  }

  Future<bool> takeBox() async {
    final taken = await _service.takeBox();
    if (taken) await load();
    return taken;
  }

  Future<void> unlockSlot4() async {
    await _service.unlockSlot4();
    await load();
  }
}
