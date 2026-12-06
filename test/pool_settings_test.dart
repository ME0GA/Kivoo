import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_options.dart';
import 'package:kivoo/pool/pool_settings.dart';
import 'package:kivoo/services/sound_manager.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    SoundManager.isSfxEnabled = false;
  });

  group('PoolSettingsService defaults', () {
    test('every setting starts at its documented default', () async {
      final s = PoolSettingsService();
      expect(await s.targetedAds(), false);
      expect(
        await s.vipBadgeVisibility(),
        PoolVipBadgeVisibility.everyone,
      );
      expect(await s.tableStickers(), true);
      expect(await s.cueSensitivity(), PoolCueSensitivity.normal);
      expect((await s.cueSensitivity()).multiplier, 1.0);
      expect(await s.vibrationEnabled(), true);
      expect(await s.aimGuideEnabled(), true);
      expect(await s.tapToAim(), false);
      expect(await s.tapToShoot(), false);
      expect(await s.aimingWheel(), true);
      expect(await s.disableGuidelineOffline(), false);
      expect(await s.powerBarLocation(), PoolPowerBarLocation.right);
      expect(
        await s.powerBarOrientation(),
        PoolPowerBarOrientation.horizontal,
      );
      expect(await s.powerBarType(), PoolPowerBarType.classic);
      expect(await s.disableChat(), false);
      expect(await s.allowAddFriend(), PoolVipBadgeVisibility.everyone);
      expect(await s.allowChallenges(), PoolPrivacyScope.everyone);
      expect(await s.allowLobbyInvites(), PoolPrivacyScope.everyone);
      expect(await s.showOnlineStatus(), true);
      expect(await s.notifyFriendOnline(), true);
      expect(await s.visibleToSuggested(), true);
      expect(await s.spectators(), PoolSpectatorScope.all);
      expect(await s.cheering(), PoolCheeringScope.all);
      expect(await s.passNotifications(), true);
      expect(await s.autoRotate(), false);
    });
  });

  group('persistence round-trip', () {
    test('set → reload → same value for every setting', () async {
      final s = PoolSettingsService();
      await s.setTargetedAds(true);
      await s.setVipBadgeVisibility(PoolVipBadgeVisibility.noOne);
      await s.setTableStickers(false);
      await s.setCueSensitivity(PoolCueSensitivity.fast);
      await s.setVibrationEnabled(false);
      await s.setAimGuideEnabled(false);
      await s.setTapToAim(true);
      await s.setTapToShoot(true);
      await s.setAimingWheel(false);
      await s.setDisableGuidelineOffline(true);
      await s.setPowerBarLocation(PoolPowerBarLocation.left);
      await s.setPowerBarOrientation(PoolPowerBarOrientation.vertical);
      await s.setPowerBarType(PoolPowerBarType.modern);
      await s.setDisableChat(true);
      await s.setAllowAddFriend(PoolVipBadgeVisibility.noOne);
      await s.setAllowChallenges(PoolPrivacyScope.friendsOnly);
      await s.setAllowLobbyInvites(PoolPrivacyScope.friendsOnly);
      await s.setShowOnlineStatus(false);
      await s.setNotifyFriendOnline(false);
      await s.setVisibleToSuggested(false);
      await s.setSpectators(PoolSpectatorScope.dontAllow);
      await s.setCheering(PoolCheeringScope.mineOnly);
      await s.setPassNotifications(false);
      await s.setAutoRotate(true);

      // A fresh instance reads the same stored values back.
      final reloaded = PoolSettingsService();
      expect(await reloaded.targetedAds(), true);
      expect(
        await reloaded.vipBadgeVisibility(),
        PoolVipBadgeVisibility.noOne,
      );
      expect(await reloaded.tableStickers(), false);
      expect(await reloaded.cueSensitivity(), PoolCueSensitivity.fast);
      expect((await reloaded.cueSensitivity()).multiplier, 1.5);
      expect(await reloaded.vibrationEnabled(), false);
      expect(await reloaded.aimGuideEnabled(), false);
      expect(await reloaded.tapToAim(), true);
      expect(await reloaded.tapToShoot(), true);
      expect(await reloaded.aimingWheel(), false);
      expect(await reloaded.disableGuidelineOffline(), true);
      expect(await reloaded.powerBarLocation(), PoolPowerBarLocation.left);
      expect(
        await reloaded.powerBarOrientation(),
        PoolPowerBarOrientation.vertical,
      );
      expect(await reloaded.powerBarType(), PoolPowerBarType.modern);
      expect(await reloaded.disableChat(), true);
      expect(await reloaded.allowAddFriend(), PoolVipBadgeVisibility.noOne);
      expect(
        await reloaded.allowChallenges(),
        PoolPrivacyScope.friendsOnly,
      );
      expect(
        await reloaded.allowLobbyInvites(),
        PoolPrivacyScope.friendsOnly,
      );
      expect(await reloaded.showOnlineStatus(), false);
      expect(await reloaded.notifyFriendOnline(), false);
      expect(await reloaded.visibleToSuggested(), false);
      expect(await reloaded.spectators(), PoolSpectatorScope.dontAllow);
      expect(await reloaded.cheering(), PoolCheeringScope.mineOnly);
      expect(await reloaded.passNotifications(), false);
      expect(await reloaded.autoRotate(), true);

      // Slow sensitivity maps to 0.6.
      await reloaded.setCueSensitivity(PoolCueSensitivity.slow);
      expect(
        (await PoolSettingsService().cueSensitivity()).multiplier,
        0.6,
      );
    });
  });

  group('vibration + aim guide delegate to PoolOptionsService', () {
    test('same keys: set in Settings, read in the options sheet', () async {
      final settings = PoolSettingsService();
      final options = PoolOptionsService();
      await settings.setVibrationEnabled(false);
      await settings.setAimGuideEnabled(false);
      expect(await options.vibrationEnabled(), false);
      expect(await options.aimGuideEnabled(), false);
      await options.setVibrationEnabled(true);
      await options.setAimGuideEnabled(true);
      expect(await settings.vibrationEnabled(), true);
      expect(await settings.aimGuideEnabled(), true);
    });
  });

  group('PoolSettingsMatchConfig', () {
    test('defaults match a fresh install', () {
      const config = PoolSettingsMatchConfig.defaults();
      expect(config.sensitivityMultiplier, 1.0);
      expect(config.tapToAim, false);
      expect(config.tapToShoot, false);
      expect(config.aimingWheel, true);
      expect(config.powerBarLocation, PoolPowerBarLocation.right);
      expect(
        config.powerBarOrientation,
        PoolPowerBarOrientation.horizontal,
      );
      expect(config.powerBarType, PoolPowerBarType.classic);
      expect(config.aimGuideOn, true);
      expect(config.disableGuidelineOffline, false);
      expect(config.tableStickers, true);
      expect(config.chatEnabled, true);
      expect(config.cheering, PoolCheeringScope.all);
      expect(config.guidelineEnabled(offline: true), true);
      expect(config.guidelineEnabled(offline: false), true);
    });

    test('load maps sensitivity / location / orientation / type', () async {
      final s = PoolSettingsService();
      await s.setCueSensitivity(PoolCueSensitivity.fast);
      await s.setPowerBarLocation(PoolPowerBarLocation.left);
      await s.setPowerBarOrientation(PoolPowerBarOrientation.vertical);
      await s.setPowerBarType(PoolPowerBarType.slider);
      await s.setTapToAim(true);
      await s.setTapToShoot(true);
      await s.setAimingWheel(false);
      await s.setTableStickers(false);
      await s.setDisableChat(true);
      await s.setCheering(PoolCheeringScope.mineOnly);

      final config = await s.loadMatchConfig(offline: true);
      expect(config.sensitivityMultiplier, 1.5);
      expect(config.powerBarLocation, PoolPowerBarLocation.left);
      expect(
        config.powerBarOrientation,
        PoolPowerBarOrientation.vertical,
      );
      expect(config.powerBarType, PoolPowerBarType.slider);
      expect(config.tapToAim, true);
      expect(config.tapToShoot, true);
      expect(config.aimingWheel, false);
      expect(config.tableStickers, false);
      expect(config.chatEnabled, false);
      expect(config.cheering, PoolCheeringScope.mineOnly);
    });

    test('guideline composes aim guide + offline flag', () async {
      final s = PoolSettingsService();
      // Both on: the guide shows everywhere.
      expect(await s.guidelineEnabled(offline: true), true);
      expect(await s.guidelineEnabled(offline: false), true);

      // Disable-guideline-offline: hidden offline, shown online.
      await s.setDisableGuidelineOffline(true);
      expect(await s.guidelineEnabled(offline: true), false);
      expect(await s.guidelineEnabled(offline: false), true);
      final config =
          await s.loadMatchConfig(offline: true);
      expect(config.guidelineEnabled(offline: true), false);
      expect(config.guidelineEnabled(offline: false), true);

      // Aim guide off in the ⋮ sheet: hidden everywhere, whatever the
      // Settings flag says.
      await s.setAimGuideEnabled(false);
      expect(await s.guidelineEnabled(offline: true), false);
      expect(await s.guidelineEnabled(offline: false), false);
    });

    test('powerForPullDistance scales and clamps', () {
      expect(
        PoolSettingsMatchConfig.powerForPullDistance(25, 1.0),
        1.0,
      );
      expect(
        PoolSettingsMatchConfig.powerForPullDistance(12.5, 0.6),
        closeTo(0.3, 0.001),
      );
      expect(
        PoolSettingsMatchConfig.powerForPullDistance(25, 1.5),
        1.0,
      );
      expect(
        PoolSettingsMatchConfig.powerForPullDistance(0, 1.0),
        0.05,
      );
      expect(
        PoolSettingsMatchConfig.powerForPullDistance(100, 0.6),
        1.0,
      );
    });

    test('applyAimSensitivity moves toward the target', () {
      const current = 0.0;
      const target = 1.0;
      expect(
        PoolSettingsMatchConfig.applyAimSensitivity(current, target, 1.0),
        target,
      );
      expect(
        PoolSettingsMatchConfig.applyAimSensitivity(current, target, 0.0),
        current,
      );
      expect(
        PoolSettingsMatchConfig.applyAimSensitivity(current, target, 0.5),
        closeTo(0.5, 0.001),
      );
      // Shortest path around the circle: 3.0 → -3.0 goes forward
      // through π, not all the way back.
      final wrapped = PoolSettingsMatchConfig.applyAimSensitivity(
        3.0,
        -3.0,
        1.0,
      );
      expect(wrapped, closeTo(-3.0 + 2 * 3.141592653589793, 0.001));
    });
  });

  group('chat order', () {
    test('defaults to the pack order, then persists a reorder', () async {
      final s = PoolSettingsService();
      const defaults = <String>['Nice shot!', 'Good luck!', 'Well played!'];
      expect(
        await s.chatOrderForPack('classic', defaults),
        defaults,
      );
      const reordered = <String>['Well played!', 'Nice shot!', 'Good luck!'];
      await s.setChatOrderForPack('classic', reordered);
      expect(
        await PoolSettingsService().chatOrderForPack('classic', defaults),
        reordered,
      );
      // A different pack is unaffected.
      expect(
        await s.chatOrderForPack('taunt', <String>['A', 'B']),
        <String>['A', 'B'],
      );
    });

    test('new pack phrases are appended, removed ones dropped', () async {
      final s = PoolSettingsService();
      await s.setChatOrderForPack('classic', <String>['B', 'A']);
      expect(
        await s.chatOrderForPack('classic', <String>['A', 'B', 'C']),
        <String>['B', 'A', 'C'],
      );
      expect(
        await s.chatOrderForPack('classic', <String>['A', 'C']),
        <String>['A', 'C'],
      );
    });
  });

  group('privacy gates', () {
    test('stored now, honored when stage 3 lands', () async {
      final s = PoolSettingsService();
      await s.setAllowAddFriend(PoolVipBadgeVisibility.noOne);
      await s.setAllowChallenges(PoolPrivacyScope.friendsOnly);
      await s.setAllowLobbyInvites(PoolPrivacyScope.friendsOnly);
      await s.setShowOnlineStatus(false);
      await s.setNotifyFriendOnline(false);
      await s.setVisibleToSuggested(false);
      await s.setSpectators(PoolSpectatorScope.friendsOnly);

      final reloaded = PoolSettingsService();
      expect(
        await reloaded.allowAddFriend(),
        PoolVipBadgeVisibility.noOne,
      );
      expect(
        await reloaded.allowChallenges(),
        PoolPrivacyScope.friendsOnly,
      );
      expect(
        await reloaded.allowLobbyInvites(),
        PoolPrivacyScope.friendsOnly,
      );
      expect(await reloaded.showOnlineStatus(), false);
      expect(await reloaded.notifyFriendOnline(), false);
      expect(await reloaded.visibleToSuggested(), false);
      expect(await reloaded.spectators(), PoolSpectatorScope.friendsOnly);
    });
  });

  group('delete-account double-confirm guard', () {
    test('needs the warning AND the typed DELETE', () {
      expect(
        poolDeleteAccountCanProceed(
          warningConfirmed: false,
          typedConfirmation: 'DELETE',
        ),
        false,
      );
      expect(
        poolDeleteAccountCanProceed(
          warningConfirmed: true,
          typedConfirmation: '',
        ),
        false,
      );
      expect(
        poolDeleteAccountCanProceed(
          warningConfirmed: true,
          typedConfirmation: 'delete me',
        ),
        false,
      );
      expect(
        poolDeleteAccountCanProceed(
          warningConfirmed: true,
          typedConfirmation: 'DELETE',
        ),
        true,
      );
      // Case-insensitive, surrounding spaces ignored.
      expect(
        poolDeleteAccountCanProceed(
          warningConfirmed: true,
          typedConfirmation: '  delete  ',
        ),
        true,
      );
      expect(poolDeleteAccountSecondConfirm('DELETE'), true);
      expect(poolDeleteAccountSecondConfirm('DELET'), false);
    });
  });

  group('version', () {
    test('real version when the platform answers', () async {
      final label = await PoolSettingsService().appVersionLabel(
        loadInfo: () async => PackageInfo(
          appName: 'Kivoo',
          packageName: 'com.kivoo',
          version: '2.3.4',
          buildNumber: '5',
        ),
      );
      expect(label, '2.3.4+5');
    });

    test('pubspec fallback when the platform cannot answer', () async {
      final label = await PoolSettingsService().appVersionLabel(
        loadInfo: () async => throw Exception('no plugin'),
      );
      expect(label, kPoolVersionFallback);
      expect(kPoolVersionFallback, '1.0.0+2');
    });
  });
}
