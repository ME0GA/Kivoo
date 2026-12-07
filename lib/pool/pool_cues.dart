import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_profile.dart';

/// Stage 2 cue collection: original Kivoo cues, drawn entirely in code.
/// No Miniclip cue art, no copied designs — each cue is a colour scheme
/// (shaft gradient + butt + accent) over the same hand-drawn stick shape.
///
/// Every cue has Force / Aim / Spin / Time stats (0–100). Force and
/// Spin are real in local play: Force scales the shot power, Spin scales
/// the cue-ball spin (see [PoolLocalGameScreen._shoot]). Aim (guide
/// length) and Time (shot clock) take effect in online play, stage 3 —
/// until then they are shown on the card, honestly, and the report says
/// so.
///
/// Categories mirror the video's tabs: Standard, Victory, Surprise,
/// Country. The starter cue is owned from the start; the rest are bought
/// with pool coins / cash, won from boxes, or earned from the Pool Pass.
enum PoolCueCategory { standard, victory, surprise, country }

/// Surprise-box rarity. 1 perk (Rare) / 2 perks (Epic) / 3 perks
/// (Legendary) — the perk count is what the Surprise Box cards promise.
///
/// RARITY ASSIGNMENT (worker C, video 2 Surprise Boxes — the video
/// shows the tiers but not which cue is which, so the split below is
/// Kivoo's own, by stat strength). The catalog has grown past the
/// original 12 cues to 43 across 10 collections: Rare 6 / Epic 21 /
/// Legendary 16. The original 12 keep the old split — Rare: maple,
/// violet, emerald, crimson; Epic: frost, ocean, shadow, desert;
/// Legendary: gold_rush, galaxy, neon_nights, kivoo_gold.
enum PoolCueRarity { rare, epic, legendary }

extension PoolCueRarityPerks on PoolCueRarity {
  /// Perks the tier grants (shown on the Surprise Box card).
  int get perks => switch (this) {
        PoolCueRarity.rare => 1,
        PoolCueRarity.epic => 2,
        PoolCueRarity.legendary => 3,
      };

  String get label => switch (this) {
        PoolCueRarity.rare => 'Rare',
        PoolCueRarity.epic => 'Epic',
        PoolCueRarity.legendary => 'Legendary',
      };
}

/// How the cue is painted in the match screen.
/// - [wood]: the classic 3D wooden cue (tapered maple shaft, grain,
///   brass ferrule, blue tip, ringed butt).
/// - [skin]: a futuristic weapon-skin cue (dark metallic body, glowing
///   accent lines flowing into the black, silver collars) — the Neon
///   Shadow / Mono Shadow design. The painter branches on this.
enum PoolCueStyle { wood, skin }

