import 'package:flutter/material.dart';

import '../config/app_theme.dart';

/// Shared chrome for the stage-3 online screens: the "live vs offline
/// preview" banner and small section helpers, so every screen labels its
/// data source the same honest way.
class PoolOfflineBanner extends StatelessWidget {
  const PoolOfflineBanner({super.key, this.online = false});

  final bool online;

  @override
  Widget build(BuildContext context) {
    if (online) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: KivooTheme.amber.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: KivooTheme.amber.withValues(alpha: 0.4)),
      ),
      // Arabic, like the rest of the screen: an English sentence inside an
      // Arabic row read right-to-left, with its full stop at the front.
      child: const Row(
        children: [
          Icon(Icons.cloud_off_rounded, color: KivooTheme.amber, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'معاينة أوفلاين — اتصل بالسيرفر تشوف اللاعبين والأحداث والأندية.',
              style: TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small "LIVE — data from connected players" chip shown when the
/// screen really is showing server data.
class PoolLiveChip extends StatelessWidget {
  const PoolLiveChip({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF22C55E).withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: const Color(0xFF22C55E).withValues(alpha: 0.5),
        ),
      ),
      child: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.fiber_manual_record, color: Color(0xFF22C55E), size: 9),
          SizedBox(width: 4),
          Text(
            'LIVE',
            style: TextStyle(
              color: Color(0xFF4ADE80),
              fontSize: 11,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class PoolSectionTitle extends StatelessWidget {
  const PoolSectionTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 16,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

/// A glassy card used across the online screens.
class PoolGlassCard extends StatelessWidget {
  const PoolGlassCard({super.key, required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: child,
    );
    if (onTap == null) return card;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: card,
    );
  }
}

/// Coins pill, same shape as the hub's.
class PoolCoinsPill extends StatelessWidget {
  const PoolCoinsPill({super.key, required this.amount});

  final int amount;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: KivooTheme.goldCoin.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🪙', style: TextStyle(fontSize: 13)),
          const SizedBox(width: 4),
          Text(
            '$amount',
            style: const TextStyle(
              color: KivooTheme.goldCoin,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
        ],
      ),
    );
  }
}
