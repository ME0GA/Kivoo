import 'dart:math';

import 'tile_library.dart';

/// Pure game logic for the Triple Tile board.
///
/// Deliberately free of Flutter imports so the rules can be unit tested and,
/// later, reused by a server implementation for real multiplayer.
///
/// Rules implemented here (matching the reference game):
///  * The board is a pile of layered tiles. A tile is only playable when no
///    tile from a higher layer overlaps it.
///  * Tapping a playable tile moves it into the tray (7 slots).
///  * Three identical tiles in the tray disappear and score.
///  * When the tray fills with no triple you are NOT out right away: you are
///    stuck and wait for your team. A teammate can send a luck card (frees a
///    slot) or empty the collection area (tray tiles go back to the board).
///    Each team only has a few rescues per round; with none left, a full
///    tray is a loss.
///  * The storage box is the PUBLIC storage: 3 slots unlocked as you clear
///    triples. Teammates can drop tiles in it for you and take tiles from it.
///  * Finishing an order pays rewards to you AND your team.
///  * Every board is generated so that it is solvable: symbols are handed out
///    following a real removal order, so at least one winning line exists.

/// A tile position on the board, in board units (one unit = one tile).
class TileSpec {
  const TileSpec({required this.x, required this.y, required this.layer});

  final double x;
  final double y;
  final int layer;
}

/// A tile that lives on the board, in the tray or in the storage box.
class BoardTile {
  BoardTile({
    required this.id,
    required this.x,
    required this.y,
    required this.layer,
  });

  final int id;

  /// Board position in cell units. Mutable: the pile closes up into its own
  /// free slots as tiles leave, so a tile can move without leaving the board.
  double x;
  double y;
  final int layer;

  String symbol = '';

  /// False once the tile left the board (tray, storage or hammered).
  bool onBoard = true;

  /// True when a tile from a higher layer overlaps this one.
  bool covered = false;

  /// True for tiles a teammate dropped into the public storage. They were
  /// never on the board, so they do not count toward round progress.
  bool isGift = false;

  /// Name of the teammate who gifted the tile, for the UI badge.
  String? giftedBy;
}

/// What a tap or a power-up did, so the screen can animate and speak.
enum MoveKind {
  none,
  moved,
  matched,
  blocked,
  trayFull,
  storageFull,
  storageEmpty,
  noCharges,
  shuffled,
  undone,
  stuck,
  rescued,
  won,
  lost,
}

class MoveOutcome {
  const MoveOutcome(this.kind, {this.tile, this.matched = const [], this.symbol});

  final MoveKind kind;
  final BoardTile? tile;
  final List<BoardTile> matched;
  final String? symbol;
}

/// An order shown in the "orders" card: collect N tiles of one symbol.
class OrderRequest {
  OrderRequest({required this.symbol, required this.target, required this.reward});

  final String symbol;
  final int target;
  final int reward;
  int cleared = 0;

  bool get done => cleared >= target;

  double get progress => target == 0 ? 1 : (cleared / target).clamp(0.0, 1.0);
}

/// A help the team earned from a finished order.
class HelpGrant {
  HelpGrant(this.kind, this.amount);

  /// 'hammer', 'undo' or 'shuffle'.
  final String kind;
  final int amount;
}

/// Difficulty of one round.
class TripleTileLevel {
  const TripleTileLevel({
    required this.number,
    required this.columns,
    required this.rows,
    required this.layers,
    required this.symbolCount,
    required this.seconds,
    this.dense = false,
    this.tutorial = false,
  });

  final int number;
  final int columns;
  final int rows;
  final int layers;
  final int symbolCount;
  final int seconds;

  /// Heavy overlap: many layers shifted by fractions of a tile, so almost
  /// every tile sits under a tile that only covers its edge.
  final bool dense;

  /// The tiny first-time level that teaches the rules.
  final bool tutorial;

  /// Small board with no holes, for the first-time tutorial.
  factory TripleTileLevel.tutorialLevel() => const TripleTileLevel(
        number: 0,
        columns: 4,
        rows: 3,
        layers: 2,
        symbolCount: 3,
        seconds: 600,
        tutorial: true,
      );

  /// The one online level: three hundred tiles in one compact pile built from
  /// six half-shifted layers, so the footprint stays small on a phone while
  /// the board still holds three hundred tiles.
  factory TripleTileLevel.grand() => const TripleTileLevel(
        number: 1,
        // KIVOO_REFERENCE_SIZE: nine tiles across the phone width, like the
        // reference pile, so a tile lands around thirty-seven pixels with a
        // real gap between neighbours. Six layers hold 300 tiles over that
        // footprint so most stay covered, the buried ones readable in the dim.
        columns: 9,
        rows: 10,
        layers: 6,
        // KIVOO_ALL_CATEGORY_ICONS: a match deals every icon of its
        // category (14), not a 12-icon subset of it.
        symbolCount: 14,
        seconds: 300,
        dense: true,
      );

  /// Gentle ramp: the board grows, more symbols appear, the clock tightens.
  factory TripleTileLevel.forNumber(int number) {
    final n = number < 1 ? 1 : number;
    final columns = (5 + (n - 1) ~/ 4).clamp(5, 6);
    final rows = (5 + (n - 1) ~/ 4).clamp(5, 6);
    // Three layers, like the online level: the old ten to fourteen layers put
    // hundreds of tiles on the board and no round finished in a sitting.
    const layers = 3;
    const symbols = 14;
    final seconds = (200 - (n - 1) * 8).clamp(120, 200);
    return TripleTileLevel(
      number: n,
      columns: columns,
      rows: rows,
      layers: layers,
      symbolCount: symbols,
      seconds: seconds,
      dense: true,
    );
  }
}

/// The whole art library, flat. The engine indexes this list when it encodes
/// and decodes a board snapshot, so every icon in the app has a stable index.
const List<String> kTileSymbols = kTileLibrarySymbols;

class TripleTileEngine {
  TripleTileEngine({required this.level, int? seed})
    : _rng = Random(seed ?? DateTime.now().microsecondsSinceEpoch) {
    deal();
  }

  final TripleTileLevel level;

  /// The slots each layer started with, so the pile can close up into them as
  /// tiles leave the board instead of keeping permanent holes.
  final Map<int, List<List<double>>> _layerSlots = <int, List<List<double>>>{};
  final Random _rng;


  static const int trayLimit = 7;

  /// One help box per player, me first. A box offers a single tile at a time.
  static const int maxStorageSlots = 4;

  /// Kept for screens that size their lists by the slot count.
  static const int storageSlots = maxStorageSlots;

