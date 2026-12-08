import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_shell.dart';

/// The Club screen's body, built from the kit's club parts: the member row,
/// the gold button, the count pill and the announcement plate.
///
/// Every measurement below is in the part's own reference pixels and is
/// multiplied by [k], the kit scale, exactly as the rest of the shell does.

enum PoolClubRank { leader, vice, member }

/// One row of the members list. Only what the club actually gives us is
/// filled: a name, and whatever stats we hold for that player.
class PoolClubMember {
  const PoolClubMember({
    required this.name,
    this.level,
    this.trophies,
    this.rank = PoolClubRank.member,
    this.online = false,
  });

  final String name;
  final int? level;
  final int? trophies;
  final PoolClubRank rank;
  final bool online;

  String get initial {
    final trimmed = name.trim();
    return trimmed.isEmpty ? '?' : trimmed.substring(0, 1);
  }
}

/// The club's own numbers, as the club card prints them. Anything the
/// service does not send stays null and its slot is left out rather than
/// filled with a made-up value.
class PoolClubSummary {
  const PoolClubSummary({
    required this.name,
    required this.members,
    required this.maxMembers,
    required this.league,
    required this.questProgress,
    required this.questTarget,
    this.announcement,
  });

  final String name;
  final int members;
  final int maxMembers;
  final String league;
  final int questProgress;
  final int questTarget;
  final String? announcement;

  double get questRatio =>
      questTarget <= 0 ? 0 : (questProgress / questTarget).clamp(0.0, 1.0);
}

// ---------------------------------------------------------------------------
// Kit parts
// ---------------------------------------------------------------------------

/// `member_row_plate` 874x44, insets 10/10/3/3, open ends, 1px hairline.
class PoolKitMemberRow extends StatelessWidget {
  const PoolKitMemberRow({
    super.key,
    required this.member,
    required this.k,
    this.trailingGap = 0,
    this.height,
  });

  final PoolClubMember member;
  final double k;
  final double trailingGap;

  /// Muse's cap (10504): her six-row comp draws the row plate 40 design px
  /// tall; at our row width that is 23.4 logical, so the panel passes the
  /// height in instead of letting the kit's 44 stretch the row.
  final double? height;

  static const double _w = 874;
  static const double _h = 44;

