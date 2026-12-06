import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../widgets/app_banner.dart';
import '../../widgets/avatar_frames.dart';
import '../../config/app_theme.dart';
import '../../services/economy_service.dart';
import '../../config/localization.dart';
import '../../widgets/profile_photo.dart';

/// One shop item: an avatar frame or a chat colour, paid with coins only.
class ShopItem {
  final String id;
  final String kind;
  final String ar;
  final String en;
  final int price;
  final IconData icon;
  final Color color;

  const ShopItem({
    required this.id,
    required this.kind,
    required this.ar,
    required this.en,
    required this.price,
    required this.icon,
    required this.color,
  });
}

const List<ShopItem> kShopItems = <ShopItem>[
  ShopItem(
    id: 'frame_bronze',
    kind: 'frame',
    ar: 'إطار برونز',
    en: 'Bronze frame',
    price: 100,
    icon: Icons.circle_outlined,
    color: KivooTheme.goldBrown,
  ),
  ShopItem(
    id: 'frame_silver',
    kind: 'frame',
    ar: 'إطار فضي',
    en: 'Silver frame',
    price: 250,
    icon: Icons.circle_outlined,
    color: KivooTheme.slateGrey,
  ),
  ShopItem(
    id: 'frame_gold',
    kind: 'frame',
    ar: 'إطار دهبي',
    en: 'Gold frame',
    price: 500,
    icon: Icons.circle_outlined,
    color: KivooTheme.amber,
  ),
  ShopItem(
    id: 'frame_neon',
    kind: 'frame',
    ar: 'إطار نيون',
    en: 'Neon frame',
    price: 800,
    icon: Icons.circle_outlined,
    color: KivooTheme.cyan,
  ),
  ShopItem(
    id: 'frame_rose',
    kind: 'frame',
    ar: 'إطار ورد',
    en: 'Rose frame',
    price: 650,
    icon: Icons.circle_outlined,
    color: Color(0xFFFF7BC5),
  ),
  ShopItem(
    id: 'frame_obsidian',
    kind: 'frame',
    ar: 'إطار أوبسيديان',
    en: 'Obsidian frame',
    price: 900,
    icon: Icons.circle_outlined,
    color: Color(0xFF8A6BFF),
  ),
  ShopItem(
    id: 'chat_violet',
    kind: 'chat_color',
    ar: 'لون رسايل بنفسجي',
    en: 'Violet chat colour',
    price: 150,
    icon: Icons.chat_bubble_rounded,
    color: KivooTheme.violet,
  ),
  ShopItem(
    id: 'chat_green',
    kind: 'chat_color',
    ar: 'لون رسايل أخضر',
    en: 'Green chat colour',
    price: 150,
    icon: Icons.chat_bubble_rounded,
    color: KivooTheme.success,
  ),
  ShopItem(
    id: 'emote_fire',
    kind: 'emote',
    ar: 'إيموشن نار',
    en: 'Fire emote',
    price: 80,
    icon: Icons.local_fire_department_rounded,
    color: KivooTheme.orangeAccent,
  ),
  ShopItem(
    id: 'emote_crown',
    kind: 'emote',
    ar: 'إيموشن تاج',
    en: 'Crown emote',
    price: 120,
    icon: Icons.workspace_premium_rounded,
    color: KivooTheme.goldCoin,
  ),
];

/// The coin shop. Coins are earned by playing (daily tasks, chests, the season
/// pass) - nothing here costs real money, and nothing unlocks with a payment.
/// The shop's tabs: one screen, one tab per category. Callers deep-link by
/// passing the tab they want (the coins pill opens coins, the gems pill opens
/// gems, and so on).
class ShopTab {
  ShopTab._();
  static const String frames = 'frames';
  static const String colours = 'colours';
  static const String emotes = 'emotes';
  static const String gems = 'gems';
  static const String coins = 'coins';
}

class CoinShopScreen extends StatefulWidget {
  final bool isArabic;
  final bool isDarkMode;
  final String initialTab;

