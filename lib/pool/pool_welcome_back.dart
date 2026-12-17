import 'package:flutter/material.dart';
import '../services/connectivity_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import 'pool_cues.dart';
import 'pool_streaks.dart';
import 'pool_wallet.dart';

/// Welcome Back Bonus (audit item 16, video 1 [09:42–09:46]).
///
/// When the player opens the pool hub after being away for >= 1 day,
/// the hub shows a "Welcome back!" banner and opens a cue-picker
/// popup: pick 1 of 3 cues to equip immediately for the next match,
/// plus 500 coins. Triggered once per return — after the player claims
/// (or the day rolls over) it does not show again until the next
/// >= 1-day absence.
///
/// Local only (SharedPreferences). No data leaves the device.
class PoolWelcomeBackService {
  static const _lastVisitKey = 'pool_last_hub_visit';
  static const _shownPrefix = 'pool_welcome_back_shown_';

  /// The coins the Welcome Back Bonus pays.
  static const int welcomeBackCoins = 500;

  /// True when the player is returning after >= 1 day away and has not
  /// seen (or claimed) today's Welcome Back yet. Call BEFORE
  /// [markVisit] on hub load.
  static Future<bool> shouldShow() async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    final lastVisit = prefs.getString(_lastVisitKey);
    if (lastVisit == null) return false; // First visit is not a return.
    if (lastVisit == today) return false; // Already here today.
    if (prefs.getBool(_shownPrefix + today) ?? false) return false;
    return true;
  }

  /// Records today's hub visit. Call on every hub load, AFTER
  /// [shouldShow] has been read.
  static Future<void> markVisit() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _lastVisitKey,
      PoolStreaks.dayKeyFor(DateTime.now()),
    );
  }

  /// True when today's Welcome Back was already claimed.
  static Future<bool> isClaimedToday() async {
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    return prefs.getBool(_shownPrefix + today) ?? false;
  }

  /// The 3 cue offers for the picker: unowned cues first (so the bonus
  /// can actually grow the collection), filled with owned cues when
  /// fewer than 3 are unowned. Deterministic by date, so the same day
  /// always offers the same 3 cues.
  static Future<List<PoolCue>> offers() async {
    final owned = await PoolCueOwnership().ownedIds();
    final unowned = kPoolCues.where((c) => !owned.contains(c.id)).toList();
    final ownedCues = kPoolCues.where((c) => owned.contains(c.id)).toList();
    final seed = DateTime.now().year * 10000 +
        DateTime.now().month * 100 +
        DateTime.now().day;
    final shuffled = _shuffled(unowned, seed);
    final picked = <PoolCue>[...shuffled];
    if (picked.length < 3) {
      picked.addAll(_shuffled(ownedCues, seed + 7));
    }
    return picked.take(3).toList();
  }

  static List<PoolCue> _shuffled(List<PoolCue> cues, int seed) {
    final list = List<PoolCue>.from(cues);
    var s = seed;
    for (var i = list.length - 1; i > 0; i--) {
      s = (s * 1103515245 + 12345) & 0x7fffffff;
      final j = s % (i + 1);
      final tmp = list[i];
      list[i] = list[j];
      list[j] = tmp;
    }
    return list;
  }

  /// Claims the Welcome Back Bonus: equips [cueId] immediately (for
  /// the next match) and grants 500 coins. Returns false when today's
  /// bonus was already claimed — nothing is granted twice.
  static Future<bool> claim({required String cueId}) async {
    if (!ConnectivityService.instance.isOnline) return false;
    final prefs = await SharedPreferences.getInstance();
    final today = PoolStreaks.dayKeyFor(DateTime.now());
    if (prefs.getBool(_shownPrefix + today) ?? false) return false;
    await prefs.setBool(_shownPrefix + today, true);
    await PoolCueOwnership().equip(cueId);
    await PoolWalletService().addCoins(welcomeBackCoins, toPiggy: false);
    return true;
  }
}

/// The Welcome Back cue-picker popup: 3 cue cards, tap one to equip it
/// immediately and collect +500 coins. Returns the picked cue id, or
/// null when dismissed without picking (the hub keeps its banner so
/// the player can reopen it).
Future<String?> showPoolWelcomeBackPopup(
  BuildContext context, {
  required bool dark,
  required String language,
  required List<PoolCue> offers,
}) async {
  String tr(String eg, String sa, String en) => language == 'English'
      ? en
      : language == 'العربية (السعودية)'
          ? sa
          : eg;
  final ink = KivooTheme.ink(dark);
  final muted = KivooTheme.mutedFor(dark);
  return showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      return AlertDialog(
        backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
        title: Text(
          tr('رجعت تاني! 🎁', 'عُدت من جديد! 🎁', 'Welcome back! 🎁'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w900),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(
                'وحشتنا! اختار عصاية من التلاتة دول تتجهز بيها للماتش الجاي، وخد +${PoolWelcomeBackService.welcomeBackCoins} 🪙 هدية رجوعك.',
                'اشتقنا إليك! اختر عصًا من هذه الثلاث لتتجهز بها للمباراة القادمة، واحصل على +${PoolWelcomeBackService.welcomeBackCoins} 🪙 هدية عودتك.',
                'We missed you! Pick one of these 3 cues to equip for your next match, and take +${PoolWelcomeBackService.welcomeBackCoins} 🪙 as a welcome-back gift.',
              ),
              style: TextStyle(color: muted, fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 14),
            for (final cue in offers)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () =>
                        Navigator.of(dialogContext).pop(cue.id),
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: cue.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: cue.accent.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [cue.shaftTop, cue.butt],
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              '🎱',
                              style: TextStyle(fontSize: 16),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  language == 'English'
                                      ? cue.name
                                      : cue.nameAr,
                                  style: TextStyle(
                                    color: ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  'Force ${cue.force} • Aim ${cue.aim} • Spin ${cue.spin}',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: muted,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(
              tr('مش دلوقتي', 'ليس الآن', 'Not now'),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      );
    },
  );
}
