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

-- Build a 2-stage 256-entry deduplicated trie over Planes 0..3 + Plane 14 (1280 stage-1 pages).
local function build_trie(get_val)
  local stage1 = {}
  local stage2 = {}
  local seen = {}
  local page_count = 0

  local function add_page(base_cp)
    local vals = {}
    local parts = {}
    for off = 0, 255 do
      local v = get_val(base_cp + off)
      vals[off + 1] = v
      parts[off + 1] = tostring(v)
    end
    local key = table.concat(parts, ",")
    local pid = seen[key]
    if not pid then
      pid = page_count
      seen[key] = pid
      page_count = page_count + 1
      for off = 1, 256 do
        stage2[#stage2 + 1] = vals[off]
      end
    end
    stage1[#stage1 + 1] = pid
  end

  for p = 0, 1023 do
    add_page(p * 256)
  end
  for p = 0, 255 do
    add_page(0xE0000 + p * 256)
  end

  return stage1, stage2, page_count
end

local function format_array(name, elem_type, arr, cols)
  local out = {}
  out[#out + 1] = ("con[exp] %s: arr[%s, %d] = {"):format(name, elem_type, #arr)
  local row = {}
  for idx = 1, #arr do
    row[#row + 1] = tostring(arr[idx])
    if #row == cols or idx == #arr then
      out[#out + 1] = "    " .. table.concat(row, ", ") .. ","
      row = {}
    end
  end
  out[#out + 1] = "};"
  return table.concat(out, "\n")
end

ensure_ucd_files()
print(("Verified %d Unicode %s UCD files in %s"):format(#manifest.files, manifest.version, ucd_dir))

if verify_only then
  return
end

-- Table emitters are registered per phase as modules are introduced.
local generators = {}

local function run_generators()
  local ran = 0
  for name, fn in pairs(generators) do
    if not only_target or only_target == name then
      fn({
        read_lines = read_lines,
        parse_ranges = parse_ranges,
        build_trie = build_trie,
        format_array = format_array,
        out_dir = out_dir,
        ucd_dir = ucd_dir,
        version = manifest.version,
      })
      ran = ran + 1
    end
  end
  print(("Generated %d table module(s)"):format(ran))
end

run_generators()
