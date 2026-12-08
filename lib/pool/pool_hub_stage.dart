import 'dart:async';
import 'dart:ui' show FontVariation;

import 'package:flutter/material.dart';

import 'pool_clubs_screen.dart';
import 'pool_cues_screen.dart';
import 'pool_events_screen.dart';
import 'pool_leaderboard_screen.dart';
import 'pool_minigames_screen.dart';
import 'pool_mode_card.dart';
import 'pool_profile_screen.dart';
import 'pool_rewards_screen.dart';
import 'pool_shell.dart';
import 'pool_sheets.dart';
import 'pool_settings_screen.dart';
import 'pool_shop_screen.dart';

/// A chrome plate in the hub's own reference coordinates. The hub composes on
/// a 1600x695 box that a FittedBox scales down, so the rim is asked for in
/// reference pixels (2 of them, about 1.2 logical at 914 wide) rather than in
/// the kit's scale.
Widget _hubPlate(
  double s,
  double x,
  double y,
  double w,
  double h, {
  double radius = 14,
  bool lift = false,
  bool rim = true,
  bool glow = true,
  String? asset,
  Rect? slice,
}) => Positioned(
  left: x * s,
  top: y * s,
  width: w * s,
  height: h * s,
  child: Stack(
    children: <Widget>[
      Positioned.fill(
        child: PoolNeonPlate(
          k: 1.25,
          radius: radius,
          showRim: rim,
          lift: lift,
          glow: glow,
        ),
      ),
      // Muse's authored art sits over the drawn plate, behind the content.
      if (asset != null)
        Positioned.fill(
          child: Image.asset(asset, fit: BoxFit.fill, centerSlice: slice),
        ),
    ],
  ),
);

/// A live pill on a drawn plate: the coin count, and the two countdowns.
Widget _hubPill(
  double s,
  double x,
  double y,
  double w,
  double h,
  Widget child,
) => Positioned(
  left: x * s,
  top: y * s,
  width: w * s,
  height: h * s,
  child: Stack(
    children: <Widget>[
      const Positioned.fill(
        child: PoolNeonPlate(k: 1.25, radius: 13, lift: true),
      ),
      Center(child: child),
    ],
  ),
);

Widget _hubPillLabel(String text) => Text(
  text,
  maxLines: 1,
  softWrap: false,
  style: const TextStyle(
    fontFamily: 'Cinzel',
    fontSize: 10.5,
    height: 1.0,
    letterSpacing: 0.4,
    color: kChromeInk,
    fontVariations: <FontVariation>[FontVariation('wght', 700)],
  ),
);

