import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'pool_pass.dart';
import 'pool_wallet.dart';

/// The pool world's REAL-MONEY store (video 4 + video 2 prices, read from
/// the frames — NOT free, NOT replaced by in-app currency).
///
/// Every price below is the real EGP price from the videos. The buttons
/// always show the real price: when the Play Store has the product, the
/// label comes from the store's own [ProductDetails.price]; before
/// publishing (products not activated in Play Console yet) the label
/// falls back to the coded EGP price, so the price is visible and
/// correct either way.
///
/// Publishing checklist — the ONLY step: create these exact product IDs
/// in Google Play Console with the EGP prices below, then the same code
/// starts completing real purchases. No code change is needed.
///
/// On web (and before publishing) the store is unavailable: [buy]
/// returns [PoolStoreOutcome.storeUnavailable] and the UI must say so
/// plainly ("available after publishing") instead of silently failing
/// or pretending the purchase worked. All purchases are consumable;
/// grants land locally (the pool economy is local until the server-side
/// economy lands at publishing).
enum PoolStoreProductKind {
  coins,
  cash,
  piggyBreak,
  pass,
  passDeal,
  pastSeason,
  elite,
}

class PoolStoreProduct {
  const PoolStoreProduct({
    required this.id,
    required this.kind,
    required this.amount,
    required this.vipPoints,
    required this.egpPrice,
    required this.titleEn,
    required this.titleAr,
  });

  /// Google Play product ID. Create exactly these in Play Console.
  final String id;
  final PoolStoreProductKind kind;

  /// Coins / cash granted (0 for pass / piggy / elite).
  final int amount;

  /// VIP Points granted with the purchase (0 where the video shows none).
  final int vipPoints;

  /// Real EGP price from the videos (fallback label before publishing).
  final double egpPrice;

  final String titleEn;
  final String titleAr;
}

/// Coins Packs (video 2 shop, Coins & Cash tab).
const List<PoolStoreProduct> kPoolCoinPacks = <PoolStoreProduct>[
  PoolStoreProduct(
    id: 'kivoo_pool_coins_25000',
    kind: PoolStoreProductKind.coins,
    amount: 25000,
    vipPoints: 260,
    egpPrice: 49.99,
    titleEn: '25,000 coins',
    titleAr: '25,000 كوين',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_coins_65000',
    kind: PoolStoreProductKind.coins,
    amount: 65000,
    vipPoints: 728,
    egpPrice: 124.99,
    titleEn: '65,000 coins',
    titleAr: '65,000 كوين',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_coins_140000',
    kind: PoolStoreProductKind.coins,
    amount: 140000,
    vipPoints: 1664,
    egpPrice: 249.99,
    titleEn: '140,000 coins',
    titleAr: '140,000 كوين',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_coins_320000',
    kind: PoolStoreProductKind.coins,
    amount: 320000,
    vipPoints: 3848,
    egpPrice: 469.99,
    titleEn: '320,000 coins',
    titleAr: '320,000 كوين',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_coins_1000000',
    kind: PoolStoreProductKind.coins,
    amount: 1000000,
    vipPoints: 11180,
    egpPrice: 1249.99,
    titleEn: '1,000,000 coins',
    titleAr: '1,000,000 كوين',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_coins_2500000',
    kind: PoolStoreProductKind.coins,
    amount: 2500000,
    vipPoints: 26000,
    egpPrice: 2499.99,
    titleEn: '2,500,000 coins',
    titleAr: '2,500,000 كوين',
  ),
];

