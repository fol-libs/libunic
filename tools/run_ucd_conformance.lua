-- Full 100% official Unicode 16.0.0 UCD conformance verification runner.
-- Usage: oslo tools/run_ucd_conformance.lua --ucd-dir /tmp/ucd-16.0.0

local ucd_dir = "/tmp/ucd-16.0.0"
local keep_tmp = false
local i = 1
while i <= #arg do
  if arg[i] == "--ucd-dir" and arg[i + 1] then
    ucd_dir = arg[i + 1]
    i = i + 2
  elseif arg[i] == "--keep-tmp" then
    keep_tmp = true
    i = i + 1
  else
    i = i + 1
  end
end

local manifest = dofile("tools/ucd_manifest.lua")

local TEST_FILES = {
  {
    url_path = "auxiliary/GraphemeBreakTest.txt",
    local_path = "tests/GraphemeBreakTest.txt",
    sha256 = "ee2b9354d270ac061b29f09662cafea06341d77e704b8cc6bd72aaeeda363cb5",
  },
  {
    url_path = "auxiliary/WordBreakTest.txt",
    local_path = "tests/WordBreakTest.txt",
    sha256 = "ad985d5721f3fa6b45495663dfe44180f2f68976100dee0ea7451ef1a8f838e8",
  },
  {
    url_path = "auxiliary/SentenceBreakTest.txt",
    local_path = "tests/SentenceBreakTest.txt",
    sha256 = "0aef84034ee1789eb71021454fac384e83080b05922272d63cf297f4bf08150e",
  },
  {
    url_path = "auxiliary/LineBreakTest.txt",
    local_path = "tests/LineBreakTest.txt",
    sha256 = "910759a611a479f37df4f535d2e64d7589be3c5ac5f7491cf1fb4fa4cdb211e9",
  },
  {
    url_path = "NormalizationTest.txt",
    local_path = "tests/NormalizationTest.txt",
    sha256 = "d811971453e7075e1ad56fb1b301eece5aa80757b81f6156e74a1bfb3ae5ceb1",
  },
  {
    url_path = "BidiCharacterTest.txt",
    local_path = "tests/BidiCharacterTest.txt",
    sha256 = "d04a51a90052dcd71c4e91ee5b3a9d973ee35c12406b5a99875ac8163c8f2804",
  },
  {
    url_path = "BidiTest.txt",
    local_path = "tests/BidiTest.txt",
    sha256 = "93e5eb9d88ca89dcf895f5576486a3363762ad2aa8f2db2fa56fe60cb82b9520",
  },
}

local function sha256_file(path)
  local res = oslo.run{ "sha256sum", path, capture = true }
  assert(res.ok, "sha256sum failed on " .. path)
  return (res.out or ""):match("^([0-9a-f]+)")
end

local function ensure_file(url, dest, expected_sha)
  local dir = dest:match("^(.+)/[^/]+$")
  if dir then
    assert(oslo.run{ "mkdir", "-p", dir }.ok, "mkdir failed for " .. dir)
  end
  local st = oslo.fs.stat(dest)
  if not st then
    print("downloading " .. url .. " -> " .. dest)
    assert(oslo.run{ "curl", "-fsSL", url, "-o", dest }.ok, "curl failed for " .. url)
  end
  local actual = sha256_file(dest)
  assert(actual == expected_sha, ("SHA-256 mismatch for %s: expected %s got %s"):format(dest, expected_sha, tostring(actual)))
end

-- Verify core UCD files needed directly (CaseFolding, SpecialCasing, EastAsianWidth).
local needed_core = {
  ["CaseFolding.txt"] = true,
  ["SpecialCasing.txt"] = true,
  ["EastAsianWidth.txt"] = true,
}
for _, entry in ipairs(manifest.files) do
  if needed_core[entry.path] then
    ensure_file(manifest.base_url .. entry.path, ucd_dir .. "/" .. entry.path, entry.sha256)
  end
end
for _, entry in ipairs(TEST_FILES) do
  ensure_file(manifest.base_url .. entry.url_path, ucd_dir .. "/" .. entry.local_path, entry.sha256)
end

local repo_root = oslo.sys.pwd()
local work_dir = "/tmp/libunic-ucd-conformance"
assert(oslo.run{ "rm", "-rf", work_dir }.ok)
assert(oslo.run{ "mkdir", "-p", work_dir .. "/src" }.ok)
assert(oslo.run{ "cp", "-r", repo_root .. "/src", work_dir .. "/src/libunic_src" }.ok)

local BUILD_FOL = [[
pro[] build(): non = {
    var build = .build();
    build.meta({
        name = "ucd_conformance",
        version = "0.1.0",
        kind = "bin",
        description = "Temporary Unicode 16.0.0 full conformance runner",
        license = "MIT",
    });
    build.add_dep({ alias = "std", source = "internal", target = "standard" });
    var graph = build.graph();
    var target = graph.standard_target();
    var optimize = graph.standard_optimize();
    var exe = graph.add_exe({
        name = "ucd_conformance",
        root = "src/main.fol",
        fol_model = "memo",
        target = target,
        optimize = optimize,
    });
    graph.install(exe);
    return;
};
]]

