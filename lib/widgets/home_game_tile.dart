import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';

/// One game tile on the home screen: icon, name and the online dot.
/// Extracted from main.dart (M28); the "online" label comes from the caller
/// so this widget stays independent of the home screen's localizations.
class SquareGameItem extends StatelessWidget {
  const SquareGameItem(
    this.name,
    this.icon,
    this.color,
    this.isDarkMode, {
    super.key,
    this.onTap,
    this.boxSize = 70,
    this.iconSize = 32,
    this.iconKey,
    required this.onlineLabel,
  });

  final String name;
  final IconData icon;
  final Color color;
  final bool isDarkMode;
  final VoidCallback? onTap;
  final double boxSize;
  final double iconSize;
  final String? iconKey;
  final String onlineLabel;

  @override
  Widget build(BuildContext context) {
final tile = Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    KivooCard(
      isDark: isDarkMode,
      radius: 20,
      padding: EdgeInsets.zero,
      child: Container(
        width: boxSize,
        height: boxSize,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            // BUG 20b (2026-12-05): the tiles were overdone — loud tint
            // plus a hard glow. Softer tint, thin border, faint glow.
            colors: [
              color.withValues(alpha: isDarkMode ? 0.16 : 0.09),
              color.withValues(alpha: isDarkMode ? 0.06 : 0.03),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: color.withValues(alpha: isDarkMode ? 0.22 : 0.16),
          ),
          boxShadow: isDarkMode
              ? KivooTheme.glow(color, alpha: 0.16, blur: 10)
              : null,
        ),
        child: Center(
          child: iconKey == null
              ? Icon(icon, color: color, size: iconSize)
              : Image.asset(
                  'assets/icons/$iconKey.webp',
                  width: boxSize * 0.82,
                  height: boxSize * 0.82,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                ),
        ),
      ),
    ),
    const SizedBox(height: 8),
    SizedBox(
      width: boxSize,
      child: Text(
        name,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: isDarkMode ? Colors.white : Colors.black87,
          fontSize: boxSize < 62 ? 11 : 12,
          fontWeight: FontWeight.bold,
        ),
      ),
    ),
    const SizedBox(height: 2),
    Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            color: Colors.greenAccent,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          onlineLabel,
          style: TextStyle(
            color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
            fontSize: 9,
          ),
        ),
      ],
    ),
  ],
);

return Material(
  color: Colors.transparent,
  child: InkWell(
    onTap: onTap == null
        ? null
        : () {
            SoundManager.playClick();
            onTap!();
          },
    borderRadius: BorderRadius.circular(20),
    child: tile,
  ),
);
  }
}
