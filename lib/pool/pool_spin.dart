import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app_theme.dart';
import '../services/sound_manager.dart';
import '../widgets/app_banner.dart';
import 'pool_streaks.dart';
import 'pool_vip.dart';
import 'pool_wallet.dart';

/// Spin & Win (audit items 3 + 15, video 1 [10:18–10:22], video 2
/// [03:00–03:12]).
///
/// One FREE spin per day, plus banked free spins won from the wheel or
/// from Scratch & Win, plus the Golden Spin (premium — costs pool cash).
/// The wheel lands on a segment; the result popup shows the reward and
/// the VIP multiplier exactly like the video ("250 × 1.1 VIP = 275"),
/// and Collect grants it. Rewards: coins (VIP-multiplied), cash, or
/// extra free spins.
///
/// The spin is consumed when the wheel is spun, the reward is granted
/// only on Collect — the result dialog cannot be dismissed any other
/// way, so a reward can never be lost between spin and Collect.
///
/// Local only (SharedPreferences + the local pool wallet).
enum PoolSpinKind { coins, cash, freeSpin }

class PoolSpinSegment {
  const PoolSpinSegment({
    required this.label,
    required this.kind,
    required this.amount,
    required this.color,
  });

  /// Short label drawn on the wheel, e.g. "250 🪙".
  final String label;
  final PoolSpinKind kind;

  /// Coins / cash / free spins this segment pays.
  final int amount;
  final Color color;
}

/// The 8 wheel segments (Kivoo's own values — the video's exact
/// segments were partly obscured by the win burst, so these are ours).
const List<PoolSpinSegment> kPoolSpinSegments = <PoolSpinSegment>[
  PoolSpinSegment(
    label: '100 🪙',
    kind: PoolSpinKind.coins,
    amount: 100,
    color: Color(0xFF14B8A6),
  ),
  PoolSpinSegment(
    label: '250 🪙',
    kind: PoolSpinKind.coins,
    amount: 250,
    color: Color(0xFF8B5CF6),
  ),
  PoolSpinSegment(
    label: '500 🪙',
    kind: PoolSpinKind.coins,
    amount: 500,
    color: Color(0xFFF6C453),
  ),
  PoolSpinSegment(
    label: '10 💎',
    kind: PoolSpinKind.cash,
    amount: 10,
    color: Color(0xFF38BDF8),
  ),
  PoolSpinSegment(
    label: '1000 🪙',
    kind: PoolSpinKind.coins,
    amount: 1000,
    color: Color(0xFFEC4899),
  ),
  PoolSpinSegment(
    label: '+1 🎡',
    kind: PoolSpinKind.freeSpin,
    amount: 1,
    color: Color(0xFF22C55E),
  ),
  PoolSpinSegment(
    label: '2000 🪙',
    kind: PoolSpinKind.coins,
    amount: 2000,
    color: Color(0xFFF97316),
  ),
  PoolSpinSegment(
    label: '5 💎',
    kind: PoolSpinKind.cash,
    amount: 5,
    color: Color(0xFF0EA5E9),
  ),
];

/// What one spin landed on. [coins] is already VIP-multiplied;
/// [baseCoins] is the segment's raw value (for the "250 × 1.1 = 275"
/// breakdown). Nothing is granted until [PoolSpinService.collect].
class PoolSpinResult {
  const PoolSpinResult({
    required this.segmentIndex,
    required this.baseCoins,
    required this.coins,
    required this.cash,
    required this.freeSpins,
    required this.isGolden,
    required this.multiplier,
  });

  final int segmentIndex;
  final int baseCoins;
  final int coins;
  final int cash;
  final int freeSpins;
  final bool isGolden;
  final double multiplier;

  String get segmentLabel => kPoolSpinSegments[segmentIndex].label;

  /// "250 × 1.1 VIP = 275 🪙" when VIP multiplies, else "250 🪙".
  String get displayLabel {
    if (coins > 0 && multiplier > 1.0) {
      final mult = multiplier == multiplier.roundToDouble()
          ? multiplier.toStringAsFixed(0)
          : multiplier.toStringAsFixed(1);
      return '$baseCoins × $mult VIP = $coins 🪙';
    }
    if (coins > 0) return '$coins 🪙';
    if (cash > 0) return '$cash 💎';
    return '+$freeSpins 🎡 ${freeSpins == 1 ? 'free spin' : 'free spins'}';
  }
}

