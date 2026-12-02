import 'package:flutter/material.dart';

/// Tile Match icon art.
///
/// The art is Twemoji, licensed CC-BY 4.0, bundled as small PNGs under
/// assets/icons/ and drawn with [Image.asset]. The images decode once at a
/// fixed pixel size and stay in Flutter's image cache, so a full board costs
/// nothing per frame compared with a custom painter per tile.
///
/// Credit: "Twemoji" by X contributors, CC-BY 4.0.
/// https://github.com/jdecked/twemoji
const List<String> kTileIconSymbols = <String>[
  '🥕',
  '🧀',
  '🥛',
  '🍰',
  '☕',
  '🍩',
  '🍄',
  '🍅',
  '🥑',
  '🌽',
  '🍋',
  '🍓',
  '🧺',
  '🪔',
  '🧦',
  '🥩',
];

/// Symbol to asset file name (Twemoji codepoint file names).
const Map<String, String> kTileIconCodes = <String, String>{
  '🥕': '1f955',
  '🧀': '1f9c0',
  '🥛': '1f95b',
  '🍰': '1f370',
  '☕': '2615',
  '🍩': '1f369',
  '🍄': '1f344',
  '🍅': '1f345',
  '🥑': '1f951',
  '🌽': '1f33d',
  '🍋': '1f34b',
  '🍓': '1f353',
  '🧺': '1f9fa',
  '🪔': '1fa94',
  '🧦': '1f9e6',
  '🥩': '1f969',
};

int tileIconIndex(String symbol) => kTileIconSymbols.indexOf(symbol);

/// One icon, drawn from the bundled art.
class TileIcon extends StatelessWidget {
  const TileIcon({
    super.key,
    required this.symbol,
    required this.size,
    this.dim = false,
  });

  final String symbol;
  final double size;

  /// Tints the art down so a buried tile still shows its shape.
  final bool dim;

  @override
  Widget build(BuildContext context) {
    final String? code = kTileIconCodes[symbol];
    if (code == null) {
      return SizedBox(
        width: size,
        height: size,
        child: FittedBox(
          fit: BoxFit.contain,
          child: Text(symbol, style: TextStyle(fontSize: size)),
        ),
      );
    }
    final int px = (size * 2).round().clamp(16, 192);
    return Image.asset(
      'assets/icons/$code.png',
      width: size,
      height: size,
      cacheWidth: px,
      filterQuality: FilterQuality.medium,
      color: dim ? const Color(0xFF6E68A0) : null,
      colorBlendMode: dim ? BlendMode.modulate : null,
    );
  }
}
