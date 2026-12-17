import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/localization.dart';
import '../services/connectivity_service.dart';
import '../services/pending_profile.dart';
import 'app_banner.dart';

/// Blocking centered offline overlay (replaces the old top banner).
/// Installed in the MaterialApp builder so it covers whatever route is
/// showing. Auto-dismisses the instant connectivity returns. The user
/// can retry, continue in explicit offline mode, or exit.
class ConnectivityOverlay extends StatefulWidget {
  const ConnectivityOverlay({super.key, required this.child, this.service});

  final Widget child;
  final ConnectivityService? service;

  @override
  State<ConnectivityOverlay> createState() => _ConnectivityOverlayState();
}

class _ConnectivityOverlayState extends State<ConnectivityOverlay> {
  StreamSubscription<String>? _renamedSub;

  @override
  void initState() {
    super.initState();
    // Tell the user once what their name became after a sync rename.
    _renamedSub = PendingProfileSync.instance.renamedTo.listen((name) {
      if (!mounted) return;
      AppBanner.show(
        context,
        AppLocalizations.tr3(
          'اسمك بقى $name عشان الاسم الأصلي كان متاخد',
          'اسمك صار $name لأن الاسم الأصلي كان محجوز',
          'Your username became $name because the original was taken',
        ),
        type: AppBannerType.info,
      );
    });
  }

