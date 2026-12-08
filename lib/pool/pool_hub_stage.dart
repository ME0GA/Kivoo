import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

/// The hub built as real widgets. The ornament is the reference's own art,
/// cut whole at its native size and placed at its measured box; only the
/// words, the numbers and the interaction are ours.
class PoolHubStage extends StatelessWidget {
  const PoolHubStage({super.key});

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
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFF120C08)),
            art('hdr_plate', 193, 57, 1325, 94),
            art('hdr_coin', 772, 84, 154, 54),
            art('hdr_season', 948, 84, 204, 54),
            art('hdr_event', 1170, 84, 122, 54),
            art('hdr_claim', 1300, 84, 148, 54),
            art('hdr_crest', 228, 45, 124, 127),
            _t(s, 392, 80, 40, 'Kivoo Pool', const Color(0xFFE3C286)),
            _t(s, 838, 99, 18, '12,450', const Color(0xFFE9D3A2)),
            _t(s, 1038, 89, 10, 'SEASON 3', const Color(0xFF9DBB8A)),
            _t(s, 1038, 106, 13, 'CUE MASTERS', const Color(0xFFE3C286)),
            _t(s, 1192, 90, 7, 'EVENT ENDS', const Color(0xFFCDB489)),
            _t(s, 1192, 107, 12, '03:12:44', const Color(0xFFF0DCB4)),
            _t(s, 1322, 90, 7, 'CLAIM BONUS', const Color(0xFFCDB489)),
            _t(s, 1322, 107, 12, '01:22:00', const Color(0xFFF0DCB4)),
          ],
        );
      },
    );
  }

  Widget _t(double s, double x, double y, double size, String text, Color c) {
    return Positioned(
      left: x * s,
      top: y * s,
      child: Text(
        text,
        style: TextStyle(
          fontFamily: 'Cinzel',
          fontSize: size * s,
          height: 1.0,
          color: c,
          fontVariations: const <FontVariation>[FontVariation('wght', 700)],
        ),
      ),
    );
  }
}
