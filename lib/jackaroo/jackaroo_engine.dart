import 'dart:math';

/// Pure Jackaroo rules — no Flutter imports, so this file is unit-testable
/// on its own. The server (Mega_Server/partyGames.js) implements the same
/// rules authoritatively; the client only renders state and sends intents,
/// and uses these helpers for local display math (legal moves, counts) —
/// never to decide an outcome.
///
/// Standard 4-player, 2-team variant: partners are opposite seats
/// (0&2 vs 1&3). Shared 52-cell ring, starts at 0/13/26/39, 5-cell home
/// stretch each, journey 56 (like Ludo).
///
/// A marble's journey is one progress number:
/// * -2 removed (player left), -1 in base, 0..50 on the ring,
///   51..55 in the home stretch, 56 finished.
/// The ring cell just before a player's own start is the home-entry gap:
/// a marble never lands there by moving, so a swap onto it is illegal.
///
/// Bring-out: on a die 6 or 1 a marble may come out of base onto the
/// start cell and the card is still played the same turn. Bringing a
/// marble out kills opponents on the start cell — the one exception to
/// safe start cells. A marble of my own on the start blocks the exit.
/// A K or Joker may bring a marble out as the card's own effect instead
/// of moving. Spending a card on a pure die bring-out (no card move
/// possible) is a legal play, which is what makes "pass only when no
/// bring-out is possible" coherent.

/// Start cell of each seat on the shared 52-cell ring.
const List<int> jackarooStarts = <int>[0, 13, 26, 39];

/// The 4 start cells are SAFE: landing on one by a card move kills
/// nobody (bring-out is the only exception).
const Set<int> jackarooSafeCells = <int>{0, 13, 26, 39};

/// Progress value of a finished marble (56 steps from the start cell).
const int jackarooHome = 56;

/// Cards dealt to each player at the start and on empty hand.
const int jackarooHandSize = 4;

/// Team of a seat: seats 0&2 are team 0, seats 1&3 are team 1.
int jackarooTeamOf(int seat) => seat % 2;

bool jackarooIsOpponent(int seat, int other) => seat % 2 != other % 2;

/// Ring cell for a marble at [progress], or -1 when it is in base, in
/// the home stretch, finished, or removed.
int jackarooAbsoluteCell(int seat, int progress) {
  if (progress < 0 || progress > 50) return -1;
  return (jackarooStarts[seat] + progress) % 52;
}

/// Ring cell from the grid point of view: the ring is the perimeter of a
/// 14x14 grid, walked clockwise from the top-left corner.
(int, int) jackarooCellRowCol(int absCell) {
  if (absCell <= 13) return (0, absCell);
  if (absCell <= 26) return (absCell - 13, 13);
  if (absCell <= 39) return (13, 39 - absCell);
  return (52 - absCell, 0);
}

/// Home-stretch cell [homeIndex] (0..4) of [seat] on the 14x14 grid.
(int, int) jackarooHomeRowCol(int seat, int homeIndex) {
  switch (seat) {
    case 0:
      return (1, 1 + homeIndex);
    case 1:
      return (1 + homeIndex, 12);
    case 2:
      return (12, 12 - homeIndex);
    default:
      return (12 - homeIndex, 1);
  }
}

/// The finish pocket of [seat] on the 14x14 grid (just past the home
/// stretch, towards the middle).
(int, int) jackarooFinishRowCol(int seat) {
  switch (seat) {
    case 0:
      return (1, 6);
    case 1:
      return (6, 12);
    case 2:
      return (12, 7);
    default:
      return (7, 1);
  }
}

class JackarooCard {
  const JackarooCard(this.id, this.rank, this.suit);

  /// Parses a server card id: 'AS', '10D', 'KH', 'Joker1', 'Joker2'.
  factory JackarooCard.fromId(String id) {
    if (id == 'Joker1' || id == 'Joker2') {
      return JackarooCard(id, 'Joker', '');
    }
    return JackarooCard(
      id,
      id.substring(0, id.length - 1),
      id.substring(id.length - 1),
    );
  }

  /// Server id, unique across the 54-card deck.
  final String id;

  /// 'A', '2'..'10', 'J', 'Q', 'K', 'Joker'.
  final String rank;

  /// 'S', 'H', 'D', 'C', '' for a joker.
  final String suit;

