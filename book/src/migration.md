# Migrating from `libbuzz`, `libftui` & `libregx`

`libunic` is designed as a drop-in superset of the duplicated Unicode modules previously maintained across `libbuzz`, `libftui`, and `libregx`.

## Migrating from `libbuzz/src/unicode/`

| Previous `libbuzz::unicode` Symbol | `libunic` Replacement |
| :--- | :--- |
| `decode_utf8_at`, `decode_utf8`, `encode_utf8`, `encode_cp` | `libunic::utf8::decode_at`, `decode_str`, `encode_cps`, `encode_cp` |
| `char_width`, `cluster_width` | `libunic::width::char_width`, `cluster_width_cps` |
| `segment_clusters`, `ClusterSpan` | `libunic::grapheme::segment_clusters_cps`, `ClusterSpan` |
| `detect_script`, `SCRIPT_*`, `SCRIPT_COUNT`, `script_tag`, `is_cjk_script` | `libunic::script::script_of`, `SCRIPT_*`, `SCRIPT_COUNT`, `script_tag`, `is_cjk_script` |
| `classify_category`, `category_name`, `CAT_*`, `is_sprite_cp`, `is_nerd_pua` | `libunic::category::classify_buzz`, `buzz_category_name`, `BUZZ_*`, `is_sprite_cp`, `is_nerd_pua` |
| `paragraph_dir`, `resolve_runs`, `BidiRun`, `DIR_RTL` | `libunic::bidi::paragraph_dir`, `resolve_runs_cps`, `BidiRun`, `Dir::Rtl` |
| `break_opportunities`, `BREAK_ALLOWED` / `PROHIBITED` / `MANDATORY` | `libunic::linebreak::line_breaks_cps`, `BreakKind::{Allowed, Prohibited, Mandatory}` |

## Migrating from `libftui/src/core/unicode/`

| Previous `libftui::core::unicode` Symbol | `libunic` Replacement |
| :--- | :--- |
| `utf8_scan_at`, `UTF8_WHOLE/PARTIAL/MALFORMED`, `push_utf8_cp`, `is_valid_scalar` | `libunic::utf8::scan_at`, `ScanKind::{Whole, Partial, Malformed}`, `push_cp`, `libunic::is_valid_scalar` |
| `next_grapheme_range`, `next_grapheme_bytes`, `segment_graphemes`, `GraphemeSpan`, `GraphemeIterator` | `libunic::grapheme::next_grapheme_range`, `next_grapheme_bytes`, `segment`, `GraphemeSpan`, `GraphemeIter` |
| `gwidth`, `gwidth_range`, `WIDTH_UNICODE/WCWIDTH/NO_ZWJ` | `libunic::width::str_width_with`, `str_width_range`, `WidthMethod::{Unicode, Wcwidth, NoZwj}` |
| `ClipIterator`, `clip_iter_new/next`, `clip_bytes`, `truncate` | `libunic::width::ClipIterator`, `clip_iter_new/next`, `clip_bytes`, `truncate` |
| `GraphemeCache`, `grapheme_cache_new`, `grapheme_cache_put` | `libunic::width::GraphemeCache`, `grapheme_cache_new(8192)`, `grapheme_cache_put` |
| `is_word_char`, `is_whitespace`, `is_c0_or_c1` | `libunic::props::is_word_char`, `is_white_space`, `is_c0_or_c1` |

## Migrating from `libregx/src/utf8/`

| Previous `libregx::utf8` Symbol | `libunic` Replacement |
| :--- | :--- |
| `decode_at`, `decode_prev`, `next_pos`, `prev_pos`, `is_char_boundary` | `libunic::utf8::decode_at`, `decode_prev`, `next_pos`, `prev_pos`, `is_char_boundary` |
| `push_cp`, `encode_cp`, `byte_at`, `slice_bytes`, `slice_str`, `push_slice`, `push_str`, `hex_val` | `libunic::utf8::push_cp`, `encode_cp`, `byte_at`, `slice_bytes`, `slice_str`, `push_slice`, `push_str`, `hex_val` |
| `is_ascii_*`, `is_word_char`, `PROP_*`, `match_prop` | `libunic::props::is_ascii_*`, `is_word_char`, `PROP_*`, `match_prop`, `match_property_name` |
| `fold_char`, `chars_eq_ci` | `libunic::casing::fold_simple`, `cp_eq_ignore_case` |

## Behavioral Improvements over Legacy Copies

1. Lone Regional Indicators (`U+1F1E6..U+1F1FF`) now report `char_width == 1` while paired flags report grapheme width `2`.
2. Katakana-Hiragana voiced sound marks (`U+3099`, `U+309A`) report width `0` instead of `2`.
3. `U+200B` ZWSP is classified as `GbClass::Control` per UAX #29.
4. Control character handling: `libunic::props::is_c0_or_c1(0)` returns `true` for NUL (`0x00`) per Unicode General Category `Cc` (`0x00..0x1F`, `0x7F..0x9F`) — unlike legacy `libftui` where `0x00` returned `false`. Display widths remain separated between `char_width` (`0` for all C0/C1 controls) and POSIX `wcwidth` (`0` for NUL `0x00`, `-1` for `0x01..0x1F` and `0x7F..0x9F`).
5. `libunic::props::match_prop(PROP_PUNCT, cp)` preserves full ASCII POSIX `[:punct:]` compatibility (including `+ = < > $ ^ \` | ~`) for `cp < 128` alongside full Unicode 16.0.0 `Gc::P` for non-ASCII codepoints.
6. Full Unicode 16.0.0 coverage replaces partial BMP `if`-ladders across properties, all 168 scripts (`171` `SCRIPT_*` constants), GB9c Indic conjuncts, multi-paragraph BiDi with isolates/brackets, and lazy UAX #14 line breaking.
