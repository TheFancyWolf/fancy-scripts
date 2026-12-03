-- QA fixture generator: WAV files with a known pitch, and truth.json beside them.
-- Pure Lua 5.4, no REAPER. Test material only: the files are analysed by the real script in real REAPER.
--   lua docs/superpowers/tests/qa/gen_fixtures.lua <dir>

local G = {}

local SR = 48000
local FADE_S = 0.010
local LEVEL = 0.3            -- the harmonic sum peaks near 1.85, so the wave peaks near 0.56
local HARMONICS = 8

-- C major, C4 to C5 (equal temperament, A4 = 440)
local C_MAJOR = { 261.6256, 293.6648, 329.6276, 349.2282, 391.9954, 440.0, 493.8833, 523.2511 }
local DETUNE_CENTS = { 30, -40, 20, -25, 45, -15, 35, -30 }
local NOTE_S, GAP_S = 0.5, 0.1
local E4 = 329.6276

--- Every file build_all writes, in order (without ".wav").
G.FILES = {
  "steady_A3", "scale_Cmaj", "detuned_Cmaj", "glide_A3_E4", "vibrato_A3", "octave_jump", "low_E2", "high_C6",
  "quiet", "clipped", "silence", "noise", "steady_A3_44k", "steady_A3_96k", "steady_A3_stereo", "steady_A3_24bit",
  "long_10min", "high_D6", "high_Gs5_3rd", "mid_E4_3rd", "high_B5_upper", "mid_D4_3rd", "high_E6", "high_G6",
}

-------------------------------------------------------------------------------
-- 1. THE VOICE
-------------------------------------------------------------------------------

--- A voice-like wave: harmonics 1 to 8 at amplitude 1/k (those below Nyquist), phase-continuous across pitch
--- changes. hz_fn(t) -> Hz, or nil for silence. amps (optional): the amplitude of harmonic k at amps[k] instead
--- (harmonics past #amps are left out). Every on and off has a 10 ms fade, the file's two ends included.
--- Returns an array of samples in -1..1 (peak about 0.56).
function G.voice(hz_fn, dur_s, sr, amps)
  local n = math.floor(dur_s * sr + 0.5)
  local hz = {}
  for i = 1, n do hz[i] = hz_fn((i - 1) / sr) or false end
  -- gain: how far the sample is from the nearest silent sample (or file end), over the fade length
  local fade_n = math.max(1, math.floor(FADE_S * sr + 0.5))
  local dist = {}
  local run = 0
  for i = 1, n do
    if hz[i] then run = run + 1 else run = 0 end
    dist[i] = run - 1          -- the first voiced sample is 0 away: it starts from silence
  end
  run = 0
  for i = n, 1, -1 do
    if hz[i] then run = run + 1 else run = 0 end
    if run - 1 < dist[i] then dist[i] = run - 1 end
  end
  local out = {}
  local phase = 0
  local two_pi = 2 * math.pi
  local nyquist = sr / 2
  for i = 1, n do
    local f = hz[i]
    if f then
      local v = 0
      for k = 1, amps and #amps or HARMONICS do
        if k * f < nyquist then v = v + math.sin(k * phase) * (amps and amps[k] or 1 / k) end
      end
      local gain = dist[i] >= fade_n and 1 or dist[i] / fade_n
      out[i] = LEVEL * gain * v
      phase = phase + two_pi * f / sr
      if phase > two_pi then phase = phase - two_pi end
    else
      out[i] = 0
    end
  end
  return out
end

-------------------------------------------------------------------------------
-- 2. WAV WRITER
-------------------------------------------------------------------------------

--- Writes a canonical PCM WAV: `samples` (mono, -1..1) on every one of `channels`, `bits` 16 or 24, the sample data
--- written `repeats` times (default 1). Values past full scale are clamped.
function G.write_wav(path, samples, sr, channels, bits, repeats)
  channels, bits, repeats = channels or 1, bits or 16, repeats or 1
  assert(bits == 16 or bits == 24, "bits: 16 or 24")
  local fmt = bits == 16 and "<i2" or "<i3"
  local full = bits == 16 and 32767 or 8388607
  local parts = {}
  for i = 1, #samples do
    local v = samples[i]
    if v > 1 then v = 1 elseif v < -1 then v = -1 end
    local one = string.pack(fmt, math.floor(v * full + 0.5))
    parts[i] = channels == 1 and one or string.rep(one, channels)
  end
  local body = table.concat(parts)
  local align = channels * bits // 8
  local data_len = #body * repeats
  local f = assert(io.open(path, "wb"))
  f:write(string.pack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", "RIFF", 36 + data_len, "WAVE", "fmt ", 16, 1, channels, sr,
    sr * align, align, bits, "data", data_len))
  for _ = 1, repeats do f:write(body) end
  f:close()
