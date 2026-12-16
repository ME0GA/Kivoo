import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/tournaments/tournament_engine.dart';

void main() {
  test('8-player knockout tournament progresses user from QF to champion', () {
    final t = KnockoutTournament.create(
      title: 'Kivoo Pool Cup',
      game: TournamentGame.pool,
      userName: 'Youssef',
      seed: 42,
    );
    expect(t.rounds[0].length, 4);
    expect(t.rounds[1].length, 2);
    expect(t.rounds[2].length, 1);

    t.simulateBotMatches(seed: 42);
    for (var roundIdx = 0; roundIdx < 3; roundIdx++) {
      final m = t.nextUserMatch;
      expect(m, isNotNull);
      expect(m!.roundIndex, roundIdx);
      final userP = m.playerA!.isUser ? m.playerA! : m.playerB!;
      t.recordWinner(m.id, userP);
      t.simulateBotMatches(seed: 42 + roundIdx);
    }

    expect(t.champion?.isUser, isTrue);
    expect(t.isUserEliminated, isFalse);
  });
}