/// Cash Packs (video 2 shop, Coins & Cash tab).
const List<PoolStoreProduct> kPoolCashPacks = <PoolStoreProduct>[
  PoolStoreProduct(
    id: 'kivoo_pool_cash_22',
    kind: PoolStoreProductKind.cash,
    amount: 22,
    vipPoints: 260,
    egpPrice: 49.99,
    titleEn: '22 cash',
    titleAr: '22 كاش',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_cash_55',
    kind: PoolStoreProductKind.cash,
    amount: 55,
    vipPoints: 728,
    egpPrice: 124.99,
    titleEn: '55 cash',
    titleAr: '55 كاش',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_cash_121',
    kind: PoolStoreProductKind.cash,
    amount: 121,
    vipPoints: 1664,
    egpPrice: 249.99,
    titleEn: '121 cash',
    titleAr: '121 كاش',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_cash_275',
    kind: PoolStoreProductKind.cash,
    amount: 275,
    vipPoints: 3848,
    egpPrice: 469.99,
    titleEn: '275 cash',
    titleAr: '275 كاش',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_cash_880',
    kind: PoolStoreProductKind.cash,
    amount: 880,
    vipPoints: 11180,
    egpPrice: 1249.99,
    titleEn: '880 cash',
    titleAr: '880 كاش',
  ),
  PoolStoreProduct(
    id: 'kivoo_pool_cash_2200',
    kind: PoolStoreProductKind.cash,
    amount: 2200,
    vipPoints: 26000,
    egpPrice: 2499.99,
    titleEn: '2,200 cash',
    titleAr: '2,200 كاش',
  ),
];

/// Piggy Bank break (video 4 piggy screen: EGP 99.99).
const PoolStoreProduct kPoolPiggyBreakProduct = PoolStoreProduct(
  id: 'kivoo_pool_piggy_break',
  kind: PoolStoreProductKind.piggyBreak,
  amount: 0,
  vipPoints: 0,
  egpPrice: 99.99,
  titleEn: 'Break Piggy Bank',
  titleAr: 'كسر الحصالة',
);

/// Pool Pass premium (video 3: EGP 249.99) and the first-purchase deal
/// (EGP 124.99 — shown once, until the deal is used).
const PoolStoreProduct kPoolPassProduct = PoolStoreProduct(
  id: 'kivoo_pool_pass',
  kind: PoolStoreProductKind.pass,
  amount: 0,
  vipPoints: 0,
  egpPrice: 249.99,
  titleEn: 'KIVOO PASS',
  titleAr: 'KIVOO PASS',
);

const PoolStoreProduct kPoolPassDealProduct = PoolStoreProduct(
  id: 'kivoo_pool_pass_deal',
  kind: PoolStoreProductKind.passDeal,
  amount: 0,
  vipPoints: 0,
  egpPrice: 124.99,
  titleEn: 'KIVOO PASS — 1st purchase deal',
  titleAr: 'KIVOO PASS — عرض أول شراء',
);

/// Past-season premium rewards (video 3: EGP 249.99).
const PoolStoreProduct kPoolPastSeasonProduct = PoolStoreProduct(
  id: 'kivoo_pool_pass_past_season',
  kind: PoolStoreProductKind.pastSeason,
  amount: 0,
  vipPoints: 0,
  egpPrice: 249.99,
  titleEn: 'Past Season Rewards',
  titleAr: 'جوايز الموسم اللي فات',
);

/// Elite membership (video 4 Elite Shop "Go Elite!"). The video shows
/// no price on the card, so Kivoo's price is EGP 249.99 (same as the
/// Pool Pass) — change it in this one place if needed.
const PoolStoreProduct kPoolEliteProduct = PoolStoreProduct(
  id: 'kivoo_pool_elite',
  kind: PoolStoreProductKind.elite,
  amount: 0,
  vipPoints: 0,
  egpPrice: 249.99,
  titleEn: 'Elite Membership',
  titleAr: 'عضوية Elite',
);

/// Every product the Play Store must know about.
List<PoolStoreProduct> get kPoolStoreProducts => <PoolStoreProduct>[
      ...kPoolCoinPacks,
      ...kPoolCashPacks,
      kPoolPiggyBreakProduct,
      kPoolPassProduct,
      kPoolPassDealProduct,
      kPoolPastSeasonProduct,
      kPoolEliteProduct,
    ];

enum PoolStoreOutcome { granted, storeUnavailable, cancelled, error }

class PoolStoreResult {
  const PoolStoreResult(this.outcome, {this.message = ''});

  final PoolStoreOutcome outcome;

  /// Human-readable detail for the UI (already worded for the user).
  final String message;
}

