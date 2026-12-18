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
    return Scaffold(
      backgroundColor: const Color(0xFF070512),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Ambient Neon Lounge background matching the Pool Hub.
          Opacity(
            opacity: 0.28,
            child: Image.asset(
              'assets/hub/neon_arena.webp',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  const Color(0xFF0A0618).withValues(alpha: 0.82),
                  const Color(0xFF130B28).withValues(alpha: 0.90),
                  const Color(0xFF070512).withValues(alpha: 0.96),
                ],
              ),
            ),
          ),
          SafeArea(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(color: _violet),
                  )
                : LayoutBuilder(
                    builder: (BuildContext context, BoxConstraints box) {
                      final double w = box.maxWidth;
                      final double ck = (w / 1180).clamp(0.76, 1.15);
                      final bool compact = w < 700;
                      return Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 14 : 28,
                          vertical: compact ? 10 : 18,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            _neonHeader(compact),
                            SizedBox(height: compact ? 10 : 14),
                            _tabs(ck),
                            SizedBox(height: compact ? 12 : 16),
                            Expanded(child: _bodyStack(ck, _neonBody(compact, ck))),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _neonHeader(bool compact) {
    Widget statPill(IconData icon, String value, Color color) {
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 14,
          vertical: compact ? 6 : 8,
        ),
        decoration: BoxDecoration(
          color: const Color(0xFF160E2B).withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, color: color, size: compact ? 16 : 19),
            const SizedBox(width: 6),
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                color: color,
                fontSize: compact ? 13 : 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      );
    }

    return Row(
      children: <Widget>[
        InkWell(
          onTap: () => Navigator.of(context).maybePop(),
          borderRadius: BorderRadius.circular(999),
          child: Container(
            width: compact ? 40 : 46,
            height: compact ? 40 : 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFF18102E).withValues(alpha: 0.9),
              border: Border.all(color: _violet.withValues(alpha: 0.55)),
            ),
            child: Icon(
              _ar ? Icons.arrow_forward_rounded : Icons.arrow_back_rounded,
              color: _gold,
              size: compact ? 20 : 24,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                _t('مواجهة 1 ضد 1 — الصالات', '1 vs 1 Arenas'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: compact ? 18 : 24,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                _t(
                  'اختار المدينة والرهان وادخل الطاولة',
                  'Pick your city arena, stake, and break',
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: Colors.white60,
                  fontSize: compact ? 11.5 : 13.5,
                ),
              ),
            ],
          ),
        ),
        statPill(Icons.emoji_events_rounded, _comma(_trophies), const Color(0xFF22D3EE)),
        const SizedBox(width: 8),
        statPill(Icons.monetization_on_rounded, _comma(_coins), _gold),
      ],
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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(horizontal: 18 * ck, vertical: 8 * ck),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    colors: <Color>[Color(0xFF39216B), Color(0xFF221343)],
                  )
                : null,
            color: selected ? null : _plate.withValues(alpha: 0.8),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? _gold : _edge,
              width: 1.4,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (selected)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsetsDirectional.only(end: 8),
                  decoration: const BoxDecoration(
                    color: _gold,
                    shape: BoxShape.circle,
                  ),
                ),
              Text(
                label,
                style: TextStyle(
                  color: enabled ? Colors.white : Colors.white38,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (!enabled) ...<Widget>[
                const SizedBox(width: 6),
                Text(
                  _t('قريبًا', 'soon'),
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        tab(
          label: _t('مصنّف', 'Ranked'),
          selected: true,
          enabled: true,
          onTap: () {},
        ),
        tab(
          label: _t('ودّي', 'Friendly'),
          selected: false,
          enabled: false,
        ),
        if (_venuesNote.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold.withValues(alpha: 0.4)),
            ),
            child: Text(
              _t('أوفلاين — تقدر تلعب ضد Kivoo AI فوراً', 'Offline — play Kivoo AI now'),
              style: const TextStyle(
                color: _gold,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }

  Widget _neonBody(bool compact, double ck) {
    final PoolVenue? venue = _venue;
    final int fee = venue?.entryFee ?? 0;
    final int? prize = venue == null ? null : _prizeCoins(venue);
    final bool locked = venue != null && _locked(venue);
    final bool searching = _phase == PoolDuelPhase.searching;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Horizontal 8-Ball-Pool style City Arena cards (never squished).
        Expanded(
          child: Center(
            child: SizedBox(
              height: compact ? 235 : 275,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                itemCount: _venues.length,
                separatorBuilder: (_, _) => const SizedBox(width: 14),
                itemBuilder: (BuildContext context, int i) {
                  return _arenaCard(_venues[i], compact);
                },
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Bottom summary + action bar (responsive Wrap/Row).
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 14 : 22,
            vertical: compact ? 12 : 16,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFF120C24).withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: _violet.withValues(alpha: 0.45), width: 1.4),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: _violet.withValues(alpha: 0.18),
                blurRadius: 20,
              ),
            ],
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 12,
            children: <Widget>[
              Wrap(
                spacing: 20,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  _summaryStat(
                    _t('الصالة المختارة', 'Selected Arena'),
                    venue == null ? '—' : (_ar ? venue.cityAr : venue.cityEn),
                    Colors.white,
                  ),
                  _summaryStat(
                    _t('الجائزة', 'Prize Pool'),
                    prize == null ? '—' : '${_comma(prize)} 🪙',
                    _gold,
                  ),
                  _summaryStat(
                    _t('رسوم الدخول', 'Entry Fee'),
                    '${_comma(fee)} 🪙',
                    const Color(0xFF22D3EE),
                  ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: <Widget>[
                  if (widget.onPlayVsAi != null)
                    _actionPill(
                      label: _t('العب ضد Kivoo AI', 'Play vs Kivoo AI'),
                      icon: Icons.smart_toy_rounded,
                      primary: false,
                      enabled: !searching,
                      onTap: widget.onPlayVsAi!,
                    ),
                  _actionPill(
                    label: _t('دوّر على خصم أونلاين', 'Find Opponent'),
                    icon: Icons.sports_esports_rounded,
                    primary: true,
                    enabled: venue != null && !locked && !searching,
                    onTap: _search,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _summaryStat(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(
            color: Colors.white54,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );
  }

  Widget _actionPill({
    required String label,
    required IconData icon,
    required bool primary,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(999),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
        decoration: BoxDecoration(
          gradient: primary
              ? const LinearGradient(
                  colors: <Color>[Color(0xFF9B4DFF), Color(0xFF6D28D9)],
                )
              : null,
          color: primary ? null : const Color(0xFF1B1333),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: primary
                ? (enabled ? _gold : Colors.white24)
                : const Color(0xFF22D3EE).withValues(alpha: 0.6),
            width: 1.5,
          ),
          boxShadow: primary && enabled
              ? <BoxShadow>[
                  BoxShadow(
                    color: _violet.withValues(alpha: 0.45),
                    blurRadius: 16,
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color: enabled ? Colors.white : Colors.white38,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: enabled ? Colors.white : Colors.white38,
                fontSize: 14.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _arenaCard(PoolVenue v, bool compact) {
    final bool locked = _locked(v);
    final bool selected = _venue?.id == v.id;
    final int? prize = _prizeCoins(v);

    return GestureDetector(
      onTap: locked || _phase != PoolDuelPhase.idle
          ? null
          : () => setState(() => _venue = v),
      child: AnimatedScale(
        scale: selected ? 1.03 : 0.97,
        duration: const Duration(milliseconds: 180),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: compact ? 200 : 230,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: selected
                  ? const <Color>[Color(0xFF331C63), Color(0xFF170E30)]
                  : const <Color>[Color(0xFF18112B), Color(0xFF0D091A)],
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: locked
                  ? Colors.white12
                  : (selected ? _gold : _violet.withValues(alpha: 0.45)),
              width: selected ? 2.2 : 1.3,
            ),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: _violet.withValues(alpha: 0.45),
                      blurRadius: 20,
                      spreadRadius: 1,
                    ),
                  ]
                : null,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(v.emoji, style: const TextStyle(fontSize: 26)),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: locked
                          ? Colors.black38
                          : (selected
                              ? _gold.withValues(alpha: 0.18)
                              : Colors.white10),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: locked
                            ? Colors.white12
                            : (selected ? _gold : Colors.white24),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          locked
                              ? Icons.lock_rounded
                              : (selected
                                  ? Icons.check_circle_rounded
                                  : Icons.emoji_events_rounded),
                          size: 13,
                          color: locked ? _gold : (selected ? _gold : Colors.white70),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          locked
                              ? _comma(v.minTrophies)
                              : (selected ? _t('مختارة', 'Selected') : _t('مفتوحة', 'Open')),
                          style: TextStyle(
                            color: locked ? _gold : Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                v.cityAr,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: locked ? Colors.white38 : Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                ),
              ),
              Text(
                v.cityEn.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: locked ? Colors.white24 : const Color(0xFF22D3EE),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: <Widget>[
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          _t('الجائزة', 'PRIZE'),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          prize == null ? '—' : _comma(prize),
                          style: const TextStyle(
                            color: _gold,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          _t('الدخول', 'ENTRY'),
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          _comma(v.entryFee),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