  @override
  void dispose() {
    _renamedSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final connectivity = widget.service ?? ConnectivityService.instance;
    return StreamBuilder<bool>(
      stream: connectivity.online,
      initialData: connectivity.isOnline,
      builder: (context, onlineSnap) {
        final online = onlineSnap.data ?? true;
        return StreamBuilder<bool>(
          stream: connectivity.offlineModeChanges,
          initialData: connectivity.offlineMode,
          builder: (context, modeSnap) {
            final offlineMode = modeSnap.data ?? false;
            final showOverlay = !online && !offlineMode;
            return Stack(
              children: [
                widget.child,
                if (showOverlay)
                  Positioned.fill(
                    child: _OfflineCard(
                      onRetry: connectivity.recheck,
                      onContinueOffline: connectivity.continueOffline,
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _OfflineCard extends StatefulWidget {
  const _OfflineCard({
    required this.onRetry,
    required this.onContinueOffline,
  });

  final Future<bool> Function() onRetry;
  final VoidCallback onContinueOffline;

  @override
  State<_OfflineCard> createState() => _OfflineCardState();
}

class _OfflineCardState extends State<_OfflineCard> {
  bool _retrying = false;
  bool _retryFailed = false;

  static const _gold = Color(0xFFD8AE5C);
  static const _green = Color(0xFF48C486);
  static const _red = Color(0xFFE84A50);

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() {
      _retrying = true;
      _retryFailed = false;
    });
    bool online = false;
    try {
      online = await widget.onRetry();
    } catch (_) {
      online = false;
    }
    if (!mounted) return;
    setState(() {
      _retrying = false;
      // Failure stays inline on the card; the overlay does not close.
      _retryFailed = !online;
    });
  }

  void _exit() {
    // Android/desktop: leave the app. Web cannot close its own tab, so
    // fall back to explicit offline mode rather than trapping the user
    // behind a card whose exit does nothing.
    if (kIsWeb) {
      widget.onContinueOffline();
    } else {
      SystemNavigator.pop();
    }
  }

  Widget _action({
    required String label,
    required Color colour,
    required VoidCallback? onPressed,
    bool busy = false,
  }) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: colour,
          backgroundColor: colour.withValues(alpha: 0.13),
          side: BorderSide(color: colour, width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: colour),
              )
            : Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return Material(
      color: const Color.fromRGBO(4, 3, 10, 0.75),
      child: Center(
        child: Container(
          width: width * 0.8,
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(26),
          decoration: BoxDecoration(
            color: const Color(0xFF151224),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: _gold.withValues(alpha: 0.45),
              width: 1.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.wifi_off_rounded, size: 52, color: _gold),
              const SizedBox(height: 16),
              Text(
                AppLocalizations.tr3(
                  'مفيش اتصال بالإنترنت',
                  'ما فيه اتصال بالإنترنت',
                  'No internet connection',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _retryFailed
                    ? AppLocalizations.tr3(
                        'لسه مفيش نت، اتأكد من الشبكة وحاول تاني',
                        'لسا ما فيه نت، تأكد من الشبكة وحاول مرة ثانية',
                        'Still offline, check the network and try again',
                      )
                    : AppLocalizations.tr3(
                        'اتأكد من الشبكة وحاول تاني',
                        'تأكد من الشبكة وحاول مرة ثانية',
                        'Check the network and try again',
                      ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Color(0xFF9C95B2), fontSize: 14),
              ),
              const SizedBox(height: 20),
              _action(
                label: AppLocalizations.tr3(
                  'إعادة المحاولة',
                  'إعادة المحاولة',
                  'Retry',
                ),
                colour: _gold,
                onPressed: _retrying ? null : _retry,
                busy: _retrying,
              ),
              const SizedBox(height: 8),
              _action(
                label: AppLocalizations.tr3(
                  'المتابعة أوفلاين',
                  'المتابعة دون اتصال',
                  'Continue offline',
                ),
                colour: _green,
                onPressed: widget.onContinueOffline,
              ),
              const SizedBox(height: 8),
              _action(
                label: AppLocalizations.tr3('خروج', 'خروج', 'Exit'),
                colour: _red,
                onPressed: _exit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Hub-header connectivity chip. Rendered ONLY by the home hub header
/// and the pool hub header — never inside a game or pool match screen.
/// It purely renders [ConnectivityService.chipState]; the whole
/// lifecycle (offline, syncing precedence, the 20-second green
/// "أونلاين" hold, the fade, flap cancellation) lives in the single
/// connectivity state machine, with no timer in this widget.
class OfflineChip extends StatelessWidget {
  const OfflineChip({super.key, this.service});

  final ConnectivityService? service;

  static const _gold = Color(0xFFD8AE5C);
  static const _green = Color(0xFF48C486);

  @override
  Widget build(BuildContext context) {
    final connectivity = service ?? ConnectivityService.instance;
    return StreamBuilder<ConnectivityChipState>(
      stream: connectivity.chipStateChanges,
      initialData: connectivity.chipState,
      builder: (context, snap) {
        final state = snap.data ?? ConnectivityChipState.hidden;
        if (state == ConnectivityChipState.hidden) {
          return const SizedBox.shrink();
        }
        final (label, colour) = switch (state) {
          ConnectivityChipState.offline => (
            AppLocalizations.tr3('أوفلاين', 'دون اتصال', 'Offline'),
            _gold,
          ),
          ConnectivityChipState.syncing => (
            AppLocalizations.tr3('بيتم المزامنة', 'جارٍ المزامنة', 'Syncing'),
            _gold,
          ),
          ConnectivityChipState.onlineHold || ConnectivityChipState.fading => (
            AppLocalizations.tr3('أونلاين', 'أونلاين', 'Online'),
            _green,
          ),
          ConnectivityChipState.hidden => ('', _gold),
        };
        return AnimatedOpacity(
          opacity: state == ConnectivityChipState.fading ? 0 : 1,
          duration: connectivity.chipFadeDuration,
          child: Container(
            key: const ValueKey<String>('connectivity-chip'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: colour),
              color: colour.withValues(alpha: 0.13),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: colour,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Gate for server-dependent surfaces. Returns true (and shows the
/// "محتاج نت" disabled message) when the app is offline, so callers do
/// `if (needsNet(context)) return;` instead of spinning or throwing.
bool needsNet(BuildContext context) {
  if (ConnectivityService.instance.isOnline) return false;
  AppBanner.show(
    context,
    AppLocalizations.tr3('محتاج نت', 'يحتاج اتصال', 'Needs internet'),
    type: AppBannerType.warning,
  );
  return true;
}

/// Economy guard message: no coins are awarded, spent or queued
/// offline. Returns true when offline (caller must abort the coin
/// movement before marking anything claimed).
bool coinsNeedNet(BuildContext context) {
  if (ConnectivityService.instance.isOnline) return false;
  AppBanner.show(
    context,
    AppLocalizations.tr3(
      'الكوينز محتاجة نت',
      'العملات تحتاج اتصال',
      'Coins need internet',
    ),
    type: AppBannerType.warning,
  );
  return true;
}
