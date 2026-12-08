import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';
import 'pool_shell.dart';
import 'pool_tournament_catalog.dart';
import 'pool_wallet.dart';

/// Hands the screen its list. The default loader asks the server first and
/// falls back to the offline preview; a still or a test passes a loader
/// that never completes to hold the skeleton, or an empty list to hold the
/// empty state.
typedef PoolTournamentLoader = Future<List<PoolTournamentInfo>> Function();

enum _TournamentTab { current, upcoming, finished }

/// Muse's Tournament screen (البطولات), inside the hub chrome.
///
/// What this screen may and may not do, on purpose:
/// - Every tournament, fee, prize and capacity comes from
///   [PoolTournamentInfo]. Nothing is hard-coded in the rows.
/// - The coin capsule shows the wallet balance read-only. No tap on this
///   screen spends a coin: joining asks the server, and there is no
///   tournament endpoint yet, so the join button says so instead of
///   moving a number. A join is recorded in memory only, for this visit.
/// - The amounts are the reference image's example numbers, not Mega's.
///   They are marked UNCONFIRMED in the catalog and must never be
///   presented as his or as live.
class PoolTournamentScreen extends StatefulWidget {
  const PoolTournamentScreen({
    super.key,
    required this.myUid,
    required this.myName,
    this.currentLanguage = 'ar',
    this.isDarkMode = true,
    this.loader,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Where the list comes from. Null uses the server-first preview loader.
  final PoolTournamentLoader? loader;

  @override
  State<PoolTournamentScreen> createState() => _PoolTournamentScreenState();
}

class _PoolTournamentScreenState extends State<PoolTournamentScreen> {
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _violetDeep = Color(0xFF7C3AED);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);
  static const Color _muted = Color(0xFF9188B4);

  List<PoolTournamentInfo>? _tournaments;
  int _coins = 0;
  _TournamentTab _tab = _TournamentTab.current;

  /// Joins recorded this visit only. Preview-only: nothing is sent
  /// anywhere and nothing is charged.
  final Set<String> _joined = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final List<PoolTournamentInfo> list =
        await (widget.loader ?? const PoolTournamentService().load)();
    final int coins = await PoolWalletService().coins();
    if (!mounted) return;
    setState(() {
      _tournaments = list;
      _coins = coins;
    });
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

  List<PoolTournamentInfo> _visible() {
    final List<PoolTournamentInfo> all = _tournaments ?? const <PoolTournamentInfo>[];
    final PoolTournamentPhase phase = switch (_tab) {
      _TournamentTab.current => PoolTournamentPhase.current,
      _TournamentTab.upcoming => PoolTournamentPhase.upcoming,
      _TournamentTab.finished => PoolTournamentPhase.finished,
    };
    return all.where((PoolTournamentInfo t) => t.phase == phase).toList();
  }

  PoolTournamentInfo? get _featured {
    for (final PoolTournamentInfo t in _visible()) {
      if (t.featured) return t;
    }
    return null;
  }

  // ---- join ---------------------------------------------------------------

  Future<void> _join(PoolTournamentInfo t) async {
    if (t.status == PoolTournamentStatus.full) return;
    if (_joined.contains(t.id)) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _t(t.nameAr, t.nameEn),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          _t(
            'رسوم الدخول: ${t.entryFee == 0 ? 'مجاني' : '${_comma(t.entryFee)} عملة'}.\n'
            'الجايزة: ${_comma(t.prize)} عملة.\n'
            'اللاعبين: ${t.players} / ${t.maxPlayers}.\n\n'
            'دي نسخة معاينة — مفيش رسوم هتتخصم ولا حجز هيتم دلوقتي.',
            'Entry fee: ${t.entryFee == 0 ? 'Free' : '${_comma(t.entryFee)} coins'}.\n'
            'Prize: ${_comma(t.prize)} coins.\n'
            'Players: ${t.players} / ${t.maxPlayers}.\n\n'
            'This is a preview — nothing will be charged or reserved yet.',
          ),
          style: const TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_t('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: _violet,
              foregroundColor: Colors.white,
            ),
            child: Text(_t('تأكيد الاشتراك', 'Confirm join')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    // Preview only: the join lives in memory for this visit. No coin
    // moves, no server call, no wallet touch.
    setState(() => _joined.add(t.id));
    AppBanner.show(
      context,
      _t(
        'اشتراكك في ${t.nameAr} اتسجل كمعاينة — مفيش رسوم اتخصمت.',
        'Your join for ${t.nameEn} was recorded as a preview — nothing was charged.',
      ),
      type: AppBannerType.success,
    );
  }

  // ---- chrome --------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    final bool ready = _tournaments != null;
    return PoolScreenShell(
      metrics: metrics,
      // The hub's own band, rail and bar. Not copies.
      hubChrome: true,
      headerBand: 'header_band_rewards',
      hubCoins: _coins,
      dark: widget.isDarkMode,
      title: _t('البطولات', 'Tournaments'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      // Tournament is not one of the bar's own destinations, so no bar
      // button reads as active on this screen.
      currentDest: 'tournament',
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      // The tabs stay up while the list loads: the skeleton is the body,
      // not the whole screen.
      chromeStripBuilder: (double ck) => _tabs(ck),
      chromeBodyBuilder: ready ? (double ck) => _body(ck) : null,
      child: _skeleton(),
    );
  }

  Widget _tabs(double ck) {
    Widget tab(String label, _TournamentTab which) {
      final bool selected = _tab == which;
      return GestureDetector(
        key: ValueKey<String>('tournament-tab-${which.name}'),
        onTap: () => setState(() => _tab = which),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 13 * ck,
            vertical: 5.5 * ck,
          ),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF241C46) : _plate,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? _gold : _edge,
              width: 1.2 * ck,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected)
                Container(
                  width: 6 * ck,
                  height: 6 * ck,
                  margin: EdgeInsets.only(left: 6 * ck),
                  decoration: const BoxDecoration(
                    color: _gold,
                    shape: BoxShape.circle,
                  ),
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
          tab(_t('الحالية', 'Current'), _TournamentTab.current),
          SizedBox(width: 6 * ck),
          tab(_t('القادمة', 'Upcoming'), _TournamentTab.upcoming),
          SizedBox(width: 6 * ck),
          tab(_t('المنتهية', 'Finished'), _TournamentTab.finished),
        ],
      ),
    );
  }

  // ---- body ----------------------------------------------------------------

  Widget _body(double ck) {
    final List<PoolTournamentInfo> list = _visible();
    if (list.isEmpty) return _empty(ck);
    final PoolTournamentInfo? featured = _featured;
    final List<PoolTournamentInfo> rows = featured == null
        ? list
        : list.where((PoolTournamentInfo t) => t.id != featured.id).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (featured != null) _featuredPanel(featured, ck),
        if (featured != null) SizedBox(height: 8 * ck),
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: rows.length,
            separatorBuilder: (_, _) => SizedBox(height: 6 * ck),
            itemBuilder: (BuildContext context, int index) =>
                _row(rows[index], ck),
          ),
        ),
      ],
    );
  }

  Widget _featuredPanel(PoolTournamentInfo t, double ck) {
    return SizedBox(
      height: 76 * ck,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: PoolNeonPlate(k: ck, radius: 16, glow: false, lift: true),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14 * ck,
              vertical: 8 * ck,
            ),
            child: Row(
              children: <Widget>[
                // The 8-ball in its violet circle.
                Container(
                  width: 56 * ck,
                  height: 56 * ck,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF2A1B4E),
                    border: Border.all(color: _violet, width: 1.6 * ck),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: _violet.withValues(alpha: 0.45),
                        blurRadius: 10 * ck,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: SizedBox(
                    width: 44 * ck,
                    height: 44 * ck,
                    child: Image.asset(
                      'assets/muse/cards/ball_8.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
                SizedBox(width: 10 * ck),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _t(t.nameAr, t.nameEn),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 20 * ck,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: 3 * ck),
                      Text(
                        t.nameEn,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: _gold,
                          fontSize: 11 * ck,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                _stat(
                  t.entryFee == 0
                      ? _t('مجاني', 'Free')
                      : '${_comma(t.entryFee)} ${_t('عملة', 'coins')}',
                  _t('رسوم الدخول', 'Entry fee'),
                  ck,
                ),
                _stat(
                  '${_comma(t.prize)} ${_t('عملة', 'coins')}',
                  _t('الجايزة', 'Prize'),
                  ck,
                ),
                _stat(
                  '${t.players} / ${t.maxPlayers}',
                  _t('اللاعبين', 'Players'),
                  ck,
                  // A "128 / 256" count is one LTR run: in the RTL tree the
                  // bidi algorithm would otherwise print it as "256 / 128".
                  ltr: true,
                ),
                _stat(
                  t.startsIn,
                  _t('تبدأ خلال', 'Starts in'),
                  ck,
                  ltr: true,
                ),
                SizedBox(width: 10 * ck),
                _joinButton(t, ck, big: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stat(String value, String label, double ck, {bool ltr = false}) {
    return SizedBox(
      width: 92 * ck,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textDirection: ltr ? TextDirection.ltr : null,
            style: TextStyle(
              color: Colors.white,
              fontSize: 14.5 * ck,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          SizedBox(height: 2 * ck),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: _muted,
              fontSize: 10.5 * ck,
              fontWeight: FontWeight.w600,
              height: 1.1,
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(PoolTournamentInfo t, double ck) {
    return SizedBox(
      height: 56 * ck,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: PoolNeonPlate(k: ck, radius: 12, glow: false, lift: true),
          ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 14 * ck,
              vertical: 6 * ck,
            ),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        _t(t.nameAr, t.nameEn),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 15 * ck,
                          fontWeight: FontWeight.w900,
                          height: 1.1,
                        ),
                      ),
                      SizedBox(height: 2 * ck),
                      Text(
                        _t(t.formatAr, t.formatEn),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: _muted,
                          fontSize: 11 * ck,
                          fontWeight: FontWeight.w600,
                          height: 1.1,
                        ),
                      ),
                    ],
                  ),
                ),
                _stat(
                  t.entryFee == 0
                      ? _t('مجاني', 'Free')
                      : '${_comma(t.entryFee)} ${_t('عملة', 'coins')}',
                  _t('رسوم الدخول', 'Entry fee'),
                  ck,
                ),
                _stat(
                  '${_comma(t.prize)} ${_t('عملة', 'coins')}',
                  _t('الجايزة', 'Prize'),
                  ck,
                ),
                _stat(
                  '${t.players} / ${t.maxPlayers}',
                  _t('اللاعبين', 'Players'),
                  ck,
                  // A "128 / 256" count is one LTR run: in the RTL tree the
                  // bidi algorithm would otherwise print it as "256 / 128".
                  ltr: true,
                ),
                SizedBox(width: 6 * ck),
                _statusPill(t, ck),
                SizedBox(width: 8 * ck),
                _joinButton(t, ck),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(PoolTournamentInfo t, double ck) {
    final (String label, Color bg, Color ink) = switch (t.status) {
      PoolTournamentStatus.open => (
        _t('مفتوحة', 'Open'),
        _violet,
        Colors.white,
      ),
      PoolTournamentStatus.full => (
        _t('ممتلئة', 'Full'),
        const Color(0xFF2A2438),
        _muted,
      ),
      PoolTournamentStatus.startingSoon => (
        _t('تبدأ قريباً', 'Starting soon'),
        const Color(0xFF2A2438),
        _gold,
      ),
    };
    return Container(
      width: 88 * ck,
      height: 26 * ck,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: ink,
          fontSize: 11 * ck,
          fontWeight: FontWeight.w800,
          height: 1.0,
        ),
      ),
    );
  }

  Widget _joinButton(PoolTournamentInfo t, double ck, {bool big = false}) {
    final bool joined = _joined.contains(t.id);
    final bool full = t.status == PoolTournamentStatus.full;
    final String label = full
        ? _t('ممتلئة', 'Full')
        : joined
            ? _t('مشترك ✓', 'Joined ✓')
            : big
                ? _t('اشترك الآن', 'Join now')
                : _t('اشترك', 'Join');
    final bool dead = full || joined;
    return GestureDetector(
      key: ValueKey<String>('tournament-join-${t.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: dead ? null : () => _join(t),
      child: Opacity(
        opacity: dead ? 0.45 : 1.0,
        child: Container(
          width: (big ? 128 : 96) * ck,
          height: (big ? 36 : 30) * ck,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            gradient: dead
                ? null
                : const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[_violet, _violetDeep],
                  ),
            color: dead ? const Color(0xFF2A2438) : null,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: dead ? _edge : _violet.withValues(alpha: 0.9),
              width: 1.2 * ck,
            ),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: dead ? _muted : Colors.white,
              fontSize: (big ? 14 : 12.5) * ck,
              fontWeight: FontWeight.w800,
              height: 1.0,
            ),
          ),
        ),
      ),
    );
  }

  // ---- empty + loading ------------------------------------------------------

  Widget _empty(double ck) {
    final bool finished = _tab == _TournamentTab.finished;
    final String title = finished
        ? _t('لسه ملعبتش أي بطولة', 'No tournaments played yet')
        : _t('مفيش بطولات دلوقتي', 'No tournaments right now');
    final String subtitle = finished
        ? _t('اشترك في واحدة من الحالية', 'Join one of the current ones')
        : _t(
            'ارجع تاني قريب — بطولات جديدة بتنزل كل أسبوع',
            'Check back soon — new tournaments drop every week',
          );
    final String? action = finished
        ? _t('شوف البطولات الحالية', 'See current tournaments')
        : (_tab == _TournamentTab.current
              ? _t('شوف البطولات القادمة', 'See upcoming tournaments')
              : null);
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 620 * ck),
        child: PoolKitPanel(
          panel: PoolPanel.wide,
          k: ck,
          padding: EdgeInsets.symmetric(
            horizontal: 22 * ck,
            vertical: 14 * ck,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Opacity(
                  opacity: 0.55,
                  child: SizedBox(
                    width: 64 * ck,
                    height: 64 * ck,
                    child: Image.asset(
                      'assets/muse/pack/icon_trophy.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 8 * ck),
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _gold,
                  fontFamily: kitFace(title),
                  fontSize: math.max(26 * ck, 14),
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
              SizedBox(height: 8 * ck),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: _muted,
                  fontSize: math.max(15.5 * ck, 8),
                  height: 1.2,
                ),
              ),
              if (action != null) ...<Widget>[
                SizedBox(height: 14 * ck),
                Center(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => setState(
                      () => _tab = finished
                          ? _TournamentTab.current
                          : _TournamentTab.upcoming,
                    ),
                    child: Container(
                      width: 220 * ck,
                      height: 36 * ck,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[_violet, _violetDeep],
                        ),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _violet.withValues(alpha: 0.9),
                          width: 1.2 * ck,
                        ),
                      ),
                      child: Text(
                        action,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14 * ck,
                          fontWeight: FontWeight.w800,
                          height: 1.0,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _skeleton() {
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints c) {
        final double ck = kitScale(PoolMetrics.of(context));
        return _TournamentSkeleton(k: ck);
      },
    );
  }
}

/// Data on its way in: the featured plate and the rows, empty, with
/// skeleton bars. No text, no numbers — the tabs, header, rail and bar
/// stay visible above it.
class _TournamentSkeleton extends StatefulWidget {
  const _TournamentSkeleton({required this.k});

  final double k;

  @override
  State<_TournamentSkeleton> createState() => _TournamentSkeletonState();
}

class _TournamentSkeletonState extends State<_TournamentSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double k = widget.k;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          flex: 76,
          child: _plate(<double>[0.55, 0.4], k),
        ),
        SizedBox(height: 8 * k),
        for (int i = 0; i < 4; i++) ...<Widget>[
          Expanded(
            flex: 56,
            child: _plate(<double>[0.7, 0.45], k),
          ),
          if (i < 3) SizedBox(height: 6 * k),
        ],
      ],
    );
  }

  Widget _plate(List<double> widths, double k) {
    return PoolKitPanel(
      panel: PoolPanel.wide,
      k: k,
      padding: EdgeInsets.fromLTRB(26 * k, 8 * k, 26 * k, 8 * k),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (BuildContext context, Widget? child) {
          final double t = 0.34 + 0.30 * _pulse.value;
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final double w in widths) ...<Widget>[
                FractionallySizedBox(
                  alignment: Alignment.centerRight,
                  widthFactor: w,
                  child: Container(
                    height: 8 * k,
                    decoration: BoxDecoration(
                      color: const Color(0xFF9A9186).withValues(alpha: t),
                      borderRadius: BorderRadius.circular(4 * k),
                    ),
                  ),
                ),
                SizedBox(height: 6 * k),
              ],
            ],
          );
        },
      ),
    );
  }
}
