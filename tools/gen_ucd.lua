-- Deterministic Oslo Lua Unicode 16.0.0 UCD -> FOL table generator.
-- Usage: oslo tools/gen_ucd.lua --ucd-dir /tmp/ucd-16.0.0 [--verify-only] [--only <name>]

local manifest = dofile("tools/ucd_manifest.lua")

local ucd_dir = "/tmp/ucd-16.0.0"
local out_dir = "src/tables"
local verify_only = false
local only_target = nil

local i = 1
while i <= #arg do
  if arg[i] == "--ucd-dir" and arg[i + 1] then
    ucd_dir = arg[i + 1]
    i = i + 2
  elseif arg[i] == "--out-dir" and arg[i + 1] then
    out_dir = arg[i + 1]
    i = i + 2
  elseif arg[i] == "--only" and arg[i + 1] then
    only_target = arg[i + 1]
    i = i + 2
  elseif arg[i] == "--verify-only" then
    verify_only = true
    i = i + 1
  else
    i = i + 1
  end
end

local function sha256_file(path)
  local res = oslo.run{ "sha256sum", path, capture = true }
  assert(res.ok, "sha256sum failed on " .. path)
  return (res.out or ""):match("^(%x+)")
end

local function ensure_ucd_files()
  for _, entry in ipairs(manifest.files) do
    local dest = ucd_dir .. "/" .. entry.path
    if not oslo.fs.stat(dest) then
      local dir = dest:match("^(.*)/[^/]+$")
      if dir then oslo.run{ "mkdir", "-p", dir } end
      local url = manifest.base_url .. entry.path
      local dl = oslo.run{ "curl", "-sfL", url, "-o", dest }
      assert(dl.ok, "failed to download " .. url)
    end
    local got = sha256_file(dest)
    assert(got == entry.sha256, ("sha256 mismatch for %s: got %s expected %s"):format(entry.path, tostring(got), entry.sha256))
  end
end

