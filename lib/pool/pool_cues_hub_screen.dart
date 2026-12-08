import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_cue_glyph.dart';
import 'pool_cues_catalog.dart';
import 'pool_shell.dart';
import 'pool_wallet.dart';

/// Hands the screen its catalog. The example catalog resolves on the next
/// microtask, so the skeleton is a real loading frame and not a decoration; a
/// still passes a loader that never completes to hold that frame.
typedef PoolCuesLoader = Future<PoolCuesCatalog> Function();

enum _CueTab { collections, standard, victory, surprise, country, owned }

enum PoolCueOrder { byStats, byName }

/// Muse's cues screen (العصي), inside the hub chrome.
///
/// What this screen may and may not do, on purpose:
/// - Every cue, its rarity, its four numbers, its price and its unlock
///   condition come from [PoolCuesCatalog]. Nothing is hard-coded in the grid.
/// - The coin capsule shows the wallet balance read-only. No tap on this screen
///   spends a coin: buying asks the server, and the server does not answer yet,
///   so the button says so instead of moving a number.
/// - Equipping moves [PoolCueEntry] state in memory only. The equipped cue is a
///   server fact; this screen mirrors it until the server owns it.
/// - The four stat bars are drawn from the model and nothing here reads them.
///   Force and Spin are applied on the client today (PoolCue.forceMultiplier
///   and spinMultiplier, in the local and queue-match screens), Aim and Time
///   are cosmetic; this screen must not become a second place that computes
///   them.
class PoolCuesHubScreen extends StatefulWidget {
  const PoolCuesHubScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.loader,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Where the catalog comes from. Null uses the bundled example catalog.
  final PoolCuesLoader? loader;

  @override
  State<PoolCuesHubScreen> createState() => _PoolCuesHubScreenState();
}

