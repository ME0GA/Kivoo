import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import 'package:flutter/services.dart';
import 'pool_settings.dart';

/// The pool world is landscape.
///
/// Kivoo itself stays portrait, but every pool screen (loading, hub,
/// match) lays out horizontally, like the reference app. On web we
/// cannot force the device to rotate, so a portrait window shows a
/// full-screen "rotate your phone" prompt instead of a squashed
/// portrait layout; the landscape layout is what appears the moment
/// the device turns. (The Android build can lock the activity to
/// landscape for real.)
class PoolLandscape extends StatefulWidget {
  const PoolLandscape({
    super.key,
    required this.child,
    required this.isDark,
    this.language = 'العربية',
  });

  final Widget child;
  final bool isDark;
  final String language;

  @override
  State<PoolLandscape> createState() => _PoolLandscapeState();
}

class _PoolLandscapeState extends State<PoolLandscape> {
  bool _dismissed = false;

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

  /// Leaving gives the phone back to the app's own setting, the same one
  /// the match screen restores: portrait lock when auto-rotate is off,
  /// free rotation when it is on. Not "all orientations", so an
  /// auto-rotate-off user is never left holding a sideways app.
  Future<void> _restoreAppOrientation() async {
    try {
      final autoRotate = await PoolSettingsService().autoRotate();
      await PoolSettingsService.applyOrientation(autoRotate: autoRotate);
    } catch (_) {}
  }

  @override
  void dispose() {
    _restoreAppOrientation();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final portrait = size.height > size.width;
    if (!portrait || _dismissed) return widget.child;
    return _RotatePrompt(
      isDark: widget.isDark,
      language: widget.language,
      onContinue: () => setState(() => _dismissed = true),
    );
  }
}

class _RotatePrompt extends StatelessWidget {
  const _RotatePrompt({
    required this.isDark,
    required this.language,
    required this.onContinue,
  });

  final bool isDark;
  final String language;
  final VoidCallback onContinue;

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
                      Text(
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
                    ],
                  ),
                ),
                const SizedBox(height: 30),
                TextButton(
                  onPressed: onContinue,
                  child: Text(
                    _tr(
                      'كمّل بالوضع الرأسي',
                      'المتابعة بالوضع الرأسي',
                      'Continue in portrait',
                    ),
                    style: TextStyle(
                      color: muted,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

