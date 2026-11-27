#!/usr/bin/env python3
"""
Puzzelknecht - Machbarkeitstest

Findet für Fotos einzelner Puzzleteile die wahrscheinlichsten Positionen im
Bild der Schachtel (oder des Posters) und gibt Platz 1-3 mit Wahrscheinlichkeit aus.

Zwei Verfahren:
  tm    Template Matching (normierte Kreuzkorrelation mit Maske), nur OpenCV
  dino  Bild-Embeddings mit DINOv2 (braucht torch + transformers)

Aufruf (Beispiele):
  python3 puzzle_probe.py --box schachtel.jpg --pieces teile/ --count 1000
  python3 puzzle_probe.py --box schachtel.jpg --pieces teile/ --grid 40x25 --method beide

Wahrheit (optional): Enthält ein Dateiname "r12c30" oder "r12_c30" (Reihe 12,
Spalte 30, ab 1 gezählt, Reihe 1 = oben, Spalte 1 = links), wertet das Skript
Treffer auf Platz 1 und unter den ersten 3 aus.
"""

import argparse
import csv
import math
import re
import sys
from pathlib import Path

import cv2
import numpy as np

IMG_EXT = {".jpg", ".jpeg", ".png", ".heic", ".webp", ".tif", ".tiff", ".bmp"}


# ----------------------------------------------------------------------------
# Hilfsfunktionen Bild
# ----------------------------------------------------------------------------

def load_image(path):
    path = Path(path)
    img = cv2.imread(str(path), cv2.IMREAD_COLOR)
    if img is None and path.suffix.lower() == ".heic":
        try:
            from PIL import Image, ImageOps
            from pillow_heif import register_heif_opener
            register_heif_opener()
            pil = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
            img = cv2.cvtColor(np.array(pil), cv2.COLOR_RGB2BGR)
        except ImportError:
            sys.exit(f"HEIC-Datei {path.name}: bitte 'pip install pillow pillow-heif' "
                     "oder die Fotos als JPG exportieren.")
    if img is None:
        sys.exit(f"Kann {path} nicht lesen.")
    return img


def resize_max(img, max_side):
    h, w = img.shape[:2]
    f = max_side / max(h, w)
    if f >= 1:
        return img, 1.0
    return cv2.resize(img, (round(w * f), round(h * f)), interpolation=cv2.INTER_AREA), f


def gray_world(img, mask=None):
    """Weißabgleich nach der Gray-World-Annahme (nur über die Maske, falls gegeben)."""
    f = img.astype(np.float32)
    sel = f[mask > 0] if mask is not None else f.reshape(-1, 3)
    means = sel.mean(axis=0) + 1e-6
    f *= means.mean() / means
    return np.clip(f, 0, 255).astype(np.uint8)


def order_quad(pts):
    pts = pts.reshape(4, 2).astype(np.float32)
    s = pts.sum(1)
    d = np.diff(pts, axis=1).ravel()
    return np.array([pts[np.argmin(s)], pts[np.argmin(d)], pts[np.argmax(s)], pts[np.argmax(d)]])


def quad_from_hull(hull, area_min):
    """Vier Ecken aus einer konvexen Hülle (Douglas-Peucker mit wachsender Toleranz)."""
    peri = cv2.arcLength(hull, True)
    for eps in np.linspace(0.005, 0.1, 40):
        approx = cv2.approxPolyDP(hull, eps * peri, True)
        if len(approx) == 4 and cv2.contourArea(approx) > area_min:
            return approx
        if len(approx) < 4:
            break
    return None


def rectify_box(img):
    """Sucht Schachteldeckel/Poster (hebt sich farblich vom Untergrund ab) und entzerrt ihn.
    Liefert (Bild, gefunden?)."""
    small, f = resize_max(img, 1200)
    h, w = small.shape[:2]
    lab = cv2.cvtColor(cv2.GaussianBlur(small, (5, 5), 0), cv2.COLOR_BGR2LAB).astype(np.float32)
    b = max(4, int(0.015 * min(h, w)))
    border = np.concatenate([lab[:b].reshape(-1, 3), lab[-b:].reshape(-1, 3),
                             lab[:, :b].reshape(-1, 3), lab[:, -b:].reshape(-1, 3)])
    bg = np.median(border, axis=0)
    spread = np.median(np.linalg.norm(border - bg, axis=1))   # robust, falls Motiv bis an den Bildrand reicht
    dist = np.linalg.norm(lab - bg, axis=2)
    m = (dist > max(15.0, 2.5 * spread)).astype(np.uint8) * 255
    k = max(5, int(0.02 * min(h, w)) | 1)
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((k, k), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((k, k), np.uint8))
    cnts, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    quad = None
    if cnts:
        c = max(cnts, key=cv2.contourArea)
        if cv2.contourArea(c) > 0.2 * h * w:
            quad = quad_from_hull(cv2.convexHull(c), 0.2 * h * w)
    if quad is None:
        return img, False
    q = order_quad(quad) / f
    wa = np.linalg.norm(q[1] - q[0]); wb = np.linalg.norm(q[2] - q[3])
    ha = np.linalg.norm(q[3] - q[0]); hb = np.linalg.norm(q[2] - q[1])
    W, H = int(max(wa, wb)), int(max(ha, hb))
    M = cv2.getPerspectiveTransform(q, np.float32([[0, 0], [W - 1, 0], [W - 1, H - 1], [0, H - 1]]))
    out = cv2.warpPerspective(img, M, (W, H))
    mg = max(2, int(0.004 * max(W, H)))          # Kante wegschneiden
    return out[mg:H - mg, mg:W - mg], True


