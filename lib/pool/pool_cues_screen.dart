import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_collections.dart';
import 'pool_cue_art.dart';
import 'pool_cues.dart';
import 'pool_hub_toasts.dart';
import 'pool_landscape.dart';
import 'pool_social.dart';
import 'pool_wallet_cubit.dart';

/// The cue collection screen (gap-close round, audit items 20–22):
/// collection cards (not a flat grid) with progress, per-collection
/// missions and Collection Power; cue levels + upgrades with pieces;
/// charges + recharge + Auto-Recharge; search, collection/category
/// filters, sort, and a scroll-to-top button.
///
/// All cues are original Kivoo designs, drawn in code.
class PoolCuesScreen extends StatefulWidget {
  const PoolCuesScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.debugSeeded = false,
    this.debugTab,
    this.debugOwned,
    this.debugLoading = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final String? debugTab;
  final Set<String>? debugOwned;
  final bool debugLoading;

  @override
  State<PoolCuesScreen> createState() => _PoolCuesScreenState();
}

enum _CueTab { collections, standard, victory, surprise, country, owned }

class _PoolCuesScreenState extends State<PoolCuesScreen> {
  final _ownership = PoolCueOwnership();
  final _social = PoolSocialService();
  final _scroll = ScrollController();
  final _search = TextEditingController();
  _CueTab _tab = _CueTab.collections;
  PoolCueSort _sort = PoolCueSort.byStats;
  String _query = '';
  String? _expandedCollection;
  Set<String> _owned = <String>{'maple', 'neon_shadow'};
  String _equipped = 'neon_shadow';
  Map<String, int> _levels = <String, int>{};
  Map<String, int> _pieces = <String, int>{};
  Map<String, int> _charges = <String, int>{};
  Map<String, bool> _missionsClaimed = <String, bool>{};
  bool _autoRecharge = false;
  int _collectionPower = 0;
  bool _loading = true;
  String? _selectedId;

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _cueName(PoolCue cue) =>
      widget.currentLanguage == 'English' ? cue.name : cue.nameAr;

  String _collectionName(PoolCueCollectionDef def) =>
      widget.currentLanguage == 'English' ? def.nameEn : def.nameAr;

