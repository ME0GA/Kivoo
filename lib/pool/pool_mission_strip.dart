import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../config/app_theme.dart';
import 'pool_missions.dart';
import 'pool_missions_cubit.dart';
import 'pool_sheets.dart';

/// The hub's Daily Missions strip (video 1/2): today's mission
/// progress at a glance + a Go button that opens the missions sheet.
/// Placed by the hub worker — this file only builds the strip.
///
/// Shows the first incomplete mission (title + progress bar) and how
/// many of today's missions are done. Tapping Go (or the strip)
/// opens [showPoolMissionsSheet]; [onChanged] fires after a claim so
/// the hub can refresh its balances.
class PoolMissionStrip extends StatefulWidget {
  const PoolMissionStrip({
    super.key,
    required this.dark,
    required this.language,
    required this.onChanged,
  });

  final bool dark;
  final String language;
  final VoidCallback onChanged;

  @override
  State<PoolMissionStrip> createState() => _PoolMissionStripState();
}

class _PoolMissionStripState extends State<PoolMissionStrip> {
  // Today's missions live in MissionsCubit (app root); the strip
  // watches it and refreshes on entry / after the sheet.
  @override
  void initState() {
    super.initState();
    context.read<MissionsCubit>().load();
  }

  Future<void> _open() async {
    await showPoolMissionsSheet(
      context,
      dark: widget.dark,
      language: widget.language,
      onChanged: widget.onChanged,
    );
    if (mounted) await context.read<MissionsCubit>().load();
  }

  @override
  Widget build(BuildContext context) {
    final missionsState = context.watch<MissionsCubit>().state;
    final missions = missionsState.missions;
    final dark = widget.dark;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    if (missionsState.loading) {
      return const SizedBox(height: 64);
    }
    final claimable = missions.where((m) => m.claimable).length;
    final done = missions.where((m) => m.done || m.claimed).length;
    final total = missions.length;
    PoolMissionState? next;
    for (final m in missions) {
      if (!m.done && !m.locked) {
        next = m;
        break;
      }
    }
    next ??= missions.isNotEmpty ? missions.first : null;
    final title = next == null
        ? ''
        : widget.language == 'English'
            ? next.def.titleEn
            : next.def.titleAr;
    final progress = next == null
        ? 0.0
        : (next.progress / next.def.target).clamp(0.0, 1.0);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _open,
        borderRadius: BorderRadius.circular(KivooTheme.rLg),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: dark
                ? Colors.white.withValues(alpha: 0.05)
                : Colors.black.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(KivooTheme.rLg),
            border: Border.all(
              color: claimable > 0
                  ? KivooTheme.goldCoin
                  : (dark
                      ? Colors.white.withValues(alpha: 0.10)
                      : Colors.black.withValues(alpha: 0.08)),
              width: claimable > 0 ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              const Text('🎯', style: TextStyle(fontSize: 26)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$done/$total',
                          style: TextStyle(
                            color: muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(5),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 7,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          claimable > 0
                              ? KivooTheme.goldCoin
                              : KivooTheme.accent(dark),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                height: 36,
                child: FilledButton(
                  onPressed: _open,
                  style: FilledButton.styleFrom(
                    backgroundColor: KivooTheme.goldCoin,
                    foregroundColor: const Color(0xFF201600),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    textStyle: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  child: Text(
                    widget.language == 'English' ? 'Go' : 'يلا',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