  bool get isAce => rank == 'A';
  bool get isJack => rank == 'J';
  bool get isKing => rank == 'K';
  bool get isJoker => rank == 'Joker';
  bool get isQueen => rank == 'Q';

  /// Fixed steps for 2..10 (face value), Q = 12, K = 13, Joker = 15.
  /// Null for A (player chooses 1 or 11) and J (swap, no steps).
  int? get fixedSteps {
    if (isQueen) return 12;
    if (isKing) return 13;
    if (isJoker) return 15;
    final n = int.tryParse(rank);
    if (n != null && n >= 2 && n <= 10) return n;
    return null;
  }

  String get suitSymbol {
    switch (suit) {
      case 'S':
        return '♠';
      case 'H':
        return '♥';
      case 'D':
        return '♦';
      case 'C':
        return '♣';
      default:
        return '';
    }
  }

  bool get isRed => suit == 'H' || suit == 'D';

  @override
  bool operator ==(Object other) => other is JackarooCard && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}

/// The full 54-card deck: 52 cards + 2 jokers.
List<JackarooCard> jackarooFullDeck() {
  const ranks = <String>[
    'A', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'J', 'Q', 'K',
  ];
  const suits = <String>['S', 'H', 'D', 'C'];
  final deck = <JackarooCard>[];
  for (final s in suits) {
    for (final r in ranks) {
      deck.add(JackarooCard('$r$s', r, s));
    }
  }
  deck.add(const JackarooCard('Joker1', 'Joker', ''));
  deck.add(const JackarooCard('Joker2', 'Joker', ''));
  return deck;
}

class JackarooDeal {
  const JackarooDeal({required this.hands, required this.deck});

  /// One hand per player, 4 cards each.
  final List<List<JackarooCard>> hands;

  /// The cards left in the deck after the deal.
  final List<JackarooCard> deck;
}

/// Shuffles the 54-card deck and deals 4 cards to each of [playerCount]
/// players. Pass a seeded [Random] in tests for a reproducible deal.
JackarooDeal jackarooDeal(int playerCount, [Random? random]) {
  assert(playerCount == 4);
  final deck = jackarooFullDeck()..shuffle(random ?? Random());
  final hands = <List<JackarooCard>>[
    for (var i = 0; i < playerCount; i++)
      deck.sublist(i * jackarooHandSize, (i + 1) * jackarooHandSize).toList(),
  ];
  return JackarooDeal(
    hands: hands,
    deck: deck.sublist(playerCount * jackarooHandSize).toList(),
  );
}

/// Counts of one player's marbles: in base, in the home stretch,
/// finished. Removed (-2) marbles count nowhere.
({int base, int home, int finished}) jackarooCounts(List<int> marbles) {
  var base = 0;
  var home = 0;
  var finished = 0;
  for (final p in marbles) {
    if (p == -1) {
      base++;
    } else if (p >= 51 && p <= 55) {
      home++;
    } else if (p == jackarooHome) {
      finished++;
    }
  }
  return (base: base, home: home, finished: finished);
}

bool jackarooAllHome(List<int> marbles) =>
    marbles.every((p) => p == jackarooHome);

/// True when the player may bring a marble out with the die: die is 6
/// or 1, a marble is in base, and no own marble blocks the start cell.
bool jackarooCanBringOut(List<List<int>> marbles, int seat, int die) {
  if (die != 1 && die != 6) return false;
  if (!marbles[seat].contains(-1)) return false;
  return !jackarooStartBlocked(marbles, seat);
}

bool jackarooStartBlocked(List<List<int>> marbles, int seat) {
  final start = jackarooStarts[seat];
  for (var k = 0; k < 4; k++) {
    if (jackarooAbsoluteCell(seat, marbles[seat][k]) == start) return true;
  }
  return false;
}

enum JackarooMoveKind { move, bringOut, swap }

/// One legal play of one card. Mirrors the server's action object
/// (partyGames.js jackarooAction) field for field, so the client sends
/// exactly what the server validates.
class JackarooMove {
  const JackarooMove({
    required this.cardIndex,
    required this.kind,
    this.marble = -1,
    this.steps = 0,
    this.aceChoice = 0,
    this.targetSeat = -1,
    this.targetMarble = -1,
    this.dieBringOut = false,
  });

  /// Index of the played card in the player's hand.
  final int cardIndex;

  final JackarooMoveKind kind;

