import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';

/// Rings collection (audit item 19 — V2 [00:12–00:14, 04:00–04:04]).
///
/// Winning a RANKED match at a venue earns that venue's ring. One win
/// is enough — the video never shows a higher win count per ring, so
/// Kivoo's rule is "one ranked win per venue". Rings are local until
/// ranked online play (stage 3) exists; vs-AI matches at a venue count
/// for now, and the ring popup says which wins counted.
///
/// Venue ids are the online worker's exact ids: 'london', 'sydney',
/// 'tokyo', 'cairo', 'dubai', 'jakarta'.
class PoolRingVenue {
  const PoolRingVenue({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.flag,
  });

  final String id;
  final String nameEn;
  final String nameAr;

  /// Flag emoji for the venue's city (original art is not needed for
  /// a city list — flags are the standard marker).
  final String flag;
}

const List<PoolRingVenue> kPoolRingVenues = <PoolRingVenue>[
  PoolRingVenue(
    id: 'london',
    nameEn: 'London',
    nameAr: 'لندن',
    flag: '🇬🇧',
  ),
  PoolRingVenue(
    id: 'sydney',
    nameEn: 'Sydney',
    nameAr: 'سيدني',
    flag: '🇦🇺',
  ),
  PoolRingVenue(
    id: 'tokyo',
    nameEn: 'Tokyo',
    nameAr: 'طوكيو',
    flag: '🇯🇵',
  ),
  PoolRingVenue(
    id: 'cairo',
    nameEn: 'Cairo',
    nameAr: 'القاهرة',
    flag: '🇪🇬',
  ),
  PoolRingVenue(
    id: 'dubai',
    nameEn: 'Dubai',
    nameAr: 'دبي',
    flag: '🇦🇪',
  ),
  PoolRingVenue(
    id: 'jakarta',
    nameEn: 'Jakarta',
    nameAr: 'جاكرتا',
    flag: '🇮🇩',
  ),
];

PoolRingVenue? poolRingVenueById(String venueId) {
  for (final v in kPoolRingVenues) {
    if (v.id == venueId) return v;
  }
  return null;
}

/// One venue's ring state for the popup.
class PoolRingStatus {
  const PoolRingStatus({
    required this.venue,
    required this.wins,
  });

  final PoolRingVenue venue;

  /// Ranked wins at this venue.
  final int wins;

  /// One ranked win earns the ring.
  bool get owned => wins >= PoolRings.winsNeededForRing;
}

class PoolRings {
  static const _winsPrefix = 'pool_rings_wins_';

  /// Ranked wins needed to earn a venue's ring.
  static const int winsNeededForRing = 1;

  /// Records a finished ranked match. Only a WIN at a known venue
  /// counts; losses and unknown venue ids are ignored (a loss never
  /// takes a ring away).
  static Future<void> recordMatch({
    required bool won,
    required String venueId,
  }) async {
    if (!won) return;
    if (poolRingVenueById(venueId) == null) return;
    final prefs = await SharedPreferences.getInstance();
    final key = _winsPrefix + venueId;
    await prefs.setInt(key, (prefs.getInt(key) ?? 0) + 1);
  }

  /// Ranked wins at [venueId] (0 for an unknown venue).
  static Future<int> winsAt(String venueId) async {
    if (poolRingVenueById(venueId) == null) return 0;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_winsPrefix + venueId) ?? 0;
  }

  /// True when the player owns [venueId]'s ring.
  static Future<bool> hasRing(String venueId) async =>
      (await winsAt(venueId)) >= winsNeededForRing;

  /// Venue ids whose ring the player owns.
  static Future<List<String>> get ownedRings async {
    final wins = await winsPerVenue;
    return <String>[
      for (final v in kPoolRingVenues)
        if ((wins[v.id] ?? 0) >= winsNeededForRing) v.id,
    ];
  }

  /// Ranked wins per venue — every venue id is present, even at 0,
  /// so the popup can show locked venues too.
  static Future<Map<String, int>> get winsPerVenue async {
    final prefs = await SharedPreferences.getInstance();
    return <String, int>{
      for (final v in kPoolRingVenues)
        v.id: prefs.getInt(_winsPrefix + v.id) ?? 0,
    };
  }

  /// Popup data: every venue with its wins and owned/locked state.
  static Future<List<PoolRingStatus>> ringStatus() async {
    final wins = await winsPerVenue;
    return <PoolRingStatus>[
      for (final v in kPoolRingVenues)
        PoolRingStatus(venue: v, wins: wins[v.id] ?? 0),
    ];
  }

  /// The rings popup: every venue, owned rings in gold, locked rings
  /// greyed out with what earns them. Called from the profile screen
  /// (another worker) — [currentLanguage] follows the pool screens'
  /// convention ('English' / 'العربية (مصر)' / 'العربية (السعودية)').
  static Future<void> showRingsDialog(
    BuildContext context, {
    required String currentLanguage,
  }) async {
    String tr(String eg, String sa, String en) =>
        currentLanguage == 'English'
            ? en
            : currentLanguage == 'العربية (السعودية)'
                ? sa
                : eg;
    final statuses = await ringStatus();
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1E1B2E),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KivooTheme.rLg),
          side: const BorderSide(color: Color(0xFF8B5CF6), width: 2),
        ),
        title: Text(
          tr('الخواتم 💍', 'الخواتم 💍', 'Rings 💍'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 20,
          ),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr(
                  'اكسب ماتش رانكد في كل مدينة عشان تاخد الخاتم بتاعها!',
                  'اربح مباراة مصنّفة في كل مدينة للحصول على خاتمها!',
                  'Win a ranked match in each city to earn its ring!',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.85),
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 12),
              for (final status in statuses)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Text(
                        status.venue.flag,
                        style: const TextStyle(fontSize: 22),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          currentLanguage == 'English'
                              ? status.venue.nameEn
                              : status.venue.nameAr,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                          ),
                        ),
                      ),
                      Text(
                        status.owned
                            ? '💍 ${status.wins} ✓'
                            : '🔒 ${status.wins}/$winsNeededForRing',
                        style: TextStyle(
                          color: status.owned
                              ? const Color(0xFFFACC15)
                              : Colors.white54,
                          fontWeight: FontWeight.w800,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF8B5CF6),
              foregroundColor: Colors.white,
            ),
            child: Text(
              tr('تمام', 'حسنًا', 'Got it'),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }
}
