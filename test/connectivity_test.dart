import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/config/localization.dart';
import 'package:kivoo/services/connectivity_service.dart';
import 'package:kivoo/widgets/offline_overlay.dart';

/// Drives a [ConnectivityService] through platform link + probe fakes.
/// Used with testWidgets so tester.pump advances the chip timers in
/// fake time (the real 20s hold / 250ms fade durations).
class _ChipHarness {
  _ChipHarness({required this.linkUp, required this.reachable}) {
    service = ConnectivityService(
      platformChanges: () => changes.stream,
      platformCheck: () async => [
        linkUp ? ConnectivityResult.wifi : ConnectivityResult.none,
      ],
      reachabilityProbe: () async => reachable,
    );
  }

  final changes = StreamController<List<ConnectivityResult>>();
  late final ConnectivityService service;
  bool linkUp;
  bool reachable;

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  Future<void> start(WidgetTester tester) async {
    service.start();
    await settle(tester);
  }

  Future<void> goOffline(WidgetTester tester) async {
    linkUp = false;
    reachable = false;
    changes.add([ConnectivityResult.none]);
    await settle(tester);
  }

  Future<void> goOnline(WidgetTester tester) async {
    linkUp = true;
    reachable = true;
    changes.add([ConnectivityResult.wifi]);
    await settle(tester);
  }

