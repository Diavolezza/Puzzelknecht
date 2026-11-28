"""Erzeugt das App-Symbol (1024 x 1024 PNG, ohne Transparenz).

Aufruf: python3 tools/make_icon.py [ziel.png]
Das Puzzleteil folgt der klassischen Form (Kurven wie im Jigsaw-Generator von Draradech):
schmaler Hals, runder Kopf, kleine Einbuchtung vor dem Hals. Oben und rechts Nasen, unten und links Löcher.
Die Lupe vergrößert das Bild darunter wirklich.
"""
import math
import os
import sys

import cv2
import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter

SS = 4                 # Überabtastung für glatte Kanten
U = 1024 * SS          # Einheit: Kantenlänge des fertigen Symbols (überabgetastet)
N = int(1.5 * U)       # Arbeitsfläche, größer als das Symbol; am Ende wird gleichmäßig zugeschnitten
OFF = 0.25 * U
MARGIN = 0.10          # Abstand von Teil und Lupe zum Rand, als Anteil der Kantenlänge
FG = []                # Masken von Teil und Lupe, für den Zuschnitt
# Zuschnitt fest: so bleibt die Lupe gleich groß, wenn das Puzzle kleiner wird (0.932 = Puzzle mit Teilgröße 0.22)
CROP_SIDE = float(os.environ.get('ICON_CROP_SIDE', '0.932')) or None
VARIANT = os.environ.get('ICON_VARIANT', 'b')   # b: Puzzle mit Lücke (gewählt), a: einzelnes Teil


def bezier(p0, p1, p2, p3, steps=60):
    t = np.linspace(0, 1, steps)[:, None]
    return ((1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3)


def edge(a, b, sign):
    """Kante von a nach b; sign +1 = Nase nach außen, -1 = Loch, 0 = gerade.
    Gerader Rand, geschwungener Hals mit Einschnürung, runder Kopf; rechte Hälfte = Spiegelbild der linken."""
    a, b = np.array(a, float), np.array(b, float)
    d = b - a
    n = np.array([d[1], -d[0]])          # außen bei Umlauf im Uhrzeigersinn (y nach unten)
    if sign == 0:
        return [a, b]
    R, hc = 0.13, 0.20                   # Kopfradius und Höhe des Kopfmittelpunkts (Anteile der Kante)
    th0 = math.radians(233)              # Übergang Hals → Kopf
    h0 = np.array([0.5 + R * math.cos(th0), hc + R * math.sin(th0)])
    tang = np.array([math.sin(th0), -math.cos(th0)])   # Laufrichtung am Übergang
    k = 0.10
    # linke Hälfte in Kantenkoordinaten (l entlang, w nach außen)
    neck = bezier(np.array([0.34, 0.0]), np.array([0.44, 0.0]), h0 - k * tang, h0)
    arc = np.array([[0.5 + R * math.cos(t), hc + R * math.sin(t)]
                    for t in np.linspace(th0, math.pi / 2, 80)])
    half = np.vstack([[0.0, 0.0], neck, arc])
    mirror = half[::-1].copy()
    mirror[:, 0] = 1 - mirror[:, 0]
    lw = np.vstack([half, mirror[1:]])
    return [a + l * d + sign * w * n for l, w in lw]


# Teil: Mitte, Kantenlänge, Drehung (Grad); die Lupe liegt genau über der oberen Nase,
# so dass sie größer erscheint als die rechte Nase daneben.
PIECE = (OFF + 0.43 * U, OFF + 0.58 * U, 0.47 * U, -10)


def lens_center():
    """Über der rechten Nase: In der Lupe sind Nase, Hals und Kante zu sehen. Die obere Nase allein
    im Kreis sah aus wie ein Personen-Symbol; liegend wirkt die Nase nicht wie ein Kopf."""
    cx, cy, s, ang = PIECE
    a = math.radians(ang)
    x, y = 0.60 * s, 0.0           # rechte Nase mit Hals und Kante; liegend wirkt sie nicht wie ein Kopf
    return cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a)


def knob_center():
    cx, cy, s, ang = PIECE
    # Kopfmitte der oberen Nase: halbe Kante plus Kopfhöhe (0,20 der Kante) über der Mitte
    d = 0.5 * s + 0.20 * s
    a = math.radians(ang)
    x, y = 0.0, -d
    return cx + x * math.cos(a) - y * math.sin(a), cy + x * math.sin(a) + y * math.cos(a)


