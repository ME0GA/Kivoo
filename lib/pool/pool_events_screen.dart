import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';

/// One rotating event, as the server sends it (or the offline preview).
class PoolEventInfo {
  const PoolEventInfo({
    required this.id,
    required this.nameEn,
    required this.nameAr,
    required this.entryFee,
    required this.prize,
    required this.playersOnline,
    required this.endsIn,
    required this.callPocket,
    required this.shopItems,
  });

  factory PoolEventInfo.fromJson(Map<String, dynamic> json) => PoolEventInfo(
    id: json['id']?.toString() ?? '',
    nameEn: json['nameEn']?.toString() ?? '',
    nameAr: json['nameAr']?.toString() ?? '',
    entryFee: (json['entryFee'] as num?)?.toInt() ?? 0,
    prize: json['prize']?.toString() ?? '',
    playersOnline: (json['playersOnline'] as num?)?.toInt() ?? 0,
    endsIn: json['endsIn']?.toString() ?? '',
    callPocket: json['callPocket'] == true,
    shopItems:
        (json['shopItems'] as List?)
            ?.where((e) => e != null)
            .map((e) => e.toString())
            .toList() ??
        const [],
  );

  final String id;
  final String nameEn;
  final String nameAr;
  final int entryFee;
  final String prize;
  final int playersOnline;
  final String endsIn;

  /// "Call Pocket on All Shots" rule for this event.
  final bool callPocket;
  final List<String> shopItems;
}

/// Server-driven rotating events (audit item 2). The list, entry fees,
/// prizes and players-online come from the server when online; offline
/// the same-shaped list is shown as a labelled preview.
///
/// Also here: Pool Point Rush scoring (points per win/pot, season
/// leaderboard link) and the event shop. Event names are Kivoo
/// originals — the video's "Naughty List" season name is NOT reused;
/// the current Kivoo season is "Neon Nights".
const List<PoolEventInfo> kPoolEventPreview = <PoolEventInfo>[
  PoolEventInfo(
    id: 'neon-nights',
    nameEn: 'Neon Nights Rush',
    nameAr: 'سباق ليالي النيون',
    entryFee: 500,
    prize: '10,000 coins + Neon Nights box',
    playersOnline: 128,
    endsIn: '2d 4h',
    callPocket: false,
    shopItems: ['Neon cue piece', '500 coins', 'Neon Nights box'],
  ),
  PoolEventInfo(
    id: 'cairo-nights',
    nameEn: 'Cairo Nights Cup',
    nameAr: 'كأس ليالي القاهرة',
    entryFee: 1000,
    prize: '25,000 coins + Cairo frame',
    playersOnline: 86,
    endsIn: '1d 12h',
    callPocket: true,
    shopItems: ['Cairo frame', '1,000 coins', 'Golden spin'],
  ),
  PoolEventInfo(
    id: 'dubai-gold',
    nameEn: 'Dubai Gold Rush',
    nameAr: 'سباق ذهب دبي',
    entryFee: 5000,
    prize: '100,000 coins + Gold cue',
    playersOnline: 54,
    endsIn: '3d 2h',
    callPocket: true,
    shopItems: ['Gold cue piece', '5,000 coins', 'Epic box'],
  ),
  PoolEventInfo(
    id: 'jakarta-monsoon',
    nameEn: 'Jakarta Monsoon Cup',
    nameAr: 'كأس موسم جاكرتا',
    entryFee: 2500,
    prize: '50,000 coins + Monsoon sticker pack',
    playersOnline: 41,
    endsIn: '5d 8h',
    callPocket: false,
    shopItems: ['Monsoon stickers', '2,500 coins', 'Rare box'],
  ),
];

