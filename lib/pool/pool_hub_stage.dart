import 'dart:async';
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

import 'pool_clubs_screen.dart';
import 'pool_cues_screen.dart';
import 'pool_events_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_minigames_screen.dart';
import 'pool_profile_screen.dart';
import 'pool_rewards_screen.dart';
import 'pool_sheets.dart';
import 'pool_settings_screen.dart';
import 'pool_shop_screen.dart';

/// The hub built as real widgets. Static words are the reference's own art,
/// kept whole; the values that change are live text in Cinzel Bold sitting
/// in the gap the reference's own digits left.
class PoolHubStage extends StatefulWidget {
  const PoolHubStage({
    super.key,
    this.stage = 2,
    this.myUid = 'local',
    this.myName = 'Player',
    this.currentLanguage = 'en',
    this.isDarkMode = true,
    this.coins,
    this.eventRemaining,
    this.bonusRemaining,
    this.missionsDone,
    this.missionsTotal,
    this.practicePct,
    this.onChanged,
  });

  final int stage;
  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// Live values handed in by the hub screen. Left null they fall back to the
  /// design's own sample values, which is what the stills and the wiring
  /// tests render, so nothing about those changes.
  final int? coins;
  final Duration? eventRemaining;
  final Duration? bonusRemaining;
  final int? missionsDone;
  final int? missionsTotal;
  final double? practicePct;

  /// Called after something on the hub changed the player's state, so the
  /// screen that owns the wallet can reload it.
  final Future<void> Function()? onChanged;

  @override
  State<PoolHubStage> createState() => _PoolHubStageState();
}

class _PoolHubStageState extends State<PoolHubStage> {
  static const double _refW = 1600;
  static const double _refH = 695;

  Duration _event = const Duration(hours: 3, minutes: 12, seconds: 44);
  Duration _bonus = const Duration(hours: 1, minutes: 22);
  late final Timer _tick;
  /// The hub screen hands in the wallet's real balance. Left null there is
  /// nothing to show, and nothing is what it shows: the design's 12,450 was
  /// a number in a picture, and a player reading it would think it was theirs.
  int get _coins => widget.coins ?? 0;

