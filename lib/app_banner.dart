import 'dart:async';

import 'package:flutter/material.dart';

/// Kind of in-page banner shown at the top of the screen.
enum AppBannerType { success, error, warning, info }

/// One shared top banner used across the app instead of bottom SnackBars.
/// It slides in under the status bar, dismisses itself and can be closed.
class AppBanner {
  AppBanner._();

  static OverlayEntry? _current;
  static Timer? _timer;

  static void show(
    BuildContext context,
    String message, {
    AppBannerType type = AppBannerType.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    final text = message.trim();
    if (text.isEmpty) return;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    showOnOverlay(overlay, text, type: type, duration: duration);
  }

  /// For callers that sit above the Navigator (for example the app root) and
  /// hold the navigator's OverlayState instead of a context under it.
  static void showOnOverlay(
    OverlayState overlay,
    String message, {
    AppBannerType type = AppBannerType.info,
    Duration duration = const Duration(seconds: 4),
  }) {
    final text = message.trim();
    if (text.isEmpty) return;
    dismiss();
    late OverlayEntry entry;
    entry = OverlayEntry(
      builder: (bannerContext) => _AppBannerHost(
        message: text,
        type: type,
        onClosed: () {
          if (identical(_current, entry)) {
            dismiss();
          }
        },
      ),
    );
    _current = entry;
    overlay.insert(entry);
    _timer = Timer(duration, dismiss);
  }

  /// Picks a banner colour from the message text, for helpers that take a
  /// message and do not know whether it reports success or failure.
  static AppBannerType typeFor(String message) {
    final t = message.toLowerCase();
    if (RegExp(
      r'(فشل|خطأ|تعذر|مش قادر|غير موجود|ممنوع|fail|error|could not|cannot|wrong|taken|invalid|required|not found|does not exist|timed out|too short|unable|denied)',
    ).hasMatch(t)) {
      return AppBannerType.error;
    }
    if (RegExp(
      r'(تم |تمت|نجاح|saved|sent|copied|changed|deleted|added|removed|success|created|updated|approved)',
    ).hasMatch(t)) {
      return AppBannerType.success;
    }
    if (RegExp(r'(اكتب|اختر|انتبه|warning|careful)').hasMatch(t)) {
      return AppBannerType.warning;
    }
    return AppBannerType.info;
  }

  static void auto(BuildContext context, String message) {
    show(context, message, type: typeFor(message));
  }

  static void dismiss() {
    _timer?.cancel();
    _timer = null;
    final entry = _current;
    _current = null;
    entry?.remove();
  }
}

class _AppBannerHost extends StatefulWidget {
  const _AppBannerHost({
    required this.message,
    required this.type,
    required this.onClosed,
  });

  final String message;
  final AppBannerType type;
  final VoidCallback onClosed;

  @override
  State<_AppBannerHost> createState() => _AppBannerHostState();
}

class _AppBannerHostState extends State<_AppBannerHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  )..forward();
  bool _closing = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    try {
      await _controller.reverse();
    } catch (_) {
      // The banner may already be gone; closing twice is harmless.
    }
    widget.onClosed();
  }

  Color get _accent {
    switch (widget.type) {
      case AppBannerType.success:
        return const Color(0xFF16A34A);
      case AppBannerType.error:
        return const Color(0xFFDC2626);
      case AppBannerType.warning:
        return const Color(0xFFD97706);
      case AppBannerType.info:
        return const Color(0xFF5B21B6);
    }
  }

  IconData get _icon {
    switch (widget.type) {
      case AppBannerType.success:
        return Icons.check_circle_rounded;
      case AppBannerType.error:
        return Icons.error_rounded;
      case AppBannerType.warning:
        return Icons.warning_amber_rounded;
      case AppBannerType.info:
        return Icons.info_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top + 10;
    return Positioned(
      top: top,
      left: 12,
      right: 12,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, -1.2),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
        ),
        child: FadeTransition(
          opacity: _controller,
          child: Material(
            color: Colors.transparent,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: _accent,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x59000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(_icon, color: Colors.white, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.message,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: _close,
                    borderRadius: BorderRadius.circular(20),
                    child: const Padding(
                      padding: EdgeInsets.all(2),
                      child: Icon(Icons.close, color: Colors.white70, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