  @override
  Widget build(BuildContext context) {
    final badge = switch (member.rank) {
      PoolClubRank.leader => (
        'قائد',
        const Color(0xFFD9B44A),
        const Color(0xFF241B0C),
        false,
      ),
      PoolClubRank.vice => (
        'نائب القائد',
        const Color(0xFF1F7A3D),
        kKitInk,
        false,
      ),
      PoolClubRank.member => (
        'عضو',
        const Color(0x00000000),
        kKitMuted,
        true,
      ),
    };
    final level = member.level;
    final trophies = member.trophies;

    return SizedBox(
      height: height ?? _h * k,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: PoolNineSlice(
              name: 'member_row_plate',
              native: Size(_w, _h),
              insets: EdgeInsets.fromLTRB(10, 3, 10, 3),
            ),
          ),
          // Muse's member row (design 10456): six columns spread across the
          // full panel width. Reading right to left - avatar, name, level,
          // trophies, role badge, online status - with a divider between the
          // two number columns. The flex values come from her column edges.
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(12 * k, 0, (12 + trailingGap) * k, 0),
              child: Row(
                children: <Widget>[
                  // avatar, then the name: avatar hugs the trailing edge.
                  Expanded(
                    flex: 20,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        Container(
                          width: 32 * k,
                          height: 32 * k,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _avatarTone(member.name),
                          ),
                          child: Text(
                            member.initial,
                            style: TextStyle(
                              color: kKitInk,
                              fontSize: math.max(15 * k, 9),
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          ),
                        ),
                        SizedBox(width: 6 * k),
                        Flexible(
                          child: Text(
                            member.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.right,
                            style: TextStyle(
                              color: kKitInk,
                              fontSize: math.max(20 * k, 9),
                              fontWeight: FontWeight.w700,
                              height: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    flex: 19,
                    child: Padding(
                      padding: EdgeInsets.only(right: 8 * k),
                      child: _MemberStat(
                        value: level == null ? '' : '$level',
                        label: 'المستوى',
                        k: k,
                      ),
                    ),
                  ),
                  _MemberDivider(k: k),
                  Expanded(
                    flex: 20,
                    child: Padding(
                      padding: EdgeInsets.only(right: 8 * k),
                      child: _MemberStat(
                        value: trophies == null ? '' : _thousands(trophies),
                        label: 'الكؤوس',
                        k: k,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 19,
                    child: Center(
                      child: Container(
                        width: 74 * k,
                        height: 22 * k,
                        padding: EdgeInsets.symmetric(horizontal: 6 * k),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: badge.$2,
                          borderRadius: BorderRadius.circular(11 * k),
                          border: badge.$4
                              ? Border.all(
                                  color: kKitMuted.withValues(alpha: 0.6),
                                )
                              : null,
                        ),
                        child: Text(
                          badge.$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: badge.$3,
                            fontSize: math.max(11 * k, 8),
                            fontWeight: FontWeight.w700,
                            height: 1.0,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 22,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: <Widget>[
                        Container(
                          width: 8 * k,
                          height: 8 * k,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: member.online
                                ? const Color(0xFF49C46A)
                                : const Color(0xFF6B6153),
                          ),
                        ),
                        SizedBox(width: 4 * k),
                        Flexible(
                          child: Text(
                            member.online ? 'متصل' : 'غير متصل',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: member.online ? kKitInk : kKitMuted,
                              fontSize: math.max(11 * k, 8),
                              height: 1.0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One number column of the member row: the value in white serif with the
/// label small and faint underneath it, both right-aligned in RTL.
class _MemberStat extends StatelessWidget {
  const _MemberStat({
    required this.value,
    required this.label,
    required this.k,
  });

  final String value;
  final String label;
  final double k;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      // In RTL, start is the right edge: the number and its label both sit
      // against the column's right edge, the way her design draws them.
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: TextDirection.ltr,
          style: TextStyle(
            color: kKitInk,
            fontFamily: 'ClubhouseSerif',
            // Her capped row cannot hold 26k plus the label: at 21k the label
            // sits on the plate edge. 19k puts the numeral ink at ~8.8, inside
            // her comp's own 8.0-9.7, and leaves the pair air above and below.
            fontSize: math.max(19 * k, 9),
            height: 0.95,
          ),
        ),
        SizedBox(height: 0.5 * k),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: kKitMuted,
            fontSize: math.max(11 * k, 8),
            height: 1.0,
          ),
        ),
      ],
    );
  }
}

/// The hairline between the level and trophies columns.
class _MemberDivider extends StatelessWidget {
  const _MemberDivider({required this.k});

  final double k;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: math.max(0.8 * k, 0.6),
      height: 20 * k,
      color: kKitMuted.withValues(alpha: 0.35),
    );
  }
}

/// `btn_gold` 222x46, insets 14/14/14/14, with the kit's derived pressed cut.
class PoolKitGoldButton extends StatefulWidget {
  const PoolKitGoldButton({
    super.key,
    required this.label,
    required this.k,
    this.onTap,
    this.expand = false,
  });

  final String label;
  final double k;
  final VoidCallback? onTap;
  final bool expand;

  @override
  State<PoolKitGoldButton> createState() => _PoolKitGoldButtonState();
}

class _PoolKitGoldButtonState extends State<PoolKitGoldButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = widget.k;
    final face = SizedBox(
      height: 46 * k,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PoolNineSlice(
            name: _down ? 'btn_gold_pressed' : 'btn_gold',
            native: const Size(222, 46),
            insets: const EdgeInsets.all(14),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 16 * k),
            child: Center(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: const Color(0xFF2B1E08),
                  fontSize: math.max(16 * k, 10),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ],
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _down = true),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _down = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _down = false);
              widget.onTap!();
            },
      onTap: widget.onTap,
      child: widget.expand ? face : IntrinsicWidth(child: face),
    );
  }
}

/// The design's dark rimmed plate that sits beside the gold button. The kit
/// has no cut for it at this height, so it is a flat plate with the
/// design's own hairline rim.
class PoolKitDarkPlate extends StatefulWidget {
  const PoolKitDarkPlate({
    super.key,
    required this.label,
    required this.k,
    this.onTap,
  });

  final String label;
  final double k;
  final VoidCallback? onTap;