  const CoinShopScreen({
    super.key,
    this.isArabic = true,
    this.isDarkMode = true,
    this.initialTab = ShopTab.frames,
  });

  @override
  State<CoinShopScreen> createState() => _CoinShopScreenState();
}

class _CoinShopScreenState extends State<CoinShopScreen> {
  String _busyId = '';
  late String _tab;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  Set<String> _ownedFrom(Map<String, dynamic> data) {
    final shop = data['shop'];
    final owned = shop is Map ? shop['owned'] : null;
    if (owned is! List) return <String>{};
    return owned.where((e) => e != null).map((e) => e.toString()).toSet();
  }

  String _equippedFrame(Map<String, dynamic> data) {
    final shop = data['shop'];
    if (shop is! Map) return '';
    return (shop['frame'] ?? '').toString();
  }

  Future<void> _buy(ShopItem item, Map<String, dynamic> data) async {
    if (_busyId.isNotEmpty) return;
    final coins = data['coins'] is num ? (data['coins'] as num).toInt() : 0;
    final owned = _ownedFrom(data);
    final ref = FirebaseFirestore.instance
        .collection('users')
        .doc((data['__uid'] ?? '').toString());
    if (item.kind == 'frame' && owned.contains(item.id)) {
      setState(() => _busyId = item.id);
      try {
        // Nested map on purpose: a dotted key in set() is stored as a literal
        // field name ("shop.frame"), which the shop readers never see.
        await ref.set(<String, dynamic>{
          'shop': <String, dynamic>{'frame': item.id},
        }, SetOptions(merge: true));
        if (!mounted) return;
        AppBanner.show(
          context,
          AppLocalizations.tr3(
            'الإطار اتفعّل',
            'تفعّل الإطار',
            'Frame equipped',
          ),
          type: AppBannerType.success,
        );
      } finally {
        if (mounted) setState(() => _busyId = '');
      }
      return;
    }
    if (owned.contains(item.id)) return;
    if (coins < item.price) {
      AppBanner.show(
        context,
        AppLocalizations.tr3(
          'الكوينز مش كفاية. العب مهام يومية تاخد كوينز.',
          'الكوينز مو كفاية. العب مهام يومية بتاخد كوينز.',
          'Not enough coins. Play daily tasks to earn more.',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    setState(() => _busyId = item.id);
    try {
      // KIVOO_ECONOMY (S1): the purchase runs in the `buyShopItem` Cloud
      // Function — it re-reads the live balance and ownership server-side
      // and charges the server catalog price, so a second device or a
      // double tap cannot spend twice or go negative. The client price
      // check above is only a fast pre-check for the message.
      // BUG 9 FIX (2026-12-05): when the functions are unreachable the
      // purchase runs as a direct transaction (see EconomyService), and a
      // failure now says WHY instead of spinning and going silent.
      final res = await EconomyService.buyShopItemResult(item.id);
      if (!mounted) return;
      final reason = res == null
          ? 'failed'
          : (res['ok'] == true ? null : (res['reason'] ?? 'failed').toString());
      if (reason != null) {
        AppBanner.show(
          context,
          reason == 'already-owned'
              ? AppLocalizations.tr3(
                  'الأيتم ده عندك أصلاً',
                  'الآيتم هذا عندك أصلاً',
                  'You already own this item',
                )
              : reason == 'insufficient'
                  ? AppLocalizations.tr3(
                      'الكوينز مش كفاية. العب مهام يومية تاخد كوينز.',
                      'الكوينز مو كفاية. العب مهام يومية بتاخد كوينز.',
                      'Not enough coins. Play daily tasks to earn more.',
                    )
                  : AppLocalizations.tr3(
                      'حصلت مشكلة في الشراء، حاول تاني',
                      'صارت مشكلة بالشراء، حاول مرة ثانية',
                      'Purchase failed, try again',
                    ),
          type: AppBannerType.error,
        );
        return;
      }
      AppBanner.show(
        context,
        AppLocalizations.tr3(
          'اتشرى! خلاص بقى بتاعك',
          'انشرى! صار لك',
          'Bought! It is yours',
        ),
        type: AppBannerType.success,
      );
    } finally {
      if (mounted) setState(() => _busyId = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? '';
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(widget.isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              AppLocalizations.tr3('المتجر', 'المتجر', 'Shop'),
              style: TextStyle(
                color: _textColor,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.2,
              ),
            ),
          ),
          body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            stream: uid.isEmpty
                ? Stream<DocumentSnapshot<Map<String, dynamic>>>.empty()
                : FirebaseFirestore.instance
                      .collection('users')
                      .doc(uid)
                      .snapshots(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Text(
                      AppLocalizations.tr3(
                        'مش قادرين نفتح المتجر دلوقتي',
                        'ما قدرنا نفتح المتجر الحين',
                        'Could not load the shop',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _mutedColor),
                    ),
                  ),
                );
              }
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final data = <String, dynamic>{
                ...?snapshot.data?.data(),
                '__uid': uid,
              };
              final coins = data['coins'] is num
                  ? (data['coins'] as num).toInt()
                  : 0;
              final gems = data['gems'] is num
                  ? (data['gems'] as num).toInt()
                  : 0;
              final photo = (data['photo'] ?? '').toString();
              final name = (data['name'] ?? data['username'] ?? '').toString();
              final owned = _ownedFrom(data);
              final equipped = _equippedFrame(data);
              return Column(
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
                    child: _balanceHeader(coins, gems),
                  ),
                  const SizedBox(height: 12),
                  _tabBar(),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 28),
                      children: _tabContent(
                        coins: coins,
                        owned: owned,
                        equipped: equipped,
                        photo: photo,
                        name: name,
                        uid: uid,
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Both balances, plus the one rule that matters: coins are earned.
  Widget _balanceHeader(int coins, int gems) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            KivooTheme.violet.withValues(alpha: 0.42),
            KivooTheme.cyan.withValues(alpha: 0.26),
          ],
        ),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: KivooTheme.violet.withValues(alpha: 0.28),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          _balancePill(
            Icons.monetization_on_rounded,
            KivooTheme.amber,
            '$coins',
            AppLocalizations.tr3('كوينز', 'كوينز', 'coins'),
          ),
          const SizedBox(width: 8),
          _balancePill(
            Icons.diamond_rounded,
            const Color(0xFF7FD8FF),
            '$gems',
            AppLocalizations.tr3('جيمز', 'جيمز', 'gems'),
          ),
          const Spacer(),
          Flexible(
            child: Text(
              AppLocalizations.tr3(
                'مفيش دفع فلوس',
                'ما في دفع فلوس',
                'No real money',
              ),
              textAlign: TextAlign.end,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.62),
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _balancePill(IconData icon, Color color, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.24),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, color: color, size: 15),
          const SizedBox(width: 5),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.55),
              fontSize: 9.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  /// Five equal pills, so nothing clips on a 390-wide phone.
  Widget _tabBar() {
    final tabs = <List<String>>[
      <String>[
        ShopTab.frames,
        AppLocalizations.tr3('الإطارات', 'الإطارات', 'Frames'),
      ],
      <String>[
        ShopTab.colours,
        AppLocalizations.tr3('ألوان', 'ألوان', 'Colours'),
      ],
      <String>[
        ShopTab.emotes,
        AppLocalizations.tr3('إيموشنز', 'إيموشنز', 'Emotes'),
      ],
      <String>[ShopTab.gems, AppLocalizations.tr3('جيمز', 'جيمز', 'Gems')],
      <String>[ShopTab.coins, AppLocalizations.tr3('كوينز', 'كوينز', 'Coins')],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: <Widget>[
          for (int i = 0; i < tabs.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 6),
            Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _tab = tabs[i][0]),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  height: 34,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    gradient: _tab == tabs[i][0]
                        ? LinearGradient(
                            colors: <Color>[
                              KivooTheme.violet.withValues(alpha: 0.95),
                              KivooTheme.cyan.withValues(alpha: 0.95),
                            ],
                          )
                        : null,
                    color: _tab == tabs[i][0]
                        ? null
                        : Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _tab == tabs[i][0]
                          ? Colors.transparent
                          : Colors.white.withValues(alpha: 0.10),
                    ),
                    boxShadow: _tab == tabs[i][0]
                        ? <BoxShadow>[
                            BoxShadow(
                              color: KivooTheme.violet.withValues(alpha: 0.38),
                              blurRadius: 14,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    tabs[i][1],
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      color: _tab == tabs[i][0]
                          ? Colors.white
                          : Colors.white.withValues(alpha: 0.66),
                      fontSize: 11.5,
                      fontWeight: _tab == tabs[i][0]
                          ? FontWeight.w800
                          : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Widget> _tabContent({
    required int coins,
    required Set<String> owned,
    required String equipped,
    required String photo,
    required String name,
    required String uid,
  }) {
    if (_tab == ShopTab.gems) return _gemsTab();
    if (_tab == ShopTab.coins) return _coinsTab();

    final kind = _tab == ShopTab.colours
        ? 'chat_color'
        : (_tab == ShopTab.emotes ? 'emote' : 'frame');
    final items = kShopItems.where((item) => item.kind == kind).toList();
    if (items.isEmpty) {
      return <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 40),
          child: Text(
            AppLocalizations.tr3(
              'مفيش حاجة هنا لسه',
              'ما في شي هنا لين الحين',
              'Nothing here yet',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(color: _mutedColor),
          ),
        ),
      ];
    }
    final featured = items.firstWhere(
      (item) => item.id == equipped,
      orElse: () => items.first,
    );
    final rest = items.where((item) => item.id != featured.id).toList();
    return <Widget>[
      _featured(
        featured,
        isOwned: owned.contains(featured.id),
        isEquipped: featured.kind == 'frame' && equipped == featured.id,
        coins: coins,
        owned: owned,
        equipped: equipped,
        photo: photo,
        name: name,
        uid: uid,
      ),
      if (rest.isNotEmpty) ...<Widget>[
        const SizedBox(height: 18),
        _sectionLabel(kind),
        const SizedBox(height: 14),
        _grid(
          rest,
          owned: owned,
          equipped: equipped,
          coins: coins,
          photo: photo,
          name: name,
          uid: uid,
        ),
      ],
    ];
  }

  /// The hero item: the biggest preview in the shop, on the player's own photo.
  Widget _featured(
    ShopItem item, {
    required bool isOwned,
    required bool isEquipped,
    required int coins,
    required Set<String> owned,
    required String equipped,
    required String photo,
    required String name,
    required String uid,
  }) {
    final rarity = _rarity(item);
    return _shine(
      radius: 20,
      colors: <Color>[
        KivooTheme.violet.withValues(alpha: 0.50),
        rarity.color.withValues(alpha: 0.34),
        Colors.white.withValues(alpha: 0.03),
      ],
      borderColor: rarity.color.withValues(alpha: 0.65),
      glow: rarity.color.withValues(alpha: 0.34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              _frameAvatar(
                item: item,
                photo: photo,
                name: name,
                uid: uid,
                size: 96,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        _rarityChip(rarity, featured: true),
                        if (isEquipped) ...<Widget>[
                          const SizedBox(width: 6),
                          _stateChip(
                            AppLocalizations.tr3('مفعّل', 'مفعّل', 'Equipped'),
                            KivooTheme.cyan,
                          ),
                        ] else if (isOwned) ...<Widget>[
                          const SizedBox(width: 6),
                          _stateChip(
                            AppLocalizations.tr3('بتاعك', 'لك', 'Owned'),
                            KivooTheme.violet,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 7),
                    Text(
                      widget.isArabic ? item.ar : item.en,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _textColor,
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.monetization_on_rounded,
                          color: KivooTheme.amber,
                          size: 15,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '${item.price}',
                          style: TextStyle(
                            color: _textColor,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: isEquipped
                ? Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: KivooTheme.cyan.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Text(
                      AppLocalizations.tr3(
                        'مفعّل على بروفايلك',
                        'مفعّل على بروفايلك',
                        'Equipped on your profile',
                      ),
                      style: TextStyle(
                        color: KivooTheme.cyan,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  )
                : _ctaButton(
                    item,
                    isOwned: isOwned,
                    coins: coins,
                    owned: owned,
                    equipped: equipped,
                    big: true,
                  ),
          ),
        ],
      ),
    );
  }

  Widget _grid(
    List<ShopItem> items, {
    required Set<String> owned,
    required String equipped,
    required int coins,
    required String photo,
    required String name,
    required String uid,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final gap = KivooSpacing.md;
        final cardWidth = (constraints.maxWidth - gap) / 2;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: items.map((item) {
            final rarity = _rarity(item);
            final isOwned = owned.contains(item.id);
            final isEquipped = item.kind == 'frame' && equipped == item.id;
            return SizedBox(
              width: cardWidth,
              child: _shine(
                radius: 18,
                colors: <Color>[
                  rarity.color.withValues(alpha: 0.34),
                  rarity.color.withValues(alpha: 0.10),
                  Colors.white.withValues(alpha: 0.02),
                ],
                borderColor: isEquipped
                    ? KivooTheme.cyan.withValues(alpha: 0.75)
                    : rarity.color.withValues(alpha: 0.32),
                glow: rarity.color.withValues(alpha: isEquipped ? 0.40 : 0.16),
                padding: const EdgeInsets.all(11),
                child: SizedBox(
                  height: 142,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          _frameAvatar(
                            item: item,
                            photo: photo,
                            name: name,
                            uid: uid,
                            size: 48,
                          ),
                          const Spacer(),
                          if (isEquipped)
                            Icon(
                              Icons.check_circle_rounded,
                              size: 15,
                              color: KivooTheme.cyan,
                            )
                          else if (isOwned)
                            Icon(
                              Icons.verified_rounded,
                              size: 15,
                              color: KivooTheme.violet.withValues(alpha: 0.9),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        widget.isArabic ? item.ar : item.en,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _textColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        rarity.label,
                        style: TextStyle(
                          color: rarity.color,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                      const Spacer(),
                      Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.amber.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                const Icon(
                                  Icons.monetization_on_rounded,
                                  color: KivooTheme.amber,
                                  size: 10,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  '${item.price}',
                                  style: const TextStyle(
                                    color: KivooTheme.amber,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (isEquipped)
                            Text(
                              AppLocalizations.tr3('مفعّل', 'مفعّل', 'On'),
                              style: TextStyle(
                                color: KivooTheme.cyan,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            )
                          else
                            _ctaButton(
                              item,
                              isOwned: isOwned,
                              coins: coins,
                              owned: owned,
                              equipped: equipped,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _sectionLabel(String kind) {
    final text = kind == 'chat_color'
        ? AppLocalizations.tr3('ألوان تانية', 'ألوان ثانية', 'More colours')
        : (kind == 'emote'
              ? AppLocalizations.tr3(
                  'إيموشنز تانية',
                  'إيموشنز ثانية',
                  'More emotes',
                )
              : AppLocalizations.tr3(
                  'إطارات تانية',
                  'إطارات ثانية',
                  'More frames',
                ));
    return Row(
      children: <Widget>[
        Text(
          text,
          style: TextStyle(
            color: _mutedColor,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.14),
          ),
        ),
      ],
    );
  }

  /// A card surface: rarity gradient, a soft glow, and one diagonal shine.
  Widget _shine({
    required double radius,
    required List<Color> colors,
    required Color borderColor,
    required Color glow,
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(14),
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
        boxShadow: <BoxShadow>[
          BoxShadow(color: glow, blurRadius: 18, offset: const Offset(0, 8)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius - 1),
        child: Stack(
          children: <Widget>[
            Positioned(
              top: -60,
              left: -30,
              child: Transform.rotate(
                angle: -0.6,
                child: Container(
                  width: 64,
                  height: 260,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        Colors.white.withValues(alpha: 0.10),
                        Colors.white.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }

  /// The item drawn around the player's own photo. Real frames use the drawn
  /// frame artwork; colours and emotes keep a simple tinted disc.
  Widget _frameAvatar({
    required ShopItem item,
    required String photo,
    required String name,
    required String uid,
    required double size,
  }) {
    if (item.kind == 'frame') {
      return FramedAvatar(
        frameId: item.id,
        size: size,
        child: UserAvatar(
          uid: uid,
          photo: photo,
          name: name,
          size: size * 0.80,
        ),
      );
    }
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: item.color.withValues(alpha: 0.18),
        border: Border.all(
          color: item.color.withValues(alpha: 0.70),
          width: size * 0.06,
        ),
      ),
      alignment: Alignment.center,
      child: Icon(item.icon, color: item.color, size: size * 0.42),
    );
  }

  Widget _ctaButton(
    ShopItem item, {
    required bool isOwned,
    required int coins,
    required Set<String> owned,
    required String equipped,
    bool big = false,
  }) {
    return GestureDetector(
      onTap: _busyId.isNotEmpty
          ? null
          : () => _buy(item, <String, dynamic>{
              'coins': coins,
              '__uid': FirebaseAuth.instance.currentUser?.uid ?? '',
              'shop': <String, dynamic>{
                'owned': owned.toList(),
                'frame': equipped,
              },
            }),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: big ? 22 : 10,
          vertical: big ? 10 : 4,
        ),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: <Color>[
              KivooTheme.violet.withValues(alpha: 0.95),
              KivooTheme.cyan.withValues(alpha: 0.95),
            ],
          ),
          borderRadius: BorderRadius.circular(big ? 14 : 9),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: KivooTheme.violet.withValues(alpha: 0.35),
              blurRadius: big ? 16 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Text(
          isOwned
              ? AppLocalizations.tr3('استخدم', 'استخدم', 'Use')
              : AppLocalizations.tr3('اشتري', 'اشتري', 'Buy'),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: big ? 14 : 10.5,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }

  Widget _stateChip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _rarityChip(_Rarity rarity, {bool featured = false}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            rarity.color.withValues(alpha: 0.30),
            rarity.color.withValues(alpha: 0.10),
          ],
        ),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: rarity.color.withValues(alpha: 0.55)),
      ),
      child: Text(
        rarity.label,
        style: TextStyle(
          color: rarity.color,
          fontSize: featured ? 9.5 : 9,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.6,
        ),
      ),
    );
  }

  _Rarity _rarity(ShopItem item) {
    if (item.price >= 700) {
      return _Rarity(
        AppLocalizations.tr3('أسطوري', 'أسطوري', 'LEGENDARY'),
        const Color(0xFFFFC14D),
      );
    }
    if (item.price >= 400) {
      return _Rarity(
        AppLocalizations.tr3('ملحمي', 'ملحمي', 'EPIC'),
        const Color(0xFFB37BFF),
      );
    }
    if (item.price >= 200) {
      return _Rarity(
        AppLocalizations.tr3('نادر', 'نادر', 'RARE'),
        const Color(0xFF4FD6FF),
      );
    }
    return _Rarity(
      AppLocalizations.tr3('عادي', 'عادي', 'COMMON'),
      const Color(0xFF9AA6B2),
    );
  }

  /// Gems have no stock yet. This says so plainly instead of inventing items
  /// or pointing at the coin shop.
  List<Widget> _gemsTab() {
    return <Widget>[
      _shine(
        radius: 20,
        colors: <Color>[
          const Color(0xFF00C6FF).withValues(alpha: 0.30),
          const Color(0xFF0072FF).withValues(alpha: 0.12),
          Colors.white.withValues(alpha: 0.02),
        ],
        borderColor: const Color(0xFF00C6FF).withValues(alpha: 0.45),
        glow: const Color(0xFF00C6FF).withValues(alpha: 0.22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.diamond_rounded,
                  color: Color(0xFF7FD8FF),
                  size: 26,
                ),
                const SizedBox(width: 10),
                Text(
                  AppLocalizations.tr3(
                    'متجر الجيمز',
                    'متجر الجيمز',
                    'Gems shop',
                  ),
                  style: TextStyle(
                    color: _textColor,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                _stateChip(
                  AppLocalizations.tr3('قريباً', 'قريباً', 'Soon'),
                  const Color(0xFF7FD8FF),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              AppLocalizations.tr3(
                'الجيمز لسه مش متاحة للشراء. أول ما تنزل هتلاقي هنا إطارات ومؤثرات بريميوم تتفتح بالجيمز.',
                'الجيمز لين الحين ما هي متاحة للشراء. أول ما تنزل بتلاقي هنا إطارات ومؤثرات بريميوم تنفتح بالجيمز.',
                'Gems are not for sale yet. When they land, premium frames and effects will unlock here.',
              ),
              style: TextStyle(color: _mutedColor, fontSize: 13, height: 1.5),
            ),
          ],
        ),
      ),
    ];
  }

  /// Coins are earned, never bought, so this tab shows the ways to earn them.
  List<Widget> _coinsTab() {
    final rows = <List<Object>>[
      <Object>[
        Icons.calendar_today_rounded,
        AppLocalizations.tr3('مكافأة يومية', 'مكافأة يومية', 'Daily reward'),
        AppLocalizations.tr3(
          'ادخل كل يوم واستلم 25 كوين',
          'ادخل كل يوم واستلم 25 كوين',
          'Sign in daily and claim 25 coins',
        ),
      ],
      <Object>[
        Icons.bolt_rounded,
        AppLocalizations.tr3('المهام اليومية', 'المهام اليومية', 'Daily tasks'),
        AppLocalizations.tr3(
          'العب ماتش، العب مع صاحبك، واعمل رياكت',
          'العب ماتش، العب مع صاحبك، واعمل رياكت',
          'Play a match, play with a friend, react',
        ),
      ],
      <Object>[
        Icons.emoji_events_rounded,
        AppLocalizations.tr3('البطولات', 'البطولات', 'Tournaments'),
        AppLocalizations.tr3(
          'الجوائز بتتوزع من نتايج البطولات',
          'الجوائز تتوزع من نتايج البطولات',
          'Prizes come from tournament results',
        ),
      ],
    ];
    return <Widget>[
      _shine(
        radius: 20,
        colors: <Color>[
          const Color(0xFFFFB300).withValues(alpha: 0.28),
          const Color(0xFFFF6D00).withValues(alpha: 0.10),
          Colors.white.withValues(alpha: 0.02),
        ],
        borderColor: const Color(0xFFFFB300).withValues(alpha: 0.40),
        glow: const Color(0xFFFFB300).withValues(alpha: 0.20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              AppLocalizations.tr3('اكسب كوينز', 'اكسب كوينز', 'Earn coins'),
              style: TextStyle(
                color: _textColor,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              AppLocalizations.tr3(
                'الكوينز ملهاش شراء بفلوس. بتتكسب من اللعب والمهام.',
                'الكوينز ما لها شراء بفلوس. تنكسب من اللعب والمهام.',
                'Coins cannot be bought. They come from playing and tasks.',
              ),
              style: TextStyle(color: _mutedColor, fontSize: 13, height: 1.5),
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      for (final row in rows) ...<Widget>[
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(KivooSpacing.md),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: <Widget>[
              Icon(row[0] as IconData, size: 20, color: KivooTheme.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      row[1] as String,
                      style: TextStyle(
                        color: _textColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      row[2] as String,
                      style: TextStyle(color: _mutedColor, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }
}

/// A tier label with its own colour, derived from the price.
class _Rarity {
  const _Rarity(this.label, this.color);
  final String label;
  final Color color;
}