def guess_grid(count, aspect):
    """Reihen x Spalten mit rows*cols ≈ count und annähernd quadratischen Teilen."""
    best = None
    for cols in range(1, count + 1):
        rows = max(1, round(count / cols))
        err = abs(math.log((cols / rows) / aspect)) + 3 * abs(rows * cols - count) / count
        if best is None or err < best[0]:
            best = (err, rows, cols)
    return best[1], best[2]


# ----------------------------------------------------------------------------
# Teil freistellen und ausrichten
# ----------------------------------------------------------------------------

def segment_piece(img):
    """Maske des Teils. Annahme: Teil liegt auf einem einfarbigen, kontrastierenden Untergrund."""
    lab = cv2.cvtColor(img, cv2.COLOR_BGR2LAB).astype(np.float32)
    h, w = img.shape[:2]
    b = max(5, int(0.03 * min(h, w)))
    border = np.concatenate([lab[:b].reshape(-1, 3), lab[-b:].reshape(-1, 3),
                             lab[:, :b].reshape(-1, 3), lab[:, -b:].reshape(-1, 3)])
    bg = np.median(border, axis=0)
    # Untergrund örtlich schätzen (Vignettierung, Lichtverlauf): Median mit großem Fenster -
    # das Teil ist kleiner als das halbe Fenster und fällt dabei heraus
    lab8 = cv2.cvtColor(img, cv2.COLOR_BGR2LAB)
    small, f = resize_max(lab8, 160)
    k = int(0.6 * min(small.shape[:2])) | 1
    bg_local = cv2.merge([cv2.medianBlur(small[..., i].copy(), k) for i in range(3)])
    bg_local = cv2.resize(bg_local, (w, h), interpolation=cv2.INTER_LINEAR).astype(np.float32)
    # Helligkeit schwach gewichten: Schatten und Maserung ändern vor allem L, kaum den Farbton
    wl = np.array([0.35, 1.0, 1.0], np.float32)
    dist = np.linalg.norm((lab - bg_local) * wl, axis=2)
    dist8 = np.clip(dist * 255 / max(np.percentile(dist, 99.5), 1), 0, 255).astype(np.uint8)
    dist8 = cv2.GaussianBlur(dist8, (5, 5), 0)
    _, m = cv2.threshold(dist8, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)

    # GrabCut zur Verfeinerung (hilft, wenn Teilfarben dem Untergrund ähneln)
    gc = np.full((h, w), cv2.GC_PR_BGD, np.uint8)
    gc[m > 0] = cv2.GC_PR_FGD
    gc[cv2.erode(m, np.ones((15, 15), np.uint8)) > 0] = cv2.GC_FGD
    gc[:b] = gc[-b:] = cv2.GC_BGD
    gc[:, :b] = gc[:, -b:] = cv2.GC_BGD
    try:
        bgd, fgd = np.zeros((1, 65), np.float64), np.zeros((1, 65), np.float64)
        cv2.grabCut(img, gc, None, bgd, fgd, 4, cv2.GC_INIT_WITH_MASK)
        m = np.where((gc == cv2.GC_FGD) | (gc == cv2.GC_PR_FGD), 255, 0).astype(np.uint8)
    except cv2.error:
        pass

    # Schatten entfernen: Farbton wie der Untergrund, aber dunkler (sehr dunkle Teile bleiben)
    dab = np.linalg.norm(lab[..., 1:] - bg_local[..., 1:], axis=2)
    shadow = (dab < 9) & (lab[..., 0] < bg_local[..., 0] - 4) & (lab[..., 0] > 0.4 * bg_local[..., 0])
    # nur in einem Saum am Außenrand der Maske - beige Teile haben innen Tischfarbe
    filled = np.zeros_like(m)
    cs, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    if cs:
        cbig = max(cs, key=cv2.contourArea)
        cv2.drawContours(filled, [cbig], -1, 255, cv2.FILLED)
        band = max(3, int(0.09 * math.sqrt(cv2.contourArea(cbig))) | 1)
        core = cv2.erode(filled, np.ones((band, band), np.uint8))
        m[shadow & (core == 0)] = 0

    k = max(3, int(0.006 * min(h, w)) | 1)
    m = cv2.morphologyEx(m, cv2.MORPH_OPEN, np.ones((k, k), np.uint8))
    m = cv2.morphologyEx(m, cv2.MORPH_CLOSE, np.ones((k, k), np.uint8))
    cnts, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
    cnts = [c for c in cnts if cv2.contourArea(c) >= 0.01 * h * w]
    if not cnts:
        return None, None

    def touches_border(c):
        x, y, cw, ch = cv2.boundingRect(c)
        e = b + 3            # Randstreifen ist als Hintergrund vorbelegt
        return x <= e or y <= e or x + cw >= w - e or y + ch >= h - e
    inner = [c for c in cnts if not touches_border(c)]   # das Teil liegt im Bild, Dielen/Kanten nicht
    c = max(inner or cnts, key=cv2.contourArea)
    out = np.zeros_like(m)
    cv2.drawContours(out, [c], -1, 255, cv2.FILLED)
    return out, c


