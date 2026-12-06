import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import '../../widgets/app_banner.dart';
import 'pool_leaderboard.dart';

/// Match-end presentation (audit item 33): the full-table "You Win!"
/// overlay and the winner VS screen.
///
/// The small result panel is gone — when a match ends, the overlay
/// covers the table with the winner, the prize line, the streak and a
/// Rematch button; "View result" opens [PoolWinnerScreen] (winner vs
/// loser cards, prize, opponent status, streak, and the
/// "Congratulations! You passed your friend!" card when the win moved
/// the player past a ladder rival).
///
/// Sharing: there is no share_plus in the app, and url_launcher cannot
/// open a generic share sheet, so the X button opens an X intent-tweet
/// with the message, and Copy puts the same message on the clipboard
/// (with a toast). No new dependency was added.

String _trLang(String language, String eg, String sa, String en) =>
    language == 'English'
        ? en
        : language == 'العربية (السعودية)'
            ? sa
            : eg;

/// Ladder rivals the player crossed with this win: opponents whose
/// trophies sit above [trophiesBefore] and at or below
/// [trophiesAfter]. Pure — unit-tested.
List<String> poolPassedFriends({
  required List<PoolLadderEntry> opponents,
  required int trophiesBefore,
  required int trophiesAfter,
}) {
  if (trophiesAfter <= trophiesBefore) return const <String>[];
  return opponents
      .where(
        (o) => o.trophies > trophiesBefore && o.trophies <= trophiesAfter,
      )
      .map((o) => o.name)
      .toList();
}

/// Share text for a passed-friend win.
String poolPassedFriendShareText({
  required List<String> passedFriends,
  required String myName,
}) {
  final names = passedFriends.length == 1
      ? passedFriends.first
      : passedFriends.take(2).join(' and ');
  return 'I just passed $names on the Kivoo Pool leaderboard! 🏆 '
      'Can you beat $myName? #KivooPool';
}

Future<void> _shareOnX(BuildContext context, String text) async {
  try {
    final uri = Uri.parse(
      'https://twitter.com/intent/tweet?text=${Uri.encodeComponent(text)}',
    );
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) throw StateError('launch failed');
  } catch (_) {
    // No browser / X app: fall back to the clipboard so the share is
    // never silently lost.
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      AppBanner.auto(context, 'Copied — share it anywhere 📋');
    }
  }
}

Future<void> _copyShareText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    AppBanner.auto(context, 'Copied — share it anywhere 📋');
  }
}

/// Full-table win/loss overlay: covers the table with a dark glass
/// card — big result title, reason, prize line (coins / XP /
/// trophies), streak, and Rematch / View result / Hub actions.
class PoolWinOverlay extends StatelessWidget {
  const PoolWinOverlay({
    super.key,
    required this.youWon,
    required this.winnerName,
    required this.reasonLabel,
    required this.language,
    required this.onRematch,
    required this.onViewResult,
    required this.onExit,
    this.prizeCoins,
    this.xpGained,
    this.trophies,
    this.winStreak,
    this.durationLabel,
    this.ballsPotted,
  });

  final bool youWon;
  final String winnerName;
  final String reasonLabel;
  final String language;
  final VoidCallback onRematch;
  final VoidCallback onViewResult;
  final VoidCallback onExit;

  /// Coins won this match (null = unknown / not shown).
  final int? prizeCoins;

  /// XP gained (null = not shown).
  final int? xpGained;

  /// Trophy total after the match (null = not shown).
  final int? trophies;

  /// Current consecutive-wins streak (null = not shown).
  final int? winStreak;

