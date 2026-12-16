import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../widgets/kivoo_logo.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const SplashScreen({super.key, required this.onComplete});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _introController;
  late final AnimationController _pulseController;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _fadeAnim;
  late final Animation<double> _shimmerAnim;
  Timer? _doneTimer;
  bool _completed = false;

  @override
  void initState() {
    super.initState();

    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );

    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _scaleAnim = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.55, curve: Curves.easeOutBack),
      ),
    );

    _fadeAnim = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.0, 0.40, curve: Curves.easeOut),
      ),
    );

    _shimmerAnim = Tween<double>(begin: -0.4, end: 1.4).animate(
      CurvedAnimation(
        parent: _introController,
        curve: const Interval(0.35, 0.90, curve: Curves.easeInOut),
      ),
    );

    _introController.forward();
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    } else {
      _doneTimer = Timer(const Duration(milliseconds: 2350), _finish);
    }
  }

  void _finish() {
    if (_completed || !mounted) return;
    _completed = true;
    widget.onComplete();
  }

  @override
  void dispose() {
    _doneTimer?.cancel();
    _introController.dispose();
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? KivooTheme.neonBg : KivooTheme.scaffoldLight;

    return Scaffold(
      backgroundColor: bg,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _finish,
        child: AnimatedBuilder(
          animation: Listenable.merge([_introController, _pulseController]),
          builder: (context, _) {
            final glow = 0.25 + (_pulseController.value * 0.22);
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _SplashBackdropPainter(
                    progress: _introController.value,
                    glow: glow,
                    isDark: isDark,
                  ),
                ),
                Center(
                  child: FadeTransition(
                    opacity: _fadeAnim,
                    child: ScaleTransition(
                      scale: _scaleAnim,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ShaderMask(
                            blendMode: BlendMode.srcATop,
                            shaderCallback: (bounds) {
                              final pos = _shimmerAnim.value;
                              return LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                stops: [
                                  (pos - 0.18).clamp(0.0, 1.0),
                                  pos.clamp(0.0, 1.0),
                                  (pos + 0.18).clamp(0.0, 1.0),
                                ],
                                colors: [
                                  Colors.transparent,
                                  KivooTheme.goldBright.withValues(alpha: 0.45),
                                  Colors.transparent,
                                ],
                              ).createShader(bounds);
                            },
                            child: const KivooLogo(width: 260, height: 112),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SplashBackdropPainter extends CustomPainter {
  const _SplashBackdropPainter({
    required this.progress,
    required this.glow,
    required this.isDark,
  });

  final double progress;
  final double glow;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.max(size.width, size.height) * 0.55;

    final violetGlow = Paint()
      ..shader = RadialGradient(
        colors: [
          KivooTheme.violet.withValues(alpha: isDark ? glow : glow * 0.35),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: center.translate(-size.width * 0.12, -20),
          radius: radius,
        ),
      );
    canvas.drawRect(Offset.zero & size, violetGlow);

    final cyanGlow = Paint()
      ..shader = RadialGradient(
        colors: [
          KivooTheme.cyan.withValues(alpha: isDark ? glow * 0.65 : glow * 0.25),
          Colors.transparent,
        ],
      ).createShader(
        Rect.fromCircle(
          center: center.translate(size.width * 0.14, 24),
          radius: radius * 0.85,
        ),
      );
    canvas.drawRect(Offset.zero & size, cyanGlow);

    final dotPaint = Paint();
    for (var i = 0; i < 14; i++) {
      final angle = (i / 14) * math.pi * 2 + progress * 0.5;
      final dist = 95.0 + (i % 4) * 34.0 + progress * 16.0;
      final dx = center.dx + math.cos(angle) * dist;
      final dy = center.dy + math.sin(angle) * (dist * 0.65);
      final alpha = (math.sin(progress * math.pi) * 0.55).clamp(0.0, 0.55);
      dotPaint.color = (i.isEven ? KivooTheme.goldBright : KivooTheme.cyan)
          .withValues(alpha: alpha);
      canvas.drawCircle(Offset(dx, dy), i % 3 == 0 ? 3.2 : 2.0, dotPaint);
    }
  }

  @override
  bool shouldRepaint(_SplashBackdropPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.glow != glow ||
      oldDelegate.isDark != isDark;
}
