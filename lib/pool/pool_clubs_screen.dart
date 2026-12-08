import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'pool_shell.dart';
import '../widgets/app_banner.dart';
import 'pool_club_view.dart';
import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';
import 'pool_profile.dart';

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
  int _tabIndex = 0;

  PoolClubInfo? _myClub;
  /// The club's real roster, as the server sends it. Empty means empty: no
  /// row is ever filled with a default.
  List<PoolClubMember> _members = const [];
  List<PoolClubInfo> _clubs = const [];
  List<Map<String, String>> _chat = const [];
  bool _loading = true;
  bool _relegationShown = false;
  bool _searchOpen = false;
  int _myLevel = 1;
  int _myTrophies = 0;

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
    _chatController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final level = await PoolProfileService().level();
    final trophies = await PoolLeaderboardService().trophies();
    if (mounted) {
      setState(() {
        _myLevel = level;
        _myTrophies = trophies;
      });
    }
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
                (e) =>
                    PoolClubInfo.fromJson(Map<String, dynamic>.from(e as Map)),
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
        // The roster is only worth asking for once we know which club is ours,
        // and the level goes up with it: the server has no XP of its own, so
        // the level it prints is the one reported here.
        final club = _myClub;
        if (club != null && club.id.isNotEmpty) {
          await _service.reportProfile(level: level);
          await _loadMembers(club.id);
        }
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
            _tr(
              'ناديك اتنقل لتحت!',
              'تم هبوط ناديك!',
              'Your Club has been relegated!',
            ),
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
    final metrics = PoolMetrics.of(context);
    final k = kitScale(metrics);
    final bool hasClub = _myClub != null;

    // All three tabs are always drawn, as Muse draws them. With no club
    // "My Club" is the active one and its body is the empty state. Chat needs
    // a club, so tapping it without one leaves the empty state in place.
    final List<(int, String)> tabs = <(int, String)>[
      (0, _tr('ناديّ', 'ناديّ', 'My Club')),
      (1, _tr('بحث', 'بحث', 'Search')),
      (2, _tr('الشات', 'المحادثة', 'Chat')),
    ];
    final int selectedTab =
        (_loading || hasClub) ? _tabIndex : (_searchOpen ? 1 : 0);

    final Widget body;
    if (_loading) {
      body = Padding(
        padding: EdgeInsets.symmetric(vertical: 2 * k),
        child: PoolClubSkeleton(k: k),
      );
    } else if (!hasClub) {
      body = _searchOpen
          ? _searchTab()
          : PoolClubEmptyView(
              k: k,
              onCreate: _createClub,
              onSearch: () => setState(() => _searchOpen = true),
            );
    } else {
      body = PoolTabBody(
        index: _tabIndex,
        pages: <Widget>[_myClubTab(), _searchTab(), _chatTab()],
      );
    }

    // The club tab, the empty state and the skeleton draw their own carved
    // frames, so the shell must not add a second one around them.
    final bool ownFrames =
        _loading || (!hasClub && !_searchOpen) || (hasClub && _tabIndex == 0);

    return PoolScreenShell(
      metrics: metrics,
      dark: widget.isDarkMode,
      title: _tr('النادي', 'النادي', 'Club'),
      onBack: () => Navigator.of(context).pop(),
      // Muse's header carries the crest and the title, nothing else. The
      // offline preview badge was a build-mode indicator rather than content,
      // and in RTL it sat against the title, so it is gone.
      trailing: <Widget>[
        if (online) const PoolLiveChip(),
      ],
      headerBottom: PoolKitSegmented<int>(
        items: tabs,
        selected: selectedTab,
        onSelected: (int i) => setState(() {
          if (!hasClub && i == 2) return;
          _tabIndex = i;
          _searchOpen = i == 1 && !hasClub;
        }),
      ),
      panel: ownFrames ? null : PoolPanel.wide,
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      currentDest: 'club',
      child: body,
    );
  }

  /// The rows the members panel shows: the server's roster, nothing else.
  List<PoolClubMember> _memberRows() => _members;

  /// Pull one page of the club's roster and turn it into rows.
  Future<void> _loadMembers(String clubId) async {
    final res = await _service.fetchClubMembers(clubId: clubId, page: 0);
    if (!mounted) return;
    final data = res['data'];
    if (res['ok'] != true || data is! Map) {
      setState(() => _members = const <PoolClubMember>[]);
      return;
    }
    final list = (data['members'] as List?) ?? const <dynamic>[];
    setState(() {
      _members = list
          .map((e) => _memberFromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    });
  }

  static PoolClubMember _memberFromJson(Map<String, dynamic> json) {
    final role = (json['role'] ?? 'member').toString();
    return PoolClubMember(
      name: (json['name'] ?? '').toString(),
      level: (json['level'] as num?)?.toInt(),
      trophies: (json['trophies'] as num?)?.toInt(),
      rank: role == 'leader'
          ? PoolClubRank.leader
          : role == 'vice'
              ? PoolClubRank.vice
              : PoolClubRank.member,
      online: json['online'] == true,
    );
  }

  void _notYet(String what) {
    AppBanner.show(
      context,
      _tr(
        '$what مش متاح من السيرفر لسه',
        '$what غير متاح من الخادم بعد',
        '$what is not available from the server yet',
      ),
      type: AppBannerType.info,
    );
  }

  Widget _myClubTab() {
    final club = _myClub!;
    final k = kitScale(PoolMetrics.of(context));
    return PoolClubBody(
      k: k,
      rows: _memberRows(),
      club: PoolClubSummary(
        name: club.name,
        members: club.members,
        maxMembers: club.maxMembers,
        league: club.league,
        questProgress: club.questProgress,
        questTarget: club.questTarget,
      ),
      onInvite: () =>
          _notYet(_tr('دعوة الأعضاء', 'دعوة الأعضاء', 'Inviting members')),
      onSettings: () =>
          _notYet(_tr('إعدادات النادي', 'إعدادات النادي', 'Club settings')),
      onViewAll: () => _notYet(
        _tr(
          'قائمة الأعضاء الكاملة',
          'قائمة الأعضاء الكاملة',
          'The full member list',
        ),
      ),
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
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Colors.white54,
              ),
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
                  label: Text(
                    _tr(
                      'اعمل نادي جديد',
                      'أنشئ ناديًا جديدًا',
                      'Create a new club',
                    ),
                  ),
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
                        backgroundColor: KivooTheme.violet.withValues(
                          alpha: 0.3,
                        ),
                        child: Text(
                          (m['name'] ?? '').toString().isEmpty
                              ? '?'
                              : (m['name'] ?? '').toString()[0].toUpperCase(),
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
                    hintText: _tr(
                      'اكتب رسالة…',
                      'اكتب رسالة…',
                      'Write a message…',
                    ),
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
                style: IconButton.styleFrom(backgroundColor: KivooTheme.violet),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
