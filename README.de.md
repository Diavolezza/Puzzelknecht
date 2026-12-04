# Puzzleknecht – wo gehört das Teil hin?

[English](README.md) · **Deutsch** · [App Store](https://apps.apple.com/de/app/id6840569304)

<img src="Puzzleknecht/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="App-Symbol: orangefarbenes Puzzle mit Lücke, Lupe" width="128" align="right">

Eine iPhone-App für alle, die puzzeln. Einmal das fertige Motiv fotografieren (Schachtel oder Poster), dann
ein einzelnes Teil: Die App zeigt, wo es hingehört, wie wahrscheinlich das ist und wie das Teil gedreht
werden muss. Bis zu drei Vorschläge; schon gelegte Teile scheiden aus. Alles läuft auf dem iPhone, die App
braucht kein Netz.

Ist das iPhone auf Deutsch eingestellt, spricht die App Deutsch, sonst Englisch.

Kein Puzzle zur Hand? „Beispiel ausprobieren“ öffnet den „Turmbau zu Babel“ von Pieter Bruegel d. Ä. (gemeinfrei) als Puzzle
mit 300 Teilen und drei Teilfotos zum Antippen. Die Teilfotos zeichnet `tools/sample/make_sample.py` aus dem
Motiv, es sind keine Fotos eines echten Puzzles.

## Wie die App ein Teil findet

1. **Motiv**: Poster oder Schachtel werden über den Farbabstand zum Tisch gefunden (Rückfall: Rechteckerkennung
   von Vision) und entzerrt. Hoch- oder Querformat wählt man einmal, dann schlägt die App Spalten und Reihen
   vor, die genau die Teilezahl ergeben und annähernd quadratische Teile haben.
2. **Teil**: Die Vordergrundmaske von Vision stellt das Teil frei, unabhängig vom Untergrund. Das Teil wird
   gerade ausgerichtet; sein Körper ohne Nasen liefert den Maßstab, gerade Außenkanten kennzeichnen Randteile.
3. **Freie Suche**: maskierte normierte Kreuzkorrelation (OpenCV) des Teils über das ganze Motiv,
   4 Lagen × 5 Maßstäbe, grob auf halber Auflösung, dann fein an den 80 besten Stellen. Das Bild wird
   logarithmiert, so fällt ein Farbstich zwischen Poster und Puzzle heraus. Randteile werden zusätzlich in
   einem Streifen entlang des passenden Rands gesucht.
4. **Markante Bildpunkte**: SIFT-Punkte des Teils werden im ganzen Motiv gesucht (in Kacheln berechnet, damit
   der Speicher reicht); eine per RANSAC gefundene Ähnlichkeitsabbildung muss zu mindestens 4 Punkten passen.
   Ein Treffer muss zur freien Suche passen, weil sich wiederholende Muster wie dunkles Laub SIFT täuschen.
5. **Versatz**: Poster und Puzzle decken sich nie genau. Die App bestimmt den Versatz aus ihren eigenen
   sicheren Treffern, ohne Zutun der Nutzer.
6. **Unsichere Teile** (unter 50 %): Teil und Ausschnitte von 3 × 3 Zellen um die 30 besten Stellen werden
   dreifach vergrößert und mit SIFT verglichen. Eine Stelle rückt nur mit mindestens 8 stimmigen Punkten nach
   vorn, und mit doppelt so vielen wie der beste Ausschnitt, der sich nicht mit ihm überlappt. Bei
   gleichförmigen Teilen (Wasser, Himmel) färbt die App den plausiblen Bereich ein, statt einzelne Zellen
   zu nennen.

Im Testsatz (19 Teile eines 1000-Teile-Puzzles mit bekannter Lage) ist der erste Vorschlag bei 16 Teilen
richtig und einer der drei Vorschläge bei 18; etwa 4 Sekunden pro Teil auf einem Mac. Der Testsatz ist klein,
und gleichförmige Teile bleiben der schwierige Fall.

## Energiebedarf

Alles läuft auf dem iPhone: kein Server, keine Cloud, kein Netzzugang, kein neuronales Netz, sondern
klassische Bildverarbeitung mit OpenCV. Die Zeitmessung je Schritt in `pk-eval` zeigte, dass eine
zusätzliche Suchrunde für unsichere Teile 26 s pro Teil kostete und kein Ergebnis änderte; sie wurde
durch einen Vergleich in Ausschnitten ersetzt (etwa 1 s). Die Zeit pro Teil sank von 12 s auf 4 s bei
gleicher Trefferquote. SIFT in Kacheln senkte den Speicherbedarf beim Vorbereiten eines Motivs von etwa
2 GB auf 200 MB. Einzelheiten, Lehren und die nächsten Messungen: [`docs/energy.md`](docs/energy.md).

## Aufbau

| Ordner | Inhalt |
|---|---|
| `Puzzleknecht.xcodeproj`, `Puzzleknecht/` | iOS-App (SwiftUI, SwiftData, ab iOS 17), Deutsch und Englisch |
| `PuzzleknechtCore/` | Swift-Package mit dem Verfahren, Unit-Tests und dem Prüfwerkzeug `pk-eval` |
| `prototyp/` | Machbarkeitstest in Python/OpenCV, siehe `prototyp/README.md` |
| `docs/energy.md` | Energiebedarf: Entscheidungen, Messungen, Änderungen (fortlaufend) |
| `tools/make_icon.py` | Zeichnet das App-Symbol |
| `tools/sample/` | Erzeugt das Beispielpuzzle (nur gemeinfreie Gemälde) |
| `tools/appstore/`, `docs/appstore/` | App Store: Texte, Webseiten, Hochladen, Bildschirmfotos, API-Skript (siehe `docs/appstore/release.md`) |

## Bauen und prüfen

```bash
cd PuzzleknechtCore

# Unit-Tests
swift test

# die ganze Kette der App gegen eigene Testfotos
swift run -c release pk-eval --box ../prototyp/testdaten/<satz>/poster.jpg \
  --pieces ../prototyp/testdaten/<satz>/teile --grid 40x25 --no-rectify --thorough
```

Die App: `Puzzleknecht.xcodeproj` in Xcode (ab Version 16) öffnen, iPhone wählen, starten.

Optionen von `pk-eval`:

| Option | Bedeutung |
|---|---|
| `--grid 40x25` oder `--count 1000` | Raster als Spalten × Reihen, oder Vorschlag aus der Teilezahl |
| `--no-rectify` | das Motiv ist schon entzerrt |
| `--thorough` | Vergleich in Ausschnitten für unsichere Teile, wie in der App |
| `--exhaustive` | zusätzlich die Suche in voller Auflösung für unsichere Teile (langsam, für Versuche) |
| `--exclude-truth` | die richtige Zelle gilt als schon gelegt (prüft, ob ein falsch eingetragenes Feld trotzdem vorgeschlagen wird) |
| `--save-pieces ORDNER` | legt jedes freigestellte Teil als PNG ab |
| `--no-calibration` | ohne den zweiten Durchgang, der den Versatz aus den anderen Teilen bestimmt |

Enthält ein Dateiname `r<Reihe>c<Spalte>` (ab 1 gezählt, z. B. `himmel_r2c31.jpg`), kennt `pk-eval` die
richtige Lage, zählt die Treffer und gibt die Zeit je Schritt aus.

Ein Diagnosebericht aus der App („Diagnose senden“) ist ein ZIP mit Motiv und Teilfoto; kannte der Tester die richtige Stelle, steht sie im Dateinamen, so dass der entpackte Ordner unverändert als Testsatz dient.

Die Testfotos liegen nicht im Repository: Die Rechte an den Puzzlemotiven liegen bei Verlag und Illustrator.
Wer selbst testet, legt ein Motiv und einen Ordner mit Teilfotos in einen Unterordner von
`prototyp/testdaten/` (von git ignoriert).

## Lizenz

MIT – siehe [LICENSE](LICENSE).

OpenCV (Apache-Lizenz 2.0) ist über [opencv-spm](https://github.com/yeatse/opencv-spm) eingebunden.
Die Beispielmotive (Bruegel, Munch, Turner) sind gemeinfrei.

## Datenschutz

Alle Fotos werden nur auf dem Gerät verarbeitet und gespeichert. Die App hat keinen Netzzugang.

## Vom selben Entwickler

- **Wortuhr** – die Uhrzeit in Worten, für Mac, iPhone und iPad:
  [App Store](https://apps.apple.com/de/app/id6826591590) · [GitHub](https://github.com/Diavolezza/wortuhr)
- **CreepSmash** – Tower Defense für 1 bis 4 Spieler, für iPhone, iPad und Mac:
  [App Store](https://apps.apple.com/de/app/id6825708987) · [GitHub](https://github.com/Diavolezza/CreepSmashIOS)
