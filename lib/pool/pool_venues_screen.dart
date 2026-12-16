import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../widgets/app_banner.dart';
import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
import 'pool_profile.dart';
import 'pool_queue_match_screen.dart';
import 'pool_landscape.dart';
import 'pool_wallet_cubit.dart';
import 'pool_vs_screen.dart';

/// One venue (city table). The [id] values are a cross-worker contract:
/// other workers depend on EXACTLY these ids — do not rename them.
class PoolVenue {
  const PoolVenue({
    required this.id,
    required this.cityEn,
    required this.cityAr,
    required this.emoji,
    required this.entryFee,
    required this.minTrophies,
    required this.prize,
    this.allInPrize = '',
  });

  final String id;
  final String cityEn;
  final String cityAr;
  final String emoji;
  final int entryFee;
  final int minTrophies;
  final String prize;
  final String allInPrize;
}

/// The venue list. Locked venues unlock by trophies (the video's rule);
/// the lock and its requirement are shown, never hidden.
const List<PoolVenue> kPoolVenues = <PoolVenue>[
  PoolVenue(
    id: 'alexandria',
    cityEn: 'Alexandria',
    cityAr: 'الإسكندرية',
    emoji: '🇪🇬',
    entryFee: 150,
    minTrophies: 0,
    prize: 'Winner takes 300 coins',
    allInPrize: 'All In: 750 coins pot',
  ),
  PoolVenue(
    id: 'amman',
    cityEn: 'Amman',
    cityAr: 'عمّان',
    emoji: '🇯🇴',
    entryFee: 250,
    minTrophies: 0,
    prize: 'Winner takes 500 coins',
    allInPrize: 'All In: 1,250 coins pot',
  ),
  PoolVenue(
    id: 'beirut',
    cityEn: 'Beirut',
    cityAr: 'بيروت',
    emoji: '🇱🇧',
    entryFee: 400,
    minTrophies: 150,
    prize: 'Winner takes 800 coins',
    allInPrize: 'All In: 2,000 coins pot',
  ),
  PoolVenue(
    id: 'riyadh',
    cityEn: 'Riyadh',
    cityAr: 'الرياض',
    emoji: '🇸🇦',
    entryFee: 600,
    minTrophies: 300,
    prize: 'Winner takes 1,200 coins',
    allInPrize: 'All In: 3,000 coins pot',
  ),
  PoolVenue(
    id: 'casablanca',
    cityEn: 'Casablanca',
    cityAr: 'الدار البيضاء',
    emoji: '🇲🇦',
    entryFee: 900,
    minTrophies: 450,
    prize: 'Winner takes 1,800 coins',
    allInPrize: 'All In: 4,500 coins pot',
  ),
  PoolVenue(
    id: 'istanbul',
    cityEn: 'Istanbul',
    cityAr: 'إسطنبول',
    emoji: '🇹🇷',
    entryFee: 1200,
    minTrophies: 750,
    prize: 'Winner takes 2,400 coins',
    allInPrize: 'All In: 6,000 coins pot',
  ),
  PoolVenue(
    id: 'tunis',
    cityEn: 'Tunis',
    cityAr: 'تونس',
    emoji: '🇹🇳',
    entryFee: 1600,
    minTrophies: 1050,
    prize: 'Winner takes 3,200 coins',
    allInPrize: 'All In: 8,000 coins pot',
  ),
  PoolVenue(
    id: 'algiers',
    cityEn: 'Algiers',
    cityAr: 'الجزائر',
    emoji: '🇩🇿',
    entryFee: 2000,
    minTrophies: 1350,
    prize: 'Winner takes 4,000 coins',
    allInPrize: 'All In: 10,000 coins pot',
  ),
  PoolVenue(
    id: 'cairo',
    cityEn: 'Cairo',
    cityAr: 'القاهرة',
    emoji: '🇪🇬',
    entryFee: 3000,
    minTrophies: 1800,
    prize: 'Winner takes 6,000 coins',
    allInPrize: 'All In: 15,000 coins pot',
  ),
  PoolVenue(
    id: 'kuwait',
    cityEn: 'Kuwait City',
    cityAr: 'الكويت',
    emoji: '🇰🇼',
    entryFee: 4000,
    minTrophies: 2250,
    prize: 'Winner takes 8,000 coins',
    allInPrize: 'All In: 20,000 coins pot',
  ),
  PoolVenue(
    id: 'doha',
    cityEn: 'Doha',
    cityAr: 'الدوحة',
    emoji: '🇶🇦',
    entryFee: 5500,
    minTrophies: 2700,
    prize: 'Winner takes 11,000 coins',
    allInPrize: 'All In: 27,500 coins pot',
  ),
  PoolVenue(
    id: 'abudhabi',
    cityEn: 'Abu Dhabi',
    cityAr: 'أبوظبي',
    emoji: '🇦🇪',
    entryFee: 7500,
    minTrophies: 3150,
    prize: 'Winner takes 15,000 coins',
    allInPrize: 'All In: 37,500 coins pot',
  ),
  PoolVenue(
    id: 'muscat',
    cityEn: 'Muscat',
    cityAr: 'مسقط',
    emoji: '🇴🇲',
    entryFee: 10000,
    minTrophies: 3450,
    prize: 'Winner takes 20,000 coins',
    allInPrize: 'All In: 50,000 coins pot',
  ),
  PoolVenue(
    id: 'paris',
    cityEn: 'Paris',
    cityAr: 'باريس',
    emoji: '🇫🇷',
    entryFee: 12000,
    minTrophies: 3900,
    prize: 'Winner takes 24,000 coins',
    allInPrize: 'All In: 60,000 coins pot',
  ),
  PoolVenue(
    id: 'baghdad',
    cityEn: 'Baghdad',
    cityAr: 'بغداد',
    emoji: '🇮🇶',
    entryFee: 15000,
    minTrophies: 4350,
    prize: 'Winner takes 30,000 coins',
    allInPrize: 'All In: 75,000 coins pot',
  ),
  PoolVenue(
    id: 'athens',
    cityEn: 'Athens',
    cityAr: 'أثينا',
    emoji: '🇬🇷',
    entryFee: 18000,
    minTrophies: 4800,
    prize: 'Winner takes 36,000 coins',
    allInPrize: 'All In: 90,000 coins pot',
  ),
  PoolVenue(
    id: 'rome',
    cityEn: 'Rome',
    cityAr: 'روما',
    emoji: '🇮🇹',
    entryFee: 22000,
    minTrophies: 5250,
    prize: 'Winner takes 44,000 coins',
    allInPrize: 'All In: 110,000 coins pot',
  ),
  PoolVenue(
    id: 'madrid',
    cityEn: 'Madrid',
    cityAr: 'مدريد',
    emoji: '🇪🇸',
    entryFee: 27000,
    minTrophies: 5700,
    prize: 'Winner takes 54,000 coins',
    allInPrize: 'All In: 135,000 coins pot',
  ),
  PoolVenue(
    id: 'berlin',
    cityEn: 'Berlin',
    cityAr: 'برلين',
    emoji: '🇩🇪',
    entryFee: 33000,
    minTrophies: 6150,
    prize: 'Winner takes 66,000 coins',
    allInPrize: 'All In: 165,000 coins pot',
  ),
  PoolVenue(
    id: 'amsterdam',
    cityEn: 'Amsterdam',
    cityAr: 'أمستردام',
    emoji: '🇳🇱',
    entryFee: 40000,
    minTrophies: 6600,
    prize: 'Winner takes 80,000 coins',
    allInPrize: 'All In: 200,000 coins pot',
  ),
  PoolVenue(
    id: 'vienna',
    cityEn: 'Vienna',
    cityAr: 'فيينا',
    emoji: '🇦🇹',
    entryFee: 48000,
    minTrophies: 7050,
    prize: 'Winner takes 96,000 coins',
    allInPrize: 'All In: 240,000 coins pot',
  ),
  PoolVenue(
    id: 'seoul',
    cityEn: 'Seoul',
    cityAr: 'سيول',
    emoji: '🇰🇷',
    entryFee: 58000,
    minTrophies: 7500,
    prize: 'Winner takes 116,000 coins',
    allInPrize: 'All In: 290,000 coins pot',
  ),
  PoolVenue(
    id: 'bangkok',
    cityEn: 'Bangkok',
    cityAr: 'بانكوك',
    emoji: '🇹🇭',
    entryFee: 70000,
    minTrophies: 8100,
    prize: 'Winner takes 140,000 coins',
    allInPrize: 'All In: 350,000 coins pot',
  ),
  PoolVenue(
    id: 'newyork',
    cityEn: 'New York',
    cityAr: 'نيويورك',
    emoji: '🇺🇸',
    entryFee: 85000,
    minTrophies: 9000,
    prize: 'Winner takes 170,000 coins',
    allInPrize: 'All In: 425,000 coins pot',
  ),
];

