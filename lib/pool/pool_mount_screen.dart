import 'package:flutter/material.dart';

/// The hub exactly as the reference art draws it. The header band and the
/// bottom bar are drawn at their reference proportions; the wall and felt
/// band between them takes the whole difference between the reference
/// aspect and the phone's. The four mode cards are real: cut from the art
/// at their reference size and laid in a horizontal carousel at their
/// reference positions, so they never stretch with the band and the row is
/// the one thing that moves.
class PoolMountScreen extends StatelessWidget {
  const PoolMountScreen({super.key});

  // Reference: 1600x695, sliced at row 156 (header) and row 543 (bar).
  static const double _refW = 1600;
  static const double _headerH = 156;
  static const double _barH = 152;

  // The card row, measured off the reference.
  static const double _rowTop = 240;
  static const double _rowH = 220;
  static const double _rowLeft = 245;
  static const List<double> _cardW = <double>[312, 319, 314, 328];
  static const List<double> _gap = <double>[30, 31, 35];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final double w = box.maxWidth;
        final double s = w / _refW;
        final double header = _headerH * s;
        final double bar = _barH * s;
        final double felt = (box.maxHeight - header - bar).clamp(0.0, 1e6);
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Column(
              children: <Widget>[
                Image.asset(
                  'assets/hub/mount_header.png',
                  width: w,
                  height: header,
                  fit: BoxFit.fill,
                ),
                Image.asset(
                  'assets/hub/mount_mid_bg.png',
                  width: w,
                  height: felt,
                  fit: BoxFit.fill,
                ),
                Image.asset(
                  'assets/hub/mount_bar.png',
                  width: w,
                  height: bar,
                  fit: BoxFit.fill,
                ),
              ],
            ),
            Positioned(
              top: _rowTop * s,
              height: _rowH * s,
              left: 0,
              right: 0,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Padding(
                  padding: EdgeInsets.only(left: _rowLeft * s, right: 140 * s),
                  child: Row(
                    children: <Widget>[
                      for (int i = 0; i < _cardW.length; i++) ...<Widget>[
                        if (i > 0) SizedBox(width: _gap[i - 1] * s),
                        Image.asset(
                          'assets/hub/mount_card_${i + 1}.png',
                          width: _cardW[i] * s,
                          height: _rowH * s,
                          fit: BoxFit.fill,
                        ),
                      ],
                    ],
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
