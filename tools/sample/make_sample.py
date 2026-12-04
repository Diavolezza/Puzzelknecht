#!/usr/bin/env python3
"""Builds the sample puzzle that ships with the app (and the extra motifs for the App Store screenshots).

Motif: Pieter Bruegel the Elder, The Tower of Babel (1563, Kunsthistorisches Museum Vienna), public domain.
Source file: tools/sample/source/babel.jpg, from Wikimedia Commons ("Pieter Bruegel the Elder - The Tower of
Babel (Vienna) - Google Art Project - edited.jpg"), cut to 4:3.
Screenshot motifs (public domain): Edvard Munch, The Scream (1893), from jcjohnson/neural-style;
J. M. W. Turner, a shipwreck painting known as "The Shipwreck of the Minotaur" (about 1810), from
lengstrom/fast-style-transfer (examples/style).
The three piece photos are drawn from the motif: a jigsaw shape with knobs, slightly turned, a little
colour shift and a soft shadow on a plain table. They are not photos of a real puzzle.

Usage: python3 tools/sample/make_sample.py [SOURCE_DIR]
  SOURCE_DIR (default tools/sample/source) contains babel.jpg; for the screenshot motifs also
  the_scream.jpg and the_shipwreck_of_the_minotaur.jpg. Writes Puzzleknecht/Sample/*.jpg and, if those two are
  there, tools/sample/screenshot-motifs/*.jpg.
"""
import math, pathlib, sys
import cv2
import numpy as np

ROOT = pathlib.Path(__file__).resolve().parents[2]
OUT = ROOT / "Puzzleknecht" / "Sample"
COLS, ROWS = 20, 15          # 300 pieces, square cells on a 4:3 motif
WIDTH = 2048                 # width of the motif in the app


def enlarge(img, width):
    h, w = img.shape[:2]
    big = cv2.resize(img, (width, round(h * width / w)), interpolation=cv2.INTER_LANCZOS4)
    blur = cv2.GaussianBlur(big, (0, 0), 1.2)
    return cv2.addWeighted(big, 1.35, blur, -0.35, 0)      # mild unsharp mask


def poster(src_dir):
    src = cv2.imread(str(src_dir / "babel.jpg"))
    h, w = src.shape[:2]
    cw = round(h * 4 / 3)
    x0 = (w - cw) // 2
    crop = src[:, x0:x0 + cw]
    # a sharp source only needs scaling, a small one gets the mild sharpening of enlarge()
    if crop.shape[1] >= WIDTH:
        return cv2.resize(crop, (WIDTH, round(crop.shape[0] * WIDTH / crop.shape[1])), interpolation=cv2.INTER_AREA)
    return enlarge(crop, WIDTH)


def piece_mask(cell, tabs, scale):
    """Mask of one piece in a square of (1 + 2 * 0.4) cells; tabs = (top, right, bottom, left),
    +1 knob out, -1 knob in, 0 straight edge."""
    m = 0.4
    c = cell * scale
    o = m * c
    size = round(c * (1 + 2 * m))
    mask = np.zeros((size, size), np.uint8)
    cv2.rectangle(mask, (round(o), round(o)), (round(o + c), round(o + c)), 255, -1)
    r, d, neck = 0.15 * c, 0.2 * c, 0.09 * c
    centre = (o + c / 2, o + c / 2)
    for side, t in enumerate(tabs):
        if t == 0:
            continue
        ang = [-math.pi / 2, 0, math.pi / 2, math.pi][side]       # outward direction
        ux, uy = math.cos(ang), math.sin(ang)
        ex, ey = centre[0] + ux * c / 2, centre[1] + uy * c / 2  # middle of that edge
        hx, hy = ex + t * ux * d, ey + t * uy * d                # centre of the knob head
        colour = 255 if t > 0 else 0
        cv2.circle(mask, (round(hx), round(hy)), round(r), colour, -1, cv2.LINE_AA)
        px, py = -uy, ux
        a = (ex - t * ux * 2, ey - t * uy * 2)
        poly = np.array([[a[0] + px * neck, a[1] + py * neck], [a[0] - px * neck, a[1] - py * neck],
                         [hx - px * neck, hy - py * neck], [hx + px * neck, hy + py * neck]], np.int32)
        cv2.fillConvexPoly(mask, poly, colour, cv2.LINE_AA)
    mask = cv2.GaussianBlur(mask, (0, 0), 0.02 * c)
    return (mask > 127).astype(np.uint8) * 255


