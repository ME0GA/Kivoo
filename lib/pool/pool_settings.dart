import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_options.dart';

/// The single persisted store for ALL pool settings (SharedPreferences,
/// keys prefixed `pool_settings_`).
///
/// Vibration + aim guide are NOT duplicated here: they DELEGATE to
/// [PoolOptionsService], which owns the `pool_options_vibration` /
/// `pool_options_aim_guide` keys, so the in-game ⋮ sheet and the
/// Settings screen can never disagree.
///
/// Privacy gates (add-friend / challenges / invites / spectators /
/// online status) are stored now and honored when those features land
/// in stage 3 — each Settings row says so in its subtitle.
///
/// [PoolSettingsMatchConfig.load] reads everything the match screens
/// need in one go, so a match never reads SharedPreferences mid-shot.

/// Version shown when package_info_plus cannot resolve the real one
/// (e.g. on web without the plugin). Read from pubspec.yaml — update
/// it here when the app version bumps.
const String kPoolVersionFallback = '1.0.0+2';

/// Cue sensitivity: how much the aim / pull-back drag moves per
/// pointer distance. Multipliers: slow 0.6, normal 1.0, fast 1.5.
enum PoolCueSensitivity { slow, normal, fast }

extension PoolCueSensitivityX on PoolCueSensitivity {
  double get multiplier => switch (this) {
        PoolCueSensitivity.slow => 0.6,
        PoolCueSensitivity.normal => 1.0,
        PoolCueSensitivity.fast => 1.5,
      };

  String get storageValue => name;

  static PoolCueSensitivity fromStorage(String? value) =>
      PoolCueSensitivity.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolCueSensitivity.normal,
      );
}

/// Which side of the controls row the power bar sits on.
enum PoolPowerBarLocation { left, right }

extension PoolPowerBarLocationX on PoolPowerBarLocation {
  static PoolPowerBarLocation fromStorage(String? value) =>
      PoolPowerBarLocation.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolPowerBarLocation.right,
      );
}

/// Horizontal = the bottom slider; vertical = a bar on the side.
enum PoolPowerBarOrientation { horizontal, vertical }

extension PoolPowerBarOrientationX on PoolPowerBarOrientation {
  static PoolPowerBarOrientation fromStorage(String? value) =>
      PoolPowerBarOrientation.values.firstWhere(
        (v) => v.name == value,
        // Fresh install: the vertical side bar (the video's default).
        orElse: () => PoolPowerBarOrientation.vertical,
      );
}

/// Classic = the current gold look, modern = rounded gradient bar,
/// slider = a plain Material slider.
enum PoolPowerBarType { classic, modern, slider }

extension PoolPowerBarTypeX on PoolPowerBarType {
  static PoolPowerBarType fromStorage(String? value) =>
      PoolPowerBarType.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolPowerBarType.classic,
      );
}

/// Who sees the VIP badge on the opponent's profile in a match.
enum PoolVipBadgeVisibility { everyone, noOne }

extension PoolVipBadgeVisibilityX on PoolVipBadgeVisibility {
  static PoolVipBadgeVisibility fromStorage(String? value) =>
      PoolVipBadgeVisibility.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolVipBadgeVisibility.everyone,
      );
}

/// Who may add / challenge / invite: everyone, or friends only.
/// (Add-as-friend uses everyone / no-one instead — see
/// [PoolSettingsService.allowAddFriend].)
enum PoolPrivacyScope { everyone, friendsOnly }

extension PoolPrivacyScopeX on PoolPrivacyScope {
  static PoolPrivacyScope fromStorage(String? value) =>
      PoolPrivacyScope.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolPrivacyScope.everyone,
      );
}

/// Who may spectate a match.
enum PoolSpectatorScope { all, friendsOnly, dontAllow }

extension PoolSpectatorScopeX on PoolSpectatorScope {
  static PoolSpectatorScope fromStorage(String? value) =>
      PoolSpectatorScope.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolSpectatorScope.all,
      );
}

/// Win-celebration cheer on the result screen: every win, or only
/// your own win.
enum PoolCheeringScope { all, mineOnly }

extension PoolCheeringScopeX on PoolCheeringScope {
  static PoolCheeringScope fromStorage(String? value) =>
      PoolCheeringScope.values.firstWhere(
        (v) => v.name == value,
        orElse: () => PoolCheeringScope.all,
      );
}

