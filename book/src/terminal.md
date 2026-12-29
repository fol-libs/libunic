# Graphemes, Display Width & Categories

## Extended Grapheme Clusters (`libunic::grapheme`)

Implements complete Unicode 16.0.0 UAX #29 rules **GB1–GB13**, including:

- Complete **GB9c** Indic Conjunct Break (`InCB=Consonant`, `InCB=Linker`, `InCB=Extend`) across all Indic scripts in Unicode 16.0.0.
- **GB11** ZWJ emoji sequences (`Extended_Pictographic Extend* ZWJ × Extended_Pictographic`).
- **GB12/GB13** Regional Indicator flag pairs.
- **Kitty Graphics Protocol** Unicode placeholders (`U+10EEEE` + combining row/column diacritics).
- `U+200B` ZWSP classified strictly as `GbClass::Control`.
- 2-byte printable ASCII fast-path on `next_grapheme_range` and exact forward-matching backward segmentation on `prev_grapheme_range` / `prev_grapheme_range_with` (including WHATWG maximal-subpart parity on malformed UTF-8).

Key exports:

- `GbClass`, `IncbClass`, `GraphemeSpan`, `ClusterSpan`, `GraphemeIter`
- `gb_class`, `incb_class`
- `next_grapheme_range`, `next_grapheme_range_with`, `next_grapheme_bytes`, `prev_grapheme_range`, `prev_grapheme_range_with`, `is_grapheme_boundary`
- `iter_new`, `iter_next`, `segment`, `grapheme_count`
- `next_cluster_cps`, `segment_clusters_cps` (`vec[u32]` adapter for `libbuzz`)

## Terminal Display Width (`libunic::width`)

Combines Unicode 16.0.0 `EastAsianWidth.txt` and UTS #51 `emoji-data.txt` with configurable terminal conventions (`WidthConfig`):

- `WidthMethod::{Unicode, Wcwidth, NoZwj}`
- `AmbiguousWidth::{Narrow, Wide}` (`default_config()`, `cjk_config()`, `wcwidth_config()`)
- `kitty_placeholder: bol` (`U+10EEEE` cluster = width `1`)
- `control_neg_one: bol` (`char_width` returns `0` for C0/C1 controls; `wcwidth` returns `0` for NUL and `-1` for non-NUL C0/C1 controls)
- Lone Regional Indicators (`U+1F1E6..U+1F1FF`) have `char_width == 1` while paired flags (`🇺🇸`) have grapheme width `2`.
- Katakana-Hiragana voiced marks (`U+3099`, `U+309A`) have width `0`.
- Variation selector resolution tracks the **last** selector in the cluster (`VS15` `U+FE0E` downgrades to width `1`, `VS16` `U+FE0F` promotes to width `2` — e.g. `⌚+VS15+VS16` is width `2`, `⌚+VS16+VS15` is width `1`).

### Clipping, Truncation & Ring Cache

- `str_width`, `str_width_with`, `str_width_range` (printable ASCII fast-path)
- `grapheme_width`, `grapheme_width_with`, `cluster_width_cps`, `cluster_width_cps_with`
- `clip_bytes`, `clip_iter_new`, `clip_iter_next`, `truncate`
- `grapheme_cache_new(capacity)`, `grapheme_cache_put` (fixed-capacity ring buffer for cell storage)

```fol
var cfg: libunic::width::WidthConfig = libunic::width::default_config();
var tr: libunic::width::TruncatedText = libunic::width::truncate("a日本語b", 5, cfg);
// tr.text == "a日本", tr.width == 5
```

## Semantic Terminal Categories (`libunic::category`)

Classifies glyphs into 13 terminal/typography buckets (`TermCategory`: `Text`, `NerdPua`, `Emoji`, `Dingbat`, `Math`, `Box`, `Powerline`, `Braille`, `Geometric`, `LegacySprite` including Unicode 16.0 `U+1CC00..U+1CEBF` and `U+1FB00..U+1FBFF`, `Cjk`, `Control`, `Combining`) with helpers (`is_box_drawing`, `is_braille`, `is_powerline`, `is_legacy_sprite`, `is_sprite_cp`, `is_nerd_pua`) and an exact 8-bucket `libbuzz` mapper (`classify_buzz`, `buzz_category_name`, `BUZZ_TEXT..BUZZ_CJK`).
