import 'dart:async';

import 'dart:math';

import 'package:flutter/material.dart';

import 'game_invite_service.dart';
import 'socket_service.dart';
import 'voice_room_screen.dart';
import 'localization.dart';
import 'app_theme.dart';

/// The game messages between two friends. Invites sent from a Tile Match
/// lobby land here, and accepting one walks the player into that room, which
/// puts them straight into the game lobby.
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
  StreamSubscription<List<Map<String, dynamic>>>? _sub;
  List<Map<String, dynamic>> _messages = <Map<String, dynamic>>[];
  String _joiningRoom = '';
  bool _sending = false;

  bool get _isArabic => widget.currentLanguage == 'العربية';
  Color get _background => KivooTheme.scaffoldFor(widget.isDarkMode);
  Color get _textColor => KivooTheme.ink(widget.isDarkMode);
  Color get _mutedColor => KivooTheme.mutedFor(widget.isDarkMode);

  @override
  void initState() {
    super.initState();
    _sub = GameInviteService.thread(widget.myUid, widget.friendUid).listen((
      list,
    ) {
      if (!mounted) return;
      setState(() => _messages = list);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _sendInvite() async {
    if (_sending || widget.roomCode.isEmpty) return;
    setState(() => _sending = true);
    try {
      await GameInviteService.sendInvite(
        fromUid: widget.myUid,
        fromName: widget.myName,
        toUid: widget.friendUid,
        toName: widget.friendName,
        roomCode: widget.roomCode,
        roomName: widget.roomName,
        gameType: 'Tile Match',
      );
      _toast(
        AppLocalizations.tr3('اتبعتت الدعوة', 'انرسلت الدعوة', 'Invite sent'),
      );
    } catch (e) {
      _toast(
        AppLocalizations.tr3(
          'الدعوة مابعتتش: $e',
          'الدعوة ما انرسلت: $e',
          'Could not send: $e',
        ),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Invite ids with an answer in flight: both Accept and Decline are
  /// disabled while one is, so a double-tap cannot answer twice (m9).
  final Set<String> _answering = <String>{};

  Future<void> _answer(Map<String, dynamic> invite, bool accepted) async {
    final id = (invite['id'] ?? '').toString();
    if (id.isEmpty || _answering.contains(id)) return;
    setState(() => _answering.add(id));
    try {
    if (!accepted) {
      await GameInviteService.respond(id, accepted: false);
      return;
    }
    final code = (invite['room_code'] ?? '').toString();
    if (code.isEmpty) return;
    await GameInviteService.respond(id, accepted: true);
    if (!mounted) return;
    setState(() => _joiningRoom = code);
    _joinRoom(code);
    } finally {
      if (mounted) setState(() => _answering.remove(id));
    }
  }

  void _joinRoom(String code) {
    SocketService.ensureConnected();
    SocketService.socket.once('voiceRoomJoined', (raw) {
      if (!mounted) return;
      final data = raw is Map
          ? Map<String, dynamic>.from(raw)
          : <String, dynamic>{};
      setState(() => _joiningRoom = '');
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => VoiceRoomScreen(
            roomCode: data['roomCode']?.toString() ?? code,
            roomName: data['roomName']?.toString() ?? widget.roomName,
            roomType: data['roomType']?.toString() ?? 'عادي',
            isHost: false,
            playerName: widget.myName,
            initialMembers: (data['members'] is List)
                ? (data['members'] as List)
                      .whereType<Map>()
                      .map((e) => Map<String, dynamic>.from(e))
                      .toList()
                : const <Map<String, dynamic>>[],
            currentLanguage: widget.currentLanguage,
            isDarkMode: widget.isDarkMode,
            initialGameOpen: data['gameOpen'] == true,
          ),
        ),
      );
    });
    SocketService.socket.once('voiceRoomError', (message) {
      if (!mounted) return;
      setState(() => _joiningRoom = '');
      _toast(
        message?.toString() ??
            (AppLocalizations.tr3(
              'مش قادر أدخل الغرفة',
              'ما أقدر أدخل الغرفة',
              'Could not join the room',
            )),
      );
    });
    SocketService.joinVoiceRoom(roomCode: code, playerName: widget.myName);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: _isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: _background,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.friendName,
                style: TextStyle(
                  color: _textColor,
                  fontWeight: FontWeight.w900,
                  fontSize: 17,
                ),
              ),
              Text(
                AppLocalizations.tr3(
                  'رسايل اللعبة',
                  'رسائل اللعبة',
                  'Game messages',
                ),
                style: TextStyle(color: _mutedColor, fontSize: 11),
              ),
            ],
          ),
        ),
        body: Column(
          children: [
            Expanded(
              child: _messages.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          AppLocalizations.tr3(
                            'مفيش رسايل لسه. أول ما حد يبعت دعوة للعبة هتلاقيها هنا.',
                            'ما في رسائل لسا. أول ما أحد يرسل دعوة لعبة بتظهر هنا.',
                            'No messages yet. Game invites show up here.',
                          ),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _mutedColor, fontSize: 13),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(KivooSpacing.lg),
                      itemCount: _messages.length,
                      itemBuilder: (context, index) {
                        final invite = _messages[index];
                        final fromMe =
                            (invite['from_uid'] ?? '').toString() ==
                            widget.myUid;
                        return _buildInviteBubble(invite, fromMe: fromMe);
                      },
                    ),
            ),
            if (widget.roomCode.isNotEmpty)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                  child: FilledButton.icon(
                    onPressed: _sending ? null : _sendInvite,
                    icon: const Icon(Icons.rocket_launch_rounded, size: 20),
                    label: Text(
                      AppLocalizations.tr3(
                        'ابعت دعوة للغرفة ${widget.roomCode}',
                        'أرسل دعوة لغرفة ${widget.roomCode}',
                        'Invite to room ${widget.roomCode}',
                      ),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.violet,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildInviteBubble(
    Map<String, dynamic> invite, {
    required bool fromMe,
  }) {
    final status = (invite['status'] ?? 'pending').toString();
    final code = (invite['room_code'] ?? '').toString();
    final game = (invite['game_type'] ?? 'Tile Match').toString();
    final pending = status == 'pending';
    final joining = _joiningRoom == code && code.isNotEmpty;
    final answering = _answering.contains((invite['id'] ?? '').toString());

    final statusLabel = status == 'accepted'
        ? (AppLocalizations.tr3('تم القبول', 'تم القبول', 'Accepted'))
        : status == 'declined'
        ? (AppLocalizations.tr3('مرفوضة', 'مرفوضة', 'Declined'))
        : (AppLocalizations.tr3(
            'مستنية الرد',
            'بانتظار الرد',
            'Waiting for an answer',
          ));

    return LayoutBuilder(
      builder: (context, constraints) => Align(
        alignment: fromMe ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          constraints: BoxConstraints(
            maxWidth: min(300, constraints.maxWidth * 0.75),
          ),
          decoration: BoxDecoration(
            gradient: fromMe
                ? const LinearGradient(
                    colors: <Color>[KivooTheme.violet, ChatPalette.bubbleEnd],
                  )
                : null,
            color: fromMe
                ? null
                : (widget.isDarkMode
                      ? KivooTheme.panelDark
                      : KivooTheme.inkOnDark),
            borderRadius: BorderRadius.circular(KivooTheme.rMd),
            border: fromMe
                ? null
                : Border.all(color: KivooTheme.violet.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.sports_esports_rounded,
                    size: 18,
                    color: fromMe ? KivooTheme.inkOnDark : KivooTheme.violet,
                  ),
                  const SizedBox(width: KivooSpacing.sm),
                  Text(
                    game,
                    style: TextStyle(
                      color: fromMe ? KivooTheme.inkOnDark : _textColor,
                      fontWeight: FontWeight.w900,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                fromMe
                    ? (AppLocalizations.tr3(
                        'بعتهالك دعوة للعب في غرفة $code',
                        'أرسل لك دعوة لعب في غرفة $code',
                        'I invited you to room $code',
                      ))
                    : (AppLocalizations.tr3(
                        'بعتلك دعوة للعب في غرفة $code',
                        'أرسلت لك دعوة لعب في غرفة $code',
                        'Invited you to room $code',
                      )),
                style: TextStyle(
                  color: fromMe ? KivooTheme.inkOnDark70 : _mutedColor,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: KivooSpacing.sm),
              Text(
                statusLabel,
                style: TextStyle(
                  color: fromMe
                      ? KivooTheme.inkOnDark
                      : (status == 'accepted'
                            ? KivooTheme.successBright
                            : _mutedColor),
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (pending && !fromMe) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: (joining || answering)
                          ? null
                          : () => _answer(invite, true),
                        style: FilledButton.styleFrom(
                          backgroundColor: KivooTheme.successBright,
                          foregroundColor: ChatPalette.bubbleText,
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        child: joining
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Text(
                                AppLocalizations.tr3(
                                  'موافق',
                                  'موافق',
                                  'Accept',
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                      ),
                    ),
                    const SizedBox(width: KivooSpacing.sm),
                    TextButton(
                      onPressed:
                          answering ? null : () => _answer(invite, false),
                      style: TextButton.styleFrom(
                        foregroundColor: KivooTheme.errorAccent,
                      ),
                      child: Text(
                        AppLocalizations.tr3('رفض', 'رفض', 'Decline'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
