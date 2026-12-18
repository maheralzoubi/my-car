"""Miqdam Car icon generator.

Draws the brand mark (an inspection gauge whose needle is a check mark) and
writes every launcher / launch / web icon the app ships, plus the SVG
sources in this folder. Needs only Pillow:

    python3 branding/generate_icons.py

The mark's geometry is also hard-coded in lib/core/ui_kit/kit_brand.dart
(_GaugePainter); change both together.
"""

import math
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android/app/src/main/res"
IOS = ROOT / "ios/Runner/Assets.xcassets"

# ── Palette (AppColors) ──────────────────────────────────────────────────────
INK = (0x0C, 0x0B, 0x12, 255)          # backgroundDark
TILE_TOP = (0x8E, 0x7C, 0xFF, 255)     # Brand.tileTop
TILE_BOTTOM = (0x4A, 0x35, 0xD1, 255)  # brandPrimaryDeep
WHITE = (255, 255, 255, 255)
SAND = (0xF4, 0xC5, 0x8A, 255)         # brandSecondary
VIOLET = (0x9B, 0x8C, 0xFF, 255)       # brandPrimary

# ── Mark geometry, 100-unit box ─────────────────────────────────────────────
CENTER = (50.0, 56.0)                   # dial centre
RADIUS, DIAL_W = 33.0, 9.0              # dial radius and stroke
START, SWEEP, TICK_STEP = 150.0, 240.0, 40.0   # degrees, clockwise from +x
TICK_W, TICK_IN, TICK_OUT = 3.0, 15.0, 10.0    # ticks: from r-15 to r-10
TICK_ALPHA = 0.7
CHECK = [(35.0, 56.0), (46.0, 67.0), (69.0, 37.0)]
CHECK_W = 9.0
# Bounding box of the mark, round caps included.
BOX = (12.5, 18.5, 87.5, 77.0)
BOX_W, BOX_H = BOX[2] - BOX[0], BOX[3] - BOX[1]


def _arc_points(steps=96):
    return [(CENTER[0] + RADIUS * math.cos(math.radians(START + SWEEP * i / steps)),
             CENTER[1] + RADIUS * math.sin(math.radians(START + SWEEP * i / steps)))
            for i in range(steps + 1)]


def _ticks():
    out = []
    a = START
    while a <= START + SWEEP + 1e-6:
        c, s_ = math.cos(math.radians(a)), math.sin(math.radians(a))
        out.append([(CENTER[0] + c * (RADIUS - TICK_OUT), CENTER[1] + s_ * (RADIUS - TICK_OUT)),
                    (CENTER[0] + c * (RADIUS - TICK_IN), CENTER[1] + s_ * (RADIUS - TICK_IN))])
        a += TICK_STEP
    return out


# ── Drawing ─────────────────────────────────────────────────────────────────
SS = 4  # supersampling


def _gradient(n):
    """Diagonal TILE_TOP (top right) → TILE_BOTTOM (bottom left)."""
    g = Image.linear_gradient("L").resize((n * 2, n * 2))
    g = g.rotate(-45, resample=Image.BICUBIC).crop((n // 2, n // 2, n // 2 + n, n // 2 + n))
    return Image.composite(Image.new("RGBA", (n, n), TILE_BOTTOM),
                           Image.new("RGBA", (n, n), TILE_TOP), g)


def _polyline(draw, pts, width, fill):
    """Stroke with round caps and joins."""
    r = width / 2
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        dx, dy = x1 - x0, y1 - y0
        length = math.hypot(dx, dy) or 1
        nx, ny = -dy / length * r, dx / length * r
        draw.polygon([(x0 + nx, y0 + ny), (x1 + nx, y1 + ny),
                      (x1 - nx, y1 - ny), (x0 - nx, y0 - ny)], fill=fill)
    for x, y in pts:
        draw.ellipse([x - r, y - r, x + r, y + r], fill=fill)


def _draw_mark(img, width_frac, dial=WHITE, check=SAND):
    """Draws the mark centred, its bounding box width_frac of the image."""
    n = img.width
    k = n * width_frac / BOX_W
    ox = n / 2 - (BOX[0] + BOX_W / 2) * k
    oy = n / 2 - (BOX[1] + BOX_H / 2) * k
    tf = lambda pts: [(ox + x * k, oy + y * k) for x, y in pts]
    ticks = Image.new("RGBA", img.size, (0, 0, 0, 0))
    td = ImageDraw.Draw(ticks)
    for t in _ticks():
        _polyline(td, tf(t), TICK_W * k, dial[:3] + (round(255 * TICK_ALPHA),))
    img.alpha_composite(ticks)
    d = ImageDraw.Draw(img)
    _polyline(d, tf(_arc_points()), DIAL_W * k, dial)
    _polyline(d, tf(CHECK), CHECK_W * k, check)


def render(size, *, bg="gradient", mark_width=0.70, radius=None, dial=WHITE, check=SAND):
    """One icon. bg: 'gradient', 'ink' or None (transparent).
    radius: corner radius as a fraction of size, None for a full square."""
    n = size * SS
    if bg == "gradient":
        img = _gradient(n)
    elif bg == "ink":
        img = Image.new("RGBA", (n, n), INK)
    else:
        img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    _draw_mark(img, mark_width, dial, check)
    if radius is not None:
        mask = Image.new("L", (n, n), 0)
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, n - 1, n - 1], radius=int(n * radius), fill=255)
        out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        out.paste(img, (0, 0), mask)
        img = out
    return img.resize((size, size), Image.LANCZOS)