def grid_angle(contour):
    """Ausrichtung des Teils (0..90°) aus der Richtung der geraden Konturstücke."""
    pts = contour.reshape(-1, 2).astype(np.float32)
    n = len(pts)
    step = max(2, n // 200)
    d = np.roll(pts, -step, axis=0) - pts
    ang = (np.degrees(np.arctan2(d[:, 1], d[:, 0])) % 90.0)
    length = np.linalg.norm(d, axis=1)
    hist, _ = np.histogram(ang, bins=90, range=(0, 90), weights=length)
    hist = np.convolve(np.concatenate([hist[-3:], hist, hist[:3]]), np.ones(7) / 7, "same")[3:-3]
    i = int(np.argmax(hist))
    # Subgrad-Verfeinerung
    l, r = hist[(i - 1) % 90], hist[(i + 1) % 90]
    off = 0.5 * (l - r) / (l - 2 * hist[i] + r + 1e-9)
    return (i + 0.5 + off) % 90.0


def refine_angle(mask, angle, span=8.0, step=0.25):
    """Feinausrichtung: der Winkel, bei dem Zeilen- und Spaltenprofil der Maske
    die schärfsten Sprünge haben (gerade Kanten liegen dann genau achsparallel)."""
    small, f = resize_max(mask, 300)
    best = (-1, angle)
    for a in np.arange(angle - span, angle + span + 1e-6, step):
        m = rotate_bound(small, a, cv2.INTER_LINEAR).astype(np.float32) / 255
        score = (np.diff(m.sum(0)) ** 2).sum() + (np.diff(m.sum(1)) ** 2).sum()
        if score > best[0]:
            best = (score, a)
    return best[1]


def rotate_bound(img, angle, interp=cv2.INTER_LINEAR):
    h, w = img.shape[:2]
    M = cv2.getRotationMatrix2D((w / 2, h / 2), angle, 1.0)
    cos, sin = abs(M[0, 0]), abs(M[0, 1])
    nw, nh = int(h * sin + w * cos), int(h * cos + w * sin)
    M[0, 2] += nw / 2 - w / 2
    M[1, 2] += nh / 2 - h / 2
    return cv2.warpAffine(img, M, (nw, nh), flags=interp, borderValue=0)


def body_rect(mask):
    """Körper des Teils (ohne Nasen) über Spalten-/Zeilenprofile der Maske.
    Liefert (x0, y0, x1, y1) und pro Seite 'flach' (Randteil) ja/nein."""
    side_est = math.sqrt(max(cv2.countNonZero(mask), 1))
    col = (mask > 0).sum(0)
    row = (mask > 0).sum(1)
    thr = 0.5 * side_est
    cs = np.where(col > thr)[0]
    rs = np.where(row > thr)[0]
    if len(cs) == 0 or len(rs) == 0:
        h, w = mask.shape
        return (0, 0, w, h), dict(left=False, right=False, top=False, bottom=False)
    x0, x1, y0, y1 = cs[0], cs[-1] + 1, rs[0], rs[-1] + 1
    bw, bh = x1 - x0, y1 - y0
    nz = np.nonzero(mask)
    mx0, mx1, my0, my1 = nz[1].min(), nz[1].max() + 1, nz[0].min(), nz[0].max() + 1

    def flat(edge_profile, extent_outside, length):
        # flach = keine Nase nach außen und Kante (fast) durchgehend gefüllt
        return extent_outside <= 0.06 * length and edge_profile >= 0.88 * length

    strip = max(1, int(0.04 * bw))
    flats = dict(
        left=flat(col[x0:x0 + strip].mean(), x0 - mx0, bh),
        right=flat(col[x1 - strip:x1].mean(), mx1 - x1, bh),
        top=flat(row[y0:y0 + strip].mean(), y0 - my0, bw),
        bottom=flat(row[y1 - strip:y1].mean(), my1 - y1, bw),
    )
    return (x0, y0, x1, y1), flats


class Piece:
    """Freigestelltes, ausgerichtetes Teil in 4 Drehungen."""

    def __init__(self, path, max_side=1400):
        self.path = Path(path)
        self.name = self.path.stem
        full = load_image(path)
        img, f = resize_max(full, max_side)
        mask, contour = segment_piece(img)
        if mask is None:
            raise ValueError("Teil nicht freigestellt (Untergrund zu unruhig oder zu ähnlich?)")
        # Teil klein im Bild: Ausschnitt um das Teil in voller Auflösung neu freistellen
        x, y, bw, bh = cv2.boundingRect(contour)
        if max(bw, bh) < 0.45 * max_side and f < 1:
            mgn = 0.6 * max(bw, bh)
            X0, Y0 = int(max(0, (x - mgn) / f)), int(max(0, (y - mgn) / f))
            X1 = int(min(full.shape[1], (x + bw + mgn) / f))
            Y1 = int(min(full.shape[0], (y + bh + mgn) / f))
            crop, _ = resize_max(full[Y0:Y1, X0:X1], max_side)
            m2, c2 = segment_piece(crop)
            if m2 is not None:
                img, mask, contour = crop, m2, c2
        self.raw, self.raw_mask, self.contour = img, mask, contour
        angle = grid_angle(contour)
        if angle > 45:
            angle -= 90
        angle = refine_angle(mask, angle)
        self.angle = angle
        rimg = rotate_bound(img, angle)
        rmask = rotate_bound(mask, angle, cv2.INTER_NEAREST)
        x, y, w, h = cv2.boundingRect(rmask)
        pad = 4
        y0, x0 = max(0, y - pad), max(0, x - pad)
        self.img = rimg[y0:y + h + pad, x0:x + w + pad]
        self.mask = (rmask[y0:y + h + pad, x0:x + w + pad] > 127).astype(np.uint8) * 255
        self.rot = []   # Liste von (bild, maske, körper, flats) für k*90°
        for k in range(4):
            im = np.ascontiguousarray(np.rot90(self.img, k))
            mk = np.ascontiguousarray(np.rot90(self.mask, k))
            br, fl = body_rect(mk)
            self.rot.append((im, mk, br, fl))

    def debug_image(self):
        im, mk, (x0, y0, x1, y1), fl = self.rot[0]
        vis = im.copy()
        cnts, _ = cv2.findContours(mk, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_NONE)
        cv2.drawContours(vis, cnts, -1, (0, 255, 0), 2)
        cv2.rectangle(vis, (int(x0), int(y0)), (int(x1), int(y1)), (0, 0, 255), 2)
        txt = "flach: " + (",".join(k for k, v in fl.items() if v) or "-")
        cv2.putText(vis, txt, (5, 20), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 0, 255), 2)
        return vis


