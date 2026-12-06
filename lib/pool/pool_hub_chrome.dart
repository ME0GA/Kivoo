import 'package:shared_preferences/shared_preferences.dart';

import 'pool_collections.dart';
import 'pool_cues.dart';
import 'pool_leaderboard.dart';
import 'pool_missions.dart';
import 'pool_online_service.dart';
import 'pool_profile.dart';
import 'pool_scratch.dart';
import 'pool_sheets.dart';
import 'pool_spin.dart';
import 'pool_streaks.dart';
import 'pool_wallet.dart';

/// Hub chrome data (audit item 30): everything the hub's top bar,
/// badges and banners show that is NOT wallet / pass / boxes — the
/// trophy count + rank, the streak flame, the count badges, the
/// leaderboard reset countdown, the timed-mission countdown, and the
/// live (online-only) counts.
///
/// Every number here is a REAL local count (or a real server count
/// when online). Nothing is invented to match the video: a badge with
/// no real source behind it is 0 and the hub hides it, instead of
/// showing the video's "2" / "3" / "5".
///
/// Badge sources (all local):
///
/// - Cues: cues the player does not own yet but can get right now —
///   free, or affordable with current coins / cash.
/// - Free Rewards: 1 when today's +1,000 gift is still unclaimed.
/// - Minigames: free plays left today — daily free spin + scratch
///   plays (the video's badge grows 1 → 3 as plays refresh).
/// - Special / Clubs: no local count exists (Special modes have no
///   daily entries; club unread counts need the server), so these
///   stay 0 / hidden until stage 3 — see the hub report.
/// - Inbox / Friends "Live!": server counts, only when the socket is
///   actually connected; offline they are 0 / hidden — the inbox and
///   friends screens show their labelled preview data instead.
class PoolHubChromeData {
  const PoolHubChromeData({
    required this.trophies,
    required this.rankTitle,
    required this.league,
    required this.dailyStreak,
    required this.currentStreak,
    required this.bestStreak,
    required this.cuesAffordable,
    required this.freeRewardAvailable,
    required this.spinsLeft,
    required this.scratchLeft,
    required this.bonusMissionIn,
    required this.bonusMissionArrived,
    required this.leaderboardResetIn,
    required this.onlineFriends,
    required this.unreadGifts,
    required this.newCollectionMissions,
    required this.seasonNumber,
  });

  /// Trophies (vs-AI matches: win +30, loss −15).
  final int trophies;

  /// "Rookie" / "Skilled" / "Expert" / "Virtuoso".
  final String rankTitle;

  /// Bronze / Silver / Gold / Platinum league.
  final PoolLeague league;

  /// Consecutive days with a finished match — the flame.
  final int dailyStreak;

  /// Current consecutive-wins streak (0 after a loss).
  final int currentStreak;

  /// Best consecutive-wins streak ever.
  final int bestStreak;

  /// Unowned cues the player can get right now (free or affordable).
  final int cuesAffordable;

  /// Today's +1,000 free gift still unclaimed.
  final bool freeRewardAvailable;

  /// Free spins left today (daily free spin + banked).
  final int spinsLeft;

  /// Scratch & Win plays left today.
  final int scratchLeft;

  /// Free minigame plays left today (spins + scratch) — the
  /// Minigames count badge.
  int get minigamePlaysLeft => spinsLeft + scratchLeft;

  /// Time until today's noon bonus mission arrives.
  final Duration bonusMissionIn;

  /// True once today's noon bonus mission has arrived.
  final bool bonusMissionArrived;

  /// Time until the weekly leaderboard reset (Monday 00:00 local).
  final Duration leaderboardResetIn;

  /// Friends currently online (server, online only — 0 offline).
  final int onlineFriends;

  /// Unread gifts in the inbox (server, online only — 0 offline).
  final int unreadGifts;

  /// Collection ids whose mission has JUST become complete and has
  /// never been toasted about (each id is returned once ever — this
  /// load marks them toasted, so the hub's "Collection missions
  /// unlocked!" toast fires exactly once per collection).
  final List<String> newCollectionMissions;

  /// Current Pool Pass season number.
  final int seasonNumber;
}

/// The season's hub skin (audit item 30: "seasonal hub skin").
///
/// One skin per season id. Only "Neon Nights" exists so far — the
/// skin is the season's own gradient + banner emoji + name, so the
/// hub's season banner (and the season-launch popup) always match
/// the season the pass is actually running. A future season adds one
/// entry here; nothing else in the hub needs to change.
class PoolSeasonSkin {
  const PoolSeasonSkin({
    required this.seasonId,
    required this.name,
    required this.nameAr,
    required this.emoji,
    required this.gradientTop,
    required this.gradientBottom,
    required this.accent,
  });

