# libunic

Pure-FOL **Unicode 16.0.0** foundation library (`fol` 0.11.1 or newer, `fol_model = "memo"`, zero external dependencies beyond bundled `std`).

`libunic` provides strict UTF-8/16/32 codecs (with LSP 3.17 offset mapping), UAX #44 properties & unified `\p{...}` lookup, all 168 Unicode 16.0.0 scripts + `Script_Extensions` (171 `SCRIPT_*` constants), full/simple case folding & locale-aware `SpecialCasing`, UAX #29 grapheme/word/sentence segmentation, UAX #11 + UTS #51 terminal display width, semantic terminal categories, UAX #15 normalization + D4 `stream_safe`, full multi-paragraph UAX #9 BiDi with L1 `reorder_line`, and lazy UAX #14 line breaking.

## Modules

All submodules are exported directly from `src/lib.fol` via `use[exp]` (zero `ali[exp]` nominal wrappers):

| Module | Standard / Scope | Key Exports |
| :--- | :--- | :--- |
| `libunic::scalar` | Core Spec Ch. 3 + `thm[exp]` | `MAX_SCALAR`, `REPLACEMENT_CHAR`, `UtfError`, `Endian`, `is_valid_scalar`, `is_surrogate`, `utf8_len`, `utf16_len` |
| `libunic::utf8` | RFC 3629 + WHATWG + PTY stream | `scan_at`, `scan_range`, `decode_at`, `decode_at_strict`, `decode_prev`, `validate`, `decode_lossy`, `push_cp`, `encode_cps` |
| `libunic::utf16` | RFC 2781 + LSP 3.17 | `decode_bytes`, `encode_bytes`, `encode_surrogate_pair`, `decode_surrogate_pair`, `utf8_offset_to_utf16`, `utf16_offset_to_utf8` |
| `libunic::utf32` | UTF-32 LE/BE + BOM sniffing | `BomKind`, `detect_bom`, `bom_len`, `strip_bom_offset`, `decode_utf32_bytes`, `encode_utf32_bytes` |
| `libunic::props` | UAX #44 + POSIX/`\p{...}` | `Gc` (30), `GcMajor`, `general_category`, `combining_class`, binary/emoji/math props, `PROP_*`, `match_prop`, `match_property_name` |
| `libunic::script` | UAX #24 (171 `SCRIPT_*`) | `SCRIPT_*` (all 171), `script_of`, `script_extensions`, `has_script_extension`, `script_tag`, `script_name`, `script_from_name`, `is_rtl_script`, `is_cjk_script` |
| `libunic::casing` | Unicode Ch. 3.13 + UAX #29 WB | `fold_simple`, `fold_full`, `to_lower`, `to_upper`, `to_title`, `to_lower_locale`, `to_upper_locale`, `to_title_locale`, `eq_ignore_case` |
| `libunic::grapheme` | UAX #29 + GB9c + Kitty | `GbClass`, `IncbClass`, `next_grapheme_range`, `next_grapheme_bytes`, `prev_grapheme_range_with`, `is_grapheme_boundary`, `iter_new`, `segment_clusters_cps` |
| `libunic::width` | UAX #11 + UTS #51 | `WidthConfig`, `eaw_class`, `char_width`, `wcwidth`, `str_width`, `cluster_width_cps_with`, `clip_bytes`, `ClipIterator`, `truncate`, `GraphemeCache` |
| `libunic::category` | Terminal glyph buckets | `TermCategory` (13), `classify`, `is_box_drawing`, `is_braille`, `is_powerline`, `is_legacy_sprite`, `is_sprite_cp`, `is_nerd_pua`, `classify_buzz`, `buzz_category_name` |
| `libunic::norm` | UAX #15 + §12 D4 | `NormForm`, `QuickCheck`, `quick_check_bytes`, `is_normalized`, `to_nfc`, `to_nfd`, `to_nfkc`, `to_nfkd`, `normalize_into`, `stream_safe`, `strip_diacritics` |
| `libunic::bidi` | UAX #9 (P1 + depth 125 + BD16) | `BaseDir`, `Dir`, `BidiClass` (23), `bidi_class`, `is_bidi_mirrored`, `bidi_mirror`, `resolve_str`, `resolve_cps`, `reorder_line`, `visual_reorder_str` |
| `libunic::linebreak` | UAX #14 + UAX #29 W/S | `lb_class`, `line_breaks`, `line_breaks_cps`, lazy `LineBreakIter` (`line_iter_new`/`next`), `word_boundaries`, `words`, `sentence_boundaries` |