# ----------------------------------------------------------------------------
# Referenz (Schachtel)
# ----------------------------------------------------------------------------

class Reference:
    def __init__(self, path, count=None, grid=None, cell=56, rectify=True):
        img = load_image(path)
        self.rectified = False
        if rectify:
            img, self.rectified = rectify_box(img)
        h, w = img.shape[:2]
        if grid:
            self.rows, self.cols = grid
        else:
            self.rows, self.cols = guess_grid(count, w / h)
        # Zellen dürfen rechteckig sein (40 x 25 Teile auf 68 x 48,5 cm: 1,70 x 1,94 cm).
        # 'cell' ist das geometrische Mittel; Breite und Höhe folgen aus Motiv und Raster.
        self.cell = cell
        ratio = (w / self.cols) / (h / self.rows)          # Zellbreite / Zellhöhe
        self.cellx = max(4, int(round(cell * math.sqrt(ratio))))
        self.celly = max(4, int(round(cell / math.sqrt(ratio))))
        W, H = self.cols * self.cellx, self.rows * self.celly
        self.img = cv2.resize(img, (W, H), interpolation=cv2.INTER_AREA if W < w else cv2.INTER_CUBIC)
        self._rect = img   # entzerrtes Original, für das DINO-Arbeitsbild
        self.pad = int(0.6 * cell)
        self.padded = cv2.copyMakeBorder(self.img, self.pad, self.pad, self.pad, self.pad, cv2.BORDER_REPLICATE)

    def image_at(self, cell):
        """Entzerrtes Poster mit 'cell' Pixeln pro Rasterzelle."""
        h, w = self._rect.shape[:2]
        W, H = self.cols * cell, self.rows * cell
        return cv2.resize(self._rect, (W, H), interpolation=cv2.INTER_AREA if W < w else cv2.INTER_CUBIC)

    def edge_ok(self, flats):
        """Bool-Matrix rows x cols: Positionen, die zur Randinformation des Teils passen."""
        r = np.arange(self.rows)[:, None]
        c = np.arange(self.cols)[None, :]
        ok = np.ones((self.rows, self.cols), bool)
        for side, at_border in (("top", r == 0), ("bottom", r == self.rows - 1),
                                ("left", c == 0), ("right", c == self.cols - 1)):
            at_border = np.broadcast_to(at_border, ok.shape)
            ok &= at_border if flats[side] else ~at_border
        return ok


