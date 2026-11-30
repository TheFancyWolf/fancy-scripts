-- Plain-Lua tests of the pure parts of the QA probe. Run from the repo root: lua docs/superpowers/tests/qa/probe_spec.lua
package.path = "docs/superpowers/tests/qa/lib/?.lua;" .. package.path

local P = require("probe")(nil)   -- no script internals: only the pure functions are used here

local tests, count = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(a, b, msg)
  if a ~= b then
    error((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

local function near(a, b, tol, msg)
  if type(a) ~= "number" or math.abs(a - b) > tol then
    error((msg or "near") .. ": expected " .. tostring(b) .. " +/- " .. tostring(tol) .. ", got " .. tostring(a), 2)
  end
end

-- A take Pitch envelope as REAPER 7.86 writes it (header lines from a take of the user's test project, 2026-11-29;
-- the PT lines cover the forms REAPER writes: time value shape, with optional selected flag and bezier tension)
local CHUNK = table.concat({
  "<PITCHENV",
  "EGUID {B41D027A-EAB5-9E41-8044-1A0773749D9B}",
  "ACT 1 -1",
  "VIS 1 1 1",
  "LANEHEIGHT 0 0",
  "ARM 1",
  "DEFSHAPE 0 -1 -1",
  "PT 0 0 0",
  "PT 0.52 -0.3125 0 1",
  "PT 1.25 1.5 5 0 0 0 -0.25",
  ">",
}, "\n") .. "\n"

test("parse_env_chunk_reads_points_and_act", function()
  local env = P.parse_env_chunk(CHUNK)
  eq(env.active, true)
  eq(#env.points, 3)
  eq(env.points[1].time, 0); eq(env.points[1].value, 0); eq(env.points[1].shape, 0)
  eq(env.points[2].time, 0.52); eq(env.points[2].value, -0.3125); eq(env.points[2].shape, 0)
  eq(env.points[3].time, 1.25); eq(env.points[3].value, 1.5); eq(env.points[3].shape, 5)
  -- the same chunk indented, as it stands in an .RPP file
  local indented = CHUNK:gsub("([^\n]+)", "      %1")
  eq(#P.parse_env_chunk(indented).points, 3)
end)

test("parse_env_chunk_bypassed", function()
  local env = P.parse_env_chunk((CHUNK:gsub("ACT 1 %-1", "ACT 0 -1")))
  eq(env.active, false)
  eq(#env.points, 3, "a bypassed envelope keeps its points")
  eq(P.parse_env_chunk("<PITCHENV\nACT 1 -1\n>\n").active, true)
  eq(#P.parse_env_chunk("<PITCHENV\nACT 1 -1\n>\n").points, 0)
end)

test("zero_cross_hz_of_a_sine", function()
  local sr, samples = 48000, {}
  for i = 1, sr do samples[i] = math.sin(2 * math.pi * 220 * (i - 1) / sr) end
  near(P.zero_cross_hz(samples, sr), 220, 0.5)
  -- a wave with harmonics still counts once per period
  for i = 1, sr do
    local ph = 2 * math.pi * 196 * (i - 1) / sr
    local v = 0
    for k = 1, 8 do v = v + math.sin(k * ph) / k end
    samples[i] = 0.3 * v
  end
  near(P.zero_cross_hz(samples, sr), 196, 0.5, "harmonic wave")
  eq(P.zero_cross_hz({ 0, 0, 0, 0 }, sr), nil, "silence has no rate")
end)

test("cents_and_median", function()
  near(P.cents(69.1, 69), 10, 1e-9)
  near(P.cents(68, 69), -100, 1e-9)
  eq(P.median({ 3, 1, 2 }), 2)
  eq(P.median({ 4, 1, 3, 2 }), 2.5)
  eq(P.median({}), nil)
  near(P.hz_to_midi(440), 69, 1e-9); near(P.hz_to_midi(220), 57, 1e-9)
end)

test("ini_section_reads_only_its_own_keys", function()
  local ini = "[Other]\na=1\n[FancyScripts]\ntheme_mode=fancy\npan={\"x\":\"a=b\"}\nempty=\n[Next]\nb=2\n"
  local keys, values = P.ini_section(ini, "FancyScripts")
  eq(table.concat(keys, ","), "theme_mode,pan,empty")
  eq(values.theme_mode, "fancy"); eq(values.pan, "{\"x\":\"a=b\"}", "only the first = splits"); eq(values.empty, "")
  eq(#P.ini_section(ini, "Missing"), 0)
  -- CRLF line ends are tolerated
  keys = P.ini_section("[FancyScripts]\r\nk=v\r\n", "FancyScripts")
  eq(keys[1], "k")
end)

test("snapshot_text_roundtrip", function()
  local values = { theme_mode = "match", odd = "line1\nline2\ttab=eq", empty = "" }
  local text = P.snapshot_encode(values)
  local back = P.snapshot_decode(text)
  local n = 0
  for k, v in pairs(back) do n = n + 1; eq(v, values[k], k) end
  eq(n, 3)
  eq(P.snapshot_decode("not a snapshot"), nil)
end)

test("json_clean_keeps_utf8_and_drops_controls", function()
  local ellipsis = "in the \xE2\x80\xA6 menu"   -- U+2026: its middle byte 0x80 is no control character
  eq(P.json_clean(ellipsis), ellipsis, "UTF-8 kept")
  eq(P.json_clean("a\tb\0c\27d"), "a b c d", "ASCII control characters become spaces")
  eq(P.json_clean("line\nnext"), "line\nnext", "new lines kept")
  eq(P.json_clean("cut \xE2\x80"), "cut ??", "a character cut in half loses its bytes")
  local t = P.json_clean({ a = "x\ty", n = 0 / 0, inf = math.huge, f = function() end, nested = { "\xE2\x80\xA6" } })
  eq(t.a, "x y"); eq(t.n, "nan", "NaN becomes a string"); eq(t.inf, "inf"); eq(t.f, nil); eq(t.nested[1], "\xE2\x80\xA6")
end)

local failed = false
for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if ok then count = count + 1
  else failed = true; io.stderr:write("FAIL " .. t.name .. ": " .. tostring(err) .. "\n") end
end
if failed then os.exit(1) end
print("ok " .. count .. " tests")