end

-------------------------------------------------------------------------------
-- 3. THE FILES
-------------------------------------------------------------------------------

--- Notes of NOTE_S with gaps of GAP_S: the hz function, the truth segments (offset by t_off) and the length.
local function note_row(hz_list, t_off)
  local step = NOTE_S + GAP_S
  local segments = {}
  for i, hz in ipairs(hz_list) do
    local t0 = (i - 1) * step
    segments[i] = { t0 = t_off + t0, t1 = t_off + t0 + NOTE_S, hz = hz }
  end
  local function hz_fn(t)
    local i = math.floor(t / step)
    if i < #hz_list and t - i * step < NOTE_S then return hz_list[i + 1] end
    return nil
  end
  return hz_fn, segments, #hz_list * step
end

local function steady(hz, dur) return function() return hz end, { { t0 = 0, t1 = dur, hz = hz } }, dur end

--- Seeded white noise (its own generator: the same bytes on every build).
local function noise(dur_s, sr)
  local state = 0x2545F4914F6CDD1D
  local out = {}
  for i = 1, math.floor(dur_s * sr + 0.5) do
    state = state * 6364136223846793005 + 1442695040888963407
    out[i] = LEVEL * ((((state >> 33) & 0x7fffffff) / 0x40000000) - 1)
  end
  return out
end

--- name -> function() returning { samples, sr, channels, bits, repeats, segments }
local BUILD = {}

local function add(name, make) BUILD[name] = make end

local function voiced(hz_fn, segments, dur, sr, amps)
  return { samples = G.voice(hz_fn, dur, sr or SR, amps), sr = sr or SR, segments = segments }
end

add("steady_A3", function() return voiced(steady(220, 3)) end)
add("scale_Cmaj", function() return voiced(note_row(C_MAJOR, 0)) end)
add("detuned_Cmaj", function()
  local hz = {}
  for i, f in ipairs(C_MAJOR) do hz[i] = f * 2 ^ (DETUNE_CENTS[i] / 1200) end
  return voiced(note_row(hz, 0))
end)
add("glide_A3_E4", function()
  local function hz_fn(t)
    if t < 1 then return 220 end
    if t < 2 then return 220 * (E4 / 220) ^ (t - 1) end   -- a straight line in semitones
    return E4
  end
  return voiced(hz_fn, { { t0 = 0, t1 = 1, hz = 220 }, { t0 = 1, t1 = 2, hz = 220, hz1 = E4 }, { t0 = 2, t1 = 3, hz = E4 } }, 3)
end)
add("vibrato_A3", function()
  local rate, cents = 5.5, 50
  local function hz_fn(t) return 220 * 2 ^ (cents * math.sin(2 * math.pi * rate * t) / 1200) end
  return voiced(hz_fn, { { t0 = 0, t1 = 3, hz = 220, vib = { rate = rate, cents = cents } } }, 3)
end)
add("octave_jump", function()
  local function hz_fn(t) if t >= 1 and t < 2 then return 220 end return 110 end
  return voiced(hz_fn, { { t0 = 0, t1 = 1, hz = 110 }, { t0 = 1, t1 = 2, hz = 220 }, { t0 = 2, t1 = 3, hz = 110 } }, 3)
end)
add("low_E2", function() return voiced(steady(82.41, 3)) end)
add("high_C6", function() return voiced(steady(1046.5, 3)) end)
-- WEB-63: the range scan read a held D6 as G4 (its quick listen matched three periods best)
add("high_D6", function() return voiced(steady(1174.66, 3)) end)
-- WEB-65: notes with strong overtones the detector read an octave or more down, judging dips at whole samples: the
-- range scan's second read (G#5, B5), its quick read (E4), the analysis at 48 kHz (B5)
local function with_overtones(hz, amps)
  return function()
    local hz_fn, segments, dur = steady(hz, 3)
    return voiced(hz_fn, segments, dur, nil, amps)
  end
