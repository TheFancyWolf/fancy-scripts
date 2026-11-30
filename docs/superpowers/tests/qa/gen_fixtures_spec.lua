-- Plain-Lua tests of the fixture generator. Run from the repo root: lua docs/superpowers/tests/qa/gen_fixtures_spec.lua
package.path = "docs/superpowers/tests/qa/?.lua;docs/superpowers/tests/qa/lib/?.lua;_lib/?.lua;" .. package.path

local G = require("gen_fixtures")
local P = require("probe")(nil)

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

local function read_file(path)
  local f = assert(io.open(path, "rb"))
  local s = f:read("a"); f:close()
  return s
end

--- A fresh empty folder under the system temp folder (removed when the spec ends: one build is about 60 MB).
local temp_dirs = {}
local function temp_dir(tag)
  local base = os.tmpname()
  os.remove(base)
  local dir = base .. "_" .. tag
  assert(os.execute('mkdir -p "' .. dir .. '"'))
  temp_dirs[#temp_dirs + 1] = dir
  return dir
end

--- The fields of a canonical 44-byte PCM WAV header.
local function header(bytes)
  local riff, size, wave, fmt, fmt_len, format, channels, rate, byte_rate, align, bits, data, data_len =
    string.unpack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", bytes)
  return { riff = riff, size = size, wave = wave, fmt = fmt, fmt_len = fmt_len, format = format, channels = channels,
           rate = rate, byte_rate = byte_rate, align = align, bits = bits, data = data, data_len = data_len }
end

test("wav_header_roundtrip", function()
  local dir = temp_dir("hdr")
  local samples = {}
  for i = 1, 480 do samples[i] = math.sin(i / 10) * 0.5 end
  G.write_wav(dir .. "/a.wav", samples, 48000, 1, 16)
  local bytes = read_file(dir .. "/a.wav")
  local h = header(bytes)
  eq(h.riff, "RIFF"); eq(h.wave, "WAVE"); eq(h.fmt, "fmt "); eq(h.data, "data")
  eq(h.fmt_len, 16); eq(h.format, 1, "PCM")
  eq(h.rate, 48000); eq(h.channels, 1); eq(h.bits, 16)
  eq(h.byte_rate, 96000); eq(h.align, 2)
  eq(h.data_len, 960); eq(#bytes, 44 + 960); eq(h.size, #bytes - 8)
  -- the samples themselves: 16-bit little-endian, rounded
  local first = string.unpack("<i2", bytes, 45)
  eq(first, math.floor(samples[1] * 32767 + 0.5))
  -- a value past full scale is clamped, not wrapped
  G.write_wav(dir .. "/c.wav", { 2.0, -2.0 }, 48000, 1, 16)
  local c = read_file(dir .. "/c.wav")
  eq(string.unpack("<i2", c, 45), 32767); eq(string.unpack("<i2", c, 47), -32767)
end)

test("steady_is_220hz", function()
  local samples = G.voice(function() return 220 end, 1, 48000)
  eq(#samples, 48000)
  near(P.zero_cross_hz(samples, 48000), 220, 0.5)
  eq(samples[1], 0, "starts from silence (10 ms fade)")
  local peak = 0
  for i = 1, #samples do peak = math.max(peak, math.abs(samples[i])) end
  eq(peak > 0.3 and peak < 0.95, true, "a healthy level, not clipped: " .. peak)
  -- nil = silence, with a fade at every on and off
  local gap = G.voice(function(t) if t < 0.2 or t >= 0.3 then return 220 end return nil end, 0.5, 48000)
  eq(gap[math.floor(0.25 * 48000)], 0, "silent inside the gap")
  eq(math.abs(gap[math.floor(0.2 * 48000)]) < 0.02, true, "faded out at the gap's start")
end)

test("detuned_truth_is_in_cents", function()
  local dir = temp_dir("truth")
  local truth = G.build_all(dir, { "detuned_Cmaj", "scale_Cmaj", "glide_A3_E4", "vibrato_A3" })
  local seg = truth["detuned_Cmaj.wav"].segments
  eq(#seg, 8)
  near(seg[1].hz, 261.6256 * 2 ^ (30 / 1200), 1e-3)
  near(seg[2].hz, 293.6648 * 2 ^ (-40 / 1200), 1e-3)
  near(seg[1].t0, 0, 1e-9); near(seg[1].t1, 0.5, 1e-9); near(seg[2].t0, 0.6, 1e-9)
  eq(truth["detuned_Cmaj.wav"].sr, 48000)
  near(truth["scale_Cmaj.wav"].segments[8].hz, 523.2511, 1e-3)
  local glide = truth["glide_A3_E4.wav"].segments
  eq(#glide, 3); near(glide[2].hz, 220, 1e-9); near(glide[2].hz1, 329.6276, 1e-3); eq(glide[1].hz1, nil)
  local vib = truth["vibrato_A3.wav"].segments[1].vib
  eq(vib.rate, 5.5); eq(vib.cents, 50)
  -- truth.json is written beside the files and reads back
  local JSON = require("json")
  local back = JSON.decode(read_file(dir .. "/truth.json"))
  near(back["detuned_Cmaj.wav"].segments[1].hz, seg[1].hz, 1e-6)
end)

test("build_all_is_deterministic", function()
  local a, b = temp_dir("a"), temp_dir("b")
  local truth = G.build_all(a)
  G.build_all(b)
  local n = 0
  for _, name in ipairs(G.FILES) do
    n = n + 1
    eq(read_file(a .. "/" .. name .. ".wav") == read_file(b .. "/" .. name .. ".wav"), true, name .. " differs between builds")
    eq(truth[name .. ".wav"] ~= nil, true, name .. " has truth")
  end
  eq(n, 17)
  eq(read_file(a .. "/truth.json") == read_file(b .. "/truth.json"), true, "truth.json differs")
  -- noise is not silence, and silence is
  local noise = read_file(a .. "/noise.wav")
  eq(noise:sub(45, 244) ~= string.rep("\0", 200), true)
  eq(read_file(a .. "/silence.wav"):sub(45) == string.rep("\0", 3 * 48000 * 2), true)
  -- the long file is ten minutes
  eq(header(read_file(a .. "/long_10min.wav"):sub(1, 44)).data_len, 600 * 48000 * 2)
  eq(#truth["long_10min.wav"].segments, 8 * 125)
end)

test("stereo_and_24bit_headers", function()
  local dir = temp_dir("fmt")
  G.build_all(dir, { "steady_A3_stereo", "steady_A3_24bit", "steady_A3_44k", "steady_A3_96k" })
  local s = header(read_file(dir .. "/steady_A3_stereo.wav"))
  eq(s.channels, 2); eq(s.bits, 16); eq(s.align, 4); eq(s.data_len, 3 * 48000 * 4)
  local b = header(read_file(dir .. "/steady_A3_24bit.wav"))
  eq(b.channels, 1); eq(b.bits, 24); eq(b.align, 3); eq(b.data_len, 3 * 48000 * 3)
  eq(header(read_file(dir .. "/steady_A3_44k.wav")).rate, 44100)
  eq(header(read_file(dir .. "/steady_A3_96k.wav")).rate, 96000)
  -- both stereo channels hold the same sample
  local bytes = read_file(dir .. "/steady_A3_stereo.wav")
  local l, r = string.unpack("<i2i2", bytes, 45 + 4 * 1000)
  eq(l, r); eq(l ~= 0, true)
end)

local failed = false
for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if ok then count = count + 1
  else failed = true; io.stderr:write("FAIL " .. t.name .. ": " .. tostring(err) .. "\n") end
end
for _, dir in ipairs(temp_dirs) do os.execute('rm -rf "' .. dir .. '"') end
if failed then os.exit(1) end
print("ok " .. count .. " tests")