local MAIN_FOL = [===[
use std: pkg = {"std"};
use libunic: loc = {"libunic_src"};

fun b_at(b[bor]: vec[u8], i: int): int = {
    return libunic::scalar::from_u8(b[i]);
};

fun find_nl(b[bor]: vec[u8], start: int, n: int): int = {
    var[mut] i: int = start;
    while (i < n and b_at(b, i) != 10) { i = i + 1; };
    return i;
};

fun find_byte(b[bor]: vec[u8], start: int, end_ex: int, target: int): int = {
    var[mut] i: int = start;
    while (i < end_ex and b_at(b, i) != target) { i = i + 1; };
    return i;
};

fun skip_ws(b[bor]: vec[u8], pos: int, end_ex: int): int = {
    var[mut] p: int = pos;
    while (p < end_ex) {
        var c: int = b_at(b, p);
        if (c == 32 or c == 9 or c == 13) { p = p + 1; } else { break; };
    };
    return p;
};

fun trim_end(b[bor]: vec[u8], start: int, end_ex: int): int = {
    var[mut] e: int = end_ex;
    while (e > start) {
        var c: int = b_at(b, e - 1);
        if (c == 32 or c == 9 or c == 13) { e = e - 1; } else { break; };
    };
    return e;
};

fun slice_str(b[bor]: vec[u8], start: int, end_ex: int): str = {
    var s: int = skip_ws(b, start, end_ex);
    var e: int = trim_end(b, s, end_ex);
    if (s >= e) { return ""; };
    var[mut] out: vec[u8] = {};
    out.reserve(e - s);
    var[mut] i: int = s;
    while (i < e) { out.push(b[i]); i = i + 1; };
    return .str_from_bytes(out);
};

fun parse_hex_end(b[bor]: vec[u8], pos: int, end_ex: int): int = {
    var[mut] p: int = pos;
    while (p < end_ex and libunic::utf8::hex_val(b_at(b, p)) >= 0) { p = p + 1; };
    return p;
};

fun parse_hex_val(b[bor]: vec[u8], pos: int, end_ex: int): int = {
    var[mut] p: int = pos;
    var[mut] acc: int = 0;
    while (p < end_ex) {
        var d: int = libunic::utf8::hex_val(b_at(b, p));
        if (d < 0) { break; };
        acc = acc * 16 + d;
        p = p + 1;
    };
    return acc;
};

fun parse_dec_end(b[bor]: vec[u8], pos: int, end_ex: int): int = {
    var[mut] p: int = pos;
    while (p < end_ex) {
        var c: int = b_at(b, p);
        if (c >= 48 and c <= 57) { p = p + 1; } else { break; };
    };
    return p;
};

fun parse_dec_val(b[bor]: vec[u8], pos: int, end_ex: int): int = {
    var[mut] p: int = pos;
    var[mut] acc: int = 0;
    while (p < end_ex) {
        var c: int = b_at(b, p);
        if (c >= 48 and c <= 57) {
            acc = acc * 10 + (c - 48);
            p = p + 1;
        } else {
            break;
        };
    };
    return acc;
};

fun parse_hex_cps(b[bor]: vec[u8], start: int, end_ex: int): vec[u32] = {
    var[mut] out: vec[u32] = {};
    var[mut] p: int = skip_ws(b, start, end_ex);
    while (p < end_ex) {
        var pe: int = parse_hex_end(b, p, end_ex);
        if (pe > p) {
            out.push(libunic::scalar::to_u32(parse_hex_val(b, p, pe)));
            p = skip_ws(b, pe, end_ex);
        } else {
            p = p + 1;
        };
    };
    return out;
};

fun starts_with_bytes(b[bor]: vec[u8], pos: int, end_ex: int, prefix: str): bol = {
    var pb: vec[u8] = .str_bytes(prefix);
    var pn: int = .len(pb);
    if (pos + pn > end_ex) { return false; };
    var[mut] i: int = 0;
    while (i < pn) {
        if (b[pos + i] != pb[i]) { return false; };
        i = i + 1;
    };
    return true;
};

fun lb_breaks(k: libunic::linebreak::BreakKind): bol = {
    when(k) {
        is(libunic::linebreak::BreakKind::Prohibited) { return false; }
        * { return true; }
    };
};

// Mode: 0=Grapheme, 1=Word, 2=Sentence, 3=Line.
pro run_break_suite(label: str, path: str, mode: int): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);
    var[mut] pos: int = 0;
    var[mut] total: int = 0;
    var[mut] fails: int = 0;
    var[mut] line_no: int = 0;

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var ce: int = find_byte([bor]b, pos, nl, 35);
        var s: int = skip_ws([bor]b, pos, ce);
        if (s < ce) {
            var[mut] cps: vec[u32] = {};
            var[mut] exp_b: vec[int] = {};
            var[mut] p: int = s;
            while (p < ce) {
                p = skip_ws([bor]b, p, ce);
                if (p >= ce) { break; };
                var c0: int = b_at([bor]b, p);
                if (c0 == 195 and p + 1 < ce) {
                    var c1: int = b_at([bor]b, p + 1);
                    if (c1 == 183) {
                        exp_b.push(.len(cps));
                        p = p + 2;
                    } else if (c1 == 151) {
                        p = p + 2;
                    } else {
                        p = p + 1;
                    };
                } else if (libunic::utf8::hex_val(b_at([bor]b, p)) >= 0) {
                    var pe: int = parse_hex_end([bor]b, p, ce);
                    cps.push(libunic::scalar::to_u32(parse_hex_val([bor]b, p, pe)));
                    p = pe;
                } else {
                    p = p + 1;
                };
            };
            if (.len(cps) > 0) {
                total = total + 1;
                var[mut] ok: bol = true;
                var nc: int = .len(cps);
                var nb: int = .len(exp_b);

                if (mode == 0) {
                    var[mut] utf8_b: vec[u8] = {};
                    var[mut] cp_offs: vec[int] = {};
                    var[mut] i: int = 0;
                    while (i < nc) {
                        cp_offs.push(.len(utf8_b));
                        libunic::utf8::push_cp([mut, bor]utf8_b, cps[i]);
                        i = i + 1;
                    };
                    cp_offs.push(.len(utf8_b));
                    var tb: int = .len(utf8_b);
                    var[mut] got_f: vec[int] = { 0 };
                    var[mut] bp: int = 0;
                    while (bp < tb) {
                        var g: libunic::grapheme::GraphemeSpan = libunic::grapheme::next_grapheme_range([bor]utf8_b, bp, tb);
                        bp = g.end_ex;
                        got_f.push(bp);
                    };
                    if (.len(got_f) != nb) { ok = false; }
                    else {
                        i = 0;
                        while (i < nb) {
                            if (got_f[i] != cp_offs[exp_b[i]]) { ok = false; };
                            i = i + 1;
                        };
                    };
                    if (ok) {
                        var[mut] back_p: int = tb;
                        var[mut] kb: int = nb - 1;
                        while (back_p > 0 and kb > 0) {
                            var pg: libunic::grapheme::GraphemeSpan = libunic::grapheme::prev_grapheme_range([bor]utf8_b, 0, back_p);
                            if (pg.end_ex != back_p or pg.start != cp_offs[exp_b[kb - 1]]) { ok = false; break; };
                            back_p = pg.start;
                            kb = kb - 1;
                        };
                        if (back_p != 0 or kb != 0) { ok = false; };
                    };
                    if (ok) {
                        var csp: vec[libunic::grapheme::ClusterSpan] = libunic::grapheme::segment_clusters_cps([bor]cps);
                        if (.len(csp) != nb - 1) { ok = false; };
                    };
                } else if (mode == 1 or mode == 2) {
                    var[mut] flags: vec[bol] = {};
                    if (mode == 1) { flags = libunic::linebreak::word_breaks_cps([bor]cps); }
                    else { flags = libunic::linebreak::sentence_breaks_cps([bor]cps); };
                    var[mut] got: vec[int] = { 0 };
                    var[mut] i: int = 0;
                    while (i < .len(flags)) {
                        if (flags[i]) { got.push(i + 1); };
                        i = i + 1;
                    };
                    got.push(nc);
                    if (.len(got) != nb) { ok = false; }
                    else {
                        i = 0;
                        while (i < nb) {
                            if (got[i] != exp_b[i]) { ok = false; };
                            i = i + 1;
                        };
                    };
                } else {
                    var kinds: vec[libunic::linebreak::BreakKind] = libunic::linebreak::line_breaks_cps([bor]cps);
                    var[mut] got: vec[int] = {};
                    var[mut] i: int = 0;
                    while (i < nc) {
                        if (lb_breaks(kinds[i])) { got.push(i + 1); };
                        i = i + 1;
                    };
                    if (.len(got) != nb) { ok = false; }
                    else {
                        i = 0;
                        while (i < nb) {
                            if (got[i] != exp_b[i]) { ok = false; };
                            i = i + 1;
                        };
                    };
                    if (ok) {
                        var s_in: str = libunic::utf8::encode_cps([bor]cps);
                        var[mut] it: libunic::linebreak::LineBreakIter = libunic::linebreak::line_iter_new(s_in);
                        var[mut] ii: int = 0;
                        while (true) {
                            var o: opt[libunic::linebreak::BreakOpportunity] = libunic::linebreak::line_iter_next([mut, bor]it);
                            when(o) {
                                on(op) {
                                    if (ii >= nb or op.cp_index != exp_b[ii]) { ok = false; break; };
                                    ii = ii + 1;
                                }
                                * { break; }
                            };
                        };
                        if (ii != nb) { ok = false; };
                    };
                };

                if (not ok) {
                    fails = fails + 1;
                    if (fails <= 10) {
                        std::io::echo_str("  FAIL " + label + " line " + std::fmt::int_to_str(line_no));
                    };
                };
            };
        };
        pos = nl + 1;
    };
    var passed: int = total - fails;
    std::io::echo_str("suite " + label + ": " + std::fmt::int_to_str(passed) + "/" + std::fmt::int_to_str(total) + " passed (failures=" + std::fmt::int_to_str(fails) + ")");
    return fails;
};