# ----------------------------------------------------------------------------
# Verfahren 1: Template Matching
# ----------------------------------------------------------------------------

def to_log(img):
    """Logarithmiertes Bild: ein Farbstich (Faktor je Kanal) wird zur Konstanten,
    die die normierte Kreuzkorrelation je Kanal herausrechnet."""
    return np.log1p(img.astype(np.float32))


EDGE_PENALTY = {"tm": 0.15, "dino": 0.08}   # Abzug, wenn die Randform nicht zur Position passt


SEARCH_WINDOW = 0.6   # Suchfenster als Anteil einer Zelle; Poster und Puzzle decken sich nicht exakt


def score_tm(ref, piece, scales=(0.92, 1.0, 1.08), use_edges=True, blur=1.5):
    cell = ref.cell
    best = np.full((ref.rows, ref.cols), -np.inf, np.float32)
    best_k = np.zeros((ref.rows, ref.cols), np.int8)
    refb = to_log(cv2.GaussianBlur(ref.padded, (0, 0), blur) if blur else ref.padded)
    cy = (np.arange(ref.rows) + 0.5) * ref.celly + ref.pad
    cx = (np.arange(ref.cols) + 0.5) * ref.cellx + ref.pad
    winx = max(3, int(SEARCH_WINDOW * ref.cellx) | 1)
    winy = max(3, int(SEARCH_WINDOW * ref.celly) | 1)
    for k, (im, mk, (x0, y0, x1, y1), flats) in enumerate(piece.rot):
        body = math.sqrt((x1 - x0) * (y1 - y0))          # geometrisches Mittel, passend zu 'cell'
        ok = ref.edge_ok(flats) if use_edges else np.ones_like(best, bool)
        for s in scales:
            f = s * cell / body
            tw, th = max(8, round(im.shape[1] * f)), max(8, round(im.shape[0] * f))
            tpl = cv2.resize(im, (tw, th), interpolation=cv2.INTER_AREA)
            if blur:
                tpl = cv2.GaussianBlur(tpl, (0, 0), blur)
            tpl = to_log(tpl)
            m = cv2.resize(mk, (tw, th), interpolation=cv2.INTER_NEAREST)
            er = max(3, int(0.06 * s * cell) | 1)        # Schnittkante und Restschatten nicht vergleichen
            m = cv2.erode(m, np.ones((er, er), np.uint8))
            if th >= refb.shape[0] or tw >= refb.shape[1]:
                continue
            R = cv2.matchTemplate(refb, tpl, cv2.TM_CCOEFF_NORMED, mask=m)
            R = np.nan_to_num(R, nan=-1.0, posinf=-1.0, neginf=-1.0)
            R = cv2.dilate(R, np.ones((winy, winx), np.uint8))   # kleine Lagefehler zulassen
            bcx, bcy = 0.5 * (x0 + x1) * f, 0.5 * (y0 + y1) * f
            ys = np.clip(np.round(cy - bcy).astype(int), 0, R.shape[0] - 1)
            xs = np.clip(np.round(cx - bcx).astype(int), 0, R.shape[1] - 1)
            S = R[np.ix_(ys, xs)].copy()
            S[~ok] -= EDGE_PENALTY["tm"]
            upd = S > best
            best[upd] = S[upd]
            best_k[upd] = k
    return best, best_k


# ----------------------------------------------------------------------------
# Verfahren 2: DINOv2-Embeddings
# ----------------------------------------------------------------------------

class Dino:
    def __init__(self, model_name="facebook/dinov2-small"):
        try:
            import torch
            from transformers import AutoModel
        except ImportError:
            sys.exit("Für --method dino bitte 'pip install torch transformers' ausführen.")
        self.torch = torch
        self.dev = "mps" if torch.backends.mps.is_available() else ("cuda" if torch.cuda.is_available() else "cpu")
        self.model = AutoModel.from_pretrained(model_name).to(self.dev).eval()
        self.mean = np.array([0.485, 0.456, 0.406], np.float32)
        self.std = np.array([0.229, 0.224, 0.225], np.float32)

    def tokens(self, crops, size=224, batch=32):
        """Patch-Tokens je Ausschnitt: (N, 16*16, D) bei 224 px und Patchgröße 14."""
        out = []
        for i in range(0, len(crops), batch):
            arr = np.stack([cv2.resize(cv2.cvtColor(c, cv2.COLOR_BGR2RGB), (size, size),
                                       interpolation=cv2.INTER_CUBIC).astype(np.float32) / 255
                            for c in crops[i:i + batch]])
            arr = (arr - self.mean) / self.std
            x = self.torch.from_numpy(arr).permute(0, 3, 1, 2).to(self.dev)
            with self.torch.no_grad():
                hs = self.model(pixel_values=x).last_hidden_state
            out.append(hs[:, 1:].float().cpu().numpy().astype(np.float16))   # ohne CLS-Token
        return np.concatenate(out)


