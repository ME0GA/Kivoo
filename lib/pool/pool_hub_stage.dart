import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

/// The hub built as real widgets. The reference supplies texture only:
/// every panel is a nine-slice of the carved wood and brass cut from it,
/// and every word is live text set in Cinzel.
class PoolHubStage extends StatelessWidget {
  const PoolHubStage({super.key, this.width = 1600});

  final double width;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final double s = box.maxWidth / width;
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFF120C08)),
            Positioned(
              left: 210 * s,
              top: 55 * s,
              width: 1260 * s,
              height: 115 * s,
              child: _Header(s: s),
            ),
          ],
        );
      },
    );
  }
}

TextStyle _display(double size, Color color) => TextStyle(
      fontFamily: 'Cinzel',
      fontSize: size,
      height: 1.0,
      color: color,
      fontVariations: const <FontVariation>[FontVariation('wght', 700)],
    );

class _Header extends StatelessWidget {
  const _Header({required this.s});

  final double s;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        // The plate itself: carved wood inside a brass line.
        Positioned.fill(
          left: 34 * s,
          child: Container(
            decoration: BoxDecoration(
              image: const DecorationImage(
                image: AssetImage('assets/hub/tex_wood.png'),
                repeat: ImageRepeat.repeat,
                fit: BoxFit.none,
              ),
              borderRadius: BorderRadius.circular(6 * s),
              border: Border.all(color: const Color(0xFFB98F4E), width: 2 * s),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: const Color(0xCC000000),
                  blurRadius: 18 * s,
                  offset: Offset(0, 4 * s),
                ),
              ],
            ),
          ),
        ),
        // The crest, half over the plate's left edge, as the art has it.
        Positioned(
          left: 0,
          top: -18 * s,
          width: 124 * s,
          height: 127 * s,
          child: Image.asset('assets/hub/mount_crest.png', fit: BoxFit.contain),
        ),
        Positioned(
          left: 175 * s,
          top: 0,
          bottom: 0,
          right: 0,
          child: Row(
            children: <Widget>[
              Text('Kivoo Pool', style: _display(48 * s, const Color(0xFFE8C98C))),
              const Spacer(),
              _Plate(
                s: s,
                width: 152 * s,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    _Coin(size: 26 * s),
                    SizedBox(width: 8 * s),
                    Text('12,450', style: _display(24 * s, const Color(0xFFE8C98C))),
                  ],
                ),
              ),
              SizedBox(width: 14 * s),
              _Plate(
                s: s,
                width: 200 * s,
                child: Row(
                  children: <Widget>[
                    Icon(Icons.emoji_events_outlined,
                        size: 26 * s, color: const Color(0xFF9BC08A)),
                    SizedBox(width: 8 * s),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('SEASON 3',
                            style: _display(15 * s, const Color(0xFF9BC08A))),
                        SizedBox(height: 3 * s),
                        Text('CUE MASTERS',
                            style: _display(18 * s, const Color(0xFFE8C98C))),
                      ],
                    ),
                  ],
                ),
              ),
              SizedBox(width: 14 * s),
              _Plate(
                s: s,
                width: 140 * s,
                child: _Timer(
                  s: s,
                  icon: Icons.schedule,
                  label: 'EVENT ENDS',
                  value: '03:12:44',
                ),
              ),
              SizedBox(width: 14 * s),
              _Plate(
                s: s,
                width: 140 * s,
                child: _Timer(
                  s: s,
                  icon: Icons.hourglass_bottom,
                  label: 'CLAIM BONUS',
                  value: '01:22:00',
                ),
              ),
              SizedBox(width: 10 * s),
            ],
          ),
        ),
      ],
    );
  }
}

class _Plate extends StatelessWidget {
  const _Plate({required this.s, required this.width, required this.child});

  final double s;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 46 * s,
      padding: EdgeInsets.symmetric(horizontal: 10 * s),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1109),
        borderRadius: BorderRadius.circular(23 * s),
        border: Border.all(color: const Color(0xFF8E6C3C), width: 1.5 * s),
        boxShadow: <BoxShadow>[
          BoxShadow(color: const Color(0x88000000), blurRadius: 6 * s),
        ],
      ),
      child: child,
    );
  }
}

class _Timer extends StatelessWidget {
  const _Timer({
    required this.s,
    required this.icon,
    required this.label,
    required this.value,
  });

  final double s;
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, size: 20 * s, color: const Color(0xFFD9BE8A)),
        SizedBox(width: 6 * s),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(label, style: _display(9 * s, const Color(0xFFCFB486))),
            SizedBox(height: 3 * s),
            Text(value, style: _display(15 * s, const Color(0xFFF0DCB4))),
          ],
        ),
      ],
    );
  }
}

class _Coin extends StatelessWidget {
  const _Coin({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: <Color>[Color(0xFFF2D489), Color(0xFFB8862F)],
        ),
      ),
      child: Center(
        child: Text(
          'S',
          style: TextStyle(
            fontSize: size * 0.6,
            height: 1.0,
            fontWeight: FontWeight.w900,
            color: const Color(0xFF4A3208),
          ),
        ),
      ),
    );
  }
}
