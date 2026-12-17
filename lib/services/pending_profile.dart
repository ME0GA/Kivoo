import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'connectivity_service.dart';
import 'firebase_database_service.dart';

/// A guest profile created while offline. Persisted locally with
/// [pendingSync] true until it has been flushed to the backend, so the
/// first-run username flow never blocks on a network call.
class PendingProfile {
  const PendingProfile({
    required this.uid,
    required this.username,
    required this.idempotencyKey,
    required this.createdAtMs,
    this.pendingSync = true,
  });

  final String uid;
  final String username;

  /// Client-generated, stable across retries of the same pending
  /// profile, stored on the backend profile/reservation documents so a
  /// retried sync cannot create a duplicate account/reservation.
  final String idempotencyKey;
  final int createdAtMs;
  final bool pendingSync;

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'username': username,
    'idempotencyKey': idempotencyKey,
    'createdAt': createdAtMs,
    'pendingSync': pendingSync,
  };

  static PendingProfile? fromJson(Map<String, dynamic> json) {
    final uid = (json['uid'] ?? '').toString();
    final username = (json['username'] ?? '').toString();
    if (uid.isEmpty || username.isEmpty) return null;
    return PendingProfile(
      uid: uid,
      username: username,
      idempotencyKey: (json['idempotencyKey'] ?? '').toString(),
      createdAtMs: (json['createdAt'] as num?)?.toInt() ?? 0,
      pendingSync: json['pendingSync'] == true,
    );
  }

  PendingProfile copyWith({String? username, bool? pendingSync}) {
    return PendingProfile(
      uid: uid,
      username: username ?? this.username,
      idempotencyKey: idempotencyKey,
      createdAtMs: createdAtMs,
      pendingSync: pendingSync ?? this.pendingSync,
    );
  }
}

/// Local persistence for the pending profile plus the ordered queue of
/// other local writes waiting for connectivity. The profile is always
/// flushed first, then queued writes in the order they were added.
class PendingProfileStore {
  PendingProfileStore({Future<SharedPreferences> Function()? prefs})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  static final PendingProfileStore instance = PendingProfileStore();

  static const String profileKey = 'kivoo_pending_profile_v1';
  static const String queueKey = 'kivoo_pending_writes_v1';

  final Future<SharedPreferences> Function() _prefs;

