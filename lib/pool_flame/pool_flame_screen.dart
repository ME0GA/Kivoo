// The screen that hosts the Flame edition of pool.
//
// It is deliberately self-contained: one GameWidget, a back arrow and a
// label. It reads nothing from the Kivoo pool hub and changes nothing there,
// so it can be opened from anywhere without touching the working game.

import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import 'pool_flame_art.dart' show poolFlameFont;
import 'pool_flame_game.dart';

class PoolFlameScreen extends StatefulWidget {
  const PoolFlameScreen({super.key});

  @override
  State<PoolFlameScreen> createState() => _PoolFlameScreenState();
}

class _PoolFlameScreenState extends State<PoolFlameScreen> {
  late final PoolFlameGame _game = PoolFlameGame();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07060C),
      body: Stack(
        // Stack sizes itself to its largest non-positioned child (the header
        // row), so without this the game would fill only that strip instead of
        // the window.
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(
            child: GameWidget<PoolFlameGame>(
              game: _game,
              loadingBuilder: (BuildContext context) => const Center(
                child: CircularProgressIndicator(),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: <Widget>[
                  _RoundButton(
                    icon: Icons.arrow_back_ios_new_rounded,
                    onTap: () => Navigator.of(context).maybePop(),
                  ),
                  const SizedBox(width: 10),
                  const Text(
                    'POOL - FLAME',
                    style: TextStyle(
                      fontFamily: poolFlameFont,
                      color: Color(0xCCF5F1E6),
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.6,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC0B0B12),
      shape: const CircleBorder(
        side: BorderSide(color: Color(0x33FFFFFF)),
      ),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 38,
          height: 38,
          child: Icon(icon, size: 17, color: const Color(0xFFF5F1E6)),
        ),
      ),
    );
  }
}
