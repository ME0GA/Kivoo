import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Password strength tiers driving the elastic-floor animation.
enum ElasticStrength { empty, weak, medium, strong }

ElasticStrength elasticStrengthOf(String password) {
  if (password.isEmpty) return ElasticStrength.empty;
  final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(password);
  final hasDigit = RegExp(r'[0-9]').hasMatch(password);
  final hasUpper = RegExp(r'[A-Z]').hasMatch(password);
  final hasLower = RegExp(r'[a-z]').hasMatch(password);
  if (password.length >= 14 ||
      (password.length >= 10 && hasSymbol && hasDigit && hasUpper && hasLower)) {
    return ElasticStrength.strong;
  }
  if (password.length >= 6 && hasSymbol) return ElasticStrength.medium;
  return ElasticStrength.weak;
}

enum _Phase { idle, dumping, succeeding }

/// Code XR-style elastic password field: the bottom border is a springy
/// floor the password dots rest on. Weak passwords sag it like a hammock,
/// a weak submit tilts it into a diagonal and dumps the dots out, and a
/// successful sign-in springs the dots up into a green check orb.
class ElasticPasswordField extends StatefulWidget {
  const ElasticPasswordField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.isArabic,
    this.onChanged,
  });

  final TextEditingController controller;
  final String hintText;
  final bool isArabic;
  final ValueChanged<String>? onChanged;

  @override
  State<ElasticPasswordField> createState() => ElasticPasswordFieldState();
}

class ElasticPasswordFieldState extends State<ElasticPasswordField>
    with TickerProviderStateMixin {
  final FocusNode _focus = FocusNode();
  late final AnimationController _phaseCtrl;
  late final AnimationController _springCtrl;
  _Phase _phase = _Phase.idle;
  bool _obscure = true;
  bool _focused = false;
  String _lastChar = '';
  Timer? _lastCharTimer;
  int _prevLength = 0;

  ElasticStrength get strength => elasticStrengthOf(widget.controller.text);

  @override
  void initState() {
    super.initState();
    _phaseCtrl = AnimationController(vsync: this);
    _springCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    _focus.addListener(() {
      if (mounted) setState(() => _focused = _focus.hasFocus);
    });
    widget.controller.addListener(_onText);
    _prevLength = widget.controller.text.length;
  }

  void _onText() {
    final text = widget.controller.text;
    if (text.length > _prevLength && text.isNotEmpty) {
      _lastChar = text.characters.last;
      _lastCharTimer?.cancel();
      _lastCharTimer = Timer(const Duration(milliseconds: 650), () {
        if (mounted) setState(() => _lastChar = '');
      });
      _springCtrl.forward(from: 0);
    }
    _prevLength = text.length;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lastCharTimer?.cancel();
    widget.controller.removeListener(_onText);
    _focus.dispose();
    _phaseCtrl.dispose();
    _springCtrl.dispose();
    super.dispose();
  }

  /// Weak submit: floor tilts into a red diagonal, dots slide out.
  Future<void> playWeakDump() async {
    if (_phase != _Phase.idle) return;
    setState(() => _phase = _Phase.dumping);
    _phaseCtrl.duration = const Duration(milliseconds: 750);
    await _phaseCtrl.forward(from: 0);
    if (!mounted) return;
    setState(() => _phase = _Phase.idle);
    _phaseCtrl.reset();
  }

  /// Auth success: dots spring into an arch, merge into a green orb,
  /// resolve into a check. Capped under a second.
  Future<void> playSuccess() async {
    if (_phase != _Phase.idle) return;
    setState(() => _phase = _Phase.succeeding);
    _phaseCtrl.duration = const Duration(milliseconds: 900);
    await _phaseCtrl.forward(from: 0);
  }

  String get _hint {
    final ar = widget.isArabic;
    switch (strength) {
      case ElasticStrength.empty:
        return ar ? 'اكتب باسورد قوي' : 'Enter a strong password';
      case ElasticStrength.weak:
        return ar
            ? 'ضعيفة — ٦ حروف على الأقل وفيها رمز زي ! أو #'
            : 'Weak — at least 6 characters with a symbol like ! or #';
      case ElasticStrength.medium:
        return ar
            ? 'كويسة — زوّد حروف وأرقام تبقى أقوى'
            : 'Good — add length and digits to make it stronger';
      case ElasticStrength.strong:
        return ar ? 'قوية 💪' : 'Strong 💪';
    }
  }

  Color get _hintColor {
    switch (strength) {
      case ElasticStrength.weak:
        return const Color(0xFFFF6B8A);
      case ElasticStrength.medium:
        return const Color(0xFFFFC531);
      case ElasticStrength.strong:
        return const Color(0xFF4ADE80);
      case ElasticStrength.empty:
        return Colors.white54;
    }
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final hintVisible = _phase == _Phase.idle;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([_phaseCtrl, _springCtrl]),
          builder: (context, _) {
            return Stack(
              children: [
                TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  obscureText: _obscure,
                  obscuringCharacter: ' ',
                  onChanged: widget.onChanged,
                  style: TextStyle(
                    color: _obscure ? Colors.transparent : Colors.white,
                    fontSize: 16,
                  ),
                  cursorColor: const Color(0xFFFFD84D),
                  decoration: InputDecoration(
                    hintText: widget.hintText,
                    hintStyle: const TextStyle(color: Colors.white38, fontSize: 14),
                    filled: true,
                    fillColor: const Color(0xFF232323),
                    contentPadding: const EdgeInsets.fromLTRB(16, 18, 52, 22),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: const Color(0xFFFF8A00),
                      ),
                    ),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                        color: Colors.white54,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                if (_obscure)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _ElasticPainter(
                          count: widget.controller.text.length,
                          strength: strength,
                          focused: _focused,
                          phase: _phase,
                          phaseT: _phaseCtrl.value,
                          springT: _springCtrl.value,
                          lastChar: _lastChar,
                          rtl: rtl,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
          child: hintVisible
              ? Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _hint,
                    style: TextStyle(color: _hintColor, fontSize: 12.5),
                  ),
                )
              : const SizedBox(width: double.infinity, height: 0),
        ),
      ],
    );
  }
}

