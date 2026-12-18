import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../widgets/app_banner.dart';
import '../../config/app_theme.dart';
import '../../services/firebase_database_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/skeleton.dart';

/// The bell page: friend requests, game invites and new messages, newest first.
/// Everything here is written by the other player's app, so it costs nothing
/// and needs no server.
class NotificationsScreen extends StatefulWidget {
  final String myUid;
  final String language;
  final bool isDarkMode;
  final void Function(String roomCode)? onJoinRoom;
  final void Function(String roomCode)? onJoinGameRoom;
  final void Function(String chatId)? onOpenChat;
  final VoidCallback? onOpenFriends;

  const NotificationsScreen({
    super.key,
    required this.myUid,
    this.language = 'العربية (مصر)',
    this.isDarkMode = true,
    this.onJoinRoom,
    this.onJoinGameRoom,
    this.onOpenChat,
    this.onOpenFriends,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool get _isAr => widget.language != 'English';

  String _tr(String eg, String sa, String en) {
    if (widget.language == 'English') return en;
    if (widget.language == 'العربية (السعودية)') return sa;
    return eg;
  }

  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  List<Map<String, dynamic>> _rows = <Map<String, dynamic>>[];
  bool _loading = true;

  /// KIVOO_SPEED (K4): pages loaded by "show older", oldest last. They live
  /// apart from [_rows] (the live first page) because every stream event
  /// replaces [_rows] — appending into it would be wiped on the next event.
  final List<Map<String, dynamic>> _older = <Map<String, dynamic>>[];
  bool _loadingOlder = false;
  bool _hasMoreOlder = true;

  /// KIVOO_SECFIX (S5): sender names resolved from the trusted users docs
  /// (users/{uid}.username), keyed by from_uid. The embedded title/from_name
  /// in a notification is sender-written and untrusted — see [_displayTitle].
  final Map<String, String> _resolvedNames = <String, String>{};
  final Set<String> _resolving = <String>{};
  bool _markingAllRead = false;
  String? _error;

  Color get _textColor =>
      widget.isDarkMode ? Colors.white : KivooTheme.inkLight;
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  void _listen() {
    _sub?.cancel();
    // KIVOO_SCALE (noted, not changed): while this screen is open the
    // notifications query is subscribed twice — once here and once by
    // the unread badge (widgets/unread_count.dart, outside this chunk's
    // file scope). Both are capped at NotificationService.pageSize, so
    // the duplicate is bounded; sharing one broadcast stream between
    // badge and screen is the follow-up if it ever matters.
    _sub = NotificationService.stream(widget.myUid).listen(
      (rows) {
        if (!mounted) return;
        setState(() {
          _rows = rows;
          _loading = false;
          _error = null;
        });
        _resolveSenders(rows);
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = error.toString();
        });
      },
    );
  }

  void _retry() {
    setState(() {
      _loading = true;
      _error = null;
    });
    _listen();
  }

