# App Store Connect – metadata

Everything App Store Connect asks for, in English (U.S.) and German. Character limits are Apple's;
`tools/appstore/check.py` counts them. `tools/appstore/appstore.py` enters these texts and settings through
the App Store Connect API, so this file is the single source.

## App information

| Field | Value |
|---|---|
| Name | Puzzleknecht |
| Bundle ID | de.wanner-it.puzzleknecht |
| SKU | puzzleknecht-ios |
| Primary language | as chosen when the app record was created; both localizations are filled |
| Primary category | Entertainment |
| Secondary category | Utilities |
| Content rights | Contains no third-party content except the sample motif, Pieter Bruegel the Elder, "The Tower of Babel" (1563, public domain) |
| Copyright | 2026 Gerhard Wanner |
| Price | Free |
| Availability | All countries |
| Platforms | iPhone only; Mac with Apple silicon and Apple Vision Pro: not offered (camera app) |

## URLs

| Field | Value |
|---|---|
| Privacy policy URL | https://diavolezza.github.io/puzzleknecht/privacy.html |
| Support URL | https://diavolezza.github.io/puzzleknecht/support.html |
| Marketing URL | https://github.com/Diavolezza/Puzzleknecht |

The two pages are in `docs/appstore/web/` (both languages on one page each) and are published on GitHub Pages
from the repository Diavolezza/Diavolezza.github.io (folder `puzzleknecht/`).

## App privacy ("nutrition label")

- Data collection: **"No, we do not collect data from this app."**
- Reason: no accounts, no server, no analytics, no ads, no network access. Photos and puzzles stay on the
  iPhone. The diagnosis and the statistics are files the user sends himself through the share sheet; the
  developer receives them only as an ordinary e-mail or message, the app transmits nothing.
- Privacy manifest: `Puzzleknecht/PrivacyInfo.xcprivacy` (no tracking, no collected data; UserDefaults with
  reason CA92.1).
- Export compliance: `ITSAppUsesNonExemptEncryption = NO` (no encryption of its own).

## Age rating (questionnaire)

All questions: **None / No** (no violence, no sexual content, no profanity, no drugs, no gambling, no
contests, no medical topics, no web access, no user-generated content, no messaging, no advertising,
no in-app purchases, no parental controls or age assurance needed). Expected result: 4+.

## App Review

| Field | Value |
|---|---|
| Sign-in required | No |
| Contact | Gerhard Wanner, info@wanner-it.de (phone is entered in App Store Connect) |

**Review notes** (max. 4000)

```
Puzzleknecht shows where a jigsaw piece belongs. The user photographs the finished picture once (from the box or poster) and then photographs single pieces.

You do not need a jigsaw puzzle to test the app: on the first screen, tap "Try the sample" (German: "Beispiel ausprobieren"). It opens a 300-piece puzzle of Bruegel's "The Tower of Babel" (public domain) with three sample piece photos. Tap one of them: the app shows row and column, the spot in the picture and how to turn the piece. The sample can also be added again under Settings > Add the sample puzzle.

With a real puzzle: "New puzzle", photograph the box, enter the number of pieces, then "Photograph piece" with a single piece on a plain surface.

Everything runs on the device. The app has no account, no server, no network access, no ads, no tracking and no in-app purchases. The camera is used only for the two kinds of photos described above. "Send diagnosis" and "Send statistics" only open the share sheet with a file the user can send if he wants to.
```

## Texts – English (U.S.)

**Subtitle** (max. 30)

```
Where does this piece go?
```

**Promotional text** (max. 170, can be changed at any time without a new version)

```
Photograph the box once, then any single piece: Puzzleknecht shows the row, the column and how to turn it. Works offline, without an account. Try the built-in sample.
```

**Keywords** (max. 100, comma-separated, no spaces; words from the name and subtitle count anyway)

```
jigsaw,puzzle,pieces,finder,helper,solver,camera,photo,1000,500,hobby,offline,position,box,poster
```

**Description** (max. 4000)

```
Puzzleknecht finds where a jigsaw piece belongs. Photograph the finished picture once, from the box or the poster. Then photograph a single piece: the app shows the row and the column, marks the spot in the picture and tells you how to turn the piece.

HOW IT WORKS
• Photograph the picture from above. The app finds the edges, straightens the photo and suggests columns and rows for your number of pieces.
• Put a single piece on a plain surface and photograph it from above.
• You get up to three suggestions with their probability. A piece with a straight edge is searched along the matching border.
• Tap "Fits" and the spot is marked as placed and no longer suggested. Placed spots can be released again.
• For plain pieces such as sky or water the app colours the area where the piece can be, instead of guessing a single spot.

TRY IT FIRST
No puzzle at hand? The built-in sample, Bruegel's "The Tower of Babel" with 300 pieces, comes with three piece photos to tap.

FOR PUZZLERS
• Several puzzles at the same time, each with its own progress.
• Hints step by step if you like: first the rough area, then the exact spot.
• A new photo of the picture can replace a poor one later, placed pieces are kept.
• Puzzles of any size: the piece count is never rounded.

PRIVATE AND ECONOMICAL
Everything runs on your iPhone: classical image processing, no server, no account, no network access, no AI data centre. Your photos never leave the device. No ads, no tracking, no in-app purchases.

In English and German.

Tips for good results: even light without hard shadows, the picture lying flat, and the top of the photo pointing to the top of the puzzle, then the turn hint is right.
```

