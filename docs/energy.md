# Energy efficiency – design decisions, measurements and changes

Running record of what was decided, measured and changed for energy and resource use (material for a
blog post and the Green IT lectures at HFT Stuttgart). Times so far are CPU wall-clock times from
`pk-eval` on a Mac (Apple M3, release build), test set "Arthur 2": 19 pieces of a 1000-piece puzzle,
picture 2576 × 1826 px. Energy on the iPhone has not been measured yet (see "Next").

## Design decisions

- **Everything on the device, no network.** No server, no cloud inference, no upload of photos. Nothing
  is transferred and no data centre runs for the app. The app has no network access at all.
- **Classical image processing instead of a neural network.** DINOv2 and DISK/LightGlue were tried in
  the feasibility study (`prototyp/`). They helped little for the hard cases (plain sky, water, black)
  and would have meant a large model in the app and much more computation per piece. The app uses
  OpenCV without its DNN module: masked normalised cross-correlation and SIFT.
- **Picture prepared once per puzzle.** Search index and keypoints of the picture are built when a puzzle
  is opened (about 1.2 s) and kept while it stays open; each piece then only needs its own search.

## Measurements and changes

| Change | Before | After | Effect |
|---|---:|---:|---|
| Extra "thorough" search round for uncertain pieces (full resolution, 9 scales, 400 spots) | – | 26 s per uncertain piece | changed no result on the test set → **switched off** (only in `pk-eval --exhaustive`) |
| Close-up comparison for uncertain pieces instead | – | 0.3–1.0 s per uncertain piece | made one piece certain (dark foliage), no wrong promotion |
| Time per piece, mean over 19 pieces | 12.0 s | 4.0 s | −67 %, same hit rate (16/19 first, 18/19 top 3) |
| SIFT on the picture in tiles of 1200 px instead of in one go | about 2 GB peak memory (3600 px picture) | about 200 MB | 99 % of keypoints identical; probable cause of a crash when opening a new puzzle |
| Previous picture freed before preparing a new one | two prepared pictures in memory | one | less peak memory |
| Form shows a 1200 px preview instead of the full picture | full picture rescaled on every redraw (e.g. when the keyboard appears) | preview made once | against a 1–2 s delay of the keyboard |

Lessons:

- **Measure the benefit, not only the cost.** The thorough round looked sensible and cost 6.5 times the
  normal search – and on the test set it changed nothing. Only per-step timing (`pk-eval` prints it)
  made that visible.
- **Memory is a resource too.** The tiled SIFT gives the same result with a tenth of the memory; on the
  iPhone this decides whether the app is terminated by the system.

## Next

- Measure on the iPhone with Instruments (Power Profiler, Time Profiler; release build), like CreepSmash
  (`docs/energy.md` there). Scenes: preparing the picture, 10 pieces with clear results, 10 uncertain
  pieces, camera preview open for 60 s.
- Expectation to check: the **camera preview** (sensor, image pipeline, display) probably costs more
  than the search itself, because it runs the whole time one aims at a piece. Candidates: lower preview
  frame rate, stop the session as soon as the photo is taken.
- Keep the prepared picture on disk, so that it is not rebuilt each time the app starts.
