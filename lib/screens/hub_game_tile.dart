import 'package:flutter/material.dart';

import '../config/localization.dart';
import '../ghamza/ghamza_theme.dart';
import 'hub_game_icon.dart';

/// How strong the card's magenta wash is.
///
/// [vivid] is the غمزة card as it shipped — the full accent gradient.
/// [deep] keeps the same geometry but lets the near-black show through, so a
/// list of twelve cards still reads as one dark surface with lit edges.
enum HubTileTone { vivid, deep }

/// One game in the hub's All-games list.
///
/// Every game uses this card: the same 54px emblem tile, the same type
/// scale, the same badge and chevron. The only thing that changes between
/// games is the mark and the words.
class HubGameTile extends StatelessWidget {
  const HubGameTile({
    super.key,
    required this.mark,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.isNew = false,
    this.playingCount = 0,
    this.isArabic = true,
    this.tone = HubTileTone.deep,
    this.trailingChevron = true,
  });

  final HubGameMark mark;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool isNew;
  final int playingCount;
  final bool isArabic;
  final HubTileTone tone;
  final bool trailingChevron;

  @override
  Widget build(BuildContext context) {
    final bool vivid = tone == HubTileTone.vivid;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 10, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(22),
              color: const Color(0xFF14101F),
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: vivid
                    ? const <Color>[
                        GhamzaColors.accentEnd,
                        GhamzaColors.accentDeep,
                      ]
                    : <Color>[
                        GhamzaColors.accentEnd.withValues(alpha: 0.42),
                        GhamzaColors.accentDeep.withValues(alpha: 0.22),
                      ],
              ),
              border: Border.all(
                color: GhamzaColors.accentGlow.withValues(
                  alpha: vivid ? 0.22 : 0.14,
                ),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: GhamzaColors.accentDeep.withValues(
                    alpha: vivid ? 0.30 : 0.20,
                  ),
                  blurRadius: 18,
                  offset: const Offset(0, 7),
                ),
              ],
            ),
            child: Row(
              children: <Widget>[
                HubGameIcon(mark: mark, size: 54),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: GhamzaType.family,
                                color: GhamzaColors.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          if (isNew) ...<Widget>[
                            const SizedBox(width: 8),
                            _newBadge(),
                          ],
                          if (playingCount > 0) ...<Widget>[
                            const SizedBox(width: 6),
                            _playingBadge(),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: GhamzaType.family,
                          color: GhamzaColors.textPrimary.withValues(alpha: 0.78),
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (trailingChevron)
                  Icon(
                    isArabic
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    color: GhamzaColors.textPrimary.withValues(alpha: 0.75),
                    size: 22,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _newBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: GhamzaColors.accentGradient,
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: GhamzaColors.accentGlow.withValues(alpha: 0.45),
        ),
      ),
      child: Text(
        AppLocalizations.tr3('جديدة', 'جديدة', 'New'),
        style: const TextStyle(
          fontFamily: GhamzaType.family,
          color: Colors.white,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _playingBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: GhamzaColors.accentGlow.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: GhamzaColors.accentGlow.withValues(alpha: 0.45),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 6,
            height: 6,
            decoration: const BoxDecoration(
              color: GhamzaColors.accentGlow,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            isArabic ? '$playingCount بيلعب' : '$playingCount playing',
            style: const TextStyle(
              fontFamily: GhamzaType.family,
              color: GhamzaColors.accentGlow,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
