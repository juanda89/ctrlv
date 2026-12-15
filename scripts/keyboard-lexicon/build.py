#!/usr/bin/env python3
"""Builds the keyboard's word lists (iOS/Resources/Keyboard/lexicon-<lang>.bin).

    python3 scripts/keyboard-lexicon/build.py            # downloads the sources once
    python3 scripts/keyboard-lexicon/build.py --cache DIR

Source: the word lists of Android's open-source keyboard (AOSP LatinIME,
Apache License 2.0), which carry a 0-255 frequency per word. They date from
2014, so supplement-<lang>.tsv adds and re-rates current vocabulary. Words
under RARE_BELOW are kept only so the keyboard knows they exist and leaves
them alone when typed: offering them, or reading swipes as them, makes the
guesses worse, not better. Under MIN_FREQUENCY the list is mostly noise.

The output is a memory-mappable table sorted by "folded" form (lowercase, no
accents, no apostrophes, ñ kept as its own letter '{'), which is what the
keyboard searches by: prefix for completions, exact for validity, first and
last letter for swipes. Sources/KeyboardEngine/Lexicon.swift reads it, and
Sources/KeyboardEngine/TextFolding.swift folds what people type the same way.
"""
import argparse
import base64
import gzip
import pathlib
import re
import struct
import sys
import unicodedata
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parents[2]
HERE = pathlib.Path(__file__).resolve().parent
OUT = ROOT / "iOS" / "Resources" / "Keyboard"
AOSP = "https://android.googlesource.com/platform/packages/inputmethods/LatinIME/+/refs/heads/main/dictionaries/{name}.combined.gz?format=TEXT"
SOURCES = {"en": "en_US_wordlist", "es": "es_wordlist"}
MIN_FREQUENCY = 20
RARE_BELOW = 50

FLAG_NO_SUGGEST = 1  # never offered, completed or swiped; still a valid word when typed
FLAG_RARE = 2  # known, never offered; gives way to a far commoner word one slip away

# Spanish has no usable flag in the source (it marks "serie" and "amarillo"),
# so the words never to offer are listed here. Typing them is not corrected.
ES_NO_SUGGEST = """
puta putas puto putos mierda mierdas polla pollas coño coños joder jodido jodida jodidos cabrón cabrona cabrones
gilipollas pendejo pendeja pendejos pendejas verga vergas culo culos chocho teta tetas pene penes vagina zorra zorras
maricón maricones marica maricas follar follando follada chingar chingada chingado chingados pinche hijueputa
malparido malparida gonorrea culero culeros mamada mamadas mamón carajo cojones porno pornografía semen
masturbación masturbarse puñeta pajero putear hijoputa hijaputa cagar cagada cagado
""".split()

# AOSP's "this is a typo of X" list also covers real words next to a commoner
# one on the keyboard ("nut" → "but"). Those stay ordinary words here; only
# non-words and missing apostrophes become forced corrections.
SKIP_FORCED = {"hoes", "hoe", "fora", "lust", "thong", "nit", "motes", "lets"}


def fold(word):
    out = []
    for ch in word.lower():
        if ch == "ñ":
            out.append("{")
            continue
        if ch in "'’-.":
            continue
        base = "".join(c for c in unicodedata.normalize("NFD", ch) if not unicodedata.combining(c))
        if len(base) == 1 and "a" <= base <= "z":
            out.append(base)
        else:
            return None
    return "".join(out) or None


def fetch(name, cache):
    path = cache / f"{name}.combined"
    if not path.exists():
        print(f"downloading {name}", file=sys.stderr)
        with urllib.request.urlopen(AOSP.format(name=name), timeout=120) as response:
            path.write_bytes(gzip.decompress(base64.b64decode(response.read())))
    return path.read_text(encoding="utf-8")


def parse(text):
    """Yields (word, frequency, flags, fields); shortcuts attach to the word above them."""
    words, forced = [], {}
    current = None
    for line in text.splitlines():
        stripped = line.strip()
        if stripped.startswith("word="):
            fields = dict(part.split("=", 1) for part in stripped.split(",") if "=" in part)
            current = fields
            words.append(fields)
        elif stripped.startswith("shortcut=") and current is not None:
            fields = dict(part.split("=", 1) for part in stripped.split(",") if "=" in part)
            if fields.get("f") == "whitelist":
                forced[current["word"]] = (fields["shortcut"], current)
    return words, forced


def build(lang, cache):
    words, shortcuts = parse(fetch(SOURCES[lang], cache))
    entries = {}  # word -> [frequency, flags]
    for fields in words:
        word, frequency = fields["word"], int(fields["f"])
        if fields.get("not_a_word") == "true" or "nonword" in fields.get("flags", ""):
            continue
        if frequency < MIN_FREQUENCY or fold(word) is None or re.search(r"\d", word):
            continue
        flags = FLAG_NO_SUGGEST if "offensive" in fields.get("flags", "") else 0
        if frequency < RARE_BELOW:
            flags |= FLAG_RARE
        entries[word] = [frequency, flags]

    for line in (HERE / f"supplement-{lang}.tsv").read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        word, frequency = line.split("\t")
        entries[word] = [int(frequency), entries.get(word, [0, 0])[1] & ~FLAG_RARE]

    if lang == "es":
        for word in ES_NO_SUGGEST:
            for variant in (word, word.capitalize()):
                if variant in entries:
                    entries[variant][1] |= FLAG_NO_SUGGEST

    forced = {}
    for typed, (replacement, fields) in shortcuts.items():
        not_a_word = fields.get("not_a_word") == "true" or "nonword" in fields.get("flags", "")
        if typed in SKIP_FORCED or not (not_a_word or "'" in replacement):
            continue
        forced[typed.lower()] = replacement
        # The replacement must exist for the keyboard to offer it.
        for part in replacement.split(" "):
            if fold(part) and part not in entries and part.lower() not in entries:
                entries[part] = [90, 0]
    if lang == "en":
        forced.setdefault("i", "I")

    rows = sorted(((fold(word).encode("ascii"), -data[0], word, data[1]) for word, data in entries.items()))
    write(lang, rows, forced)
    return rows, forced


def write(lang, rows, forced):
    words = bytearray()
    folded = bytearray()
    word_offsets, folded_offsets = [0], [0]
    for folded_bytes, _, word, _ in rows:
        words += word.encode("utf-8")
        folded += folded_bytes
        word_offsets.append(len(words))
        folded_offsets.append(len(folded))
    corrections = "".join(f"{typed}\t{replacement}\n" for typed, replacement in sorted(forced.items())).encode("utf-8")
    count = len(rows)

    out = bytearray(b"CVLX")
    out += struct.pack("<5I", 1, count, len(words), len(folded), len(corrections))
    out += bytes(-negative for _, negative, _, _ in rows)
    out += bytes(flags for _, _, _, flags in rows)
    out += b"\0" * (-len(out) % 4)
    out += struct.pack(f"<{count + 1}I", *word_offsets)
    out += struct.pack(f"<{count + 1}I", *folded_offsets)
    out += words + folded + corrections
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f"lexicon-{lang}.bin").write_bytes(out)
    rare = sum(1 for _, _, _, flags in rows if flags & FLAG_RARE)
    print(f"{lang}: {count} words ({rare} rare), {len(forced)} forced corrections, {len(out) / 1e6:.2f} MB")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--cache", default=str(HERE / ".cache"), help="where the downloaded sources are kept")
    args = parser.parse_args()
    cache = pathlib.Path(args.cache)
    cache.mkdir(parents=True, exist_ok=True)
    for lang in SOURCES:
        build(lang, cache)


if __name__ == "__main__":
    main()
