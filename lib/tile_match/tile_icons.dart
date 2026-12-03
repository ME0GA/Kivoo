import 'package:flutter/material.dart';

/// Tile Match icon art: bundled 3D renders (see tile_library.dart).
///
/// TileIcon renders the `asset:` art for a symbol. Anything else draws an
/// empty face. The old painted vector set was removed (cleanup 2026-12-03).
class TileIcon extends StatelessWidget {
  const TileIcon({
    super.key,
    required this.symbol,
    required this.size,
    this.dim = false,
  });

  final String symbol;
  final double size;
  final bool dim;

  @override
  Widget build(BuildContext context) {
    // Bundled 3D art: decoded once per file and cached by the image cache, so a
    // full board costs nothing per frame.
    if (symbol.startsWith('asset:')) {
      final Widget art = Image.asset(
        symbol.substring(6),
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
      );
      if (!dim) return SizedBox(width: size, height: size, child: art);
      // Buried tiles keep their art and are dimmed as a whole, never blanked.
      return SizedBox(
        width: size,
        height: size,
        child: ColorFiltered(
          colorFilter: const ColorFilter.mode(
            Color(0x5A000000),
            BlendMode.srcATop,
          ),
          child: art,
        ),
      );
    }
    // Non-asset symbols have no art anymore (the painted vector set was
    // removed); they render as an empty face, as before.
    return SizedBox(width: size, height: size);
  }
}
