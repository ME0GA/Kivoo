import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/socket_service.dart';

// KIVOO_ERRFIX Phase 3: socket auto-retry.
// The retry loop itself lives in the socket.io Manager (exponential
// backoff + jitter, attempts effectively infinite); what is tested here
// is the app's side of the contract: the backoff window is sane, and an
// intentional disconnect never resurrects the socket. A live-server
// reconnect test is deliberately NOT attempted here (no server on this VM).
void main() {
  group('SocketService reconnect backoff', () {
    test('backoff window is sane: floor < ceiling, ceiling bounded', () {
      expect(SocketService.reconnectDelayMs, greaterThan(0));
      expect(
        SocketService.reconnectDelayMaxMs,
        greaterThan(SocketService.reconnectDelayMs),
      );
      // A dead server must not be hammered more often than every 30s.
      expect(SocketService.reconnectDelayMaxMs, lessThanOrEqualTo(60000));
    });

    test('reconnect attempts are effectively infinite', () {
      // Retry must not give up after N attempts while the app is open;
      // only an explicit disconnect() stops the loop.
      expect(SocketService.reconnectAttempts, greaterThanOrEqualTo(100000));
    });
  });

  group('SocketService disconnect', () {
    test('disconnect with no socket is a no-op and creates none', () {
      expect(SocketService.maybeSocket, isNull);
      SocketService.disconnect();
      // The lazy `socket` getter would silently spin a fresh connection
      // back up; disconnect() must never use it.
      expect(SocketService.maybeSocket, isNull);
    });
  });
}
