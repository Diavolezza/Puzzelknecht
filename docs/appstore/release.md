# Releasing Puzzleknecht in the App Store

All commands run from the repository root on the Mac. The API script needs the team key in
`~/.appstoreconnect/` (the CreepSmash key works, see `tools/appstore/appstore.py`).

| Step | Command or place | Result |
|---|---|---|
| 1. Check the app | Xcode: run on the iPhone, try "Try the sample"; `cd PuzzleknechtCore && swift test` | sample works, tests pass |
| 2. Screenshots | `tools/appstore/screenshots.sh` | `build/appstore/<en,de>/iphone/*.png`, 1320 × 2868 |
| 3. Upload a build | `tools/appstore/release.sh` | prints the build number (YYMMDD.HHMM) |
| 4. Fill in the entry | `python3 tools/appstore/appstore.py --apply --screenshots --build last` | texts, URLs, categories, age rating, review contact and notes, price, countries, screenshots, build; internal testers get it in TestFlight at once (add `--family` to give it to the external group "Familie" too, after Apple's beta review) |
| 5. App Privacy (web only) | App Store Connect › Puzzleknecht › App Privacy › Get Started: "No, we do not collect data from this app" › Save › Publish | "Data Not Collected" |
| 6. Look over it | `python3 tools/appstore/appstore.py` and the web page of the version | nothing missing |
| 7. Submit | `python3 tools/appstore/appstore.py --submit` | "Waiting for Review" |

If `--submit` reports "unfulfilled compliance requirement": open the version on the web and click "Add for Review";
App Store Connect then names the missing compliance answer. For version 1.0 it was the China mainland question on
AI-generated content (AIGC): **No**, the app generates no content, it only compares photos.

Everything the script writes comes from `docs/appstore/metadata.md`; `tools/appstore/check.py` counts the
characters. If a step of the script reports `!`, that item can be done on the web instead; the rest goes on.

The privacy and support pages are published from the repository Diavolezza/Diavolezza.github.io, folder
`puzzleknecht/` (source: `docs/appstore/web/`).

## A later version

1. Raise the version in Xcode (target Puzzleknecht › General › Version, i.e. `MARKETING_VERSION`, e.g. 1.0.2 or 1.1); the scripts read it from there. The build number is set by `release.sh` from the clock.
2. Rewrite the "What's new" texts in `docs/appstore/metadata.md` (the script sends them for every version after 1.0).
3. Steps 2 to 7 as above; the script creates the new version if none is editable.
