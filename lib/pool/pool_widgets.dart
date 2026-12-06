import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';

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
  });

  final Color shaftTop;
  final Color shaftBottom;
  final Color butt;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Transform.rotate(
      angle: -0.5,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(5),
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
      ),
    );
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
