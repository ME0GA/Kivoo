import 'dart:math';

/// Pure Domino (block, double-six) rules — no Flutter imports, so this file
/// is unit-testable on its own. The server (Mega_Server/partyGames.js)
/// implements the same rules authoritatively; the client only renders state
/// and sends intents, and uses these helpers for local display math (legal
/// moves, pip counts) — never to decide an outcome.
class DominoTile {
  const DominoTile(this.a, this.b);

  factory DominoTile.fromList(List<int> pair) =>
      DominoTile(pair[0], pair[1]);

  final int a;
  final int b;

  bool get isDouble => a == b;

  int get pips => a + b;

  bool fits(int end) => a == end || b == end;

  List<int> toList() => <int>[a, b];

  @override
  bool operator ==(Object other) =>
      other is DominoTile &&
      ((a == other.a && b == other.b) || (a == other.b && b == other.a));

  @override
  int get hashCode => a * 7 + b;

  @override
  String toString() => '[$a|$b]';
}

/// The full double-six set: 28 unique tiles, [0|0] through [6|6].
List<DominoTile> dominoFullSet() {
  final tiles = <DominoTile>[];
  for (var a = 0; a <= 6; a++) {
    for (var b = a; b <= 6; b++) {
      tiles.add(DominoTile(a, b));
    }
  }
  return tiles;
}

class DominoDeal {
  const DominoDeal({required this.hands, required this.boneyard});

  /// One hand per player, 7 tiles each.
  final List<List<DominoTile>> hands;

  /// Leftover tiles. Block dominoes has no drawing, so these never enter
  /// play: 14 with 2 players, 7 with 3, none with 4.
  final List<DominoTile> boneyard;
}

/// Shuffles the 28 tiles and deals 7 to each of [playerCount] players
/// (2-4). Pass a seeded [Random] in tests for a reproducible deal.
DominoDeal dominoDeal(int playerCount, [Random? random]) {
  assert(playerCount >= 2 && playerCount <= 4);
  final deck = dominoFullSet()..shuffle(random ?? Random());
  final hands = <List<DominoTile>>[
    for (var i = 0; i < playerCount; i++)
      deck.sublist(i * 7, (i + 1) * 7).toList(),
  ];
  return DominoDeal(
    hands: hands,
    boneyard: deck.sublist(playerCount * 7).toList(),
  );
}

/// Indices of the tiles in [hand] that fit either open end of the board.
/// An empty board accepts any tile.
List<int> dominoLegalIndices(
  List<DominoTile> hand,
  int? left,
  int? right,
) {
  final out = <int>[];
  for (var i = 0; i < hand.length; i++) {
    if (left == null || right == null) {
      out.add(i);
    } else if (hand[i].fits(left) || hand[i].fits(right)) {
      out.add(i);
    }
  }
  return out;
}

/// The open ends a tile fits: 'left', 'right', both, or neither.
List<String> dominoFittingEnds(DominoTile tile, int left, int right) {
  final ends = <String>[];
  if (tile.fits(left)) ends.add('left');
  if (tile.fits(right)) ends.add('right');
  return ends;
}

class DominoBoard {
  const DominoBoard({required this.tiles, required this.left, required this.right});

  /// Tiles in board order, left end first. Each tile is stored oriented:
  /// for a tile on the left its right value touches the board, for a tile
  /// on the right its left value does.
  final List<DominoTile> tiles;
  final int left;
  final int right;

  DominoBoard copyWith({List<DominoTile>? tiles, int? left, int? right}) =>
      DominoBoard(
        tiles: tiles ?? this.tiles,
        left: left ?? this.left,
        right: right ?? this.right,
      );
}

/// Applies a play to a copy of [board]: orients [tile] so the matching
/// value touches the board and updates the open end. Throws
/// [ArgumentError] when the tile does not fit the chosen end.
DominoBoard dominoApplyPlay(DominoBoard board, DominoTile tile, String end) {
  final tiles = board.tiles.toList();
  if (end == 'left') {
    if (!tile.fits(board.left)) {
      throw ArgumentError('Tile $tile does not fit left end ${board.left}');
    }
    final placed = tile.a == board.left
        ? DominoTile(tile.b, tile.a)
        : DominoTile(tile.a, tile.b);
    tiles.insert(0, placed);
    return DominoBoard(tiles: tiles, left: placed.a, right: board.right);
  }
  if (end == 'right') {
    if (!tile.fits(board.right)) {
      throw ArgumentError('Tile $tile does not fit right end ${board.right}');
    }
    final placed = tile.a == board.right
        ? DominoTile(tile.a, tile.b)
        : DominoTile(tile.b, tile.a);
    tiles.add(placed);
    return DominoBoard(tiles: tiles, left: board.left, right: placed.b);
  }
  throw ArgumentError('end must be "left" or "right"');
}

/// Total pips left in a hand.
int dominoPips(List<DominoTile> hand) =>
    hand.fold(0, (sum, tile) => sum + tile.pips);

/// The opening play: the highest double across all [hands], else the
/// highest-pip tile. Returns (seat, tile). Mirrors the server auto-play,
/// so the game can never stall on a disconnected opening-tile holder.
({int seat, DominoTile tile}) dominoOpeningTile(List<List<DominoTile>> hands) {
  var bestSeat = -1;
  var bestTile = const DominoTile(0, 0);
  var bestKey = -1;
  for (var s = 0; s < hands.length; s++) {
    for (final tile in hands[s]) {
      // Any double beats any non-double; otherwise highest pip sum.
      final key = tile.isDouble ? 100 + tile.a : tile.pips;
      if (key > bestKey) {
        bestKey = key;
        bestSeat = s;
        bestTile = tile;
      }
    }
  }
  return (seat: bestSeat, tile: bestTile);
}

/// Blocked-game winner: among the players still in the game ([gone] is
/// false), the fewest pips in hand; ties go to the lowest seat index.
int dominoBlockedWinner(List<List<DominoTile>> hands, List<bool> gone) {
  var winner = -1;
  var fewest = 1 << 30;
  for (var i = 0; i < hands.length; i++) {
    if (gone[i]) continue;
    final pips = dominoPips(hands[i]);
    if (pips < fewest) {
      fewest = pips;
      winner = i;
    }
  }
  return winner;
}
