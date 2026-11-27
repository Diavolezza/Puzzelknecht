#!/usr/bin/env python3
"""Kontaktbogen: je Teil eine Zeile mit dem Teil (beste Drehung) und den Posterausschnitten
für Platz 1-3. Aufruf: python3 contact_sheet.py --box poster.jpg --pieces teile/ --grid 40x25 [--method tm]"""
import argparse, sys
from pathlib import Path
import cv2, numpy as np
sys.path.insert(0, str(Path(__file__).parent))
import puzzle_probe as pp

ap = argparse.ArgumentParser()
ap.add_argument("--box", required=True); ap.add_argument("--pieces", required=True)
ap.add_argument("--grid", required=True); ap.add_argument("--method", default="tm")
ap.add_argument("--out", default="kontaktbogen.jpg")
a = ap.parse_args()
cols, rows = (int(v) for v in a.grid.lower().split("x"))
ref = pp.Reference(a.box, grid=(rows, cols), cell=56)
S = 150
lines = []
files = sorted(p for p in Path(a.pieces).iterdir() if p.suffix.lower() in pp.IMG_EXT)
dino = emb = None
if a.method == "dino":
    dino = pp.Dino(); emb = pp.ref_embeddings(ref, dino)
for f in files:
    piece = pp.Piece(f)
    if a.method == "tm":
        sc, bk = pp.score_tm(ref, piece); prob = pp.to_prob(sc, 0.03)
    else:
        sc, bk = pp.score_dino(ref, piece, dino, emb); prob = pp.to_prob(sc, 0.02)
    picks = pp.top_k(prob)
    r0, c0, _ = picks[0]
    im, mk, (x0, y0, x1, y1), _ = piece.rot[int(bk[r0, c0])]
    body = 0.5 * ((x1 - x0) + (y1 - y0))
    # Teil mit gleichem Rand wie die Ausschnitte (Körper = mittleres Drittel... hier 1,6 Zellen Fenster)
    win = 1.7
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    half = win * body / 2
    M = np.float32([[1, 0, half - cx], [0, 1, half - cy]])
    tile = cv2.warpAffine(im, M, (int(2 * half), int(2 * half)), borderValue=(255, 255, 255))
    tm = cv2.warpAffine(mk, M, (int(2 * half), int(2 * half)))
    tile[tm == 0] = 255
    row = [cv2.resize(tile, (S, S))]
    cwx, cwy = ref.cellx, ref.celly
    for (r, q, p) in picks:
        ccx, ccy = (q + 0.5) * cwx + ref.pad, (r + 0.5) * cwy + ref.pad
        hx, hy = win * cwx / 2, win * cwy / 2
        crop = ref.padded[int(ccy - hy):int(ccy + hy), int(ccx - hx):int(ccx + hx)]
        crop = cv2.resize(crop, (S, S))
        cv2.rectangle(crop, (int(S * (1 - 1 / win) / 2), int(S * (1 - 1 / win) / 2)),
                      (int(S * (1 + 1 / win) / 2), int(S * (1 + 1 / win) / 2)), (0, 255, 0), 1)
        cv2.putText(crop, f"R{r+1} S{q+1} {p*100:.0f}%", (3, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (255, 255, 255), 2)
        cv2.putText(crop, f"R{r+1} S{q+1} {p*100:.0f}%", (3, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (0, 0, 0), 1)
        row.append(crop)
    truth = pp.truth_from_name(piece.name)
    if truth:   # richtige Stelle als letzte Spalte
        r, q = truth
        ccx, ccy = (q + 0.5) * cwx + ref.pad, (r + 0.5) * cwy + ref.pad
        crop = cv2.resize(ref.padded[int(ccy - hy):int(ccy + hy), int(ccx - hx):int(ccx + hx)], (S, S))
        cv2.putText(crop, f"richtig R{r+1} S{q+1}", (3, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (255, 255, 255), 2)
        cv2.putText(crop, f"richtig R{r+1} S{q+1}", (3, 14), cv2.FONT_HERSHEY_SIMPLEX, 0.42, (0, 120, 0), 1)
        row.append(crop)
    label = np.full((S + 4, 90, 3), 255, np.uint8)
    cv2.putText(label, f.stem, (3, S // 2), cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 0, 0), 1)
    lines.append(np.hstack([label] + [cv2.copyMakeBorder(x, 2, 2, 2, 2, cv2.BORDER_CONSTANT, value=(255, 255, 255)) for x in row]))
cv2.imwrite(a.out, np.vstack(lines))
print("->", a.out)
