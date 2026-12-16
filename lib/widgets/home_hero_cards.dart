import 'package:flutter/material.dart';
import '../config/app_theme.dart';

/// Luxury Hero Tournament / Arena card at the top of the Kivoo Home Hub.
class KivooHeroBanner extends StatelessWidget {
  const KivooHeroBanner({
    super.key,
    required this.isDarkMode,
    required this.isArabic,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.ctaLabel,
    required this.onTap,
  });

  final bool isDarkMode;
  final bool isArabic;
  final String eyebrow;
  final String title;
  final String subtitle;
  final String ctaLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bgGradient = isDarkMode
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFF1A1338),
              Color(0xFF100D24),
              Color(0xFF0A1929),
            ],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(0xFFFFFFFF),
              Color(0xFFF3EEFF),
              Color(0xFFEAF7FF),
            ],
          );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Ink(
          decoration: BoxDecoration(
            gradient: bgGradient,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: isDarkMode
                  ? KivooTheme.violet.withValues(alpha: 0.45)
                  : KivooTheme.violet.withValues(alpha: 0.25),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: KivooTheme.violet.withValues(
                  alpha: isDarkMode ? 0.22 : 0.12,
                ),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Stack(
            children: [
              Positioned(
                right: isArabic ? null : -18,
                left: isArabic ? -18 : null,
                top: -18,
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        KivooTheme.gold.withValues(alpha: 0.22),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: KivooTheme.gold.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: KivooTheme.gold.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Text(
                              eyebrow,
                              style: TextStyle(
                                color: isDarkMode
                                    ? KivooTheme.goldBright
                                    : KivooTheme.goldBrown,
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Text(
                            title,
                            style: TextStyle(
                              color: isDarkMode
                                  ? Colors.white
                                  : KivooTheme.inkLight,
                              fontSize: 20,
                              fontWeight: FontWeight.w900,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: isDarkMode
                                  ? Colors.white70
                                  : KivooTheme.muted,
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                colors: [
                                  KivooTheme.violet,
                                  KivooTheme.indigoDeep,
                                ],
                              ),
                              borderRadius: BorderRadius.circular(12),
                              boxShadow: [
                                BoxShadow(
                                  color: KivooTheme.violet.withValues(
                                    alpha: 0.35,
                                  ),
                                  blurRadius: 12,
                                  offset: const Offset(0, 4),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ctaLabel,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  color: Colors.white,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            KivooTheme.goldBright.withValues(alpha: 0.25),
                            KivooTheme.violet.withValues(alpha: 0.22),
                          ],
                        ),
                        border: Border.all(
                          color: KivooTheme.gold.withValues(alpha: 0.55),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.emoji_events_rounded,
                        size: 36,
                        color: KivooTheme.goldBright,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Featured standalone-world portal card for 8 Ball Pool, styled in Kivoo's palette.
class KivooPoolWorldCard extends StatelessWidget {
  const KivooPoolWorldCard({
    super.key,
    required this.isDarkMode,
    required this.title,
    required this.subtitle,
    required this.badgeLabel,
    required this.onTap,
  });

  final bool isDarkMode;
  final String title;
  final String subtitle;
  final String badgeLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          decoration: BoxDecoration(
            gradient: isDarkMode
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFF0A1D2E),
                      Color(0xFF12102A),
                    ],
                  )
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color(0xFFEAF7FF),
                      Color(0xFFF5F0FF),
                    ],
                  ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: KivooTheme.cyan.withValues(
                alpha: isDarkMode ? 0.45 : 0.35,
              ),
              width: 1.4,
            ),
            boxShadow: [
              BoxShadow(
                color: KivooTheme.cyan.withValues(
                  alpha: isDarkMode ? 0.14 : 0.10,
                ),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 54,
                height: 54,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: KivooTheme.neonBg.withValues(alpha: 0.75),
                  border: Border.all(
                    color: KivooTheme.cyan.withValues(alpha: 0.5),
                  ),
                ),
                child: Image.asset(
                  'assets/pool/ic_8ball.png',
                  width: 34,
                  height: 34,
                  errorBuilder: (_, _, _) => const Icon(
                    Icons.album_rounded,
                    color: KivooTheme.cyan,
                    size: 30,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDarkMode
                                  ? Colors.white
                                  : KivooTheme.inkLight,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: KivooTheme.cyan.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            badgeLabel,
                            style: TextStyle(
                              color: isDarkMode
                                  ? KivooTheme.cyanPale
                                  : KivooTheme.blueDeep,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: isDarkMode ? Colors.white70 : KivooTheme.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.play_circle_fill_rounded,
                color: isDarkMode ? KivooTheme.goldBright : KivooTheme.violet,
                size: 34,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
