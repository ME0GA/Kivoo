import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../widgets/app_banner.dart';
import 'pool_leaderboard.dart';
import '../services/connectivity_service.dart';
import 'pool_online_service.dart';
import 'pool_presence_avatar.dart';
import 'pool_queue_match_screen.dart';
import 'pool_venues_screen.dart';
import 'pool_vs_screen.dart';
import '../services/sound_manager.dart';
import 'pool_landscape.dart';

/// A friend row as the server sends it (or the offline preview).
class PoolFriendInfo {
  const PoolFriendInfo({
    required this.uid,
    required this.name,
    this.trophies = 0,
    this.status = 'offline',
    this.lastSeenText = '',
    this.lastSeenMs,
    this.isSuggested = false,
  });

  factory PoolFriendInfo.fromJson(Map<String, dynamic> json) =>
      PoolFriendInfo(
        uid: json['uid']?.toString() ?? '',
        name: json['name']?.toString() ?? 'Player',
        trophies: (json['trophies'] as num?)?.toInt() ?? 0,
        status: json['status']?.toString() ?? 'offline',
        lastSeenText: json['lastSeenText']?.toString() ?? '',
        lastSeenMs: (json['lastSeenMs'] as num?)?.toInt(),
        isSuggested: json['isSuggested'] == true,
      );

  final String uid;
  final String name;
  final int trophies;

  /// 'online' | 'away' | 'offline' — 'recently' is shown via
  /// [lastSeenText] ("was recently online").
  final String status;
  final String lastSeenText;
  final int? lastSeenMs;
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
    this.debugSeeded = false,
    this.debugTab = 0,
    this.debugOnline = true,
    this.debugEmpty = false,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Render/test seams.
  final bool debugSeeded;
  final int debugTab;
  final bool debugOnline;
  final bool debugEmpty;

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
  bool _preview = false;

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
    if (widget.debugSeeded) {
      _loading = false;
      _preview = !widget.debugOnline;
      _tab = _FriendsTab.values[widget.debugTab.clamp(0, 2)];
      if (!widget.debugEmpty) {
        _friends = const [
          PoolFriendInfo(uid: 'u1', name: 'CairoShark', trophies: 720, status: 'online'),
          PoolFriendInfo(uid: 'u2', name: 'Ammar', trophies: 340, status: 'away', lastSeenText: 'was recently online'),
          PoolFriendInfo(uid: 'u3', name: 'Salma', trophies: 510, status: 'offline', lastSeenText: '2h ago'),
        ];
        _suggested = const [
          PoolFriendInfo(uid: 's1', name: 'PoolFan_99', trophies: 340, status: 'online', isSuggested: true),
          PoolFriendInfo(uid: 's2', name: 'Marwan', trophies: 180, status: 'offline', isSuggested: true),
        ];
        _requests = const [
          PoolFriendRequest(id: 'r1', fromUid: 'x1', fromName: 'NightCue'),
        ];
        _activity = const [
          'CairoShark won a 1,000-coin match in Tokyo',
          'PoolFan_99 reached Gold league',
          'Salma won a match in London',
        ];
      }
      return;
    }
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
                      lastSeenMs:
                          (p['lastSeenMs'] as num?)?.toInt() ?? f.lastSeenMs,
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
      final venueId = c['venueId']?.toString() ?? 'alexandria';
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
          backgroundColor: const Color(0xFF1A1028),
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
                backgroundColor: const Color(0xFFFFD477),
                foregroundColor: const Color(0xFF201600),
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
      (v) => v.id == (m['venueId']?.toString() ?? 'alexandria'),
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
        _preview = true;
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
    _service.sendChallenge(toUid: friend.uid, venueId: 'alexandria');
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
        backgroundColor: const Color(0xFF1A1028),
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
              borderSide: BorderSide(color: Color(0xFF9B4DFF)),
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
        backgroundColor: const Color(0xFF1A1028),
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

  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _softWhite = Color(0xFFF3EFFF);

  bool get _online =>
      widget.debugSeeded ? widget.debugOnline : _service.isOnline;

  Widget _panel({required Widget child, EdgeInsets? padding}) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: padding ?? const EdgeInsets.all(20),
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