  /// My marble: the moved marble, the swapped marble, or -1.
  final int marble;

  /// Steps for a move (1..15).
  final int steps;

  /// For an Ace move: the chosen value, 1 or 11. 0 otherwise.
  final int aceChoice;

  /// Swap target: opponent seat and their marble index.
  final int targetSeat;
  final int targetMarble;

  /// The die (6/1) brings a marble out first, then the card action runs.
  final bool dieBringOut;

  /// The wire payload for `jackarooPlay`.
  Map<String, dynamic> toAction() => <String, dynamic>{
    'kind': kind.name,
    'marble': marble,
    'steps': steps,
    'aceChoice': aceChoice,
    'targetSeat': targetSeat,
    'targetMarble': targetMarble,
    'dieBringOut': dieBringOut,
  };

  @override
  String toString() =>
      'JackarooMove(card:$cardIndex $kind marble:$marble steps:$steps '
      'ace:$aceChoice target:$targetSeat/$targetMarble dieOut:$dieBringOut)';
}

JackarooMove _action(
  int card,
  JackarooMoveKind kind, {
  int marble = -1,
  int steps = 0,
  int aceChoice = 0,
  int targetSeat = -1,
  int targetMarble = -1,
  bool dieBringOut = false,
}) => JackarooMove(
  cardIndex: card,
  kind: kind,
  marble: marble,
  steps: steps,
  aceChoice: aceChoice,
  targetSeat: targetSeat,
  targetMarble: targetMarble,
  dieBringOut: dieBringOut,
);

/// Every legal play for [seat] with this [hand] and [die], on the board
/// [marbles] (progress per seat per marble). Empty means the player must
/// pass. Must stay identical to the server's jackarooLegal.
List<JackarooMove> jackarooLegalMoves({
  required List<JackarooCard> hand,
  required int die,
  required List<List<int>> marbles,
  required int seat,
}) {
  if (die <= 0) return const <JackarooMove>[];
  final out = <JackarooMove>[];
  final mine = marbles[seat];
  final dieOut = jackarooCanBringOut(marbles, seat, die);
  final startFree = !jackarooStartBlocked(marbles, seat);
  final hasBase = mine.contains(-1);
  for (var ci = 0; ci < hand.length; ci++) {
    final card = hand[ci];
    if (card.isJack) {
      // Swap one of my track marbles with any opponent track marble
      // (neither in base nor in the home stretch).
      for (var m = 0; m < 4; m++) {
        final p = mine[m];
        if (p < 0 || p > 50) continue;
        final myAbs = jackarooAbsoluteCell(seat, p);
        for (var o = 0; o < 4; o++) {
          if (!jackarooIsOpponent(seat, o)) continue;
          for (var k = 0; k < 4; k++) {
            final q = marbles[o][k];
            if (q < 0 || q > 50) continue;
            final oppAbs = jackarooAbsoluteCell(o, q);
            // The cell just before a start is the home-entry gap: it has
            // no progress value, so a swap landing there is illegal.
            if ((oppAbs - jackarooStarts[seat] + 52) % 52 == 51) continue;
            if ((myAbs - jackarooStarts[o] + 52) % 52 == 51) continue;
            out.add(
              _action(
                ci,
                JackarooMoveKind.swap,
                marble: m,
                targetSeat: o,
                targetMarble: k,
              ),
            );
            if (dieOut) {
              out.add(
                _action(
                  ci,
                  JackarooMoveKind.swap,
                  marble: m,
                  targetSeat: o,
                  targetMarble: k,
                  dieBringOut: true,
                ),
              );
            }
          }
        }
      }
      continue;
    }
    final stepsList = card.isAce
        ? const <int>[1, 11]
        : <int>[card.fixedSteps ?? 0];
    for (final steps in stepsList) {
      if (steps <= 0) continue;
      for (var m = 0; m < 4; m++) {
        final p = mine[m];
        if (p >= 0 && p <= 55 && p + steps <= jackarooHome) {
          out.add(
            _action(
              ci,
              JackarooMoveKind.move,
              marble: m,
              steps: steps,
              aceChoice: card.isAce ? steps : 0,
            ),
          );
          if (dieOut) {
            out.add(
              _action(
                ci,
                JackarooMoveKind.move,
                marble: m,
                steps: steps,
                aceChoice: card.isAce ? steps : 0,
                dieBringOut: true,
              ),
            );
          }
        } else if (p == -1 && dieOut) {
          // A base marble moves only via the die bring-out, then the card.
          out.add(
            _action(
              ci,
              JackarooMoveKind.move,
              marble: m,
              steps: steps,
              aceChoice: card.isAce ? steps : 0,
              dieBringOut: true,
            ),
          );
        }
      }
    }
    // Bring a marble out as the card's own effect (K / Joker), or spend
    // any card on the die bring-out when the exit is open. Either way
    // exactly one marble comes out and the card is consumed.
    if (hasBase && startFree && ((card.isKing || card.isJoker) || dieOut)) {
      out.add(_action(ci, JackarooMoveKind.bringOut));
    }
  }
  return out;
}

