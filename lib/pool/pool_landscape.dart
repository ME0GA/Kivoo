import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'package:flutter/services.dart';
import 'pool_fit_canvas.dart';

/// The pool world is landscape, by force, for as long as it runs.
///
/// Kivoo itself stays portrait, but every pool screen (loading, hub,
/// match) lays out horizontally, like the reference app, and Mega's
/// rule (2026-12-07) is that the phone stays sideways the whole time
/// billiards is open: "انا اصلا عايز الشاشه تبقي بالعرض اجباري طول ما
/// البلياردو شغاله". So entering the pool locks the phone to landscape
/// and leaving gives the orientation back to the rest of the app.
///
/// A browser cannot turn the phone, so on the web a portrait window
/// gets a full-screen gate instead, and nothing else: the pool has no
/// portrait layout to fall back to, which is why the old "continue in
/// portrait" escape only ever showed a broken screen.
///
/// The landscape layout itself is fitted to the viewport by
/// [PoolFitCanvas], so a phone that is 30 px shorter than the design
/// canvas gets the design scaled, not squeezed.
class PoolLandscape extends StatefulWidget {
  const PoolLandscape({
    super.key,
    required this.child,
    required this.isDark,
    this.language = 'العربية',
    this.fitToDesignCanvas = true,
  });

  final Widget child;
  final bool isDark;
  final String language;

  /// Whether the child is drawn on the old 844x390 canvas and scaled to
  /// the viewport. Screens that read [PoolMetrics] and lay themselves
  /// out for the real height pass false: scaling a responsive layout
  /// would undo it.
  final bool fitToDesignCanvas;

  @override
  State<PoolLandscape> createState() => _PoolLandscapeState();
}

class _PoolLandscapeState extends State<PoolLandscape> {
  @override
  void initState() {
    super.initState();
    _lockLandscape();
  }

  /// The pool world is a landscape place. Entering it turns the phone,
  /// the loading page included, so the world never opens sideways in a
  /// portrait hand.
  Future<void> _lockLandscape() async {
    try {
      await SystemChrome.setPreferredOrientations(
        const <DeviceOrientation>[
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ],
      );
    } catch (_) {}
  }

  /// Leaving the pool gives orientation control back to the system, and
  /// the pool hub owns that moment: it restores the orientation when it
  /// is popped ([PoolHubScreen.dispose]). Restoring here instead would
  /// unlock the phone every time the splash is replaced by the hub, and
  /// the hub would then have to lock it again on the same frame.
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final portrait = size.height > size.width;
    // On the app the lock above has already turned the phone, so this
    // is only the frame or two while that lands. On the web the page
    // cannot turn the phone, so the gate stays until the phone is held
    // sideways. Either way it is a gate, not a hint.
    if (portrait) {
      return _RotatePrompt(
        isDark: widget.isDark,
        language: widget.language,
      );
    }
    if (!widget.fitToDesignCanvas) return widget.child;
    return PoolFitCanvas(child: widget.child);
  }
}

class _RotatePrompt extends StatelessWidget {
  const _RotatePrompt({
    required this.isDark,
    required this.language,
  });

  final bool isDark;
  final String language;

  String _tr(String eg, String sa, String en) => language == 'English'
      ? en
      : language == 'العربية (السعودية)'
          ? sa
          : eg;

  @override
  Widget build(BuildContext context) {
    final ink = KivooTheme.ink(isDark);
    final muted = KivooTheme.mutedFor(isDark);
    return Scaffold(
      backgroundColor: KivooTheme.neonBg,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              const Color(0xFF2A0E52),
              const Color(0xFF140826),
              KivooTheme.neonBg,
            ],
            stops: const [0.0, 0.55, 1.0],
          ),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 108,
                  height: 108,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: KivooTheme.violet.withValues(alpha: 0.18),
                    boxShadow: [
                      BoxShadow(
                        color: KivooTheme.violet.withValues(alpha: 0.45),
                        blurRadius: 34,
                        spreadRadius: 4,
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: Transform.rotate(
                    angle: -0.35,
                    child: Icon(
                      Icons.smartphone_rounded,
                      size: 54,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  _tr('لفّ الموبايل', 'أدر الجوال', 'Rotate your phone'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: ink,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  _tr(
                    'بلياردو كيفو بيتلعب بالوضع الأفقي — لفّ الموبايل وكمّل.',
                    'بلياردو كيفو يُلعب بالوضع الأفقي — أدر الجوال للمتابعة.',
                    'Kivoo Pool plays in landscape. Turn your phone to continue.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: muted,
                    fontSize: 15,
                    height: 1.4,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 26),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: KivooTheme.violet.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.screen_rotation_rounded,
                        size: 20,
                        color: KivooTheme.accent(isDark),
                      ),
                      const SizedBox(width: 10),
                      // Flexible: this line is the longest thing on the
                      // gate, and a portrait phone is 360 wide, so it
                      // has to wrap rather than overflow the row.
                      Flexible(
                        child: Text(
                          _tr(
                            'الطاولة محتاجة شاشة عريضة',
                            'الطاولة تحتاج شاشة عريضة',
                            'The table needs a wide screen',
                          ),
                          style: TextStyle(
                            color: ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

