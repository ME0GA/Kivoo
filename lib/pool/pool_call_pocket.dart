import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import 'pool_engine.dart';

/// Call-pocket (audit item 14): before shooting the 8-ball — or every
/// shot under the "Call Pocket on All Shots" event variant — the player
/// taps a pocket to call it. Potting the 8 in a different pocket loses
/// the game (see [poolAnalyzeShot]); potting another ball in a
/// different pocket is a foul.
///
/// Pockets are indexed exactly like [poolPockets]: 0 top-left, 1
/// top-middle, 2 top-right, 3 bottom-left, 4 bottom-middle, 5
/// bottom-right.

/// English pocket labels, in [poolPockets] order.
const List<String> kPoolPocketLabelsEn = <String>[
  'Top Left',
  'Top Middle',
  'Top Right',
  'Bottom Left',
  'Bottom Middle',
  'Bottom Right',
];

/// Arabic pocket labels, in [poolPockets] order.
const List<String> kPoolPocketLabelsAr = <String>[
  'أعلى يسار',
  'أعلى وسط',
  'أعلى يمين',
  'أسفل يسار',
  'أسفل وسط',
  'أسفل يمين',
];

String poolPocketLabel(int index, String language) {
  final i = index.clamp(0, 5);
  return language == 'English'
      ? kPoolPocketLabelsEn[i]
      : kPoolPocketLabelsAr[i];
}

/// Pocket nearest to a tap in table coordinates, or null when the tap
/// is further than [maxDist] table units from every pocket. The match
/// screens use this so a tap on the table itself can call a pocket.
int? poolNearestPocketIndex(
  double x,
  double y, {
  double maxDist = 6,
}) {
  var best = -1;
  var bestDist = double.infinity;
  for (var i = 0; i < poolPockets.length; i++) {
    final p = poolPockets[i];
    final dx = x - p.x;
    final dy = y - p.y;
    final d = math.sqrt(dx * dx + dy * dy);
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return bestDist <= maxDist ? best : null;
}

/// Pocket the aim guide is pointing at: the pocket nearest the
/// predicted path of the contacted ball (line of centers), or nearest
/// the cushion point when no ball is hit. Used for the AI's call, so
/// the AI calls the pocket it is actually shooting at.
int poolAiCalledPocket(List<PoolBall> balls, double angle) {
  final guide = poolAimGuide(balls, angle);
  double tx;
  double ty;
  if (guide.hitBall != null) {
    final hit = balls.firstWhere(
      (b) => b.n == guide.hitBall,
      orElse: () => balls.first,
    );
    tx = hit.x + guide.ballDirX * 25;
    ty = hit.y + guide.ballDirY * 25;
  } else {
    tx = guide.wallX;
    ty = guide.wallY;
  }
  var best = 0;
  var bestDist = double.infinity;
  for (var i = 0; i < poolPockets.length; i++) {
    final p = poolPockets[i];
    final dx = tx - p.x;
    final dy = ty - p.y;
    final d = dx * dx + dy * dy;
    if (d < bestDist) {
      bestDist = d;
      best = i;
    }
  }
  return best;
}

/// Which pocket the table painter should highlight green: the called
/// pocket, once the shooter has called one. Null = no highlight yet.
int? poolPocketToHighlight({
  required bool onEight,
  required int? calledPocket,
}) {
  if (calledPocket != null) return calledPocket;
  return null;
}

/// Show the "tap a pocket" hint rings (all pockets, soft gold) while
/// the shooter is on the 8 (or under call-pocket-all-shots) and has not
/// called a pocket yet.
bool poolShowPocketHint({
  required bool callRequired,
  required int? calledPocket,
}) =>
    callRequired && calledPocket == null;

/// Call-pocket picker: a mini table diagram with six tappable pockets.
/// Returns the picked pocket index, or null when dismissed.
Future<int?> showPoolCallPocketSheet(
  BuildContext context, {
  required String language,
  int? selected,
}) async {
  SoundManager.playClick();
  return showModalBottomSheet<int>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (context) {
      var picked = selected;
      return StatefulBuilder(
        builder: (context, setSheetState) {
          final title = language == 'English'
              ? 'Call a pocket'
              : 'اختار الجيب';
          final hint = language == 'English'
              ? 'Tap the pocket you will pot the ball into.'
              : 'دوس على الجيب اللي هتدخّل فيه الكورة.';
          final confirm = language == 'English' ? 'Confirm' : 'تأكيد';
          return Container(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            decoration: const BoxDecoration(
              color: Color(0xFF14102A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 44,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                // Mini table: green felt, six pocket buttons.
                AspectRatio(
                  aspectRatio: 2,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF3AA76A), Color(0xFF166038)],
                      ),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: const Color(0xFFD4AF37),
                        width: 3,
                      ),
                    ),
                    child: Stack(
                      children: [
                        for (var i = 0; i < poolPockets.length; i++)
                          Align(
                            alignment: Alignment(
                              poolPockets[i].x / poolTableWidth * 2 - 1,
                              poolPockets[i].y / poolTableHeight * 2 - 1,
                            ),
                            child: _PocketButton(
                              selected: picked == i,
                              onTap: () {
                                SoundManager.playClick();
                                setSheetState(() => picked = i);
                              },
                            ),
                          ),
                        Center(
                          child: Text(
                            '🎱',
                            style: TextStyle(
                              fontSize: 26,
                              color: Colors.white.withValues(alpha: 0.85),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: picked == null
                        ? null
                        : () => Navigator.of(context).pop(picked),
                    style: FilledButton.styleFrom(
                      backgroundColor: KivooTheme.goldCoin,
                      foregroundColor: const Color(0xFF201600),
                      disabledBackgroundColor:
                          Colors.white.withValues(alpha: 0.10),
                      disabledForegroundColor:
                          Colors.white.withValues(alpha: 0.35),
                      textStyle: const TextStyle(fontWeight: FontWeight.w900),
                    ),
                    child: Text(
                      picked == null
                          ? poolPocketLabel(0, language)
                          : '$confirm • ${poolPocketLabel(picked!, language)}',
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

/// One tappable pocket on the mini table: a black hole with a gold
/// rim, green + glowing once picked.
class _PocketButton extends StatelessWidget {
  const _PocketButton({required this.selected, required this.onTap});

  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: selected ? const Color(0xFF22C55E) : const Color(0xFF000000),
          border: Border.all(
            color: selected ? Colors.white : const Color(0xFFD4AF37),
            width: selected ? 3 : 2,
          ),
          boxShadow: selected
              ? [
                  BoxShadow(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.6),
                    blurRadius: 12,
                    spreadRadius: 2,
                  ),
                ]
              : null,
        ),
        alignment: Alignment.center,
        child: Text(
          selected ? '✓' : '•',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w900,
          ),
        ),
      ),
    );
  }
}
