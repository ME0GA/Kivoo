import 'package:flutter/material.dart';
import 'package:audioplayers/audioplayers.dart';
import 'dart:ui';
import 'sound_manager.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onComplete;

  const SplashScreen({super.key, required this.onComplete});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _introController;
  late AnimationController _loadingController;

  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  late Animation<double> _sweepAnimation;
  late Animation<double> _glowAnimation;
  late Animation<double> _loadingFadeAnimation;

  final AudioPlayer _audioPlayer = AudioPlayer();
  double _introVolume = 0.6;

  @override
  void initState() {
    super.initState();
    _playIntroSound();

    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );

    _loadingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    _scaleAnimation = Tween<double>(
      begin: 0.8,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _introController, curve: Curves.easeOut));

    _opacityAnimation = Tween<double>(
      begin: 0.0,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _introController, curve: Curves.easeIn));

    _sweepAnimation = Tween<double>(begin: -1.0, end: 2.0).animate(
      CurvedAnimation(parent: _introController, curve: Curves.easeInOut),
    );

    _glowAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _introController, curve: Curves.easeInOut),
    );

    _loadingFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _loadingController, curve: Curves.easeIn),
    );

    _introController.forward().then((_) {
      if (mounted) {
        _loadingController.forward().then((_) {
          Future.delayed(const Duration(milliseconds: 300), () {
            if (mounted) {
              _fadeOutIntro().then((_) {
                if (mounted) widget.onComplete();
              });
            }
          });
        });
      }
    });
  }

  void _playIntroSound() async {
    if (!SoundManager.isMusicEnabled) return;
    _introVolume =
        SoundManager.musicVolume > 0 ? SoundManager.musicVolume : 0.6;
    try {
      await _audioPlayer.setVolume(_introVolume);
      await _audioPlayer.play(AssetSource('audio/intro.mp3'));
    } catch (e) {
      debugPrint("Audio Error: $e");
      try {
        await _audioPlayer.play(AssetSource('sounds/intro.mp3'));
      } catch (_) {}
    }
  }

  /// Eases the intro out instead of cutting it dead when the splash hands over
  /// to the background music.
  Future<void> _fadeOutIntro() async {
    const steps = 8;
    const stepDuration = Duration(milliseconds: 40);
    try {
      for (var i = steps - 1; i >= 0; i--) {
        await _audioPlayer.setVolume(_introVolume * i / steps);
        await Future.delayed(stepDuration);
      }
      await _audioPlayer.stop();
    } catch (_) {}
  }

  @override
  void dispose() {
    _introController.dispose();
    _loadingController.dispose();
    _audioPlayer.stop();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF040307),
      body: AnimatedBuilder(
        animation: Listenable.merge([_introController, _loadingController]),
        builder: (context, child) {
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 1.2,
                      colors: [
                        const Color(
                          0xFF7C3AED,
                        ).withValues(alpha: _glowAnimation.value * 0.4),
                        const Color(
                          0xFF4C1D95,
                        ).withValues(alpha: _glowAnimation.value * 0.2),
                        const Color(0xFF040307),
                      ],
                      stops: const [0.0, 0.55, 1.0],
                    ),
                  ),
                ),
              ),
              Center(
                child: FadeTransition(
                  opacity: _opacityAnimation,
                  child: Transform.scale(
                    scale: _scaleAnimation.value,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(30),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 32,
                            vertical: 24,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(alpha: 0.1),
                                Colors.white.withValues(alpha: 0.03),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.2),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.3),
                                blurRadius: 20,
                                spreadRadius: 5,
                              ),
                            ],
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Text(
                                'Kivoo',
                                style: TextStyle(
                                  fontSize: 42,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 8.0,
                                  foreground: Paint()
                                    ..style = PaintingStyle.fill
                                    ..color = Colors.white.withValues(
                                      alpha: 0.7,
                                    )
                                    ..maskFilter = const MaskFilter.blur(
                                      BlurStyle.solid,
                                      10,
                                    ),
                                ),
                              ),
                              ShaderMask(
                                blendMode: BlendMode.srcATop,
                                shaderCallback: (bounds) {
                                  return LinearGradient(
                                    begin: Alignment(
                                      _sweepAnimation.value - 0.4,
                                      0,
                                    ),
                                    end: Alignment(_sweepAnimation.value, 0),
                                    colors: const [
                                      Colors.transparent,
                                      Colors.white,
                                      Colors.transparent,
                                    ],
                                    stops: const [0.0, 0.5, 1.0],
                                  ).createShader(bounds);
                                },
                                child: const Text(
                                  'Kivoo',
                                  style: TextStyle(
                                    fontSize: 42,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 8.0,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                bottom: 80,
                child: FadeTransition(
                  opacity: _loadingFadeAnimation,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.1),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 180,
                              height: 4,
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  width: 180 * _loadingController.value,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(20),
                                    gradient: const LinearGradient(
                                      colors: [
                                        Color(0xFF8B5CF6),
                                        Color(0xFFA78BFA),
                                        Colors.white,
                                      ],
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: const Color(
                                          0xFFA78BFA,
                                        ).withValues(alpha: 0.8),
                                        blurRadius: 8,
                                        spreadRadius: 1,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${(_loadingController.value * 100).toInt()}%',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.6),
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 2,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
