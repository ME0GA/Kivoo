import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_cues.dart';
import 'pool_social.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

/// The cue collection screen: tabs (Collections / Standard / Victory /
/// Surprise / Country / Owned), cue cards with Force / Aim / Spin /
/// Time stat bars, name, owned/equipped state, equip + buy actions.
///
/// All cues are original Kivoo designs, drawn in code.
class PoolCuesScreen extends StatefulWidget {
  const PoolCuesScreen({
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
  State<PoolCuesScreen> createState() => _PoolCuesScreenState();
}

enum _CueTab { all, standard, victory, surprise, country, owned }

class _PoolCuesScreenState extends State<PoolCuesScreen> {
  final _wallet = PoolWalletService();
  final _ownership = PoolCueOwnership();
  final _social = PoolSocialService();
  _CueTab _tab = _CueTab.all;
  Set<String> _owned = <String>{'maple'};
  String _equipped = 'maple';
  int _coins = 0;
  int _cash = 0;
  bool _loading = true;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _cueName(PoolCue cue) =>
      widget.currentLanguage == 'English' ? cue.name : cue.nameAr;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final owned = await _ownership.ownedIds();
    final equipped = await _ownership.equippedId();
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
    if (!mounted) return;
    setState(() {
      _owned = owned;
      _equipped = equipped;
      _coins = coins;
      _cash = cash;
      _loading = false;
    });
  }

  List<PoolCue> get _visible {
    switch (_tab) {
      case _CueTab.all:
        return kPoolCues;
      case _CueTab.owned:
        return kPoolCues.where((c) => _owned.contains(c.id)).toList();
      case _CueTab.standard:
        return PoolCueOwnership.byCategory(PoolCueCategory.standard);
      case _CueTab.victory:
        return PoolCueOwnership.byCategory(PoolCueCategory.victory);
      case _CueTab.surprise:
        return PoolCueOwnership.byCategory(PoolCueCategory.surprise);
      case _CueTab.country:
        return PoolCueOwnership.byCategory(PoolCueCategory.country);
    }
  }

  Future<void> _onCueTap(PoolCue cue) async {
    SoundManager.playClick();
    if (_owned.contains(cue.id)) {
      if (cue.id == _equipped) return;
      await _ownership.equip(cue.id);
      if (!mounted) return;
      AppBanner.show(
        context,
        _tr(
          'جهّزت عصاية ${_cueName(cue)} 🎱',
          'جهّزت عصا ${_cueName(cue)} 🎱',
          'Equipped ${_cueName(cue)} 🎱',
        ),
        type: AppBannerType.success,
      );
      await _load();
      return;
    }
    // Buy it.
    if (cue.priceCash > 0) {
      if (_cash < cue.priceCash) {
        AppBanner.show(
          context,
          _tr(
            'معاكش كاش كفاية',
            'ليس لديك كاش كافٍ',
            'Not enough cash',
          ),
          type: AppBannerType.error,
        );
        return;
      }
      if (!await _wallet.spendCash(cue.priceCash)) return;
    } else if (cue.priceCoins > 0) {
      if (_coins < cue.priceCoins) {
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
      if (!await _wallet.spendCoins(cue.priceCoins)) return;
    } else {
      // Earned-only cue (pass / boxes / milestones) — cannot be bought.
      AppBanner.show(
        context,
        _tr(
          'العصاية دي بتتكسب من الـ Pool Pass أو الصناديق، مش للبيع',
          'هذه العصا تُكتسب من Pool Pass أو الصناديق، وليست للبيع',
          'This cue is earned from the Pool Pass or boxes — not for sale',
        ),
        type: AppBannerType.info,
      );
      return;
    }
    await _ownership.grant(cue.id);
    await _ownership.equip(cue.id);
    // A newly completed cue category earns a ring — celebrate it once.
    final freshRings = await _newlyCompletedRings();
    if (!mounted) return;
    var message = _tr(
      'اشتريت وجهّزت ${_cueName(cue)} 🎉',
      'اشتريت وجهّزت ${_cueName(cue)} 🎉',
      'Bought and equipped ${_cueName(cue)} 🎉',
    );
    if (freshRings.isNotEmpty) {
      final label = widget.currentLanguage == 'English'
          ? freshRings.first.labelEn
          : freshRings.first.labelAr;
      message +=
          ' • ${_tr('Collection missions unlocked! 🎉', 'Collection missions unlocked! 🎉', 'Collection missions unlocked! 🎉')} ($label)';
    }
    AppBanner.show(
      context,
      message,
      type: AppBannerType.success,
    );
    await _load();
  }

  /// Rings completed by the latest grant (fires once per set — the
  /// helper persists the celebrated ids).
  Future<List<PoolCollectionRing>> _newlyCompletedRings() async {
    return PoolCollectionCompletion.newlyCompletedRings(
      ownedCues: await _ownership.ownedIds(),
      ownedAvatars: await _social.ownedAvatars(),
      ownedFrames: await _social.ownedFrames(),
      ownedChats: await _social.ownedChats(),
      ownedStickers: await _social.ownedStickers(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);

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
          _tr('العصيان', 'العصي', 'Cues'),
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
            : Column(
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [
                        for (final tab in _CueTab.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: _TabChip(
                              dark: dark,
                              label: _tabLabel(tab),
                              selected: _tab == tab,
                              onTap: () {
                                SoundManager.playClick();
                                setState(() => _tab = tab);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: _visible.isEmpty
                        ? Center(
                            child: Text(
                              _tr(
                                'لسه معندكش عصيان هنا',
                                'لا توجد عصي هنا بعد',
                                'No cues here yet',
                              ),
                              style: TextStyle(color: muted),
                            ),
                          )
                        : GridView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.78,
                            ),
                            itemCount: _visible.length,
                            itemBuilder: (context, index) {
                              final cue = _visible[index];
                              final owned = _owned.contains(cue.id);
                              final equipped = _equipped == cue.id;
                              return _CueCard(
                                dark: dark,
                                cue: cue,
                                name: _cueName(cue),
                                owned: owned,
                                equipped: equipped,
                                onTap: () => _onCueTap(cue),
                                buyLabel: cue.priceCash > 0
                                    ? '${cue.priceCash} 💎'
                                    : cue.priceCoins > 0
                                        ? '${cue.priceCoins} 🪙'
                                        : _tr('بتتكسب', 'تُكتسب', 'Earned'),
                                equipLabel: _tr('جهّز', 'جهّز', 'Equip'),
                                equippedLabel:
                                    _tr('مجهّزة', 'مجهّزة', 'Equipped'),
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  String _tabLabel(_CueTab tab) {
    switch (tab) {
      case _CueTab.all:
        return _tr('الكل', 'الكل', 'Collections');
      case _CueTab.standard:
        return _tr('عادي', 'عادي', 'Standard');
      case _CueTab.victory:
        return _tr('النصر', 'النصر', 'Victory');
      case _CueTab.surprise:
        return _tr('مفاجأة', 'مفاجأة', 'Surprise');
      case _CueTab.country:
        return _tr('بلاد', 'بلاد', 'Country');
      case _CueTab.owned:
        return _tr('بتاعتي', 'ملكي', 'Owned');
    }
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.dark,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final bool dark;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(dark);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.2)
                : (dark
                    ? Colors.white.withValues(alpha: 0.05)
                    : Colors.black.withValues(alpha: 0.04)),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? accent
                  : (dark
                      ? Colors.white.withValues(alpha: 0.12)
                      : Colors.black.withValues(alpha: 0.08)),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? accent : KivooTheme.ink(dark),
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

class _CueCard extends StatelessWidget {
  const _CueCard({
    required this.dark,
    required this.cue,
    required this.name,
    required this.owned,
    required this.equipped,
    required this.onTap,
    required this.buyLabel,
    required this.equipLabel,
    required this.equippedLabel,
  });

  final bool dark;
  final PoolCue cue;
  final String name;
  final bool owned;
  final bool equipped;
  final VoidCallback onTap;
  final String buyLabel;
  final String equipLabel;
  final String equippedLabel;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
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
              color: equipped
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: equipped ? 2.5 : 1,
            ),
            boxShadow: equipped
                ? KivooTheme.glow(KivooTheme.goldCoin, alpha: 0.3, blur: 14)
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 30,
                child: Center(
                  child: PoolMiniCue(
                    shaftTop: cue.shaftTop,
                    shaftBottom: cue.shaftBottom,
                    butt: cue.butt,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: equipped ? cue.accent : ink,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              PoolStatBar(dark: dark, label: 'Force', value: cue.force),
              const SizedBox(height: 3),
              PoolStatBar(dark: dark, label: 'Aim', value: cue.aim),
              const SizedBox(height: 3),
              PoolStatBar(dark: dark, label: 'Spin', value: cue.spin),
              const SizedBox(height: 3),
              PoolStatBar(dark: dark, label: 'Time', value: cue.time),
              const Spacer(),
              SizedBox(
                height: 30,
                child: Container(
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: equipped
                        ? KivooTheme.goldCoin
                        : (owned
                            ? KivooTheme.accent(dark).withValues(alpha: 0.2)
                            : Colors.white.withValues(alpha: 0.08)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    equipped
                        ? equippedLabel
                        : owned
                            ? equipLabel
                            : buyLabel,
                    style: TextStyle(
                      color: equipped
                          ? const Color(0xFF201600)
                          : ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w900,
                    ),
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