fun qc_yes(qc: libunic::norm::QuickCheck): bol = {
    when(qc) {
        is(libunic::norm::QuickCheck::Yes) { return true; }
        * { return false; }
    };
};

pro run_norm_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);

    var[mut] part1: vec[u8] = {};
    part1.reserve(1114112);
    var[mut] init_i: int = 0;
    while (init_i < 1114112) { part1.push(0); init_i = init_i + 1; };

    var[mut] pos: int = 0;
    var[mut] line_no: int = 0;
    var[mut] in_part1: bol = false;
    var[mut] total: int = 0;
    var[mut] fails: int = 0;

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var s: int = skip_ws([bor]b, pos, nl);
        if (s < nl) {
            var c0: int = b_at([bor]b, s);
            if (c0 == 64) {
                in_part1 = starts_with_bytes([bor]b, s, nl, "@Part1");
            } else if (c0 != 35) {
                var f0e: int = find_byte([bor]b, s, nl, 59);
                var f1e: int = find_byte([bor]b, f0e + 1, nl, 59);
                var f2e: int = find_byte([bor]b, f1e + 1, nl, 59);
                var f3e: int = find_byte([bor]b, f2e + 1, nl, 59);
                var f4e: int = find_byte([bor]b, f3e + 1, nl, 59);
                if (f4e < nl) {
                    var v1: vec[u32] = parse_hex_cps([bor]b, s, f0e);
                    var v2: vec[u32] = parse_hex_cps([bor]b, f0e + 1, f1e);
                    var v3: vec[u32] = parse_hex_cps([bor]b, f1e + 1, f2e);
                    var v4: vec[u32] = parse_hex_cps([bor]b, f2e + 1, f3e);
                    var v5: vec[u32] = parse_hex_cps([bor]b, f3e + 1, f4e);
                    if (in_part1 and .len(v1) == 1) {
                        var p1cp: int = libunic::scalar::from_u32(v1[0]);
                        if (p1cp >= 0 and p1cp < 1114112) { part1[p1cp] = 1; };
                    };
                    var c1: str = libunic::utf8::encode_cps([bor]v1);
                    var c2: str = libunic::utf8::encode_cps([bor]v2);
                    var c3: str = libunic::utf8::encode_cps([bor]v3);
                    var c4: str = libunic::utf8::encode_cps([bor]v4);
                    var c5: str = libunic::utf8::encode_cps([bor]v5);

                    total = total + 1;
                    var ok_nfc: bol = libunic::norm::to_nfc(c1) == c2 and libunic::norm::to_nfc(c2) == c2 and libunic::norm::to_nfc(c3) == c2 and libunic::norm::to_nfc(c4) == c4 and libunic::norm::to_nfc(c5) == c4;
                    var ok_nfd: bol = libunic::norm::to_nfd(c1) == c3 and libunic::norm::to_nfd(c2) == c3 and libunic::norm::to_nfd(c3) == c3 and libunic::norm::to_nfd(c4) == c5 and libunic::norm::to_nfd(c5) == c5;
                    var ok_nfkc: bol = libunic::norm::to_nfkc(c1) == c4 and libunic::norm::to_nfkc(c2) == c4 and libunic::norm::to_nfkc(c3) == c4 and libunic::norm::to_nfkc(c4) == c4 and libunic::norm::to_nfkc(c5) == c4;
                    var ok_nfkd: bol = libunic::norm::to_nfkd(c1) == c5 and libunic::norm::to_nfkd(c2) == c5 and libunic::norm::to_nfkd(c3) == c5 and libunic::norm::to_nfkd(c4) == c5 and libunic::norm::to_nfkd(c5) == c5;
                    var b1: vec[u8] = .str_bytes(c1);
                    var ok_qc: bol = (not qc_yes(libunic::norm::quick_check_bytes([bor]b1, libunic::norm::NormForm::Nfc)) or c1 == c2)
                    and (not qc_yes(libunic::norm::quick_check_bytes([bor]b1, libunic::norm::NormForm::Nfd)) or c1 == c3)
                    and (not qc_yes(libunic::norm::quick_check_bytes([bor]b1, libunic::norm::NormForm::Nfkc)) or c1 == c4)
                    and (not qc_yes(libunic::norm::quick_check_bytes([bor]b1, libunic::norm::NormForm::Nfkd)) or c1 == c5);
                    if (not ok_nfc or not ok_nfd or not ok_nfkc or not ok_nfkd or not ok_qc) {
                        fails = fails + 1;
                        if (fails <= 10) {
                            std::io::echo_str("  FAIL NormalizationTest line " + std::fmt::int_to_str(line_no));
                        };
                    };
                };
            };
        };
        pos = nl + 1;
    };

    var[mut] p2_total: int = 0;
    var[mut] p2_fails: int = 0;
    var[mut] c: int = 0;
    while (c <= 1114111) {
        if (c < 55296 or c > 57343) {
            if (part1[c] == 0) {
                p2_total = p2_total + 1;
                var cs: str = libunic::utf8::encode_cp(libunic::scalar::to_u32(c));
                if (libunic::norm::to_nfc(cs) != cs or libunic::norm::to_nfd(cs) != cs or libunic::norm::to_nfkc(cs) != cs or libunic::norm::to_nfkd(cs) != cs) {
                    p2_fails = p2_fails + 1;
                    if (p2_fails <= 10) {
                        std::io::echo_str("  FAIL NormalizationTest Part2 cp=" + std::fmt::int_to_str(c));
                    };
                };
            };
        };
        c = c + 1;
    };
    std::io::echo_str("suite NormalizationTest: " + std::fmt::int_to_str(total - fails) + "/" + std::fmt::int_to_str(total) + " rows + Part2 " + std::fmt::int_to_str(p2_total - p2_fails) + "/" + std::fmt::int_to_str(p2_total) + " scalars (failures=" + std::fmt::int_to_str(fails + p2_fails) + ")");
    return fails + p2_fails;
};

