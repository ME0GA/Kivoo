import 'dart:math';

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
  final double x;
  final double y;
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

/// Difficulty of one round.
class TripleTileLevel {
  const TripleTileLevel({
    required this.number,
    required this.columns,
    required this.rows,
    required this.layers,
    required this.symbolCount,
    required this.seconds,
  });

  final int number;
  final int columns;
  final int rows;
  final int layers;
  final int symbolCount;
  final int seconds;

  /// Gentle ramp: the board grows, more symbols appear, the clock tightens.
  factory TripleTileLevel.forNumber(int number) {
    final n = number < 1 ? 1 : number;
    final columns = (6 + (n - 1) ~/ 3).clamp(6, 8);
    final rows = (6 + (n - 1) ~/ 4).clamp(6, 7);
    final layers = (3 + (n - 1) ~/ 4).clamp(3, 4);
    final symbols = (7 + (n - 1) ~/ 2).clamp(7, 12);
    final seconds = (210 - (n - 1) * 8).clamp(120, 210);
    return TripleTileLevel(
      number: n,
      columns: columns,
      rows: rows,
      layers: layers,
      symbolCount: symbols,
      seconds: seconds,
    );
  }
}

/// Symbols drawn from the reference game's desert-market mix: food plus
/// household items, so the pile reads like the original.
const List<String> kTileSymbols = <String>[
  '🥩', '🧦', '🧀', '🥛', '🌵', '🪔', '🥕', '🍰',
  '☕', '🍩', '🍇', '🍉', '🍓', '🍋', '🍑', '🌽',
  '🍅', '🥑', '🍄', '🍤', '🍦', '🍬', '🫖', '🧺',
];

class TripleTileEngine {
  TripleTileEngine({required this.level, int? seed})
    : _rng = Random(seed ?? DateTime.now().microsecondsSinceEpoch) {
    deal();
  }

  final TripleTileLevel level;
  final Random _rng;

  static const int trayLimit = 7;
  static const int storageSlots = 3;

  /// How many times per round the team can rescue a full tray.
  static const int maxRescues = 3;

  final List<BoardTile> tiles = <BoardTile>[];
  final List<BoardTile> tray = <BoardTile>[];
  final List<BoardTile?> storage = List<BoardTile?>.filled(storageSlots, null);

  int unlockedStorage = 1;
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

  int _nextGiftId = -1;