  @override
  State<PoolKitDarkPlate> createState() => _PoolKitDarkPlateState();
}

class _PoolKitDarkPlateState extends State<PoolKitDarkPlate> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final k = widget.k;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: widget.onTap == null
          ? null
          : (_) => setState(() => _down = true),
      onTapCancel: widget.onTap == null
          ? null
          : () => setState(() => _down = false),
      onTapUp: widget.onTap == null
          ? null
          : (_) {
              setState(() => _down = false);
              widget.onTap!();
            },
      onTap: widget.onTap,
      child: Container(
        height: 46 * k,
        alignment: Alignment.center,
        padding: EdgeInsets.symmetric(horizontal: 10 * k),
        decoration: BoxDecoration(
          color: _down ? const Color(0xFF120D08) : const Color(0xFF1E1710),
          borderRadius: BorderRadius.circular(6 * k),
          border: Border.all(
            color: const Color(0xFF8A6D2B),
            width: math.max(1, 1.2 * k),
          ),
        ),
        child: Text(
          widget.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: kKitInk,
            fontSize: math.max(14 * k, 9),
            fontWeight: FontWeight.w700,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

/// `count_pill` 181x34, insets 20/20/3/3.
class PoolKitCountPill extends StatelessWidget {
  const PoolKitCountPill({super.key, required this.text, required this.k});

  final String text;
  final double k;

  @override
  Widget build(BuildContext context) {
    return IntrinsicWidth(
      child: SizedBox(
        height: 34 * k,
        child: Stack(
          children: <Widget>[
            const Positioned.fill(
              child: PoolNineSlice(
                name: 'count_pill',
                native: Size(181, 34),
                insets: EdgeInsets.fromLTRB(20, 3, 20, 3),
              ),
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 16 * k),
              child: Center(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: kKitInk,
                    fontSize: math.max(14 * k, 9),
                    fontWeight: FontWeight.w700,
                    height: 1.0,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `announce_plate` 456x53, insets 14/14/14/14, two text lines.
class PoolKitAnnouncePlate extends StatelessWidget {
  const PoolKitAnnouncePlate({
    super.key,
    required this.title,
    required this.body,
    required this.k,
  });

  final String title;
  final String body;
  final double k;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 53 * k,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const PoolNineSlice(
            name: 'announce_plate',
            native: Size(456, 53),
            insets: EdgeInsets.all(14),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(14 * k, 6 * k, 14 * k, 8 * k),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: const Color(0xFFF3D98A),
                    fontSize: math.max(15 * k, 8),
                    fontWeight: FontWeight.w800,
                    height: 1.05,
                  ),
                ),
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: kKitInk,
                    fontSize: math.max(13.5 * k, 8),
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// The two panels
// ---------------------------------------------------------------------------

/// The club tab: the card on the right, the members panel on the left, the
/// way the design lays them out.
class PoolClubBody extends StatelessWidget {
  const PoolClubBody({
    super.key,
    required this.club,
    required this.rows,
    required this.k,
    this.onInvite,
    this.onSettings,
    this.onViewAll,
  });

  final PoolClubSummary club;
  final List<PoolClubMember> rows;
  final double k;
  final VoidCallback? onInvite;
  final VoidCallback? onSettings;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: 2 * k),
      // The design fixes the card on the right and the members on the left,
      // so the pair is pinned rather than following the app's language.
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              flex: 475,
              child: PoolClubCard(
                club: club,
                k: k,
                onInvite: onInvite,
                onSettings: onSettings,
              ),
            ),
            SizedBox(width: 10 * k),
            Expanded(
              flex: 873,
              child: PoolClubMembersPanel(
                members: club.members,
                maxMembers: club.maxMembers,
                onlineCount: rows.where((PoolClubMember m) => m.online).length,
                rows: rows,
                k: k,
                onViewAll: onViewAll,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The club card: badge disc, name, league line, three stats, the club quest
/// progress, the two buttons and the announcement plate.
class PoolClubCard extends StatelessWidget {
  const PoolClubCard({
    super.key,
    required this.club,
    required this.k,
    this.onInvite,
    this.onSettings,
  });

  final PoolClubSummary club;
  final double k;
  final VoidCallback? onInvite;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        Positioned.fill(
          child: PoolKitPanel(
            panel: PoolPanel.wide,
            k: k,
            padding: EdgeInsets.fromLTRB(26 * k, 16 * k, 26 * k, 20 * k),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.only(right: 74 * k),
                  child: Text(
                    club.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: kKitGold,
                      fontFamily: kitFace(club.name),
                      fontSize: math.max(26 * k, 14),
                      fontWeight: FontWeight.w700,
                      height: 1.0,
                    ),
                  ),
                ),
                SizedBox(height: 18 * k),
                // Her stat row is a ruled band: a hairline above and below it,
                // and a gold rule between the columns with a lozenge node at
                // each end of the rule.
                _hairline(k),
                SizedBox(height: 12 * k),
                IntrinsicHeight(
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: _stat(
                          '${club.members} / ${club.maxMembers}',
                          'الأعضاء',
                          ltr: true,
                        ),
                      ),
                      _statRule(k),
                      Expanded(
                        child: _stat('${club.questProgress}', 'مهمة النادي'),
                      ),
                      _statRule(k),
                      Expanded(
                        child: _stat('${club.questTarget}', 'هدف المهمة'),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 12 * k),
                _hairline(k),
                SizedBox(height: 15 * k),
                Row(
                  children: <Widget>[
                    Text(
                      'التقدم في مهمة النادي',
                      style: TextStyle(
                        color: kKitMuted,
                        fontSize: math.max(14 * k, 9),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${(club.questRatio * 100).round()}%',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: kKitInk,
                        fontFamily: 'ClubhouseSerif',
                        fontSize: math.max(16 * k, 8),
                        height: 1.0,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 8 * k),
                _QuestBar(ratio: club.questRatio, k: k),
                SizedBox(height: 15 * k),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: PoolKitGoldButton(
                        label: 'دعوة أعضاء',
                        k: k,
                        onTap: onInvite,
                        expand: true,
                      ),
                    ),
                    SizedBox(width: 8 * k),
                    Expanded(
                      child: PoolKitDarkPlate(
                        label: 'إعدادات النادي',
                        k: k,
                        onTap: onSettings,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: 15 * k),
                PoolKitAnnouncePlate(
                  title: 'إعلان النادي:',
                  body: club.announcement ?? 'مفيش إعلان من القائد دلوقتي.',
                  k: k,
                ),
              ],
            ),
          ),
        ),
        // The badge disc sits on the card's leading corner.
        Positioned(
          right: 6 * k,
          top: 6 * k,
          width: 56 * k,
          height: 56 * k,
          child: _ClubBadge(k: k),
        ),
      ],
    );
  }

  /// The thin gold rule that bounds the stat band.
  Widget _hairline(double k) => Container(
    height: math.max(1.2 * k, 0.6),
    color: const Color(0x8C8A6B3A),
  );

  /// A column rule: the gold line between two stat columns, with a lozenge
  /// node at each end, as in the design.
  Widget _statRule(double k) => SizedBox(
    width: 16 * k,
    child: Column(
      children: <Widget>[
        _lozenge(k),
        Expanded(
          child: Center(
            child: Container(
              width: math.max(1.2 * k, 0.6),
              color: const Color(0x8C8A6B3A),
            ),
          ),
        ),
        _lozenge(k),
      ],
    ),
  );

  Widget _lozenge(double k) => Transform.rotate(
    angle: math.pi / 4,
    child: Container(
      width: 7 * k,
      height: 7 * k,
      decoration: BoxDecoration(
        color: const Color(0xFF2A1F14),
        border: Border.all(
          color: const Color(0xFF9A7B45),
          width: math.max(1 * k, 0.7),
        ),
        borderRadius: BorderRadius.circular(1.5 * k),
      ),
    ),
  );

  Widget _stat(String value, String label, {bool ltr = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Text(
          value,
          textDirection: ltr ? TextDirection.ltr : null,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontFamily: 'ClubhouseSerif',
            fontSize: math.max(20 * k, 12),
            height: 1.0,
          ),
        ),
        SizedBox(height: 6 * k),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: kKitMuted, fontSize: math.max(10 * k, 7)),
        ),
      ],
    );
  }
}

/// The gold disc with the 8 ball on the club card's corner.
class _ClubBadge extends StatelessWidget {
  const _ClubBadge({required this.k});

  final double k;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFFC9A227),
        border: Border.all(
          color: const Color(0xFFF0D488),
          width: math.max(1.5 * k, 1),
        ),
      ),
      child: Center(
        child: Container(
          width: 34 * k,
          height: 34 * k,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: Color(0xFF161210),
          ),
          child: Center(
            child: Container(
              width: 20 * k,
              height: 20 * k,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFF3EEE4),
              ),
              child: Text(
                '8',
                style: TextStyle(
                  color: const Color(0xFF161210),
                  fontSize: math.max(12 * k, 8),
                  fontWeight: FontWeight.w900,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The segmented gold bar under the quest line.
class _QuestBar extends StatelessWidget {
  const _QuestBar({required this.ratio, required this.k});

  final double ratio;
  final double k;

  static const int _segments = 20;

  @override
  Widget build(BuildContext context) {
    final filled = (ratio * _segments).round();
    return SizedBox(
      height: 12 * k,
      child: Row(
        children: <Widget>[
          for (int i = 0; i < _segments; i++) ...<Widget>[
            Expanded(
              child: Container(
                height: 12 * k,
                decoration: BoxDecoration(
                  // The empty segments sit darker than the card's plate with a
                  // thin rim, so the unfilled part of the bar still reads as a
                  // groove instead of vanishing into the plate.
                  color: i < filled
                      ? const Color(0xFFD9B44A)
                      : const Color(0xFF2F2419),
                  border: i < filled
                      ? null
                      : Border.all(
                          color: const Color(0xFF5A4630),
                          width: 0.6 * k,
                        ),
                  borderRadius: BorderRadius.circular(1.5 * k),
                ),
              ),
            ),
            if (i != _segments - 1) SizedBox(width: 2 * k),
          ],
        ],
      ),
    );
  }
}

/// The members panel: the count pill, the rows and the "view all" link.
///
/// Muse is redrawing this panel, so the list already spans the whole panel
/// rather than the design's right half, and nothing here is final.
class PoolClubMembersPanel extends StatelessWidget {
  const PoolClubMembersPanel({
    super.key,
    required this.members,
    required this.maxMembers,
    required this.onlineCount,
    required this.rows,
    required this.k,
    this.onViewAll,
  });

  final int members;
  final int maxMembers;
  final int onlineCount;
  final List<PoolClubMember> rows;
  final double k;
  final VoidCallback? onViewAll;

  /// Her member row is 40 design px on the 800-wide comp; our row is 531.8
  /// logical wide against her 520, so 40 x (531.8/520) x 0.5715 = 23.4
  /// logical, i.e. 36k. That is the ceiling for a row.
  static const double _rowCap = 36;

  @override
  Widget build(BuildContext context) {
    return PoolKitPanel(
      panel: PoolPanel.list,
      k: k,
      padding: EdgeInsets.fromLTRB(42 * k, 46 * k, 14 * k, 8 * k),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // Her panel header: الأعضاء in gold serif at the top right, the
          // count chip at the top left, both inside the frame.
          Row(
            children: <Widget>[
              Text(
                'الأعضاء',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kKitGold,
                  // The project has no Arabic serif: ClubhouseSerif is Noto
                  // Serif Display Bold, Latin only, and renders Arabic as
                  // empty boxes. Gold Cairo bold until a face is added.
                  fontSize: math.max(24 * k, 9),
                  fontWeight: FontWeight.w800,
                  height: 1.0,
                ),
              ),
              const Spacer(),
              PoolKitCountPill(
                text: '$members / $maxMembers • متصل الآن: $onlineCount',
                k: k,
              ),
            ],
          ),
          SizedBox(height: 6 * k),
          // Muse's call (10504): the block is centred in the panel instead of
          // pinned to the top, and no row can grow past the height her six-row
          // comp gives it, so a short list cannot stretch and a one-member
          // club still reads as a list. The link travels with the block, the
          // way her comp sets it directly under the last row.
          Expanded(
            child: Center(
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const ClampingScrollPhysics(),
                children: <Widget>[
                  for (final PoolClubMember m in rows)
                    PoolKitMemberRow(member: m, k: k, height: _rowCap * k),
                  if (onViewAll != null)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: onViewAll,
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          vertical: 2 * k,
                          horizontal: 8 * k,
                        ),
                        child: Text(
                          'عرض كل الأعضاء ‹',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: kKitGold,
                            fontSize: math.max(12 * k, 8),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// No club: one carved frame, the line, and the two ways out.
class PoolClubEmptyView extends StatelessWidget {
  const PoolClubEmptyView({
    super.key,
    required this.k,
    this.onCreate,
    this.onSearch,
  });

  final double k;
  final VoidCallback? onCreate;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 620 * k),
        child: PoolKitPanel(
          panel: PoolPanel.wide,
          k: k,
          padding: EdgeInsets.symmetric(horizontal: 22 * k, vertical: 14 * k),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // Muse's empty state: her club crest above the line, dimmed
              // rather than redrawn. The kit has no separate empty-state
              // mark, and this is the crest the card already wears.
              Center(
                child: Opacity(
                  // Faint enough to read as an empty state rather than a club
                  // you already own, strong enough to read as a mark at 1x:
                  // below about 0.55 the kit's shield was a smudge.
                  opacity: 0.55,
                  child: SizedBox(
                    width: 64 * k,
                    height: 64 * k,
                    child: Image.asset(
                      'assets/hub/kivoo_mark.png',
                      fit: BoxFit.contain,
                      filterQuality: FilterQuality.high,
                    ),
                  ),
                ),
              ),
              SizedBox(height: 8 * k),
              Text(
                'لسه معندكش نادي',
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kKitGold,
                  fontFamily: kitFace('ليس لديك نادٍ بعد'),
                  fontSize: math.max(26 * k, 14),
                  fontWeight: FontWeight.w700,
                  height: 1.0,
                ),
              ),
              SizedBox(height: 8 * k),
              Text(
                'انضم لنادي، أو اعمل ناديك الخاص، وابدأ مهمة النادي الأسبوعية.',
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: kKitMuted,
                  // 12k sat under the 8px floor at k = 0.6496 and landed at 8,
                  // which is a smudge on a phone in landscape. 15.5k clears the
                  // floor on its own (10.07) and puts the line's ink at about
                  // 11.5 logical px, level with Muse's body copy.
                  fontSize: math.max(15.5 * k, 8),
                  height: 1.2,
                ),
              ),
              SizedBox(height: 14 * k),
              Row(
                children: <Widget>[
                  Expanded(
                    child: PoolKitGoldButton(
                      label: 'إنشاء نادٍ',
                      k: k,
                      onTap: onCreate,
                      expand: true,
                    ),
                  ),
                  SizedBox(width: 10 * k),
                  Expanded(
                    child: PoolKitDarkPlate(
                      label: 'بحث عن نادٍ',
                      k: k,
                      onTap: onSearch,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Data on its way in: the two plates, empty, with skeleton lines.
class PoolClubSkeleton extends StatefulWidget {
  const PoolClubSkeleton({super.key, required this.k});

  final double k;

  @override
  State<PoolClubSkeleton> createState() => _PoolClubSkeletonState();
}

class _PoolClubSkeletonState extends State<PoolClubSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.k;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(flex: 475, child: _plate(<double>[0.7, 0.45, 0.85], k)),
        SizedBox(width: 10 * k),
        Expanded(flex: 873, child: _plate(<double>[0.9, 0.6, 0.75], k)),
      ],
    );
  }

  Widget _plate(List<double> widths, double k) {
    return PoolKitPanel(
      panel: PoolPanel.wide,
      k: k,
      // The card's own insets, so the bars sit where the real content sits and
      // never land on the rim.
      padding: EdgeInsets.fromLTRB(26 * k, 16 * k, 26 * k, 20 * k),
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (BuildContext context, Widget? child) {
          final t = 0.34 + 0.30 * _pulse.value;
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final double w in widths) ...<Widget>[
                FractionallySizedBox(
                  alignment: Alignment.centerRight,
                  widthFactor: w,
                  child: Container(
                    height: 12 * k,
                    decoration: BoxDecoration(
                      color: const Color(0xFF9A9186).withValues(alpha: t),
                      borderRadius: BorderRadius.circular(4 * k),
                    ),
                  ),
                ),
                SizedBox(height: 12 * k),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// helpers
// ---------------------------------------------------------------------------

String _thousands(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (int i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const List<Color> _avatarTones = <Color>[
  Color(0xFF8E5A2B),
  Color(0xFF2F6B4F),
  Color(0xFF3F5C8A),
  Color(0xFF7A3F6B),
  Color(0xFF6B5A2B),
  Color(0xFF4A4A6B),
];

Color _avatarTone(String name) {
  var sum = 0;
  for (final int unit in name.codeUnits) {
    sum += unit;
  }
  return _avatarTones[sum % _avatarTones.length];
}
