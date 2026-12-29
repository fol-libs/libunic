# libunic

Pure-FOL **Unicode 16.0.0** foundation library (`fol 0.8.1`, `fol_model = "memo"`, zero external dependencies beyond bundled `std`).

`libunic` provides strict UTF-8/16/32 codecs (with LSP 3.17 offset mapping), UAX #44 properties, all 168 Unicode 16.0.0 scripts + `Script_Extensions`, full/simple case folding & `SpecialCasing`, UAX #29 grapheme/word/sentence segmentation, UAX #11 + UTS #51 terminal display width, semantic terminal categories, UAX #15 normalization, UAX #9 BiDi, and UAX #14 line breaking.

## Modules

All submodules are exported directly from `src/lib.fol` via `use[exp]` (zero `ali[exp]` nominal wrappers):

| Module | Standard / Scope | Key Exports |
| :--- | :--- | :--- |
| `libunic::scalar` | Core Spec Ch. 3 + `thm[exp]` | `MAX_SCALAR`, `REPLACEMENT_CHAR`, `UtfError`, `Endian`, `is_valid_scalar`, `is_surrogate`, `utf8_len`, `utf16_len` |
| `libunic::utf8` | RFC 3629 + WHATWG + PTY stream | `scan_at`, `scan_range`, `decode_at`, `decode_at_strict`, `decode_prev`, `validate`, `decode_lossy`, `push_cp`, `encode_cps` |
| `libunic::utf16` | RFC 2781 + LSP 3.17 | `decode_bytes`, `encode_bytes`, `encode_surrogate_pair`, `utf8_offset_to_utf16`, `utf16_offset_to_utf8` |
| `libunic::utf32` | UTF-32 LE/BE + BOM sniffing | `BomKind`, `detect_bom`, `bom_len`, `strip_bom_offset`, `decode_utf32_bytes`, `encode_utf32_bytes` |
| `libunic::props` | UAX #44 + POSIX/`libregx` | `Gc` (30), `GcMajor`, `general_category`, `combining_class`, binary props, `decimal_value`, `digit_value`, `PROP_*`, `match_prop` |
| `libunic::script` | UAX #24 (171 IDs) | `script_of`, `script_extensions`, `has_script_extension`, `script_tag`, `script_name`, `script_from_name`, `is_rtl_script`, `is_cjk_script` |
| `libunic::casing` | Unicode Ch. 3.13 | `fold_simple`, `fold_full`, `to_lower`, `to_upper`, `to_title`, `to_lower_locale`, `to_upper_locale`, `eq_ignore_case` |
| `libunic::grapheme` | UAX #29 + GB9c + Kitty | `GbClass`, `IncbClass`, `next_grapheme_range`, `prev_grapheme_range`, `is_grapheme_boundary`, `iter_new`, `segment`, `segment_clusters_cps` |
| `libunic::width` | UAX #11 + UTS #51 | `WidthConfig`, `eaw_class`, `char_width`, `wcwidth`, `str_width`, `clip_bytes`, `ClipIterator`, `truncate`, `GraphemeCache` |
| `libunic::category` | Terminal glyph buckets | `TermCategory` (13), `classify`, `is_box_drawing`, `is_braille`, `is_powerline`, `is_sprite_cp`, `is_nerd_pua`, `classify_buzz` |
| `libunic::norm` | UAX #15 | `NormForm`, `QuickCheck`, `quick_check_bytes`, `is_normalized`, `to_nfc`, `to_nfd`, `to_nfkc`, `to_nfkd`, `normalize_into`, `strip_diacritics` |
| `libunic::bidi` | UAX #9 (depth 125 + BD16) | `BaseDir`, `Dir`, `BidiClass` (23), `bidi_class`, `bidi_mirror`, `resolve_str`, `resolve_cps`, `reorder_line_levels`, `visual_reorder_str` |
| `libunic::linebreak` | UAX #14 + UAX #29 W/S | `lb_class`, `line_breaks`, `line_breaks_cps`, `line_iter_new`, `word_boundaries`, `words`, `sentence_boundaries` |

## Usage

```fol
use libunic: pkg = {"libunic"};

// 1. Streaming UTF-8 PTY scan and LSP UTF-16 offset mapping
var line: vec[u8] = .str_bytes("aé中🚀z");
var col16: int = libunic::utf16::utf8_offset_to_utf16([bor]line, 10); // 5
var byte8: int = libunic::utf16::utf16_offset_to_utf8([bor]line, 4);  // 6 (clamps mid-surrogate)

// 2. Graphemes, terminal width, and width-bounded truncation
var w: int = libunic::width::str_width("👨‍👩‍👧‍👦 日本"); // 5
var tr: libunic::width::TruncatedText = libunic::width::truncate("a日本語b", 5, libunic::width::default_config());

// 3. Normalization, case folding, BiDi, and line/word breaking
var nfc: str = libunic::norm::to_nfc("Cafe\u{0301}");
var same: bol = libunic::casing::eq_ignore_case("Straße", "STRASSE"); // true
var vis: str = libunic::bidi::visual_reorder_str("שלום (אב)", libunic::bidi::BaseDir::Rtl);
var ws: vec[libunic::linebreak::TextSpan] = libunic::linebreak::words("Hello, don't stop!");
```

## Formal Verification & Conformance

- **9 `thm[exp]` proofs** verified by `fol code check` (`surrogates_never_valid`, `utf8_len_in_bounds`, `utf16_len_in_bounds`, `display_width_bounded`, `hangul_s_index_bounds`, `surrogate_pair_high_bounds`, `surrogate_pair_low_bounds`, `wcwidth_range`, `max_depth_valid`).
- **Official Unicode 16.0.0 conformance suites** in `test/`:
  - All `1,112,064` valid scalar UTF-8 & UTF-16 round-trips + Markus Kuhn malformed matrix
  - `1,093 / 1,093` `GraphemeBreakTest.txt` (forward + backward + `vec[u32]`)
  - `1,514` `NormalizationTest.txt` 5-column rows (100% Part 0/3/4/5 + stratified Part 1/2) + all `11,172` Hangul syllables
  - `772 / 772` `BidiCharacterTest.txt` (resolved levels + L2 visual ordering)
  - `1,283` `LineBreakTest.txt` + `1,826` `WordBreakTest.txt` + `512` `SentenceBreakTest.txt`
- **Reproducible UCD codegen:** `tools/gen_ucd.lua` verifies all 22 pinned Unicode 16.0.0 UCD files against SHA-256 digests in `tools/ucd_manifest.lua` and generates compact Base91 3-stage `.rodata` tries (`~279 KiB` total).

## Build & Verify

Managed by [oslo](https://github.com/termworks/oslo) (`.make.lua`):

```sh
oslo make fmt       # format all FOL sources
oslo make check     # typecheck + prove all 9 theorems
oslo make test      # run all conformance, security, and parity suites
oslo make verify    # fmt-check + check + test
oslo make build     # build release static library (.fol/install/lib/liblibunic.a)
```

## Documentation & License

Full reference chapters live in [`book/`](book/src/SUMMARY.md) (built with `mdbook build book`).
Upstream attribution is recorded in [`ACKNOWLEDGMENT.md`](ACKNOWLEDGMENT.md).

MIT. See [`LICENSE`](LICENSE).
