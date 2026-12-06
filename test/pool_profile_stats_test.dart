import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_cues.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_profile.dart';
import 'package:kivoo/pool/pool_progress.dart';
import 'package:kivoo/pool/pool_social.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _win = PoolMatchResult(
  winnerSeat: 0,
  reason: 'eight',
  ballsPottedByWinner: 8,
  duration: Duration(minutes: 3),
  xpEarned: 50,
);

const _loss = PoolMatchResult(
  winnerSeat: 1,
  reason: 'eight',
  ballsPottedByWinner: 8,
  duration: Duration(minutes: 3),
  xpEarned: 15,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  group('win %', () {
    test('0 games -> 0%, otherwise wins / games', () {
      expect(PoolProfileService.winPercent(0, 0), 0);
      expect(PoolProfileService.winPercent(3, 3), 100);
      expect(PoolProfileService.winPercent(2, 3), closeTo(66.67, 0.01));
      expect(PoolProfileService.winPercent(0, 5), 0);
      expect(PoolProfileService.winPercent(1, 4), 25);
    });
  });

  group('rank titles', () {
    test('<200 Rookie, <500 Skilled, <1000 Expert, else Virtuoso', () {
      expect(PoolProfileService.rankTitleForTrophies(0), 'Rookie');
      expect(PoolProfileService.rankTitleForTrophies(199), 'Rookie');
      expect(PoolProfileService.rankTitleForTrophies(200), 'Skilled');
      expect(PoolProfileService.rankTitleForTrophies(499), 'Skilled');
      expect(PoolProfileService.rankTitleForTrophies(500), 'Expert');
      expect(PoolProfileService.rankTitleForTrophies(999), 'Expert');
      expect(PoolProfileService.rankTitleForTrophies(1000), 'Virtuoso');
      expect(PoolProfileService.rankTitleForTrophies(5000), 'Virtuoso');
    });
  });

  group('VIP level mapping', () {
    test('VIP 1 at 0 points, +1 level per 1000 points', () {
      expect(PoolProfileService.vipLevelForPoints(0), 1);
      expect(PoolProfileService.vipLevelForPoints(999), 1);
      expect(PoolProfileService.vipLevelForPoints(1000), 2);
      expect(PoolProfileService.vipLevelForPoints(2500), 3);
      expect(PoolProfileService.vipLevelForPoints(10000), 11);
    });

    test('points into / to next VIP level', () {
      expect(PoolProfileService.vipPointsIntoLevel(2500), 500);
      expect(PoolProfileService.vipPointsToNextLevel(2500), 500);
      expect(PoolProfileService.vipPointsIntoLevel(1000), 0);
      expect(PoolProfileService.vipPointsToNextLevel(1000), 1000);
    });
  });

  group('streak + lifetime stats recording', () {
    test('recordMatchEnd banks lifetime winnings, balls, streaks',
        () async {
      final profile = PoolProfileService();

      await PoolProgress.recordMatchEnd(
        result: _win,
        ballsPottedByYou: 7,
        difficulty: PoolDifficulty.easy, // win = 200 coins
      );
      expect(await profile.lifetimeWinnings(), 200);
      expect(await profile.ballsPotted(), 7);
      expect(await profile.winStreak(), 1);
      expect(await profile.bestWinStreak(), 1);

      await PoolProgress.recordMatchEnd(
        result: _win,
        ballsPottedByYou: 8,
        difficulty: PoolDifficulty.easy,
      );
      expect(await profile.lifetimeWinnings(), 400);
      expect(await profile.ballsPotted(), 15);
      expect(await profile.winStreak(), 2);
      expect(await profile.bestWinStreak(), 2);

      await PoolProgress.recordMatchEnd(
        result: _loss,
        ballsPottedByYou: 5,
        difficulty: PoolDifficulty.normal, // loss = 25 consolation
      );
      expect(await profile.lifetimeWinnings(), 425);
      expect(await profile.ballsPotted(), 20);
      expect(await profile.winStreak(), 0);
      expect(await profile.bestWinStreak(), 2);
    });

    test('practice quit records nothing', () async {
      const practice = PoolMatchResult(
        winnerSeat: -1,
        reason: 'practice',
        ballsPottedByWinner: 0,
        duration: Duration(minutes: 1),
        xpEarned: 0,
      );
      final profile = PoolProfileService();
      await PoolProgress.recordMatchEnd(
        result: practice,
        ballsPottedByYou: 3,
        difficulty: PoolDifficulty.easy,
      );
      expect(await profile.lifetimeWinnings(), 0);
      expect(await profile.ballsPotted(), 0);
      expect(await profile.winStreak(), 0);
    });

    test('cheers + tournaments start at 0 (no such features yet)',
        () async {
      final profile = PoolProfileService();
      expect(await profile.cheersReceived(), 0);
      expect(await profile.cheersSent(), 0);
      expect(await profile.tournamentsWon(), 0);
    });
  });

  group('rings', () {
    const starters = <String>{'maple'};
    const starterAvatars = <String>{'mega'};
    const starterFrames = <String>{'none'};
    const starterChats = <String>{'classic'};
    const starterStickers = <String>{'faces'};

    List<PoolCollectionRing> rings({
      Set<String> cues = starters,
      Set<String> avatars = starterAvatars,
      Set<String> frames = starterFrames,
      Set<String> chats = starterChats,
      Set<String> stickers = starterStickers,
    }) =>
        PoolCollectionCompletion.completedRings(
          ownedCues: cues,
          ownedAvatars: avatars,
          ownedFrames: frames,
          ownedChats: chats,
          ownedStickers: stickers,
        );

    test('starter collection earns no ring', () {
      expect(rings(), isEmpty);
    });

    test('owning a whole cue category earns its ring', () {
      // Categories grew with the catalog (43 cues: Standard 8,
      // Victory 21, Surprise 5, Country 9) — a ring needs the whole
      // grown category, so build the sets from the catalog, not from
      // the old 12-cue ids.
      Set<String> cueIds(PoolCueCategory category) =>
          PoolCueOwnership.byCategory(category)
              .map((c) => c.id)
              .toSet();
      final standard = rings(cues: cueIds(PoolCueCategory.standard));
      expect(standard.map((r) => r.id), contains('cue_standard'));
      expect(standard.length, 1);

      expect(
        rings(cues: cueIds(PoolCueCategory.surprise)).map((r) => r.id),
        contains('cue_surprise'),
      );
      expect(
        rings(cues: cueIds(PoolCueCategory.country)).map((r) => r.id),
        contains('cue_country'),
      );
    });

    test('owning a whole social set earns its ring', () {
      final allAvatars = kPoolAvatars.map((a) => a.id).toSet();
      expect(
        rings(avatars: allAvatars).map((r) => r.id),
        contains('social_avatars'),
      );
      final allStickers = kPoolStickerPacks.map((p) => p.id).toSet();
      expect(
        rings(stickers: allStickers).map((r) => r.id),
        contains('social_stickers'),
      );
    });

    test('newlyCompletedRings fires once per set', () async {
      final owned = PoolCueOwnership.byCategory(PoolCueCategory.standard)
          .map((c) => c.id)
          .toSet();
      final first = await PoolCollectionCompletion.newlyCompletedRings(
        ownedCues: owned,
        ownedAvatars: starterAvatars,
        ownedFrames: starterFrames,
        ownedChats: starterChats,
        ownedStickers: starterStickers,
      );
      expect(first.map((r) => r.id), contains('cue_standard'));
      final second = await PoolCollectionCompletion.newlyCompletedRings(
        ownedCues: owned,
        ownedAvatars: starterAvatars,
        ownedFrames: starterFrames,
        ownedChats: starterChats,
        ownedStickers: starterStickers,
      );
      expect(second, isEmpty);
    });
  });

  group('collection power', () {
    test('starter items: maple (200) + 4 free social items (40) = 240',
        () {
      expect(
        PoolCollectionCompletion.collectionPower(
          ownedCues: {'maple'},
          ownedAvatars: {'mega'},
          ownedFrames: {'none'},
          ownedChats: {'classic'},
          ownedStickers: {'faces'},
        ),
        240,
      );
    });

    test('cue stats sum + 10 per owned social item', () {
      // Violet: 58 + 62 + 55 + 60 = 235; maple 200; social 4 x 10.
      expect(
        PoolCollectionCompletion.collectionPower(
          ownedCues: {'maple', 'violet'},
          ownedAvatars: {'mega'},
          ownedFrames: {'none'},
          ownedChats: {'classic'},
          ownedStickers: {'faces'},
        ),
        475,
      );
      // One extra avatar adds 10.
      expect(
        PoolCollectionCompletion.collectionPower(
          ownedCues: {'maple'},
          ownedAvatars: {'mega', 'shark'},
          ownedFrames: {'none'},
          ownedChats: {'classic'},
          ownedStickers: {'faces'},
        ),
        250,
      );
    });
  });
}
