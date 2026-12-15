#!/usr/bin/env python3
"""Generate Kivoo's pool gameplay art deterministically.

Outputs:
  assets/pool/ball3d_0.png ... ball3d_15.png
      1024x512 equirectangular sphere textures for shaders/pool_ball3d.frag.
  assets/pool/table.png
      Table texture authored at 20 px per table unit over the 109x59
      view box (cloth x/y 90..2090 / 90..1090 px at authoring size),
      shipped at 1744x944; pocket centres keep their exact fractions
      of the box, so they land on their physics centres.

The art is code-drawn (no copied game assets): Kivoo's Neon World
table - deeper violet cloth with a diamond weave and orbit
motif, glossy black-violet rails with purple sheen and gold trim,
and real cut-in pockets with plates, rims, bowls and cushion jaws.
"""

from __future__ import annotations

import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[1]
POOL = ROOT / "assets" / "pool"

BALL_COLORS = {
    1: (246, 201, 14),
    2: (36, 86, 200),
    3: (217, 35, 35),
    4: (109, 40, 184),
    5: (249, 115, 22),
    6: (21, 153, 71),
    7: (127, 29, 29),
    8: (17, 19, 24),
    9: (246, 201, 14),
    10: (36, 86, 200),
    11: (217, 35, 35),
    12: (109, 40, 184),
    13: (249, 115, 22),
    14: (21, 153, 71),
    15: (127, 29, 29),
}
BALL_WHITE = (248, 245, 238)


def font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont:
    candidates = [
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else
        "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf" if bold else
        "/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf",
    ]
    for candidate in candidates:
        if Path(candidate).exists():
            return ImageFont.truetype(candidate, size)
    return ImageFont.load_default()


def draw_number_disc(draw: ImageDraw.ImageDraw, cx: float, cy: float, n: int) -> None:
    r = 88
    draw.ellipse((cx - r, cy - r, cx + r, cy + r), fill=BALL_WHITE)
    # A hairline edge keeps the disc readable on the white stripe balls.
    draw.ellipse(
        (cx - r, cy - r, cx + r, cy + r),
        outline=(210, 205, 195),
        width=3,
    )
    f = font(104 if n < 10 else 88)
    text = str(n)
    box = draw.textbbox((0, 0), text, font=f)
    tw = box[2] - box[0]
    th = box[3] - box[1]
    draw.text(
        (cx - tw / 2 - box[0], cy - th / 2 - box[1] - 3),
        text,
        font=f,
        fill=(18, 20, 26),
    )
    if n in (6, 9):
        # Real balls underline 6 and 9 so the pair cannot be confused
        # when the number has rolled upside down.
        y = cy + th / 2 + 13
        draw.line((cx - tw / 2, y, cx + tw / 2, y), fill=(18, 20, 26), width=7)


def make_ball_texture(n: int) -> Image.Image:
    w, h = 1024, 512
    if n == 0:
        img = Image.new("RGB", (w, h), (250, 248, 242))
        draw = ImageDraw.Draw(img, "RGBA")
        # Subtle training-ball markings: enough surface detail for the
        # shader to show rolling and side spin, without turning the cue
        # ball into a numbered ball.
        for cx in (0, 256, 512, 768, 1024):
            draw.ellipse((cx - 17, 239, cx + 17, 273), fill=(205, 55, 55, 215))
        for cx, cy in ((128, 128), (384, 384), (640, 128), (896, 384)):
            draw.ellipse((cx - 12, cy - 12, cx + 12, cy + 12), fill=(91, 63, 190, 190))
        return img

    color = BALL_COLORS[n]
    if n >= 9:
        img = Image.new("RGB", (w, h), BALL_WHITE)
        draw = ImageDraw.Draw(img)
        # Stripe band around the equator (v = 0.30..0.70).
        draw.rectangle((0, 154, w, 358), fill=color)
    else:
        img = Image.new("RGB", (w, h), color)
        draw = ImageDraw.Draw(img)

    # Two number discs, opposite each other on the equator. The x=0 disc
    # is drawn at both edges so the equirectangular seam wraps cleanly.
    for cx in (0, 512, 1024):
        draw_number_disc(draw, cx, 256, n)
    return img


def lerp(a: tuple[int, int, int], b: tuple[int, int, int], t: float) -> tuple[int, int, int]:
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))


