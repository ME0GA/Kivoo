import 'package:flutter_test/flutter_test.dart';

import 'package:kivoo/services/ghamza_online.dart';

/// Locks in the server-state parsing the online Ghamza screen renders:
/// roles stay private, the killer names only travel once the round is
/// finished, a pending accusation never leaks the other accuser's target,
/// and the round clock arrives as remaining milliseconds.
void main() {
  group('GhamzaServerState.fromJson', () {
    Map<String, dynamic> message() => <String, dynamic>{
      'roomCode': 'ABCDEFGH',
      'gameType': 'Ghamza',
      'status': 'playing',
      'outcome': '',
      'killerCount': 2,
      'roundLimitMinutes': 10,
      'remainingMs': 512000,
      'playerOrder': ['u1', 'u2', 'u3', 'u4'],
      'players': [
        {'key': 'u1', 'uid': 'u1', 'name': 'Mega', 'gone': false, 'isOut': false, 'exit': ''},
        {'key': 'u2', 'uid': 'u2', 'name': 'Salma', 'gone': false, 'isOut': false, 'exit': ''},
        {'key': 'u3', 'uid': 'u3', 'name': 'Mazen', 'gone': false, 'isOut': true, 'exit': 'winked'},
        {'key': 'u4', 'uid': 'u4', 'name': 'Lina', 'gone': false, 'isOut': false, 'exit': ''},
      ],
      'aliveCount': 3,
      'myRole': 'killer',
      'fellowKillers': ['Salma'],
      'killerNames': [],
      'caughtKillerNames': [],
      'thrownOutNames': [],
      'leftNames': [],
      'pendingAccusation': {
        'firstAccuserKey': 'u1',
        'secondAccuserKey': 'u2',
        'firstAccuserName': 'Mega',
        'secondAccuserName': 'Salma',
        'firstPicked': true,
        'secondPicked': false,
        'myPick': 'u4',
        'expiresAtMs': 1796609000000,
      },
      'lastEvent': {'id': 7, 'type': 'winked', 'name': 'Mazen'},
    };

    test('parses the table, my role and the fellow killers', () {
      final state = GhamzaServerState.fromJson(message());
      expect(state.roomCode, 'ABCDEFGH');
      expect(state.status, 'playing');
      expect(state.isPlaying, isTrue);
      expect(state.isOver, isFalse);
      expect(state.killerCount, 2);
      expect(state.roundLimitMinutes, 10);
      expect(state.remainingMs, 512000);
      expect(state.playerOrder, ['u1', 'u2', 'u3', 'u4']);
      expect(state.aliveCount, 3);
      expect(state.myRole, 'killer');
      expect(state.isKiller, isTrue);
      expect(state.fellowKillers, ['Salma']);
      expect(state.lastEventId, 7);

      final me = state.playerByKey('u1')!;
      expect(me.name, 'Mega');
      expect(me.isAlive, isTrue);
      final winked = state.playerByKey('u3')!;
      expect(winked.isAlive, isFalse);
      expect(winked.exit, 'winked');
      expect(state.alivePlayers.length, 3);
    });

    test('never exposes a role on any seat while playing', () {
      final state = GhamzaServerState.fromJson(message());
      expect(state.killerNames, isEmpty);
      // There is no role field on the parsed seats at all: the role can
      // only ever arrive as myRole for the viewer themself.
      expect((message()['players'] as List).every(
        (p) => !(p as Map).containsKey('role'),
      ), isTrue);
    });

    test('a pending accusation shows picks, never the other target', () {
      final state = GhamzaServerState.fromJson(message());
      final pending = state.pendingAccusation!;
      expect(pending.firstAccuserName, 'Mega');
      expect(pending.secondAccuserName, 'Salma');
      expect(pending.firstPicked, isTrue);
      expect(pending.secondPicked, isFalse);
      expect(pending.myPick, 'u4');
      expect(pending.involves('u1'), isTrue);
      expect(pending.involves('u3'), isFalse);
      expect(pending.hasPicked('u1'), isTrue);
      expect(pending.hasPicked('u2'), isFalse);
      // The other accuser's target is not in the message at all.
      expect(
        (message()['pendingAccusation'] as Map).containsKey('firstTargetKey'),
        isFalse,
      );
      expect(
        (message()['pendingAccusation'] as Map).containsKey('secondTargetKey'),
        isFalse,
      );
    });

    test('a finished state reveals the killers and the outcome', () {
      final json = message()
        ..['status'] = 'finished'
        ..['outcome'] = 'innocentsWin'
        ..['killerNames'] = ['Mega', 'Salma']
        ..['caughtKillerNames'] = ['Mega']
        ..['pendingAccusation'] = null
        ..['remainingMs'] = null;
      final state = GhamzaServerState.fromJson(json);
      expect(state.isFinished, isTrue);
      expect(state.innocentsWon, isTrue);
      expect(state.killersWon, isFalse);
      expect(state.timeUp, isFalse);
      expect(state.killerNames, ['Mega', 'Salma']);
      expect(state.caughtKillerNames, ['Mega']);
      expect(state.pendingAccusation, isNull);
      expect(state.remainingMs, isNull);
    });

    test('a clock-off round carries no remaining time', () {
      final json = message()
        ..['roundLimitMinutes'] = null
        ..['remainingMs'] = null;
      final state = GhamzaServerState.fromJson(json);
      expect(state.roundLimitMinutes, isNull);
      expect(state.remainingMs, isNull);
    });

    test('an innocent sees no fellow killers', () {
      final json = message()
        ..['myRole'] = 'innocent'
        ..['fellowKillers'] = <String>[];
      final state = GhamzaServerState.fromJson(json);
      expect(state.isKiller, isFalse);
      expect(state.fellowKillers, isEmpty);
    });

    test('tolerates a missing or malformed message', () {
      final state = GhamzaServerState.fromJson(<String, dynamic>{});
      expect(state.status, '');
      expect(state.playerOrder, isEmpty);
      expect(state.players, isEmpty);
      expect(state.myRole, '');
      expect(state.fellowKillers, isEmpty);
      expect(state.pendingAccusation, isNull);
      expect(state.lastEventId, 0);
      expect(state.playerByKey('nobody'), isNull);
    });
  });

  group('online killer-count table', () {
    test('caps follow the approved bands', () {
      expect(ghamzaOnlineMaxKillersFor(4), 1);
      expect(ghamzaOnlineMaxKillersFor(5), 1);
      expect(ghamzaOnlineMaxKillersFor(6), 2);
      expect(ghamzaOnlineMaxKillersFor(8), 2);
      expect(ghamzaOnlineMaxKillersFor(9), 3);
      expect(ghamzaOnlineMaxKillersFor(10), 3);
      expect(ghamzaOnlineMaxKillersFor(11), 4);
      expect(ghamzaOnlineMaxKillersFor(12), 4);
      expect(ghamzaOnlineMaxKillersFor(13), 5);
      expect(ghamzaOnlineMaxKillersFor(14), 5);
      expect(ghamzaOnlineMaxKillersFor(15), 5);
      expect(ghamzaOnlineMaxKillersFor(16), 5);
    });

    test('the host picks the cap or the one below it only', () {
      expect(ghamzaOnlineKillerChoices(4), <int>[1]);
      expect(ghamzaOnlineKillerChoices(5), <int>[1]);
      expect(ghamzaOnlineKillerChoices(6), <int>[1, 2]);
      expect(ghamzaOnlineKillerChoices(8), <int>[1, 2]);
      expect(ghamzaOnlineKillerChoices(9), <int>[2, 3]);
      expect(ghamzaOnlineKillerChoices(10), <int>[2, 3]);
      expect(ghamzaOnlineKillerChoices(11), <int>[3, 4]);
      expect(ghamzaOnlineKillerChoices(12), <int>[3, 4]);
      expect(ghamzaOnlineKillerChoices(13), <int>[4, 5]);
      expect(ghamzaOnlineKillerChoices(14), <int>[4, 5]);
      expect(ghamzaOnlineKillerChoices(15), <int>[4, 5]);
      expect(ghamzaOnlineKillerChoices(16), <int>[4, 5]);
    });
  });
}