DINO_CELL = 144   # Pixel pro Rasterzelle für den DINO-Vergleich (Poster und Teil gleich groß)
DINO_GRID = 16    # 224 px / Patchgröße 14
DINO_SHIFT = 2    # zulässige Verschiebung in Feldern (Ungenauigkeit der Körpermitte)
DINO_KEY = 4      # Version des Caches; ändern, wenn sich die Ausschnitte ändern


def _unit(x):
    return x / (np.linalg.norm(x, axis=-1, keepdims=True) + 1e-6)


def ref_embeddings(ref, dino, cache=None):
    """Patch-Tokens aller Rasterzellen (genau eine Zelle = Körper eines Teils).
    Zentriert (mittleres Token abgezogen, gegen 'Hubs') und normiert.
    Liefert (tokens rows*cols x P x D als float16, mittleres Token D)."""
    key = np.array([ref.rows, ref.cols, DINO_CELL, DINO_KEY])
    if cache and cache.exists():
        d = np.load(cache)
        if "key" in d and np.array_equal(d["key"], key):
            return d["tok"], d["mean"]
    img = ref.image_at(DINO_CELL)
    c = DINO_CELL
    crops = [img[r * c:(r + 1) * c, q * c:(q + 1) * c] for r in range(ref.rows) for q in range(ref.cols)]
    tok = dino.tokens(crops).astype(np.float32)
    mean = tok.reshape(-1, tok.shape[-1]).mean(0)
    tok = _unit(tok - mean).astype(np.float16)
    if cache:
        np.savez(cache, tok=tok, mean=mean, key=key)
    return tok, mean


def score_dino(ref, piece, dino, ref_emb, use_edges=True):
    """Vergleich Feld für Feld: mittlere Kosinus-Ähnlichkeit der Patch-Tokens an gleicher Stelle,
    nur über Felder, die ganz im Teil liegen (Löcher und Schnittkante zählen nicht)."""
    tok, mean = ref_emb
    G = DINO_GRID
    C = tok.shape[0]
    T = tok.reshape(C, G, G, -1).astype(np.float32)   # einmal pro Teil umwandeln
    crops, masks, oks = [], [], []
    for im, mk, (x0, y0, x1, y1), flats in piece.rot:
        crop = cv2.resize(im[y0:y1, x0:x1], (DINO_CELL, DINO_CELL), interpolation=cv2.INTER_AREA)
        cm = cv2.resize(mk[y0:y1, x0:x1], (DINO_CELL, DINO_CELL), interpolation=cv2.INTER_NEAREST)
        if (cm == 0).any():   # Löcher aus dem Teil selbst auffüllen (DINO nutzt den ganzen Ausschnitt als Kontext)
            crop = cv2.inpaint(crop, (cm == 0).astype(np.uint8) * 255, 3, cv2.INPAINT_TELEA)
        m = cv2.resize(mk[y0:y1, x0:x1], (G, G), interpolation=cv2.INTER_AREA) / 255.0
        w = (m > 0.95).astype(np.float32)
        if w.sum() < 10:
            w = (m > 0.5).astype(np.float32)
        crops.append(crop)
        masks.append(w)
        oks.append(ref.edge_ok(flats) if use_edges else np.ones((ref.rows, ref.cols), bool))
    pt = _unit(dino.tokens(crops).astype(np.float32) - mean).reshape(4, G, G, -1)
    best = np.full((ref.rows, ref.cols), -np.inf, np.float32)
    best_k = np.zeros((ref.rows, ref.cols), np.int8)
    R = DINO_SHIFT
    for k in range(4):
        for dy in range(-R, R + 1):
            for dx in range(-R, R + 1):
                # Teil-Feld (i, j) wird mit Poster-Feld (i+dy, j+dx) verglichen
                ys, yd = slice(max(0, -dy), G - max(0, dy)), slice(max(0, dy), G - max(0, -dy))
                xs, xd = slice(max(0, -dx), G - max(0, dx)), slice(max(0, dx), G - max(0, -dx))
                w = masks[k][ys, xs]
                if w.sum() < 10:
                    continue
                q = (pt[k][ys, xs] * w[..., None]) / w.sum()
                S = np.tensordot(T[:, yd, xd], q, axes=([1, 2, 3], [0, 1, 2]))
                S = S.reshape(ref.rows, ref.cols)
                S[~oks[k]] -= EDGE_PENALTY["dino"]
                upd = S > best
                best[upd] = S[upd]
                best_k[upd] = k
    return best, best_k