  /// Matches the giver must clear before a locked box reopens.
  static const int boxUnlockMatches = 3;

  /// How many times per round the team can rescue a full tray.
  static const int maxRescues = 3;

  final List<BoardTile> tiles = <BoardTile>[];
  final List<BoardTile> tray = <BoardTile>[];

  /// One slot per player: index 0 is my own box, the rest are teammates'.
  final List<BoardTile?> storage = List<BoardTile?>.filled(
    maxStorageSlots,
    null,
  );

  /// Whose box each slot is. Empty means that seat is not in this match.
  final List<String> boxOwners = <String>['', '', '', ''];

  /// Matches each owner must still clear before their box reopens.
  final List<int> boxLocked = <int>[0, 0, 0, 0];

  int unlockedStorage = 1;

  /// Names the boxes in this match, me first.
  void setBoxOwners(List<String> owners) {
    for (var i = 0; i < maxStorageSlots; i++) {
      boxOwners[i] = i < owners.length ? owners[i] : '';
    }
    unlockedStorage = owners.length >= 2
        ? owners.length.clamp(2, maxStorageSlots).toInt()
        : 0;
  }

  /// The box index for a teammate name, or -1 when he has no box.
  int boxIndexFor(String name) => boxOwners.indexOf(name);

  /// Matches left before this box reopens (0 means it is open).
  int boxLockFor(int slot) =>
      slot >= 0 && slot < boxLocked.length ? boxLocked[slot] : 0;
  int hammerCharges = 2;
  int undoCharges = 3;
  int shuffleCharges = 2;

  int cleared = 0;
  int score = 0;
  int combo = 0;
  int coins = 0;
  int matches = 0;

  /// Coins the team earned from finished orders (the reference pays the
  /// order reward to you AND your teammates).
  int teamCoins = 0;

  /// Rescues the team can still afford this round.
  int rescuesLeft = maxRescues;

  /// True while the tray is full and the player waits for a teammate.
  bool waitingForHelp = false;

  OrderRequest? order;
  MoveKind status = MoveKind.none;

  /// The help the team just earned from a finished order. The screen reads
  /// it once, shows a toast, then clears it.
  HelpGrant? lastGrant;

  /// Total hammer, undo and shuffle charges the player still holds.
  int get helpsHeld => hammerCharges + undoCharges + shuffleCharges;

  /// Every round starts with a small, random split of helps on purpose: the
  /// game should feel hard. The tutorial keeps its fixed, generous set.
  void _dealHelps() {
    if (level.tutorial) {
      hammerCharges = 2;
      undoCharges = 3;
      shuffleCharges = 2;
      return;
    }
    final split = <int>[0, 0, 0];
    final total = 3 + _rng.nextInt(2);
    for (var i = 0; i < total; i++) {
      split[_rng.nextInt(3)] += 1;
    }
    hammerCharges = split[0];
    undoCharges = split[1];
    shuffleCharges = split[2];
  }

  /// Hands out a random help of a random kind as an order reward.
  HelpGrant _grantRandomHelp(int amount) {
    final kinds = <String>['hammer', 'undo', 'shuffle'];
    final kind = kinds[_rng.nextInt(kinds.length)];
    switch (kind) {
      case 'hammer':
        hammerCharges += amount;
      case 'undo':
        undoCharges += amount;
      default:
        shuffleCharges += amount;
    }
    return HelpGrant(kind, amount);
  }

  int _nextGiftId = -1;

  /// Tile ids in one valid removal order. Used by tests and by the hint logic.
  List<int> solutionOrder = <int>[];

  /// False only when the generator could not find a clearable pile for this
  /// seed and had to fall back to a flat board. The seed check fails on it, so
  /// a build never ships a board that could deadlock in a player's hands.
  bool cleanBoard = true;

  bool get isOver => status == MoveKind.won || status == MoveKind.lost;
  bool get isWon => status == MoveKind.won;
  bool get isStuck => waitingForHelp && !isOver;
  int get totalTiles => tiles.length;

  double get progress =>
      totalTiles == 0 ? 1 : (cleared / totalTiles).clamp(0.0, 1.0);

  int get tilesLeft => tiles.where((t) => t.onBoard).length;

  // ---------------------------------------------------------------- dealing

  void deal() {
    tiles.clear();
    tray.clear();
    for (var i = 0; i < storage.length; i++) {
      storage[i] = null;
      boxLocked[i] = 0;
    }
    _dealHelps();
    lastGrant = null;
    cleared = 0;
    score = 0;
    combo = 0;
    coins = 0;
    matches = 0;
    teamCoins = 0;
    rescuesLeft = maxRescues;
    waitingForHelp = false;
    status = MoveKind.none;
    solutionOrder = <int>[];
    cleanBoard = true;
    _nextGiftId = -1;

    final specs = _buildLayout();
    _layerSlots.clear();
    for (final TileSpec s in specs) {
      _layerSlots.putIfAbsent(s.layer, () => <List<double>>[]).add(
            <double>[s.x, s.y],
          );
    }
    for (final List<List<double>> list in _layerSlots.values) {
      list.sort((List<double> a, List<double> b) =>
          a[1] != b[1] ? a[1].compareTo(b[1]) : a[0].compareTo(b[0]));
    }
    // One category per match, then the level's icons drawn from inside it, so
    // a board never mixes fruit with tools and two matches rarely share art.
    final List<String> category =
        kTileCategories[_rng.nextInt(kTileCategories.length)];
    final List<String> pool = List<String>.of(category)..shuffle(_rng);
    final List<String> symbols = pool.take(level.symbolCount).toList();

    for (var i = 0; i < specs.length; i++) {
      tiles.add(
        BoardTile(
          id: i,
          x: specs[i].x,
          y: specs[i].y,
          layer: specs[i].layer,
        ),
      );
    }

    final tripleCount = tiles.length ~/ 3;
    final counts = <String, int>{};
    for (var i = 0; i < tripleCount; i++) {
      final symbol = symbols[i % symbols.length];
      counts[symbol] = (counts[symbol] ?? 0) + 3;
    }

    var assigned = false;
    for (var attempt = 0; attempt < 200 && !assigned; attempt++) {
      final order = _assignSymbols(tiles, counts);
      if (order != null) {
        solutionOrder = order;
        assigned = true;
      }
    }
    if (!assigned) {
      // Extremely unlikely, but never ship a board that cannot be cleared:
      // fall back to a flat single-layer board.
      tiles
        ..clear()
        ..addAll(_flatFallback(counts));
      solutionOrder = tiles.map((t) => t.id).toList();
      cleanBoard = false;
    }

    _newOrder();
    updateCovered();
  }

