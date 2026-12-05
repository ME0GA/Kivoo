import 'dart:async';

import 'package:flutter/material.dart';
import '../../config/app_theme.dart';
import '../../widgets/kivoo_logo.dart';
import 'package:flutter/foundation.dart';
import 'package:video_player/video_player.dart';

import '../../utils/kivoo_log.dart';
import '../../services/sound_manager.dart';
import '../../utils/splash_video_uri.dart';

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

  late Animation<double> _glowAnimation;

  double _introVolume = 0.6;

  /// The intro clip the player sent. It arrives as base64 text and becomes a
  /// data: URI (see splash_video_uri.dart). Null until it is ready, and left
  /// null for good when the clip cannot be decoded or played.
  VideoPlayerController? _intro;
  bool _introFailed = false;
  final Completer<void> _introDone = Completer<void>();

  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      _startIntroVideo();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.onComplete();
      });
    }

    _introController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2500),
    );

    _loadingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    _glowAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _introController, curve: Curves.easeInOut),
    );

    _introController.forward().then((_) {
      if (kIsWeb) return;
      if (mounted) {
        _loadingController.forward().then((_) {
          Future.delayed(const Duration(milliseconds: 300), () async {
            if (!mounted) return;
            // The intro clip plays in full unless the player skips it; the
            // app is already loaded underneath, so this waits, it never
            // blocks the load.
            if (_intro != null && !_introFailed) {
              await _introDone.future;
              if (!mounted) return;
            }
            _fadeOutIntro().then((_) {
              if (mounted) widget.onComplete();
            });
          });
        });
      }
    });
  }

  /// Starts the intro clip. Nothing here can break the launch: any failure
  /// marks the clip as failed and the animated splash plays as before.
  Future<void> _startIntroVideo() async {
    try {
      final controller = await _tryOpenIntro();
      if (controller == null || !mounted) {
        _markIntroDone(failed: true);
        return;
      }
      _intro = controller;
      // SPLASH SOUND (2026-12-05): the clip now carries its own soundtrack
      // (the WhatsApp original), so the video plays WITH sound instead of
      // the old separate intro.mp3. Volume follows the music setting: off
      // when music is disabled, the saved volume when set, 0.6 otherwise.
      _introVolume = SoundManager.isMusicEnabled
          ? (SoundManager.musicVolume > 0 ? SoundManager.musicVolume : 0.6)
          : 0.0;
      await controller.setVolume(_introVolume);
      await controller.setLooping(false);
      controller.addListener(_onIntroTick);
      await controller.play();
      if (mounted) setState(() {});
    } catch (e) {
      kivooLogError('SplashScreen._startIntroVideo', e);
      _markIntroDone(failed: true);
    }
  }

  /// Opens the intro clip: the bundled mp4 played directly as an asset
  /// first, with the base64 data-URI loader as fallback for a build that has
  /// not picked the asset up yet. Returns null when neither works. A
  /// controller that fails to initialise is disposed here so no half-opened
  /// player is left behind.
  Future<VideoPlayerController?> _tryOpenIntro() async {
    final assetController = VideoPlayerController.asset(splashIntroAsset);
    try {
      await assetController.initialize();
      return assetController;
    } catch (e) {
      kivooLogError('SplashScreen intro asset', e);
      await assetController.dispose();
    }
    VideoPlayerController? uriController;
    try {
      final uri = await splashVideoUri();
      if (uri == null) return null;
      uriController = VideoPlayerController.networkUrl(uri);
      await uriController.initialize();
      return uriController;
    } catch (e) {
      kivooLogError('SplashScreen intro data URI', e);
      await uriController?.dispose();
      return null;
    }
  }

  void _markIntroDone({bool failed = false}) {
    if (failed) {
      _introFailed = true;
      // Rebuild so the theme-opposite logo below can appear.
      if (mounted) setState(() {});
    }
    if (!_introDone.isCompleted) _introDone.complete();
  }

  void _onIntroTick() {
    final controller = _intro;
    if (controller == null || _introDone.isCompleted) return;
    final value = controller.value;
    if (value.hasError) {
      _markIntroDone(failed: true);
      return;
    }
    if (value.isInitialized &&
        value.duration > Duration.zero &&
        value.position >= value.duration) {
      _markIntroDone();
    }
  }

  /// Eases the intro clip's own soundtrack out instead of cutting it dead
  /// when the splash hands over to the background music. (Before 2026-12-05
  /// this faded a separate intro.mp3 player; the clip now carries the sound.)
  Future<void> _fadeOutIntro() async {
    const steps = 8;
    const stepDuration = Duration(milliseconds: 40);
    try {
      for (var i = steps - 1; i >= 0; i--) {
        await _intro?.setVolume(_introVolume * i / steps);
        await Future.delayed(stepDuration);
      }
    } catch (e) {
      kivooLogError('SplashScreen._fadeOutIntro', e);
    }
  }

  @override
  void dispose() {
    _introController.dispose();
    _loadingController.dispose();
    _intro?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: KivooTheme.loginBg,
      body: AnimatedBuilder(
        animation: Listenable.merge([_introController, _loadingController]),
        builder: (context, child) {
          return Stack(
            alignment: Alignment.center,
            children: [
              // The clip fills the screen behind the animation. It is only
              // drawn once it is ready, so a slow decode shows the normal
              // splash instead of a black frame.
              // BUG 14 FIX (2026-12-05): BoxFit.contain, not cover. The
              // clip is portrait (478x850); cover on a wide screen scaled
              // it ~4x and cropped the top/bottom, so the logo came out
              // blurry and cut off. Contain shows the whole clip, centred,
              // at the smallest upscale the screen needs, on the dark
              // loginBg background that matches the clip's own dark edges.
              if (_intro != null && _intro!.value.isInitialized)
                Positioned.fill(
                  child: FittedBox(
                    fit: BoxFit.contain,
                    child: SizedBox(
                      width: _intro!.value.size.width,
                      height: _intro!.value.size.height,
                      child: VideoPlayer(_intro!),
                    ),
                  ),
                ),
              // BUG 14 FIX: the glow gradient used to paint OVER the clip —
              // its outer stop is opaque loginBg, so the video was only
              // visible in the centre, ringed by a dark box. The gradient
              // now shows only while the clip is still loading (or failed),
              // never on top of the playing video.
              if (_intro == null || !_intro!.value.isInitialized)
                Positioned.fill(
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: Alignment.center,
                        radius: 1.2,
                        colors: [
                          KivooTheme.glassViolet
                              .withValues(alpha: _glowAnimation.value * 0.4),
                          KivooTheme.violetInk
                              .withValues(alpha: _glowAnimation.value * 0.2),
                          KivooTheme.loginBg,
                        ],
                        stops: const [0.0, 0.55, 1.0],
                      ),
                    ),
                  ),
                ),
              // If the clip failed outright, show the theme-opposite K
              // logo instead of a bare gradient (light logo on a dark
              // theme and vice versa, so it always has contrast).
              if (_introFailed)
                const Center(
                  child: KivooLogo(width: 128, height: 128),
                ),
              // The clip is the whole splash: there is no card behind it, and nothing
              // to show while it decodes except this dark background.
            ],
          );
        },
      ),
    );
  }
}
