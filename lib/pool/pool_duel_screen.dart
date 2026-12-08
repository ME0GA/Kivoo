import 'dart:async';

import 'package:flutter/material.dart';

import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
import 'pool_profile.dart';
import 'pool_queue_match_screen.dart';
import 'pool_shell.dart';
import 'pool_venues_screen.dart' show PoolVenue, kPoolVenues;
import 'pool_wallet.dart';

/// Where the 1v1 screen is in its search.
enum PoolDuelPhase {
  /// Picking a venue and a fee, nothing sent yet.
  idle,

  /// In the server queue, waiting for a human.
  searching,

  /// The server found a human; the opponent card is up.
  found,

  /// The queue timed out with nobody found.
  noMatch,
}

/// Muse's 1v1 screen: the entry to the online queue.
///
/// Everything it shows about venues, fees and locks comes from the server's
/// venues payload ([PoolOnlineService.fetchVenues]); the local list is only a
/// fallback for an unreachable server and says so on screen when it is used.
/// The queue itself is the existing one: [PoolOnlineService.joinQueue] and the
/// `pool:matched` / `pool:queueTimeout` / `pool:queueUpdate` events, and the
/// match it starts is the existing [PoolQueueMatchScreen].
///
/// Two things are deliberately not here yet, because the server has no field
/// for them: an "active" venue flag (locks are real, from minTrophies) and a
/// discount (there is no discount concept server-side).
class PoolDuelScreen extends StatefulWidget {
  const PoolDuelScreen({
    super.key,
    required this.myUid,
    required this.myName,
    this.currentLanguage = 'en',
    this.isDarkMode = true,
    this.service,
    this.onPlayVsAi,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// The queue this screen talks to. Null uses the shared instance; a test or
  /// a still passes its own so it can play the server's side.
  final PoolOnlineService? service;

  /// Starts a labelled vs-AI game. Offered from the no-match state so the
  /// offer the old venues screen made is not lost when the queue finds
  /// nobody: the hub owns the game start, so it hands it in here.
  final VoidCallback? onPlayVsAi;

  @override
  State<PoolDuelScreen> createState() => _PoolDuelScreenState();
}

class _PoolDuelScreenState extends State<PoolDuelScreen> {
  static const Color _gold = Color(0xFFE8B33A);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _plate = Color(0xFF120E20);
  static const Color _plateLit = Color(0xFF2A1B4A);
  static const Color _edge = Color(0xFF3A2F55);

  late final PoolOnlineService _service =
      widget.service ?? PoolOnlineService.instance;
  final List<StreamSubscription<dynamic>> _subs = <StreamSubscription<dynamic>>[];

  List<PoolVenue> _venues = const <PoolVenue>[];
  bool _venuesFromServer = false;
  bool _loading = true;
  String _venuesNote = '';

  PoolVenue? _venue;
  int _trophies = 0;
  int _coins = 0;
  String _country = '';

  PoolDuelPhase _phase = PoolDuelPhase.idle;
  int _searchSeconds = 0;
  int _countdown = 5;
  Timer? _searchTick;
  Timer? _countdownTick;
  Map<String, dynamic>? _matched;
  PoolOnlinePlayer? _opponent;
  bool _openingMatch = false;

  bool get _ar => widget.currentLanguage.toLowerCase().startsWith('ar');

  String _t(String ar, String en) => _ar ? ar : en;

  @override
  void initState() {
    super.initState();
    _service.ensureListening();
    _subs.add(_service.onMatched.listen(_onMatched));
    _subs.add(_service.onQueueTimeout.listen((_) => _onQueueTimeout()));
    _subs.add(_service.onQueueUpdate.listen(_onQueueUpdate));
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final StreamSubscription<dynamic> s in _subs) {
      s.cancel();
    }
    _searchTick?.cancel();
    _countdownTick?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    List<PoolVenue> venues = const <PoolVenue>[];
    bool fromServer = false;
    String note = '';
    try {
      if (_service.isOnline) {
        final Map<String, dynamic> res = await _service.fetchVenues();
        final Object? data = res['data'];
        if (res['ok'] == true && data is Map) {
          final List<dynamic> list =
              (data['venues'] as List<dynamic>?) ?? const <dynamic>[];
          venues = list
              .map((dynamic e) => _venueFromJson(
                    Map<String, dynamic>.from(e as Map<dynamic, dynamic>),
                  ))
              .where((PoolVenue v) => v.id.isNotEmpty)
              .toList();
          fromServer = venues.isNotEmpty;
        } else {
          note = res['error']?.toString() ?? 'offline';
        }
      } else {
        note = 'offline';
      }
    } catch (_) {
      note = 'offline';
    }

    int trophies = 0;
    try {
      trophies = await PoolLeaderboardService().trophies();
    } catch (_) {
      // A trophy count that cannot be read shows 0, which locks the venues
      // that need trophies rather than opening them by accident.
    }
    int coins = 0;
    try {
      coins = await PoolWalletService().coins();
    } catch (_) {}
    String country = '';
    try {
      country = await PoolProfileService().countryCode();
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _venues = venues.isNotEmpty ? venues : kPoolVenues;
      _venuesFromServer = fromServer;
      _venuesNote = fromServer ? '' : note;
      _trophies = trophies;
      _coins = coins;
      _country = country;
      _venue ??= _firstPlayable();
      _loading = false;
    });
  }