class PoolSpinService {
  /// Cash price of one Golden Spin (Kivoo's own price).
  static const int goldenSpinCostCash = 20;

  /// Date the daily free spin was last used, `yyyy-MM-dd`.
  static const String freeSpinDateKey = 'pool_spin_free_date';

  /// Banked extra free spins (won from the wheel / Scratch & Win).
  static const String bankedSpinsKey = 'pool_spin_banked';

  static const int freeSpinsPerDay = 1;

  static Future<bool> freeSpinAvailable() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(freeSpinDateKey) !=
        PoolStreaks.dayKeyFor(DateTime.now());
  }

  static Future<int> bankedSpins() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt(bankedSpinsKey) ?? 0;
  }

  /// Free spins left right now: today's free spin (if unused) + banked.
  static Future<int> spinsLeftToday() async =>
      (await freeSpinAvailable() ? freeSpinsPerDay : 0) +
      await bankedSpins();

  /// Banks extra free spins (won from the wheel or Scratch & Win).
  static Future<void> addBankedSpins(int amount) async {
    if (amount <= 0) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      bankedSpinsKey,
      (prefs.getInt(bankedSpinsKey) ?? 0) + amount,
    );
  }

  /// Grants [n] free spins (Trophy Road / Pool Pass call this — the
  /// contract name; banks them via [addBankedSpins]).
  static Future<void> grantFreeSpins(int n) => addBankedSpins(n);

  /// Spins with the daily free spin (or a banked one). Consumes the
  /// spin and returns the landed result — nothing is granted until
  /// [collect]. Throws [StateError] when no free spin is left today.
  static Future<PoolSpinResult> spinFree({int? forcedSegment}) =>
      _spin(golden: false, forcedSegment: forcedSegment);

  /// Spins a Golden Spin: costs [goldenSpinCostCash] cash. Throws
  /// [StateError] when the cash balance is too low.
  static Future<PoolSpinResult> spinGolden({int? forcedSegment}) =>
      _spin(golden: true, forcedSegment: forcedSegment);

  /// Grants the landed reward into the wallet (coins / cash / banked
  /// free spins). Call exactly once, from the result dialog's Collect.
  static Future<void> collect(PoolSpinResult result) async {
    if (result.coins > 0) {
      await PoolWalletService().addCoins(result.coins);
    }
    if (result.cash > 0) {
      await PoolWalletService().addCash(result.cash);
    }
    if (result.freeSpins > 0) {
      await addBankedSpins(result.freeSpins);
    }
  }

  static Future<PoolSpinResult> _spin({
    required bool golden,
    int? forcedSegment,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (golden) {
      final paid =
          await PoolWalletService().spendCash(goldenSpinCostCash);
      if (!paid) {
        throw StateError('Not enough cash for a Golden Spin');
      }
    } else {
      final today = PoolStreaks.dayKeyFor(DateTime.now());
      if (prefs.getString(freeSpinDateKey) != today) {
        await prefs.setString(freeSpinDateKey, today);
      } else {
        final banked = prefs.getInt(bankedSpinsKey) ?? 0;
        if (banked <= 0) {
          throw StateError('No free spins left today');
        }
        await prefs.setInt(bankedSpinsKey, banked - 1);
      }
    }
    final index = forcedSegment ??
        math.Random().nextInt(kPoolSpinSegments.length);
    final segment =
        kPoolSpinSegments[index % kPoolSpinSegments.length];
    final multiplier = PoolVip.vipMultiplier;
    final coins = segment.kind == PoolSpinKind.coins
        ? (segment.amount * multiplier).round()
        : 0;
    return PoolSpinResult(
      segmentIndex: index % kPoolSpinSegments.length,
      baseCoins:
          segment.kind == PoolSpinKind.coins ? segment.amount : 0,
      coins: coins,
      cash: segment.kind == PoolSpinKind.cash ? segment.amount : 0,
      freeSpins:
          segment.kind == PoolSpinKind.freeSpin ? segment.amount : 0,
      isGolden: golden,
      multiplier: multiplier,
    );
  }
}

/// The Spin & Win wheel: an 8-segment wheel drawn in code (no art
/// assets), a pointer at the top, a free-spin button and a Golden Spin
/// button. Spinning animates ~3.5s and lands exactly on the segment
/// the service drew, then shows the result dialog with Collect.
class PoolSpinWheel extends StatefulWidget {
  const PoolSpinWheel({
    super.key,
    required this.dark,
    required this.language,
    this.onChanged,
  });

  final bool dark;
  final String language;