  Future<void> dispose() async {
    await service.dispose();
    await changes.close();
  }
}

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

  group('Connectivity chip lifecycle', () {
    testWidgets('online at launch: no chip ever', (tester) async {
      final h = _ChipHarness(linkUp: true, reachable: true);
      addTearDown(h.dispose);
      await h.start(tester);
      expect(h.service.chipOnlineHoldDuration, const Duration(seconds: 20));
      expect(h.service.chipFadeDuration, const Duration(milliseconds: 250));
      expect(h.service.chipState, ConnectivityChipState.hidden);
      await tester.pump(const Duration(minutes: 2));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('offline + continue-offline shows chip; reconnect holds '
        'green 20s, fades 250ms, stays gone', (tester) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      // Overlay episode: chip not on screen yet.
      expect(h.service.chipState, ConnectivityChipState.hidden);
      h.service.continueOffline();
      expect(h.service.chipState, ConnectivityChipState.offline);
      await tester.pump(const Duration(minutes: 2));
      expect(h.service.chipState, ConnectivityChipState.offline);

      await h.goOnline(tester);
      expect(h.service.chipState, ConnectivityChipState.onlineHold);
      // A repeated online platform event must not restart/stack timers.
      h.changes.add([ConnectivityResult.wifi]);
      await h.settle(tester);
      await tester.pump(const Duration(seconds: 19));
      expect(h.service.chipState, ConnectivityChipState.onlineHold);
      await tester.pump(const Duration(seconds: 1));
      expect(h.service.chipState, ConnectivityChipState.fading);
      await tester.pump(const Duration(milliseconds: 249));
      expect(h.service.chipState, ConnectivityChipState.fading);
      await tester.pump(const Duration(milliseconds: 1));
      expect(h.service.chipState, ConnectivityChipState.hidden);
      await tester.pump(const Duration(minutes: 2));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('reconnect while overlay up (chip never shown): '
        'no green chip', (tester) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      expect(h.service.chipState, ConnectivityChipState.hidden);
      await h.goOnline(tester);
      expect(h.service.chipState, ConnectivityChipState.hidden);
      await tester.pump(const Duration(seconds: 30));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('drop during hold cancels hide, back to offline, '
        'never disappears offline; repeated flaps re-hold', (tester) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      h.service.continueOffline();
      await h.goOnline(tester);
      expect(h.service.chipState, ConnectivityChipState.onlineHold);

      for (var flap = 0; flap < 3; flap++) {
        await tester.pump(const Duration(seconds: 10));
        await h.goOffline(tester);
        expect(h.service.chipState, ConnectivityChipState.offline);
        // Well past the original 20s deadline: still visible offline.
        await tester.pump(const Duration(seconds: 60));
        expect(h.service.chipState, ConnectivityChipState.offline);
        // Reconnect before any continue-offline tap for this drop:
        // the episode is still active, so the green hold runs again.
        await h.goOnline(tester);
        expect(h.service.chipState, ConnectivityChipState.onlineHold);
      }
      await tester.pump(const Duration(seconds: 20));
      expect(h.service.chipState, ConnectivityChipState.fading);
      await tester.pump(const Duration(milliseconds: 250));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('drop during fade cancels fade, back to offline', (
      tester,
    ) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      h.service.continueOffline();
      await h.goOnline(tester);
      await tester.pump(const Duration(seconds: 20));
      expect(h.service.chipState, ConnectivityChipState.fading);
      await h.goOffline(tester);
      expect(h.service.chipState, ConnectivityChipState.offline);
      await tester.pump(const Duration(seconds: 30));
      expect(h.service.chipState, ConnectivityChipState.offline);
    });

    testWidgets('syncing takes precedence and defers the full hold', (
      tester,
    ) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      h.service.continueOffline();
      await h.goOnline(tester);
      expect(h.service.chipState, ConnectivityChipState.onlineHold);
      // Pending-profile flush starts on reconnect.
      h.service.setSyncing(true);
      expect(h.service.chipState, ConnectivityChipState.syncing);
      await tester.pump(const Duration(minutes: 2));
      expect(h.service.chipState, ConnectivityChipState.syncing);
      h.service.setSyncing(false);
      expect(h.service.chipState, ConnectivityChipState.onlineHold);
      await tester.pump(const Duration(seconds: 20));
      expect(h.service.chipState, ConnectivityChipState.fading);
      await tester.pump(const Duration(milliseconds: 250));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('syncing with no offline episode: syncing then hidden, '
        'no green hold', (tester) async {
      final h = _ChipHarness(linkUp: true, reachable: true);
      addTearDown(h.dispose);
      await h.start(tester);
      h.service.setSyncing(true);
      expect(h.service.chipState, ConnectivityChipState.syncing);
      h.service.setSyncing(false);
      expect(h.service.chipState, ConnectivityChipState.hidden);
      await tester.pump(const Duration(seconds: 30));
      expect(h.service.chipState, ConnectivityChipState.hidden);
    });

    testWidgets('drop during syncing after reconnect: offline wins, '
        'hold owed is cleared', (tester) async {
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      h.service.continueOffline();
      await h.goOnline(tester);
      h.service.setSyncing(true);
      expect(h.service.chipState, ConnectivityChipState.syncing);
      await h.goOffline(tester);
      expect(h.service.chipState, ConnectivityChipState.offline);
      h.service.setSyncing(false);
      expect(h.service.chipState, ConnectivityChipState.offline);
      await tester.pump(const Duration(seconds: 60));
      expect(h.service.chipState, ConnectivityChipState.offline);
      await h.goOnline(tester);
      expect(h.service.chipState, ConnectivityChipState.onlineHold);
    });

    testWidgets('chip widget: gold offline, green أونلاين hold, '
        'fades out and is gone', (tester) async {
      appLocale.setLanguageSilently('العربية (مصر)');
      final h = _ChipHarness(linkUp: false, reachable: false);
      addTearDown(h.dispose);
      await h.start(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: [OfflineChip(service: h.service)]),
            body: const Text('hub'),
          ),
        ),
      );
      await tester.pump();
      expect(find.byKey(const ValueKey('connectivity-chip')), findsNothing);

      h.service.continueOffline();
      await tester.pump();
      await tester.pump();
      expect(find.text('أوفلاين'), findsOneWidget);
      var chip = tester.widget<Container>(
        find.byKey(const ValueKey('connectivity-chip')),
      );
      expect(
        (chip.decoration! as BoxDecoration).border!.top.color,
        const Color(0xFFD8AE5C),
      );

      await h.goOnline(tester);
      await tester.pump();
      expect(find.text('أونلاين'), findsOneWidget);
      chip = tester.widget<Container>(
        find.byKey(const ValueKey('connectivity-chip')),
      );
      expect(
        (chip.decoration! as BoxDecoration).border!.top.color,
        const Color(0xFF48C486),
      );

      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(h.service.chipState, ConnectivityChipState.fading);
      final opacity = tester.widget<AnimatedOpacity>(
        find.ancestor(
          of: find.byKey(const ValueKey('connectivity-chip')),
          matching: find.byType(AnimatedOpacity),
        ),
      );
      expect(opacity.opacity, 0);
      expect(opacity.duration, const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump();
      expect(find.text('أونلاين'), findsNothing);
      expect(find.byKey(const ValueKey('connectivity-chip')), findsNothing);
    });

    test('chip is rendered only in home and pool hub headers, '
        'never in game/match screens', () {
      final users = <String>{};
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final path = entity.path.replaceAll('\\', '/');
        if (path == 'lib/widgets/offline_overlay.dart') continue;
        if (entity.readAsStringSync().contains('OfflineChip(')) {
          users.add(path);
        }
      }
      expect(users, {'lib/main.dart', 'lib/pool/pool_hub_stage.dart'});
    });
  });
}