def vertical_gradient(size: tuple[int, int], top, bottom) -> Image.Image:
    w, h = size
    img = Image.new("RGB", size)
    px = img.load()
    for y in range(h):
        c = lerp(top, bottom, y / max(1, h - 1))
        for x in range(w):
            px[x, y] = c
    return img


def add_noise(img: Image.Image, amount: int, seed: int) -> Image.Image:
    rng = random.Random(seed)
    noise = Image.effect_noise(img.size, amount).convert("L")
    # Centre the noise on mid-grey and blend it as a soft overlay.
    overlay = Image.merge("RGB", (noise, noise, noise))
    return Image.blend(img, overlay, 0.055)


def draw_rail_sheen(img: Image.Image) -> None:
    """Glossy black-violet rails: diagonal purple sheen streaks and a
    few gold dust flecks, clipped to the rail band so the cloth stays
    clean. This is Kivoo's Neon World identity, not wood grain."""
    w, h = img.size
    overlay = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay, "RGBA")
    rng = random.Random(20261215)
    # Long diagonal sheen bands across the horizontal rails.
    for _ in range(90):
        y = rng.choice([rng.uniform(-30, 80), rng.uniform(h - 80, h + 30)])
        x = rng.uniform(-200, w)
        length = rng.uniform(180, 640)
        shade = rng.choice([
            (155, 77, 255, 26), (190, 140, 255, 18),
            (90, 40, 180, 34), (255, 212, 119, 10),
        ])
        d.line((x, y, x + length, y - length * 0.16),
               fill=shade, width=rng.randint(2, 7))
    # And down the vertical rails.
    for _ in range(60):
        x = rng.choice([rng.uniform(-30, 80), rng.uniform(w - 80, w + 30)])
        y = rng.uniform(-200, h)
        length = rng.uniform(140, 460)
        shade = rng.choice([
            (155, 77, 255, 24), (190, 140, 255, 16),
            (90, 40, 180, 32), (255, 212, 119, 9),
        ])
        d.line((x, y, x - length * 0.16, y + length),
               fill=shade, width=rng.randint(2, 7))
    overlay = overlay.filter(ImageFilter.GaussianBlur(3))
    # Keep sheen off the cloth: punch the cloth rect out of the overlay.
    mask = Image.new("L", (w, h), 255)
    ImageDraw.Draw(mask).rectangle((86, 86, w - 87, h - 87), fill=0)
    img.paste(Image.alpha_composite(img.convert("RGBA"), overlay).convert("RGB"),
              (0, 0), mask)


def cushion_polygons() -> list[list[tuple[float, float]]]:
    # Cloth: 90..2090 x 90..1090. Cushion nose is the cloth edge; the
    # cushion body runs 40 px outward, ending in angled jaws that wrap
    # each pocket mouth instead of stopping short of it.
    return [
        # Top left / top right
        [(140, 90), (1020, 90), (1036, 50), (182, 50)],
        [(1160, 90), (2040, 90), (1998, 50), (1144, 50)],
        # Bottom left / bottom right
        [(140, 1090), (1020, 1090), (1036, 1130), (182, 1130)],
        [(1160, 1090), (2040, 1090), (1998, 1130), (1144, 1130)],
        # Left / right
        [(90, 140), (90, 1040), (50, 998), (50, 182)],
        [(2090, 140), (2090, 1040), (2130, 998), (2130, 182)],
    ]


