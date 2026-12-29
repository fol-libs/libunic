-- libunic build recipes for oslo make.

local make = oslo.make

local NAME = "libunic"
local VERSION = (function()
  local tag = oslo.run{ "git", "describe", "--tags", "--abbrev=0", capture = true }
  if tag.ok then
    local v = (tag.out or ""):match("^%s*v?([^%s]+)")
    if v then return v end
  end
  local f = io.open("build.fol", "r")
  if f then
    local text = f:read("*a")
    f:close()
    local v = text:match('version%s*=%s*"([^"]+)"')
    if v then return v end
  end
  return "0.1.0"
end)()
local PREFIX = os.getenv("PREFIX") or (os.getenv("HOME") .. "/.local")
local PROFILE = os.getenv("PROFILE") or "release"

------------------------------------------------------------------ reporting

local function dim(text)
  return oslo.ui.style(text, { dim = true })
end

local function line(label, value)
  print(dim(oslo.ui.pad(label, 8)) .. value)
end

local function grouped(n)
  local text = tostring(math.floor(n))
  local out = text:sub(-3)
  local at = #text - 3
  while at > 0 do
    out = text:sub(math.max(1, at - 2), at) .. "," .. out
    at = at - 3
  end
  return out
end

local LIB_FILE = "lib" .. NAME .. ".a"

local function report(path)
  local stat = oslo.fs.stat(path)
  if not stat then return end
  local megabytes = ("%.2f MB"):format(stat.size / 1048576)

  print("")
  print(oslo.ui.title(("%s %s   %s"):format(NAME, VERSION, megabytes)))
  line("archive", path)
  line("size", megabytes .. dim("   " .. grouped(stat.size) .. " bytes"))
  line("kind", oslo.ui.style("✓ static library", { fg = "green" }) ..
               dim("   pure FOL, zero external dependencies"))
  print("")
end

local function need(tool, why)
  assert(oslo.run{ "sh", "-c", "command -v " .. tool, capture = true }.ok, why)
end

