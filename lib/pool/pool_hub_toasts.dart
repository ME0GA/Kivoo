import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';

/// Hub toasts (audit items 29 + 30): the standard pool-world messages
/// other workers call by these exact names.
///
/// The app never uses bottom SnackBars (user rule) — these go through
/// [AppBanner], the shared top banner. The caller passes an already
/// localized mission [title]; the fixed wording is English, like the
/// other pool system strings ("Pass LV 1", "Break Now!").
class PoolHubToasts {
  /// "Collection missions unlocked!" — shown when a cue collection's
  /// missions become available.
  static void showCollectionMissionsUnlocked(BuildContext context) {
    AppBanner.show(
      context,
      'Collection missions unlocked! 🎉 Check the Missions to earn Collection Power.',
      type: AppBannerType.success,
    );
  }

  /// "Mission Complete! <title>" — shown when a daily mission is
  /// completed (the reward itself is claimed from the Missions sheet).
  static void showMissionComplete(BuildContext context, String title) {
    AppBanner.show(
      context,
      'Mission Complete! $title 🎯',
      type: AppBannerType.success,
    );
  }
}
