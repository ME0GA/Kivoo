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
  static const Color tealInk = Color(0xFF03151A);
  static const Color neonSurface = Color(0xFF12102A);
  static const Color cyan = Color(0xFF22D3EE);
  static const Color violet = Color(0xFF8B5CF6);
  static const Color amber = Color(0xFFFBBF24);

  // ---- Semantic tokens (M25 / m26 / m27) ----
  // One named value per role; per-mode accessors (accent/accentAlt/successFor
  // ...) below pick the right one. All values are the exact literals the
  // screens used before, so migrating a screen to these tokens is pixel-safe.
  static const Color cyanBright = Color(0xFF19C5D8);
  static const Color cyanPale = Color(0xFF67E8F9);
  static const Color gold = Color(0xFFF6C453);
  static const Color goldBright = Color(0xFFFFD84D);
  static const Color goldSoft = Color(0xFFFFC531);
  static const Color goldVivid = Color(0xFFFFD34D);
  static const Color goldWin = Color(0xFFF5CE3E);
  static const Color goldCoin = Color(0xFFFACC15);
  static const Color goldAmber = Color(0xFFF5A623);
  static const Color goldStar = Color(0xFFF2C93C);
  static const Color goldYellow = Color(0xFFFDD835);
  static const Color goldPale = Color(0xFFF5C95C);
  static const Color goldLight = Color(0xFFFFE082);
  static const Color goldCream = Color(0xFFFFE9A8);
  static const Color goldTint = Color(0xFFFFF3B8);
  static const Color goldDark = Color(0xFFCA8A04);
  static const Color goldBrown = Color(0xFFB45309);
  static const Color orangeAccent = Color(0xFFF97316);
  static const Color error = Color(0xFFE94B4B);
  static const Color errorAlt = Color(0xFFEF4444);
  static const Color errorDeep = Color(0xFFB91C1C);
  static const Color errorStrong = Color(0xFFE53935);
  static const Color errorBrick = Color(0xFFB03A2E);
  static const Color errorAccent = Color(0xFFFF5252);
  static const Color errorMaterial = Color(0xFFF44336);
  static const Color success = Color(0xFF22C55E);
  static const Color successBright = Color(0xFF7ED957);
  static const Color successDeep = Color(0xFF15803D);
  static const Color successMid = Color(0xFF43A047);
  static const Color successDark = Color(0xFF2E7D32);
  static const Color successLeaf = Color(0xFF388E3C);
  static const Color successLight = Color(0xFF66BB6A);
  static const Color successMint = Color(0xFF34D399);
  static const Color successPale = Color(0xFF6EE7B7);
  static const Color successLime = Color(0xFFCDEB6B);
  static const Color whatsappGreen = Color(0xFF25D366);
  static const Color successMaterial = Color(0xFF4CAF50);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningOrange = Color(0xFFFF9F43);
  static const Color amberActive = Color(0xFFE07A00);
  static const Color amberMuted = Color(0xFF9C7600);
  static const Color warningMaterial = Color(0xFFFF9800);
  static const Color amberMaterial = Color(0xFFFFC107);
  static const Color violetLight = Color(0xFFA855F7);
  static const Color violetDeep = Color(0xFF9333EA);
  static const Color indigo = Color(0xFF6366F1);
  static const Color indigoDeep = Color(0xFF4F46E5);
  static const Color violetRoyal = Color(0xFF6D28D9);
  static const Color violetSoft = Color(0xFFA78BFA);
  static const Color violetPale = Color(0xFFD6B8FF);
  static const Color violetNeon = Color(0xFF9C4DFF);
  static const Color violetBright = Color(0xFF8E5CF7);
  static const Color violetDark = Color(0xFF5B32C4);
  static const Color violetInk = Color(0xFF4C1D95);
  static const Color pinkAccent = Color(0xFFEC4899);
  static const Color pinkLight = Color(0xFFF472B6);
  static const Color indigoSoft = Color(0xFF7567F8);
  static const Color blue = Color(0xFF3B82F6);
  static const Color blueDeep = Color(0xFF1D4ED8);
  static const Color blueMid = Color(0xFF1E88E5);
  static const Color telegramBlue = Color(0xFF229ED9);
  static const Color messengerBlue = Color(0xFF0084FF);
  static const Color blueMaterial = Color(0xFF2196F3);
  static const Color deepPurple = Color(0xFF673AB7);
  static const Color deepPurpleAccent = Color(0xFF7C4DFF);
  static const Color slateGrey = Color(0xFF94A3B8);

  // ---- Ink / text tokens (m26) ----
  static const Color inkOnDark = Color(0xFFFFFFFF);
  static const Color inkOnDark70 = Color(0xB3FFFFFF);
  static const Color inkOnDark60 = Color(0x99FFFFFF);
  static const Color inkOnDark24 = Color(0x3DFFFFFF);
  static const Color inkBlack = Color(0xFF000000);
  static const Color inkOnLight87 = Color(0xDE000000);
  static const Color inkOnLight54 = Color(0x8A000000);
  static const Color inkOnLight45 = Color(0x73000000);
  static const Color inkOnLight26 = Color(0x42000000);
  static const Color inkLight = Color(0xFF172033);
  static const Color neutralGrey = Color(0xFF9E9E9E);
  static const Color muted = Color(0xFF6B7280);

  // ---- Shared surfaces ----
  static const Color scaffoldDark = Color(0xFF090A10);
  static const Color loginBg = Color(0xFF040307);
  static const Color scaffoldLight = Color(0xFFF5F8FB);
  static const Color bgDark = Color(0xFF090810);
  static const Color bgLight = Color(0xFFF4F5F9);
  static const Color boardBg = Color(0xFF101526);
  static const Color boardAppBar = Color(0xFF171D32);
  static const Color panelDark = Color(0xFF161224);
  static const Color panelPurple = Color(0xFF3B1E54);
  static const Color panelDeep = Color(0xFF201A33);
  static const Color surfaceDark = Color(0xFF1E1B2E);
  static const Color bgDeep = Color(0xFF171320);
  static const Color chatBgLight = Color(0xFFF1F3FA);

  // ---- m27: the theme file's own unnamed colours, named ----
  static const Color cardGradientStart = Color(0xFF151134);
  static const Color cardGradientEnd = Color(0xFF0B0A1C);
  static const Color tealGradientDark = Color(0xFF0D2A38);
  static const Color violetGradientDark = Color(0xFF1A1140);
  static const Color cardGradientLightStart = Color(0xFFFFFFFF);
  static const Color cardGradientLightEnd = Color(0xFFF2F4FF);
  static const Color violetTint = Color(0xFFF2EDFF);
  static const Color cyanTint = Color(0xFFE6FBFF);
  static const Color track = Color(0xFF1F1B3A);
  static const Color onAccentDark = Color(0xFF04121A);

  // ---- Radius tokens (m24) ----
  static const double rSm = 12;
  static const double rMd = 16;
  static const double rLg = 20;
  static const double rXl = 24;

  // ---- Typography (M26): Cairo, an Arabic-friendly OFL font ----
  static const String fontFamily = 'Cairo';

  /// Type scale. Colours come from the caller (or the theme's textTheme);
  /// these styles only fix family, size and weight.
  static const TextStyle titleStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w800,
  );
  static const TextStyle titleSmallStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 19,
    fontWeight: FontWeight.w700,
  );
  static const TextStyle bodyStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle bodySmallStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 13,
    fontWeight: FontWeight.w500,
  );
  static const TextStyle captionStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 12,
    fontWeight: FontWeight.w600,
  );
  static const TextStyle labelStyle = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    fontWeight: FontWeight.w700,
  );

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

  /// Primary text colour for the mode (replaces `isDark ? white : ink`).
  static Color ink(bool isDark) => isDark ? inkOnDark : inkLight;

  /// Secondary text colour for the mode.
  static Color mutedFor(bool isDark) => isDark ? inkOnDark60 : inkOnLight54;

  /// Scaffold background for the mode.
  static Color scaffoldFor(bool isDark) =>
      isDark ? scaffoldDark : scaffoldLight;

  /// App background (bgDark/bgLight pair) for the mode.
  static Color backgroundFor(bool isDark) => isDark ? bgDark : bgLight;

  /// Semantic colours, one per mode (M25).
  static Color successFor(bool isDark) => isDark ? success : successDeep;
  static Color warningFor(bool isDark) => isDark ? warning : goldBrown;
  static Color errorFor(bool isDark) => isDark ? error : errorDeep;
  static Color goldFor(bool isDark) => isDark ? gold : goldDark;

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
  static List<BoxShadow> glow(
    Color color, {
    double alpha = 0.30,
    double blur = 24,
  }) {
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
    double radius = rXl,
    Color? accentColor,
  }) {
    final glowColor = accentColor ?? (isDark ? cyan : glassViolet);
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? const [cardGradientStart, cardGradientEnd]
            : const [cardGradientLightStart, cardGradientLightEnd],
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
      colors: isDark ? const [cyan, violet] : const [glassViolet, glassCyan],
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
    );
  }

  static ThemeData get dark {
    final base = ThemeData(
      brightness: Brightness.dark,
      useMaterial3: true,
      fontFamily: fontFamily,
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
          borderRadius: BorderRadius.circular(rLg),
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
      fontFamily: fontFamily,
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
          borderRadius: BorderRadius.circular(rLg),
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
    this.radius = KivooTheme.rXl,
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
    final muted = isDark ? Colors.white60 : KivooTheme.muted;
    final clamped = progress.clamp(0.0, 1.0);

    return KivooCard(
      isDark: isDark,
      radius: KivooTheme.rXl,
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
                  color: KivooTheme.amber.withValues(
                    alpha: isDark ? 0.16 : 0.18,
                  ),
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
                            : KivooTheme.track.withValues(alpha: 0.08),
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
                        color: isDark ? KivooTheme.onAccentDark : Colors.white,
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

/// Spacing scale (m25). Prefer these over ad-hoc SizedBox/EdgeInsets values.
class KivooSpacing {
  KivooSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
}

/// Tile Match desert/wood art palette. Values are the exact literals the
/// Tile Match screen used before; they live here so the art can be retuned
/// in one place.
class TileMatchPalette {
  TileMatchPalette._();

  /// Tile text ink for the mode (light-mode ink is the desert brown).
  static Color inkFor(bool isDark) => isDark ? KivooTheme.inkOnDark : ink;
  static Color inkSoftFor(bool isDark) => isDark ? KivooTheme.inkOnDark70 : ink;

  static const Color sand = Color(0xFFF3DFAE);
  static const Color sandDeep = Color(0xFFE9CD93);
  static const Color woodMid = Color(0xFF9C5E28);
  static const Color woodDark = Color(0xFF6E3B17);
  static const Color woodBorder = Color(0xFF5E3313);
  static const Color woodText = Color(0xFF5B3A16);
  static const Color ink = Color(0xFF3E2A15);
  static const Color teamGreen = Color(0xFF4E9B47);
  static const Color enemyRed = Color(0xFFC0533F);
  static const Color woodDeep = Color(0xFF4A2A10);
  static const Color woodDeepest = Color(0xFF3A1F0B);
  static const Color overlayDarkStart = Color(0xFF3A2C1E);
  static const Color overlayDarkEnd = Color(0xFF2B2118);
  static const Color overlayLightStart = Color(0xFFFFFDF5);
  static const Color overlayLightEnd = Color(0xFFF3E5C5);
  static const Color overlayCream = Color(0xFFF3E3C0);
  static const Color overlayText = Color(0xFF6B5233);
  static const Color boardDarkStart = Color(0xFF3B2B1D);
  static const Color boardDarkEnd = Color(0xFF241811);
  static const Color tileFaceLight = Color(0xFFF9EBC6);
  static const Color tileCreamStart = Color(0xFFFFF7E6);
  static const Color tileCreamEnd = Color(0xFFEAD9B8);
  static const Color tileGoldStart = Color(0xFFFFE9A8);
  static const Color tileGoldEnd = Color(0xFFF5C95C);
  static const Color blueTileStart = Color(0xFF4A7DD6);
  static const Color blueTileEnd = Color(0xFF2E5BB8);
  static const Color brownTileStart = Color(0xFF8B5A2B);
  static const Color brownTileEnd = Color(0xFF6E451F);
  static const Color creamTileStart = Color(0xFFFFF3C4);
  static const Color creamTileEnd = Color(0xFFF5DF9E);
  static const Color navyTileStart = Color(0xFF24448A);
  static const Color navyTileEnd = Color(0xFF1B356B);
  static const Color navyTileDeep = Color(0xFF15264D);
  static const Color woodTileStart = Color(0xFFC08047);
  static const Color woodTileEnd = Color(0xFF7E4519);
  static const Color tileBorderGold = Color(0xFFD9A668);
  static const Color tileHighlight = Color(0xFFFFF3DC);
  static const Color tileEdgeBrown = Color(0xFF8A6A42);
  static const Color starBronze = Color(0xFF8A5A00);
  static const Color greenTileStart = Color(0xFF66BB6A);
  static const Color greenTileEnd = Color(0xFF388E3C);
  static const Color greenTileBorder = Color(0xFF2E7D32);
  static const Color bronzeTileStart = Color(0xFFB9763C);
  static const Color bronzeTileEnd = Color(0xFF8A4E20);
  static const Color rulesGold = Color(0xFFE9A23B);
  static const Color desertLight = Color(0xFFD9C29A);
  static const Color palmShadowDark = Color(0x77B89A63);
  static const Color shadowBlack = Color(0x99000000);
  static const Color duneDarkA = Color(0xFF5B432A);
  static const Color duneDarkB = Color(0xFF4A3520);
  static const Color duneDarkC = Color(0xFF3A2918);
  static const Color duneLightA = Color(0xFFF0D6A0);
  static const Color duneLightB = Color(0xFFE7C88C);
  static const Color duneLightC = Color(0xFFDEB87E);
  static const Color groundDark = Color(0xFF2E2013);
  static const Color groundLight = Color(0x59B89A63);
  static const Color moteGold = Color(0xFFFFE08A);
  static const Color sandstoneStart = Color(0xFFD9B27C);
  static const Color sandstoneEnd = Color(0xFFA9783F);
  static const Color paperWhite = Color(0xFFFFFFFA);
  static const Color paperCream = Color(0xFFF6E8C8);
  static const Color paperSand = Color(0xFFE9D3A6);
  static const Color tileEdge = Color(0xFFC9A66F);
  static const Color textShadow = Color(0x33000000);
  static const Color whiteShadow = Color(0x40FFFFFF);
  static const Color goldGlow = Color(0x99FFD34D);
  static const Color mintGlowStart = Color(0x80FFE9A8);
  static const Color mintGlowMid = Color(0x55FFE9A8);
  static const Color mintGlowEnd = Color(0x00FFE9A8);
  static const Color mintGlowPaint = Color(0xAAFFF1C4);
  static const Color confettiGold = Color(0xFFFFE27A);
  static const Color confettiOrange = Color(0xFFFF9F43);
}

/// Voice-room palette: panels, docks, waves and speaking states.
class VoicePalette {
  VoicePalette._();
  static const Color panel = Color(0xFF151923);
  static const Color panelAlt = Color(0xFF141824);
  static const Color tealDeep = Color(0xFF173F4C);
  static const Color cardTeal = Color(0xFF274B63);
  static const Color dockStart = Color(0xFF070A12);
  static const Color dockMid = Color(0xFF102B38);
  static const Color dockEnd = Color(0xFF241733);
  static const Color dockLightStart = Color(0xFFF4FBFC);
  static const Color dockLightMid = Color(0xFFE7F4F7);
  static const Color dockLightEnd = Color(0xFFF5EEFB);
  static const Color bubbleDark = Color(0xFF172B3A);
  static const Color cardDark = Color(0xFF1A1F2B);
  static const Color overlayDark = Color(0xFF171921);
  static const Color waveStart = Color(0xFF3B2361);
  static const Color waveEnd = Color(0xFF183D4A);
  static const Color waveLavender = Color(0xFFB68CFF);
  static const Color speakingPurple = Color(0xFFB66DFF);
  static const Color headerDark = Color(0xFF111B25);
}

/// UNO table / card palette.
class UnoPalette {
  UnoPalette._();
  static const Color bgEnd = Color(0xFF101426);
  static const Color bgLightStart = Color(0xFFF7F5FF);
  static const Color bgLightEnd = Color(0xFFF6F1E8);
  static const Color zincStart = Color(0xFF3F3F46);
  static const Color zincEnd = Color(0xFF27272A);
  static const Color tableStart = Color(0xFF13111E);
  static const Color feltStart = Color(0xFF0B0F1A);
  static const Color feltMid = Color(0xFF14142A);
  static const Color feltEnd = Color(0xFF1A1230);
  static const Color lightA = Color(0xFFF6F4FF);
  static const Color lightB = Color(0xFFF1F4FF);
  static const Color lightC = Color(0xFFFBEFE3);
  static const Color seatA = Color(0xFF191B2C);
  static const Color seatB = Color(0xFF24153A);
  static const Color seatC = Color(0xFF1A1B2A);
  static const Color seatLight = Color(0xFFF5E7FF);
  static const Color pileStart = Color(0xFF181A2B);
  static const Color pileEnd = Color(0xFF232844);
  static const Color pileLight = Color(0xFFF6E9FF);
  static const Color bar = Color(0xFF121629);
}

/// Chess board palette (Cburnett piece art lives in assets/chess/).
class ChessPalette {
  ChessPalette._();
  static const Color lightSquare = Color(0xFFE8D9B9);
  static const Color darkSquare = Color(0xFF6C8468);
}

/// Ludo board palette — neon dark glass, matching the rest of the app.
/// The board used to be a flat light slab (boardLight) that ignored the
/// theme; it now renders dark with deep colour gradients.
class LudoPalette {
  LudoPalette._();
  static const Color boardLight = Color(0xFFF8FAFC);
  static const Color boardText = Color(0xFF1E293B);
  static const Color boardDarkTop = Color(0xFF1D2342);
  static const Color boardDarkBottom = Color(0xFF12162B);
  static const Color trackDark = Color(0xFF262C4E);
  static const Color trackLine = Color(0xFF3D4468);
  static const Color yardInner = Color(0xFF0E1226);
  static const Color star = Color(0xFFFACC15);
}

/// Chat bubble palette.
class ChatPalette {
  ChatPalette._();
  static const Color bubbleEnd = Color(0xFF6D3BD6);
  static const Color bubbleText = Color(0xFF17251A);
}
