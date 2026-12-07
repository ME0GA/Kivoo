"""Kivoo pool — pass 3: cue stick look + drag-to-power gap.

Idempotent: every edit checks for its own output first and skips if it
is already there. Run from the repo root:  python3 pool_patch3.py .
"""
import sys

ROOT = sys.argv[1] if len(sys.argv) > 1 else '.'
REPORT = []


def load(rel):
    with open(f'{ROOT}/{rel}', encoding='utf-8') as f:
        return f.read()


def save(rel, s):
    with open(f'{ROOT}/{rel}', 'w', encoding='utf-8') as f:
        f.write(s)


def sub(rel, s, old, new, tag):
    if old in s:
        REPORT.append(f'{rel}: {tag}')
        return s.replace(old, new, 1)
    if new.split('\n')[0] in s:
        REPORT.append(f'{rel}: skip (already applied) {tag}')
        return s
    REPORT.append(f'{rel}: MISS {tag}')
    return s


def replace_between(rel, s, start, end, new, tag):
    i = s.find(start)
    if i < 0:
        REPORT.append(f'{rel}: MISS start {tag}')
        return s
    j = s.find(end, i)
    if j < 0:
        REPORT.append(f'{rel}: MISS end {tag}')
        return s
    REPORT.append(f'{rel}: {tag}')
    return s[:i] + new + s[j:]


# ------------------------------------------------------------------ table view
VIEW = 'lib/pool/pool_table_view.dart'
v = load(VIEW)

# 1. pull-back gap = power, full-length cue
v = sub(VIEW, v,
        """    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // The stick sits behind the cue ball, pulled back with power.
    final pull = (2 + power * 10) * s;
    final stickLen = 58 * s;""",
        """    final dir = Offset(math.cos(aimAngle), math.sin(aimAngle));
    // Pull-back: the GAP between the tip and the ball is the power. It
    // is measured in table units, so it reads the same at every screen
    // size, and it opens from 0.5 to 15 units (about 0.4 to 13 ball
    // widths) as the drag grows — a visible distance, not a slider.
    final gap = pulling ? (0.5 + power * 14.5) : 0.9;
    final pull = gap * s;
    // A full-length cue: the butt overhangs the table and runs off the
    // edge of the screen like the reference's stick, never a stub
    // floating near the ball.
    final stickLen = 60 * s;""",
        'pull-back gap')

# 2. the cue ball disc while aiming
v = sub(VIEW, v,
        """      if (guide != null) _drawAimGuide(canvas, size, cue);
      if (showCueStick) _drawCueStick(canvas, size, cue);""",
        """      if (guide != null) _drawAimGuide(canvas, size, cue);
      if (showCueStick) {
        _drawCueBallDisc(canvas, size, cue);
        _drawCueStick(canvas, size, cue);
      }""",
        'disc call')

# 3. the disc painter, inserted before the aim guide
if 'void _drawCueBallDisc(' in v:
    REPORT.append(f'{VIEW}: skip (already applied) disc painter')
else:
    v = sub(VIEW, v,
            """  void _drawAimGuide(Canvas canvas, Size size, PoolBall cue) {""",
            """  /// The pale disc the reference lays on the cue ball while aiming: a
  /// translucent white wash plus a thin ring, so the cue ball and the
  /// aim point read at a glance over the cloth.
  void _drawCueBallDisc(Canvas canvas, Size size, PoolBall cue) {
    final s = _scale(size);
    final c = _toPx(size, cue.x, cue.y);
    final r = _r(size) * 1.55;
    canvas.drawCircle(
      c,
      r,
      Paint()..color = Colors.white.withValues(alpha: 0.16),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 0.16 * s)
        ..color = Colors.white.withValues(alpha: 0.5),
    );
  }

  void _drawAimGuide(Canvas canvas, Size size, PoolBall cue) {""",
            'disc painter')

