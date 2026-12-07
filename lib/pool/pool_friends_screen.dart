import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widgets/app_banner.dart';
import 'pool_leaderboard.dart';
import 'pool_online_service.dart';
import 'pool_online_ui.dart';
import 'pool_queue_match_screen.dart';
import 'pool_venues_screen.dart';
import 'pool_vs_screen.dart';
import 'pool_shell.dart';

/// A friend row as the server sends it (or the offline preview).
class PoolFriendInfo {
  const PoolFriendInfo({
    required this.uid,
    required this.name,
    this.trophies = 0,
    this.status = 'offline',
    this.lastSeenText = '',
    this.isSuggested = false,
  });

  factory PoolFriendInfo.fromJson(Map<String, dynamic> json) =>
      PoolFriendInfo(
        uid: json['uid']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Player',
        trophies: (json['trophies'] as num?)?.toInt() ?? 0,
        status: json['status']?.toString() ?? 'offline',
        lastSeenText: json['lastSeenText']?.toString() ?? '',
        isSuggested: json['isSuggested'] == true,
      );

  final String uid;
  final String name;
  final int trophies;

  /// 'online' | 'away' | 'offline' — 'recently' is shown via
  /// [lastSeenText] ("was recently online").
  final String status;
  final String lastSeenText;
  final bool isSuggested;
}

/// An incoming friend request, as the server sends it in the `friends`
/// reply (`requests: [{id, fromUid, fromName}]`). Accepting calls
/// `pool:request {kind: 'friendAccept', friendRequestId}`; declining
/// calls `friendDecline` with the same id.
class PoolFriendRequest {
  const PoolFriendRequest({
    required this.id,
    required this.fromUid,
    required this.fromName,
  });

  factory PoolFriendRequest.fromJson(Map<String, dynamic> json) =>
      PoolFriendRequest(
        id: json['id']?.toString() ?? '',
        fromUid: json['fromUid']?.toString() ?? '',
        fromName: json['fromName']?.toString() ?? 'Player',
      );

  final String id;
  final String fromUid;
  final String fromName;
}

