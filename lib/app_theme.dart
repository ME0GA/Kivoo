import 'package:flutter/material.dart';

/// Kivoo design system.
///
/// Two looks share one set of tokens:
///  * dark  -> "Neon": near-black violet base, frosted cards, cyan/violet glow.
///  * light -> "Glass": pastel base, milky frosted cards, soft violet/cyan accents.
class KivooTheme {
  KivooTheme._();

  // Neon (dark mode) palette.
  static const Color neonBg = Color(0xFF06050E);
  static const Color neonBgAlt = Color(0xFF0B0720);
  static const Color neonTeal = Color(0xFF04141A);
  static const Color neonSurface = Color(0xFF12102A);
  static const Color cyan = Color(0xFF22D3EE);
  static const Color cyanSoft = Color(0xFF67E8F9);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color violetSoft = Color(0xFFA78BFA);
  static const Color magenta = Color(0xFFE879F9);
  static const Color amber = Color(0xFFFBBF24);

  // Glass (light mode) palette.
  static const Color glassBg = Color(0xFFF5F6FC);
  static const Color glassBgAlt = Color(0xFFEEF2FF);
  static const Color glassCyanBg = Color(0xFFF0FDFF);
  static const Color glassInk = Color(0xFF171432);
  static const Color glassViolet = Color(0xFF7C3AED);
  static const Color glassCyan = Color(0xFF0891B2);

  /// Accent used for selected items, links and primary actions.
  static Color accent(bool isDark) => isDark ? cyan : glassViolet;

  /// Secondary accent, used in gradients next to [accent].
  static Color accentAlt(bool isDark) => isDark ? violet : glassCyan;

  /// Full-screen background: a soft gradient wash instead of a flat colour.
  static BoxDecoration background(bool isDark) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [neonBgAlt, neonBg, neonTeal]
            : const [glassBgAlt, glassBg, glassCyanBg],
        stops: const [0.0, 0.55, 1.0],
      ),
    );
  }

  /// Outer glow used by neon surfaces and accent buttons.
  static List<BoxShadow> glow(Color color, {double alpha = 0.30, double blur = 24}) {
    return [
      BoxShadow(
        color: color.withValues(alpha: alpha),
        blurRadius: blur,
        spreadRadius: 1,
        offset: const Offset(0, 8),
      ),
    ];
  }

  /// Shared frosted-card decoration for both looks.
  static BoxDecoration cardDecoration({
    required bool isDark,
    double radius = 24,
    Color? accentColor,
  }) {
    final glowColor = accentColor ?? (isDark ? cyan : glassViolet);
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [Color(0xFF151134), Color(0xFF0B0A1C)]
            : const [Color(0xFFFFFFFF), Color(0xFFF2F4FF)],
        stops: const [0.0, 1.0],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.9),
        width: 1.5,
      ),
      boxShadow: [
        if (isDark)
          BoxShadow(
            color: glowColor.withValues(alpha: 0.16),
            blurRadius: 26,
            spreadRadius: 1,
            offset: const Offset(0, 10),
          )
        else
          BoxShadow(
            color: glassInk.withValues(alpha: 0.07),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
      ],
    );
  }

  /// Gradient for progress bars, primary pills and highlighted rings.
  static LinearGradient accentGradient(bool isDark) {
    return LinearGradient(
      colors: isDark
          ? const [cyan, violet]
          : const [glassViolet, glassCyan],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    );
  }

  static ThemeData get dark {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: violet,
        brightness: Brightness.dark,
        primary: cyan,
        secondary: violet,
        surface: neonSurface,
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: neonBg,
      canvasColor: neonBg,
      cardColor: neonSurface.withValues(alpha: 0.72),
      dividerColor: Colors.white.withValues(alpha: 0.08),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.05),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: cyan.withValues(alpha: 0.18), width: 1.2),
        ),
      ),
      dialogTheme: DialogThemeData(backgroundColor: neonSurface),
      textTheme: base.textTheme.apply(
        bodyColor: Colors.white,
        displayColor: Colors.white,
      ),
    );
  }

  static ThemeData get light {
    final base = ThemeData(
      brightness: Brightness.light,
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: glassViolet,
        brightness: Brightness.light,
        primary: glassViolet,
        secondary: glassCyan,
        surface: Colors.white,
      ),
    );
    return base.copyWith(
      scaffoldBackgroundColor: glassBg,
      canvasColor: glassBg,
      cardColor: Colors.white.withValues(alpha: 0.72),
      dividerColor: glassInk.withValues(alpha: 0.08),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: glassInk,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.7),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.9)),
        ),
      ),
      dialogTheme: const DialogThemeData(backgroundColor: Colors.white),
      textTheme: base.textTheme.apply(
        bodyColor: glassInk,
        displayColor: glassInk,
      ),
    );
  }
}

/// A frosted card with the Kivoo surface treatment (used on the home screen).
class KivooCard extends StatelessWidget {
  const KivooCard({
    super.key,
    required this.child,
    required this.isDark,
    this.radius = 24,
    this.padding = const EdgeInsets.all(16),
    this.margin,
    this.accentColor,
  });

  final Widget child;
  final bool isDark;
  final double radius;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      padding: padding,
      decoration: KivooTheme.cardDecoration(
        isDark: isDark,
        radius: radius,
        accentColor: accentColor,
      ),
      child: child,
    );
  }
}

/// "Daily Challenge" card: today's task, progress toward it and the reward.
class DailyChallengeCard extends StatelessWidget {
  const DailyChallengeCard({
    super.key,
    required this.isDark,
    required this.title,
    required this.task,
    required this.progressLabel,
    required this.rewardLabel,
    required this.playLabel,
    this.progress = 0.5,
    this.onPlay,
  });

  final bool isDark;
  final String title;
  final String task;
  final String progressLabel;
  final String rewardLabel;
  final String playLabel;
  final double progress;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final accent = KivooTheme.accent(isDark);
    final accentAlt = KivooTheme.accentAlt(isDark);
    final ink = isDark ? Colors.white : KivooTheme.glassInk;
    final muted = isDark ? Colors.white60 : const Color(0xFF6B7280);
    final clamped = progress.clamp(0.0, 1.0);

    return KivooCard(
      isDark: isDark,
      radius: 24,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      accentColor: accentAlt,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [accent, accentAlt],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  boxShadow: KivooTheme.glow(accent, alpha: 0.35, blur: 18),
                ),
                child: const Icon(
                  Icons.emoji_events_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: accent,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      task,
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: KivooTheme.amber.withValues(alpha: isDark ? 0.16 : 0.18),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: KivooTheme.amber.withValues(alpha: 0.45),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.monetization_on_rounded,
                      color: KivooTheme.amber,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      rewardLabel,
                      style: const TextStyle(
                        color: KivooTheme.amber,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(
                    children: [
                      Container(
                        height: 8,
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : const Color(0xFF1F1B3A).withValues(alpha: 0.08),
                      ),
                      FractionallySizedBox(
                        widthFactor: clamped,
                        child: Container(
                          height: 8,
                          decoration: BoxDecoration(
                            gradient: KivooTheme.accentGradient(isDark),
                            boxShadow: KivooTheme.glow(
                              accent,
                              alpha: 0.45,
                              blur: 12,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                progressLabel,
                style: TextStyle(
                  color: muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Spacer(),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: onPlay,
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      gradient: KivooTheme.accentGradient(isDark),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: KivooTheme.glow(accent, alpha: 0.35, blur: 16),
                    ),
                    child: Text(
                      playLabel,
                      style: TextStyle(
                        color: isDark ? const Color(0xFF04121A) : Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
