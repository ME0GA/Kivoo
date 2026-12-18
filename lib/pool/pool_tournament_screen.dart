import 'dart:ui';

import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';
import 'pool_landscape.dart';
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
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Color(0xFFFFD477).withValues(alpha: 0.4))),
        title: Text(
          _t(t.nameAr, t.nameEn),
          style: const TextStyle(fontFamily: 'Cairo', color: Color(0xFFF3EFFF), fontSize: 26, fontWeight: FontWeight.w900),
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
          style: const TextStyle(fontFamily: 'Cairo', color: Color(0xCCF3EFFF), fontSize: 19, height: 1.6, fontWeight: FontWeight.w600),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(_t('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFD477),
              foregroundColor: const Color(0xFF1A1028),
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

  // ---- chrome ----------------------------------------------------------------

  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _soft = Color(0xFFF3EFFF);
  static const Color _danger = Color(0xFFFF7A85);

  bool get _en => widget.currentLanguage == 'English';

  @override
  Widget build(BuildContext context) {
    final bool ready = _tournaments != null;
    return PoolLandscape(
      isDark: widget.isDarkMode,
      fitToDesignCanvas: false,
      child: Directionality(
        textDirection: _en ? TextDirection.ltr : TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0805),
          body: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 1600,
              height: 900,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
                  Container(color: const Color(0xFF0B0805).withValues(alpha: 0.34)),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(44, 34, 44, 36),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        _header(),
                        const SizedBox(height: 22),
                        _tabs(),
                        const SizedBox(height: 20),
                        Expanded(child: ready ? _body() : _skeleton()),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: <Widget>[
        GestureDetector(
          onTap: () => Navigator.of(context).maybePop(),
          child: Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF140D22).withValues(alpha: 0.55),
              border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
            ),
            child: Icon(
              _en ? Icons.arrow_back_rounded : Icons.arrow_forward_rounded,
              color: _gold,
              size: 30,
            ),
          ),
        ),
        const SizedBox(width: 20),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'TOURNAMENTS',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _soft,
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
            Text(
              _t('البطولات — نافس واكسب الجايزة الكبيرة', 'Compete and take the big prize'),
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: 0.65),
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: _gold.withValues(alpha: 0.45)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Image.asset('assets/hub/pill_coins.png', width: 34, height: 34),
              const SizedBox(width: 10),
              Text(
                _comma(_coins),
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _glass({required Widget child, EdgeInsetsGeometry? padding, Color? border}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: border ?? Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _tabs() {
    Widget tab(String ar, String en, _TournamentTab which) {
      final bool selected = _tab == which;
      return Expanded(
        child: GestureDetector(
          key: ValueKey<String>('tournament-tab-${which.name}'),
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _tab = which),
          child: Container(
            height: 58,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected
                  ? Colors.white.withValues(alpha: 0.10)
                  : const Color(0xFF140D22).withValues(alpha: 0.42),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? _gold : Colors.white.withValues(alpha: 0.14),
                width: selected ? 1.8 : 1,
              ),
            ),
            child: Text(
              _t(ar, en),
              style: TextStyle(
                fontFamily: 'Cairo',
                color: selected ? _gold : _soft.withValues(alpha: 0.60),
                fontSize: 21,
                fontWeight: selected ? FontWeight.w900 : FontWeight.w700,
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: <Widget>[
        tab('الحالية', 'Current', _TournamentTab.current),
        const SizedBox(width: 14),
        tab('القادمة', 'Upcoming', _TournamentTab.upcoming),
        const SizedBox(width: 14),
        tab('المنتهية', 'Finished', _TournamentTab.finished),
      ],
    );
  }

  // ---- body ------------------------------------------------------------------

  Widget _body() {
    final List<PoolTournamentInfo> list = _visible();
    if (list.isEmpty) return _empty();
    final PoolTournamentInfo? featured = _featured;
    final List<PoolTournamentInfo> rows = featured == null
        ? list
        : list.where((PoolTournamentInfo t) => t.id != featured.id).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (featured != null) ...<Widget>[
          _featuredPanel(featured),
          const SizedBox(height: 18),
        ],
        Expanded(
          child: ListView.separated(
            padding: EdgeInsets.zero,
            itemCount: rows.length,
            separatorBuilder: (_, _) => const SizedBox(height: 14),
            itemBuilder: (BuildContext context, int index) => _row(rows[index]),
          ),
        ),
      ],
    );
  }

  Widget _featuredPanel(PoolTournamentInfo t) {
    return _glass(
      border: _gold.withValues(alpha: 0.55),
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 22),
      child: Row(
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Image.asset(
              'assets/pool/real_trophy.png',
              width: 150,
              height: 150,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 26),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: _gold.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _gold.withValues(alpha: 0.6)),
                      ),
                      child: Text(
                        _t('البطولة الرئيسية', 'FEATURED'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: _gold,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    _statusPill(t),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  _t(t.nameAr, t.nameEn),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: _soft,
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
                Text(
                  _en ? _t(t.formatAr, t.formatEn) : '${t.nameEn} · ${t.formatAr}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Cairo',
                    color: _gold.withValues(alpha: 0.9),
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                _playersBar(t),
              ],
            ),
          ),
          const SizedBox(width: 26),
          _statColumn(t, big: true),
          const SizedBox(width: 26),
          _joinButton(t, big: true),
        ],
      ),
    );
  }

  Widget _playersBar(PoolTournamentInfo t) {
    final double frac = t.maxPlayers == 0 ? 0 : (t.players / t.maxPlayers).clamp(0, 1);
    return Row(
      children: <Widget>[
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 10,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: const AlwaysStoppedAnimation<Color>(_gold),
            ),
          ),
        ),
        const SizedBox(width: 14),
        Text(
          '${t.players} / ${t.maxPlayers}',
          textDirection: TextDirection.ltr,
          style: TextStyle(
            color: _soft.withValues(alpha: 0.85),
            fontSize: 17,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          _t('لاعب', 'players'),
          style: TextStyle(
            fontFamily: 'Cairo',
            color: _soft.withValues(alpha: 0.55),
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _statColumn(PoolTournamentInfo t, {bool big = false}) {
    Widget stat(String label, String value, {bool gold = false, bool ltr = false}) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: _soft.withValues(alpha: 0.55),
              fontSize: 15,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            value,
            textDirection: ltr ? TextDirection.ltr : null,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: gold ? _gold : _soft,
              fontSize: big ? 24 : 20,
              fontWeight: FontWeight.w900,
              height: 1.15,
            ),
          ),
        ],
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        stat(
          _t('رسوم الدخول', 'Entry fee'),
          t.entryFee == 0 ? _t('مجاني', 'Free') : _comma(t.entryFee),
          ltr: t.entryFee != 0,
        ),
        const SizedBox(width: 34),
        stat(_t('الجايزة', 'Prize pool'), _comma(t.prize), gold: true, ltr: true),
        if (t.startsIn.isNotEmpty) ...<Widget>[
          const SizedBox(width: 34),
          stat(
            _t('البداية', 'Starts'),
            _en ? t.startsIn : (t.startsInAr.isEmpty ? t.startsIn : t.startsInAr),
          ),
        ],
      ],
    );
  }

  Widget _row(PoolTournamentInfo t) {
    final bool full = t.status == PoolTournamentStatus.full;
    return Opacity(
      opacity: full ? 0.62 : 1,
      child: _glass(
        padding: const EdgeInsets.fromLTRB(26, 18, 26, 18),
        child: Row(
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Image.asset(
                'assets/pool/real_trophy.png',
                width: 84,
                height: 84,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 22),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          _t(t.nameAr, t.nameEn),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            color: _soft,
                            fontSize: 25,
                            fontWeight: FontWeight.w900,
                            height: 1.1,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      _statusPill(t),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _t(t.formatAr, t.formatEn),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Cairo',
                      color: _soft.withValues(alpha: 0.60),
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 10),
                  _playersBar(t),
                ],
              ),
            ),
            const SizedBox(width: 26),
            _statColumn(t),
            const SizedBox(width: 26),
            _joinButton(t),
          ],
        ),
      ),
    );
  }

  Widget _statusPill(PoolTournamentInfo t) {
    final (String label, Color color) = switch (t.status) {
      PoolTournamentStatus.open => (_t('مفتوحة', 'Open'), const Color(0xFF4ADE80)),
      PoolTournamentStatus.full => (_t('ممتلئة', 'Full'), _danger),
      PoolTournamentStatus.startingSoon => (_t('تبدأ قريباً', 'Starting soon'), _gold),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.55)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: color,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _joinButton(PoolTournamentInfo t, {bool big = false}) {
    final bool joined = _joined.contains(t.id);
    final bool full = t.status == PoolTournamentStatus.full;
    final bool dead = full || joined;
    final String label = full
        ? _t('ممتلئة', 'Full')
        : joined
            ? _t('مشترك ✓', 'Joined ✓')
            : big
                ? _t('اشترك الآن', 'Join now')
                : _t('اشترك', 'Join');
    return GestureDetector(
      key: ValueKey<String>('tournament-join-${t.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: dead ? null : () => _join(t),
      child: Container(
        width: big ? 190 : 150,
        height: big ? 64 : 56,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: dead
              ? null
              : const LinearGradient(colors: <Color>[Color(0xFF7B2FFF), _violet]),
          color: dead ? Colors.white.withValues(alpha: 0.08) : null,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: dead ? Colors.white.withValues(alpha: 0.16) : _gold.withValues(alpha: 0.65),
            width: 1.4,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontFamily: 'Cairo',
            color: dead ? _soft.withValues(alpha: 0.45) : Colors.white,
            fontSize: big ? 22 : 19,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  // ---- empty + loading -------------------------------------------------------

  Widget _empty() {
    final (String title, String subtitle, String? action, _TournamentTab? go) =
        switch (_tab) {
      _TournamentTab.current => (
          _t('مفيش بطولات حالية دلوقتي', 'No current tournaments'),
          _t('شوف البطولات القادمة واستعد', 'Check the upcoming ones and get ready'),
          _t('شوف القادمة', 'See upcoming'),
          _TournamentTab.upcoming,
        ),
      _TournamentTab.upcoming => (
          _t('مفيش بطولات قادمة', 'No upcoming tournaments'),
          _t('بطولات جديدة بتنزل كل أسبوع، ارجع قريب', 'New tournaments drop every week'),
          null,
          null,
        ),
      _TournamentTab.finished => (
          _t('لسه ملعبتش أي بطولة', 'No tournaments played yet'),
          _t('اشترك في واحدة من الحالية وابدأ', 'Join a current one to get started'),
          _t('شوف الحالية', 'See current'),
          _TournamentTab.current,
        ),
    };
    return _glass(
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: Image.asset(
                'assets/pool/real_trophy.png',
                width: 170,
                height: 170,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 24),
            Text(
              title,
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _soft,
                fontSize: 30,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                fontFamily: 'Cairo',
                color: _soft.withValues(alpha: 0.60),
                fontSize: 19,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (action != null && go != null) ...<Widget>[
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => setState(() => _tab = go),
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: const Color(0xFF1A1028),
                  padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Text(
                  action,
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _skeleton() {
    Widget block(double height) => Container(
          height: height,
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(16),
          ),
        );
    return _glass(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          block(170),
          block(104),
          block(104),
          block(104),
        ],
      ),
    );
  }
}