/// With Friends (audit item 5): search, Friends / Suggested / Activity
/// tabs, friend cards with gift + Challenge, tournament lobby + lobby
/// code, Invite Friends, Add by Unique ID.
///
/// Presence (audit item 10) lives here too: a friend who "was recently
/// online" shows a "Challenge in London?" prompt, and the hub's
/// "Play someone new!" popup is fed by the Suggested tab.
class PoolFriendsScreen extends StatefulWidget {
  const PoolFriendsScreen({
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
  State<PoolFriendsScreen> createState() => _PoolFriendsScreenState();
}

enum _FriendsTab { friends, suggested, activity }

class _PoolFriendsScreenState extends State<PoolFriendsScreen> {
  final _service = PoolOnlineService.instance;
  final _searchController = TextEditingController();
  _FriendsTab _tab = _FriendsTab.friends;
  List<PoolFriendInfo> _friends = const [];
  List<PoolFriendInfo> _suggested = const [];
  List<PoolFriendRequest> _requests = const [];
  List<String> _activity = const [];
  bool _loading = true;
  String _lobbyCode = '';
  bool _searching = false;

  /// True while a challenge I sent is still unanswered: only then does
  /// the `pool:matched` listener below open a VS screen — a match
  /// found from the venues queue belongs to the venues screen, not to
  /// this one (both screens can sit in the route stack at once).
  bool _awaitingChallengeAccept = false;

  /// Match ids a VS screen was already opened for, so a duplicated
  /// `pool:matched` / `pool:challengeAccepted` can never stack two
  /// VS screens for the same match.
  final Set<String> _openedMatchIds = <String>{};

  @override
  void initState() {
    super.initState();
    _load();
    _service.ensureListening();
    _service.onPresence.listen((p) {
      if (!mounted) return;
      final uid = p['uid']?.toString();
      if (uid == null) return;
      setState(() {
        _friends = _friends
            .map(
              (f) => f.uid == uid
                  ? PoolFriendInfo(
                      uid: f.uid,
                      name: f.name,
                      trophies: f.trophies,
                      status: p['status']?.toString() ?? f.status,
                      lastSeenText: f.lastSeenText,
                      isSuggested: f.isSuggested,
                    )
                  : f,
            )
            .toList();
      });
    });
    _service.onChallengeAccepted.listen((m) {
      if (!mounted) return;
      _awaitingChallengeAccept = false;
      if (m['accepted'] != true) {
        AppBanner.show(
          context,
          _tr('الخصم رفض التحدي', 'رفض الخصم التحدي', 'Challenge declined'),
          type: AppBannerType.info,
        );
        return;
      }
      // A challenge I sent was accepted — I am the challenger-side
      // acceptor here (the server's payload carries the match).
      AppBanner.show(
        context,
        _tr('قبل التحدي! الماتش هيبدأ', 'قُبل التحدي! ستبدأ المباراة', 'Challenge accepted! Match starting'),
        type: AppBannerType.success,
      );
      _openVsFromPayload(m);
    });
    // An incoming challenge: Accept / Decline. Answering calls
    // respondChallenge; on accept the challenger gets pool:matched and
    // I get onChallengeAccepted (above), which opens the VS screen.
    _service.onChallenge.listen((c) {
      if (!mounted) return;
      // Only interrupt when this screen is the one on top.
      if (ModalRoute.of(context)?.isCurrent != true) return;
      final challengeId = c['challengeId']?.toString() ?? '';
      final fromName = c['fromName']?.toString() ?? 'Player';
      final venueId = c['venueId']?.toString() ?? 'london';
      final entryFee = (c['entryFee'] as num?)?.toInt() ?? 0;
      if (challengeId.isEmpty) return;
      final venue = kPoolVenues.firstWhere(
        (v) => v.id == venueId,
        orElse: () => kPoolVenues.first,
      );
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF14102A),
          title: Text(
            _tr(
              '$fromName بيتحدّاك في ${venue.cityEn}!',
              '$fromName يتحداك في ${venue.cityEn}!',
              '$fromName challenges you in ${venue.cityEn}!',
            ),
            style: const TextStyle(color: Colors.white),
          ),
          content: Text(
            entryFee > 0
                ? _tr(
                    'رسوم الدخول: $entryFee عملة — الفايز ياخد ${entryFee * 2} عملة.',
                    'رسوم الدخول: $entryFee عملة — الفائز يأخذ ${entryFee * 2} عملة.',
                    'Entry fee: $entryFee coins — winner takes ${entryFee * 2} coins.',
                  )
                : _tr(
                    'ماتش ودي من غير رسوم دخول.',
                    'مباراة ودية بدون رسوم دخول.',
                    'A friendly match with no entry fee.',
                  ),
            style: const TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _service.respondChallenge(
                  challengeId: challengeId,
                  accept: false,
                );
              },
              child: Text(_tr('ارفض', 'ارفض', 'Decline')),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
                _service.respondChallenge(
                  challengeId: challengeId,
                  accept: true,
                );
              },
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF22C55E),
                foregroundColor: Colors.white,
              ),
              child: Text(_tr('اقبل', 'اقبل', 'Accept')),
            ),
          ],
        ),
      );
    });
    // Challenger side: when my challenge is accepted the server sends
    // me pool:matched (same payload as the venues queue). Only while a
    // challenge I sent is outstanding — see [_awaitingChallengeAccept].
    _service.onMatched.listen((m) {
      if (!mounted || !_awaitingChallengeAccept) return;
      _awaitingChallengeAccept = false;
      _openVsFromPayload(m);
    });
  }

  /// Open the VS screen for a `pool:matched` / `pool:challengeAccepted`
  /// payload (same shape both ways: matchId, opponent, entryFee,
  /// venueId, yourSeat). The VS screen's Start button opens the queue
  /// match screen. No-op when this match already has a VS screen.
  Future<void> _openVsFromPayload(Map<String, dynamic> m) async {
    final matchId = m['matchId']?.toString() ?? '';
    if (matchId.isEmpty || _openedMatchIds.contains(matchId)) return;
    if (m['opponent'] is! Map) return;
    _openedMatchIds.add(matchId);
    final opponent = PoolOnlinePlayer.fromJson(
      Map<String, dynamic>.from(m['opponent'] as Map),
    );
    final venue = kPoolVenues.firstWhere(
      (v) => v.id == (m['venueId']?.toString() ?? 'london'),
      orElse: () => kPoolVenues.first,
    );
    final entryFee = (m['entryFee'] as num?)?.toInt() ?? venue.entryFee;
    final mySeat = (m['yourSeat'] as num?)?.toInt() ?? 0;
    var trophies = 0;
    try {
      trophies = await PoolLeaderboardService().trophies();
    } catch (_) {
      // The VS screen shows 0 rather than blocking the match.
    }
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
          myTrophies: trophies,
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
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_service.isOnline) {
      final res = await _service.fetchFriends();
      if (res['ok'] == true && res['data'] is Map) {
        final data = res['data'] as Map<String, dynamic>;
        final friends = (data['friends'] as List?) ?? const [];
        final suggested = (data['suggested'] as List?) ?? const [];
        final activity = (data['activity'] as List?) ?? const [];
        final requests = (data['requests'] as List?) ?? const [];
        if (mounted) {
          setState(() {
            _friends = friends.where((e) => e is Map)
                .map(
                  (e) => PoolFriendInfo.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList();
            _suggested = suggested.where((e) => e is Map)
                .map(
                  (e) => PoolFriendInfo.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList();
            _requests = requests.where((e) => e is Map)
                .map(
                  (e) => PoolFriendRequest.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList();
            _activity = activity.where((e) => e != null).map((e) => e.toString()).toList();
            _loading = false;
          });
          return;
        }
      }
    }
    // Offline preview — clearly labelled, never fake live friends.
    if (mounted) {
      setState(() {
        _friends = const [];
        _suggested = const [
          PoolFriendInfo(
            uid: 'preview-1',
            name: 'PoolFan_99',
            trophies: 340,
            status: 'online',
            isSuggested: true,
          ),
          PoolFriendInfo(
            uid: 'preview-2',
            name: 'CairoShark',
            trophies: 720,
            status: 'offline',
            lastSeenText: 'was recently online',
            isSuggested: true,
          ),
        ];
        _activity = const [
          'CairoShark won a 1,000-coin match in Tokyo',
          'PoolFan_99 reached Gold league',
        ];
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

  Future<void> _search() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    setState(() => _searching = true);
    if (_service.isOnline) {
      final res = await _service.searchUsers(q);
      if (res['ok'] == true && res['data'] is Map && mounted) {
        final users = (res['data']['users'] as List?) ?? const [];
        setState(() {
          _suggested = users
              .map(
                (e) => PoolFriendInfo.fromJson(
                  Map<String, dynamic>.from(e as Map),
                ),
              )
              .toList();
          _tab = _FriendsTab.suggested;
          _searching = false;
        });
        return;
      }
    }
    if (mounted) setState(() => _searching = false);
  }

  void _challenge(PoolFriendInfo friend) {
    if (!_service.isOnline) {
      AppBanner.show(
        context,
        _tr(
          'لازم تكون متصل بالسيرفر عشان تتحدى صحابك',
          'يجب أن تكون متصلًا بالخادم لتتحدى أصدقاءك',
          'Connect to the server to challenge friends',
        ),
        type: AppBannerType.error,
      );
      return;
    }
    _service.sendChallenge(toUid: friend.uid, venueId: 'london');
    _awaitingChallengeAccept = true;
    AppBanner.show(
      context,
      _tr(
        'بعت التحدي لـ ${friend.name} في لندن',
        'أرسلت التحدي إلى ${friend.name} في لندن',
        'Challenge sent to ${friend.name} in London',
      ),
      type: AppBannerType.success,
    );
  }

  void _gift(PoolFriendInfo friend) {
    // Gift flow lives in the Inbox screen; this is the quick entry.
    AppBanner.show(
      context,
      _tr(
        'ابعت هدية من شاشة الهدايا (Inbox)',
        'أرسل هدية من شاشة الهدايا (Inbox)',
        'Send a gift from the Inbox screen',
      ),
      type: AppBannerType.info,
    );
  }

  Future<void> _acceptRequest(PoolFriendRequest request) async {
    final res = await _service.friendAccept(request.id);
    if (!mounted) return;
    if (res['ok'] == true) {
      AppBanner.show(
        context,
        _tr(
          'بقيتوا صحاب مع ${request.fromName} 🎱',
          'أصبحتما صديقين مع ${request.fromName} 🎱',
          'You are now friends with ${request.fromName} 🎱',
        ),
        type: AppBannerType.success,
      );
      await _load();
    } else {
      AppBanner.show(
        context,
        _tr(
          'الطلب ده مش موجود أو اتقبل قبل كده',
          'هذا الطلب غير موجود أو قُبل من قبل',
          'This request no longer exists',
        ),
        type: AppBannerType.error,
      );
    }
  }

  Future<void> _declineRequest(PoolFriendRequest request) async {
    await _service.friendDecline(request.id);
    if (!mounted) return;
    setState(() => _requests = _requests.where((r) => r.id != request.id).toList());
  }

  void _addByUniqueId() {
    final controller = TextEditingController();
    // The dialog builder's context is deactivated once the dialog
    // pops, so the banner below uses the State's context, captured here.
    final stateContext = context;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('ضيف بالـ ID', 'أضف بالمعرّف', 'Add by Unique ID'),
          style: const TextStyle(color: Colors.white),
        ),
        content: TextField(
          controller: controller,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: _tr('مثال: KIVOO-123456', 'مثال: KIVOO-123456', 'e.g. KIVOO-123456'),
            hintStyle: const TextStyle(color: Colors.white38),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
              borderRadius: BorderRadius.circular(10),
            ),
            focusedBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: KivooTheme.violet),
              borderRadius: BorderRadius.all(Radius.circular(10)),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(_tr('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () {
              final id = controller.text.trim();
              Navigator.of(context).pop();
              if (id.isEmpty) return;
              _service.friendRequest(id);
              AppBanner.show(
                stateContext,
                _tr('بعت طلب صداقة لـ $id', 'أرسلت طلب صداقة إلى $id', 'Friend request sent to $id'),
                type: AppBannerType.success,
              );
            },
            child: Text(_tr('ابعت طلب', 'أرسل طلبًا', 'Send request')),
          ),
        ],
      ),
    );
  }

  void _createLobby() {
    final code = (100000 + DateTime.now().millisecond % 900000).toString();
    setState(() => _lobbyCode = code);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF14102A),
        title: Text(
          _tr('لوبي البطولة', 'لوبي البطولة', 'Tournament Lobby'),
          style: const TextStyle(color: Colors.white),
        ),
        content: Text(
          _tr(
            'كود اللوبي: $code\nابعت الكود لصحابك عشان يدخلوا البطولة.',
            'رمز اللوبي: $code\nأرسل الرمز لأصدقائك لينضموا إلى البطولة.',
            'Lobby code: $code\nShare the code with your friends to join the tournament.',
          ),
          style: const TextStyle(color: Colors.white70),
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

  @override
  Widget build(BuildContext context) {
    final online = _service.isOnline;
    final m = PoolMetrics.of(context);
    return PoolScreenShell(
      metrics: m,
      dark: true,
      title: _tr('مع صحابك', 'مع أصدقائك', 'With Friends'),
      onBack: () => Navigator.of(context).pop(),
      trailing: <Widget>[if (online) const PoolLiveChip()],
      rail: <PoolRailItem>[
        PoolRailItem(
          icon: Icons.group_rounded,
          label: _tr('صحابك', 'أصدقاؤك', 'Friends'),
          selected: _tab == _FriendsTab.friends,
          onTap: () => setState(() => _tab = _FriendsTab.friends),
        ),
        PoolRailItem(
          icon: Icons.person_search_rounded,
          label: _tr('مقترحين', 'مقترحون', 'Suggested'),
          selected: _tab == _FriendsTab.suggested,
          onTap: () => setState(() => _tab = _FriendsTab.suggested),
        ),
        PoolRailItem(
          icon: Icons.bolt_rounded,
          label: _tr('النشاط', 'النشاط', 'Activity'),
          selected: _tab == _FriendsTab.activity,
          onTap: () => setState(() => _tab = _FriendsTab.activity),
        ),
        PoolRailItem(
          icon: Icons.person_add_rounded,
          label: _tr('ضيف', 'أضف', 'Add ID'),
          onTap: _addByUniqueId,
        ),
      ],
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                PoolOfflineBanner(online: online),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                  child: TextField(
                    controller: _searchController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      hintText: _tr(
                        'دوّر على لاعب بالاسم أو الـ ID',
                        'ابحث عن لاعب بالاسم أو المعرّف',
                        'Search players by name or ID',
                      ),
                      hintStyle: const TextStyle(color: Colors.white38),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Colors.white54,
                      ),
                      suffixIcon: _searching
                          ? const Padding(
                              padding: EdgeInsets.all(12),
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              ),
                            )
                          : IconButton(
                              icon: const Icon(
                                Icons.arrow_forward_rounded,
                                color: Colors.white70,
                              ),
                              onPressed: _search,
                            ),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.07),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      if (_tab == _FriendsTab.friends) ...[
                        if (_requests.isNotEmpty) ...[
                          const PoolSectionTitle('👋 Friend requests'),
                          for (final r in _requests)
                            PoolGlassCard(
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor: KivooTheme.violet
                                        .withValues(alpha: 0.3),
                                    child: Text(
                                      r.fromName.isEmpty
                                          ? '?'
                                          : r.fromName[0].toUpperCase(),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      _tr(
                                        '${r.fromName} عاوز يبقى صاحبك',
                                        '${r.fromName} يريد أن يكون صديقك',
                                        '${r.fromName} wants to be your friend',
                                      ),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  FilledButton(
                                    onPressed: () => _acceptRequest(r),
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF22C55E),
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                    ),
                                    child: Text(
                                      _tr('اقبل', 'اقبل', 'Accept'),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  OutlinedButton(
                                    onPressed: () => _declineRequest(r),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: Colors.white70,
                                      minimumSize: const Size(0, 36),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                      ),
                                      side: BorderSide(
                                        color: Colors.white.withValues(
                                          alpha: 0.25,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      _tr('ارفض', 'ارفض', 'Decline'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        if (_friends.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              _tr(
                                'لسه مفيش صحاب هنا — دوّر على لاعبين وضيفهم.',
                                'لا يوجد أصدقاء بعد — ابحث عن لاعبين وأضفهم.',
                                'No friends yet — search for players and add them.',
                              ),
                              style: const TextStyle(color: Colors.white54),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        for (final f in _friends) _friendCard(f),
                      ],
                      if (_tab == _FriendsTab.suggested) ...[
                        const PoolSectionTitle('Play someone new!'),
                        for (final f in _suggested) _friendCard(f),
                      ],
                      if (_tab == _FriendsTab.activity)
                        for (final line in _activity)
                          PoolGlassCard(
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.bolt_rounded,
                                  color: KivooTheme.goldCoin,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    line,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: _createLobby,
                                icon: const Icon(Icons.emoji_events_rounded),
                                label: Text(
                                  _tr('اعمل لوبي بطولة', 'أنشئ لوبي بطولة', 'Tournament Lobby'),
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
                                onPressed: _addByUniqueId,
                                icon: const Icon(Icons.share_rounded),
                                label: Text(
                                  _tr('ادعُ صحابك', 'ادعُ أصدقاءك', 'Invite Friends'),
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
                      if (_lobbyCode.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Text(
                            '${_tr('كود اللوبي', 'رمز اللوبي', 'Lobby code')}: $_lobbyCode',
                            style: const TextStyle(
                              color: KivooTheme.goldCoin,
                              fontWeight: FontWeight.w900,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _tabsRow() {
    Widget tab(_FriendsTab t, String label) {
      final active = _tab == t;
      return Expanded(
        child: InkWell(
          onTap: () => setState(() => _tab = t),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 9),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: active
                  ? KivooTheme.violet.withValues(alpha: 0.35)
                  : Colors.transparent,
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

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          tab(_FriendsTab.friends, _tr('صحابي', 'أصدقائي', 'Friends')),
          const SizedBox(width: 8),
          tab(_FriendsTab.suggested, _tr('مقترحين', 'مقترحون', 'Suggested')),
          const SizedBox(width: 8),
          tab(_FriendsTab.activity, _tr('النشاط', 'النشاط', 'Activity')),
        ],
      ),
    );
  }

  Widget _friendCard(PoolFriendInfo friend) {
    final online = friend.status == 'online';
    return PoolGlassCard(
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundColor: KivooTheme.violet.withValues(alpha: 0.3),
            child: Text(
              friend.name.isEmpty ? '?' : friend.name[0].toUpperCase(),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 18,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        friend.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: online
                            ? const Color(0xFF22C55E)
                            : Colors.white24,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      online
                          ? _tr('أونلاين', 'أونلاين', 'Online')
                          : friend.lastSeenText.isNotEmpty
                              ? friend.lastSeenText
                              : _tr('أوفلاين', 'أوفلاين', 'Offline'),
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 11.5,
                      ),
                    ),
                  ],
                ),
                Text(
                  '🏆 ${friend.trophies}',
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
                ),
                if (friend.lastSeenText.isNotEmpty && !online)
                  Text(
                    _tr(
                      'تحدّاه في لندن؟',
                      'تحدَّه في لندن؟',
                      'Challenge in London?',
                    ),
                    style: const TextStyle(
                      color: KivooTheme.cyan,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.card_giftcard, color: KivooTheme.goldCoin),
            tooltip: _tr('ابعت هدية', 'أرسل هدية', 'Send gift'),
            onPressed: () => _gift(friend),
          ),
          FilledButton(
            onPressed: () => _challenge(friend),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            child: Text(_tr('تحدّي', 'تحدٍّ', 'Challenge')),
          ),
        ],
      ),
    );
  }
}
