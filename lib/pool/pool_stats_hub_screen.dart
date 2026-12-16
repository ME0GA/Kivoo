import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'pool_cue_glyph.dart';
import 'pool_cues_catalog.dart';
import 'pool_cues_hub_screen.dart';
import 'pool_landscape.dart';
import 'pool_stats_catalog.dart';

/// Hands the screen its numbers. The example catalog resolves on the next
/// microtask, so the skeleton is a real loading frame; a still passes a loader
/// that never completes to hold that frame.
typedef PoolStatsLoader = Future<PoolStatsCatalog> Function();

enum _StatsTab { overview, matches, cues, achievements }

/// Stats (الإحصائيات) in the Hub identity: landscape, frosted-glass panels
/// over the hub plate, gold/violet, Cinzel display + Cairo body.
///
/// Every number on this screen is the server's: matches, wins, losses, win
/// rate, best streak, balls potted, accuracy, coins earned, rank, trophies,
/// level and level progress, per period. Nothing is counted from local history
/// and nothing is derived from another number on the screen, so a wrong total
/// is a server bug and not a screen bug. The period selector swaps the whole
/// set rather than recomputing it. Each number is printed exactly once — the
/// hero carries the win rate with matches/wins/losses under it, the cards
/// carry the rest — so the screen never disagrees with itself.
///
/// Match rows are display only unless the server carries match detail; when it
/// does not, the list says so and the rows do not open.
class PoolStatsHubScreen extends StatefulWidget {
  const PoolStatsHubScreen({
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
  final PoolStatsLoader? loader;

  @override
  State<PoolStatsHubScreen> createState() => _PoolStatsHubScreenState();
}

class _PoolStatsHubScreenState extends State<PoolStatsHubScreen> {
  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _softWhite = Color(0xFFF3EFFF);

  PoolStatsCatalog? _catalog;
  String? _error;
  _StatsTab _tab = _StatsTab.overview;
  PoolStatsPeriod _period = PoolStatsPeriod.season;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final PoolStatsCatalog catalog =
          await (widget.loader ?? () async => PoolStatsCatalog.example())();
      if (!mounted) return;
      setState(() => _catalog = catalog);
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

  String _periodLabel(PoolStatsPeriod p) {
    switch (p) {
      case PoolStatsPeriod.season:
        return _t('هذا الموسم', 'This season');
      case PoolStatsPeriod.allTime:
        return _t('كل الوقت', 'All time');
      case PoolStatsPeriod.last30:
        return _t('آخر 30 يوم', 'Last 30 days');
    }
  }

  // ---- chrome --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PoolStatsCatalog? catalog = _catalog;
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.png', fit: BoxFit.cover),
            ColoredBox(color: const Color(0xFF0B0805).withValues(alpha: 0.34)),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(44, 32, 44, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _header(),
                      const SizedBox(height: 20),
                      if (catalog != null) ...<Widget>[
                        _playerStrip(catalog.player),
                        const SizedBox(height: 16),
                        _tabs(),
                        const SizedBox(height: 16),
                      ],
                      Expanded(
                        child: _error != null
                            ? _errorState()
                            : catalog == null
                            ? _skeleton()
                            : _view(catalog),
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

  Widget _header() {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(
              width: 56,
              height: 56,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 20),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'PLAYER STATS',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _softWhite,
                fontSize: 34,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
                height: 1,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _t(
                'الإحصائيات — أرقامك في البلياردو',
                'Your numbers on the table',
              ),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        if (_catalog != null) _periodSelector(),
      ],
    );
  }

  Widget _periodSelector() {
    return PopupMenuButton<PoolStatsPeriod>(
      tooltip: '',
      color: const Color(0xFF1C1738),
      onSelected: (PoolStatsPeriod value) => setState(() => _period = value),
      itemBuilder: (BuildContext context) => <PopupMenuEntry<PoolStatsPeriod>>[
        for (final PoolStatsPeriod p in PoolStatsPeriod.values)
          PopupMenuItem<PoolStatsPeriod>(
            value: p,
            child: Text(
              _periodLabel(p),
              style: TextStyle(
                color: _period == p ? _gold : Colors.white70,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
        decoration: BoxDecoration(
          color: const Color(0xFF140D22).withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _gold.withValues(alpha: 0.65)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.calendar_month_rounded, color: _gold, size: 22),
            const SizedBox(width: 10),
            Text(
              _periodLabel(_period),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              Icons.arrow_drop_down_rounded,
              color: _softWhite.withValues(alpha: 0.6),
              size: 24,
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabs() {
    Widget tab(String label, _StatsTab which) {
      final bool selected = _tab == which;
      return Expanded(
        child: GestureDetector(
          key: ValueKey<String>('stats-tab-${which.name}'),
          onTap: () => setState(() => _tab = which),
          child: Container(
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? _violet.withValues(alpha: 0.32)
                  : const Color(0xFF140D22).withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? _gold : Colors.white.withValues(alpha: 0.16),
                width: selected ? 1.6 : 1.1,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (selected) ...<Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: _gold,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 9),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: selected
                        ? Colors.white
                        : _softWhite.withValues(alpha: 0.62),
                    fontSize: 18,
                    fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        tab(_t('نظرة عامة', 'Overview'), _StatsTab.overview),
        const SizedBox(width: 14),
        tab(_t('الماتشات', 'Matches'), _StatsTab.matches),
        const SizedBox(width: 14),
        tab(_t('العصي', 'Cues'), _StatsTab.cues),
        const SizedBox(width: 14),
        tab(_t('الإنجازات', 'Achievements'), _StatsTab.achievements),
      ],
    );
  }

  Widget _panel({required Widget child, EdgeInsets? padding, Color? border}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: border ?? Colors.white.withValues(alpha: 0.14),
              width: border == null ? 1.1 : 1.4,
            ),
          ),
          child: child,
        ),
      ),
    );
  }

  // ---- player strip --------------------------------------------------------

  Widget _playerStrip(PoolStatsPlayer p) {
    // Nothing to show yet reads as a dash, not as "0 / 0".
    final String progress = p.levelTo <= 0
        ? '—'
        : '${_comma(p.levelFrom)} / ${_comma(p.levelTo)}';
    final String rank = p.rankOf <= 0 ? '—' : '${p.rank} / ${p.rankOf}';
    return _panel(
      padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 16),
      child: Row(
        children: <Widget>[
          Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(
                colors: <Color>[Color(0xFF6D3FD8), Color(0xFF2A1650)],
              ),
              border: Border.all(color: _gold, width: 1.6),
            ),
            child: Text(
              p.initial,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 18),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${p.name} · ${_t('المستوى', 'Level')} ${p.level}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 300,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        height: 9,
                        color: Colors.white12,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FractionallySizedBox(
                            widthFactor: p.levelProgress,
                            child: Container(color: _gold),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    progress,
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.6),
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    '${p.levelPct}%',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Spacer(),
          _chip(Icons.military_tech_rounded, rank, _t('الترتيب', 'Rank')),
          const SizedBox(width: 14),
          _chip(
            Icons.emoji_events_rounded,
            _comma(p.trophies),
            _t('كؤوس', 'Trophies'),
          ),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF140D22).withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _gold.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: _gold, size: 26),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.55),
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ---- views ---------------------------------------------------------------

  Widget _view(PoolStatsCatalog catalog) {
    switch (_tab) {
      case _StatsTab.overview:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SizedBox(
              height: 292,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(width: 400, child: _hero(catalog)),
                  const SizedBox(width: 18),
                  Expanded(child: _cards(catalog)),
                  const SizedBox(width: 18),
                  SizedBox(width: 400, child: _favouriteCue(catalog)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Expanded(child: _matches(catalog)),
          ],
        );
      case _StatsTab.matches:
        return _matches(catalog, full: true);
      case _StatsTab.cues:
        return _favouriteCue(catalog, wide: true);
      case _StatsTab.achievements:
        return _achievements(catalog);
    }
  }

  /// The hero: win rate big, with matches/wins/losses under it. These four
  /// numbers live here and nowhere else on the overview.
  Widget _hero(PoolStatsCatalog catalog) {
    final PoolStatsTotals? t = catalog.totalsFor(_period);
    if (t == null) return _panel(child: const SizedBox.expand());
    Widget sub(String label, String value, Color color) => Expanded(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: TextStyle(
              color: color,
              fontSize: 27,
              fontWeight: FontWeight.w900,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
    return _panel(
      border: _gold.withValues(alpha: 0.55),
      padding: const EdgeInsets.fromLTRB(26, 22, 26, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            _t('نسبة الفوز', 'Win rate'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.65),
              fontSize: 17,
              fontWeight: FontWeight.w800,
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                '${t.winRatePct}%',
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 104,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
            ),
          ),
          Container(height: 1.2, color: Colors.white.withValues(alpha: 0.12)),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              sub(_t('الماتشات', 'Matches'), _comma(t.matches), Colors.white),
              sub(_t('الفوز', 'Wins'), _comma(t.wins), _violet),
              sub(
                _t('الخسارة', 'Losses'),
                _comma(t.losses),
                _softWhite.withValues(alpha: 0.55),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// The remaining four totals as readable cards, two by two.
  Widget _cards(PoolStatsCatalog catalog) {
    final PoolStatsTotals? t = catalog.totalsFor(_period);
    if (t == null) return const SizedBox.shrink();
    final List<(IconData, String, String)> cards = <(IconData, String, String)>[
      (
        Icons.local_fire_department_rounded,
        _t('أفضل سلسلة فوز', 'Best streak'),
        _comma(t.bestStreak),
      ),
      (
        Icons.sports_baseball_rounded,
        _t('الكرات المسددة', 'Balls potted'),
        _comma(t.ballsPotted),
      ),
      (Icons.gps_fixed_rounded, _t('الدقة', 'Accuracy'), '${t.accuracyPct}%'),
      (
        Icons.monetization_on_rounded,
        _t('العملات المكتسبة', 'Coins earned'),
        _comma(t.coinsEarned),
      ),
    ];
    Widget row(int start) => Expanded(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: _card(cards[start])),
          const SizedBox(width: 18),
          Expanded(child: _card(cards[start + 1])),
        ],
      ),
    );
    return Column(
      children: <Widget>[row(0), const SizedBox(height: 18), row(2)],
    );
  }

  Widget _card((IconData, String, String) card) {
    return _panel(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
      child: Row(
        children: <Widget>[
          Container(
            width: 54,
            height: 54,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: _violet.withValues(alpha: 0.22),
              border: Border.all(color: _violet.withValues(alpha: 0.6)),
            ),
            child: Icon(card.$1, color: _gold, size: 27),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  card.$3,
                  textDirection: TextDirection.ltr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  card.$2,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.62),
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _favouriteCue(PoolStatsCatalog catalog, {bool wide = false}) {
    final PoolStatsCue? cue = catalog.favouriteCue;
    return _panel(
      border: _gold.withValues(alpha: 0.5),
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                _t('العصا المفضلة', 'Favourite cue'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.65),
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const Spacer(),
              if (wide)
                GestureDetector(
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PoolCuesHubScreen(
                        myUid: widget.myUid,
                        myName: widget.myName,
                        currentLanguage: widget.currentLanguage,
                        isDarkMode: widget.isDarkMode,
                      ),
                    ),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: _violet.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _gold),
                    ),
                    child: Text(
                      _t('افتح العصي', 'Open cues'),
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (cue != null) ...<Widget>[
            Expanded(
              child: PoolCueGlyph(
                cue: cue.asCueEntry(),
                angle: -0.24,
                glow: true,
                thickness: 0.14,
              ),
            ),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    cue.name(widget.currentLanguage),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                _rarityBadge(cue.rarity),
                const SizedBox(width: 10),
                if (cue.equipped)
                  Text(
                    _t('مجهّزة', 'Equipped'),
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
              ],
            ),
          ] else
            Expanded(
              child: Center(
                child: Text(
                  _t('لسه مختارش عصا', 'No cue equipped yet'),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.45),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rarityBadge(PoolCueRarityTier tier) {
    final (Color rim, String ar, String en) = switch (tier) {
      PoolCueRarityTier.legendary => (
        const Color(0xFFFFD477),
        'أسطورية',
        'Legendary',
      ),
      PoolCueRarityTier.rare => (const Color(0xFFA175FF), 'نادرة', 'Rare'),
      PoolCueRarityTier.common => (const Color(0xFF9CA3AF), 'عادية', 'Common'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: rim.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: rim.withValues(alpha: 0.75)),
      ),
      child: Text(
        _t(ar, en),
        style: TextStyle(color: rim, fontSize: 14, fontWeight: FontWeight.w900),
      ),
    );
  }

  // ---- matches -------------------------------------------------------------

  Widget _matches(PoolStatsCatalog catalog, {bool full = false}) {
    final List<PoolMatchRow> rows = catalog.matchesFor(_period);
    final int total = catalog.totalsFor(_period)?.matches ?? 0;
    return _panel(
      padding: const EdgeInsets.fromLTRB(26, 18, 26, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                _t('آخر الماتشات', 'Last matches'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const Spacer(),
              if (!catalog.hasMatchDetail)
                Text(
                  _t(
                    'التفاصيل لسه مش على السيرفر',
                    'Detail is not on the server yet',
                  ),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.45),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (rows.isEmpty)
            Expanded(child: _noMatches())
          else ...<Widget>[
            Expanded(
              child: _matchList(rows, catalog.hasMatchDetail, compact: !full),
            ),
            // In the full tab the panel says how much of the period's list it
            // is showing, so a short list reads as a short list, not a
            // failed load.
            if (full && total > 0) ...<Widget>[
              const SizedBox(height: 8),
              _matchFooter(rows.length, total),
            ],
          ],
        ],
      ),
    );
  }

  /// Few rows stretch to fill the panel, so nothing floats above empty space.
  /// The full tab keeps one row height and scrolls inside the panel when the
  /// server sends more rows than fit; the overview is a summary and shows only
  /// the rows that fit whole, rather than squeezing all of them unreadable.
  Widget _matchList(
    List<PoolMatchRow> rows,
    bool hasDetail, {
    bool compact = false,
  }) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int shown = compact
            ? math.max(
                1,
                math.min(rows.length, (constraints.maxHeight / 40).floor()),
              )
            : rows.length;
        final double rowHeight = compact
            ? constraints.maxHeight / shown
            : math.max(58, constraints.maxHeight / rows.length);
        return SingleChildScrollView(
          child: Column(
            children: <Widget>[
              for (int i = 0; i < shown; i++)
                SizedBox(
                  height: rowHeight,
                  child: _matchRow(rows[i], hasDetail, divider: i != shown - 1),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _matchFooter(int shown, int total) {
    final String text = shown < total
        ? _t('آخر $shown من $total ماتش', 'Latest $shown of $total matches')
        : _t('$total ماتش', '$total matches');
    return Container(
      padding: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Colors.white.withValues(alpha: 0.1), width: 1),
        ),
      ),
      child: Row(
        children: <Widget>[
          Text(
            text,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _matchRow(PoolMatchRow m, bool hasDetail, {bool divider = false}) {
    final Color resultColor = m.won ? _violet : Colors.white24;
    return GestureDetector(
      onTap: hasDetail ? () => _openMatch(m) : null,
      child: Container(
        decoration: divider
            ? BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: Colors.white.withValues(alpha: 0.07),
                    width: 1,
                  ),
                ),
              )
            : null,
        child: Row(
          children: <Widget>[
            // Win is purple and lit; a loss is dark and faded. No green.
            Container(
              width: 84,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: m.won
                    ? _violet.withValues(alpha: 0.32)
                    : const Color(0xFF140D22).withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: resultColor, width: 1.2),
                boxShadow: m.won
                    ? <BoxShadow>[
                        BoxShadow(
                          color: _violet.withValues(alpha: 0.45),
                          blurRadius: 12,
                          spreadRadius: 0.5,
                        ),
                      ]
                    : null,
              ),
              child: Text(
                m.won ? _t('فوز', 'Win') : _t('خسارة', 'Loss'),
                style: TextStyle(
                  color: m.won ? Colors.white : Colors.white38,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Text(
                m.opponent,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: m.won ? Colors.white : Colors.white54,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              '${m.scoreFor} - ${m.scoreAgainst}',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: m.won ? _gold : Colors.white38,
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _noMatches() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _t('لسه ملعبتش أي ماتش', 'No matches yet'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 13),
              decoration: BoxDecoration(
                color: _violet.withValues(alpha: 0.32),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold, width: 1.4),
              ),
              child: Text(
                _t('العب دلوقتي', 'Play now'),
                style: const TextStyle(
                  color: _gold,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- achievements --------------------------------------------------------

  Widget _achievements(PoolStatsCatalog catalog) {
    if (catalog.achievements.isEmpty) {
      return _panel(
        child: Center(
          child: Text(
            _t('مفيش إنجازات لسه', 'No achievements yet'),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.6),
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final PoolAchievement a in catalog.achievements) ...<Widget>[
          Expanded(
            child: _panel(
              border: a.unlocked ? _gold.withValues(alpha: 0.6) : null,
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 60,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: a.unlocked
                          ? _gold.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.05),
                      border: Border.all(
                        color: a.unlocked
                            ? _gold
                            : Colors.white.withValues(alpha: 0.18),
                      ),
                    ),
                    child: Icon(
                      a.unlocked
                          ? Icons.workspace_premium_rounded
                          : Icons.lock_outline_rounded,
                      color: a.unlocked ? _gold : Colors.white24,
                      size: 30,
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          a.name(widget.currentLanguage),
                          style: TextStyle(
                            color: a.unlocked ? Colors.white : Colors.white60,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            height: 10,
                            color: Colors.white12,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FractionallySizedBox(
                                widthFactor: a.fraction,
                                child: Container(
                                  color: a.unlocked ? _gold : _violet,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 22),
                  Text(
                    '${a.progress} / ${a.target}',
                    textDirection: TextDirection.ltr,
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.65),
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text(
          _t(
            'الإنجازات مش على السيرفر لسه، دي أمثلة',
            'Achievements are not on the server yet, these are examples',
          ),
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.45),
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Future<void> _openMatch(PoolMatchRow m) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => Directionality(
        textDirection: widget.currentLanguage == 'English'
            ? TextDirection.ltr
            : TextDirection.rtl,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          padding: const EdgeInsets.fromLTRB(26, 22, 26, 26),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.16),
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                m.opponent,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '${m.won ? _t('فوز', 'Win') : _t('خسارة', 'Loss')} · ${m.scoreFor} - ${m.scoreAgainst}',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: m.won ? _violet : Colors.white54,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- loading / error -----------------------------------------------------

  Widget _errorState() {
    return _panel(
      child: Center(
        child: Text(
          _t(
            'مش قادرين نحمّل الإحصائيات ($_error)',
            'Cannot load the stats ($_error)',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.65),
            fontSize: 19,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget block() => _panel(child: const SizedBox.expand());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(height: 92, child: block()),
        const SizedBox(height: 16),
        SizedBox(height: 54, child: block()),
        const SizedBox(height: 16),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Expanded(flex: 2, child: block()),
              const SizedBox(width: 18),
              Expanded(flex: 3, child: block()),
              const SizedBox(width: 18),
              Expanded(flex: 2, child: block()),
            ],
          ),
        ),
      ],
    );
  }
}
