import 'dart:math';

/// Pure Tarneeb rules — no Flutter imports, so this file is unit-testable
/// on its own. The server (Mega_Server/partyGames.js) implements the same
/// rules authoritatively; the client only renders state and sends intents,
/// and uses these helpers for local display math (legal cards, trick
/// winner) — never to decide an outcome.
///
/// Variant implemented (classic 4-player Tarneeb): 4 players, 2 teams,
/// partners opposite (seats 0&2 vs 1&3), 52-card deck, 13 cards each,
/// A high. Bidding starts after the dealer, clockwise, minimum 7, each
/// bid strictly higher (max 13); 3 passes in a row after a bid end the
/// bidding, the highest bidder picks the trump suit and leads the first
/// trick. Must follow the led suit if able; highest trump wins the trick,
/// else highest card of the led suit. Bidding team takes >= bid tricks
/// -> +bid match points, else the other team scores +bid. First team to
/// 41 match points wins the match. A hand with no bid at all (4 passes)
/// is redealt by the next dealer.
const int tarneebMinBid = 7;
const int tarneebMaxBid = 13;
const int tarneebMatchTarget = 41;
const int tarneebHandCards = 13;
const int tarneebPlayerCount = 4;

/// Team of a seat: seats 0&2 are team 0, seats 1&3 are team 1.
int tarneebTeamOf(int seat) => seat % 2;

/// The 4 suits, in display order.
const List<String> tarneebSuits = <String>['S', 'H', 'D', 'C'];

/// Server trump names ('spades' | 'hearts' | 'diamonds' | 'clubs') keyed by
/// the one-letter suit on the card id.
const Map<String, String> tarneebSuitNames = <String, String>{
  'S': 'spades',
  'H': 'hearts',
  'D': 'diamonds',
  'C': 'clubs',
};

String tarneebSuitLetterToName(String letter) =>
    tarneebSuitNames[letter] ?? '';

String tarneebSuitNameToLetter(String name) {
  for (final entry in tarneebSuitNames.entries) {
    if (entry.value == name) return entry.key;
  }
  return '';
}

class TarneebCard {
  const TarneebCard(this.id, this.rank, this.suit);

  /// Parses a server card id: 'AS', '10D', 'KH', '2C'.
  factory TarneebCard.fromId(String id) {
    return TarneebCard(
      id,
      id.substring(0, id.length - 1),
      id.substring(id.length - 1),
    );
  }

  /// Server id, unique across the 52-card deck.
  final String id;

  /// 'A', 'K', 'Q', 'J', '10'..'2'.
  final String rank;

  /// 'S', 'H', 'D', 'C'.
  final String suit;

  /// A high: A=14, K=13, Q=12, J=11, 10..2 face value.
  int get rankValue {
    switch (rank) {
      case 'A':
        return 14;
      case 'K':
        return 13;
      case 'Q':
        return 12;
      case 'J':
        return 11;
      default:
        return int.tryParse(rank) ?? 0;
    }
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

  /// Server trump name for this card's suit.
  String get suitName => tarneebSuitLetterToName(suit);

  @override
  bool operator ==(Object other) => other is TarneebCard && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => id;
}

/// The full 52-card deck, A high order per suit.
List<TarneebCard> tarneebFullDeck() {
  const ranks = <String>[
    'A',
    'K',
    'Q',
    'J',
    '10',
    '9',
    '8',
    '7',
    '6',
    '5',
    '4',
    '3',
    '2',
  ];
  final deck = <TarneebCard>[];
  for (final suit in tarneebSuits) {
    for (final rank in ranks) {
      deck.add(TarneebCard('$rank$suit', rank, suit));
    }
  }
  return deck;
}

/// Shuffles the 52 cards and deals 13 to each of the 4 players.
/// Pass a seeded [Random] in tests for a reproducible deal.
List<List<TarneebCard>> tarneebDeal([Random? random]) {
  final deck = tarneebFullDeck()..shuffle(random ?? Random());
  return <List<TarneebCard>>[
    for (var i = 0; i < tarneebPlayerCount; i++)
      deck
          .sublist(i * tarneebHandCards, (i + 1) * tarneebHandCards)
          .toList(),
  ];
}

/// A bid is legal when it is within 7..13 and strictly higher than the
/// current bid (0 = no bid yet).
bool tarneebBidIsLegal(int bid, int currentBid) =>
    bid >= tarneebMinBid && bid <= tarneebMaxBid && bid > currentBid;

/// Index of the winning card in [trick] (cards in play order).
/// Highest trump wins; otherwise highest card of the led suit.
/// [trumpSuit] is the one-letter suit ('S'/'H'/'D'/'C') or null.
int tarneebTrickWinnerIndex(List<TarneebCard> trick, String? trumpSuit) {
  assert(trick.isNotEmpty);
  final led = trick[0].suit;
  var best = 0;
  for (var i = 1; i < trick.length; i++) {
    final c = trick[i];
    final b = trick[best];
    final cTrump = trumpSuit != null && c.suit == trumpSuit;
    final bTrump = trumpSuit != null && b.suit == trumpSuit;
    if (cTrump && !bTrump) {
      best = i;
      continue;
    }
    if (!cTrump && bTrump) continue;
    if (cTrump && bTrump) {
      if (c.rankValue > b.rankValue) best = i;
      continue;
    }
    if (c.suit == led && b.suit != led) {
      best = i;
      continue;
    }
    if (c.suit == led && b.suit == led && c.rankValue > b.rankValue) {
      best = i;
    }
  }
  return best;
}

/// Indices of the cards in [hand] that may be played when [ledSuit] was
/// led (null = leading the trick, anything goes). Must follow the led
/// suit when holding it; void in the led suit may play anything.
List<int> tarneebLegalIndices(List<TarneebCard> hand, String? ledSuit) {
  if (ledSuit == null) {
    return List<int>.generate(hand.length, (i) => i);
  }
  final follow = <int>[];
  for (var i = 0; i < hand.length; i++) {
    if (hand[i].suit == ledSuit) follow.add(i);
  }
  if (follow.isNotEmpty) return follow;
  return List<int>.generate(hand.length, (i) => i);
}

/// Who scores a finished hand: the bidding team took [biddingTeamTricks]
/// tricks against a bid of [bid]. Returns the scoring team and the
/// points (always the bid): bidding team scores +bid when it made the
/// bid, otherwise the other team scores +bid.
({int scoredTeam, int points}) tarneebHandScore({
  required int bid,
  required int biddingTeam,
  required int biddingTeamTricks,
}) {
  final made = biddingTeamTricks >= bid;
  return (
    scoredTeam: made ? biddingTeam : 1 - biddingTeam,
    points: bid,
  );
}

/// Hand sorted for display: suits grouped (spades, hearts, diamonds,
/// clubs), A high first within each suit.
List<TarneebCard> tarneebSortHand(List<TarneebCard> hand) {
  final sorted = hand.toList();
  sorted.sort((a, b) {
    final suitOrder = tarneebSuits.indexOf(a.suit) - tarneebSuits.indexOf(b.suit);
    if (suitOrder != 0) return suitOrder;
    return b.rankValue - a.rankValue;
  });
  return sorted;
}
