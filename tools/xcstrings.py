"""Annäherung an die Sortierung, mit der Xcode die Schlüssel in .xcstrings ordnet (ICU-artig)."""
import unicodedata

def _base(ch):
    d = unicodedata.normalize('NFD', ch)
    return d[0]

# Reihenfolge der Satz- und Sonderzeichen wie in der ICU-Grundsortierung
_PUNCT = "_-–—,;:!¡?¿.…'‘’‚\"“”„«»()[]{}§¶@*/\\&#%‰′″`´^¨+±<=>|~¤$€£°"

def key(s):
    prim, sec, ter = [], [], []
    for ch in s:
        b = _base(ch)
        cat = unicodedata.category(b)
        if ch.isspace():
            cls = 0
        elif cat[0] in 'PS':
            cls = 1
        elif cat[0] == 'N':
            cls = 2
        else:
            cls = 3
        if cls == 1:
            v = _PUNCT.index(b) if b in _PUNCT else 1000 + ord(b)
        elif cls == 3:
            v = b.casefold()
        else:
            v = ord(b)
        prim.append((cls, v))
        sec.append(len(unicodedata.normalize('NFD', ch)))
        ter.append(0 if ch.islower() else 1)
    return (prim, sec, ter)


# --- Textkatalog lesen und im Format von Xcode schreiben -------------------------------------
# Xcode schreibt die Kataloge beim Bauen neu (Einrückung, " : ", Sortierung). Weicht die Datei im
# Repo davon ab, entstehen lokale Änderungen, die das Ziehen neuer Stände blockieren.
# Aufruf: python3 tools/xcstrings.py KATALOG [--set DE EN]... [--remove DE]... [--drop-stale]
import json
import sys


def load(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def save(path, d):
    d['strings'] = dict(sorted(d['strings'].items(), key=lambda kv: key(kv[0])))
    for v in d['strings'].values():
        if 'localizations' in v:
            v['localizations'] = dict(sorted(v['localizations'].items()))
    with open(path, 'w', encoding='utf-8') as f:
        f.write(json.dumps(d, ensure_ascii=False, indent=2, separators=(',', ' : ')))


def set_string(d, de, en):
    d['strings'][de] = {"localizations": {
        "de": {"stringUnit": {"state": "translated", "value": de}},
        "en": {"stringUnit": {"state": "translated", "value": en}}}}


if __name__ == '__main__':
    args = sys.argv[1:]
    path, args = args[0], args[1:]
    d = load(path)
    while args:
        a = args.pop(0)
        if a == '--set':
            set_string(d, args.pop(0), args.pop(0))
        elif a == '--remove':
            d['strings'].pop(args.pop(0), None)
        elif a == '--drop-stale':
            for k in [k for k, v in d['strings'].items() if v.get('extractionState') == 'stale']:
                del d['strings'][k]
    save(path, d)
