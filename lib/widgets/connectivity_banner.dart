import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../config/localization.dart';
import '../services/connectivity_service.dart';

/// Wraps the whole app (installed in the MaterialApp builder) and shows a
/// slim offline bar at the top, inside the safe area, whenever
/// [ConnectivityService] reports no reachable internet.
///
/// The bar pushes the app content down (Column + Expanded) instead of
/// overlaying it, so it never covers an app bar and never blocks taps
/// anywhere else. It hides by itself the moment the connection returns.
/// Retry only — deliberately no exit/close button.
class ConnectivityBanner extends StatelessWidget {
  const ConnectivityBanner({super.key, required this.child, this.service});

  final Widget child;

  /// Injectable for tests; defaults to the app singleton.
  final ConnectivityService? service;

  @override
  Widget build(BuildContext context) {
    final connectivity = service ?? ConnectivityService.instance;
    return StreamBuilder<bool>(
      stream: connectivity.online,
      initialData: connectivity.isOnline,
      builder: (context, snapshot) {
        final online = snapshot.data ?? true;
        if (online) return child;
        return Column(
          children: [
            _OfflineBar(onRetry: connectivity.recheck),
            Expanded(
              // The bar already consumed the top safe-area inset; stop
              // the app below from applying it a second time.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _OfflineBar extends StatefulWidget {
  const _OfflineBar({required this.onRetry});

  final Future<bool> Function() onRetry;

  @override
  State<_OfflineBar> createState() => _OfflineBarState();
}

class _OfflineBarState extends State<_OfflineBar> {
  bool _retrying = false;

  Future<void> _retry() async {
    if (_retrying) return;
    setState(() => _retrying = true);
    try {
      await widget.onRetry();
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: KivooTheme.neonBgAlt,
      child: SafeArea(
        bottom: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 6),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: KivooTheme.gold, width: 1),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.wifi_off_rounded,
                size: 18,
                color: KivooTheme.gold,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  AppLocalizations.tr3(
                    'مفيش اتصال بالإنترنت',
                    'ما فيه اتصال بالإنترنت',
                    'No internet connection',
                  ),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: _retrying ? null : _retry,
                style: TextButton.styleFrom(
                  foregroundColor: KivooTheme.gold,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: _retrying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: KivooTheme.gold,
                        ),
                      )
                    : Text(
                        AppLocalizations.tr3(
                          'إعادة المحاولة',
                          'إعادة المحاولة',
                          'Retry',
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