# ----------------------------------------------------------------------------
# Auswertung
# ----------------------------------------------------------------------------

def to_prob(score, temp):
    s = np.where(np.isfinite(score), score, -np.inf)
    z = (s - s[np.isfinite(s)].max()) / temp
    p = np.exp(z)
    return p / p.sum()


def top_k(prob, k=3, min_dist=2):
    """Beste Positionen; weitere Kandidaten mindestens min_dist Zellen vom vorigen entfernt."""
    order = np.argsort(prob, axis=None)[::-1]
    picks = []
    for idx in order:
        r, c = np.unravel_index(idx, prob.shape)
        if all(max(abs(r - pr), abs(c - pc)) >= min_dist for pr, pc in picks):
            picks.append((int(r), int(c)))
            if len(picks) == k:
                break
    return [(r, c, float(prob[r, c])) for r, c in picks]


def truth_from_name(name):
    m = re.search(r"r(\d+)[_\-]?c(\d+)", name, re.I)
    return (int(m.group(1)) - 1, int(m.group(2)) - 1) if m else None


def render(ref, piece, prob, best_k, picks, truth, title):
    cell, cw, ch = ref.cell, ref.cellx, ref.celly
    vis = ref.img.copy()
    heat = np.log10(np.maximum(prob, 1e-6))
    heat = ((heat + 6) / 6 * 255).clip(0, 255).astype(np.uint8)
    heat = cv2.resize(heat, (vis.shape[1], vis.shape[0]), interpolation=cv2.INTER_NEAREST)
    cm = cv2.applyColorMap(heat, cv2.COLORMAP_INFERNO)
    vis = cv2.addWeighted(vis, 0.55, cm, 0.45, 0)
    for i in range(1, ref.cols):
        cv2.line(vis, (i * cw, 0), (i * cw, vis.shape[0]), (80, 80, 80), 1)
    for i in range(1, ref.rows):
        cv2.line(vis, (0, i * ch), (vis.shape[1], i * ch), (80, 80, 80), 1)
    if truth:
        r, c = truth
        cv2.rectangle(vis, (c * cw, r * ch), ((c + 1) * cw, (r + 1) * ch), (255, 255, 0), 3)
    colors = [(0, 255, 0), (0, 200, 255), (0, 80, 255)]
    for i, (r, c, p) in enumerate(picks):
        cv2.rectangle(vis, (c * cw + 2, r * ch + 2), ((c + 1) * cw - 2, (r + 1) * ch - 2), colors[i], 3)
        cv2.putText(vis, f"{i + 1}: {p * 100:.0f}%", (c * cw + 3, r * ch + 16),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.5, colors[i], 2)
    # Teil in der besten Drehung oben links einblenden
    r0, c0, _ = picks[0]
    im, mk, _, _ = piece.rot[int(best_k[r0, c0])]
    t = 3 * cell
    f = t / max(im.shape[:2])
    th = cv2.resize(im, (max(1, int(im.shape[1] * f)), max(1, int(im.shape[0] * f))))
    tm = cv2.resize(mk, (th.shape[1], th.shape[0]), interpolation=cv2.INTER_NEAREST)
    th[tm == 0] = 255
    head = np.full((t + 40, vis.shape[1], 3), 255, np.uint8)
    head[30:30 + th.shape[0], 10:10 + th.shape[1]] = th
    cv2.putText(head, title, (t + 30, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 0, 0), 2)
    for i, (r, c, p) in enumerate(picks):
        cv2.putText(head, f"Platz {i + 1}: Reihe {r + 1}, Spalte {c + 1}  ({p * 100:.1f} %)",
                    (t + 30, 55 + 25 * i), cv2.FONT_HERSHEY_SIMPLEX, 0.6, colors[i][::-1] if False else (0, 0, 0), 1)
    if truth:
        cv2.putText(head, f"Wahrheit: Reihe {truth[0] + 1}, Spalte {truth[1] + 1} (hellblau)",
                    (t + 30, 55 + 25 * 3), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (120, 120, 0), 1)
    return np.vstack([head, vis])