  PoolVenue _venueFromJson(Map<String, dynamic> json) => PoolVenue(
        id: json['id']?.toString() ?? '',
        cityEn: json['cityEn']?.toString() ?? '',
        cityAr: json['cityAr']?.toString() ?? '',
        emoji: '',
        entryFee: (json['entryFee'] as num?)?.toInt() ?? 0,
        minTrophies: (json['minTrophies'] as num?)?.toInt() ?? 0,
        prize: json['prize']?.toString() ?? '',
        allInPrize: json['allInPrize']?.toString() ?? '',
      );

  bool _locked(PoolVenue v) => _trophies < v.minTrophies;

  PoolVenue? _firstPlayable() {
    for (final PoolVenue v in _venues) {
      if (!_locked(v)) return v;
    }
    return _venues.isEmpty ? null : _venues.first;
  }

  /// The fee tiers, in the server's own order, one per venue.
  ///
  /// The server binds the fee to the venue and refuses any other
  /// (`bad-venue-or-fee`), so a tier is the venue's own fee. When the server
  /// grows independent tiers this is the one function that has to change:
  /// the chips read from here, and [_selectFee] is the only writer.
  List<int> get _feeTiers {
    final List<int> tiers = <int>[];
    for (final PoolVenue v in _venues) {
      if (!tiers.contains(v.entryFee)) tiers.add(v.entryFee);
    }
    return tiers;
  }

  PoolVenue? _venueForFee(int fee) {
    for (final PoolVenue v in _venues) {
      if (v.entryFee == fee) return v;
    }
    return null;
  }

  void _selectFee(int fee) {
    final PoolVenue? v = _venueForFee(fee);
    if (v == null || _locked(v) || _phase != PoolDuelPhase.idle) return;
    setState(() => _venue = v);
  }

  /// The prize the server's own row states, parsed out of its text. Null when
  /// the row carries no number, so the screen shows a dash instead of a
  /// number it made up.
  int? _prizeCoins(PoolVenue v) {
    final RegExpMatch? m = RegExp(r'[\d][\d,]*').firstMatch(v.prize);
    if (m == null) return null;
    return int.tryParse(m.group(0)!.replaceAll(',', ''));
  }