  @override
  Widget build(BuildContext context) {
    return PoolLandscape(
      isDark: true,
      language: widget.currentLanguage,
      fitToDesignCanvas: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image.asset('assets/hub/bg_plate.webp', fit: BoxFit.cover),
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
                      _topBar(),
                      const SizedBox(height: 20),
                      if (!_online) ...<Widget>[
                        _offlineStrip(),
                        const SizedBox(height: 16),
                      ],
                      Expanded(
                        child: _loading
                            ? _skeleton()
                            : Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  SizedBox(width: 250, child: _nav()),
                                  const SizedBox(width: 22),
                                  Expanded(child: _content()),
                                  const SizedBox(width: 22),
                                  SizedBox(width: 330, child: _actions()),
                                ],
                              ),
                      ),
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

  Widget _topBar() {
    return Row(
      children: <Widget>[
        Material(
          color: const Color(0xFF1A1028).withValues(alpha: 0.86),
          shape: CircleBorder(
            side: BorderSide(color: _violet.withValues(alpha: 0.5)),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => Navigator.of(context).maybePop(),
            child: const SizedBox(
              width: 54,
              height: 54,
              child: Icon(Icons.arrow_back_rounded, color: _gold, size: 27),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              'FRIENDS',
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
              _tr('الصحاب', 'الأصدقاء', 'With friends'),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.6),
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(width: 22),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF140D22).withValues(alpha: 0.55),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _online
                      ? const Color(0xFF4ADE80)
                      : const Color(0xFFF87171),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _online
                    ? _tr('متصل', 'متصل', 'Online')
                    : _tr('غير متصل', 'غير متصل', 'Offline'),
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.85),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const Spacer(),
        SizedBox(
          width: 460,
          child: TextField(
            controller: _searchController,
            onSubmitted: (_) => _search(),
            style: const TextStyle(color: _softWhite, fontSize: 16),
            decoration: InputDecoration(
              hintText: _tr('دوّر على لاعبين بالاسم أو الـ ID',
                  'ابحث عن لاعبين بالاسم أو المعرّف',
                  'Search players by name or ID'),
              hintStyle: TextStyle(
                color: _softWhite.withValues(alpha: 0.45),
                fontSize: 15,
              ),
              prefixIcon: _searching
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: _gold,
                        ),
                      ),
                    )
                  : const Icon(Icons.search_rounded, color: _gold),
              suffixIcon: IconButton(
                onPressed: _searching ? null : _search,
                icon: Icon(Icons.arrow_forward_rounded,
                    color: _softWhite.withValues(alpha: 0.8)),
              ),
              filled: true,
              fillColor: const Color(0xFF140D22).withValues(alpha: 0.55),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide:
                    BorderSide(color: Colors.white.withValues(alpha: 0.18)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide:
                    BorderSide(color: Colors.white.withValues(alpha: 0.18)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(999),
                borderSide: const BorderSide(color: _gold),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _offlineStrip() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF87171).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
        border:
            Border.all(color: const Color(0xFFF87171).withValues(alpha: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.cloud_off_rounded,
              color: Color(0xFFF87171), size: 21),
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              // Extended with real connectivity: say plainly when there
              // is no internet at all, vs. only the pool socket being down.
              ConnectivityService.instance.isOnline
                  ? _tr(
                      'إنت غير متصل — اللي شايفه معاينة بس، مش صحاب حقيقيين. البحث والتحدي محتاجين اتصال.',
                      'أنت غير متصل — ما تراه معاينة فقط، وليس أصدقاء حقيقيين. البحث والتحدي يحتاجان اتصالًا.',
                      'You are offline — this is a preview, not real friends. Search and challenges need a connection.',
                    )
                  : _tr(
                      'مفيش اتصال بالإنترنت — اللي شايفه معاينة بس، مش صحاب حقيقيين.',
                      'ما فيه اتصال بالإنترنت — ما تراه معاينة فقط، وليس أصدقاء حقيقيين.',
                      'No internet connection — this is a preview, not real friends.',
                    ),
              style: TextStyle(
                color: _softWhite.withValues(alpha: 0.88),
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- navigation ----

  Widget _nav() {
    Widget item(_FriendsTab? tab, IconData icon, String label,
        {int badge = 0, VoidCallback? onTap}) {
      final active = tab != null && _tab == tab;
      final content = Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: active
              ? Colors.white.withValues(alpha: 0.10)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active
                ? _gold.withValues(alpha: 0.8)
                : Colors.transparent,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, color: active ? _gold : _softWhite.withValues(alpha: 0.75), size: 24),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? _gold : _softWhite.withValues(alpha: 0.9),
                  fontSize: 16.5,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            if (badge > 0)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFE5484D),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$badge',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
      );
      final wrapped = active
          ? ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                child: content,
              ),
            )
          : content;
      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () {
            SoundManager.playClick();
            if (onTap != null) {
              onTap();
            } else if (tab != null) {
              setState(() => _tab = tab);
            }
          },
          child: wrapped,
        ),
      );
    }

