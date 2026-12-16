import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../services/sound_manager.dart';
import 'kivoo_pool_ai.dart';
import 'kivoo_pool_physics.dart';
import 'kivoo_pool_table_painter.dart';
import 'pool_3d_view_stub.dart'
    if (dart.library.js_interop) 'pool_3d_view_web.dart';
import 'pool_cues.dart';
import 'pool_engine.dart';
import 'pool_match.dart';
import 'pool_options.dart';
import 'pool_profile_cubit.dart';
import 'pool_table_view.dart' show PoolBallDot, loadPoolTableImage;
import 'pool_wallet.dart';

/// Brand-new, from-scratch Kivoo 8 Ball & 9 Ball Pool match screen.
///
/// Built cleanly around the 8 Ball Pool gameplay flow in Kivoo's Neon/Violet
/// palette: zero-overlap top HUD, dedicated side Power Bar & Fine-Aim Wheel,
/// interactive Spin selector, Ball-in-Hand placement, Ball Return Rail,
/// mid-match Cue switcher, Quick Chat, Options, and Post-Match summary.
class KivooPoolMatchScreen extends StatefulWidget {
  const KivooPoolMatchScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    required this.config,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;
  final PoolMatchConfig config;

  @override
  State<KivooPoolMatchScreen> createState() => _KivooPoolMatchScreenState();
}