def save(img, path, opaque=False):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    if opaque:
        img = img.convert("RGB")
    img.save(path, optimize=True)


# ── SVG sources ─────────────────────────────────────────────────────────────
def _svg_mark(dial, check):
    sx, sy = CENTER[0] + RADIUS * math.cos(math.radians(START)), CENTER[1] + RADIUS * math.sin(math.radians(START))
    end = START + SWEEP
    ex, ey = CENTER[0] + RADIUS * math.cos(math.radians(end)), CENTER[1] + RADIUS * math.sin(math.radians(end))
    ticks = "".join(f"M{a[0]:.3f} {a[1]:.3f}L{b[0]:.3f} {b[1]:.3f}" for a, b in _ticks())
    check_pts = " ".join(f"{x:g},{y:g}" for x, y in CHECK)
    return (
        f'  <g fill="none" stroke-linecap="round" stroke-linejoin="round">\n'
        f'    <path d="{ticks}" stroke="{dial}" stroke-opacity="{TICK_ALPHA}" stroke-width="{TICK_W:g}"/>\n'
        f'    <path d="M{sx:.3f} {sy:.3f}A{RADIUS:g} {RADIUS:g} 0 1 1 {ex:.3f} {ey:.3f}" stroke="{dial}" stroke-width="{DIAL_W:g}"/>\n'
        f'    <polyline points="{check_pts}" stroke="{check}" stroke-width="{CHECK_W:g}"/>\n'
        '  </g>\n')


def write_svgs():
    (ROOT / "branding/miqdam_mark.svg").write_text(
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{BOX[0]:g} {BOX[1]:g} {BOX_W:g} {BOX_H:g}">\n'
        + _svg_mark("#9B8CFF", "#F4C58A") + '</svg>\n')
    k = 0.70 * 100 / BOX_W
    tx = 50 - (BOX[0] + BOX_W / 2) * k
    ty = 50 - (BOX[1] + BOX_H / 2) * k
    (ROOT / "branding/miqdam_icon.svg").write_text(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">\n'
        '  <defs><linearGradient id="g" x1="1" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#8E7CFF"/><stop offset="1" stop-color="#4A35D1"/>'
        '</linearGradient></defs>\n'
        '  <rect width="100" height="100" rx="22.5" fill="url(#g)"/>\n'
        f'  <g transform="translate({tx:.3f} {ty:.3f}) scale({k:.4f})">\n'
        + _svg_mark("#FFFFFF", "#F4C58A") + '  </g>\n</svg>\n')


# ── Targets ─────────────────────────────────────────────────────────────────
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def main():
    write_svgs()

    # iOS app icon: opaque full square, iOS rounds the corners itself.
    ios_px = {20: [1, 2, 3], 29: [1, 2, 3], 40: [1, 2, 3], 60: [2, 3],
              76: [1, 2], 83.5: [2], 1024: [1]}
    for pt, scales in ios_px.items():
        for s in scales:
            name = f"Icon-App-{pt:g}x{pt:g}@{s}x.png"
            save(render(round(pt * s)), IOS / "AppIcon.appiconset" / name, opaque=True)

    # iOS launch image: the logo tile, 120 pt, on the ink launch screen.
    for s, suffix in ((1, ""), (2, "@2x"), (3, "@3x")):
        save(render(120 * s, radius=0.28), IOS / f"LaunchImage.imageset/LaunchImage{suffix}.png")

    for d, f in DENSITIES.items():
        # Legacy launcher icon (Android < 8): rounded tile.
        save(render(round(48 * f), radius=0.22), RES / f"mipmap-{d}/ic_launcher.png")
        # Adaptive icon layers (108 dp; the mark stays in the 66 dp safe zone).
        save(render(round(108 * f), bg=None, mark_width=0.48),
             RES / f"mipmap-{d}/ic_launcher_foreground.png")
        save(render(round(108 * f), bg=None, mark_width=0.48, check=WHITE),
             RES / f"mipmap-{d}/ic_launcher_monochrome.png")
        # Launch screen logo (Android < 12), 96 dp.
        save(render(round(96 * f), radius=0.28), RES / f"drawable-{d}/launch_logo.png")

    # Web.
    save(render(192, radius=0.22), ROOT / "web/icons/Icon-192.png")
    save(render(512, radius=0.22), ROOT / "web/icons/Icon-512.png")
    save(render(192, mark_width=0.56), ROOT / "web/icons/Icon-maskable-192.png")
    save(render(512, mark_width=0.56), ROOT / "web/icons/Icon-maskable-512.png")
    save(render(32, radius=0.22, mark_width=0.80), ROOT / "web/favicon.png")

    # Preview sheet for review (not shipped).
    sheet = Image.new("RGBA", (1200, 520), INK)
    big = render(360, radius=0.225)
    sheet.paste(big, (60, 80), big)
    ink = render(360, bg="ink", mark_width=0.8, dial=VIOLET)
    sheet.paste(ink, (460, 80))
    small = [render(s, radius=0.225) for s in (120, 60, 29)]
    x = 880
    for im in small:
        sheet.paste(im, (x, 80), im)
        x += im.width + 20
    save(sheet, ROOT / "branding/preview.png", opaque=True)


if __name__ == "__main__":
    main()