  /// Builds the pile: full layers, each one offset by half a tile so it
  /// overlaps the layer below, with a few holes so the silhouette is ragged.
  List<TileSpec> _buildLayout() {
    if (level.dense) return _buildScatterLayout();
    final specs = <TileSpec>[];
    for (var layer = 0; layer < level.layers; layer++) {
      final offset = layer * 0.5;
      final maxX = level.columns - 1 - offset;
      final maxY = level.rows - 1 - offset;
      if (maxX < offset || maxY < offset) break;

      final layerTiles = <TileSpec>[];
      for (var x = offset; x <= maxX + 0.001; x += 1) {
        for (var y = offset; y <= maxY + 0.001; y += 1) {
          // Ragged edges: the higher the layer, the more holes.
          final holeChance = level.tutorial ? 0.0 : 0.10 + layer * 0.07;
          if (_rng.nextDouble() < holeChance) continue;
          // Rounded silhouette rather than a hard rectangle.
          final cx = (x - (level.columns - 1) / 2).abs();
          final cy = (y - (level.rows - 1) / 2).abs();
          if (cx / (level.columns / 2) + cy / (level.rows / 2) > 1.45) {
            continue;
          }
          layerTiles.add(TileSpec(x: x, y: y, layer: layer));
        }
      }
      if (layerTiles.isEmpty) break;
      specs.addAll(layerTiles);
    }

    if (specs.length < 9) {
      // Guard: keep at least a handful of triples on tiny screens.
      for (var x = 0; x < level.columns; x++) {
        for (var y = 0; y < level.rows; y++) {
          specs.add(TileSpec(x: x.toDouble(), y: y.toDouble(), layer: 0));
        }
      }
    }

    specs.shuffle(_rng);
    final extra = specs.length % 3;
    if (extra != 0) {
      // Drop tiles from the top of the pile first so the base stays solid.
      specs.sort((a, b) => a.layer.compareTo(b.layer));
      specs.removeRange(specs.length - extra, specs.length);
    }
    return specs;
  }

  /// Dense pile: every layer is a full grid shifted by a different fraction of
  /// a tile, so each tile covers (and is covered by) up to four neighbours
  /// even when the overlap is only a sliver of the edge.
  /// Scatter pile: tiles are tossed onto the board at random positions with
  /// free offsets and a few layers, so nothing lines up in rows. Positions come
  /// from the seeded random, so every player in a round gets the same board.
  List<TileSpec> _buildScatterLayout() => _buildReferencePile();