  final String? durationLabel;
  final int? ballsPotted;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.72),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(KivooSpacing.md),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(KivooSpacing.lg),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1E1836), Color(0xFF0E0A1F)],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.55),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.55),
                    blurRadius: 28,
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    youWon ? '🏆' : '🎱',
                    style: const TextStyle(fontSize: 44),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    youWon
                        ? _trLang(language, 'كسبت! 🎉', 'فزت! 🎉', 'You Win!')
                        : _trLang(language, 'خسرت 😞', 'خسرت 😞', 'You Lost'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    reasonLabel,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 14,
                    ),
                  ),
                  if (prizeCoins != null ||
                      xpGained != null ||
                      trophies != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 12,
                      ),
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: KivooTheme.goldCoin.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        children: [
                          if (prizeCoins != null)
                            Text(
                              '+$prizeCoins 🪙',
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                              ),
                            ),
                          if (xpGained != null)
                            Text(
                              '+$xpGained XP',
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
                            ),
                          if (trophies != null)
                            Text(
                              '🏆 $trophies ${_trLang(language, 'كأس', 'كأس', 'trophies')}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (winStreak != null && winStreak! > 1) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEF4444).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color:
                              const Color(0xFFEF4444).withValues(alpha: 0.5),
                        ),
                      ),
                      child: Text(
                        '🔥 ${winStreak}x ${_trLang(language, 'فوز ورا بعض!', 'فوز متتالي!', 'win streak!')}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                  if (durationLabel != null || ballsPotted != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      [
                        if (durationLabel != null)
                          '${_trLang(language, 'المدة', 'المدة', 'Time')}: $durationLabel',
                        if (ballsPotted != null)
                          '${_trLang(language, 'كور دخلت', 'كرات دخلت', 'Balls potted')}: $ballsPotted',
                      ].join(' • '),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        SoundManager.playClick();
                        onRematch();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: KivooTheme.goldCoin,
                        foregroundColor: const Color(0xFF201600),
                        textStyle: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      icon: const Icon(Icons.replay_rounded),
                      label: Text(
                        _trLang(language, 'إعادة اللعب', 'إعادة اللعب', 'Rematch'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            SoundManager.playClick();
                            onViewResult();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: KivooTheme.goldCoin.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ),
                          child: Text(
                            _trLang(
                              language,
                              'النتيجة',
                              'النتيجة',
                              'View result',
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            SoundManager.playClick();
                            onExit();
                          },
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: Colors.white.withValues(alpha: 0.3),
                            ),
                          ),
                          icon: const Icon(Icons.home_rounded),
                          label: Text(
                            _trLang(language, 'الهب', 'الردهة', 'Hub'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Winner VS screen: winner vs loser cards, prize, opponent status,
/// streak, and — when the win moved the player past a ladder rival —
/// the "Congratulations! You passed your friend!" card with share
/// buttons.
class PoolWinnerScreen extends StatelessWidget {
  const PoolWinnerScreen({
    super.key,
    required this.winnerName,
    required this.loserName,
    required this.youWon,
    required this.myName,
    required this.language,
    required this.onRematch,
    required this.onExit,
    this.opponentStatus,
    this.prizeCoins,
    this.xpGained,
    this.trophies,
    this.winStreak,
    this.durationLabel,
    this.ballsPotted,
    this.passedFriends = const <String>[],
    this.onBack,
  });

  final String winnerName;
  final String loserName;
  final bool youWon;
  final String myName;
  final String language;
  final VoidCallback onRematch;
  final VoidCallback onExit;

  /// Opponent status line ("AI opponent", "Online", "Left the game").
  final String? opponentStatus;
  final int? prizeCoins;
  final int? xpGained;
  final int? trophies;
  final int? winStreak;
  final String? durationLabel;
  final int? ballsPotted;

  /// Ladder rivals passed with this win (empty = no card).
  final List<String> passedFriends;

  /// Back to the "You Win!" overlay (null = no back button).
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.82),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(KivooSpacing.md),
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.all(KivooSpacing.lg),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1E1836), Color(0xFF0E0A1F)],
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: KivooTheme.goldCoin.withValues(alpha: 0.55),
                  width: 1.5,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (onBack != null)
                        IconButton(
                          icon: const Icon(
                            Icons.arrow_back_rounded,
                            color: Colors.white70,
                          ),
                          onPressed: onBack,
                        ),
                      Expanded(
                        child: Text(
                          _trLang(
                            language,
                            'نتيجة الماتش',
                            'نتيجة الماتش',
                            'Match result',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      if (onBack != null) const SizedBox(width: 40),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _VsCard(
                        name: winnerName,
                        won: true,
                        language: language,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          'VS',
                          style: TextStyle(
                            color: KivooTheme.goldCoin,
                            fontSize: 20,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      _VsCard(
                        name: loserName,
                        won: false,
                        language: language,
                      ),
                    ],
                  ),
                  if (opponentStatus != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      opponentStatus!,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                  if (prizeCoins != null ||
                      xpGained != null ||
                      trophies != null ||
                      winStreak != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: KivooTheme.goldCoin.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: KivooTheme.goldCoin.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Column(
                        children: [
                          if (prizeCoins != null)
                            Text(
                              '+$prizeCoins 🪙',
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontWeight: FontWeight.w900,
                                fontSize: 20,
                              ),
                            ),
                          if (xpGained != null)
                            Text(
                              '+$xpGained XP',
                              style: TextStyle(
                                color: KivooTheme.goldCoin,
                                fontWeight: FontWeight.w900,
                                fontSize: 15,
                              ),
                            ),
                          if (trophies != null)
                            Text(
                              '🏆 $trophies ${_trLang(language, 'كأس', 'كأس', 'trophies')}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                              ),
                            ),
                          if (winStreak != null && winStreak! > 1)
                            Text(
                              '🔥 ${winStreak}x ${_trLang(language, 'فوز ورا بعض!', 'فوز متتالي!', 'win streak!')}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                                fontSize: 13,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (durationLabel != null || ballsPotted != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      [
                        if (durationLabel != null)
                          '${_trLang(language, 'المدة', 'المدة', 'Time')}: $durationLabel',
                        if (ballsPotted != null)
                          '${_trLang(language, 'كور دخلت', 'كرات دخلت', 'Balls potted')}: $ballsPotted',
                      ].join(' • '),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (youWon && passedFriends.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _PassedFriendCard(
                      passedFriends: passedFriends,
                      myName: myName,
                      language: language,
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () {
                        SoundManager.playClick();
                        onRematch();
                      },
                      style: FilledButton.styleFrom(
                        backgroundColor: KivooTheme.goldCoin,
                        foregroundColor: const Color(0xFF201600),
                        textStyle: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                      icon: const Icon(Icons.replay_rounded),
                      label: Text(
                        _trLang(language, 'إعادة اللعب', 'إعادة اللعب', 'Rematch'),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        SoundManager.playClick();
                        onExit();
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                      ),
                      icon: const Icon(Icons.home_rounded),
                      label: Text(
                        _trLang(language, 'رجوع للهب', 'رجوع للهب', 'Back to Hub'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VsCard extends StatelessWidget {
  const _VsCard({
    required this.name,
    required this.won,
    required this.language,
  });

  final String name;
  final bool won;
  final String language;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: won
              ? KivooTheme.goldCoin.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: won
                ? KivooTheme.goldCoin
                : Colors.white.withValues(alpha: 0.15),
            width: won ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Text(
              won ? '👑' : '🎱',
              style: const TextStyle(fontSize: 26),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              won
                  ? _trLang(language, 'الفائز', 'الفائز', 'Winner')
                  : _trLang(language, 'الخسران', 'الخاسر', 'Loser'),
              style: TextStyle(
                color: won
                    ? KivooTheme.goldCoin
                    : Colors.white.withValues(alpha: 0.6),
                fontWeight: FontWeight.w800,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Congratulations! You passed your friend!" — shown when the win
/// moved the player past a ladder rival, with X-share + copy buttons.
class _PassedFriendCard extends StatelessWidget {
  const _PassedFriendCard({
    required this.passedFriends,
    required this.myName,
    required this.language,
  });

  final List<String> passedFriends;
  final String myName;
  final String language;

  @override
  Widget build(BuildContext context) {
    final names = passedFriends.length == 1
        ? passedFriends.first
        : passedFriends.join(', ');
    final shareText = poolPassedFriendShareText(
      passedFriends: passedFriends,
      myName: myName,
    );
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF7C3AED), Color(0xFF4C1D95)],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: KivooTheme.goldCoin.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        children: [
          const Text('🎉', style: TextStyle(fontSize: 26)),
          const SizedBox(height: 4),
          Text(
            _trLang(
              language,
              'مبروك! عديت صاحبك!',
              'مبروك! تجاوزت صديقك!',
              'Congratulations! You passed your friend!',
            ),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            names,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: KivooTheme.goldCoin,
              fontWeight: FontWeight.w900,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    SoundManager.playClick();
                    _shareOnX(context, shareText);
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.black,
                    foregroundColor: Colors.white,
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  icon: const Text(
                    '𝕏',
                    style: TextStyle(fontWeight: FontWeight.w900),
                  ),
                  label: Text(
                    _trLang(language, 'شارك', 'شارك', 'Share on X'),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () {
                    SoundManager.playClick();
                    _copyShareText(context, shareText);
                  },
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white54),
                  ),
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: Text(_trLang(language, 'نسخ', 'نسخ', 'Copy')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
