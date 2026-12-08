import 'dart:async';

import 'package:flutter/material.dart';

import 'pool_duel_screen.dart';
import 'pool_missions_catalog.dart';
import 'pool_shell.dart';

/// Hands the screen the day's missions. Nothing on this screen writes a coin:
/// the claim is a server decision, and until the server has an endpoint the
/// claim button only says so.
typedef PoolMissionsLoader = Future<PoolMissionsCatalog> Function();

/// Muse's daily missions screen (المهام اليومية), inside the hub chrome.
///
/// Every number is the server's: the completion count, the four missions and
/// their counters, the rewards, the all-three bonus and the instant the day
/// resets. The countdown starts from the server's own clock and runs locally,
/// so a wrong device clock cannot buy a new day.
///
/// The claim button is deliberately inert. Crediting coins from the client is
/// the one thing this screen must never do, so a tap explains that the claim is
/// verified on the server and changes nothing on screen.
class PoolMissionsHubScreen extends StatefulWidget {
  const PoolMissionsHubScreen({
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
  final PoolMissionsLoader? loader;

  @override
  State<PoolMissionsHubScreen> createState() => _PoolMissionsHubScreenState();
}

class _PoolMissionsHubScreenState extends State<PoolMissionsHubScreen> {
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);
  static const Color _skeletonFill = Color(0xFF1B1735);
  static const Color _goldInk = Color(0xFF241A05);

  PoolMissionsCatalog? _catalog;
  String? _error;
  Duration? _remaining;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final PoolMissionsCatalog catalog =
          await (widget.loader ?? () async => PoolMissionsCatalog.example())();
      if (!mounted) return;
      setState(() => _catalog = catalog);
      _startClock(catalog);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  /// The reset instant is the server's. The screen starts from the gap between
  /// the server's clock and that instant, then counts down on its own; it never
  /// asks the device what day it is.
  void _startClock(PoolMissionsCatalog catalog) {
    _remaining = catalog.untilReset;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final Duration next = (_remaining ?? Duration.zero) - const Duration(seconds: 1);
      setState(() => _remaining = next.isNegative ? Duration.zero : next);
    });
  }

  String _t(String ar, String en) =>
      widget.currentLanguage == 'English' ? en : ar;

  String _hms(Duration d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  String _comma(int n) {
    final String s = n.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  // ---- chrome --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    final PoolMissionsCatalog? catalog = _catalog;
    final bool ready = catalog != null;
    return PoolScreenShell(
      metrics: metrics,
      hubChrome: true,
      hubCoins: 0,
      dark: widget.isDarkMode,
      title: _t('المهام اليومية', 'Daily missions'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      hubMissionsDone: catalog?.completed ?? 0,
      hubMissionsTotal: catalog?.total ?? 0,
      chromeStripBuilder: ready ? (double ck) => _titleBand(catalog) : null,
      chromeBodyBuilder: ready ? (double ck) => _body(catalog) : null,
      child: _error != null
          ? Center(
              child: Text(
                _t('مش قادرين نحمّل المهام ($_error)', 'Cannot load the missions ($_error)'),
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
            )
          : _skeleton(),
    );
  }

  Widget _titleBand(PoolMissionsCatalog catalog) {
    final Duration left = _remaining ?? catalog.untilReset;
    return Row(
      children: <Widget>[
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _t('المهام اليومية', 'Daily missions'),
              style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 2),
            Text(
              _t('خلّص مهامك كل يوم واكسب كوينز', 'Finish your missions every day and earn coins'),
              style: const TextStyle(color: Colors.white54, fontSize: 8.5),
            ),
          ],
        ),
        const Spacer(),
        // Away from the logo, at the far end of the band, like the stats
        // period and the cues sort.
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
          decoration: BoxDecoration(
            color: const Color(0xFF1F1733),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _gold, width: 1.1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.timer_outlined, color: _gold, size: 11),
              const SizedBox(width: 4),
              Text(
                _t('بتتجدّد بعد:', 'Resets in:'),
                style: const TextStyle(color: Colors.white60, fontSize: 9),
              ),
              const SizedBox(width: 4),
              Text(
                _hms(left),
                textDirection: TextDirection.ltr,
                style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.15, fontWeight: FontWeight.w800),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---- body ----------------------------------------------------------------

  Widget _body(PoolMissionsCatalog catalog) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (catalog.total > 0) ...<Widget>[
            _progressRow(catalog),
            const SizedBox(height: 5),
          ],
          Expanded(
            child: catalog.isEmpty
                ? _emptyState()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (int i = 0; i < catalog.missions.length; i++) ...<Widget>[
                        Expanded(child: _missionRow(catalog.missions[i])),
                        if (i != catalog.missions.length - 1) const SizedBox(height: 4),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _progressRow(PoolMissionsCatalog catalog) {
    final double fraction =
        catalog.total <= 0 ? 0 : (catalog.completed / catalog.total).clamp(0.0, 1.0);
    return Row(
      children: <Widget>[
        Text(
          '${catalog.completed}',
          textDirection: TextDirection.ltr,
          style: const TextStyle(color: _gold, fontSize: 12.5, fontWeight: FontWeight.w900),
        ),
        const SizedBox(width: 3),
        Text(
          _t('من ${catalog.total} مهام', 'of ${catalog.total} missions'),
          style: const TextStyle(color: Colors.white70, fontSize: 10.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 130,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: Container(
              height: 5,
              color: Colors.white12,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FractionallySizedBox(
                  widthFactor: fraction,
                  child: Container(color: _violet),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        _completionChip(catalog),
        const Spacer(),
      ],
    );
  }

  /// The all-three bonus. Dim and locked until the server says all three are
  /// done; the screen does not decide that from the rows.
  Widget _completionChip(PoolMissionsCatalog catalog) {
    final bool open = catalog.completionUnlocked;
    return Opacity(
      opacity: open ? 1 : 0.45,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
        decoration: BoxDecoration(
          color: const Color(0xFF1F1733),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: _gold.withValues(alpha: open ? 1 : 0.5), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              open ? Icons.emoji_events_rounded : Icons.lock_outline_rounded,
              color: _gold,
              size: 11,
            ),
            const SizedBox(width: 4),
            Text(
              _t(
                'مكافأة إتمام الكل: ${_comma(catalog.completionRewardCoins)} عملة',
                'All-three bonus: ${_comma(catalog.completionRewardCoins)} coins',
              ),
              style: const TextStyle(color: _gold, fontSize: 8.5, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      ),
    );
  }

  Widget _missionRow(PoolMission m) {
    final bool gold = m.isGold;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
      decoration: BoxDecoration(
        color: _plate,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: gold ? _gold.withValues(alpha: 0.8) : _edge,
          width: gold ? 1.2 : 1,
        ),
      ),
      child: Row(
        children: <Widget>[
          _iconCircle(m),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        m.title(widget.currentLanguage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${m.progress}/${m.target}',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: gold ? _gold : Colors.white54,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
                Text(
                  m.description(widget.currentLanguage),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white38, fontSize: 7.5, height: 1.15),
                ),
                const SizedBox(height: 2),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: Container(
                    height: 3.5,
                    color: Colors.white12,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FractionallySizedBox(
                        widthFactor: m.fraction,
                        child: Container(color: gold ? _gold : _violet),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _rewardChip(m),
          const SizedBox(width: 8),
          _action(m),
        ],
      ),
    );
  }

  Widget _iconCircle(PoolMission m) {
    final bool gold = m.isGold;
    final IconData icon = switch (m.kind) {
      PoolMissionKind.playMatches => Icons.sports_esports_rounded,
      PoolMissionKind.winMatches => Icons.emoji_events_rounded,
      PoolMissionKind.potBalls => Icons.sports_baseball_rounded,
      PoolMissionKind.openDays => Icons.calendar_month_rounded,
    };
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: gold
            ? const LinearGradient(colors: <Color>[Color(0xFFF6C453), Color(0xFF8A5B12)])
            : const LinearGradient(colors: <Color>[Color(0xFF6D3FD8), Color(0xFF2A1650)]),
        border: Border.all(color: gold ? _gold : _violet, width: 1.1),
      ),
      child: Icon(icon, size: 16, color: gold ? _goldInk : Colors.white),
    );
  }

  Widget _rewardChip(PoolMission m) {
    final bool gold = m.isGold;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2.5),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1735),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: gold ? _gold.withValues(alpha: 0.7) : _edge, width: 1),
      ),
      child: Text(
        _t('+${_comma(m.rewardCoins)} عملة', '+${_comma(m.rewardCoins)} coins'),
        style: TextStyle(
          color: gold ? _gold : Colors.white70,
          fontSize: 8,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _action(PoolMission m) {
    switch (m.state) {
      case PoolMissionState.playing:
        return GestureDetector(
          key: ValueKey<String>('mission-play-${m.id}'),
          onTap: _play,
          child: Container(
            width: 62,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFF241C46),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _violet, width: 1.2),
            ),
            child: Text(
              _t('العب', 'Play'),
              style: const TextStyle(color: Colors.white, fontSize: 9.5, fontWeight: FontWeight.w800),
            ),
          ),
        );
      case PoolMissionState.claimable:
        // Inert on purpose: the coins are the server's to add.
        return GestureDetector(
          key: ValueKey<String>('mission-claim-${m.id}'),
          onTap: () => _explainClaim(m),
          child: Container(
            width: 74,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _gold,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              _t('استلم +${_comma(m.rewardCoins)}', 'Claim +${_comma(m.rewardCoins)}'),
              style: const TextStyle(color: _goldInk, fontSize: 9.5, fontWeight: FontWeight.w900),
            ),
          ),
        );
      case PoolMissionState.claimed:
        return SizedBox(
          width: 74,
          child: Text(
            _t('تم الاستلام ✓', 'Claimed ✓'),
            textAlign: TextAlign.center,
            style: const TextStyle(color: _gold, fontSize: 9, fontWeight: FontWeight.w800),
          ),
        );
      case PoolMissionState.tomorrow:
        return SizedBox(
          width: 62,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Container(
                width: 62,
                height: 21,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFF1B1735),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white12, width: 1),
                ),
                child: Text(
                  _t('غداً', 'Tomorrow'),
                  style: const TextStyle(color: Colors.white38, fontSize: 9, fontWeight: FontWeight.w800),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                _t('هتكمل بكره', 'Continues tomorrow'),
                style: const TextStyle(color: Colors.white24, fontSize: 7, height: 1.0),
              ),
            ],
          ),
        );
    }
  }

  Widget _emptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.playlist_remove_rounded, color: Colors.white24, size: 26),
          const SizedBox(height: 5),
          Text(
            _t('مفيش مهام النهارده', 'No missions today'),
            style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 3),
          Text(
            _t('المهام الجديدة بتنزل كل يوم الساعة 12 بالليل',
                'New missions arrive every day at midnight'),
            style: const TextStyle(color: Colors.white38, fontSize: 8.5),
          ),
          const SizedBox(height: 7),
          GestureDetector(
            key: const ValueKey<String>('missions-empty-play'),
            onTap: _play,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
              decoration: BoxDecoration(
                color: const Color(0xFF241C46),
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: _gold, width: 1.1),
              ),
              child: Text(
                _t('العب ماتش', 'Play a match'),
                style: const TextStyle(color: _gold, fontSize: 10, fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeleton() {
    Widget block(double width) => Container(
          width: width,
          height: 16,
          decoration: BoxDecoration(
            color: _skeletonFill,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFF262044), width: 1),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              block(150),
              const Spacer(),
              block(210),
            ],
          ),
          const SizedBox(height: 6),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(child: _SkeletonRow()),
                SizedBox(height: 5),
                Expanded(child: _SkeletonRow()),
                SizedBox(height: 5),
                Expanded(child: _SkeletonRow()),
                SizedBox(height: 5),
                Expanded(child: _SkeletonRow()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// The match the hub's 1v1 destination opens. The missions screen has no
  /// route of its own, so it goes where the hub's play button goes.
  void _play() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PoolDuelScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  /// No coins move here. The claim belongs to the server, and until it has an
  /// endpoint the honest thing to show is that sentence.
  Future<void> _explainClaim(PoolMission m) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => Directionality(
        textDirection:
            widget.currentLanguage == 'English' ? TextDirection.ltr : TextDirection.rtl,
        child: Container(
          key: const ValueKey<String>('mission-claim-note'),
          margin: const EdgeInsets.fromLTRB(10, 0, 10, 10),
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: _plate,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _gold.withValues(alpha: 0.7), width: 1.2),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                _t('الاستلام بيتأكد من السيرفر', 'The claim is verified on the server'),
                style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w900),
              ),
              const SizedBox(height: 6),
              Text(
                _t(
                  '${m.title(widget.currentLanguage)} · +${_comma(m.rewardCoins)} عملة',
                  '${m.title(widget.currentLanguage)} · +${_comma(m.rewardCoins)} coins',
                ),
                style: const TextStyle(color: _gold, fontSize: 10.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 6),
              Text(
                _t(
                  'الكوينز بتتضاف من السيرفر بس. الشاشة دي مش بتضيف حاجة، والصف بيتغيّر لما السيرفر يرجع يقول إن المهمة استلمت.',
                  'Coins are added by the server only. This screen adds nothing; the row changes when the server says the mission was claimed.',
                ),
                style: const TextStyle(color: Colors.white60, fontSize: 9.5, height: 1.5),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: GestureDetector(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF241C46),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _edge, width: 1.1),
                    ),
                    child: Text(
                      _t('تمام', 'Got it'),
                      style: const TextStyle(color: Colors.white70, fontSize: 10, fontWeight: FontWeight.w800),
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

/// One grey row of the loading state. It carries the row's anatomy (the icon
/// circle, the two lines, the bar, the reward block and the button) so the jump
/// from skeleton to content is a fade rather than a relayout.
class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow();

  @override
  Widget build(BuildContext context) {
    const Color grey = Color(0xFF262044);
    Widget block(double width, double height, {double radius = 4}) => Container(
          width: width,
          height: height,
          decoration: BoxDecoration(color: grey, borderRadius: BorderRadius.circular(radius)),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
      decoration: BoxDecoration(
        color: const Color(0xFF1B1735),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: grey, width: 1),
      ),
      child: Row(
        children: <Widget>[
          block(30, 30, radius: 15),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                block(double.infinity, 7),
                const SizedBox(height: 4),
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: 0.55,
                  child: block(double.infinity, 5),
                ),
                const SizedBox(height: 4),
                block(double.infinity, 3.5),
              ],
            ),
          ),
          const SizedBox(width: 10),
          block(50, 14, radius: 7),
          const SizedBox(width: 8),
          block(62, 22, radius: 11),
        ],
      ),
    );
  }
}