  /// KIVOO_SPEED (K4): loads the next page past the live first page, via
  /// the keyset cursor in [NotificationService.page]. A short page means
  /// the history is exhausted.
  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMoreOlder) return;
    final all = <Map<String, dynamic>>[..._rows, ..._older];
    if (all.isEmpty) return;
    final oldestId = (all.last['id'] ?? '').toString();
    if (oldestId.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final cursor = await NotificationService.notificationDoc(
        widget.myUid,
        oldestId,
      );
      if (cursor == null) {
        if (mounted) {
          setState(() {
            _hasMoreOlder = false;
            _loadingOlder = false;
          });
        }
        return;
      }
      final page = await NotificationService.page(
        widget.myUid,
        startAfter: cursor,
      );
      if (!mounted) return;
      setState(() {
        _loadingOlder = false;
        if (page.rows.isEmpty) {
          _hasMoreOlder = false;
          return;
        }
        final known = all
            .map((m) => (m['id'] ?? '').toString())
            .toSet();
        final fresh = page.rows
            .where((m) => !known.contains((m['id'] ?? '').toString()))
            .toList();
        _older.addAll(fresh);
        _resolveSenders(fresh);
        if (page.rows.length < NotificationService.pageSize) {
          _hasMoreOlder = false;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  String _timeLabel(dynamic value) {
    final when = value is Timestamp ? value.toDate() : null;
    if (when == null) return '';
    final diff = DateTime.now().difference(when);
    if (diff.inMinutes < 1) return _tr('دلوقتي', 'الحين', 'now');
    if (diff.inMinutes < 60) {
      return _tr('من ${diff.inMinutes} دقيقة', 'قبل ${diff.inMinutes} دقيقة', '${diff.inMinutes}m ago');
    }
    if (diff.inHours < 24) {
      return _tr('من ${diff.inHours} ساعة', 'قبل ${diff.inHours} ساعة', '${diff.inHours}h ago');
    }
    return _tr('من ${diff.inDays} يوم', 'قبل ${diff.inDays} يوم', '${diff.inDays}d ago');
  }

  IconData _iconFor(String kind) {
    switch (kind) {
      case 'message':
        return Icons.chat_bubble_rounded;
      case 'invite':
        return Icons.sports_esports_rounded;
      case 'friend_request':
        return Icons.person_add_alt_1_rounded;
      case 'friend_accept':
        return Icons.how_to_reg_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  /// Resolves every distinct sender in [rows] to the username on their
  /// trusted profile doc, once per uid for this screen's lifetime.
  void _resolveSenders(List<Map<String, dynamic>> rows) {
    for (final row in rows) {
      final fromUid = (row['from_uid'] ?? '').toString();
      if (fromUid.isEmpty ||
          _resolvedNames.containsKey(fromUid) ||
          _resolving.contains(fromUid)) {
        continue;
      }
      _resolving.add(fromUid);
      FirebaseDatabaseService.getUsernameForUid(fromUid).then((name) {
        _resolving.remove(fromUid);
        // Cache even an empty result so a uid without a profile is looked
        // up once, not on every stream event.
        _resolvedNames[fromUid] = name;
        if (name.isNotEmpty && mounted) setState(() {});
      });
    }
  }

  /// KIVOO_SECFIX (S5): the title shown for a notification. The stored title
  /// is the sender's own from_name — anyone can write any name there — so
  /// the username resolved from users/{from_uid} wins whenever it exists.
  /// The embedded title is only an unverified fallback, and nothing shown
  /// here presents it as a verified identity.
  String _displayTitle(Map<String, dynamic> row) {
    final fromUid = (row['from_uid'] ?? '').toString();
    final resolved = _resolvedNames[fromUid];
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return (row['title'] ?? '').toString();
  }

  /// BUG 7 FIX (2026-12-05): tapping a notification must navigate to its
  /// target AND mark it seen — never delete it. The old code called
  /// `NotificationService.remove()` FIRST, unconditionally, then validated:
  /// a game invite with an alphanumeric room code failed validation
  /// (`^\d{6}$`), so it was deleted without navigating anywhere, and a
  /// friend_request entry (no room code, no chat id) had no navigation
  /// branch at all — deleted, nothing opened. Now: validate first; an
  /// invalid entry stays put with a banner; a valid one is marked read
  /// and then navigates (chat / game invite / voice room / Friends tab).
  Future<void> _open(Map<String, dynamic> row) async {
    // KIVOO_SECFIX (S4): a bell entry is sender-written data, so nothing in
    // it is trusted until checked. A forged entry (unknown kind, a room
    // code that is not a real code shape, a weird chat id) is dismissed
    // with a generic error instead of joining any room. The happy path —
    // known kind + well-formed code/id — is unchanged.
    final kind = (row['kind'] ?? '').toString();
    final chatId = (row['chat_id'] ?? '').toString();
    final roomCode = (row['room_code'] ?? '').toString();
    final validChatId = RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(chatId);
    // Game rooms use exactly 6 digits; voice rooms use 4-8 digits. The
    // join dialog also accepts the 8+ alphanumeric shape the server
    // generated before the 6-digit fix, so an invite carrying one still
    // opens instead of being dismissed.
    final validGameCode = RegExp(r'^(\d{6}|[A-Za-z0-9]{8,})$')
        .hasMatch(roomCode);
    final validVoiceCode = RegExp(r'^\d{4,8}$').hasMatch(roomCode);
    final validRoomCode = roomCode.isEmpty ||
        (kind == 'invite' ? validGameCode : validVoiceCode);
    final looksValid = NotificationService.knownKinds.contains(kind) &&
        (chatId.isEmpty || validChatId) &&
        validRoomCode;
    if (!mounted) return;
    if (!looksValid) {
      AppBanner.auto(context, _tr(
              'الإشعار ده مش سليم',
              'الإشعار هذا غير سليم',
              'This notification looks invalid',
            ));
      return;
    }
    // Valid: mark seen (the rules allow the owner to flip `read` only).
    // The entry stays in the list — tapping never deletes it.
    await NotificationService.markRead(
      widget.myUid,
      (row['id'] ?? '').toString(),
    );
    if (!mounted) return;
    if (chatId.isNotEmpty && widget.onOpenChat != null) {
      widget.onOpenChat!(chatId);
      return;
    }
    // Game-invite entries open the game lobby, not a voice room.
    if (roomCode.isNotEmpty &&
        kind == 'invite' &&
        widget.onJoinGameRoom != null) {
      widget.onJoinGameRoom!(roomCode);
      return;
    }
    if (roomCode.isNotEmpty && widget.onJoinRoom != null) {
      widget.onJoinRoom!(roomCode);
      return;
    }
    // Friend request / accepted entries open the Friends tab, where the
    // request itself lives.
    if ((kind == 'friend_request' || kind == 'friend_accept') &&
        widget.onOpenFriends != null) {
      widget.onOpenFriends!();
    }
  }

  @override
  Widget build(BuildContext context) {
    // KIVOO_SPEED (K4): live first page first, scroll-back pages after it.
    final all = <Map<String, dynamic>>[..._rows, ..._older];
    return Directionality(
      textDirection: _isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(widget.isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              _tr('الإشعارات', 'الإشعارات', 'Notifications'),
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
            ),
            actions: <Widget>[
              IconButton(
                tooltip: _tr('تحديد الكل كمقروء', 'تحديد الكل كمقروء', 'Mark all read'),
                icon: _markingAllRead
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _textColor,
                        ),
                      )
                    : Icon(Icons.done_all_rounded, color: _textColor),
                onPressed: _markingAllRead
                    ? null
                    : () async {
                        setState(() => _markingAllRead = true);
                        try {
                          await NotificationService.markAllRead(widget.myUid);
                        } finally {
                          if (mounted) {
                            setState(() => _markingAllRead = false);
                          }
                        }
                      },
              ),
            ],
          ),
          body: _loading
              ? const SkeletonList()
              : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.cloud_off_rounded,
                          size: 54,
                          color: _mutedColor,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _tr('مش قادرين نجيب الإشعارات دلوقتي', 'ما قدرنا نجيب الإشعارات الحين', 'Could not load notifications'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _textColor),
                        ),
                        const SizedBox(height: 10),
                        FilledButton(
                          onPressed: _retry,
                          child: Text(_tr('جرّب تاني', 'جرّب مرة ثانية', 'Retry')),
                        ),
                      ],
                    ),
                  ),
                )
              : all.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.notifications_none_rounded,
                          size: 54,
                          color: _mutedColor,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _tr('مفيش إشعارات لسه', 'ما في إشعارات لسا', 'No notifications yet'),
                          style: TextStyle(color: _mutedColor, fontSize: 15),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _tr('طلبات الصداقة والدعوات والرسائل تظهر هنا.', 'طلبات الصداقة والدعوات والرسائل تظهر هنا.', 'Friend requests, invites and messages show up here.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _mutedColor, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
                  itemCount: all.length + (_hasMoreOlder ? 1 : 0),
                  separatorBuilder: (BuildContext context, int index) =>
                      const SizedBox(height: 10),
                  itemBuilder: (BuildContext context, int index) {
                    // KIVOO_SPEED (K4): trailing "show older" row.
                    if (index >= all.length) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _loadingOlder
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : TextButton.icon(
                                  onPressed: _loadOlder,
                                  icon: const Icon(
                                    Icons.expand_more_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _tr('إشعارات أقدم', 'إشعارات أقدم', 'Older notifications'),
                                  ),
                                ),
                        ),
                      );
                    }
                    final row = all[index];
                    final kind = (row['kind'] ?? '').toString();
                    final isUnread = row['read'] != true;
                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => _open(row),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: widget.isDarkMode
                                ? Colors.white.withValues(alpha: 0.06)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: isUnread
                                  ? KivooTheme.cyan.withValues(alpha: 0.45)
                                  : Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Container(
                                width: 40,
                                height: 40,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: KivooTheme.violet.withValues(
                                    alpha: 0.18,
                                  ),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  _iconFor(kind),
                                  color: KivooTheme.cyan,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      _displayTitle(row),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: _textColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                    if ((row['body'] ?? '')
                                        .toString()
                                        .isNotEmpty) ...<Widget>[
                                      const SizedBox(height: 3),
                                      Text(
                                        (row['body'] ?? '').toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _mutedColor,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                    const SizedBox(height: 5),
                                    Text(
                                      _timeLabel(row['created_at']),
                                      style: TextStyle(
                                        color: _mutedColor,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (isUnread)
                                Container(
                                  width: 9,
                                  height: 9,
                                  margin: const EdgeInsets.only(
                                    left: 6,
                                    top: 4,
                                  ),
                                  decoration: const BoxDecoration(
                                    color: KivooTheme.cyan,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}


