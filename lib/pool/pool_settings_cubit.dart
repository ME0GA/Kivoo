import 'package:flutter_bloc/flutter_bloc.dart';

import 'pool_settings.dart';

/// The pool settings as Cubit state — the first piece of the incremental
/// Cubit adoption (2026-12-11).
///
/// The pattern, for every piece that follows:
/// - The STATE is one immutable object holding every value the UI reads.
/// - The CUBIT owns the state. The UI never mutates it directly; it calls
///   a Cubit method, the Cubit persists through the existing service and
///   emits a new state, and every BlocBuilder listening rebuilds.
/// - The SERVICE stays the persistence layer (SharedPreferences), so saved
///   values and their format do not change. One-shot readers (the game
///   screens reading the match config at match start) keep using the
///   service until their turn in the migration list.
class PoolSettingsState {
  const PoolSettingsState({
    this.loading = true,
    this.targetedAds = false,
    this.vipBadge = PoolVipBadgeVisibility.everyone,
    this.tableStickers = true,
    this.sensitivity = PoolCueSensitivity.normal,
    this.vibration = true,
    this.tapToAim = false,
    this.tapToShoot = false,
    this.aimingWheel = true,
    this.disableGuidelineOffline = false,
    this.powerLocation = PoolPowerBarLocation.right,
    this.powerOrientation = PoolPowerBarOrientation.horizontal,
    this.powerType = PoolPowerBarType.classic,
    this.disableChat = false,
    this.allowAddFriend = PoolVipBadgeVisibility.everyone,
    this.allowChallenges = PoolPrivacyScope.everyone,
    this.allowLobbyInvites = PoolPrivacyScope.everyone,
    this.showOnlineStatus = true,
    this.notifyFriendOnline = true,
    this.visibleToSuggested = true,
    this.spectators = PoolSpectatorScope.all,
    this.cheering = PoolCheeringScope.all,
    this.passNotifications = true,
  });

  /// True until [PoolSettingsCubit.load] has read the saved values.
  final bool loading;
  final bool targetedAds;
  final PoolVipBadgeVisibility vipBadge;
  final bool tableStickers;
  final PoolCueSensitivity sensitivity;
  final bool vibration;
  final bool tapToAim;
  final bool tapToShoot;
  final bool aimingWheel;
  final bool disableGuidelineOffline;
  final PoolPowerBarLocation powerLocation;
  final PoolPowerBarOrientation powerOrientation;
  final PoolPowerBarType powerType;
  final bool disableChat;
  final PoolVipBadgeVisibility allowAddFriend;
  final PoolPrivacyScope allowChallenges;
  final PoolPrivacyScope allowLobbyInvites;
  final bool showOnlineStatus;
  final bool notifyFriendOnline;
  final bool visibleToSuggested;
  final PoolSpectatorScope spectators;
  final PoolCheeringScope cheering;
  final bool passNotifications;

  PoolSettingsState copyWith({
    bool? loading,
    bool? targetedAds,
    PoolVipBadgeVisibility? vipBadge,
    bool? tableStickers,
    PoolCueSensitivity? sensitivity,
    bool? vibration,
    bool? tapToAim,
    bool? tapToShoot,
    bool? aimingWheel,
    bool? disableGuidelineOffline,
    PoolPowerBarLocation? powerLocation,
    PoolPowerBarOrientation? powerOrientation,
    PoolPowerBarType? powerType,
    bool? disableChat,
    PoolVipBadgeVisibility? allowAddFriend,
    PoolPrivacyScope? allowChallenges,
    PoolPrivacyScope? allowLobbyInvites,
    bool? showOnlineStatus,
    bool? notifyFriendOnline,
    bool? visibleToSuggested,
    PoolSpectatorScope? spectators,
    PoolCheeringScope? cheering,
    bool? passNotifications,
  }) {
    return PoolSettingsState(
      loading: loading ?? this.loading,
      targetedAds: targetedAds ?? this.targetedAds,
      vipBadge: vipBadge ?? this.vipBadge,
      tableStickers: tableStickers ?? this.tableStickers,
      sensitivity: sensitivity ?? this.sensitivity,
      vibration: vibration ?? this.vibration,
      tapToAim: tapToAim ?? this.tapToAim,
      tapToShoot: tapToShoot ?? this.tapToShoot,
      aimingWheel: aimingWheel ?? this.aimingWheel,
      disableGuidelineOffline:
          disableGuidelineOffline ?? this.disableGuidelineOffline,
      powerLocation: powerLocation ?? this.powerLocation,
      powerOrientation: powerOrientation ?? this.powerOrientation,
      powerType: powerType ?? this.powerType,
      disableChat: disableChat ?? this.disableChat,
      allowAddFriend: allowAddFriend ?? this.allowAddFriend,
      allowChallenges: allowChallenges ?? this.allowChallenges,
      allowLobbyInvites: allowLobbyInvites ?? this.allowLobbyInvites,
      showOnlineStatus: showOnlineStatus ?? this.showOnlineStatus,
      notifyFriendOnline: notifyFriendOnline ?? this.notifyFriendOnline,
      visibleToSuggested: visibleToSuggested ?? this.visibleToSuggested,
      spectators: spectators ?? this.spectators,
      cheering: cheering ?? this.cheering,
      passNotifications: passNotifications ?? this.passNotifications,
    );
  }