    return _panel(
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          item(_FriendsTab.friends, Icons.group_rounded,
              _tr('صحابي', 'أصدقائي', 'Friends'),
              badge: _requests.length),
          const SizedBox(height: 8),
          item(_FriendsTab.suggested, Icons.person_search_rounded,
              _tr('مقترحين', 'مقترحون', 'Suggested')),
          const SizedBox(height: 8),
          item(_FriendsTab.activity, Icons.bolt_rounded,
              _tr('النشاط', 'النشاط', 'Activity')),
          const Spacer(),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.12)),
          const SizedBox(height: 14),
          item(null, Icons.badge_rounded,
              _tr('ضيف بالـ ID', 'أضف بالمعرّف', 'Add by Unique ID'),
              onTap: _addByUniqueId),
        ],
      ),
    );
  }

  // ---- content ----

  Widget _content() {
    switch (_tab) {
      case _FriendsTab.friends:
        return _friendsTab();
      case _FriendsTab.suggested:
        return _suggestedTab();
      case _FriendsTab.activity:
        return _activityTab();
    }
  }

  Widget _emptyState(IconData icon, String title, String body) {
    return Center(
      child: SizedBox(
        width: 540,
        child: _panel(
          padding: const EdgeInsets.fromLTRB(42, 36, 42, 36),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, color: _violet, size: 66),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 9),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _softWhite.withValues(alpha: 0.7),
                  fontSize: 15.5,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _friendsTab() {
    if (_friends.isEmpty && _requests.isEmpty) {
      return _emptyState(
        Icons.group_off_rounded,
        _tr('لسه مفيش صحاب', 'لا أصدقاء بعد', 'No friends yet'),
        _tr('دوّر على لاعبين وضيفهم من فوق.',
            'ابحث عن لاعبين وأضفهم من الأعلى.',
            'Search for players and add them.'),
      );
    }
    return ListView(
      children: <Widget>[
        if (_requests.isNotEmpty) ...<Widget>[
          _sectionTitle(_tr('طلبات صداقة', 'طلبات صداقة', 'Friend requests')),
          for (final r in _requests) ...<Widget>[
            _requestCard(r),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 8),
        ],
        _sectionTitle(
          _tr('صحابي', 'أصدقائي', 'My friends'),
          trailing: '${_friends.length}',
        ),
        for (final f in _friends) ...<Widget>[
          _playerCard(f),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _suggestedTab() {
    if (_suggested.isEmpty) {
      return _emptyState(
        Icons.person_search_rounded,
        _tr('مفيش مقترحين دلوقتي', 'لا مقترحون الآن', 'No suggestions right now'),
        _tr('دوّر على لاعب بالاسم أو الـ ID من فوق.',
            'ابحث عن لاعب بالاسم أو المعرّف من الأعلى.',
            'Search for a player by name or ID above.'),
      );
    }
    return ListView(
      children: <Widget>[
        _sectionTitle(_preview
            ? _tr('مقترحين (معاينة)', 'مقترحون (معاينة)', 'Suggested (preview)')
            : _tr('لاعبين ممكن تعرفهم', 'لاعبون قد تعرفهم',
                'Players you may know')),
        for (final f in _suggested) ...<Widget>[
          _playerCard(f),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _activityTab() {
    if (_activity.isEmpty) {
      return _emptyState(
        Icons.bolt_rounded,
        _tr('مفيش نشاط لسه', 'لا نشاط بعد', 'No activity yet'),
        _tr('لما صحابك يلعبوا ويكسبوا هيظهر هنا.',
            'عندما يلعب أصدقاؤك ويفوزون سيظهر هنا.',
            'When your friends play and win, it shows here.'),
      );
    }
    return ListView(
      children: <Widget>[
        _sectionTitle(_tr('نشاط الصحاب', 'نشاط الأصدقاء', 'Friend activity')),
        for (final a in _activity) ...<Widget>[
          _panel(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            child: Row(
              children: <Widget>[
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _gold.withValues(alpha: 0.12),
                    border: Border.all(color: _gold.withValues(alpha: 0.5)),
                  ),
                  child: Icon(
                    a.toLowerCase().contains('league')
                        ? Icons.military_tech_rounded
                        : Icons.emoji_events_rounded,
                    color: _gold,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 17),
                Expanded(
                  child: Text(
                    a,
                    style: TextStyle(
                      color: _softWhite.withValues(alpha: 0.92),
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
      ],
    );
  }

  Widget _sectionTitle(String title, {String? trailing}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: <Widget>[
          Text(
            title,
            style: const TextStyle(
              color: _softWhite,
              fontSize: 21,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Container(height: 1, color: _gold.withValues(alpha: 0.35)),
          ),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: 16),
            Text(
              trailing,
              style: const TextStyle(
                color: _gold,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ],
      ),
    );
  }

  (Color, String) _status(PoolFriendInfo f) {
    switch (f.status) {
      case 'online':
        return (
          const Color(0xFF4ADE80),
          _tr('أونلاين', 'متصل الآن', 'Online'),
        );
      case 'away':
        return (
          const Color(0xFFFBBF24),
          _tr('بعيد شوية', 'بعيد قليلًا', 'Away'),
        );
      default:
        return (
          _softWhite.withValues(alpha: 0.4),
          _tr('أوفلاين', 'غير متصل', 'Offline'),
        );
    }
  }

  Widget _avatar(String name, String status, {double radius = 30}) {
    return PoolPresenceAvatar(
      name: name,
      presence: poolPresenceFromStatus(status),
      radius: radius,
      backgroundColor: _violet.withValues(alpha: 0.35),
      foregroundColor: _softWhite,
    );
  }

  Widget _playerCard(PoolFriendInfo f) {
    final (statusColor, statusLabel) = _status(f);
    final recently = f.lastSeenText.toLowerCase().contains('recently');
    return _panel(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: <Widget>[
          _avatar(f.name, f.status),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  f.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 5),
                Row(
                  children: <Widget>[
                    Container(
                      width: 9,
                      height: 9,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if ((f.lastSeenText.isNotEmpty ||
                            poolLastSeenLabel(f.lastSeenMs) != null) &&
                        f.status != 'online') ...<Widget>[
                      const SizedBox(width: 10),
                      Text(
                        poolLastSeenLabel(f.lastSeenMs) ??
                            (recently
                                ? _tr('كان أونلاين من شوية',
                                    'كان متصلًا قبل قليل',
                                    'was recently online')
                                : f.lastSeenText),
                        style: TextStyle(
                          color: _softWhite.withValues(alpha: 0.55),
                          fontSize: 13.5,
                        ),
                      ),
                    ],
                    const SizedBox(width: 16),
                    const Icon(Icons.emoji_events_rounded,
                        color: _gold, size: 17),
                    const SizedBox(width: 5),
                    Text(
                      '${f.trophies}',
                      style: const TextStyle(
                        color: _gold,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
                if (recently && f.status != 'online') ...<Widget>[
                  const SizedBox(height: 7),
                  Text(
                    _tr('تتحداه في لندن؟', 'تتحداه في لندن؟',
                        'Challenge in London?'),
                    style: TextStyle(
                      color: _violet.withValues(alpha: 0.95),
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: () => _gift(f),
            tooltip: _tr('هدية', 'هدية', 'Gift'),
            icon: const Icon(Icons.card_giftcard_rounded, color: _violet),
            iconSize: 27,
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: () => _challenge(f),
            icon: const Icon(Icons.sports_esports_rounded, size: 19),
            label: Text(
              _tr('تحدي', 'تحدي', 'Challenge'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: const Color(0xFF201600),
              padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _requestCard(PoolFriendRequest r) {
    return _panel(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
      child: Row(
        children: <Widget>[
          _avatar(r.fromName, 'unknown'),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  r.fromName,
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _tr('عاوز يبقى صاحبك', 'يريد أن يكون صديقك',
                      'Wants to be your friend'),
                  style: TextStyle(
                    color: _softWhite.withValues(alpha: 0.65),
                    fontSize: 14.5,
                  ),
                ),
              ],
            ),
          ),
          OutlinedButton(
            onPressed: () => _declineRequest(r),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFF87171),
              side: BorderSide(
                  color: const Color(0xFFF87171).withValues(alpha: 0.6)),
              padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              _tr('ارفض', 'ارفض', 'Decline'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          const SizedBox(width: 11),
          FilledButton(
            onPressed: () => _acceptRequest(r),
            style: FilledButton.styleFrom(
              backgroundColor: _gold,
              foregroundColor: const Color(0xFF201600),
              padding:
                  const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              _tr('اقبل', 'اقبل', 'Accept'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---- social actions ----

  Widget _actions() {
    final onlineCount = _friends.where((f) => f.status == 'online').length;
    return _panel(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(Icons.emoji_events_rounded, color: _gold, size: 27),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  _tr('لوبي البطولة', 'لوبي البطولة', 'Tournament Lobby'),
                  style: const TextStyle(
                    color: _softWhite,
                    fontSize: 19,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _tr(
              'اعمل كود لوبي وابعت لصحابك عشان يدخلوا البطولة معاك.',
              'أنشئ رمز لوبي وأرسله لأصدقائك لينضموا إلى البطولة معك.',
              'Generate a lobby code and share it so friends can join your tournament.',
            ),
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.7),
              fontSize: 14.5,
              height: 1.5,
            ),
          ),
          if (_lobbyCode.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: _gold.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(color: _gold.withValues(alpha: 0.6)),
              ),
              child: Text(
                _lobbyCode,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: _gold,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 6,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: _createLobby,
            icon: const Icon(Icons.add_rounded, size: 20),
            label: Text(
              _lobbyCode.isEmpty
                  ? _tr('اعمل لوبي', 'أنشئ لوبي', 'Create lobby')
                  : _tr('اعمل كود جديد', 'أنشئ رمزًا جديدًا', 'New code'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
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
          const SizedBox(height: 26),
          Container(height: 1, color: Colors.white.withValues(alpha: 0.12)),
          const SizedBox(height: 22),
          Row(
            children: <Widget>[
              Icon(Icons.group_rounded,
                  color: _softWhite.withValues(alpha: 0.85), size: 25),
              const SizedBox(width: 12),
              Text(
                _tr('صحابك دلوقتي', 'أصدقاؤك الآن', 'Friends now'),
                style: const TextStyle(
                  color: _softWhite,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: _statBox('$onlineCount',
                    _tr('أونلاين', 'متصلون', 'Online')),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _statBox('${_friends.length}',
                    _tr('كل الصحاب', 'كل الأصدقاء', 'All friends')),
              ),
            ],
          ),
          if (_requests.isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            _statBox('${_requests.length}',
                _tr('طلبات مستنية', 'طلبات بانتظارك', 'Pending requests')),
          ],
          const Spacer(),
          OutlinedButton.icon(
            onPressed: _addByUniqueId,
            icon: const Icon(Icons.person_add_rounded, size: 20),
            label: Text(
              _tr('ادعو صحابك', 'ادعُ أصدقاءك', 'Invite Friends'),
              style: const TextStyle(
                fontFamily: 'Cairo',
                fontSize: 15.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: _softWhite,
              side: BorderSide(color: _violet.withValues(alpha: 0.65)),
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(String value, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: Column(
        children: <Widget>[
          Text(
            value,
            style: const TextStyle(
              color: _gold,
              fontSize: 24,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            label,
            style: TextStyle(
              color: _softWhite.withValues(alpha: 0.65),
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _skeleton() {
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(8),
          ),
        );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SizedBox(
          width: 250,
          child: _panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var i = 0; i < 3; i++) ...<Widget>[
                  bar(200, 52),
                  const SizedBox(height: 12),
                ],
                const Spacer(),
                bar(200, 52),
              ],
            ),
          ),
        ),
        const SizedBox(width: 22),
        Expanded(
          child: Column(
            children: <Widget>[
              for (var i = 0; i < 4; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 12),
                _panel(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: <Widget>[
                      bar(60, 60),
                      const SizedBox(width: 18),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          bar(200, 20),
                          const SizedBox(height: 10),
                          bar(280, 15),
                        ],
                      ),
                      const Spacer(),
                      bar(130, 48),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: 22),
        SizedBox(
          width: 330,
          child: _panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                bar(220, 22),
                const SizedBox(height: 14),
                bar(280, 15),
                const SizedBox(height: 10),
                bar(240, 15),
                const SizedBox(height: 24),
                bar(286, 52),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
