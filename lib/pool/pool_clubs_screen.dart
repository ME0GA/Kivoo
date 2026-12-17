import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';
import 'pool_club_view.dart';
import 'pool_landscape.dart';
import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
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

/// Clubs — landscape redesign (brief 2026-12-11): three tabs (My Club /
/// Search / Chat) in the hub identity, frosted-glass panels over the
/// hub backdrop, 1600x900 reference canvas like the profile screen.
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
    this.debugInitialClub,
    this.debugInitialMembers,
    this.debugInitialChat,
    this.debugInitialTab = 0,
    this.debugShowRelegation = false,
    this.debugSeeded = false,
    this.debugInitialClubs,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams: seed a joined state without a server.
  final PoolClubInfo? debugInitialClub;
  final List<PoolClubMember>? debugInitialMembers;
  final List<Map<String, String>>? debugInitialChat;
  final int debugInitialTab;
  final bool debugShowRelegation;
  final bool debugSeeded;
  final List<PoolClubInfo>? debugInitialClubs;

  @override
  State<PoolClubsScreen> createState() => _PoolClubsScreenState();
}

class _PoolClubsScreenState extends State<PoolClubsScreen> {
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

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  String _tr(String eg, String sa, String en) =>
      widget.currentLanguage == 'English'
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
      ? sa
      : eg;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.debugInitialTab;
    if (widget.debugSeeded) {
      _loading = false;
      _clubs = widget.debugInitialClubs ?? _clubs;
    }
    if (widget.debugInitialClub != null) {
      _myClub = widget.debugInitialClub;
      _members = widget.debugInitialMembers ?? const [];
      _chat = widget.debugInitialChat ?? const [];
      _clubs = widget.debugInitialClubs ?? <PoolClubInfo>[widget.debugInitialClub!];
      _loading = false;
    } else if (!widget.debugSeeded) {
      _load();
    }
    if (widget.debugShowRelegation) {
      _maybeShowRelegation(const <String, dynamic>{'relegated': true});
    }
    if (!widget.debugSeeded) _service.ensureListening();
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
    await PoolLeaderboardService().trophies();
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