  @override
  void initState() {
    super.initState();
    _event = widget.eventRemaining ?? _event;
    _bonus = widget.bonusRemaining ?? _bonus;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_event.inSeconds > 0) _event -= const Duration(seconds: 1);
        if (_bonus.inSeconds > 0) _bonus -= const Duration(seconds: 1);
      });
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  /// Every control on the hub goes somewhere real. Anything without a
  /// destination yet says so out loud instead of pretending to work.
  void _go(BuildContext context, String dest) {
    Widget? screen;
    switch (dest) {
      case 'cues':
        screen = PoolCuesScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'ranks':
        screen = PoolLeaderboardScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'stats':
        screen = PoolProfileScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'settings':
        screen = PoolSettingsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
          onLogout: () => Navigator.of(context).maybePop(),
        );
      case 'tournament':
        screen = PoolEventsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'practice':
        screen = PoolMinigamesScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'challenge':
        screen = PoolClubsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'shop':
        screen = PoolShopScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'club':
        screen = PoolClubsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      case 'home':
        // Home leaves the pool hub for whatever opened it, which is the app's
        // games list. Nothing new is invented here.
        Navigator.of(context).maybePop();
        return;
      case 'rewards':
        // Muse's Rewards screen: the week's gifts, and the claim pays the real
        // wallet. The old free-rewards sheet is untouched in the codebase;
        // this case is the only line that has to change to go back to it.
        screen = PoolRewardsScreen(
          myUid: widget.myUid,
          myName: widget.myName,
          currentLanguage: widget.currentLanguage,
          isDarkMode: widget.isDarkMode,
        );
      default:
        screen = null;
    }
    if (screen == null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 2),
          content: Text('$dest is not built yet'),
        ),
      );
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen!));
  }

  String _comma(int v) {
    final String d = v.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < d.length; i++) {
      if (i > 0 && (d.length - i) % 3 == 0) b.write(',');
      b.write(d[i]);
    }
    return b.toString();
  }

  String _clock(Duration d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    // One fixed 1600x695 box holds the whole hub, every child positioned in
    // the reference's own coordinates, and a single FittedBox scales that box
    // to the screen. Two canvases can no longer disagree about the scale.
    const double s = 1;
    return ColoredBox(
      // Anything the cover scale leaves outside the box is dark, never white.
      color: const Color(0xFF0B0805),
      child: FittedBox(
        fit: BoxFit.cover,
      child: SizedBox(
        width: _refW,
        height: _refH,
        child: Builder(
          builder: (BuildContext context) {
        Widget art(String name, double x, double y, double w, double h) =>
            Positioned(
              left: x * s,
              top: y * s,
              width: w * s,
              height: h * s,
              child: Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
            );
        Widget live(
          String name,
          double x,
          double y,
          double w,
          double h,
          String text,
          double size, {
          double rightInset = 12,
          bool underLabel = false,
          Color color = const Color(0xFFE9D3A2),
        }) {
          return Positioned(
            left: x * s,
            top: y * s,
            width: w * s,
            height: h * s,
            child: Stack(
              children: <Widget>[
                // The cleaned plate already carries the icon, the ring and
                // the engraved label, with the digits removed and the gap
                // filled. Nothing is drawn over it but the value.
                Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
                if (underLabel)
                  Positioned(
                    left: w * 0.315 * s,
                    right: w * 0.05 * s,
                    bottom: h * 0.085 * s,
                    child: Text(
                      text,
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontFamily: 'Cinzel',
                        fontSize: size * s,
                        height: 1.0,
                        color: color,
                        fontVariations: const <FontVariation>[
                          FontVariation('wght', 700),
                        ],
                      ),
                    ),
                  )
                else
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.only(right: rightInset * s),
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        text,
                        style: TextStyle(
                          fontFamily: 'Cinzel',
                          fontSize: size * s,
                          height: 1.0,
                          color: color,
                          fontVariations: const <FontVariation>[
                            FontVariation('wght', 700),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Material(
          color: Colors.transparent,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // The room. Everything else sits on it; nothing paints its own
              // black ground any more.
              art('bg_plate', 0, 0, 1600, 695),
              art('hdr_plate', 193, 57, 1325, 94),
              art('hdr_crest', 228, 45, 124, 127),
              live('live_coin', 772, 84, 154, 54, _comma(_coins), 19, rightInset: 24),
              // A zeroed countdown reads as a broken screen rather than as
              // missing data. When the season end is genuinely unknown the hub
              // screen hands in zero, and the pill is not drawn at all.
              if (_event.inSeconds > 0)
                live('live_event', 1180, 76, 115, 51, _clock(_event), 12.5,
                    underLabel: true, color: const Color(0xFFF0DCB4)),
              live('live_bonus', 1305, 76, 115, 51, _clock(_bonus), 12.5,
                  underLabel: true, color: const Color(0xFFF0DCB4)),
              if (widget.stage >= 2)
                _Rail(s: s, art: art, go: (String d) => _go(context, d)),
              if (widget.stage >= 3)
                _Carousel(s: s, go: (String d) => _go(context, d)),
              if (widget.stage >= 4)
                _BottomBar(
                  s: s,
                  art: art,
                  go: (String d) => _go(context, d),
                  dark: widget.isDarkMode,
                  language: widget.currentLanguage,
                  onChanged: widget.onChanged,
                  pct: widget.practicePct ?? _practicePct,
                  missionsDone: widget.missionsDone ?? _missionsDone,
                  missionsTotal: widget.missionsTotal ?? _missionsTotal,
                ),
            ],
          ),
        );
            },
          ),
        ),
      ),
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({required this.s, required this.art, required this.go});

  final double s;
  final Widget Function(String, double, double, double, double) art;
  final void Function(String) go;

  static const List<String> _names = <String>[
    'Home',
    'Cues',
    'Ranks',
    'Stats',
    'Settings',
  ];
  static const List<String> _dests = <String>[
    'home',
    'cues',
    'ranks',
    'stats',
    'settings',
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        art('rail_bg', 128, 60, 62, 540),
        for (int i = 0; i < 5; i++)
          Positioned(
            left: 136 * s,
            top: (183 + 70 * i - 27) * s,
            width: 48 * s,
            height: 54 * s,
            child: Semantics(
              label: _names[i],
              button: true,
              child: InkWell(
                onTap: () => go(_dests[i]),
                child: Image.asset(
                  'assets/hub/rail_tile_${i + 1}.png',
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The card row. Four cards at the reference's native size and pitch, inside a
/// viewport clipped at the panel's inner border, so the fourth card runs off the
/// edge exactly as it does in the reference and the row scrolls under it.
class _Carousel extends StatefulWidget {
  const _Carousel({required this.s, required this.go});

  final double s;
  final void Function(String) go;

  @override
  State<_Carousel> createState() => _CarouselState();
}

class _CarouselState extends State<_Carousel> {
  static const List<String> _labels = <String>[
    '1v1',
    'Tournament',
    'Practice',
    'Challenge',
  ];
  static const List<String> _dests = <String>[
    'duel',
    'tournament',
    'practice',
    'challenge',
  ];

  static const double _cardW = 315;
  static const double _cardH = 221;
  static const double _pitch = 349;
  static const double _inset = 48;
  static const double _rowLeft = 197;
  static const double _clipRight = 1514;
  static const double _top = 240;

  final ScrollController _c = ScrollController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double s = widget.s;
    return Positioned(
      left: _rowLeft * s,
      top: _top * s,
      width: (_clipRight - _rowLeft) * s,
      height: _cardH * s,
      child: ClipRect(
        child: ListView.builder(
          controller: _c,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.only(left: _inset * s),
          itemCount: 4,
          itemBuilder: (BuildContext context, int i) {
            final bool last = i == 3;
            return Padding(
              // No gap after the last card: the row ends with that card at the
              // panel's inner edge instead of stopping short and leaving a
              // stretch of empty panel.
              padding: EdgeInsets.only(
                right: last ? 0 : (_pitch - _cardW) * s,
              ),
              child: SizedBox(
                width: _cardW * s,
                height: _cardH * s,
                child: Semantics(
                  button: true,
                  label: _CarouselState._labels[i],
                  child: GestureDetector(
                    onTap: () => widget.go(_CarouselState._dests[i]),
                    child: DecoratedBox(
                      // The plate has no cast shadow in the gaps between the
                      // cards, so each card carries its own.
                      decoration: BoxDecoration(
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0xAA000000),
                            blurRadius: 12 * s,
                            spreadRadius: 1 * s,
                            offset: Offset(0, 4 * s),
                          ),
                        ],
                      ),
                      child: Image.asset(
                        'assets/hub/mount_card_${i + 1}.png',
                        fit: BoxFit.fill,
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Practice progress, the one number on the bar that is live.
double _practicePct = 68;
int _missionsDone = 2;
const int _missionsTotal = 3;

/// The bottom bar: missions plate with its live count, the practice plate, a
/// real progress bar at the live percentage, and the three shop buttons.
class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.s,
    required this.art,
    required this.go,
    required this.dark,
    required this.language,
    required this.pct,
    required this.onChanged,
    required this.missionsDone,
    required this.missionsTotal,
  });

  final double s;
  final Widget Function(String, double, double, double, double) art;
  final void Function(String) go;
  final bool dark;
  final String language;
  final double pct;
  final Future<void> Function()? onChanged;
  final int missionsDone;
  final int missionsTotal;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          left: 250 * s,
          top: 565 * s,
          width: 255 * s,
          height: 72 * s,
          child: Semantics(
            button: true,
            label: 'Daily missions',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => showPoolMissionsSheet(
                context,
                dark: dark,
                language: language,
                onChanged: () => onChanged?.call(),
              ),
              child: Image.asset(
                'assets/hub/live_missions.png',
                fit: BoxFit.fill,
              ),
            ),
          ),
        ),
        // The cleaned plate still carries a faint ghost of its own count on the
        // second line, so that band is filled with the plate's own interior
        // green before the live count goes on it. The plate is the only base
        // and the live count is the only text.
        Positioned(
          left: (250 + 33) * s,
          top: (565 + 40) * s,
          width: 190 * s,
          height: 26 * s,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Color(0xFF161F13), Color(0xFF121A10)],
              ),
            ),
          ),
        ),
        Positioned(
          left: (250 + 47) * s,
          top: (565 + 42) * s,
          width: 170 * s,
          height: 24 * s,
          child: Text(
            '${missionsDone}/${missionsTotal} COMPLETE',
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'Cinzel',
              fontSize: 10 * s,
              height: 1.0,
              color: const Color(0xFFE9D3A2),
              fontVariations: const <FontVariation>[FontVariation('wght', 700)],
            ),
          ),
        ),
        art('bar_practice', 523, 566, 152, 70),
        Positioned(
          left: 676 * s,
          top: 584 * s,
          width: 464 * s,
          height: 32 * s,
          child: Stack(
            children: <Widget>[
              Image.asset('assets/hub/bar_track.png', fit: BoxFit.fill),
              Positioned(
                left: 9 * s,
                top: 10 * s,
                width: 446 * s,
                height: 13 * s,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8 * s),
                  child: CustomPaint(
                    painter: _SegFill(pct: pct / 100, s: s),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ],
          ),
        ),
        // The plate carries a printed 68% of its own at the right end of the
        // track, and that print is the faint number. Its band is filled with
        // the track's own interior and the live value goes on top at the
        // reference's own size, so the bar and the number are one fact.
        Positioned(
          left: 1020 * s,
          top: 584 * s,
          width: 103 * s,
          height: 32 * s,
          // The plate's own clean interior, a sliver of it stretched across the
          // band where its printed number sits, so the lips and the ground stay
          // the plate's and no rectangle edge shows.
          child: Image.asset('assets/hub/track_patch.png', fit: BoxFit.fill),
        ),
        Positioned(
          left: 1022 * s,
          top: 584 * s,
          width: 94 * s,
          height: 26 * s,
          child: Align(
            alignment: Alignment.centerRight,
            child: Text(
              '${pct.round()}%',
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontFamily: 'Cinzel',
                fontSize: 13.5 * s,
                height: 1.0,
                color: const Color(0xFFFFFFFF),
                fontVariations: const <FontVariation>[
                  FontVariation('wght', 700)
                ],
              ),
            ),
          ),
        ),
        for (final (String name, double x, double w, String label, String dest)
            in <(String, double, double, String, String)>[
          ('bar_shop', 1158, 79, 'Shop', 'shop'),
          ('bar_club', 1253, 79, 'Club', 'club'),
          ('bar_rewards', 1350, 90, 'Rewards', 'rewards'),
        ])
          Positioned(
            left: x * s,
            top: 570 * s,
            width: w * s,
            height: 60 * s,
            child: Semantics(
              button: true,
              label: label,
              child: InkWell(
                onTap: () => go(dest),
                child: Image.asset('assets/hub/$name.png', fit: BoxFit.fill),
              ),
            ),
          ),
      ],
    );
  }
}

/// The practice fill: one gold bar clipped to the live percentage, with the
/// reference's own segment separators cut into it, so the bar and the number
/// are the same fact rather than two copies of it.
class _SegFill extends CustomPainter {
  _SegFill({required this.pct, required this.s});

  final double pct;
  final double s;

  static const double _pitch = 19;
  static const double _sep = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final Paint base = Paint()..color = const Color(0xFF120A05);
    canvas.drawRect(Offset.zero & size, base);

    final double w = size.width * pct.clamp(0.0, 1.0);
    if (w <= 0.5) {
      return;
    }
    final RRect fill = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, w, size.height),
      Radius.circular(size.height / 2),
    );
    canvas.save();
    canvas.clipRRect(fill);
    final Rect fillRect = Rect.fromLTWH(0, 0, w, size.height);
    canvas.drawRect(
      fillRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: <Color>[
            Color(0xFF7C4F1B),
            Color(0xFFC8913D),
            Color(0xFFF7E1AE),
          ],
          stops: <double>[0.0, 0.55, 1.0],
        ).createShader(fillRect),
    );
    // The metal: a bright lip along the top and a shadow along the bottom.
    canvas.drawRect(
      fillRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0x4DFFFFFF),
            Color(0x00FFFFFF),
            Color(0x73000000),
          ],
          stops: <double>[0.0, 0.42, 1.0],
        ).createShader(fillRect),
    );
    final Paint sep = Paint()..color = const Color(0xFF2B1A06);
    for (double x = _pitch - _sep; x < w; x += _pitch) {
      canvas.drawRect(Rect.fromLTWH(x * s, 0, _sep * s, size.height), sep);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SegFill old) => old.pct != pct || old.s != s;
}