/// What the match screens need from Settings, read in one load.
///
/// NOTE: this is NOT [PoolMatchConfig] (lib/pool/pool_match.dart —
/// mode / difficulty / cueId). That name was already taken, so the
/// settings-side match config lives here under its own name.
class PoolSettingsMatchConfig {
  const PoolSettingsMatchConfig({
    required this.sensitivityMultiplier,
    required this.tapToAim,
    required this.tapToShoot,
    required this.aimingWheel,
    required this.powerBarLocation,
    required this.powerBarOrientation,
    required this.powerBarType,
    required this.aimGuideOn,
    required this.disableGuidelineOffline,
    required this.tableStickers,
    required this.chatEnabled,
    required this.cheering,
  });

  /// The factory defaults (same as a fresh install).
  const PoolSettingsMatchConfig.defaults()
      : sensitivityMultiplier = 1.0,
        tapToAim = false,
        tapToShoot = false,
        aimingWheel = true,
        // Right in landscape, like the reference match screen: the
        // gauge sits on the right edge of the bar. The recording's own
        // left placement is the portrait build, where the orientation
        // setting does the work. A stored user choice still wins over
        // this default, and the stored-value fallback below agrees.
        powerBarLocation = PoolPowerBarLocation.right,
        powerBarOrientation = PoolPowerBarOrientation.vertical,
        powerBarType = PoolPowerBarType.classic,
        aimGuideOn = true,
        disableGuidelineOffline = false,
        tableStickers = true,
        chatEnabled = true,
        cheering = PoolCheeringScope.all;

  final double sensitivityMultiplier;
  final bool tapToAim;
  final bool tapToShoot;
  final bool aimingWheel;
  final PoolPowerBarLocation powerBarLocation;
  final PoolPowerBarOrientation powerBarOrientation;
  final PoolPowerBarType powerBarType;

  /// The in-game ⋮ sheet's aim-guide switch.
  final bool aimGuideOn;

  /// Settings' "Disable guideline in Offline Mode".
  final bool disableGuidelineOffline;

  final bool tableStickers;
  final bool chatEnabled;
  final PoolCheeringScope cheering;

  /// The aim line + ghost ball show only when BOTH allow it: the
  /// in-game aim-guide switch AND (in offline matches) the Settings
  /// "Disable guideline in Offline Mode" flag. Online matches ignore
  /// the offline flag.
  bool guidelineEnabled({required bool offline}) =>
      aimGuideOn && !(offline && disableGuidelineOffline);

  /// Pull-back power from a drag distance: power = dist / 25 *
  /// sensitivity, clamped 0.05..1 (the 25 is the table's existing
  /// pull-back scale; sensitivity only scales it).
  static double powerForPullDistance(double dist, double multiplier) =>
      (dist / 25 * multiplier).clamp(0.05, 1.0);

  /// Aim-drag with sensitivity: move the current angle toward the
  /// target angle by [multiplier] of the shortest-path delta, so a
  /// slow cue turns sluggishly and a fast cue snaps to the pointer.
  /// At 1.0 the angle lands exactly on the target.
  static double applyAimSensitivity(
    double current,
    double target,
    double multiplier,
  ) {
    var delta = target - current;
    // Shortest path around the circle.
    while (delta > 3.141592653589793) {
      delta -= 2 * 3.141592653589793;
    }
    while (delta < -3.141592653589793) {
      delta += 2 * 3.141592653589793;
    }
    return current + delta * multiplier;
  }
}

/// Double-confirm guard for Delete Account: dialog 1 is a warning the
/// user must accept, dialog 2 requires typing DELETE. Pure logic, so
/// it is unit-testable without touching Firebase.
bool poolDeleteAccountSecondConfirm(String typed) =>
    typed.trim().toUpperCase() == 'DELETE';

bool poolDeleteAccountCanProceed({
  required bool warningConfirmed,
  required String typedConfirmation,
}) =>
    warningConfirmed && poolDeleteAccountSecondConfirm(typedConfirmation);