def piece_polygon(cx, cy, s, angle_deg):
    h = s / 2
    tl, tr, br, bl = (cx - h, cy - h), (cx + h, cy - h), (cx + h, cy + h), (cx - h, cy + h)
    pts = edge(tl, tr, +1) + edge(tr, br, +1) + edge(br, bl, -1) + edge(bl, tl, -1)
    pts = np.array(pts)
    a = math.radians(angle_deg)
    rot = np.array([[math.cos(a), -math.sin(a)], [math.sin(a), math.cos(a)]])
    pts = (pts - (cx, cy)) @ rot.T + (cx, cy)
    return [tuple(p) for p in pts]


def piece_points(x0, y0, s, signs):
    """Teil mit linker oberer Ecke (x0, y0); signs = (oben, rechts, unten, links), +1 Nase, -1 Loch, 0 gerade."""
    tl, tr, br, bl = (x0, y0), (x0 + s, y0), (x0 + s, y0 + s), (x0, y0 + s)
    return np.array(edge(tl, tr, signs[0]) + edge(tr, br, signs[1]) + edge(br, bl, signs[2]) + edge(bl, tl, signs[3]))


# Puzzleausschnitt für Variante b: 3 × 3 Teile, das mittlere fehlt
BOARD = (OFF + 0.50 * U, OFF + 0.50 * U, 0.20 * U, -8)   # Mitte, Teilgröße, Drehung
H_TABS = [[+1, -1, +1], [-1, +1, -1]]   # Kante zwischen Reihe r und r+1: +1 Nase gehört oben
V_TABS = [[-1, +1], [+1, -1], [-1, +1]]  # Kante zwischen Spalte c und c+1: +1 Nase gehört links


def board_polys():
    bx, by, s, ang = BOARD
    a = math.radians(ang)
    rot = np.array([[math.cos(a), -math.sin(a)], [math.sin(a), math.cos(a)]])
    polys = {}
    for r in range(3):
        for c in range(3):
            top = 0 if r == 0 else -H_TABS[r - 1][c]
            bottom = 0 if r == 2 else H_TABS[r][c]
            left = 0 if c == 0 else -V_TABS[r][c - 1]
            right = 0 if c == 2 else V_TABS[r][c]
            pts = piece_points(bx + (c - 1.5) * s, by + (r - 1.5) * s, s, (top, right, bottom, left))
            pts = (pts - (bx, by)) @ rot.T + (bx, by)
            polys[(r, c)] = [tuple(p) for p in pts]
    return polys


def board_scene():
    bg = gradient(N, (68, 70, 74), (30, 31, 34), radial=(0.38, 0.32, 0.75, (96, 98, 104), 0.5))
    polys = board_polys()
    allm = Image.new('L', (N, N), 0)
    for (r, c), poly in polys.items():
        if (r, c) != (1, 1):
            ImageDraw.Draw(allm).polygon(poly, fill=255)
    FG.append(mask_from(sum((polys[k] for k in polys), [])) if False else allm)
    bg = shadow(bg, allm, (int(0.010 * U), int(0.018 * U)), 0.018 * U, 0.5)
    face = gradient(N, (255, 160, 60), (236, 112, 24), radial=(0.30, 0.25, 0.55, (255, 196, 120), 0.6))
    out = Image.composite(face, bg, allm)
    # Fugen zwischen den Teilen
    seams = Image.new('L', (N, N), 0)
    for (r, c), poly in polys.items():
        if (r, c) != (1, 1):
            ImageDraw.Draw(seams).line(poly + [poly[0]], fill=255, width=int(0.006 * U))
    out = Image.composite(Image.new('RGB', (N, N), (150, 66, 8)), out, blur(seams, SS))
    # Lücke: dunkel, mit warmem Leuchten am Rand
    hole = mask_from(polys[(1, 1)])
    out = Image.composite(gradient(N, (46, 47, 51), (36, 37, 40)), out, hole)
    glow = Image.new('L', (N, N), 0)
    ImageDraw.Draw(glow).line(polys[(1, 1)] + [polys[(1, 1)][0]], fill=200, width=int(0.008 * U))
    glow = ImageChops.multiply(blur(glow, 0.0015 * U), hole)
    out = Image.composite(Image.new('RGB', (N, N), (255, 200, 120)), out, glow)
    return out


def board_hole_center():
    bx, by, s, ang = BOARD
    return bx, by


def gradient(size, top, bottom, radial=None):
    y = np.linspace(0, 1, size)[:, None, None]
    img = np.array(top, float) * (1 - y) + np.array(bottom, float) * y
    img = np.repeat(img, size, axis=1)
    if radial:
        cx, cy, r, color, strength = radial
        yy, xx = np.mgrid[0:size, 0:size] / size
        d = np.clip(1 - np.hypot(xx - cx, yy - cy) / r, 0, 1)[..., None] * strength
        img = img * (1 - d) + np.array(color, float) * d
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8), 'RGB')