  /// The reference pile: one compact organic blob, several layers deep, each
  /// layer offset by about half a tile from the one below so the pile reads as
  /// one structured object. Positions come from the seeded random, so every
  /// player in a round gets the same pile.
  List<TileSpec> _buildReferencePile() {
    // One solid footprint per match: the outer edge is ragged, but nothing is
    // ever punched out of the middle, so a player never sees a gap through the
    // pile. The randomness lives in the outline, the half-step direction and
    // how the upper layers are sampled.
    final double lobeX = 0.80 + _rng.nextDouble() * 0.16;
    final double lobeY = 0.70 + _rng.nextDouble() * 0.16;
    final double limit = 0.88 + _rng.nextDouble() * 0.12;
    final double wobbleAmp = 0.06 + _rng.nextDouble() * 0.10;
    final double wobbleFreqY = 0.85 + _rng.nextDouble() * 0.55;
    final double wobbleFreqX = 0.65 + _rng.nextDouble() * 0.55;
    final double phase = _rng.nextDouble() * 6.2832;
    final double edgeDrop = 0.08 + _rng.nextDouble() * 0.18;
    final double layerDrop = 0.10 + _rng.nextDouble() * 0.14;
    // Half-step options: both components strictly between 0 and 1, so a tile
    // always overlaps the ones above and below it in both axes.
    final List<List<double>> steps = <List<double>>[
      <double>[0.5, 0.5],
      <double>[0.5, 0.25],
      <double>[0.25, 0.5],
      <double>[0.75, 0.5],
      <double>[0.5, 0.75],
      <double>[0.4, 0.6],
      <double>[0.6, 0.4],
    ]..shuffle(_rng);
    final List<double> step = steps.first;
    final int cols = level.columns;
    final int rows = level.rows;
    final int layers = level.layers < 1 ? 1 : level.layers;
    final int target = min(300, level.columns * level.rows * level.layers);

    final List<List<bool>> inside = <List<bool>>[
      for (int gx = 0; gx < cols; gx++) List<bool>.filled(rows, false),
    ];
    for (int gx = 0; gx < cols; gx++) {
      for (int gy = 0; gy < rows; gy++) {
        final double nx = (gx - (cols - 1) / 2) / (cols / 2);
        final double ny = (gy - (rows - 1) / 2) / (rows / 2);
        final double lobes = nx * nx * lobeX + ny * ny * lobeY;
        final double wobble = wobbleAmp *
            sin(gy * wobbleFreqY + phase) *
            cos(gx * wobbleFreqX);
        inside[gx][gy] = lobes + wobble <= limit;
      }
    }
    // Ragged edge only: a cell may be trimmed when it touches the outside of
    // the blob. Cells with four neighbours stay, so the middle never opens up.
    final List<List<bool>> keep = <List<bool>>[
      for (int gx = 0; gx < cols; gx++) List<bool>.of(inside[gx]),
    ];
    bool touchesOutside(int gx, int gy) {
      if (gx == 0 || gy == 0 || gx == cols - 1 || gy == rows - 1) return true;
      return !inside[gx - 1][gy] ||
          !inside[gx + 1][gy] ||
          !inside[gx][gy - 1] ||
          !inside[gx][gy + 1];
    }

    for (int gx = 0; gx < cols; gx++) {
      for (int gy = 0; gy < rows; gy++) {
        if (!inside[gx][gy]) continue;
        if (touchesOutside(gx, gy) && _rng.nextDouble() < edgeDrop) {
          keep[gx][gy] = false;
        }
      }
    }

    // Fill any pocket the edge trim closed off: an empty cell the outside
    // cannot reach is a see-through gap, so it goes back into the pile.
    final List<List<bool>> seen = <List<bool>>[
      for (int gx = 0; gx < cols; gx++) List<bool>.filled(rows, false),
    ];
    final List<List<int>> stack = <List<int>>[];
    void push(int gx, int gy) {
      if (gx < 0 || gy < 0 || gx >= cols || gy >= rows) return;
      if (keep[gx][gy] || seen[gx][gy]) return;
      seen[gx][gy] = true;
      stack.add(<int>[gx, gy]);
    }

    for (int gx = 0; gx < cols; gx++) {
      push(gx, 0);
      push(gx, rows - 1);
    }
    for (int gy = 0; gy < rows; gy++) {
      push(0, gy);
      push(cols - 1, gy);
    }
    while (stack.isNotEmpty) {
      final List<int> at = stack.removeLast();
      push(at[0] + 1, at[1]);
      push(at[0] - 1, at[1]);
      push(at[0], at[1] + 1);
      push(at[0], at[1] - 1);
    }
    for (int gx = 0; gx < cols; gx++) {
      for (int gy = 0; gy < rows; gy++) {
        if (!keep[gx][gy] && !seen[gx][gy]) keep[gx][gy] = true;
      }
    }

    final List<TileSpec> specs = <TileSpec>[];
    // The base layer lays the whole footprint, so the pile's shadow has no
    // holes in it and nothing inside is see-through.
    for (int gx = 0; gx < cols; gx++) {
      for (int gy = 0; gy < rows; gy++) {
        if (!keep[gx][gy]) continue;
        specs.add(TileSpec(x: gx.toDouble(), y: gy.toDouble(), layer: 0));
      }
    }
    for (int layer = 1; layer < layers; layer++) {
      final List<double> sh = layer.isEven ? const <double>[0.0, 0.0] : step;
      for (int gx = 0; gx < cols; gx++) {
        for (int gy = 0; gy < rows; gy++) {
          if (!keep[gx][gy]) continue;
          if (_rng.nextDouble() < layerDrop) continue;
          specs.add(TileSpec(x: gx + sh[0], y: gy + sh[1], layer: layer));
        }
      }
    }
    // Exact count: KIVOO_DENSE_TOP drops the surplus from the lowest stacked
    // layers instead of the top ones, so the top layers stay dense. A dense top
    // is what covers the pile: only a small handful of tiles stay bright and
    // tappable, and everything under them shows as a readable dimmed tile.
    specs.sort((TileSpec a, TileSpec b) => a.layer.compareTo(b.layer));
    while (specs.length > target) {
      final int cut = specs.indexWhere((TileSpec s) => s.layer > 0);
      if (cut < 0) break;
      specs.removeAt(cut);
    }
    int guard = 0;
    while (specs.length < target && guard < target * 60) {
      guard++;
      final int gx = _rng.nextInt(cols);
      final int gy = _rng.nextInt(rows);
      if (!keep[gx][gy]) continue;
      final int layer = 1 + _rng.nextInt(layers > 1 ? layers - 1 : 1);
      final List<double> sh = layer.isEven ? const <double>[0.0, 0.0] : step;
      final double x = gx + sh[0];
      final double y = gy + sh[1];
      var clash = false;
      for (final TileSpec s in specs) {
        if (s.layer == layer &&
            (s.x - x).abs() < 0.2 &&
            (s.y - y).abs() < 0.2) {
          clash = true;
          break;
        }
      }
      if (clash) continue;
      specs.add(TileSpec(x: x, y: y, layer: layer));
    }
    specs.sort((TileSpec a, TileSpec b) => a.layer.compareTo(b.layer));
    // KIVOO_SCRAMBLE: nudge every tile off the grid by up to a sixth of a cell
    // so the pile reads as a jumbled stack instead of rows and columns. Cells,
    // layers and the lock rule are untouched; only the drawn position moves.
    // The scramble runs BEFORE the seal below: a nudge moves a half-step tile
    // across a .5 boundary, so a cell the seal counted as filled can end up
    // empty again. Sealing last checks the final drawn positions.
    for (int i = 0; i < specs.length; i++) {
      final TileSpec s = specs[i];
      specs[i] = TileSpec(
        x: max(0.0, s.x + (_rng.nextDouble() - 0.5) * 0.30),
        y: max(0.0, s.y + (_rng.nextDouble() - 0.5) * 0.30),
        layer: s.layer,
      );
    }
    // Seal any cell the shifted upper layers closed in around. A hole a player
    // can see through is a bug, so the topmost tile is stood in it and the
    // count stays exactly the same. Repeat until a full pass seals nothing:
    // standing a tile in one hole can empty the cell it came from. The donor
    // is never a tile already stood in a hole this pass: without that guard
    // the next seal steals the previous hole's tile straight back.
    for (var pass = 0; pass < 10; pass++) {
      specs.sort((TileSpec a, TileSpec b) => a.layer.compareTo(b.layer));
      final Set<String> filled = <String>{
        for (final TileSpec s in specs) '${s.x.round()}:${s.y.round()}',
      };
      final Set<TileSpec> stood = <TileSpec>{};
      var sealed = false;
      sealLoop:
      for (int gx = 0; gx < cols; gx++) {
        for (int gy = 0; gy < rows; gy++) {
          final String key = '$gx:$gy';
          if (filled.contains(key)) continue;
          if (!filled.contains('${gx - 1}:$gy') ||
              !filled.contains('${gx + 1}:$gy') ||
              !filled.contains('$gx:${gy - 1}') ||
              !filled.contains('$gx:${gy + 1}')) {
            continue;
          }
          TileSpec? moved;
          for (var i = specs.length - 1; i >= 0; i--) {
            if (!stood.contains(specs[i])) {
              moved = specs.removeAt(i);
              break;
            }
          }
          if (moved == null) break sealLoop;
          final TileSpec stoodTile = TileSpec(
            x: gx.toDouble(),
            y: gy.toDouble(),
            layer: moved.layer,
          );
          specs.add(stoodTile);
          stood.add(stoodTile);
          filled.add(key);
          sealed = true;
        }
      }
      if (!sealed) break;
    }
    specs.sort((TileSpec a, TileSpec b) => a.layer.compareTo(b.layer));
    return specs;
  }

  List<TileSpec> _buildDenseLayout() {
    const shifts = <List<double>>[
      [0.0, 0.0],
      [0.5, 0.5],
      [0.25, 0.75],
      [0.75, 0.25],
      [0.5, 0.0],
      [0.0, 0.5],
      [0.25, 0.25],
      [0.75, 0.75],
    ];
    final specs = <TileSpec>[];
    for (var layer = 0; layer < level.layers; layer++) {
      final shift = shifts[layer % shifts.length];
      final ox = shift[0];
      final oy = shift[1];
      for (var gx = 0; gx < level.columns; gx++) {
        for (var gy = 0; gy < level.rows; gy++) {
          final x = gx + ox;
          final y = gy + oy;
          // Keep the pile inside the board box.
          if (x > level.columns - 1 || y > level.rows - 1) continue;
          // Soft rounded silhouette plus a few holes so it is not a brick.
          final cx = (x - (level.columns - 1) / 2).abs() / (level.columns / 2);
          final cy = (y - (level.rows - 1) / 2).abs() / (level.rows / 2);
          if (cx + cy > 1.55) continue;
          if (_rng.nextDouble() < 0.08) continue;
          specs.add(TileSpec(x: x, y: y, layer: layer));
        }
      }
    }
    specs.shuffle(_rng);
    final extra = specs.length % 3;
    if (extra != 0) {
      specs.sort((a, b) => a.layer.compareTo(b.layer));
      specs.removeRange(specs.length - extra, specs.length);
    }
    return specs;
  }

