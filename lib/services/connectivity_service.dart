import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;

/// The single app-level source of truth for "is the internet actually
/// reachable" (as opposed to PoolOnlineService.isOnline, which only says
/// whether the pool socket is connected).
///
/// The platform connectivity result alone is not trusted: a captive
/// portal reports "connected" while nothing works. So whenever the
/// platform says a link exists, we confirm with a lightweight HTTPS HEAD
/// to the app's own Firebase Hosting endpoint before reporting online.
/// When the platform says there is no link at all, we report offline
/// immediately without a probe.
///
/// One subscription for the whole app. While offline we re-probe at most
/// every [offlineProbeInterval] (never faster than 5 seconds) so a
/// captive-portal login or a silent recovery is picked up even if the
/// platform never fires another change event.
class ConnectivityService {
  ConnectivityService({
    Stream<List<ConnectivityResult>> Function()? platformChanges,
    Future<List<ConnectivityResult>> Function()? platformCheck,
    Future<bool> Function()? reachabilityProbe,
    this.offlineProbeInterval = const Duration(seconds: 15),
  }) : _platformChanges =
           platformChanges ?? (() => Connectivity().onConnectivityChanged),
       _platformCheck =
           platformCheck ?? (() => Connectivity().checkConnectivity()),
       _reachabilityProbe = reachabilityProbe ?? _defaultProbe;

  /// App-wide singleton. Tests construct their own instance with fakes.
  static final ConnectivityService instance = ConnectivityService();

  /// The app's own Firebase Hosting origin (see config/kivoo_env.dart
  /// prodWebBase and config/firebase_options.dart authDomain).
  static const String probeUrl = 'https://kivoo-kivoo.web.app/';

  final Stream<List<ConnectivityResult>> Function() _platformChanges;
  final Future<List<ConnectivityResult>> Function() _platformCheck;
  final Future<bool> Function() _reachabilityProbe;
  final Duration offlineProbeInterval;

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  final StreamController<bool> _offlineModeController =
      StreamController<bool>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _offlineTimer;
  bool _online = true;
  bool _offlineMode = false;
  bool _started = false;
  int _probeGeneration = 0;
  DateTime? _lastProbeAt;

  /// Current best-known state. Starts optimistic (true) until the first
  /// check settles, so the banner never flashes on a healthy launch.
  bool get isOnline => _online;

  /// Emits only on change.
  Stream<bool> get online => _controller.stream;

  /// Explicit offline mode: the user tapped "المتابعة أوفلاين" on the
  /// blocking overlay for the current offline episode. While true the
  /// overlay stays dismissed, the offline chip shows, and
  /// server-dependent surfaces render their "محتاج نت" disabled state.
  /// Cleared automatically the moment connectivity returns, so the next
  /// drop shows the overlay again.
  bool get offlineMode => _offlineMode;
  Stream<bool> get offlineModeChanges => _offlineModeController.stream;

  void continueOffline() {
    if (_online || _offlineMode) return;
    _offlineMode = true;
    if (!_offlineModeController.isClosed) _offlineModeController.add(true);
  }

  static Future<bool> _defaultProbe() async {
    try {
      final response = await http
          .head(Uri.parse(probeUrl))
          .timeout(const Duration(seconds: 4));
      // Any real answer from our own endpoint proves reachability; a
      // captive portal either fails the TLS handshake for our hostname
      // or never answers. 5xx means the endpoint itself is broken, which
      // for the user is indistinguishable from being offline.
      return response.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  void start() {
    if (_started) return;
    _started = true;
    _subscription = _platformChanges().listen(
      _onPlatformChange,
      onError: (_) {},
    );
    unawaited(_initialCheck());
  }

  Future<void> _initialCheck() async {
    try {
      _onPlatformChange(await _platformCheck());
    } catch (_) {
      // Platform check unavailable (rare): fall back to the probe alone.
      await _probeAndPublish();
    }
  }

  void _onPlatformChange(List<ConnectivityResult> results) {
    final hasLink = results.any((r) => r != ConnectivityResult.none);
    if (!hasLink) {
      _probeGeneration++; // invalidate any in-flight probe
      _publish(false);
      _armOfflineTimer();
      return;
    }
    unawaited(_probeAndPublish());
  }

  /// Re-run the reachability check now (the banner's retry button).
  /// Throttled so mashing retry cannot probe faster than every 5 seconds;
  /// a throttled call still returns the current state.
  Future<bool> recheck() async {
    final last = _lastProbeAt;
    if (last != null &&
        DateTime.now().difference(last) < const Duration(seconds: 5)) {
      return _online;
    }
    // The platform may have regained a link without an event we saw;
    // ask it first, then probe.
    try {
      final results = await _platformCheck();
      final hasLink = results.any((r) => r != ConnectivityResult.none);
      if (!hasLink) {
        _publish(false);
        _armOfflineTimer();
        return _online;
      }
    } catch (_) {
      // Fall through to the probe.
    }
    await _probeAndPublish();
    return _online;
  }

  Future<void> _probeAndPublish() async {
    final generation = ++_probeGeneration;
    _lastProbeAt = DateTime.now();
    bool reachable;
    try {
      reachable = await _reachabilityProbe();
    } catch (_) {
      reachable = false;
    }
    if (generation != _probeGeneration) return; // superseded meanwhile
    _publish(reachable);
    if (reachable) {
      _offlineTimer?.cancel();
      _offlineTimer = null;
    } else {
      _armOfflineTimer();
    }
  }

  void _armOfflineTimer() {
    if (_offlineTimer?.isActive ?? false) return;
    final interval = offlineProbeInterval < const Duration(seconds: 5)
        ? const Duration(seconds: 5)
        : offlineProbeInterval;
    _offlineTimer = Timer.periodic(interval, (_) {
      if (_online) {
        _offlineTimer?.cancel();
        _offlineTimer = null;
        return;
      }
      unawaited(recheck());
    });
  }

  void _publish(bool value) {
    if (value == _online) return;
    _online = value;
    if (value && _offlineMode) {
      _offlineMode = false;
      if (!_offlineModeController.isClosed) {
        _offlineModeController.add(false);
      }
    }
    if (!_controller.isClosed) _controller.add(value);
  }

  Future<void> dispose() async {
    _offlineTimer?.cancel();
    await _subscription?.cancel();
    await _controller.close();
    await _offlineModeController.close();
  }
}
