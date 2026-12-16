import 'package:flutter/material.dart';

/// Which shelf a cue sits on. Muse's tab row, minus two tabs that are not
/// shelves: "المجموعات" shows one collection's own cues, and "المملوكة" is a
/// filter over the whole catalog.
enum PoolCueGroup { standard, victory, surprise, country }

/// The three badge tiers a card can carry: gold, purple, grey.
enum PoolCueRarityTier { common, rare, legendary }

/// What a card says about a cue. [equipped] is not a catalog fact: the screen
/// holds the equipped id, because only the server may change it for real.
enum PoolCueState { forSale, owned, locked }

/// The four numbers a card draws under the name.
///
/// What they do today, checked in the code: Force and Spin are real, on the
/// client only. `PoolCue.forceMultiplier` (pool_cues.dart:117) scales the
/// shot power by 0.90 to 1.12 and `PoolCue.spinMultiplier` (pool_cues.dart:120)
/// scales the spin by 0.5 to 1.5, applied in pool_local_game_screen.dart:700-705
/// and pool_queue_match_screen.dart:603-608 before the physics is called. Aim
/// (the aim line) and Time (the shot clock) are cosmetic until a later stage.
///
/// The engine itself never sees a cue: `PoolPhysicsWorld.shoot` receives power
/// and spin already computed, and no cue id is sent to the server. So a cue is
/// a client-side multiplier in an online match, which is a cheat vector, not a
/// design detail. This screen only draws the numbers; it must not become a
/// second place that computes them.
class PoolCueStats {
  const PoolCueStats({
    required this.force,
    required this.aim,
    required this.spin,
    required this.time,
  });

  final int force;
  final int aim;
  final int spin;
  final int time;

  int get total => force + aim + spin + time;

  static const List<String> labelsAr = <String>['القوة', 'الدقة', 'الدوران', 'الوقت'];
  static const List<String> labelsEn = <String>['Force', 'Aim', 'Spin', 'Time'];

  List<int> get values => <int>[force, aim, spin, time];
}

/// One cue as the screen needs it: what to draw, what it costs, and why it may
/// be locked.
///
/// The prices in [PoolCuesCatalog.example] are placeholders that match Muse's
/// mock. The real price belongs to the server, next to the balance it debits,
/// exactly like the paid spin and the paid card.
@immutable
class PoolCueEntry {
  const PoolCueEntry({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.group,
    required this.rarity,
    required this.stats,
    required this.state,
    required this.collectionId,
    required this.shaftTop,
    required this.shaftBottom,
    required this.butt,
    required this.accent,
    this.priceCoins = 0,
    this.unlockAr = '',
    this.unlockEn = '',
  });

  final String id;
  final String nameAr;
  final String nameEn;
  final PoolCueGroup group;
  final PoolCueRarityTier rarity;
  final PoolCueStats stats;
  final PoolCueState state;
  final String collectionId;

  /// Drawn, not shipped: the shaft gradient, the butt and the accent ring.
  final Color shaftTop;
  final Color shaftBottom;
  final Color butt;
  final Color accent;

  /// 0 when the cue is not for sale.
  final int priceCoins;
  final String unlockAr;
  final String unlockEn;

  String name(String language) => language == 'English' ? nameEn : nameAr;
  String unlock(String language) => language == 'English' ? unlockEn : unlockAr;
  bool get isLocked => state == PoolCueState.locked;
  bool get isForSale => state == PoolCueState.forSale && priceCoins > 0;

  PoolCueEntry withState(PoolCueState next) => PoolCueEntry(
        id: id,
        nameAr: nameAr,
        nameEn: nameEn,
        group: group,
        rarity: rarity,
        stats: stats,
        state: next,
        collectionId: collectionId,
        shaftTop: shaftTop,
        shaftBottom: shaftBottom,
        butt: butt,
        accent: accent,
        priceCoins: priceCoins,
        unlockAr: unlockAr,
        unlockEn: unlockEn,
      );

