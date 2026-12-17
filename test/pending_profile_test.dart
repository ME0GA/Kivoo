import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_wallet.dart';
import 'package:kivoo/services/connectivity_service.dart';
import 'package:kivoo/services/pending_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

ConnectivityService fakeConnectivity(bool online) {
  return ConnectivityService(
    platformChanges: () =>
        const Stream<List<ConnectivityResult>>.empty(),
    platformCheck: () async => [
      online ? ConnectivityResult.wifi : ConnectivityResult.none,
    ],
    reachabilityProbe: () async => online,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PendingProfileStore', () {
    test('first-run offline profile persists pendingSync + createdAt + '
        'stable idempotency key', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PendingProfileStore();
      final saved = await store.savePending(uid: 'u1', username: 'mega_1');
      expect(saved.pendingSync, isTrue);
      expect(saved.createdAtMs, greaterThan(0));
      expect(saved.idempotencyKey, isNotEmpty);

      final loaded = await store.load();
      expect(loaded?.username, 'mega_1');
      expect(loaded?.pendingSync, isTrue);

      // Retry of the same create keeps the same key.
      final again = await store.savePending(uid: 'u1', username: 'mega_1');
      expect(again.idempotencyKey, saved.idempotencyKey);
      expect(again.createdAtMs, saved.createdAtMs);
    });

    test('coin writes are never queued', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PendingProfileStore();
      await store.enqueueWrite('coin_grant', {'amount': 100});
      await store.enqueueWrite('progress', {'xp': 5});
      final queue = await store.loadQueue();
      expect(queue.length, 1);
      expect(queue.single['kind'], 'progress');
    });
  });

  group('PendingProfileSync', () {
    test('flush writes profile first, then queued writes in order, '
        'clears pendingSync', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PendingProfileStore();
      await store.savePending(uid: 'u1', username: 'mega_1');
      await store.enqueueWrite('progress', {'xp': 5});
      await store.enqueueWrite('settings', {'sound': true});

      final order = <String>[];
      String? sentKey;
      final sync = PendingProfileSync(
        store: store,
        connectivity: fakeConnectivity(true),
        writer: (profile, finalName) async {
          order.add('profile:$finalName');
          sentKey = profile.idempotencyKey;
        },
        isTaken: (_) async => false,
        queuedWriteHandler: (kind, payload) async => order.add(kind),
      );
      expect(await sync.flush(), isTrue);
      expect(order, ['profile:mega_1', 'progress', 'settings']);
      expect(sentKey, isNotEmpty);
      expect(await store.load(), isNull);
      expect(await store.loadQueue(), isEmpty);
    });

    test('name taken on sync appends numeric suffix and renames once',
        () async {
      SharedPreferences.setMockInitialValues({});
      final store = PendingProfileStore();
      await store.savePending(uid: 'u1', username: 'mega');
      final written = <String>[];
      final sync = PendingProfileSync(
        store: store,
        connectivity: fakeConnectivity(true),
        writer: (profile, finalName) async {
          if (finalName == 'mega') {
            throw StateError('Username is already taken.');
          }
          written.add(finalName);
        },
        isTaken: (name) async => name == 'mega1',
      );
      final renamed = sync.renamedTo.first;
      expect(await sync.flush(), isTrue);
      expect(written, ['mega2']);
      expect(await renamed, 'mega2');
      expect(await store.load(), isNull);
    });

    test('flush feeds syncing into the connectivity chip machine', () async {
      SharedPreferences.setMockInitialValues({});
      final connectivity = fakeConnectivity(true);
      final sync = PendingProfileSync(
        store: PendingProfileStore(),
        connectivity: connectivity,
        writer: (profile, finalName) async {},
        isTaken: (_) async => false,
      );
      expect(connectivity.chipState, ConnectivityChipState.hidden);
      final flushing = sync.flush();
      expect(connectivity.chipState, ConnectivityChipState.syncing);
      expect(await flushing, isTrue);
      // Online launch, no offline episode: syncing then hidden,
      // no green online hold.
      expect(connectivity.chipState, ConnectivityChipState.hidden);
      await connectivity.dispose();
    });

    test('failure keeps pendingSync for retry with same key', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PendingProfileStore();
      final saved = await store.savePending(uid: 'u1', username: 'mega_1');
      var attempts = 0;
      final keys = <String>[];
      final sync = PendingProfileSync(
        store: store,
        connectivity: fakeConnectivity(true),
        writer: (profile, finalName) async {
          attempts++;
          keys.add(profile.idempotencyKey);
          if (attempts == 1) throw StateError('network down');
        },
        isTaken: (_) async => false,
        retryBaseDelay: const Duration(days: 1),
      );
      expect(await sync.flush(), isFalse);
      expect((await store.load())?.pendingSync, isTrue);
      expect(await sync.flush(), isTrue);
      expect(keys, [saved.idempotencyKey, saved.idempotencyKey]);
    });
  });

  group('Economy guard (pool wallet)', () {
    test('no coins awarded or spent while offline', () async {
      SharedPreferences.setMockInitialValues({'pool_wallet_coins': 500});
      final offline = fakeConnectivity(false)..start();
      await Future<void>.delayed(Duration.zero);
      expect(offline.isOnline, isFalse);
      final wallet = PoolWalletService(connectivity: offline);
      expect(await wallet.addCoins(1000), 500);
      expect(await wallet.spendCoins(100), isFalse);
      expect(await wallet.coins(), 500);
      expect(await wallet.grantStarterIfNeeded(), isFalse);
      // Paid grants still land.
      expect(await wallet.addCoins(100, allowOffline: true), 600);
      await offline.dispose();
    });
  });
}