class PoolCue {
  const PoolCue({
    required this.id,
    required this.name,
    required this.nameAr,
    required this.shaftTop,
    required this.shaftBottom,
    required this.butt,
    required this.accent,
    required this.category,
    required this.rarity,
    this.style = PoolCueStyle.wood,
    this.force = 50,
    this.aim = 50,
    this.spin = 50,
    this.time = 50,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String name;
  final String nameAr;

  /// Shaft gradient (tip side -> butt side).
  final Color shaftTop;
  final Color shaftBottom;

  /// Butt segment colour.
  final Color butt;

  /// Accent used on the cue card (selection ring, name).
  final Color accent;

  final PoolCueCategory category;

  /// Surprise-box rarity tier.
  final PoolCueRarity rarity;

  /// Paint style in the match screen (wood vs futuristic skin).
  final PoolCueStyle style;

  /// Perk count for this cue (1 Rare / 2 Epic / 3 Legendary).
  /// Derived from [rarity] — a const constructor cannot call the
  /// extension, so this is a getter, not a stored field.
  int get perks => rarity.perks;

  /// Stats, 0–100. 50 is neutral.
  final int force;
  final int aim;
  final int spin;
  final int time;

  /// Price in the pool wallet (0 = free / earned, never sold).
  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;

  /// Shot-power multiplier for this cue's Force.
  double get forceMultiplier => 0.90 + (force / 100) * 0.22;

  /// Cue-ball spin multiplier for this cue's Spin.
  double get spinMultiplier => 0.5 + (spin / 100) * 1.0;
}

const List<PoolCue> kPoolCues = <PoolCue>[
  PoolCue(
    id: 'maple',
    name: 'Classic Maple',
    nameAr: 'خشب كلاسيك',
    shaftTop: Color(0xFFE9DCC3),
    shaftBottom: Color(0xFFC9A97E),
    butt: Color(0xFF5D4037),
    accent: Color(0xFF1565C0),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.rare,
    force: 50,
    aim: 50,
    spin: 50,
    time: 50,
  ),
  PoolCue(
    id: 'violet',
    name: 'Kivoo Violet',
    nameAr: 'كيفو البنفسجي',
    shaftTop: Color(0xFFC4A8FF),
    shaftBottom: Color(0xFF7C3AED),
    butt: Color(0xFF2E1065),
    accent: Color(0xFFF6C453),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.rare,
    force: 58,
    aim: 62,
    spin: 55,
    time: 60,
    priceCoins: 2500,
  ),
  PoolCue(
    id: 'emerald',
    name: 'Emerald',
    nameAr: 'زمردي',
    shaftTop: Color(0xFF86EFAC),
    shaftBottom: Color(0xFF15803D),
    butt: Color(0xFF052E16),
    accent: Color(0xFFF6C453),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.rare,
    force: 62,
    aim: 55,
    spin: 66,
    time: 55,
    priceCoins: 3500,
  ),
  PoolCue(
    id: 'crimson',
    name: 'Crimson Rush',
    nameAr: 'قرمزي',
    shaftTop: Color(0xFFFCA5A5),
    shaftBottom: Color(0xFFDC2626),
    butt: Color(0xFF450A0A),
    accent: Color(0xFFF87171),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.rare,
    force: 72,
    aim: 58,
    spin: 60,
    time: 58,
    priceCoins: 6000,
  ),
  PoolCue(
    id: 'frost',
    name: 'Frost Bite',
    nameAr: 'ثلجي',
    shaftTop: Color(0xFFE0F2FE),
    shaftBottom: Color(0xFF38BDF8),
    butt: Color(0xFF0C4A6E),
    accent: Color(0xFF7DD3FC),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.epic,
    force: 55,
    aim: 74,
    spin: 62,
    time: 64,
    priceCoins: 8000,
  ),
  PoolCue(
    id: 'ocean',
    name: 'Ocean Deep',
    nameAr: 'محيط',
    shaftTop: Color(0xFF99F6E4),
    shaftBottom: Color(0xFF0D9488),
    butt: Color(0xFF042F2E),
    accent: Color(0xFF2DD4BF),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 68,
    aim: 70,
    spin: 72,
    time: 66,
    priceCoins: 12000,
  ),
  PoolCue(
    id: 'shadow',
    name: 'Shadow Strike',
    nameAr: 'ظل',
    shaftTop: Color(0xFFD1D5DB),
    shaftBottom: Color(0xFF374151),
    butt: Color(0xFF111827),
    accent: Color(0xFF9CA3AF),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 76,
    aim: 66,
    spin: 70,
    time: 70,
    priceCoins: 15000,
  ),
  PoolCue(
    id: 'gold_rush',
    name: 'Gold Rush',
    nameAr: 'ذهب',
    shaftTop: Color(0xFFFEF08A),
    shaftBottom: Color(0xFFCA8A04),
    butt: Color(0xFF422006),
    accent: Color(0xFFFACC15),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 80,
    aim: 74,
    spin: 68,
    time: 72,
    priceCoins: 20000,
  ),
  PoolCue(
    id: 'galaxy',
    name: 'Galaxy',
    nameAr: 'مجرّة',
    shaftTop: Color(0xFFF0ABFC),
    shaftBottom: Color(0xFF9333EA),
    butt: Color(0xFF1E1B4B),
    accent: Color(0xFFE879F9),
    category: PoolCueCategory.surprise,
    rarity: PoolCueRarity.legendary,
    force: 74,
    aim: 78,
    spin: 80,
    time: 76,
    priceCash: 40,
  ),
  PoolCue(
    id: 'desert',
    name: 'Desert Sun',
    nameAr: 'شمس الصحراء',
    shaftTop: Color(0xFFFDE68A),
    shaftBottom: Color(0xFFEA580C),
    butt: Color(0xFF431407),
    accent: Color(0xFFFB923C),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 66,
    aim: 64,
    spin: 58,
    time: 62,
    priceCoins: 9000,
  ),
  PoolCue(
    id: 'neon_nights',
    name: 'Neon Nights',
    nameAr: 'ليالي النيون',
    shaftTop: Color(0xFFF5D0FE),
    shaftBottom: Color(0xFFA855F7),
    butt: Color(0xFF0F0520),
    accent: Color(0xFFE879F9),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 88,
    aim: 86,
    spin: 84,
    time: 82,
  ),
  PoolCue(
    id: 'kivoo_gold',
    name: 'Kivoo Gold',
    nameAr: 'كيفو الذهبي',
    shaftTop: Color(0xFFFFF7CC),
    shaftBottom: Color(0xFFFACC15),
    butt: Color(0xFF3B2F00),
    accent: Color(0xFFFDE047),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 92,
    aim: 90,
    spin: 88,
    time: 86,
    priceCash: 120,
  ),
  // --- Gap-close round: 29 more original Kivoo cues (13 -> 42) --------
  // Neon Nights collection.
  PoolCue(
    id: 'neon_pulse',
    name: 'Neon Pulse',
    nameAr: 'نبضة نيون',
    shaftTop: Color(0xFFFBCFE8),
    shaftBottom: Color(0xFFDB2777),
    butt: Color(0xFF500724),
    accent: Color(0xFFF472B6),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 82,
    aim: 80,
    spin: 78,
    time: 76,
    priceCoins: 18000,
  ),
  PoolCue(
    id: 'neon_dream',
    name: 'Neon Dream',
    nameAr: 'حلم نيون',
    shaftTop: Color(0xFFE0E7FF),
    shaftBottom: Color(0xFF6366F1),
    butt: Color(0xFF1E1B4B),
    accent: Color(0xFFA5B4FC),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 78,
    aim: 84,
    spin: 76,
    time: 80,
    priceCoins: 16000,
  ),
  PoolCue(
    id: 'neon_storm',
    name: 'Neon Storm',
    nameAr: 'عاصفة نيون',
    shaftTop: Color(0xFFC4B5FD),
    shaftBottom: Color(0xFF7C3AED),
    butt: Color(0xFF0F0520),
    accent: Color(0xFF8B5CF6),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 86,
    aim: 82,
    spin: 84,
    time: 80,
    priceCash: 60,
  ),
  PoolCue(
    id: 'neon_blaze',
    name: 'Neon Blaze',
    nameAr: 'لهيب نيون',
    shaftTop: Color(0xFFFDE68A),
    shaftBottom: Color(0xFFD946EF),
    butt: Color(0xFF3B0764),
    accent: Color(0xFFE879F9),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 84,
    aim: 88,
    spin: 82,
    time: 84,
    priceCash: 80,
  ),
  // Desert Sun collection.
  PoolCue(
    id: 'desert_dune',
    name: 'Desert Dune',
    nameAr: 'كثبان الصحراء',
    shaftTop: Color(0xFFFEF3C7),
    shaftBottom: Color(0xFFD97706),
    butt: Color(0xFF451A03),
    accent: Color(0xFFFBBF24),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.rare,
    force: 64,
    aim: 66,
    spin: 60,
    time: 64,
    priceCoins: 7000,
  ),
  PoolCue(
    id: 'desert_mirage',
    name: 'Desert Mirage',
    nameAr: 'سراب الصحراء',
    shaftTop: Color(0xFFFED7AA),
    shaftBottom: Color(0xFFEA580C),
    butt: Color(0xFF7C2D12),
    accent: Color(0xFFFB923C),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 70,
    aim: 68,
    spin: 64,
    time: 66,
    priceCoins: 11000,
  ),
  PoolCue(
    id: 'oasis',
    name: 'Oasis',
    nameAr: 'واحة',
    shaftTop: Color(0xFFA7F3D0),
    shaftBottom: Color(0xFF059669),
    butt: Color(0xFF064E3B),
    accent: Color(0xFF34D399),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 60,
    aim: 72,
    spin: 68,
    time: 70,
    priceCoins: 10000,
  ),
  PoolCue(
    id: 'golden_hour',
    name: 'Golden Hour',
    nameAr: 'الساعة الذهبية',
    shaftTop: Color(0xFFFEF9C3),
    shaftBottom: Color(0xFFEAB308),
    butt: Color(0xFF422006),
    accent: Color(0xFFFDE047),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.legendary,
    force: 78,
    aim: 72,
    spin: 70,
    time: 74,
    priceCoins: 25000,
  ),
  // Ocean Deep collection.
  PoolCue(
    id: 'ocean_wave',
    name: 'Ocean Wave',
    nameAr: 'موجة المحيط',
    shaftTop: Color(0xFFBAE6FD),
    shaftBottom: Color(0xFF0284C7),
    butt: Color(0xFF082F49),
    accent: Color(0xFF38BDF8),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 70,
    aim: 68,
    spin: 74,
    time: 68,
    priceCoins: 13000,
  ),
  PoolCue(
    id: 'ocean_abyss',
    name: 'Ocean Abyss',
    nameAr: 'أعماق المحيط',
    shaftTop: Color(0xFF67E8F9),
    shaftBottom: Color(0xFF0E7490),
    butt: Color(0xFF083344),
    accent: Color(0xFF22D3EE),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 74,
    aim: 72,
    spin: 78,
    time: 72,
    priceCoins: 16000,
  ),
  PoolCue(
    id: 'coral_reef',
    name: 'Coral Reef',
    nameAr: 'الشعاب المرجانية',
    shaftTop: Color(0xFFFECACA),
    shaftBottom: Color(0xFFF97316),
    butt: Color(0xFF431407),
    accent: Color(0xFFFB7185),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 66,
    aim: 76,
    spin: 70,
    time: 74,
    priceCoins: 14000,
  ),
  PoolCue(
    id: 'deep_tide',
    name: 'Deep Tide',
    nameAr: 'المد العميق',
    shaftTop: Color(0xFFA5F3FC),
    shaftBottom: Color(0xFF0891B2),
    butt: Color(0xFF164E63),
    accent: Color(0xFF06B6D4),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 80,
    aim: 76,
    spin: 78,
    time: 78,
    priceCoins: 22000,
  ),
  // Royal Court collection.
  PoolCue(
    id: 'royal_crown',
    name: 'Royal Crown',
    nameAr: 'التاج الملكي',
    shaftTop: Color(0xFFFEF08A),
    shaftBottom: Color(0xFFA16207),
    butt: Color(0xFF1C1917),
    accent: Color(0xFFFACC15),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 82,
    aim: 80,
    spin: 76,
    time: 78,
    priceCoins: 30000,
  ),
  PoolCue(
    id: 'royal_scepter',
    name: 'Royal Scepter',
    nameAr: 'الصولجان الملكي',
    shaftTop: Color(0xFFE9D5FF),
    shaftBottom: Color(0xFF9333EA),
    butt: Color(0xFF2E1065),
    accent: Color(0xFFC084FC),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 76,
    aim: 84,
    spin: 78,
    time: 80,
    priceCoins: 28000,
  ),
  PoolCue(
    id: 'royal_velvet',
    name: 'Royal Velvet',
    nameAr: 'مخمل ملكي',
    shaftTop: Color(0xFFF5D0FE),
    shaftBottom: Color(0xFF86198F),
    butt: Color(0xFF3B0764),
    accent: Color(0xFFD946EF),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 78,
    aim: 78,
    spin: 82,
    time: 76,
    priceCoins: 18000,
  ),
  // Cosmic collection.
  PoolCue(
    id: 'galaxy_nova',
    name: 'Galaxy Nova',
    nameAr: 'نوفا المجرة',
    shaftTop: Color(0xFFF0ABFC),
    shaftBottom: Color(0xFFC026D3),
    butt: Color(0xFF1E1B4B),
    accent: Color(0xFFE879F9),
    category: PoolCueCategory.surprise,
    rarity: PoolCueRarity.legendary,
    force: 80,
    aim: 82,
    spin: 84,
    time: 80,
    priceCash: 70,
  ),
  PoolCue(
    id: 'cosmos',
    name: 'Cosmos',
    nameAr: 'الكون',
    shaftTop: Color(0xFFC7D2FE),
    shaftBottom: Color(0xFF4338CA),
    butt: Color(0xFF0F172A),
    accent: Color(0xFF818CF8),
    category: PoolCueCategory.surprise,
    rarity: PoolCueRarity.epic,
    force: 76,
    aim: 80,
    spin: 82,
    time: 78,
    priceCash: 50,
  ),
  PoolCue(
    id: 'starfall',
    name: 'Starfall',
    nameAr: 'تساقط النجوم',
    shaftTop: Color(0xFFFEF9C3),
    shaftBottom: Color(0xFF7C3AED),
    butt: Color(0xFF1E1B4B),
    accent: Color(0xFFFDE047),
    category: PoolCueCategory.surprise,
    rarity: PoolCueRarity.legendary,
    force: 84,
    aim: 78,
    spin: 80,
    time: 82,
    priceCash: 90,
  ),
  PoolCue(
    id: 'lunar_eclipse',
    name: 'Lunar Eclipse',
    nameAr: 'خسوف القمر',
    shaftTop: Color(0xFFE2E8F0),
    shaftBottom: Color(0xFF475569),
    butt: Color(0xFF0F172A),
    accent: Color(0xFFCBD5E1),
    category: PoolCueCategory.surprise,
    rarity: PoolCueRarity.legendary,
    force: 82,
    aim: 86,
    spin: 84,
    time: 86,
    priceCash: 100,
  ),
  // Winter Frost collection.
  PoolCue(
    id: 'frost_glacier',
    name: 'Frost Glacier',
    nameAr: 'الجليد الأزرق',
    shaftTop: Color(0xFFE0F2FE),
    shaftBottom: Color(0xFF0284C7),
    butt: Color(0xFF0C4A6E),
    accent: Color(0xFF7DD3FC),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.epic,
    force: 62,
    aim: 76,
    spin: 66,
    time: 68,
    priceCoins: 9000,
  ),
  PoolCue(
    id: 'snow_queen',
    name: 'Snow Queen',
    nameAr: 'ملكة الثلج',
    shaftTop: Color(0xFFF8FAFC),
    shaftBottom: Color(0xFF94A3B8),
    butt: Color(0xFF1E293B),
    accent: Color(0xFFE2E8F0),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.epic,
    force: 58,
    aim: 78,
    spin: 70,
    time: 72,
    priceCoins: 11000,
  ),
  PoolCue(
    id: 'ice_crystal',
    name: 'Ice Crystal',
    nameAr: 'بلورة الجليد',
    shaftTop: Color(0xFFCFFAFE),
    shaftBottom: Color(0xFF06B6D4),
    butt: Color(0xFF164E63),
    accent: Color(0xFF67E8F9),
    category: PoolCueCategory.standard,
    rarity: PoolCueRarity.rare,
    force: 66,
    aim: 72,
    spin: 74,
    time: 66,
    priceCoins: 6000,
  ),
  // Shadow Line collection.
  PoolCue(
    id: 'shadow_eclipse',
    name: 'Shadow Eclipse',
    nameAr: 'كسوف الظل',
    shaftTop: Color(0xFFD1D5DB),
    shaftBottom: Color(0xFF111827),
    butt: Color(0xFF000000),
    accent: Color(0xFF9CA3AF),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    force: 80,
    aim: 74,
    spin: 76,
    time: 78,
    priceCoins: 26000,
  ),
  PoolCue(
    id: 'midnight',
    name: 'Midnight',
    nameAr: 'منتصف الليل',
    shaftTop: Color(0xFFA5B4FC),
    shaftBottom: Color(0xFF312E81),
    butt: Color(0xFF0F172A),
    accent: Color(0xFF818CF8),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 72,
    aim: 70,
    spin: 74,
    time: 72,
    priceCoins: 14000,
  ),
  PoolCue(
    id: 'phantom',
    name: 'Phantom',
    nameAr: 'الشبح',
    shaftTop: Color(0xFFE5E7EB),
    shaftBottom: Color(0xFF4B5563),
    butt: Color(0xFF111827),
    accent: Color(0xFFD1D5DB),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.epic,
    force: 78,
    aim: 72,
    spin: 80,
    time: 74,
    priceCoins: 17000,
  ),
  // World Tour (country) collection.
  PoolCue(
    id: 'egypt_pharaoh',
    name: 'Egypt Pharaoh',
    nameAr: 'فرعون مصر',
    shaftTop: Color(0xFFFEF08A),
    shaftBottom: Color(0xFFB45309),
    butt: Color(0xFF451A03),
    accent: Color(0xFFFACC15),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 74,
    aim: 70,
    spin: 66,
    time: 72,
    priceCoins: 12000,
  ),
  PoolCue(
    id: 'brazil_samba',
    name: 'Brazil Samba',
    nameAr: 'سامبا البرازيل',
    shaftTop: Color(0xFFBBF7D0),
    shaftBottom: Color(0xFF16A34A),
    butt: Color(0xFF14532D),
    accent: Color(0xFF4ADE80),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 68,
    aim: 74,
    spin: 72,
    time: 70,
    priceCoins: 11000,
  ),
  PoolCue(
    id: 'japan_sakura',
    name: 'Japan Sakura',
    nameAr: 'ساكورا اليابان',
    shaftTop: Color(0xFFFBCFE8),
    shaftBottom: Color(0xFFEC4899),
    butt: Color(0xFF500724),
    accent: Color(0xFFF9A8D4),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 66,
    aim: 78,
    spin: 76,
    time: 72,
    priceCoins: 13000,
  ),
  PoolCue(
    id: 'france_eiffel',
    name: 'France Eiffel',
    nameAr: 'برج فرنسا',
    shaftTop: Color(0xFFDBEAFE),
    shaftBottom: Color(0xFF1D4ED8),
    butt: Color(0xFF172554),
    accent: Color(0xFF93C5FD),
    category: PoolCueCategory.country,
    rarity: PoolCueRarity.epic,
    force: 70,
    aim: 72,
    spin: 68,
    time: 76,
    priceCoins: 12000,
  ),
  // --- Neon Shadow collection: futuristic weapon-skin cues ---------
  // Black + purple (the default equipped cue) and white + black, the
  // SAME angular design — glowing accent lines flowing into a dark
  // metallic body, silver collars — painted by the cue painter
  // (style: skin), not wood. Original Kivoo art, drawn in code.
  PoolCue(
    id: 'neon_shadow',
    name: 'Neon Shadow',
    nameAr: 'ظل النيون',
    shaftTop: Color(0xFF241B3A),
    shaftBottom: Color(0xFF0B0B10),
    butt: Color(0xFF120A24),
    accent: Color(0xFFA855F7),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    style: PoolCueStyle.skin,
    force: 85,
    aim: 88,
    spin: 86,
    time: 84,
  ),
  PoolCue(
    id: 'mono_shadow',
    name: 'Mono Shadow',
    nameAr: 'الظل الأحادي',
    shaftTop: Color(0xFF1F2937),
    shaftBottom: Color(0xFF030712),
    butt: Color(0xFF111827),
    accent: Color(0xFFFFFFFF),
    category: PoolCueCategory.victory,
    rarity: PoolCueRarity.legendary,
    style: PoolCueStyle.skin,
    force: 82,
    aim: 86,
    spin: 84,
    time: 82,
    priceCoins: 30000,
  ),
];

/// Cue by id, falling back to the starter cue for unknown ids.
PoolCue poolCueById(String? id) {
  for (final cue in kPoolCues) {
    if (cue.id == id) return cue;
  }
  return kPoolCues.first;
}

/// Which cues the player owns + which one is equipped (stage 2).
///
/// The starter cue ('maple') is always owned. Ownership is stored here;
/// the equipped id is ALSO mirrored into [PoolProfileService]'s key so
/// the stage 1 game screen (which reads it) keeps working.
class PoolCueOwnership {
  static const _ownedKey = 'pool_cues_owned';
  static const _equippedKey = 'pool_cue_equipped';

  Future<Set<String>> ownedIds() async {
    final prefs = await SharedPreferences.getInstance();
    final owned = prefs.getStringList(_ownedKey)?.toSet() ?? <String>{};
    owned.add('maple');
    // The Neon Shadow skin is the default equipped cue, so it is
    // owned from the start like the starter cue.
    owned.add('neon_shadow');
    return owned;
  }

  Future<bool> isOwned(String cueId) async =>
      (await ownedIds()).contains(cueId);

  Future<void> grant(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    final owned = prefs.getStringList(_ownedKey)?.toSet() ?? <String>{};
    owned.add(cueId);
    await prefs.setStringList(_ownedKey, owned.toList());
  }

  Future<String> equippedId() async {
    final prefs = await SharedPreferences.getInstance();
    // Default equipped cue: Classic Maple, the wooden cue. A fresh
    // profile used to land on the Neon Shadow skin, a near-black violet
    // that read as part of a violet table rather than as a stick in the
    // player's hand. Skins stay skins - you equip them - and a profile
    // that has already chosen one keeps it.
    return prefs.getString(_equippedKey) ?? 'maple';
  }

  Future<void> equip(String cueId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_equippedKey, cueId);
    // Keep the stage 1 key in sync (game screen reads it).
    await PoolProfileService().setSelectedCueId(cueId);
  }

  /// Cues in a category, owned ones first.
  static List<PoolCue> byCategory(PoolCueCategory category) =>
      kPoolCues.where((c) => c.category == category).toList();

  /// Cues in a Surprise Box rarity tier.
  static List<PoolCue> byRarity(PoolCueRarity rarity) =>
      kPoolCues.where((c) => c.rarity == rarity).toList();
}