def _radial_bowl(r: float, mouth_dir: tuple[float, float]) -> Image.Image:
    """A pocket cavity as a small RGBA tile: concentric shading from a
    lit inner wall on the far side down to a near-black bottom offset
    toward the rail, plus a faint net weave in the depths. Depth comes
    from the offset centre, not from a flat black disc."""
    size = int(r * 2) + 4
    tile = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(tile, "RGBA")
    cx = cy = size / 2
    # Bottom of the bowl sits away from the mouth (toward the rail).
    bx = cx - mouth_dir[0] * r * 0.30
    by = cy - mouth_dir[1] * r * 0.30
    steps = 42
    for i in range(steps, 0, -1):
        t = i / steps
        # Interpolate centre from rim centre to bowl bottom as we shrink.
        ccx = cx + (bx - cx) * (1 - t)
        ccy = cy + (by - cy) * (1 - t)
        rr = r * t
        # Far wall (outer rings) catches violet light; bottom is black.
        col = lerp((2, 1, 6), (74, 42, 110), t ** 2.4)
        d.ellipse((ccx - rr, ccy - rr, ccx + rr, ccy + rr), fill=col + (255,))
    # Net weave: faint diagonal cords clipped inside the mouth.
    net = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    nd = ImageDraw.Draw(net, "RGBA")
    spacing = max(13, int(r * 0.42))
    for k in range(-size, size, spacing):
        nd.line((k, 0, k + size, size), fill=(150, 130, 190, 15), width=2)
        nd.line((k + size, 0, k, size), fill=(150, 130, 190, 11), width=2)
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).ellipse(
        (cx - r * 0.86, cy - r * 0.86, cx + r * 0.86, cy + r * 0.86), fill=255)
    net.putalpha(mask.point(lambda a: int(a * 0.5)))
    tile.alpha_composite(net.filter(ImageFilter.GaussianBlur(1.6)))
    # Re-darken the very bottom so the net reads as depth, not pattern;
    # blurred, so no hard inner circle edge shows.
    bottom = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    ImageDraw.Draw(bottom, "RGBA").ellipse(
        (bx - r * 0.42, by - r * 0.42, bx + r * 0.42, by + r * 0.42),
        fill=(0, 0, 2, 120))
    tile.alpha_composite(bottom.filter(ImageFilter.GaussianBlur(7)))
    return tile.filter(ImageFilter.GaussianBlur(0.7))


