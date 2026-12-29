# Properties, Scripts & Case Mapping

## Character Properties (`libunic::props`)

All UAX #44 lookups resolve in O(1) via an ASCII fast-path or a single 3-stage trie lookup into a packed 138-entry palette containing `Gc`, 56-value `CCC`, and 15 binary properties:

- **General Category:** `Gc` (all 30 variants `Lu..Cn`), `GcMajor` (7 major classes), `general_category`, `major_category`, `gc_code`, `gc_from_name` (case/underscore/hyphen-insensitive short and long names).
- **Combining Class:** `combining_class(cp: u32): u8` (`0..254`).
- **Binary Properties:** `is_white_space`, `is_horizontal_space`, `is_alphabetic`, `is_cased`, `is_uppercase`, `is_lowercase`, `is_titlecase`, `is_default_ignorable`, `is_xid_start`, `is_xid_continue`, `is_id_start`, `is_id_continue`, `is_case_ignorable`, `is_soft_dotted`, `is_pattern_white_space`, `is_pattern_syntax`, `is_hex_digit`, `is_mark`, `is_mark_nonspacing_or_enclosing`, `is_mark_spacing_combining`, `is_punctuation`, `is_control`, `is_c0_or_c1`, `is_word_char`.
- **Numeric Values:** `decimal_value(cp: u32): opt[u8]` (`Nd` decimal digits `0..9`), `digit_value(cp: u32): opt[u8]` (includes superscripts and circled digits).
- **ASCII & POSIX / `libregx` Layer:** `is_ascii_*` predicates, `PROP_DIGIT`..`PROP_MARK`, and `match_prop(prop_id, cp)` (negative `prop_id` negates the match).

## Scripts & `Script_Extensions` (`libunic::script`)

Covers all **168 Unicode 16.0.0 scripts** (including newly added scripts such as `Garay`) plus `Common` (`0`), `Inherited` (`1`), and `Unknown` (`2`) (`SCRIPT_COUNT = 171`):

- `script_of(cp: u32): u8`
- `script_extensions(cp: u32): vec[u8]` and zero-alloc `has_script_extension(cp: u32, sc: u8): bol`
- `script_tag(sc: u8): str` (ISO-15924 4-letter code, e.g. `"Latn"`, `"Arab"`, `"Gara"`)
- `script_name(sc: u8): str` (canonical UCD name)
- `script_from_name(name: str): opt[u8]` (accepts tags or long names, case/underscore/hyphen/space-insensitive)
- `is_rtl_script(sc: u8): bol`, `is_cjk_script(sc: u8): bol`

## Case Folding & `SpecialCasing` (`libunic::casing`)

> Note: The module is named `casing` because `case` is a reserved keyword in FOL.

Implements complete Unicode 16.0.0 `CaseFolding.txt` (`C`, `S`, `F`, `T`) and `SpecialCasing.txt` (unconditional 1-to-N expansions plus context-sensitive `Final_Sigma`, `After_Soft_Dotted`, `More_Above`, `Before_Dot`, `After_I`, Turkic, and Lithuanian rules):

- **Scalar:** `fold_simple`, `fold_simple_turkic`, `fold_full` (`CaseMap3`), `fold_full_turkic`, `to_lower_cp`, `to_upper_cp`, `to_title_cp`.
- **String:** `fold_str`, `to_lower`, `to_upper`, `to_title`, `to_lower_locale`, `to_upper_locale` (`CaseLocale::{Default, Turkic, Lithuanian}`).
- **Buffer Writers (`pro[exp]`):** `fold_into`, `to_lower_into`, `to_upper_into`.
- **Equivalence:** `eq_ignore_case` (full folding: `"Straße"` == `"STRASSE"`), `eq_ignore_case_simple`, `cp_eq_ignore_case(a, b, unicode)`.

```fol
var lo: str = libunic::casing::to_lower("ΟΔΥΣΣΕΥΣ");                                      // "οδυσσευς"
var tr: str = libunic::casing::to_upper_locale("i", libunic::casing::CaseLocale::Turkic); // "İ"
var eq: bol = libunic::casing::eq_ignore_case("Straße", "STRASSE");                       // true
```
