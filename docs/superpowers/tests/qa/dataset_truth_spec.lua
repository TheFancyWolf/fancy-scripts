-- Plain-Lua tests of lib/dataset_truth.lua (annotation readers and scoring). Run from the repo root:
--   lua docs/superpowers/tests/qa/dataset_truth_spec.lua
-- The annotation lines below are copied from the real files (2026-12-03): vocadito_1_f0.csv,
-- vocadito_1_notesA1/A2.csv, Annotated-VocalSet raw 1 and extended 1 of belt/f1_arpeggios_belt_c_a.csv.
package.path = "docs/superpowers/tests/qa/lib/?.lua;" .. package.path

local D = require("dataset_truth")

local tests, count = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(a, b, msg)
  if a ~= b then error((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end
end

local function near(a, b, tol, msg)
  if type(a) ~= "number" or math.abs(a - b) > tol then
    error((msg or "near") .. ": expected " .. tostring(b) .. " +/- " .. tostring(tol) .. ", got " .. tostring(a), 2)
  end
end

local VOCADITO_F0 = "0.0,0.0\n0.6907936507936508,139.775\n0.6965986394557824,140.726\n"
local VOCADITO_A1 = "0.661768707,143.742,0.290249433\n1.010068027,158.441,0.301859410\n"
local VOCADITO_A2 = "0.661768707,143.742,0.290249433\n1.010068027,158.441,0.143673469\n1.153741497,157.932,0.158185941\n"
local VOCALSET_RAW = table.concat({
  "  Time (second),             F0,      Amplitude, Onset,Offset,   Transition",
  "        1.01007,      264.66551,         .17633,      ,  True,             ",
  "        1.02168,      267.74077,         .08722,  True,      ,         True",
  "         .00000,         .00000,         .06801,  True,      ,             ",
}, "\r\n")
local VOCALSET_EXT = table.concat({
  "Sequence, Start time, End time, Duration, Type, Average F0, Median F0, Min F0, Max F0, Standard deviation F0, "
    .. "Average F0 in range of STD, Estimated MIDI code, Ground truth Note name, Ground Truth Frequency, Ground Truth "
    .. "MIDI code, Lyric, Ground Truth Note duration name, Ground Truth note duration, Interval to the previous note, "
    .. "Interval to the following note",
  "1,0,0.3483,0.3483,Rest,0,0,0,0,0,0,,,0,,,,,,,",
  "2,0.35991,1.01007,0.65016,Sound,263.25484,263.14115,252.71364,272.4208,5.634,263.254839122807,60.1074783265624,"
    .. "C4,261.63,60,a,Quarter_note,,,4,",
  "3,1.02168,1.20744,0.18576,Transition,305.88585,293.66477,267.74077,363.63814,28.0773,301.879059375,"
    .. "62.4776059234075,,0,,,,,,,",
  "4,1.21905,1.88082,0.66177,Sound,336.71288,337.33224,325.84146,343.2287,4.7101,335.316879454546,64.2962590172313,"
    .. "E4,329.63,64,a,Quarter_note,,-4,3,",
}, "\n")

test("vocadito f0 frames", function()
  local f = D.vocadito_f0(VOCADITO_F0)
  eq(#f, 3)
  eq(f[1].hz, 0.0)
  near(f[2].t, 0.69079, 1e-5)
  near(f[3].hz, 140.726, 1e-9)
end)

test("vocadito notes: start, end, pitch in MIDI", function()
  local n = D.vocadito_notes(VOCADITO_A1)
  eq(#n, 2)
  near(n[1].t1, 0.661768707 + 0.290249433, 1e-9)
  near(n[1].midi, D.hz_to_midi(143.742), 1e-9)
end)

test("vocadito annotators: a note one splits in two is disputed, not agreed", function()
  local agreed, disputed = D.agreed_notes(D.vocadito_notes(VOCADITO_A1), D.vocadito_notes(VOCADITO_A2))
  eq(#agreed, 1, "the first note both agree on")
  eq(#disputed, 3, "A1's long second note and A2's two halves of it")
end)

test("vocalset raw: padded fields, header and leading-dot numbers", function()
  local f = D.vocalset_f0(VOCALSET_RAW)
  eq(#f, 3, "header left out")
  near(f[1].t, 1.01007, 1e-9)
  near(f[1].hz, 264.66551, 1e-9)
  eq(f[3].t, 0.0)
  eq(f[3].hz, 0.0)
end)

test("vocalset extended: Sound segments only, sung pitch, edges widened over transitions", function()
  local n = D.vocalset_notes(VOCALSET_EXT)
  eq(#n, 2)
  near(n[1].midi, D.hz_to_midi(263.254839122807), 1e-9)
  eq(n[1].score_midi, 60)
  eq(n[1].late, 1.20744, "the first note may end anywhere in the transition after it")
  eq(n[2].early, 1.02168, "the second may start anywhere in it")
  eq(n[1].early, 0.35991, "a rest before: no widening")
end)

test("octave errors", function()
  eq(D.is_octave(1200), true)
  eq(D.is_octave(-1150), true)
  eq(D.is_octave(2390), true)
  eq(D.is_octave(700), false)
  eq(D.is_octave(30), false)
end)

local function frames(list)   -- { {time, note|false}, ... }
  local out = {}
  for i, v in ipairs(list) do out[i] = { time = v[1], note = v[2] or nil } end
  return out
end

test("frames: right, an octave off, missed, false voicing, under the floor", function()
  local a3 = 220
  local truth = { { t = 0.00, hz = 0 }, { t = 0.01, hz = a3 }, { t = 0.02, hz = a3 }, { t = 0.03, hz = a3 },
                  { t = 0.04, hz = 80 }, { t = 0.50, hz = a3 } }
  local det = frames({ { 0.00, 57 }, { 0.01, 57.1 }, { 0.02, 45 }, { 0.03, false }, { 0.04, 40 } })
  local r = D.score_frames(truth, det)
  eq(r.unvoiced, 1)
  eq(r.false_voiced, 1)
  eq(r.voiced, 3, "the 0.50 frame has no detector frame within 20 ms")
  eq(r.compared, 2)
  eq(r.missed, 1)
  eq(r.octave, 1)
  near(r.rpa, 1 / 3, 1e-9)
  near(r.median_cents, 10, 1e-6)
  eq(r.floor_frames, 1)
  eq(r.floor_read, 1)
end)

local function note(t0, t1, m) return { start_time = t0, end_time = t1, avg_note = m } end

test("notes: matched, missed, split, merged, extra, octave, edges", function()
  local truth = {
    { t0 = 0.0, t1 = 1.0, midi = 60 },   -- matched, 20 cents sharp, onset 30 ms late
    { t0 = 2.0, t1 = 3.0, midi = 62 },   -- split in two
    { t0 = 4.0, t1 = 4.5, midi = 64 },   -- merged with the next
    { t0 = 4.5, t1 = 5.0, midi = 65 },
    { t0 = 6.0, t1 = 7.0, midi = 67 },   -- missed
    { t0 = 8.0, t1 = 9.0, midi = 69 },   -- an octave down, offset 100 ms early
    { t0 = 10.0, t1 = 11.0, midi = 40 }, -- under the floor: not scored
  }
  local det = { note(0.03, 1.0, 60.2), note(2.0, 2.5, 62), note(2.5, 3.0, 62), note(4.0, 5.0, 64.5),
                note(8.0, 8.9, 57), note(12.0, 13.0, 70), note(10.0, 11.0, 52) }
  local r = D.score_notes(truth, det)
  eq(r.truth, 6)
  eq(r.floor_notes, 1)
  eq(r.matched, 2)
  eq(r.split, 1)
  eq(r.merged, 1)
  eq(r.missed, 1)
  eq(r.extra, 1, "the note at 12 s; the one over the floor note is not extra")
  eq(r.octave, 1)
  near(r.median_cents, 20, 1e-6)
  near(r.onset_ok, 1, 1e-9)
  near(r.offset_ok, 0.5, 1e-9)
end)

test("notes: an edge inside the widened transition is on time", function()
  local truth = { { t0 = 1.0, t1 = 2.0, midi = 60, early = 0.8, late = 2.3 } }
  local r = D.score_notes(truth, { note(0.85, 2.25, 60) })
  eq(r.matched, 1)
  near(r.median_onset_ms, 0, 1e-9)
  near(r.median_offset_ms, 0, 1e-9)
end)

test("notes over disputed truth are not extra", function()
  local r = D.score_notes({}, { note(1, 2, 60) }, { { t0 = 1, t1 = 2, midi = 60 } })
  eq(r.extra, 0)
end)

test("fry: voiced share and confident notes", function()
  local r = D.score_fry(frames({ { 0, 40 }, { 0.01, false }, { 0.02, 41 }, { 0.03, false } }),
    { note(0, 0.1, 40), note(1, 1.2, 41) })
  near(r.voiced_share, 0.5, 1e-9)
  eq(r.notes, 2)
  eq(r.confident, 1)
end)

test("line", function()
  eq(D.line({ a = 3, b = 0.12345, c = 12.34, d = "x" }, { "a", "b", "c", "d", "e" }), "a=3 b=0.123 c=12.3 d=x e=nil")
end)

for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if not ok then
    io.stderr:write("FAIL " .. t.name .. ": " .. tostring(err) .. "\n")
    os.exit(1)
  end
  count = count + 1
end
print(string.format("dataset_truth_spec: %d tests passed", count))
