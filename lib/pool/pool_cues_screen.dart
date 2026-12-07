import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_collections.dart';
import 'pool_cues.dart';
import 'pool_hub_toasts.dart';
import 'pool_social.dart';
import 'pool_wallet.dart';
import 'pool_widgets.dart';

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
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  @override
  State<PoolCuesScreen> createState() => _PoolCuesScreenState();
}

enum _CueTab { collections, standard, victory, surprise, country, owned }

class _PoolCuesScreenState extends State<PoolCuesScreen> {
  final _wallet = PoolWalletService();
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
  int _coins = 0;
  int _cash = 0;
  int _collectionPower = 0;
  bool _loading = true;
  bool _showTopButton = false;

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
    _scroll.addListener(() {
      final show = _scroll.hasClients && _scroll.offset > 500;
      if (show != _showTopButton) {
        setState(() => _showTopButton = show);
      }
    });
    _load();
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
    final coins = await _wallet.coins();
    final cash = await _wallet.cash();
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
      _coins = coins;
      _cash = cash;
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

  void _scrollToTop() {
    SoundManager.playClick();
    if (_scroll.hasClients) {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    }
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
        // The sheet's header band: 45 du.
        toolbarHeight: MediaQuery.sizeOf(context).height / 320 * 45,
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
      floatingActionButton: _showTopButton
          ? FloatingActionButton.small(
              onPressed: _scrollToTop,
              backgroundColor: KivooTheme.goldCoin,
              foregroundColor: const Color(0xFF201600),
              child: const Icon(Icons.arrow_upward_rounded),
            )
          : null,
      body: Container(
        decoration: KivooTheme.background(dark),
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  // Search box.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: TextField(
                      controller: _search,
                      onChanged: (v) => setState(() => _query = v),
                      style: TextStyle(color: ink, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: _tr(
                          'دوّر على عصاية…',
                          'ابحث عن عصا…',
                          'Search cues…',
                        ),
                        hintStyle: TextStyle(color: muted),
                        prefixIcon: Icon(Icons.search_rounded, color: muted),
                        suffixIcon: _query.isEmpty
                            ? null
                            : IconButton(
                                icon: Icon(Icons.clear_rounded, color: muted),
                                onPressed: () {
                                  _search.clear();
                                  setState(() => _query = '');
                                },
                              ),
                        filled: true,
                        fillColor: dark
                            ? Colors.white.withValues(alpha: 0.06)
                            : Colors.black.withValues(alpha: 0.04),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  // Collection Power + Auto-Recharge strip.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.05)
                            : Colors.black.withValues(alpha: 0.04),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: dark
                              ? Colors.white.withValues(alpha: 0.10)
                              : Colors.black.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Text('⚡', style: TextStyle(fontSize: 16)),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              _tr(
                                'قوة المجموعة: $_collectionPower',
                                'قوة المجموعة: $_collectionPower',
                                'Collection Power: $_collectionPower',
                              ),
                              style: TextStyle(
                                color: ink,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Text(
                            _tr('شحن تلقائي', 'شحن تلقائي', 'Auto-Recharge'),
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                          const SizedBox(width: 4),
                          Switch(
                            value: _autoRecharge,
                            onChanged: _onAutoRechargeChanged,
                            activeColor: KivooTheme.goldCoin,
                          ),
                        ],
                      ),
                    ),
                  ),
                  // Tabs.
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
                                if (_scroll.hasClients) _scroll.jumpTo(0);
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Sort chips (flat views only).
                  if (_tab != _CueTab.collections)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Text(
                            _tr('ترتيب:', 'ترتيب:', 'Sort:'),
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                          const SizedBox(width: 8),
                          for (final sort in PoolCueSort.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _TabChip(
                                dark: dark,
                                label: _sortLabel(sort),
                                selected: _sort == sort,
                                onTap: () {
                                  SoundManager.playClick();
                                  setState(() => _sort = sort);
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (_tab != _CueTab.collections) const SizedBox(height: 8),
                  Expanded(
                    child: _tab == _CueTab.collections && _query.isEmpty
                        ? _collectionsList(dark, muted)
                        : _cuesGrid(dark, muted),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _collectionsList(bool dark, Color muted) {
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: kPoolCueCollections.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, i) {
        final def = kPoolCueCollections[i];
        final ownedCount =
            PoolCueCollection.ownedCount(def, _owned);
        final power = PoolCueCollection.powerOfCollection(
          def,
          _owned,
          levels: _levels,
        );
        final missionDone =
            PoolCueCollection.missionComplete(def, _owned);
        final missionClaimed = _missionsClaimed[def.id] ?? false;
        final expanded = _expandedCollection == def.id;
        return _CollectionCard(
          dark: dark,
          def: def,
          name: _collectionName(def),
          ownedCount: ownedCount,
          power: power,
          missionDone: missionDone,
          missionClaimed: missionClaimed,
          missionLabel: _tr(
            'اجمع ${def.missionTarget} عصيان ← +${def.missionRewardCoins} 🪙',
            'اجمع ${def.missionTarget} عصي ← +${def.missionRewardCoins} 🪙',
            'Own ${def.missionTarget} cues → +${def.missionRewardCoins} 🪙',
          ),
          claimLabel: _tr('استلم', 'استلم', 'Claim'),
          expanded: expanded,
          onToggle: () {
            SoundManager.playClick();
            setState(() {
              _expandedCollection = expanded ? null : def.id;
            });
          },
          onClaimMission: () => _onClaimMission(def),
          cues: def.cueIds.map(poolCueById).toList(),
          cueBuilder: (cue) => _cueCard(dark, cue),
        );
      },
    );
  }

  Widget _cuesGrid(bool dark, Color muted) {
    final visible = _flatVisible;
    if (visible.isEmpty) {
      return Center(
        child: Text(
          _tr(
            'مفيش عصيان مطابقة',
            'لا توجد عصي مطابقة',
            'No matching cues',
          ),
          style: TextStyle(color: muted),
        ),
      );
    }
    // The reference's cues screen is one list of 55 du rows on a 55 du
    // pitch, not a card grid.
    final du = MediaQuery.sizeOf(context).height / 320;
    return ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: visible.length,
      // A hairline between rows, with a little air either side, so a
      // 55 du list does not read as one block.
      separatorBuilder: (_, __) => Container(
        height: du * 1,
        margin: EdgeInsets.symmetric(vertical: du * 2),
        color: Colors.white.withValues(alpha: 0.06),
      ),
      itemBuilder: (context, index) => SizedBox(
        height: du * 55,
        child: _cueCard(dark, visible[index]),
      ),
    );
  }

  Widget _cueCard(bool dark, PoolCue cue) {
    final owned = _owned.contains(cue.id);
    final equipped = _equipped == cue.id;
    final level = _levelOf(cue);
    final pieces = _pieces[cue.id] ?? 0;
    final charges = _charges[cue.id] ?? PoolCueCharges.maxCharges;
    final needPieces = PoolCueCollection.piecesNeededForLevel(level);
    final needCoins = PoolCueCollection.upgradeCoinCost(level);
    final maxed = level >= PoolCueCollection.maxLevel;
    return _CueCard(
      dark: dark,
      cue: cue,
      name: _cueName(cue),
      owned: owned,
      equipped: equipped,
      level: level,
      maxed: maxed,
      force: _effectiveStat(cue, (c) => c.force),
      aim: _effectiveStat(cue, (c) => c.aim),
      spin: _effectiveStat(cue, (c) => c.spin),
      time: cue.time,
      pieces: pieces,
      needPieces: needPieces,
      charges: charges,
      maxCharges: PoolCueCharges.maxCharges,
      onTap: () => _onCueTap(cue),
      onUpgrade: owned && !maxed ? () => _onUpgrade(cue) : null,
      onRefill: owned && charges < PoolCueCharges.maxCharges
          ? () => _onRefill(cue)
          : null,
      buyLabel: cue.priceCash > 0
          ? '${cue.priceCash} 💎'
          : cue.priceCoins > 0
              ? '${cue.priceCoins} 🪙'
              : _tr('بتتكسب', 'تُكتسب', 'Earned'),
      equipLabel: _tr('جهّز', 'جهّز', 'Equip'),
      equippedLabel: _tr('مجهّزة', 'مجهّزة', 'Equipped'),
      upgradeLabel: _tr(
        'طوّر • $needCoins 🪙 + $needPieces 🧩',
        'طوّر • $needCoins 🪙 + $needPieces 🧩',
        'Upgrade • $needCoins 🪙 + $needPieces 🧩',
      ),
      maxLabel: _tr('أقصى مستوى', 'أقصى مستوى', 'Max level'),
      rechargeLabel: _tr('اشحن', 'اشحن', 'Recharge'),
      refillCostLabel:
          '${(PoolCueCharges.maxCharges - charges) * PoolCueCharges.refillCoinCostPerCharge} 🪙',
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

/// One collection card: its cues, progress, Collection Power and its
/// mission. Tapping expands the cue grid inside the card.
class _CollectionCard extends StatelessWidget {
  const _CollectionCard({
    required this.dark,
    required this.def,
    required this.name,
    required this.ownedCount,
    required this.power,
    required this.missionDone,
    required this.missionClaimed,
    required this.missionLabel,
    required this.claimLabel,
    required this.expanded,
    required this.onToggle,
    required this.onClaimMission,
    required this.cues,
    required this.cueBuilder,
  });

  final bool dark;
  final PoolCueCollectionDef def;
  final String name;
  final int ownedCount;
  final int power;
  final bool missionDone;
  final bool missionClaimed;
  final String missionLabel;
  final String claimLabel;
  final bool expanded;
  final VoidCallback onToggle;
  final VoidCallback onClaimMission;
  final List<PoolCue> cues;
  final Widget Function(PoolCue cue) cueBuilder;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final complete = ownedCount >= def.cueIds.length;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark
            ? Colors.white.withValues(alpha: 0.05)
            : Colors.black.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        border: Border.all(
          color: complete
              ? KivooTheme.goldCoin
              : (dark
                  ? Colors.white.withValues(alpha: 0.10)
                  : Colors.black.withValues(alpha: 0.08)),
          width: complete ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: onToggle,
            borderRadius: BorderRadius.circular(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              name,
                              style: TextStyle(
                                color: ink,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          const Text('⚡', style: TextStyle(fontSize: 13)),
                          const SizedBox(width: 3),
                          Text(
                            '$power',
                            style: TextStyle(
                              color: KivooTheme.goldCoin,
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(5),
                              child: LinearProgressIndicator(
                                value: def.cueIds.isEmpty
                                    ? 0
                                    : ownedCount / def.cueIds.length,
                                minHeight: 7,
                                backgroundColor:
                                    Colors.white.withValues(alpha: 0.12),
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  KivooTheme.goldCoin,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$ownedCount/${def.cueIds.length}',
                            style: TextStyle(
                              color: ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: muted,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // Cue dots (owned = full colour, unowned = greyed).
          Row(
            children: [
              for (final cue in cues)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Container(
                    width: 22,
                    height: 22,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [cue.shaftTop, cue.shaftBottom],
                      ),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  missionLabel,
                  style: TextStyle(
                    color: missionDone
                        ? KivooTheme.goldCoin
                        : muted,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (missionDone && !missionClaimed)
                SizedBox(
                  height: 30,
                  child: FilledButton(
                    onPressed: onClaimMission,
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.goldCoin,
                      foregroundColor: const Color(0xFF201600),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    child: Text(claimLabel),
                  ),
                ),
              if (missionDone && missionClaimed)
                const Text('✓', style: TextStyle(fontSize: 16)),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate:
                  const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.58,
              ),
              itemCount: cues.length,
              itemBuilder: (context, index) => cueBuilder(cues[index]),
            ),
          ],
        ],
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
    required this.level,
    required this.maxed,
    required this.force,
    required this.aim,
    required this.spin,
    required this.time,
    required this.pieces,
    required this.needPieces,
    required this.charges,
    required this.maxCharges,
    required this.onTap,
    required this.onUpgrade,
    required this.onRefill,
    required this.buyLabel,
    required this.equipLabel,
    required this.equippedLabel,
    required this.upgradeLabel,
    required this.maxLabel,
    required this.rechargeLabel,
    required this.refillCostLabel,
  });

  final bool dark;
  final PoolCue cue;
  final String name;
  final bool owned;
  final bool equipped;
  final int level;
  final bool maxed;
  final int force;
  final int aim;
  final int spin;
  final int time;
  final int pieces;
  final int needPieces;
  final int charges;
  final int maxCharges;
  final VoidCallback onTap;
  final VoidCallback? onUpgrade;
  final VoidCallback? onRefill;
  final String buyLabel;
  final String equipLabel;
  final String equippedLabel;
  final String upgradeLabel;
  final String maxLabel;
  final String rechargeLabel;
  final String refillCostLabel;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    // du is the reference's own unit: 1/320 of the screen height. The
    // row is 55 du tall and everything inside it is measured in du, so
    // the row keeps its proportions on any phone.
    final du = MediaQuery.sizeOf(context).height / 320;
    final actionLabel = equipped
        ? equippedLabel
        : (owned ? equipLabel : buyLabel);
    return _CueRowSurface(
      dark: dark,
      equipped: equipped,
      radius: du * 9,
      padding: EdgeInsets.symmetric(
        horizontal: du * 10,
        vertical: du * 4,
      ),
      onTap: onTap,
      child: Row(
        children: [
          // Name on top, the cue art 460 x 25 under it: the sheet's
          // left block.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    // Name and upgrade line get their own columns, so
                    // a long label ellipsizes instead of running into
                    // the cue art below.
                    Flexible(
                      flex: 3,
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontWeight: FontWeight.w900,
                          fontSize: du * 11,
                        ),
                      ),
                    ),
                    SizedBox(width: du * 6),
                    Flexible(
                      flex: 2,
                      child: Text(
                        maxed ? maxLabel : '$upgradeLabel · $level',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: muted,
                          fontSize: du * 8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!owned) ...[
                      SizedBox(width: du * 6),
                      Text(
                        '$pieces/$needPieces',
                        style: TextStyle(color: muted, fontSize: du * 8),
                      ),
                    ],
                    if (charges > 0) ...[
                      SizedBox(width: du * 6),
                      Text(
                        '⚡$charges/$maxCharges',
                        style: TextStyle(color: muted, fontSize: du * 8),
                      ),
                    ],
                  ],
                ),
                SizedBox(height: du * 3),
                // Clipped to its own 25 du box: the cue art is wider
                // than the row and used to spill over the stat bars.
                ClipRect(
                  child: SizedBox(
                    height: du * 25,
                    width: double.infinity,
                    child: PoolMiniCue(
                      shaftTop: cue.shaftTop,
                      shaftBottom: cue.shaftBottom,
                      butt: cue.butt,
                      flat: true,
                      height: du * 9,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SizedBox(width: du * 8),
          // Four stat bars, eight cells each, in a 50 du block.
          SizedBox(
            width: du * 50,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _CueStatBar(label: 'F', value: force, du: du),
                _CueStatBar(label: 'A', value: aim, du: du),
                _CueStatBar(label: 'S', value: spin, du: du),
                _CueStatBar(label: 'T', value: time, du: du),
              ],
            ),
          ),
          SizedBox(width: du * 8),
          // The sheet's row has no room for upgrade or refill, so they
          // stay as two compact icons rather than disappearing.
          if (onUpgrade != null)
            IconButton(
              onPressed: onUpgrade,
              iconSize: du * 14,
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(
                width: du * 24,
                height: du * 24,
              ),
              color: KivooTheme.goldCoin,
              tooltip: upgradeLabel,
              icon: const Icon(Icons.arrow_upward_rounded),
            ),
          if (onRefill != null)
            IconButton(
              onPressed: onRefill,
              iconSize: du * 14,
              padding: EdgeInsets.zero,
              constraints: BoxConstraints.tightFor(
                width: du * 24,
                height: du * 24,
              ),
              color: KivooTheme.goldCoin,
              tooltip: '$rechargeLabel · $refillCostLabel',
              icon: const Icon(Icons.bolt_rounded),
            ),
          SizedBox(width: du * 6),
          // The Use button: 74 x 32 du, far right.
          SizedBox(
            width: du * 74,
            height: du * 32,
            child: FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: equipped
                    ? KivooTheme.goldCoin
                    : const Color(0xFF1D6FE0),
                foregroundColor: equipped
                    ? const Color(0xFF201600)
                    : Colors.white,
                textStyle: TextStyle(
                  fontSize: du * 10,
                  fontWeight: FontWeight.w900,
                ),
              ),
              child: Text(
                actionLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One stat bar in a cue row: eight cells, filled up to [value] (1..8),
/// green when filled and grey when empty, as on the reference's rows.
class _CueStatBar extends StatelessWidget {
  const _CueStatBar({
    required this.label,
    required this.value,
    required this.du,
  });

  final String label;
  final int value;
  final double du;

  @override
  Widget build(BuildContext context) {
    final filled = value.clamp(0, 8);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: du * 0.6),
      child: Row(
        children: [
          SizedBox(
            width: du * 8,
            child: Text(
              label,
              style: TextStyle(
                fontSize: du * 6,
                fontWeight: FontWeight.w900,
                color: Colors.white.withValues(alpha: 0.70),
              ),
            ),
          ),
          for (var i = 0; i < 8; i++)
            Container(
              width: du * 5,
              height: du * 3,
              margin: EdgeInsets.only(right: du * 1),
              decoration: BoxDecoration(
                color: i < filled
                    ? const Color(0xFF3BC22B)
                    : Colors.white.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(du * 1),
              ),
            ),
        ],
      ),
    );
  }
}


/// The surface a cue row sits on. Same material language as the hub
/// cards: lit from above, a gloss band across the upper part, a shaded
/// bottom, a soft inner lip, and a contact shadow so the row sits on the
/// screen instead of being painted onto it. An equipped row gets a gold
/// rim and a warm bloom; pressing the row darkens the whole surface.
class _CueRowSurface extends StatefulWidget {
  const _CueRowSurface({
    required this.dark,
    required this.equipped,
    required this.radius,
    required this.padding,
    required this.onTap,
    required this.child,
  });

  final bool dark;
  final bool equipped;
  final double radius;
  final EdgeInsets padding;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_CueRowSurface> createState() => _CueRowSurfaceState();
}

class _CueRowSurfaceState extends State<_CueRowSurface> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: (down) {
          if (down != _pressed) setState(() => _pressed = down);
        },
        borderRadius: BorderRadius.circular(widget.radius),
        // The surface paints its own pressed state, so the ink layers
        // stay out of the way.
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: CustomPaint(
          painter: _CueRowSurfacePainter(
            dark: widget.dark,
            equipped: widget.equipped,
            pressed: _pressed,
            radius: widget.radius,
          ),
          child: Padding(
            padding: widget.padding,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _CueRowSurfacePainter extends CustomPainter {
  const _CueRowSurfacePainter({
    required this.dark,
    required this.equipped,
    required this.pressed,
    required this.radius,
  });

  final bool dark;
  final bool equipped;
  final bool pressed;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = Radius.circular(radius);
    final rrect = RRect.fromRectAndRadius(rect, r);

    // Contact shadow: the row sits on the screen.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.translate(0, 1.2), r),
      Paint()
        ..color = Colors.black.withValues(alpha: dark ? 0.40 : 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.4),
    );

    // The equipped cue gets a warm bloom behind the row, the same signal
    // the hub's live card uses.
    if (equipped) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(1), r),
        Paint()
          ..color = KivooTheme.goldCoin.withValues(alpha: dark ? 0.16 : 0.12)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );
    }

    // Body: lit from above, darker at the bottom.
    final top = dark ? const Color(0xFF272250) : const Color(0xFFFFFFFF);
    final mid = dark ? const Color(0xFF1B1738) : const Color(0xFFF6F2FF);
    final bottom = dark ? const Color(0xFF120F26) : const Color(0xFFE9E3F8);
    canvas.drawRRect(
      rrect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [top, mid, bottom],
          stops: const [0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    // Gloss band over the top half and shade along the bottom: the two
    // passes the hub cards use, at a row's proportions.
    canvas.save();
    canvas.clipRRect(rrect);
    canvas.drawRect(
      Rect.fromLTWH(0, 0, size.width, size.height * 0.46),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.13 : 0.55),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(
          Rect.fromLTWH(0, 0, size.width, size.height * 0.46),
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.74, size.width, size.height * 0.26),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.0),
            Colors.black.withValues(alpha: dark ? 0.22 : 0.07),
          ],
        ).createShader(
          Rect.fromLTWH(0, size.height * 0.74, size.width, size.height * 0.26),
        ),
    );
    if (pressed) {
      canvas.drawRect(
        rect,
        Paint()..color = Colors.black.withValues(alpha: dark ? 0.16 : 0.07),
      );
    }
    canvas.restore();

    // Soft inner lip: light along the top edge, falling away down the
    // sides, so the surface has an edge instead of a flat fill.
    final lip = size.height * 0.022 < 1.0 ? 1.0 : size.height * 0.022;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(lip / 2),
        Radius.circular(radius),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lip
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: dark ? 0.22 : 0.85),
            Colors.white.withValues(alpha: 0.0),
          ],
        ).createShader(rect),
    );

    // Rim: gold on the equipped cue, a hairline otherwise.
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(0.6), Radius.circular(radius)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = equipped ? 1.6 : 0.9
        ..color = equipped
            ? KivooTheme.goldCoin.withValues(alpha: pressed ? 0.75 : 1.0)
            : Colors.white.withValues(alpha: dark ? 0.10 : 0.0),
    );
  }

  @override
  bool shouldRepaint(_CueRowSurfacePainter old) =>
      old.dark != dark ||
      old.equipped != equipped ||
      old.pressed != pressed ||
      old.radius != radius;
}