class PoolSettingsService {
  static const _targetedAdsKey = 'pool_settings_targeted_ads';
  static const _vipBadgeKey = 'pool_settings_vip_badge';
  static const _tableStickersKey = 'pool_settings_table_stickers';
  static const _sensitivityKey = 'pool_settings_cue_sensitivity';
  static const _tapToAimKey = 'pool_settings_tap_to_aim';
  static const _tapToShootKey = 'pool_settings_tap_to_shoot';
  static const _aimingWheelKey = 'pool_settings_aiming_wheel';
  static const _disableGuidelineOfflineKey =
      'pool_settings_disable_guideline_offline';
  static const _powerBarLocationKey = 'pool_settings_power_bar_location';
  static const _powerBarOrientationKey =
      'pool_settings_power_bar_orientation';
  static const _powerBarTypeKey = 'pool_settings_power_bar_type';
  static const _disableChatKey = 'pool_settings_disable_chat';
  static const _chatOrderKey = 'pool_settings_chat_order';
  static const _allowAddFriendKey = 'pool_settings_allow_add_friend';
  static const _allowChallengesKey = 'pool_settings_allow_challenges';
  static const _allowLobbyInvitesKey = 'pool_settings_allow_lobby_invites';
  static const _showOnlineStatusKey = 'pool_settings_show_online_status';
  static const _notifyFriendOnlineKey = 'pool_settings_notify_friend_online';
  static const _visibleToSuggestedKey = 'pool_settings_visible_suggested';
  static const _spectatorsKey = 'pool_settings_spectators';
  static const _cheeringKey = 'pool_settings_cheering';
  static const _passNotificationsKey = 'pool_settings_pass_notifications';
  static const _autoRotateKey = 'pool_settings_auto_rotate';

  final PoolOptionsService _options = PoolOptionsService();

