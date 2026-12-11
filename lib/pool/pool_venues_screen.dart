import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import '../widgets/app_banner.dart';
import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';
import 'pool_profile.dart';
import 'pool_queue_match_screen.dart';
import 'pool_shell.dart';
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
    id: 'london',
    cityEn: 'London',
    cityAr: 'لندن',
    emoji: '🇬🇧',
    entryFee: 100,
    minTrophies: 0,
    prize: 'Winner takes 200 coins',
    allInPrize: 'All In: 500 coins pot',
  ),
  PoolVenue(
    id: 'sydney',
    cityEn: 'Sydney',
    cityAr: 'سيدني',
    emoji: '🇦🇺',
    entryFee: 500,
    minTrophies: 0,
    prize: 'Winner takes 1,000 coins',
    allInPrize: 'All In: 2,500 coins pot',
  ),
  PoolVenue(
    id: 'tokyo',
    cityEn: 'Tokyo',
    cityAr: 'طوكيو',
    emoji: '🇯🇵',
    entryFee: 1000,
    minTrophies: 200,
    prize: 'Winner takes 2,000 coins',
    allInPrize: 'All In: 5,000 coins pot',
  ),
  PoolVenue(
    id: 'cairo',
    cityEn: 'Cairo',
    cityAr: 'القاهرة',
    emoji: '🇪🇬',
    entryFee: 2500,
    minTrophies: 500,
    prize: 'Winner takes 5,000 coins',
    allInPrize: 'All In: 12,500 coins pot',
  ),
  PoolVenue(
    id: 'dubai',
    cityEn: 'Dubai',
    cityAr: 'دبي',
    emoji: '🇦🇪',
    entryFee: 10000,
    minTrophies: 1000,
    prize: 'Winner takes 20,000 coins',
    allInPrize: 'All In: 50,000 coins pot',
  ),
  PoolVenue(
    id: 'jakarta',
    cityEn: 'Jakarta',
    cityAr: 'جاكرتا',
    emoji: '🇮🇩',
    entryFee: 50000,
    minTrophies: 2000,
    prize: 'Winner takes 100,000 coins',
    allInPrize: 'All In: 250,000 coins pot',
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
    _service.onQueueUpdate.listen((u) {
      if (!mounted) return;
      setState(() => _queuePosition = (u['position'] as num?)?.toInt() ?? 1);
    });
    _service.onQueueTimeout.listen((_) {
      if (!mounted) return;
      setState(() => _searching = false);
      _showAiOffer();
    });
    _service.onMatched.listen((m) {
      if (!mounted) return;
      setState(() => _searching = false);
      // A human match was found (opponent.isAi is always false here):
      // open the VS screen; its Start button opens the queue match
      // screen with the matched payload.
      final opponent = PoolOnlinePlayer.fromJson(
        Map<String, dynamic>.from(m['opponent'] as Map),
      );
      final venue = kPoolVenues.firstWhere(
        (v) => v.id == (m['venueId']?.toString() ?? 'london'),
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
    });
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
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('مفيش لاعب بشري دلوقتي', 'لا يوجد لاعب بشري الآن', 'No human player found'),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          _tr(
            'استنينا 15 ثانية ومحدش دخل. تحب تلعب ضد الكمبيوتر بدل ما تستنى؟ الخصم هيبقى باين إنه ذكاء اصطناعي.',
            'انتظرنا 15 ثانية ولم يدخل أحد. تريد اللعب ضد الكمبيوتر؟ سيكون واضحًا أنه ذكاء اصطناعي.',
            'We waited 15 seconds and nobody joined. Play vs AI instead? The opponent will be clearly labelled as AI.',
          ),
          style: const TextStyle(color: Colors.white70),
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

  @override
  Widget build(BuildContext context) {
    final online = _service.isOnline;
    // Muse: the list belongs inside the hub's frames with the band, the rail
    // and the bar around it, not on a bare black page of its own.
    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      hubChrome: true,
      hubCoins: context.watch<WalletCubit>().state.coins,
      dark: widget.isDarkMode,
      title: _tr('المدن', 'المدن', 'Venues'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                PoolOfflineBanner(online: online),
                if (_searching)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: KivooTheme.cyan.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: KivooTheme.cyan.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _tr(
                              'بندور على خصم… رقمك في الطابور: $_queuePosition (لو مفيش حد في 15 ثانية هنعرض عليك تلعب ضد الكمبيوتر)',
                              'نبحث عن خصم… موقعك في الطابور: $_queuePosition (إذا لم يوجد أحد خلال 15 ثانية سنعرض عليك اللعب ضد الكمبيوتر)',
                              'Finding an opponent… queue position: $_queuePosition (if nobody joins in 15s we offer vs AI)',
                            ),
                            style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _service.leaveQueue();
                            setState(() => _searching = false);
                          },
                          child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final venue in kPoolVenues)
                        _venueCard(venue),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _venueCard(PoolVenue venue) {
    final locked = _trophies < venue.minTrophies;
    final selected = _selected == venue;
    return PoolGlassCard(
      onTap: () => setState(() {
        _selected = selected ? null : venue;
        _detailTab = 0;
      }),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(venue.emoji, style: const TextStyle(fontSize: 30)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _city(venue),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      locked
                          ? _tr(
                              'مقفولة — محتاج ${venue.minTrophies} كأس (معاك $_trophies)',
                              'مغلقة — تحتاج ${venue.minTrophies} كأس (لديك $_trophies)',
                              'Locked — needs ${venue.minTrophies} trophies (you have $_trophies)',
                            )
                          : _prizeLine(venue),
                      style: TextStyle(
                        color: locked ? KivooTheme.amber : Colors.white60,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              if (locked)
                const Icon(Icons.lock_rounded, color: KivooTheme.amber)
              else
                PoolCoinsPill(amount: venue.entryFee),
            ],
          ),
          if (selected) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                _tabButton(0, _tr('القواعد', 'القواعد', 'Rules')),
                const SizedBox(width: 8),
                _tabButton(1, _tr('الجوايز', 'الجوائز', 'Prizes')),
              ],
            ),
            const SizedBox(height: 10),
            if (_detailTab == 0)
              Text(
                _tr(
                  '• ماتش 8-ball كامل — اللي يخلّص كوره الأول وبعدين الـ 8 يكسب.\n• خدش (Scratch) = كورة في الإيد للخصم.\n• لازم تلمس كورة من مجموعتك الأول، وإلا فاول.\n• الـ 8 بدري أو مع فاول = خسارة الماتش.',
                  '• مباراة 8-ball كاملة — من ينهي كراته أولًا ثم الـ 8 يفوز.\n• خدش (Scratch) = كرة في اليد للخصم.\n• يجب لمس كرة من مجموعتك أولًا وإلا فاول.\n• الـ 8 مبكرًا أو مع فاول = خسارة المباراة.',
                  '• Full 8-ball match — clear your group then the 8 to win.\n• Scratch = ball in hand for your opponent.\n• You must hit your group first, or it is a foul.\n• Early 8 or 8 with a foul = you lose the match.',
                ),
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🏆 ${_prizeLine(venue)}',
                    style: const TextStyle(color: Colors.white, fontSize: 13.5),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '🔥 ${venue.allInPrize}',
                    style: const TextStyle(
                      color: KivooTheme.goldCoin,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Coins are granted locally until the economy moves '
                    'server-side (Blaze).',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: FilledButton(
                onPressed: locked ? null : () => _play(venue),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF22C55E),
                  foregroundColor: Colors.white,
                ),
                child: Text(
                  locked
                      ? _tr('مقفولة', 'مغلقة', 'Locked')
                      : _tr('العب هنا', 'العب هنا', 'Play here'),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _tabButton(int index, String label) {
    final active = _detailTab == index;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _detailTab = index),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? KivooTheme.violet.withValues(alpha: 0.35)
                : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? KivooTheme.violet
                  : Colors.white.withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }
}