  /// Tile ids in one valid removal order. Used by tests and by the hint logic.
  List<int> solutionOrder = <int>[];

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
    }
    unlockedStorage = 1;
    hammerCharges = 2;
    undoCharges = 3;
    shuffleCharges = 2;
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
    _nextGiftId = -1;

    final specs = _buildLayout();
    final pool = List<String>.of(kTileSymbols)..shuffle(_rng);
    final symbols = pool.take(level.symbolCount).toList();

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
    for (var attempt = 0; attempt < 40 && !assigned; attempt++) {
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
    }

    _newOrder();
    updateCovered();
  }

  /// Builds the pile: full layers, each one offset by half a tile so it
  /// overlaps the layer below, with a few holes so the silhouette is ragged.
  List<TileSpec> _buildLayout() {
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
          final holeChance = 0.10 + layer * 0.07;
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

    while (remaining.isNotEmpty) {
      final free = _freeAmong(remaining);
      if (free.isEmpty) return null;

      final tripleSymbols = pool.entries
          .where((e) => e.value >= 3)
          .map((e) => e.key)
          .toList()
        ..shuffle(_rng);

      var placed = false;
      if (free.length >= 3) {
        for (final symbol in tripleSymbols) {
          final picks = List<BoardTile>.of(free)..shuffle(_rng);
          final chosen = picks.take(3).toList();
          for (final tile in chosen) {
            tile.symbol = symbol;
            remaining.remove(tile);
            order.add(tile.id);
          }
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

  List<BoardTile> _freeAmong(List<BoardTile> candidates) {
    final free = <BoardTile>[];
    for (final tile in candidates) {
      var covered = false;
      for (final other in candidates) {
        if (identical(other, tile)) continue;
        if (other.layer > tile.layer &&
            (other.x - tile.x).abs() < 0.99 &&
            (other.y - tile.y).abs() < 0.99) {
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
    if (rescuesLeft > 0) {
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

  /// The player stops waiting and accepts the loss.
  MoveOutcome giveUp() {
    if (!isStuck) return const MoveOutcome(MoveKind.none);
    waitingForHelp = false;
    status = MoveKind.lost;
    return const MoveOutcome(MoveKind.lost);
  }

  /// Moves a playable tile into the storage box (long press).
  MoveOutcome sendToStorage(int id) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    final tile = tileById(id);
    if (tile == null || !tile.onBoard) {
      return const MoveOutcome(MoveKind.none);
    }
    if (tile.covered) return MoveOutcome(MoveKind.blocked, tile: tile);
    final slot = _firstFreeStorageSlot();
    if (slot < 0) return MoveOutcome(MoveKind.storageFull, tile: tile);

    tile.onBoard = false;
    cleared += 1;
    storage[slot] = tile;
    updateCovered();
    _checkWin();
    return MoveOutcome(MoveKind.moved, tile: tile);
  }

  /// Pulls a stored tile back into the tray.
  MoveOutcome takeFromStorage(int slot) {
    if (isOver) return const MoveOutcome(MoveKind.none);
    if (waitingForHelp) return const MoveOutcome(MoveKind.stuck);
    if (slot < 0 || slot >= storage.length) {
      return const MoveOutcome(MoveKind.storageEmpty);
    }
    if (slot >= unlockedStorage) {
      return const MoveOutcome(MoveKind.blocked);
    }
    final tile = storage[slot];
    if (tile == null) return const MoveOutcome(MoveKind.storageEmpty);
    if (tray.length >= trayLimit) {
      return _fillTray(tile);
    }

    storage[slot] = null;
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

  /// A teammate drops a tile into the public storage for the player.
  /// Returns the gifted tile, or null when there is no free unlocked slot.
  BoardTile? teammateDeposit(String symbol, String teammateName) {
    if (isOver || waitingForHelp) return null;
    final slot = _firstFreeStorageSlot();
    if (slot < 0) return null;
    final tile = BoardTile(id: _nextGiftId--, x: 0, y: 0, layer: 0)
      ..symbol = symbol
      ..onBoard = false
      ..isGift = true
      ..giftedBy = teammateName;
    storage[slot] = tile;
    return tile;
  }

  /// A teammate takes a stored tile for their own board.
  BoardTile? teammateTake(int slot) {
    if (isOver || waitingForHelp) return null;
    if (slot < 0 || slot >= storage.length) return null;
    final tile = storage[slot];
    if (tile == null) return null;
    storage[slot] = null;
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
        _unlockStorage();
        return matched;
      }
    }
    combo = 0;
    return const <BoardTile>[];
  }

  void _unlockStorage() {
    if (unlockedStorage == 1 && matches >= 2) unlockedStorage = 2;
    if (unlockedStorage == 2 && matches >= 5) unlockedStorage = 3;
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
      _newOrder();
    }
  }

  /// The round is won as soon as the pile and the storage box are empty.
  /// Tray leftovers at that point are simply swept away: symbols are dealt in
  /// threes, but the hammer can break a group, and a player should never be
  /// left with an unwinnable board.
  void _checkWin() {
    if (status == MoveKind.lost || waitingForHelp) return;
    if (tilesLeft > 0) return;
    if (storage.any((t) => t != null)) return;
    tray.clear();
    status = MoveKind.won;
    score += 200;
  }

  int _firstFreeStorageSlot() {
    for (var i = 0; i < unlockedStorage && i < storage.length; i++) {
      if (storage[i] == null) return i;
    }
    return -1;
  }

  void updateCovered() {
    final live = tiles.where((t) => t.onBoard).toList();
    for (final tile in live) {
      tile.covered = false;
    }
    for (final lower in live) {
      for (final upper in live) {
        if (upper.layer > lower.layer &&
            (upper.x - lower.x).abs() < 0.99 &&
            (upper.y - lower.y).abs() < 0.99) {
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
}