  Future<bool> _getBool(String key, bool fallback) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key) ?? fallback;
  }

  Future<void> _setBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  Future<String> _getString(String key, String fallback) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key) ?? fallback;
  }

  Future<void> _setString(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  // --- Delegated to PoolOptionsService (same keys, never duplicated) ---

  Future<bool> vibrationEnabled() => _options.vibrationEnabled();
  Future<void> setVibrationEnabled(bool v) =>
      _options.setVibrationEnabled(v);
  Future<bool> aimGuideEnabled() => _options.aimGuideEnabled();
  Future<void> setAimGuideEnabled(bool v) => _options.setAimGuideEnabled(v);

  // --- General ---

  Future<bool> targetedAds() => _getBool(_targetedAdsKey, false);
  Future<void> setTargetedAds(bool v) => _setBool(_targetedAdsKey, v);

  Future<PoolVipBadgeVisibility> vipBadgeVisibility() async =>
      PoolVipBadgeVisibilityX.fromStorage(
        await _getString(_vipBadgeKey, PoolVipBadgeVisibility.everyone.name),
      );
  Future<void> setVipBadgeVisibility(PoolVipBadgeVisibility v) =>
      _setString(_vipBadgeKey, v.name);

  // --- Table / controls ---

  Future<bool> tableStickers() => _getBool(_tableStickersKey, true);
  Future<void> setTableStickers(bool v) => _setBool(_tableStickersKey, v);

  Future<PoolCueSensitivity> cueSensitivity() async =>
      PoolCueSensitivityX.fromStorage(
        await _getString(
          _sensitivityKey,
          PoolCueSensitivity.normal.name,
        ),
      );
  Future<void> setCueSensitivity(PoolCueSensitivity v) =>
      _setString(_sensitivityKey, v.name);

  Future<bool> tapToAim() => _getBool(_tapToAimKey, false);
  Future<void> setTapToAim(bool v) => _setBool(_tapToAimKey, v);

  Future<bool> tapToShoot() => _getBool(_tapToShootKey, false);
  Future<void> setTapToShoot(bool v) => _setBool(_tapToShootKey, v);

  Future<bool> aimingWheel() => _getBool(_aimingWheelKey, true);
  Future<void> setAimingWheel(bool v) => _setBool(_aimingWheelKey, v);

  Future<bool> disableGuidelineOffline() =>
      _getBool(_disableGuidelineOfflineKey, false);
  Future<void> setDisableGuidelineOffline(bool v) =>
      _setBool(_disableGuidelineOfflineKey, v);

  Future<PoolPowerBarLocation> powerBarLocation() async =>
      PoolPowerBarLocationX.fromStorage(
        await _getString(
          _powerBarLocationKey,
          // The reference's match screen has the gauge on the right
          // edge; a fresh install with no stored value must land there
          // too, not only the const defaults.
          PoolPowerBarLocation.right.name,
        ),
      );
  Future<void> setPowerBarLocation(PoolPowerBarLocation v) =>
      _setString(_powerBarLocationKey, v.name);

  Future<PoolPowerBarOrientation> powerBarOrientation() async =>
      PoolPowerBarOrientationX.fromStorage(
        await _getString(
          _powerBarOrientationKey,
          PoolPowerBarOrientation.vertical.name,
        ),
      );
  Future<void> setPowerBarOrientation(PoolPowerBarOrientation v) =>
      _setString(_powerBarOrientationKey, v.name);

  Future<PoolPowerBarType> powerBarType() async =>
      PoolPowerBarTypeX.fromStorage(
        await _getString(_powerBarTypeKey, PoolPowerBarType.classic.name),
      );
  Future<void> setPowerBarType(PoolPowerBarType v) =>
      _setString(_powerBarTypeKey, v.name);

  // --- Chat ---

  Future<bool> disableChat() => _getBool(_disableChatKey, false);
  Future<void> setDisableChat(bool v) => _setBool(_disableChatKey, v);

  /// Ordered phrases per chat pack, stored as one JSON map
  /// `{packId: [phrase, ...]}`. A pack with no stored order returns
  /// its [defaults] in their original order.
  Future<List<String>> chatOrderForPack(
    String packId,
    List<String> defaults,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_chatOrderKey);
    if (raw == null || raw.isEmpty) return List<String>.from(defaults);
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return List<String>.from(defaults);
      final stored = decoded[packId];
      if (stored is! List) return List<String>.from(defaults);
      final ordered = stored.whereType<String>().toList();
      // Keep any phrases added to the pack later, in pack order.
      for (final d in defaults) {
        if (!ordered.contains(d)) ordered.add(d);
      }
      // Drop phrases that no longer exist in the pack.
      ordered.retainWhere(defaults.contains);
      return ordered;
    } catch (_) {
      return List<String>.from(defaults);
    }
  }

  Future<void> setChatOrderForPack(
    String packId,
    List<String> ordered,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> all = <String, dynamic>{};
    final raw = prefs.getString(_chatOrderKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) all = decoded;
      } catch (_) {
        all = <String, dynamic>{};
      }
    }
    all[packId] = ordered;
    await prefs.setString(_chatOrderKey, jsonEncode(all));
  }

  // --- Privacy gates (stored now, honored when stage 3 lands) ---

  /// Who may send a friend request: everyone or no-one.
  Future<PoolVipBadgeVisibility> allowAddFriend() async =>
      PoolVipBadgeVisibilityX.fromStorage(
        await _getString(
          _allowAddFriendKey,
          PoolVipBadgeVisibility.everyone.name,
        ),
      );
  Future<void> setAllowAddFriend(PoolVipBadgeVisibility v) =>
      _setString(_allowAddFriendKey, v.name);

  Future<PoolPrivacyScope> allowChallenges() async =>
      PoolPrivacyScopeX.fromStorage(
        await _getString(
          _allowChallengesKey,
          PoolPrivacyScope.everyone.name,
        ),
      );
  Future<void> setAllowChallenges(PoolPrivacyScope v) =>
      _setString(_allowChallengesKey, v.name);

  Future<PoolPrivacyScope> allowLobbyInvites() async =>
      PoolPrivacyScopeX.fromStorage(
        await _getString(
          _allowLobbyInvitesKey,
          PoolPrivacyScope.everyone.name,
        ),
      );
  Future<void> setAllowLobbyInvites(PoolPrivacyScope v) =>
      _setString(_allowLobbyInvitesKey, v.name);

  Future<bool> showOnlineStatus() => _getBool(_showOnlineStatusKey, true);
  Future<void> setShowOnlineStatus(bool v) =>
      _setBool(_showOnlineStatusKey, v);

  Future<bool> notifyFriendOnline() => _getBool(_notifyFriendOnlineKey, true);
  Future<void> setNotifyFriendOnline(bool v) =>
      _setBool(_notifyFriendOnlineKey, v);

  Future<bool> visibleToSuggested() => _getBool(_visibleToSuggestedKey, true);
  Future<void> setVisibleToSuggested(bool v) =>
      _setBool(_visibleToSuggestedKey, v);

  Future<PoolSpectatorScope> spectators() async =>
      PoolSpectatorScopeX.fromStorage(
        await _getString(_spectatorsKey, PoolSpectatorScope.all.name),
      );
  Future<void> setSpectators(PoolSpectatorScope v) =>
      _setString(_spectatorsKey, v.name);

  // --- Results / notifications / orientation ---

  Future<PoolCheeringScope> cheering() async =>
      PoolCheeringScopeX.fromStorage(
        await _getString(_cheeringKey, PoolCheeringScope.all.name),
      );
  Future<void> setCheering(PoolCheeringScope v) =>
      _setString(_cheeringKey, v.name);

  Future<bool> passNotifications() => _getBool(_passNotificationsKey, true);
  Future<void> setPassNotifications(bool v) =>
      _setBool(_passNotificationsKey, v);

  Future<bool> autoRotate() => _getBool(_autoRotateKey, false);
  Future<void> setAutoRotate(bool v) => _setBool(_autoRotateKey, v);

  /// Read everything the match screens need in one go.
  Future<PoolSettingsMatchConfig> loadMatchConfig({
    required bool offline,
  }) async {
    final sensitivity = await cueSensitivity();
    final aimGuide = await aimGuideEnabled();
    final disableGuideline = await disableGuidelineOffline();
    return PoolSettingsMatchConfig(
      sensitivityMultiplier: sensitivity.multiplier,
      tapToAim: await tapToAim(),
      tapToShoot: await tapToShoot(),
      aimingWheel: await aimingWheel(),
      powerBarLocation: await powerBarLocation(),
      powerBarOrientation: await powerBarOrientation(),
      powerBarType: await powerBarType(),
      aimGuideOn: aimGuide,
      disableGuidelineOffline: disableGuideline,
      tableStickers: await tableStickers(),
      chatEnabled: !(await disableChat()),
      cheering: await cheering(),
    );
  }

  /// The aim guide for a match: composed from the in-game switch and
  /// the offline flag, without loading the whole config.
  Future<bool> guidelineEnabled({required bool offline}) async {
    final aimGuide = await aimGuideEnabled();
    if (!aimGuide) return false;
    if (offline && await disableGuidelineOffline()) return false;
    return true;
  }

  // --- Orientation (scoped to the pool world only) ---

  /// Lock the pool world to landscape.
  ///
  /// The pool is a landscape place for its whole life (Mega, 2026-12-07:
  /// the screen must be landscape by force as long as billiards is
  /// running), so entering it turns the phone and [restoreOrientation]
  /// gives it back on the way out. The rest of the app is never
  /// touched.
  ///
  /// [autoRotate] is still passed by the callers that own the setting,
  /// but it no longer decides the pool's orientation: there is no
  /// portrait pool to fall back to, so both values lock landscape.
  static Future<void> applyOrientation({required bool autoRotate}) async {
    try {
      await SystemChrome.setPreferredOrientations(
        const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      );
    } catch (_) {
      // Web / platforms without orientation control: ignore.
    }
  }

  /// Give orientation control back to the system (all orientations).
  static Future<void> restoreOrientation() async {
    try {
      await SystemChrome.setPreferredOrientations(
        DeviceOrientation.values,
      );
    } catch (_) {}
  }

  // --- Version ---

  /// The app's REAL version + build (`1.0.0+2`), or
  /// [kPoolVersionFallback] when package_info_plus cannot resolve
  /// (web without the plugin, or any platform error). [loadInfo] is
  /// injectable so tests can cover both paths.
  Future<String> appVersionLabel({
    Future<PackageInfo> Function()? loadInfo,
  }) async {
    try {
      final info = await (loadInfo?.call() ?? PackageInfo.fromPlatform());
      final build = info.buildNumber.isEmpty ? '' : '+${info.buildNumber}';
      final label = '${info.version}$build';
      return label.isEmpty || label == '+' ? kPoolVersionFallback : label;
    } catch (_) {
      return kPoolVersionFallback;
    }
  }
}