def draw_pocket(img: Image.Image, cx: float, cy: float, r: float,
                corner: bool) -> None:
    """One real pocket, cut into the rail: metal corner plate or side
    escutcheon, leather rim with a lit lip, a shaded bowl with net
    depth, and cushion jaws wrapping the mouth on both sides. Centre
    and radius stay tied to the physics pocket; the visible mouth is
    a touch smaller than the capture circle, never larger."""
    w, h = img.size
    # Mouth faces the middle of the table.
    mx, my = w / 2 - cx, h / 2 - cy
    ml = math.hypot(mx, my) or 1.0
    mdir = (mx / ml, my / ml)
    out = (-mdir[0], -mdir[1])
    draw = ImageDraw.Draw(img, "RGBA")

    # 1. Cast shadow the mouth throws onto cloth and rail, toward the
    #    table centre, blurred so the hole sits IN the surface.
    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(shadow, "RGBA")
    sx, sy = cx + mdir[0] * r * 0.22, cy + mdir[1] * r * 0.22
    sd.ellipse((sx - r * 1.12, sy - r * 1.12, sx + r * 1.12, sy + r * 1.12),
               fill=(10, 4, 24, 120))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(9)))
    draw = ImageDraw.Draw(img, "RGBA")

    # 2. Metal plate on the rail side: a violet-silver sector wrapping
    #    the outside of the mouth, bevelled with a gold pinstripe.
    plate_r = r + (30 if corner else 24)
    # Sector centred on the outward direction.
    base_ang = math.degrees(math.atan2(out[1], out[0]))
    sweep = 150 if corner else 128
    # Plate body: layered sectors, darkest at the edge, lit in middle.
    for rr, col in ((plate_r, (38, 26, 66, 255)),
                    (plate_r - 7, (86, 64, 140, 255)),
                    (plate_r - 15, (104, 80, 158, 255)),
                    (plate_r - 24, (66, 46, 112, 255))):
        draw.pieslice((cx - rr, cy - rr, cx + rr, cy + rr),
                      start=base_ang - sweep / 2, end=base_ang + sweep / 2,
                      fill=col)
    # Gold pinstripe along the plate edge + a lit bevel arc.
    draw.arc((cx - plate_r + 4, cy - plate_r + 4,
              cx + plate_r - 4, cy + plate_r - 4),
             start=base_ang - sweep / 2 + 4, end=base_ang + sweep / 2 - 4,
             fill=(255, 212, 119, 150), width=2)
    draw.arc((cx - plate_r + 13, cy - plate_r + 13,
              cx + plate_r - 13, cy + plate_r - 13),
             start=base_ang - sweep / 2 + 10, end=base_ang + sweep / 2 - 10,
             fill=(230, 220, 255, 55), width=4)
    # Rivets on the plate.
    for da in (-sweep / 2 + 18, 0, sweep / 2 - 18):
        a = math.radians(base_ang + da)
        rx, ry = cx + math.cos(a) * (plate_r - 17), cy + math.sin(a) * (plate_r - 17)
        draw.ellipse((rx - 5, ry - 5, rx + 5, ry + 5), fill=(46, 32, 80, 255))
        draw.ellipse((rx - 3.4, ry - 3.4, rx + 3.4, ry + 3.4),
                     fill=(255, 212, 119, 235))
        draw.ellipse((rx - 1.6, ry - 2.2, rx + 0.6, ry + 0.2),
                     fill=(255, 248, 225, 255))

    # 3. Leather rim: a dark violet ring, thicker and lit on the rail
    #    side, thinning toward the cloth so the mouth opens to play.
    for rr, col in ((r + 13, (24, 14, 44, 255)),
                    (r + 8, (52, 32, 92, 255)),
                    (r + 4, (34, 20, 64, 255))):
        draw.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), fill=col)
    # Lit lip arc on the far (rail) wall of the rim.
    draw.arc((cx - r - 9, cy - r - 9, cx + r + 9, cy + r + 9),
             start=base_ang - 78, end=base_ang + 78,
             fill=(196, 164, 255, 170), width=6)
    draw.arc((cx - r - 5, cy - r - 5, cx + r + 5, cy + r + 5),
             start=base_ang - 62, end=base_ang + 62,
             fill=(255, 212, 119, 120), width=3)

    # 4. The bowl itself, with depth and net.
    bowl = _radial_bowl(r, mdir)
    img.alpha_composite(bowl, (int(cx - bowl.width / 2), int(cy - bowl.height / 2)))
    draw = ImageDraw.Draw(img, "RGBA")

    # 5. Inner-wall crescent: the far wall catching light inside the
    #    mouth, and a soft shadow crescent on the near wall.
    draw.arc((cx - r * 0.90, cy - r * 0.90, cx + r * 0.90, cy + r * 0.90),
             start=base_ang - 70, end=base_ang + 70,
             fill=(168, 132, 235, 150), width=max(5, int(r * 0.15)))
    mouth_ang = math.degrees(math.atan2(mdir[1], mdir[0]))
    draw.arc((cx - r * 0.94, cy - r * 0.94, cx + r * 0.94, cy + r * 0.94),
             start=mouth_ang - 58, end=mouth_ang + 58,
             fill=(0, 0, 0, 130), width=max(4, int(r * 0.11)))

    # 6. Cushion jaws wrapping the mouth: two rounded cushion noses
    #    tangent to the mouth, shaded like the cushion body, so the
    #    pocket is visibly cut between cushion ends. Jaw directions
    #    are perpendicular-ish to the mouth for side pockets and along
    #    each rail for corners; deriving them from the table edges
    #    keeps every jaw on its own cushion run.
    jaw_dirs: list[tuple[float, float]] = []
    if cy <= 91:  # top rail: jaws run left/right along the top cushion
        jaw_dirs += [(-1, 0), (1, 0)]
    if cy >= h - 91:
        jaw_dirs += [(-1, 0), (1, 0)]
    if cx <= 91:
        jaw_dirs += [(0, -1), (0, 1)]
    if cx >= w - 91:
        jaw_dirs += [(0, -1), (0, 1)]
    # Corner pockets collect four candidate dirs; keep the two that
    # run INTO the table along each rail from the corner.
    if corner:
        jaw_dirs = [
            d for d in jaw_dirs
            if (d[0] == 0 or (cx < w / 2) == (d[0] > 0))
            and (d[1] == 0 or (cy < h / 2) == (d[1] > 0))
        ]
    for dx, dy in jaw_dirs:
        # Nose centre: tangent to the mouth, on the cushion centre line
        # (20 px out from the cloth edge = cushion mid-depth).
        nx = cx + dx * (r + 16) + (out[0] if dx == 0 else 0) * 0
        ny = cy + dy * (r + 16)
        # Shift the nose onto its cushion centre line: for a horizontal
        # jaw the cushion runs along the top/bottom rail, centre line
        # 20 px outside the cloth edge; likewise vertical jaws.
        if dx != 0:
            ny = 70 if cy <= 91 else h - 70
            nx = cx + dx * (r + 14)
        else:
            nx = 70 if cx <= 91 else w - 70
            ny = cy + dy * (r + 14)
        # Jaw as an elongated cushion capsule running away from the
        # mouth along its cushion, rounded only at the mouth end -
        # a circle here reads as a purple ball stuck beside the hole.
        half_w = 20
        length = 78
        ex, ey = nx + dx * length, ny + dy * length
        # Body: rectangle along the cushion plus a round nose cap.
        x0, x1 = sorted((nx, ex))
        y0, y1 = sorted((ny, ey))
        if dx != 0:
            draw.rectangle((x0, ny - half_w, x1, ny + half_w),
                           fill=(74, 44, 138, 255))
        else:
            draw.rectangle((nx - half_w, y0, nx + half_w, y1),
                           fill=(74, 44, 138, 255))
        draw.ellipse((nx - half_w, ny - half_w, nx + half_w, ny + half_w),
                     fill=(74, 44, 138, 255))
        # Lit top face: a band along the cloth side of the capsule.
        # Cloth side is toward the table centre from the cushion line.
        if dx != 0:
            inward = 1 if cy <= 91 else -1
            ly = ny + inward * half_w
            draw.rectangle((x0, min(ny, ly), x1, max(ny, ly)),
                           fill=(96, 60, 168, 255))
            draw.ellipse((nx - half_w, min(ny, ly) - (half_w if inward < 0 else 0),
                          nx + half_w, max(ny, ly) + (half_w if inward > 0 else 0)),
                         fill=(96, 60, 168, 255))
            # Nose highlight line along the cloth edge.
            draw.line((nx - dx * 4, ly, ex, ly),
                      fill=(206, 186, 255, 200), width=5)
            draw.line((nx - dx * 4, ly, ex, ly),
                      fill=(255, 212, 119, 90), width=2)
        else:
            inward = 1 if cx <= 91 else -1
            lx = nx + inward * half_w
            draw.rectangle((min(nx, lx), y0, max(nx, lx), y1),
                           fill=(96, 60, 168, 255))
            draw.ellipse((min(nx, lx) - (half_w if inward < 0 else 0), ny - half_w,
                          max(nx, lx) + (half_w if inward > 0 else 0), ny + half_w),
                         fill=(96, 60, 168, 255))
            draw.line((lx, ny - dy * 4, lx, ey),
                      fill=(206, 186, 255, 200), width=5)
            draw.line((lx, ny - dy * 4, lx, ey),
                      fill=(255, 212, 119, 90), width=2)
        # Shadow where the jaw face meets the mouth, and a thin gold
        # edge on the jaw face itself.
        ja = math.degrees(math.atan2(cy - ny, cx - nx))
        draw.arc((nx - half_w + 1, ny - half_w + 1,
                  nx + half_w - 1, ny + half_w - 1),
                 start=ja - 46, end=ja + 46,
                 fill=(20, 10, 44, 190), width=6)
        draw.arc((nx - half_w + 4, ny - half_w + 4,
                  nx + half_w - 4, ny + half_w - 4),
                 start=ja - 40, end=ja + 40,
                 fill=(255, 212, 119, 130), width=2)


