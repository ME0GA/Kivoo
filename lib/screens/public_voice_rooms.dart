import 'dart:async';

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/socket_service.dart';

/// The open-room list on the Voice Rooms tab: every public room with its name,
/// who is in it and how many seats are taken. Tapping a room joins it through
/// the same path as join-by-code.
class PublicVoiceRooms extends StatefulWidget {
  const PublicVoiceRooms({
    super.key,
    required this.isDarkMode,
    required this.isArabic,
    required this.onJoin,
  });

  final bool isDarkMode;
  final bool isArabic;

  /// Called with the room code and the password the player typed (empty for
  /// open rooms).
  final void Function(String roomCode, String password) onJoin;

  @override
  State<PublicVoiceRooms> createState() => _PublicVoiceRoomsState();
}

class _PublicVoiceRoomsState extends State<PublicVoiceRooms> {
  List<Map<String, dynamic>> _rooms = <Map<String, dynamic>>[];
  bool _loaded = false;
  Timer? _timer;
  bool _subscribed = false;

  String _t(String ar, String en) => widget.isArabic ? ar : en;

  @override
  void initState() {
    super.initState();
    _refresh();
    // KIVOO_SPEED (K8): the list used to re-request every 8s whether
    // anything changed or not. Now every socket event that can change the
    // list refreshes it immediately, and the timer is only a 30s fallback.
    // True push still needs a server broadcast: the server only answers
    // `listVoiceRooms` today, it never pushes `voiceRoomList` when another
    // player creates or leaves a room, so the fallback poll cannot go away
    // entirely without a Mega_Server change (see the report).
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _subscribeRoomEvents();
  }

  /// Room-lifecycle events that can change the open-room list. These fire
  /// for this client (its own creates/joins/reconnects); other players'
  /// rooms still arrive through the fallback poll above.
  void _subscribeRoomEvents() {
    try {
      final socket = SocketService.socket;
      socket.on('connect', _onSocketEvent);
      socket.on('voiceRoomCreated', _onSocketEvent);
      socket.on('voiceRoomJoined', _onSocketEvent);
      socket.on('roomCreated', _onSocketEvent);
      socket.on('roomJoined', _onSocketEvent);
    } catch (_) {
      // The list is decoration: a dropped socket must never break the tab.
    }
  }

  void _onSocketEvent(dynamic _) => _refresh();

  @override
  void dispose() {
    _timer?.cancel();
    final socket = SocketService.maybeSocket;
    socket?.off('voiceRoomList', _onList);
    socket?.off('connect', _onSocketEvent);
    socket?.off('voiceRoomCreated', _onSocketEvent);
    socket?.off('voiceRoomJoined', _onSocketEvent);
    socket?.off('roomCreated', _onSocketEvent);
    socket?.off('roomJoined', _onSocketEvent);
    super.dispose();
  }

  void _onList(dynamic data) {
    if (!mounted) return;
    final list = data is List ? data : const <dynamic>[];
    setState(() {
      _rooms = list
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
      _loaded = true;
    });
  }

  void _refresh() {
    try {
      SocketService.ensureConnected();
      final socket = SocketService.socket;
      // KIVOO_SPEED (K8): subscribe once — the old code re-registered the
      // listener on every refresh.
      if (!_subscribed) {
        socket.on('voiceRoomList', _onList);
        _subscribed = true;
      }
      socket.emit('listVoiceRooms');
    } catch (_) {
      // The list is decoration: a dropped socket must never break the tab.
    }
  }

  Future<void> _join(Map<String, dynamic> room) async {
    final code = (room['roomCode'] ?? '').toString();
    if (code.isEmpty) return;
    if (room['hasPassword'] != true) {
      widget.onJoin(code, '');
      return;
    }
    final controller = TextEditingController();
    final password = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('الغرفة دي بباسورد', 'This room has a password')),
        content: TextField(
          controller: controller,
          obscureText: true,
          decoration: InputDecoration(hintText: _t('الباسورد', 'Password')),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_t('إلغاء', 'Cancel')),
          ),
          TextButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(_t('ادخل', 'Join')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (password == null || password.isEmpty) return;
    widget.onJoin(code, password);
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.isDarkMode;
    final textColor = KivooTheme.ink(dark);
    final muted = dark ? Colors.white60 : Colors.black54;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                _t('الغرف المفتوحة', 'Open rooms') +
                    (_rooms.isEmpty ? '' : '  (${_rooms.length})'),
                style: TextStyle(
                  color: textColor,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: _t('تحديث', 'Refresh'),
              onPressed: _refresh,
              icon: Icon(Icons.refresh_rounded, color: KivooTheme.cyanBright),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (!_loaded)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: KivooTheme.cyanBright,
                ),
              ),
            ),
          )
        else if (_rooms.isEmpty)
          _card(
            dark,
            Text(
              _t(
                'مفيش غرف مفتوحة دلوقتي. اعمل غرفة وهتظهر هنا للكل.',
                'No open rooms right now. Create one and it shows up here for everyone.',
              ),
              style: TextStyle(color: muted, fontSize: 12),
            ),
          )
        else
          for (final room in _rooms) ...<Widget>[
            _roomCard(room, dark, textColor, muted),
            const SizedBox(height: 10),
          ],
      ],
    );
  }

  Widget _card(bool dark, Widget child) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dark ? Colors.white.withValues(alpha: 0.05) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: KivooTheme.cyanBright.withValues(alpha: 0.3)),
      ),
      child: child,
    );
  }

  Widget _roomCard(
    Map<String, dynamic> room,
    bool dark,
    Color textColor,
    Color muted,
  ) {
    final name = (room['roomName'] ?? '').toString();
    // KIVOO_ROOM_LABEL: the server fills gameType with 'Quiz Game' for a room
    // where nobody picked a game, so a plain voice room was labelled
    // "Quiz Game". Only show a game label when a real game is attached.
    final rawGame = (room['gameType'] ?? '').toString().trim();
    final game =
        (rawGame.isEmpty || rawGame == 'Quiz Game' || rawGame == 'Default Game')
        ? ''
        : rawGame;
    final count = (room['memberCount'] ?? 0) as num;
    final max = (room['maxMembers'] ?? 0) as num;
    final locked = room['hasPassword'] == true;
    final names = (room['memberNames'] is List)
        ? (room['memberNames'] as List).where((e) => e != null).map((e) => e.toString()).toList()
        : <String>[];
    final more = count.toInt() - names.length;
    final who = names.isEmpty
        ? ''
        : names.join('، ') + (more > 0 ? ' +$more' : '');
    final full = max > 0 && count >= max;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: full ? null : () => _join(room),
      child: _card(
        dark,
        Row(
          children: <Widget>[
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: KivooTheme.glassViolet.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                locked ? Icons.lock_rounded : Icons.mic_rounded,
                color: KivooTheme.cyanBright,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name.isEmpty ? _t('غرفة صوتية', 'Voice room') : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (game.isNotEmpty)
                    Text(game, style: TextStyle(color: muted, fontSize: 11)),
                  if (who.isNotEmpty)
                    Text(
                      who,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: <Widget>[
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(Icons.people_alt_rounded, size: 15, color: muted),
                    const SizedBox(width: 4),
                    Text(
                      '${count.toInt()}/${max.toInt()}',
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w800,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  full ? _t('مكتملة', 'Full') : _t('ادخل', 'Join'),
                  style: TextStyle(
                    color: full ? muted : KivooTheme.cyanBright,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