/// VIP Points (the purple "VIP" currency in the videos).
///
/// Earned from real-money packs (+260 … +26,000 per pack, as printed on
/// the pack) and from breaking the Piggy Bank: 1 VIP Point per 250 coins
/// saved (Kivoo's rule — the video shows +664 for 175,000 saved, which
/// is the same order of magnitude; the exact original formula is not
/// visible in the frames).
class PoolVipService {
  static const _vipKey = 'pool_vip_points';

  /// VIP Points per coins saved in the Piggy Bank.
  static int vipPointsForPiggy(int savedCoins) => savedCoins ~/ 250;

  Future<int> vipPoints() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(_vipKey) ?? 0;
  }

  Future<int> addVipPoints(int amount) async {
    if (amount <= 0) return vipPoints();
    final prefs = await SharedPreferences.getInstance();
    final total = (prefs.getInt(_vipKey) ?? 0) + amount;
    await prefs.setInt(_vipKey, total);
    return total;
  }
}

/// Elite membership flag (Elite Shop "Go Elite!").
class PoolEliteService {
  static const _eliteKey = 'pool_elite_member';

  Future<bool> isEliteMember() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_eliteKey) ?? false;
  }

  Future<void> setEliteMember(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_eliteKey, value);
  }
}

/// The real-money store. One instance, initialized once (call [init]
/// from the pool hub before any buy button can be tapped).
class PoolStoreService {
  PoolStoreService._();

  static final PoolStoreService instance = PoolStoreService._();

  static const _dealUsedKey = 'pool_store_pass_deal_used';

  bool _initialized = false;
  bool _storeAvailable = false;
  Map<String, ProductDetails> _details = <String, ProductDetails>{};
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  final Map<String, Completer<PoolStoreResult>> _pending =
      <String, Completer<PoolStoreResult>>{};

  /// True only when the native store answered with product details.
  /// False on web and before publishing (products not activated yet).
  bool get isStoreAvailable => _storeAvailable;

