# Normalization, BiDi & Text Breaking

## Normalization (`libunic::norm`)

Implements full Unicode 16.0.0 **UAX #15** (`NormForm::{Nfc, Nfd, Nfkc, Nfkd}`):

- **Quick-Check fast-path:** `quick_check_bytes(bytes[bor], form): QuickCheck` (`Yes | No | Maybe`) scans ASCII bytes with zero table lookups and checks `NFC_QC`/`NFD_QC`/`NFKC_QC`/`NFKD_QC` + monotonic CCC. `normalize` and `is_normalized` exit immediately on `QuickCheck::Yes`.
- **Algorithmic Hangul:** All 11,172 Hangul syllables (`U+AC00..U+D7A3`) decompose and recompose algorithmically without table entries.
- **Canonical Ordering & Composition:** Stable insertion sort on non-zero CCC runs (`canonical_order`), UAX #15 §12 Stream-Safe `CGJ` (`U+034F`) helper (`stream_safe_cps`), and greedy canonical composition (`canonical_compose_pair`) respecting blocked combiners (PRI #29).
- **Convenience API:** `to_nfc`, `to_nfd`, `to_nfkc`, `to_nfkd`, `normalize_into` (zero-alloc writer), `canonical_decompose_cp`, `compat_decompose_cp`, and `strip_diacritics` (NFD + remove `Gc::Mn`).

## Bidirectional Algorithm (`libunic::bidi`)

Implements full Unicode 16.0.0 **UAX #9** across all 23 `BidiClass` values:

- Pure-LTR fast-path (`has_rtl == false`) when no RTL/isolate/embedding/AN characters are present.
- **P2/P3:** Paragraph base direction skipping nested isolate pairs (`LRI`/`RLI`/`FSI`..`PDI`).
- **X1–X8:** Directional status stack bounded at `MAX_DEPTH = 125` (statically proved by `max_depth_valid`).
- **X9/X10/BD13:** Isolating run sequences with `sos`/`eos` derivation.
- **W1–W7:** Weak type resolution (NSM, EN/AN, AL -> R, ES/CS, ET sequences, W7).
- **N0/BD16:** Paired bracket algorithm with 63-entry bracket stack and `U+2329`/`U+3008` canonical equivalence.
- **N1–N2, I1–I2, §5.2, L1–L2, L4:** Neutral/implicit resolution, X9 formatting retention, trailing whitespace/isolate reset, visual run reversal (`reorder_line_levels`), and glyph mirroring (`bidi_mirror`, `is_bidi_mirrored`, `visual_reorder_str`).

```fol
var vis: str = libunic::bidi::visual_reorder_str("שלום (אב)", libunic::bidi::BaseDir::Rtl);
// vis == "(בא) םולש"
```

## Line, Word & Sentence Breaking (`libunic::linebreak`)

- **UAX #14 Line Breaking (`LB1–LB31`):** All 48 Unicode 16.0.0 `LineBreak` classes (including Unicode 15.1/16.0 Indic Aksara classes `AK`/`AP`/`AS`/`VF`/`VI`), CM/ZWJ absorption (`LB9–LB10`), East Asian quotation rules (`LB15a–d`, `LB19a`), full numeric sequences (`LB25`), and RI pairs (`LB30a`).
  - Exports: `lb_class`, `lb_class_name`, `line_breaks`, `line_breaks_bytes`, `line_breaks_cps`, `line_iter_new`, `line_iter_next`.
- **UAX #29 Word Boundaries (`WB1–WB16`):** `word_breaks_cps`, `word_boundaries(text): vec[TextSpan]`, and `words(text): vec[TextSpan]` (filtering out pure whitespace/punctuation spans).
- **UAX #29 Sentence Boundaries (`SB1–SB12`):** `sentence_breaks_cps` and `sentence_boundaries(text): vec[TextSpan]`.
