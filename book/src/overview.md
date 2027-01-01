# Overview & Architecture

`libunic` is a pure-FOL (`fol` 0.11.1 or newer, `fol_model = "memo"`, zero external dependencies beyond bundled `std`) **Unicode 16.0.0** foundation library designed as the single Unicode source of truth across the `fol-libs` ecosystem.

## Module Architecture

Every submodule is exported directly from `src/lib.fol` via `use[exp]` with zero `ali[exp]` nominal wrapper types so downstream libraries share 100% nominal type identity:

- `libunic::scalar`: scalar validity predicates, shared `UtfError` / `UtfErrorKind` / `Endian`, and formal `thm[exp]` invariants.
- `libunic::tables`: generated Unicode 16.0.0 read-only lookup tables and Base91 / 3-stage trie primitives.
- `libunic::utf8`, `libunic::utf16`, `libunic::utf32`: strict and lossy Unicode codecs, streaming PTY scanner, BOM detection, and LSP 3.17 offset conversion.
- `libunic::props`, `libunic::script`, `libunic::casing`: UAX #44 general categories & binary properties, all 168 Unicode 16.0.0 scripts + `Script_Extensions`, and full/simple case folding + context-sensitive `SpecialCasing`.
- `libunic::grapheme`, `libunic::width`, `libunic::category`: UAX #29 extended grapheme clusters (including full GB9c and Kitty `U+10EEEE` placeholders), UAX #11 + UTS #51 terminal display width, clipping/truncation, and semantic terminal glyph classification.
- `libunic::norm`, `libunic::bidi`, `libunic::linebreak`: UAX #15 normalization (`NFC`/`NFD`/`NFKC`/`NFKD`), full UAX #9 BiDi (depth 125 + BD16 brackets), and UAX #14 line breaking + UAX #29 word & sentence boundaries.

## Compact Unicode 16.0.0 Tables

All Unicode 16.0.0 tables are generated deterministically by `tools/gen_ucd.lua` from 22 pinned UCD files verified against SHA-256 digests in `tools/ucd_manifest.lua`.

Because FOL 0.8.1 lowers global string literals directly into static `.rodata` with O(1) `.str_byte(s, i)` access, `tools/gen_ucd.lua` encodes all 3-stage deduplicated tries (512-codepoint superblocks -> 32-codepoint blocks -> 1- or 2-byte leaves) and sorted binary-search tables in printable ASCII Base91 (ASCII `35..126` excluding `\`). Planes `0..3` and Plane `14` occupy the compact trie domain, while unassigned Planes `4..13` and PUA Planes `15..16` are handled via constant-time plane guards verified by codegen assertions.

| Table Module | Contents | `.rodata` Footprint |
| :--- | :--- | ---: |
| `props_data.fol` | 189-entry palette (`Gc` + 56-value `CCC` + 15 binary flags) + `PROPS_EXTRA_PALETTE` (Math/Emoji) + decimal/digit ranges | 49.8 KiB |
| `script_data.fol` | 171 scripts, ISO-15924 tags, canonical names, RTL/CJK flags, `Script_Extensions` | 46.2 KiB |
| `case_data.fol` | 189-entry 4-slot signed-delta palette + full fold & unconditional `SpecialCasing` | 15.1 KiB |
| `grapheme_data.fol` | `GbClass` + `IncbClass` + `Extended_Pictographic` 1-byte leaves | 12.4 KiB |
| `width_data.fol` | `EawClass` + emoji & zero-width flags 1-byte leaves | 14.3 KiB |
| `norm_data.fol` | 4-form QC trie + pre-expanded NFD/NFKD pool + 961 NFC composition pairs | 71.5 KiB |
| `bidi_data.fol` | 23 `BidiClass` values + normative `Bidi_Mirrored` bit + `BidiBrackets` (128) + `BidiMirroring` (428) | 17.5 KiB |
| `break_data.fol` | 48 `LineBreak` + 19 `WordBreak` + 15 `SentenceBreak` 1-byte tries | 56.9 KiB |

## 100% Official Unicode 16.0.0 Conformance (`oslo make test-ucd`)

`tools/run_ucd_conformance.lua` verifies SHA-256 digests of the official Unicode 16.0.0 UCD test suites and exercises `libunic` against 100% of every file (0 failures):

| Official Unicode 16.0.0 Suite | Verified Coverage | Result |
| :--- | :--- | :--- |
| `GraphemeBreakTest.txt` | `1,093 / 1,093` (forward + backward + `vec[u32]`) | 100% (0 failures) |
| `WordBreakTest.txt` | `1,826 / 1,826` | 100% (0 failures) |
| `SentenceBreakTest.txt` | `512 / 512` | 100% (0 failures) |
| `LineBreakTest.txt` | `16,672 / 16,672` (batch + lazy `LineBreakIter`) | 100% (0 failures) |
| `NormalizationTest.txt` | `19,965 / 19,965` rows + Part 2 `1,094,979 / 1,094,979` scalars | 100% (0 failures) |
| `BidiCharacterTest.txt` | `91,707 / 91,707` (levels + visual order) | 100% (0 failures) |
| `BidiTest.txt` | `490,846` rows (`770,241 / 770,241` evaluations) | 100% (0 failures) |
| `CaseFolding.txt` | `1,590 / 1,590` C/S/F/T entries + 1,112,064-scalar identity sweep | 100% (0 failures) |
| `SpecialCasing.txt` | `119 / 119` unconditional & conditional entries | 100% (0 failures) |
| `EastAsianWidth.txt` | `1,114,112 / 1,114,112` codepoints | 100% (0 failures) |

## Zero-Alloc & ASCII Fast-Paths

- Per-codepoint queries perform zero heap allocations and short-circuit ASCII (`cp < 128`) before touching any trie.
- Scanners and buffer encoders take borrowed `[bor]` / `[mut, bor]` `vec[u8]` slices.
- `width::str_width_range`, `grapheme::next_grapheme_range`, and `norm::quick_check_bytes` include tight ASCII fast-paths.

## Formal `thm[exp]` Verification

`fol code check` statically proves 9 core safety theorems across the package:

1. `scalar::surrogates_never_valid`: UTF-16 surrogates (`0xD800..0xDFFF`) are never valid scalars.
2. `scalar::utf8_len_in_bounds`: every valid scalar encodes to `1..=4` UTF-8 bytes.
3. `scalar::utf16_len_in_bounds`: every valid scalar encodes to `1..=2` UTF-16 code units.
4. `scalar::display_width_bounded`: clamped display width is always in `0..=2`.
5. `scalar::hangul_s_index_bounds`: Hangul syllable lead index is strictly in `0..19`.
6. `utf16::surrogate_pair_high_bounds`: supplementary scalar high surrogates lie in `0xD800..0xDBFF`.
7. `utf16::surrogate_pair_low_bounds`: supplementary scalar low surrogates lie in `0xDC00..0xDFFF`.
8. `width::wcwidth_range`: POSIX `wcwidth` result is always in `-1..=2`.
9. `bidi::max_depth_valid`: UAX #9 BiDi stack depth is strictly bounded by `0..=125`.