fun is_x9_cp(cp: u32): bol = {
    when(libunic::bidi::bidi_class(cp)) {
        is(libunic::bidi::BidiClass::Rle) { return true; }
        is(libunic::bidi::BidiClass::Lre) { return true; }
        is(libunic::bidi::BidiClass::Rlo) { return true; }
        is(libunic::bidi::BidiClass::Lro) { return true; }
        is(libunic::bidi::BidiClass::Pdf) { return true; }
        is(libunic::bidi::BidiClass::Bn) { return true; }
        * { return false; }
    };
};

fun check_runs_order(cps[bor]: vec[u32], runs[bor]: vec[libunic::bidi::BidiRun], exp_ord[bor]: vec[int]): bol = {
    var[mut] got: vec[int] = {};
    var nr: int = .len(runs);
    var[mut] ri: int = 0;
    while (ri < nr) {
        var r: libunic::bidi::BidiRun = runs[ri];
        when(r.dir) {
            is(libunic::bidi::Dir::Rtl) {
                var[mut] k: int = r.end_ex - 1;
                while (k >= r.start) {
                    if (not is_x9_cp(cps[k])) { got.push(k); };
                    k = k - 1;
                };
            }
            is(libunic::bidi::Dir::Ltr) {
                var[mut] k: int = r.start;
                while (k < r.end_ex) {
                    if (not is_x9_cp(cps[k])) { got.push(k); };
                    k = k + 1;
                };
            }
        };
        ri = ri + 1;
    };
    if (.len(got) != .len(exp_ord)) { return false; };
    var[mut] i: int = 0;
    while (i < .len(got)) {
        if (got[i] != exp_ord[i]) { return false; };
        i = i + 1;
    };
    return true;
};

fun parse_levels_seq(b[bor]: vec[u8], start: int, end_ex: int): vec[int] = {
    var[mut] out: vec[int] = {};
    var[mut] p: int = skip_ws(b, start, end_ex);
    while (p < end_ex) {
        var c: int = b_at(b, p);
        if (c == 120) {
            out.push(-1);
            p = skip_ws(b, p + 1, end_ex);
        } else if (c >= 48 and c <= 57) {
            var pe: int = parse_dec_end(b, p, end_ex);
            out.push(parse_dec_val(b, p, pe));
            p = skip_ws(b, pe, end_ex);
        } else {
            p = p + 1;
        };
    };
    return out;
};

fun parse_dec_seq(b[bor]: vec[u8], start: int, end_ex: int): vec[int] = {
    var[mut] out: vec[int] = {};
    var[mut] p: int = skip_ws(b, start, end_ex);
    while (p < end_ex) {
        var c: int = b_at(b, p);
        if (c >= 48 and c <= 57) {
            var pe: int = parse_dec_end(b, p, end_ex);
            out.push(parse_dec_val(b, p, pe));
            p = skip_ws(b, pe, end_ex);
        } else {
            p = p + 1;
        };
    };
    return out;
};