/// Applies a legal [move] to a copy of [marbles] and returns the new
/// board plus how many opponent marbles were killed. Mirrors the
/// server's jackarooApply. Throws [ArgumentError] on a move that is not
/// legal for this board (the server is the authority; the client only
/// ever sends moves from [jackarooLegalMoves]).
({List<List<int>> marbles, int killed}) jackarooApplyMove(
  List<List<int>> marbles,
  int seat,
  JackarooMove move,
) {
  final next = marbles.map((m) => m.toList()).toList();
  var killed = 0;

  int bringOut(int marbleIndex) {
    final i = marbleIndex >= 0 ? marbleIndex : next[seat].indexOf(-1);
    if (i < 0 || next[seat][i] != -1) return 0;
    if (jackarooStartBlocked(next, seat)) return 0;
    next[seat][i] = 0;
    final start = jackarooStarts[seat];
    var k = 0;
    for (var o = 0; o < 4; o++) {
      if (!jackarooIsOpponent(seat, o)) continue;
      for (var m = 0; m < 4; m++) {
        if (jackarooAbsoluteCell(o, next[o][m]) == start) {
          next[o][m] = -1;
          k++;
        }
      }
    }
    return k;
  }

  if (move.dieBringOut) {
    final baseMarble = next[seat][move.marble] == -1 ? move.marble : -1;
    killed += bringOut(baseMarble);
  }
  switch (move.kind) {
    case JackarooMoveKind.bringOut:
      killed += bringOut(-1);
    case JackarooMoveKind.move:
      var p = next[seat][move.marble];
      if (p == -1) p = 0; // just brought out by the die
      final np = p + move.steps;
      if (np > jackarooHome) {
        throw ArgumentError('Move overshoots home: $p + ${move.steps}');
      }
      next[seat][move.marble] = np;
      if (np <= 50) {
        final abs = jackarooAbsoluteCell(seat, np);
        if (!jackarooSafeCells.contains(abs)) {
          for (var o = 0; o < 4; o++) {
            if (!jackarooIsOpponent(seat, o)) continue;
            for (var k = 0; k < 4; k++) {
              if (jackarooAbsoluteCell(o, next[o][k]) == abs) {
                next[o][k] = -1;
                killed++;
              }
            }
          }
        }
      }
    case JackarooMoveKind.swap:
      final myAbs = jackarooAbsoluteCell(seat, next[seat][move.marble]);
      final oppAbs = jackarooAbsoluteCell(
        move.targetSeat,
        next[move.targetSeat][move.targetMarble],
      );
      if (myAbs < 0 || oppAbs < 0) {
        throw ArgumentError('Swap needs two track marbles');
      }
      next[seat][move.marble] =
          (oppAbs - jackarooStarts[seat] + 52) % 52;
      next[move.targetSeat][move.targetMarble] =
          (myAbs - jackarooStarts[move.targetSeat] + 52) % 52;
  }
  return (marbles: next, killed: killed);
}

/// The winning team (0 or 1), or -1. A team wins when every player
/// still in the game ([gone] is false) has all 4 marbles home. A player
/// who left no longer counts — their partner alone can win the team.
int jackarooWinnerTeam(List<List<int>> marbles, List<bool> gone) {
  for (var t = 0; t < 2; t++) {
    final seats = t == 0 ? const <int>[0, 2] : const <int>[1, 3];
    var alive = false;
    var allHome = true;
    for (final s in seats) {
      if (gone[s]) continue;
      alive = true;
      if (!jackarooAllHome(marbles[s])) allHome = false;
    }
    if (alive && allHome) return t;
  }
  return -1;
}