  List<BoardTile> _flatFallback(Map<String, int> counts) {
    final result = <BoardTile>[];
    var id = 0;
    for (final entry in counts.entries) {
      for (var i = 0; i < entry.value; i++) {
        final index = id;
        final tile = BoardTile(
          id: id++,
          x: (index % 6).toDouble(),
          y: (index ~/ 6).toDouble(),
          layer: 0,
        );
        tile.symbol = entry.key;
        result.add(tile);
      }
    }
    return result;
  }

  /// Hands symbols out along a valid removal order, so the pile can always be
  /// cleared. Returns the removal order, or null when this attempt got stuck.
  List<int>? _assignSymbols(List<BoardTile> board, Map<String, int> counts) {
    final pool = <String, int>{};
    counts.forEach((key, value) {
      if (value > 0) pool[key] = value;
    });

    final remaining = List<BoardTile>.of(board);
    final order = <int>[];
    final faceUse = <String, int>{};
    final placedBySymbol = <String, List<BoardTile>>{};

    while (remaining.isNotEmpty) {
      final free = _freeAmong(remaining);
      if (free.isEmpty) return null;
      final topLayer = free.map((t) => t.layer).reduce((a, b) => a > b ? a : b);

      final tripleSymbols = pool.entries
          .where((e) => e.value >= 3)
          .map((e) => e.key)
          .toList()
        ..shuffle(_rng);
      // Keep the exposed face varied: a symbol gets its first copy up there
      // before any symbol gets a second.
      tripleSymbols.sort(
        (a, b) => (faceUse[a] ?? 0).compareTo(faceUse[b] ?? 0),
      );

      var placed = false;
      if (free.length >= 3) {
        for (final symbol in tripleSymbols) {
          final chosen = _spreadTriple(
            free,
            topLayer,
            placedBySymbol[symbol] ?? const <BoardTile>[],
          );
          for (final tile in chosen) {
            tile.symbol = symbol;
            if (tile.layer == topLayer) {
              faceUse[symbol] = (faceUse[symbol] ?? 0) + 1;
            }
            remaining.remove(tile);
            order.add(tile.id);
          }
          placedBySymbol
              .putIfAbsent(symbol, () => <BoardTile>[])
              .addAll(chosen);
          pool[symbol] = pool[symbol]! - 3;
          if (pool[symbol] == 0) pool.remove(symbol);
          placed = true;
          break;
        }
      }

      if (!placed) {
        // Leftover tiles (a symbol that only has one or two copies left) are
        // placed one by one at the end of the order.
        final singles = pool.entries
            .where((e) => e.value > 0 && e.value < 3)
            .map((e) => e.key)
            .toList()
          ..shuffle(_rng);
        if (singles.isEmpty) return null;
        final symbol = singles.first;
        final tile = free[_rng.nextInt(free.length)];
        tile.symbol = symbol;
        remaining.remove(tile);
        order.add(tile.id);
        pool[symbol] = pool[symbol]! - 1;
        if (pool[symbol] == 0) pool.remove(symbol);
      }
    }

    return pool.isEmpty ? order : null;
  }

  /// Distance score used to keep copies of a symbol apart: sideways distance
  /// plus a heavier weight on depth, so two copies either sit far apart on the
  /// board or far apart in the pile.
  double _spreadScore(BoardTile a, BoardTile b) =>
      (a.x - b.x).abs() +
      (a.y - b.y).abs() +
      (a.layer - b.layer).abs() * 1.6;

  /// Picks three free tiles for one symbol: one on the exposed face, one deep,
  /// one in between, each as far as the board allows from the others and from
  /// every copy of the same symbol already placed. Copies therefore never
  /// arrive as a cluster, and the face never holds a whole triple.
  List<BoardTile> _spreadTriple(
    List<BoardTile> free,
    int topLayer,
    List<BoardTile> mine,
  ) {
    final layers = free.map((t) => t.layer).toSet().toList()..sort();
    List<BoardTile>? best;
    var bestScore = -1.0;
    for (var attempt = 0; attempt < 10; attempt++) {
      final chosen = <BoardTile>[];
      final bands = <List<BoardTile>>[
        free.where((t) => t.layer == topLayer).toList(),
        free.where((t) => t.layer == layers.first).toList(),
        free
            .where((t) => t.layer != topLayer && t.layer != layers.first)
            .toList(),
      ];
      for (final band in bands) {
        BoardTile? pick;
        var pickScore = -1.0;
        for (final candidate in band) {
          if (chosen.any((c) => identical(c, candidate))) continue;
          var nearest = double.infinity;
          var any = false;
          for (final c in chosen) {
            final score = _spreadScore(candidate, c);
            if (score < nearest) nearest = score;
            any = true;
          }
          for (final c in mine) {
            final score = _spreadScore(candidate, c);
            if (score < nearest) nearest = score;
            any = true;
          }
          if (!any) {
            pick = candidate;
            break;
          }
          final jittered = nearest + _rng.nextDouble() * 0.6;
          if (jittered > pickScore) {
            pickScore = jittered;
            pick = candidate;
          }
        }
        final picked = pick;
        if (picked != null && !chosen.any((c) => identical(c, picked))) {
          chosen.add(picked);
        }
      }
      final rest = free
          .where((c) => !chosen.any((x) => identical(x, c)))
          .toList()
        ..shuffle(_rng);
      while (chosen.length < 3 && rest.isNotEmpty) {
        chosen.add(rest.removeLast());
      }
      if (chosen.length < 3) return chosen;
      var minScore = double.infinity;
      for (var i = 0; i < chosen.length; i++) {
        for (var j = i + 1; j < chosen.length; j++) {
          final score = _spreadScore(chosen[i], chosen[j]);
          if (score < minScore) minScore = score;
        }
      }
      for (final c in mine) {
        for (final tile in chosen) {
          final score = _spreadScore(tile, c);
          if (score < minScore) minScore = score;
        }
      }
      if (minScore > bestScore) {
        bestScore = minScore;
        best = chosen;
      }
    }
    return best ?? free.take(3).toList();
  }
  List<BoardTile> _freeAmong(List<BoardTile> candidates) {
    final free = <BoardTile>[];
    for (final tile in candidates) {
      var covered = false;
      for (final other in candidates) {
        if (identical(other, tile)) continue;
        // Same rule as updateCovered: any overlap from a higher layer locks.
        if (other.layer > tile.layer &&
            (other.x - tile.x).abs() < 1.0 &&
            (other.y - tile.y).abs() < 1.0) {
          covered = true;
          break;
        }
      }
      if (!covered) free.add(tile);
    }
    return free;
  }

