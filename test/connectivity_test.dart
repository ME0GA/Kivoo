import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/localization.dart';
import 'package:kivoo/services/connectivity_service.dart';
import 'package:kivoo/widgets/connectivity_banner.dart';

void main() {
  group('ConnectivityService', () {
    test('platform none reports offline without probing', () async {
      var probes = 0;
      final changes = StreamController<List<ConnectivityResult>>();
      final service = ConnectivityService(
        platformChanges: () => changes.stream,
        platformCheck: () async => [ConnectivityResult.wifi],
        reachabilityProbe: () async {
          probes++;
          return true;
        },
      );
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      service.start();
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline, isTrue);
      final probesAfterStart = probes;

      changes.add([ConnectivityResult.none]);
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline, isFalse);
      expect(probes, probesAfterStart);
    });

    test('captive portal: link up but probe fails stays offline, '
        'then recovers when probe succeeds', () async {
      var reachable = false;
      final changes = StreamController<List<ConnectivityResult>>();
      final service = ConnectivityService(
        platformChanges: () => changes.stream,
        platformCheck: () async => [ConnectivityResult.wifi],
        reachabilityProbe: () async => reachable,
      );
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      service.start();
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline, isFalse);

      reachable = true;
      changes.add([ConnectivityResult.mobile]);
      await Future<void>.delayed(Duration.zero);
      expect(service.isOnline, isTrue);
    });

    test('stream emits only on change', () async {
      final changes = StreamController<List<ConnectivityResult>>();
      final service = ConnectivityService(
        platformChanges: () => changes.stream,
        platformCheck: () async => [ConnectivityResult.none],
        reachabilityProbe: () async => false,
      );
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      final seen = <bool>[];
      final sub = service.online.listen(seen.add);
      addTearDown(sub.cancel);
      service.start();
      await Future<void>.delayed(Duration.zero);
      changes.add([ConnectivityResult.none]);
      await Future<void>.delayed(Duration.zero);
      expect(seen, [false]);
    });
  });

  group('ConnectivityBanner', () {
    testWidgets('shows offline bar with retry, hides when back online', (
      tester,
    ) async {
      appLocale.setLanguageSilently('العربية (مصر)');
      final changes = StreamController<List<ConnectivityResult>>();
      var reachable = false;
      final service = ConnectivityService(
        platformChanges: () => changes.stream,
        platformCheck: () async => [ConnectivityResult.wifi],
        reachabilityProbe: () async => reachable,
      );
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      service.start();
      await tester.pumpWidget(
        MaterialApp(
          home: ConnectivityBanner(
            service: service,
            child: const Scaffold(body: Text('home-content')),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('مفيش اتصال بالإنترنت'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('home-content'), findsOneWidget);

      reachable = true;
      changes.add([ConnectivityResult.wifi]);
      await tester.pump();
      await tester.pump();
      expect(find.text('مفيش اتصال بالإنترنت'), findsNothing);
      expect(find.text('home-content'), findsOneWidget);
    });
  });
}