pro run_bidi_character_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);
    var[mut] pos: int = 0;
    var[mut] line_no: int = 0;
    var[mut] total: int = 0;
    var[mut] fails: int = 0;

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var s: int = skip_ws([bor]b, pos, nl);
        if (s < nl and b_at([bor]b, s) != 35) {
            var f0e: int = find_byte([bor]b, s, nl, 59);
            var f1e: int = find_byte([bor]b, f0e + 1, nl, 59);
            var f2e: int = find_byte([bor]b, f1e + 1, nl, 59);
            var f3e: int = find_byte([bor]b, f2e + 1, nl, 59);
            if (f3e < nl) {
                var cps: vec[u32] = parse_hex_cps([bor]b, s, f0e);
                var p1s: int = skip_ws([bor]b, f0e + 1, f1e);
                var pdir: int = parse_dec_val([bor]b, p1s, f1e);
                var p2s: int = skip_ws([bor]b, f1e + 1, f2e);
                var exp_base: int = parse_dec_val([bor]b, p2s, f2e);
                var exp_lvls: vec[int] = parse_levels_seq([bor]b, f2e + 1, f3e);
                var f4e: int = find_byte([bor]b, f3e + 1, nl, 35);
                var exp_ord: vec[int] = parse_dec_seq([bor]b, f3e + 1, f4e);

                var[mut] base: libunic::bidi::BaseDir = libunic::bidi::BaseDir::Auto;
                if (pdir == 0) { base = libunic::bidi::BaseDir::Ltr; }
                else if (pdir == 1) { base = libunic::bidi::BaseDir::Rtl; };

                total = total + 1;
                var info: libunic::bidi::BidiInfo = libunic::bidi::resolve_cps([bor]cps, base);
                var nc: int = .len(cps);
                var[mut] ok: bol = libunic::scalar::from_u8(info.base_level) == exp_base and .len(info.levels) == nc and .len(exp_lvls) == nc;
                if (ok) {
                    var[mut] i: int = 0;
                    while (i < nc) {
                        if (exp_lvls[i] >= 0 and libunic::scalar::from_u8(info.levels[i]) != exp_lvls[i]) {
                            ok = false;
                            break;
                        };
                        i = i + 1;
                    };
                };
                if (ok and not check_runs_order([bor]cps, [bor]info.runs, [bor]exp_ord)) {
                    ok = false;
                };
                if (not ok) {
                    fails = fails + 1;
                    if (fails <= 10) {
                        std::io::echo_str("  FAIL BidiCharacterTest line " + std::fmt::int_to_str(line_no));
                    };
                };
            };
        };
        pos = nl + 1;
    };
    std::io::echo_str("suite BidiCharacterTest: " + std::fmt::int_to_str(total - fails) + "/" + std::fmt::int_to_str(total) + " passed (failures=" + std::fmt::int_to_str(fails) + ")");
    return fails;
};

// Map BidiTest.txt class token directly to a representative non-bracket Unicode 16.0.0 scalar.
fun bidi_token_cp(b[bor]: vec[u8], start: int, end_ex: int): u32 = {
    var ln: int = end_ex - start;
    var c0: int = b_at(b, start);
    if (ln == 1) {
        if (c0 == 76) { return 65; };       // L -> 'A'
        if (c0 == 82) { return 1488; };     // R -> U+05D0
        if (c0 == 66) { return 10; };       // B -> LF
        if (c0 == 83) { return 9; };        // S -> TAB
    } else if (ln == 2) {
        var c1: int = b_at(b, start + 1);
        if (c0 == 65 and c1 == 76) { return 1575; };  // AL -> U+0627
        if (c0 == 69 and c1 == 78) { return 48; };    // EN -> '0'
        if (c0 == 69 and c1 == 83) { return 43; };    // ES -> '+'
        if (c0 == 69 and c1 == 84) { return 36; };    // ET -> '$'
        if (c0 == 65 and c1 == 78) { return 1632; };  // AN -> U+0660
        if (c0 == 67 and c1 == 83) { return 44; };    // CS -> ','
        if (c0 == 66 and c1 == 78) { return 8203; };  // BN -> U+200B
        if (c0 == 87 and c1 == 83) { return 32; };    // WS -> ' '
        if (c0 == 79 and c1 == 78) { return 33; };    // ON -> '!' (not a bracket)
    } else if (ln == 3) {
        var c1: int = b_at(b, start + 1);
        var c2: int = b_at(b, start + 2);
        if (c0 == 78 and c1 == 83 and c2 == 77) { return 768; };   // NSM -> U+0300
        if (c0 == 76 and c1 == 82 and c2 == 69) { return 8234; };  // LRE -> U+202A
        if (c0 == 76 and c1 == 82 and c2 == 79) { return 8237; };  // LRO -> U+202D
        if (c0 == 82 and c1 == 76 and c2 == 69) { return 8235; };  // RLE -> U+202B
        if (c0 == 82 and c1 == 76 and c2 == 79) { return 8238; };  // RLO -> U+202E
        if (c0 == 80 and c1 == 68 and c2 == 70) { return 8236; };  // PDF -> U+202C
        if (c0 == 76 and c1 == 82 and c2 == 73) { return 8294; };  // LRI -> U+2066
        if (c0 == 82 and c1 == 76 and c2 == 73) { return 8295; };  // RLI -> U+2067
        if (c0 == 70 and c1 == 83 and c2 == 73) { return 8296; };  // FSI -> U+2068
        if (c0 == 80 and c1 == 68 and c2 == 73) { return 8297; };  // PDI -> U+2069
    };
    return 33;
};

