import 'package:flutter/foundation.dart';

/// Graphics quality, as Muse's segmented control offers it.
enum PoolGraphicsQuality { high, medium, low }

/// One switch on the settings screen.
///
/// [storageKey] is the key the value already lives under in the app, not a new
/// one: the sound and music switches are [SoundManager]'s own keys, vibration
/// and the aim guide are [PoolOptionsService]'s, and notifications are
/// [PushService]'s. A second truth for any of them is how a mute button stops
/// working, so the screen reads and writes the one that already exists.
@immutable
class PoolSettingSwitch {
  const PoolSettingSwitch({
    required this.id,
    required this.labelAr,
    required this.labelEn,
    required this.value,
    required this.storageKey,
    this.opensSystem = false,
  });

  final String id;
  final String labelAr;
  final String labelEn;
  final bool value;
  final String storageKey;

  /// True when flipping it is not only a stored flag: notifications also drop
  /// this device's push token, so the switch goes through the service that owns
  /// that, not straight to preferences.
  final bool opensSystem;

  String label(String language) => language == 'English' ? labelEn : labelAr;

  PoolSettingSwitch withValue(bool next) => PoolSettingSwitch(
        id: id,
        labelAr: labelAr,
        labelEn: labelEn,
        value: next,
        storageKey: storageKey,
        opensSystem: opensSystem,
      );

  static PoolSettingSwitch fromServer(Map<String, dynamic> raw, {required String storageKey, bool fallback = true}) {
    return PoolSettingSwitch(
      id: '${raw['id'] ?? ''}',
      labelAr: '${raw['labelAr'] ?? raw['label'] ?? ''}',
      labelEn: '${raw['labelEn'] ?? raw['label'] ?? ''}',
      value: raw['value'] is bool ? raw['value'] as bool : fallback,
      storageKey: storageKey,
    );
  }
}

/// Everything the settings screen draws.
///
/// The switches are the device's: their values come from the keys they already
/// live under and are written back to those same keys. The account block is the
/// signed-in player's, and the version string is the build's own package
/// version, never a literal.
@immutable
class PoolSettingsCatalog {
  const PoolSettingsCatalog({
    required this.playerName,
    required this.playerInitial,
    required this.level,
    required this.signedInWithAr,
    required this.signedInWithEn,
    required this.playSwitches,
    required this.accountSwitches,
    required this.graphicsQuality,
    required this.language,
    required this.version,
  });

  final String playerName;
  final String playerInitial;
  final int level;
  final String signedInWithAr;
  final String signedInWithEn;

  /// Right column, «اللعب».
  final List<PoolSettingSwitch> playSwitches;

  /// Left column, «الحساب والدعم», below the account row.
  final List<PoolSettingSwitch> accountSwitches;

  final PoolGraphicsQuality graphicsQuality;

  /// The app's language, as stored under `kivoo_language`.
  final String language;

  /// From the build's package info.
  final String version;

  String signedInWith(String language) =>
      language == 'English' ? signedInWithEn : signedInWithAr;

  PoolSettingsCatalog copyWith({
    List<PoolSettingSwitch>? playSwitches,
    List<PoolSettingSwitch>? accountSwitches,
    PoolGraphicsQuality? graphicsQuality,
    String? language,
  }) =>
      PoolSettingsCatalog(
        playerName: playerName,
        playerInitial: playerInitial,
        level: level,
        signedInWithAr: signedInWithAr,
        signedInWithEn: signedInWithEn,
        playSwitches: playSwitches ?? this.playSwitches,
        accountSwitches: accountSwitches ?? this.accountSwitches,
        graphicsQuality: graphicsQuality ?? this.graphicsQuality,
        language: language ?? this.language,
        version: version,
      );

  /// The keys the app already uses for these switches. Kept here so the screen
  /// and the services cannot drift apart: `isSfxEnabled`, `isMusicEnabled`
  /// (SoundManager), `pool_options_vibration`, `pool_options_aim_guide`
  /// (PoolOptionsService), `kivoo_notifications_enabled` (PushService).
  static const String sfxKey = 'isSfxEnabled';
  static const String musicKey = 'isMusicEnabled';
  static const String vibrationKey = 'pool_options_vibration';
  static const String aimGuideKey = 'pool_options_aim_guide';
  static const String notificationsKey = 'kivoo_notifications_enabled';

  /// Settings that had no home in the app before this screen. Under their own
  /// prefix so they cannot collide with anything that comes later.
  static const String ballNumbersKey = 'kivoo_settings_ball_numbers';
  static const String graphicsQualityKey = 'kivoo_settings_graphics_quality';
  static const String saveLocalKey = 'kivoo_settings_save_local';
  static const String languageKey = 'kivoo_language';

  /// What «حذف الحساب» says, in one string Mega can rewrite without touching
  /// the layout. It describes what happens today: a request is recorded and
  /// nothing deletes the account automatically, because the purge job the
  /// privacy page promises does not exist in this repo.
  static const String deleteWarningAr =
      'الحذف مش متاح من جوه التطبيق دلوقتي: الحساب مش بيتمسح أوتوماتيك، ولو عايز تمسحه كلّمنا وهنمسحه يدوياً — وبعد كده مش بيرجع.';
  static const String deleteWarningEn =
      'Deletion is not available inside the app yet: the account is not deleted automatically, and if you want it removed, contact us and we will remove it by hand. After that it cannot come back.';

  /// Muse's mock, for stills. The values are hers: everything on except the
  /// ball numbers, high graphics, Arabic.
  static PoolSettingsCatalog example({String version = '1.0.0+2'}) =>
      PoolSettingsCatalog(
        playerName: 'ميجا',
        playerInitial: 'م',
        level: 32,
        signedInWithAr: 'مسجّل دخول بجوجل',
        signedInWithEn: 'Signed in with Google',
        playSwitches: const <PoolSettingSwitch>[
          PoolSettingSwitch(
            id: 'sfx',
            labelAr: 'الصوت',
            labelEn: 'Sound',
            value: true,
            storageKey: sfxKey,
          ),
          PoolSettingSwitch(
            id: 'music',
            labelAr: 'الموسيقى',
            labelEn: 'Music',
            value: true,
            storageKey: musicKey,
          ),
          PoolSettingSwitch(
            id: 'vibration',
            labelAr: 'الاهتزاز',
            labelEn: 'Vibration',
            value: true,
            storageKey: vibrationKey,
          ),
          PoolSettingSwitch(
            id: 'aimGuide',
            labelAr: 'خط التوجيه في الماتشات',
            labelEn: 'Aim guide in matches',
            value: true,
            storageKey: aimGuideKey,
          ),
          PoolSettingSwitch(
            id: 'ballNumbers',
            labelAr: 'إظهار الأرقام على الكرات',
            labelEn: 'Show numbers on the balls',
            value: false,
            storageKey: ballNumbersKey,
          ),
        ],
        accountSwitches: const <PoolSettingSwitch>[
          PoolSettingSwitch(
            id: 'matchNotifications',
            labelAr: 'إشعارات الماتشات',
            labelEn: 'Match notifications',
            value: true,
            storageKey: notificationsKey,
            opensSystem: true,
          ),
          PoolSettingSwitch(
            id: 'saveLocal',
            labelAr: 'حفظ بيانات اللعب على الجهاز',
            labelEn: 'Save play data on this device',
            value: true,
            storageKey: saveLocalKey,
          ),
        ],
        graphicsQuality: PoolGraphicsQuality.high,
        language: 'ar',
        version: version,
      );
}