local function fol_sources()
  local cmd = { "find", "build.fol" }
  for _, dir in ipairs({ "src", "cmd", "examples", "test" }) do
    if oslo.fs.stat(dir .. "/") then
      cmd[#cmd + 1] = dir
    end
  end
  cmd[#cmd + 1] = "-type"
  cmd[#cmd + 1] = "f"
  cmd[#cmd + 1] = "-name"
  cmd[#cmd + 1] = "*.fol"
  cmd.capture = true
  local found = oslo.run(cmd)
  local files = {}
  for path in (found.out or ""):gmatch("[^\n]+") do
    files[#files + 1] = path
  end
  table.sort(files)
  return files
end

------------------------------------------------------------------ metadata

make.recipe{
  name = "version",
  desc = "what this checkout calls itself",
  run = function() print(("%s v%s"):format(NAME, VERSION)) end,
}

make.recipe{
  name = "release",
  desc = "cut a version: --type patch | minor | major | M.m.p",
  params = { { "--type", desc = "patch | minor | major | M.m.p" } },
  run = function(a)
    need("git-rel", "git-rel is not installed; install it first")
    assert(type(a.type) == "string",
           "which release? make release --type patch|minor|major|M.m.p")
    sh.git("rel", a.type)
  end,
}

make.recipe{
  name = "changelog",
  desc = "regenerate CHANGELOG.md",
  run = function()
    need("git-cliff", "git-cliff is not installed; install it first")
    sh.git("cliff", "-o", "CHANGELOG.md")
  end,
}

------------------------------------------------------------------ configuration

local function project_root()
  local top = oslo.run{ "git", "rev-parse", "--show-toplevel", capture = true }
  local path = top.ok and (top.out or ""):match("^%s*(.-)%s*$") or ""
  if path ~= "" then return path end
  return oslo.sys.pwd()
end

make.recipe{
  name = "configs",
  desc = "install config/ into $XDG_CONFIG_HOME/libunic",
  params = { { "--dest", desc = "somewhere other than the config directory" } },
  run = function(a)
    local top = project_root()
    local source = top .. "/config"
    if not oslo.fs.stat(source .. "/") then
      print("no config/ in " .. top .. "; nothing to install")
      return
    end
    need("rsync", "rsync is not installed; install it first")

    local dest = a.dest
    if not dest then
      local config = os.getenv("XDG_CONFIG_HOME")
      if not config or config == "" then config = os.getenv("HOME") .. "/.config" end
      dest = config .. "/" .. NAME
    end
    sh.mkdir("-p", dest)

    local synced = 0
    for _, path in ipairs(oslo.fs.glob(source .. "/*")) do
      local name = oslo.path.name(path)
      if oslo.fs.stat(path .. "/") then
        sh.mkdir("-p", dest .. "/" .. name)
        sh.rsync("-a", "--delete", path .. "/", dest .. "/" .. name .. "/")
      else
        sh.rsync("-a", path, dest .. "/" .. name)
      end
      synced = synced + 1
    end
    print(("%d entr%s -> %s"):format(synced, synced == 1 and "y" or "ies", dest))
  end,
}

---------------------------------------------------------------------------- fol

make.recipe{
  name = "build",
  desc = "the static library",
  run = function()
    sh.fol("code", "--profile", PROFILE, "build")
    report(".fol/install/lib/" .. LIB_FILE)
  end,
}
make.alias("b", "build")

make.recipe{
  name = "gen-ucd",
  desc = "regenerate Unicode 16.0.0 tables from UCD",
  params = {
    { "--ucd-dir", desc = "path to UCD 16.0.0 directory (default: /tmp/ucd-16.0.0)" },
    { "--only", desc = "regenerate a single table group (props|script|case|grapheme|width|norm|bidi|break)" },
    { "--verify-only", type = "bool", desc = "only verify UCD SHA-256 digests without regenerating" },
  },
  run = function(a)
    local dir = a.ucd_dir or a["ucd-dir"]
    local argv = { "tools/gen_ucd.lua", "--ucd-dir", (type(dir) == "string" and dir ~= "") and dir or "/tmp/ucd-16.0.0" }
    if type(a.only) == "string" and a.only ~= "" then
      argv[#argv + 1] = "--only"
      argv[#argv + 1] = a.only
    end
    if a.verify_only or a["verify-only"] then
      argv[#argv + 1] = "--verify-only"
    end
    sh.oslo(table.unpack(argv))
  end,
}

make.recipe{
  name = "test-ucd",
  desc = "run 100% official Unicode 16.0.0 UCD conformance suites",
  params = {
    { "--ucd-dir", desc = "path to UCD 16.0.0 directory (default: /tmp/ucd-16.0.0)" },
  },
  run = function(a)
    local dir = a.ucd_dir or a["ucd-dir"]
    sh.oslo("tools/run_ucd_conformance.lua", "--ucd-dir", (type(dir) == "string" and dir ~= "") and dir or "/tmp/ucd-16.0.0")
  end,
}

make.recipe{
  name = "test",
  desc = "the suite",
  run = function() sh.fol("code", "test") end,
}
make.alias("t", "test")

make.recipe{
  name = "check",
  desc = "typecheck and verify proofs without building",
  run = function() sh.fol("code", "check") end,
}
make.alias("vet", "check")

make.recipe{
  name = "fmt",
  desc = "format the sources",
  run = function()
    for _, path in ipairs(fol_sources()) do
      sh.fol("tool", "format", path)
    end
  end,
}

make.recipe{
  name = "fmt-check",
  desc = "fail if anything is unformatted",
  run = function()
    local tmp = oslo.run{ "mktemp", "-d", capture = true }
    assert(tmp.ok, "mktemp failed")
    local dir = (tmp.out or ""):match("^%s*(.-)%s*$")
    local dirty = {}
    for i, path in ipairs(fol_sources()) do
      local copy = dir .. "/" .. tostring(i) .. ".fol"
      sh.cp(path, copy)
      local res = oslo.run{ "fol", "tool", "format", copy, capture = true }
      if not res.ok or (res.out or ""):find("changed=true", 1, true) then
        dirty[#dirty + 1] = path
      end
    end
    sh.rm("-rf", dir)
    assert(#dirty == 0, "unformatted files: " .. table.concat(dirty, ", "))
  end,
}

make.recipe{
  name = "clean",
  desc = "remove every build output",
  run = function()
    oslo.run{ "fol", "tool", "clean" }
    sh.rm("-rf", ".fol", NAME)
  end,
}

make.recipe{ name = "compile", desc = "clean, then build", deps = { "clean", "build" } }
make.alias("c", "compile")

make.recipe{
  name = "install",
  desc = "put the static library in $PREFIX/lib",
  deps = { "build" },
  run = function()
    sh.install("-d", PREFIX .. "/lib")
    sh.install("-m", "0644", ".fol/install/lib/" .. LIB_FILE, PREFIX .. "/lib/" .. LIB_FILE)
    print("installed -> " .. PREFIX .. "/lib/" .. LIB_FILE)
  end,
}

make.recipe{
  name = "uninstall",
  desc = "take it back out of $PREFIX/lib",
  run = function() sh.rm("-f", PREFIX .. "/lib/" .. LIB_FILE) end,
}

make.recipe{ name = "verify", desc = "the whole local gate", deps = { "fmt-check", "check", "test" } }
make.alias("v", "verify")
