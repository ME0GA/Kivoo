import 'package:flutter/material.dart';

/// KIVOO_SPEED (K10): skeleton placeholders for the loading states of the
/// home feed, messages, notifications and leaderboard. No new dependency —
/// a plain pulsing container in theme-aware colours. These replace the bare
/// spinners so the screen keeps its shape while data loads.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    this.width,
    this.height = 14,
    this.radius = 8,
    this.color,
  });

  final double? width;
  final double height;
  final double radius;
  final Color? color;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base =
        widget.color ??
        (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.08));
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Opacity(
          opacity: 0.45 + 0.55 * _controller.value,
          child: child,
        );
      },
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(widget.radius),
        ),
      ),
    );
  }
}

/// One skeleton list row: a round avatar block plus two text lines, matching
/// the chat / notification / leaderboard row shape.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({super.key, this.showAvatar = true});

  final bool showAvatar;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showAvatar) ...<Widget>[
          const SkeletonBox(width: 40, height: 40, radius: 12),
          const SizedBox(width: 12),
        ],
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SkeletonBox(width: 140, height: 13),
              SizedBox(height: 8),
              SkeletonBox(height: 11),
            ],
          ),
        ),
      ],
    );
  }
}

/// A short vertical list of skeleton rows, for list screens while their
/// first page loads. [rows] defaults to 6.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 6, this.showAvatar = true});

  final int rows;
  final bool showAvatar;

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      physics: const NeverScrollableScrollPhysics(),
      shrinkWrap: true,
      itemCount: rows,
      separatorBuilder: (context, index) => const SizedBox(height: 14),
      itemBuilder: (context, index) =>
          SkeletonRow(showAvatar: showAvatar),
    );
  }
}