  /// Whether the first-purchase Pool Pass deal was already used.
  Future<bool> hasUsedPassDeal() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_dealUsedKey) ?? false;
  }

  /// The price label for a buy button: the store's own localized price
  /// when the product exists, otherwise the coded EGP price.
  String priceLabel(PoolStoreProduct product) {
    final details = _details[product.id];
    if (details != null) return details.price;
    return 'EGP ${product.egpPrice.toStringAsFixed(2)}';
  }

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      if (kIsWeb) return; // No Play Store on web.
      final available = await InAppPurchase.instance.isAvailable();
      if (!available) return;
      _subscription = InAppPurchase.instance.purchaseStream.listen(
        _onPurchases,
        onError: (_) {},
      );
      final response = await InAppPurchase.instance.queryProductDetails(
        kPoolStoreProducts.map((p) => p.id).toSet(),
      );
      if (response.error != null) return;
      _details = <String, ProductDetails>{
        for (final d in response.productDetails) d.id: d,
      };
      _storeAvailable = _details.isNotEmpty;
    } catch (_) {
      // MissingPluginException on unsupported platforms, or any store
      // error: the store is simply unavailable — never crash the app.
      _storeAvailable = false;
    }
  }

  void _onPurchases(List<PurchaseDetails> purchases) {
    for (final purchase in purchases) {
      final completer = _pending.remove(purchase.productID);
      switch (purchase.status) {
        case PurchaseStatus.purchased:
        case PurchaseStatus.restored:
          // Grant first, then finish the transaction.
          unawaited(_grantAndFinish(purchase, completer));
        case PurchaseStatus.canceled:
          completer?.complete(
            const PoolStoreResult(
              PoolStoreOutcome.cancelled,
              message: 'Purchase cancelled',
            ),
          );
        case PurchaseStatus.error:
          completer?.complete(
            PoolStoreResult(
              PoolStoreOutcome.error,
              message: purchase.error?.message ?? 'Purchase failed',
            ),
          );
        case PurchaseStatus.pending:
          break;
      }
    }
  }

  Future<void> _grantAndFinish(
    PurchaseDetails purchase,
    Completer<PoolStoreResult>? completer,
  ) async {
    try {
      final product = kPoolStoreProducts.firstWhere(
        (p) => p.id == purchase.productID,
        orElse: () => kPoolPassProduct,
      );
      // Idempotency: a purchaseID grants once, ever. Restored/replayed
      // transactions for consumables must not re-mint coins.
      final prefs = await SharedPreferences.getInstance();
      final ledger = prefs.getStringList('pool_store_granted_ids') ?? [];
      final pid = purchase.purchaseID ?? '';
      if (pid.isNotEmpty && ledger.contains(pid)) {
        await InAppPurchase.instance.completePurchase(purchase);
        completer?.complete(const PoolStoreResult(PoolStoreOutcome.granted));
        return;
      }
      await _grant(product);
      if (pid.isNotEmpty) {
        ledger.add(pid);
        await prefs.setStringList(
            'pool_store_granted_ids', ledger.take(500).toList());
      }
      await InAppPurchase.instance.completePurchase(purchase);
      completer?.complete(
        const PoolStoreResult(PoolStoreOutcome.granted),
      );
    } catch (_) {
      completer?.complete(
        const PoolStoreResult(
          PoolStoreOutcome.error,
          message: 'Purchase completed but the reward could not be granted',
        ),
      );
    }
  }

  /// Grants the reward for a completed purchase. Called only after the
  /// store confirms the payment.
  Future<void> _grant(PoolStoreProduct product) async {
    final wallet = PoolWalletService();
    final vip = PoolVipService();
    switch (product.kind) {
      case PoolStoreProductKind.coins:
        await wallet.addCoins(product.amount, toPiggy: false, allowOffline: true);
        await vip.addVipPoints(product.vipPoints);
      case PoolStoreProductKind.cash:
        await wallet.addCash(product.amount, allowOffline: true);
        await vip.addVipPoints(product.vipPoints);
      case PoolStoreProductKind.piggyBreak:
        final saved = await wallet.claimPiggy();
        await vip.addVipPoints(PoolVipService.vipPointsForPiggy(saved));
      case PoolStoreProductKind.pass:
      case PoolStoreProductKind.passDeal:
        await PoolPassService().setPremium(true);
        if (product.kind == PoolStoreProductKind.passDeal) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setBool(_dealUsedKey, true);
        }
      case PoolStoreProductKind.pastSeason:
        await PoolPassService().setPremium(true);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('pool_pass_past_offer_bought', true);
      case PoolStoreProductKind.elite:
        await PoolEliteService().setEliteMember(true);
    }
  }

  /// Attempts a real store purchase. Before publishing (or on web) the
  /// store reports the product unavailable and this returns
  /// [PoolStoreOutcome.storeUnavailable] — the caller shows "available
  /// after publishing" and grants nothing.
  Future<PoolStoreResult> buy(PoolStoreProduct product) async {
    await init();
    if (!_storeAvailable) {
      return const PoolStoreResult(
        PoolStoreOutcome.storeUnavailable,
        message: 'Available after publishing — the store is not active yet',
      );
    }
    final details = _details[product.id];
    if (details == null) {
      return const PoolStoreResult(
        PoolStoreOutcome.storeUnavailable,
        message: 'Available after publishing — this product is not live yet',
      );
    }
    try {
      final completer = Completer<PoolStoreResult>();
      _pending[product.id] = completer;
      final ok = await InAppPurchase.instance.buyConsumable(
        purchaseParam: PurchaseParam(productDetails: details),
      );
      if (!ok) {
        _pending.remove(product.id);
        return const PoolStoreResult(
          PoolStoreOutcome.error,
          message: 'Could not start the purchase',
        );
      }
      return completer.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () {
          _pending.remove(product.id);
          return const PoolStoreResult(
            PoolStoreOutcome.error,
            message: 'Purchase timed out',
          );
        },
      );
    } catch (_) {
      _pending.remove(product.id);
      return const PoolStoreResult(
        PoolStoreOutcome.error,
        message: 'Purchase failed',
      );
    }
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
  }
}