  // Value equality, so emitting an unchanged state does not rebuild the UI.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PoolSettingsState &&
          loading == other.loading &&
          targetedAds == other.targetedAds &&
          vipBadge == other.vipBadge &&
          tableStickers == other.tableStickers &&
          sensitivity == other.sensitivity &&
          vibration == other.vibration &&
          tapToAim == other.tapToAim &&
          tapToShoot == other.tapToShoot &&
          aimingWheel == other.aimingWheel &&
          disableGuidelineOffline == other.disableGuidelineOffline &&
          powerLocation == other.powerLocation &&
          powerOrientation == other.powerOrientation &&
          powerType == other.powerType &&
          disableChat == other.disableChat &&
          allowAddFriend == other.allowAddFriend &&
          allowChallenges == other.allowChallenges &&
          allowLobbyInvites == other.allowLobbyInvites &&
          showOnlineStatus == other.showOnlineStatus &&
          notifyFriendOnline == other.notifyFriendOnline &&
          visibleToSuggested == other.visibleToSuggested &&
          spectators == other.spectators &&
          cheering == other.cheering &&
          passNotifications == other.passNotifications;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    loading,
    targetedAds,
    vipBadge,
    tableStickers,
    sensitivity,
    vibration,
    tapToAim,
    tapToShoot,
    aimingWheel,
    disableGuidelineOffline,
    powerLocation,
    powerOrientation,
    powerType,
    disableChat,
    allowAddFriend,
    allowChallenges,
    allowLobbyInvites,
    showOnlineStatus,
    notifyFriendOnline,
    visibleToSuggested,
    spectators,
    cheering,
    passNotifications,
  ]);
}

/// Owns the pool settings state. Every setter persists through
/// [PoolSettingsService] first, then emits — the same order the settings
/// screen used with setState, so a failed save never shows as saved.
class PoolSettingsCubit extends Cubit<PoolSettingsState> {
  PoolSettingsCubit(this._service) : super(const PoolSettingsState());

  final PoolSettingsService _service;

  Future<void> load() async {
    final targetedAds = await _service.targetedAds();
    final vipBadge = await _service.vipBadgeVisibility();
    final tableStickers = await _service.tableStickers();
    final sensitivity = await _service.cueSensitivity();
    final vibration = await _service.vibrationEnabled();
    final tapToAim = await _service.tapToAim();
    final tapToShoot = await _service.tapToShoot();
    final aimingWheel = await _service.aimingWheel();
    final disableGuidelineOffline = await _service.disableGuidelineOffline();
    final powerLocation = await _service.powerBarLocation();
    final powerOrientation = await _service.powerBarOrientation();
    final powerType = await _service.powerBarType();
    final disableChat = await _service.disableChat();
    final allowAddFriend = await _service.allowAddFriend();
    final allowChallenges = await _service.allowChallenges();
    final allowLobbyInvites = await _service.allowLobbyInvites();
    final showOnlineStatus = await _service.showOnlineStatus();
    final notifyFriendOnline = await _service.notifyFriendOnline();
    final visibleToSuggested = await _service.visibleToSuggested();
    final spectators = await _service.spectators();
    final cheering = await _service.cheering();
    final passNotifications = await _service.passNotifications();
    if (isClosed) return;
    emit(
      PoolSettingsState(
        loading: false,
        targetedAds: targetedAds,
        vipBadge: vipBadge,
        tableStickers: tableStickers,
        sensitivity: sensitivity,
        vibration: vibration,
        tapToAim: tapToAim,
        tapToShoot: tapToShoot,
        aimingWheel: aimingWheel,
        disableGuidelineOffline: disableGuidelineOffline,
        powerLocation: powerLocation,
        powerOrientation: powerOrientation,
        powerType: powerType,
        disableChat: disableChat,
        allowAddFriend: allowAddFriend,
        allowChallenges: allowChallenges,
        allowLobbyInvites: allowLobbyInvites,
        showOnlineStatus: showOnlineStatus,
        notifyFriendOnline: notifyFriendOnline,
        visibleToSuggested: visibleToSuggested,
        spectators: spectators,
        cheering: cheering,
        passNotifications: passNotifications,
      ),
    );
  }