  /// Called after a reward is collected (so the host can refresh
  /// balances / badges).
  final VoidCallback? onChanged;

  /// Wheel math, pure and unit-tested (see pool_gap_hub_test.dart):
  /// the rotation that lands [segment] under the top pointer, spinning
  /// forward from [current] with 5 full turns first.
  static double rotationToLand({
    required double current,
    required int segment,
  }) {
    const twoPi = 2 * math.pi;
    final seg = twoPi / kPoolSpinSegments.length;
    // Segment i's centre sits at -pi/2 + i*seg + seg/2 (wheel coords);
    // it is under the top pointer when rotation == -(i*seg + seg/2).
    final target = (-(segment * seg + seg / 2)) % twoPi;
    final delta = (target - current) % twoPi;
    return current + 5 * twoPi + delta;
  }

  /// Which segment sits under the top pointer for a given [rotation].
  static int segmentAtTop(double rotation) {
    const twoPi = 2 * math.pi;
    final seg = twoPi / kPoolSpinSegments.length;
    var w = (-math.pi / 2 - rotation) % twoPi;
    if (w >= 3 * math.pi / 2) w -= twoPi; // into [-pi/2, 3pi/2)
    return ((w + math.pi / 2) / seg).floor() % kPoolSpinSegments.length;
  }

  @override
  State<PoolSpinWheel> createState() => _PoolSpinWheelState();
}