  // ----------------------------------------------------------------- orders

  void _newOrder() {
    if (tiles.isEmpty) {
      order = null;
      return;
    }
    final onBoard = tiles.where((t) => t.onBoard).toList();
    if (onBoard.isEmpty) {
      order = null;
      return;
    }
    // Ask for a symbol that still has copies on the board.
    final candidates = onBoard.map((t) => t.symbol).toSet().toList()
      ..shuffle(_rng);
    final symbol = candidates.first;
    final available = onBoard.where((t) => t.symbol == symbol).length;
    final target = available >= 6 ? 6 : (available >= 3 ? 3 : available);
    order = OrderRequest(
      symbol: symbol,
      target: target < 3 ? 3 : target,
      reward: 3 + level.number,
    );
  }

  // ------------------------------------------------------------------- play

  BoardTile? tileById(int id) {
    for (final tile in tiles) {
      if (tile.id == id) return tile;
    }
    return null;
  }

  bool isPlayable(BoardTile tile) => tile.onBoard && !tile.covered;

  /// Taps a board tile: into the tray, matching triples as they form.
  MoveOutcome tapTile(int id) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    final tile = tileById(id);
    if (tile == null || !tile.onBoard) {
      return const MoveOutcome(MoveKind.none);
    }
    if (tile.covered) {
      return MoveOutcome(MoveKind.blocked, tile: tile);
    }
    if (tray.length >= trayLimit) {
      return _fillTray(tile);
    }

    tile.onBoard = false;
    cleared += 1;
    _insertIntoTray(tile);
    updateCovered();

    final matched = _resolveTrayMatch();
    if (matched.isNotEmpty) {
      _bumpOrder(matched.first.symbol, matched.length);
      _checkWin();
      return MoveOutcome(
        MoveKind.matched,
        tile: tile,
        matched: matched,
        symbol: matched.first.symbol,
      );
    }

    if (tray.length >= trayLimit) {
      return _fillTray(tile);
    }

