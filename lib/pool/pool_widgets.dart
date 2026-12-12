import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_settings.dart';

/// The shot-power control, in the shape Settings chose
/// ([PoolPowerBarType] + [PoolPowerBarOrientation]):
///
/// - classic: the current gold slider; modern: a rounded gradient bar
///   you drag along; slider: a plain Material slider.
/// - horizontal: the bottom bar; vertical: a bar on the side of the
///   controls row (a rotated slider, or a vertical gradient bar).
class PoolPowerBar extends StatelessWidget {
  const PoolPowerBar({
    super.key,
    required this.power,
    required this.enabled,
    required this.type,
    required this.vertical,
    required this.onChanged,
  });

  final double power;
  final bool enabled;
  final PoolPowerBarType type;
  final bool vertical;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    if (type != PoolPowerBarType.slider) {
      return vertical ? _modernVertical() : _modernHorizontal();
    }
    final slider = Slider(
      value: power,
      onChanged: enabled ? onChanged : null,
    );
    final themed = type == PoolPowerBarType.classic
        ? SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: KivooTheme.goldCoin,
              inactiveTrackColor: Colors.white.withValues(alpha: 0.18),
              thumbColor: KivooTheme.goldBright,
              overlayColor: KivooTheme.goldCoin.withValues(alpha: 0.25),
              trackHeight: 6,
              thumbShape: const RoundSliderThumbShape(
                enabledThumbRadius: 11,
              ),
            ),
            child: slider,
          )
        : slider;
    if (!vertical) return themed;
    return SizedBox(
      width: 44,
      height: 120,
      child: RotatedBox(quarterTurns: 3, child: themed),
    );
  }

  Widget _modernHorizontal() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return GestureDetector(
          onHorizontalDragDown: enabled
              ? (d) => onChanged((d.localPosition.dx / width).clamp(0.05, 1.0))
              : null,
          onHorizontalDragUpdate: enabled
              ? (d) => onChanged((d.localPosition.dx / width).clamp(0.05, 1.0))
              : null,
          child: SizedBox(
            height: 34,
            child: Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: 18,
                  decoration: BoxDecoration(
                    color: const Color(0xFF140D22).withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: const Color(0xFFFFD477).withValues(alpha: 0.45),
                    ),
                  ),
                ),
                FractionallySizedBox(
                  widthFactor: power.clamp(0.05, 1.0),
                  child: Container(
                    height: 18,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [
                          Color(0xFF42245B),
                          Color(0xFF9B4DFF),
                          Color(0xFFFFD477),
                          Color(0xFFEF4444),
                        ],
                        stops: [0.0, 0.45, 0.8, 1.0],
                      ),
                      borderRadius: BorderRadius.circular(999),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF9B4DFF)
                              .withValues(alpha: 0.55),
                          blurRadius: 12,
                        ),
                      ],
                    ),
                  ),
                ),
                ),
                for (var i = 1; i < 10; i++)
                  Positioned(
                    left: width * i / 10 - 1,
                    child: Container(
                      width: 2,
                      height: 10,
                      color: Colors.black.withValues(alpha: 0.35),
                    ),
                  ),
                Positioned(
                  left: (width * power.clamp(0.05, 1.0) - 17)
                      .clamp(0.0, width - 34),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const RadialGradient(
                        center: Alignment(-0.35, -0.4),
                        colors: [Color(0xFFFFE9B0), Color(0xFFF6C453),
                            Color(0xFFB45309)],
                      ),
                      border: Border.all(
                        color: const Color(0xFFFFD477),
                        width: 2,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.5),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.bolt_rounded,
                      size: 19,
                      color: Color(0xFF201600),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _modernVertical() {
    // The reference's power rail: 23 du wide, 173 du tall, where du is
    // screen height / 320. It never grows past the space it is given.
    return LayoutBuilder(
      builder: (context, constraints) {
        final du = (MediaQuery.sizeOf(context).height / 320).clamp(0.0, 1.15);
        final railWidth = du * 23;
        final railLength = du * 260;
        final height = constraints.maxHeight;
        final railHeight = constraints.maxHeight.isFinite &&
                constraints.maxHeight < railLength
            ? constraints.maxHeight
            : railLength;
        return GestureDetector(
          onVerticalDragDown: enabled
              ? (d) =>
                  onChanged((1 - d.localPosition.dy / height).clamp(0.05, 1.0))
              : null,
          onVerticalDragUpdate: enabled
              ? (d) =>
                  onChanged((1 - d.localPosition.dy / height).clamp(0.05, 1.0))
              : null,
          child: Container(
            width: railWidth,
            height: railHeight,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Stack(
              children: [
                Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: power.clamp(0.05, 1.0),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.bottomCenter,
                      end: Alignment.topCenter,
                      colors: [Color(0xFF9CA3AF), Color(0xFFEF4444)],
                    ),
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: [
                      BoxShadow(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.4),
                        blurRadius: 8,
                      ),
                    ],
                  ),
                ),
              ),
                for (var i = 1; i < 10; i++)
                  Positioned(
                    left: 2,
                    right: 2,
                    top: railHeight * i / 10 - 1,
                    child: Container(
                        height: 2,
                        color: Colors.black.withValues(alpha: 0.4)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Shared UI bits for the stage 2 pool screens (pass, cues, social,
/// profile, leaderboard, shop, hub). All Kivoo neon dark glass.
class PoolSectionTitle extends StatelessWidget {
  const PoolSectionTitle({super.key, required this.dark, required this.title});

  final bool dark;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: TextStyle(
        color: KivooTheme.ink(dark),
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    );
  }
}

/// Small pill (coins / cash / points).
class PoolPill extends StatelessWidget {
  const PoolPill({
    super.key,
    required this.dark,
    required this.icon,
    required this.text,
    this.color,
  });

  final bool dark;
  final String icon;
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? KivooTheme.goldCoin;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(icon, style: const TextStyle(fontSize: 13)),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: dark ? Colors.white : Colors.black87,
              fontSize: 13,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled 0–100 stat bar (Force / Aim / Spin / Time).
class PoolStatBar extends StatelessWidget {
  const PoolStatBar({
    super.key,
    required this.dark,
    required this.label,
    required this.value,
    this.color,
  });

  final bool dark;
  final String label;
  final int value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? KivooTheme.violet;
    return Row(
      children: [
        SizedBox(
          width: 44,
          child: Text(
            label,
            style: TextStyle(
              color: KivooTheme.mutedFor(dark),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: value / 100,
              minHeight: 7,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              valueColor: AlwaysStoppedAnimation<Color>(c),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 24,
          child: Text(
            '$value',
            textAlign: TextAlign.end,
            style: TextStyle(
              color: KivooTheme.ink(dark),
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}

/// Mini cue stick drawn from the cue's colours (shared by the hub and
/// the cues screen).
class PoolMiniCue extends StatelessWidget {
  const PoolMiniCue({
    super.key,
    required this.shaftTop,
    required this.shaftBottom,
    required this.butt,
    this.height = 9,
    this.flat = false,
  });

  final Color shaftTop;
  final Color shaftBottom;
  final Color butt;
  final double height;

  /// Draw the cue lying flat along the row (tip left, butt
  /// right) instead of as the tilted thumbnail the cue cards
  /// use. The cues list shows a cue on its side.
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final bar = Container(
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(height / 2),
        gradient: LinearGradient(
          colors: [Colors.white, shaftTop, shaftBottom, butt],
          stops: const [0.0, 0.08, 0.72, 0.73],
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
    );
    // Flat: tip at the left, butt at the right, lying along the row.
    if (flat) return bar;
    return Transform.rotate(angle: -0.5, child: bar);
  }
}

/// The avatar disc (gradient + emoji) with an optional frame ring.
class PoolAvatarDisc extends StatelessWidget {
  const PoolAvatarDisc({
    super.key,
    required this.emoji,
    required this.gradient,
    this.size = 44,
    this.ring,
    this.inner,
  });

  final String emoji;
  final List<Color> gradient;
  final double size;
  final Color? ring;
  final Color? inner;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: gradient,
        ),
        border: ring != null && ring != Colors.transparent
            ? Border.all(color: ring!, width: 2.5)
            : Border.all(color: Colors.white.withValues(alpha: 0.4), width: 1.5),
        boxShadow: ring != null && ring != Colors.transparent
            ? [
                BoxShadow(
                  color: ring!.withValues(alpha: 0.5),
                  blurRadius: 8,
                ),
              ]
            : null,
      ),
      alignment: Alignment.center,
      child: Text(emoji, style: TextStyle(fontSize: size * 0.45)),
    );
  }
}

/// Portrait avatar drawn in code: gradient disc + big initials + a
/// small accessory icon (crown, headphones, …) in a corner chip.
/// Never emoji-only — this is the roster look for the social screen
/// and the profile header.
class PoolPortraitAvatar extends StatelessWidget {
  const PoolPortraitAvatar({
    super.key,
    required this.initials,
    required this.gradient,
    this.accessory,
    this.size = 56,
    this.ring,
    this.inner,
  });

  final String initials;
  final List<Color> gradient;
  final IconData? accessory;
  final double size;
  final Color? ring;
  final Color? inner;

  @override
  Widget build(BuildContext context) {
    final hasRing = ring != null && ring != Colors.transparent;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: gradient,
              ),
              border: hasRing
                  ? Border.all(color: ring!, width: 2.5)
                  : Border.all(
                      color: Colors.white.withValues(alpha: 0.4),
                      width: 1.5,
                    ),
              boxShadow: hasRing
                  ? [
                      BoxShadow(
                        color: ring!.withValues(alpha: 0.5),
                        blurRadius: 8,
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: Text(
              initials,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.32,
                fontWeight: FontWeight.w900,
                shadows: const [
                  Shadow(
                    color: Colors.black38,
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
          if (accessory != null)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: size * 0.38,
                height: size * 0.38,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: inner ?? const Color(0xFF14102A),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.7),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  accessory,
                  size: size * 0.22,
                  color: Colors.white,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Shows the standard "coming soon" banner (never a fake-working page).
void poolComingSoon(
  BuildContext context,
  String messageEg,
  String messageSa,
  String messageEn,
  String language,
) {
  SoundManager.playClick();
  final msg = language == 'English'
      ? messageEn
      : language == 'العربية (السعودية)'
          ? messageSa
          : messageEg;
  AppBanner.show(context, msg, type: AppBannerType.info);
}

/// A simple "coming soon" bottom sheet with a title + body.
Future<void> showPoolComingSoonSheet(
  BuildContext context, {
  required bool dark,
  required String title,
  required String body,
  required String language,
  required IconData icon,
}) async {
  SoundManager.playClick();
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (context) {
      final ink = KivooTheme.ink(dark);
      final muted = KivooTheme.mutedFor(dark);
      return Container(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF14102A) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              decoration: BoxDecoration(
                color: muted.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: KivooTheme.accent(dark).withValues(alpha: 0.15),
              ),
              child: Icon(icon, color: KivooTheme.accent(dark), size: 32),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: ink,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(color: muted, fontSize: 14, height: 1.5),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  backgroundColor: KivooTheme.goldCoin,
                  foregroundColor: const Color(0xFF201600),
                ),
                child: Text(
                  language == 'English'
                      ? 'Got it'
                      : language == 'العربية (السعودية)'
                          ? 'تمام'
                          : 'تمام',
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
