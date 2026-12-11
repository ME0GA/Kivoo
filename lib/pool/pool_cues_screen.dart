import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_collections.dart';
import 'pool_cue_art.dart';
import 'pool_cues.dart';
import 'pool_hub_toasts.dart';
import 'pool_shell.dart';
import 'pool_social.dart';
import 'pool_wallet_cubit.dart';
import 'pool_widgets.dart';
import 'pool_clubhouse_theme.dart';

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

  IconData _tabIcon(_CueTab tab) {
    switch (tab) {
      case _CueTab.collections:
        return Icons.grid_view_rounded;
      case _CueTab.standard:
        return Icons.category_rounded;
      case _CueTab.victory:
        return Icons.emoji_events_rounded;
      case _CueTab.surprise:
        return Icons.casino_rounded;
      case _CueTab.country:
        return Icons.public_rounded;
      case _CueTab.owned:
        return Icons.inventory_2_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final walletState = context.watch<WalletCubit>().state;
    final dark = widget.isDarkMode;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    final m = PoolMetrics.of(context);

    return PoolScreenShell(
      metrics: m,
      dark: dark,
      background: const ClubhouseGround(),
      title: _tr('العصيان', 'العصي', 'Cues'),
      onBack: () => Navigator.of(context).pop(),
      trailing: <Widget>[
        if (_showTopButton)
          PoolPressable(
            onTap: _scrollToTop,
            child: Container(
              width: m.px(30),
              height: m.px(28),
              decoration: BoxDecoration(
                color: KivooTheme.goldCoin.withValues(alpha: 0.22),
                borderRadius: BorderRadius.circular(m.px(9)),
              ),
              child: Icon(
                Icons.arrow_upward_rounded,
                size: m.px(15),
                color: ink,
              ),
            ),
          ),
        _currencyPill(m, 'assets/hub/pill_coins.png', walletState.coins),
        _currencyPill(m, 'assets/hub/pill_cash.png', walletState.cash),
      ],
      rail: <PoolRailItem>[
        // The rail means the same thing on every screen: navigation. The six
        // collection tabs live in the chip row under the search.
        PoolRailItem(
          icon: Icons.home_rounded,
          label: 'Home',
          onTap: () => Navigator.of(context).pop(),
        ),
        PoolRailItem(
          icon: Icons.emoji_people_rounded,
          label: 'Friends',
          onTap: () => Navigator.of(context).pop(),
        ),
        PoolRailItem(
          icon: Icons.sports_bar_rounded,
          label: 'Cues',
          selected: true,
          onTap: () {},
        ),
        PoolRailItem(
          icon: Icons.card_giftcard_rounded,
          label: 'Rewards',
          onTap: () => Navigator.of(context).pop(),
        ),
        PoolRailItem(
          icon: Icons.bar_chart_rounded,
          label: 'Ranks',
          onTap: () => Navigator.of(context).pop(),
        ),
        PoolRailItem(
          icon: Icons.storefront_rounded,
          label: 'Shop',
          onTap: () => Navigator.of(context).pop(),
        ),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: m.bodyPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Master-detail frame: search and Collection Power on one
                  // row, the six tabs on the next, then the equipped cue on
                  // the left with the tab's list and the sort row on the right.
                  SizedBox(
                    height: m.px(44),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: m.px(342),
                          child: TextField(
                            controller: _search,
                            onChanged: (v) => setState(() => _query = v),
                            style: TextStyle(color: ink, fontSize: m.text(13)),
                            decoration: InputDecoration(
                              isDense: true,
                              hintText: _tr(
                                'دوّر على عصاية…',
                                'ابحث عن عصا…',
                                'Search cues…',
                              ),
                              hintStyle: TextStyle(
                                color: Clubhouse.ink.withValues(alpha: 0.72),
                              ),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                color: muted,
                                size: m.px(16),
                              ),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      icon: Icon(
                                        Icons.clear_rounded,
                                        color: muted,
                                        size: m.px(15),
                                      ),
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
                                borderRadius: BorderRadius.circular(m.px(12)),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: m.px(10),
                                vertical: m.px(8),
                              ),
                            ),
                          ),
                        ),
                        SizedBox(width: m.px(16)),
                        Expanded(
                          child: _BandCard(
                            metrics: m,
                            dark: dark,
                            child: Row(
                              children: [
                                Text('\u26A1',
                                    style: TextStyle(fontSize: m.px(13))),
                                SizedBox(width: m.px(6)),
                                Expanded(
                                  child: Text(
                                    _tr(
                                      'قوة المجموعة: $_collectionPower',
                                      'قوة المجموعة: $_collectionPower',
                                      'Collection Power: $_collectionPower',
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: ink,
                                      fontSize: m.text(12),
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Text(
                                  _tr('تعبئة تلقائية', 'تعبئة تلقائية',
                                      'Auto-Recharge'),
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: m.text(11),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                SizedBox(width: m.px(6)),
                                SizedBox(
                                  height: m.px(20),
                                  child: FittedBox(
                                    child: Switch(
                                      value: _autoRecharge,
                                      onChanged: _onAutoRechargeChanged,
                                      activeColor: KivooTheme.goldCoin,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: m.px(12)),
                  SizedBox(
                    height: m.px(34),
                    child: Row(
                      children: [
                        for (var i = 0; i < _CueTab.values.length; i++) ...[
                          if (i > 0) SizedBox(width: m.px(10)),
                          Expanded(
                            child: _TabChip(
                              dark: dark,
                              label: _tabLabel(_CueTab.values[i]),
                              selected: _tab == _CueTab.values[i],
                              onTap: () {
                                SoundManager.playClick();
                                setState(() => _tab = _CueTab.values[i]);
                                if (_scroll.hasClients) _scroll.jumpTo(0);
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  SizedBox(height: m.px(12)),
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: m.px(342),
                          height: m.px(106),
                          child: _BandCard(
                            metrics: m,
                            dark: dark,
                            framed: true,
                            child: Row(
                              children: [
                                SizedBox(
                                  width: m.px(150),
                                  height: m.px(60),
                                  child: PoolCueSprite(
                                    cue: poolCueById(_equipped),
                                    scale: 1.1,
                                    angle: -0.10,
                                  ),
                                ),
                                SizedBox(width: m.px(10)),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _cueName(poolCueById(_equipped)),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: ink,
                                          fontSize: m.text(15),
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      SizedBox(height: m.px(4)),
                                      Text(
                                        '${_tr('مستوى', 'مستوى', 'Lv')} '
                                        '${_levelOf(poolCueById(_equipped))}'
                                        ' · ${_tr('المجهّزة', 'المجهّزة', 'Equipped')}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: m.text(11),
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        SizedBox(width: m.px(16)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _tab == _CueTab.collections &&
                                        _query.isEmpty
                                    ? _collectionsList(dark, muted)
                                    : _cuesGrid(dark, muted),
                              ),
                              if (_tab != _CueTab.collections) ...[
                                SizedBox(height: m.px(6)),
                                Container(
                                  height: m.px(34),
                                  margin: EdgeInsets.only(bottom: m.px(10)),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: m.px(8),
                                  ),
                                  decoration: BoxDecoration(
                                    color: Clubhouse.feltDeep,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: Clubhouse.copper.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Text(
                                        _tr('ترتيب:', 'ترتيب:', 'Sort:'),
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: m.text(11),
                                        ),
                                      ),
                                      SizedBox(width: m.px(8)),
                                      for (final sort in PoolCueSort.values) ...[
                                        Expanded(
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
                                        SizedBox(width: m.px(8)),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// The coin and gem balances, drawn with the same emblems the hub uses so
  /// the top right of every pool screen reads the same.
  Widget _currencyPill(PoolMetrics m, String emblem, int value) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: m.px(10), vertical: m.px(4)),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Clubhouse.woodBase, Clubhouse.woodShadow],
        ),
        borderRadius: BorderRadius.circular(m.px(16)),
        border: Border.all(color: Clubhouse.copper),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Image.asset(
            emblem,
            width: m.px(18),
            height: m.px(18),
            filterQuality: FilterQuality.high,
          ),
          SizedBox(width: m.px(6)),
          Text(
            '$value',
            style: TextStyle(
              color: Clubhouse.ink,
              fontSize: m.text(13),
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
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
        return ClubhouseFramed(
          selected: expanded,
          check: expanded,
          child: PoolCollectionCard(
          dark: dark,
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
          cueBuilder: (cue) => ClubhouseFramed(
            selected: cue.id == _equipped,
            check: cue.id == _equipped,
            child: _cueCard(dark, cue),
          ),
        ),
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
    // Two columns of illustrated cards, the way the reference lays its
    // cue collection out. The card scales off its own width, so the
    // same grid holds on a short phone and on a tall one.
    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        // Shorter cards: the cue keeps its full length across the card,
        // so the card is cut down to it instead of leaving air above
        // and below.
        childAspectRatio: 2.6,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) => ClubhouseFramed(
        selected: visible[index].id == _equipped,
        check: visible[index].id == _equipped,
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
    final maxed = level >= PoolCueCollection.maxLevel;
    final cashPrice = cue.priceCash > 0;
    return PoolCueCard(
      cue: cue,
      name: _cueName(cue),
      dark: dark,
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
      priceLabel: cashPrice
          ? '${cue.priceCash}'
          : cue.priceCoins > 0
              ? '${cue.priceCoins}'
              : '',
      priceIsCash: cashPrice,
      actionLabel: equipped
          ? _tr('مجهّزة', 'مجهّزة', 'Equipped')
          : owned
              ? _tr('جهّز', 'جهّز', 'Equip')
              : (cue.priceCoins > 0 || cashPrice)
                  ? _tr('اشتري', 'اشترِ', 'Buy')
                  : _tr('بتتكسب', 'تُكتسب', 'Earned'),
      onTap: () => _onCueTap(cue),
      onUpgrade: owned && !maxed ? () => _onUpgrade(cue) : null,
      onRefill: owned && charges < PoolCueCharges.maxCharges
          ? () => _onRefill(cue)
          : null,
      levelLabel: _tr('مستوى', 'مستوى', 'Lv'),
      rarityLabel: cue.rarity.label.toUpperCase(),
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
    const accent = Clubhouse.gold;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: selected
                ? Clubhouse.copper.withValues(alpha: 0.45)
                : Clubhouse.woodShadow.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? Clubhouse.gold
                  : Clubhouse.copper.withValues(alpha: 0.55),
              width: selected ? 2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Clubhouse.goldBright : Clubhouse.ink,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}

/// A single cell of the band above a list: one rounded surface, the same
/// height as its neighbours, with its content clipped rather than
/// allowed to push the row wider than the screen.
class _BandCard extends StatelessWidget {
  const _BandCard({
    required this.metrics,
    required this.dark,
    required this.child,
    this.framed = false,
  });

  final PoolMetrics metrics;
  final bool dark;
  final Widget child;
  final bool framed;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    final Widget band = Container(
      padding: EdgeInsets.symmetric(horizontal: m.px(10), vertical: m.px(6)),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Clubhouse.feltLight,
            Clubhouse.felt,
            Clubhouse.feltDeep,
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ),
        borderRadius: BorderRadius.circular(m.px(12)),
        border: Border.all(color: Clubhouse.copper.withValues(alpha: 0.85)),
      ),
      child: child,
    );
    if (!framed) return band;
    return ClubhouseFramed(
      selected: true,
      check: true,
      moulding: m.px(4),
      inset: 0,
      radius: m.px(10),
      child: band,
    );
  }
}
