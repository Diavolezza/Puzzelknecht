# Puzzelknecht

iOS-App für das iPhone: Nach einem Foto des fertigen Motivs (Schachtel oder Poster) fotografiert man ein einzelnes Teil, und die App zeigt, wo es hingehört – mit Wahrscheinlichkeit und bis zu zwei weiteren Vorschlägen.

## Aufbau

| Ordner | Inhalt |
|---|---|
| `Puzzelknecht.xcodeproj`, `Puzzelknecht/` | App (SwiftUI, SwiftData, ab iOS 17) |
| `PuzzelknechtCore/` | Swift-Package mit dem Erkennungsverfahren, Unit-Tests und dem Prüfwerkzeug `pk-eval` |
| `prototyp/` | Machbarkeitstest in Python/OpenCV, siehe `prototyp/README.md` |

## Verfahren

1. **Motiv**: Rand über den Farbabstand zum Tisch finden (Rückfall: Rechteckerkennung von Vision) und perspektivisch entzerren. Das Raster wählt man aus Vorschlägen zur Teilezahl; die Teilezahl allein legt es nicht fest. vorgeschlagen werden Raster mit genau der Teilezahl und annähernd quadratischen Teilen; ist die Teilezahl unbekannt, zählt man die Randteile. Zellen dürfen rechteckig sein.
2. **Teil freistellen**: Vordergrundmaske von Vision (gelerntes Verfahren, unabhängig von der Untergrundfarbe).
3. **Ausrichten**: Winkel, bei dem Spalten- und Zeilenprofil der Maske die schärfsten Kanten haben; Körper ohne Nasen aus den Profilen (liefert den Maßstab), gerade Außenkanten für die Randregel.
4. **Suchen**: normierte Kreuzkorrelation mit Maske im logarithmierten Bild (ein Farbstich fällt heraus), 4 Lagen × 3 Maßstäbe, erst grob über alle Zellen (24 px pro Teil), dann fein für die 40 besten (56 px pro Teil); Suchfenster ±30 % einer Zelle, weil Poster und Puzzle sich nicht exakt decken.
5. **Markante Bildpunkte (SIFT, über OpenCV)**: Bildpunkte des Teils werden im ganzen Motiv gesucht; eine Ähnlichkeitsabbildung (Drehung, Maßstab, Verschiebung) per RANSAC muss zu mindestens 4 Punkten passen, der Maßstab höchstens 30 % vom erwarteten abweichen. Das ist unabhängig von der Drehung und verträgt Verschiebungen zwischen Poster und Puzzle. Gibt es keine stimmige Lage, entscheidet Schritt 4.
6. **Bewerten**: Softmax über die feinen Werte; Platz 1–3 mindestens 2 Zellen auseinander; gelegte Teile scheiden aus. Ein SIFT-Treffer kommt auf Platz 1 (4 Punkte 75 %, 6 Punkte 94 %). Ab 50 % gilt Platz 1 als sicher.

Testsatz: 24 Teile mit bekannter Position, alle aus dem Bereich oben links (Reihen 2–5, Spalten 2–7), dazu ein Teil vom Burgturm (Reihe 10, Spalte 38) in zwei Fotos. Die Korrelation allein trifft 22 von 26 und versagt am Burgturm-Teil (Platz 7 bzw. 14), weil Poster und Puzzle dort etwa eine halbe Zelle gegeneinander verschoben sind. SIFT gibt für 12–17 von 26 Teilen eine Lage an, alle richtig; Himmel- und Wolkenteile haben zu wenige markante Punkte. Kombiniert: 24 von 26. Der Testsatz ist nicht repräsentativ für das ganze Motiv.

## Bauen und prüfen

```bash
# Unit-Tests des Verfahrens
cd PuzzelknechtCore && swift test

# Verfahren gegen eigene Testfotos (Dateinamen r<Reihe>c<Spalte>.HEIC)
swift run -c release pk-eval --box ../prototyp/testdaten/weiss/poster.HEIC \
  --pieces ../prototyp/testdaten/weiss/teile --grid 40x25
```

Die App: `Puzzelknecht.xcodeproj` in Xcode (ab Version 16) öffnen, iPhone wählen, starten.

Die Testfotos liegen nicht im Repo, weil die Rechte am Puzzlemotiv beim Verlag bzw. Illustrator liegen. Wer selbst testet, legt `poster.jpg` und `teile/r<Reihe>c<Spalte>.jpg` in einen Unterordner von `prototyp/testdaten/`.

## Datenschutz

Alle Fotos werden nur auf dem Gerät verarbeitet und gespeichert. Die App braucht keinen Netzzugang.
