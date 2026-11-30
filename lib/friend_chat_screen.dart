import 'dart:async';

import 'package:flutter/material.dart';

import 'game_invite_service.dart';
import 'socket_service.dart';
import 'voice_room_screen.dart';
import 'localization.dart';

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
  Color get _background =>
      widget.isDarkMode ? const Color(0xFF090A10) : const Color(0xFFF5F8FB);
  Color get _textColor =>
      widget.isDarkMode ? Colors.white : const Color(0xFF172033);
  Color get _mutedColor =>
      widget.isDarkMode ? Colors.white60 : Colors.black54;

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
      _toast(_AppLocalizations.tr3('اتبعتت الدعوة', 'انرسلت الدعوة', 'Invite sent'));
    } catch (e) {
      _toast(_AppLocalizations.tr3('الدعوة مابعتتش: $e', 'الدعوة ما انرسلت: $e', 'Could not send: $e'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _answer(Map<String, dynamic> invite, bool accepted) async {
    final id = (invite['id'] ?? '').toString();
    if (id.isEmpty) return;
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
            (_AppLocalizations.tr3('مش قادر أدخل الغرفة', 'ما أقدر أدخل الغرفة', 'Could not join the room')),
      );
    });
    SocketService.joinVoiceRoom(
      roomCode: code,
      playerName: widget.myName,
    );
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
                _AppLocalizations.tr3('رسايل اللعبة', 'رسائل اللعبة', 'Game messages'),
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
                          _AppLocalizations.tr3('مفيش رسايل لسه. أول ما حد يبعت دعوة للعبة هتلاقيها هنا.', 'ما في رسائل لسا. أول ما أحد يرسل دعوة لعبة بتظهر هنا.', 'No messages yet. Game invites show up here.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: _mutedColor, fontSize: 13),
                        ),
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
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
                      _AppLocalizations.tr3('ابعت دعوة للغرفة ${widget.roomCode}', 'أرسل دعوة لغرفة ${widget.roomCode}', 'Invite to room ${widget.roomCode}'),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF8B5CF6),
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

    final statusLabel = status == 'accepted'
        ? (_AppLocalizations.tr3('تم القبول', 'تم القبول', 'Accepted'))
        : status == 'declined'
        ? (_AppLocalizations.tr3('مرفوضة', 'مرفوضة', 'Declined'))
        : (_AppLocalizations.tr3('مستنية الرد', 'بانتظار الرد', 'Waiting for an answer'));

    return Align(
      alignment: fromMe ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          gradient: fromMe
              ? const LinearGradient(
                  colors: <Color>[Color(0xFF8B5CF6), Color(0xFF6D3BD6)],
                )
              : null,
          color: fromMe
              ? null
              : (widget.isDarkMode
                    ? const Color(0xFF161224)
                    : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: fromMe
              ? null
              : Border.all(
                  color: const Color(0xFF8B5CF6).withValues(alpha: 0.3),
                ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.sports_esports_rounded,
                  size: 18,
                  color: fromMe ? Colors.white : const Color(0xFF8B5CF6),
                ),
                const SizedBox(width: 8),
                Text(
                  game,
                  style: TextStyle(
                    color: fromMe ? Colors.white : _textColor,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              fromMe
                  ? (_AppLocalizations.tr3('بعتهالك دعوة للعب في غرفة $code', 'أرسل لك دعوة لعب في غرفة $code', 'I invited you to room $code'))
                  : (_AppLocalizations.tr3('بعتلك دعوة للعب في غرفة $code', 'أرسلت لك دعوة لعب في غرفة $code', 'Invited you to room $code')),
              style: TextStyle(
                color: fromMe ? Colors.white70 : _mutedColor,
                fontSize: 12,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              statusLabel,
              style: TextStyle(
                color: fromMe
                    ? Colors.white
                    : (status == 'accepted'
                          ? const Color(0xFF7ED957)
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
                      onPressed: joining ? null : () => _answer(invite, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF7ED957),
                        foregroundColor: const Color(0xFF17251A),
                        padding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      child: joining
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _AppLocalizations.tr3('موافق', 'موافق', 'Accept'),
                              style: const TextStyle(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => _answer(invite, false),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.redAccent,
                    ),
                    child: Text(_AppLocalizations.tr3('رفض', 'رفض', 'Decline')),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

