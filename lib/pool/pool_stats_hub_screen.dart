import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_cue_glyph.dart';
import 'pool_cues_catalog.dart';
import 'pool_cues_hub_screen.dart';
import 'pool_shell.dart';
import 'pool_stats_catalog.dart';

/// Hands the screen its numbers. The example catalog resolves on the next
/// microtask, so the skeleton is a real loading frame; a still passes a loader
/// that never completes to hold that frame.
typedef PoolStatsLoader = Future<PoolStatsCatalog> Function();

enum _StatsTab { overview, matches, cues, achievements }

/// Muse's stats screen (الإحصائيات), inside the hub chrome.
///
/// Every number on this screen is the server's: matches, wins, losses, win
/// rate, best streak, balls potted, accuracy, coins earned, rank, trophies,
/// level and level progress, per period. Nothing is counted from local history
/// and nothing is derived from another number on the screen, so a wrong total
/// is a server bug and not a screen bug. The period selector swaps the whole
/// set rather than recomputing it.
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
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);
  static const Color _skeletonFill = Color(0xFF1B1735);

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
    final PoolMetrics metrics = PoolMetrics.of(context);
    final bool ready = _catalog != null;
    return PoolScreenShell(
      metrics: metrics,
      hubChrome: true,
      hubCoins: 0,
      dark: widget.isDarkMode,
      title: _t('الإحصائيات', 'Stats'),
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
                _t('مش قادرين نحمّل الإحصائيات ($_error)', 'Cannot load the stats ($_error)'),
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          : _skeleton(),
    );
  }

  Widget _tabs(double ck) {
    Widget tab(String label, _StatsTab which) {
      final bool selected = _tab == which;
      return GestureDetector(
        key: ValueKey<String>('stats-tab-${which.name}'),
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

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 2 * ck),
      child: Row(
        children: <Widget>[
          tab(_t('نظرة عامة', 'Overview'), _StatsTab.overview),
          SizedBox(width: 6 * ck),
          tab(_t('الماتشات', 'Matches'), _StatsTab.matches),
          SizedBox(width: 6 * ck),
          tab(_t('العصي', 'Cues'), _StatsTab.cues),
          SizedBox(width: 6 * ck),
          tab(_t('الإنجازات', 'Achievements'), _StatsTab.achievements),
          const Spacer(),
          // Away from the logo, at the far end of the row, like the cues sort.
          PopupMenuButton<PoolStatsPeriod>(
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
                    _periodLabel(_period),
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
    final PoolStatsCatalog catalog = _catalog!;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _playerStrip(catalog.player),
          const SizedBox(height: 6),
          Expanded(child: _view(catalog)),
        ],
      ),
    );
  }

  Widget _view(PoolStatsCatalog catalog) {
    switch (_tab) {
      case _StatsTab.overview:
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _tiles(catalog),
                  const SizedBox(height: 6),
                  Expanded(child: _matches(catalog)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Muse's size: the match list is the main thing on this screen, so
            // the favourite-cue card gives it the width.
            Expanded(flex: 2, child: _favouriteCue(catalog)),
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

  Widget _playerStrip(PoolStatsPlayer p) {
    // Nothing to show yet reads as a dash, not as "0 / 0".
    final String progress =
        p.levelTo <= 0 ? '—' : '${_comma(p.levelFrom)} / ${_comma(p.levelTo)}';
    final String rank = p.rankOf <= 0 ? '—' : '${p.rank} / ${p.rankOf}';
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: _plate.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _violet.withValues(alpha: 0.45), width: 1.1),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(colors: <Color>[Color(0xFF6D3FD8), Color(0xFF2A1650)]),
              border: Border.all(color: _violet, width: 1.1),
            ),
            child: Text(
              p.initial,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(width: 8),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '${p.name} · ${_t('المستوى', 'Level')} ${p.level}',
                style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 3),
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 92,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        height: 4,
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
                  const SizedBox(width: 5),
                  Text(
                    progress,
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Colors.white54, fontSize: 8.5),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${p.levelPct}%',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: _gold, fontSize: 8.5, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ],
          ),
          const Spacer(),
          _chip(Icons.military_tech_rounded, rank, _t('الترتيب', 'Rank')),
          const SizedBox(width: 6),
          _chip(Icons.emoji_events_rounded, _comma(p.trophies), _t('كؤوس', 'Trophies')),
        ],
      ),
    );
  }

  Widget _chip(IconData icon, String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1735),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _edge, width: 1),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, color: _gold, size: 12),
          const SizedBox(width: 4),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(label, style: const TextStyle(color: Colors.white38, fontSize: 7.5)),
              Text(
                value,
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tiles(PoolStatsCatalog catalog) {
    final PoolStatsTotals? t = catalog.totalsFor(_period);
    if (t == null) return const SizedBox.shrink();
    final List<(String, String, String)> tiles = <(String, String, String)>[
      (_t('الماتشات', 'Matches'), _comma(t.matches), ''),
      (_t('الفوز', 'Wins'), _comma(t.wins), ''),
      (_t('الخسارة', 'Losses'), _comma(t.losses), ''),
      (_t('نسبة الفوز', 'Win rate'), '${t.winRatePct}%', '%'),
      (_t('أفضل سلسلة فوز', 'Best streak'), _comma(t.bestStreak), ''),
      (_t('الكرات المسددة', 'Balls potted'), _comma(t.ballsPotted), ''),
      (_t('الدقة', 'Accuracy'), '${t.accuracyPct}%', '%'),
      (_t('العملات المكتسبة', 'Coins earned'), _comma(t.coinsEarned), ''),
    ];
    Widget row(int start) => Expanded(
          child: Row(
            children: <Widget>[
              for (int i = start; i < start + 4; i++) ...<Widget>[
                Expanded(child: _tile(tiles[i].$1, tiles[i].$2, tiles[i].$3)),
                if (i != start + 3) const SizedBox(width: 6),
              ],
            ],
          ),
        );
    return SizedBox(
      height: 58,
      child: Column(
        children: <Widget>[
          Expanded(child: row(0)),
          const SizedBox(height: 6),
          Expanded(child: row(4)),
        ],
      ),
    );
  }

  Widget _tile(String label, String value, String suffix) {
    // One line per tile: the label and its number share the row, which is what
    // lets eight tiles fit in two rows inside a phone held sideways.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: _plate,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: _edge, width: 1),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 8),
            ),
          ),
          const SizedBox(width: 3),
          Text(
            value,
            textDirection: TextDirection.ltr,
            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w900),
          ),
        ],
      ),
    );
  }

  Widget _favouriteCue(PoolStatsCatalog catalog, {bool wide = false}) {
    final PoolStatsCue? cue = catalog.favouriteCue;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: _plate,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _gold.withValues(alpha: 0.55), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                _t('العصا المفضلة', 'Favourite cue'),
                style: const TextStyle(color: Colors.white54, fontSize: 8.5, fontWeight: FontWeight.w700),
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
                  child: Text(
                    _t('افتح العصي', 'Open cues'),
                    style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800),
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
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
                _rarityBadge(cue.rarity),
                const SizedBox(width: 5),
                if (cue.equipped)
                  Text(
                    _t('مجهّزة', 'Equipped'),
                    style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800),
                  ),
              ],
            ),
          ] else
            Expanded(
              child: Center(
                child: Text(
                  _t('لسه مختارش عصا', 'No cue equipped yet'),
                  style: const TextStyle(color: Colors.white38, fontSize: 9.5),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rarityBadge(PoolCueRarityTier tier) {
    final (Color rim, String ar, String en) = switch (tier) {
      PoolCueRarityTier.legendary => (const Color(0xFFF6C453), 'أسطورية', 'Legendary'),
      PoolCueRarityTier.rare => (const Color(0xFFA175FF), 'نادرة', 'Rare'),
      PoolCueRarityTier.common => (const Color(0xFF9CA3AF), 'عادية', 'Common'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: rim.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: rim.withValues(alpha: 0.75), width: 0.8),
      ),
      child: Text(
        _t(ar, en),
        style: TextStyle(color: rim, fontSize: 7, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _matches(PoolStatsCatalog catalog, {bool full = false}) {
    final List<PoolMatchRow> rows = catalog.matchesFor(_period);
    final int total = catalog.totalsFor(_period)?.matches ?? 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(9, 4, 9, 4),
      decoration: BoxDecoration(
        color: _plate,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _edge, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                _t('آخر الماتشات', 'Last matches'),
                style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.w800),
              ),
              const Spacer(),
              if (!catalog.hasMatchDetail)
                Text(
                  _t('التفاصيل لسه مش على السيرفر', 'Detail is not on the server yet'),
                  style: const TextStyle(color: Colors.white38, fontSize: 7.5),
                ),
            ],
          ),
          const SizedBox(height: 2),
          if (rows.isEmpty)
            Expanded(child: _noMatches())
          else ...<Widget>[
            Expanded(child: _matchList(rows, catalog.hasMatchDetail, compact: !full)),
            // In the full tab the panel says how much of the period's list it is
            // showing, so a short list reads as a short list, not a failed load.
            if (full && total > 0) ...<Widget>[
              const SizedBox(height: 2),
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
  Widget _matchList(List<PoolMatchRow> rows, bool hasDetail, {bool compact = false}) {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int shown = compact
            ? math.max(1, math.min(rows.length, (constraints.maxHeight / 16).floor()))
            : rows.length;
        final double rowHeight = compact
            ? constraints.maxHeight / shown
            : math.max(22, constraints.maxHeight / rows.length);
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
      padding: const EdgeInsets.only(top: 3),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.08), width: 0.7)),
      ),
      child: Row(
        children: <Widget>[
          Text(
            text,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.55), fontSize: 8.5),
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
                  bottom: BorderSide(color: Colors.white.withValues(alpha: 0.06), width: 0.7),
                ),
              )
            : null,
        padding: const EdgeInsets.symmetric(vertical: 0.5),
        child: Row(
          children: <Widget>[
            // Win is purple and lit; a loss is dark and faded. No green.
            Container(
              width: 42,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(vertical: 1),
              decoration: BoxDecoration(
                color: m.won ? _violet.withValues(alpha: 0.30) : const Color(0xFF1B1735),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: resultColor, width: 1),
                boxShadow: m.won
                    ? <BoxShadow>[
                        BoxShadow(color: _violet.withValues(alpha: 0.45), blurRadius: 8, spreadRadius: 0.5),
                      ]
                    : null,
              ),
              child: Text(
                m.won ? _t('فوز', 'Win') : _t('خسارة', 'Loss'),
                style: TextStyle(
                  color: m.won ? Colors.white : Colors.white38,
                  fontSize: 7.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                m.opponent,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: m.won ? Colors.white : Colors.white54,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Text(
              '${m.scoreFor} - ${m.scoreAgainst}',
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: m.won ? Colors.white : Colors.white38,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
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
            style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 5),
          GestureDetector(
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF241C46),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold, width: 1.1),
              ),
              child: Text(
                _t('العب دلوقتي', 'Play now'),
                style: const TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _achievements(PoolStatsCatalog catalog) {
    if (catalog.achievements.isEmpty) {
      return Center(
        child: Text(
          _t('مفيش إنجازات لسه', 'No achievements yet'),
          style: const TextStyle(color: Colors.white54, fontSize: 11),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        for (final PoolAchievement a in catalog.achievements) ...<Widget>[
          Expanded(
            child: Container(
              margin: const EdgeInsets.only(bottom: 5),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _plate,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: a.unlocked ? _gold : _edge, width: a.unlocked ? 1.3 : 1),
              ),
              child: Row(
                children: <Widget>[
                  Icon(
                    a.unlocked ? Icons.workspace_premium_rounded : Icons.lock_outline_rounded,
                    color: a.unlocked ? _gold : Colors.white24,
                    size: 14,
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        Text(
                          a.name(widget.currentLanguage),
                          style: TextStyle(
                            color: a.unlocked ? Colors.white : Colors.white60,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: Container(
                            height: 4,
                            color: Colors.white12,
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: FractionallySizedBox(
                                widthFactor: a.fraction,
                                child: Container(color: a.unlocked ? _gold : _violet),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${a.progress} / ${a.target}',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(color: Colors.white54, fontSize: 9),
                  ),
                ],
              ),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(
            _t('الإنجازات مش على السيرفر لسه، دي أمثلة',
                'Achievements are not on the server yet, these are examples'),
            style: const TextStyle(color: Colors.white38, fontSize: 8),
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
        textDirection:
            widget.currentLanguage == 'English' ? TextDirection.ltr : TextDirection.rtl,
        child: Container(
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          decoration: BoxDecoration(
            color: _plate,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _edge, width: 1.2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                m.opponent,
                style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                '${m.won ? _t('فوز', 'Win') : _t('خسارة', 'Loss')} · ${m.scoreFor} - ${m.scoreAgainst}',
                textDirection: TextDirection.ltr,
                style: TextStyle(
                  color: m.won ? _violet : Colors.white54,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget block() => Container(
          decoration: BoxDecoration(
            color: _skeletonFill,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF262044), width: 1),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(height: 40, child: block()),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              children: <Widget>[
                Expanded(
                  flex: 5,
                  child: Column(
                    children: <Widget>[
                      SizedBox(height: 62, child: block()),
                      const SizedBox(height: 6),
                      Expanded(child: block()),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(flex: 3, child: block()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
