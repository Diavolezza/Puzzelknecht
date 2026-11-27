#!/usr/bin/env python3
"""Erzeugt ein künstliches Testpuzzle: Schachtelfoto (schräg, auf Tisch) und
Fotos einzelner Teile (gedreht, anderes Licht, auf Untergrund). Dateinamen
der Teile tragen die Wahrheit (r<Reihe>c<Spalte>)."""
import sys
from pathlib import Path

import cv2
import numpy as np
from skimage import data

rng = np.random.default_rng(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
out = Path(sys.argv[1] if len(sys.argv) > 1 else "synth")
(out / "teile").mkdir(parents=True, exist_ok=True)

COLS, ROWS, PX = 30, 20, 120          # Puzzle 600 Teile, 120 px pro Teil im "Druck"
W, H = COLS * PX, ROWS * PX

# Motiv: Collage aus Beispielbildern + glatter Himmel-Verlauf oben
tiles = [data.coffee(), data.chelsea(), data.rocket(), data.astronaut(), data.immunohistochemistry(), data.colorwheel()]
motif = np.zeros((H, W, 3), np.uint8)
grad = np.linspace(0, 1, H // 4)[:, None, None]
motif[:H // 4] = (np.array([235, 200, 150]) * (1 - grad) + np.array([250, 230, 200]) * grad).astype(np.uint8)  # BGR Himmel
tw = W // 3
for i, t in enumerate(tiles):
    t = cv2.cvtColor(t[..., :3] if t.ndim == 3 else cv2.cvtColor(t, cv2.COLOR_GRAY2RGB), cv2.COLOR_RGB2BGR)
    r, c = divmod(i, 3)
    y0 = H // 4 + r * (3 * H // 8)
    motif[y0:y0 + 3 * H // 8, c * tw:(c + 1) * tw] = cv2.resize(t, (tw, 3 * H // 8))
motif = cv2.GaussianBlur(motif, (3, 3), 0)

# Nasenrichtung pro innerer Kante: +1 Nase zum rechten/unteren Nachbarn, -1 umgekehrt
hdir = rng.choice([-1, 1], size=(ROWS, COLS - 1))
vdir = rng.choice([-1, 1], size=(ROWS - 1, COLS))


def piece_mask(r, c, m):
    """Maske des Teils (r,c) im Ausschnitt mit Rand m."""
    S = PX + 2 * m
    mk = np.zeros((S, S), np.uint8)
    cv2.rectangle(mk, (m, m), (m + PX - 1, m + PX - 1), 255, -1)
    rad, off, neck = int(0.15 * PX), int(0.16 * PX), int(0.09 * PX)

    def knob(cx, cy, sign):
        # Kopf (Kreis) plus Hals zur Kante; Nase nach außen (255) oder Loch nach innen (0)
        val = 255 if sign > 0 else 0
        cv2.circle(mk, (int(cx), int(cy)), rad, val, -1)
        ex, ey = (cx, cy)
        # Hals: Rechteck vom Kreismittelpunkt bis zur Teilkante
        if abs(cx - (m + PX / 2)) > abs(cy - (m + PX / 2)):   # links/rechts
            edge = m + PX if cx > m + PX / 2 else m
            x0, x1 = sorted((int(cx), int(edge)))
            cv2.rectangle(mk, (x0, int(cy) - neck), (x1, int(cy) + neck), val, -1)
        else:
            edge = m + PX if cy > m + PX / 2 else m
            y0, y1 = sorted((int(cy), int(edge)))
            cv2.rectangle(mk, (int(cx) - neck, y0), (int(cx) + neck, y1), val, -1)
    mid = m + PX / 2
    if c < COLS - 1: knob(m + PX + off * hdir[r, c], mid, hdir[r, c])           # rechts
    if c > 0:        knob(m + off * hdir[r, c - 1], mid, -hdir[r, c - 1])       # links
    if r < ROWS - 1: knob(mid, m + PX + off * vdir[r, c], vdir[r, c])           # unten
    if r > 0:        knob(mid, m + off * vdir[r - 1, c], -vdir[r - 1, c])       # oben
    return mk


# --- Schachtelfoto: Motif kleiner, leicht anders getönt, perspektivisch auf Holztisch
box = cv2.resize(motif, (1800, 1200), interpolation=cv2.INTER_AREA)
box = np.clip(box.astype(np.float32) * [1.05, 1.0, 0.93] + 8, 0, 255).astype(np.uint8)
bh, bw = box.shape[:2]
canvas = np.full((2600, 3400, 3), (60, 90, 130), np.uint8)
canvas = np.clip(canvas + rng.normal(0, 8, canvas.shape), 0, 255).astype(np.uint8)
src = np.float32([[0, 0], [bw, 0], [bw, bh], [0, bh]])
dst = np.float32([[420, 380], [3050, 300], [3150, 2250], [300, 2350]])
M = cv2.getPerspectiveTransform(src, dst)
warp = cv2.warpPerspective(box, M, (3400, 2600))
mask = cv2.warpPerspective(np.full((bh, bw), 255, np.uint8), M, (3400, 2600))
canvas[mask > 0] = warp[mask > 0]
canvas = np.clip(canvas.astype(np.float32) + rng.normal(0, 3, canvas.shape), 0, 255).astype(np.uint8)
cv2.imwrite(str(out / "schachtel.jpg"), canvas, [cv2.IMWRITE_JPEG_QUALITY, 90])

# --- Teile: zufällige Auswahl (Rand und Mitte), gedreht, eigenes Licht, auf hellem Untergrund
m = int(0.3 * PX)
picks = [(int(rng.integers(ROWS)), int(rng.integers(COLS))) for _ in range(36)]
picks += [(0, 5), (ROWS - 1, 12), (7, 0), (3, COLS - 1), (0, 0)]
padded = cv2.copyMakeBorder(motif, m, m, m, m, cv2.BORDER_REFLECT)
for r, c in picks:
    crop = padded[r * PX:r * PX + PX + 2 * m, c * PX:c * PX + PX + 2 * m].copy()
    mk = piece_mask(r, c, m)
    scale = rng.uniform(2.2, 3.2)                      # Teilfoto hat höhere Auflösung
    crop = cv2.resize(crop, None, fx=scale, fy=scale, interpolation=cv2.INTER_CUBIC)
    mk = cv2.resize(mk, None, fx=scale, fy=scale, interpolation=cv2.INTER_NEAREST)
    S = crop.shape[0]
    bgc = np.array([235, 238, 240]) if rng.random() < 0.6 else np.array([40, 40, 45])
    photo = np.full((int(S * 1.8), int(S * 1.8), 3), bgc, np.float32)
    ang = rng.uniform(0, 360)
    Mr = cv2.getRotationMatrix2D((S / 2, S / 2), ang, 1)
    Mr[:, 2] += (photo.shape[0] - S) / 2 + rng.uniform(-S * 0.2, S * 0.2, 2)
    pc = cv2.warpAffine(crop, Mr, photo.shape[1::-1])
    pm = cv2.warpAffine(mk, Mr, photo.shape[1::-1], flags=cv2.INTER_LINEAR)[..., None] / 255.0
    photo = photo * (1 - pm) + pc * pm
    # Licht: Helligkeit/Farbstich + Verlauf, Rauschen, leichte Unschärfe
    gain = rng.uniform(0.8, 1.15) * np.array([1, 1, 1]) * rng.uniform(0.95, 1.05, 3)
    yy = np.linspace(rng.uniform(0.9, 1.0), rng.uniform(1.0, 1.1), photo.shape[0])[:, None, None]
    photo = photo * gain * yy + rng.normal(0, 4, photo.shape)
    photo = cv2.GaussianBlur(np.clip(photo, 0, 255).astype(np.uint8), (0, 0), rng.uniform(0.5, 1.5))
    k = int(rng.integers(4))
    photo = np.rot90(photo, k)
    cv2.imwrite(str(out / "teile" / f"r{r + 1}c{c + 1}.jpg"), photo, [cv2.IMWRITE_JPEG_QUALITY, 88])
print(f"{len(set(picks))} Teile, Schachtel in {out}/schachtel.jpg")