## Texts – German

**Untertitel** (max. 30)

```
Wo gehört das Teil hin?
```

**Werbetext** (max. 170)

```
Einmal die Schachtel fotografieren, dann ein einzelnes Teil: Puzzleknecht zeigt Reihe, Spalte und wie es gedreht gehört. Ohne Netz, ohne Konto. Mit Beispiel zum Testen.
```

**Schlüsselwörter** (max. 100)

```
puzzle,puzzleteil,teile,finden,helfer,kamera,foto,1000,500,hobby,offline,puzzeln,legen,schachtel
```

**Beschreibung** (max. 4000)

```
Puzzleknecht findet, wo ein Puzzleteil hingehört. Fotografiere einmal das fertige Motiv, von der Schachtel oder vom Poster. Dann fotografierst du ein einzelnes Teil: Die App zeigt Reihe und Spalte, markiert die Stelle im Motiv und sagt, wie das Teil gedreht werden muss.

SO FUNKTIONIERT ES
• Das Motiv von oben fotografieren. Die App findet die Ränder, richtet das Foto gerade und schlägt Spalten und Reihen zur Teilezahl vor.
• Ein einzelnes Teil auf einen einfarbigen Untergrund legen und von oben fotografieren.
• Du bekommst bis zu drei Vorschläge mit Wahrscheinlichkeit. Ein Teil mit gerader Kante wird am passenden Rand gesucht.
• „Passt“ tippen: Die Stelle gilt als gelegt und wird nicht mehr vorgeschlagen. Gelegte Stellen lassen sich wieder freigeben.
• Bei einfarbigen Teilen wie Himmel oder Wasser färbt die App den Bereich, in dem das Teil liegen kann, statt eine einzelne Stelle zu raten.

ERST AUSPROBIEREN
Kein Puzzle zur Hand? Das eingebaute Beispiel, der „Turmbau zu Babel“ von Bruegel mit 300 Teilen, bringt drei Teilfotos zum Antippen mit.

FÜR PUZZLER
• Mehrere Puzzles gleichzeitig, jedes mit eigenem Fortschritt.
• Hinweise auf Wunsch in Stufen: erst der ungefähre Bereich, dann die genaue Stelle.
• Ein schlechtes Foto vom Motiv lässt sich später ersetzen, gelegte Teile bleiben erhalten.
• Puzzles jeder Größe: Die Teilezahl wird nie gerundet.

PRIVAT UND SPARSAM
Alles läuft auf deinem iPhone: klassische Bildverarbeitung, kein Server, kein Konto, kein Netz, kein KI-Rechenzentrum. Deine Fotos verlassen das Gerät nicht. Keine Werbung, kein Tracking, keine In-App-Käufe.

Auf Deutsch und Englisch.

Tipps für gute Ergebnisse: gleichmäßiges Licht ohne harte Schatten, das Motiv flach hingelegt und oben im Foto auch oben im Puzzle, dann stimmt der Drehhinweis.
```

## What's new

The text for the version being prepared (`VERSION` in `tools/appstore/appstore.py`). Not used for 1.0.

**What's new** (max. 4000)

```
• Posters and boxes with a border: the picture inside the frame line is now found and cut out on its own.
• New: “Adjust corners” – set the four corners of the picture by hand, with a magnifier. Dragged slowly, a point moves more finely than your finger.
• New sample puzzle: The Tower of Babel by Pieter Bruegel the Elder.
• Small fixes in the layout.
```

**Neu in dieser Version** (max. 4000)

```
• Poster und Schachteln mit Rand: Das Bild innerhalb der Rahmenlinie wird jetzt selbst gefunden und ausgeschnitten.
• Neu: „Ecken anpassen“ – die vier Ecken des Bilds von Hand setzen, mit Lupe. Langsam gezogen bewegt sich ein Punkt feiner als der Finger.
• Neues Beispielpuzzle: Der Turmbau zu Babel von Pieter Bruegel dem Älteren.
• Kleine Korrekturen in der Darstellung.
```
