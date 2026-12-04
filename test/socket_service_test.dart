import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/socket_service.dart';

void main() {
  group('SocketService player ID handling', () {
    test('uses fallback Firebase uid when payload is empty', () {
      final id = SocketService.resolvePlayerId({
        'player_Id': null,
      }, fallbackId: 'firebase-uid-123');

      expect(id, 'firebase-uid-123');
    });

    test('extracts player id from known payload keys', () {
      final id = SocketService.resolvePlayerId({
        'playerId': 'socket-player-456',
      }, fallbackId: '');

      expect(id, 'socket-player-456');
    });

    test('extracts player id from direct string payloads', () {
      final id = SocketService.resolvePlayerId(
        'socket-player-789',
        fallbackId: '',
      );

      expect(id, 'socket-player-789');
    });

    test('extracts player id from socket_id payloads', () {
      final id = SocketService.resolvePlayerId({
        'socket_id': 'socket-player-101',
      }, fallbackId: '');

      expect(id, 'socket-player-101');
    });
  });
}