  final String seasonId;
  final String name;
  final String nameAr;
  final String emoji;

  /// ARGB gradient colours for the season banner.
  final int gradientTop;
  final int gradientBottom;

  /// The season's accent colour (gold) — used for the season
  /// banner's border and highlights on the hub.
  final int accent;

  static const PoolSeasonSkin neonNights = PoolSeasonSkin(
    seasonId: 'neon-nights',
    name: 'Neon Nights',
    nameAr: 'ليالي النيون',
    emoji: '🌃',
    gradientTop: 0xFF191238,
    gradientBottom: 0xFF7C3AED,
    accent: 0xFFFACC15,
  );

  static PoolSeasonSkin forSeasonId(String seasonId) {
    // Only one season so far — every id maps to it until a new
    // season is added here.
    return neonNights;
  }
}

class PoolHubChrome {
  static const _toastedPrefix = 'pool_collection_mission_toasted_';

  /// Loads every hub-chrome value in one place. The online counts
  /// are skipped entirely when the socket is not connected (no
  /// request is ever made offline).
  static Future<PoolHubChromeData> load({
    required int seasonNumber,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final trophies = await PoolLeaderboardService().trophies();
    final dailyStreak = await PoolStreaks.dailyStreak;
    final currentStreak = await PoolStreaks.currentStreak;
    final bestStreak = await PoolStreaks.bestStreak;
    final coins = await PoolWalletService().coins();
    final cash = await PoolWalletService().cash();
    final owned = await PoolCueOwnership().ownedIds();
    final cuesAffordable = kPoolCues.where((cue) {
      if (owned.contains(cue.id)) return false;
      if (cue.isFree) return true;
      if (cue.priceCoins > 0 && coins >= cue.priceCoins) return true;
      if (cue.priceCash > 0 && cash >= cue.priceCash) return true;
      return false;
    }).length;
    final freeRewardAvailable = await poolFreeRewardAvailable();
    final spinsLeft = await PoolSpinService.spinsLeftToday();
    final scratchLeft = await PoolScratchService.playsLeftToday();
    final resetIn =
        PoolWeeklyReset.nextReset().difference(DateTime.now());

    // Live counts — server only, and only while connected.
    var onlineFriends = 0;
    var unreadGifts = 0;
    final service = PoolOnlineService.instance;
    if (service.isOnline) {
      try {
        final friendsRes = await service.fetchFriends();
        final inboxRes = await service.fetchInbox();
        if (friendsRes['ok'] == true && friendsRes['data'] is Map) {
          final friends =
              (friendsRes['data']['friends'] as List?) ?? const [];
          onlineFriends = friends.where((f) {
            if (f is! Map) return false;
            return f['status']?.toString() == 'online';
          }).length;
        }
        if (inboxRes['ok'] == true && inboxRes['data'] is Map) {
          final gifts = (inboxRes['data']['gifts'] as List?) ?? const [];
          unreadGifts = gifts.length;
        }
      } catch (_) {
        // Live counts are best-effort chrome, never a hub blocker.
        onlineFriends = 0;
        unreadGifts = 0;
      }
    }

    // Collection missions that JUST completed: complete, unclaimed,
    // and never toasted. Marked toasted here so the toast fires once.
    final newMissions = <String>[];
    for (final def in kPoolCueCollections) {
      if (!PoolCueCollection.missionComplete(def, owned)) continue;
      if (await PoolCueCollection.missionClaimed(def.id)) continue;
      if (prefs.getBool(_toastedPrefix + def.id) ?? false) continue;
      await prefs.setBool(_toastedPrefix + def.id, true);
      newMissions.add(def.id);
    }

    return PoolHubChromeData(
      trophies: trophies,
      rankTitle: PoolProfileService.rankTitleForTrophies(trophies),
      league: poolLeagueForTrophies(trophies),
      dailyStreak: dailyStreak,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      cuesAffordable: cuesAffordable,
      freeRewardAvailable: freeRewardAvailable,
      spinsLeft: spinsLeft,
      scratchLeft: scratchLeft,
      bonusMissionIn: PoolMissionsService.untilBonusMission(),
      bonusMissionArrived: PoolMissionsService.bonusMissionArrived(),
      leaderboardResetIn: resetIn,
      onlineFriends: onlineFriends,
      unreadGifts: unreadGifts,
      newCollectionMissions: newMissions,
      seasonNumber: seasonNumber,
    );
  }
}