  static String newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    String hex(int start, int end) => bytes
        .sublist(start, end)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
  }

  Future<PendingProfile> savePending({
    required String uid,
    required String username,
  }) async {
    final existing = await load();
    // Re-entering the flow for the same account keeps the original
    // idempotency key and creation time: it is the same profile create,
    // retried, not a new one.
    final profile = PendingProfile(
      uid: uid,
      username: username,
      idempotencyKey:
          (existing != null &&
              existing.uid == uid &&
              existing.idempotencyKey.isNotEmpty)
          ? existing.idempotencyKey
          : newIdempotencyKey(),
      createdAtMs: (existing != null && existing.uid == uid)
          ? existing.createdAtMs
          : DateTime.now().millisecondsSinceEpoch,
      pendingSync: true,
    );
    final prefs = await _prefs();
    await prefs.setString(profileKey, jsonEncode(profile.toJson()));
    return profile;
  }

  Future<PendingProfile?> load() async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(profileKey);
      if (raw == null || raw.isEmpty) return null;
      return PendingProfile.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(profileKey);
  }

  /// Queue a named local write to replay after the profile flush.
  /// Payloads must be JSON-encodable. Coin grants must NEVER be queued
  /// here (economy guard): a queued grant could be farmed by replaying
  /// offline play.
  Future<void> enqueueWrite(String kind, Map<String, dynamic> payload) async {
    if (kind.toLowerCase().contains('coin')) return;
    final prefs = await _prefs();
    final queue = await loadQueue();
    queue.add({'kind': kind, 'payload': payload});
    await prefs.setString(queueKey, jsonEncode(queue));
  }

  Future<List<Map<String, dynamic>>> loadQueue() async {
    try {
      final prefs = await _prefs();
      final raw = prefs.getString(queueKey);
      if (raw == null || raw.isEmpty) return [];
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveQueue(List<Map<String, dynamic>> queue) async {
    final prefs = await _prefs();
    if (queue.isEmpty) {
      await prefs.remove(queueKey);
    } else {
      await prefs.setString(queueKey, jsonEncode(queue));
    }
  }
}

typedef PendingProfileWriter =
    Future<void> Function(PendingProfile profile, String finalUsername);
typedef UsernameTakenCheck = Future<bool> Function(String username);
typedef QueuedWriteHandler =
    Future<void> Function(String kind, Map<String, dynamic> payload);

/// Flushes the pending profile (then queued writes, in order) when
/// connectivity returns. Idempotent and retry-safe: the same
/// idempotency key is sent on every attempt, failures keep
/// pendingSync true and retry with backoff, never in a tight loop.
class PendingProfileSync {
  PendingProfileSync({
    PendingProfileStore? store,
    ConnectivityService? connectivity,
    PendingProfileWriter? writer,
    UsernameTakenCheck? isTaken,
    QueuedWriteHandler? queuedWriteHandler,
    this.retryBaseDelay = const Duration(seconds: 15),
  }) : _store = store ?? PendingProfileStore.instance,
       _connectivity = connectivity ?? ConnectivityService.instance,
       _writer = writer ?? _defaultWriter,
       _isTaken = isTaken ?? FirebaseDatabaseService.isUsernameTaken,
       _queuedWriteHandler = queuedWriteHandler;

  static final PendingProfileSync instance = PendingProfileSync();

  final PendingProfileStore _store;
  final ConnectivityService _connectivity;
  final PendingProfileWriter _writer;
  final UsernameTakenCheck _isTaken;
  final QueuedWriteHandler? _queuedWriteHandler;
  final Duration retryBaseDelay;

  /// True while a flush is running; drives the "بيتم المزامنة" chip.
  final ValueNotifier<bool> syncing = ValueNotifier<bool>(false);

  /// Final username after a name-taken suffix rename, emitted once so
  /// the UI can tell the user what their name became.
  final StreamController<String> _renamedController =
      StreamController<String>.broadcast();
  Stream<String> get renamedTo => _renamedController.stream;

  StreamSubscription<bool>? _subscription;
  Timer? _retryTimer;
  bool _flushing = false;
  int _failures = 0;

  static Future<void> _defaultWriter(
    PendingProfile profile,
    String finalUsername,
  ) {
    return FirebaseDatabaseService.saveUserProfile(
      finalUsername,
      uid: profile.uid,
      reserveUsername: true,
      idempotencyKey: profile.idempotencyKey,
    );
  }

  void start() {
    _subscription ??= _connectivity.online.listen((online) {
      if (online) unawaited(flush());
    });
    if (_connectivity.isOnline) unawaited(flush());
  }

  void _setSyncing(bool value) {
    syncing.value = value;
    // Feed the single connectivity source of truth so the hub chip
    // shows "بيتم المزامنة" with precedence over the green online
    // hold, which is deferred until the flush ends.
    _connectivity.setSyncing(value);
  }

  /// Returns true when nothing is left pending.
  Future<bool> flush() async {
    if (_flushing) return false;
    _flushing = true;
    _setSyncing(true);
    try {
      final profile = await _store.load();
      if (profile != null && profile.pendingSync) {
        final finalName = await _writeWithSuffixFallback(profile);
        // Success: clear pendingSync by removing the pending record.
        await _store.clear();
        if (finalName != profile.username &&
            !_renamedController.isClosed) {
          _renamedController.add(finalName);
        }
      }
      // Then queued local writes, in order, before anything else
      // refreshes (callers start this before their own refresh paths).
      final handler = _queuedWriteHandler;
      if (handler != null) {
        final queue = await _store.loadQueue();
        while (queue.isNotEmpty) {
          final next = queue.first;
          await handler(
            (next['kind'] ?? '').toString(),
            Map<String, dynamic>.from(next['payload'] as Map? ?? {}),
          );
          queue.removeAt(0);
          await _store.saveQueue(queue);
        }
      }
      _failures = 0;
      return true;
    } catch (_) {
      _scheduleRetry();
      return false;
    } finally {
      _flushing = false;
      _setSyncing(false);
    }
  }

  /// Writes the profile, suffixing the name if it was taken while
  /// offline. The plain name is attempted first: the backend
  /// transaction allows re-reserving our own name, which is what makes
  /// a retry after a partial sync idempotent instead of suffixing our
  /// own name. Only a taken-by-someone-else failure moves to suffixes.
  Future<String> _writeWithSuffixFallback(PendingProfile profile) async {
    try {
      await _writer(profile, profile.username);
      return profile.username;
    } catch (e) {
      if (!e.toString().contains('already taken')) rethrow;
    }
    for (var suffix = 1; suffix <= 99; suffix++) {
      var candidate = '${profile.username}$suffix';
      if (candidate.length > 20) {
        candidate =
            '${profile.username.substring(0, 20 - '$suffix'.length)}$suffix';
      }
      if (await _isTaken(candidate)) continue;
      try {
        await _writer(profile, candidate);
        return candidate;
      } catch (e) {
        if (!e.toString().contains('already taken')) rethrow;
      }
    }
    throw StateError('Username is already taken.');
  }

  void _scheduleRetry() {
    _retryTimer?.cancel();
    _failures++;
    // Exponential backoff, capped: 15s, 30s, 60s, 120s, 240s max.
    final shift = _failures - 1 > 4 ? 4 : _failures - 1;
    final delay = retryBaseDelay * (1 << shift);
    _retryTimer = Timer(delay, () {
      if (_connectivity.isOnline) unawaited(flush());
    });
  }

  Future<void> dispose() async {
    _retryTimer?.cancel();
    if (syncing.value) _setSyncing(false);
    await _subscription?.cancel();
    await _renamedController.close();
  }
}
