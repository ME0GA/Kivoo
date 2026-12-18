import 'dart:ui';

import 'package:flutter/material.dart';

import 'pool_landscape.dart';
import 'pool_online_service.dart';

/// Pre-match VS screen: the opponent reveal before a 1v1 starts —
/// venue, entry fee, pot, and the two players facing off.
///
/// HONEST AI LABEL: when [opponent].isAi is true the screen says
/// plainly "AI Opponent" with a robot badge and explains no human
/// was available. The server NEVER sends an AI opponent as a human —
/// an AI opponent only appears here after the player explicitly
/// chose "Play vs AI instead" on the queue-timeout offer.
///
/// The pot is the two entry fees combined. Coins are NOT moved by
/// the server yet: [onStart] hands the match to the coordinator,
/// which applies the local wallet grant on the result.
class PoolVsIntroScreen extends StatefulWidget {
  const PoolVsIntroScreen({
    super.key,
    required this.opponent,
    required this.myName,
    required this.myUid,
    required this.currentLanguage,
    required this.isDarkMode,
    this.matchId = '',
    this.entryFee = 0,
    this.venueId = 'alexandria',
    this.venueName = 'Alexandria',
    this.myTrophies = 0,
    this.mySeat = 0,
    this.onStart,
    this.onCancel,
  });

  final PoolOnlinePlayer opponent;
  final String myName;
  final String myUid;
  final String currentLanguage;
  final bool isDarkMode;
  final String matchId;
  final int entryFee;
  final String venueId;
  final String venueName;
  final int myTrophies;
  final int mySeat;
  final VoidCallback? onStart;
  final VoidCallback? onCancel;

  @override
  State<PoolVsIntroScreen> createState() => _PoolVsIntroScreenState();
}