class _PoolSpinWheelState extends State<PoolSpinWheel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3500),
  );

  double _rotation = 0;
  bool _spinning = false;
  int _spinsLeft = 0;
  int _cash = 0;
  PoolSpinResult? _pendingResult;
  bool _collected = false;

  String _tr(String eg, String sa, String en) =>
      widget.language == 'English'
          ? en
          : widget.language == 'العربية (السعودية)'
              ? sa
              : eg;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    // A spin was consumed but its reward never collected (screen left
    // mid-spin): grant it rather than losing it.
    if (_pendingResult != null && !_collected) {
      unawaited(PoolSpinService.collect(_pendingResult!));
    }
    _controller.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final left = await PoolSpinService.spinsLeftToday();
    final cash = await PoolWalletService().cash();
    if (!mounted) return;
    setState(() {
      _spinsLeft = left;
      _cash = cash;
    });
  }

  Future<void> _spin({required bool golden}) async {
    if (_spinning) return;
    SoundManager.playClick();
    PoolSpinResult result;
    try {
      result = golden
          ? await PoolSpinService.spinGolden()
          : await PoolSpinService.spinFree();
    } on StateError catch (e) {
      if (!mounted) return;
      AppBanner.show(context, e.message, type: AppBannerType.warning);
      return;
    }
    if (!mounted) return;
    setState(() {
      _spinning = true;
      _pendingResult = result;
      _collected = false;
    });
    final target = PoolSpinWheel.rotationToLand(
      current: _rotation,
      segment: result.segmentIndex,
    );
    final tween = Tween<double>(begin: _rotation, end: target);
    final animation = tween.animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
    animation.addListener(() {
      if (mounted) setState(() => _rotation = animation.value);
    });
    _controller.reset();
    try {
      await _controller.forward();
    } catch (_) {
      // Screen left mid-spin: the controller was disposed. The
      // pending result is collected in dispose(), so nothing is lost.
      return;
    }
    if (!mounted) return;
    setState(() {
      _rotation = target;
      _spinning = false;
    });
    await _showResult(result);
  }

  Future<void> _showResult(PoolSpinResult result) async {
    final dark = widget.dark;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: dark ? const Color(0xFF14102A) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            result.isGolden
                ? _tr('لفّة ذهبية! ✨', 'لفّة ذهبية! ✨', 'Golden Spin! ✨')
                : _tr('مبروك! 🎡', 'مبروك! 🎡', 'You won! 🎡'),
            textAlign: TextAlign.center,
            style: TextStyle(color: ink, fontWeight: FontWeight.w900),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                result.segmentLabel,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 34),
              ),
              const SizedBox(height: 8),
              Text(
                result.displayLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ink,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (result.multiplier > 1.0 && result.coins > 0) ...[
                const SizedBox(height: 4),
                Text(
                  _tr(
                    'مضاعف الـ VIP شغال 🎖️',
                    'مضاعف VIP مفعّل 🎖️',
                    'VIP multiplier applied 🎖️',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () async {
                await PoolSpinService.collect(result);
                _collected = true;
                _pendingResult = null;
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                await _refresh();
                widget.onChanged?.call();
              },
              style: FilledButton.styleFrom(
                backgroundColor: KivooTheme.goldCoin,
                foregroundColor: const Color(0xFF201600),
              ),
              child: Text(
                _tr('استلم', 'استلم', 'Collect'),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dark = widget.dark;
    final ink = KivooTheme.ink(dark);
    final muted = KivooTheme.mutedFor(dark);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          _tr(
            'لفّات مجانية النهاردة: $_spinsLeft',
            'لفّات مجانية اليوم: $_spinsLeft',
            'Free spins left today: $_spinsLeft',
          ),
          style: TextStyle(
            color: ink,
            fontSize: 14,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 14),
        SizedBox(
          width: 280,
          height: 280,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Transform.rotate(
                angle: _rotation,
                child: CustomPaint(
                  size: const Size(280, 280),
                  painter: _PoolWheelPainter(),
                ),
              ),
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dark ? const Color(0xFF14102A) : Colors.white,
                  border: Border.all(
                    color: KivooTheme.goldCoin,
                    width: 3,
                  ),
                  boxShadow: KivooTheme.glow(
                    KivooTheme.goldCoin,
                    alpha: 0.4,
                    blur: 14,
                  ),
                ),
                alignment: Alignment.center,
                child: const Text('🎡', style: TextStyle(fontSize: 28)),
              ),
              const Positioned(
                top: -6,
                child: Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 44,
                  color: KivooTheme.goldCoin,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: FilledButton.icon(
            onPressed: _spinning || _spinsLeft <= 0
                ? null
                : () => _spin(golden: false),
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFF22C55E),
              foregroundColor: Colors.white,
              disabledBackgroundColor:
                  Colors.white.withValues(alpha: 0.08),
            ),
            icon: const Icon(Icons.casino_rounded),
            label: Text(
              _spinsLeft > 0
                  ? _tr('لفّة مجانية', 'لفّة مجانية', 'Free Spin')
                  : _tr(
                      'خلصت اللفّات المجانية — تعال بكرة',
                      'انتهت اللفّات المجانية — عُد غدًا',
                      'No free spins left — come back tomorrow',
                    ),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 50,
          child: OutlinedButton.icon(
            onPressed: _spinning || _cash < PoolSpinService.goldenSpinCostCash
                ? null
                : () => _spin(golden: true),
            style: OutlinedButton.styleFrom(
              foregroundColor: KivooTheme.goldCoin,
              side: BorderSide(
                color: KivooTheme.goldCoin.withValues(alpha: 0.6),
                width: 2,
              ),
            ),
            icon: const Text('✨', style: TextStyle(fontSize: 18)),
            label: Text(
              _tr(
                'لفّة ذهبية — ${PoolSpinService.goldenSpinCostCash} 💎',
                'لفّة ذهبية — ${PoolSpinService.goldenSpinCostCash} 💎',
                'Golden Spin — ${PoolSpinService.goldenSpinCostCash} 💎',
              ),
              style: const TextStyle(fontWeight: FontWeight.w900),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _tr(
            'اللفّة المجانية بتتجدد كل يوم — واللفّة الذهبية بفلوس الكاش.',
            'اللفّة المجانية تتجدد كل يوم — واللفّة الذهبية بكاش اللعبة.',
            'The free spin renews every day — the Golden Spin costs cash.',
          ),
          textAlign: TextAlign.center,
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    );
  }
}

/// The 8 wheel wedges + their labels, drawn in code.
class _PoolWheelPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    final seg = 2 * math.pi / kPoolSpinSegments.length;
    for (var i = 0; i < kPoolSpinSegments.length; i++) {
      final segment = kPoolSpinSegments[i];
      final start = -math.pi / 2 + i * seg;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        start,
        seg,
        true,
        Paint()..color = segment.color,
      );
      // Label, upright along the wedge's middle radius.
      final mid = start + seg / 2;
      final labelOffset = Offset(
        center.dx + math.cos(mid) * radius * 0.62,
        center.dy + math.sin(mid) * radius * 0.62,
      );
      final painter = TextPainter(
        text: TextSpan(
          text: segment.label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      canvas.save();
      canvas.translate(labelOffset.dx, labelOffset.dy);
      canvas.rotate(mid + math.pi / 2);
      painter.paint(
        canvas,
        Offset(-painter.width / 2, -painter.height / 2),
      );
      canvas.restore();
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.25)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