class _PoolCuesHubScreenState extends State<PoolCuesHubScreen> {
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);
  static const Color _skeletonFill = Color(0xFF1B1735);

  PoolCuesCatalog? _catalog;
  String? _error;
  int _coins = 0;
  _CueTab _tab = _CueTab.collections;
  PoolCueOrder _order = PoolCueOrder.byStats;
  String? _collectionId;
  String _equippedId = '';
  Set<String> _owned = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final PoolCuesCatalog catalog =
          await (widget.loader ?? () async => PoolCuesCatalog.example())();
      // Read-only: the capsule shows the wallet as it is. Nothing here writes it.
      final int coins = await PoolWalletService().coins();
      if (!mounted) return;
      setState(() {
        _catalog = catalog;
        _equippedId = catalog.equippedId;
        _owned = <String>{
          for (final PoolCueEntry cue in catalog.cues)
            if (cue.state == PoolCueState.owned) cue.id,
        };
        _collectionId =
            catalog.collections.isEmpty ? null : catalog.collections.first.id;
        _coins = coins;
      });
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  String _t(String ar, String en) =>
      widget.currentLanguage == 'English' ? en : ar;

  String _comma(int n) {
    final String s = n.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  // ---- model views ---------------------------------------------------------

  bool _isEquipped(PoolCueEntry cue) => cue.id == _equippedId;
  bool _isOwned(PoolCueEntry cue) => _owned.contains(cue.id);
  PoolCueCollection? get _currentCollection {
    final PoolCuesCatalog? catalog = _catalog;
    if (catalog == null || catalog.collections.isEmpty) return null;
    for (final PoolCueCollection c in catalog.collections) {
      if (c.id == _collectionId) return c;
    }
    return catalog.collections.first;
  }

  List<PoolCueEntry> _visibleCues() {
    final PoolCuesCatalog catalog = _catalog!;
    final List<PoolCueEntry> list;
    switch (_tab) {
      case _CueTab.collections:
        list = _collectionId == null
            ? List<PoolCueEntry>.of(catalog.cues)
            : catalog.inCollection(_collectionId!);
        break;
      case _CueTab.standard:
        // Muse: this shelf is the common cues, so it filters on rarity, not on
        // the collection group. The other shelves stay group filters.
        list = catalog.cues
            .where((PoolCueEntry c) => c.rarity == PoolCueRarityTier.common)
            .toList();
        break;
      case _CueTab.victory:
        list = catalog.cues
            .where((PoolCueEntry c) => c.group == PoolCueGroup.victory)
            .toList();
        break;
      case _CueTab.surprise:
        list = catalog.cues
            .where((PoolCueEntry c) => c.group == PoolCueGroup.surprise)
            .toList();
        break;
      case _CueTab.country:
        list = catalog.cues
            .where((PoolCueEntry c) => c.group == PoolCueGroup.country)
            .toList();
        break;
      case _CueTab.owned:
        list = catalog.cues.where(_isOwned).toList();
        break;
    }
    // A locked cue always goes last: the shelf should open on something a
    // player can use.
    int lockedLast(PoolCueEntry a, PoolCueEntry b) {
      final int rank = (a.isLocked ? 1 : 0) - (b.isLocked ? 1 : 0);
      return rank != 0 ? rank : 0;
    }

    if (_order == PoolCueOrder.byStats) {
      list.sort((PoolCueEntry a, PoolCueEntry b) {
        final int locked = lockedLast(a, b);
        if (locked != 0) return locked;
        return b.stats.total.compareTo(a.stats.total);
      });
    } else {
      final String language = widget.currentLanguage;
      list.sort((PoolCueEntry a, PoolCueEntry b) {
        final int locked = lockedLast(a, b);
        if (locked != 0) return locked;
        return a.name(language).compareTo(b.name(language));
      });
    }
    return list;
  }

  // ---- chrome --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    final bool ready = _catalog != null;
    return PoolScreenShell(
      metrics: metrics,
      // The hub's own band, rail and bar. Not copies.
      hubChrome: true,
      hubCoins: _coins,
      dark: widget.isDarkMode,
      title: _t('العصي', 'Cues'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      chromeStripBuilder: ready ? (double ck) => _tabs(ck) : null,
      chromeBodyBuilder: ready ? (double ck) => _body() : null,
      child: _error != null
          ? Center(
              child: Text(
                _t('مش قادرين نحمّل العصي ($_error)', 'Cannot load the cues ($_error)'),
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          : _skeleton(),
    );
  }

  Widget _tabs(double ck) {
    Widget tab(String label, bool selected, _CueTab which) {
      return GestureDetector(
        onTap: () => setState(() => _tab = which),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 13 * ck, vertical: 5.5 * ck),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF241C46) : _plate,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? _gold : _edge, width: 1.2 * ck),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected)
                Container(
                  width: 6 * ck,
                  height: 6 * ck,
                  margin: EdgeInsets.only(left: 6 * ck),
                  decoration: const BoxDecoration(color: _gold, shape: BoxShape.circle),
                ),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.white : Colors.white60,
                  fontSize: 12.5 * ck,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final String sortLabel = _order == PoolCueOrder.byStats
        ? _t('ترتيب: حسب الإحصائيات', 'Sort: by stats')
        : _t('ترتيب: حسب الاسم', 'Sort: by name');

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 2 * ck),
      child: Row(
        children: <Widget>[
          tab(_t('المجموعات', 'Collections'), _tab == _CueTab.collections, _CueTab.collections),
          SizedBox(width: 6 * ck),
          tab(_t('العادية', 'Standard'), _tab == _CueTab.standard, _CueTab.standard),
          SizedBox(width: 6 * ck),
          tab(_t('النصر', 'Victory'), _tab == _CueTab.victory, _CueTab.victory),
          SizedBox(width: 6 * ck),
          tab(_t('المفاجأة', 'Surprise'), _tab == _CueTab.surprise, _CueTab.surprise),
          SizedBox(width: 6 * ck),
          tab(_t('الدولة', 'Country'), _tab == _CueTab.country, _CueTab.country),
          SizedBox(width: 6 * ck),
          tab(_t('المملوكة', 'Owned'), _tab == _CueTab.owned, _CueTab.owned),
          const Spacer(),
          // Muse asked for the sort control away from the logo, which the band
          // draws at the visual left, so it sits at the far end of the row.
          PopupMenuButton<PoolCueOrder>(
            tooltip: '',
            color: const Color(0xFF1C1738),
            onSelected: (PoolCueOrder value) => setState(() => _order = value),
            itemBuilder: (BuildContext context) => <PopupMenuEntry<PoolCueOrder>>[
              PopupMenuItem<PoolCueOrder>(
                value: PoolCueOrder.byStats,
                child: Text(
                  _t('حسب الإحصائيات', 'By stats'),
                  style: TextStyle(
                    color: _order == PoolCueOrder.byStats ? _gold : Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ),
              PopupMenuItem<PoolCueOrder>(
                value: PoolCueOrder.byName,
                child: Text(
                  _t('حسب الاسم', 'By name'),
                  style: TextStyle(
                    color: _order == PoolCueOrder.byName ? _gold : Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 10 * ck, vertical: 5.5 * ck),
              decoration: BoxDecoration(
                color: _plate,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _edge, width: 1.2 * ck),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    sortLabel,
                    style: TextStyle(color: Colors.white70, fontSize: 11.5 * ck),
                  ),
                  Icon(Icons.arrow_drop_down_rounded, color: Colors.white38, size: 16 * ck),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- body ----------------------------------------------------------------

  Widget _body() {
    final List<PoolCueEntry> cues = _visibleCues();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _strip(),
          const SizedBox(height: 6),
          Expanded(child: cues.isEmpty ? _empty() : _grid(cues)),
        ],
      ),
    );
  }

  Widget _strip() {
    final PoolCueCollection? collection = _currentCollection;
    if (collection == null) return const SizedBox.shrink();
    final String language = widget.currentLanguage;
    return GestureDetector(
      onTap: _openCollections,
      child: Container(
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: _plate.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _violet.withValues(alpha: 0.45), width: 1.1),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${collection.name(language)} · ${collection.groups} ${_t('مجموعات', 'groups')} · '
                '${collection.cueCount} ${_t('عصا', 'cues')} · ${collection.legendaryCount} ${_t('أسطورية', 'legendary')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 148,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        _t('جمعت', 'Collected'),
                        style: const TextStyle(color: Colors.white54, fontSize: 9),
                      ),
                      const Spacer(),
                      // Forced LTR: an RTL paragraph would put the total
                      // before the collected count and read "43 / 12".
                      Text(
                        '${collection.ownedCount} / ${collection.cueCount}',
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(
                          color: _gold,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: Container(
                      height: 4,
                      color: Colors.white12,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FractionallySizedBox(
                          widthFactor: collection.progress,
                          child: Container(color: _gold),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_left_rounded, color: Colors.white38, size: 18),
          ],
        ),
      ),
    );
  }

  Widget _grid(List<PoolCueEntry> cues) {
    // Muse: on the common shelf, three cards over empty space reads like
    // something is missing rather than like a short catalog. The slot after the
    // last card says which it is.
    final bool moreSoon = _tab == _CueTab.standard;
    Widget cell(int index) {
      if (index >= cues.length) {
        if (index == cues.length && moreSoon) return Expanded(child: _moreSoonCell());
        return const Expanded(child: SizedBox.shrink());
      }
      return Expanded(child: _card(cues[index]));
    }

    return Column(
      children: <Widget>[
        Expanded(child: Row(children: <Widget>[cell(0), const SizedBox(width: 6), cell(1), const SizedBox(width: 6), cell(2)])),
        const SizedBox(height: 6),
        Expanded(child: Row(children: <Widget>[cell(3), const SizedBox(width: 6), cell(4), const SizedBox(width: 6), cell(5)])),
      ],
    );
  }

  Widget _moreSoonCell() {
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _plate.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _edge.withValues(alpha: 0.7), width: 1),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.add_rounded, color: Colors.white24, size: 13),
          const SizedBox(width: 4),
          Text(
            _t('المزيد قريبًا', 'More soon'),
            style: const TextStyle(color: Colors.white38, fontSize: 9.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }

  Widget _card(PoolCueEntry cue) {
    final bool locked = cue.isLocked;
    final bool equipped = _isEquipped(cue);
    final _Rarity rarity = _rarityOf(cue.rarity);
    return GestureDetector(
      onTap: () => _openDetail(cue),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _plate,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: equipped ? _gold : _edge,
            width: equipped ? 1.6 : 1,
          ),
          boxShadow: equipped
              ? <BoxShadow>[
                  BoxShadow(
                    color: _gold.withValues(alpha: 0.30),
                    blurRadius: 12,
                    spreadRadius: 1,
                  ),
                ]
              : null,
        ),
        child: Opacity(
          opacity: locked ? 0.45 : 1,
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 58,
                height: double.infinity,
                child: PoolCueGlyph(
                  cue: cue,
                  glow: equipped,
                  thickness: 0.16,
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(3, 3, 7, 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              cue.name(widget.currentLanguage),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _badge(rarity),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (BuildContext context, BoxConstraints c) {
                            // The design's own row is the label sitting on the
                            // line height it inherits. Where the card can afford
                            // four of those, draw exactly that; where it cannot,
                            // each row takes a quarter of the space and the line
                            // box gives way, so a short screen compresses the
                            // rows instead of pushing them out of the card.
                            final TextStyle base = DefaultTextStyle.of(context).style;
                            final TextPainter probe = TextPainter(
                              text: TextSpan(
                                text: 'x',
                                style: base.merge(const TextStyle(fontSize: 6.8)),
                              ),
                              textDirection: Directionality.of(context),
                              textScaler: MediaQuery.textScalerOf(context),
                            )..layout();
                            final double designRow = math.max(3.4, probe.height);
                            probe.dispose();
                            final double rowH = c.maxHeight / 4;
                            final bool tight = rowH < designRow;
                            return Column(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: <Widget>[
                                for (int i = 0; i < 4; i++)
                                  _statRow(
                                    _t(PoolCueStats.labelsAr[i], PoolCueStats.labelsEn[i]),
                                    cue.stats.values[i],
                                    rarity.rim,
                                    // A whole pixel, so four rounded line
                                    // boxes cannot add up past the space.
                                    fontSize: tight
                                        ? math.max(1.0, math.min(6.8, rowH.floorToDouble()))
                                        : 6.8,
                                    lineHeight: tight ? 1.0 : null,
                                    barHeight:
                                        tight ? math.max(1.0, math.min(3.4, rowH * 0.9)) : 3.4,
                                  ),
                              ],
                            );
                          },
                        ),
                      ),
                      _stateLine(cue, equipped),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(_Rarity rarity) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: rarity.rim.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: rarity.rim.withValues(alpha: 0.75), width: 0.8),
      ),
      child: Text(
        _t(rarity.ar, rarity.en),
        style: TextStyle(color: rarity.rim, fontSize: 6.4, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _statRow(
    String label,
    int value,
    Color color, {
    double fontSize = 6.8,
    double? lineHeight,
    double barHeight = 3.4,
  }) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 26,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.clip,
            style: TextStyle(color: Colors.white54, fontSize: fontSize, height: lineHeight),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Container(
              height: barHeight,
              color: Colors.white12,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: (value / 100).clamp(0.0, 1.0),
                  child: Container(color: color),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 3),
        SizedBox(
          width: 14,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: TextStyle(color: Colors.white70, fontSize: fontSize, height: lineHeight),
          ),
        ),
      ],
    );
  }

  Widget _stateLine(PoolCueEntry cue, bool equipped) {
    if (equipped) {
      return Text(
        _t('مجهّزة', 'Equipped'),
        style: const TextStyle(color: _gold, fontSize: 8.5, fontWeight: FontWeight.w800),
      );
    }
    if (cue.isLocked) {
      return Row(
        children: <Widget>[
          const Icon(Icons.lock_rounded, color: Colors.white38, size: 8),
          const SizedBox(width: 3),
          Text(
            _t('مقفولة', 'Locked'),
            style: const TextStyle(color: Colors.white54, fontSize: 8.5, fontWeight: FontWeight.w700),
          ),
        ],
      );
    }
    if (_isOwned(cue)) {
      return Text(
        _t('مملوكة', 'Owned'),
        style: const TextStyle(color: Colors.white54, fontSize: 8.5, fontWeight: FontWeight.w700),
      );
    }
    return Text(
      '${_comma(cue.priceCoins)} ${_t('عملة', 'coins')}',
      style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800),
    );
  }

  Widget _empty() {
    final bool owned = _tab == _CueTab.owned;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 110,
            height: 54,
            child: PoolCueGlyph(cue: _fadedCue, faded: true, thickness: 0.18),
          ),
          const SizedBox(height: 6),
          Text(
            owned
                ? _t('لسه مملكتش أي عصا — اشتري واحدة من المتجر',
                    'You own no cue yet — buy one from the shop')
                : _t('مفيش عصيان هنا', 'No cues here'),
            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w800),
          ),
          if (!owned) ...<Widget>[
            const SizedBox(height: 2),
            Text(
              _t('جرّب مجموعة تانية', 'Try another collection'),
              style: const TextStyle(color: Colors.white54, fontSize: 10.5),
            ),
          ],
          const SizedBox(height: 10),
          GestureDetector(
            onTap: () => setState(() => _tab = _CueTab.collections),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 7),
              decoration: BoxDecoration(
                color: const Color(0xFF241C46),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold, width: 1.2),
              ),
              child: Text(
                _t('كل المجموعات', 'All collections'),
                style: const TextStyle(color: _gold, fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeleton() {
    Widget block({double? height, Widget? child}) => Container(
          height: height,
          decoration: BoxDecoration(
            color: _skeletonFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF262044), width: 1),
          ),
          child: child,
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          block(height: 34),
          const SizedBox(height: 8),
          Expanded(
            child: Column(
              children: <Widget>[
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Expanded(child: block()),
                      const SizedBox(width: 8),
                      Expanded(child: block()),
                      const SizedBox(width: 8),
                      Expanded(child: block()),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      Expanded(child: block()),
                      const SizedBox(width: 8),
                      Expanded(child: block()),
                      const SizedBox(width: 8),
                      Expanded(child: block()),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- sheets --------------------------------------------------------------

  Future<void> _openDetail(PoolCueEntry cue) async {
    final bool? equip = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => _CueDetailSheet(
        cue: cue,
        equipped: _isEquipped(cue),
        owned: _isOwned(cue),
        language: widget.currentLanguage,
        comma: _comma,
        translate: _t,
        rarity: _rarityOf(cue.rarity),
      ),
    );
    if (equip == true && mounted) {
      // In memory only: the equipped cue belongs to the server.
      setState(() => _equippedId = cue.id);
    }
  }

  Future<void> _openCollections() async {
    final PoolCuesCatalog? catalog = _catalog;
    if (catalog == null) return;
    final String? picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) => _CollectionsSheet(
        collections: catalog.collections,
        currentId: _collectionId,
        language: widget.currentLanguage,
        translate: _t,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _collectionId = picked;
        _tab = _CueTab.collections;
      });
    }
  }

  static _Rarity _rarityOf(PoolCueRarityTier tier) {
    switch (tier) {
      case PoolCueRarityTier.legendary:
        return const _Rarity(rim: Color(0xFFF6C453), ar: 'أسطورية', en: 'Legendary');
      case PoolCueRarityTier.rare:
        return const _Rarity(rim: Color(0xFFA175FF), ar: 'نادرة', en: 'Rare');
      case PoolCueRarityTier.common:
        return const _Rarity(rim: Color(0xFF9CA3AF), ar: 'عادية', en: 'Common');
    }
  }
}