class _ElasticPainter extends CustomPainter {
  _ElasticPainter({
    required this.count,
    required this.strength,
    required this.focused,
    required this.phase,
    required this.phaseT,
    required this.springT,
    required this.lastChar,
    required this.rtl,
  });

  final int count;
  final ElasticStrength strength;
  final bool focused;
  final _Phase phase;
  final double phaseT;
  final double springT;
  final String lastChar;
  final bool rtl;

  static const _red = Color(0xFFFF4D6D);
  static const _gold = Color(0xFFFFC531);
  static const _green = Color(0xFF4ADE80);

  Color get _floorColor {
    if (phase == _Phase.dumping) return _red;
    if (phase == _Phase.succeeding) return _green;
    switch (strength) {
      case ElasticStrength.weak:
        return _red;
      case ElasticStrength.medium:
        return _gold;
      case ElasticStrength.strong:
        return _green;
      case ElasticStrength.empty:
        return focused ? _gold : Colors.white24;
    }
  }

  double get _sag {
    if (phase != _Phase.idle) return 0;
    switch (strength) {
      case ElasticStrength.weak:
        return 9;
      case ElasticStrength.medium:
        return 5;
      case ElasticStrength.strong:
        return 2;
      case ElasticStrength.empty:
        return 0;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final floorY = size.height - 7;
    final left = 14.0;
    final right = w - 52;
    final dir = rtl ? -1.0 : 1.0;
    final startX = rtl ? right : left;

    // Spring bounce after typing.
    final bounce = math.sin(springT * math.pi * 2) *
        (1 - springT) *
        (strength == ElasticStrength.weak ? 3.0 : 1.5);

    double floorAt(double x) {
      final t = ((x - left) / (right - left)).clamp(0.0, 1.0);
      if (phase == _Phase.dumping) {
        // Diagonal sloping down toward the dump corner.
        final slope = Curves.easeInOut.transform(phaseT) * 16;
        final down = rtl ? (1 - t) : t;
        return floorY - 8 + down * slope;
      }
      if (phase == _Phase.succeeding) {
        final arch = math.sin(t * math.pi) *
            14 *
            Curves.easeOut.transform((phaseT * 2).clamp(0.0, 1.0));
        return floorY - arch;
      }
      return floorY + math.sin(t * math.pi) * (_sag + bounce);
    }

    // Floor line.
    final floorPaint = Paint()
      ..color = _floorColor
      ..strokeWidth = strength == ElasticStrength.weak ? 1.6 : 2.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final path = Path();
    for (var i = 0; i <= 40; i++) {
      final x = left + (right - left) * i / 40;
      final y = floorAt(x);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    // Glow under floor.
    canvas.drawPath(
      path,
      Paint()
        ..color = _floorColor.withValues(alpha: 0.35)
        ..strokeWidth = 6
        ..style = PaintingStyle.stroke
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawPath(path, floorPaint);

    if (count == 0) return;
    final spacing = 13.0;
    final maxDots = ((right - left) / spacing).floor();
    final shown = math.min(count, maxDots);
    final center = Offset(w / 2, size.height / 2);

    if (phase == _Phase.succeeding && phaseT > 0.55) {
      // Converge -> orb -> check.
      final t = ((phaseT - 0.55) / 0.45).clamp(0.0, 1.0);
      if (t < 0.55) {
        final ct = Curves.easeInOut.transform(t / 0.55);
        for (var i = 0; i < shown; i++) {
          final x = startX + dir * i * spacing;
          final from = Offset(x, floorAt(x) - 5);
          final pos = Offset.lerp(from, center, ct)!;
          final r = 4.2 + ct * 3;
          canvas.drawCircle(
            pos,
            r,
            Paint()..color = Color.lerp(Colors.white, _green, ct)!,
          );
        }
        // Elongated blob glow.
        canvas.drawOval(
          Rect.fromCenter(
            center: center,
            width: 30 + ct * 26,
            height: 16 + ct * 14,
          ),
          Paint()
            ..color = _green.withValues(alpha: 0.35 * ct)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
        );
      } else {
        final ct = Curves.elasticOut.transform(((t - 0.55) / 0.45).clamp(0.0, 1.0));
        final r = 17 * ct.clamp(0.0, 1.15);
        canvas.drawCircle(
          center,
          r + 6,
          Paint()
            ..color = _green.withValues(alpha: 0.4)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
        );
        canvas.drawCircle(center, r, Paint()..color = _green);
        final check = Path()
          ..moveTo(center.dx - r * 0.45, center.dy)
          ..lineTo(center.dx - r * 0.12, center.dy + r * 0.38)
          ..lineTo(center.dx + r * 0.5, center.dy - r * 0.4);
        canvas.drawPath(
          check,
          Paint()
            ..color = Colors.white
            ..strokeWidth = 3
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      }
      return;
    }

    for (var i = 0; i < shown; i++) {
      var x = startX + dir * i * spacing;
      var y = floorAt(x) - 5;
      var r = 4.2;
      var alpha = 1.0;
      if (phase == _Phase.dumping) {
        final t = Curves.easeIn.transform(phaseT);
        final cornerX = rtl ? left + 8 : right - 8;
        x = x + (cornerX - x) * t * (0.55 + 0.45 * (i / math.max(1, shown)));
        y = floorAt(x) - 5 + t * 6;
        r = 4.2 * (1 - t * 0.85);
        alpha = 1 - t;
      } else if (phase == _Phase.succeeding) {
        y -= math.sin(phaseT * math.pi) * 6;
      }
      if (r <= 0.3 || alpha <= 0) continue;
      final isLast = i == shown - 1 && lastChar.isNotEmpty && phase == _Phase.idle;
      if (isLast) {
        final tp = TextPainter(
          text: TextSpan(
            text: lastChar,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
              fontFamily: 'Cairo',
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height / 2));
      } else {
        canvas.drawCircle(
          Offset(x, y),
          r,
          Paint()..color = Colors.white.withValues(alpha: alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ElasticPainter old) => true;
}
