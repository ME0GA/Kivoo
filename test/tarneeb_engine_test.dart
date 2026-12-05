import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/tarneeb/tarneeb_engine.dart';

void main() {
  group('tarneebFullDeck', () {
    test('has 52 unique cards, A high per suit', () {
      final deck = tarneebFullDeck();
      expect(deck.length, 52);
      expect(deck.map((c) => c.id).toSet().length, 52);
      expect(deck, contains(const TarneebCard('AS', 'A', 'S')));
      expect(deck, contains(const TarneebCard('10H', '10', 'H')));
      expect(deck, contains(const TarneebCard('QD', 'Q', 'D')));
      expect(deck, contains(const TarneebCard('2C', '2', 'C')));
      for (final card in deck) {
        expect(tarneebSuits, contains(card.suit));
      }
      expect(const TarneebCard('AS', 'A', 'S').rankValue, 14);
      expect(const TarneebCard('KH', 'K', 'H').rankValue, 13);
      expect(const TarneebCard('QD', 'Q', 'D').rankValue, 12);
      expect(const TarneebCard('JC', 'J', 'C').rankValue, 11);
      expect(const TarneebCard('2S', '2', 'S').rankValue, 2);
    });
  });

  group('tarneebDeal', () {
    test('4 players: 13 each, all 52 cards exactly once', () {
      final hands = tarneebDeal(Random(1));
      expect(hands.length, 4);
      for (final hand in hands) {
        expect(hand.length, 13);
      }
      final all = hands.expand((h) => h).toList();
      expect(all.map((c) => c.id).toSet().length, 52);
    });

    test('seeded deal is reproducible', () {
      final a = tarneebDeal(Random(42));
      final b = tarneebDeal(Random(42));
      expect(a, b);
    });
  });

  group('tarneebBidIsLegal', () {
    test('minimum bid is 7 with no bid yet', () {
      expect(tarneebBidIsLegal(7, 0), isTrue);
      expect(tarneebBidIsLegal(6, 0), isFalse);
      expect(tarneebBidIsLegal(0, 0), isFalse);
    });

    test('each new bid must strictly exceed the current bid', () {
      expect(tarneebBidIsLegal(8, 7), isTrue);
      expect(tarneebBidIsLegal(7, 7), isFalse);
      expect(tarneebBidIsLegal(6, 7), isFalse);
      expect(tarneebBidIsLegal(13, 12), isTrue);
      expect(tarneebBidIsLegal(13, 13), isFalse);
    });

    test('maximum bid is 13', () {
      expect(tarneebBidIsLegal(13, 0), isTrue);
      expect(tarneebBidIsLegal(14, 0), isFalse);
    });
  });

  group('tarneebTrickWinnerIndex', () {
    TarneebCard card(String id) => TarneebCard.fromId(id);

    test('no trump: highest card of the led suit wins', () {
      final trick = [card('10S'), card('KS'), card('AS'), card('2S')];
      expect(tarneebTrickWinnerIndex(trick, null), 2);
    });

    test('no trump: a higher off-suit card does not win', () {
      final trick = [card('10S'), card('AH'), card('KS'), card('2D')];
      expect(tarneebTrickWinnerIndex(trick, null), 2);
    });

    test('a trump beats the led suit, even a low one', () {
      final trick = [card('AS'), card('2H'), card('KS'), card('QD')];
      expect(tarneebTrickWinnerIndex(trick, 'H'), 1);
    });

    test('higher trump beats lower trump', () {
      final trick = [card('AS'), card('5H'), card('KH'), card('QD')];
      expect(tarneebTrickWinnerIndex(trick, 'H'), 2);
    });

    test('ace of the led suit beats the king', () {
      final trick = [card('KS'), card('AS'), card('QS'), card('JS')];
      expect(tarneebTrickWinnerIndex(trick, null), 1);
    });
  });

  group('tarneebLegalIndices', () {
    TarneebCard card(String id) => TarneebCard.fromId(id);

    test('leading the trick: any card is legal', () {
      final hand = [card('AS'), card('10H'), card('2C')];
      expect(tarneebLegalIndices(hand, null), [0, 1, 2]);
    });

    test('holding the led suit: only that suit is legal', () {
      final hand = [card('AS'), card('10H'), card('KS'), card('2C')];
      expect(tarneebLegalIndices(hand, 'S'), [0, 2]);
    });

    test('void in the led suit: any card is legal', () {
      final hand = [card('AH'), card('10H'), card('2C')];
      expect(tarneebLegalIndices(hand, 'S'), [0, 1, 2]);
    });
  });

  group('tarneebHandScore', () {
    test('bidding team makes the bid: +bid for the bidding team', () {
      final score = tarneebHandScore(
        bid: 7,
        biddingTeam: 0,
        biddingTeamTricks: 7,
      );
      expect(score.scoredTeam, 0);
      expect(score.points, 7);
    });

    test('bidding team takes more than the bid: still +bid', () {
      final score = tarneebHandScore(
        bid: 8,
        biddingTeam: 1,
        biddingTeamTricks: 11,
      );
      expect(score.scoredTeam, 1);
      expect(score.points, 8);
    });

    test('bidding team falls short: the other team scores +bid', () {
      final score = tarneebHandScore(
        bid: 9,
        biddingTeam: 0,
        biddingTeamTricks: 8,
      );
      expect(score.scoredTeam, 1);
      expect(score.points, 9);
    });

    test('one trick short still loses the hand', () {
      final score = tarneebHandScore(
        bid: 10,
        biddingTeam: 1,
        biddingTeamTricks: 9,
      );
      expect(score.scoredTeam, 0);
      expect(score.points, 10);
    });
  });

  group('tarneebMatchTarget', () {
    test('first team to 41 match points wins', () {
      expect(tarneebMatchTarget, 41);
    });
  });

  group('tarneebSortHand', () {
    test('groups by suit, A high first within each suit', () {
      final hand = [
        const TarneebCard('2C', '2', 'C'),
        const TarneebCard('AH', 'A', 'H'),
        const TarneebCard('KS', 'K', 'S'),
        const TarneebCard('10H', '10', 'H'),
        const TarneebCard('AS', 'A', 'S'),
        const TarneebCard('QD', 'Q', 'D'),
      ];
      final sorted = tarneebSortHand(hand).map((c) => c.id).toList();
      expect(sorted, ['AS', 'KS', 'AH', '10H', 'QD', '2C']);
    });
  });

  group('tarneebTeamOf', () {
    test('partners sit opposite: seats 0&2 vs 1&3', () {
      expect(tarneebTeamOf(0), 0);
      expect(tarneebTeamOf(2), 0);
      expect(tarneebTeamOf(1), 1);
      expect(tarneebTeamOf(3), 1);
    });
  });
}
