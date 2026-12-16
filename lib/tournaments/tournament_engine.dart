import 'dart:math' as math;

enum TournamentGame { pool, uno, quiz }

class TournamentParticipant {
  const TournamentParticipant({
    required this.id,
    required this.name,
    required this.rating,
    this.isUser = false,
  });

  final String id;
  final String name;
  final int rating;
  final bool isUser;
}

class TournamentMatch {
  TournamentMatch({
    required this.id,
    required this.roundIndex,
    required this.slotIndex,
    this.playerA,
    this.playerB,
    this.winner,
  });

  final String id;
  final int roundIndex; // 0 = Quarter-finals, 1 = Semi-finals, 2 = Final
  final int slotIndex;
  TournamentParticipant? playerA;
  TournamentParticipant? playerB;
  TournamentParticipant? winner;

  bool get isReady => playerA != null && playerB != null && winner == null;
  bool get involvesUser =>
      (playerA?.isUser ?? false) || (playerB?.isUser ?? false);

  TournamentParticipant? opponentOfUser() {
    if (playerA?.isUser ?? false) return playerB;
    if (playerB?.isUser ?? false) return playerA;
    return null;
  }
}

/// Pure-Dart 8-player single-elimination knockout bracket engine.
class KnockoutTournament {
  KnockoutTournament({
    required this.title,
    required this.game,
    required this.rewardCoins,
    required this.rounds,
  });

  final String title;
  final TournamentGame game;
  final int rewardCoins;

  /// rounds[0] = 4 Quarter-finals, rounds[1] = 2 Semi-finals, rounds[2] = 1 Final.
  final List<List<TournamentMatch>> rounds;

  static const List<String> _botNames = [
    'أحمد برو',
    'ياسين القناص',
    'كريم نجم',
    'عمر الجوكر',
    'طارق الكينج',
    'زياد شبح',
    'مروان VIP',
    'سيف الأسد',
    'هيثم مصر',
  ];

  factory KnockoutTournament.create({
    required String title,
    required TournamentGame game,
    required String userName,
    int rewardCoins = 2500,
    int? seed,
  }) {
    final rng = math.Random(seed);
    final bots = [..._botNames]..shuffle(rng);
    final players = <TournamentParticipant>[
      TournamentParticipant(
        id: 'user',
        name: userName.trim().isEmpty ? 'أنت' : userName.trim(),
        rating: 1250,
        isUser: true,
      ),
      for (var i = 0; i < 7; i++)
        TournamentParticipant(
          id: 'bot_$i',
          name: bots[i],
          rating: 1050 + rng.nextInt(320),
        ),
    ]..shuffle(rng);

    final qf = <TournamentMatch>[
      for (var i = 0; i < 4; i++)
        TournamentMatch(
          id: 'qf_$i',
          roundIndex: 0,
          slotIndex: i,
          playerA: players[i * 2],
          playerB: players[i * 2 + 1],
        ),
    ];
    final sf = <TournamentMatch>[
      for (var i = 0; i < 2; i++)
        TournamentMatch(id: 'sf_$i', roundIndex: 1, slotIndex: i),
    ];
    final fin = <TournamentMatch>[
      TournamentMatch(id: 'final_0', roundIndex: 2, slotIndex: 0),
    ];

    return KnockoutTournament(
      title: title,
      game: game,
      rewardCoins: rewardCoins,
      rounds: [qf, sf, fin],
    );
  }

  TournamentParticipant? get champion => rounds[2][0].winner;

  bool get isUserEliminated =>
      rounds.any(
        (r) => r.any(
          (m) => m.involvesUser && m.winner != null && !m.winner!.isUser,
        ),
      );

  TournamentMatch? get nextUserMatch {
    for (final round in rounds) {
      for (final m in round) {
        if (m.isReady && m.involvesUser) return m;
      }
    }
    return null;
  }

  /// Records a match winner and promotes them into the next bracket round.
  void recordWinner(String matchId, TournamentParticipant winner) {
    for (var r = 0; r < rounds.length; r++) {
      for (var i = 0; i < rounds[r].length; i++) {
        final m = rounds[r][i];
        if (m.id != matchId) continue;
        m.winner = winner;
        if (r + 1 < rounds.length) {
          final next = rounds[r + 1][i ~/ 2];
          if (i.isEven) {
            next.playerA = winner;
          } else {
            next.playerB = winner;
          }
        }
        return;
      }
    }
  }

  /// Simulates all ready bot-vs-bot matches in the current bracket.
  void simulateBotMatches({int? seed}) {
    final rng = math.Random(seed);
    var progressed = true;
    while (progressed) {
      progressed = false;
      for (final round in rounds) {
        for (final m in round) {
          if (!m.isReady || m.involvesUser) continue;
          final a = m.playerA!;
          final b = m.playerB!;
          final probA = a.rating / (a.rating + b.rating);
          final winner = rng.nextDouble() < probA ? a : b;
          recordWinner(m.id, winner);
          progressed = true;
        }
      }
    }
  }
}
