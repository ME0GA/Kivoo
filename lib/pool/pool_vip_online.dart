import 'package:shared_preferences/shared_preferences.dart';

import 'pool_online_service.dart';
import 'pool_vip.dart';

/// Server-side VIP mirror (audit item 18 — VIP system, server side).
///
/// The server keeps its own VIP balance per player (`pool:request`
/// kinds `vip` / `vipAdd`, plus +1 point per online match win awarded
/// by the server itself in `poolOnline.js` `endMatch`). The local
/// balance in [PoolVip] is the one the UI reads; this helper keeps the
/// two from drifting apart without touching [PoolVip]'s file.
///
/// Rules (pre-Blaze trust model — the server is a mirror, not the
/// economy):
/// * Pull wins when the server is ahead: if the server reports more
///   points than the local balance, the local balance adopts the server
///   value (and [PoolVip.refresh] updates the cached multiplier).
/// * Push is for MATCH-sized deltas only: if the local balance is ahead
///   by <= 100 points (a match is worth +5..+30 locally), the delta is
///   reported with `vipAdd` (the server caps each call at 100).
/// * A bigger local lead means real-money purchase points (packs pay up
///   to 26,000). Those are NEVER pushed in bulk — chunking them would
///   defeat the server's per-call cap, and purchase VIP stays local
///   until the Blaze server-side economy. The server mirror then trails
///   the local balance until match deltas close the gap; that is
///   expected and documented, not a bug.
///
/// Call [sync] on hub load and after matches/purchases. It never
/// throws and never blocks the UI: offline or a failed request is a
/// silent no-op and the local balance stays authoritative.
class PoolVipOnlineSync {
  /// The SharedPreferences key for the VIP balance — the SAME literal
  /// [PoolVip] uses (`pool_vip_points`, see pool_vip.dart), so both
  /// classes share one balance.
  static const _pointsKey = 'pool_vip_points';

  /// The largest delta [sync] will push to the server in one call.
  /// Matches the server's `vipAdd` per-call cap (poolOnline.js).
  static const int maxPushDelta = 100;

  /// Server VIP as the server reports it, or null when offline / the
  /// request fails. Shape: (points, level, multiplier).
  static Future<({int points, int level, double multiplier})?>
  fetchServer() async {
    final service = PoolOnlineService.instance;
    if (!service.isOnline) return null;
    try {
      final res = await service.fetchVip();
      if (res['ok'] != true || res['data'] is! Map) return null;
      final data = res['data'] as Map<String, dynamic>;
      return (
        points: (data['points'] as num?)?.toInt() ?? 0,
        level: (data['level'] as num?)?.toInt() ?? 1,
        multiplier: (data['multiplier'] as num?)?.toDouble() ?? 1.0,
      );
    } catch (_) {
      return null;
    }
  }

  /// Reconcile the local VIP balance with the server mirror.
  static Future<void> sync() async {
    final server = await fetchServer();
    if (server == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final local = prefs.getInt(_pointsKey) ?? 0;
      if (server.points > local) {
        // Server ahead (e.g. match wins recorded while this device
        // was offline): adopt the server value.
        await prefs.setInt(_pointsKey, server.points);
        await PoolVip.refresh();
        return;
      }
      final delta = local - server.points;
      if (delta <= 0 || delta > maxPushDelta) {
        // delta == 0: in sync. delta > 100: purchase-sized lead —
        // stays local until Blaze (see class docs).
        return;
      }
      final res = await PoolOnlineService.instance.addVipPoints(delta);
      if (res['ok'] != true) return;
    } catch (_) {
      // VIP sync must never break the hub.
    }
  }
}