Widget _hubPillValue(String text, double size) => Text(
  text,
  maxLines: 1,
  softWrap: false,
  style: TextStyle(
    fontFamily: 'Cinzel',
    fontSize: size,
    height: 1.0,
    color: const Color(0xFFFFFFFF),
    fontVariations: const <FontVariation>[FontVariation('wght', 700)],
  ),
);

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
              _hubPlate(
                s,
                193,
                50,
                1325,
                107,
                radius: 18,
                asset: 'assets/muse/header_bar_bg.png',
                // 1364x110 authored, drawn at its own aspect (1325 wide ->
                // 107 tall) so the wood is not squashed short; 56 px corners
                // and 33 px of rim held on the slice.
                slice: const Rect.fromLTRB(56, 33, 1308, 77),
              ),
              art('hdr_crest', 228, 45, 124, 127),
              // The plate carried the brand's lettering in its own art, so now
              // that the plate is drawn the lettering is drawn with it.
              Positioned(
                left: 412 * s,
                top: 50 * s,
                width: 430 * s,
                height: 107 * s,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Kivoo Pool',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontFamily: 'Cinzel',
                      fontSize: 44 * s,
                      height: 1.0,
                      letterSpacing: 0.5,
                      color: kChromeInk,
                      fontVariations: const <FontVariation>[
                        FontVariation('wght', 700),
                      ],
                    ),
                  ),
                ),
              ),
              _hubPill(
                s,
                772,
                84,
                154,
                54,
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Image.asset(
                      'assets/hub/pill_coins.png',
                      width: 26 * s,
                      height: 26 * s,
                      filterQuality: FilterQuality.high,
                    ),
                    SizedBox(width: 6 * s),
                    _hubPillValue(_comma(_coins), 19),
                  ],
                ),
              ),
              // A zeroed countdown reads as a broken screen rather than as
              // missing data. When the season end is genuinely unknown the hub
              // screen hands in zero, and the pill is not drawn at all.
              if (_event.inSeconds > 0)
                _hubPill(
                  s,
                  1180,
                  76,
                  115,
                  51,
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _hubPillLabel('EVENT ENDS'),
                      SizedBox(height: 3 * s),
                      _hubPillValue(_clock(_event), 12.5),
                    ],
                  ),
                ),
              _hubPill(
                s,
                1305,
                76,
                115,
                51,
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _hubPillLabel('CLAIM BONUS'),
                    SizedBox(height: 3 * s),
                    _hubPillValue(_clock(_bonus), 12.5),
                  ],
                ),
              ),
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
  static const List<IconData> _icons = <IconData>[
    Icons.home_rounded,
    Icons.sports_bar_rounded,
    Icons.emoji_events_rounded,
    Icons.insights_rounded,
    Icons.settings_rounded,
  ];

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        _hubPlate(s, 128, 60, 62, 540, radius: 17),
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
                child: Stack(
                  children: <Widget>[
                    const Positioned.fill(
                      child: PoolNeonPlate(
                        k: 1.25,
                        radius: 11,
                        lift: true,
                        glow: false,
                      ),
                    ),
                    Center(
                      child: Icon(
                        _icons[i],
                        size: 22 * s,
                        color: kChromeInk,
                      ),
                    ),
                  ],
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
  static const double _cardW = kPoolModeCardWidth;
  static const double _cardH = kPoolModeCardHeight;
  static const double _pitch = 349;
  static const double _inset = 0;
  static const double _rowLeft = 197;
  // Four cards and three gaps exactly fill 197..1559, so the row ends flush
  // with the panel's inner edge and no card is cut off.
  static const double _clipRight = 1559;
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
        // The hub is composed in reference pixels against Muse's canvas,
        // which reads left to right; an RTL ambient direction would mirror
        // the row and put 1v1 at the right end. The row follows the canvas.
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ListView.builder(
          controller: _c,
          scrollDirection: Axis.horizontal,
          physics: const ClampingScrollPhysics(),
          padding: EdgeInsets.only(left: _inset * s),
          itemCount: kPoolModeCards.length,
          itemBuilder: (BuildContext context, int i) {
            final PoolModeCard card = kPoolModeCards[i];
            final bool last = i == kPoolModeCards.length - 1;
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
                  label: card.label,
                  child: GestureDetector(
                    onTap: () => widget.go(card.dest),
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
                      // The slot: the plate, then the ball on its own layer
                      // at its fixed rect, so a replacement plate drops in
                      // without the card moving.
                      child: PoolModeCardSlot(card: card, s: s),
                    ),
                  ),
                ),
              ),
            );
          },
          ),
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
        // Muse's bottom bar: one authored strip under the whole bar, so the
        // wood and its violet rim are hers rather than drawn.
        Positioned(
          left: 190 * s,
          top: 552 * s,
          width: 1380 * s,
          height: 84 * s,
          child: Image.asset('assets/muse/bottom_bar.png', fit: BoxFit.fill),
        ),
        // Daily missions: the plate, its mark, its name and the live count.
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
              child: Stack(
                children: <Widget>[
                  const Positioned.fill(
                    child: PoolNeonPlate(k: 1.25, radius: 14, lift: true),
                  ),
                  Padding(
                    padding: EdgeInsets.only(left: 16 * s, right: 12 * s),
                    // The bar's own items read left to right even in the RTL
                    // tree, or the mark lands on the end of the count.
                    child: Row(
                      textDirection: TextDirection.ltr,
                      children: <Widget>[
                        Icon(
                          Icons.playlist_add_check_rounded,
                          size: 22 * s,
                          color: kChromeInk,
                        ),
                        SizedBox(width: 10 * s),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              _hubPillLabel('DAILY MISSIONS'),
                              SizedBox(height: 5 * s),
                              _hubPillValue(
                                '$missionsDone/$missionsTotal COMPLETE',
                                13,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Practice: the plate and its own two words.
        Positioned(
          left: 523 * s,
          top: 566 * s,
          width: 152 * s,
          height: 70 * s,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: PoolNeonPlate(k: 1.25, radius: 14, lift: true),
              ),
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    _hubPillLabel('PRACTICE'),
                    SizedBox(height: 5 * s),
                    _hubPillValue('BREAK SHOT', 14),
                  ],
                ),
              ),
            ],
          ),
        ),
        // The progress track: one plate, the groove cut into it, the live fill
        // in it and the live percentage at its end.
        Positioned(
          left: 676 * s,
          top: 584 * s,
          width: 464 * s,
          height: 32 * s,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: PoolNeonPlate(
                  k: 1.25,
                  radius: 16,
                  lift: true,
                  glow: false,
                ),
              ),
              Positioned(
                left: 14 * s,
                top: 10 * s,
                width: 330 * s,
                height: 13 * s,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8 * s),
                  child: CustomPaint(
                    painter: _SegFill(pct: pct / 100, s: s),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
              Positioned(
                left: 352 * s,
                top: 9 * s,
                width: 96 * s,
                height: 15 * s,
                child: Align(
                  alignment: Alignment.centerRight,
                  child: _hubPillValue('${pct.round()}%', 13.5),
                ),
              ),
            ],
          ),
        ),
        // The three places. Each is its own rimmed plate on the bar.
        for (final (IconData icon, double x, double w, String label, String dest)
            in <(IconData, double, double, String, String)>[
          (Icons.storefront_rounded, 1158, 79, 'Shop', 'shop'),
          (Icons.groups_rounded, 1253, 79, 'Club', 'club'),
          (Icons.card_giftcard_rounded, 1350, 79, 'Rewards', 'rewards'),
        ])
          Positioned(
            left: x * s,
            top: 573 * s,
            width: w * s,
            height: 54 * s,
            child: Semantics(
              button: true,
              label: label,
              child: InkWell(
                onTap: () => go(dest),
                child: Stack(
                  children: <Widget>[
                    // Her button plate, one file used for all three.
                    Positioned.fill(
                      child: Image.asset(
                        'assets/muse/bar_button.png',
                        fit: BoxFit.fill,
                      ),
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(icon, size: 16 * s, color: kChromeInk),
                          SizedBox(height: 4 * s),
                          _hubPillValue(label, 13),
                        ],
                      ),
                    ),
                  ],
                ),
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
    final Paint base = Paint()..color = const Color(0xFF0A0816);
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
            Color(0xFF5B2FD6),
            Color(0xFF8B5CF6),
            Color(0xFF9BC0FF),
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
    final Paint sep = Paint()..color = const Color(0xFF0B0818);
    for (double x = _pitch - _sep; x < w; x += _pitch) {
      canvas.drawRect(Rect.fromLTWH(x * s, 0, _sep * s, size.height), sep);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SegFill old) => old.pct != pct || old.s != s;
}
