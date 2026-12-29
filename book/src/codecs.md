# UTF-8, UTF-16, UTF-32 & LSP Offsets

## Scalar Primitives (`libunic::scalar`)

Unicode scalar values are represented as `u32` (`0x0000..0xD7FF` and `0xE000..0x10FFFF`):

- `MAX_SCALAR: u32 = 1114111` (`U+10FFFF`)
- `REPLACEMENT_CHAR: u32 = 65533` (`U+FFFD`)
- `is_valid_scalar(cp: u32): bol`, `is_surrogate(cp: u32): bol`
- `utf8_len(cp: u32): int` (`1..=4`), `utf16_len(cp: u32): int` (`1..=2`)
- `UtfError { kind: UtfErrorKind, offset: int, len: int }` and `Endian` (`Little | Big`)

## UTF-8 (`libunic::utf8`)

`libunic::utf8` enforces RFC 3629 Table 3-7 byte ranges (rejecting overlong sequences, CESU-8 surrogates `ED A0 80..ED BF BF`, and values above `U+10FFFF`) and WHATWG maximal-subpart `U+FFFD` replacement length on malformed inputs.

### Streaming PTY Scanner

For incremental byte streams such as terminal PTY parsers (`libftui`, `libterm`), `scan_at` and `scan_range` distinguish incomplete valid prefixes from immediately invalid sequences:

```fol
use libunic: pkg = {"libunic"};

var buf: vec[u8] = { 240, 159 };
var s: libunic::utf8::Utf8Scan = libunic::utf8::scan_at([bor]buf, 0);
// s.kind == ScanKind::Partial, s.len == 0 (wait for more bytes)

var bad_surr: vec[u8] = { 237, 160 };
var m: libunic::utf8::Utf8Scan = libunic::utf8::scan_at([bor]bad_surr, 0);
// m.kind == ScanKind::Malformed, m.len == 1 (early byte-2 rejection)
```

### Forward/Backward Stepping & Strict Validation

- `decode_at(bytes[bor], pos): Utf8Step` — WHATWG maximal-subpart lossy decode
- `decode_at_strict(bytes[bor], pos): Utf8Step / scalar::UtfError` — typed error kind (`OverlongSequence`, `SurrogateCodepoint`, `OutOfRange`, `UnexpectedEof`, `InvalidLeadByte`, `InvalidContinuation`)
- `decode_prev(bytes[bor], pos): Utf8Step`, `next_pos`, `prev_pos`, `is_char_boundary`
- `validate`, `is_valid`, `char_count`, `decode_strict`, `decode_lossy`, `decode_str`, `to_valid_str_lossy`
- `push_cp`, `push_cp_strict`, `encode_cp`, `encode_cps`, `slice_bytes`, `slice_str`, `push_slice`, `push_str`, `hex_val`

## UTF-16 & LSP 3.17 Offsets (`libunic::utf16`)

- Surrogate helpers: `is_high_surrogate`, `is_low_surrogate`, `encode_surrogate_pair`, `decode_surrogate_pair`
  - `decode_surrogate_pair(high, low)` distinguishes error kinds: `UnpairedLowSurrogate` when `high` is a low surrogate, `OutOfRange` when `high` is not a surrogate, and `UnpairedHighSurrogate` when `high` is a valid high surrogate paired with a non-low `low`.
- Unit & byte codecs: `decode_unit_at`, `decode_strict`, `decode_lossy`, `decode_bytes`, `decode_bytes_lossy`, `push_cp_units`, `encode_str`, `encode_bytes`
  - `decode_bytes` reports `UtfError.offset` and `UtfError.len` in **bytes** (scaling unit surrogate errors by `* 2` alongside `OddByteLength`).
- LSP 3.17 line offset conversion:
  - `utf16_len_of_bytes(bytes[bor], start, end_ex): int`
  - `utf8_offset_to_utf16(line_bytes[bor], byte_offset): int`
  - `utf16_offset_to_utf8(line_bytes[bor], utf16_col): int` — clamps a column pointing into the middle of a surrogate pair to the start byte offset of the 4-byte UTF-8 scalar.

```fol
var line: vec[u8] = .str_bytes("aé中🚀z");
var u16: int = libunic::utf16::utf8_offset_to_utf16([bor]line, 10); // 5
var mid: int = libunic::utf16::utf16_offset_to_utf8([bor]line, 4);   // 6 (start of 🚀)
```

## UTF-32 & BOM Sniffing (`libunic::utf32`)

`detect_bom` inspects 4-byte UTF-32 signatures (`FF FE 00 00`, `00 00 FE FF`) before 3-byte UTF-8 (`EF BB BF`) and 2-byte UTF-16 (`FF FE`, `FE FF`) so UTF-32 LE is never misidentified as UTF-16 LE + NUL.

- `BomKind` (`None | Utf8 | Utf16Le | Utf16Be | Utf32Le | Utf32Be`)
- `detect_bom`, `bom_len`, `strip_bom_offset`
- `validate_scalars`, `decode_utf32_bytes`, `decode_utf32_bytes_lossy`, `encode_utf32_bytes`