  @override
  void initState() {
    super.initState();
    if (widget.debugSeeded) {
      _loading = widget.debugLoading;
      if (widget.debugOwned != null) _owned = widget.debugOwned!;
      _tab = switch (widget.debugTab) {
        'standard' => _CueTab.standard,
        'owned' => _CueTab.owned,
        'country' => _CueTab.country,
        _ => _CueTab.collections,
      };
      _collectionPower = 583;
    } else {
      _load();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final owned = await _ownership.ownedIds();
    final equipped = await _ownership.equippedId();
    await context.read<WalletCubit>().load();
    final ids = kPoolCues.map((c) => c.id);
    final levels = await PoolCueCollection.levelsOf(ids);
    final pieces = await PoolCueCollection.piecesOfMany(ids);
    final charges = <String, int>{};
    for (final id in ids) {
      charges[id] = await PoolCueCharges.chargesOf(id);
    }
    final missionsClaimed = <String, bool>{};
    for (final def in kPoolCueCollections) {
      missionsClaimed[def.id] =
          await PoolCueCollection.missionClaimed(def.id);
    }
    final autoRecharge = await PoolCueCharges.autoRechargeEnabled();
    final power = PoolCueCollection.globalCuePower(
      owned,
      levels: levels,
    );
    if (!mounted) return;
    setState(() {
      _owned = owned;
      _equipped = equipped;
      _levels = levels;
      _pieces = pieces;
      _charges = charges;
      _missionsClaimed = missionsClaimed;
      _autoRecharge = autoRecharge;
      _collectionPower = power;
      _loading = false;
    });
  }

  /// Missions complete right now (by collection id).
  Set<String> _completeMissions() => <String>{
        for (final def in kPoolCueCollections)
          if (PoolCueCollection.missionComplete(def, _owned)) def.id,
      };

  /// Fires the "Collection missions unlocked!" toast once for every
  /// mission that completed since [before] (the set of complete ids
  /// before the latest grant). The toast itself lives in
  /// [PoolHubToasts] (hub chrome worker).
  Future<void> _toastNewlyCompletedMissions(Set<String> before) async {
    final now = _completeMissions();
    final fresh = now.difference(before);
    if (fresh.isEmpty || !mounted) return;
    PoolHubToasts.showCollectionMissionsUnlocked(context);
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

  int _levelOf(PoolCue cue) => _levels[cue.id] ?? 1;

  int _effectiveStat(PoolCue cue, int Function(PoolCue) pick) =>
      PoolCueCollection.effectiveStat(pick(cue), _levelOf(cue));

  List<PoolCue> get _flatVisible {
    List<PoolCue> base;
    switch (_tab) {
      case _CueTab.collections:
        base = kPoolCues;
      case _CueTab.owned:
        base = kPoolCues.where((c) => _owned.contains(c.id)).toList();
      case _CueTab.standard:
        base = PoolCueOwnership.byCategory(PoolCueCategory.standard);
      case _CueTab.victory:
        base = PoolCueOwnership.byCategory(PoolCueCategory.victory);
      case _CueTab.surprise:
        base = PoolCueOwnership.byCategory(PoolCueCategory.surprise);
      case _CueTab.country:
        base = PoolCueOwnership.byCategory(PoolCueCategory.country);
    }
    final searched = PoolCueCollection.search(base, _query);
    return PoolCueCollection.sort(
      searched,
      _sort,
      owned: _owned,
      levels: _levels,
      pieces: _pieces,
    );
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
    final missionsBefore = _completeMissions();
    if (cue.priceCash > 0) {
      if (context.read<WalletCubit>().state.cash < cue.priceCash) {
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
      if (!await context.read<WalletCubit>().spendCash(cue.priceCash)) return;
    } else if (cue.priceCoins > 0) {
      if (context.read<WalletCubit>().state.coins < cue.priceCoins) {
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
      if (!await context.read<WalletCubit>().spendCoins(cue.priceCoins)) return;
    } else {
      // Earned-only cue (pass / boxes / milestones) — cannot be bought.
      AppBanner.show(
        context,
        _tr(
          'العصاية دي بتتكسب من الـ KIVOO PASS أو الصناديق، مش للبيع',
          'هذه العصا تُكتسب من KIVOO PASS أو الصناديق، وليست للبيع',
          'This cue is earned from the KIVOO PASS or boxes — not for sale',
        ),
        type: AppBannerType.info,
      );
      return;
    }
    await _ownership.grant(cue.id);
    await _ownership.equip(cue.id);
    await _load();
    // A newly completed cue category earns a ring — celebrate it once.
    final freshRings = await _newlyCompletedRings();
    await _toastNewlyCompletedMissions(missionsBefore);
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
      message += ' • Collection missions unlocked! 🎉 ($label)';
    }
    AppBanner.show(
      context,
      message,
      type: AppBannerType.success,
    );
  }

  Future<void> _onUpgrade(PoolCue cue) async {
    SoundManager.playClick();
    final level = _levelOf(cue);
    if (level >= PoolCueCollection.maxLevel) return;
    final needPieces = PoolCueCollection.piecesNeededForLevel(level);
    final needCoins = PoolCueCollection.upgradeCoinCost(level);
    final ok = await PoolCueCollection.upgrade(cue.id);
    if (!mounted) return;
    if (!ok) {
      AppBanner.show(
        context,
        _tr(
          'محتاج $needPieces 🧩 + $needCoins 🪙 عشان تطوّر ${_cueName(cue)} للمستوى ${level + 1}',
          'تحتاج $needPieces 🧩 + $needCoins 🪙 لتطوير ${_cueName(cue)} إلى المستوى ${level + 1}',
          'Need $needPieces 🧩 + $needCoins 🪙 to upgrade ${_cueName(cue)} to level ${level + 1}',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    AppBanner.show(
      context,
      _tr(
        'طوّرت ${_cueName(cue)} للمستوى ${level + 1}! القوة والتصويب والدوران زادوا 🎱',
        'طوّرت ${_cueName(cue)} إلى المستوى ${level + 1}! زادت القوة والتصويب والدوران 🎱',
        'Upgraded ${_cueName(cue)} to level ${level + 1}! Force, Aim and Spin increased 🎱',
      ),
      type: AppBannerType.success,
    );
    await _load();
  }

  Future<void> _onRefill(PoolCue cue) async {
    SoundManager.playClick();
    final ok = await PoolCueCharges.refillWithCoins(cue.id);
    if (!mounted) return;
    AppBanner.show(
      context,
      ok
          ? _tr(
              'شحنت عصاية ${_cueName(cue)} ⚡',
              'شحنت عصا ${_cueName(cue)} ⚡',
              'Recharged ${_cueName(cue)} ⚡',
            )
          : _tr(
              'معاكش كوينز كفاية للشحن',
              'ليس لديك عملات كافية للشحن',
              'Not enough coins to recharge',
            ),
      type: ok ? AppBannerType.success : AppBannerType.error,
    );
    await _load();
  }

  Future<void> _onClaimMission(PoolCueCollectionDef def) async {
    SoundManager.playClick();
    final paid = await PoolCueCollection.claimMissionReward(def.id, _owned);
    if (!mounted) return;
    if (paid <= 0) return;
    PoolHubToasts.showCollectionMissionsUnlocked(context);
    AppBanner.show(
      context,
      _tr(
        'مهمة ${_collectionName(def)} كاملة! +$paid 🪙 🎉',
        'اكتملت مهمة ${_collectionName(def)}! +$paid 🪙 🎉',
        '${_collectionName(def)} mission complete! +$paid 🪙 🎉',
      ),
      type: AppBannerType.success,
    );
    await _load();
  }

  Future<void> _onAutoRechargeChanged(bool value) async {
    SoundManager.playClick();
    await PoolCueCharges.setAutoRecharge(value);
    if (!mounted) return;
    setState(() => _autoRecharge = value);
  }

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  PoolCue get _selected => poolCueById(_selectedId ?? _equipped);

  Color _rarityColor(PoolCueRarity r) => switch (r) {
        PoolCueRarity.legendary => _gold,
        PoolCueRarity.epic => _violet,
        PoolCueRarity.rare => const Color(0xFF7DD3FC),
      };

  String _rarityLabel(PoolCueRarity r) =>
      widget.currentLanguage == 'English'
          ? r.label.toUpperCase()
          : switch (r) {
              PoolCueRarity.legendary => 'أسطورية',
              PoolCueRarity.epic => 'ملحمية',
              PoolCueRarity.rare => 'نادرة',
            };

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final walletState = context.watch<WalletCubit>().state;
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 30),
                  child: Column(
                    children: <Widget>[
                      _topBar(walletState.coins, walletState.cash),
                      const SizedBox(height: 18),
                      _controlsRow(),
                      const SizedBox(height: 18),
                      Expanded(
                        child: _loading
                            ? _skeleton()
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  SizedBox(
                                    width: 440,
                                    child: _detailsPanel(),
                                  ),
                                  const SizedBox(width: 24),
                                  Expanded(child: _mainArea()),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _topBar(int coins, int cash) {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).pop(),
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'CUES ARMORY',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 30,
                fontWeight: FontWeight.w800,
                letterSpacing: 4,
                height: 1,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _tr('مجموعة العصيان', 'مجموعة العصي', 'Kivoo Pool'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _gold.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.bolt_rounded, color: _gold, size: 20),
              const SizedBox(width: 7),
              Text(
                _tr('قوة المجموعة', 'قوة المجموعة', 'Collection Power'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.75),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '$_collectionPower',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 14),
        _currencyPill('assets/hub/pill_coins.png', coins),
        const SizedBox(width: 12),
        _currencyPill('assets/hub/pill_cash.png', cash),
      ],
    );
  }

  Widget _currencyPill(String emblem, int value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF140D22).withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Image.asset(emblem, width: 24, height: 24),
          const SizedBox(width: 8),
          Text(
            '$value',
            style: const TextStyle(
              color: _softWhite,
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _controlsRow() {
    return Row(
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final tab in _CueTab.values) _tabButton(tab),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: TextField(
            controller: _search,
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(color: _softWhite, fontSize: 16),
            decoration: InputDecoration(
              hintText: _tr('دوّر على عصاية…', 'ابحث عن عصا…', 'Search cues…'),
              hintStyle: TextStyle(color: _softWhite.withValues(alpha: 0.4)),
              prefixIcon: Icon(
                Icons.search_rounded,
                color: _softWhite.withValues(alpha: 0.6),
                size: 22,
              ),
              suffixIcon: _query.isEmpty
                  ? null
                  : IconButton(
                      icon: Icon(
                        Icons.clear_rounded,
                        color: _softWhite.withValues(alpha: 0.6),
                        size: 20,
                      ),
                      onPressed: () {
                        _search.clear();
                        setState(() => _query = '');
                      },
                    ),
              filled: true,
              fillColor: const Color(0xFF140D22).withValues(alpha: 0.55),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withValues(alpha: 0.14)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    BorderSide(color: Colors.white.withValues(alpha: 0.14)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: _violet),
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final sort in PoolCueSort.values) _sortButton(sort),
            ],
          ),
        ),
      ],
    );
  }

  /// The selected chip: frosted glass over the hub background with a
  /// fine gold edge — no solid violet fill.
  Widget _selectedGlass({
    required bool selected,
    required EdgeInsets padding,
    required Widget child,
  }) {
    if (!selected) return Padding(padding: padding, child: child);
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: _gold.withValues(alpha: 0.85)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _tabButton(_CueTab tab) {
    final selected = _tab == tab;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          SoundManager.playClick();
          setState(() => _tab = tab);
          if (_scroll.hasClients) _scroll.jumpTo(0);
        },
        child: _selectedGlass(
          selected: selected,
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
          child: Text(
            _tabLabel(tab),
            style: TextStyle(
              color: selected ? _gold : _softWhite.withValues(alpha: 0.65),
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  Widget _sortButton(PoolCueSort sort) {
    final selected = _sort == sort;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          SoundManager.playClick();
          setState(() => _sort = sort);
        },
        child: _selectedGlass(
          selected: selected,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Text(
            _sortLabel(sort),
            style: TextStyle(
              color: selected ? _gold : _softWhite.withValues(alpha: 0.65),
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    );
  }

  // ---- details panel ----

  Widget _detailsPanel() {
    final cue = _selected;
    final owned = _owned.contains(cue.id);
    final equipped = _equipped == cue.id;
    final level = _levelOf(cue);
    final maxed = level >= PoolCueCollection.maxLevel;
    final pieces = _pieces[cue.id] ?? 0;
    final needPieces = PoolCueCollection.piecesNeededForLevel(level);
    final charges = _charges[cue.id] ?? PoolCueCharges.maxCharges;
    final rarityColor = _rarityColor(cue.rarity);
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                decoration: BoxDecoration(
                  color: rarityColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: rarityColor.withValues(alpha: 0.7)),
                ),
                child: Text(
                  _rarityLabel(cue.rarity),
                  style: TextStyle(
                    color: rarityColor,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const Spacer(),
              if (owned)
                Text(
                  '${_tr('مستوى', 'مستوى', 'Lv')} $level'
                  '${maxed ? ' MAX' : ''}',
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 190,
            child: PoolCueSprite(cue: cue, scale: 1.9, angle: -0.16),
          ),
          Text(
            _cueName(cue),
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: _softWhite,
              fontSize: 30,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          _statBar(_tr('القوة', 'القوة', 'Force'),
              _effectiveStat(cue, (c) => c.force)),
          _statBar(
              _tr('التصويب', 'التصويب', 'Aim'), _effectiveStat(cue, (c) => c.aim)),
          _statBar(_tr('الدوران', 'الدوران', 'Spin'),
              _effectiveStat(cue, (c) => c.spin)),
          _statBar(_tr('الوقت', 'الوقت', 'Time'), cue.time),
          const SizedBox(height: 6),
          if (owned) ...<Widget>[
            Row(
              children: <Widget>[
                Icon(
                  Icons.bolt_rounded,
                  size: 18,
                  color: charges > 0 ? _gold : Colors.white38,
                ),
                const SizedBox(width: 6),
                Text(
                  '${_tr('الشحن', 'الشحن', 'Charges')} '
                  '$charges/${PoolCueCharges.maxCharges}',
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.8),
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (!maxed)
                  Text(
                    '🧩 $pieces/$needPieces',
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.8),
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          const Spacer(),
          if (owned && (!maxed || charges < PoolCueCharges.maxCharges))
            Row(
              children: <Widget>[
                if (!maxed)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _onUpgrade(cue),
                      icon: const Icon(Icons.upgrade_rounded, size: 19),
                      label: Text(
                        _tr('طوّر', 'طوّر', 'Upgrade'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _softWhite,
                        side:
                            BorderSide(color: _violet.withValues(alpha: 0.65)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                if (!maxed && charges < PoolCueCharges.maxCharges)
                  const SizedBox(width: 12),
                if (charges < PoolCueCharges.maxCharges)
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _onRefill(cue),
                      icon: const Icon(Icons.bolt_rounded, size: 19),
                      label: Text(
                        _tr('اشحن', 'اشحن', 'Recharge'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: _softWhite,
                        side:
                            BorderSide(color: _violet.withValues(alpha: 0.65)),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          if (owned && (!maxed || charges < PoolCueCharges.maxCharges))
            const SizedBox(height: 12),
          _actionButton(cue, owned: owned, equipped: equipped),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                _tr('تعبئة تلقائية', 'تعبئة تلقائية', 'Auto-Recharge'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.65),
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Switch(
                value: _autoRecharge,
                onChanged: _onAutoRechargeChanged,
                activeColor: _gold,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionButton(PoolCue cue,
      {required bool owned, required bool equipped}) {
    if (equipped) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: _gold.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: _gold.withValues(alpha: 0.75)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.check_rounded, color: _gold, size: 21),
            const SizedBox(width: 8),
            Text(
              _tr('مجهّزة', 'مجهّزة', 'EQUIPPED'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _gold,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      );
    }
    if (owned) {
      return FilledButton(
        onPressed: () => _onCueTap(cue),
        style: FilledButton.styleFrom(
          backgroundColor: _violet,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: _gold.withValues(alpha: 0.7)),
          ),
        ),
        child: Text(
          _tr('جهّز', 'جهّز', 'EQUIP'),
          style: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        ),
      );
    }
    final purchasable = cue.priceCoins > 0 || cue.priceCash > 0;
    if (!purchasable) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(
              Icons.lock_rounded,
              color: _softWhite.withValues(alpha: 0.55),
              size: 20,
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                _tr(
                  'بتتكسب من KIVOO PASS أو الصناديق',
                  'تُكتسب من KIVOO PASS أو الصناديق',
                  'Earned from KIVOO PASS or boxes',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _softWhite.withValues(alpha: 0.65),
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
    }
    final cash = cue.priceCash > 0;
    return FilledButton(
      onPressed: () => _onCueTap(cue),
      style: FilledButton.styleFrom(
        backgroundColor: _gold,
        foregroundColor: const Color(0xFF201600),
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            _tr('اشتري', 'اشترِ', 'BUY'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 10),
          Image.asset(
            cash ? 'assets/hub/pill_cash.png' : 'assets/hub/pill_coins.png',
            width: 22,
            height: 22,
          ),
          const SizedBox(width: 6),
          Text(
            '${cash ? cue.priceCash : cue.priceCoins}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }

  Widget _statBar(String label, int value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 74,
            child: Text(
              label,
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.75),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 10,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(5),
              ),
              child: FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: (value / 100).clamp(0.0, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: <Color>[Color(0xFFB8860B), _gold],
                    ),
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 38,
            child: Text(
              '$value',
              textAlign: TextAlign.end,
              style: const TextStyle(
                color: _gold,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- main area ----

  Widget _mainArea() {
    if (_tab == _CueTab.collections && _query.isEmpty) {
      return _collectionsArea();
    }
    final visible = _flatVisible;
    if (visible.isEmpty) {
      return _emptyState(owned: _tab == _CueTab.owned);
    }
    return GridView.builder(
      controller: _scroll,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 1.02,
      ),
      itemCount: visible.length,
      itemBuilder: (context, i) => _cueCard(visible[i]),
    );
  }

  Widget _cueCard(PoolCue cue) {
    final owned = _owned.contains(cue.id);
    final equipped = _equipped == cue.id;
    final selected = _selected.id == cue.id;
    final rarityColor = _rarityColor(cue.rarity);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          SoundManager.playClick();
          setState(() => _selectedId = cue.id);
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 13, 16, 13),
              decoration: BoxDecoration(
                color: const Color(0xFF140D22)
                    .withValues(alpha: equipped ? 0.55 : 0.42),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: equipped
                      ? _gold
                      : selected
                          ? _violet
                          : Colors.white.withValues(alpha: 0.14),
                  width: equipped || selected ? 2 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 3),
                        decoration: BoxDecoration(
                          color: rarityColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: rarityColor.withValues(alpha: 0.65),
                          ),
                        ),
                        child: Text(
                          _rarityLabel(cue.rarity),
                          style: TextStyle(
                            color: rarityColor,
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      const Spacer(),
                      if (equipped)
                        const Icon(Icons.check_circle_rounded,
                            color: _gold, size: 21)
                      else if (!owned)
                        Icon(Icons.lock_rounded,
                            color: _softWhite.withValues(alpha: 0.45),
                            size: 19),
                    ],
                  ),
                  Expanded(
                    child: PoolCueSprite(
                      cue: cue,
                      scale: 1.15,
                      angle: -0.14,
                      opacity: owned ? 1 : 0.6,
                    ),
                  ),
                  Text(
                    _cueName(cue),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: owned
                          ? _softWhite
                          : _softWhite.withValues(alpha: 0.65),
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Row(
                    children: <Widget>[
                      _miniStat(_tr('قوة', 'قوة', 'F'),
                          _effectiveStat(cue, (c) => c.force)),
                      _miniStat(_tr('تصويب', 'تصويب', 'A'),
                          _effectiveStat(cue, (c) => c.aim)),
                      _miniStat(_tr('دوران', 'دوران', 'S'),
                          _effectiveStat(cue, (c) => c.spin)),
                      _miniStat(_tr('وقت', 'وقت', 'T'), cue.time),
                    ],
                  ),
                  const SizedBox(height: 9),
                  _cardStatus(cue, owned: owned, equipped: equipped),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _miniStat(String label, int value) {
    return Expanded(
      child: Column(
        children: <Widget>[
          Text(
            '$value',
            style: const TextStyle(
              color: _softWhite,
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.5),
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _cardStatus(PoolCue cue,
      {required bool owned, required bool equipped}) {
    if (equipped) {
      return Text(
        _tr('مجهّزة', 'مجهّزة', 'EQUIPPED'),
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: _gold,
          fontSize: 14.5,
          fontWeight: FontWeight.w900,
        ),
      );
    }
    if (owned) {
      return Text(
        '${_tr('مملوكة', 'مملوكة', 'Owned')} · '
        '${_tr('مستوى', 'مستوى', 'Lv')} ${_levelOf(cue)}',
        textAlign: TextAlign.center,
        style: TextStyle(
          color: _softWhite.withValues(alpha: 0.75),
          fontSize: 14.5,
          fontWeight: FontWeight.w800,
        ),
      );
    }
    if (cue.priceCoins > 0 || cue.priceCash > 0) {
      final cash = cue.priceCash > 0;
      return Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Image.asset(
            cash ? 'assets/hub/pill_cash.png' : 'assets/hub/pill_coins.png',
            width: 19,
            height: 19,
          ),
          const SizedBox(width: 6),
          Text(
            '${cash ? cue.priceCash : cue.priceCoins}',
            style: const TextStyle(
              color: _gold,
              fontSize: 15.5,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      );
    }
    return Text(
      _tr('بتتكسب', 'تُكتسب', 'Earned'),
      textAlign: TextAlign.center,
      style: TextStyle(
        color: _softWhite.withValues(alpha: 0.55),
        fontSize: 14.5,
        fontWeight: FontWeight.w800,
      ),
    );
  }

  // ---- collections ----

  Widget _collectionsArea() {
    final total = kPoolCues.length;
    final legendary =
        kPoolCues.where((c) => c.rarity == PoolCueRarity.legendary).length;
    final ownedCount = _owned.length;
    return Column(
      children: <Widget>[
        _panel(
          padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
          child: Row(
            children: <Widget>[
              _overviewStat('${kPoolCueCollections.length}',
                  _tr('مجموعات', 'مجموعات', 'Collections')),
              _overviewStat('$total', _tr('عصاية', 'عصا', 'Cues')),
              _overviewStat(
                  '$legendary', _tr('أسطورية', 'أسطورية', 'Legendary')),
              _overviewStat('$ownedCount/$total',
                  _tr('معاك', 'معك', 'Owned')),
              const SizedBox(width: 26),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _tr('إكمال المجموعة', 'إكمال المجموعة', 'Completion'),
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.7),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 7),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : ownedCount / total,
                        minHeight: 10,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(_gold),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Expanded(
          child: ListView.separated(
            controller: _scroll,
            itemCount: kPoolCueCollections.length,
            separatorBuilder: (_, __) => const SizedBox(height: 14),
            itemBuilder: (context, i) =>
                _collectionCard(kPoolCueCollections[i]),
          ),
        ),
      ],
    );
  }

  Widget _overviewStat(String value, String label) {
    return Padding(
      padding: const EdgeInsets.only(left: 34),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              color: _gold,
              fontSize: 24,
              fontWeight: FontWeight.w900,
              height: 1,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _collectionCard(PoolCueCollectionDef def) {
    final ownedCount = PoolCueCollection.ownedCount(def, _owned);
    final total = def.cueIds.length;
    final power = PoolCueCollection.powerOfCollection(
      def,
      _owned,
      levels: _levels,
    );
    final missionDone = PoolCueCollection.missionComplete(def, _owned);
    final missionClaimed = _missionsClaimed[def.id] ?? false;
    final expanded = _expandedCollection == def.id;
    return _panel(
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _collectionName(def),
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _tr(
                        'اجمع ${def.missionTarget} عصيان ← +${def.missionRewardCoins} كوينز',
                        'اجمع ${def.missionTarget} عصي ← +${def.missionRewardCoins} عملة',
                        'Own ${def.missionTarget} cues → +${def.missionRewardCoins} coins',
                      ),
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.6),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '⚡ $power',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(width: 22),
              SizedBox(
                width: 210,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '$ownedCount/$total',
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : ownedCount / total,
                        minHeight: 8,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(_gold),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              if (missionDone && !missionClaimed)
                FilledButton(
                  onPressed: () => _onClaimMission(def),
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  child: Text(
                    _tr('استلم', 'استلم', 'Claim'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                )
              else if (missionClaimed)
                Icon(Icons.check_circle_rounded,
                    color: _gold.withValues(alpha: 0.8), size: 26),
              IconButton(
                onPressed: () {
                  SoundManager.playClick();
                  setState(() {
                    _expandedCollection = expanded ? null : def.id;
                  });
                },
                icon: Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: _softWhite.withValues(alpha: 0.75),
                  size: 28,
                ),
              ),
            ],
          ),
          if (expanded) ...<Widget>[
            const SizedBox(height: 16),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 14,
                crossAxisSpacing: 14,
                childAspectRatio: 1.35,
              ),
              itemCount: def.cueIds.length,
              itemBuilder: (context, i) =>
                  _cueCard(poolCueById(def.cueIds[i])),
            ),
          ],
        ],
      ),
    );
  }

  // ---- empty + loading ----

  Widget _emptyState({required bool owned}) {
    return Center(
      child: SizedBox(
        width: 580,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(44, 38, 44, 38),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Opacity(
                opacity: 0.5,
                child: SizedBox(
                  height: 110,
                  child: PoolCueSprite(
                    cue: poolCueById(_equipped),
                    scale: 1.6,
                    angle: -0.14,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text(
                owned
                    ? _tr('لسه معاكش عصيان', 'لا عصي لديك بعد',
                        'No cues owned yet')
                    : _tr('مفيش عصيان هنا', 'لا عصي هنا', 'No cues here'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 27,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                owned
                    ? _tr(
                        'تصفح المجموعات واختار أول عصاية ليك.',
                        'تصفح المجموعات واختر أول عصا لك.',
                        'Browse the collections and pick your first cue.',
                      )
                    : _tr(
                        'مفيش عصيان مطابقة للبحث أو التصنيف ده.',
                        'لا عصي مطابقة لهذا البحث أو التصنيف.',
                        'No cues match this search or category.',
                      ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.7),
                  fontSize: 16,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => setState(() {
                  _tab = _CueTab.collections;
                  _query = '';
                  _search.clear();
                }),
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: const Color(0xFF201600),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _tr('المجموعات', 'المجموعات', 'COLLECTIONS'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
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

  Widget _skeleton() {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 440,
          child: _panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                const SizedBox(height: 30),
                bar(300, 150),
                const SizedBox(height: 26),
                bar(220, 26),
                const SizedBox(height: 30),
                for (var i = 0; i < 4; i++) ...<Widget>[
                  bar(360, 14),
                  const SizedBox(height: 20),
                ],
                const Spacer(),
                bar(360, 52),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 1.02,
            ),
            itemCount: 6,
            itemBuilder: (context, i) => _panel(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  bar(80, 20),
                  const Spacer(),
                  Center(child: bar(220, 60)),
                  const Spacer(),
                  bar(160, 22),
                  const SizedBox(height: 14),
                  bar(240, 16),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  String _tabLabel(_CueTab tab) {
    switch (tab) {
      case _CueTab.collections:
        return _tr('المجموعات', 'المجموعات', 'Collections');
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

  String _sortLabel(PoolCueSort sort) {
    switch (sort) {
      case PoolCueSort.byStats:
        return _tr('الأقوى', 'الأقوى', 'By Stats');
      case PoolCueSort.upgradableFirst:
        return _tr('قابلة للتطوير', 'قابلة للتطوير', 'Upgradable');
      case PoolCueSort.byName:
        return _tr('بالاسم', 'بالاسم', 'By Name');
    }
  }
}