class _Rarity {
  const _Rarity({required this.rim, required this.ar, required this.en});
  final Color rim;
  final String ar;
  final String en;
}

/// A cue in the empty state: the same drawing, greyed and faded, so the screen
/// still looks like the cues screen when there is nothing to show.
const PoolCueEntry _fadedCue = PoolCueEntry(
  id: 'placeholder',
  nameAr: '—',
  nameEn: '—',
  group: PoolCueGroup.standard,
  rarity: PoolCueRarityTier.common,
  stats: PoolCueStats(force: 0, aim: 0, spin: 0, time: 0),
  state: PoolCueState.owned,
  collectionId: '',
  shaftTop: Color(0xFF6B6B7A),
  shaftBottom: Color(0xFF3A3A46),
  butt: Color(0xFF24242C),
  accent: Color(0xFF6B6B7A),
);

class _CueDetailSheet extends StatefulWidget {
  const _CueDetailSheet({
    required this.cue,
    required this.equipped,
    required this.owned,
    required this.language,
    required this.comma,
    required this.translate,
    required this.rarity,
  });

  final PoolCueEntry cue;
  final bool equipped;
  final bool owned;
  final String language;
  final String Function(int) comma;
  final String Function(String, String) translate;
  final _Rarity rarity;

  @override
  State<_CueDetailSheet> createState() => _CueDetailSheetState();
}

