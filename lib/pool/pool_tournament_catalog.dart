import 'pool_online_service.dart';

/// One tournament, as the server sends it (or the offline preview).
///
/// There is NO tournament endpoint on Mega_Server yet and no tournament
/// service in the repo, so this screen ships on the offline preview below,
/// in the same pattern the Events screen uses (server JSON + offline
/// preview fallback). When the endpoint lands, [PoolTournamentService]
/// already calls it — the screen does not change.
///
/// UNCONFIRMED: Mega has not said these stand. Every fee, prize and
/// capacity in [kPoolTournamentPreview] is an example number from the
/// reference image, not his, and nothing here is presented as live or
/// approved. The join button never charges or reserves anything.
class PoolTournamentInfo {
  const PoolTournamentInfo({
    required this.id,
    required this.nameAr,
    required this.nameEn,
    required this.formatAr,
    required this.formatEn,
    required this.entryFee,
    required this.prize,
    required this.players,
    required this.maxPlayers,
    required this.status,
    required this.phase,
    this.startsIn = '',
    this.startsInAr = '',
    this.featured = false,
  });

  factory PoolTournamentInfo.fromJson(Map<String, dynamic> json) {
    final String status = json['status']?.toString() ?? 'open';
    final String phase = json['phase']?.toString() ?? 'current';
    return PoolTournamentInfo(
      id: json['id']?.toString() ?? '',
      nameAr: json['nameAr']?.toString() ?? '',
      nameEn: json['nameEn']?.toString() ?? '',
      formatAr: json['formatAr']?.toString() ?? '',
      formatEn: json['formatEn']?.toString() ?? '',
      entryFee: (json['entryFee'] as num?)?.toInt() ?? 0,
      prize: (json['prize'] as num?)?.toInt() ?? 0,
      players: (json['players'] as num?)?.toInt() ?? 0,
      maxPlayers: (json['maxPlayers'] as num?)?.toInt() ?? 0,
      status: PoolTournamentStatus.fromName(status),
      phase: PoolTournamentPhase.fromName(phase),
      startsIn: json['startsIn']?.toString() ?? '',
      startsInAr: json['startsInAr']?.toString() ?? '',
      featured: json['featured'] == true,
    );
  }

  final String id;
  final String nameAr;
  final String nameEn;
  final String formatAr;
  final String formatEn;

  /// Entry fee in pool coins. 0 means free.
  final int entryFee;

  /// Prize pool in pool coins.
  final int prize;

  final int players;
  final int maxPlayers;
  final PoolTournamentStatus status;
  final PoolTournamentPhase phase;

  /// When it starts, e.g. '03:12:42' or 'in 3 days' — shown as-is.
  final String startsIn;
  final String startsInAr;

  /// The season banner at the top of the Current tab.
  final bool featured;
}

/// Whether a tournament can still take players.
enum PoolTournamentStatus {
  /// Seats left — the join button works.
  open,

  /// Full — the join button is a faded, dead "ممتلئة".
  full,

  /// Opens soon — joinable, with a "تبدأ قريباً" pill.
  startingSoon;

  static PoolTournamentStatus fromName(String name) {
    switch (name) {
      case 'full':
        return PoolTournamentStatus.full;
      case 'startingSoon':
        return PoolTournamentStatus.startingSoon;
      case 'open':
      default:
        return PoolTournamentStatus.open;
    }
  }
}

/// Which tab a tournament belongs to.
enum PoolTournamentPhase {
  current,
  upcoming,
  finished;

  static PoolTournamentPhase fromName(String name) {
    switch (name) {
      case 'upcoming':
        return PoolTournamentPhase.upcoming;
      case 'finished':
        return PoolTournamentPhase.finished;
      case 'current':
      default:
        return PoolTournamentPhase.current;
    }
  }
}