def main():
    ap = argparse.ArgumentParser(description="Puzzelknecht - Machbarkeitstest")
    ap.add_argument("--box", required=True, help="Foto der Schachtel / des Posters")
    ap.add_argument("--pieces", required=True, help="Ordner mit Fotos einzelner Teile (oder ein einzelnes Foto)")
    g = ap.add_mutually_exclusive_group(required=True)
    g.add_argument("--count", type=int, help="Teilezahl, z. B. 1000 (Raster wird geschätzt)")
    g.add_argument("--grid", help="Raster Spalten x Reihen, z. B. 40x25")
    ap.add_argument("--method", choices=["tm", "dino", "beide"], default="tm")
    ap.add_argument("--out", default="ergebnis", help="Ausgabeordner")
    ap.add_argument("--cell", type=int, default=56, help="Arbeitsgröße einer Rasterzelle in Pixeln")
    ap.add_argument("--no-rectify", action="store_true", help="Schachtelfoto nicht entzerren (schon zugeschnitten)")
    ap.add_argument("--no-edges", action="store_true", help="Randteil-Regel (Abzug bei unpassender Randform) ausschalten")
    ap.add_argument("--temp-tm", type=float, default=0.03, help="Temperatur für Wahrscheinlichkeiten (tm)")
    ap.add_argument("--temp-dino", type=float, default=0.02, help="Temperatur für Wahrscheinlichkeiten (dino)")
    a = ap.parse_args()

    grid = None
    if a.grid:
        cols, rows = (int(v) for v in a.grid.lower().split("x"))
        grid = (rows, cols)
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)

    ref = Reference(a.box, a.count, grid, a.cell, not a.no_rectify)
    cv2.imwrite(str(out / "_referenz.jpg"), ref.img)
    print(f"Referenz: {ref.cols} Spalten x {ref.rows} Reihen = {ref.cols * ref.rows} Teile, "
          f"entzerrt: {'ja' if ref.rectified else 'nein (ganzes Foto verwendet)'}  -> {out / '_referenz.jpg'} prüfen")

    methods = ["tm", "dino"] if a.method == "beide" else [a.method]
    dino = ref_emb = None
    if "dino" in methods:
        dino = Dino()
        ref_emb = ref_embeddings(ref, dino, out / "_dino_cache.npz")

    pdir = Path(a.pieces)
    files = [pdir] if pdir.is_file() else sorted(p for p in pdir.iterdir() if p.suffix.lower() in IMG_EXT)
    rows_csv = []
    stats = {m: [0, 0, 0] for m in methods}   # n, top1, top3
    for f in files:
        try:
            piece = Piece(f)
        except ValueError as e:
            print(f"{f.name}: {e}")
            continue
        cv2.imwrite(str(out / f"{piece.name}_maske.jpg"), piece.debug_image())
        truth = truth_from_name(piece.name)
        for m in methods:
            if m == "tm":
                score, bk = score_tm(ref, piece, use_edges=not a.no_edges)
                prob = to_prob(score, a.temp_tm)
            else:
                score, bk = score_dino(ref, piece, dino, ref_emb, use_edges=not a.no_edges)
                prob = to_prob(score, a.temp_dino)
            picks = top_k(prob)
            hit1 = hit3 = ""
            if truth:
                st = stats[m]
                st[0] += 1
                hit1 = int((picks[0][0], picks[0][1]) == truth)
                hit3 = int(any((r, c) == truth for r, c, _ in picks))
                st[1] += hit1
                st[2] += hit3
            cv2.imwrite(str(out / f"{piece.name}_{m}.jpg"),
                        render(ref, piece, prob, bk, picks, truth, f"{piece.name} [{m}]"))
            row = {"Teil": f.name, "Verfahren": m}
            for i, (r, c, p) in enumerate(picks, 1):
                row[f"Platz{i}"] = f"R{r + 1} S{c + 1}"
                row[f"p{i}"] = f"{p:.3f}"
            row.update({"Wahrheit": f"R{truth[0] + 1} S{truth[1] + 1}" if truth else "",
                        "Treffer1": hit1, "Treffer3": hit3})
            rows_csv.append(row)
            txt = "  ".join(f"{i}: R{r + 1} S{c + 1} ({p * 100:.0f} %)" for i, (r, c, p) in enumerate(picks, 1))
            mark = "" if not truth else ("  ✓" if hit1 else ("  (Top 3)" if hit3 else "  ✗"))
            print(f"{f.name:28s} [{m:4s}] {txt}{mark}")

    if rows_csv:
        keys = ["Teil", "Verfahren", "Platz1", "p1", "Platz2", "p2", "Platz3", "p3", "Wahrheit", "Treffer1", "Treffer3"]
        with open(out / "ergebnis.csv", "w", newline="", encoding="utf-8") as fh:
            w = csv.DictWriter(fh, fieldnames=keys, delimiter=";")
            w.writeheader()
            w.writerows(rows_csv)
    for m, (n, t1, t3) in stats.items():
        if n:
            print(f"\n[{m}] {n} Teile mit Wahrheit: Platz 1 richtig {t1}/{n} ({100 * t1 / n:.0f} %), "
                  f"unter den ersten 3: {t3}/{n} ({100 * t3 / n:.0f} %)")
    print(f"\nBilder und ergebnis.csv in {out}/")


if __name__ == "__main__":
    main()
