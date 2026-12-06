import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/pool/pool_cues.dart';
import 'package:kivoo/pool/pool_match.dart';
import 'package:kivoo/pool/pool_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('PoolProfileService levels', () {
    test('xpNeededForLevel grows 100 per level', () {
      expect(PoolProfileService.xpNeededForLevel(1), 100);
      expect(PoolProfileService.xpNeededForLevel(2), 200);
      expect(PoolProfileService.xpNeededForLevel(3), 300);
    });

    test('levelForXp thresholds', () {
      expect(PoolProfileService.levelForXp(0), 1);
      expect(PoolProfileService.levelForXp(99), 1);
      expect(PoolProfileService.levelForXp(100), 2);
      expect(PoolProfileService.levelForXp(299), 2);
      expect(PoolProfileService.levelForXp(300), 3);
      expect(PoolProfileService.levelForXp(599), 3);
      expect(PoolProfileService.levelForXp(600), 4);
    });

    test('xpIntoLevel is the remainder inside the level', () {
      expect(PoolProfileService.xpIntoLevel(0), 0);
      expect(PoolProfileService.xpIntoLevel(150), 50);
      expect(PoolProfileService.xpIntoLevel(350), 50);
      expect(PoolProfileService.xpIntoLevel(600), 0);
    });

    test('xpForResult: win 50, loss 15, practice 0', () {
      const win = PoolMatchResult(
        winnerSeat: 0,
        reason: 'eight',
        ballsPottedByWinner: 8,
        duration: Duration(minutes: 3),
        xpEarned: 50,
      );
      const loss = PoolMatchResult(
        winnerSeat: 1,
        reason: 'eight',
        ballsPottedByWinner: 8,
        duration: Duration(minutes: 3),
        xpEarned: 15,
      );
      const practice = PoolMatchResult(
        winnerSeat: -1,
        reason: 'practice',
        ballsPottedByWinner: 0,
        duration: Duration(minutes: 1),
        xpEarned: 0,
      );
      expect(PoolProfileService.xpForResult(win), 50);
      expect(PoolProfileService.xpForResult(loss), 15);
      expect(PoolProfileService.xpForResult(practice), 0);
      expect(win.youWon, isTrue);
      expect(loss.youWon, isFalse);
    });
  });

  group('PoolProfileService.recordMatch', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('banks XP, counts games, flags the level-up', () async {
      final service = PoolProfileService();
      const win = PoolMatchResult(
        winnerSeat: 0,
        reason: 'eight',
        ballsPottedByWinner: 8,
        duration: Duration(minutes: 3),
        xpEarned: 50,
      );
      const loss = PoolMatchResult(
        winnerSeat: 1,
        reason: 'early-eight',
        ballsPottedByWinner: 5,
        duration: Duration(minutes: 2),
        xpEarned: 15,
      );

      final first = await service.recordMatch(win);
      expect(first.xp, 50);
      expect(first.gained, 50);
      expect(first.level, 1);
      expect(first.leveledUp, isFalse);

      final second = await service.recordMatch(win);
      expect(second.xp, 100);
      expect(second.level, 2);
      expect(second.leveledUp, isTrue);

      final third = await service.recordMatch(loss);
      expect(third.xp, 115);
      expect(third.gained, 15);
      expect(third.leveledUp, isFalse);

      expect(await service.xp(), 115);
      expect(await service.level(), 2);
      expect(await service.gamesPlayed(), 3);
      expect(await service.gamesWon(), 2);
    });

    test('cue selection persists', () async {
      final service = PoolProfileService();
      expect(await service.selectedCueId(), 'neon_shadow');
      await service.setSelectedCueId('violet');
      expect(await service.selectedCueId(), 'violet');
    });
  });

  group('pool cues', () {
    test('43 cues; unknown id falls back to maple', () {
      expect(kPoolCues.length, 43);
      expect(
        kPoolCues.map((c) => c.id).take(3),
        ['maple', 'violet', 'emerald'],
      );
      expect(poolCueById('violet').name, 'Kivoo Violet');
      expect(poolCueById('neon_nights').name, 'Neon Nights');
      expect(poolCueById('nope').id, 'maple');
      expect(poolCueById(null).id, 'maple');
    });
  });

  group('PoolMatchConfig', () {
    test('defaults are vs AI, Normal, Neon Shadow cue', () {
      const config = PoolMatchConfig();
      expect(config.mode, PoolMatchMode.vsAi);
      expect(config.difficulty, PoolDifficulty.normal);
      expect(config.cueId, 'neon_shadow');
      expect(config.isPractice, isFalse);
      const practice = PoolMatchConfig(mode: PoolMatchMode.practice);
      expect(practice.isPractice, isTrue);
    });
  });
}
