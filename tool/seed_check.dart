import '../lib/tile_match/triple_tile_engine.dart';

String board(TripleTileEngine e) =>
    e.tiles.map((t) => '${t.x},${t.y},${t.layer},${t.symbol}').join('|');

void main() {
  const int seed = 20261203;
  final a = TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
  final b = TripleTileEngine(level: TripleTileLevel.grand(), seed: seed);
  final c = TripleTileEngine(level: TripleTileLevel.grand(), seed: seed + 1);
  final String ba = board(a);
  final String bb = board(b);
  final String bc = board(c);
  final Set<String> spots = <String>{};
  final Set<int> layers = <int>{};
  double maxX = 0, maxY = 0;
  for (final t in a.tiles) {
    spots.add('${t.x}:${t.y}:${t.layer}');
    layers.add(t.layer);
    if (t.x > maxX) maxX = t.x;
    if (t.y > maxY) maxY = t.y;
  }
  final Map<String, int> counts = <String, int>{};
  for (final t in a.tiles) {
    counts[t.symbol] = (counts[t.symbol] ?? 0) + 1;
  }
  final bool triples = counts.values.every((v) => v % 3 == 0);
  final int free = a.tiles.where((t) => !t.covered).length;
  print('tiles: ${a.tiles.length}');
  print('layers: ${layers.length}');
  print('footprint: ${maxX.toStringAsFixed(2)} x ${maxY.toStringAsFixed(2)} cells');
  print('free at start: $free');
  print('two engines, same seed, identical board: ${ba == bb}');
  print('a different seed gives a different board: ${ba != bc}');
  print('no two tiles share a spot: ${spots.length == a.tiles.length}');
  print('every icon lands in threes: $triples');
  var allClear = true;
  for (final int s in <int>[seed, seed + 1, seed + 7, seed + 99]) {
    final sim = TripleTileEngine(level: TripleTileLevel.grand(), seed: s);
    int played = 0;
    for (final int id in List<int>.of(sim.solutionOrder)) {
      final BoardTile? t = sim.tileById(id);
      if (t != null && t.onBoard) {
        sim.tapTile(id);
        played++;
      }
    }
    final int left = sim.tiles.where((t) => t.onBoard).length;
    print('seed $s: played $played moves, $left tiles left');
    if (left != 0) allClear = false;
  }
  final Map<int, int> cov = <int, int>{};
  for (final t in a.tiles) {
    int n = 0;
    for (final u in a.tiles) {
      if (u.layer > t.layer &&
          (u.x - t.x).abs() < 0.99 &&
          (u.y - t.y).abs() < 0.99) {
        n += 1;
      }
    }
    cov[n] = (cov[n] ?? 0) + 1;
  }
  print('coverage histogram: $cov');
  final bool pass = ba == bb &&
      ba != bc &&
      spots.length == a.tiles.length &&
      triples &&
      allClear &&
      a.tiles.length == 300;
  print(pass ? 'SEEDCHECK PASS' : 'SEEDCHECK FAIL');
  if (!pass) throw StateError('seed check failed');
}
