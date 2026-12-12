import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_cheering.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';
import 'pool_venues_screen.dart';

/// Watch Live / spectating (audit item 8): list of live matches +
/// spectate stream (shot events as they happen) + Cheer button.
///
/// The table itself is a compact read-only view (balls as dots with
/// their numbers + the last shot's events) — the full table renderer
/// belongs to the match screen; the coordinator can swap this view for
/// the real table when spectating is wired into a match screen.
class PoolWatchScreen extends StatefulWidget {
  const PoolWatchScreen({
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
  State<PoolWatchScreen> createState() => _PoolWatchScreenState();
}

class _PoolWatchScreenState extends State<PoolWatchScreen> {
  final _service = PoolOnlineService.instance;
  List<PoolLiveMatch> _matches = const [];
  PoolLiveMatch? _watching;
  PoolShotPacket? _lastShot;
  List<String> _feed = const [];
  int _cheersSent = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _service.ensureListening();
    _service.onLiveMatches.listen((matches) {
      if (mounted) setState(() => _matches = matches);
    });
    _service.onSpectateShot.listen((packet) {
      if (!mounted || _watching == null) return;
      if (packet.matchId != _watching!.matchId) return;
      setState(() {
        _lastShot = packet;
        _feed = [
          ..._feed,
          '${packet.fromUid == _watching!.playerA.uid ? _watching!.playerA.name : _watching!.playerB.name}: ${packet.events.join(', ')}',
        ].take(20).toList();
      });
    });
    _service.onCheer.listen((event) {
      if (!mounted || _watching == null) return;
      if (event['matchId'] != _watching!.matchId) return;
      setState(() {
        _feed = [
          ..._feed,
          '👏 ${event['fromName'] ?? 'Someone'} cheered!',
        ].take(20).toList();
      });
    });
  }

  Future<void> _load() async {
    _cheersSent = await PoolCheering.sent;
    if (_service.isOnline) {
      _service.requestLiveMatches();
    }
    if (mounted) {
      setState(() {
        // Offline preview — labelled, never fake live matches.
        if (!_service.isOnline) {
          _matches = const [
            PoolLiveMatch(
              matchId: 'preview-m1',
              playerA: PoolOnlinePlayer(
                uid: 'preview-a',
                name: 'CairoShark',
                trophies: 720,
              ),
              playerB: PoolOnlinePlayer(
                uid: 'preview-b',
                name: 'NeonQueen',
                trophies: 655,
              ),
              venueId: 'alexandria',
              entryFee: 1000,
              spectators: 12,
            ),
          ];
        }
        _loading = false;
      });
    }
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _venueName(String id) {
    final venue = kPoolVenues.firstWhere(
      (v) => v.id == id,
      orElse: () => kPoolVenues.first,
    );
    return widget.currentLanguage == 'English' ? venue.cityEn : venue.cityAr;
  }

  void _spectate(PoolLiveMatch match) {
    if (_service.isOnline) _service.spectate(match.matchId);
    setState(() {
      _watching = match;
      _lastShot = null;
      _feed = [
        _tr(
          'بتتفرج على ${match.playerA.name} ضد ${match.playerB.name}',
          'تشاهد ${match.playerA.name} ضد ${match.playerB.name}',
          'Watching ${match.playerA.name} vs ${match.playerB.name}',
        ),
      ];
    });
  }

  Future<void> _cheer() async {
    if (_watching == null) return;
    await PoolCheering.cheer(matchId: _watching!.matchId);
    final sent = await PoolCheering.sent;
    if (mounted) setState(() => _cheersSent = sent);
  }

  @override
  Widget build(BuildContext context) {
    final online = _service.isOnline;
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _tr('شاهد مباشر', 'شاهد مباشر', 'Watch Live'),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
          ),
        ),
        actions: [
          if (online)
            const Padding(
              padding: EdgeInsets.only(right: 12),
              child: PoolLiveChip(),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _watching != null
              ? _spectateView()
              : ListView(
                  children: [
                    PoolOfflineBanner(online: online),
                    const PoolSectionTitle('🔴 Live matches'),
                    if (_matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          _tr(
                            'مفيش ماتشات شغالة دلوقتي.',
                            'لا توجد مباريات جارية الآن.',
                            'No live matches right now.',
                          ),
                          style: const TextStyle(color: Colors.white54),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    for (final match in _matches) _matchCard(match),
                    const SizedBox(height: 16),
                  ],
                ),
    );
  }

  Widget _matchCard(PoolLiveMatch match) {
    return PoolGlassCard(
      onTap: () => _spectate(match),
      child: Row(
        children: [
          const Icon(Icons.play_circle_filled_rounded, color: Colors.redAccent, size: 30),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${match.playerA.name}  vs  ${match.playerB.name}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
                Text(
                  '${_venueName(match.venueId)} • 🪙 ${match.entryFee} • 👁 ${match.spectators} ${_tr('بيتفرجوا', 'يشاهدون', 'watching')}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: Colors.white54),
        ],
      ),
    );
  }

  Widget _spectateView() {
    final match = _watching!;
    final balls = _lastShot?.ballPositions ?? const [];
    return ListView(
      children: [
        PoolGlassCard(
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    match.playerA.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const Text(
                    'VS',
                    style: TextStyle(
                      color: KivooTheme.goldCoin,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  Text(
                    match.playerB.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${_venueName(match.venueId)} • 🪙 ${match.entryFee} • 👁 ${match.spectators}',
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 12),
              // Compact read-only table: remaining balls as numbered dots.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF0B5D3B),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.brown.shade800,
                    width: 4,
                  ),
                ),
                child: balls.isEmpty
                    ? Text(
                        _tr(
                          'مستني أول ضربة…',
                          'بانتظار أول ضربة…',
                          'Waiting for the first shot…',
                        ),
                        style: const TextStyle(color: Colors.white70),
                        textAlign: TextAlign.center,
                      )
                    : Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final b in balls)
                            _ballDot(b),
                        ],
                      ),
              ),
              if (_lastShot != null && _lastShot!.events.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    _lastShot!.events.join(' • '),
                    style: const TextStyle(
                      color: KivooTheme.goldCoin,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _cheer,
                  icon: const Icon(Icons.celebration_rounded),
                  label: Text(
                    _tr('شجّع! ($_cheersSent)', 'شجّع! ($_cheersSent)', 'Cheer! ($_cheersSent)'),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.violet,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    if (_service.isOnline) {
                      _service.stopSpectating(match.matchId);
                    }
                    setState(() => _watching = null);
                  },
                  icon: const Icon(Icons.close_rounded),
                  label: Text(_tr('اخرج', 'اخرج', 'Leave')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const PoolSectionTitle('📜 Match feed'),
        for (final line in _feed.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 3),
            child: Text(
              line,
              style: const TextStyle(color: Colors.white60, fontSize: 13),
            ),
          ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _ballDot(Map<String, dynamic> ball) {
    final id = (ball['id'] as num?)?.toInt() ?? 0;
    final potted = ball['potted'] == true;
    final isEight = id == 8;
    final isCue = id == 0;
    final color = isCue
        ? Colors.white
        : isEight
            ? Colors.black
            : (id <= 7 ? const Color(0xFFF59E0B) : const Color(0xFF3B82F6));
    return Opacity(
      opacity: potted ? 0.25 : 1,
      child: Container(
        width: 30,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(color: Colors.white.withValues(alpha: 0.5)),
        ),
        child: Text(
          isCue ? 'CB' : '$id',
          style: TextStyle(
            color: isCue ? Colors.black : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}
