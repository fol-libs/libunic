-- Generate compact Base91 official Unicode 16.0.0 conformance test fixtures for FOL tests.

local ucd_dir = "/tmp/ucd-16.0.0"
local only = nil
local i = 1
while i <= #arg do
  if arg[i] == "--ucd-dir" and arg[i + 1] then ucd_dir = arg[i + 1]; i = i + 2
  elseif arg[i] == "--only" and arg[i + 1] then only = arg[i + 1]; i = i + 2
  else i = i + 1 end
end

local function b91_char(d)
  assert(d >= 0 and d < 91, "b91 digit out of range: " .. tostring(d))
  local code = 35 + d
  if code >= 92 then code = code + 1 end
  return string.char(code)
end

local function enc1(v) return b91_char(v) end
local function enc4(v)
  local d3 = v % 91; local q = v // 91
  local d2 = q % 91; q = q // 91
  local d1 = q % 91; local d0 = q // 91
  return b91_char(d0) .. b91_char(d1) .. b91_char(d2) .. b91_char(d3)
end

local function gen_grapheme_vectors()
  local path = ucd_dir .. "/tests/GraphemeBreakTest.txt"
  local f = assert(io.open(path, "r"))
  local parts = {}
  local count = 0
  for raw in f:lines() do
    local line = raw:gsub("#.*$", "")
    if line:match("÷") then
      local cps = {}
      local breaks = {}
      local idx = 0
      for tok in line:gmatch("%S+") do
        if tok == "÷" then
          breaks[#breaks + 1] = idx
        elseif tok ~= "×" then
          cps[#cps + 1] = tonumber(tok, 16)
          idx = idx + 1
        end
      end
      assert(#cps < 91 and #breaks < 91)
      local row = { enc1(#cps), enc1(#breaks) }
      for _, c in ipairs(cps) do row[#row + 1] = enc4(c) end
      for _, b in ipairs(breaks) do row[#row + 1] = enc1(b) end
      parts[#parts + 1] = table.concat(row)
      count = count + 1
    end
  end
  f:close()
  local data = table.concat(parts)
  local out = assert(io.open("test/t_grapheme_vectors.fol", "w"))
  out:write(("// Official Unicode 16.0.0 GraphemeBreakTest.txt vectors (%d cases).\n\n"):format(count))
  out:write(("con GRAPHEME_TEST_COUNT: int = %d;\n"):format(count))
  out:write(('con GRAPHEME_TEST_DATA: str = "%s";\n'):format(data))
  out:close()
  print(("  t_grapheme_vectors.fol: %d cases (%d bytes)"):format(count, #data))
end

local function gen_norm_vectors()
  local path = ucd_dir .. "/tests/NormalizationTest.txt"
  local f = assert(io.open(path, "r"))
  local parts = {}
  local count = 0
  local part_id = -1
  local part_seen = {}

  local function parse_cps(s)
    local seq = {}
    for tok in s:gmatch("[0-9A-Fa-f]+") do seq[#seq + 1] = tonumber(tok, 16) end
    return seq
  end

  for raw in f:lines() do
    local pnum = raw:match("^@Part(%d+)")
    if pnum then
      part_id = tonumber(pnum)
      part_seen[part_id] = 0
    elseif not raw:match("^#") and raw:match(";") then
      part_seen[part_id] = (part_seen[part_id] or 0) + 1
      local idx = part_seen[part_id]
      local take = false
      if part_id == 0 or part_id == 3 or part_id == 4 or part_id == 5 then
        take = true
      elseif part_id == 2 then
        take = (idx % 9 == 1)
      elseif part_id == 1 then
        take = (idx <= 50) or (idx % 70 == 1)
      end
      if take then
        local cols = {}
        for seg in raw:gmatch("([^;]*);") do
          cols[#cols + 1] = parse_cps(seg)
          if #cols == 5 then break end
        end
        if #cols == 5 then
          local row = {}
          for c = 1, 5 do
            local seq = cols[c]
            assert(#seq < 91)
            row[#row + 1] = enc1(#seq)
            for j = 1, #seq do row[#row + 1] = enc4(seq[j]) end
          end
          parts[#parts + 1] = table.concat(row)
          count = count + 1
        end
      end
    end
  end
  f:close()
  local data = table.concat(parts)
  local out = assert(io.open("test/t_norm_vectors.fol", "w"))
  out:write(("// Official Unicode 16.0.0 NormalizationTest.txt vectors (%d rows: 100%% Part0/3/4/5 + stratified Part1/2).\n\n"):format(count))
  out:write(("con NORM_TEST_COUNT: int = %d;\n"):format(count))
  out:write(('con NORM_TEST_DATA: str = "%s";\n'):format(data))
  out:close()
  print(("  t_norm_vectors.fol: %d rows (%d bytes)"):format(count, #data))
end

if not only or only == "grapheme" then
  gen_grapheme_vectors()
end
if not only or only == "norm" then
  gen_norm_vectors()
end
