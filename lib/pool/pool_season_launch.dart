import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import 'pool_hub_chrome.dart';
import 'pool_pass.dart';

/// Season-launch popup (audit item 33: "Now Open!" popup).
///
/// When the hub opens for the first time in a Pool Pass season, it
/// shows a full "Now Open!" popup for that season: the season's skin,
/// its name, its length and its end countdown, with buttons to open
/// the Pool Pass or dismiss. Once per season number — the flag is
/// keyed by season, NOT by the pass screen's promo flag (that flag
/// drives the pass screen's own first-purchase promo and must not be
/// shared).
class PoolSeasonLaunch {
  static String _shownKey(int seasonNumber) =>
      'pool_season_launch_shown_$seasonNumber';

  /// True when this season's launch popup has not been shown yet.
  static Future<bool> shouldShow(int seasonNumber) async {
    final prefs = await SharedPreferences.getInstance();
    return !(prefs.getBool(_shownKey(seasonNumber)) ?? false);
  }

  static Future<void> markShown(int seasonNumber) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_shownKey(seasonNumber), true);
  }
}

/// Shows the "Now Open!" season-launch popup. Returns true when the
/// player tapped through to the Pool Pass, false on dismiss.
Future<bool> showPoolSeasonLaunchPopup(
  BuildContext context, {
  required bool dark,
  required String language,
  required int seasonNumber,
  required DateTime seasonEnds,
}) async {
  String tr(String eg, String sa, String en) => language == 'English'
      ? en
      : language == 'العربية (السعودية)'
          ? sa
          : eg;
  final skin = PoolSeasonSkin.forSeasonId(PoolPassService.seasonId);
  final ink = KivooTheme.ink(dark);
  final muted = KivooTheme.mutedFor(dark);
  final remaining = seasonEnds.difference(DateTime.now());
  final daysLeft = remaining.inDays.clamp(0, 28);
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(skin.emoji, style: const TextStyle(fontSize: 44)),
            const SizedBox(height: 10),
            Text(
              tr('افتُتح الآن! 🎉', 'افتُتح الآن! 🎉', 'Now Open! 🎉'),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 22,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              language == 'English' ? skin.name : skin.nameAr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: KivooTheme.violet,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              tr(
                'موسم جديد من الـ KIVOO PASS بدأ! ${PoolPassService.levelCount} مستوى من الجوايز، و$daysLeft يوم متبقيين.',
                'بدأ موسم جديد من KIVOO PASS! ${PoolPassService.levelCount} مستوى من الجوائز، وتبقى $daysLeft يومًا.',
                'A brand-new KIVOO PASS season is live! ${PoolPassService.levelCount} levels of rewards, $daysLeft days left.',
              ),
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 13, height: 1.5),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(
              tr('بعدين', 'لاحقًا', 'Later'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: KivooTheme.violet,
              foregroundColor: Colors.white,
            ),
            child: Text(
              tr('شوف الـ KIVOO PASS', 'اعرض KIVOO PASS', 'See the KIVOO PASS'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      );
    },
  );
  await PoolSeasonLaunch.markShown(seasonNumber);
  return result ?? false;
}
