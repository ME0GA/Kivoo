import 'dart:async';

import 'dart:math';

import 'package:flutter/material.dart';

import '../../widgets/app_banner.dart';
import '../../config/app_theme.dart';
import '../../services/chat_service.dart';
import '../../services/notification_service.dart';
import '../../widgets/skeleton.dart';
import '../../services/socket_service.dart';
import '../../services/firebase_database_service.dart';
import '../../widgets/profile_photo.dart';
import '../../config/localization.dart';

/// The messages list: direct chats with friends plus group chats, newest
/// activity first. Tapping a row opens the conversation.
class MessagesScreen extends StatefulWidget {
  final String myUid;
  final String myName;
  final bool isArabic;
  final bool isDarkMode;
  final String initialChatId;

  const MessagesScreen({
    super.key,
    required this.myUid,
    required this.myName,
    this.isArabic = true,
    this.isDarkMode = true,
    this.initialChatId = '',
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  StreamSubscription<List<Map<String, dynamic>>>? _chatSub;
  StreamSubscription<List<Map<String, dynamic>>>? _friendSub;
  List<Map<String, dynamic>> _chats = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> _friends = <Map<String, dynamic>>[];
  bool _loading = true;

  /// KIVOO_SCALE: older chat pages loaded by "older chats", newest
  /// first. They live apart from [_chats] (the live first page of
  /// [ChatService.chatPageSize]) because every stream event replaces
  /// [_chats] — appending into it would be wiped on the next message.
  /// Render dedupes by chat id, so a chat that jumps back into the
  /// live page (new message) is never shown twice.
  final List<Map<String, dynamic>> _olderChats = <Map<String, dynamic>>[];
  bool _loadingOlderChats = false;
  bool _hasMoreChats = true;

  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  @override
  void initState() {
    super.initState();
    // KIVOO_SCALE: bounded live listener — newest page only, older
    // chats page in via _loadOlderChats instead of streaming all chats.
    _chatSub = ChatService.myChats(
      widget.myUid,
      limit: ChatService.chatPageSize,
    ).listen(
      (rows) {
        if (!mounted) return;
        setState(() {
          _chats = rows;
          _loading = false;
        });
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() => _loading = false);
      },
    );
    _friendSub = FirebaseDatabaseService.friendsStream(widget.myUid).listen(
      (rows) {
        if (!mounted) return;
        setState(() => _friends = rows);
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() => _friends = const <Map<String, dynamic>>[]);
      },
    );
    if (widget.initialChatId.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _openChat(
          widget.initialChatId,
          AppLocalizations.tr3('محادثة', 'محادثة', 'Chat'),
          const <String>[],
        );
      });
    }
  }

  @override
  void dispose() {
    _chatSub?.cancel();
    _friendSub?.cancel();
    super.dispose();
  }

  /// KIVOO_SCALE: loads the next page of older chats past everything on
  /// screen, via the keyset cursor in [ChatService.myChatsPage]. A page
  /// shorter than [ChatService.chatPageSize] means history is exhausted.
  Future<void> _loadOlderChats() async {
    if (_loadingOlderChats || !_hasMoreChats) return;
    final all = _visibleChats;
    if (all.isEmpty) return;
    final oldestId = (all.last['id'] ?? '').toString();
    if (oldestId.isEmpty) return;
    setState(() => _loadingOlderChats = true);
    try {
      final cursor = await ChatService.chatDoc(oldestId);
      if (cursor == null) {
        if (mounted) {
          setState(() {
            _hasMoreChats = false;
            _loadingOlderChats = false;
          });
        }
        return;
      }
      final page = await ChatService.myChatsPage(
        widget.myUid,
        startAfter: cursor,
        limit: ChatService.chatPageSize,
      );
      if (!mounted) return;
      setState(() {
        _loadingOlderChats = false;
        if (page.rows.isEmpty) {
          _hasMoreChats = false;
          return;
        }
        final known = all.map((c) => (c['id'] ?? '').toString()).toSet();
        _olderChats.addAll(
          page.rows.where((c) => !known.contains((c['id'] ?? '').toString())),
        );
        if (page.rows.length < ChatService.chatPageSize) {
          _hasMoreChats = false;
        }
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOlderChats = false);
    }
  }

  /// Live first page first, then loaded older pages, deduped by id.
  List<Map<String, dynamic>> get _visibleChats {
    final seen = <String>{};
    final rows = <Map<String, dynamic>>[];
    for (final chat in <Map<String, dynamic>>[..._chats, ..._olderChats]) {
      final id = (chat['id'] ?? '').toString();
      if (id.isNotEmpty && !seen.add(id)) continue;
      rows.add(chat);
    }
    return rows;
  }

  void _openChat(
    String chatId,
    String title,
    List<String> others, {
    bool isGroup = false,
  }) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ChatThreadScreen(
          chatId: chatId,
          title: title,
          myUid: widget.myUid,
          myName: widget.myName,
          otherUids: others,
          isArabic: widget.isArabic,
          isDarkMode: widget.isDarkMode,
          isGroup: isGroup,
        ),
      ),
    );
  }

  Future<void> _openDm(Map<String, dynamic> friend) async {
    final uid = (friend['uid'] ?? friend['id'] ?? '').toString();
    if (uid.isEmpty) return;
    final name = (friend['username'] ?? 'Player').toString();
    try {
      final chatId = await ChatService.ensureDm(
        myUid: widget.myUid,
        myName: widget.myName,
        otherUid: uid,
        otherName: name,
      );
      if (!mounted) return;
      _openChat(chatId, name, <String>[uid]);
    } catch (error) {
      if (!mounted) return;
      debugPrint('chat action failed: $error');
      AppBanner.auto(context, AppLocalizations.tr3(
              'حصلت مشكلة، جرب تاني.',
              'صارت مشكلة، جرّب مرة ثانية.',
              'Something went wrong. Please try again.',
            ));
    }
  }

  /// Adds one friend directly by player ID (the same field the Friends
  /// page uses), instead of opening the New-group sheet.
  Future<void> _addFriendById() async {
    final idController = TextEditingController();
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          AppLocalizations.tr3('إضافة صديق', 'إضافة صديق', 'Add friend'),
        ),
        content: TextField(
          controller: idController,
          keyboardType: TextInputType.number,
          maxLength: 12,
          decoration: InputDecoration(
            hintText: AppLocalizations.tr3(
              'اكتب الـ ID بتاع اللاعب (12 رقم بيبدأ بـ 50)',
              'اكتب الـ ID حق اللاعب (12 رقم يبدأ بـ 50)',
              'Enter the player ID (12 digits starting with 50)',
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(AppLocalizations.tr3('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, idController.text.trim()),
            child: Text(AppLocalizations.tr3('إضافة', 'إضافة', 'Add')),
          ),
        ],
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    if (!FirebaseDatabaseService.isModernPlayerId(picked)) {
      if (!mounted) return;
      AppBanner.auto(context, AppLocalizations.tr3(
              'اكتب ID صحيح من 12 رقم بيبدأ بـ 50',
              'اكتب ID صحيح من 12 رقم يبدأ بـ 50',
              'Enter a valid 12-digit ID starting with 50',
            ));
      return;
    }
    if (SocketService.myPlayerId.trim() == picked) {
      if (!mounted) return;
      AppBanner.auto(context, AppLocalizations.tr3(
              'مينفعش تضيف نفسك كصديق',
              'ما تقدر تضيف نفسك كصديق',
              'You cannot add yourself as a friend',
            ));
      return;
    }
    try {
      final friendUid = await FirebaseDatabaseService.findUidByPlayerId(picked);
      if (friendUid == null) {
        if (!mounted) return;
        AppBanner.auto(context, AppLocalizations.tr3(
                'الـ ID ده مش موجود',
                'الـ ID هذا مو موجود',
                'This ID does not exist',
              ));
        return;
      }
      if (friendUid == widget.myUid) {
        if (!mounted) return;
        AppBanner.auto(context, AppLocalizations.tr3(
                'مينفعش تضيف نفسك كصديق',
                'ما تقدر تضيف نفسك كصديق',
                'You cannot add yourself as a friend',
              ));
        return;
      }
      await FirebaseDatabaseService.sendFriendRequest(
        widget.myUid,
        friendUid: friendUid,
        senderPlayerId: SocketService.myPlayerId,
        senderName: widget.myName,
      );
      await NotificationService.send(
        toUid: friendUid,
        kind: 'friend_request',
        title: widget.myName,
        body: 'طلب صداقة جديد',
        fromUid: widget.myUid,
        fromName: widget.myName,
      );
      if (!mounted) return;
      AppBanner.auto(context, AppLocalizations.tr3(
              'طلب الصداقة اتبعت',
              'انرسل طلب الصداقة',
              'Friend request sent',
            ));
    } catch (error) {
      if (!mounted) return;
      AppBanner.auto(context, AppLocalizations.tr3(
              'فشل إضافة الصديق، جرب تاني.',
              'فشل إضافة الصديق، جرّب مرة ثانية.',
              'Failed to add friend. Try again.',
            ));
    }
  }

  Future<void> _startGroup() async {
    final picked = <String, String>{};
    final nameController = TextEditingController();
    final visibleFriends = _friends.where((friend) {
      final uid = (friend['uid'] ?? friend['id'] ?? '').toString();
      return uid.isNotEmpty && !FirebaseDatabaseService.isBlocked(uid);
    }).toList();

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: widget.isDarkMode
          ? VoicePalette.panel
          : KivooTheme.inkOnDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.only(
            left: 18,
            right: 18,
            top: 18,
            bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 18,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                AppLocalizations.tr3('جروب جديد', 'قروب جديد', 'New group'),
                style: TextStyle(
                  color: _textColor,
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: KivooSpacing.md),
              TextField(
                controller: nameController,
                style: TextStyle(color: _textColor),
                decoration: InputDecoration(
                  hintText: AppLocalizations.tr3(
                    'اسم الجروب',
                    'اسم القروب',
                    'Group name',
                  ),
                  hintStyle: TextStyle(color: _mutedColor),
                  filled: true,
                  fillColor: widget.isDarkMode
                      ? KivooTheme.inkOnDark.withValues(alpha: 0.06)
                      : KivooTheme.chatBgLight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: KivooSpacing.md),
              SizedBox(
                height: 220,
                child: visibleFriends.isEmpty
                    ? Center(
                        child: Text(
                          AppLocalizations.tr3(
                            'ضيف أصدقاء الأول عشان تعمل جروب',
                            'أضف أصدقاء أول عشان تسوي قروب',
                            'Add friends first to start a group',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _mutedColor, fontSize: 12),
                        ),
                      )
                    : ListView.builder(
                        itemCount: visibleFriends.length,
                        itemBuilder: (context, index) {
                          final friend = visibleFriends[index];
                          final uid = (friend['uid'] ?? friend['id'] ?? '')
                              .toString();
                          final name = (friend['username'] ?? 'Player')
                              .toString();
                          final checked = picked.containsKey(uid);
                          return CheckboxListTile(
                            value: checked,
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            activeColor: KivooTheme.accent(widget.isDarkMode),
                            title: Text(
                              name,
                              style: TextStyle(color: _textColor, fontSize: 14),
                            ),
                            onChanged: (value) {
                              setSheetState(() {
                                if (value == true) {
                                  picked[uid] = name;
                                } else {
                                  picked.remove(uid);
                                }
                              });
                            },
                          );
                        },
                      ),
              ),
              const SizedBox(height: KivooSpacing.sm),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.accent(widget.isDarkMode),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: picked.isEmpty
                      ? null
                      : () => Navigator.pop(sheetContext, true),
                  child: Text(
                    AppLocalizations.tr3(
                      'اعمل الجروب',
                      'سوّ القروب',
                      'Create group',
                    ),
                    style: const TextStyle(
                      color: KivooTheme.inkOnDark,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (created != true || !mounted) return;
    try {
      final chatId = await ChatService.createGroup(
        ownerUid: widget.myUid,
        ownerName: widget.myName,
        title: nameController.text,
        members: picked,
      );
      if (!mounted) return;
      _openChat(chatId, nameController.text.trim(), picked.keys.toList());
    } catch (error) {
      if (!mounted) return;
      debugPrint('chat action failed: $error');
      AppBanner.auto(context, AppLocalizations.tr3(
              'حصلت مشكلة، جرب تاني.',
              'صارت مشكلة، جرّب مرة ثانية.',
              'Something went wrong. Please try again.',
            ));
    }
  }

  String _preview(Map<String, dynamic> chat) {
    final last = (chat['last_message'] ?? '').toString().trim();
    if (last.isNotEmpty) return last;
    return AppLocalizations.tr3('ابدأ الكلام', 'ابدأ الكلام', 'Say hello');
  }

  @override
  Widget build(BuildContext context) {
    final visibleChats = _visibleChats;
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(widget.isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              AppLocalizations.tr3('الرسائل', 'الرسائل', 'Messages'),
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
            ),
            actions: <Widget>[
              // A real direct add: the old sheet only created a group, so
              // "add friend" from Messages never added a friend (L4).
              IconButton(
                tooltip: AppLocalizations.tr3('إضافة صديق', 'إضافة صديق', 'Add friend'),
                icon: Icon(Icons.person_add_alt_1_rounded, color: _textColor),
                onPressed: _addFriendById,
              ),
              IconButton(
                tooltip: AppLocalizations.tr3(
                  'جروب جديد',
                  'قروب جديد',
                  'New group',
                ),
                icon: Icon(Icons.group_add_rounded, color: _textColor),
                onPressed: _startGroup,
              ),
            ],
          ),
          body: _loading
              ? const SkeletonList()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                  children: <Widget>[
                    if (visibleChats.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: widget.isDarkMode
                              ? KivooTheme.inkOnDark.withValues(alpha: 0.05)
                              : KivooTheme.inkOnDark,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Text(
                          AppLocalizations.tr3(
                            'مفيش محادثات لسه. اختار صاحب من تحت وابعتله رسالة.',
                            'ما في محادثات لسا. اختر صديق من تحت وأرسل له رسالة.',
                            'No chats yet. Pick a friend below to start one.',
                          ),
                          style: TextStyle(color: _mutedColor, fontSize: 13),
                        ),
                      ),
                    ...visibleChats.map((chat) {
                      final title = ChatService.titleFor(chat, widget.myUid);
                      final members = chat['members'];
                      final others = members is List
                          ? members
                                .where((e) => e != null)
                                .map((e) => e.toString())
                                .where((uid) => uid != widget.myUid)
                                .toList()
                          : <String>[];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(18),
                            onTap: () => _openChat(
                              chat['id'].toString(),
                              title,
                              others,
                              isGroup: chat['is_group'] == true,
                            ),
                            child: Container(
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: widget.isDarkMode
                                    ? KivooTheme.inkOnDark.withValues(
                                        alpha: 0.06,
                                      )
                                    : KivooTheme.inkOnDark,
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Row(
                                children: <Widget>[
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor: KivooTheme.violet
                                        .withValues(alpha: 0.25),
                                    child: Icon(
                                      chat['is_group'] == true
                                          ? Icons.groups_rounded
                                          : Icons.person_rounded,
                                      color: KivooTheme.cyan,
                                      size: 20,
                                    ),
                                  ),
                                  const SizedBox(width: KivooSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: _textColor,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          _preview(chat),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: _mutedColor,
                                            fontSize: 12,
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
                      );
                    }),
                    // KIVOO_SCALE: only a full live page can have older
                    // chats behind it; the button pages them in 20 at a
                    // time and disappears once a short page arrives.
                    if (_hasMoreChats &&
                        visibleChats.length >= ChatService.chatPageSize)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _loadingOlderChats
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : TextButton.icon(
                                  onPressed: _loadOlderChats,
                                  icon: const Icon(
                                    Icons.expand_more_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    AppLocalizations.tr3(
                                      'محادثات أقدم',
                                      'محادثات أقدم',
                                      'Older chats',
                                    ),
                                  ),
                                ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Text(
                      AppLocalizations.tr3(
                        'أصدقاؤك',
                        'أصدقاءك',
                        'Your friends',
                      ),
                      style: TextStyle(
                        color: _textColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: KivooSpacing.sm),
                    ..._friends
                        .where((friend) {
                          final uid = (friend['uid'] ?? friend['id'] ?? '')
                              .toString();
                          return uid.isNotEmpty &&
                              !FirebaseDatabaseService.isBlocked(uid);
                        })
                        .map((friend) {
                          final name = (friend['username'] ?? 'Player')
                              .toString();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: UserAvatar(
                              uid: (friend['id'] ?? '').toString(),
                              name: name,
                              size: 36,
                              background: KivooTheme.cyan.withValues(
                                alpha: 0.2,
                              ),
                              textStyle: TextStyle(
                                color: _textColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            title: Text(
                              name,
                              style: TextStyle(color: _textColor, fontSize: 14),
                            ),
                            trailing: Icon(
                              Icons.chat_bubble_outline_rounded,
                              color: _mutedColor,
                              size: 18,
                            ),
                            onTap: () => _openDm(friend),
                          );
                        }),
                    if (_friends.where((friend) {
                      final uid = (friend['uid'] ?? friend['id'] ?? '')
                          .toString();
                      return uid.isNotEmpty &&
                          !FirebaseDatabaseService.isBlocked(uid);
                    }).isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Text(
                          AppLocalizations.tr3(
                            'مفيش أصدقاء لسه. ضيف صاحبك من تبويب أنا > الأصدقاء',
                            'ما في أصدقاء لسا. أضف صديقك من تبويب أنا > الأصدقاء',
                            'No friends yet. Add one from Me > Friends and requests.',
                          ),
                          style: TextStyle(color: _mutedColor, fontSize: 12),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// One conversation. Old messages scroll up, the newest sit at the bottom.
class ChatThreadScreen extends StatefulWidget {
  final String chatId;
  final String title;
  final String myUid;
  final String myName;
  final List<String> otherUids;
  final bool isArabic;
  final bool isDarkMode;

  /// True for group chats: the thread shows a "Leave group" action (S11).
  /// Direct chats never offer it — leaving a DM would strand the other side.
  final bool isGroup;

  const ChatThreadScreen({
    super.key,
    required this.chatId,
    required this.title,
    required this.myUid,
    required this.myName,
    this.otherUids = const <String>[],
    this.isArabic = true,
    this.isDarkMode = true,
    this.isGroup = false,
  });

  @override
  State<ChatThreadScreen> createState() => _ChatThreadScreenState();
}

class _ChatThreadScreenState extends State<ChatThreadScreen> {
  final TextEditingController _controller = TextEditingController();
  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  List<Map<String, dynamic>> _messages = <Map<String, dynamic>>[];
  bool _sending = false;
  bool _loading = true;
  bool _leaving = false;

  /// KIVOO_SPEED (K1): pages loaded by scroll-back, oldest first. They live
  /// apart from [_messages] (the live newest-50 page) because every stream
  /// event replaces [_messages] — prepending into it would be wiped on the
  /// next new message.
  final List<Map<String, dynamic>> _older = <Map<String, dynamic>>[];
  final ScrollController _scrollController = ScrollController();
  bool _loadingOlder = false;
  bool _hasMoreOlder = true;

  /// KIVOO_SECFIX (S5): sender names resolved from the trusted users docs
  /// (users/{uid}.username), keyed by sender uid. The embedded sender_name
  /// on a message is sender-written and untrusted — see [_senderName].
  final Map<String, String> _resolvedNames = <String, String>{};
  final Set<String> _resolving = <String>{};

  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _sub = ChatService.messages(widget.chatId).listen(
      (rows) {
        if (!mounted) return;
        setState(() {
          _messages = rows;
          _loading = false;
        });
        _resolveSenders(rows);
      },
      onError: (Object error) {
        if (!mounted) return;
        setState(() => _loading = false);
      },
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _sub?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients || _loadingOlder || !_hasMoreOlder) {
      return;
    }
    // Reached the top: load the next older page.
    if (_scrollController.position.pixels <=
        _scrollController.position.minScrollExtent + 40) {
      _loadOlder();
    }
  }

  /// KIVOO_SPEED (K1): loads the 50 messages older than the oldest one on
  /// screen, via the keyset cursor in [ChatService.messagesPage]. A page
  /// shorter than 50 means the history is exhausted.
  Future<void> _loadOlder() async {
    if (_loadingOlder || !_hasMoreOlder) return;
    final all = <Map<String, dynamic>>[..._older, ..._messages];
    if (all.isEmpty) return;
    final oldestId = (all.first['id'] ?? '').toString();
    if (oldestId.isEmpty) return;
    setState(() => _loadingOlder = true);
    try {
      final cursor = await ChatService.messageDoc(widget.chatId, oldestId);
      if (cursor == null) {
        if (mounted) {
          setState(() {
            _hasMoreOlder = false;
            _loadingOlder = false;
          });
        }
        return;
      }
      final page = await ChatService.messagesPage(
        widget.chatId,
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
        _older.insertAll(0, fresh);
        if (page.rows.length < 50) _hasMoreOlder = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  /// Resolves every distinct sender in [rows] to the username on their
  /// trusted profile doc, once per uid for this thread's lifetime.
  void _resolveSenders(List<Map<String, dynamic>> rows) {
    for (final row in rows) {
      final senderUid = (row['sender'] ?? '').toString();
      if (senderUid.isEmpty ||
          senderUid == widget.myUid ||
          _resolvedNames.containsKey(senderUid) ||
          _resolving.contains(senderUid)) {
        continue;
      }
      _resolving.add(senderUid);
      FirebaseDatabaseService.getUsernameForUid(senderUid).then((name) {
        _resolving.remove(senderUid);
        // Cache even an empty result so a uid without a profile is looked
        // up once, not on every stream event.
        _resolvedNames[senderUid] = name;
        if (name.isNotEmpty && mounted) setState(() {});
      });
    }
  }

  /// KIVOO_SECFIX (S5): the name shown above someone else's message. The
  /// stored sender_name is written by the sender — anyone can put any name
  /// there — so the username resolved from users/{sender} wins whenever it
  /// exists. The embedded value is only an unverified fallback, and nothing
  /// shown here presents it as a verified identity.
  String _senderName(Map<String, dynamic> row) {
    final senderUid = (row['sender'] ?? '').toString();
    final resolved = _resolvedNames[senderUid];
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return (row['sender_name'] ?? '').toString();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final sent = await ChatService.send(
        chatId: widget.chatId,
        uid: widget.myUid,
        name: widget.myName,
        text: text,
        otherUids: widget.otherUids,
      );
      if (!mounted) return;
      if (!sent) {
        // KIVOO_SECFIX (S8): the 1s send throttle reports 'too_fast' so
        // the user gets a "slow down" hint instead of the blocked-word text.
        final tooFast = ChatService.lastSendRejection == 'too_fast';
        AppBanner.auto(context, tooFast
                  ? AppLocalizations.tr3(
                      'استنى لحظة قبل ما تبعت تاني',
                      'انتظر لحظة قبل ما ترسل مرة ثانية',
                      'Wait a moment before sending again',
                    )
                  : AppLocalizations.tr3(
                      'الرسالة مش اتبعتت: فيها كلمة ممنوعة أو فاضية',
                      'الرسالة ما انرسلت: فيها كلمة ممنوعة أو فاضية',
                      'Not sent: the message is empty or has a blocked word',
                    ));
        return;
      }
      _controller.clear();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Leaves this group chat (S11): confirms first, removes only myself via
  /// ChatService.leaveGroup, then closes the thread — a leaver can no longer
  /// read the chat, so staying would only show a denied stream.
  Future<void> _confirmLeave() async {
    if (_leaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          AppLocalizations.tr3(
            'تخرج من الجروب؟',
            'تغادر المجموعة؟',
            'Leave this group?',
          ),
        ),
        content: Text(
          AppLocalizations.tr3(
            'مش هتشوف رسايله تاني، ولو عايز ترجع لازم حد من الأعضاء يضيفك.',
            'لن ترى رسائله بعد ذلك، وللعودة يجب أن يضيفك أحد الأعضاء.',
            "You won't see its messages anymore. To rejoin, a member has to add you back.",
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(AppLocalizations.tr3('إلغاء', 'إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(AppLocalizations.tr3('اخرج', 'غادر', 'Leave')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _leaving = true);
    try {
      await ChatService.leaveGroup(
        chatId: widget.chatId,
        myUid: widget.myUid,
      );
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _leaving = false);
      AppBanner.auto(context, AppLocalizations.tr3(
              'مقدرناش نخرجك من الجروب. جرب تاني.',
              'ما قدرنا نخرجك من المجموعة. جرّب مرة ثانية.',
              'Could not leave the group. Try again.',
            ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final blocked = FirebaseDatabaseService.blockedCache;
    // KIVOO_SPEED (K1): scroll-back pages first, then the live page.
    final all = <Map<String, dynamic>>[..._older, ..._messages];
    final visible = all.where((row) {
      final sender = (row['sender'] ?? '').toString();
      return !blocked.contains(sender);
    }).toList();

    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        decoration: KivooTheme.background(widget.isDarkMode),
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            title: Text(
              widget.title.trim().isEmpty ? 'Chat' : widget.title,
              style: TextStyle(color: _textColor, fontWeight: FontWeight.bold),
            ),
            actions: <Widget>[
              if (widget.isGroup)
                PopupMenuButton<String>(
                  icon: Icon(Icons.more_vert_rounded, color: _textColor),
                  onSelected: (value) {
                    if (value == 'leave') _confirmLeave();
                  },
                  itemBuilder: (context) => <PopupMenuEntry<String>>[
                    PopupMenuItem<String>(
                      value: 'leave',
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.exit_to_app_rounded,
                            color: Colors.redAccent,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            AppLocalizations.tr3(
                              'اخرج من الجروب',
                              'غادر المجموعة',
                              'Leave group',
                            ),
                            style: const TextStyle(color: Colors.redAccent),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: Column(
            children: <Widget>[
              if (_loadingOlder)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Expanded(
                child: _loading
                    ? const SkeletonList(rows: 8, showAvatar: false)
                    : visible.isEmpty
                    ? Center(
                        child: Text(
                          AppLocalizations.tr3(
                            'ابدأ الكلام 👋',
                            'ابدأ الكلام 👋',
                            'Say hello 👋',
                          ),
                          style: TextStyle(color: _mutedColor, fontSize: 14),
                        ),
                      )
                    : ListView.builder(
                        controller: _scrollController,
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final row = visible[index];
                          final isMine =
                              (row['sender'] ?? '').toString() == widget.myUid;
                          final text = (row['text'] ?? '').toString();
                          final sender = _senderName(row);
                          return Align(
                            alignment: isMine
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 10,
                              ),
                              constraints: BoxConstraints(
                                maxWidth: min(
                                  300,
                                  MediaQuery.sizeOf(context).width * 0.75,
                                ),
                              ),
                              decoration: BoxDecoration(
                                color: isMine
                                    ? KivooTheme.accent(widget.isDarkMode)
                                    : widget.isDarkMode
                                    ? KivooTheme.inkOnDark.withValues(
                                        alpha: 0.08,
                                      )
                                    : KivooTheme.inkOnDark,
                                borderRadius: BorderRadius.circular(
                                  KivooTheme.rMd,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (!isMine && sender.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 2),
                                      child: Text(
                                        sender,
                                        style: TextStyle(
                                          color: KivooTheme.cyan,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  Text(
                                    text,
                                    style: TextStyle(
                                      color: isMine
                                          ? KivooTheme.inkOnDark
                                          : _textColor,
                                      fontSize: 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          style: TextStyle(color: _textColor),
                          textInputAction: TextInputAction.send,
                          onSubmitted: (_) => _send(),
                          decoration: InputDecoration(
                            hintText: AppLocalizations.tr3(
                              'اكتب رسالة',
                              'اكتب رسالة',
                              'Type a message',
                            ),
                            hintStyle: TextStyle(color: _mutedColor),
                            filled: true,
                            fillColor: widget.isDarkMode
                                ? KivooTheme.inkOnDark.withValues(alpha: 0.06)
                                : KivooTheme.inkOnDark,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(22),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: KivooSpacing.sm),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: KivooTheme.accent(widget.isDarkMode),
                        ),
                        onPressed: _sending ? null : _send,
                        icon: const Icon(
                          Icons.send_rounded,
                          color: KivooTheme.inkOnDark,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
