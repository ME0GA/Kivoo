import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'pool_online_service.dart';
import 'pool_shell.dart';
import 'pool_wallet.dart';

/// Muse's minigames tab: the scratch card panel and the wheel panel, inside
/// the hub chrome.
///
/// Every number on this screen comes from the server: the wheel's segments,
/// the prize table, the free counts, the paid price, the next reset and the
/// outcome. The screen keeps no counts of its own, so closing it, changing the
/// device clock or editing preferences cannot buy a free play. What the reply
/// says is what is drawn.
class PoolMinigamesHubScreen extends StatefulWidget {
  const PoolMinigamesHubScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.currentLanguage,
    required this.isDarkMode,
    this.service,
    this.clock,
  });

  final String myUid;
  final String myName;
  final String currentLanguage;
  final bool isDarkMode;

  /// The queue/request channel. Null uses the shared instance; a test or a
  /// still passes its own so it can play the server's side.
  final PoolOnlineService? service;

  /// The clock the countdowns read. Null uses the device clock; a test or a
  /// still pins it so the countdown is not a moving part of the picture.
  final DateTime Function()? clock;

  DateTime get _now => (clock ?? DateTime.now).call();

  @override
  State<PoolMinigamesHubScreen> createState() => _PoolMinigamesHubScreenState();
}

class _MinigameWheelSegment {
  const _MinigameWheelSegment({required this.id, required this.coins});
  final String id;
  final int coins;
  bool get isJackpot => id == 'jackpot';
}

class _MinigameServerState {
  const _MinigameServerState({
    required this.wheel,
    required this.freeSpinsLeft,
    required this.bankedSpins,
    required this.freeCardsLeft,
    required this.paidSpinCost,
    required this.paidCardCost,
    required this.nextFreeAt,
    required this.ledgerCoins,
    required this.ledgerCash,
  });

  final List<_MinigameWheelSegment> wheel;
  final int freeSpinsLeft;
  final int bankedSpins;
  final int freeCardsLeft;
  final int paidSpinCost;
  final int paidCardCost;
  final int nextFreeAt;
  final int ledgerCoins;
  final int ledgerCash;

  static _MinigameServerState from(Map<String, dynamic> raw) {
    final List<_MinigameWheelSegment> wheel = <_MinigameWheelSegment>[];
    for (final dynamic seg in (raw['wheel'] as List<dynamic>? ?? <dynamic>[])) {
      if (seg is Map) {
        wheel.add(_MinigameWheelSegment(
          id: '${seg['id'] ?? ''}',
          coins: (seg['coins'] as num?)?.toInt() ?? 0,
        ));
      }
    }
    final Map<String, dynamic> balance =
        Map<String, dynamic>.from(raw['balance'] as Map? ?? const <String, dynamic>{});
    return _MinigameServerState(
      wheel: wheel,
      freeSpinsLeft: (raw['freeSpinsLeft'] as num?)?.toInt() ?? 0,
      bankedSpins: (raw['bankedSpins'] as num?)?.toInt() ?? 0,
      freeCardsLeft: (raw['freeCardsLeft'] as num?)?.toInt() ?? 0,
      paidSpinCost: (raw['paidSpinCost'] as num?)?.toInt() ?? 0,
      paidCardCost: (raw['paidCardCost'] as num?)?.toInt() ?? 0,
      nextFreeAt: (raw['nextFreeAt'] as num?)?.toInt() ?? 0,
      ledgerCoins: (balance['coins'] as num?)?.toInt() ?? 0,
      ledgerCash: (balance['cash'] as num?)?.toInt() ?? 0,
    );
  }
}

