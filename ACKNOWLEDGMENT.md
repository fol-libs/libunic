# Acknowledgments

`libunic` is a pure-FOL Unicode 16.0.0 foundation library. Its data tables,
algorithms, compression techniques, and conformance verification suites are
directly informed by the following standards, projects, and authors.

## Unicode Standard & Conformance Data

- **The Unicode Consortium** ([unicode.org](https://www.unicode.org/)) —
  Unicode Standard **16.0.0**, the Unicode Character Database (UCD), and the
  normative Unicode Standard Annexes & Technical Standards implemented in
  `libunic`:
  - **Unicode Core Spec Ch. 3** (UTF-8 / UTF-16 / UTF-32 well-formedness &
    case mapping context rules)
  - **UAX #9** — Unicode Bidirectional Algorithm (`BidiCharacterTest.txt`)
  - **UAX #11** — East Asian Width (`EastAsianWidth.txt`)
  - **UAX #14** — Unicode Line Breaking Algorithm (`LineBreakTest.txt`)
  - **UAX #15** — Unicode Normalization Forms (`NormalizationTest.txt`)
  - **UAX #24** — Unicode Script Property (`Scripts.txt`, `ScriptExtensions.txt`)
  - **UAX #29** — Unicode Text Segmentation (`GraphemeBreakTest.txt`,
    `WordBreakTest.txt`, `SentenceBreakTest.txt`)
  - **UAX #44** — Unicode Character Database (`UnicodeData.txt`, `PropList.txt`,
    `DerivedCoreProperties.txt`)
  - **UTS #51** — Unicode Emoji (`emoji-data.txt`)

## Open-Source Library & Algorithm Inspiration

- **[`unicode-rs`](https://github.com/unicode-rs)** (`unicode-width`,
  `unicode-segmentation`, `unicode-normalization`, `unicode-bidi`,
  `unicode-linebreak`, `unicode-ident`, MIT / Apache-2.0) — reference designs
  for multi-stage deduplicated lookup tries, streaming segmentation cursors,
  NFC quick-check fast-paths, and UAX #9 isolating run sequence resolution.
- **Andrew Gallant ([`BurntSushi/ucd-generate`](https://github.com/BurntSushi/ucd-generate),
  Unlicense / MIT)** — compact UCD codegen, range coalescing, and table
  compression strategies.
- **Tim Culverhouse ([`rockorager/libvaxis`](https://github.com/rockorager/libvaxis),
  MIT)** — terminal display width modes (`Unicode`, `Wcwidth`, `NoZwj`),
  `ClipIterator`, and fixed-capacity ring `GraphemeCache` ergonomics.
- **Kovid Goyal ([Kitty Graphics Protocol](https://sw.kovidgoyal.net/kitty/graphics-protocol/#unicode-placeholders),
  GPL-3.0 spec)** — Unicode placeholder clustering semantics (`U+10EEEE` +
  combining row/column diacritics).
- **WHATWG Encoding Standard & Markus Kuhn** — maximal-subpart `U+FFFD`
  replacement semantics and UTF-8 malformed-byte decoder test vectors.