  /// Reads one cue out of a server reply. Unknown rarity, group and state fall
  /// back to the safest reading (grey badge, standard shelf, not for sale), so
  /// a field the server has not shipped yet cannot crash the grid.
  static PoolCueEntry fromServer(Map<String, dynamic> raw) {
    final Map<String, dynamic> stats =
        Map<String, dynamic>.from(raw['stats'] as Map? ?? const <String, dynamic>{});
    int stat(String key) => (stats[key] as num?)?.toInt() ?? 0;
    final int price = (raw['priceCoins'] as num?)?.toInt() ?? 0;
    final String state = '${raw['state'] ?? ''}';
    final PoolCueState parsed = state == 'locked'
        ? PoolCueState.locked
        : state == 'owned'
            ? PoolCueState.owned
            : PoolCueState.forSale;
    return PoolCueEntry(
      id: '${raw['id'] ?? ''}',
      nameAr: '${raw['nameAr'] ?? raw['name'] ?? ''}',
      nameEn: '${raw['nameEn'] ?? raw['name'] ?? ''}',
      group: PoolCueGroup.values.firstWhere(
        (PoolCueGroup g) => g.name == '${raw['group'] ?? ''}',
        orElse: () => PoolCueGroup.standard,
      ),
      rarity: PoolCueRarityTier.values.firstWhere(
        (PoolCueRarityTier r) => r.name == '${raw['rarity'] ?? ''}',
        orElse: () => PoolCueRarityTier.common,
      ),
      stats: PoolCueStats(
        force: stat('force'),
        aim: stat('aim'),
        spin: stat('spin'),
        time: stat('time'),
      ),
      state: parsed,
      collectionId: '${raw['collectionId'] ?? ''}',
      shaftTop: _color(raw['shaftTop'], const Color(0xFFB98CFF)),
      shaftBottom: _color(raw['shaftBottom'], const Color(0xFF2A1650)),
      butt: _color(raw['butt'], const Color(0xFF120A22)),
      accent: _color(raw['accent'], const Color(0xFF8B5CF6)),
      priceCoins: price,
      unlockAr: '${raw['unlockAr'] ?? ''}',
      unlockEn: '${raw['unlockEn'] ?? ''}',
    );
  }

  static Color _color(dynamic value, Color fallback) {
    if (value is int) return Color(value);
    if (value is String && value.startsWith('#')) {
      final String hex = value.substring(1);
      final int? parsed = int.tryParse(hex, radix: 16);
      if (parsed != null) return Color(hex.length <= 6 ? 0xFF000000 | parsed : parsed);
    }
    return fallback;
  }
}

/// One of the ten collections the strip counts.
@immutable
class PoolCueCollection {
  const PoolCueCollection({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.groups,
    required this.cueCount,
    required this.legendaryCount,
    required this.ownedCount,
  });

  final String id;
  final String nameAr;
  final String nameEn;

  /// How many groups the collection is made of (the "10 مجموعات" on the strip).
  final int groups;
  final int cueCount;
  final int legendaryCount;
  final int ownedCount;

  String name(String language) => language == 'English' ? nameEn : nameAr;
  double get progress => cueCount == 0 ? 0 : (ownedCount / cueCount).clamp(0.0, 1.0);

  static PoolCueCollection fromServer(Map<String, dynamic> raw) => PoolCueCollection(
        id: '${raw['id'] ?? ''}',
        nameAr: '${raw['nameAr'] ?? raw['name'] ?? ''}',
        nameEn: '${raw['nameEn'] ?? raw['name'] ?? ''}',
        groups: (raw['groups'] as num?)?.toInt() ?? 0,
        cueCount: (raw['cueCount'] as num?)?.toInt() ?? 0,
        legendaryCount: (raw['legendaryCount'] as num?)?.toInt() ?? 0,
        ownedCount: (raw['ownedCount'] as num?)?.toInt() ?? 0,
      );
}

/// Everything the cues screen draws, in one value, so a test or a still can
/// hand it a catalog instead of reaching into preferences or the network.
@immutable
class PoolCuesCatalog {
  const PoolCuesCatalog({
    required this.collections,
    required this.cues,
    required this.equippedId,
    this.balanceCoins = 0,
  });

  final List<PoolCueCollection> collections;
  final List<PoolCueEntry> cues;

  /// The cue the account is wearing. Server-owned; the screen only mirrors it.
  final String equippedId;

  /// What the coin capsule shows. Read from the wallet for display only.
  final int balanceCoins;

  PoolCueCollection? get currentCollection =>
      collections.isEmpty ? null : collections.first;

  PoolCueEntry? cueById(String id) {
    for (final PoolCueEntry cue in cues) {
      if (cue.id == id) return cue;
    }
    return null;
  }

  List<PoolCueEntry> inCollection(String collectionId) =>
      cues.where((PoolCueEntry c) => c.collectionId == collectionId).toList();

