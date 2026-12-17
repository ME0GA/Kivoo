import 'package:flutter/material.dart';

import '../config/localization.dart';

/// Presence state for another player, as reported by
/// PoolOnlineService.onPresence ({uid, name, status, lastSeenMs}).
enum PoolPresence { online, away, offline, unknown }

PoolPresence poolPresenceFromStatus(String? status) {
  switch (status) {
    case 'online':
      return PoolPresence.online;
    case 'away':
      return PoolPresence.away;
    case 'offline':
      return PoolPresence.offline;
    default:
      return PoolPresence.unknown;
  }
}

/// "آخر ظهور ..." label from a lastSeenMs epoch, or null when there is
/// nothing honest to say (no timestamp / in the future).
String? poolLastSeenLabel(int? lastSeenMs, {DateTime? now}) {
  if (lastSeenMs == null || lastSeenMs <= 0) return null;
  final seen = DateTime.fromMillisecondsSinceEpoch(lastSeenMs);
  final diff = (now ?? DateTime.now()).difference(seen);
  if (diff.isNegative) return null;
  final String ago;
  if (diff.inMinutes < 1) {
    ago = AppLocalizations.tr3('من لحظات', 'قبل لحظات', 'just now');
  } else if (diff.inMinutes < 60) {
    ago = AppLocalizations.tr3(
      'من ${diff.inMinutes} دقيقة',
      'قبل ${diff.inMinutes} دقيقة',
      '${diff.inMinutes}m ago',
    );
  } else if (diff.inHours < 24) {
    ago = AppLocalizations.tr3(
      'من ${diff.inHours} ساعة',
      'قبل ${diff.inHours} ساعة',
      '${diff.inHours}h ago',
    );
  } else {
    ago = AppLocalizations.tr3(
      'من ${diff.inDays} يوم',
      'قبل ${diff.inDays} يوم',
      '${diff.inDays}d ago',
    );
  }
  return '${AppLocalizations.tr3('آخر ظهور', 'آخر ظهور', 'Last seen')} $ago';
}

/// The one shared avatar for other players, so presence treatment cannot
/// drift between screens (friends list, leaderboard, club members,
/// online chat / inbox picker).
///
/// Offline: the avatar itself is dimmed to ~45% opacity and carries a
/// small offline marker (grey disc with a dash) instead of the online
/// dot. Online: green dot. Away: amber dot. Unknown (no presence data
/// at that call site): no marker and no dimming — never fake a state.
class PoolPresenceAvatar extends StatelessWidget {
  const PoolPresenceAvatar({
    super.key,
    required this.name,
    this.presence = PoolPresence.unknown,
    this.radius = 30,
    this.backgroundColor = const Color(0x599B4DFF),
    this.foregroundColor = const Color(0xFFF3EFFF),
    this.ringColor = const Color(0xFF1A1028),
    this.gradient,
    this.borderColor,
    this.borderWidth = 1,
  });

  final String name;
  final PoolPresence presence;
  final double radius;
  final Color backgroundColor;
  final Color foregroundColor;

  /// Border colour around the presence marker, matching the surface the
  /// avatar sits on.
  final Color ringColor;

  /// Optional disc styling for surfaces whose avatar is a gradient disc
  /// with a ring (club members/chat) instead of a flat CircleAvatar.
  final Gradient? gradient;
  final Color? borderColor;
  final double borderWidth;

  @override
  Widget build(BuildContext context) {
    final offline = presence == PoolPresence.offline;
    final markerSize = (radius * 0.57).clamp(12.0, 20.0);
    return Stack(
      children: <Widget>[
        Opacity(
          opacity: offline ? 0.45 : 1.0,
          child: gradient == null && borderColor == null
              ? CircleAvatar(
                  radius: radius,
                  backgroundColor: backgroundColor,
                  child: Text(
                    name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: TextStyle(
                      color: foregroundColor,
                      fontSize: radius * 0.72,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                )
              : Container(
                  width: radius * 2,
                  height: radius * 2,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: gradient == null ? backgroundColor : null,
                    gradient: gradient,
                    border: borderColor == null
                        ? null
                        : Border.all(color: borderColor!, width: borderWidth),
                  ),
                  child: Text(
                    name.isEmpty ? '?' : name[0].toUpperCase(),
                    style: TextStyle(
                      color: foregroundColor,
                      fontSize: radius * 0.72,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
        ),
        if (presence != PoolPresence.unknown)
          PositionedDirectional(
            end: 0,
            bottom: 0,
            child: Container(
              width: markerSize,
              height: markerSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: switch (presence) {
                  PoolPresence.online => const Color(0xFF4ADE80),
                  PoolPresence.away => const Color(0xFFFBBF24),
                  PoolPresence.offline => const Color(0xFF6B6153),
                  PoolPresence.unknown => Colors.transparent,
                },
                border: Border.all(color: ringColor, width: 2.5),
              ),
              child: offline
                  ? Icon(
                      Icons.remove_rounded,
                      size: markerSize * 0.72,
                      color: const Color(0xFFF3EFFF),
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}