  String _comma(int v) {
    final String d = v.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < d.length; i++) {
      if (i > 0 && (d.length - i) % 3 == 0) b.write(',');
      b.write(d[i]);
    }
    return b.toString();
  }

  // ---- The queue ---------------------------------------------------------

  void _search() {
    final PoolVenue? v = _venue;
    if (v == null || _locked(v) || _phase == PoolDuelPhase.searching) return;
    setState(() {
      _phase = PoolDuelPhase.searching;
      _searchSeconds = 0;
    });
    _service.joinQueue(
      myUid: widget.myUid,
      myName: widget.myName,
      entryFee: v.entryFee,
      venueId: v.id,
      trophies: _trophies,
      country: _country,
    );
    _searchTick?.cancel();
    _searchTick = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return;
      setState(() => _searchSeconds++);
    });
  }

  void _cancelSearch() {
    _searchTick?.cancel();
    _service.leaveQueue();
    if (!mounted) return;
    setState(() {
      _phase = PoolDuelPhase.idle;
      _searchSeconds = 0;
    });
  }

  void _onQueueUpdate(Map<String, dynamic> u) {
    if (!mounted) return;
    final String? error = u['error']?.toString();
    if (error == null || error.isEmpty) return;
    // The server refused the queue entry (locked venue, bad fee, guest). The
    // screen goes back to the choices and says which refusal it was.
    _searchTick?.cancel();
    setState(() {
      _phase = PoolDuelPhase.idle;
      _searchSeconds = 0;
    });
    _say(switch (error) {
      'venue-locked' => _t('الصالة دي محتاجة كؤوس أكتر', 'This venue needs more trophies'),
      'bad-venue-or-fee' => _t('الرسوم مش مطابقة للصالة', 'Fee does not match the venue'),
      'login-required' => _t('لازم تسجل دخول عشان تلعب أونلاين', 'Sign in to play online'),
      _ => _t('السيرفر رفض الطلب', 'The server refused the request'),
    });
  }

  void _onMatched(Map<String, dynamic> m) {
    if (!mounted) return;
    final Object? raw = m['opponent'];
    if (raw is! Map) return;
    final PoolOnlinePlayer opponent =
        PoolOnlinePlayer.fromJson(Map<String, dynamic>.from(raw));
    _searchTick?.cancel();
    setState(() {
      _matched = m;
      _opponent = opponent;
      _phase = PoolDuelPhase.found;
      _countdown = 5;
    });
    _countdownTick?.cancel();
    _countdownTick = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return;
      setState(() => _countdown--);
      if (_countdown <= 0) {
        t.cancel();
        _openMatch();
      }
    });
  }

  void _onQueueTimeout() {
    if (!mounted || _phase != PoolDuelPhase.searching) return;
    _searchTick?.cancel();
    setState(() {
      _phase = PoolDuelPhase.noMatch;
      _searchSeconds = 0;
    });
  }

  void _retry() {
    setState(() => _phase = PoolDuelPhase.idle);
    _search();
  }

  void _openMatch() {
    final Map<String, dynamic>? m = _matched;
    final PoolOnlinePlayer? opponent = _opponent;
    final PoolVenue? v = _venue;
    if (m == null || opponent == null || v == null || _openingMatch) return;
    _openingMatch = true;
    _countdownTick?.cancel();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PoolQueueMatchScreen(
          matchId: m['matchId']?.toString() ?? '',
          opponent: opponent,
          venueId: m['venueId']?.toString() ?? v.id,
          venueName: v.cityEn,
          entryFee: (m['entryFee'] as num?)?.toInt() ?? v.entryFee,
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          mySeat: (m['yourSeat'] as num?)?.toInt() ?? 0,
        ),
      ),
    ).whenComplete(() {
      _openingMatch = false;
      if (!mounted) return;
      setState(() {
        _phase = PoolDuelPhase.idle;
        _matched = null;
        _opponent = null;
      });
      unawaited(_load());
    });
  }

  void _say(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(duration: const Duration(seconds: 3), content: Text(text)),
    );
  }

  // ---- Build -------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final PoolMetrics metrics = PoolMetrics.of(context);
    return PoolScreenShell(
      metrics: metrics,
      // The hub's own chrome: her band, her rail, her bar. Not copies.
      hubChrome: true,
      hubCoins: _coins,
      dark: widget.isDarkMode,
      title: _t('مواجهة 1 ضد 1', '1v1'),
      onBack: () => Navigator.of(context).maybePop(),
      chromeStripBuilder: _loading ? null : (double ck) => _tabs(ck),
      showBottomBar: true,
      // Searching locks the screen, so the bar dims with the choices.
      barOpacity: _phase == PoolDuelPhase.searching ? 0.45 : 1.0,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      chromeBodyBuilder: _loading ? null : (double ck) => _body(ck),
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : const SizedBox.shrink(),
    );
  }

  Widget _tabs(double ck) {
    Widget tab({
      required String label,
      required bool selected,
      required bool enabled,
      VoidCallback? onTap,
    }) {
      return GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: 22 * ck, vertical: 7 * ck),
          decoration: BoxDecoration(
            color: selected ? _plateLit : _plate,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? _gold : _edge,
              width: 1.4 * ck,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected)
                Container(
                  width: 8 * ck,
                  height: 8 * ck,
                  margin: EdgeInsets.only(left: 8 * ck),
                  decoration: const BoxDecoration(
                    color: _gold,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                label,
                style: TextStyle(
                  color: enabled ? Colors.white : Colors.white38,
                  fontSize: 15 * ck,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (!enabled) ...<Widget>[
                SizedBox(width: 6 * ck),
                // Muse: the note was too small to read in the still. Same size
                // and weight as the other secondary labels on this screen.
                Text(
                  _t('قريبًا', 'soon'),
                  style: TextStyle(
                    color: _gold,
                    fontSize: 12.5 * ck,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          tab(
            label: _t('مصنّف', 'Ranked'),
            selected: true,
            enabled: true,
            onTap: () {},
          ),
          SizedBox(width: 10 * ck),
          // The server's queue has one mode and it always moves trophies, so
          // a friendly tab cannot be honoured yet. It is shown, disabled, and
          // says why rather than pretending to change the stakes.
          tab(
            label: _t('ودّي', 'Friendly'),
            selected: false,
            enabled: false,
          ),
        ],
      ),
    );
  }

  Widget _body(double ck) {
    final PoolVenue? venue = _venue;
    final int fee = venue?.entryFee ?? 0;
    final int? prize = venue == null ? null : _prizeCoins(venue);
    final bool locked = venue != null && _locked(venue);
    final bool searching = _phase == PoolDuelPhase.searching;

    final Widget choices = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        _panel(
          ck,
          children: <Widget>[
            _label(_t('اختار الصالة', 'Pick a venue'), 17 * ck),
            SizedBox(height: 8 * ck),
            Row(
              children: <Widget>[
                for (int i = 0; i < _venues.length; i++) ...<Widget>[
                  if (i > 0) SizedBox(width: 8 * ck),
                  Expanded(child: _venueChip(_venues[i], ck)),
                ],
              ],
            ),
            SizedBox(height: 12 * ck),
            _label(_t('رسوم الدخول', 'Entry fee'), 17 * ck),
            SizedBox(height: 8 * ck),
            Row(
              children: <Widget>[
                for (int i = 0; i < _feeTiers.length; i++) ...<Widget>[
                  if (i > 0) SizedBox(width: 8 * ck),
                  Expanded(child: _feeChip(_feeTiers[i], fee, ck)),
                ],
              ],
            ),
            if (_venuesNote.isNotEmpty) ...<Widget>[
              SizedBox(height: 8 * ck),
              Text(
                _t(
                  'قايمة محفوظة على الجهاز — السيرفر مش متاح دلوقتي',
                  'Saved list on the device - the server is not reachable',
                ),
                style: TextStyle(color: _gold.withValues(alpha: 0.85), fontSize: 11 * ck),
              ),
            ],
          ],
        ),
        SizedBox(height: 10 * ck),
        _prizeBar(ck, prize: prize, fee: fee),
        const Spacer(),
        Center(
          child: _searchButton(
            ck,
            enabled: venue != null && !locked && !searching,
            onTap: _search,
          ),
        ),
        SizedBox(height: 6 * ck),
      ],
    );

    // The shell's body box is wider than the hub's content column, so the
    // screen lays itself out at the band's own 1360 reference px and sits at
    // the column's start, the way the other chrome screens do. Stretched to
    // the box instead, its right edge ran off the screen.
    return Align(
      alignment: Alignment.centerLeft,
      child: SizedBox(
        width: 1360 * ck,
        height: double.infinity,
        child: _bodyStack(ck, choices),
      ),
    );
  }

  Widget _bodyStack(double ck, Widget choices) {
    return Stack(
      children: <Widget>[
        // The choices stay on screen while searching, dimmed and locked.
        IgnorePointer(
          ignoring: _phase != PoolDuelPhase.idle,
          child: Opacity(
            opacity: _phase == PoolDuelPhase.idle ? 1 : 0.35,
            child: choices,
          ),
        ),
        if (_phase == PoolDuelPhase.searching) _searchingOverlay(ck),
        if (_phase == PoolDuelPhase.found) _foundOverlay(ck),
        if (_phase == PoolDuelPhase.noMatch) _noMatchOverlay(ck),
      ],
    );
  }

  Widget _panel(double ck, {required List<Widget> children}) {
    return Container(
      padding: EdgeInsets.fromLTRB(18 * ck, 14 * ck, 18 * ck, 14 * ck),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0817).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12 * ck),
        border: Border.all(color: _edge, width: 1.2 * ck),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _label(String text, double size) => Text(
        text,
        style: TextStyle(
          color: Colors.white,
          fontSize: size,
          fontWeight: FontWeight.w800,
        ),
      );

  Widget _venueChip(PoolVenue v, double ck) {
    final bool locked = _locked(v);
    final bool selected = _venue?.id == v.id;
    return GestureDetector(
      onTap: locked || _phase != PoolDuelPhase.idle
          ? null
          : () => setState(() => _venue = v),
      child: Container(
        padding: EdgeInsets.symmetric(vertical: 7 * ck),
        decoration: BoxDecoration(
          color: selected ? _plateLit : _plate,
          borderRadius: BorderRadius.circular(9 * ck),
          border: Border.all(
            color: locked
                ? const Color(0xFF2A2338)
                : (selected ? _gold : _edge),
            width: selected ? 1.8 * ck : 1.1 * ck,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              v.cityAr,
              style: TextStyle(
                color: locked ? Colors.white30 : Colors.white,
                fontSize: 14 * ck,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: 2 * ck),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                if (locked) ...<Widget>[
                  Icon(Icons.lock, size: 9 * ck, color: _gold),
                  SizedBox(width: 3 * ck),
                ],
                Text(
                  v.cityEn,
                  style: TextStyle(
                    color: locked ? Colors.white38 : Colors.white54,
                    fontSize: 10 * ck,
                    letterSpacing: 0.8 * ck,
                  ),
                ),
              ],
            ),
            if (locked) ...<Widget>[
              SizedBox(height: 1 * ck),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _comma(v.minTrophies),
                    style: TextStyle(
                      color: _gold.withValues(alpha: 0.85),
                      fontSize: 9.5 * ck,
                    ),
                  ),
                  SizedBox(width: 2 * ck),
                  Icon(Icons.emoji_events, size: 9 * ck, color: _gold),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _feeChip(int tier, int fee, double ck) {
    final bool live = tier == fee;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14 * ck, vertical: 7 * ck),
      decoration: BoxDecoration(
        color: live ? _plateLit : _plate,
        borderRadius: BorderRadius.circular(9 * ck),
        border: Border.all(
          color: live ? _gold : _edge,
          width: live ? 1.8 * ck : 1.1 * ck,
        ),
      ),
      child: Text(
        '${_comma(tier)} ${_t('عملة', 'coins')}',
        style: TextStyle(
          color: live ? Colors.white : Colors.white38,
          fontSize: 13 * ck,
          fontWeight: live ? FontWeight.w800 : FontWeight.w500,
        ),
      ),
    );
  }

  Widget _prizeBar(double ck, {required int? prize, required int fee}) {
    Widget item(String label, String value, {Color? color}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              label,
              style: TextStyle(color: Colors.white60, fontSize: 12 * ck),
            ),
            SizedBox(width: 6 * ck),
            Text(
              value,
              style: TextStyle(
                color: color ?? Colors.white,
                fontSize: 14 * ck,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        );

    return Container(
      padding: EdgeInsets.symmetric(horizontal: 16 * ck, vertical: 10 * ck),
      decoration: BoxDecoration(
        color: const Color(0xFF0B0817).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(12 * ck),
        border: Border.all(color: _gold.withValues(alpha: 0.5), width: 1.2 * ck),
      ),
      child: Row(
        children: <Widget>[
          item(
            _t('الجائزة:', 'Prize:'),
            prize == null ? '—' : '${_comma(prize)} ${_t('عملة', 'coins')}',
            color: _gold,
          ),
          SizedBox(width: 18 * ck),
          item(
            _t('رسوم الدخول:', 'Entry:'),
            '${_comma(fee)} ${_t('عملة', 'coins')}',
          ),
          const Spacer(),
          Text(
            _t('الفايز ياخد الجايزة كاملة', 'The winner takes the whole prize'),
            style: TextStyle(color: Colors.white54, fontSize: 11 * ck),
          ),
        ],
      ),
    );
  }

  Widget _searchButton(double ck, {required bool enabled, required VoidCallback onTap}) {
    return GestureDetector(
      onTap: enabled ? onTap : null,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 46 * ck, vertical: 14 * ck),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF241733), Color(0xFF08060E)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _violet, width: 1.8 * ck),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: _violet.withValues(alpha: 0.35),
              blurRadius: 14 * ck,
              spreadRadius: 1 * ck,
            ),
          ],
        ),
        child: Text(
          _t('دوّر على خصم', 'Find an opponent'),
          style: TextStyle(
            color: enabled ? Colors.white : Colors.white38,
            fontSize: 18 * ck,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }

  Widget _overlayCard(double ck, {required List<Widget> children}) {
    return Center(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 26 * ck, vertical: 20 * ck),
        decoration: BoxDecoration(
          color: const Color(0xFF0B0817).withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(14 * ck),
          border: Border.all(color: _violet.withValues(alpha: 0.7), width: 1.4 * ck),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.6),
              blurRadius: 24 * ck,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: children,
        ),
      ),
    );
  }

  Widget _searchingOverlay(double ck) {
    return _overlayCard(
      ck,
      children: <Widget>[
        SizedBox(
          width: 30 * ck,
          height: 30 * ck,
          child: CircularProgressIndicator(strokeWidth: 2.5 * ck, color: _violet),
        ),
        SizedBox(height: 12 * ck),
        Text(
          _t('بندور على خصم…', 'Looking for an opponent…'),
          style: TextStyle(color: Colors.white, fontSize: 16 * ck, fontWeight: FontWeight.w800),
        ),
        SizedBox(height: 6 * ck),
        Text(
          _t('${_searchSeconds} ثانية', '${_searchSeconds}s'),
          style: TextStyle(color: Colors.white54, fontSize: 12 * ck),
        ),
        SizedBox(height: 12 * ck),
        _smallButton(ck, _t('إلغاء', 'Cancel'), onTap: _cancelSearch),
      ],
    );
  }

  Widget _foundOverlay(double ck) {
    final PoolOnlinePlayer? o = _opponent;
    if (o == null) return const SizedBox.shrink();
    final PoolLeague league = poolLeagueForTrophies(o.trophies);
    return _overlayCard(
      ck,
      children: <Widget>[
        Text(
          _t('لقينا خصم', 'Opponent found'),
          style: TextStyle(color: _gold, fontSize: 13 * ck, fontWeight: FontWeight.w700),
        ),
        SizedBox(height: 10 * ck),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 44 * ck,
              height: 44 * ck,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _plateLit,
                border: Border.all(color: _violet, width: 1.6 * ck),
              ),
              child: Text(
                o.name.isEmpty ? '?' : o.name.characters.first.toUpperCase(),
                style: TextStyle(color: Colors.white, fontSize: 18 * ck, fontWeight: FontWeight.w900),
              ),
            ),
            SizedBox(width: 12 * ck),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  o.name,
                  style: TextStyle(color: Colors.white, fontSize: 16 * ck, fontWeight: FontWeight.w800),
                ),
                SizedBox(height: 2 * ck),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      _ar ? league.nameAr : league.nameEn,
                      style: TextStyle(color: Colors.white60, fontSize: 11 * ck),
                    ),
                    Text(
                      ' · ${_comma(o.trophies)}',
                      style: TextStyle(color: Colors.white60, fontSize: 11 * ck),
                    ),
                    SizedBox(width: 2 * ck),
                    Icon(Icons.emoji_events, size: 11 * ck, color: _gold),
                  ],
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: 14 * ck),
        _smallButton(
          ck,
          '${_t('ابدأ الماتش', 'Start match')} (${_countdown.clamp(0, 5)})',
          onTap: _openMatch,
          primary: true,
        ),
      ],
    );
  }

  Widget _noMatchOverlay(double ck) {
    return _overlayCard(
      ck,
      children: <Widget>[
        Text(
          _t('محدش متاح دلوقتي', 'Nobody available right now'),
          style: TextStyle(color: Colors.white, fontSize: 16 * ck, fontWeight: FontWeight.w800),
        ),
        SizedBox(height: 6 * ck),
        Text(
          _t('اختياراتك زي ما هي', 'Your choices are kept'),
          style: TextStyle(color: Colors.white54, fontSize: 11 * ck),
        ),
        SizedBox(height: 12 * ck),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _smallButton(
              ck,
              _t('جرّب تاني', 'Try again'),
              onTap: _retry,
              primary: true,
            ),
            SizedBox(width: 8 * ck),
            _smallButton(
              ck,
              _t('إلغاء', 'Cancel'),
              onTap: () => setState(() => _phase = PoolDuelPhase.idle),
            ),
            if (widget.onPlayVsAi != null) ...<Widget>[
              SizedBox(width: 8 * ck),
              _smallButton(
                ck,
                _t('العب ضد الكمبيوتر', 'Play vs AI'),
                onTap: () {
                  setState(() => _phase = PoolDuelPhase.idle);
                  widget.onPlayVsAi!.call();
                },
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _smallButton(
    double ck,
    String label, {
    required VoidCallback onTap,
    bool primary = false,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 20 * ck, vertical: 9 * ck),
        decoration: BoxDecoration(
          color: primary ? _plateLit : _plate,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: primary ? _gold : _edge, width: 1.4 * ck),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: Colors.white,
            fontSize: 13 * ck,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