  /// Reads a server reply of the shape the screen needs. This is the seam the
  /// server will fill; until it does, nothing calls it and the example catalog
  /// below is what the screen draws.
  static PoolCuesCatalog fromServer(Map<String, dynamic> raw) {
    final List<PoolCueCollection> collections = <PoolCueCollection>[
      for (final dynamic c in (raw['collections'] as List<dynamic>? ?? <dynamic>[]))
        if (c is Map) PoolCueCollection.fromServer(Map<String, dynamic>.from(c)),
    ];
    final List<PoolCueEntry> cues = <PoolCueEntry>[
      for (final dynamic c in (raw['cues'] as List<dynamic>? ?? <dynamic>[]))
        if (c is Map) PoolCueEntry.fromServer(Map<String, dynamic>.from(c)),
    ];
    return PoolCuesCatalog(
      collections: collections,
      cues: cues,
      equippedId: '${raw['equippedCueId'] ?? ''}',
      balanceCoins: (raw['balanceCoins'] as num?)?.toInt() ?? 0,
    );
  }

  /// Muse's mock, as data: six cues and the ten collections behind the strip.
  /// The coin prices are examples, not a shop that exists.
  static PoolCuesCatalog example() {
    const String neon = 'neon_shadow';
    return const PoolCuesCatalog(
      equippedId: 'neon_shadow',
      collections: <PoolCueCollection>[
        PoolCueCollection(id: neon, nameAr: 'نون شادو', nameEn: 'Neon Shadow', groups: 10, cueCount: 43, legendaryCount: 16, ownedCount: 12),
        PoolCueCollection(id: 'golden_dynasty', nameAr: 'السلالة الذهبية', nameEn: 'Golden Dynasty', groups: 8, cueCount: 32, legendaryCount: 11, ownedCount: 6),
        PoolCueCollection(id: 'frost_line', nameAr: 'خط الصقيع', nameEn: 'Frost Line', groups: 6, cueCount: 24, legendaryCount: 7, ownedCount: 3),
        PoolCueCollection(id: 'viper_pit', nameAr: 'حفرة الأفاعي', nameEn: 'Viper Pit', groups: 5, cueCount: 20, legendaryCount: 5, ownedCount: 0),
        PoolCueCollection(id: 'mono', nameAr: 'مونو', nameEn: 'Mono', groups: 4, cueCount: 16, legendaryCount: 3, ownedCount: 2),
        PoolCueCollection(id: 'royal_court', nameAr: 'البلاط الملكي', nameEn: 'Royal Court', groups: 7, cueCount: 28, legendaryCount: 9, ownedCount: 1),
        PoolCueCollection(id: 'desert_storm', nameAr: 'عاصفة الصحرا', nameEn: 'Desert Storm', groups: 6, cueCount: 24, legendaryCount: 6, ownedCount: 4),
        PoolCueCollection(id: 'ocean_depths', nameAr: 'أعماق المحيط', nameEn: 'Ocean Depths', groups: 6, cueCount: 25, legendaryCount: 8, ownedCount: 0),
        PoolCueCollection(id: 'midnight_bloom', nameAr: 'زهرة نص الليل', nameEn: 'Midnight Bloom', groups: 5, cueCount: 18, legendaryCount: 4, ownedCount: 0),
        PoolCueCollection(id: 'emerald_isle', nameAr: 'جزيرة الزمرد', nameEn: 'Emerald Isle', groups: 5, cueCount: 19, legendaryCount: 5, ownedCount: 0),
      ],
      // TEMPORARY, until the server owns the catalog: the six cues Muse drew
      // plus three filler cues (عاجي كلاسيك, رملي دهبي, حد الزمرد) that exist
      // only so the common shelf is not empty. Their names, prices and stats
      // are placeholders; the real ones come from the server, and Mega decides
      // whether these three stay at all.
      cues: <PoolCueEntry>[
        PoolCueEntry(
          id: 'neon_shadow',
          nameAr: 'نيون شادو',
          nameEn: 'Neon Shadow',
          group: PoolCueGroup.victory,
          rarity: PoolCueRarityTier.legendary,
          stats: PoolCueStats(force: 85, aim: 88, spin: 86, time: 84),
          state: PoolCueState.owned,
          collectionId: neon,
          shaftTop: Color(0xFFB98CFF),
          shaftBottom: Color(0xFF2A1650),
          butt: Color(0xFF120A22),
          accent: Color(0xFF8B5CF6),
        ),
        PoolCueEntry(
          id: 'mono_shadow',
          nameAr: 'مونو شادو',
          nameEn: 'Mono Shadow',
          group: PoolCueGroup.standard,
          rarity: PoolCueRarityTier.legendary,
          stats: PoolCueStats(force: 82, aim: 86, spin: 84, time: 82),
          state: PoolCueState.forSale,
          priceCoins: 30000,
          collectionId: neon,
          shaftTop: Color(0xFFD8D8E0),
          shaftBottom: Color(0xFF4A4A55),
          butt: Color(0xFF17171C),
          accent: Color(0xFF9AA0AE),
        ),
        PoolCueEntry(
          id: 'golden_dragon',
          nameAr: 'التنين الدهبي',
          nameEn: 'Golden Dragon',
          group: PoolCueGroup.victory,
          rarity: PoolCueRarityTier.legendary,
          stats: PoolCueStats(force: 92, aim: 90, spin: 88, time: 86),
          state: PoolCueState.forSale,
          priceCoins: 15000,
          collectionId: neon,
          shaftTop: Color(0xFFFFD75E),
          shaftBottom: Color(0xFF7A4B05),
          butt: Color(0xFF2A1704),
          accent: Color(0xFFF6C453),
        ),
        PoolCueEntry(
          id: 'neon_viper',
          nameAr: 'نيون فايبر',
          nameEn: 'Neon Viper',
          group: PoolCueGroup.surprise,
          rarity: PoolCueRarityTier.rare,
          stats: PoolCueStats(force: 68, aim: 74, spin: 70, time: 66),
          state: PoolCueState.forSale,
          priceCoins: 12000,
          collectionId: neon,
          shaftTop: Color(0xFF8CFFC1),
          shaftBottom: Color(0xFF0B3A22),
          butt: Color(0xFF07180F),
          accent: Color(0xFF34D399),
        ),
        PoolCueEntry(
          id: 'shadow_frost',
          nameAr: 'شادو فروست',
          nameEn: 'Shadow Frost',
          group: PoolCueGroup.standard,
          rarity: PoolCueRarityTier.rare,
          stats: PoolCueStats(force: 60, aim: 62, spin: 58, time: 64),
          state: PoolCueState.forSale,
          priceCoins: 5000,
          collectionId: neon,
          shaftTop: Color(0xFFB8E8FF),
          shaftBottom: Color(0xFF1B4A66),
          butt: Color(0xFF0A1822),
          accent: Color(0xFF63B8E8),
        ),
        PoolCueEntry(
          id: 'royal_violet',
          nameAr: 'رويال فيوليت',
          nameEn: 'Royal Violet',
          group: PoolCueGroup.surprise,
          rarity: PoolCueRarityTier.legendary,
          stats: PoolCueStats(force: 80, aim: 82, spin: 78, time: 80),
          state: PoolCueState.locked,
          collectionId: neon,
          shaftTop: Color(0xFFD9A8FF),
          shaftBottom: Color(0xFF3A1B6B),
          butt: Color(0xFF180B2E),
          accent: Color(0xFFA175FF),
          unlockAr: 'كمّل 15 مجموعة في نون شادو',
          unlockEn: 'Complete 15 groups in Neon Shadow',
        ),
        PoolCueEntry(
          id: 'ivory_line',
          nameAr: 'عاجي كلاسيك',
          nameEn: 'Ivory Classic',
          group: PoolCueGroup.standard,
          rarity: PoolCueRarityTier.common,
          stats: PoolCueStats(force: 52, aim: 54, spin: 50, time: 56),
          state: PoolCueState.forSale,
          priceCoins: 2500,
          collectionId: 'frost_line',
          shaftTop: Color(0xFFF3EDDC),
          shaftBottom: Color(0xFF8A8065),
          butt: Color(0xFF2A2620),
          accent: Color(0xFFCFC3A0),
        ),
        PoolCueEntry(
          id: 'desert_gold',
          nameAr: 'رملي دهبي',
          nameEn: 'Desert Gold',
          group: PoolCueGroup.standard,
          rarity: PoolCueRarityTier.common,
          stats: PoolCueStats(force: 64, aim: 60, spin: 62, time: 66),
          state: PoolCueState.forSale,
          priceCoins: 8000,
          collectionId: 'desert_storm',
          shaftTop: Color(0xFFE9C46A),
          shaftBottom: Color(0xFF6B4A18),
          butt: Color(0xFF241505),
          accent: Color(0xFFE9C46A),
        ),
        PoolCueEntry(
          id: 'emerald_edge',
          nameAr: 'حد الزمرد',
          nameEn: 'Emerald Edge',
          group: PoolCueGroup.standard,
          rarity: PoolCueRarityTier.common,
          stats: PoolCueStats(force: 66, aim: 64, spin: 60, time: 68),
          state: PoolCueState.forSale,
          priceCoins: 9500,
          collectionId: 'emerald_isle',
          shaftTop: Color(0xFF7EE0B0),
          shaftBottom: Color(0xFF0F4A32),
          butt: Color(0xFF07180F),
          accent: Color(0xFF34D399),
        ),
      ],
    );
  }
}