  void _maybeShowRelegation(Map<String, dynamic>? myData) {
    if (_relegationShown || myData == null) return;
    if (myData['relegated'] != true) return;
    _relegationShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => _glassDialog(
          context,
          icon: Icons.trending_down_rounded,
          title: _tr(
            'ناديك اتنقل لتحت!',
            'تم هبوط ناديك!',
            'Your Club has been relegated!',
          ),
          body: _tr(
            'ناديك خلّص الأسبوع في آخر الترتيب، فنزل درجة. العب ماتشات النادي الأسبوع ده عشان ترجع تاني!',
            'أنهى ناديك الأسبوع في أسفل الترتيب فهبط درجة. العب مباريات النادي هذا الأسبوع لتعود!',
            'Your club finished the week at the bottom, so it dropped one league. Play club matches this week to climb back!',
          ),
          actionLabel: _tr('تمام', 'حسنًا', 'OK'),
          onAction: () => Navigator.of(context).pop(),
        ),
      );
    });
  }

  Future<void> _createClub() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _glassDialog(
        context,
        icon: Icons.shield_rounded,
        title: _tr('اعمل نادي', 'أنشئ ناديًا', 'Create a Club'),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: _softWhite, fontSize: 17),
          decoration: InputDecoration(
            hintText: _tr('اسم النادي', 'اسم النادي', 'Club name'),
            hintStyle: TextStyle(color: _softWhite.withValues(alpha: 0.4)),
            filled: true,
            fillColor: Colors.white.withValues(alpha: 0.07),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(13),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actionLabel: _tr('اعمل', 'أنشئ', 'Create'),
        onAction: () => Navigator.of(context).pop(controller.text.trim()),
        cancelLabel: _tr('إلغاء', 'إلغاء', 'Cancel'),
      ),
    );
    if (name == null || name.isEmpty) return;
    if (!mounted) return;
    if (!_service.isOnline) {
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

  // ---- shared pieces ----

  Widget _glassDialog(
    BuildContext context, {
    required IconData icon,
    required String title,
    String? body,
    Widget? content,
    required String actionLabel,
    required VoidCallback onAction,
    String? cancelLabel,
  }) {
    return Dialog(
      backgroundColor: Colors.transparent,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: Container(
            width: 520,
            padding: const EdgeInsets.all(28),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22).withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _violet.withValues(alpha: 0.18),
                    border: Border.all(color: _gold.withValues(alpha: 0.7)),
                  ),
                  child: Icon(icon, color: _gold, size: 34),
                ),
                const SizedBox(height: 18),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (body != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.75),
                      fontSize: 16,
                      height: 1.5,
                    ),
                  ),
                ],
                if (content != null) ...<Widget>[
                  const SizedBox(height: 18),
                  content,
                ],
                const SizedBox(height: 24),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    if (cancelLabel != null) ...<Widget>[
                      OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _softWhite,
                          side: BorderSide(
                            color: Colors.white.withValues(alpha: 0.3),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 26,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          cancelLabel,
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    FilledButton(
                      onPressed: onAction,
                      style: FilledButton.styleFrom(
                        backgroundColor: _gold,
                        foregroundColor: const Color(0xFF201600),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 34,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: Text(
                        actionLabel,
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(22),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.42),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _sectionTitle(String en, String ar) {
    return Row(
      children: <Widget>[
        Container(width: 26, height: 2, color: _gold),
        const SizedBox(width: 10),
        Text(
          widget.currentLanguage == 'English' ? en : ar,
          style: TextStyle(
            fontFamily:
                widget.currentLanguage == 'English' ? 'Cinzel' : 'Cairo',
            color: _softWhite,
            fontSize: 19,
            fontWeight: FontWeight.w800,
            letterSpacing: widget.currentLanguage == 'English' ? 2.2 : 0,
          ),
        ),
      ],
    );
  }

  Color _leagueColor(String league) {
    switch (league.toLowerCase()) {
      case 'gold':
        return _gold;
      case 'silver':
        return const Color(0xFFC0C8D8);
      case 'platinum':
        return const Color(0xFF7DD3FC);
      default:
        return const Color(0xFFD08A4E);
    }
  }

  /// Code-drawn club crest: shield outline, gold ring, club initial.
  Widget _crest(String name, {double size = 64}) {
    final initial =
        name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF42245B), Color(0xFF1A1028)],
        ),
        border: Border.all(color: _gold, width: size / 32),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _violet.withValues(alpha: 0.4),
            blurRadius: size / 4,
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          Icon(
            Icons.shield_rounded,
            color: _violet.withValues(alpha: 0.55),
            size: size * 0.72,
          ),
          Text(
            initial,
            style: TextStyle(
              fontFamily: 'Cinzel',
              color: _gold,
              fontSize: size * 0.42,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  /// The Kivoo mark in the same gold-ringed circle the club crests use. The
  /// empty state used to pass 'K' as if it were a club initial, which drew the
  /// old letterform; the brand mark replaces it.
  Widget _brandCrest({double size = 64}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[Color(0xFF42245B), Color(0xFF1A1028)],
        ),
        border: Border.all(color: _gold, width: size / 32),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: _violet.withValues(alpha: 0.4),
            blurRadius: size / 4,
          ),
        ],
      ),
      padding: EdgeInsets.all(size * 0.18),
      child: Image.asset(
        'assets/hub/kivoo_mark.png',
        fit: BoxFit.contain,
      ),
    );
  }

  Widget _leagueBadge(String league) {
    final color = _leagueColor(league);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.65)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(Icons.military_tech_rounded, size: 16, color: color),
          const SizedBox(width: 6),
          Text(
            league,
            style: TextStyle(
              color: color,
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _questBar(int progress, int target, {bool labelled = true}) {
    final ratio = target == 0 ? 0.0 : (progress / target).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (labelled) ...<Widget>[
          Row(
            children: <Widget>[
              Text(
                _tr('مهمة النادي الأسبوعية', 'مهمة النادي الأسبوعية',
                    'Weekly Club Quest'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.75),
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  '$progress / $target',
                  style: const TextStyle(
                    color: _gold,
                    fontSize: 15,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 10,
            backgroundColor: Colors.white.withValues(alpha: 0.12),
            valueColor: const AlwaysStoppedAnimation<Color>(_gold),
          ),
        ),
      ],
    );
  }

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final hasClub = _myClub != null;
    final tabs = <(int, String, String)>[
      (0, 'MY CLUB', 'ناديّ'),
      (1, 'SEARCH', 'بحث'),
      (2, 'CHAT', 'الشات'),
    ];

    final Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator(color: _gold));
    } else if (_tabIndex == 1) {
      body = _searchTab();
    } else if (_tabIndex == 2) {
      body = hasClub ? _chatTab() : _chatEmpty();
    } else {
      body = hasClub ? _myClubTab() : _emptyState();
    }

    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.png', fit: BoxFit.cover),
            ColoredBox(
              color: const Color(0xFF0B0805).withValues(alpha: 0.34),
            ),
            FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: 1600,
                height: 900,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(36, 26, 36, 30),
                  child: Column(
                    children: <Widget>[
                      // ---- Top bar ----
                      Row(
                        children: <Widget>[
                          Material(
                            color: const Color(0xFF1A1028)
                                .withValues(alpha: 0.86),
                            shape: CircleBorder(
                              side: BorderSide(
                                color: _violet.withValues(alpha: 0.5),
                              ),
                            ),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => Navigator.of(context).pop(),
                              child: const SizedBox(
                                width: 54,
                                height: 54,
                                child: Icon(
                                  Icons.arrow_back_rounded,
                                  color: _gold,
                                  size: 27,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 18),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              const Text(
                                'CLUBS',
                                style: TextStyle(
                                  fontFamily: 'Cinzel',
                                  color: _softWhite,
                                  fontSize: 30,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 4,
                                  height: 1,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _tr('النوادي', 'النوادي', 'Kivoo Pool'),
                                style: TextStyle(
                                  color: _softWhite.withValues(alpha: 0.6),
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          // ---- Tabs ----
                          Container(
                            padding: const EdgeInsets.all(5),
                            decoration: BoxDecoration(
                              color: const Color(0xFF140D22)
                                  .withValues(alpha: 0.55),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (final tab in tabs)
                                  _tabButton(tab.$1, tab.$2, tab.$3),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 22),
                      Expanded(child: body),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tabButton(int index, String en, String ar) {
    final selected = _tabIndex == index;
    return Material(
      color: selected ? _violet : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _tabIndex = index),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 13),
          decoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _gold.withValues(alpha: 0.8)),
                )
              : null,
          child: Text(
            widget.currentLanguage == 'English' ? en : ar,
            style: TextStyle(
              fontFamily:
                  widget.currentLanguage == 'English' ? 'Cinzel' : 'Cairo',
              color: selected
                  ? Colors.white
                  : _softWhite.withValues(alpha: 0.65),
              fontSize: 17,
              fontWeight: FontWeight.w800,
              letterSpacing: widget.currentLanguage == 'English' ? 1.6 : 0,
            ),
          ),
        ),
      ),
    );
  }

  // ---- My Club ----

  Widget _myClubTab() {
    final club = _myClub!;
    final onlineCount = _members.where((m) => m.online).length;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Identity panel
        SizedBox(
          width: 440,
          child: _panel(
            child: Column(
              children: <Widget>[
                const SizedBox(height: 10),
                _crest(club.name, size: 150),
                const SizedBox(height: 20),
                Text(
                  club.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 34,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 12),
                _leagueBadge(club.league),
                const SizedBox(height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      Icons.group_rounded,
                      color: _softWhite.withValues(alpha: 0.7),
                      size: 21,
                    ),
                    const SizedBox(width: 8),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${club.members} / ${club.maxMembers}',
                        style: const TextStyle(
                          color: _softWhite,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFF22C55E),
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      _tr('$onlineCount متصل', '$onlineCount متصل',
                          '$onlineCount online'),
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.75),
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                _questBar(club.questProgress, club.questTarget),
                const Spacer(),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _notYet(_tr('دعوة الأعضاء',
                            'دعوة الأعضاء', 'Inviting members')),
                        icon: const Icon(Icons.person_add_rounded, size: 20),
                        label: Text(
                          _tr('ادعُ أعضاء', 'ادعُ أعضاء', 'Invite'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: _gold,
                          foregroundColor: const Color(0xFF201600),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _notYet(_tr('إعدادات النادي',
                            'إعدادات النادي', 'Club settings')),
                        icon: const Icon(Icons.settings_rounded, size: 20),
                        label: Text(
                          _tr('الإعدادات', 'الإعدادات', 'Settings'),
                          style: const TextStyle(
                            fontFamily: 'Cairo',
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: _softWhite,
                          side: BorderSide(
                            color: _violet.withValues(alpha: 0.6),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 24),
        // Members panel
        Expanded(
          child: _panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(child: _sectionTitle('MEMBERS', 'الأعضاء')),
                    TextButton(
                      onPressed: () => _notYet(_tr('قائمة الأعضاء الكاملة',
                          'قائمة الأعضاء الكاملة', 'The full member list')),
                      child: Text(
                        _tr('عرض الكل', 'عرض الكل', 'View all'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: _gold,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Expanded(
                  child: _members.isEmpty
                      ? Center(
                          child: Text(
                            _tr('لسه مفيش أعضاء ظاهرين', 'لا أعضاء ظاهرون بعد',
                                'No members to show yet'),
                            style: TextStyle(
                              color: _softWhite.withValues(alpha: 0.55),
                              fontSize: 16,
                            ),
                          ),
                        )
                      : ListView.separated(
                          itemCount: _members.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (context, i) =>
                              _memberRow(_members[i]),
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _memberRow(PoolClubMember m) {
    final isLeader = m.rank == PoolClubRank.leader;
    final isVice = m.rank == PoolClubRank.vice;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: isLeader ? 0.09 : 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isLeader
              ? _gold.withValues(alpha: 0.55)
              : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Row(
        children: <Widget>[
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    colors: <Color>[Color(0xFF42245B), Color(0xFF1A1028)],
                  ),
                  border: Border.all(
                    color: isLeader
                        ? _gold
                        : Colors.white.withValues(alpha: 0.2),
                    width: isLeader ? 2 : 1,
                  ),
                ),
                child: Center(
                  child: Text(
                    m.initial.toUpperCase(),
                    style: const TextStyle(
                      color: _softWhite,
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                right: 0,
                child: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: m.online
                        ? const Color(0xFF22C55E)
                        : Colors.white.withValues(alpha: 0.25),
                    border: Border.all(
                      color: const Color(0xFF140D22),
                      width: 2,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        m.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _softWhite,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (isLeader || isVice) ...<Widget>[
                      const SizedBox(width: 9),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: (isLeader ? _gold : _violet)
                              .withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: (isLeader ? _gold : _violet)
                                .withValues(alpha: 0.7),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              isLeader
                                  ? Icons.workspace_premium_rounded
                                  : Icons.star_rounded,
                              size: 13,
                              color: isLeader ? _gold : _violet,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              isLeader
                                  ? _tr('القائد', 'القائد', 'Leader')
                                  : _tr('النائب', 'النائب', 'Vice'),
                              style: TextStyle(
                                color: isLeader ? _gold : _violet,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  m.online
                      ? _tr('متصل دلوقتي', 'متصل الآن', 'Online now')
                      : _tr('غير متصل', 'غير متصل', 'Offline'),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.5),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (m.level != null) ...<Widget>[
            _memberStat('LV', '${m.level}'),
            const SizedBox(width: 26),
          ],
          if (m.trophies != null) _memberStat('🏆', '${m.trophies}'),
        ],
      ),
    );
  }

  Widget _memberStat(String label, String value) {
    return Column(
      children: <Widget>[
        Text(
          value,
          style: const TextStyle(
            color: _softWhite,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            color: _softWhite.withValues(alpha: 0.5),
            fontSize: 12,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  // ---- Empty state ----

  Widget _emptyState() {
    return Center(
      child: SizedBox(
        width: 640,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(44, 40, 44, 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _brandCrest(size: 168),
              const SizedBox(height: 26),
              Text(
                _tr('لسه مش في نادي', 'لست في نادٍ بعد', 'No club yet'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _tr(
                  'انضم لنادي والعب ماتشات جماعية، كمّل مهام أسبوعية، واطلع بالدوري مع فريقك.',
                  'انضم إلى نادٍ والعب مباريات جماعية، وأكمل مهام أسبوعية، واصعد بالدوري مع فريقك.',
                  'Join a club to play team matches, finish weekly quests, and climb the league together.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.72),
                  fontSize: 17,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 30),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _createClub,
                  icon: const Icon(Icons.add_rounded, size: 22),
                  label: Text(
                    _tr('اعمل نادي', 'أنشئ ناديًا', 'CREATE CLUB'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: _gold,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(vertical: 17),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 13),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => setState(() => _tabIndex = 1),
                  icon: const Icon(Icons.search_rounded, size: 21),
                  label: Text(
                    _tr('دوّر على نادي', 'ابحث عن نادٍ', 'FIND A CLUB'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _softWhite,
                    side: BorderSide(color: _violet.withValues(alpha: 0.65)),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---- Search ----

  Widget _searchTab() {
    final query = _searchController.text.trim().toLowerCase();
    final shown = query.isEmpty
        ? _clubs
        : _clubs.where((c) => c.name.toLowerCase().contains(query)).toList();
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: _softWhite, fontSize: 17),
                decoration: InputDecoration(
                  hintText: _tr('دوّر على نادي', 'ابحث عن نادٍ', 'Search clubs'),
                  hintStyle:
                      TextStyle(color: _softWhite.withValues(alpha: 0.4)),
                  prefixIcon: Icon(
                    Icons.search_rounded,
                    color: _softWhite.withValues(alpha: 0.6),
                    size: 24,
                  ),
                  filled: true,
                  fillColor: const Color(0xFF140D22).withValues(alpha: 0.55),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: _violet),
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 17),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 16),
            FilledButton.icon(
              onPressed: _createClub,
              icon: const Icon(Icons.add_rounded, size: 21),
              label: Text(
                _tr('اعمل نادي جديد', 'أنشئ ناديًا جديدًا',
                    'CREATE A NEW CLUB'),
                style: const TextStyle(
                  fontFamily: 'Cairo',
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: _gold,
                foregroundColor: const Color(0xFF201600),
                padding:
                    const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Expanded(
          child: shown.isEmpty
              ? Center(
                  child: Text(
                    _tr('مفيش نوادي مطابقة', 'لا نوادٍ مطابقة',
                        'No clubs match'),
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.55),
                      fontSize: 17,
                    ),
                  ),
                )
              : GridView.builder(
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 16,
                    childAspectRatio: 3.1,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => _clubCard(shown[i]),
                ),
        ),
      ],
    );
  }

  Widget _clubCard(PoolClubInfo club) {
    final mine = club.isMine || (_myClub != null && club.id == _myClub!.id);
    return _panel(
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
      child: Row(
        children: <Widget>[
          _crest(club.name, size: 86),
          const SizedBox(width: 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        club.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: _softWhite,
                          fontSize: 23,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _leagueBadge(club.league),
                  ],
                ),
                const SizedBox(height: 7),
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.group_rounded,
                      size: 18,
                      color: _softWhite.withValues(alpha: 0.65),
                    ),
                    const SizedBox(width: 7),
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        '${club.members} / ${club.maxMembers}',
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.8),
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 11),
                _questBar(club.questProgress, club.questTarget),
              ],
            ),
          ),
          const SizedBox(width: 20),
          mine
              ? Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                  decoration: BoxDecoration(
                    color: _gold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: _gold.withValues(alpha: 0.7)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      const Icon(Icons.check_rounded, color: _gold, size: 19),
                      const SizedBox(width: 7),
                      Text(
                        _tr('ناديّ', 'ناديّ', 'MY CLUB'),
                        style: const TextStyle(
                          fontFamily: 'Cairo',
                          color: _gold,
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                )
              : FilledButton(
                  onPressed: () async {
                    if (!_service.isOnline) return;
                    final res = await _service.joinClub(club.id);
                    if (res['ok'] == true && mounted) _load();
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: _violet,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 34,
                      vertical: 16,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: _gold.withValues(alpha: 0.7)),
                    ),
                  ),
                  child: Text(
                    _tr('انضم', 'انضم', 'JOIN'),
                    style: const TextStyle(
                      fontFamily: 'Cairo',
                      fontSize: 16.5,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
        ],
      ),
    );
  }

  // ---- Chat ----

  Widget _chatEmpty() {
    return Center(
      child: SizedBox(
        width: 600,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(44, 38, 44, 38),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _violet.withValues(alpha: 0.16),
                  border: Border.all(color: _gold.withValues(alpha: 0.65)),
                ),
                child: const Icon(
                  Icons.forum_rounded,
                  color: _gold,
                  size: 40,
                ),
              ),
              const SizedBox(height: 22),
              Text(
                _tr('شات النادي', 'محادثة النادي', 'Club Chat'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _tr(
                  'شات النادي بيبقى متاح بعد ما تنضم لنادي. انضم أو اعمل ناديك وابدأ الكلام مع فريقك.',
                  'تصبح محادثة النادي متاحة بعد الانضمام إلى نادٍ. انضم أو أنشئ ناديك وابدأ الحديث مع فريقك.',
                  'Club chat becomes available after you join a club. Join or create one and start talking with your team.',
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.72),
                  fontSize: 16.5,
                  height: 1.55,
                ),
              ),
              const SizedBox(height: 26),
              FilledButton(
                onPressed: () => setState(() => _tabIndex = 1),
                style: FilledButton.styleFrom(
                  backgroundColor: _gold,
                  foregroundColor: const Color(0xFF201600),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 36, vertical: 15),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  _tr('دوّر على نادي', 'ابحث عن نادٍ', 'FIND A CLUB'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chatTab() {
    return _panel(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 20),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              _crest(_myClub!.name, size: 46),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      _myClub!.name,
                      style: const TextStyle(
                        color: _softWhite,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      _tr(
                        '${_members.where((m) => m.online).length} متصل دلوقتي',
                        '${_members.where((m) => m.online).length} متصل الآن',
                        '${_members.where((m) => m.online).length} online now',
                      ),
                      style: TextStyle(
                        color: _softWhite.withValues(alpha: 0.55),
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              _leagueBadge(_myClub!.league),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: Colors.white.withValues(alpha: 0.12), height: 1),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 18),
              itemCount: _chat.length,
              itemBuilder: (context, i) => _chatBubble(_chat[i]),
            ),
          ),
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: _chatController,
                  style: const TextStyle(color: _softWhite, fontSize: 16.5),
                  decoration: InputDecoration(
                    hintText: _tr(
                      'اكتب رسالة لفريقك…',
                      'اكتب رسالة لفريقك…',
                      'Message your club…',
                    ),
                    hintStyle:
                        TextStyle(color: _softWhite.withValues(alpha: 0.4)),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.06),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                  ),
                  onSubmitted: (_) => _sendChat(),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: _sendChat,
                icon: const Icon(Icons.send_rounded, size: 20),
                label: Text(
                  _tr('ابعت', 'أرسل', 'Send'),
                  style: const TextStyle(
                    fontFamily: 'Cairo',
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _violet,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 26, vertical: 17),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                    side: BorderSide(color: _gold.withValues(alpha: 0.7)),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chatBubble(Map<String, String> m) {
    final name = m['name'] ?? '';
    final mine = name == widget.myName;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment:
            mine ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (!mine) ...<Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(
                  colors: <Color>[Color(0xFF42245B), Color(0xFF1A1028)],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.2),
                ),
              ),
              child: Center(
                child: Text(
                  name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Flexible(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 720),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              decoration: BoxDecoration(
                color: mine
                    ? _violet.withValues(alpha: 0.85)
                    : Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(16),
                  topRight: const Radius.circular(16),
                  bottomLeft: Radius.circular(mine ? 16 : 4),
                  bottomRight: Radius.circular(mine ? 4 : 16),
                ),
                border: Border.all(
                  color: mine
                      ? _gold.withValues(alpha: 0.45)
                      : Colors.white.withValues(alpha: 0.10),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    mine ? _tr('انت', 'أنت', 'You') : name,
                    style: TextStyle(
                      color: mine ? _gold : const Color(0xFFC4B5FD),
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    m['text'] ?? '',
                    style: const TextStyle(
                      color: _softWhite,
                      fontSize: 16.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