class _CueDetailSheetState extends State<_CueDetailSheet> {
  static const Color _gold = Color(0xFFF6C453);
  static const Color _plate = Color(0xFF14102A);
  bool _buyNote = false;

  @override
  Widget build(BuildContext context) {
    final PoolCueEntry cue = widget.cue;
    String t(String ar, String en) => widget.translate(ar, en);
    final bool locked = cue.isLocked;
    // A modal route does not inherit the screen's Directionality, so the sheet
    // takes it from the screen's language instead of the app's locale.
    return Directionality(
      textDirection:
          widget.language == 'English' ? TextDirection.ltr : TextDirection.rtl,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        decoration: BoxDecoration(
          color: _plate,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: widget.rarity.rim.withValues(alpha: 0.85),
            width: 1.4,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // The picture has its own band at the top, and the cue is drawn to
            // fit that band at its angle, so it cannot cross the numbers below
            // it or leave the panel.
            SizedBox(
              height: 86,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: ColoredBox(
                  color: const Color(0xFF0D0A1C),
                  child: PoolCueGlyph(
                    cue: cue,
                    angle: -0.22,
                    glow: true,
                    faded: locked,
                    thickness: 0.15,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    cue.name(widget.language),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: widget.rarity.rim.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: widget.rarity.rim.withValues(alpha: 0.75),
                      width: 0.9,
                    ),
                  ),
                  child: Text(
                    t(widget.rarity.ar, widget.rarity.en),
                    style: TextStyle(
                      color: widget.rarity.rim,
                      fontSize: 9,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            for (int i = 0; i < 4; i++) ...<Widget>[
              _statLine(
                t(PoolCueStats.labelsAr[i], PoolCueStats.labelsEn[i]),
                cue.stats.values[i],
              ),
              const SizedBox(height: 4),
            ],
            const SizedBox(height: 2),
            if (locked)
              Text(
                cue.unlock(widget.language),
                style: const TextStyle(color: Colors.white54, fontSize: 10.5),
              )
            else if (widget.equipped)
              Text(
                t('مجهّزة دلوقتي', 'Equipped now'),
                style: const TextStyle(color: _gold, fontSize: 10.5, fontWeight: FontWeight.w700),
              )
            else if (widget.owned)
              Text(
                t('مملوكة', 'Owned'),
                style: const TextStyle(color: Colors.white54, fontSize: 10.5),
              )
            else
              Text(
                t('للبيع في المتجر', 'For sale in the shop'),
                style: const TextStyle(color: Colors.white54, fontSize: 10.5),
              ),
            if (_buyNote) ...<Widget>[
              const SizedBox(height: 4),
              Text(
                t('الشرا بيتأكد من السيرفر، وده لسه مش متوصل',
                    'The purchase is confirmed by the server, not wired yet'),
                style: const TextStyle(color: Colors.white38, fontSize: 9),
              ),
            ],
            const SizedBox(height: 9),
            _action(t),
          ],
        ),
      ),
    );
  }

  Widget _statLine(String label, int value) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 52,
          child: Text(label, style: const TextStyle(color: Colors.white54, fontSize: 10.5)),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 6,
              color: Colors.white12,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: (value / 100).clamp(0.0, 1.0),
                  child: Container(color: widget.rarity.rim),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 22,
          child: Text(
            '$value',
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _action(String Function(String, String) t) {
    final PoolCueEntry cue = widget.cue;
    late final String label;
    VoidCallback? onTap;
    if (cue.isLocked) {
      label = t('مقفولة', 'Locked');
    } else if (widget.equipped) {
      label = t('مجهّزة', 'Equipped');
    } else if (widget.owned) {
      label = t('جهّز', 'Equip');
      onTap = () => Navigator.of(context).pop(true);
    } else {
      label = '${t('اشتري بـ', 'Buy for')} ${widget.comma(cue.priceCoins)} ${t('عملة', 'coins')}';
      // Deliberately inert: the coins leave the balance on the server, and the
      // server does not answer for cues yet. Tapping says so instead of
      // pretending to charge.
      onTap = () => setState(() => _buyNote = true);
    }
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: onTap == null ? const Color(0xFF1B1735) : const Color(0xFF2A1F55),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: onTap == null ? const Color(0xFF2C2350) : _gold,
            width: 1.2,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: onTap == null ? Colors.white38 : _gold,
            fontSize: 12,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// The ten collections, one row each: name, what it holds, and how much of it
/// the player has, with the row's own progress bar.
class _CollectionsSheet extends StatelessWidget {
  const _CollectionsSheet({
    required this.collections,
    required this.currentId,
    required this.language,
    required this.translate,
  });

  final List<PoolCueCollection> collections;
  final String? currentId;
  final String language;
  final String Function(String, String) translate;

  @override
  Widget build(BuildContext context) {
    String t(String ar, String en) => translate(ar, en);
    return Directionality(
      textDirection: language == 'English' ? TextDirection.ltr : TextDirection.rtl,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
        decoration: BoxDecoration(
          color: const Color(0xFF14102A),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF2C2350), width: 1.2),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  t('المجموعات', 'Collections'),
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
                ),
                const Spacer(),
                Text(
                  '${collections.length} ${t('مجموعات', 'collections')}',
                  style: const TextStyle(color: Colors.white38, fontSize: 9),
                ),
              ],
            ),
            const SizedBox(height: 7),
            // Bounded and scrollable: ten rows can never push the panel past
            // the screen, whatever the row heights come to.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 330),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final PoolCueCollection c in collections) _row(context, c, t),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(BuildContext context, PoolCueCollection c, String Function(String, String) t) {
    final bool selected = c.id == currentId;
    return GestureDetector(
      onTap: () => Navigator.of(context).pop(c.id),
      child: Container(
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.fromLTRB(9, 3, 9, 4),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1735),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? const Color(0xFFF6C453) : const Color(0xFF2C2350),
            width: selected ? 1.4 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Text(
                  c.name(language),
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${c.groups} ${t('مجموعات', 'groups')} · ${c.legendaryCount} ${t('أسطورية', 'legendary')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white38, fontSize: 8.5),
                  ),
                ),
                Text(
                  '${c.ownedCount} / ${c.cueCount}',
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Color(0xFFF6C453), fontSize: 9.5, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 2),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: Container(
                height: 3,
                color: Colors.white12,
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: c.progress,
                    child: Container(color: const Color(0xFFF6C453)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