def draw_centre_mark(cloth: Image.Image, cx: float, cy: float) -> Image.Image:
    """Kivoo's small elegant centre mark: a thin double orbit ring with
    a gold K, one tilted orbit ellipse with a satellite diamond, and
    faint orbit rings echoing across the cloth. Tone-on-tone violet
    and gold, much quieter than a big crest."""
    overlay = Image.new("RGBA", cloth.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay, "RGBA")
    violet = (88, 54, 168)
    gold = (214, 164, 74)

    # Wide faint orbit rings across the cloth (the Neon World motif).
    for rr, alpha, width in ((300, 34, 3), (430, 24, 3), (560, 16, 2)):
        d.ellipse((cx - rr * 1.55, cy - rr * 0.72,
                   cx + rr * 1.55, cy + rr * 0.72),
                  outline=violet + (alpha,), width=width)
    # Small diamonds riding the middle orbit.
    for ang in (18, 96, 168, 244, 322):
        a = math.radians(ang)
        sx = cx + 430 * 1.55 * math.cos(a)
        sy = cy + 430 * 0.72 * math.sin(a)
        d.polygon([(sx, sy - 9), (sx + 6.5, sy), (sx, sy + 9), (sx - 6.5, sy)],
                  fill=gold + (70,))

    # Centre medallion: thin double ring, small K, tilted orbit.
    r = 92
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=violet + (26,))
    d.ellipse((cx - r, cy - r, cx + r, cy + r), outline=violet + (120,), width=4)
    d.ellipse((cx - r + 13, cy - r + 13, cx + r - 13, cy + r - 13),
              outline=gold + (105,), width=2)
    kfont = font(104)
    box = d.textbbox((0, 0), "K", font=kfont)
    tx = cx - (box[2] - box[0]) / 2 - box[0]
    ty = cy - (box[3] - box[1]) / 2 - box[1] - 4
    d.text((tx + 2, ty + 3), "K", font=kfont, fill=(255, 250, 240, 80))
    d.text((tx, ty), "K", font=kfont, fill=violet + (165,))

    # Tilted orbit ellipse around the medallion, drawn on its own tile
    # and rotated, with a gold satellite diamond on the ring.
    tile = Image.new("RGBA", (460, 460), (0, 0, 0, 0))
    td = ImageDraw.Draw(tile, "RGBA")
    td.ellipse((30, 150, 430, 310), outline=gold + (130,), width=4)
    td.polygon([(430, 218), (444, 230), (430, 242), (416, 230)],
               fill=gold + (220,))
    tile = tile.rotate(18, resample=Image.Resampling.BICUBIC, expand=False)
    overlay.alpha_composite(tile, (int(cx - 230), int(cy - 230)))

    return Image.alpha_composite(cloth.convert("RGBA"), overlay).convert("RGB")


