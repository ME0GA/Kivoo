import 'package:flutter/material.dart';

import '../../config/app_theme.dart';
import '../../services/sound_manager.dart';
import 'pool_cues.dart';
import 'pool_table_view.dart';
import 'pool_widgets.dart';

/// Opponent profile popup (audit item 13): tapping the opponent's
/// avatar / name in a match opens this card — winnings, cheers, club,
/// equipped cue.
///
/// Local matches feed it from local data (the AI's fixed profile +
/// the local cheer counters). Online matches feed it from the server
/// state (name + status only, until stage 3 sends the rest) — the
/// fields are nullable and render as "—" when unknown, never as
/// invented numbers.

class PoolOpponentProfile {
  const PoolOpponentProfile({
    required this.name,
    this.cueId,
    this.level,
    this.winnings,
    this.cheersReceived,
    this.cheersSent,
    this.club,
    this.trophies,
    this.status,
  });

  /// Display name.
  final String name;

  /// Equipped cue id (see [kPoolCues]); null = unknown.
  final String? cueId;

  /// Pool level; null = unknown.
  final int? level;

  /// Lifetime winnings in pool coins; null = unknown.
  final int? winnings;

  /// Cheers received / sent; null = unknown.
  final int? cheersReceived;
  final int? cheersSent;

  /// Club name; null = no club / unknown.
  final String? club;

  /// Trophies; null = unknown.
  final int? trophies;

  /// Short status line ("AI opponent", "Online", "Left the game").
  final String? status;
}

/// The AI's fixed local profile: a mid-level Kivoo Club player on the
/// Shadow Strike cue. Winnings / trophies stay null — the AI banks no
/// career stats locally, so the popup shows "—" instead of inventing
/// numbers. Cheers come from [PoolLocalCheers] at the call site.
PoolOpponentProfile poolAiOpponentProfile({
  required String aiName,
  required bool easy,
  required int cheersReceivedByAi,
  required int cheersSentByAi,
}) =>
    PoolOpponentProfile(
      name: aiName,
      cueId: 'shadow',
      level: easy ? 5 : 12,
      winnings: null,
      cheersReceived: cheersReceivedByAi,
      cheersSent: cheersSentByAi,
      club: 'Kivoo Club',
      trophies: null,
      status: 'AI opponent',
    );

Future<void> showPoolOpponentPopup(
  BuildContext context, {
  required PoolOpponentProfile profile,
  required String language,
}) async {
  SoundManager.playClick();
  final tr = (String eg, String sa, String en) =>
      language == 'English'
          ? en
          : language == 'العربية (السعودية)'
              ? sa
              : eg;
  String num(int? v) => v == null ? '—' : v.toString();
  await showDialog<void>(
    context: context,
    builder: (context) {
      final cue = profile.cueId == null
          ? null
          : poolCueById(profile.cueId);
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF1E1836), Color(0xFF0E0A1F)],
            ),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
              color: KivooTheme.goldCoin.withValues(alpha: 0.5),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 24,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PoolAvatarCircle(name: profile.name, seat: 1),
              const SizedBox(height: 10),
              Text(
                profile.name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (profile.status != null) ...[
                const SizedBox(height: 2),
                Text(
                  profile.status!,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  _StatCell(
                    label: tr('المستوى', 'المستوى', 'Level'),
                    value: num(profile.level),
                  ),
                  _StatCell(
                    label: tr('الكؤوس', 'الكؤوس', 'Trophies'),
                    value: num(profile.trophies),
                  ),
                  _StatCell(
                    label: tr('الفوز', 'الفوز', 'Winnings'),
                    value: profile.winnings == null
                        ? '—'
                        : '${profile.winnings} 🪙',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _StatCell(
                    label: tr('تشجيع وصل', 'تشجيع وصل', 'Cheers received'),
                    value: '👏 ${num(profile.cheersReceived)}',
                  ),
                  _StatCell(
                    label: tr('تشجيع بعت', 'تشجيع أرسل', 'Cheers sent'),
                    value: '👏 ${num(profile.cheersSent)}',
                  ),
                  _StatCell(
                    label: tr('النادي', 'النادي', 'Club'),
                    value: profile.club ?? '—',
                  ),
                ],
              ),
              if (cue != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'العصاية المجهزة',
                          'العصا المجهزة',
                          'Equipped cue',
                        ),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.65),
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          SizedBox(
                            width: 72,
                            child: PoolMiniCue(
                              shaftTop: cue.shaftTop,
                              shaftBottom: cue.shaftBottom,
                              butt: cue.butt,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  language == 'English'
                                      ? cue.name
                                      : cue.nameAr,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  'Force ${cue.force} • Spin ${cue.spin}',
                                  style: TextStyle(
                                    color: Colors.white.withValues(
                                      alpha: 0.65,
                                    ),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.goldCoin,
                    foregroundColor: const Color(0xFF201600),
                    textStyle: const TextStyle(fontWeight: FontWeight.w900),
                  ),
                  child: Text(tr('تمام', 'تمام', 'Got it')),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _StatCell extends StatelessWidget {
  const _StatCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
