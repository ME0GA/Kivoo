import 'dart:ui';
import 'package:flutter/material.dart';

import 'pool_landscape.dart';
import 'pool_online_service.dart';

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
  bool _live = false;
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
            _live = true;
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
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Color(0xFFFFD477).withValues(alpha: 0.4))),
        title: Text(
          _name(event),
          style: const TextStyle(fontFamily: 'Cairo', color: Color(0xFFF3EFFF), fontSize: 26, fontWeight: FontWeight.w900),
        ),
        content: SingleChildScrollView(
          child: Text(
            _tr(
              '• رسوم الدخول: ${event.entryFee} عملة.\n• الجايزة: ${event.prize}.\n• اللي يكسب ماتشات أكتر يجمع Pool Points أكتر.\n${event.callPocket ? '• لازم تنادي على الجيب (Call Pocket) في كل ضربة — اللي ميناديش يخسر الدور.\n' : ''}• الحدث بيخلص خلال: ${event.endsIn}.',
              '• رسوم الدخول: ${event.entryFee} عملة.\n• الجائزة: ${event.prize}.\n• من يفوز بمباريات أكثر يجمع Pool Points أكثر.\n${event.callPocket ? '• يجب المناداة على الجيب (Call Pocket) في كل ضربة — من لا ينادِ يخسر الدور.\n' : ''}• ينتهي الحدث خلال: ${event.endsIn}.',
              '• Entry fee: ${event.entryFee} coins.\n• Prize: ${event.prize}.\n• More match wins = more Pool Points.\n${event.callPocket ? '• Call Pocket on All Shots — a shot without a called pocket loses the turn.\n' : ''}• Ends in: ${event.endsIn}.',
            ),
            style: const TextStyle(fontFamily: 'Cairo', color: Color(0xCCF3EFFF), fontSize: 19, height: 1.6, fontWeight: FontWeight.w600),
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

  String _itemArt(String item) {
    final String s = item.toLowerCase();
    if (s.contains('cue')) return 'assets/pool/cue_gold_rush.png';
    if (s.contains('frame')) return 'assets/pool/frame_gold.png';
    if (s.contains('box')) return 'assets/hub/box_crate.png';
    if (s.contains('spin')) return 'assets/hub/live_bonus.png';
    if (s.contains('sticker')) return 'assets/pool/chat_taunt.png';
    return 'assets/hub/pill_coins.png';
  }

  void _showShop(PoolEventInfo event) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: const Color(0xFFFFD477).withValues(alpha: 0.4)),
        ),
        title: Text(
          _tr('متجر الحدث — ', 'متجر الحدث — ', 'Event Shop — ') + _name(event),
          style: const TextStyle(
            fontFamily: 'Cairo',
            color: Color(0xFFF3EFFF),
            fontSize: 26,
            fontWeight: FontWeight.w900,
          ),
        ),
        content: SizedBox(
          width: 560,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final item in event.shopItems)
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: Image.asset(_itemArt(item), width: 56, height: 56, fit: BoxFit.cover),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Text(
                          item,
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            color: Color(0xFFF3EFFF),
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                _tr(
                  'الجوايز دي بتتشري بنقاط Pool Points اللي بتكسبها في الحدث ده.',
                  'تُشترى هذه الجوائز بنقاط Pool Points التي تكسبها في هذا الحدث.',
                  'These items are bought with Pool Points earned in this event.',
                ),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: const Color(0xFFF3EFFF).withValues(alpha: 0.6),
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
  // ---- design ----------------------------------------------------------------

  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _soft = Color(0xFFF3EFFF);
  static const Color _green = Color(0xFF4ADE80);

  bool get _en => widget.currentLanguage == 'English';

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
    final bool online = _service.isOnline;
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
                        _header(online),
                        const SizedBox(height: 22),
                        Expanded(
                          child: _loading
                              ? _skeleton()
                              : Row(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    SizedBox(width: 430, child: _rushPanel()),
                                    const SizedBox(width: 20),
                                    Expanded(child: _eventsArea(online)),
                                  ],
                                ),
                        ),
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

  Widget _header(bool online) {
    return Row(
      children: <Widget>[
        GestureDetector(
          onTap: () => Navigator.of(context).pop(),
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
              'EVENTS',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _soft,
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
            Text(
              _tr('الفعاليات — أحداث شغالة وجوايز كبيرة', 'الفعاليات — أحداث جارية وجوائز كبيرة', 'Live events and big prizes'),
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
            border: Border.all(
              color: (online ? _green : _gold).withValues(alpha: 0.5),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: online ? _green : _gold,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
              Text(
                online
                    ? _tr('متصل', 'متصل', 'Online')
                    : _tr('معاينة أوفلاين', 'معاينة دون اتصال', 'Offline preview'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: online ? _green : _gold,
                  fontSize: 17,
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

  Widget _rushPanel() {
    Widget score(String value, String label) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
        ),
        child: Row(
          children: <Widget>[
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                color: _gold,
                fontSize: 24,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft.withValues(alpha: 0.85),
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return _glass(
      border: _gold.withValues(alpha: 0.5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/pool/real_trophy.png',
              height: 190,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'POOL POINT RUSH',
            style: TextStyle(
              fontFamily: 'Cinzel',
              color: _gold,
              fontSize: 27,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          Text(
            _tr('سباق نقاط البلياردو', 'سباق نقاط البلياردو', 'Earn points, spend them in the Event Shop'),
            style: TextStyle(
              fontFamily: 'Cairo',
              color: _soft.withValues(alpha: 0.65),
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _gold.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: <Widget>[
                Image.asset('assets/hub/pill_coins.png', width: 52, height: 52),
                const SizedBox(width: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _comma(_rushPoints),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 38,
                        fontWeight: FontWeight.w900,
                        height: 1.05,
                      ),
                    ),
                    Text(
                      _tr('نقاطك الحالية', 'نقاطك الحالية', 'Your Pool Points'),
                      style: TextStyle(
                        fontFamily: 'Cairo',
                        color: _soft.withValues(alpha: 0.65),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          score('100', _tr('نقطة لكل فوز في ماتش', 'نقطة لكل فوز في مباراة', 'points per match win')),
          const SizedBox(height: 10),
          score('10', _tr('نقاط لكل كورة تدخلها', 'نقاط لكل كرة تدخلها', 'points per ball potted')),
          const SizedBox(height: 10),
          score('+50', _tr('بونص الفوز المتتالي', 'مكافأة الفوز المتتالي', 'win streak bonus')),
          const Spacer(),
          Text(
            _tr(
              'النقاط بتتصرف في متجر الحدث على جوايز خاصة بكل حدث.',
              'تُصرف النقاط في متجر الحدث على جوائز خاصة بكل حدث.',
              'Points are spent in the Event Shop on event rewards.',
            ),
            style: TextStyle(
              fontFamily: 'Cairo',
              color: _soft.withValues(alpha: 0.60),
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _eventsArea(bool online) {
    if (_events.isEmpty) {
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
                _tr('مفيش فعاليات شغالة دلوقتي', 'لا توجد فعاليات جارية الآن', 'No active events right now'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _tr('ارجع قريب، فعاليات جديدة بتنزل على طول', 'عد قريبًا، فعاليات جديدة تصل باستمرار', 'Check back soon for new events'),
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: _soft.withValues(alpha: 0.60),
                  fontSize: 19,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (!online || !_live) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _gold.withValues(alpha: 0.45)),
            ),
            child: Text(
              _tr(
                'دي بيانات معاينة أوفلاين — الأرقام والجوايز مش مؤكدة لسه.',
                'هذه بيانات معاينة دون اتصال — الأرقام والجوائز غير مؤكدة بعد.',
                'Offline preview data — numbers and prizes are not confirmed yet.',
              ),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _gold,
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 16,
              crossAxisSpacing: 16,
              childAspectRatio: 1.62,
            ),
            itemCount: _events.length,
            itemBuilder: (BuildContext context, int index) =>
                _eventCard(_events[index]),
          ),
        ),
      ],
    );
  }

  String _eventArt(PoolEventInfo e) {
    final String id = e.id.toLowerCase();
    if (id.contains('cairo')) return 'assets/pool/frame_gold.png';
    if (id.contains('dubai')) return 'assets/pool/real_coins.png';
    if (id.contains('jakarta')) return 'assets/pool/chat_taunt.png';
    return 'assets/hub/box_crate.png';
  }

  Widget _eventCard(PoolEventInfo event) {
    return _glass(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Image.asset(
                  _eventArt(event),
                  width: 76,
                  height: 76,
                  fit: BoxFit.cover,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _name(event),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        color: _soft,
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        height: 1.1,
                      ),
                    ),
                    Text(
                      event.nameEn,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: _gold.withValues(alpha: 0.9),
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: _green.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _green.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: _green,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      '${event.playersOnline} ${_tr('أونلاين', 'متصل', 'online')}',
                      style: const TextStyle(
                        fontFamily: 'Cairo',
                        color: _green,
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Image.asset('assets/pool/real_trophy.png', width: 34, height: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  event.prize,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(
                    color: _soft.withValues(alpha: 0.9),
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_tr('ينتهي خلال', 'ينتهي خلال', 'Ends in')} ${event.endsIn}'
            '${event.callPocket ? '  •  Call Pocket on All Shots' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: event.callPocket ? _gold : _soft.withValues(alpha: 0.60),
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                decoration: BoxDecoration(
                  color: _gold.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: _gold.withValues(alpha: 0.45)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Image.asset('assets/hub/pill_coins.png', width: 26, height: 26),
                    const SizedBox(width: 8),
                    Text(
                      _comma(event.entryFee),
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _showRules(event),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _soft,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    _tr('القواعد', 'القواعد', 'Rules'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton(
                  onPressed: () => _showShop(event),
                  style: FilledButton.styleFrom(
                    backgroundColor: _violet,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  child: Text(
                    _tr('متجر الحدث', 'متجر الحدث', 'Event Shop'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 17,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 430,
          child: _glass(child: Column(children: <Widget>[block(190), block(60), block(90)])),
        ),
        const SizedBox(width: 20),
        Expanded(
          child: _glass(
            child: Column(children: <Widget>[block(170), block(170), block(170)]),
          ),
        ),
      ],
    );
  }
}