end
add("high_Gs5_3rd", with_overtones(830.61, { 1, 0.2, 1.2 }))
add("mid_E4_3rd", with_overtones(329.63, { 1, 0.2, 1.2 }))
add("high_B5_upper", with_overtones(987.77, { 0.5, 0.5, 0.5, 0.5, 0.5, 0.5 }))
-- WEB-66: the quick read heard D4 to F4 with a strong 3rd overtone an octave down (fixed by WEB-65)
add("mid_D4_3rd", with_overtones(293.66, { 1, 0.2, 1.2 }))
-- WEB-67: the range scan's second read stopped at 1200 Hz, so every note from E6 up was heard an octave down
add("high_E6", function() return voiced(steady(1318.51, 3)) end)
add("high_G6", function() return voiced(steady(1567.98, 3)) end)
add("quiet", function()
  local f = voiced(steady(220, 3))
  local peak = 0
  for i = 1, #f.samples do peak = math.max(peak, math.abs(f.samples[i])) end
  local gain = 10 ^ (-50 / 20) / peak   -- peaks at -50 dBFS
  for i = 1, #f.samples do f.samples[i] = f.samples[i] * gain end
  return f
end)
add("clipped", function()
  local f = voiced(steady(220, 3))
  for i = 1, #f.samples do f.samples[i] = f.samples[i] * 6 end   -- driven well past full scale; the writer clamps
  return f
end)
add("silence", function()
  local samples = {}
  for i = 1, 3 * SR do samples[i] = 0 end
  return { samples = samples, sr = SR, segments = {} }
end)
add("noise", function() return { samples = noise(3, SR), sr = SR, segments = {} } end)
add("steady_A3_44k", function()
  local hz_fn, segments, dur = steady(220, 3)
  return voiced(hz_fn, segments, dur, 44100)
end)
add("steady_A3_96k", function()
  local hz_fn, segments, dur = steady(220, 3)
  return voiced(hz_fn, segments, dur, 96000)
end)
add("steady_A3_stereo", function()
  local f = voiced(steady(220, 3)); f.channels = 2
  return f
end)
add("steady_A3_24bit", function()
  local f = voiced(steady(220, 3)); f.bits = 24
  return f
end)
add("long_10min", function()
  -- the scale (4.8 s) written 125 times = 600 s; the truth repeats with it
  local hz_fn, _, dur = note_row(C_MAJOR, 0)
  local f = { samples = G.voice(hz_fn, dur, SR), sr = SR, repeats = 125, segments = {} }
  for r = 0, f.repeats - 1 do
    local _, segments = note_row(C_MAJOR, r * dur)
    for _, s in ipairs(segments) do f.segments[#f.segments + 1] = s end
  end
  return f
end)

--- Writes the files named in `only` (default: all of G.FILES) into `dir`, and `dir`/truth.json.
--- Returns truth: truth["<name>.wav"] = { sr, channels, bits, seconds, segments = { { t0, t1, hz, hz1, vib } } }.
function G.build_all(dir, only)
  local JSON = require("json")
  local truth = {}
  for _, name in ipairs(only or G.FILES) do
    local f = assert(BUILD[name], "no fixture named " .. tostring(name))()
    local repeats = f.repeats or 1
    G.write_wav(dir .. "/" .. name .. ".wav", f.samples, f.sr, f.channels or 1, f.bits or 16, repeats)
    truth[name .. ".wav"] = { sr = f.sr, channels = f.channels or 1, bits = f.bits or 16,
                              seconds = #f.samples * repeats / f.sr, segments = f.segments }
  end
  local out = assert(io.open(dir .. "/truth.json", "wb"))
  out:write(JSON.encode(truth))
  out:close()
  return truth
end

-------------------------------------------------------------------------------
-- 4. COMMAND LINE
-------------------------------------------------------------------------------

-- Run as a program (arg[0] is this file; when require()d it is the caller, and in REAPER there is no arg)
if arg and arg[0] and arg[0]:match("gen_fixtures%.lua$") then
  local here = arg[0]:match("^(.*[/\\])") or "./"
  package.path = here .. "../../../../_lib/?.lua;" .. package.path
  local dir = arg[1]
  if not dir then
    io.stderr:write("usage: lua gen_fixtures.lua <dir>\n")
    os.exit(2)
  end
  local truth = G.build_all(dir)
  local n = 0
  for _ in pairs(truth) do n = n + 1 end
  print("wrote " .. n .. " files and truth.json to " .. dir)
end

return G