/// The offline preview: the reference image's own rows, plus the two
/// upcoming ones the القادمة tab shows. The المنتهية tab is empty on
/// purpose — the player has not played a tournament yet — so the empty
/// state is a real state, not a drawing.
const List<PoolTournamentInfo> kPoolTournamentPreview =
    <PoolTournamentInfo>[
      PoolTournamentInfo(
        id: 'season-3',
        nameAr: 'بطولة الموسم 3',
        nameEn: 'SEASON 3 · ELIMINATION',
        formatAr: 'خروج المغلوب',
        formatEn: 'Elimination',
        entryFee: 500,
        prize: 50000,
        players: 128,
        maxPlayers: 256,
        status: PoolTournamentStatus.open,
        phase: PoolTournamentPhase.current,
        startsIn: '03:12:42',
        startsInAr: 'تبدأ خلال 03:12:42',
        featured: true,
      ),
      PoolTournamentInfo(
        id: 'elite',
        nameAr: 'بطولة النخبة',
        nameEn: 'Elite Championship',
        formatAr: 'خروج المغلوب • 8 لاعبين في المجموعة',
        formatEn: 'Elimination · 8 players per group',
        entryFee: 1000,
        prize: 100000,
        players: 96,
        maxPlayers: 128,
        status: PoolTournamentStatus.open,
        phase: PoolTournamentPhase.current,
      ),
      PoolTournamentInfo(
        id: 'champions-league',
        nameAr: 'دوري الأبطال',
        nameEn: 'Champions League',
        formatAr: 'دوري • ذهاب وعودة',
        formatEn: 'League · home and away',
        entryFee: 500,
        prize: 50000,
        players: 128,
        maxPlayers: 128,
        status: PoolTournamentStatus.full,
        phase: PoolTournamentPhase.current,
      ),
      PoolTournamentInfo(
        id: 'speed',
        nameAr: 'بطولة السرعة',
        nameEn: 'Speed Championship',
        formatAr: 'خروج المغلوب • جولة واحدة',
        formatEn: 'Elimination · single round',
        entryFee: 250,
        prize: 20000,
        players: 32,
        maxPlayers: 64,
        status: PoolTournamentStatus.startingSoon,
        phase: PoolTournamentPhase.current,
      ),
      PoolTournamentInfo(
        id: 'beginners-cup',
        nameAr: 'كأس المبتدئين',
        nameEn: 'Beginners Cup',
        formatAr: 'دوري • للمستويات تحت 10',
        formatEn: 'League · under level 10',
        entryFee: 0,
        prize: 5000,
        players: 12,
        maxPlayers: 32,
        status: PoolTournamentStatus.open,
        phase: PoolTournamentPhase.current,
      ),
      PoolTournamentInfo(
        id: 'cairo-grand',
        nameAr: 'بطولة القاهرة الكبرى',
        nameEn: 'Cairo Grand Championship',
        formatAr: 'خروج المغلوب • 16 لاعب في المجموعة',
        formatEn: 'Elimination · 16 players per group',
        entryFee: 2000,
        prize: 250000,
        players: 0,
        maxPlayers: 256,
        status: PoolTournamentStatus.startingSoon,
        phase: PoolTournamentPhase.upcoming,
        startsIn: 'in 3 days',
        startsInAr: 'بعد 3 أيام',
      ),
      PoolTournamentInfo(
        id: 'stars-cup',
        nameAr: 'كأس النجوم',
        nameEn: 'Stars Cup',
        formatAr: 'دوري • ذهاب وعودة',
        formatEn: 'League · home and away',
        entryFee: 750,
        prize: 75000,
        players: 0,
        maxPlayers: 128,
        status: PoolTournamentStatus.startingSoon,
        phase: PoolTournamentPhase.upcoming,
        startsIn: 'in a week',
        startsInAr: 'بعد أسبوع',
      ),
    ];

/// Where the tournament list comes from.
///
/// Today there is no `tournaments` endpoint on Mega_Server, so this
/// always lands on the offline preview — the screen says so nowhere,
/// because the preview IS the screen until the server answers. When the
/// endpoint lands, the server's list replaces the preview exactly like
/// the Events screen's list does, and the screen does not change.
class PoolTournamentService {
  const PoolTournamentService();

  /// The full list, server-first when online, preview otherwise.
  Future<List<PoolTournamentInfo>> load() async {
    final PoolOnlineService service = PoolOnlineService.instance;
    if (service.isOnline) {
      try {
        final Map<String, dynamic> res = await service.fetchTournaments();
        if (res['ok'] == true && res['data'] is Map) {
          final Map<String, dynamic> data =
              Map<String, dynamic>.from(res['data'] as Map);
          final List<dynamic> list =
              (data['tournaments'] as List?) ?? const <dynamic>[];
          if (list.isNotEmpty) {
            return list
                .map(
                  (dynamic e) => PoolTournamentInfo.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList();
          }
        }
      } catch (_) {
        // No endpoint yet — the preview stands.
      }
    }
    return kPoolTournamentPreview;
  }
}
