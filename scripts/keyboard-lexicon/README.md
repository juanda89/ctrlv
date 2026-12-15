# Keyboard word lists

`build.py` writes `iOS/Resources/Keyboard/lexicon-en.bin` and `lexicon-es.bin`, the word lists the
iOS keyboard reads (`Sources/KeyboardEngine/Lexicon.swift`).

```bash
python3 scripts/keyboard-lexicon/build.py
```

- **Source:** the word lists of Android's open-source keyboard (AOSP LatinIME), Apache License 2.0
  (`LICENSE-APACHE-2.0.txt`). The script downloads them once into `.cache/` (git-ignored). The
  attribution that ships inside the keyboard is `iOS/Resources/Keyboard/lexicon-NOTICE.txt`.
- **`supplement-<lang>.tsv`:** words the 2014 lists lack or underrate (app names, chat words).
  One `word<TAB>frequency` per line, on the lists' 0-255 scale.
- **Frequency tiers:** under 20 a word is dropped; from 20 to 49 it is "rare" (known, so it is left
  alone when typed, but never offered, completed or read from a swipe); 50 and up is offered.
- After changing anything here, run `swift test --filter KeyboardEngineTests`: the accuracy
  benchmarks run on these very files.
