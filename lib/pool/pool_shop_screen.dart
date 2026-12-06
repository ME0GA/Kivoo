import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_boxes.dart';
import 'pool_cues.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The pool Shop: coin bundles (cash → coins), Victory Boxes (coins →
/// box in a hub slot), and a featured cue.
///
/// Real-money top-ups are NOT in stage 2 — the cash bundles section
/// says so honestly (cash is earned from boxes, missions and the pass
/// until the store lands at publishing).
class PoolShopScreen extends StatefulWidget {
  const PoolShopScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  @override
  State<PoolShopScreen> createState() => _PoolShopScreenState();
}

class _PoolShopScreenState extends State<PoolShopScreen> {
  final _wallet = PoolWalletService();
  final _boxes = PoolBoxesService();
  int _coins = 0;
  int _cash = 0;
  bool _loading = true;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
    if (!mounted) return;
    setState(() {
      _coins = coins;
      _cash = cash;
      _loading = false;
    });
  }

  Future<void> _buyCoins(int cashCost, int coinsGain) async {
    SoundManager.playClick();
    if (_cash < cashCost) {
      AppBanner.show(
        context,
        _tr('معاكش كاش كفاية', 'ليس لديك كاش كافٍ', 'Not enough cash'),
        type: AppBannerType.error,
      );
      return;
    }
    if (!await _wallet.spendCash(cashCost)) return;
    await _wallet.addCoins(coinsGain, toPiggy: false);
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr('اشتريت $coinsGain 🪙', 'اشتريت $coinsGain 🪙', 'Bought $coinsGain 🪙'),
      type: AppBannerType.success,
    );
    await _load();
  }

  Future<void> _buyBox(PoolBoxDef def, int priceCoins) async {
    SoundManager.playClick();
    if (_coins < priceCoins) {
      AppBanner.show(
        context,
        _tr('معاكش كوينز كفاية', 'ليس لديك عملات كافية', 'Not enough coins'),
        type: AppBannerType.error,
      );
      return;
    }
    final slot = await _boxes.addBox(def.id);
    if (slot < 0) {
      AppBanner.show(
        context,
        _tr(
          'أماكن الصناديق مليانة — افتح صندوق الأول',
          'أماكن الصناديق ممتلئة — افتح صندوقًا أولًا',
          'Box slots are full — open a box first',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    if (!await _wallet.spendCoins(priceCoins)) return;
    if (!mounted) return;
    AppBanner.show(
      context,
      _tr(
        'الصندوق في المكان ${slot + 1} — هيتفتح بعد ${def.unlock.inHours} ساعة',
        'الصندوق في المكان ${slot + 1} — يُفتح بعد ${def.unlock.inHours} ساعة',
        'Box in slot ${slot + 1} — opens in ${def.unlock.inHours}h',
      ),
      type: AppBannerType.success,
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    const coinBundles = <(int cash, int coins)>[
      (10, 2000),
      (25, 6000),
      (50, 15000),
      (100, 35000),
    ];
    const boxPrices = <String, int>{
      'wooden': 1000,
      'silver': 3000,
      'gold': 8000,
      'kivoo': 20000,
    };

    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: ink),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          _tr('المتجر', 'المتجر', 'Shop'),
          style: TextStyle(color: ink, fontWeight: FontWeight.w800),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: PoolPill(dark: dark, icon: '🪙', text: '$_coins'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: PoolPill(
                dark: dark,
                icon: '💎',
                text: '$_cash',
                color: const Color(0xFF38BDF8),
              ),
            ),
          ),
        ],
      ),
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('كوينز بالكاش', 'عملات بالكاش', 'Coins for cash'),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.9,
                    children: [
                      for (final b in coinBundles)
                        _ShopTile(
                          dark: dark,
                          icon: '🪙',
                          title: '${b.$2} 🪙',
                          action: '${b.$1} 💎',
                          onTap: () => _buyCoins(b.$1, b.$2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('صناديق النصر', 'صناديق النصر', 'Victory Boxes'),
                  ),
                  const SizedBox(height: 10),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.9,
                    children: [
                      for (final def in kPoolBoxDefs)
                        _ShopTile(
                          dark: dark,
                          icon: '📦',
                          title: widget.currentLanguage == 'English'
                              ? def.nameEn
                              : def.nameAr,
                          subtitle: _tr(
                            'يفتح بعد ${def.unlock.inHours} ساعة',
                            'يُفتح بعد ${def.unlock.inHours} ساعة',
                            'Opens in ${def.unlock.inHours}h',
                          ),
                          action: '${boxPrices[def.id]} 🪙',
                          onTap: () => _buyBox(def, boxPrices[def.id]!),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  PoolSectionTitle(
                    dark: dark,
                    title: _tr('عصاية مميزة', 'عصا مميزة', 'Featured cue'),
                  ),
                  const SizedBox(height: 10),
                  _ShopTile(
                    dark: dark,
                    icon: '🎱',
                    title: widget.currentLanguage == 'English'
                        ? 'Gold Rush'
                        : 'ذهب',
                    subtitle: _tr(
                      'Force 80 • Aim 74 • Spin 68 • Time 72',
                      'Force 80 • Aim 74 • Spin 68 • Time 72',
                      'Force 80 • Aim 74 • Spin 68 • Time 72',
                    ),
                    action: '20,000 🪙',
                    onTap: () async {
                      SoundManager.playClick();
                      final cue = poolCueById('gold_rush');
                      final owned = await PoolCueOwnership().isOwned(cue.id);
                      if (owned) {
                        AppBanner.show(
                          context,
                          _tr(
                            'العصاية دي عندك أصلاً',
                            'هذه العصا لديك أصلًا',
                            'You already own this cue',
                          ),
                          type: AppBannerType.info,
                        );
                        return;
                      }
                      if (_coins < 20000) {
                        AppBanner.show(
                          context,
                          _tr(
                            'معاكش كوينز كفاية',
                            'ليس لديك عملات كافية',
                            'Not enough coins',
                          ),
                          type: AppBannerType.error,
                        );
                        return;
                      }
                      if (!await _wallet.spendCoins(20000)) return;
                      await PoolCueOwnership().grant(cue.id);
                      await PoolCueOwnership().equip(cue.id);
                      if (!mounted) return;
                      AppBanner.show(
                        context,
                        _tr(
                          'اشتريت وجهّزت Gold Rush 🎉',
                          'اشتريت وجهّزت Gold Rush 🎉',
                          'Bought and equipped Gold Rush 🎉',
                        ),
                        type: AppBannerType.success,
                      );
                      await _load();
                    },
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _tr(
                      'الكاش بيتجمع من الصناديق والمهام والـ Pool Pass. الشحن بفلوس حقيقية هيوصل مع النشر.',
                      'يُجمع الكاش من الصناديق والمهام وPool Pass. الشحن بأموال حقيقية يصل مع النشر.',
                      'Cash is earned from boxes, missions and the Pool Pass. Real-money top-ups arrive at publishing.',
                    ),
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
      ),
    );
  }
}

class _ShopTile extends StatelessWidget {
  const _ShopTile({
    required this.dark,
    required this.icon,
    required this.title,
    required this.action,
    required this.onTap,
    this.subtitle,
  });

  final bool dark;
  final String icon;
  final String title;
  final String action;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(icon, style: const TextStyle(fontSize: 22)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: KivooTheme.ink(dark),
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: KivooTheme.mutedFor(dark),
                    fontSize: 11,
                  ),
                ),
              ],
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: KivooTheme.goldCoin.withValues(alpha: 0.45),
                  ),
                ),
                child: Text(
                  action,
                  style: const TextStyle(
                    color: KivooTheme.goldCoin,
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
