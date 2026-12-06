import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_online_service.dart';
import 'package:kivoo/pool/pool_venues_screen.dart';

/// Fake socket for the online-service tests: records what the service
/// emits and lets the test play the server's side of the conversation
/// (queue updates, matched, shots, timeouts).
class FakePoolSocket implements PoolSocket {
  final List<Map<String, dynamic>> emitted = [];
  final Map<String, List<void Function(dynamic)>> _handlers = {};

  @override
  bool connected = true;

  @override
  void emit(String event, [dynamic data]) {
    emitted.add(<String, dynamic>{'event': event, 'data': data});
  }

  @override
  void on(String event, void Function(dynamic data) handler) {
    _handlers.putIfAbsent(event, () => []).add(handler);
  }

  @override
  void off(String event, [void Function(dynamic data)? handler]) {
    if (handler == null) {
      _handlers.remove(event);
    } else {
      _handlers[event]?.remove(handler);
    }
  }

  /// Pretend the server sent [event] with [data].
  void serverSends(String event, dynamic data) {
    for (final h in List.of(_handlers[event] ?? const [])) {
      h(data);
    }
  }

  bool emittedEvent(String event) =>
      emitted.any((e) => e['event'] == event);
}

void main() {
  group('PoolOnlineService — matchmaking', () {
    test('joinQueue emits pool:joinQueue with venue + entry fee', () {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.joinQueue(
        myUid: 'u1',
        myName: 'Mega',
        entryFee: 1000,
        venueId: 'tokyo',
        trophies: 250,
      );
      final join = socket.emitted.firstWhere(
        (e) => e['event'] == 'pool:joinQueue',
      );
      final data = join['data'] as Map<String, dynamic>;
      expect(data['venueId'], 'tokyo');
      expect(data['entryFee'], 1000);
      expect(data['uid'], 'u1');
      service.dispose();
    });

    test('pool:matched reaches onMatched with a HUMAN opponent', () async {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.ensureListening();
      final future = service.onMatched.first;
      socket.serverSends('pool:matched', <String, dynamic>{
        'matchId': 'm1',
        'opponent': <String, dynamic>{
          'uid': 'u2',
          'name': 'Rival',
          'trophies': 300,
          'isAi': false,
        },
        'entryFee': 1000,
        'pot': 2000,
        'venueId': 'tokyo',
        'yourSeat': 0,
      });
      final matched = await future;
      final opponent = PoolOnlinePlayer.fromJson(
        Map<String, dynamic>.from(matched['opponent'] as Map),
      );
      // The hard rule: a matched opponent is NEVER an AI.
      expect(opponent.isAi, isFalse);
      expect(matched['matchId'], 'm1');
      expect(matched['pot'], 2000);
      service.dispose();
    });

    test('pool:queueTimeout reaches onQueueTimeout (AI is offered, never faked)', () async {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.ensureListening();
      var timedOut = false;
      final sub = service.onQueueTimeout.listen((_) => timedOut = true);
      socket.serverSends('pool:queueTimeout', <String, dynamic>{'waitedMs': 15000});
      await Future<void>.delayed(Duration.zero);
      expect(timedOut, isTrue);
      // And the timeout carries NO opponent: the client must offer
      // "Play vs AI instead" — it never receives a fake human.
      expect(socket.emittedEvent('pool:matched'), isFalse);
      await sub.cancel();
      service.dispose();
    });

    test('leaveQueue emits pool:leaveQueue', () {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.leaveQueue();
      expect(socket.emittedEvent('pool:leaveQueue'), isTrue);
      service.dispose();
    });
  });

  group('PoolOnlineService — shots + chat + cheer', () {
    test('sendShot emits the full packet; opponent shots arrive parsed', () async {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.ensureListening();
      final packet = PoolShotPacket(
        matchId: 'm1',
        fromUid: 'u1',
        angle: 1.2,
        power: 0.8,
        spin: 0.1,
        ballPositions: const [
          {'id': 0, 'x': 10.0, 'y': 20.0, 'potted': false},
          {'id': 3, 'x': 30.0, 'y': 40.0, 'potted': true},
        ],
        events: const ['potted:3'],
      );
      service.sendShot(packet);
      final sent = socket.emitted.firstWhere((e) => e['event'] == 'pool:shot');
      expect((sent['data'] as Map)['events'], ['potted:3']);

      final future = service.onShot.first;
      socket.serverSends('pool:shot', <String, dynamic>{
        'matchId': 'm1',
        'fromUid': 'u2',
        'angle': 0.5,
        'power': 0.6,
        'spin': 0.0,
        'ballPositions': [
          {'id': 0, 'x': 11.0, 'y': 21.0, 'potted': false},
        ],
        'events': ['scratch'],
        'foul': 'scratch',
      });
      final received = await future;
      expect(received.fromUid, 'u2');
      expect(received.events, ['scratch']);
      expect(received.foul, 'scratch');
      service.dispose();
    });

    test('sendChat uses the dedicated pool:chat channel, not shots', () {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.sendChat(matchId: 'm1', phrase: 'Good luck!');
      expect(socket.emittedEvent('pool:chat'), isTrue);
      expect(socket.emittedEvent('pool:shot'), isFalse);
      final sent = socket.emitted.firstWhere((e) => e['event'] == 'pool:chat');
      expect((sent['data'] as Map)['phrase'], 'Good luck!');
      service.dispose();
    });

    test('cheer emits pool:cheer with the match id', () {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.cheer(matchId: 'm1');
      final sent = socket.emitted.firstWhere((e) => e['event'] == 'pool:cheer');
      expect((sent['data'] as Map)['matchId'], 'm1');
      service.dispose();
    });

    test('request times out offline instead of hanging', () async {
      final socket = FakePoolSocket()..connected = false;
      final service = PoolOnlineService(socket: socket);
      final res = await service.request('events');
      expect(res['ok'], isFalse);
      expect(res['error'], 'offline');
      service.dispose();
    });

    test('request/response round-trips through pool:response', () async {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      final future = service.request('events');
      // The request carries a requestId; answer with the same id.
      final req = socket.emitted.firstWhere((e) => e['event'] == 'pool:request');
      final requestId = (req['data'] as Map)['requestId'] as String;
      socket.serverSends('pool:response', <String, dynamic>{
        'requestId': requestId,
        'ok': true,
        'data': <String, dynamic>{'events': []},
      });
      final res = await future;
      expect(res['ok'], isTrue);
      service.dispose();
    });

    test('sendGift keeps the envelope kind giftSend (gift kind is giftKind)', () {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      service.sendGift(toUid: 'u2', kind: 'coins', amount: 500);
      final sent = socket.emitted.firstWhere((e) => e['event'] == 'pool:request');
      final data = sent['data'] as Map<String, dynamic>;
      // Regression: the gift kind ('coins') used to overwrite the
      // request kind, so the server answered 'unknown-kind'.
      expect(data['kind'], 'giftSend');
      expect(data['giftKind'], 'coins');
      expect(data['amount'], 500);
      service.dispose();
    });

    test('friendAccept round-trips (request id is friendRequestId)', () async {
      final socket = FakePoolSocket();
      final service = PoolOnlineService(socket: socket);
      final future = service.friendAccept('fr_abc123');
      final req = socket.emitted.firstWhere((e) => e['event'] == 'pool:request');
      final data = req['data'] as Map<String, dynamic>;
      // Regression: the friend-request id used to overwrite the
      // envelope requestId, so the reply never matched and the call
      // timed out after 10s.
      expect(data['kind'], 'friendAccept');
      expect(data['friendRequestId'], 'fr_abc123');
      expect(data['requestId'], isNot('fr_abc123'));
      socket.serverSends('pool:response', <String, dynamic>{
        'requestId': data['requestId'] as String,
        'kind': 'friendAccept',
        'ok': true,
        'data': <String, dynamic>{},
      });
      final res = await future;
      expect(res['ok'], isTrue);
      service.dispose();
    });
  });

  group('Venues — cross-worker id contract', () {
    test('venue ids are exactly the six contracted ids', () {
      expect(
        kPoolVenues.map((v) => v.id).toList(),
        ['london', 'sydney', 'tokyo', 'cairo', 'dubai', 'jakarta'],
      );
    });

    test('every venue has a positive entry fee and a prize', () {
      for (final v in kPoolVenues) {
        expect(v.entryFee, greaterThan(0));
        expect(v.prize, isNotEmpty);
        expect(v.allInPrize, isNotEmpty);
      }
    });
  });
}