def erode(m, k):
    k = max(1, int(k)) | 1
    return Image.fromarray(cv2.erode(np.array(m), cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (k, k))))


def blur(m, sigma):
    a = np.array(m)
    return Image.fromarray(cv2.GaussianBlur(a, (0, 0), max(0.5, float(sigma))))


def mask_from(poly):
    m = Image.new('L', (N, N), 0)
    ImageDraw.Draw(m).polygon(poly, fill=255)
    return m


def shadow(base, m, offset, radius, opacity):
    sh = Image.new('L', (N, N), 0)
    sh.paste(m, offset)
    sh = blur(sh, radius).point(lambda v: int(v * opacity))
    return Image.composite(Image.new('RGB', (N, N), (6, 6, 8)), base, sh)


def scene():
    bg = gradient(N, (68, 70, 74), (30, 31, 34), radial=(0.38, 0.32, 0.75, (96, 98, 104), 0.5))
    poly = piece_polygon(*PIECE)
    m = mask_from(poly)
    FG.append(m)
    bg = shadow(bg, m, (int(0.012 * U), int(0.022 * U)), 0.02 * U, 0.55)
    # Pappe: warmes Gelb mit Licht von links oben, dunklerer Rand als Schnittkante
    face = gradient(N, (255, 160, 60), (236, 112, 24), radial=(0.30, 0.25, 0.55, (255, 196, 120), 0.6))
    edge_m = ImageChops.subtract(m, erode(m, 0.008 * U))
    out = Image.composite(face, bg, m)
    out = Image.composite(Image.new('RGB', (N, N), (176, 80, 12)), out, blur(edge_m, SS))
    # leichte Wölbung: innen etwas heller
    inner = blur(erode(m, 0.03 * U), 0.03 * U)
    out = Image.composite(Image.blend(out, Image.new('RGB', (N, N), (255, 214, 160)), 0.15), out, inner)
    return out