def table(w, h, rng):
    base = np.array([214, 222, 226], np.float32)              # light grey-beige (BGR)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    light = 1.0 - 0.10 * ((xx / w - 0.3) ** 2 + (yy / h - 0.2) ** 2)
    img = base[None, None, :] * light[..., None]
    grain = cv2.GaussianBlur(rng.normal(0, 6, (h, w)).astype(np.float32), (0, 0), 1.5)
    return img + grain[..., None]


def piece_photo(motif, row, col, tabs, turn, tilt, seed):
    rng = np.random.default_rng(seed)
    W = motif.shape[1]
    cell = W / COLS
    scale = 3.6                                               # piece body about 370 px
    mask = piece_mask(cell, tabs, scale)
    size = mask.shape[0]
    # motif around the cell, enlarged to the photo's scale
    m = 0.4 * cell
    x0, y0 = col * cell - m, row * cell - m
    M = np.array([[scale, 0, -x0 * scale], [0, scale, -y0 * scale]], np.float32)
    art = cv2.warpAffine(motif, M, (size, size), flags=cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT)
    # print and photo differ a little: warmer, a bit brighter, slightly soft, some noise
    art = art.astype(np.float32)
    art = art * np.array([0.95, 1.0, 1.06]) + 6
    art = cv2.GaussianBlur(art, (0, 0), 0.8)
    art += rng.normal(0, 3, art.shape)
    # cardboard edge: a thin darker rim
    rim = cv2.subtract(mask, cv2.erode(mask, np.ones((5, 5), np.uint8)))
    art[rim > 0] *= 0.7
    # turn the piece (quarter turns plus a small tilt)
    rot = cv2.getRotationMatrix2D((size / 2, size / 2), turn * 90 + tilt, 1)
    art = cv2.warpAffine(art, rot, (size, size), flags=cv2.INTER_CUBIC)
    mask = cv2.warpAffine(mask, rot, (size, size), flags=cv2.INTER_LINEAR)
    # place on the table, a little off centre, with a soft shadow
    w, h = 1200, 1600
    photo = table(w, h, rng)
    cx, cy = w // 2 + int(rng.integers(-60, 60)), h // 2 + int(rng.integers(-80, 40))
    x, y = cx - size // 2, cy - size // 2
    a = mask.astype(np.float32) / 255
    shadow = cv2.GaussianBlur(a, (0, 0), 14)
    sh = np.zeros((h, w), np.float32)
    sh[y + 12:y + 12 + size, x + 8:x + 8 + size] = shadow
    photo *= (1 - 0.35 * sh)[..., None]
    roi = photo[y:y + size, x:x + size]
    photo[y:y + size, x:x + size] = roi * (1 - a[..., None]) + art * a[..., None]
    return np.clip(photo, 0, 255).astype(np.uint8)


# row, column (from 0), tabs (top, right, bottom, left), quarter turns, tilt in degrees
PIECES = [
    (3, 11, (1, -1, 1, -1), 0, 3),     # red arches of the tower
    (12, 17, (-1, 1, -1, 1), 1, -4),   # ship in the harbour
    (11, 3, (1, 1, -1, -1), 2, 2),     # the king and his followers
]

if __name__ == "__main__":
    src_dir = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else ROOT / "tools" / "sample" / "source"
    OUT.mkdir(parents=True, exist_ok=True)
    motif = poster(src_dir)
    cv2.imwrite(str(OUT / "sample-poster.jpg"), motif, [cv2.IMWRITE_JPEG_QUALITY, 88])
    for i, (r, c, tabs, turn, tilt) in enumerate(PIECES, 1):
        cv2.imwrite(str(OUT / f"sample-piece-{i}.jpg"), piece_photo(motif, r, c, tabs, turn, tilt, i),
                    [cv2.IMWRITE_JPEG_QUALITY, 85])
    print("pieces at", [(r + 1, c + 1) for r, c, *_ in PIECES], "(row, column, counted from 1)")
    # extra motifs, only for the App Store screenshots (not part of the app)
    shots = ROOT / "tools" / "sample" / "screenshot-motifs"
    shots.mkdir(parents=True, exist_ok=True)
    for name, out in [("the_scream.jpg", "scream.jpg"), ("the_shipwreck_of_the_minotaur.jpg", "shipwreck.jpg")]:
        img = cv2.imread(str(src_dir / name))
        if img is not None:
            cv2.imwrite(str(shots / out), enlarge(img, 1600), [cv2.IMWRITE_JPEG_QUALITY, 88])
