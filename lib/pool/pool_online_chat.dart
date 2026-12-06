import 'dart:async';

import 'pool_match_chat.dart';
import 'pool_online_service.dart';

/// The ONLINE in-match chat backend: quick-chat phrases travel over the
/// socket to the opponent (and to spectators), instead of staying local
/// like the vs-AI chat.
///
/// The interface lives in pool_match_chat.dart (built in parallel by the
/// match-presentation worker) and is implemented here exactly — this
/// file does NOT redefine it.
///
/// Wire-up (coordinator): the match screen creates
/// `OnlineChatBackend(matchId: ..., myUid: ...)` when the match is an
/// online match and passes it to the chat bubble; for vs-AI matches it
/// keeps the local backend. If the socket drops mid-match, [send] does
/// nothing (no fake echo) and [incoming] simply stops — the chat bubble
/// shows "Chat unavailable — reconnecting" via the service's
/// [PoolOnlineService.isOnline].
///
/// Chat rides on the dedicated `pool:chat` channel, NOT the shot
/// channel, so a phrase is never dropped by the server's turn check.
class OnlineChatBackend implements PoolChatBackend {
  OnlineChatBackend({required this.matchId, required this.myUid}) {
    _service.ensureListening();
    _chatSub = _service.onChat.listen(_onChatEvent);
    _cheerSub = _service.onCheer.listen(_onCheerEvent);
  }

  final String matchId;
  final String myUid;
  final PoolOnlineService _service = PoolOnlineService.instance;

  final List<PoolChatMessage> _history = [];
  final _incomingController = StreamController<PoolChatMessage>.broadcast();
  StreamSubscription<Map<String, dynamic>>? _chatSub;
  StreamSubscription<Map<String, dynamic>>? _cheerSub;

  void _add(PoolChatMessage message) {
    _history.add(message);
    _incomingController.add(message);
  }

  void _onChatEvent(Map<String, dynamic> event) {
    if (event['matchId'] != matchId) return;
    if (event['fromUid'] == myUid) return;
    final phrase = event['phrase']?.toString() ?? '';
    if (phrase.isEmpty) return;
    _add(
      PoolChatMessage(text: phrase, fromMe: false, at: DateTime.now()),
    );
  }

  void _onCheerEvent(Map<String, dynamic> event) {
    if (event['matchId'] != matchId) return;
    final name = event['fromName']?.toString() ?? 'Someone';
    _add(
      PoolChatMessage(
        text: '👏 $name cheered!',
        fromMe: false,
        at: DateTime.now(),
      ),
    );
  }

  @override
  List<PoolChatMessage> get messages => List.unmodifiable(_history);

  @override
  Stream<PoolChatMessage> get incoming => _incomingController.stream;

  @override
  void send(String phrase) {
    final trimmed = phrase.trim();
    if (trimmed.isEmpty) return;
    if (!_service.isOnline) return;
    _add(
      PoolChatMessage(text: trimmed, fromMe: true, at: DateTime.now()),
    );
    _service.sendChat(matchId: matchId, phrase: trimmed);
  }

  @override
  void dispose() {
    _chatSub?.cancel();
    _cheerSub?.cancel();
    _incomingController.close();
  }
}