local function read_lines(rel_path)
  local lines = {}
  local f = assert(io.open(ucd_dir .. "/" .. rel_path, "r"))
  for line in f:lines() do
    lines[#lines + 1] = line
  end
  f:close()
  return lines
end

-- Parse standard UCD `XXXX[..YYYY] ; Value` lines into (lo, hi, value) callbacks.
local function parse_ranges(rel_path, fn)
  for _, raw in ipairs(read_lines(rel_path)) do
    local line = raw:gsub("#.*$", "")
    local range_s, val_s = line:match("^%s*([0-9A-Fa-f%.]+)%s*;%s*(.-)%s*$")
    if range_s and val_s then
      local lo_s, hi_s = range_s:match("^([0-9A-Fa-f]+)%.%.([0-9A-Fa-f]+)$")
      local lo, hi
      if lo_s then
        lo = tonumber(lo_s, 16)
        hi = tonumber(hi_s, 16)
      else
        lo = tonumber(range_s, 16)
        hi = lo
      end
      fn(lo, hi, val_s)
    end
  end
end

-- Parse UnicodeData.txt including `<..., First>` / `<..., Last>` ranges.
local function parse_unicode_data()
  local rows = {}
  local range_start = nil
  for _, raw in ipairs(read_lines("UnicodeData.txt")) do
    if raw ~= "" then
      local fields = {}
      local idx = 1
      for part in (raw .. ";"):gmatch("([^;]*);") do
        fields[idx] = part
        idx = idx + 1
      end
      local cp = tonumber(fields[1], 16)
      local name = fields[2] or ""
      if name:match(", First>$") then
        range_start = { cp = cp, fields = fields }
      elseif name:match(", Last>$") and range_start then
        for c = range_start.cp, cp do
          rows[c] = range_start.fields
        end
        range_start = nil
      else
        rows[cp] = fields
      end
    end
  end
  return rows
end

-- Base91 encoder using ASCII 35..126 excluding 92 ('\') — zero escaping in FOL string literals.
local function b91_char(d)
  assert(d >= 0 and d < 91, "b91 digit out of range: " .. tostring(d))
  local code = 35 + d
  if code >= 92 then code = code + 1 end
  return string.char(code)
end

local function enc1(v)
  return b91_char(v)
end

local function enc2(v)
  assert(v >= 0 and v < 8281, "enc2 out of range: " .. tostring(v))
  return b91_char(v // 91) .. b91_char(v % 91)
end

local function enc3(v)
  assert(v >= 0 and v < 753571, "enc3 out of range: " .. tostring(v))
  local d2 = v % 91
  local q = v // 91
  local d1 = q % 91
  local d0 = q // 91
  return b91_char(d0) .. b91_char(d1) .. b91_char(d2)
end

local function enc4(v)
  assert(v >= 0 and v < 68574961, "enc4 out of range: " .. tostring(v))
  local d3 = v % 91
  local q = v // 91
  local d2 = q % 91
  q = q // 91
  local d1 = q % 91
  local d0 = q // 91
  return b91_char(d0) .. b91_char(d1) .. b91_char(d2) .. b91_char(d3)
end

-- Build a 3-stage deduplicated trie over Planes 0..3 + Plane 14 (640 x 512-cp superblocks -> 16 x 32-cp blocks).
local function build_trie3(get_val, width)
  local enc_leaf = (width == 1) and enc1 or enc2
  local s3_parts = {}
  local blk_map = {}
  local blk_count = 0

  local s2_parts = {}
  local sb_map = {}
  local sb_count = 0

  local s1_parts = {}

  local function get_blk_id(base_cp)
    local buf = {}
    for off = 0, 31 do
      buf[off + 1] = enc_leaf(get_val(base_cp + off))
    end
    local key = table.concat(buf)
    local id = blk_map[key]
    if not id then
      id = blk_count
      blk_map[key] = id
      blk_count = blk_count + 1
      s3_parts[#s3_parts + 1] = key
    end
    return id
  end

  local function add_superblock(base_cp)
    local buf = {}
    for b = 0, 15 do
      buf[b + 1] = enc2(get_blk_id(base_cp + b * 32))
    end
    local key = table.concat(buf)
    local id = sb_map[key]
    if not id then
      id = sb_count
      sb_map[key] = id
      sb_count = sb_count + 1
      s2_parts[#s2_parts + 1] = key
    end
    s1_parts[#s1_parts + 1] = enc2(id)
  end

  for sb = 0, 511 do
    add_superblock(sb * 512)
  end
  for sb = 0, 127 do
    add_superblock(0xE0000 + sb * 512)
  end

  local s1 = table.concat(s1_parts)
  local s2 = table.concat(s2_parts)
  local s3 = table.concat(s3_parts)
  return s1, s2, s3, sb_count, blk_count
end

local function write_fol(path, content)
  local f = assert(io.open(path, "w"))
  f:write(content)
  f:close()
end

local function emit_str_const(name, data)
  return ('con[exp] %s: str = "%s";'):format(name, data)
end

-- Phase 2: General Category, CCC, binary properties, and decimal/digit numeric values.
local function gen_props()
  local GC_MAP = {
    Lu = 0, Ll = 1, Lt = 2, Lm = 3, Lo = 4,
    Mn = 5, Mc = 6, Me = 7,
    Nd = 8, Nl = 9, No = 10,
    Pc = 11, Pd = 12, Ps = 13, Pe = 14, Pi = 15, Pf = 16, Po = 17,
    Sm = 18, Sc = 19, Sk = 20, So = 21,
    Zs = 22, Zl = 23, Zp = 24,
    Cc = 25, Cf = 26, Cs = 27, Co = 28, Cn = 29,
  }
  local FLAG_BITS = {
    White_Space = 1,
    Alphabetic = 2,
    Cased = 4,
    Uppercase = 8,
    Lowercase = 16,
    Default_Ignorable_Code_Point = 32,
    XID_Start = 64,
    XID_Continue = 128,
    ID_Start = 256,
    ID_Continue = 512,
    Case_Ignorable = 1024,
    Soft_Dotted = 2048,
    Pattern_White_Space = 4096,
    Pattern_Syntax = 8192,
    Hex_Digit = 16384,
  }

  local EXTRA_BITS = {
    Math = 1,
    Emoji = 2,
    Emoji_Component = 4,
    Emoji_Modifier_Base = 8,
    Emoji_Presentation = 16,
    Emoji_Modifier = 32,
    Extended_Pictographic = 64,
  }

  local gc = {}
  local ccc = {}
  local flags = {}
  local extra_flags = {}

  parse_ranges("extracted/DerivedGeneralCategory.txt", function(lo, hi, val)
    local id = assert(GC_MAP[val], "unknown Gc: " .. val)
    for c = lo, hi do gc[c] = id end
  end)

  local ccc_set = { [0] = true }
  parse_ranges("extracted/DerivedCombiningClass.txt", function(lo, hi, val)
    local v = assert(tonumber(val), "bad CCC: " .. val)
    ccc_set[v] = true
    if v ~= 0 then
      for c = lo, hi do ccc[c] = v end
    end
  end)

  local ccc_palette = {}
  for v in pairs(ccc_set) do ccc_palette[#ccc_palette + 1] = v end
  table.sort(ccc_palette)
  local ccc_to_idx = {}
  for idx, v in ipairs(ccc_palette) do ccc_to_idx[v] = idx - 1 end
  assert(#ccc_palette <= 64, "CCC palette exceeds 6 bits")

  local function load_flags(file)
    parse_ranges(file, function(lo, hi, val)
      local bit = FLAG_BITS[val]
      if bit then
        for c = lo, hi do
          flags[c] = (flags[c] or 0) | bit
        end
      end
      local ebit = EXTRA_BITS[val]
      if ebit then
        for c = lo, hi do
          extra_flags[c] = (extra_flags[c] or 0) | ebit
        end
      end
    end)
  end
  load_flags("PropList.txt")
  load_flags("DerivedCoreProperties.txt")
  load_flags("emoji/emoji-data.txt")

  for c = 0x40000, 0xDFFFF do
    assert((flags[c] or 0) == 0 and (extra_flags[c] or 0) == 0 and (ccc[c] or 0) == 0 and (gc[c] or 29) == 29, "unexpected prop in planes 4..13")
  end
  for c = 0xF0000, 0x10FFFF do
    assert((flags[c] or 0) == 0 and (extra_flags[c] or 0) == 0 and (ccc[c] or 0) == 0, "unexpected flag/ccc in planes 15..16")
  end

  local palette = {}
  local extra_palette = {}
  local palette_map = {}
  local function palette_id(cp)
    local g = gc[cp] or 29
    local ci = ccc_to_idx[ccc[cp] or 0]
    local fl = flags[cp] or 0
    local ex = extra_flags[cp] or 0
    local v = g | (ci << 5) | (fl << 11)
    local key = tostring(v) .. ":" .. tostring(ex)
    local id = palette_map[key]
    if not id then
      id = #palette
      palette[#palette + 1] = v
      extra_palette[#extra_palette + 1] = ex
      palette_map[key] = id
    end
    return id
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(palette_id, 2)

  local ccc_s = {}
  for idx = 1, #ccc_palette do ccc_s[idx] = enc2(ccc_palette[idx]) end
  local pal_s = {}
  for idx = 1, #palette do pal_s[idx] = enc4(palette[idx]) end
  local expal_s = {}
  for idx = 1, #extra_palette do expal_s[idx] = enc2(extra_palette[idx]) end

  local udata = parse_unicode_data()
  local function build_digit_ranges(field_idx)
    local pts = {}
    for cp, fields in pairs(udata) do
      local s = fields[field_idx]
      if s and s ~= "" then
        local d = tonumber(s)
        if d and d >= 0 and d <= 9 then
          pts[#pts + 1] = { cp = cp, d = d }
        end
      end
    end
    table.sort(pts, function(a, b) return a.cp < b.cp end)
    local parts = {}
    local count = 0
    local j = 1
    while j <= #pts do
      local lo = pts[j].cp
      local base = pts[j].d
      local hi = lo
      while j + 1 <= #pts and pts[j + 1].cp == hi + 1 and pts[j + 1].d == base + (hi + 1 - lo) do
        j = j + 1
        hi = pts[j].cp
      end
      parts[#parts + 1] = enc4(lo) .. enc4(hi) .. enc2(base)
      count = count + 1
      j = j + 1
    end
    return table.concat(parts), count
  end

  local dec_s, dec_n = build_digit_ranges(7)
  local dig_s, dig_n = build_digit_ranges(8)

  local total_bytes = #ccc_s * 2 + #pal_s * 4 + #expal_s * 2 + #s1 + #s2 + #s3 + #dec_s + #dig_s
  local out = {
    ("// Generated from Unicode %s UCD (palette=%d, sb=%d, blk=%d, bytes=%d)."):format(
      manifest.version, #palette, sb_count, blk_count, total_bytes
    ),
    "",
    emit_str_const("PROPS_CCC_PALETTE", table.concat(ccc_s)),
    emit_str_const("PROPS_PALETTE", table.concat(pal_s)),
    emit_str_const("PROPS_EXTRA_PALETTE", table.concat(expal_s)),
    emit_str_const("PROPS_S1", s1),
    emit_str_const("PROPS_S2", s2),
    emit_str_const("PROPS_S3", s3),
    ("con[exp] PROPS_DECIMAL_COUNT: int = %d;"):format(dec_n),
    emit_str_const("PROPS_DECIMAL_RANGES", dec_s),
    ("con[exp] PROPS_DIGIT_COUNT: int = %d;"):format(dig_n),
    emit_str_const("PROPS_DIGIT_RANGES", dig_s),
    "",
    "fun[exp] props_packed(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) {",
    "        if (is_pua_plane(cp)) { return 28; };",
    "        return 29;",
    "    };",
    "    var pid: int = trie3_get2(PROPS_S1, PROPS_S2, PROPS_S3, cc);",
    "    return b91_4(PROPS_PALETTE, pid * 4);",
    "};",
    "",
    "fun[exp] props_extra(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    var pid: int = trie3_get2(PROPS_S1, PROPS_S2, PROPS_S3, cc);",
    "    return b91_2(PROPS_EXTRA_PALETTE, pid * 2);",
    "};",
    "",
    "fun[exp] props_ccc_from_idx(idx: int): u8 = {",
    "    return scalar::to_u8(b91_2(PROPS_CCC_PALETTE, idx * 2));",
    "};",
    "",
    "fun[exp] props_decimal_lookup(cp: u32): int = {",
    "    return range10_step_find(PROPS_DECIMAL_RANGES, PROPS_DECIMAL_COUNT, cp);",
    "};",
    "",
    "fun[exp] props_digit_lookup(cp: u32): int = {",
    "    return range10_step_find(PROPS_DIGIT_RANGES, PROPS_DIGIT_COUNT, cp);",
    "};",
    "",
  }
  write_fol(out_dir .. "/props_data.fol", table.concat(out, "\n"))
  print(("  props_data.fol: palette=%d, sb=%d, blk=%d (%.1f KiB)"):format(
    #palette, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 2: All 168 Unicode 16.0.0 scripts + Common/Inherited/Unknown + Script_Extensions.
local function gen_script()
  local tag_by_name = {}
  for _, raw in ipairs(read_lines("PropertyValueAliases.txt")) do
    local line = raw:gsub("#.*$", "")
    local prop, short_s, long_s = line:match("^%s*([%w_]+)%s*;%s*([%w_]+)%s*;%s*([%w_]+)")
    if prop == "sc" and short_s and long_s then
      tag_by_name[long_s] = short_s
    end
  end

  local pinned = {
    "Common", "Inherited", "Unknown",
    "Latin", "Greek", "Cyrillic", "Arabic", "Hebrew", "Devanagari",
    "Thai", "Han", "Hiragana", "Katakana", "Hangul",
  }
  local pinned_set = {}
  for _, n in ipairs(pinned) do pinned_set[n] = true end

  local found_scripts = {}
  local sc_cp = {}
  parse_ranges("Scripts.txt", function(lo, hi, val)
    found_scripts[val] = true
    for c = lo, hi do sc_cp[c] = val end
  end)

  local extra = {}
  for name in pairs(found_scripts) do
    if not pinned_set[name] then extra[#extra + 1] = name end
  end
  table.sort(extra)

  local ordered = {}
  for _, n in ipairs(pinned) do ordered[#ordered + 1] = n end
  for _, n in ipairs(extra) do ordered[#ordered + 1] = n end
  assert(#ordered == 171, "expected 171 scripts, got " .. tostring(#ordered))

  local id_by_name = {}
  local id_by_tag = {}
  local tags_buf = {}
  local names_buf = {}
  local name_offs = { enc2(0) }
  local name_pos = 0
  for idx, name in ipairs(ordered) do
    local id = idx - 1
    local tag = assert(tag_by_name[name], "missing ISO-15924 tag for " .. name)
    assert(#tag == 4, "ISO-15924 tag must be 4 bytes: " .. tag)
    id_by_name[name] = id
    id_by_tag[tag] = id
    tags_buf[idx] = tag
    names_buf[idx] = name
    name_pos = name_pos + #name
    name_offs[idx + 1] = enc2(name_pos)
  end

  for c = 0x40000, 0xDFFFF do assert(sc_cp[c] == nil, "unexpected script in planes 4..13") end
  for c = 0xF0000, 0x10FFFF do assert(sc_cp[c] == nil, "unexpected script in planes 15..16") end

  local s1, s2, s3, sb_count, blk_count = build_trie3(function(cp)
    local name = sc_cp[cp]
    if not name then return 2 end
    return id_by_name[name]
  end, 2)

  local scx_pool = {}
  local scx_offsets = { enc2(0) }
  local scx_set_id = {}
  local scx_entries = {}
  parse_ranges("ScriptExtensions.txt", function(lo, hi, val)
    local ids = {}
    for tok in val:gmatch("%S+") do
      ids[#ids + 1] = assert(id_by_tag[tok], "unknown scx tag: " .. tok)
    end
    table.sort(ids)
    local key = table.concat(ids, ",")
    local sid = scx_set_id[key]
    if not sid then
      sid = #scx_offsets - 1
      scx_set_id[key] = sid
      for _, id in ipairs(ids) do scx_pool[#scx_pool + 1] = enc2(id) end
      scx_offsets[#scx_offsets + 1] = enc2(#scx_pool)
    end
    scx_entries[#scx_entries + 1] = { lo = lo, hi = hi, sid = sid }
  end)
  table.sort(scx_entries, function(a, b) return a.lo < b.lo end)
  local scx_ranges_parts = {}
  for _, e in ipairs(scx_entries) do
    scx_ranges_parts[#scx_ranges_parts + 1] = enc4(e.lo) .. enc4(e.hi) .. enc2(e.sid)
  end

  local tags_s = table.concat(tags_buf)
  local names_s = table.concat(names_buf)
  local name_offs_s = table.concat(name_offs)
  local scx_ranges_s = table.concat(scx_ranges_parts)
  local scx_offs_s = table.concat(scx_offsets)
  local scx_pool_s = table.concat(scx_pool)
  local rtl_scripts = {}
  local bidi_rtl = {}
  parse_ranges("extracted/DerivedBidiClass.txt", function(lo, hi, val)
    if val == "R" or val == "AL" then
      for c = lo, hi do bidi_rtl[c] = true end
    end
  end)
  for cp, sname in pairs(sc_cp) do
    if bidi_rtl[cp] and sname ~= "Common" and sname ~= "Inherited" then
      rtl_scripts[sname] = true
    end
  end
  local cjk_scripts = { Han = true, Hiragana = true, Katakana = true, Hangul = true, Bopomofo = true }
  local flags_buf = {}
  for idx, name in ipairs(ordered) do
    local fl = 0
    if rtl_scripts[name] then fl = fl | 1 end
    if cjk_scripts[name] then fl = fl | 2 end
    flags_buf[idx] = enc1(fl)
  end
  local flags_s = table.concat(flags_buf)

  local total_bytes = #tags_s + #names_s + #name_offs_s + #flags_s + #s1 + #s2 + #s3 + #scx_ranges_s + #scx_offs_s + #scx_pool_s

  local out = {
    ("// Generated from Unicode %s UCD (scripts=%d, sb=%d, blk=%d, bytes=%d)."):format(
      manifest.version, #ordered, sb_count, blk_count, total_bytes
    ),
    "",
    ("con[exp] SCRIPT_TOTAL: int = %d;"):format(#ordered),
    emit_str_const("SCRIPT_TAGS_DATA", tags_s),
    emit_str_const("SCRIPT_NAMES_DATA", names_s),
    emit_str_const("SCRIPT_NAME_OFFS", name_offs_s),
    emit_str_const("SCRIPT_FLAGS_DATA", flags_s),
    emit_str_const("SCRIPT_S1", s1),
    emit_str_const("SCRIPT_S2", s2),
    emit_str_const("SCRIPT_S3", s3),
    ("con[exp] SCX_RANGE_COUNT: int = %d;"):format(#scx_entries),
    emit_str_const("SCX_RANGES", scx_ranges_s),
    emit_str_const("SCX_OFFSETS", scx_offs_s),
    emit_str_const("SCX_POOL", scx_pool_s),
    "",
    "fun[exp] script_id_lookup(cp: u32): u8 = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 2; };",
    "    return scalar::to_u8(trie3_get2(SCRIPT_S1, SCRIPT_S2, SCRIPT_S3, cc));",
    "};",
    "",
    "fun[exp] script_tag_at(sc: int): str = {",
    "    if (sc < 0 or sc >= SCRIPT_TOTAL) { return \"Zzzz\"; };",
    "    return str_slice(SCRIPT_TAGS_DATA, sc * 4, (sc * 4) + 4);",
    "};",
    "",
    "fun[exp] script_name_at(sc: int): str = {",
    "    if (sc < 0 or sc >= SCRIPT_TOTAL) { return \"Unknown\"; };",
    "    var s: int = b91_2(SCRIPT_NAME_OFFS, sc * 2);",
    "    var e: int = b91_2(SCRIPT_NAME_OFFS, (sc + 1) * 2);",
    "    return str_slice(SCRIPT_NAMES_DATA, s, e);",
    "};",
    "",
    "fun[exp] script_flags_at(sc: int): int = {",
    "    if (sc < 0 or sc >= SCRIPT_TOTAL) { return 0; };",
    "    return b91_1(SCRIPT_FLAGS_DATA, sc);",
    "};",
    "",
    "fun[exp] scx_set_lookup(cp: u32): int = {",
    "    return range10_find(SCX_RANGES, SCX_RANGE_COUNT, cp);",
    "};",
    "",
    "fun[exp] scx_set_start(sid: int): int = {",
    "    return b91_2(SCX_OFFSETS, sid * 2);",
    "};",
    "",
    "fun[exp] scx_set_end(sid: int): int = {",
    "    return b91_2(SCX_OFFSETS, (sid + 1) * 2);",
    "};",
    "",
    "fun[exp] scx_pool_at(idx: int): u8 = {",
    "    return scalar::to_u8(b91_2(SCX_POOL, idx * 2));",
    "};",
    "",
  }
  write_fol(out_dir .. "/script_data.fol", table.concat(out, "\n"))

  -- Emit all 171 compile-time SCRIPT_<UPPER_NAME> constants into src/script/ids.fol.
  local id_lines = {
    ("// Generated from Unicode %s UCD (all %d script constants)."):format(manifest.version, #ordered),
    "",
  }
  for idx, name in ipairs(ordered) do
    local const_name = "SCRIPT_" .. name:upper()
    id_lines[#id_lines + 1] = ("con[exp] %s: u8 = %d;"):format(const_name, idx - 1)
  end
  id_lines[#id_lines + 1] = ("con[exp] SCRIPT_COUNT: int = %d;"):format(#ordered)
  id_lines[#id_lines + 1] = ""
  write_fol("src/script/ids.fol", table.concat(id_lines, "\n"))

  print(("  script_data.fol: scripts=%d, sb=%d, blk=%d (%.1f KiB)"):format(
    #ordered, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 2: Simple & Full CaseFolding + Simple UnicodeData case + Unconditional SpecialCasing.
local function gen_case()
  local BIAS = 1114112
  local udata = parse_unicode_data()
  local simple_lo = {}
  local simple_up = {}
  local simple_ti = {}
  for cp, fields in pairs(udata) do
    local up_s = fields[13]
    local lo_s = fields[14]
    local ti_s = fields[15]
    if up_s and up_s ~= "" then simple_up[cp] = tonumber(up_s, 16) end
    if lo_s and lo_s ~= "" then simple_lo[cp] = tonumber(lo_s, 16) end
    if ti_s and ti_s ~= "" then simple_ti[cp] = tonumber(ti_s, 16)
    elseif up_s and up_s ~= "" then simple_ti[cp] = tonumber(up_s, 16) end
  end

  local fold_cs = {}
  local fold_f = {}
  for _, raw in ipairs(read_lines("CaseFolding.txt")) do
    local line = raw:gsub("#.*$", "")
    local cp_s, st_s, map_s = line:match("^%s*([0-9A-Fa-f]+)%s*;%s*([CFST])%s*;%s*([0-9A-Fa-f ]+)%s*;")
    if cp_s then
      local cp = tonumber(cp_s, 16)
      local seq = {}
      for tok in map_s:gmatch("[0-9A-Fa-f]+") do seq[#seq + 1] = tonumber(tok, 16) end
      if st_s == "C" or st_s == "S" then
        fold_cs[cp] = seq[1]
      elseif st_s == "F" then
        assert(#seq <= 3, "CaseFolding F > 3 scalars")
        fold_f[cp] = seq
      end
    end
  end

  local spec_lo = {}
  local spec_up = {}
  local spec_ti = {}
  for _, raw in ipairs(read_lines("SpecialCasing.txt")) do
    local line = raw:gsub("#.*$", "")
    if line:match("%S") then
      local parts = {}
      for seg in (line .. ";"):gmatch("([^;]*);") do
        parts[#parts + 1] = seg:match("^%s*(.-)%s*$")
      end
      if parts[1] ~= "" and (parts[5] == nil or parts[5] == "") then
        local cp = tonumber(parts[1], 16)
        local function parse_seq(s)
          local seq = {}
          for tok in s:gmatch("[0-9A-Fa-f]+") do seq[#seq + 1] = tonumber(tok, 16) end
          return seq
        end
        local lo_seq = parse_seq(parts[2])
        local ti_seq = parse_seq(parts[3])
        local up_seq = parse_seq(parts[4])
        if #lo_seq > 1 or (#lo_seq == 1 and lo_seq[1] ~= (simple_lo[cp] or cp)) then spec_lo[cp] = lo_seq end
        if #ti_seq > 1 or (#ti_seq == 1 and ti_seq[1] ~= (simple_ti[cp] or cp)) then spec_ti[cp] = ti_seq end
        if #up_seq > 1 or (#up_seq == 1 and up_seq[1] ~= (simple_up[cp] or cp)) then spec_up[cp] = up_seq end
      end
    end
  end

  local pal_entries = { enc4(BIAS) .. enc4(BIAS) .. enc4(BIAS) .. enc4(BIAS) }
  local pal_map = { ["0,0,0,0"] = 0 }
  local function simple_pid(cp)
    local d_lo = (simple_lo[cp] or cp) - cp
    local d_up = (simple_up[cp] or cp) - cp
    local d_ti = (simple_ti[cp] or cp) - cp
    local d_fo = (fold_cs[cp] or cp) - cp
    local key = ("%d,%d,%d,%d"):format(d_lo, d_up, d_ti, d_fo)
    local id = pal_map[key]
    if not id then
      id = #pal_entries
      pal_entries[#pal_entries + 1] = enc4(d_lo + BIAS) .. enc4(d_up + BIAS) .. enc4(d_ti + BIAS) .. enc4(d_fo + BIAS)
      pal_map[key] = id
    end
    return id
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(simple_pid, 2)

  local function encode_exp(tbl)
    local keys = {}
    for cp in pairs(tbl) do keys[#keys + 1] = cp end
    table.sort(keys)
    local k_parts, v_parts = {}, {}
    for idx, cp in ipairs(keys) do
      local seq = tbl[cp]
      k_parts[idx] = enc4(cp)
      v_parts[idx] = enc1(#seq) .. enc4(seq[1] or 0) .. enc4(seq[2] or 0) .. enc4(seq[3] or 0)
    end
    return table.concat(k_parts), table.concat(v_parts), #keys
  end

  local ff_k, ff_v, ff_n = encode_exp(fold_f)
  local sl_k, sl_v, sl_n = encode_exp(spec_lo)
  local su_k, su_v, su_n = encode_exp(spec_up)
  local st_k, st_v, st_n = encode_exp(spec_ti)

  local pal_s = table.concat(pal_entries)
  local total_bytes = #pal_s + #s1 + #s2 + #s3 + #ff_k + #ff_v + #sl_k + #sl_v + #su_k + #su_v + #st_k + #st_v

  local out = {
    ("// Generated from Unicode %s UCD (palette=%d, sb=%d, blk=%d, bytes=%d)."):format(
      manifest.version, #pal_entries, sb_count, blk_count, total_bytes
    ),
    "",
    ("con[exp] CASE_DELTA_BIAS: int = %d;"):format(BIAS),
    emit_str_const("CASE_PALETTE", pal_s),
    emit_str_const("CASE_S1", s1),
    emit_str_const("CASE_S2", s2),
    emit_str_const("CASE_S3", s3),
    ("con[exp] FOLD_FULL_COUNT: int = %d;"):format(ff_n),
    emit_str_const("FOLD_FULL_KEYS", ff_k),
    emit_str_const("FOLD_FULL_VALS", ff_v),
    ("con[exp] SPEC_LO_COUNT: int = %d;"):format(sl_n),
    emit_str_const("SPEC_LO_KEYS", sl_k),
    emit_str_const("SPEC_LO_VALS", sl_v),
    ("con[exp] SPEC_UP_COUNT: int = %d;"):format(su_n),
    emit_str_const("SPEC_UP_KEYS", su_k),
    emit_str_const("SPEC_UP_VALS", su_v),
    ("con[exp] SPEC_TI_COUNT: int = %d;"):format(st_n),
    emit_str_const("SPEC_TI_KEYS", st_k),
    emit_str_const("SPEC_TI_VALS", st_v),
    "",
    "fun[exp] case_palette_id(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    return trie3_get2(CASE_S1, CASE_S2, CASE_S3, cc);",
    "};",
    "",
    "fun[exp] case_delta_at(pid: int, slot: int): int = {",
    "    return b91_4(CASE_PALETTE, (pid * 16) + (slot * 4)) - CASE_DELTA_BIAS;",
    "};",
    "",
    "fun[exp] fold_full_find(cp: u32): int = { return key4_find(FOLD_FULL_KEYS, FOLD_FULL_COUNT, cp); };",
    "fun[exp] spec_lo_find(cp: u32): int = { return key4_find(SPEC_LO_KEYS, SPEC_LO_COUNT, cp); };",
    "fun[exp] spec_up_find(cp: u32): int = { return key4_find(SPEC_UP_KEYS, SPEC_UP_COUNT, cp); };",
    "fun[exp] spec_ti_find(cp: u32): int = { return key4_find(SPEC_TI_KEYS, SPEC_TI_COUNT, cp); };",
    "",
    "fun[exp] case_exp_len(vals: str, idx: int): u8 = { return scalar::to_u8(b91_1(vals, idx * 13)); };",
    "fun[exp] case_exp_cp(vals: str, idx: int, which: int): u32 = {",
    "    return scalar::to_u32(b91_4(vals, (idx * 13) + 1 + (which * 4)));",
    "};",
    "",
  }
  write_fol(out_dir .. "/case_data.fol", table.concat(out, "\n"))
  print(("  case_data.fol: palette=%d, sb=%d, blk=%d (%.1f KiB)"):format(
    #pal_entries, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 3: UAX #29 Grapheme_Cluster_Break + InCB + Extended_Pictographic.
local function gen_grapheme()
  local GB_MAP = {
    Other = 0, CR = 1, LF = 2, Control = 3, Extend = 4, ZWJ = 5,
    Regional_Indicator = 6, Prepend = 7, SpacingMark = 8,
    L = 9, V = 10, T = 11, LV = 12, LVT = 13,
  }
  local INCB_MAP = { None = 0, Consonant = 1, Linker = 2, Extend = 3 }

  local gb = {}
  local incb = {}
  local extpict = {}

  parse_ranges("auxiliary/GraphemeBreakProperty.txt", function(lo, hi, val)
    local id = assert(GB_MAP[val], "unknown GCB: " .. val)
    for c = lo, hi do gb[c] = id end
  end)

  for _, raw in ipairs(read_lines("DerivedCoreProperties.txt")) do
    local line = raw:gsub("#.*$", "")
    local range_s, prop_s, val_s = line:match("^%s*([0-9A-Fa-f%.]+)%s*;%s*InCB%s*;%s*([%w_]+)")
    if range_s and prop_s then
      local id = assert(INCB_MAP[prop_s], "unknown InCB: " .. prop_s)
      local lo_s, hi_s = range_s:match("^([0-9A-Fa-f]+)%.%.([0-9A-Fa-f]+)$")
      local lo = tonumber(lo_s or range_s, 16)
      local hi = tonumber(hi_s or range_s, 16)
      for c = lo, hi do incb[c] = id end
    end
  end

  parse_ranges("emoji/emoji-data.txt", function(lo, hi, val)
    if val == "Extended_Pictographic" then
      for c = lo, hi do extpict[c] = 1 end
    end
  end)

  for c = 0x40000, 0xDFFFF do
    assert((gb[c] or 0) == 0 and (incb[c] or 0) == 0 and (extpict[c] or 0) == 0, "unexpected gb in planes 4..13")
  end
  for c = 0xF0000, 0x10FFFF do
    assert((gb[c] or 0) == 0 and (incb[c] or 0) == 0 and (extpict[c] or 0) == 0, "unexpected gb in planes 15..16")
  end

  local palette = {}
  local pal_map = {}
  local function pal_id(cp)
    local g = gb[cp] or 0
    local ep = extpict[cp] or 0
    if g == 0 and ep == 1 then g = 14 end
    local ic = incb[cp] or 0
    local v = g | (ic << 4) | (ep << 6)
    local id = pal_map[v]
    if not id then
      id = #palette
      palette[#palette + 1] = v
      pal_map[v] = id
    end
    return id
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(pal_id, 1)
  assert(#palette <= 91, "grapheme palette exceeds 1-byte Base91: " .. tostring(#palette))

  local pal_parts = {}
  for idx = 1, #palette do pal_parts[idx] = enc2(palette[idx]) end
  local pal_s = table.concat(pal_parts)
  local total_bytes = #pal_s + #s1 + #s2 + #s3

  local out = {
    ("// Generated from Unicode %s UCD (palette=%d, sb=%d, blk=%d, bytes=%d)."):format(
      manifest.version, #palette, sb_count, blk_count, total_bytes
    ),
    "",
    emit_str_const("GRAPHEME_PALETTE", pal_s),
    emit_str_const("GRAPHEME_S1", s1),
    emit_str_const("GRAPHEME_S2", s2),
    emit_str_const("GRAPHEME_S3", s3),
    "",
    "fun[exp] grapheme_packed(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    var pid: int = trie3_get1(GRAPHEME_S1, GRAPHEME_S2, GRAPHEME_S3, cc);",
    "    return b91_2(GRAPHEME_PALETTE, pid * 2);",
    "};",
    "",
  }
  write_fol(out_dir .. "/grapheme_data.fol", table.concat(out, "\n"))
  print(("  grapheme_data.fol: palette=%d, sb=%d, blk=%d (%.1f KiB)"):format(
    #palette, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 3: UAX #11 EastAsianWidth + UTS #51 Emoji + ZeroWidth flags.
local function gen_width()
  local EAW_MAP = { N = 0, Na = 1, H = 2, A = 3, W = 4, F = 5 }
  local eaw = {}
  local fl = {}

  parse_ranges("EastAsianWidth.txt", function(lo, hi, val)
    local id = assert(EAW_MAP[val], "unknown EAW: " .. val)
    for c = lo, hi do eaw[c] = id end
  end)

  parse_ranges("emoji/emoji-data.txt", function(lo, hi, val)
    local bit = 0
    if val == "Emoji_Presentation" then bit = 8
    elseif val == "Extended_Pictographic" then bit = 16
    elseif val == "Emoji_Modifier" then bit = 32
    end
    if bit ~= 0 then
      for c = lo, hi do
        if not (bit == 8 and c >= 0x1F1E6 and c <= 0x1F1FF) then
          fl[c] = (fl[c] or 0) | bit
        end
      end
    end
  end)

  parse_ranges("extracted/DerivedGeneralCategory.txt", function(lo, hi, val)
    if val == "Mn" or val == "Me" or val == "Cf" then
      for c = lo, hi do fl[c] = (fl[c] or 0) | 64 end
    end
  end)

  parse_ranges("DerivedCoreProperties.txt", function(lo, hi, val)
    if val == "Default_Ignorable_Code_Point" then
      for c = lo, hi do fl[c] = (fl[c] or 0) | 64 | 128 end
    end
  end)

  -- Hangul Jamo medial vowels and trailing consonants have zero display width.
  for c = 0x1160, 0x11FF do fl[c] = (fl[c] or 0) | 64 end
  for c = 0xD7B0, 0xD7FF do fl[c] = (fl[c] or 0) | 64 end

  for c = 0x40000, 0xDFFFF do
    assert((eaw[c] or 0) == 0 and (fl[c] or 0) == 0, "unexpected width in planes 4..13")
  end
  for c = 0xF0000, 0x10FFFF do
    assert((fl[c] or 0) == 0, "unexpected width flag in planes 15..16")
  end

  local palette = {}
  local pal_map = {}
  local function pal_id(cp)
    local v = (eaw[cp] or 0) | (fl[cp] or 0)
    local id = pal_map[v]
    if not id then
      id = #palette
      palette[#palette + 1] = v
      pal_map[v] = id
    end
    return id
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(pal_id, 1)
  assert(#palette <= 91, "width palette exceeds 1-byte Base91: " .. tostring(#palette))

  local pal_parts = {}
  for idx = 1, #palette do pal_parts[idx] = enc2(palette[idx]) end
  local pal_s = table.concat(pal_parts)
  local total_bytes = #pal_s + #s1 + #s2 + #s3

  local out = {
    ("// Generated from Unicode %s UCD (palette=%d, sb=%d, blk=%d, bytes=%d)."):format(
      manifest.version, #palette, sb_count, blk_count, total_bytes
    ),
    "",
    emit_str_const("WIDTH_PALETTE", pal_s),
    emit_str_const("WIDTH_S1", s1),
    emit_str_const("WIDTH_S2", s2),
    emit_str_const("WIDTH_S3", s3),
    "",
    "fun[exp] width_packed(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) {",
    "        if (is_pua_plane(cp)) { return 3; };",
    "        return 0;",
    "    };",
    "    var pid: int = trie3_get1(WIDTH_S1, WIDTH_S2, WIDTH_S3, cc);",
    "    return b91_2(WIDTH_PALETTE, pid * 2);",
    "};",
    "",
  }
  write_fol(out_dir .. "/width_data.fol", table.concat(out, "\n"))
  print(("  width_data.fol: palette=%d, sb=%d, blk=%d (%.1f KiB)"):format(
    #palette, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 4: UAX #15 Normalization (QC 3-stage trie, NFD/NFKD pre-expanded pools, NFC composition pairs).
local function gen_norm()
  local udata = parse_unicode_data()
  local raw_decomp = {}
  local is_compat = {}

  for cp, fields in pairs(udata) do
    local d = fields[6]
    if d and d ~= "" then
      local compat = false
      local s = d
      if s:sub(1, 1) == "<" then
        compat = true
        s = s:gsub("^<[^>]+>%s*", "")
      end
      local seq = {}
      for tok in s:gmatch("[0-9A-Fa-f]+") do
        seq[#seq + 1] = tonumber(tok, 16)
      end
      if #seq > 0 then
        raw_decomp[cp] = seq
        is_compat[cp] = compat
      end
    end
  end

  local ccc = {}
  parse_ranges("extracted/DerivedCombiningClass.txt", function(lo, hi, val)
    local v = tonumber(val) or 0
    if v ~= 0 then
      for c = lo, hi do ccc[c] = v end
    end
  end)

  local function canon_order(seq)
    local n = #seq
    for j = 2, n do
      local c = seq[j]
      local cc = ccc[c] or 0
      if cc ~= 0 then
        local k = j - 1
        while k >= 1 and (ccc[seq[k]] or 0) > cc do
          seq[k + 1] = seq[k]
          k = k - 1
        end
        seq[k + 1] = c
      end
    end
  end

  local function expand_canon(cp, out)
    if cp >= 0xAC00 and cp <= 0xD7A3 then
      local s_idx = cp - 0xAC00
      out[#out + 1] = 0x1100 + (s_idx // 588)
      out[#out + 1] = 0x1161 + ((s_idx % 588) // 28)
      local t_idx = s_idx % 28
      if t_idx > 0 then out[#out + 1] = 0x11A7 + t_idx end
      return
    end
    local seq = raw_decomp[cp]
    if seq and not is_compat[cp] then
      for _, sub in ipairs(seq) do expand_canon(sub, out) end
    else
      out[#out + 1] = cp
    end
  end

  local function expand_compat(cp, out)
    if cp >= 0xAC00 and cp <= 0xD7A3 then
      expand_canon(cp, out)
      return
    end
    local seq = raw_decomp[cp]
    if seq then
      for _, sub in ipairs(seq) do expand_compat(sub, out) end
    else
      out[#out + 1] = cp
    end
  end

  local function seq_eq(a, b)
    if #a ~= #b then return false end
    for j = 1, #a do if a[j] ~= b[j] then return false end end
    return true
  end

  local nfd_map = {}
  local nfkd_map = {}
  for cp in pairs(raw_decomp) do
    local d_can = {}
    expand_canon(cp, d_can)
    canon_order(d_can)
    if not (#d_can == 1 and d_can[1] == cp) then
      nfd_map[cp] = d_can
    end
    local d_com = {}
    expand_compat(cp, d_com)
    canon_order(d_com)
    if not (#d_com == 1 and d_com[1] == cp) then
      if not nfd_map[cp] or not seq_eq(d_com, nfd_map[cp]) then
        nfkd_map[cp] = d_com
      end
    end
  end

  -- Build deduplicated 3-byte Base91 scalar pool.
  local pool = {}
  local pool_map = {}
  local function add_seq(seq)
    local parts = {}
    for j = 1, #seq do
      assert(seq[j] < 753571, "decomp target exceeds 3-byte Base91: " .. tostring(seq[j]))
      parts[j] = enc3(seq[j])
    end
    local key = table.concat(parts)
    local off = pool_map[key]
    if not off then
      off = #pool
      pool_map[key] = off
      for j = 1, #seq do pool[#pool + 1] = seq[j] end
    end
    assert(#seq < 32 and (off * 32 + #seq) < 753571, "decomp desc overflow")
    return off * 32 + #seq
  end

  local function encode_decomp_table(map)
    local keys = {}
    for cp in pairs(map) do
      assert(cp < 753571, "decomp key exceeds 3-byte Base91: " .. tostring(cp))
      keys[#keys + 1] = cp
    end
    table.sort(keys)
    local k_parts, d_parts = {}, {}
    for idx, cp in ipairs(keys) do
      k_parts[idx] = enc3(cp)
      d_parts[idx] = enc3(add_seq(map[cp]))
    end
    return table.concat(k_parts), table.concat(d_parts), #keys
  end

  local nfd_k, nfd_d, nfd_n = encode_decomp_table(nfd_map)
  local nfkd_k, nfkd_d, nfkd_n = encode_decomp_table(nfkd_map)
  local pool_parts = {}
  for idx = 1, #pool do pool_parts[idx] = enc3(pool[idx]) end
  local pool_s = table.concat(pool_parts)

  -- Canonical composition pairs (excluding Full_Composition_Exclusion and Hangul).
  local excl = {}
  for _, raw in ipairs(read_lines("DerivedNormalizationProps.txt")) do
    local line = raw:gsub("#.*$", "")
    local range_s, prop_s = line:match("^%s*([0-9A-Fa-f%.]+)%s*;%s*Full_Composition_Exclusion")
    if range_s then
      local lo_s, hi_s = range_s:match("^([0-9A-Fa-f]+)%.%.([0-9A-Fa-f]+)$")
      local lo = tonumber(lo_s or range_s, 16)
      local hi = tonumber(hi_s or range_s, 16)
      for c = lo, hi do excl[c] = true end
    end
  end

  local comp_pairs = {}
  for cp, seq in pairs(raw_decomp) do
    if not is_compat[cp] and #seq == 2 and not excl[cp] and not (cp >= 0xAC00 and cp <= 0xD7A3) then
      assert(seq[1] < 753571 and seq[2] < 753571 and cp < 753571, "comp pair exceeds 3-byte Base91")
      comp_pairs[#comp_pairs + 1] = { a = seq[1], b = seq[2], c = cp }
    end
  end
  table.sort(comp_pairs, function(x, y)
    if x.a ~= y.a then return x.a < y.a end
    return x.b < y.b
  end)
  local comp_parts = {}
  for idx, p in ipairs(comp_pairs) do
    comp_parts[idx] = enc3(p.a) .. enc3(p.b) .. enc3(p.c)
  end
  local comp_s = table.concat(comp_parts)

  -- Quick-check flags 3-stage trie (NFD:1b | NFKD:1b | NFC:2b | NFKC:2b -> 0..63 in 1 Base91 byte).
  local qc_nfd, qc_nfkd, qc_nfc, qc_nfkc = {}, {}, {}, {}
  for _, raw in ipairs(read_lines("DerivedNormalizationProps.txt")) do
    local line = raw:gsub("#.*$", "")
    local range_s, prop_s, val_s = line:match("^%s*([0-9A-Fa-f%.]+)%s*;%s*([%w_]+)%s*;%s*([YNM])")
    if range_s and prop_s and val_s then
      local lo_s, hi_s = range_s:match("^([0-9A-Fa-f]+)%.%.([0-9A-Fa-f]+)$")
      local lo = tonumber(lo_s or range_s, 16)
      local hi = tonumber(hi_s or range_s, 16)
      local code = (val_s == "N") and 1 or ((val_s == "M") and 2 or 0)
      if prop_s == "NFD_QC" then for c = lo, hi do qc_nfd[c] = code end
      elseif prop_s == "NFKD_QC" then for c = lo, hi do qc_nfkd[c] = code end
      elseif prop_s == "NFC_QC" then for c = lo, hi do qc_nfc[c] = code end
      elseif prop_s == "NFKC_QC" then for c = lo, hi do qc_nfkc[c] = code end
      end
    end
  end

  for c = 0x40000, 0xDFFFF do
    assert((qc_nfd[c] or 0) == 0 and (qc_nfkd[c] or 0) == 0 and (qc_nfc[c] or 0) == 0 and (qc_nfkc[c] or 0) == 0, "unexpected QC in planes 4..13")
  end
  for c = 0xF0000, 0x10FFFF do
    assert((qc_nfd[c] or 0) == 0 and (qc_nfkd[c] or 0) == 0 and (qc_nfc[c] or 0) == 0 and (qc_nfkc[c] or 0) == 0, "unexpected QC in planes 15..16")
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(function(cp)
    return (qc_nfd[cp] or 0)
      | ((qc_nfkd[cp] or 0) << 1)
      | ((qc_nfc[cp] or 0) << 2)
      | ((qc_nfkc[cp] or 0) << 4)
  end, 1)

  local total_bytes = #s1 + #s2 + #s3 + #nfd_k + #nfd_d + #nfkd_k + #nfkd_d + #pool_s + #comp_s
  local out = {
    ("// Generated from Unicode %s UCD (nfd=%d, nfkd=%d, pool=%d, comp=%d, bytes=%d)."):format(
      manifest.version, nfd_n, nfkd_n, #pool, #comp_pairs, total_bytes
    ),
    "",
    emit_str_const("NORM_QC_S1", s1),
    emit_str_const("NORM_QC_S2", s2),
    emit_str_const("NORM_QC_S3", s3),
    ("con[exp] NORM_NFD_COUNT: int = %d;"):format(nfd_n),
    emit_str_const("NORM_NFD_KEYS", nfd_k),
    emit_str_const("NORM_NFD_DESCS", nfd_d),
    ("con[exp] NORM_NFKD_COUNT: int = %d;"):format(nfkd_n),
    emit_str_const("NORM_NFKD_KEYS", nfkd_k),
    emit_str_const("NORM_NFKD_DESCS", nfkd_d),
    emit_str_const("NORM_POOL", pool_s),
    ("con[exp] NORM_COMP_COUNT: int = %d;"):format(#comp_pairs),
    emit_str_const("NORM_COMP_DATA", comp_s),
    "",
    "fun[exp] norm_qc_packed(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    return trie3_get1(NORM_QC_S1, NORM_QC_S2, NORM_QC_S3, cc);",
    "};",
    "",
    "fun key3_find(table: str, count: int, cp: u32): int = {",
    "    var c: int = scalar::from_u32(cp);",
    "    if (c >= 753571) { return -1; };",
    "    var[mut] lo: int = 0;",
    "    var[mut] hi: int = count - 1;",
    "    while (lo <= hi) {",
    "        var mid: int = lo + ((hi - lo) / 2);",
    "        var k: int = b91_3(table, mid * 3);",
    "        if (c < k) { hi = mid - 1; }",
    "        else if (c > k) { lo = mid + 1; }",
    "        else { return mid; };",
    "    };",
    "    return -1;",
    "};",
    "",
    "fun[exp] norm_nfd_desc(cp: u32): int = {",
    "    var idx: int = key3_find(NORM_NFD_KEYS, NORM_NFD_COUNT, cp);",
    "    if (idx < 0) { return -1; };",
    "    return b91_3(NORM_NFD_DESCS, idx * 3);",
    "};",
    "",
    "fun[exp] norm_nfkd_desc(cp: u32): int = {",
    "    var idx: int = key3_find(NORM_NFKD_KEYS, NORM_NFKD_COUNT, cp);",
    "    if (idx < 0) { return norm_nfd_desc(cp); };",
    "    return b91_3(NORM_NFKD_DESCS, idx * 3);",
    "};",
    "",
    "fun[exp] norm_pool_at(idx: int): u32 = {",
    "    return scalar::to_u32(b91_3(NORM_POOL, idx * 3));",
    "};",
    "",
    "fun[exp] norm_comp_find(starter: u32, combiner: u32): int = {",
    "    var a: int = scalar::from_u32(starter);",
    "    var b: int = scalar::from_u32(combiner);",
    "    if (a >= 753571 or b >= 753571) { return -1; };",
    "    var[mut] lo: int = 0;",
    "    var[mut] hi: int = NORM_COMP_COUNT - 1;",
    "    while (lo <= hi) {",
    "        var mid: int = lo + ((hi - lo) / 2);",
    "        var base: int = mid * 9;",
    "        var ka: int = b91_3(NORM_COMP_DATA, base);",
    "        if (a < ka) { hi = mid - 1; }",
    "        else if (a > ka) { lo = mid + 1; }",
    "        else {",
    "            var kb: int = b91_3(NORM_COMP_DATA, base + 3);",
    "            if (b < kb) { hi = mid - 1; }",
    "            else if (b > kb) { lo = mid + 1; }",
    "            else { return b91_3(NORM_COMP_DATA, base + 6); };",
    "        };",
    "    };",
    "    return -1;",
    "};",
    "",
  }
  write_fol(out_dir .. "/norm_data.fol", table.concat(out, "\n"))
  print(("  norm_data.fol: nfd=%d, nfkd=%d, pool=%d, comp=%d, qc_sb=%d, qc_blk=%d (%.1f KiB)"):format(
    nfd_n, nfkd_n, #pool, #comp_pairs, sb_count, blk_count, total_bytes / 1024
  ))
end

-- Phase 5: UAX #9 Bidi_Class 3-stage trie + BidiBrackets + BidiMirroring.
local function gen_bidi()
  local BC_MAP = {
    L = 0, R = 1, AL = 2, EN = 3, ES = 4, ET = 5, AN = 6, CS = 7, NSM = 8, BN = 9,
    B = 10, S = 11, WS = 12, ON = 13,
    LRE = 14, LRO = 15, RLE = 16, RLO = 17, PDF = 18,
    LRI = 19, RLI = 20, FSI = 21, PDI = 22,
  }
  local LONG_BC_MAP = {
    Left_To_Right = 0, Right_To_Left = 1, Arabic_Letter = 2,
    European_Number = 3, European_Separator = 4, European_Terminator = 5,
    Arabic_Number = 6, Common_Separator = 7, Nonspacing_Mark = 8,
    Boundary_Neutral = 9, Paragraph_Separator = 10, Segment_Separator = 11,
    White_Space = 12, Other_Neutral = 13,
  }

  local bc = {}
  -- Apply @missing default ranges first (in order), then explicit ranges.
  for _, raw in ipairs(read_lines("extracted/DerivedBidiClass.txt")) do
    local range_s, val_s = raw:match("^#%s*@missing:%s*([0-9A-Fa-f%.]+)%s*;%s*([%w_]+)")
    if range_s and val_s then
      local id = assert(LONG_BC_MAP[val_s] or BC_MAP[val_s], "unknown @missing BidiClass: " .. val_s)
      if id ~= 0 then
        local lo_s, hi_s = range_s:match("^([0-9A-Fa-f]+)%.%.([0-9A-Fa-f]+)$")
        local lo = tonumber(lo_s or range_s, 16)
        local hi = tonumber(hi_s or range_s, 16)
        for c = lo, hi do bc[c] = id end
      end
    end
  end
  parse_ranges("extracted/DerivedBidiClass.txt", function(lo, hi, val)
    local id = assert(BC_MAP[val], "unknown BidiClass: " .. val)
    for c = lo, hi do bc[c] = id end
  end)

  local udata = parse_unicode_data()
  local mirrored_flag = {}
  for cp, fields in pairs(udata) do
    if fields[10] == "Y" then
      mirrored_flag[cp] = 32
    end
  end

  local function is_nonchar(c)
    local lo = c & 0xFFFF
    return lo == 0xFFFE or lo == 0xFFFF
  end
  for c = 0x40000, 0xDFFFF do
    local want = is_nonchar(c) and 9 or 0
    assert((bc[c] or 0) == want and (mirrored_flag[c] or 0) == 0, "unexpected BidiClass/Mirrored in planes 4..13 at " .. tostring(c))
  end
  for c = 0xF0000, 0x10FFFF do
    local want = is_nonchar(c) and 9 or 0
    assert((bc[c] or 0) == want and (mirrored_flag[c] or 0) == 0, "unexpected BidiClass/Mirrored in planes 15..16 at " .. tostring(c))
  end

  local s1, s2, s3, sb_count, blk_count = build_trie3(function(cp)
    return (bc[cp] or 0) | (mirrored_flag[cp] or 0)
  end, 1)

  -- BidiBrackets.txt (sorted 7-byte records: cp:3, pair:3, kind:1 where 1=open, 2=close).
  local brackets = {}
  for _, raw in ipairs(read_lines("BidiBrackets.txt")) do
    local line = raw:gsub("#.*$", "")
    local cp_s, pair_s, kind_s = line:match("^%s*([0-9A-Fa-f]+)%s*;%s*([0-9A-Fa-f]+)%s*;%s*([oc])")
    if cp_s and pair_s and kind_s then
      local cp = tonumber(cp_s, 16)
      local pr = tonumber(pair_s, 16)
      assert(cp < 753571 and pr < 753571)
      brackets[#brackets + 1] = { cp = cp, pr = pr, k = (kind_s == "o") and 1 or 2 }
    end
  end
  table.sort(brackets, function(a, b) return a.cp < b.cp end)
  local brk_parts = {}
  for idx, b in ipairs(brackets) do
    brk_parts[idx] = enc3(b.cp) .. enc3(b.pr) .. enc1(b.k)
  end
  local brk_s = table.concat(brk_parts)

  -- BidiMirroring.txt (sorted 6-byte records: cp:3, mirror:3).
  local mirrors = {}
  for _, raw in ipairs(read_lines("BidiMirroring.txt")) do
    local line = raw:gsub("#.*$", "")
    local cp_s, mir_s = line:match("^%s*([0-9A-Fa-f]+)%s*;%s*([0-9A-Fa-f]+)")
    if cp_s and mir_s then
      local cp = tonumber(cp_s, 16)
      local mr = tonumber(mir_s, 16)
      assert(cp < 753571 and mr < 753571)
      mirrors[#mirrors + 1] = { cp = cp, mr = mr }
    end
  end
  table.sort(mirrors, function(a, b) return a.cp < b.cp end)
  local mir_parts = {}
  for idx, m in ipairs(mirrors) do
    mir_parts[idx] = enc3(m.cp) .. enc3(m.mr)
  end
  local mir_s = table.concat(mir_parts)

  local total_bytes = #s1 + #s2 + #s3 + #brk_s + #mir_s
  local out = {
    ("// Generated from Unicode %s UCD (sb=%d, blk=%d, brackets=%d, mirrors=%d, bytes=%d)."):format(
      manifest.version, sb_count, blk_count, #brackets, #mirrors, total_bytes
    ),
    "",
    emit_str_const("BIDI_S1", s1),
    emit_str_const("BIDI_S2", s2),
    emit_str_const("BIDI_S3", s3),
    ("con[exp] BIDI_BRACKET_COUNT: int = %d;"):format(#brackets),
    emit_str_const("BIDI_BRACKETS", brk_s),
    ("con[exp] BIDI_MIRROR_COUNT: int = %d;"):format(#mirrors),
    emit_str_const("BIDI_MIRRORS", mir_s),
    "",
    "fun[exp] bidi_class_id(cp: u32): int = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) {",
    "        if (is_noncharacter(cp)) { return 9; };",
    "        return 0;",
    "    };",
    "    return .bit_and(trie3_get1(BIDI_S1, BIDI_S2, BIDI_S3, cc), 31);",
    "};",
    "",
    "fun[exp] bidi_is_mirrored_flag(cp: u32): bol = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return false; };",
    "    return .bit_and(trie3_get1(BIDI_S1, BIDI_S2, BIDI_S3, cc), 32) != 0;",
    "};",
    "",
    "// Return packed (pair_cp << 2) | kind (1=open, 2=close), or 0 if not a Bidi bracket.",
    "fun[exp] bidi_bracket_lookup(cp: u32): int = {",
    "    var c: int = scalar::from_u32(cp);",
    "    if (c >= 753571) { return 0; };",
    "    var[mut] lo: int = 0;",
    "    var[mut] hi: int = BIDI_BRACKET_COUNT - 1;",
    "    while (lo <= hi) {",
    "        var mid: int = lo + ((hi - lo) / 2);",
    "        var base: int = mid * 7;",
    "        var k: int = b91_3(BIDI_BRACKETS, base);",
    "        if (c < k) { hi = mid - 1; }",
    "        else if (c > k) { lo = mid + 1; }",
    "        else { return .bit_or(.shl(b91_3(BIDI_BRACKETS, base + 3), 2), b91_1(BIDI_BRACKETS, base + 6)); };",
    "    };",
    "    return 0;",
    "};",
    "",
    "fun[exp] bidi_mirror_lookup(cp: u32): int = {",
    "    var c: int = scalar::from_u32(cp);",
    "    if (c >= 753571) { return -1; };",
    "    var[mut] lo: int = 0;",
    "    var[mut] hi: int = BIDI_MIRROR_COUNT - 1;",
    "    while (lo <= hi) {",
    "        var mid: int = lo + ((hi - lo) / 2);",
    "        var base: int = mid * 6;",
    "        var k: int = b91_3(BIDI_MIRRORS, base);",
    "        if (c < k) { hi = mid - 1; }",
    "        else if (c > k) { lo = mid + 1; }",
    "        else { return b91_3(BIDI_MIRRORS, base + 3); };",
    "    };",
    "    return -1;",
    "};",
    "",
  }
  write_fol(out_dir .. "/bidi_data.fol", table.concat(out, "\n"))
  print(("  bidi_data.fol: sb=%d, blk=%d, brackets=%d, mirrors=%d (%.1f KiB)"):format(
    sb_count, blk_count, #brackets, #mirrors, total_bytes / 1024
  ))
end

-- Phase 5: UAX #14 LineBreak (48 classes) + UAX #29 WordBreak (19) + SentenceBreak (15).
local function gen_break()
  local LB_NAMES = {
    "XX", "AI", "AK", "AL", "AP", "AS", "B2", "BA", "BB", "BK", "CB", "CJ",
    "CL", "CM", "CP", "CR", "EB", "EM", "EX", "GL", "H2", "H3", "HL", "HY",
    "ID", "IN", "IS", "JL", "JT", "JV", "LF", "NL", "NS", "NU", "OP", "PO",
    "PR", "QU", "RI", "SA", "SG", "SP", "SY", "VF", "VI", "WJ", "ZW", "ZWJ",
  }
  local LB_MAP = {}
  for idx, nm in ipairs(LB_NAMES) do LB_MAP[nm] = idx - 1 end

  local lb = {}
  -- Unassigned default ranges per LineBreak-16.0.0.txt header.
  local id_defaults = {
    { 0x3400, 0x4DBF }, { 0x4E00, 0x9FFF }, { 0xF900, 0xFAFF },
    { 0x20000, 0x2FFFD }, { 0x30000, 0x3FFFD },
    { 0x1F000, 0x1FAFF }, { 0x1FC00, 0x1FFFD },
  }
  for _, r in ipairs(id_defaults) do
    for c = r[1], r[2] do lb[c] = LB_MAP["ID"] end
  end
  for c = 0x20A0, 0x20CF do lb[c] = LB_MAP["PR"] end
  parse_ranges("LineBreak.txt", function(lo, hi, val)
    local id = assert(LB_MAP[val], "unknown LB class: " .. val)
    for c = lo, hi do lb[c] = id end
  end)

  for c = 0x40000, 0xDFFFF do assert((lb[c] or 0) == 0, "unexpected LB in planes 4..13") end
  for c = 0xF0000, 0x10FFFF do assert((lb[c] or 0) == 0, "unexpected LB in planes 15..16") end

  local lb_s1, lb_s2, lb_s3, lb_sb, lb_blk = build_trie3(function(cp) return lb[cp] or 0 end, 1)

  local WB_MAP = {
    Other = 0, ALetter = 1, CR = 2, Double_Quote = 3, Extend = 4, ExtendNumLet = 5,
    Format = 6, Hebrew_Letter = 7, Katakana = 8, LF = 9, MidLetter = 10, MidNum = 11,
    MidNumLet = 12, Newline = 13, Numeric = 14, Regional_Indicator = 15,
    Single_Quote = 16, WSegSpace = 17, ZWJ = 18,
  }
  local wb = {}
  parse_ranges("auxiliary/WordBreakProperty.txt", function(lo, hi, val)
    local id = assert(WB_MAP[val], "unknown WB class: " .. val)
    for c = lo, hi do wb[c] = id end
  end)
  for c = 0x40000, 0xDFFFF do assert((wb[c] or 0) == 0, "unexpected WB in planes 4..13") end
  for c = 0xF0000, 0x10FFFF do assert((wb[c] or 0) == 0, "unexpected WB in planes 15..16") end
  local wb_s1, wb_s2, wb_s3, wb_sb, wb_blk = build_trie3(function(cp) return wb[cp] or 0 end, 1)

  local SB_MAP = {
    Other = 0, ATerm = 1, Close = 2, CR = 3, Extend = 4, Format = 5, LF = 6,
    Lower = 7, Numeric = 8, OLetter = 9, SContinue = 10, Sep = 11, Sp = 12,
    STerm = 13, Upper = 14,
  }
  local sb = {}
  parse_ranges("auxiliary/SentenceBreakProperty.txt", function(lo, hi, val)
    local id = assert(SB_MAP[val], "unknown SB class: " .. val)
    for c = lo, hi do sb[c] = id end
  end)
  for c = 0x40000, 0xDFFFF do assert((sb[c] or 0) == 0, "unexpected SB in planes 4..13") end
  for c = 0xF0000, 0x10FFFF do assert((sb[c] or 0) == 0, "unexpected SB in planes 15..16") end
  local sb_s1, sb_s2, sb_s3, sb_sb, sb_blk = build_trie3(function(cp) return sb[cp] or 0 end, 1)

  local total_bytes = #lb_s1 + #lb_s2 + #lb_s3 + #wb_s1 + #wb_s2 + #wb_s3 + #sb_s1 + #sb_s2 + #sb_s3
  local out = {
    ("// Generated from Unicode %s UCD (lb_blk=%d, wb_blk=%d, sb_blk=%d, bytes=%d)."):format(
      manifest.version, lb_blk, wb_blk, sb_blk, total_bytes
    ),
    "",
    emit_str_const("LB_S1", lb_s1),
    emit_str_const("LB_S2", lb_s2),
    emit_str_const("LB_S3", lb_s3),
    emit_str_const("WB_S1", wb_s1),
    emit_str_const("WB_S2", wb_s2),
    emit_str_const("WB_S3", wb_s3),
    emit_str_const("SB_S1", sb_s1),
    emit_str_const("SB_S2", sb_s2),
    emit_str_const("SB_S3", sb_s3),
    "",
    "fun[exp] lb_class_id(cp: u32): u8 = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    return scalar::to_u8(trie3_get1(LB_S1, LB_S2, LB_S3, cc));",
    "};",
    "",
    "fun[exp] wb_class_id(cp: u32): u8 = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    return scalar::to_u8(trie3_get1(WB_S1, WB_S2, WB_S3, cc));",
    "};",
    "",
    "fun[exp] sb_class_id(cp: u32): u8 = {",
    "    var cc: int = compact_cp(cp);",
    "    if (cc < 0) { return 0; };",
    "    return scalar::to_u8(trie3_get1(SB_S1, SB_S2, SB_S3, cc));",
    "};",
    "",
  }
  write_fol(out_dir .. "/break_data.fol", table.concat(out, "\n"))
  print(("  break_data.fol: lb_blk=%d, wb_blk=%d, sb_blk=%d (%.1f KiB)"):format(
    lb_blk, wb_blk, sb_blk, total_bytes / 1024
  ))
end

ensure_ucd_files()
print(("Verified %d Unicode %s UCD files in %s"):format(#manifest.files, manifest.version, ucd_dir))

if verify_only then
  return
end

local generators = {
  { name = "props", fn = gen_props },
  { name = "script", fn = gen_script },
  { name = "case", fn = gen_case },
  { name = "grapheme", fn = gen_grapheme },
  { name = "width", fn = gen_width },
  { name = "norm", fn = gen_norm },
  { name = "bidi", fn = gen_bidi },
  { name = "break", fn = gen_break },
}

local ran = 0
for _, entry in ipairs(generators) do
  if not only_target or only_target == entry.name then
    entry.fn()
    ran = ran + 1
  end
end
print(("Generated %d table module(s)"):format(ran))