  Future<void> setTargetedAds(bool v) async {
    await _service.setTargetedAds(v);
    emit(state.copyWith(targetedAds: v));
  }

  Future<void> setVipBadge(PoolVipBadgeVisibility v) async {
    await _service.setVipBadgeVisibility(v);
    emit(state.copyWith(vipBadge: v));
  }

  Future<void> setTableStickers(bool v) async {
    await _service.setTableStickers(v);
    emit(state.copyWith(tableStickers: v));
  }

  Future<void> setSensitivity(PoolCueSensitivity v) async {
    await _service.setCueSensitivity(v);
    emit(state.copyWith(sensitivity: v));
  }

  Future<void> setVibration(bool v) async {
    await _service.setVibrationEnabled(v);
    emit(state.copyWith(vibration: v));
  }

  Future<void> setTapToAim(bool v) async {
    await _service.setTapToAim(v);
    emit(state.copyWith(tapToAim: v));
  }

  Future<void> setTapToShoot(bool v) async {
    await _service.setTapToShoot(v);
    emit(state.copyWith(tapToShoot: v));
  }

  Future<void> setAimingWheel(bool v) async {
    await _service.setAimingWheel(v);
    emit(state.copyWith(aimingWheel: v));
  }

  Future<void> setDisableGuidelineOffline(bool v) async {
    await _service.setDisableGuidelineOffline(v);
    emit(state.copyWith(disableGuidelineOffline: v));
  }

  Future<void> setPowerLocation(PoolPowerBarLocation v) async {
    await _service.setPowerBarLocation(v);
    emit(state.copyWith(powerLocation: v));
  }

  Future<void> setPowerOrientation(PoolPowerBarOrientation v) async {
    await _service.setPowerBarOrientation(v);
    emit(state.copyWith(powerOrientation: v));
  }

  Future<void> setPowerType(PoolPowerBarType v) async {
    await _service.setPowerBarType(v);
    emit(state.copyWith(powerType: v));
  }

  Future<void> setDisableChat(bool v) async {
    await _service.setDisableChat(v);
    emit(state.copyWith(disableChat: v));
  }

  Future<void> setAllowAddFriend(PoolVipBadgeVisibility v) async {
    await _service.setAllowAddFriend(v);
    emit(state.copyWith(allowAddFriend: v));
  }

  Future<void> setAllowChallenges(PoolPrivacyScope v) async {
    await _service.setAllowChallenges(v);
    emit(state.copyWith(allowChallenges: v));
  }

  Future<void> setAllowLobbyInvites(PoolPrivacyScope v) async {
    await _service.setAllowLobbyInvites(v);
    emit(state.copyWith(allowLobbyInvites: v));
  }

  Future<void> setShowOnlineStatus(bool v) async {
    await _service.setShowOnlineStatus(v);
    emit(state.copyWith(showOnlineStatus: v));
  }

  Future<void> setNotifyFriendOnline(bool v) async {
    await _service.setNotifyFriendOnline(v);
    emit(state.copyWith(notifyFriendOnline: v));
  }

  Future<void> setVisibleToSuggested(bool v) async {
    await _service.setVisibleToSuggested(v);
    emit(state.copyWith(visibleToSuggested: v));
  }

  Future<void> setSpectators(PoolSpectatorScope v) async {
    await _service.setSpectators(v);
    emit(state.copyWith(spectators: v));
  }

  Future<void> setCheering(PoolCheeringScope v) async {
    await _service.setCheering(v);
    emit(state.copyWith(cheering: v));
  }

  Future<void> setPassNotifications(bool v) async {
    await _service.setPassNotifications(v);
    emit(state.copyWith(passNotifications: v));
  }
}
