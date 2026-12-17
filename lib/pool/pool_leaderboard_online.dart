import 'pool_leaderboard.dart';
import 'pool_online_service.dart';

/// Live leaderboard rows (audit item 26 — real Country/World data).
///
/// The server answers `pool:request {kind: 'leaderboard', scope}` with
/// the top 20 players by trophies, ranked from the live in-memory
/// player store — only players who have played online pool on this
/// server appear. This adapter maps those rows onto [PoolLadderEntry]
/// so the leaderboard screen can show them in its existing rows.
///
/// Returns null when offline or the request fails: the caller MUST keep
/// showing its local preview ladder in that case, labelled as a
/// preview — never fake live rows.
///
/// CURRENT LIMIT (pre-Blaze, documented — not hidden): the server
/// returns ONE global trophy ladder for every scope. `scope` is passed
/// through and echoed back, but Country and World show the same list
/// until the server filters by country — the server's per-user
/// `country` is never populated yet (the client does not send it;
/// `PoolOnlineService.joinQueue` takes a `country` parameter for the
/// coordinator to wire from the profile, and `poolOnline.js` stores
/// it). Rows with an empty country default to 'EG' here. `level` and
/// `weeklyWinnings` are not tracked server-side yet, so they read 1
/// and 0 — the screen should not present them as live values.
class PoolLiveLeaderboard {
  /// Live rows for [scope] ('world', 'country', 'friends', 'league'),
  /// or null when there is no live data to show.
  static Future<List<PoolLadderEntry>?> fetchLiveRows(String scope) async {
    final service = PoolOnlineService.instance;
    if (!service.isOnline) return null;
    try {
      final res = await service.fetchLeaderboard(scope);
      if (res['ok'] != true || res['data'] is! Map) return null;
      final data = res['data'] as Map<String, dynamic>;
      final rows = (data['rows'] as List?) ?? const [];
      return rows.map((e) {
        final row = Map<String, dynamic>.from(e as Map);
        final country = (row['country']?.toString() ?? '').trim();
        return PoolLadderEntry(
          rank: (row['rank'] as num?)?.toInt() ?? 0,
          name: row['name']?.toString() ?? 'Player',
          trophies: (row['trophies'] as num?)?.toInt() ?? 0,
          isYou: row['isYou'] == true,
          country: country.isEmpty ? 'EG' : country,
          club: row['clubName']?.toString() ?? '',
          uid: row['uid']?.toString() ?? '',
          status: row['status']?.toString(),
          lastSeenMs: (row['lastSeenMs'] as num?)?.toInt(),
        );
      }).toList();
    } catch (_) {
      return null;
    }
  }
}