# 4. the wooden cue, rebuilt: real proportions, wrap, gloss, heavy butt
NEW_WOOD = '''  void _drawWoodCueStick(
    Canvas canvas,
    Offset tipPoint,
    Offset buttPoint,
    Offset dir,
    double s,
  ) {
    final perp = Offset(-dir.dy, dir.dx);
    final total = (buttPoint - tipPoint).distance;
    if (total <= 0) return;
    // Proportions of a real cue: short tip, brass ferrule, the long
    // maple shaft, a wrapped handle, then the heavy butt.
    final tipEnd = tipPoint - dir * (total * 0.028);
    final ferruleEnd = tipEnd - dir * (total * 0.050);
    final shaftEnd = ferruleEnd - dir * (total * 0.470);
    final wrapEnd = shaftEnd - dir * (total * 0.105);
    final shaftTop = this.cue?.shaftTop ?? const Color(0xFFF0E2C4);
    final shaftBottom = this.cue?.shaftBottom ?? const Color(0xFFC9A97E);
    final buttColor = this.cue?.butt ?? const Color(0xFF5D4037);

    // Blue tip, with a darker rounded striking face.
    _drawCueSegment(
      canvas,
      tipPoint,
      tipEnd,
      0.58 * s,
      0.64 * s,
      perp,
      const Color(0xFF1E88E5),
      const Color(0xFF1565C0),
      hiAlpha: 0.45,
    );
    canvas.drawCircle(
      tipPoint,
      0.32 * s,
      Paint()..color = const Color(0xFF0D47A1),
    );

    // Brass ferrule, visibly wider than the tip.
    _drawCueSegment(
      canvas,
      tipEnd,
      ferruleEnd,
      0.64 * s,
      0.74 * s,
      perp,
      const Color(0xFFF2D67C),
      const Color(0xFFC9A227),
      hiAlpha: 0.6,
    );
    canvas.drawLine(
      ferruleEnd + perp * 0.38 * s,
      ferruleEnd - perp * 0.38 * s,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..strokeWidth = math.max(1, 0.26 * s),
    );

    // Long maple shaft: 3D body, wood grain, gloss along the top edge.
    _drawCueSegment(
      canvas,
      ferruleEnd,
      shaftEnd,
      0.74 * s,
      1.02 * s,
      perp,
      shaftTop,
      shaftBottom,
      hiAlpha: 0.5,
    );
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, 0.30, 0.10 * s, const Color(0xFF8D6E63).withValues(alpha: 0.28), 0.30 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, -0.32, -0.08 * s, const Color(0xFF8D6E63).withValues(alpha: 0.20), 0.26 * s);
    _drawCueGrain(canvas, ferruleEnd, shaftEnd, 0.74 * s, 1.02 * s,
        perp, 0.36, 0.0, Colors.white.withValues(alpha: 0.16), 0.22 * s);

    // Wrapped handle: dark blue leather with pale cross bands.
    _drawCueSegment(
      canvas,
      shaftEnd,
      wrapEnd,
      1.02 * s,
      1.14 * s,
      perp,
      const Color(0xFF2A3E74),
      const Color(0xFF16224A),
      hiAlpha: 0.30,
    );
    for (var i = 0; i < 9; i++) {
      final t = (i + 0.5) / 9;
      final c = Offset.lerp(shaftEnd, wrapEnd, t)!;
      final w = (1.02 + (1.14 - 1.02) * t) * s;
      canvas.drawLine(
        c + perp * (w * 0.34),
        c - perp * (w * 0.34),
        Paint()
          ..color = const Color(0xFFBFD0F0).withValues(alpha: 0.5)
          ..strokeWidth = math.max(1, 0.09 * s),
      );
    }
    canvas.drawLine(
      shaftEnd + perp * 0.55 * s,
      shaftEnd - perp * 0.55 * s,
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.85)
        ..strokeWidth = math.max(1.2, 0.26 * s),
    );

    // Heavy butt: dark wood, three gold inlay rings.
    _drawCueSegment(
      canvas,
      wrapEnd,
      buttPoint,
      1.14 * s,
      1.34 * s,
      perp,
      buttColor,
      _darken(buttColor, 0.22),
      hiAlpha: 0.35,
    );
    for (final f in <double>[0.18, 0.52, 0.86]) {
      final c = Offset.lerp(wrapEnd, buttPoint, f)!;
      final w = (1.14 + (1.34 - 1.14) * f) * s;
      canvas.drawLine(
        c + perp * (w * 0.5 + 0.04 * s),
        c - perp * (w * 0.5 + 0.04 * s),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.5)
          ..strokeWidth = math.max(1.5, 0.5 * s),
      );
      canvas.drawLine(
        c + perp * (w * 0.5),
        c - perp * (w * 0.5),
        Paint()
          ..color = const Color(0xFFFFD54F)
          ..strokeWidth = math.max(1.5, 0.34 * s),
      );
    }

    // Butt cap: near-black end with a gold edge line.
    final capStart = buttPoint + dir * (total * 0.055);
    _drawCueQuad(
      canvas,
      capStart,
      buttPoint,
      1.32 * s,
      1.36 * s,
      perp,
      0,
      0,
      Paint()..color = const Color(0xFF1A1210),
    );
    canvas.drawLine(
      capStart + perp * 0.68 * s,
      capStart - perp * 0.68 * s,
      Paint()
        ..color = const Color(0xFFFFD54F).withValues(alpha: 0.8)
        ..strokeWidth = math.max(1, 0.26 * s),
    );
  }

'''
v = replace_between(
    VIEW, v,
    '  void _drawWoodCueStick(',
    '  /// A glowing line: a wide soft pass underneath',
    NEW_WOOD,
    'wood cue rebuild',
)

save(VIEW, v)

# ------------------------------------------------------------------ local game screen
SCREEN = 'lib/pool/pool_local_game_screen.dart'
g = load(SCREEN)

# 5. the readout reads in P, like the reference (48P), not a percentage
before = g.count(".round()}%'")
g = g.replace(".round()}%'", ".round()}P'")
if before:
    REPORT.append(f'{SCREEN}: power readout P ({before})')
else:
    REPORT.append(f'{SCREEN}: power readout already P or MISS')

save(SCREEN, g)

print('\n'.join(REPORT))
