import 'package:flutter/material.dart';
import '../config/app_theme.dart';

class KivooQuickGameItem {
  const KivooQuickGameItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.iconKey,
    required this.badge,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final String iconKey;
  final String badge;
}

/// Luxury glassmorphic game cards grid for the Home Hub in Kivoo's palette.
class KivooHomeGamesGrid extends StatelessWidget {
  const KivooHomeGamesGrid({
    super.key,
    required this.isDarkMode,
    required this.items,
    required this.onSelectGame,
  });

  final bool isDarkMode;
  final List<KivooQuickGameItem> items;
  final ValueChanged<String> onSelectGame;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 600 ? 3 : 2;
        const spacing = 12.0;
        final cardWidth =
            (constraints.maxWidth - spacing * (cols - 1)) / cols;

        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final item in items)
              SizedBox(
                width: cardWidth,
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => onSelectGame(item.id),
                    borderRadius: BorderRadius.circular(20),
                    child: Ink(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: isDarkMode
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  KivooTheme.neonSurface,
                                  KivooTheme.neonBg.withValues(alpha: 0.92),
                                ],
                              )
                            : const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Colors.white, Color(0xFFF5F3FF)],
                              ),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: item.accent.withValues(
                            alpha: isDarkMode ? 0.42 : 0.28,
                          ),
                          width: 1.3,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: item.accent.withValues(
                              alpha: isDarkMode ? 0.14 : 0.08,
                            ),
                            blurRadius: 14,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(13),
                                  color: item.accent.withValues(alpha: 0.18),
                                  border: Border.all(
                                    color: item.accent.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Icon(
                                  item.icon,
                                  color: isDarkMode
                                      ? Colors.white
                                      : item.accent,
                                  size: 22,
                                ),
                              ),
                              const Spacer(),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: item.accent.withValues(alpha: 0.16),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  item.badge,
                                  style: TextStyle(
                                    color: isDarkMode
                                        ? KivooTheme.cyanPale
                                        : item.accent,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDarkMode
                                  ? Colors.white
                                  : KivooTheme.inkLight,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            item.subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: isDarkMode
                                  ? Colors.white60
                                  : KivooTheme.muted,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