class _PoolMinigamesHubScreenState extends State<PoolMinigamesHubScreen>
    with SingleTickerProviderStateMixin {
  static const Color _gold = Color(0xFFF6C453);
  static const Color _violet = Color(0xFF8B5CF6);
  static const Color _plate = Color(0xFF14102A);
  static const Color _edge = Color(0xFF2C2350);

  PoolOnlineService get _service => widget.service ?? PoolOnlineService();

  _MinigameServerState? _state;
  String? _error;
  int _coins = 0;

  // The wheel: the last landed segment, in wheel order, and whether it is
  // waiting for Collect. Both come from the server's reply.
  int? _landedIndex;
  int? _landedCoins;
  bool _spinning = false;

  // The card: the board the server dealt and the prize it says it pays.
  List<String>? _tiles;
  Set<int> _winning = <int>{};
  int? _prizeCoins;

  bool _busy = false;
  late final AnimationController _spinController;

  @override
  void initState() {
    super.initState();
    _spinController = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
    _load();
    _loadCoins();
  }

  @override
  void dispose() {
    _spinController.dispose();
    super.dispose();
  }

  Future<void> _loadCoins() async {
    final int coins = await PoolWalletService().coins();
    if (mounted) setState(() => _coins = coins);
  }

  Future<void> _load() async {
    final Map<String, dynamic> res = await _service.spinState();
    if (!mounted) return;
    final Map<String, dynamic>? data = res['ok'] == true
        ? Map<String, dynamic>.from(res['data'] as Map? ?? const <String, dynamic>{})
        : null;
    setState(() {
      if (data == null) {
        _error = '${res['error'] ?? 'offline'}';
        return;
      }
      _error = null;
      _state = _MinigameServerState.from(data);
    });
  }

  Future<void> _spin({required bool paid}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _landedIndex = null;
      _landedCoins = null;
      _spinning = true;
    });
    final Map<String, dynamic> res = await _service.spin(paid: paid);
    if (!mounted) return;
    final Map<String, dynamic>? data = res['ok'] == true
        ? Map<String, dynamic>.from(res['data'] as Map? ?? const <String, dynamic>{})
        : null;
    if (data == null) {
      setState(() {
        _busy = false;
        _spinning = false;
        _error = '${res['error'] ?? 'offline'}';
      });
      return;
    }
    final Map<String, dynamic> seg =
        Map<String, dynamic>.from(data['segment'] as Map? ?? const <String, dynamic>{});
    final _MinigameServerState next =
        _MinigameServerState.from(Map<String, dynamic>.from(data['state'] as Map? ?? const <String, dynamic>{}));
    final int coins = (seg['coins'] as num?)?.toInt() ?? 0;
    final int index = next.wheel.indexWhere((_MinigameWheelSegment s) => s.id == '${seg['id']}');
    // The server owns the coin balance for these games: it charges the paid
    // spin and credits the prize in the same reply, so the header shows the
    // balance the reply carries. Adding the prize to the local wallet as well
    // would double-credit it and disagree with the server's charge.
    final bool hasBalance = (data['state'] as Map?)?['balance'] is Map;
    await _spinController.forward(from: 0);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _spinning = false;
      _state = next;
      if (hasBalance) _coins = next.ledgerCoins;
      _landedIndex = index >= 0 ? index : null;
      _landedCoins = coins;
    });
  }

  void _collect() {
    setState(() {
      _landedIndex = null;
      _landedCoins = null;
    });
  }

  Future<void> _scratch({required bool paid}) async {
    if (_busy) return;
    setState(() => _busy = true);
    final Map<String, dynamic> res = await _service.scratch(paid: paid);
    if (!mounted) return;
    final Map<String, dynamic>? data = res['ok'] == true
        ? Map<String, dynamic>.from(res['data'] as Map? ?? const <String, dynamic>{})
        : null;
    if (data == null) {
      setState(() {
        _busy = false;
        _error = '${res['error'] ?? 'offline'}';
      });
      return;
    }
    final Map<String, dynamic> prize =
        Map<String, dynamic>.from(data['prize'] as Map? ?? const <String, dynamic>{});
    final int coins = (prize['coins'] as num?)?.toInt() ?? 0;
    // Same rule as the wheel: the reply's balance is the wallet's truth.
    final bool hasBalance = (data['state'] as Map?)?['balance'] is Map;
    final _MinigameServerState next =
        _MinigameServerState.from(Map<String, dynamic>.from(data['state'] as Map? ?? const <String, dynamic>{}));
    if (!mounted) return;
    setState(() {
      _busy = false;
      _tiles = (data['tiles'] as List<dynamic>? ?? <dynamic>[]).map((dynamic e) => '$e').toList();
      // The reply names the tiles that paid. Without that the three slots are
      // a prize line with no winner marked, which reads weaker than the game.
      final List<dynamic> indices = data['winningIndices'] as List<dynamic>? ?? <dynamic>[];
      _winning = indices.map((dynamic e) => (e as num).toInt()).toSet();
      if (_winning.isEmpty && coins > 0) {
        _winning = <int>{for (int i = 0; i < _tiles!.length; i++) i};
      }
      _prizeCoins = coins;
      _state = next;
      if (hasBalance) _coins = next.ledgerCoins;
    });
  }

  String _t(String eg, String en) => widget.currentLanguage == 'English' ? en : eg;

  String _countdown(int nextFreeAtMs) {
    final int nowMs = widget._now.millisecondsSinceEpoch;
    int left = nextFreeAtMs - nowMs;
    if (left < 0) left = 0;
    final int h = left ~/ 3600000;
    final int m = (left % 3600000) ~/ 60000;
    final int s = (left % 60000) ~/ 1000;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(h)}:${two(m)}:${two(s)}';
  }

  String _comma(int n) {
    final String s = n.toString();
    final StringBuffer b = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
      b.write(s[i]);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return PoolScreenShell(
      metrics: PoolMetrics.of(context),
      hubChrome: true,
      hubCoins: _coins,
      dark: widget.isDarkMode,
      title: _t('ألعاب', 'Minigames'),
      onBack: () => Navigator.of(context).maybePop(),
      showBottomBar: true,
      myUid: widget.myUid,
      myName: widget.myName,
      language: widget.currentLanguage,
      child: _state == null ? _loading() : _body(),
    );
  }

  /// The player never sees a raw server code. The reply's error stays in
  /// `_error` for the screen's own logic; the line below is plain copy.
  Widget _loading() {
    final String text;
    if (_error == null) {
      text = _t('بنجهّز الألعاب…', 'Loading the games…');
    } else if (_error == 'timeout') {
      text = _t('السيرفر مش بيرد دلوقتي، جرّب تاني',
          'The server is not answering right now, try again');
    } else {
      text = _t('الألعاب مش متاحة دلوقتي، جرّب تاني بعد شوية',
          'The games are not available right now, try again in a bit');
    }
    return Center(
      child: Text(text, style: const TextStyle(color: Colors.white54, fontSize: 13)),
    );
  }

  Widget _body() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(child: _wheelPanel()),
          const SizedBox(width: 14),
          Expanded(child: _scratchPanel()),
        ],
      ),
    );
  }

  Widget _panel({required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: _plate.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _violet.withValues(alpha: 0.45), width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 6),
          Expanded(child: child),
        ],
      ),
    );
  }

  // ---- the wheel -----------------------------------------------------------

  Widget _wheelPanel() {
    final _MinigameServerState s = _state!;
    final bool collect = _landedCoins != null;
    final bool hasFree = s.freeSpinsLeft > 0 || s.bankedSpins > 0;
    // Only one thing on the panel looks tappable: when the free spin is gone
    // the button itself becomes the paid spin, at the server's price.
    final String button = collect
        ? _t('اجمع الجايزة', 'Collect')
        : hasFree
            ? _t('لفّ العجلة', 'Spin')
            : _t('لفّة بـ ${_comma(s.paidSpinCost)} عملة', 'Spin for ${_comma(s.paidSpinCost)} coins');
    final VoidCallback? onTap = collect
        ? _collect
        : _busy || _spinning
            ? null
            : hasFree
                ? () => _spin(paid: false)
                : () => _spin(paid: true);

    // The wheel gets the panel's height: the counters and the button sit in a
    // column beside it instead of under it, which is what lets it fill.
    return _panel(
      title: _t('عجلة الحظ', 'Wheel of luck'),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: LayoutBuilder(
              builder: (BuildContext context, BoxConstraints c) {
                final double side = math.min(c.maxWidth, c.maxHeight);
                return Center(
                  child: AnimatedBuilder(
                    animation: _spinController,
                    builder: (BuildContext context, Widget? _) {
                      final double turns = _spinController.isAnimating
                          ? Curves.easeOutCubic.transform(_spinController.value) * 3
                          : 0;
                      return SizedBox(
                        width: side,
                        height: side,
                        child: CustomPaint(
                          painter: _WheelPainter(
                            segments: s.wheel,
                            turn: turns,
                            landedIndex: _landedIndex,
                            gold: _gold,
                            violet: _violet,
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 118,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(
                  collect
                      ? _t('كسبت ${_comma(_landedCoins!)} عملة', 'You won ${_comma(_landedCoins!)} coins')
                      : hasFree
                          ? _t('فاضل ${s.freeSpinsLeft + s.bankedSpins} لفّة', '${s.freeSpinsLeft + s.bankedSpins} spins left')
                          : _t('مفيش لفّات مجانية', 'No free spins left'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: collect ? _gold : Colors.white70,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _t('اللفّة الجاية بعد ${_countdown(s.nextFreeAt)}', 'Next spin in ${_countdown(s.nextFreeAt)}'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
                const SizedBox(height: 6),
                _button(button, primary: true, onTap: onTap),
                if (!hasFree && !collect)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      _t('ارجع بكره للفّاتك المجانية', 'Free spins come back tomorrow'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white38, fontSize: 10.5),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- the scratch card ----------------------------------------------------

  Widget _scratchPanel() {
    final _MinigameServerState s = _state!;
    final List<String> tiles = _tiles ?? const <String>[];
    final bool revealed = tiles.isNotEmpty;
    final bool hasCards = s.freeCardsLeft > 0;
    // A tap that spends coins says its price on the button itself, and with no
    // free card left that button is the only tappable thing on the panel.
    final String button = revealed
        ? hasCards
            ? _t('كارت تاني', 'Another card')
            : _t('كارت بـ ${_comma(s.paidCardCost)} عملة', 'Card for ${_comma(s.paidCardCost)} coins')
        : hasCards
            ? _t('امسح الكارت', 'Scratch the card')
            : _t('كارت بـ ${_comma(s.paidCardCost)} عملة', 'Card for ${_comma(s.paidCardCost)} coins');
    final VoidCallback? onTap = _busy
        ? null
        : revealed
            ? () => _scratch(paid: !hasCards)
            : hasCards
                ? () => _scratch(paid: false)
                : () => _scratch(paid: true);

    return _panel(
      title: _t('امسح واكسب', 'Scratch and win'),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Center(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  for (int i = 0; i < 3; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: _slot(
                        revealed && i < tiles.length ? _symbolLabel(tiles[i]) : _t('؟', '?'),
                        revealed: revealed && i < tiles.length,
                        winning: revealed && _winning.contains(i),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Text(
            revealed
                ? _t('كسبت ${_comma(_prizeCoins ?? 0)} عملة', 'You won ${_comma(_prizeCoins ?? 0)} coins')
                : hasCards
                    ? _t('فاضل ${s.freeCardsLeft} كروت', '${s.freeCardsLeft} cards left')
                    : _t('مفيش كروت مجانية', 'No free cards left'),
            style: TextStyle(
              color: revealed ? _gold : Colors.white70,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            _t('الكارت الجاي بعد ${_countdown(s.nextFreeAt)}', 'Next card in ${_countdown(s.nextFreeAt)}'),
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          const SizedBox(height: 5),
          _button(button, primary: true, onTap: onTap),
          if (!hasCards && !revealed)
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Text(
                _t('ارجع بكره للكروت المجانية', 'Free cards come back tomorrow'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white38, fontSize: 10.5),
              ),
            ),
        ],
      ),
    );
  }

  String _symbolLabel(String id) {
    switch (id) {
      case 'coins_100':
        return '100';
      case 'coins_250':
        return '250';
      case 'coins_500':
        return '500';
      case 'coins_1000':
        return '1K';
      case 'free_spin':
        return '+1';
      case 'cash_5':
        return '5💎';
      default:
        return '?';
    }
  }

  Widget _slot(String label, {required bool revealed, bool winning = false}) {
    return Container(
      width: 62,
      height: 78,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: winning ? const Color(0xFF2A1F5E) : (revealed ? _plate : const Color(0xFF1E1840)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: winning ? _gold : (revealed ? Colors.white24 : _edge),
          width: winning ? 2.2 : 1.3,
        ),
        boxShadow: winning
            ? <BoxShadow>[BoxShadow(color: _gold.withValues(alpha: 0.35), blurRadius: 10)]
            : null,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: winning ? _gold : (revealed ? Colors.white54 : Colors.white24),
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          if (winning)
            const Padding(
              padding: EdgeInsets.only(top: 2),
              child: Icon(Icons.check_circle, color: _gold, size: 13),
            ),
        ],
      ),
    );
  }

  Widget _button(String label, {required bool primary, VoidCallback? onTap}) {
    final bool live = onTap != null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 9),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: live ? (primary ? const Color(0xFF2A1F5E) : _plate) : _plate.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: live ? (primary ? _gold : _edge) : _edge.withValues(alpha: 0.6),
            width: 1.4,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: live ? Colors.white : Colors.white24,
            fontSize: 13,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

/// The wheel: the server's segments in order, the jackpot in gold, a pointer
/// at the top and the 8 ball in the middle.
class _WheelPainter extends CustomPainter {
  _WheelPainter({
    required this.segments,
    required this.turn,
    required this.landedIndex,
    required this.gold,
    required this.violet,
  });

  final List<_MinigameWheelSegment> segments;
  final double turn;
  final int? landedIndex;
  final Color gold;
  final Color violet;

  @override
  void paint(Canvas canvas, Size size) {
    final Offset centre = Offset(size.width / 2, size.height / 2);
    // Room for the pointer above the rim.
    final double radius = math.min(size.width, size.height) / 2 - 12;
    final Rect box = Rect.fromCircle(center: centre, radius: radius);
    final int count = segments.isEmpty ? 1 : segments.length;
    final double sweep = (2 * math.pi) / count;
    final double rotation = -math.pi / 2 + turn * 2 * math.pi;

    for (int i = 0; i < count; i++) {
      final bool jackpot = segments.isNotEmpty && segments[i].isJackpot;
      final Paint paint = Paint()
        ..style = PaintingStyle.fill
        ..color = jackpot
            ? gold.withValues(alpha: 0.95)
            : (i.isEven ? violet.withValues(alpha: 0.85) : const Color(0xFF3B2C7A));
      canvas.drawArc(box, rotation + i * sweep, sweep, true, paint);
    }

    // Segment labels, upright, so they read without turning the device.
    for (int i = 0; i < count; i++) {
      if (segments.isEmpty) break;
      final double angle = rotation + i * sweep + sweep / 2;
      final Offset at = centre + Offset(math.cos(angle), math.sin(angle)) * (radius * 0.74);
      final TextPainter tp = TextPainter(
        text: TextSpan(
          text: segments[i].isJackpot ? 'جاكبوت' : _short(segments[i].coins),
          style: TextStyle(
            fontFamily: 'Cairo',
            color: segments[i].isJackpot ? const Color(0xFF2A1F5E) : Colors.white,
            fontSize: segments[i].isJackpot ? 12 : 13,
            fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }

    // Rim.
    canvas.drawCircle(
      centre,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..color = gold.withValues(alpha: 0.8),
    );

    // The pointer at the top, pointing into the wheel.
    // Muse's pointer: a gold triangle sitting above the wheel, pointing down
    // into it, clear of the segments so nothing is drawn under it.
    final Path pointer = Path()
      ..moveTo(centre.dx, centre.dy - radius + 4)
      ..lineTo(centre.dx - 8, centre.dy - radius - 10)
      ..lineTo(centre.dx + 8, centre.dy - radius - 10)
      ..close();
    canvas.drawPath(pointer, Paint()..color = gold);
    canvas.drawPath(
      pointer,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = const Color(0xFF7A5A12),
    );

    // The 8 ball in the middle.
    canvas.drawCircle(centre, radius * 0.30, Paint()..color = const Color(0xFF0B0817));
    canvas.drawCircle(
      centre,
      radius * 0.30,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = gold.withValues(alpha: 0.7),
    );
    canvas.drawCircle(centre, radius * 0.13, Paint()..color = Colors.white);
    final TextPainter eight = TextPainter(
      text: const TextSpan(
        text: '8',
        style: TextStyle(color: Color(0xFF0B0817), fontSize: 13, fontWeight: FontWeight.w900),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    eight.paint(canvas, centre - Offset(eight.width / 2, eight.height / 2));
  }

  static String _short(int coins) {
    if (coins >= 1000) return '${coins ~/ 1000}K';
    return '$coins';
  }

  @override
  bool shouldRepaint(_WheelPainter old) =>
      old.turn != turn || old.landedIndex != landedIndex || old.segments != segments;
}
