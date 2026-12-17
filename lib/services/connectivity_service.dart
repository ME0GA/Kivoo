import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;

/// Hub-header connectivity chip lifecycle, owned by
/// [ConnectivityService] so the 20-second online hold is a property of
/// this one state machine, never a local timer in a header widget.
/// Headers only render [ConnectivityService.chipState].
enum ConnectivityChipState {
  /// No chip. Online with no prior offline chip episode, or the online
  /// hold has faded out. Stays hidden until the next offline episode
  /// puts the chip on screen.
  hidden,

  /// Gold "أوفلاين" chip: explicit offline mode (the user continued
  /// offline past the blocking overlay), or a drop during the online
  /// hold/fade/sync of an episode whose chip was already on screen.
  offline,

  /// Gold "بيتم المزامنة" chip while a pending-profile flush runs. Takes
  /// precedence over the online hold: the hold is deferred (not
  /// consumed) until syncing ends, then the full hold runs.
  syncing,

  /// Green "أونلاين" chip held after an offline -> online transition
  /// while the chip was on screen.
  onlineHold,

  /// Green "أونلاين" chip fading out after the hold. A drop here
  /// cancels the fade and returns to [offline].
  fading,
}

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
    this.chipOnlineHoldDuration = const Duration(seconds: 20),
    this.chipFadeDuration = const Duration(milliseconds: 250),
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

  /// How long the green "أونلاين" chip holds after reconnecting before
  /// it fades out.
  final Duration chipOnlineHoldDuration;

  /// How long the chip fade-out takes once the hold expires. The header
  /// widget animates opacity over this same duration; the state machine
  /// moves to hidden when it elapses.
  final Duration chipFadeDuration;

  final StreamController<bool> _controller = StreamController<bool>.broadcast();
  final StreamController<bool> _offlineModeController =
      StreamController<bool>.broadcast();
  final StreamController<ConnectivityChipState> _chipController =
      StreamController<ConnectivityChipState>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _offlineTimer;

  /// The ONE chip timer: it arms the online hold, then re-arms for the
  /// fade. It is cancelled on every drop and whenever syncing defers
  /// the hold, so timers never stack and the chip can never hide while
  /// the user is actually offline.
  Timer? _chipTimer;
  bool _online = true;
  bool _offlineMode = false;
  bool _started = false;
  ConnectivityChipState _chipState = ConnectivityChipState.hidden;

  /// True from the moment the chip first appears for an offline
  /// episode (continue-offline, or a visible syncing chip) until the
  /// online hold has faded out. Flaps through the blocking overlay
  /// keep the episode alive, so a reconnect after a drop during the
  /// hold shows the green chip again even if the user never tapped
  /// continue-offline for the second drop. A reconnect while the
  /// overlay is up and no episode is active (the chip never appeared)
  /// shows no chip: the overlay auto-dismissing is the signal.
  bool _chipEpisodeActive = false;

  /// A reconnect happened during an active episode but a sync flush is
  /// running, so the green hold is owed once syncing ends.
  bool _holdOwedAfterSync = false;
  bool _syncing = false;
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

  /// Current hub-header chip state. Starts [ConnectivityChipState.hidden]
  /// and stays hidden on an online launch.
  ConnectivityChipState get chipState => _chipState;

  /// Emits only on change.
  Stream<ConnectivityChipState> get chipStateChanges => _chipController.stream;

  /// Whether a pending-profile flush is running (fed by
  /// PendingProfileSync via [setSyncing]).
  bool get isSyncing => _syncing;

  void continueOffline() {
    if (_online || _offlineMode) return;
    _offlineMode = true;
    // The chip appears for this offline episode. Offline takes
    // precedence over a syncing label while actually offline.
    _chipEpisodeActive = true;
    _cancelChipTimer();
    _holdOwedAfterSync = false;
    _setChipState(ConnectivityChipState.offline);
    if (!_offlineModeController.isClosed) _offlineModeController.add(true);
  }

  /// Feed the pending-profile flush state into the chip machine.
  /// Syncing takes precedence over the green hold and defers it: the
  /// full hold runs after syncing ends. With no prior offline episode
  /// (e.g. a flush on an online launch) the chip shows syncing, then
  /// hides with no green hold. While offline the offline/hidden state
  /// keeps precedence and only the flag is remembered.
  void setSyncing(bool value) {
    if (value == _syncing) return;
    _syncing = value;
    if (value) {
      if (!_online) return;
      switch (_chipState) {
        case ConnectivityChipState.onlineHold:
        case ConnectivityChipState.fading:
        case ConnectivityChipState.offline:
          _cancelChipTimer();
          _chipEpisodeActive = true;
          _holdOwedAfterSync = true;
          _setChipState(ConnectivityChipState.syncing);
        case ConnectivityChipState.hidden:
          _setChipState(ConnectivityChipState.syncing);
        case ConnectivityChipState.syncing:
          break;
      }
      return;
    }
    if (!_online || _chipState != ConnectivityChipState.syncing) return;
    if (_holdOwedAfterSync) {
      _beginOnlineHold();
    } else {
      _chipEpisodeActive = false;
      _setChipState(ConnectivityChipState.hidden);
    }
  }

  void _setChipState(ConnectivityChipState state) {
    if (state == _chipState) return;
    _chipState = state;
    if (!_chipController.isClosed) _chipController.add(state);
  }

  void _cancelChipTimer() {
    _chipTimer?.cancel();
    _chipTimer = null;
  }

  void _armChipTimer(
    Duration duration,
    ConnectivityChipState expected,
    void Function() onFire,
  ) {
    _cancelChipTimer();
    _chipTimer = Timer(duration, () {
      _chipTimer = null;
      // A cancelled timer never fires; this guards a stale callback
      // after any transition that forgot to cancel.
      if (_chipState != expected) return;
      onFire();
    });
  }

  void _beginOnlineHold() {
    _holdOwedAfterSync = false;
    _setChipState(ConnectivityChipState.onlineHold);
    _armChipTimer(chipOnlineHoldDuration, ConnectivityChipState.onlineHold, () {
      _setChipState(ConnectivityChipState.fading);
      _armChipTimer(chipFadeDuration, ConnectivityChipState.fading, () {
        _chipEpisodeActive = false;
        _holdOwedAfterSync = false;
        _setChipState(ConnectivityChipState.hidden);
      });
    });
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
    if (value) {
      if (_offlineMode) {
        _offlineMode = false;
        if (!_offlineModeController.isClosed) {
          _offlineModeController.add(false);
        }
      }
      // Offline -> online. The green hold only runs when the chip was
      // on screen for this episode; a reconnect behind the blocking
      // overlay (chip never appeared) stays hidden. A running sync
      // flush takes precedence and defers the hold.
      if (_syncing) {
        _holdOwedAfterSync = _chipEpisodeActive;
        _setChipState(ConnectivityChipState.syncing);
      } else if (_chipEpisodeActive) {
        _beginOnlineHold();
      } else {
        _cancelChipTimer();
        _setChipState(ConnectivityChipState.hidden);
      }
    } else {
      // Online -> offline. Cancel any pending hide so the chip can
      // never disappear while actually offline. An active episode
      // returns to the offline chip (the blocking overlay covers it
      // until the user continues offline again); with no episode the
      // chip stays hidden behind the overlay.
      _cancelChipTimer();
      _holdOwedAfterSync = false;
      if (_chipEpisodeActive || _chipState == ConnectivityChipState.syncing) {
        _chipEpisodeActive = true;
        _setChipState(ConnectivityChipState.offline);
      } else {
        _setChipState(ConnectivityChipState.hidden);
      }
    }
    if (!_controller.isClosed) _controller.add(value);
  }

  Future<void> dispose() async {
    _offlineTimer?.cancel();
    _cancelChipTimer();
    await _subscription?.cancel();
    await _controller.close();
    await _offlineModeController.close();
    await _chipController.close();
  }
}
