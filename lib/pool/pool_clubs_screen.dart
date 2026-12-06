import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widgets/app_banner.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';

/// A club as the server sends it (or the offline preview).
class PoolClubInfo {
  const PoolClubInfo({
    required this.id,
    required this.name,
    required this.members,
    required this.maxMembers,
    required this.questProgress,
    required this.questTarget,
    required this.league,
    this.isMine = false,
  });

  factory PoolClubInfo.fromJson(Map<String, dynamic> json) => PoolClubInfo(
    id: json['id']?.toString() ?? '',
    name: json['name']?.toString() ?? '',
    members: (json['members'] as num?)?.toInt() ?? 0,
    maxMembers: (json['maxMembers'] as num?)?.toInt() ?? 30,
    questProgress: (json['questProgress'] as num?)?.toInt() ?? 0,
    questTarget: (json['questTarget'] as num?)?.toInt() ?? 100,
    league: json['league']?.toString() ?? 'Bronze',
    isMine: json['isMine'] == true,
  );

  final String id;
  final String name;
  final int members;
  final int maxMembers;
  final int questProgress;
  final int questTarget;
  final String league;
  final bool isMine;
}

/// Clubs (audit item 6): club chat, Club Quest, Club Search, My Club
/// detail, and the relegation popup ("Your Club has been relegated!").
///
/// Weekly relegation is server-side: every Monday the server moves the
/// bottom clubs of each league down one league and notifies members.
/// The client shows the popup when the server sends it (or when the
/// member opens My Club after a relegation week).
class PoolClubsScreen extends StatefulWidget {
  const PoolClubsScreen({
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
  State<PoolClubsScreen> createState() => _PoolClubsScreenState();
}

class _PoolClubsScreenState extends State<PoolClubsScreen>
    with SingleTickerProviderStateMixin {
  final _service = PoolOnlineService.instance;
  final _chatController = TextEditingController();
  final _searchController = TextEditingController();
  late final TabController _tabs = TabController(length: 3, vsync: this);

  PoolClubInfo? _myClub;
  List<PoolClubInfo> _clubs = const [];
  List<Map<String, String>> _chat = const [];
  bool _loading = true;
  bool _relegationShown = false;

  @override
  void initState() {
    super.initState();
    _load();
    _service.ensureListening();
    _service.onClubMessage.listen((m) {
      if (!mounted) return;
      final clubId = m['clubId']?.toString();
      if (_myClub == null || clubId != _myClub!.id) return;
      setState(() {
        _chat = [
          ..._chat,
          {
            'name': m['fromName']?.toString() ?? 'Player',
            'text': m['text']?.toString() ?? '',
          },
        ];
      });
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    _chatController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_service.isOnline) {
      final clubsRes = await _service.fetchClubs();
      final myRes = await _service.fetchMyClub();
      if (mounted && clubsRes['ok'] == true && clubsRes['data'] is Map) {
        final data = clubsRes['data'] as Map<String, dynamic>;
        final list = (data['clubs'] as List?) ?? const [];
        final myData = (myRes['data'] is Map)
            ? myRes['data'] as Map<String, dynamic>
            : null;
        setState(() {
          _clubs = list
              .map(
                (e) => PoolClubInfo.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
          if (myData != null && myData['club'] is Map) {
            _myClub = PoolClubInfo.fromJson(
              Map<String, dynamic>.from(myData['club'] as Map),
            );
          }
          _loading = false;
        });
        _maybeShowRelegation(myData);
        return;
      }
    }
    if (mounted) {
      setState(() {
        _clubs = const [
          PoolClubInfo(
            id: 'preview-cairo-sharks',
            name: 'Cairo Sharks',
            members: 24,
            maxMembers: 30,
            questProgress: 62,
            questTarget: 100,
            league: 'Gold',
          ),
          PoolClubInfo(
            id: 'preview-neon-kings',
            name: 'Neon Kings',
            members: 18,
            maxMembers: 30,
            questProgress: 41,
            questTarget: 100,
            league: 'Silver',
          ),
        ];
        _chat = const [
          {'name': 'CairoShark', 'text': 'Who is up for a club match?'},
          {'name': 'PoolFan_99', 'text': 'Me! London, 500 coins?'},
        ];
        _loading = false;
      });
    }
  }

  void _maybeShowRelegation(Map<String, dynamic>? myData) {
    if (_relegationShown || myData == null) return;
    if (myData['relegated'] != true) return;
    _relegationShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: const Color(0xFF14102A),
          title: Text(
            _tr('ناديك اتنقل لتحت!', 'تم هبوط ناديك!', 'Your Club has been relegated!'),
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            _tr(
              'ناديك خلّص الأسبوع في آخر الترتيب، فنزل درجة. العب ماتشات النادي الأسبوع ده عشان ترجع تاني!',
              'أنهى ناديك الأسبوع في أسفل الترتيب فهبط درجة. العب مباريات النادي هذا الأسبوع لتعود!',
              'Your club finished the week at the bottom, so it dropped a league. Play club matches this week to climb back!',
            ),
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(_tr('تمام', 'حسنًا', 'OK')),
            ),
          ],
        ),
      );
    });
  }

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
          ? en
          : widget.currentLanguage == 'العربية (السعودية)'
              ? sa
              : eg;

  Future<void> _createClub() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('اعمل نادي', 'أنشئ ناديًا', 'Create a Club'),
          style: const TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: _tr('اسم النادي', 'اسم النادي', 'Club name'),
            hintStyle: const TextStyle(color: Colors.white38),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text.trim()),
            child: Text(_tr('اعمل', 'أنشئ', 'Create')),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    if (!mounted) return;
    if (!_service.isOnline) {
      // KIVOO_SNACKBAR: user messages use the shared top banner
      // (AppBanner), never a bottom SnackBar.
      AppBanner.show(
        context,
        _tr(
          'لازم تكون متصل بالسيرفر عشان تعمل نادي',
          'يجب أن تكون متصلًا بالخادم لإنشاء نادٍ',
          'Connect to the server to create a club',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    final res = await _service.createClub(name);
    if (res['ok'] == true && mounted) _load();
  }

  void _sendChat() {
    final text = _chatController.text.trim();
    if (text.isEmpty || _myClub == null) return;
    _chatController.clear();
    if (_service.isOnline) {
      _service.sendClubChat(_myClub!.id, text);
    } else {
      setState(() {
        _chat = [
          ..._chat,
          {'name': widget.myName, 'text': text},
        ];
      });
    }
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
          _tr('النوادي', 'النوادي', 'Clubs'),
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
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: KivooTheme.violet,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white54,
          tabs: [
            Tab(text: _tr('ناديّ', 'ناديّ', 'My Club')),
            Tab(text: _tr('بحث', 'بحث', 'Search')),
            Tab(text: _tr('الشات', 'المحادثة', 'Chat')),
          ],
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                PoolOfflineBanner(online: online),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [_myClubTab(), _searchTab(), _chatTab()],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _myClubTab() {
    final club = _myClub;
    if (club == null) {
      return ListView(
        children: [
          const SizedBox(height: 32),
          const Icon(
            Icons.groups_rounded,
            color: Colors.white24,
            size: 64,
          ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              _tr(
                'لسه مش في نادي — انضم لواحد من البحث أو اعمل ناديك الخاص.',
                'لست في نادٍ بعد — انضم إلى نادٍ من البحث أو أنشئ ناديك.',
                'You are not in a club yet — join one from Search or create your own.',
              ),
              style: const TextStyle(color: Colors.white54),
              textAlign: TextAlign.center,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: FilledButton.icon(
              onPressed: _createClub,
              icon: const Icon(Icons.add_rounded),
              label: Text(_tr('اعمل نادي', 'أنشئ ناديًا', 'Create a Club')),
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.violet,
                foregroundColor: Colors.white,
              ),
            ),
          ),
        ],
      );
    }
    final questRatio = club.questTarget == 0
        ? 0.0
        : (club.questProgress / club.questTarget).clamp(0.0, 1.0);
    return ListView(
      children: [
        PoolGlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('🛡️', style: TextStyle(fontSize: 28)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          club.name,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        Text(
                          '${club.league} • ${club.members}/${club.maxMembers} ${_tr('عضو', 'عضو', 'members')}',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () async {
                      if (!_service.isOnline) return;
                      await _service.leaveClub();
                      if (mounted) _load();
                    },
                    child: Text(_tr('سيب النادي', 'غادر النادي', 'Leave')),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                _tr('مهمة النادي الأسبوعية', 'مهمة النادي الأسبوعية', 'Club Quest'),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: questRatio,
                backgroundColor: Colors.white.withValues(alpha: 0.12),
                color: KivooTheme.goldCoin,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                '${club.questProgress}/${club.questTarget} ${_tr('فوز نادي', 'فوز نادي', 'club wins')}',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              const SizedBox(height: 6),
              const Text(
                'Club Quest resets every Monday. The bottom clubs of each '
                'league are relegated one league down.',
                style: TextStyle(color: Colors.white38, fontSize: 11.5),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _searchTab() {
    final query = _searchController.text.trim().toLowerCase();
    final shown = query.isEmpty
        ? _clubs
        : _clubs.where((c) => c.name.toLowerCase().contains(query)).toList();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          child: TextField(
            controller: _searchController,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: _tr('دوّر على نادي', 'ابحث عن نادٍ', 'Search clubs'),
              hintStyle: const TextStyle(color: Colors.white38),
              prefixIcon: const Icon(Icons.search_rounded, color: Colors.white54),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.07),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ),
        Expanded(
          child: ListView(
            children: [
              for (final club in shown) _clubRow(club),
              Padding(
                padding: const EdgeInsets.all(16),
                child: OutlinedButton.icon(
                  onPressed: _createClub,
                  icon: const Icon(Icons.add_rounded),
                  label: Text(_tr('اعمل نادي جديد', 'أنشئ ناديًا جديدًا', 'Create a new club')),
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
      ],
    );
  }

  Widget _clubRow(PoolClubInfo club) {
    final questRatio = club.questTarget == 0
        ? 0.0
        : (club.questProgress / club.questTarget).clamp(0.0, 1.0);
    return PoolGlassCard(
      child: Row(
        children: [
          const Text('🛡️', style: TextStyle(fontSize: 26)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  club.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 15,
                  ),
                ),
                Text(
                  '${club.league} • ${club.members}/${club.maxMembers}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: questRatio,
                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                  color: KivooTheme.goldCoin,
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: club.isMine
                ? null
                : () async {
                    if (!_service.isOnline) return;
                    final res = await _service.joinClub(club.id);
                    if (res['ok'] == true && mounted) _load();
                  },
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.white,
            ),
            child: Text(
              club.isMine
                  ? _tr('ناديّ', 'ناديّ', 'Mine')
                  : _tr('انضم', 'انضم', 'Join'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chatTab() {
    if (_myClub == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            _tr(
              'شات النادي بيظهر لما تنضم لنادي.',
              'تظهر محادثة النادي عند الانضمام إلى نادٍ.',
              'Club chat appears once you join a club.',
            ),
            style: const TextStyle(color: Colors.white54),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final m in _chat)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor:
                            KivooTheme.violet.withValues(alpha: 0.3),
                        child: Text(
                          (m['name'] ?? '').toString().isEmpty ? '?' : (m['name'] ?? '').toString()[0].toUpperCase(),
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              (m['name'] ?? '').toString(),
                              style: const TextStyle(
                                color: KivooTheme.cyan,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              (m['text'] ?? '').toString(),
                              style: const TextStyle(color: Colors.white),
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
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    hintText: _tr('اكتب رسالة…', 'اكتب رسالة…', 'Write a message…'),
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.07),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (_) => _sendChat(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _sendChat,
                icon: const Icon(Icons.send_rounded),
                style: IconButton.styleFrom(
                  backgroundColor: KivooTheme.violet,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