class _PoolVsIntroScreenState extends State<PoolVsIntroScreen>
    with SingleTickerProviderStateMixin {
  static const _gold = Color(0xFFFFD477);
  static const _violet = Color(0xFF9B4DFF);
  static const _soft = Color(0xFFF3EFFF);

  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..forward();

  bool _started = false;

  @override
  void initState() {
    super.initState();
    _enter.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_started && mounted) {
        _started = true;
        Navigator.of(context).pop(true);
        final onStart = widget.onStart;
        if (onStart != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => onStart());
        }
      }
    });
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  bool get _en => widget.currentLanguage == 'English';

  String _tr(String eg, String sa, String en) => _en
      ? en
      : widget.currentLanguage == 'العربية (السعودية)'
          ? sa
          : eg;

  String _comma(int n) {
    final s = '$n';
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  TextStyle _cairo(double size, FontWeight w, Color c) => TextStyle(
        fontFamily: 'Cairo',
        fontSize: size,
        fontWeight: w,
        color: c,
        height: 1.25,
      );

  @override
  Widget build(BuildContext context) {
    final opponent = widget.opponent;
    final pot = widget.entryFee * 2;
    final isAi = opponent.isAi;
    return PoolLandscape(
      isDark: widget.isDarkMode,
      fitToDesignCanvas: false,
      child: Directionality(
        textDirection: _en ? TextDirection.ltr : TextDirection.rtl,
        child: Scaffold(
          backgroundColor: const Color(0xFF0B0805),
          body: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: 1600,
              height: 900,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Venue photo, full bleed.
                  Image.asset(
                    'assets/pool/venue_${widget.venueId}.png',
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Image.asset(
                      'assets/hub/bg_plate.webp',
                      fit: BoxFit.cover,
                    ),
                  ),
                  // My side: violet wash. Opponent side: dark wash.
                  Row(
                    children: [
                      Expanded(
                        child: ColoredBox(
                          color: _violet.withValues(alpha: 0.28),
                        ),
                      ),
                      Expanded(
                        child: ColoredBox(
                          color: const Color(0xFF0B0805).withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0x660B0805),
                          Color(0x000B0805),
                          Color(0xB30B0805),
                        ],
                        stops: [0, 0.45, 1],
                      ),
                    ),
                  ),
                  // Diagonal gold slash through the centre.
                  Center(
                    child: Transform.rotate(
                      angle: -0.32,
                      child: Container(
                        width: 6,
                        height: 1300,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              _gold.withValues(alpha: 0),
                              _gold,
                              _gold.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // Players, anchored to their halves.
                  Row(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.zero,
                          child: _slideIn(
                            -80,
                          _playerSide(
                            name: widget.myName,
                            trophies: widget.myTrophies,
                            isYou: true,
                          ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.zero,
                          child: _slideIn(
                            80,
                          _playerSide(
                            name: opponent.name,
                            trophies: opponent.trophies,
                            isYou: false,
                            isAi: isAi,
                            clubName: opponent.clubName,
                          ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Header.
                  Positioned(
                    top: 34,
                    left: 44,
                    right: 44,
                    child: _header(),
                  ),
                  // VS medallion.
                  Positioned(
                    top: 235,
                    left: 0,
                    right: 0,
                    child: Center(child: _vsMedallion(isAi)),
                  ),
                  // Flying coins from both players into the pot.
                  _flyingCoins(),
                  // Pot, centred under the VS.
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 64,
                    child: Center(child: _potCentre(pot)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _slideIn(double dx, Widget child) {
    final anim = CurvedAnimation(parent: _enter, curve: Curves.easeOutCubic);
    return AnimatedBuilder(
      animation: anim,
      builder: (_, c) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
          offset: Offset(dx * (1 - anim.value), 0),
          child: c,
        ),
      ),
      child: child,
    );
  }

  Widget _header() {
    return Column(
      children: [
        Text(
          _en ? '1 VS 1' : 'مواجهة 1 ضد 1',
          style: _en
              ? const TextStyle(
                  fontFamily: 'Cinzel',
                  fontSize: 40,
                  fontWeight: FontWeight.w700,
                  color: _soft,
                  letterSpacing: 4,
                )
              : _cairo(38, FontWeight.w900, _soft),
        ),
        Text(
          '${widget.venueName} • ${_tr('طاولة', 'طاولة', 'Table')} ${widget.venueId}',
          style: _cairo(20, FontWeight.w700, _gold),
        ),
      ],
    );
  }

  Widget _vsMedallion(bool isAi) {
    final anim = CurvedAnimation(parent: _enter, curve: Curves.easeOutBack);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ScaleTransition(
          scale: anim,
          child: Container(
            width: 190,
            height: 190,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: [Color(0xFF42245B), Color(0xFF140D22)],
              ),
              border: Border.all(color: _gold, width: 4),
              boxShadow: [
                BoxShadow(
                  color: _gold.withValues(alpha: 0.35),
                  blurRadius: 44,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: const Text(
              'VS',
              style: TextStyle(
                fontFamily: 'Cinzel',
                fontSize: 74,
                fontWeight: FontWeight.w700,
                color: _gold,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _playerSide({
    required String name,
    required int trophies,
    required bool isYou,
    bool isAi = false,
    String? clubName,
  }) {
    // Fixed Y positions, identical on both sides, so nothing can drift.
    return Stack(
      alignment: Alignment.topCenter,
      children: [
        Positioned(
          top: 215,
          child: Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: isYou
                    ? const [Color(0xFFB06CFF), Color(0xFF6D28D9)]
                    : const [Color(0xFF2A1B45), Color(0xFF140D22)],
              ),
              border: Border.all(color: _gold, width: 3),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.55),
                  blurRadius: 30,
                  offset: const Offset(0, 14),
                ),
              ],
            ),
            child: Center(
              child: isAi
                  ? const Icon(Icons.smart_toy_rounded,
                      size: 118, color: _soft)
                  : Text(
                      name.isEmpty ? '?' : name.characters.first,
                      style: _cairo(108, FontWeight.w900, _soft),
                    ),
            ),
          ),
        ),
        Positioned(
          top: 463,
          left: 0,
          right: 0,
          child: Column(
            children: [
              Text(
                isYou ? _tr('أنت', 'أنت', 'You') : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: _cairo(52, FontWeight.w900, _soft),
              ),
              if (isYou && widget.myName.isNotEmpty)
                Text(
                  widget.myName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _cairo(
                      24, FontWeight.w700, _soft.withValues(alpha: 0.85)),
                ),
              if (clubName != null && clubName.isNotEmpty)
                Text(
                  clubName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _cairo(
                      22, FontWeight.w700, _soft.withValues(alpha: 0.8)),
                ),
            ],
          ),
        ),
        Positioned(
          top: 560,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image.asset('assets/pool/real_trophy.png',
                  width: 36, height: 36),
              const SizedBox(width: 8),
              Text(_comma(trophies),
                  style: _cairo(30, FontWeight.w900, _gold)),
            ],
          ),
        ),
        if (isAi)
          Positioned(
            top: 612,
            child: Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 7),
              decoration: BoxDecoration(
                color: _violet,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _tr('ذكاء اصطناعي', 'ذكاء اصطناعي', 'AI'),
                style: _cairo(21, FontWeight.w900, Colors.white),
              ),
            ),
          ),
      ],
    );
  }

  Widget _flyingCoins() {
    final anim = CurvedAnimation(
      parent: _enter,
      curve: const Interval(0.25, 0.75, curve: Curves.easeInOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (_, __) {
        final t = anim.value;
        if (t == 0 || t >= 1) return const SizedBox.shrink();
        // Start near each player's avatar, end at the pot (centre,
        // just under the VS medallion).
        final leftX = 330 + (800 - 330) * t;
        final rightX = 1270 + (800 - 1270) * t;
        final y = 330 + (790 - 330) * t - 60 * (1 - (2 * t - 1) * (2 * t - 1));
        Widget coin(double x) => Positioned(
              left: x - 34,
              top: y - 34,
              child: Opacity(
                opacity: t < 0.85 ? 1 : (1 - t) / 0.15,
                child: Image.asset('assets/hub/pill_coins.png',
                    width: 76, height: 76),
              ),
            );
        return Stack(children: [coin(leftX), coin(rightX)]);
      },
    );
  }

  Widget _potCentre(int pot) {
    final anim = CurvedAnimation(
      parent: _enter,
      curve: const Interval(0.7, 1, curve: Curves.easeOutBack),
    );
    return AnimatedBuilder(
      animation: _enter,
      builder: (_, __) {
        final countT = ((_enter.value - 0.25) / 0.5).clamp(0.0, 1.0);
        final shown = (pot * countT).round();
        return ScaleTransition(
          scale: Tween<double>(begin: 0.85, end: 1).animate(anim),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF140D22).withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: _gold, width: 2),
              boxShadow: [
                BoxShadow(
                  color: _gold.withValues(alpha: 0.3),
                  blurRadius: 30,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset('assets/hub/pill_coins.png',
                    width: 58, height: 58),
                const SizedBox(width: 14),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_tr('الجايزة', 'الجائزة', 'Pot')}  ${_comma(shown)}',
                      style: _cairo(34, FontWeight.w900, _gold),
                    ),
                    Text(
                      _tr(
                        '${_comma(widget.entryFee)} من كل لاعب — الفايز ياخد الكل',
                        '${_comma(widget.entryFee)} من كل لاعب — الفائز يأخذ الكل',
                        '${_comma(widget.entryFee)} each — winner takes all',
                      ),
                      style: _cairo(
                          17, FontWeight.w700, _soft.withValues(alpha: 0.85)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
