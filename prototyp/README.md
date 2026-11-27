# Puzzelknecht – Machbarkeitstest

Findet für Fotos einzelner Puzzleteile die wahrscheinlichsten Positionen auf dem Poster (oder dem Schachtelbild) und gibt Platz 1 bis 3 mit Wahrscheinlichkeit aus.

## Installation (Mac)

```bash
python3 -m venv .venv && source .venv/bin/activate
pip install opencv-python numpy
pip install pillow pillow-heif          # nur nötig, wenn die Fotos als HEIC vorliegen
pip install torch transformers          # nur für --method dino (lädt beim ersten Lauf ca. 90 MB Modell)
```

## Aufruf

```bash
# Template Matching (nur OpenCV)
python3 puzzle_probe.py --box poster.jpg --pieces teile/ --grid 40x25

# beide Verfahren im Vergleich
python3 puzzle_probe.py --box poster.jpg --pieces teile/ --grid 40x25 --method beide

# Kontaktbogen: Teil neben den Posterausschnitten für Platz 1–3, zum Prüfen per Auge
python3 contact_sheet.py --box poster.jpg --pieces teile/ --grid 40x25 --out kontaktbogen.jpg
```

`--grid` gibt Spalten × Reihen an. Ist das Raster unbekannt, schätzt `--count 1000` es aus der Teilezahl und dem Seitenverhältnis, unter der Annahme quadratischer Teile. Das stimmt oft nicht: Das Testpuzzle (1000 Teile, 68 × 48,5 cm) hat 40 × 25 Teile von 1,7 × 1,9 cm. Besser das Raster mit `--grid` angeben.

Ausgabe im Ordner `ergebnis/`:
- `_referenz.jpg` – das entzerrte Poster. **Zuerst prüfen**, ob es vollständig und gerade ist.
- `<teil>_maske.jpg` – das freigestellte Teil: grüne Kontur, roter Körper ohne Nasen, erkannte gerade Kanten.
- `<teil>_tm.jpg` / `<teil>_dino.jpg` – Poster mit Wahrscheinlichkeitskarte und Platz 1–3.
- `ergebnis.csv` – alle Ergebnisse, Trennzeichen Semikolon.

## Trefferquote messen

Enthält ein Dateiname die richtige Position, z. B. `r12c30.jpg` (Reihe 12, Spalte 30, ab 1 gezählt, Reihe 1 = oben auf dem *entzerrten* Poster), zählt das Skript die Treffer auf Platz 1 und unter den ersten 3. Am einfachsten geht das mit Teilen aus einem fertig gelegten Bereich, dann kennt man die Position.

`make_synth.py` erzeugt ein künstliches Testpuzzle mit bekannter Wahrheit:

```bash
python3 make_synth.py synth && python3 puzzle_probe.py --box synth/schachtel.jpg --pieces synth/teile --grid 30x20 --out synth_out
```

## Fotohinweise

- **Untergrund mit Kontrast**, am besten weißes Papier oder ein dunkles, einfarbiges Tuch. Ein Holztisch in Puzzlefarben (Beige, Gold, Braun) macht das Freistellen unsicher.
- Licht von oben oder diffus, damit kein harter Schatten neben dem Teil liegt.
- Teil und Poster unter **demselben Licht** fotografieren.
- Senkrecht von oben, Teil in der Bildmitte, nicht zu klein (das Teil sollte mindestens 1/5 der Bildbreite ausmachen).
- Poster: ganz im Bild, möglichst gerade von oben, ohne Spiegelung.

## Was das Skript tut

1. Poster vom Tisch trennen (Farbabstand zum Untergrund) und perspektivisch entzerren.
2. Teil freistellen: Farbabstand mit schwach gewichteter Helligkeit, GrabCut, Schattensaum entfernen.
3. Teil ausrichten: grob über die Richtung der geraden Konturstücke, fein über die Schärfe der Kantenprofile.
4. Körper ohne Nasen über die Zeilen- und Spaltenprofile bestimmen. Daraus folgen der Maßstab (Körper = eine Rasterzelle) und gerade Außenkanten.
5. Vergleich in 4 Drehungen × 3 Maßstäben:
   - **tm**: normierte Kreuzkorrelation mit Maske, im logarithmierten Bild (ein Farbstich fällt dort als Konstante heraus).
   - **dino**: DINOv2-Embedding des Teilinneren gegen das Embedding jeder Rasterzelle.
6. Randregel: Passt die Randform nicht zur Position (gerade Kante, aber kein Rand), gibt es einen Abzug.
7. Softmax über alle Zellen ergibt die Wahrscheinlichkeiten. Platz 2 und 3 liegen mindestens 2 Zellen von Platz 1 entfernt. Die Temperatur (`--temp-tm`, `--temp-dino`) ist noch nicht kalibriert.
