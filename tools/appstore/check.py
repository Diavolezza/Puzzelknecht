#!/usr/bin/env python3
"""Counts the App Store texts in docs/appstore/metadata.md against Apple's limits."""
import pathlib, re

LIMITS = {"Subtitle": 30, "Untertitel": 30, "Promotional text": 170, "Werbetext": 170,
          "Keywords": 100, "Schlüsselwörter": 100, "Description": 4000, "Beschreibung": 4000,
          "Review notes": 4000, "What's new": 4000, "Neu in dieser Version": 4000}
PATTERN = r"\*\*([^*\n]+?)\*\* \(max\. \d+.*?\)\n\n```\n(.*?)\n```"


def texts():
    """All texts as [(name, value)] in the order of the file (English first, then German)."""
    text = (pathlib.Path(__file__).parents[2] / "docs/appstore/metadata.md").read_text()
    return [(m.group(1), m.group(2)) for m in re.finditer(PATTERN, text, re.S)]


if __name__ == "__main__":
    ok = True
    for name, value in texts():
        limit = LIMITS[name]
        good = len(value) <= limit
        ok &= good
        print(f"{name:18} {len(value):5} / {limit:4}  {'ok' if good else 'TOO LONG'}")
        if name in ("Keywords", "Schlüsselwörter") and " " in value:
            print("  ** keywords contain spaces **"); ok = False
    raise SystemExit(0 if ok else 1)
