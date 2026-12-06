import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_wallet.dart';

/// Table designs (felt + rails) for the pool world — all Kivoo-original.
///
/// The SHIPPED match table is the Neon World photo
/// (assets/pool/pool_table_beige.webp); this list drives the profile
/// screen's table picker (felt/rail swatches + names) and the
/// fallback painted table's colours. Trophy Road table unlocks grant
/// designs here via [PoolTables.grant]; the profile screen is where
/// the player picks their table.
class PoolTableDesign {
  const PoolTableDesign({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.feltCenter,
    required this.feltEdge,
    required this.rail,
    this.priceCoins = 0,
    this.priceCash = 0,
  });

  final String id;
  final String nameEn;
  final String nameAr;

  /// Felt gradient (centre spotlight -> edge).
  final Color feltCenter;
  final Color feltEdge;

  /// Cushion / rail colour.
  final Color rail;

  final int priceCoins;
  final int priceCash;

  bool get isFree => priceCoins == 0 && priceCash == 0;
}

/// Original Kivoo table designs.
///
/// 'neon_world' is Kivoo's signature table — the London table reborn
/// in Kivoo colours (violet felt, near-black violet rails, gold
/// sights and pinstripes, silver corner brackets): the shipped match
/// table photo (assets/pool/pool_table_beige.webp) IS this design.
/// It is first in the list, free, owned by everyone and the default
/// equipped table; the other designs are alternates picked in the
/// profile screen.
const List<PoolTableDesign> kPoolTables = <PoolTableDesign>[
  PoolTableDesign(
    id: 'neon_world',
    nameEn: 'Neon World',
    nameAr: 'عالم النيون',
    feltCenter: Color(0xFF8B5CF6),
    feltEdge: Color(0xFF4C1D95),
    rail: Color(0xFF1D0C3A),
  ),
  PoolTableDesign(
    id: 'classic',
    nameEn: 'Classic Green',
    nameAr: 'الأخضر الكلاسيكي',
    feltCenter: Color(0xFF3AA76A),
    feltEdge: Color(0xFF166038),
    rail: Color(0xFF5D4037),
  ),
  PoolTableDesign(
    id: 'midnight',
    nameEn: 'Midnight Purple',
    nameAr: 'بنفسجي منتصف الليل',
    feltCenter: Color(0xFF8B5CF6),
    feltEdge: Color(0xFF4C1D95),
    rail: Color(0xFF1E1B4B),
    priceCoins: 8000,
  ),
  PoolTableDesign(
    id: 'neon',
    nameEn: 'Neon Nights',
    nameAr: 'ليالي النيون',
    feltCenter: Color(0xFF2A0A4A),
    feltEdge: Color(0xFF12041F),
    rail: Color(0xFFE879F9),
    priceCoins: 15000,
  ),
  PoolTableDesign(
    id: 'desert',
    nameEn: 'Desert Sand',
    nameAr: 'رمال الصحراء',
    feltCenter: Color(0xFFE8B04B),
    feltEdge: Color(0xFF92400E),
    rail: Color(0xFF78350F),
    priceCoins: 10000,
  ),
  PoolTableDesign(
    id: 'ocean',
    nameEn: 'Ocean Blue',
    nameAr: 'أزرق المحيط',
    feltCenter: Color(0xFF22A8C9),
    feltEdge: Color(0xFF155E75),
    rail: Color(0xFF0E7490),
    priceCoins: 12000,
  ),
  PoolTableDesign(
    id: 'royal',
    nameEn: 'Royal Crimson',
    nameAr: 'قرمزي ملكي',
    feltCenter: Color(0xFFDC2626),
    feltEdge: Color(0xFF7F1D1D),
    rail: Color(0xFFFACC15),
    priceCash: 60,
  ),
];

PoolTableDesign poolTableById(String? id) {
  for (final t in kPoolTables) {
    if (t.id == id) return t;
  }
  return kPoolTables.first;
}

/// Owned + equipped table designs.
///
/// [equipped] is a sync getter over a cached value (the match table
/// view reads it during paint, where no await is possible). Call
/// [init] once at pool-world start (hub / profile load do it) so the
/// cache reflects the player's pick; before that the default Neon
/// World is used, which is the correct fallback.
class PoolTables {
  static const _ownedKey = 'pool_tables_owned';
  static const _equippedKey = 'pool_tables_equipped';

  static PoolTableDesign _equippedCache = kPoolTables.first;
  static Set<String> _ownedCache = <String>{'classic', 'neon_world'};
  static bool _loaded = false;

  /// The currently equipped design (cached; Neon World by default).
  static PoolTableDesign get equipped => _equippedCache;

  /// Owned design ids (cached; 'classic' and 'neon_world' always owned).
  static Set<String> get ownedIdsSync =>
      <String>{..._ownedCache, 'classic', 'neon_world'};

  /// Loads the cache from storage. Safe to call repeatedly.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final owned = prefs.getStringList(_ownedKey)?.toSet() ?? <String>{};
    owned.add('classic');
    owned.add('neon_world');
    _ownedCache = owned;
    _equippedCache = poolTableById(prefs.getString(_equippedKey));
    if (!_ownedCache.contains(_equippedCache.id)) {
      _equippedCache = kPoolTables.first;
    }
    _loaded = true;
  }

  static Future<void> _ensureLoaded() async {
    if (!_loaded) await init();
  }

  /// Owned design ids (storage-backed).
  static Future<Set<String>> ownedIds() async {
    await _ensureLoaded();
    return ownedIdsSync;
  }

  static Future<bool> isOwned(String id) async {
    await _ensureLoaded();
    return _ownedCache.contains(id);
  }

  /// Marks [id] owned (Trophy Road / Pool Pass / boxes grant through
  /// this). Idempotent — granting twice is a no-op.
  static Future<void> grant(String id) async {
    await _ensureLoaded();
    if (!_ownedCache.contains(id)) {
      _ownedCache.add(id);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_ownedKey, _ownedCache.toList());
    }
  }

  /// Equips [id]. Returns false when not owned (equip only owned
  /// designs — buy or earn first).
  static Future<bool> equip(String id) async {
    await _ensureLoaded();
    if (!_ownedCache.contains(id)) return false;
    _equippedCache = poolTableById(id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_equippedKey, id);
    return true;
  }

  /// Buys [id] with pool coins / cash and equips it. Returns false
  /// when the balance is too low (spends nothing). Free designs are
  /// granted directly.
  static Future<bool> buy(String id) async {
    final design = poolTableById(id);
    if (id == 'classic' || design.isFree) {
      await grant(id);
      return equip(id);
    }
    final wallet = PoolWalletService();
    if (design.priceCash > 0) {
      if (!await wallet.spendCash(design.priceCash)) return false;
    } else if (design.priceCoins > 0) {
      if (!await wallet.spendCoins(design.priceCoins)) return false;
    }
    await grant(id);
    return equip(id);
  }
}