def magnifier(img, center=None, zoom=1.45):
    cx, cy = center if center else lens_center()
    r = 0.18 * U
    ring = 0.034 * U
    # Linse: vergrößerter Ausschnitt
    box = (int(cx - r / zoom), int(cy - r / zoom), int(cx + r / zoom), int(cy + r / zoom))
    lens = img.crop(box).resize((int(2 * r), int(2 * r)), Image.LANCZOS)
    lens = Image.blend(lens, Image.new('RGB', lens.size, (210, 240, 245)), 0.03)
    lm = Image.new('L', lens.size, 0)
    ImageDraw.Draw(lm).ellipse((0, 0, lens.size[0] - 1, lens.size[1] - 1), fill=255)
    # Griff mit Schatten
    a = math.radians(45)
    hx0, hy0 = cx + (r + ring * 0.6) * math.cos(a), cy + (r + ring * 0.6) * math.sin(a)
    hx1, hy1 = cx + (r + 0.30 * U) * math.cos(a), cy + (r + 0.30 * U) * math.sin(a)
    gm = Image.new('L', (N, N), 0)
    gd = ImageDraw.Draw(gm)
    gd.line((hx0, hy0, hx1, hy1), fill=255, width=int(0.062 * U))
    gd.ellipse((hx1 - 0.031 * U, hy1 - 0.031 * U, hx1 + 0.031 * U, hy1 + 0.031 * U), fill=255)
    rm = Image.new('L', (N, N), 0)
    ImageDraw.Draw(rm).ellipse((cx - r - ring, cy - r - ring, cx + r + ring, cy + r + ring), fill=255)
    allm = ImageChops.lighter(gm, rm)
    FG.append(allm)
    img = shadow(img, allm, (int(0.014 * U), int(0.024 * U)), 0.022 * U, 0.6)
    # Griff: dunkel, mit Lichtkante
    # Eiche dunkel: warmes Braun mit Maserung längs des Griffs
    handle = gradient(N, (128, 86, 50), (84, 54, 28))
    img = Image.composite(handle, img, gm)
    grain = Image.new('L', (N, N), 0)
    gdr = ImageDraw.Draw(grain)
    nx, ny = -math.sin(a), math.cos(a)            # quer zum Griff
    rng = np.random.default_rng(3)
    for i in range(9):
        o = (i - 4) * 0.0062 * U + rng.normal(0, 0.0012 * U)
        t0, t1 = rng.uniform(0.0, 0.25), rng.uniform(0.6, 1.0)
        p0 = (hx0 + (hx1 - hx0) * t0 + nx * o, hy0 + (hy1 - hy0) * t0 + ny * o)
        p1 = (hx0 + (hx1 - hx0) * t1 + nx * o, hy0 + (hy1 - hy0) * t1 + ny * o)
        gdr.line((*p0, *p1), fill=int(rng.uniform(70, 140)), width=max(1, int(0.0025 * U)))
    grain = ImageChops.multiply(blur(grain, SS * 0.8), gm)
    img = Image.composite(Image.new('RGB', (N, N), (52, 32, 16)), img, grain)
    hl = Image.new('L', (N, N), 0)
    off = 0.014 * U
    ImageDraw.Draw(hl).line((hx0 - off, hy0 + off * 0.2, hx1 - off, hy1 + off * 0.2), fill=110, width=int(0.012 * U))
    hl = blur(ImageChops.multiply(hl, erode(gm, 0.01 * U)), SS * 2)
    img = Image.composite(Image.new('RGB', (N, N), (255, 255, 255)), img, hl)
    # Hülse zwischen Ring und Griff
    cm = Image.new('L', (N, N), 0)
    c0 = (cx + (r + ring * 0.4) * math.cos(a), cy + (r + ring * 0.4) * math.sin(a))
    c1 = (cx + (r + ring * 0.4 + 0.06 * U) * math.cos(a), cy + (r + ring * 0.4 + 0.06 * U) * math.sin(a))
    ImageDraw.Draw(cm).line((*c0, *c1), fill=255, width=int(0.072 * U))
    img = Image.composite(gradient(N, (226, 232, 236), (150, 160, 168)), img, cm)
    # Metallring
    img = Image.composite(gradient(N, (240, 244, 246), (160, 172, 180)), img, rm)
    # Glas
    img.paste(lens, (int(cx - r), int(cy - r)), lm)
    # innerer Schatten am Glasrand und Glanz
    glow = Image.new('L', (N, N), 0)
    gdraw = ImageDraw.Draw(glow)
    gdraw.ellipse((cx - r, cy - r, cx + r, cy + r), outline=120, width=int(0.02 * U))
    glow = blur(glow, 0.012 * U)
    inside = Image.new('L', (N, N), 0)
    ImageDraw.Draw(inside).ellipse((cx - r, cy - r, cx + r, cy + r), fill=255)
    glow = ImageChops.multiply(glow, inside)
    img = Image.composite(Image.new('RGB', (N, N), (20, 20, 24)), img, glow)
    shine = Image.new('L', (N, N), 0)
    ImageDraw.Draw(shine).arc((cx - r * 0.80, cy - r * 0.80, cx + r * 0.80, cy + r * 0.80), 205, 250,
                              fill=120, width=int(0.016 * U))
    shine = blur(shine, SS * 4)
    img = Image.composite(Image.new('RGB', (N, N), (255, 255, 255)), img, shine)
    # dunkle Außenkante am Ring
    ol = Image.new('L', (N, N), 0)
    ImageDraw.Draw(ol).ellipse((cx - r - ring, cy - r - ring, cx + r + ring, cy + r + ring), outline=150, width=SS * 3)
    ImageDraw.Draw(ol).ellipse((cx - r, cy - r, cx + r, cy + r), outline=120, width=SS * 2)
    img = Image.composite(Image.new('RGB', (N, N), (60, 70, 78)), img, ol)
    return img


if __name__ == '__main__':
    target = sys.argv[1] if len(sys.argv) > 1 else 'Puzzleknecht/Assets.xcassets/AppIcon.appiconset/AppIcon.png'
    if VARIANT == 'b':
        big = magnifier(board_scene(), center=board_hole_center(), zoom=1.35)
    else:
        big = magnifier(scene())
    # gleichmäßiger Rand: Quadrat um Teil und Lupe, auf allen Seiten MARGIN Abstand
    fg = FG[0]
    for m in FG[1:]:
        fg = ImageChops.lighter(fg, m)
    x0, y0, x1, y1 = fg.getbbox()
    side = max(x1 - x0, y1 - y0) / (1 - 2 * MARGIN)
    if CROP_SIDE:
        side = CROP_SIDE * U       # feste Größe: Lupe bleibt gleich groß, auch wenn das Puzzle kleiner wird
    print('Seitenlänge des Zuschnitts:', round(side / U, 4), 'U')
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    box = (int(cx - side / 2), int(cy - side / 2), int(cx + side / 2), int(cy + side / 2))
    assert box[0] >= 0 and box[1] >= 0 and box[2] <= N and box[3] <= N, box
    icon = big.crop(box).resize((1024, 1024), Image.LANCZOS)
    icon.save(target, optimize=True)
    print('geschrieben:', target)
