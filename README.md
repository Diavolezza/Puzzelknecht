# Puzzleknecht – where does this piece go?

**English** · [Deutsch](README.de.md) · [App Store](https://apps.apple.com/app/id6840569304)

<img src="Puzzleknecht/Assets.xcassets/AppIcon.appiconset/AppIcon.png" alt="App icon: orange jigsaw puzzle with a gap, magnifying glass" width="128" align="right">

An iPhone app for jigsaw puzzlers. Photograph the finished picture once (box or poster), then photograph a
single piece: the app shows where it belongs, how likely that is, and how to turn the piece. Up to three
suggestions; pieces already placed drop out. Everything runs on the iPhone; the app needs no network.

The app speaks German when the iPhone is set to German, and English otherwise.

No puzzle at hand? "Try the sample" opens Pieter Bruegel the Elder's "The Tower of Babel" (public domain) as a 300-piece
puzzle with three piece photos to tap. The piece photos are drawn from the motif by
`tools/sample/make_sample.py`, they are not photos of a real puzzle.

## How it finds a piece

1. **Picture**: the poster or box is found against the table by colour distance (fallback: Vision's
   rectangle detection) and straightened. Portrait or landscape is chosen once, then the app suggests columns
   and rows that give exactly the piece count with roughly square pieces.
2. **Piece**: Vision's foreground mask cuts the piece out, whatever the background. The piece is turned
   straight; its body without the knobs gives the scale, straight outer edges mark edge pieces.
3. **Free search**: masked normalised cross-correlation (OpenCV) of the piece over the whole picture,
   4 orientations × 5 scales, coarse at half resolution, then fine at the 80 best spots. The image is
   taken logarithmically, so a colour cast between poster and puzzle cancels out. Edge pieces are also
   searched in a band along the matching border.
4. **Keypoints**: SIFT points of the piece are matched against the whole picture (computed in tiles to keep
   memory low); a similarity transform found by RANSAC must fit at least 4 points. A hit has to agree with
   the free search, because repeating patterns such as dark foliage can fool SIFT.
5. **Offset**: poster and puzzle never line up exactly. The app learns the offset from its own confident
   hits, without any help from the user.
6. **Uncertain pieces** (below 50 %): piece and close-ups of 3 × 3 cells around the 30 best spots are
   enlarged threefold and compared with SIFT. A spot moves to first place only with at least 8 matching
   points and twice as many as the best close-up that does not overlap it. For plain pieces (water,
   sky) the app colours the plausible area instead of naming single cells.

On the test set (19 pieces of a 1000-piece puzzle with known positions) the first suggestion is right for
16 pieces and one of the three suggestions for 18; about 4 seconds per piece on a Mac. The test set is
small, and plain pieces remain the hard case.

## Energy efficiency

Everything runs on the iPhone: no server, no cloud, no network access, no neural network – classical
image processing with OpenCV. Per-step timing in `pk-eval` showed that an extra search round for
uncertain pieces cost 26 s per piece and changed no result; it was replaced by a close-up comparison
(about 1 s). Time per piece fell from 12 s to 4 s with the same hit rate. Computing SIFT in tiles cut
the memory for preparing a picture from about 2 GB to 200 MB. Details, lessons and the next
measurements: [`docs/energy.md`](docs/energy.md).

## Project layout

| Folder | Contents |
|---|---|
| `Puzzleknecht.xcodeproj`, `Puzzleknecht/` | iOS app (SwiftUI, SwiftData, iOS 17 or later), German and English |
| `PuzzleknechtCore/` | Swift package with the method, unit tests and the test tool `pk-eval` |
| `prototyp/` | Feasibility study in Python/OpenCV, see `prototyp/README.md` |
| `docs/energy.md` | Energy efficiency: decisions, measurements, changes (running record) |
| `tools/make_icon.py` | Draws the app icon |
| `tools/sample/` | Builds the sample puzzle (public-domain paintings only) |
| `tools/appstore/`, `docs/appstore/` | App Store: texts, web pages, upload, screenshots, API script (see `docs/appstore/release.md`) |

## Build and test

```bash
cd PuzzleknechtCore

# unit tests
swift test

# the app's whole chain against your own test photos
swift run -c release pk-eval --box ../prototyp/testdaten/<set>/poster.jpg \
  --pieces ../prototyp/testdaten/<set>/teile --grid 40x25 --no-rectify --thorough
```

The app: open `Puzzleknecht.xcodeproj` in Xcode 16 or later, choose an iPhone, run.

`pk-eval` options:

| Option | Meaning |
|---|---|
| `--grid 40x25` or `--count 1000` | grid as columns × rows, or let the tool suggest one from the piece count |
| `--no-rectify` | the picture is already straightened |
| `--thorough` | close-up comparison for uncertain pieces, as in the app |
| `--exhaustive` | additional full-resolution search for uncertain pieces (slow, for experiments) |
| `--exclude-truth` | treats the true cell as already placed (checks that a wrongly marked spot is still suggested) |
| `--save-pieces DIR` | saves each cut-out piece as PNG |
| `--no-calibration` | skips the second pass that learns the offset from the other pieces |

A file name containing `r<row>c<column>` (counted from 1, e.g. `sky_r2c31.jpg`) gives the true position;
`pk-eval` then counts hits and prints the time per step.

A diagnosis report sent from the app (“Send diagnosis”) is a ZIP with the picture and the piece photo; if the tester knew the right spot, it is in the file name, so the unpacked folder works as a test set as it is.

The test photos are not in the repository: the rights to the puzzle pictures belong to their publishers
and illustrators. To test yourself, put a picture and a folder of piece photos into a subfolder of
`prototyp/testdaten/` (ignored by git).

## Licence

MIT – see [LICENSE](LICENSE).

OpenCV (Apache License 2.0) is included through [opencv-spm](https://github.com/yeatse/opencv-spm).
The sample motifs (Bruegel, Munch, Turner) are in the public domain.

## Privacy

All photos are processed and stored only on the device. The app has no network access.

## Also by the same developer

- **Wortuhr** – the time in words, for Mac, iPhone and iPad:
  [App Store](https://apps.apple.com/app/id6826591590) · [GitHub](https://github.com/Diavolezza/wortuhr)
- **CreepSmash** – tower defense for 1 to 4 players, for iPhone, iPad and Mac:
  [App Store](https://apps.apple.com/app/id6825708987) · [GitHub](https://github.com/Diavolezza/CreepSmashIOS)