pro run_bidi_test_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);
    var[mut] pos: int = 0;
    var[mut] line_no: int = 0;
    var[mut] cur_lvls: vec[int] = {};
    var[mut] cur_ord: vec[int] = {};
    var[mut] rows: int = 0;
    var[mut] evals: int = 0;
    var[mut] fails: int = 0;

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var ce: int = find_byte([bor]b, pos, nl, 35);
        var s: int = skip_ws([bor]b, pos, ce);
        if (s < ce) {
            if (b_at([bor]b, s) == 64) {
                if (starts_with_bytes([bor]b, s, ce, "@Levels:")) {
                    cur_lvls = parse_levels_seq([bor]b, s + 8, ce);
                } else if (starts_with_bytes([bor]b, s, ce, "@Reorder:")) {
                    cur_ord = parse_dec_seq([bor]b, s + 9, ce);
                };
            } else {
                var semi: int = find_byte([bor]b, s, ce, 59);
                if (semi < ce) {
                    var[mut] cps: vec[u32] = {};
                    var[mut] p: int = s;
                    while (p < semi) {
                        p = skip_ws([bor]b, p, semi);
                        if (p >= semi) { break; };
                        var ts: int = p;
                        while (p < semi and b_at([bor]b, p) > 32) { p = p + 1; };
                        cps.push(bidi_token_cp([bor]b, ts, p));
                    };
                    var bs_s: int = skip_ws([bor]b, semi + 1, ce);
                    var bitset: int = parse_hex_val([bor]b, bs_s, ce);
                    rows = rows + 1;
                    var nc: int = .len(cps);

                    var[mut] bit_i: int = 0;
                    while (bit_i < 3) {
                        var mask: int = .shl(1, bit_i);
                        if (.bit_and(bitset, mask) != 0) {
                            evals = evals + 1;
                            var[mut] base: libunic::bidi::BaseDir = libunic::bidi::BaseDir::Auto;
                            if (bit_i == 1) { base = libunic::bidi::BaseDir::Ltr; }
                            else if (bit_i == 2) { base = libunic::bidi::BaseDir::Rtl; };

                            var info: libunic::bidi::BidiInfo = libunic::bidi::resolve_cps([bor]cps, base);
                            var[mut] ok: bol = .len(info.levels) == nc and .len(cur_lvls) == nc;
                            if (ok) {
                                var[mut] i: int = 0;
                                while (i < nc) {
                                    if (cur_lvls[i] >= 0 and libunic::scalar::from_u8(info.levels[i]) != cur_lvls[i]) {
                                        ok = false;
                                        break;
                                    };
                                    i = i + 1;
                                };
                            };
                            if (ok) {
                                var line_runs: vec[libunic::bidi::BidiRun] = libunic::bidi::reorder_line([bor]cps, [bor]info, 0, nc);
                                if (not check_runs_order([bor]cps, [bor]line_runs, [bor]cur_ord)) {
                                    ok = false;
                                };
                            };
                            if (not ok) {
                                fails = fails + 1;
                                if (fails <= 10) {
                                    std::io::echo_str("  FAIL BidiTest line " + std::fmt::int_to_str(line_no) + " bit=" + std::fmt::int_to_str(bit_i));
                                };
                            };
                        };
                        bit_i = bit_i + 1;
                    };
                };
            };
        };
        pos = nl + 1;
    };
    std::io::echo_str("suite BidiTest: " + std::fmt::int_to_str(rows) + " rows / " + std::fmt::int_to_str(evals - fails) + "/" + std::fmt::int_to_str(evals) + " evals passed (failures=" + std::fmt::int_to_str(fails) + ")");
    return fails;
};

fun map3_matches(m: libunic::casing::CaseMap3, want[bor]: vec[u32]): bol = {
    var wn: int = .len(want);
    if (libunic::scalar::from_u8(m.len) != wn) { return false; };
    if (wn >= 1 and m.c0 != want[0]) { return false; };
    if (wn >= 2 and m.c1 != want[1]) { return false; };
    if (wn >= 3 and m.c2 != want[2]) { return false; };
    return true;
};

pro run_case_folding_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);

    var[mut] seen_s: vec[u8] = {};
    var[mut] seen_f: vec[u8] = {};
    seen_s.reserve(1114112);
    seen_f.reserve(1114112);
    var[mut] init_i: int = 0;
    while (init_i < 1114112) { seen_s.push(0); seen_f.push(0); init_i = init_i + 1; };

    var[mut] pos: int = 0;
    var[mut] line_no: int = 0;
    var[mut] total: int = 0;
    var[mut] fails: int = 0;

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var ce: int = find_byte([bor]b, pos, nl, 35);
        var s: int = skip_ws([bor]b, pos, ce);
        if (s < ce) {
            var f0e: int = find_byte([bor]b, s, ce, 59);
            var f1e: int = find_byte([bor]b, f0e + 1, ce, 59);
            var f2e: int = find_byte([bor]b, f1e + 1, ce, 59);
            if (f2e < ce) {
                var cpi: int = parse_hex_val([bor]b, s, f0e);
                var cp: u32 = libunic::scalar::to_u32(cpi);
                var st: str = slice_str([bor]b, f0e + 1, f1e);
                var map_v: vec[u32] = parse_hex_cps([bor]b, f1e + 1, f2e);
                total = total + 1;
                var[mut] ok: bol = true;
                if (st == "C") {
                    seen_s[cpi] = 1;
                    seen_f[cpi] = 1;
                    ok = libunic::casing::fold_simple(cp) == map_v[0]
                    and map3_matches(libunic::casing::fold_full(cp), [bor]map_v)
                    and (cpi == 73 or cpi == 304 or (libunic::casing::fold_simple_turkic(cp) == map_v[0] and map3_matches(libunic::casing::fold_full_turkic(cp), [bor]map_v)));
                } else if (st == "S") {
                    seen_s[cpi] = 1;
                    ok = libunic::casing::fold_simple(cp) == map_v[0]
                    and (cpi == 73 or cpi == 304 or libunic::casing::fold_simple_turkic(cp) == map_v[0]);
                } else if (st == "F") {
                    seen_f[cpi] = 1;
                    ok = map3_matches(libunic::casing::fold_full(cp), [bor]map_v)
                    and (cpi == 73 or cpi == 304 or map3_matches(libunic::casing::fold_full_turkic(cp), [bor]map_v));
                } else if (st == "T") {
                    ok = libunic::casing::fold_simple_turkic(cp) == map_v[0]
                    and map3_matches(libunic::casing::fold_full_turkic(cp), [bor]map_v);
                };
                if (not ok) {
                    fails = fails + 1;
                    if (fails <= 10) {
                        std::io::echo_str("  FAIL CaseFolding line " + std::fmt::int_to_str(line_no));
                    };
                };
            };
        };
        pos = nl + 1;
    };

    var[mut] id_fails: int = 0;
    var[mut] c: int = 0;
    while (c <= 1114111) {
        if (c < 55296 or c > 57343) {
            var cp: u32 = libunic::scalar::to_u32(c);
            if (seen_s[c] == 0 and libunic::casing::fold_simple(cp) != cp) { id_fails = id_fails + 1; };
            if (seen_f[c] == 0) {
                var mf: libunic::casing::CaseMap3 = libunic::casing::fold_full(cp);
                if (mf.len != 1 or mf.c0 != cp) { id_fails = id_fails + 1; };
            };
        };
        c = c + 1;
    };
    std::io::echo_str("suite CaseFolding: " + std::fmt::int_to_str(total - fails) + "/" + std::fmt::int_to_str(total) + " entries + identity sweep (failures=" + std::fmt::int_to_str(fails + id_fails) + ")");
    return fails + id_fails;
};

