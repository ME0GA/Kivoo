import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app_banner.dart';
import 'app_theme.dart';
import 'localization.dart';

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
class CoinShopScreen extends StatefulWidget {
  final bool isArabic;
  final bool isDarkMode;

  const CoinShopScreen({
    super.key,
    this.isArabic = true,
    this.isDarkMode = true,
  });

  @override
  State<CoinShopScreen> createState() => _CoinShopScreenState();
}

class _CoinShopScreenState extends State<CoinShopScreen> {
  String _busyId = '';

  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  Set<String> _ownedFrom(Map<String, dynamic> data) {
    final shop = data['shop'];
    final owned = shop is Map ? shop['owned'] : null;
    if (owned is! List) return <String>{};
    return owned.map((e) => e.toString()).toSet();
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
      // Transaction: re-reads the live balance and ownership server-side so a
      // second device or a double tap cannot spend twice or go negative.
      final bought = await FirebaseFirestore.instance.runTransaction<bool>((
        tx,
      ) async {
        final snap = await tx.get(ref);
        final d = snap.data() ?? <String, dynamic>{};
        final c = d['coins'] is num ? (d['coins'] as num).toInt() : 0;
        final shop = d['shop'] is Map
            ? Map<String, dynamic>.from(d['shop'] as Map)
            : <String, dynamic>{};
        final own = shop['owned'] is List
            ? List<dynamic>.from(shop['owned'] as List)
            : <dynamic>[];
        if (own.contains(item.id) || c < item.price) return false;
        tx.set(ref, <String, dynamic>{
          'coins': c - item.price,
          'shop': <String, dynamic>{
            'owned': <String>[...own.map((e) => e.toString()), item.id],
            if (item.kind == 'frame') 'frame': item.id,
          },
        }, SetOptions(merge: true));
        return true;
      });
      if (!bought) return;
      if (!mounted) return;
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
              AppLocalizations.tr3('متجر الكوينز', 'متجر الكوينز', 'Coin shop'),
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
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
              final owned = _ownedFrom(data);
              final equipped = _equippedFrame(data);
              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 6, 14, 28),
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(KivooSpacing.lg),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: <Color>[
                          KivooTheme.violet.withValues(alpha: 0.35),
                          KivooTheme.cyan.withValues(alpha: 0.25),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(KivooTheme.rLg),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.monetization_on_rounded,
                          color: KivooTheme.amber,
                          size: 30,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '$coins',
                          style: const TextStyle(
                            color: KivooTheme.inkOnDark,
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const Spacer(),
                        Flexible(
                          child: Text(
                            AppLocalizations.tr3(
                              'الكوينز بتتكسب من اللعب بس - مفيش دفع فلوس',
                              'الكوينز تنكسب من اللعب بس - ما في دفع فلوس',
                              'Coins come from playing only - no real money',
                            ),
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              color: KivooTheme.inkOnDark70,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    AppLocalizations.tr3('الإطارات', 'الإطارات', 'Frames'),
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _grid(
                    kShopItems.where((item) => item.kind == 'frame').toList(),
                    owned,
                    equipped,
                    coins,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    AppLocalizations.tr3(
                      'ألوان الرسايل',
                      'ألوان الرسائل',
                      'Chat colours',
                    ),
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _grid(
                    kShopItems
                        .where((item) => item.kind == 'chat_color')
                        .toList(),
                    owned,
                    equipped,
                    coins,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    AppLocalizations.tr3('إيموشنز', 'إيموشنز', 'Emotes'),
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _grid(
                    kShopItems.where((item) => item.kind == 'emote').toList(),
                    owned,
                    equipped,
                    coins,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _grid(
    List<ShopItem> items,
    Set<String> owned,
    String equipped,
    int coins,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth > 360 ? 2 : 1;
        final cardWidth =
            (constraints.maxWidth - KivooSpacing.md * (columns - 1)) / columns;
        return Wrap(
          spacing: KivooSpacing.md,
          runSpacing: KivooSpacing.md,
          children: items.map((item) {
            final isOwned = owned.contains(item.id);
            final isEquipped = item.kind == 'frame' && equipped == item.id;
            return Container(
              width: cardWidth,
              padding: const EdgeInsets.all(KivooSpacing.md),
              decoration: BoxDecoration(
                color: widget.isDarkMode
                    ? KivooTheme.inkOnDark.withValues(alpha: 0.06)
                    : KivooTheme.inkOnDark,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: isEquipped
                      ? KivooTheme.cyan.withValues(alpha: 0.7)
                      : KivooTheme.inkOnDark.withValues(alpha: 0.06),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: item.color.withValues(alpha: 0.22),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(item.icon, color: item.color, size: 22),
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  Text(
                    widget.isArabic ? item.ar : item.en,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _textColor,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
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
                      const SizedBox(width: KivooSpacing.xs),
                      Text(
                        '${item.price}',
                        style: TextStyle(color: _mutedColor, fontSize: 12),
                      ),
                    ],
                  ),
                  const SizedBox(height: KivooSpacing.sm),
                  SizedBox(
                    width: double.infinity,
                    child: isEquipped
                        ? OutlinedButton(
                            onPressed: null,
                            child: Text(
                              AppLocalizations.tr3(
                                'مفعّل',
                                'مفعّل',
                                'Equipped',
                              ),
                              style: const TextStyle(fontSize: 12),
                            ),
                          )
                        : FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: isOwned
                                  ? KivooTheme.violet
                                  : KivooTheme.accent(widget.isDarkMode),
                              padding: const EdgeInsets.symmetric(vertical: 8),
                            ),
                            onPressed: _busyId.isNotEmpty
                                ? null
                                : () => _buy(item, <String, dynamic>{
                                    'coins': coins,
                                    '__uid':
                                        FirebaseAuth
                                            .instance
                                            .currentUser
                                            ?.uid ??
                                        '',
                                    'shop': <String, dynamic>{
                                      'owned': owned.toList(),
                                      'frame': equipped,
                                    },
                                  }),
                            child: Text(
                              isOwned
                                  ? (AppLocalizations.tr3(
                                      'استخدم',
                                      'استخدم',
                                      'Use',
                                    ))
                                  : (AppLocalizations.tr3(
                                      'اشتري',
                                      'اشتري',
                                      'Buy',
                                    )),
                              style: const TextStyle(
                                color: KivooTheme.inkOnDark,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                  ),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }
}