class _KivooPoolMatchScreenState extends State<KivooPoolMatchScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bg = Color(0xFF070512);
  static const Color _panel = Color(0xFF130C26);
  static const Color _violet = Color(0xFF9B4DFF);
  static const Color _cyan = Color(0xFF22D3EE);
  static const Color _gold = Color(0xFFFFD477);

  late List<PoolBall> _balls;
  final List<int> _potOrder = <int>[];
  List<String?> _groups = <String?>[null, null];
  int _turn = 0;
  bool _isBreak = true;
  int? _ballInHandSeat = 0;
  double _aimAngle = 0;
  double _power = 0;
  bool _chargingPower = false;
  PoolSpin _spin = const PoolSpin();

  String _cueId = 'maple';
  int _coins = 0;
  int? _calledPocket;
  ui.Image? _tableImage;

  // Options
  bool _showAimGuide = true;
  bool _showAimWheel = true;
  double _sensitivity = 1.0; // 0.6 slow, 1.0 normal, 1.5 fast
  bool _draggingCueBall = false;
  bool _pullingCueOnTable = false;
  Offset? _lastAimPt;

  // Playback
  Ticker? _ticker;
  List<List<List<double>>> _frames = const <List<List<double>>>[];
  double _framePos = 0;
  bool _playing = false;
  PoolSimResult? _pendingSim;
  int _pendingSeat = 0;
  String? _pendingGroup;
  bool _pendingBreak = true;
  bool _pendingOnEight = false;
  int? _pendingNineLowest;
  int? _pendingCalledPocket;
  bool _pendingCallRequired = false;
  final Map<int, double> _ballRoll = <int, double>{};
  final Map<int, Offset> _ballRollVec = <int, Offset>{};
  final Map<int, Offset> _lastBallPos = <int, Offset>{};
  final Map<int, double> _pocketScale = <int, double>{};
  bool _strikingCue = false;
  double _lastValidCueX = 25;
  double _lastValidCueY = poolTableHeight / 2;

  // Match state
  bool _aiThinking = false;
  int _matchToken = 0;
  bool _gameOver = false;
  int _winnerSeat = 0;
  String _endReason = '';
  String? _bannerText;
  Timer? _bannerTimer;
  String? _chatBubble;
  Timer? _chatTimer;

  bool get _ar => !widget.currentLanguage.toLowerCase().contains('english');
  bool get _practice => widget.config.isPractice;
  bool get _isNineBall => widget.config.isNineBall;
  bool get _isPassNPlay => widget.config.mode == PoolMatchMode.passNPlay;
  bool get _noGuideMode =>
      widget.config.mode == PoolMatchMode.noGuidelines;

  bool get _canHumanAct =>
      !_gameOver &&
      !_playing &&
      !_strikingCue &&
      !_aiThinking &&
      (_turn == 0 || _isPassNPlay);

  String _tr(String ar, String en) => _ar ? ar : en;

  String _seatName(int seat) {
    if (seat == 0) return widget.config.player1Name ?? widget.myName;
    if (_isPassNPlay) return widget.config.player2Name;
    return 'Kivoo AI';
  }

  @override
  void initState() {
    super.initState();
    _initMatch();
    _loadPrefs();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _bannerTimer?.cancel();
    _chatTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final ui.Image? tableImg = await loadPoolTableImage();
    final String cue = await PoolCueOwnership().equippedId();
    final int coins = await PoolWalletService().coins();
    final bool guide = await PoolOptionsService().aimGuideEnabled();
    if (!mounted) return;
    setState(() {
      _tableImage = tableImg;
      _cueId = cue;
      _coins = coins;
      _showAimGuide = guide && !_noGuideMode;
    });
  }

  void _initMatch() {
    _matchToken++;
    _ticker?.dispose();
    _ticker = null;
    _playing = false;
    _aiThinking = false;
    _gameOver = false;
    _potOrder.clear();
    _ballRoll.clear();
    _ballRollVec.clear();
    _lastBallPos.clear();
    _pocketScale.clear();
    _strikingCue = false;
    _lastValidCueX = 20;
    _lastValidCueY = poolTableHeight / 2;
    _groups = <String?>[null, null];
    _turn = 0;
    _isBreak = true;
    _ballInHandSeat = 0;
    _calledPocket = null;
    _power = 0;
    _chargingPower = false;
    _spin = const PoolSpin();
    _balls = _isNineBall ? poolRackedNineBall() : poolRackedBalls();
    _aimAngle = 0;
    _showBanner(
      _isNineBall
          ? _tr('كسرة البداية — نزّل الكورة 1 أولاً!', 'Break shot — hit the 1-ball first!')
          : _tr('كسرة البداية — حرّك الكورة واضرب!', 'Your break — move the cue ball and shoot!'),
    );
  }

  void _showBanner(String text) {
    _bannerTimer?.cancel();
    if (!mounted) return;
    setState(() => _bannerText = text);
    _bannerTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _bannerText = null);
    });
  }

  void _showChatBubble(String text) {
    _chatTimer?.cancel();
    if (!mounted) return;
    setState(() => _chatBubble = text);
    _chatTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _chatBubble = null);
    });
  }

  bool _isValidCuePos(double x, double y) {
    final double maxX =
        _isBreak ? poolHeadStringX - poolBallRadius : poolTableWidth - poolBallRadius;
    if (x < poolBallRadius || x > maxX) return false;
    if (y < poolBallRadius || y > poolTableHeight - poolBallRadius) return false;
    for (final PoolBall b in _balls) {
      if (!b.onTable || b.n == 0) continue;
      final double dx = b.x - x;
      final double dy = b.y - y;
      if (dx * dx + dy * dy < (2 * poolBallRadius) * (2 * poolBallRadius)) {
        return false;
      }
    }
    return true;
  }

  bool _isOnEight(int seat) =>
      !_isNineBall &&
      !_practice &&
      poolIsOnEight(group: _groups[seat], balls: _balls);

  Future<void> _shoot(double power) async {
    if ((!_canHumanAct && !_aiThinking) || _strikingCue) return;
    final double clamped = power.clamp(0.05, 1.0);

    // Thrust cue stick forward into cue ball before impact (like 8 Ball Pool).
    setState(() {
      _strikingCue = true;
      _chargingPower = false;
      _power = clamped;
    });
    const int steps = 4;
    for (int s = steps - 1; s >= 0; s--) {
      await Future<void>.delayed(const Duration(milliseconds: 16));
      if (!mounted) return;
      setState(() => _power = clamped * (s / steps));
    }
    _strikingCue = false;

    final PoolCue cue = poolCueById(_cueId);
    final double forceScale = 0.85 + (cue.force / 100.0) * 0.25;
    final double spinScale = 0.75 + (cue.spin / 100.0) * 0.45;

    final int seat = _turn;
    final bool onEight = _isOnEight(seat);
    final int? nineLowest = _isNineBall ? poolNineBallLowest(_balls) : null;

    final KivooPoolSimResult res = KivooPoolPhysics.simulate(
      _balls,
      angle: _aimAngle,
      power: (clamped * forceScale).clamp(0.05, 1.0),
      spin: PoolSpin(
        x: (_spin.x * spinScale).clamp(-1.0, 1.0),
        y: (_spin.y * spinScale).clamp(-1.0, 1.0),
      ),
    );
    final PoolSimResult sim = res.sim;
    final List<KivooPoolSoundEvent> soundEvents = res.sounds;
    int nextSoundIdx = 0;

    PoolHaptics.medium();

    setState(() {
      _power = 0;
      _chargingPower = false;
      _ballInHandSeat = null;
      _pendingSim = sim;
      _pendingSeat = seat;
      _pendingGroup = _groups[seat];
      _pendingBreak = _isBreak;
      _pendingOnEight = onEight;
      _pendingNineLowest = nineLowest;
      _pendingCalledPocket = _calledPocket;
      _pendingCallRequired = onEight && !_isNineBall && !_practice;
      _calledPocket = null;
      _frames = sim.trajectory;
      _framePos = 0;
      _pocketScale.clear();
      _playing = true;
    });

    final Set<int> hiddenDuringPlayback = <int>{};
    _ticker?.dispose();
    _ticker = createTicker((Duration elapsed) {
      if (!mounted || !_playing) return;
      final double elapsedSec = elapsed.inMicroseconds / 1000000.0;
      // Fire exact timestamped pool audio events (hit, clack, cushion, pocket)
      while (nextSoundIdx < soundEvents.length &&
          soundEvents[nextSoundIdx].timeSeconds <= elapsedSec) {
        final KivooPoolSoundEvent ev = soundEvents[nextSoundIdx++];
        final String file = switch (ev.type) {
          KivooPoolSoundType.hit => 'pool_hit.wav',
          KivooPoolSoundType.clack => 'pool_clack.wav',
          KivooPoolSoundType.cushion => 'pool_cushion.wav',
          KivooPoolSoundType.pocket => 'pool_pocket.wav',
        };
        SoundManager.playPoolSfx(file, volume: ev.volume);
      }

      // 60fps real-time playback of 60fps sampled 240Hz physics
      _framePos = elapsedSec * 60.0;
      final int idx = _framePos.floor();
      if (idx >= _frames.length - 1) {
        _finishShotPlayback();
        return;
      }
      final double frac = _framePos - idx;
      final List<List<double>> a = _frames[idx];
      final List<List<double>> b = _frames[idx + 1];
      final List<PoolBall> updated = <PoolBall>[];
      for (int i = 0; i < _balls.length && i < a.length && i < b.length; i++) {
        final PoolBall prev = _balls[i];
        final double nx = a[i][0] + (b[i][0] - a[i][0]) * frac;
        final double ny = a[i][1] + (b[i][1] - a[i][1]) * frac;
        final Offset curPos = Offset(nx, ny);
        final Offset? last = _lastBallPos[prev.n];
        if (last != null) {
          final Offset delta = curPos - last;
          final double dist = delta.distance;
          _ballRoll[prev.n] = (_ballRoll[prev.n] ?? 0) + dist / poolBallRadius;
          final Offset prevRv = _ballRollVec[prev.n] ?? Offset.zero;
          _ballRollVec[prev.n] = prevRv + Offset(delta.dx / poolBallRadius, delta.dy / poolBallRadius);
        }
        _lastBallPos[prev.n] = curPos;

        bool inPocket = hiddenDuringPlayback.contains(prev.n);
        if (!inPocket) {
          for (final PoolPocket p in poolPockets) {
            final double dx = nx - p.x;
            final double dy = ny - p.y;
            if (dx * dx + dy * dy <= p.radius * p.radius) {
              final double curS = _pocketScale[prev.n] ?? 1.0;
              if (curS > 0.25) {
                _pocketScale[prev.n] = curS - 0.25;
              } else {
                inPocket = true;
                hiddenDuringPlayback.add(prev.n);
                _pocketScale.remove(prev.n);
                if (prev.n != 0 && !_potOrder.contains(prev.n)) {
                  _potOrder.add(prev.n);
                }
              }
              break;
            }
          }
        }
        updated.add(
          PoolBall(
            n: prev.n,
            x: nx,
            y: ny,
            pocketed: prev.pocketed || inPocket,
            offTable: prev.offTable,
          ),
        );
      }
      setState(() => _balls = updated);
    });
    _ticker!.start();
  }

  void _finishShotPlayback() {
    _ticker?.stop();
    _ticker?.dispose();
    _ticker = null;

    final PoolSimResult? sim = _pendingSim;
    if (sim == null) return;

    // Apply final resting ball state
    final List<PoolBall> finalBalls = List<PoolBall>.from(sim.balls);
    for (final int p in sim.pocketed) {
      if (p != 0 && !_potOrder.contains(p)) {
        _potOrder.add(p);
        SoundManager.playClick();
      }
    }

    // Re-spot cue ball if pocketed/jumped
    final int cueIdx = finalBalls.indexWhere((b) => b.n == 0);
    if (cueIdx >= 0 && !finalBalls[cueIdx].onTable) {
      finalBalls[cueIdx] = PoolBall(n: 0, x: 25, y: poolTableHeight / 2);
    }

    setState(() {
      _balls = finalBalls;
      _playing = false;
      _spin = const PoolSpin();
    });

    if (_practice) {
      // Practice: re-rack automatically if all 1..15 are down or 8 is down
      final bool anyLeft = _balls.any((b) => b.n > 0 && b.onTable);
      if (!anyLeft) {
        _balls = poolRackedBalls();
        _potOrder.clear();
        _showBanner(_tr('تمت إعادة رص الكور!', 'Rack cleared — re-racked!'));
      }
      return;
    }

    if (_isNineBall) {
      _resolveNineBall(sim);
      return;
    }

    final PoolShotOutcome out = poolAnalyzeShot(
      shooterSeat: _pendingSeat,
      shooterGroup: _pendingGroup,
      isBreak: _pendingBreak,
      shooterOnEight: _pendingOnEight,
      sim: sim,
      calledPocket: _pendingCalledPocket,
      callPocketRequired: _pendingCallRequired,
    );

    if (out.assignedGroup != null && _groups[0] == null && _groups[1] == null) {
      _groups[_pendingSeat] = out.assignedGroup;
      _groups[1 - _pendingSeat] = out.opponentGroup;
      if (_pendingSeat == 0 || _isPassNPlay) {
        final bool solids = out.assignedGroup == 'solids';
        _showBanner(
          solids
              ? _tr('أنت الكور الكاملة (1–7)!', 'You are Solids (1–7)!')
              : _tr('أنت الكور المخططة (9–15)!', 'You are Stripes (9–15)!'),
        );
      }
    }

    if (out.gameOver) {
      final int winner = out.shooterWins ? _pendingSeat : (1 - _pendingSeat);
      _endGame(winner, out.endReason ?? 'eight');
      return;
    }

    _isBreak = false;
    if (out.foul) {
      final int next = 1 - _pendingSeat;
      setState(() {
        _turn = next;
        _ballInHandSeat = next;
      });
      _showBanner(
        _tr('فاول! الكورة في يد الخصم', 'Foul! Ball in hand'),
      );
      if (next == 1 && !_isPassNPlay) _scheduleAiTurn();
      return;
    }

    if (out.shooterContinues) {
      if (_pendingSeat == 1 && !_isPassNPlay) _scheduleAiTurn();
      return;
    }

    final int next = 1 - _pendingSeat;
    setState(() => _turn = next);
    if (next == 1 && !_isPassNPlay) _scheduleAiTurn();
  }

  void _resolveNineBall(PoolSimResult sim) {
    final String? nineFoul = poolNineBallFoul(
      lowestBefore: _pendingNineLowest,
      firstContact: sim.firstContact,
    );
    final bool foul =
        sim.cuePocketed || sim.cueOffTable || sim.firstContact == null || nineFoul != null;
    final bool nineDown = sim.pocketed.contains(9);

    if (nineDown && !foul) {
      _endGame(_pendingSeat, 'nine');
      return;
    }
    if (nineDown && foul) {
      // Re-spot the 9 on the foot spot on a foul
      final int idx = _balls.indexWhere((b) => b.n == 9);
      if (idx >= 0) {
        _balls[idx] = PoolBall(n: 9, x: poolFootSpotX, y: poolTableHeight / 2);
      }
    }

    _isBreak = false;
    if (foul) {
      final int next = 1 - _pendingSeat;
      setState(() {
        _turn = next;
        _ballInHandSeat = next;
      });
      _showBanner(_tr('فاول! الكورة في يد الخصم', 'Foul! Ball in hand'));
      if (next == 1 && !_isPassNPlay) _scheduleAiTurn();
      return;
    }

    if (sim.pocketed.any((n) => n != 0)) {
      if (_pendingSeat == 1 && !_isPassNPlay) _scheduleAiTurn();
      return;
    }

    final int next = 1 - _pendingSeat;
    setState(() => _turn = next);
    if (next == 1 && !_isPassNPlay) _scheduleAiTurn();
  }

  void _scheduleAiTurn() {
    final int token = _matchToken;
    setState(() => _aiThinking = true);
    Timer(const Duration(milliseconds: 550), () async {
      if (!mounted || token != _matchToken || _gameOver) return;

      final KivooAiDecision decision = KivooPoolAi.chooseShot(
        balls: _balls,
        group: _isNineBall ? null : _groups[1],
        onEight: _isOnEight(1),
        isBreak: _isBreak,
        isNineBall: _isNineBall,
        ballInHand: _ballInHandSeat == 1,
        difficulty: widget.config.difficulty,
      );

      if (_ballInHandSeat == 1 &&
          decision.placeX != null &&
          decision.placeY != null) {
        final int idx = _balls.indexWhere((b) => b.n == 0);
        if (idx >= 0) {
          setState(() {
            _balls[idx] = PoolBall(n: 0, x: decision.placeX!, y: decision.placeY!);
            _ballInHandSeat = null;
          });
        }
      }

      if (decision.calledPocket != null) {
        setState(() => _calledPocket = decision.calledPocket);
      }

      // Smoothly animate the AI's cue aiming & pull-back so the player watches it aim
      final double startAngle = _aimAngle;
      double diff = decision.angle - startAngle;
      while (diff > math.pi) diff -= 2 * math.pi;
      while (diff < -math.pi) diff += 2 * math.pi;

      const int aimSteps = 12;
      for (int s = 1; s <= aimSteps; s++) {
        await Future<void>.delayed(const Duration(milliseconds: 28));
        if (!mounted || token != _matchToken || _gameOver) return;
        final double t = s / aimSteps;
        setState(() {
          _aimAngle = startAngle + diff * t;
          _power = decision.power * t;
        });
      }

      setState(() {
        _aimAngle = decision.angle;
        _spin = decision.spin;
      });
      // Keep _aiThinking = true while entering _shoot; _shoot clears it on launch.
      await _shoot(decision.power);
      if (mounted && token == _matchToken) {
        setState(() => _aiThinking = false);
      }
    });
  }

  Future<void> _endGame(int winnerSeat, String reason) async {
    setState(() {
      _gameOver = true;
      _winnerSeat = winnerSeat;
      _endReason = reason;
    });
    final bool iWon = winnerSeat == 0;
    final int prize = widget.config.entryFee > 0 ? widget.config.entryFee * 2 : 100;
    if (iWon) {
      await PoolWalletService().addCoins(prize);
    }
    if (mounted) {
      await context.read<ProfileCubit>().load();
      final int updatedCoins = await PoolWalletService().coins();
      if (mounted) setState(() => _coins = updatedCoins);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb) {
      final Widget? web3d = buildKivooPool3dView(
        mode: widget.config.mode.name,
        p1Name: widget.config.player1Name ?? widget.myName,
        p2Name: widget.config.player2Name,
        pot: widget.config.entryFee > 0 ? widget.config.entryFee * 2 : 100,
        language: widget.currentLanguage,
        difficulty: widget.config.difficulty.name,
        onExit: () => Navigator.of(context).maybePop(),
        onMatchEnd: (bool won, int potted) async {
          if (won) {
            final int prize =
                widget.config.entryFee > 0 ? widget.config.entryFee * 2 : 100;
            await PoolWalletService().addCoins(prize);
          }
          if (mounted) {
            await context.read<ProfileCubit>().load();
          }
        },
      );
      if (web3d != null) return web3d;
    }

    final PoolCue cue = poolCueById(_cueId);
    final PoolAimGuide? guide = (_canHumanAct && _showAimGuide)
        ? poolAimGuide(_balls, _aimAngle)
        : null;
    final bool ballInHand = _ballInHandSeat != null && _canHumanAct;
    final PoolBall cueBall = _balls.firstWhere(
      (b) => b.n == 0,
      orElse: () => PoolBall(n: 0, x: 25, y: 25),
    );

    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Column(
              children: <Widget>[
                _buildTopHud(),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
                    child: LayoutBuilder(
                      builder: (BuildContext context, BoxConstraints box) {
                        final bool showWheel = _showAimWheel && box.maxWidth >= 500;
                        const double sideW = 54;
                        final double railH = 30;
                        final double availW =
                            box.maxWidth - sideW - (showWheel ? sideW : 8) - 16;
                        final double availH = math.max(120, box.maxHeight - railH - 8);

                        double tw = availW;
                        double th = tw * kKivooTableViewH / kKivooTableViewW;
                        if (th > availH) {
                          th = availH;
                          tw = th * kKivooTableViewW / kKivooTableViewH;
                        }
                        final Size tableSize = Size(tw, th);

                        return Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              // Left Power Bar (never overlaps the table)
                              _buildPowerBar(th),
                              const SizedBox(width: 8),
                              // Center Table + Ball Return Rail
                              Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  _buildInteractiveTable(
                                    tableSize,
                                    cue,
                                    guide,
                                    ballInHand,
                                    cueBall,
                                  ),
                                  const SizedBox(height: 6),
                                  _buildBallReturnRail(tw),
                                ],
                              ),
                              if (showWheel) ...<Widget>[
                                const SizedBox(width: 8),
                                // Right Fine-Aim Wheel (never overlaps the table)
                                _buildAimWheel(th),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
            if (_bannerText != null)
              Positioned(
                top: 74,
                left: 24,
                right: 24,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xEE180F30),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _gold, width: 1.4),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: _violet.withValues(alpha: 0.4),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: Text(
                        _bannerText!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_chatBubble != null)
              Positioned(
                top: 74,
                right: 20,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1D1338),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: _cyan),
                    ),
                    child: Text(
                      _chatBubble!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            if (_gameOver) _buildWinLossOverlay(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHud() {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 6, 10, 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: <Color>[Color(0xFF18102E), Color(0xFF0E091C)],
          ),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _violet.withValues(alpha: 0.45)),
        ),
        child: Row(
          children: <Widget>[
            _hudIconBtn(
              icon: Icons.menu_rounded,
              color: const Color(0xFF22C55E),
              onTap: _showMenuSheet,
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 4,
              child: GestureDetector(
                onTap: () => _showProfileModal(seat: 0),
                child: _playerHudCard(seat: 0, alignLeft: true),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _isNineBall ? '9 BALL' : '8 BALL',
                    style: const TextStyle(
                      color: _gold,
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                    ),
                  ),
                  if (_isNineBall)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (int n = 1; n <= 9; n++)
                            Container(
                              width: 11,
                              height: 11,
                              margin: const EdgeInsets.symmetric(horizontal: 1),
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _potOrder.contains(n)
                                    ? Colors.white12
                                    : kivooPoolBallColor(n),
                              ),
                              child: Text(
                                '$n',
                                style: TextStyle(
                                  color: _potOrder.contains(n)
                                      ? Colors.white24
                                      : Colors.white,
                                  fontSize: 7,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black38,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: _gold.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        '${widget.config.entryFee > 0 ? widget.config.entryFee * 2 : 100} 🪙',
                        style: const TextStyle(
                          color: _gold,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (!_practice)
              Expanded(
                flex: 4,
                child: GestureDetector(
                  onTap: () => _showProfileModal(seat: 1),
                  child: _playerHudCard(seat: 1, alignLeft: false),
                ),
              ),
            const SizedBox(width: 8),
            // Spin selector button
            _hudIconBtn(
              icon: Icons.radio_button_checked_rounded,
              color: _spin.x != 0 || _spin.y != 0 ? const Color(0xFFEF4444) : Colors.white,
              bg: Colors.white10,
              onTap: _canHumanAct ? _showSpinDialog : null,
            ),
            const SizedBox(width: 6),
            // Mid-match Cue Switcher
            _hudIconBtn(
              icon: Icons.auto_fix_high_rounded,
              color: _gold,
              bg: Colors.white10,
              onTap: _showCueSwitcherSheet,
            ),
            const SizedBox(width: 6),
            // Quick Chat
            _hudIconBtn(
              icon: Icons.chat_bubble_rounded,
              color: _cyan,
              bg: Colors.white10,
              onTap: _showQuickChatSheet,
            ),
          ],
        ),
      ),
    );
  }

  Widget _hudIconBtn({
    required IconData icon,
    required Color color,
    Color? bg,
    VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg ?? color.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.55)),
        ),
        child: Icon(icon, color: color, size: 18),
      ),
    );
  }

  Widget _playerHudCard({required int seat, required bool alignLeft}) {
    final bool active = !_gameOver && _turn == seat;
    final String? group = _groups[seat];
    final List<int> nums = group == 'solids'
        ? <int>[1, 2, 3, 4, 5, 6, 7]
        : group == 'stripes'
            ? <int>[9, 10, 11, 12, 13, 14, 15]
            : const <int>[];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF28184D) : const Color(0xFF0E091A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: active ? _gold : Colors.white12,
          width: active ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment:
            alignLeft ? CrossAxisAlignment.start : CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            mainAxisAlignment:
                alignLeft ? MainAxisAlignment.start : MainAxisAlignment.end,
            children: <Widget>[
              if (alignLeft) ...<Widget>[
                CircleAvatar(
                  radius: 10,
                  backgroundColor: _violet,
                  child: Text(
                    _seatName(seat).isEmpty
                        ? 'P'
                        : _seatName(seat)[0].toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  _seatName(seat),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!alignLeft) ...<Widget>[
                const SizedBox(width: 6),
                CircleAvatar(
                  radius: 10,
                  backgroundColor: _cyan,
                  child: Text(
                    _isPassNPlay ? 'P2' : 'AI',
                    style: const TextStyle(
                      color: Color(0xFF090612),
                      fontSize: 9,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (!_isNineBall && !_practice) ...<Widget>[
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment:
                  alignLeft ? MainAxisAlignment.start : MainAxisAlignment.end,
              children: <Widget>[
                for (int i = 0; i < 7; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1.5),
                    child: i < nums.length
                        ? PoolBallDot(
                            number: nums[i],
                            size: 14,
                            empty: _potOrder.contains(nums[i]),
                            ringGold: false,
                          )
                        : Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.white10,
                              border: Border.all(
                                color: Colors.white24,
                                width: 0.8,
                              ),
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInteractiveTable(
    Size size,
    PoolCue cue,
    PoolAimGuide? guide,
    bool ballInHand,
    PoolBall cueBall,
  ) {
    final bool callTargets =
        _canHumanAct && _isOnEight(_turn) && _calledPocket == null;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (TapDownDetails d) {
        if (!_canHumanAct) return;
        final Offset pt = kivooScreenToTable(d.localPosition, size);
        // Check if player tapped a pocket to call it when on 8-ball
        if (_isOnEight(_turn)) {
          for (int i = 0; i < poolPockets.length; i++) {
            final PoolPocket p = poolPockets[i];
            final double dist = (pt - Offset(p.x, p.y)).distance;
            if (dist <= 5.5) {
              setState(() => _calledPocket = i);
              _showBanner(_tr('تم اختيار الجيب!', 'Pocket called!'));
              return;
            }
          }
        }
        // Aim directly toward tap point
        final double dx = pt.dx - cueBall.x;
        final double dy = pt.dy - cueBall.y;
        if (dx * dx + dy * dy > 1.0) {
          setState(() => _aimAngle = math.atan2(dy, dx));
        }
      },
      onPanStart: (DragStartDetails d) {
        if (!_canHumanAct) return;
        final Offset pt = kivooScreenToTable(d.localPosition, size);
        _lastAimPt = pt;
        if (ballInHand &&
            (pt - Offset(cueBall.x, cueBall.y)).distance <= 7.0) {
          _draggingCueBall = true;
          _pullingCueOnTable = false;
          if (_isValidCuePos(cueBall.x, cueBall.y)) {
            _lastValidCueX = cueBall.x;
            _lastValidCueY = cueBall.y;
          }
        } else {
          _draggingCueBall = false;
          // Check if user grabbed along the cue stick behind the cue ball
          final Offset rel = pt - Offset(cueBall.x, cueBall.y);
          final double backDirX = -math.cos(_aimAngle);
          final double backDirY = -math.sin(_aimAngle);
          final double proj = rel.dx * backDirX + rel.dy * backDirY;
          final double perp = (rel.dx * backDirY - rel.dy * backDirX).abs();
          _pullingCueOnTable = proj > 2.5 && perp < 4.5;
        }
      },
      onPanUpdate: (DragUpdateDetails d) {
        if (!_canHumanAct) return;
        final Offset pt = kivooScreenToTable(d.localPosition, size);
        if (_draggingCueBall && ballInHand) {
          final double maxX = _isBreak
              ? poolHeadStringX - poolBallRadius
              : poolTableWidth - poolBallRadius;
          final double cx = pt.dx.clamp(poolBallRadius, maxX);
          final double cy =
              pt.dy.clamp(poolBallRadius, poolTableHeight - poolBallRadius);
          if (_isValidCuePos(cx, cy)) {
            _lastValidCueX = cx;
            _lastValidCueY = cy;
          }
          final int idx = _balls.indexWhere((b) => b.n == 0);
          if (idx >= 0) {
            setState(() => _balls[idx] = PoolBall(n: 0, x: cx, y: cy));
          }
          return;
        }
        if (_pullingCueOnTable && _lastAimPt != null) {
          final Offset delta = pt - _lastAimPt!;
          final double backDirX = -math.cos(_aimAngle);
          final double backDirY = -math.sin(_aimAngle);
          final double pullDelta = delta.dx * backDirX + delta.dy * backDirY;
          _lastAimPt = pt;
          setState(() {
            _power = (_power + pullDelta / 16.0).clamp(0.0, 1.0);
          });
          return;
        }
        // Smooth angular delta aiming around the cue ball (never jumps wildly)
        if (_lastAimPt != null) {
          final double a1 =
              math.atan2(_lastAimPt!.dy - cueBall.y, _lastAimPt!.dx - cueBall.x);
          final double a2 = math.atan2(pt.dy - cueBall.y, pt.dx - cueBall.x);
          double diff = a2 - a1;
          while (diff > math.pi) diff -= 2 * math.pi;
          while (diff < -math.pi) diff += 2 * math.pi;
          setState(() => _aimAngle += diff * _sensitivity);
        }
        _lastAimPt = pt;
      },
      onPanEnd: (_) {
        if (_pullingCueOnTable) {
          _pullingCueOnTable = false;
          final double p = _power;
          if (p >= 0.06) {
            _shoot(p);
          } else {
            setState(() => _power = 0);
          }
        }
        if (_draggingCueBall &&
            ballInHand &&
            !_isValidCuePos(cueBall.x, cueBall.y)) {
          final int idx = _balls.indexWhere((b) => b.n == 0);
          if (idx >= 0) {
            setState(() => _balls[idx] =
                PoolBall(n: 0, x: _lastValidCueX, y: _lastValidCueY));
          }
        }
        _draggingCueBall = false;
        _lastAimPt = null;
      },
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: CustomPaint(
          painter: KivooPoolTablePainter(
            balls: _balls,
            aimAngle: _aimAngle,
            power: _power,
            showCue: _canHumanAct || _aiThinking || _strikingCue,
            cue: (_turn == 1 && !_isPassNPlay) ? poolCueById('shadow') : cue,
            spin: _spin,
            tableImage: _tableImage,
            guide: guide,
            ballRoll: _ballRoll,
            ballRollVec: _ballRollVec,
            pocketScale: _pocketScale,
            ballInHand: ballInHand,
            placeX: cueBall.x,
            placeY: cueBall.y,
            placeValid: _isValidCuePos(cueBall.x, cueBall.y),
            highlightPocket: _calledPocket,
            showPocketTargets: callTargets,
          ),
        ),
      ),
    );
  }

  Widget _buildPowerBar(double tableHeight) {
    final double h = math.min(tableHeight, 260);
    return GestureDetector(
      onVerticalDragStart: (_) {
        if (!_canHumanAct) return;
        setState(() => _chargingPower = true);
      },
      onVerticalDragUpdate: (DragUpdateDetails d) {
        if (!_canHumanAct || !_chargingPower) return;
        setState(() {
          _power = (_power + d.delta.dy / (h * 0.85)).clamp(0.0, 1.0);
        });
      },
      onVerticalDragEnd: (_) {
        if (!_canHumanAct || !_chargingPower) return;
        final double p = _power;
        if (p >= 0.06) {
          _shoot(p);
        } else {
          setState(() {
            _power = 0;
            _chargingPower = false;
          });
        }
      },
      child: Container(
        width: 44,
        height: h,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: _chargingPower ? _gold : _violet.withValues(alpha: 0.5),
            width: 1.6,
          ),
        ),
        child: Column(
          children: <Widget>[
            const Icon(Icons.bolt_rounded, color: _gold, size: 16),
            const SizedBox(height: 4),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  width: double.infinity,
                  color: Colors.black45,
                  alignment: Alignment.topCenter,
                  child: FractionallySizedBox(
                    heightFactor: _power.clamp(0.02, 1.0),
                    widthFactor: 1.0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: <Color>[
                            const Color(0xFF22C55E),
                            _gold,
                            const Color(0xFFEF4444),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${(_power * 100).round()}%',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAimWheel(double tableHeight) {
    final double h = math.min(tableHeight, 260);
    return GestureDetector(
      onVerticalDragUpdate: (DragUpdateDetails d) {
        if (!_canHumanAct) return;
        setState(() {
          _aimAngle += d.delta.dy * 0.0022 * _sensitivity;
        });
      },
      child: Container(
        width: 44,
        height: h,
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: _cyan.withValues(alpha: 0.5), width: 1.5),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            const Icon(Icons.my_location_rounded, color: _cyan, size: 15),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  for (int i = 0; i < 11; i++)
                    Container(
                      height: 2.5,
                      width: i == 5 ? 24 : 16,
                      decoration: BoxDecoration(
                        color: i == 5 ? _gold : Colors.white24,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
            Text(
              _tr('دقيق', 'AIM'),
              style: const TextStyle(
                color: _cyan,
                fontSize: 9,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBallReturnRail(double tableWidth) {
    return Container(
      width: tableWidth,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xFF1F1638), Color(0xFF0A0714)],
        ),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: _gold.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.circle_outlined,
            color: _gold.withValues(alpha: 0.75),
            size: 14,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _potOrder.length,
              separatorBuilder: (_, _) => const SizedBox(width: 4),
              itemBuilder: (BuildContext context, int i) {
                final int n = _potOrder[i];
                return Center(
                  child: PoolBallDot(
                    number: n,
                    size: 19,
                    empty: false,
                    ringGold: n == 8 || n == 9,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showSpinDialog() {
    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) {
        PoolSpin temp = _spin;
        return StatefulBuilder(
          builder: (BuildContext ctx, StateSetter setLocal) {
            return AlertDialog(
              backgroundColor: _panel,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: _violet),
              ),
              title: Text(
                _tr('تحديد نقطة الضربة (Spin)', 'Cue Ball Spin'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  GestureDetector(
                    onPanUpdate: (DragUpdateDetails d) {
                      const double r = 80;
                      final Offset p = d.localPosition - const Offset(r, r);
                      final double dist = p.distance;
                      final Offset clamped = dist > r - 12
                          ? p / dist * (r - 12)
                          : p;
                      setLocal(() {
                        temp = PoolSpin(
                          x: (clamped.dx / (r - 12)).clamp(-1.0, 1.0),
                          y: (-clamped.dy / (r - 12)).clamp(-1.0, 1.0),
                        );
                      });
                    },
                    child: Container(
                      width: 160,
                      height: 160,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          center: Alignment(-0.3, -0.3),
                          colors: <Color>[Color(0xFFFFFFFF), Color(0xFFD5D3E3)],
                        ),
                        border: Border.all(color: _gold, width: 2),
                      ),
                      child: Stack(
                        children: <Widget>[
                          Center(
                            child: Container(
                              width: 1,
                              height: 130,
                              color: Colors.black12,
                            ),
                          ),
                          Center(
                            child: Container(
                              width: 130,
                              height: 1,
                              color: Colors.black12,
                            ),
                          ),
                          Positioned(
                            left: 80 + temp.x * 68 - 10,
                            top: 80 - temp.y * 68 - 10,
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFFE02B2B),
                                border: Border.all(color: Colors.white, width: 2),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: <Widget>[
                      TextButton(
                        onPressed: () => setLocal(() => temp = const PoolSpin()),
                        child: Text(_tr('إعادة ضبط', 'Reset')),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(backgroundColor: _violet),
                        onPressed: () {
                          setState(() => _spin = temp);
                          Navigator.pop(ctx);
                        },
                        child: Text(
                          _tr('تطبيق', 'Apply'),
                          style: const TextStyle(color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showCueSwitcherSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) {
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                _tr('اختار العصاية', 'Select Cue'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 220,
                child: ListView.separated(
                  itemCount: kPoolCues.take(12).length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, int i) {
                    final PoolCue c = kPoolCues[i];
                    final bool selected = c.id == _cueId;
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: BorderSide(
                          color: selected ? _gold : Colors.white12,
                        ),
                      ),
                      tileColor: selected ? const Color(0xFF28184D) : Colors.black26,
                      leading: Container(
                        width: 48,
                        height: 10,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          gradient: LinearGradient(
                            colors: <Color>[c.shaftTop, c.shaftBottom, c.butt],
                          ),
                        ),
                      ),
                      title: Text(
                        _ar ? c.nameAr : c.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        'Force ${c.force} • Spin ${c.spin} • Aim ${c.aim}',
                        style: const TextStyle(color: Colors.white60, fontSize: 11),
                      ),
                      trailing: selected
                          ? const Icon(Icons.check_circle, color: _gold)
                          : null,
                      onTap: () {
                        setState(() => _cueId = c.id);
                        PoolCueOwnership().equip(c.id);
                        Navigator.pop(ctx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showQuickChatSheet() {
    final List<String> phrases = _ar
        ? <String>['لعب حلو! 👏', 'حظ حلو 🍀', 'أوبس 😅', 'استعد! 🔥', 'شكراً 🤝']
        : <String>['Well played! 👏', 'Good luck! 🍀', 'Oops! 😅', 'Watch this! 🔥', 'Thanks! 🤝'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final String p in phrases)
              ActionChip(
                backgroundColor: const Color(0xFF231643),
                label: Text(p, style: const TextStyle(color: Colors.white)),
                onPressed: () {
                  Navigator.pop(ctx);
                  _showChatBubble(p);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showProfileModal({required int seat}) {
    final bool isMe = seat == 0;
    final PoolCue cue = isMe ? poolCueById(_cueId) : poolCueById('shadow');
    final ProfileState profile = context.read<ProfileCubit>().state;

    Widget statBar(String label, int val, Color color) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 52,
              child: Text(
                label,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: (val / 100.0).clamp(0.05, 1.0),
                  minHeight: 7,
                  backgroundColor: Colors.white12,
                  valueColor: AlwaysStoppedAnimation<Color>(color),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$val',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    }

    showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        backgroundColor: _panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: _violet, width: 1.5),
        ),
        title: Row(
          children: <Widget>[
            CircleAvatar(
              radius: 22,
              backgroundColor: isMe ? _violet : _cyan,
              child: Text(
                _seatName(seat).isEmpty ? 'P' : _seatName(seat)[0].toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontSize: 18,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    _seatName(seat),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 17,
                    ),
                  ),
                  Text(
                    isMe
                        ? _tr('رصيدك: $_coins عملة', 'Coins: $_coins')
                        : _tr('خصم ذكي في كيفو', 'Kivoo Smart Opponent'),
                    style: const TextStyle(color: _gold, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (isMe)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _tr(
                    'المباريات: ${profile.gamesPlayed}  •  الفوز: ${profile.gamesWon}  •  الكور: ${profile.ballsPotted}',
                    'Games: ${profile.gamesPlayed}  •  Won: ${profile.gamesWon}  •  Potted: ${profile.ballsPotted}',
                  ),
                  style: const TextStyle(color: Colors.white70, fontSize: 12.5),
                ),
              ),
            Text(
              '${_tr('العصاية:', 'Equipped Cue:')} ${_ar ? cue.nameAr : cue.name}',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 13.5,
              ),
            ),
            const SizedBox(height: 6),
            statBar('Force', cue.force, _gold),
            statBar('Aim', cue.aim, _cyan),
            statBar('Spin', cue.spin, _violet),
            statBar('Time', cue.time, const Color(0xFF22C55E)),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(_tr('إغلاق', 'Close')),
          ),
        ],
      ),
    );
  }

  void _showMenuSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: _panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (BuildContext ctx) => StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setLocal) => Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                _tr('إعدادات الماتش', 'Match Options'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 10),
              if (!_noGuideMode)
                SwitchListTile(
                  title: Text(
                    _tr('إظهار مسار التصويب', 'Show Aim Guideline'),
                    style: const TextStyle(color: Colors.white),
                  ),
                  value: _showAimGuide,
                  activeThumbColor: _gold,
                  onChanged: (bool v) {
                    setLocal(() {});
                    setState(() => _showAimGuide = v);
                    PoolOptionsService().setAimGuideEnabled(v);
                  },
                ),
              SwitchListTile(
                title: Text(
                  _tr('عجلة التصويب الدقيقة', 'Fine-Aim Wheel'),
                  style: const TextStyle(color: Colors.white),
                ),
                value: _showAimWheel,
                activeThumbColor: _cyan,
                onChanged: (bool v) {
                  setLocal(() {});
                  setState(() => _showAimWheel = v);
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh_rounded, color: _cyan),
                title: Text(
                  _tr('إعادة الماتش', 'Restart Match'),
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(_initMatch);
                },
              ),
              ListTile(
                leading: const Icon(Icons.exit_to_app_rounded, color: Color(0xFFEF4444)),
                title: Text(
                  _tr('خروج للهب', 'Leave to Hub'),
                  style: const TextStyle(color: Color(0xFFEF4444)),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).maybePop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWinLossOverlay() {
    final bool iWon = _winnerSeat == 0;
    return Positioned.fill(
      child: Container(
        color: Colors.black.withValues(alpha: 0.78),
        alignment: Alignment.center,
        child: Container(
          width: 340,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFF2B1754), Color(0xFF120B24)],
            ),
            borderRadius: BorderRadius.circular(26),
            border: Border.all(
              color: iWon ? _gold : _violet,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                iWon ? Icons.emoji_events_rounded : Icons.sentiment_dissatisfied_rounded,
                color: iWon ? _gold : Colors.white70,
                size: 56,
              ),
              const SizedBox(height: 12),
              Text(
                iWon
                    ? _tr('مبروك! كسبت الماتش!', 'Victory!')
                    : _tr('${_seatName(_winnerSeat)} كسب!', '${_seatName(_winnerSeat)} Wins!'),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _endReason == 'nine'
                    ? _tr('نزّلت الكورة 9!', '9-Ball pocketed!')
                    : _tr('انتهت المباراة', 'Match finished'),
                style: const TextStyle(color: Colors.white60, fontSize: 13),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: <Widget>[
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text(_tr('رجوع', 'Hub')),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: _violet),
                    onPressed: () => setState(_initMatch),
                    child: Text(
                      _tr('العب تاني', 'Rematch'),
                      style: const TextStyle(color: Colors.white),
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