pro run_special_casing_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);
    var[mut] pos: int = 0;
    var[mut] line_no: int = 0;
    var[mut] total: int = 0;
    var[mut] fails: int = 0;

    var acute: str = libunic::utf8::encode_cp(769);

    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        line_no = line_no + 1;
        var ce: int = find_byte([bor]b, pos, nl, 35);
        var s: int = skip_ws([bor]b, pos, ce);
        if (s < ce) {
            var f0e: int = find_byte([bor]b, s, ce, 59);
            var f1e: int = find_byte([bor]b, f0e + 1, ce, 59);
            var f2e: int = find_byte([bor]b, f1e + 1, ce, 59);
            var f3e: int = find_byte([bor]b, f2e + 1, ce, 59);
            if (f3e < ce) {
                var cp: u32 = libunic::scalar::to_u32(parse_hex_val([bor]b, s, f0e));
                var lo_cps: vec[u32] = parse_hex_cps([bor]b, f0e + 1, f1e);
                var ti_cps: vec[u32] = parse_hex_cps([bor]b, f1e + 1, f2e);
                var up_cps: vec[u32] = parse_hex_cps([bor]b, f2e + 1, f3e);
                var f4e: int = find_byte([bor]b, f3e + 1, ce, 59);
                var cond: str = slice_str([bor]b, f3e + 1, f4e);

                var src: str = libunic::utf8::encode_cp(cp);
                var want_lo: str = libunic::utf8::encode_cps([bor]lo_cps);
                var want_ti: str = libunic::utf8::encode_cps([bor]ti_cps);
                var want_up: str = libunic::utf8::encode_cps([bor]up_cps);

                total = total + 1;
                var[mut] ok: bol = true;
                if (.len(cond) == 0) {
                    ok = libunic::casing::to_lower(src) == want_lo
                    and libunic::casing::to_title(src) == want_ti
                    and libunic::casing::to_upper(src) == want_up;
                } else if (cond == "Final_Sigma") {
                    ok = libunic::casing::to_lower("Α" + src) == "α" + want_lo
                    and libunic::casing::to_upper(src) == want_up
                    and libunic::casing::to_title(src) == want_ti;
                } else if (cond == "lt After_Soft_Dotted") {
                    ok = libunic::casing::to_lower_locale("i" + src, libunic::casing::CaseLocale::Lithuanian) == "i" + want_lo
                    and libunic::casing::to_upper_locale("i" + src, libunic::casing::CaseLocale::Lithuanian) == "I" + want_up
                    and libunic::casing::to_title_locale("i" + src, libunic::casing::CaseLocale::Lithuanian) == "I" + want_ti;
                } else if (cond == "lt More_Above") {
                    ok = libunic::casing::to_lower_locale(src + acute, libunic::casing::CaseLocale::Lithuanian) == want_lo + acute
                    and libunic::casing::to_upper_locale(src + acute, libunic::casing::CaseLocale::Lithuanian) == want_up + acute
                    and libunic::casing::to_title_locale(src + acute, libunic::casing::CaseLocale::Lithuanian) == want_ti + acute;
                } else if (cond == "lt") {
                    ok = libunic::casing::to_lower_locale(src, libunic::casing::CaseLocale::Lithuanian) == want_lo
                    and libunic::casing::to_upper_locale(src, libunic::casing::CaseLocale::Lithuanian) == want_up
                    and libunic::casing::to_title_locale(src, libunic::casing::CaseLocale::Lithuanian) == want_ti;
                } else if (cond == "tr After_I" or cond == "az After_I") {
                    ok = libunic::casing::to_lower_locale("I" + src, libunic::casing::CaseLocale::Turkic) == "i" + want_lo
                    and libunic::casing::to_upper_locale("I" + src, libunic::casing::CaseLocale::Turkic) == "I" + want_up;
                } else if (cond == "tr Not_Before_Dot" or cond == "az Not_Before_Dot") {
                    ok = libunic::casing::to_lower_locale(src + "a", libunic::casing::CaseLocale::Turkic) == want_lo + "a"
                    and libunic::casing::to_upper_locale(src, libunic::casing::CaseLocale::Turkic) == want_up
                    and libunic::casing::to_title_locale(src, libunic::casing::CaseLocale::Turkic) == want_ti;
                } else if (cond == "tr" or cond == "az") {
                    ok = libunic::casing::to_lower_locale(src, libunic::casing::CaseLocale::Turkic) == want_lo
                    and libunic::casing::to_upper_locale(src, libunic::casing::CaseLocale::Turkic) == want_up
                    and libunic::casing::to_title_locale(src, libunic::casing::CaseLocale::Turkic) == want_ti;
                };
                if (not ok) {
                    fails = fails + 1;
                    if (fails <= 10) {
                        std::io::echo_str("  FAIL SpecialCasing line " + std::fmt::int_to_str(line_no) + " cond=" + cond);
                    };
                };
            };
        };
        pos = nl + 1;
    };
    std::io::echo_str("suite SpecialCasing: " + std::fmt::int_to_str(total - fails) + "/" + std::fmt::int_to_str(total) + " passed (failures=" + std::fmt::int_to_str(fails) + ")");
    return fails;
};

