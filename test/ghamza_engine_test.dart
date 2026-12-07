import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/ghamza/ghamza_engine.dart';

/// غمزة pass-the-phone engine: role dealing, killer caps, elimination,
/// accusation resolution, the clock and the win conditions. The round screen
/// is a thin layer over this file, so these tests are the rules spec in
/// executable form.
void main() {
  List<String> names(int count) =>
      List<String>.generate(count, (int i) => 'لاعب ${i + 1}');

  group('dealing roles', () {
    test('deals one killer by default and marks everyone else innocent', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(11),
      );
      expect(game.players, hasLength(5));
      expect(game.killers, hasLength(1));
      expect(
        game.players.where((GhamzaPlayer p) => p.role == GhamzaRole.innocent),
        hasLength(4),
      );
      expect(game.players.every((GhamzaPlayer p) => p.isAlive), isTrue);
      expect(game.outcome, isNull);
    });

    test('the same seed deals the same killers', () {
      final GhamzaGame a = GhamzaGame.deal(
        names: names(6),
        killerCount: 2,
        random: Random(3),
      );
      final GhamzaGame b = GhamzaGame.deal(
        names: names(6),
        killerCount: 2,
        random: Random(3),
      );
      expect(
        a.killers.map((GhamzaPlayer p) => p.id),
        b.killers.map((GhamzaPlayer p) => p.id),
      );
    });

    test('every seat can be the killer', () {
      final Set<String> killers = <String>{};
      for (int seed = 0; seed < 40; seed++) {
        killers.add(
          GhamzaGame.deal(names: names(4), random: Random(seed)).killer.id,
        );
      }
      expect(killers, containsAll(<String>['p0', 'p1', 'p2', 'p3']));
    });

    test('the killer cap follows the table size', () {
      expect(GhamzaGame.maxKillersFor(4), 1);
      expect(GhamzaGame.maxKillersFor(5), 1);
      expect(GhamzaGame.maxKillersFor(6), 2);
      expect(GhamzaGame.maxKillersFor(8), 2);
      expect(GhamzaGame.maxKillersFor(9), 3);
      expect(GhamzaGame.maxKillersFor(10), 3);
      expect(GhamzaGame.maxKillersFor(11), 4);
      expect(GhamzaGame.maxKillersFor(12), 4);
      expect(GhamzaGame.maxKillersFor(13), 5);
      expect(GhamzaGame.maxKillersFor(14), 5);
      expect(GhamzaGame.maxKillersFor(15), 5);
      expect(GhamzaGame.maxKillersFor(16), 5);
    });

    test('deals up to the cap and refuses more', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(10),
        killerCount: 3,
        random: Random(2),
      );
      expect(game.killers, hasLength(3));
      expect(
        () => GhamzaGame.deal(
          names: names(10),
          killerCount: 4,
          random: Random(2),
        ),
        throwsArgumentError,
      );
      expect(
        () => GhamzaGame.deal(
          names: names(5),
          killerCount: 2,
          random: Random(2),
        ),
        throwsArgumentError,
        reason: 'a table of five can only hold one killer',
      );
    });

    test('rejects fewer than four players', () {
      expect(
        () => GhamzaGame.deal(names: names(3), random: Random(1)),
        throwsArgumentError,
      );
    });

    test('rejects more than sixteen players', () {
      expect(
        () => GhamzaGame.deal(names: names(17), random: Random(1)),
        throwsArgumentError,
      );
    });

    test('deals the reference ceiling of sixteen players', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(16),
        killerCount: 3,
        random: Random(1),
      );
      expect(game.players, hasLength(16));
      expect(game.killers, hasLength(3));
      expect(game.aliveInnocents, 13);
    });

    test('rejects blank and duplicate names', () {
      expect(
        () => GhamzaGame.deal(
          names: <String>['مي', '  ', 'سلمى', 'رامي'],
          random: Random(1),
        ),
        throwsArgumentError,
      );
      expect(
        () => GhamzaGame.deal(
          names: <String>['مي', 'سلمى', 'مي', 'رامي'],
          random: Random(1),
        ),
        throwsArgumentError,
      );
    });

    test('trims names before dealing', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: <String>['  مي  ', 'سلمى', 'رامي', 'نور'],
        random: Random(1),
      );
      expect(game.players.first.name, 'مي');
    });
  });

  group('winking', () {
    test('marks the winked player out and keeps the game running', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(4),
      );
      final GhamzaPlayer target = game.players.firstWhere(
        (GhamzaPlayer p) => !p.isKiller,
      );
      expect(game.wink(target.id), isTrue);
      expect(target.isOut, isTrue);
      expect(game.outPlayers, hasLength(1));
      expect(game.outcome, isNull);
    });

    test('a player can only leave once', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(4),
      );
      final GhamzaPlayer target = game.players.firstWhere(
        (GhamzaPlayer p) => !p.isKiller,
      );
      expect(game.wink(target.id), isTrue);
      expect(game.wink(target.id), isFalse);
      expect(game.outPlayers, hasLength(1));
    });

    test('a killer is never the winked player', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(4),
      );
      final GhamzaPlayer killer = game.killer;
      expect(game.wink(killer.id), isFalse);
      expect(killer.isAlive, isTrue);
      expect(game.outPlayers, isEmpty);
      expect(
        game.winkablePlayers.every((GhamzaPlayer p) => !p.isKiller),
        isTrue,
      );
      expect(game.winkablePlayers, hasLength(game.aliveInnocents));
    });

    test('the killers win once the innocents are no more than they are', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(9),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      expect(game.wink(innocents[0].id), isTrue);
      expect(game.outcome, isNull, reason: 'three innocents are still alive');
      expect(game.wink(innocents[1].id), isTrue);
      expect(game.outcome, isNull, reason: 'two innocents are still alive');
      expect(game.wink(innocents[2].id), isTrue);
      expect(game.outcome, GhamzaOutcome.killersWin);
      expect(game.wink(innocents[3].id), isFalse, reason: 'game is over');
    });

    test('undoLast puts the last player back and clears the outcome', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(4),
        random: Random(2),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      game.wink(innocents[0].id);
      game.wink(innocents[1].id);
      expect(game.outcome, GhamzaOutcome.killersWin);
      expect(game.canUndo, isTrue);
      expect(game.undoLast(), innocents[1].id);
      expect(innocents[1].isOut, isFalse);
      expect(game.outcome, isNull);
    });

  });

  group('accusations', () {
    GhamzaGame gameWithFive() =>
        GhamzaGame.deal(names: names(5), random: Random(6));

    test('pointing at the only killer wins the game for the innocents', () {
      final GhamzaGame game = gameWithFive();
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaAccusation result = game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: game.killer.id,
        secondTargetId: game.killer.id,
      );
      expect(result.kind, GhamzaAccusationKind.caught);
      expect(result.outIds, <String>[game.killer.id]);
      expect(game.killer.isOut, isTrue);
      expect(game.outcome, GhamzaOutcome.innocentsWin);
    });

    test('catching a killer ends the round even with another one in play', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(6),
        killerCount: 2,
        random: Random(1),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaPlayer caught = game.killers.first;
      final GhamzaAccusation result = game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: caught.id,
        secondTargetId: caught.id,
      );
      expect(result.kind, GhamzaAccusationKind.caught);
      expect(caught.isOut, isTrue);
      expect(game.aliveKillers, 1);
      expect(
        game.outcome,
        GhamzaOutcome.innocentsWin,
        reason: 'the reference ends the round on a correct vote',
      );
      expect(game.canUndo, isFalse, reason: 'a won round is not undone');
    });

    test('pointing at an innocent throws both accusers out', () {
      final GhamzaGame game = gameWithFive();
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaAccusation result = game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: innocents[2].id,
        secondTargetId: innocents[2].id,
      );
      expect(result.kind, GhamzaAccusationKind.wrongTarget);
      expect(result.outIds, <String>[innocents[0].id, innocents[1].id]);
      expect(innocents[0].isOut, isTrue);
      expect(innocents[1].isOut, isTrue);
      expect(innocents[2].isOut, isFalse);
      expect(game.outcome, isNull, reason: 'the round goes on');
      expect(game.canUndo, isTrue);
    });

    test('pointing at two different people throws both accusers out', () {
      final GhamzaGame game = gameWithFive();
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaAccusation result = game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: innocents[2].id,
        secondTargetId: game.killer.id,
      );
      expect(result.kind, GhamzaAccusationKind.disagreement);
      expect(innocents[0].isOut, isTrue);
      expect(innocents[1].isOut, isTrue);
      expect(game.killer.isOut, isFalse, reason: 'a split accusation misses');
      expect(game.outcome, isNull);
    });

    test('a wrong accusation can hand the game to the killer', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(4),
        random: Random(8),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaAccusation result = game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: innocents[0].id,
        secondTargetId: innocents[1].id,
      );
      expect(result.kind, GhamzaAccusationKind.disagreement);
      expect(game.outcome, GhamzaOutcome.killersWin);
    });

    test('rejects a single player accusing twice', () {
      final GhamzaGame game = gameWithFive();
      final GhamzaPlayer innocent = game.players.firstWhere(
        (GhamzaPlayer p) => !p.isKiller,
      );
      expect(
        () => game.accuse(
          firstAccuserId: innocent.id,
          secondAccuserId: innocent.id,
          firstTargetId: game.killer.id,
          secondTargetId: game.killer.id,
        ),
        throwsArgumentError,
      );
    });

    test('rejects an accuser or target who is already out', () {
      final GhamzaGame game = gameWithFive();
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      game.wink(innocents[0].id);
      expect(
        () => game.accuse(
          firstAccuserId: innocents[0].id,
          secondAccuserId: innocents[1].id,
          firstTargetId: game.killer.id,
          secondTargetId: game.killer.id,
        ),
        throwsArgumentError,
      );
      expect(
        () => game.accuse(
          firstAccuserId: innocents[1].id,
          secondAccuserId: innocents[2].id,
          firstTargetId: innocents[0].id,
          secondTargetId: innocents[0].id,
        ),
        throwsArgumentError,
      );
    });

    test('rejects an accusation after the game ended', () {
      final GhamzaGame game = gameWithFive();
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: game.killer.id,
        secondTargetId: game.killer.id,
      );
      expect(
        () => game.accuse(
          firstAccuserId: innocents[2].id,
          secondAccuserId: innocents[3].id,
          firstTargetId: innocents[2].id,
          secondTargetId: innocents[2].id,
        ),
        throwsStateError,
      );
    });
  });

  group('exit reasons', () {
    test('marks a winked player winked and a caught killer caught', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(6),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaPlayer killer = game.killer;

      expect(game.wink(innocents[0].id), isTrue);
      expect(innocents[0].exit, GhamzaExit.winked);

      game.accuse(
        firstAccuserId: innocents[1].id,
        secondAccuserId: innocents[2].id,
        firstTargetId: killer.id,
        secondTargetId: killer.id,
      );
      expect(killer.exit, GhamzaExit.caught);
      expect(game.caughtKillers, <GhamzaPlayer>[killer]);
      expect(game.thrownOutKillers, isEmpty);
      expect(game.outcome, GhamzaOutcome.innocentsWin);
    });

    test('a killer thrown out with a wrong accusation is not caught', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(6),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      final GhamzaPlayer killer = game.killer;

      game.accuse(
        firstAccuserId: killer.id,
        secondAccuserId: innocents[0].id,
        firstTargetId: innocents[1].id,
        secondTargetId: innocents[1].id,
      );
      expect(killer.exit, GhamzaExit.thrownOut);
      expect(game.caughtKillers, isEmpty);
      expect(game.thrownOutKillers, <GhamzaPlayer>[killer]);
      expect(game.outcome, GhamzaOutcome.innocentsWin);
    });

    test('undoLast clears the exit reason', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        random: Random(4),
      );
      final GhamzaPlayer target = game.players.firstWhere(
        (GhamzaPlayer p) => !p.isKiller,
      );
      game.wink(target.id);
      expect(target.exit, GhamzaExit.winked);
      expect(game.undoLast(), target.id);
      expect(target.exit, isNull);
      expect(target.isAlive, isTrue);
    });
  });

  group('redeal', () {
    test('keeps the players and the killer count, resets roles and outs', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(7),
        killerCount: 2,
        random: Random(5),
      );
      game.wink(
        game.players.firstWhere((GhamzaPlayer p) => !p.isKiller).id,
      );
      final GhamzaGame next = game.redeal(random: Random(12));
      expect(
        next.players.map((GhamzaPlayer p) => p.name),
        game.players.map((GhamzaPlayer p) => p.name),
      );
      expect(next.killers, hasLength(2));
      expect(next.players.every((GhamzaPlayer p) => p.isAlive), isTrue);
      expect(next.outcome, isNull);
    });
  });

  group('the round clock', () {
    test('timeUp hands the round to the killers', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        roundLimit: const Duration(minutes: 10),
        random: Random(7),
      );
      game.wink(game.players.firstWhere((GhamzaPlayer p) => !p.isKiller).id);
      expect(game.outcome, isNull);
      game.timeUp();
      expect(game.outcome, GhamzaOutcome.timeUp);
      expect(game.isOver, isTrue);
      expect(game.wink(game.winkablePlayers.first.id), isFalse);
    });

    test('a catch that landed first is not overwritten by a late tick', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(4),
        random: Random(7),
      );
      final List<GhamzaPlayer> innocents = game.players
          .where((GhamzaPlayer p) => !p.isKiller)
          .toList();
      game.accuse(
        firstAccuserId: innocents[0].id,
        secondAccuserId: innocents[1].id,
        firstTargetId: game.killer.id,
        secondTargetId: game.killer.id,
      );
      expect(game.outcome, GhamzaOutcome.innocentsWin);
      game.timeUp();
      expect(game.outcome, GhamzaOutcome.innocentsWin);
    });

    test('the limit travels through deal and redeal, and can be off', () {
      final GhamzaGame game = GhamzaGame.deal(
        names: names(5),
        roundLimit: const Duration(minutes: 15),
        random: Random(7),
      );
      expect(game.roundLimit, const Duration(minutes: 15));
      expect(game.redeal(random: Random(8)).roundLimit, game.roundLimit);
      expect(
        GhamzaGame.deal(names: names(5), random: Random(7)).roundLimit,
        isNull,
        reason: 'بدون وقت turns the clock off completely',
      );
    });
  });
}