    _checkWin();
    return MoveOutcome(MoveKind.moved, tile: tile);
  }

  /// The tray just filled with no triple. While the team still has rescues
  /// the player is stuck waiting for help instead of losing outright.
  MoveOutcome _fillTray(BoardTile tile) {
    // A full tray is only a loss when there is nothing left to spend: no
    // helps in hand and no teammate rescues.
    if (rescuesLeft > 0 || helpsHeld > 0) {
      waitingForHelp = true;
      status = MoveKind.stuck;
      return MoveOutcome(MoveKind.stuck, tile: tile);
    }
    waitingForHelp = false;
    status = MoveKind.lost;
    return MoveOutcome(MoveKind.trayFull, tile: tile);
  }

  /// A teammate sends a luck card: one tray tile is discarded, freeing a
  /// slot so the player can keep going.
  MoveOutcome rescueWithLuckCard() {
    if (!isStuck || rescuesLeft <= 0) return const MoveOutcome(MoveKind.none);
    rescuesLeft -= 1;
    waitingForHelp = false;
    status = MoveKind.none;
    // Discard the tile that helps most: the loneliest symbol in the tray.
    final counts = <String, int>{};
    for (final t in tray) {
      counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
    }
    tray.sort((a, b) => counts[a.symbol]!.compareTo(counts[b.symbol]!));
    final discarded = tray.removeAt(0);
    score += 10;
    return MoveOutcome(MoveKind.rescued, tile: discarded);
  }

  /// A teammate empties the collection area: every tray tile goes back to
  /// its place on the board.
  MoveOutcome rescueByEmptyingTray() {
    if (!isStuck || rescuesLeft <= 0) return const MoveOutcome(MoveKind.none);
    rescuesLeft -= 1;
    waitingForHelp = false;
    status = MoveKind.none;
    final returned = List<BoardTile>.of(tray);
    for (final tile in returned) {
      if (!tile.isGift) {
        tile.onBoard = true;
        cleared = (cleared - 1).clamp(0, totalTiles);
      }
    }
    // Gifted tiles have no board slot; the teammate takes them back.
    tray.clear();
    updateCovered();
    return MoveOutcome(MoveKind.rescued, matched: returned);
  }

  /// Spends one help of any kind to free a slot while the tray is full.
  /// Undo does it naturally; hammer and shuffle send the loneliest tray tile
  /// back instead.
  MoveOutcome spendHelpToFree(String kind) {
    if (!isStuck) return const MoveOutcome(MoveKind.none);
    if (kind == 'undo') return useUndo();
    final charges = kind == 'hammer' ? hammerCharges : shuffleCharges;
    if (charges <= 0) return const MoveOutcome(MoveKind.noCharges);
    if (tray.isEmpty) return const MoveOutcome(MoveKind.none);
    if (kind == 'hammer') {
      hammerCharges -= 1;
    } else {
      shuffleCharges -= 1;
    }
    final counts = <String, int>{};
    for (final t in tray) {
      counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
    }
    tray.sort((a, b) => counts[a.symbol]!.compareTo(counts[b.symbol]!));
    final tile = tray.removeAt(0);
    if (tile.isGift) {
      final slot = boxIndexFor(tile.giftedBy ?? '');
      if (slot > 0 && storage[slot] == null && boxLocked[slot] == 0) {
        storage[slot] = tile;
      } else {
        tile.onBoard = true;
        cleared = (cleared - 1).clamp(0, totalTiles);
      }
    } else {
      tile.onBoard = true;
      cleared = (cleared - 1).clamp(0, totalTiles);
    }
    waitingForHelp = false;
    status = MoveKind.none;
    updateCovered();
    return MoveOutcome(MoveKind.rescued, tile: tile);
  }

  /// The player stops waiting and accepts the loss.
  MoveOutcome giveUp() {
    if (!isStuck) return const MoveOutcome(MoveKind.none);
    waitingForHelp = false;
    status = MoveKind.lost;
    return const MoveOutcome(MoveKind.lost);
  }

  /// Puts a tile from my own tray in my help box, for a teammate who needs it.
  MoveOutcome sendToStorage(int id) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    final tile = tileById(id);
    if (tile == null || !tray.contains(tile)) {
      return const MoveOutcome(MoveKind.none);
    }
    final slot = _firstFreeStorageSlot();
    if (slot < 0) return MoveOutcome(MoveKind.storageFull, tile: tile);

    tray.remove(tile);
    storage[slot] = tile;
    _checkWin();
    return MoveOutcome(MoveKind.moved, tile: tile);
  }

  /// Takes the tile a teammate offered in his box, into my tray. Taking it
  /// locks his box until he clears [boxUnlockMatches] more matches.
  MoveOutcome takeFromStorage(int slot) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    if (slot <= 0 || slot >= unlockedStorage) {
      return const MoveOutcome(MoveKind.storageEmpty);
    }
    final tile = storage[slot];
    if (tile == null) return const MoveOutcome(MoveKind.storageEmpty);
    if (tray.length >= trayLimit) {
      return _fillTray(tile);
    }

    storage[slot] = null;
    boxLocked[slot] = boxUnlockMatches;
    _insertIntoTray(tile);

    final matched = _resolveTrayMatch();
    if (matched.isNotEmpty) {
      _bumpOrder(matched.first.symbol, matched.length);
      _checkWin();
      return MoveOutcome(
        MoveKind.matched,
        tile: tile,
        matched: matched,
        symbol: matched.first.symbol,
      );
    }
    if (tray.length >= trayLimit) {
      return _fillTray(tile);
    }
    _checkWin();
    return MoveOutcome(MoveKind.moved, tile: tile);
  }

  /// A teammate offers a tile in his own box.
  /// Returns the offered tile, or null when his box is locked or full.
  BoardTile? teammateDeposit(String symbol, String teammateName) {
    return teammateDepositToSlot(symbol, boxIndexFor(teammateName));
  }

  /// Offers a tile in the box of the teammate sitting at [slot].
  BoardTile? teammateDepositToSlot(String symbol, int slot) {
    if (isOver || waitingForHelp) return null;
    if (slot <= 0 || slot >= unlockedStorage) return null;
    if (storage[slot] != null || boxLocked[slot] > 0) return null;
    final tile = BoardTile(id: _nextGiftId--, x: 0, y: 0, layer: 0)
      ..symbol = symbol
      ..onBoard = false
      ..isGift = true
      ..giftedBy = boxOwners[slot];
    storage[slot] = tile;
    return tile;
  }

  /// A teammate takes the tile I offered. Taking it locks my box until I
  /// clear [boxUnlockMatches] more matches.
  BoardTile? teammateTake(int slot) {
    if (isOver || waitingForHelp) return null;
    if (slot < 0 || slot >= storage.length) return null;
    final tile = storage[slot];
    if (tile == null) return null;
    storage[slot] = null;
    boxLocked[slot] = boxUnlockMatches;
    return tile;
  }

  /// Symbols the player is closest to matching: symbols with exactly two
  /// copies in the tray first, then the open order symbol. Teammates use
  /// this to send tiles that actually help.
  String? mostNeededSymbol() {
    final counts = <String, int>{};
    for (final t in tray) {
      counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
    }
    String? best;
    for (final entry in counts.entries) {
      if (entry.value == 2) return entry.key;
      if (entry.value == 1) best ??= entry.key;
    }
    final current = order;
    if (current != null && !current.done) return current.symbol;
    return best;
  }

  /// Hammer: removes one playable tile from the board without using the tray.
  MoveOutcome useHammer(int id) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (hammerCharges <= 0) return const MoveOutcome(MoveKind.noCharges);
    final tile = tileById(id);
    if (tile == null || !tile.onBoard) {
      return const MoveOutcome(MoveKind.none);
    }
    if (tile.covered) return MoveOutcome(MoveKind.blocked, tile: tile);

    hammerCharges -= 1;
    tile.onBoard = false;
    cleared += 1;
    score += 15;
    updateCovered();
    _checkWin();
    return MoveOutcome(MoveKind.moved, tile: tile);
  }

  /// Undo: sends the most recent tray tile back to its board position.
  /// Also works as a self-rescue when the tray is full.
  MoveOutcome useUndo() {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (undoCharges <= 0) return const MoveOutcome(MoveKind.noCharges);
    if (tray.isEmpty) return const MoveOutcome(MoveKind.none);

    undoCharges -= 1;
    final tile = tray.removeLast();
    if (tile.isGift) {
      // A gifted tile has no board place; it goes back to the storage box.
      final slot = _firstFreeStorageSlot();
      if (slot >= 0) storage[slot] = tile;
    } else {
      tile.onBoard = true;
      cleared = (cleared - 1).clamp(0, totalTiles);
    }
    if (waitingForHelp && tray.length < trayLimit) {
      waitingForHelp = false;
      status = MoveKind.none;
    }
    updateCovered();
    return MoveOutcome(MoveKind.undone, tile: tile);
  }

  /// Shuffle: re-deals the symbols still on the board, keeping every count and
  /// keeping the pile solvable.
  MoveOutcome useShuffle() {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    if (shuffleCharges <= 0) return const MoveOutcome(MoveKind.noCharges);

    final onBoard = tiles.where((t) => t.onBoard).toList();
    if (onBoard.isEmpty) return const MoveOutcome(MoveKind.none);

    final counts = <String, int>{};
    for (final tile in onBoard) {
      counts[tile.symbol] = (counts[tile.symbol] ?? 0) + 1;
    }

    for (var attempt = 0; attempt < 30; attempt++) {
      final order = _assignSymbols(onBoard, counts);
      if (order != null) {
        solutionOrder = order;
        shuffleCharges -= 1;
        updateCovered();
        return const MoveOutcome(MoveKind.shuffled);
      }
    }
    return const MoveOutcome(MoveKind.noCharges);
  }

  // ---------------------------------------------------------------- helpers

  void _insertIntoTray(BoardTile tile) {
    final index = tray.lastIndexWhere((t) => t.symbol == tile.symbol);
    if (index >= 0) {
      tray.insert(index + 1, tile);
    } else {
      tray.add(tile);
    }
  }

  List<BoardTile> _resolveTrayMatch() {
    final counts = <String, int>{};
    for (final tile in tray) {
      counts[tile.symbol] = (counts[tile.symbol] ?? 0) + 1;
    }
    for (final entry in counts.entries) {
      if (entry.value >= 3) {
        final matched = tray
            .where((t) => t.symbol == entry.key)
            .take(3)
            .toList();
        tray.removeWhere((t) => matched.contains(t));
        matches += 1;
        combo += 1;
        score += 60 + combo * 10;
        // Clearing a match counts towards reopening my own box.
        if (boxLocked[0] > 0) boxLocked[0] -= 1;
        return matched;
      }
    }
    combo = 0;
    return const <BoardTile>[];
  }

  void _bumpOrder(String symbol, int amount) {
    final current = order;
    if (current == null) return;
    if (current.symbol != symbol) return;
    current.cleared = (current.cleared + amount).clamp(0, current.target);
    if (current.done) {
      // The reference pays the order reward to the whole team.
      coins += current.reward;
      teamCoins += current.reward;
      score += 100;
      lastGrant = _grantRandomHelp(current.target >= 6 ? 2 : 1);
      _newOrder();
    }
  }

  /// The round is won as soon as the pile is empty. Tray leftovers at that
  /// point are simply swept away: symbols are dealt in threes, but the hammer
  /// can break a group, and a player should never be left with an unwinnable
  /// board. A tile parked in a help box is already off the pile, so it does
  /// not hold the win back.
  void _checkWin() {
    if (status == MoveKind.lost || waitingForHelp) return;
    if (tilesLeft > 0) return;
    tray.clear();
    status = MoveKind.won;
    score += 200;
  }

  /// My own box is slot 0; it takes a tile only while it is open and empty.
  int _firstFreeStorageSlot() {
    if (storage[0] == null && boxLocked[0] == 0) return 0;
    return -1;
  }

  /// Closes the pile up after tiles leave. A whole row or column that emptied
  /// out is removed by shifting every remaining tile by exactly one cell, so
  /// all layers move together and the half-tile offsets between them are
  /// preserved instead of being pulled out of step.
  void _compactPile() {
    for (int pass = 0; pass < 6; pass++) {
      final Set<int> rows = <int>{};
      final Set<int> cols = <int>{};
      for (final BoardTile t in tiles) {
        if (!t.onBoard) continue;
        rows.add(t.y.floor());
        cols.add(t.x.floor());
      }
      if (rows.isEmpty) return;
      int minRow = rows.first;
      int maxRow = rows.first;
      for (final int r in rows) {
        if (r < minRow) minRow = r;
        if (r > maxRow) maxRow = r;
      }
      int minCol = cols.first;
      int maxCol = cols.first;
      for (final int c in cols) {
        if (c < minCol) minCol = c;
        if (c > maxCol) maxCol = c;
      }
      int? emptyRow;
      for (int r = minRow; r <= maxRow; r++) {
        if (!rows.contains(r)) {
          emptyRow = r;
          break;
        }
      }
      if (emptyRow != null) {
        for (final BoardTile t in tiles) {
          if (t.onBoard && t.y >= emptyRow) t.y -= 1.0;
        }
        continue;
      }
      int? emptyCol;
      for (int c = minCol; c <= maxCol; c++) {
        if (!cols.contains(c)) {
          emptyCol = c;
          break;
        }
      }
      if (emptyCol != null) {
        for (final BoardTile t in tiles) {
          if (t.onBoard && t.x >= emptyCol) t.x -= 1.0;
        }
        continue;
      }
      return;
    }
  }

  void updateCovered() {
    _compactPile();
    final live = tiles.where((t) => t.onBoard).toList();
    for (final tile in live) {
      tile.covered = false;
    }
    for (final lower in live) {
      for (final upper in live) {
        // KIVOO_ANY_OVERLAP: one tile covers another as soon as their cells
        // overlap at all, however thin the sliver. Same-layer neighbours never
        // cover each other, whatever their drawn bleed looks like.
        if (upper.layer > lower.layer &&
            (upper.x - lower.x).abs() < 1.0 &&
            (upper.y - lower.y).abs() < 1.0) {
          lower.covered = true;
          break;
        }
      }
    }
  }

  /// A nudge for the hint button: the first move of the known solution that is
  /// available right now.
  BoardTile? hintTile() {
    for (final id in solutionOrder) {
      final tile = tileById(id);
      if (tile != null && tile.onBoard && !tile.covered) return tile;
    }
    for (final tile in tiles) {
      if (tile.onBoard && !tile.covered) return tile;
    }
    return null;
  }

  // --------------------------------------------------------------- snapshots

  /// Compact JSON-friendly picture of this player's board, so a spectator can
  /// rebuild it on an engine dealt from the same seed.
  Map<String, dynamic> snapshot() {
    String enc(BoardTile t) => '${t.id}:${kTileSymbols.indexOf(t.symbol)}';
    final onBoard = tiles.where((t) => t.onBoard).toList();
    return <String, dynamic>{
      'b': onBoard.map((t) => t.id).toList(),
      'y': String.fromCharCodes(
        onBoard.map((t) => 97 + max(0, kTileSymbols.indexOf(t.symbol))),
      ),
      'r': tray.map(enc).toList(),
      's': storage.map((t) => t == null ? '' : enc(t)).toList(),
      'u': unlockedStorage,
      'c': cleared,
      'n': totalTiles,
    };
  }

  /// Rebuilds the state from [snapshot]. Only valid on an engine dealt with
  /// the same level and seed as the one that produced it.
  void applySnapshot(Map<String, dynamic> snap) {
    final boardIds = (snap['b'] as List).map((e) => (e as num).toInt()).toList();
    final symbols = (snap['y'] as String).codeUnits;
    for (final t in tiles) {
      t.onBoard = false;
    }
    for (var i = 0; i < boardIds.length && i < symbols.length; i++) {
      final id = boardIds[i];
      if (id < 0 || id >= tiles.length) continue;
      tiles[id]
        ..onBoard = true
        ..symbol = kTileSymbols[(symbols[i] - 97).clamp(0, kTileSymbols.length - 1)];
    }
    BoardTile? decode(String raw) {
      if (raw.isEmpty) return null;
      final parts = raw.split(':');
      final id = int.tryParse(parts[0]) ?? -1;
      final sym = int.tryParse(parts.length > 1 ? parts[1] : '') ?? 0;
      if (id < 0 || id >= tiles.length) return null;
      return tiles[id]
        ..onBoard = false
        ..symbol = kTileSymbols[sym.clamp(0, kTileSymbols.length - 1)];
    }

    tray
      ..clear()
      ..addAll((snap['r'] as List).map((e) => decode(e as String)).whereType<BoardTile>());
    final stored = (snap['s'] as List).map((e) => decode(e as String)).toList();
    for (var i = 0; i < storage.length; i++) {
      storage[i] = i < stored.length ? stored[i] : null;
    }
    unlockedStorage = (snap['u'] as num?)?.toInt() ?? unlockedStorage;
    cleared = (snap['c'] as num?)?.toInt() ?? cleared;
    updateCovered();
  }
}