fun eaw_to_u8(e: libunic::width::EawClass): u8 = {
    when(e) {
        is(libunic::width::EawClass::Neutral) { return 0; }
        is(libunic::width::EawClass::Narrow) { return 1; }
        is(libunic::width::EawClass::Halfwidth) { return 2; }
        is(libunic::width::EawClass::Ambiguous) { return 3; }
        is(libunic::width::EawClass::Wide) { return 4; }
        is(libunic::width::EawClass::Fullwidth) { return 5; }
    };
};

fun parse_eaw_tag(tag: str): u8 = {
    if (tag == "Na") { return 1; };
    if (tag == "H") { return 2; };
    if (tag == "A") { return 3; };
    if (tag == "W") { return 4; };
    if (tag == "F") { return 5; };
    return 0;
};

pro run_eaw_suite(path: str): int = {
    var content: str = std::fs::read_file(path);
    var b: vec[u8] = .str_bytes(content);
    var n: int = .len(b);

    var[mut] exp: vec[u8] = {};
    exp.reserve(1114112);
    var[mut] i: int = 0;
    while (i < 1114112) { exp.push(0); i = i + 1; };

    var[mut] pos: int = 0;
    while (pos < n) {
        var nl: int = find_nl([bor]b, pos, n);
        var ce: int = find_byte([bor]b, pos, nl, 35);
        var s: int = skip_ws([bor]b, pos, ce);
        if (s < ce) {
            var semi: int = find_byte([bor]b, s, ce, 59);
            if (semi < ce) {
                var lo_end: int = parse_hex_end([bor]b, s, semi);
                var lo: int = parse_hex_val([bor]b, s, lo_end);
                var[mut] hi: int = lo;
                if (lo_end + 2 <= semi and b_at([bor]b, lo_end) == 46 and b_at([bor]b, lo_end + 1) == 46) {
                    var hi_end: int = parse_hex_end([bor]b, lo_end + 2, semi);
                    hi = parse_hex_val([bor]b, lo_end + 2, hi_end);
                };
                var cls: u8 = parse_eaw_tag(slice_str([bor]b, semi + 1, ce));
                var[mut] c: int = lo;
                while (c <= hi and c < 1114112) {
                    exp[c] = cls;
                    c = c + 1;
                };
            };
        };
        pos = nl + 1;
    };

    var[mut] fails: int = 0;
    var[mut] cp_i: int = 0;
    while (cp_i < 1114112) {
        var got: u8 = eaw_to_u8(libunic::width::eaw_class(libunic::scalar::to_u32(cp_i)));
        if (got != exp[cp_i]) {
            fails = fails + 1;
            if (fails <= 10) {
                std::io::echo_str("  FAIL EastAsianWidth cp=" + std::fmt::int_to_str(cp_i) + " got=" + std::fmt::int_to_str(libunic::scalar::from_u8(got)) + " exp=" + std::fmt::int_to_str(libunic::scalar::from_u8(exp[cp_i])));
            };
        };
        cp_i = cp_i + 1;
    };
    std::io::echo_str("suite EastAsianWidth: " + std::fmt::int_to_str(1114112 - fails) + "/1114112 codepoints passed (failures=" + std::fmt::int_to_str(fails) + ")");
    return fails;
};

pro[] main(): int = {
    var[mut] ucd_dir: str = "/tmp/ucd-16.0.0";
    if (std::os::arg_count() >= 1) {
        ucd_dir = std::os::arg(0);
    };
    var[mut] bad: int = 0;
    bad = bad + run_break_suite("GraphemeBreakTest", ucd_dir + "/tests/GraphemeBreakTest.txt", 0);
    bad = bad + run_break_suite("WordBreakTest", ucd_dir + "/tests/WordBreakTest.txt", 1);
    bad = bad + run_break_suite("SentenceBreakTest", ucd_dir + "/tests/SentenceBreakTest.txt", 2);
    bad = bad + run_break_suite("LineBreakTest", ucd_dir + "/tests/LineBreakTest.txt", 3);
    bad = bad + run_norm_suite(ucd_dir + "/tests/NormalizationTest.txt");
    bad = bad + run_bidi_character_suite(ucd_dir + "/tests/BidiCharacterTest.txt");
    bad = bad + run_bidi_test_suite(ucd_dir + "/tests/BidiTest.txt");
    bad = bad + run_case_folding_suite(ucd_dir + "/CaseFolding.txt");
    bad = bad + run_special_casing_suite(ucd_dir + "/SpecialCasing.txt");
    bad = bad + run_eaw_suite(ucd_dir + "/EastAsianWidth.txt");
    if (bad == 0) {
        std::io::echo_str("ALL 10 OFFICIAL UNICODE 16.0.0 CONFORMANCE SUITES PASSED (0 failures)");
        return 0;
    };
    std::io::echo_str("CONFORMANCE FAILURES: " + std::fmt::int_to_str(bad));
    return 1;
};
]===]

local bf = assert(io.open(work_dir .. "/build.fol", "w"))
bf:write(BUILD_FOL)
bf:close()

local mf = assert(io.open(work_dir .. "/src/main.fol", "w"))
mf:write(MAIN_FOL)
mf:close()

print("building release-mode Unicode 16.0.0 conformance harness...")
local build_res = oslo.run{ "sh", "-c", "cd " .. work_dir .. " && fol code --profile release build" }
if not build_res.ok then
  if not keep_tmp then oslo.run{ "rm", "-rf", work_dir } end
  error("failed to build temporary conformance harness")
end

print("running all 10 official Unicode 16.0.0 conformance suites...")
local run_res = oslo.run{ work_dir .. "/.fol/install/bin/ucd_conformance", ucd_dir }

if not keep_tmp then
  oslo.run{ "rm", "-rf", work_dir }
end

if not run_res.ok then
  os.exit(1)
end