def make_table() -> Image.Image:
    """Kivoo's Neon World table: deeper violet cloth with a
    diamond weave and orbit motif, glossy black-violet rails with
    purple sheen and gold trim, deep violet cushions, and real
    cut-in pockets with metal plates, leather rims, shaded bowls and
    cushion jaws. Original identity; nothing follows the reference
    video's blue/red table."""
    w, h = 2180, 1180
    # Glossy black-violet rail body with a vertical light fall.
    img = vertical_gradient((w, h), (34, 22, 58), (10, 7, 20))
    draw_rail_sheen(img)
    img = img.convert("RGBA")
    draw = ImageDraw.Draw(img, "RGBA")

    # Outer bevel: violet-lit top edge, dark bottom edge, gold hairline.
    draw.rounded_rectangle((3, 3, w - 4, h - 4), radius=54,
                           outline=(196, 164, 255, 110), width=4)
    draw.rounded_rectangle((11, 11, w - 12, h - 12), radius=48,
                           outline=(255, 212, 119, 90), width=2)
    draw.rounded_rectangle((17, 17, w - 18, h - 18), radius=44,
                           outline=(5, 3, 12, 180), width=4)

    # Cloth: deeper saturated violet (Youssef: darken a bit from the
    # pastel lavender), lit toward the centre, deepening at edges.
    small = Image.new("RGB", (200, 100))
    spx = small.load()
    for y in range(100):
        for x in range(200):
            d = min(1.0, math.hypot((x - 100) / 118, (y - 50) / 64))
            spx[x, y] = lerp((168, 138, 232), (104, 72, 186), d ** 1.2)
    cloth = small.resize((2000, 1000), Image.Resampling.BICUBIC)
    cloth = cloth.filter(ImageFilter.GaussianBlur(6))
    cloth = add_noise(cloth, 30, 77)
    cdraw = ImageDraw.Draw(cloth, "RGBA")

    # Diamond weave: two faint diagonal families over the whole cloth.
    weave = Image.new("RGBA", cloth.size, (0, 0, 0, 0))
    wd = ImageDraw.Draw(weave, "RGBA")
    for k in range(-1000, 3000, 52):
        wd.line((k, 0, k + 1000, 1000), fill=(255, 252, 255, 20), width=5)
        wd.line((k + 1000, 0, k, 1000), fill=(88, 54, 168, 18), width=5)
    cloth = Image.alpha_composite(cloth.convert("RGBA"), weave).convert("RGB")
    cdraw = ImageDraw.Draw(cloth, "RGBA")

    # Head string, faint violet-white.
    cdraw.line((500, 8, 500, 992), fill=(255, 252, 255, 60), width=3)
    cdraw.ellipse((493, 493, 507, 507), fill=(255, 252, 255, 80))

    # Small elegant centre mark + orbit motif.
    cloth = draw_centre_mark(cloth, 1000, 500)
    cdraw = ImageDraw.Draw(cloth, "RGBA")

    # Cloth edge shadow where the cushion overhangs.
    for i in range(18, 0, -1):
        alpha = int(56 * (1 - i / 18))
        cdraw.rectangle((i, i, 2000 - i, 1000 - i),
                        outline=(38, 20, 84, alpha), width=2)

    img.paste(cloth, (90, 90))
    draw = ImageDraw.Draw(img, "RGBA")

    # Gold trim line where rail meets cushion back.
    draw.rounded_rectangle((44, 44, w - 45, h - 45), radius=40,
                           outline=(255, 212, 119, 130), width=3)

    # Cushions: deep violet body, lit lavender nose on the cloth edge,
    # shaded back, gold jaw faces.
    for poly in cushion_polygons():
        draw.polygon(poly, fill=(74, 44, 138, 255))
        # Top face sheen: a lighter band along the cushion body.
        inner = [(x + (1090 - x) * 0.012, y + (590 - y) * 0.03) for x, y in poly]
        draw.polygon(inner, fill=(96, 60, 168, 120))
        # Nose highlight along the cloth-side edge (first two points).
        draw.line((poly[0], poly[1]), fill=(206, 186, 255, 190), width=6)
        draw.line((poly[0], poly[1]), fill=(255, 212, 119, 90), width=2)
        # Back edge shade.
        draw.line((poly[2], poly[3]), fill=(30, 17, 62, 235), width=7)
        # Jaw faces.
        draw.line((poly[1], poly[2]), fill=(88, 54, 160, 255), width=8)
        draw.line((poly[3], poly[0]), fill=(88, 54, 160, 255), width=8)

    # Gold diamond sights on the black-violet rail, with a soft glow.
    def diamond(x: float, y: float, r: float = 10) -> None:
        draw.polygon([(x, y - r - 4), (x + (r + 4) * 0.72, y),
                      (x, y + r + 4), (x - (r + 4) * 0.72, y)],
                     fill=(255, 212, 119, 52))
        draw.polygon([(x, y - r), (x + r * 0.72, y), (x, y + r), (x - r * 0.72, y)],
                     fill=(255, 226, 150, 245),
                     outline=(120, 84, 20, 220))
        draw.polygon([(x, y - r * 0.45), (x + r * 0.32, y),
                      (x, y + r * 0.45), (x - r * 0.32, y)],
                     fill=(255, 248, 225, 255))

    for frac in (0.125, 0.25, 0.375, 0.625, 0.75, 0.875):
        x = 90 + 2000 * frac
        diamond(x, 26)
        diamond(x, h - 26)
    for frac in (0.25, 0.5, 0.75):
        y = 90 + 1000 * frac
        diamond(26, y)
        diamond(w - 26, y)

    # Pockets last, centred exactly on the physics centres, cut into
    # the rails with plates, rims, bowls and cushion jaws.
    pockets = [
        (90, 90, 54, True),
        (1090, 90, 49, False),
        (2090, 90, 54, True),
        (90, 1090, 54, True),
        (1090, 1090, 49, False),
        (2090, 1090, 54, True),
    ]
    for x, y, r, corner in pockets:
        draw_pocket(img, x, y, r, corner)

    img = img.convert("RGB").filter(ImageFilter.GaussianBlur(0.45))
    return img


def main() -> None:
    POOL.mkdir(parents=True, exist_ok=True)
    for n in range(16):
        path = POOL / f"ball3d_{n}.png"
        make_ball_texture(n).save(path, optimize=True)
        print(path.relative_to(ROOT), path.stat().st_size)
    table = POOL / "table.png"
    # Authored at 20 px/unit, shipped at 16 px/unit with a 256-colour
    # palette: pocket centres keep their exact fractions of the view
    # box, and the file drops from ~2.2 MB to well under 1 MB.
    shipped = make_table().resize((1744, 944), Image.Resampling.LANCZOS)
    shipped = shipped.quantize(
        colors=256,
        method=Image.Quantize.MEDIANCUT,
        dither=Image.Dither.FLOYDSTEINBERG,
    )
    shipped.save(table, optimize=True)
    print(table.relative_to(ROOT), table.stat().st_size)


if __name__ == "__main__":
    main()
