import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'pool_venues_screen.dart';
import 'pool_landscape.dart';
import 'pool_missions_catalog.dart';

/// Hands the screen the day's missions. Nothing on this screen writes a coin:
/// the claim is a server decision, and until the server has an endpoint the
/// claim button only says so.
typedef PoolMissionsLoader = Future<PoolMissionsCatalog> Function();

/// Daily missions (المهام اليومية), redesigned in the Hub identity.
///
/// Every number is the server's: the completion count, the missions and
/// their counters, the rewards, the all-three bonus and the instant the day
/// resets. The countdown starts from the server's own clock and runs locally,
/// so a wrong device clock cannot buy a new day. The claim button is
/// deliberately inert — crediting coins from the client is the one thing
/// this screen must never do.
class PoolMissionsHubScreen extends StatefulWidget {
  const PoolMissionsHubScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.loader,
    this.debugSeeded = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final PoolMissionsLoader? loader;

  /// Render/test seam: use the example catalog.
  final bool debugSeeded;

  @override
  State<PoolMissionsHubScreen> createState() => _PoolMissionsHubScreenState();
}

class _PoolMissionsHubScreenState extends State<PoolMissionsHubScreen> {
  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _softWhite = Color(0xFFF3EFFF);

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
      final PoolMissionsCatalog catalog = await (widget.loader ??
          () async => PoolMissionsCatalog.example())();
      if (!mounted) return;
      setState(() => _catalog = catalog);
      _startClock(catalog);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  void _startClock(PoolMissionsCatalog catalog) {
    _remaining = catalog.untilReset;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final Duration next =
          (_remaining ?? Duration.zero) - const Duration(seconds: 1);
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

  @override
  Widget build(BuildContext context) {
    final PoolMissionsCatalog? catalog = _catalog;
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
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(44, 34, 44, 34),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      _header(catalog),
                      const SizedBox(height: 26),
                      Expanded(
                        child: _error != null
                            ? _errorState()
                            : catalog == null
                                ? _skeleton()
                                : catalog.isEmpty
                                    ? _emptyState()
                                    : _body(catalog),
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

  Widget _header(PoolMissionsCatalog? catalog) {
    final Duration? left =
        catalog == null ? null : (_remaining ?? catalog.untilReset);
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
              'DAILY MISSIONS',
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
              _t('المهام اليومية — خلّص مهامك كل يوم واكسب كوينز',
                  'Finish your missions every day and earn coins'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.65),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const Spacer(),
        if (left != null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22).withValues(alpha: 0.7),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold.withValues(alpha: 0.65)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(Icons.timer_rounded, color: _gold, size: 22),
                const SizedBox(width: 10),
                Text(
                  _t('بتتجدّد بعد', 'Resets in'),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.7),
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  _hms(left),
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(24),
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

  Widget _body(PoolMissionsCatalog catalog) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(width: 400, child: _summary(catalog)),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < catalog.missions.length; i++) ...<Widget>[
                Expanded(child: _missionRow(catalog.missions[i])),
                if (i != catalog.missions.length - 1)
                  const SizedBox(height: 16),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _summary(PoolMissionsCatalog catalog) {
    final double fraction = catalog.total <= 0
        ? 0
        : (catalog.completed / catalog.total).clamp(0.0, 1.0);
    final bool open = catalog.completionUnlocked;
    final bool claimed = catalog.completionClaimed;
    return _panel(
      padding: const EdgeInsets.fromLTRB(30, 30, 30, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Image.asset('assets/hub/live_missions.png',
                width: 110, height: 110),
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                '${catalog.completed}',
                style: const TextStyle(
                  color: _gold,
                  fontSize: 56,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  ' / ${catalog.total}',
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.6),
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _t('مهام خلصت النهاردة', 'missions done today'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.65),
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 20),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 12,
              backgroundColor: Colors.white.withValues(alpha: 0.10),
              valueColor: const AlwaysStoppedAnimation<Color>(_gold),
            ),
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: open ? 0.14 : 0.06),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: _gold.withValues(alpha: open ? 0.9 : 0.45),
                width: open ? 1.8 : 1.1,
              ),
            ),
            child: Column(
              children: <Widget>[
                Opacity(
                  opacity: open ? 1 : 0.55,
                  child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.asset('assets/pool/real_chest.png', width: 120, height: 120, fit: BoxFit.cover)),
                ),
                const SizedBox(height: 14),
                Text(
                  _t('مكافأة إتمام الكل', 'All-three bonus'),
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 17,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.asset('assets/pool/real_coins.png',
                          width: 38, height: 38, fit: BoxFit.cover),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '+${_comma(catalog.completionRewardCoins)}',
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  claimed
                      ? _t('استلمتها ✓', 'Claimed ✓')
                      : open
                          ? _t('مفتوحة — الاستلام من السيرفر',
                              'Unlocked — credited by the server')
                          : _t('مقفولة لحد ما تخلّص الكل',
                              'Locked until you finish all'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: open
                        ? _gold
                        : _softWhite.withValues(alpha: 0.55),
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _kindAsset(PoolMissionKind kind) => switch (kind) {
        PoolMissionKind.playMatches => 'assets/pool/ic_8ball.png',
        PoolMissionKind.winMatches => 'assets/hub/hub_cuprun.png',
        PoolMissionKind.potBalls => 'assets/hub/practice_cue.png',
        PoolMissionKind.openDays => 'assets/hub/live_missions.png',
      };

  Widget _missionRow(PoolMission m) {
    final bool gold = m.isGold;
    final bool tomorrow = m.state == PoolMissionState.tomorrow;
    return Opacity(
      opacity: tomorrow ? 0.72 : 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
          child: Container(
            padding: const EdgeInsets.fromLTRB(26, 18, 26, 18),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22)
                  .withValues(alpha: gold ? 0.55 : 0.42),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: gold
                    ? _gold.withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.14),
                width: gold ? 1.8 : 1,
              ),
            ),
            child: Row(
              children: <Widget>[
                Container(
                  width: 92,
                  height: 92,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF140D22).withValues(alpha: 0.7),
                    border: Border.all(
                      color: gold
                          ? _gold
                          : _violet.withValues(alpha: 0.65),
                      width: 1.4,
                    ),
                  ),
                  child: Image.asset(_kindAsset(m.kind), fit: BoxFit.contain),
                ),
                const SizedBox(width: 24),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              m.title(widget.currentLanguage),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _softWhite,
                                fontSize: 24,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Text(
                            '${m.progress}/${m.target}',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: gold
                                  ? _gold
                                  : _softWhite.withValues(alpha: 0.65),
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Text(
                        m.description(widget.currentLanguage),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.6),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 14),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: m.fraction,
                          minHeight: 10,
                          backgroundColor:
                              Colors.white.withValues(alpha: 0.10),
                          valueColor: AlwaysStoppedAnimation<Color>(
                              gold ? _gold : _violet),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 26),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF140D22).withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: gold
                          ? _gold.withValues(alpha: 0.8)
                          : Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: Image.asset('assets/pool/real_coins.png',
                            width: 40, height: 40, fit: BoxFit.cover),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '+${_comma(m.rewardCoins)}',
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: gold ? _gold : _softWhite,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                SizedBox(width: 190, child: _action(m)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _action(PoolMission m) {
    switch (m.state) {
      case PoolMissionState.playing:
        return FilledButton(
          key: ValueKey<String>('mission-play-${m.id}'),
          onPressed: _play,
          style: FilledButton.styleFrom(
            backgroundColor: _violet,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 17),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
          child: Text(
            _t('العب', 'Play'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      case PoolMissionState.claimable:
        return FilledButton(
          key: ValueKey<String>('mission-claim-${m.id}'),
          onPressed: () => _explainClaim(m),
          style: FilledButton.styleFrom(
            backgroundColor: _gold,
            foregroundColor: const Color(0xFF201600),
            padding: const EdgeInsets.symmetric(vertical: 17),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
          ),
          child: Text(
            _t('استلم +${_comma(m.rewardCoins)}',
                'Claim +${_comma(m.rewardCoins)}'),
            style: const TextStyle(
              fontFamily: 'Cairo',
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        );
      case PoolMissionState.claimed:
        return Text(
          _t('تم الاستلام ✓', 'Claimed ✓'),
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: _gold,
            fontSize: 17,
            fontWeight: FontWeight.w900,
          ),
        );
      case PoolMissionState.tomorrow:
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(vertical: 13),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: const Color(0xFF140D22).withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(13),
                border:
                    Border.all(color: Colors.white.withValues(alpha: 0.16)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(Icons.lock_rounded,
                      size: 18, color: _softWhite.withValues(alpha: 0.5)),
                  const SizedBox(width: 8),
                  Text(
                    _t('غداً', 'Tomorrow'),
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.55),
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _t('هتكمل بكره', 'Continues tomorrow'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.45),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        );
    }
  }

  Widget _emptyState() {
    return _panel(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset('assets/hub/live_missions.png',
                width: 120, height: 120),
            const SizedBox(height: 24),
            Text(
              _t('مفيش مهام النهارده', 'No missions today'),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 28,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _t('المهام الجديدة بتنزل كل يوم',
                  'New missions arrive every day'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 28),
            FilledButton(
              key: const ValueKey<String>('missions-empty-play'),
              onPressed: _play,
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF201600),
                padding:
                    const EdgeInsets.symmetric(horizontal: 40, vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              child: Text(
                _t('العب ماتش', 'Play a match'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _errorState() {
    return _panel(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.cloud_off_rounded,
                color: _softWhite.withValues(alpha: 0.5), size: 64),
            const SizedBox(height: 20),
            Text(
              _t('مش قادرين نحمّل المهام', 'Cannot load the missions'),
              style: const TextStyle(
                color: _softWhite,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '$_error',
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.55),
                fontSize: 14,
              ),
            ),
          ],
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
          width: 400,
          child: _panel(
            child: Column(
              children: <Widget>[
                bar(110, 110),
                const SizedBox(height: 30),
                bar(160, 40),
                const SizedBox(height: 20),
                bar(double.infinity, 12),
                const Spacer(),
                bar(double.infinity, 180),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (int i = 0; i < 4; i++) ...<Widget>[
                Expanded(
                  child: _panel(
                    child: Row(
                      children: <Widget>[
                        bar(92, 92),
                        const SizedBox(width: 24),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              bar(double.infinity, 22),
                              const SizedBox(height: 12),
                              bar(double.infinity, 10),
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        bar(190, 54),
                      ],
                    ),
                  ),
                ),
                if (i != 3) const SizedBox(height: 16),
              ],
            ],
          ),
        ),
      ],
    );
  }

  void _play() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PoolVenuesScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        ),
      ),
    );
  }

  /// No coins move here. The claim belongs to the server, and until it has
  /// an endpoint the honest thing to show is that sentence.
  Future<void> _explainClaim(PoolMission m) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => Directionality(
        textDirection: widget.currentLanguage == 'English'
            ? TextDirection.ltr
            : TextDirection.rtl,
        child: AlertDialog(
          key: const ValueKey<String>('mission-claim-note'),
          backgroundColor: const Color(0xFF1A1028),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(color: _gold.withValues(alpha: 0.7)),
          ),
          title: Text(
            _t('الاستلام بيتأكد من السيرفر',
                'The claim is verified on the server'),
            style: const TextStyle(
              color: _softWhite,
              fontSize: 20,
              fontWeight: FontWeight.w900,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _t(
                  '${m.title(widget.currentLanguage)} · +${_comma(m.rewardCoins)} عملة',
                  '${m.title(widget.currentLanguage)} · +${_comma(m.rewardCoins)} coins',
                ),
                style: const TextStyle(
                  color: _gold,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _t(
                  'الكوينز بتتضاف من السيرفر بس. الشاشة دي مش بتضيف حاجة، والصف بيتغيّر لما السيرفر يرجع يقول إن المهمة استلمت.',
                  'Coins are added by the server only. This screen adds nothing; the row changes when the server says the mission was claimed.',
                ),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.7),
                  fontSize: 15,
                  height: 1.5,
                ),
              ),
            ],
          ),
          actions: <Widget>[
            FilledButton(
              onPressed: () => Navigator.of(context).maybePop(),
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                _t('تمام', 'Got it'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
