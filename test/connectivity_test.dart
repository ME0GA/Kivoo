import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/localization.dart';
import 'package:kivoo/services/connectivity_service.dart';
import 'package:kivoo/widgets/offline_overlay.dart';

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

  group('ConnectivityOverlay', () {
    ConnectivityService offlineService(
      StreamController<List<ConnectivityResult>> changes,
      bool Function() reachable,
    ) {
      return ConnectivityService(
        platformChanges: () => changes.stream,
        platformCheck: () async => [ConnectivityResult.wifi],
        reachabilityProbe: () async => reachable(),
      );
    }

    testWidgets('blocking card shows, retry failure stays inline, '
        'auto-dismisses on reconnect', (tester) async {
      appLocale.setLanguageSilently('العربية (مصر)');
      final changes = StreamController<List<ConnectivityResult>>();
      var reachable = false;
      final service = offlineService(changes, () => reachable);
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      service.start();
      await tester.pumpWidget(
        MaterialApp(
          home: ConnectivityOverlay(
            service: service,
            child: const Scaffold(body: Text('home-content')),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('مفيش اتصال بالإنترنت'), findsOneWidget);
      expect(find.text('إعادة المحاولة'), findsOneWidget);
      expect(find.text('المتابعة أوفلاين'), findsOneWidget);
      expect(find.text('خروج'), findsOneWidget);

      await tester.tap(find.text('إعادة المحاولة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // Still offline: card stays, failure shown inline.
      expect(find.text('مفيش اتصال بالإنترنت'), findsOneWidget);
      expect(find.textContaining('لسه مفيش نت'), findsOneWidget);

      reachable = true;
      changes.add([ConnectivityResult.wifi]);
      await tester.pump();
      await tester.pump();
      expect(find.text('مفيش اتصال بالإنترنت'), findsNothing);
      expect(find.text('home-content'), findsOneWidget);
    });

    testWidgets('continue offline dismisses card and chip shows', (
      tester,
    ) async {
      appLocale.setLanguageSilently('العربية (مصر)');
      final changes = StreamController<List<ConnectivityResult>>();
      final service = offlineService(changes, () => false);
      addTearDown(() async {
        await service.dispose();
        await changes.close();
      });
      service.start();
      await tester.pumpWidget(
        MaterialApp(
          home: ConnectivityOverlay(
            service: service,
            child: Scaffold(
              appBar: AppBar(actions: [OfflineChip(service: service)]),
              body: const Text('home-content'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.text('المتابعة أوفلاين'));
      await tester.pump();
      expect(find.text('مفيش اتصال بالإنترنت'), findsNothing);
      expect(service.offlineMode, isTrue);
      expect(find.text('أوفلاين'), findsOneWidget);
    });
  });
}