class PoolEventsScreen extends StatefulWidget {
  const PoolEventsScreen({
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
  State<PoolEventsScreen> createState() => _PoolEventsScreenState();
}

class _PoolEventsScreenState extends State<PoolEventsScreen> {
  final _service = PoolOnlineService.instance;
  List<PoolEventInfo> _events = kPoolEventPreview;
  bool _loading = true;
  int _rushPoints = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_service.isOnline) {
      final res = await _service.fetchEvents();
      if (res['ok'] == true && res['data'] is Map) {
        final data = res['data'] as Map<String, dynamic>;
        final list = (data['events'] as List?) ?? const [];
        final rush = (data['rushPoints'] as num?)?.toInt();
        if (mounted) {
          setState(() {
            _events = list
                .map(
                  (e) => PoolEventInfo.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList();
            if (rush != null) _rushPoints = rush;
            _loading = false;
          });
          return;
        }
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _name(PoolEventInfo e) =>
      widget.currentLanguage == 'English' ? e.nameEn : e.nameAr;

  void _showRules(PoolEventInfo event) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _name(event),
          style: const TextStyle(color: Colors.white),
        ),
        content: SingleChildScrollView(
          child: Text(
            _tr(
              '• رسوم الدخول: ${event.entryFee} عملة.\n• الجايزة: ${event.prize}.\n• اللي يكسب ماتشات أكتر يجمع Pool Points أكتر.\n${event.callPocket ? '• لازم تنادي على الجيب (Call Pocket) في كل ضربة — اللي ميناديش يخسر الدور.\n' : ''}• الحدث بيخلص خلال: ${event.endsIn}.',
              '• رسوم الدخول: ${event.entryFee} عملة.\n• الجائزة: ${event.prize}.\n• من يفوز بمباريات أكثر يجمع Pool Points أكثر.\n${event.callPocket ? '• يجب المناداة على الجيب (Call Pocket) في كل ضربة — من لا ينادِ يخسر الدور.\n' : ''}• ينتهي الحدث خلال: ${event.endsIn}.',
              '• Entry fee: ${event.entryFee} coins.\n• Prize: ${event.prize}.\n• More match wins = more Pool Points.\n${event.callPocket ? '• Call Pocket on All Shots — a shot without a called pocket loses the turn.\n' : ''}• Ends in: ${event.endsIn}.',
            ),
            style: const TextStyle(color: Colors.white70, fontSize: 13.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_tr('تمام', 'حسنًا', 'OK')),
          ),
        ],
      ),
    );
  }

  void _showShop(PoolEventInfo event) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        decoration: const BoxDecoration(
          color: Color(0xFF14102A),
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _tr('متجر الحدث — ', 'متجر الحدث — ', 'Event Shop — ') +
                  _name(event),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 17,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 12),
            for (final item in event.shopItems)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    const Icon(Icons.card_giftcard, color: KivooTheme.goldCoin),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item,
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Event shop items are bought with Pool Points earned in '
              'this event.',
              style: TextStyle(color: Colors.white38, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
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
          _tr('الفعاليات', 'الفعاليات', 'Events'),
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
          : ListView(
              children: [
                PoolOfflineBanner(online: online),
                // Pool Point Rush strip.
                PoolGlassCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text('⚡', style: TextStyle(fontSize: 20)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _tr(
                                'سباق نقاط البلياردو',
                                'سباق نقاط البلياردو',
                                'Pool Point Rush',
                              ),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Text(
                            '$_rushPoints ${_tr('نقطة', 'نقطة', 'pts')}',
                            style: const TextStyle(
                              color: KivooTheme.goldCoin,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _tr(
                          'فوز = 100 نقطة، كل كورة تدخلها = 10 نقاط، فوز متتالي = +50. النقاط دي بتشتري من متجر الحدث.',
                          'فوز = 100 نقطة، كل كرة تدخلها = 10 نقاط، فوز متتالٍ = +50. تشتري بهذه النقاط من متجر الحدث.',
                          'Win = 100 pts, every ball potted = 10 pts, win streak = +50. Spend points in the event shop.',
                        ),
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                for (final event in _events) _eventCard(event),
                const SizedBox(height: 16),
              ],
            ),
    );
  }

  Widget _eventCard(PoolEventInfo event) {
    return PoolGlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _name(event),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFF22C55E).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '🟢 ${event.playersOnline} ${_tr('أونلاين', 'أونلاين', 'online')}',
                  style: const TextStyle(
                    color: Color(0xFF4ADE80),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '🏆 ${event.prize}',
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            '⏳ ${_tr('ينتهي خلال', 'ينتهي خلال', 'Ends in')} ${event.endsIn}'
            '${event.callPocket ? ' • 📣 Call Pocket on All Shots' : ''}',
            style: const TextStyle(color: Colors.white54, fontSize: 12.5),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => _showRules(event),
                  icon: const Icon(Icons.rule_rounded, size: 18),
                  label: Text(_tr('القواعد', 'القواعد', 'Rules')),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.violet,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showShop(event),
                  icon: const Icon(Icons.store_rounded, size: 18),
                  label: Text(_tr('متجر الحدث', 'متجر الحدث', 'Event Shop')),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              PoolCoinsPill(amount: event.entryFee),
            ],
          ),
        ],
      ),
    );
  }
}