/// Venue / city 1v1 selection (audit item 7): city list with entry
/// fees, venue detail card, Rules / Prizes tabs, locked venues, and the
/// "All In" prize. Tapping Play joins the server matchmaking queue for
/// that venue; the coordinator shows the VS screen on `pool:matched`
/// and offers "Play vs AI instead" on `pool:queueTimeout`.
class PoolVenuesScreen extends StatefulWidget {
  const PoolVenuesScreen({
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
  State<PoolVenuesScreen> createState() => _PoolVenuesScreenState();
}

class _PoolVenuesScreenState extends State<PoolVenuesScreen> {
  final _service = PoolOnlineService.instance;
  final _board = PoolLeaderboardService();
  final List<StreamSubscription<dynamic>> _subs =
      <StreamSubscription<dynamic>>[];
  int _trophies = 0;
  bool _loading = true;
  PoolVenue? _selected;
  int _detailTab = 0; // 0 Rules, 1 Prizes
  bool _searching = false;
  int _queuePosition = 0;

  @override
  void initState() {
    super.initState();
    _load();
    _service.ensureListening();
    _subs.add(_service.onQueueUpdate.listen((u) {
      if (!mounted) return;
      final String? error = u['error']?.toString();
      if (error != null && error.isNotEmpty) {
        // The server refused the queue entry (locked venue, bad fee,
        // guest). Stop searching and say which refusal it was, instead
        // of spinning forever.
        setState(() => _searching = false);
        AppBanner.show(
          context,
          switch (error) {
            'venue-locked' => _tr(
                'المدينة دي محتاجة كؤوس أكتر',
                'هذه المدينة تحتاج كؤوسًا أكثر',
                'This city needs more trophies'),
            'bad-venue-or-fee' => _tr(
                'الرسوم مش مطابقة للمدينة',
                'الرسوم لا تطابق المدينة',
                'Fee does not match the city'),
            'login-required' => _tr(
                'لازم تسجل دخول عشان تلعب أونلاين',
                'يجب تسجيل الدخول للعب أونلاين',
                'Sign in to play online'),
            _ => _tr('السيرفر رفض الطلب', 'رفض الخادم الطلب',
                'The server refused the request'),
          },
          type: AppBannerType.error,
        );
        return;
      }
      setState(() => _queuePosition = (u['position'] as num?)?.toInt() ?? 1);
    }));
    _subs.add(_service.onQueueTimeout.listen((_) {
      if (!mounted || !_searching) return;
      setState(() => _searching = false);
      _showAiOffer();
    }));
    _subs.add(_service.onMatched.listen((m) {
      if (!mounted || !_searching) return;
      setState(() => _searching = false);
      // A human match was found (opponent.isAi is always false here):
      // open the VS screen; its Start button opens the queue match
      // screen with the matched payload.
      final opponent = PoolOnlinePlayer.fromJson(
        Map<String, dynamic>.from(m['opponent'] as Map),
      );
      final venue = kPoolVenues.firstWhere(
        (v) => v.id == (m['venueId']?.toString() ?? 'alexandria'),
        orElse: () => kPoolVenues.first,
      );
      final matchId = m['matchId']?.toString() ?? '';
      final entryFee =
          (m['entryFee'] as num?)?.toInt() ?? venue.entryFee;
      final mySeat = (m['yourSeat'] as num?)?.toInt() ?? 0;
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PoolVsIntroScreen(
            opponent: opponent,
            myName: widget.myName,
            myUid: widget.myUid,
            currentLanguage: widget.currentLanguage,
            isDarkMode: widget.isDarkMode,
            matchId: matchId,
            entryFee: entryFee,
            venueId: venue.id,
            venueName: venue.cityEn,
            myTrophies: _trophies,
            mySeat: mySeat,
            onStart: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => PoolQueueMatchScreen(
                    matchId: matchId,
                    opponent: opponent,
                    venueId: venue.id,
                    venueName: venue.cityEn,
                    entryFee: entryFee,
                    myUid: widget.myUid,
                    myName: widget.myName,
                    currentLanguage: widget.currentLanguage,
                    isDarkMode: widget.isDarkMode,
                    mySeat: mySeat,
                  ),
                ),
              );
            },
          ),
        ),
      );
    }));
  }

  @override
  void dispose() {
    for (final StreamSubscription<dynamic> s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final trophies = await _board.trophies();
    try {
      await context.read<WalletCubit>().load();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _trophies = trophies;
      _loading = false;
    });
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  String _city(PoolVenue v) =>
      widget.currentLanguage == 'English' ? v.cityEn : v.cityAr;

  /// The row's prize line. The stored sentence is English ("Winner takes 200
  /// coins"), so the Arabic is built from the fee instead: the prize is
  /// exactly 2x the entry fee, which the server's pool_venues test holds.
  String _prizeLine(PoolVenue v) => _tr(
        'الفايز ياخد ${_comma(v.entryFee * 2)} عملة',
        'الفائز يحصل على ${_comma(v.entryFee * 2)} عملة',
        v.prize,
      );

  String _comma(int n) {
    final String s = n.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  void _showAiOffer() {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1A1028),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: Color(0xFFFFD477).withValues(alpha: 0.4))),
        title: Text(
          _tr('مفيش لاعب بشري دلوقتي', 'لا يوجد لاعب بشري الآن', 'No human player found'),
          style: const TextStyle(fontFamily: 'Cairo', color: Color(0xFFF3EFFF), fontSize: 26, fontWeight: FontWeight.w900),
        ),
        content: Text(
          _tr(
            'استنينا 15 ثانية ومحدش دخل. تحب تلعب ضد الكمبيوتر بدل ما تستنى؟ الخصم هيبقى باين إنه ذكاء اصطناعي.',
            'انتظرنا 15 ثانية ولم يدخل أحد. تريد اللعب ضد الكمبيوتر؟ سيكون واضحًا أنه ذكاء اصطناعي.',
            'We waited 15 seconds and nobody joined. Play vs AI instead? The opponent will be clearly labelled as AI.',
          ),
          style: const TextStyle(fontFamily: 'Cairo', color: Color(0xCCF3EFFF), fontSize: 18, height: 1.6, fontWeight: FontWeight.w600),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_tr('استنى أكتر', 'انتظر أكثر', 'Keep waiting')),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              // Coordinator: open PoolVsIntroScreen with an AI opponent.
              Navigator.of(context).pop('play_vs_ai');
            },
            child: Text(_tr('العب ضد الكمبيوتر', 'العب ضد الكمبيوتر', 'Play vs AI')),
          ),
        ],
      ),
    );
  }

  void _play(PoolVenue venue) async {
    if (_trophies < venue.minTrophies) return;
    if (!_service.isOnline) {
      // KIVOO_SNACKBAR: user messages use the shared top banner
      // (AppBanner), never a bottom SnackBar.
      AppBanner.show(
        context,
        _tr(
          'لازم تكون متصل بالسيرفر عشان تلعب أونلاين',
          'يجب أن تكون متصلًا بالخادم للعب أونلاين',
          'Connect to the server to play online',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    setState(() {
      _searching = true;
      _queuePosition = 1;
    });
    // The profile country, so the server can filter the live
    // leaderboard by country (manifest §5).
    final country = await PoolProfileService().countryCode();
    if (!mounted) return;
    _service.joinQueue(
      myUid: widget.myUid,
      myName: widget.myName,
      entryFee: venue.entryFee,
      venueId: venue.id,
      trophies: _trophies,
      country: country,
    );
  }

  // ---- design ----------------------------------------------------------------

  static const Color _gold = Color(0xFFFFD477);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _soft = Color(0xFFF3EFFF);

  bool get _en => widget.currentLanguage == 'English';

  @override
  Widget build(BuildContext context) {
    final bool online = _service.isOnline;
    final PoolVenue selected = _selected ?? kPoolVenues.first;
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
                  Image.asset('assets/hub/bg_plate.png', fit: BoxFit.cover),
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
                                    Expanded(child: _cityGrid(selected)),
                                    const SizedBox(width: 20),
                                    SizedBox(
                                      width: 440,
                                      child: _searching
                                          ? _searchingPanel(selected)
                                          : _detailPanel(selected),
                                    ),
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
    final int coins = context.watch<WalletCubit>().state.coins;
    Widget pill(String asset, String value, Color color) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0xFF140D22).withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset(asset, width: 30, height: 30),
            const SizedBox(width: 9),
            Text(
              value,
              textDirection: TextDirection.ltr,
              style: TextStyle(color: color, fontSize: 20, fontWeight: FontWeight.w900),
            ),
          ],
        ),
      );
    }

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
              'VENUES',
              style: TextStyle(
                fontFamily: 'Cinzel',
                color: _soft,
                fontSize: 40,
                fontWeight: FontWeight.w800,
                letterSpacing: 3,
              ),
            ),
            Text(
              _tr('المدن — اختار مدينتك والعب', 'المدن — اختر مدينتك والعب', 'Pick your city and play'),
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
        if (!online) ...<Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: _gold.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold.withValues(alpha: 0.5)),
            ),
            child: Text(
              _tr('غير متصل', 'غير متصل', 'Offline'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                color: _gold,
                fontSize: 16,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 12),
        ],
        pill('assets/pool/real_trophy.png', _comma(_trophies), _soft),
        const SizedBox(width: 12),
        pill('assets/hub/pill_coins.png', _comma(coins), _gold),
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

  Widget _cityGrid(PoolVenue selected) {
    return GridView.builder(
      padding: EdgeInsets.zero,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 16,
        crossAxisSpacing: 16,
        childAspectRatio: 0.98,
      ),
      itemCount: kPoolVenues.length,
      itemBuilder: (BuildContext context, int index) =>
          _cityCard(kPoolVenues[index], selected),
    );
  }

  Widget _cityCard(PoolVenue venue, PoolVenue selected) {
    final bool locked = _trophies < venue.minTrophies;
    final bool isSelected = selected.id == venue.id;
    return GestureDetector(
      onTap: () => setState(() {
        _selected = venue;
        _detailTab = 0;
      }),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? _gold : Colors.white.withValues(alpha: 0.14),
            width: isSelected ? 2.4 : 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(19),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              Image.asset(
                'assets/pool/venue_${venue.id}.png',
                fit: BoxFit.cover,
                color: locked ? Colors.black.withValues(alpha: 0.45) : null,
                colorBlendMode: locked ? BlendMode.darken : null,
              ),
              Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.transparent,
                      const Color(0xFF0B0805).withValues(alpha: 0.88),
                    ],
                    stops: const <double>[0.42, 1],
                  ),
                ),
              ),
              if (locked)
                Positioned(
                  top: 14,
                  right: 14,
                  child: Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: const Color(0xFF140D22).withValues(alpha: 0.75),
                      border: Border.all(color: _gold.withValues(alpha: 0.7)),
                    ),
                    child: const Icon(Icons.lock_rounded, color: _gold, size: 24),
                  ),
                ),
              Positioned(
                left: 18,
                right: 18,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(venue.emoji, style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _city(venue),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontFamily: 'Cairo',
                              color: _soft,
                              fontSize: 27,
                              fontWeight: FontWeight.w900,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    if (locked)
                      Text(
                        _tr(
                          'محتاج ${_comma(venue.minTrophies)} كأس — معاك ${_comma(_trophies)}',
                          'تحتاج ${_comma(venue.minTrophies)} كأس — لديك ${_comma(_trophies)}',
                          'Needs ${_comma(venue.minTrophies)} trophies — you have ${_comma(_trophies)}',
                        ),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: _gold,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      )
                    else
                      Row(
                        children: <Widget>[
                          Image.asset('assets/hub/pill_coins.png', width: 24, height: 24),
                          const SizedBox(width: 7),
                          Text(
                            _comma(venue.entryFee),
                            textDirection: TextDirection.ltr,
                            style: const TextStyle(
                              color: _gold,
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Text(
                              _prizeLine(venue),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: 'Cairo',
                                color: _soft.withValues(alpha: 0.85),
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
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

  Widget _detailPanel(PoolVenue venue) {
    final bool locked = _trophies < venue.minTrophies;
    return _glass(
      border: _gold.withValues(alpha: 0.45),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/pool/venue_${venue.id}.png',
              height: 170,
              fit: BoxFit.cover,
              color: locked ? Colors.black.withValues(alpha: 0.4) : null,
              colorBlendMode: locked ? BlendMode.darken : null,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              Text(venue.emoji, style: const TextStyle(fontSize: 28)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _city(venue),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    color: _soft,
                    fontSize: 30,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
              ),
              if (locked)
                const Icon(Icons.lock_rounded, color: _gold, size: 28),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              _tabButton(0, _tr('القواعد', 'القواعد', 'Rules')),
              const SizedBox(width: 10),
              _tabButton(1, _tr('الجوايز', 'الجوائز', 'Prizes')),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: SingleChildScrollView(
              child: _detailTab == 0 ? _rulesText() : _prizesText(venue),
            ),
          ),
          const SizedBox(height: 14),
          if (locked)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _gold.withValues(alpha: 0.45)),
              ),
              child: Text(
                _tr(
                  'المدينة مقفولة — اجمع ${_comma(venue.minTrophies)} كأس عشان تفتحها (معاك ${_comma(_trophies)}).',
                  'المدينة مغلقة — اجمع ${_comma(venue.minTrophies)} كأس لفتحها (لديك ${_comma(_trophies)}).',
                  'Locked — reach ${_comma(venue.minTrophies)} trophies to unlock (you have ${_comma(_trophies)}).',
                ),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  color: _gold,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                  height: 1.4,
                ),
              ),
            )
          else
            FilledButton(
              onPressed: () => _play(venue),
              style: FilledButton.styleFrom(
                backgroundColor: _violet,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 18),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                side: BorderSide(color: _gold.withValues(alpha: 0.65), width: 1.4),
              ),
              child: Text(
                '${_tr('العب هنا', 'العب هنا', 'Play here')}  •  ${_comma(venue.entryFee)}',
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rulesText() {
    return Text(
      _tr(
        '• ماتش 8-ball كامل — اللي يخلّص كوره الأول وبعدين الـ 8 يكسب.\n• خدش (Scratch) = كورة في الإيد للخصم.\n• لازم تلمس كورة من مجموعتك الأول، وإلا فاول.\n• الـ 8 بدري أو مع فاول = خسارة الماتش.',
        '• مباراة 8-ball كاملة — من ينهي كراته أولًا ثم الـ 8 يفوز.\n• خدش (Scratch) = كرة في اليد للخصم.\n• يجب لمس كرة من مجموعتك أولًا وإلا فاول.\n• الـ 8 مبكرًا أو مع فاول = خسارة المباراة.',
        '• Full 8-ball match — clear your group then the 8 to win.\n• Scratch = ball in hand for your opponent.\n• You must hit your group first, or it is a foul.\n• Early 8 or 8 with a foul = you lose the match.',
      ),
      style: TextStyle(
        fontFamily: 'Cairo',
        color: _soft.withValues(alpha: 0.85),
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.65,
      ),
    );
  }

  Widget _prizesText(PoolVenue venue) {
    Widget line(String asset, String text, Color color) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          children: <Widget>[
            Image.asset(asset, width: 40, height: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                text,
                style: TextStyle(
                  fontFamily: 'Cairo',
                  color: color,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        line('assets/pool/real_trophy.png', _prizeLine(venue), _soft),
        line('assets/pool/real_coins.png', venue.allInPrize, _gold),
        line(
          'assets/hub/pill_coins.png',
          _tr(
            'رسوم الدخول: ${_comma(venue.entryFee)} عملة',
            'رسوم الدخول: ${_comma(venue.entryFee)} عملة',
            'Entry fee: ${_comma(venue.entryFee)} coins',
          ),
          _soft,
        ),
        const SizedBox(height: 6),
        Text(
          _tr(
            'الكوينز بتتضاف محلياً على جهازك لحد ما الاقتصاد يتنقل للسيرفر.',
            'تُضاف العملات محليًا على جهازك حتى ينتقل الاقتصاد إلى الخادم.',
            'Coins are granted locally until the economy moves server-side.',
          ),
          style: TextStyle(
            fontFamily: 'Cairo',
            color: _soft.withValues(alpha: 0.5),
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  Widget _tabButton(int index, String label) {
    final bool active = _detailTab == index;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _detailTab = index),
        child: Container(
          height: 48,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? Colors.white.withValues(alpha: 0.10)
                : const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(13),
            border: Border.all(
              color: active ? _gold : Colors.white.withValues(alpha: 0.14),
              width: active ? 1.8 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: active ? _gold : _soft.withValues(alpha: 0.60),
              fontSize: 17,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ),
    );
  }

  Widget _searchingPanel(PoolVenue venue) {
    return _glass(
      border: _violet.withValues(alpha: 0.6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Image.asset(
              'assets/pool/venue_${venue.id}.png',
              height: 220,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(height: 26),
          Text(
            _city(venue),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: _soft,
              fontSize: 30,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 18),
          const Center(
            child: SizedBox(
              width: 54,
              height: 54,
              child: CircularProgressIndicator(color: _gold, strokeWidth: 4),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            _tr('بندور على خصم…', 'نبحث عن خصم…', 'Finding an opponent…'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: 'Cairo',
              color: _soft,
              fontSize: 22,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _tr(
              'رقمك في الطابور: $_queuePosition\nلو مفيش حد في 15 ثانية هنعرض عليك تلعب ضد الكمبيوتر.',
              'موقعك في الطابور: $_queuePosition\nإذا لم يوجد أحد خلال 15 ثانية سنعرض عليك اللعب ضد الكمبيوتر.',
              'Queue position: $_queuePosition\nIf nobody joins in 15s we offer vs AI.',
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontFamily: 'Cairo',
              color: _soft.withValues(alpha: 0.65),
              fontSize: 16,
              fontWeight: FontWeight.w600,
              height: 1.5,
            ),
          ),
          const Spacer(),
          OutlinedButton(
            onPressed: () {
              _service.leaveQueue();
              setState(() => _searching = false);
            },
            style: OutlinedButton.styleFrom(
              foregroundColor: _soft,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.3)),
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
            child: Text(
              _tr('إلغاء البحث', 'إلغاء البحث', 'Cancel search'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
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
        Expanded(child: _glass(child: Column(children: <Widget>[block(240), block(240)]))),
        const SizedBox(width: 20),
        SizedBox(width: 440, child: _glass(child: Column(children: <Widget>[block(170), block(60), block(160)]))),
      ],
    );
  }
}
