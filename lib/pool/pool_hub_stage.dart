import 'package:flutter/material.dart';

/// The hub built as real widgets. Static words are the reference's own art,
/// kept whole; only the values that change are drawn live.
class PoolHubStage extends StatelessWidget {
  const PoolHubStage({super.key, this.stage = 2});

  final int stage;

  static const double _refW = 1600;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final double s = box.maxWidth / _refW;
        Widget art(String name, double x, double y, double w, double h) =>
            Positioned(
              left: x * s,
              top: y * s,
              width: w * s,
              height: h * s,
              child: Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
            );
        return Material(
          color: const Color(0xFF120C08),
          child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFF120C08)),
            art('hdr_plate', 193, 57, 1325, 94),
            art('hdr_crest', 228, 45, 124, 127),
            if (stage >= 2) _Rail(s: s, art: art),
          ],
          ),
        );
      },
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.s, required this.art});

  final double s;
  final Widget Function(String, double, double, double, double) art;

  static const List<String> _names = <String>[
    'Home',
    'Cues',
    'Ranks',
    'Stats',
    'Settings',
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        art('rail_bg', 128, 60, 62, 540),
        for (int i = 0; i < 5; i++)
          Positioned(
            left: 136 * s,
            top: (183 + 70 * i - 27) * s,
            width: 48 * s,
            height: 54 * s,
            child: Semantics(
              label: _names[i],
              button: true,
              child: InkWell(
                onTap: () {},
                child: Image.asset(
                  'assets/hub/rail_tile_${i + 1}.png',
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
