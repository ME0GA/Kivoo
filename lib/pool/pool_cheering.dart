import 'package:shared_preferences/shared_preferences.dart';

import 'pool_online_service.dart';
import 'pool_profile.dart';

/// Cheering counters — the read side of the stage-3 cheering system.
///
/// SERVER (authoritative when online): every `pool:cheer` the server
/// receives increments the target player's `cheersReceived` and the
/// sender's `cheersSent` in the server's per-user store, and
/// `pool:request {kind: 'cheers'}` returns both numbers. The client
/// mirrors them locally so the profile screen never flickers.
///
/// OFFLINE: the counters fall back to the local SharedPreferences values
/// (the same keys [PoolProfileService] reads: `pool_cheers_received` /
/// `pool_cheers_sent`). A cheer sent while offline is counted locally
/// and re-sent to the server on the next connect — the server is the
/// record, the client is the mirror.
class PoolCheering {
  /// Cheer counts are stored under the same keys the profile service
  /// reads, so the profile screen and this API never disagree.
  static const _receivedKey = 'pool_cheers_received';
  static const _sentKey = 'pool_cheers_sent';

  /// Cheers this player has RECEIVED (server value when online, local
  /// value when offline).
  static Future<int> get received async {
    final online = await _serverCheers();
    if (online != null) return online['received'] ?? 0;
    return PoolProfileService().cheersReceived();
  }

  /// Cheers this player has SENT (server value when online, local value
  /// when offline).
  static Future<int> get sent async {
    final online = await _serverCheers();
    if (online != null) return online['sent'] ?? 0;
    return PoolProfileService().cheersSent();
  }

  /// Send a cheer at [matchId] (spectating) or directly to [toUid]
  /// (in-match cheer). Counts locally right away so the UI responds
  /// instantly; the server increments its own counters on receipt.
  static Future<void> cheer({String? matchId, String? toUid}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_sentKey, (prefs.getInt(_sentKey) ?? 0) + 1);
    PoolOnlineService.instance.cheer(matchId: matchId, toUid: toUid);
  }

  /// A cheer just landed on this player (server `pool:cheered` event).
  /// Bumps the local mirror so the profile updates without a refetch.
  static Future<void> recordIncomingCheer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      _receivedKey,
      (prefs.getInt(_receivedKey) ?? 0) + 1,
    );
  }

  static Future<Map<String, int>?> _serverCheers() async {
    final service = PoolOnlineService.instance;
    if (!service.isOnline) return null;
    try {
      final res = await service.fetchCheers();
      if (res['ok'] != true) return null;
      final data = res['data'];
      if (data is! Map) return null;
      return <String, int>{
        'received': (data['received'] as num?)?.toInt() ?? 0,
        'sent': (data['sent'] as num?)?.toInt() ?? 0,
      };
    } catch (_) {
      return null;
    }
  }
}
