import 'package:flutter/material.dart';

import '../../services/chat_service.dart';
import '../../config/localization.dart';
import 'messages_screen.dart';

/// The conversation with one friend.
///
/// The friend card's "Messages" button lands here. It used to open the
/// game-invites inbox, so tapping "Messages" showed "Game messages" instead of
/// the conversation. This is the same direct thread the Messages tab opens, so
/// both paths read and write one conversation.
class FriendChatScreen extends StatefulWidget {
  final String friendUid;
  final String friendName;
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final String roomCode;
  final String roomName;

  const FriendChatScreen({
    super.key,
    required this.friendUid,
    required this.friendName,
    required this.myUid,
    required this.myName,
    this.currentLanguage = 'العربية',
    this.isDarkMode = true,
    this.roomCode = '',
    this.roomName = '',
  });

  @override
  State<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends State<FriendChatScreen> {
  String _chatId = '';
  bool _failed = false;

  bool get _isArabic => widget.currentLanguage != 'English';

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    if (widget.friendUid.isEmpty || widget.myUid.isEmpty) {
      setState(() => _failed = true);
      return;
    }
    try {
      final chatId = await ChatService.ensureDm(
        myUid: widget.myUid,
        myName: widget.myName,
        otherUid: widget.friendUid,
        otherName: widget.friendName,
      );
      if (!mounted) return;
      setState(() => _chatId = chatId);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.friendName)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              AppLocalizations.tr3(
                'مقدرناش نفتح المحادثة. اتأكد من النت وجرب تاني.',
                'ما قدرنا نفتح المحادثة. تأكد من النت وجرّب مرة ثانية.',
                'Could not open the chat. Check your connection and try again.',
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }
    if (_chatId.isEmpty) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return ChatThreadScreen(
      chatId: _chatId,
      title: widget.friendName,
      myUid: widget.myUid,
      myName: widget.myName,
      otherUids: <String>[widget.friendUid],
      isArabic: _isArabic,
      isDarkMode: widget.isDarkMode,
    );
  }
}