## Usage

```fol
use libunic: pkg = {"libunic"};

// 1. Streaming UTF-8 PTY scan and LSP UTF-16 offset mapping
var line: vec[u8] = .str_bytes("aé中🚀z");
var col16: int = libunic::utf16::utf8_offset_to_utf16([bor]line, 10); // 5
var byte8: int = libunic::utf16::utf16_offset_to_utf8([bor]line, 4);  // 6 (clamps mid-surrogate)

// 2. Unified \p{...} property queries, graphemes, and terminal width
var is_gr: opt[bol] = libunic::props::match_property_name("sc=Greek", 945); // Some(true)
var w: int = libunic::width::str_width("👨‍👩‍👧‍👦 日本");                     // 5
var tr: libunic::width::TruncatedText = libunic::width::truncate("a日本語b", 5, libunic::width::default_config());

// 3. Normalization, locale-aware casing, multi-paragraph BiDi, and breaking
var nfc: str = libunic::norm::to_nfc("Cafe\u{0301}");
var ti: str = libunic::casing::to_title_locale("istanbul", libunic::casing::CaseLocale::Turkic); // "İstanbul"
var vis: str = libunic::bidi::visual_reorder_str("אב\r\nגד", libunic::bidi::BaseDir::Auto);      // "בא\r\nדג"
var ws: vec[libunic::linebreak::TextSpan] = libunic::linebreak::words("Hello, don't stop!");
```

## Formal Verification & 100% Unicode 16.0.0 Conformance

- **9 `thm[exp]` proofs** verified by `fol code check` (`surrogates_never_valid`, `utf8_len_in_bounds`, `utf16_len_in_bounds`, `display_width_bounded`, `hangul_s_index_bounds`, `surrogate_pair_high_bounds`, `surrogate_pair_low_bounds`, `wcwidth_range`, `max_depth_valid`).
- **Embedded `oslo make test` gate:** all `1,112,064` scalar UTF-8/UTF-16 round-trips + Markus Kuhn matrix, `1,093/1,093` `GraphemeBreakTest`, `1,826/1,826` `WordBreakTest`, `512/512` `SentenceBreakTest`, `1,283` `LineBreakTest`, `1,514` `NormalizationTest` rows + Part 2 identity over all `1,112,064` scalars + `11,172` Hangul syllables, and `772` `BidiCharacterTest` rows.
- **Full 100% `oslo make test-ucd` official Unicode 16.0.0 suites (0 failures):**
  - `GraphemeBreakTest`: `1,093 / 1,093` | `WordBreakTest`: `1,826 / 1,826` | `SentenceBreakTest`: `512 / 512` | `LineBreakTest`: `16,672 / 16,672`
  - `NormalizationTest`: `19,965 / 19,965` rows + Part 2 `1,094,979 / 1,094,979` non-Part-1 scalars
  - `BidiCharacterTest`: `91,707 / 91,707` | `BidiTest`: `490,846` rows (`770,241 / 770,241` evaluations)
  - `CaseFolding`: `1,590 / 1,590` + identity sweep | `SpecialCasing`: `119 / 119` | `EastAsianWidth`: `1,114,112 / 1,114,112`
- **Reproducible UCD codegen:** `tools/gen_ucd.lua` verifies 22 pinned Unicode 16.0.0 files (SHA-256 in `tools/ucd_manifest.lua`) and generates compact Base91 3-stage `.rodata` tries (`~284 KiB` total).

## Build & Verify

Managed by [oslo](https://github.com/termworks/oslo) (`.make.lua`):

```sh
oslo make fmt       # format all FOL sources
oslo make check     # typecheck + prove all 9 theorems
oslo make test      # run embedded conformance, security, and parity suites
oslo make verify    # fmt-check + check + test
oslo make build     # build release static library (.fol/install/lib/liblibunic.a)
oslo make gen-ucd   # regenerate UCD 16.0.0 tables from --ucd-dir
oslo make test-ucd  # run all 10 official 100% Unicode 16.0.0 UCD conformance suites
```

## Documentation & License

Full reference chapters live in [`book/`](book/src/SUMMARY.md) (built with `mdbook build book`).
Upstream attribution is recorded in [`ACKNOWLEDGMENT.md`](ACKNOWLEDGMENT.md).

MIT. See [`LICENSE`](LICENSE).
