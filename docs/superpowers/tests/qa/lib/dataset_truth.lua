-- Dataset truth: reads the annotations of the singing datasets in ~/.fancy-scripts-fixtures/ (vocadito,
-- Annotated-VocalSet) and scores an analysis against them. Pure Lua 5.4: nothing here touches REAPER, so it is
-- tested outside it (dataset_truth_spec.lua). The suite suites/25_dataset_truth.lua runs it in REAPER.
--
-- Pitches are MIDI numbers with fractions (69 = A4 = 440 Hz). Times are seconds from the start of the file (the
-- suite puts each file at the start of its own item, so these are item seconds too).

local D = {}

D.FLOOR_HZ = 93.8          -- the detector's known low limit at block 1024 (deferred): reported apart
D.FLOOR_MIDI = 69 + 12 * math.log(D.FLOOR_HZ / 440, 2)
D.FRAME_TOL_S = 0.02       -- a truth frame is compared with the detector frame nearest in time, if this close
D.RPA_CENTS = 50           -- "raw pitch accuracy": within 50 cents
D.OCTAVE_TOL_CENTS = 100   -- an error within 100 cents of 12 or 24 semitones is an octave error
D.EDGE_S = 0.050           -- note edges: within 50 ms
D.AGREE_CENTS = 50         -- vocadito: two annotators agree on a note within 50 cents
D.AGREE_OVERLAP = 0.75     -- ... and overlap over 75 % of the longer of the two notes (one split in two is not agreed)
D.CONFIDENT_S = 0.150      -- fry: a detected note at least this long counts as a confident note

function D.hz_to_midi(hz) return 69 + 12 * math.log(hz / 440, 2) end

-------------------------------------------------------------------------------
-- 1. READING THE ANNOTATIONS
-------------------------------------------------------------------------------

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

--- The fields of one CSV line (no quoting in these files), each trimmed.
local function fields(line)
  local list = {}
  for f in (line .. ","):gmatch("([^,]*),") do list[#list + 1] = trim(f) end
  return list
end
D.fields = fields

local function lines(text)
  local list = {}
  for line in (text or ""):gmatch("[^\r\n]+") do
    if line:match("%S") then list[#list + 1] = line end
  end
  return list
end

--- Frame-wise f0: a list of { t, hz } (hz 0 = no pitch). time_col and hz_col are 1-based; rows whose time does not
--- read as a number (a header) are left out.
local function f0_frames(text, time_col, hz_col)
  local out = {}
  for _, line in ipairs(lines(text)) do
    local f = fields(line)
    local t, hz = tonumber(f[time_col]), tonumber(f[hz_col])
    if t and hz then out[#out + 1] = { t = t, hz = hz } end
  end
  return out
end

--- vocadito Annotations/F0/vocadito_N_f0.csv: "time_s,f0_hz", no header.
function D.vocadito_f0(text) return f0_frames(text, 1, 2) end

--- vocadito Annotations/Notes/vocadito_N_notesA1.csv: "start_s,pitch_hz,duration_s", no header.
--- A list of notes { t0, t1, midi }, sorted by start.
function D.vocadito_notes(text)
  local out = {}
  for _, line in ipairs(lines(text)) do
    local f = fields(line)
    local t0, hz, dur = tonumber(f[1]), tonumber(f[2]), tonumber(f[3])
    if t0 and hz and hz > 0 and dur and dur > 0 then
      out[#out + 1] = { t0 = t0, t1 = t0 + dur, midi = D.hz_to_midi(hz) }
    end
  end
  table.sort(out, function(a, b) return a.t0 < b.t0 end)
  return out
end

--- Annotated-VocalSet "raw N/csv/<technique>/<file>.csv": a header row, then
--- "Time (second), F0, Amplitude, Onset, Offset, Transition" padded with spaces.
function D.vocalset_f0(text) return f0_frames(text, 1, 2) end

--- Annotated-VocalSet "extended N/without file header/<technique>/<file>.csv": a header row, then one segment per
--- row (Sequence, Start, End, Duration, Type, Average F0, ..., Average F0 in range of STD (11), ..., Ground Truth
--- MIDI code (15), ...). Returns the Sound segments as notes { t0, t1, midi, score_midi, early, late }: midi is what
--- was sung (column 11, else column 6), score_midi the sheet music's note; early / late widen the edges over an
--- adjacent Transition segment (an edge anywhere in a transition is on time).
function D.vocalset_notes(text)
  local segs = {}
  for _, line in ipairs(lines(text)) do
    local f = fields(line)
    local t0, t1 = tonumber(f[2]), tonumber(f[3])
    if t0 and t1 and f[5] and f[5] ~= "" then
      segs[#segs + 1] = { t0 = t0, t1 = t1, kind = f[5], f0 = tonumber(f[11]) or tonumber(f[6]),
                          score = tonumber(f[15]) }
    end
  end
  local out = {}
  for i, s in ipairs(segs) do
    if s.kind == "Sound" and s.f0 and s.f0 > 0 then
      local prev, nxt = segs[i - 1], segs[i + 1]
      out[#out + 1] = { t0 = s.t0, t1 = s.t1, midi = D.hz_to_midi(s.f0), score_midi = s.score,
        early = (prev and prev.kind == "Transition") and prev.t0 or s.t0,
        late = (nxt and nxt.kind == "Transition") and nxt.t1 or s.t1 }
    end
  end
  return out
end

local function overlap(a0, a1, b0, b1) return math.max(0, math.min(a1, b1) - math.max(a0, b0)) end

--- vocadito's two annotators: the notes of `a` that `b` agrees with (the note of `b` overlapping it most covers
--- D.AGREE_OVERLAP of the longer of the two, and their pitches are within D.AGREE_CENTS). Pitch: the mean of the two.
--- Returns agreed (list of notes) and disputed (the notes of a and b not in an agreed pair), for scoring "extra".
function D.agreed_notes(a, b)
  local agreed, disputed, used = {}, {}, {}
  for _, n in ipairs(a) do
    local best, best_ov = nil, 0
    for j, m in ipairs(b) do
      local ov = overlap(n.t0, n.t1, m.t0, m.t1)
      if ov > best_ov then best, best_ov = j, ov end
    end
    local m = best and b[best]
    if m and not used[best] and best_ov >= D.AGREE_OVERLAP * math.max(n.t1 - n.t0, m.t1 - m.t0)
        and math.abs(n.midi - m.midi) * 100 <= D.AGREE_CENTS then
      used[best] = true
      agreed[#agreed + 1] = { t0 = n.t0, t1 = n.t1, midi = (n.midi + m.midi) / 2, early = n.t0, late = n.t1 }
    else
      disputed[#disputed + 1] = n
    end
  end
  for j, m in ipairs(b) do
    if not used[j] then disputed[#disputed + 1] = m end
  end
  return agreed, disputed
end

-------------------------------------------------------------------------------
-- 2. SCORING
-------------------------------------------------------------------------------

local function percentile(list, p)
  if #list == 0 then return nil end
  local s = {}
  for i, v in ipairs(list) do s[i] = v end
  table.sort(s)
  local idx = math.max(1, math.min(#s, math.ceil(p * #s)))
  return s[idx]
end
D.percentile = percentile

--- Is a pitch error (cents) an octave error: within D.OCTAVE_TOL_CENTS of 12 or 24 semitones, either way?
function D.is_octave(cents)
  local a = math.abs(cents)
  return math.abs(a - 1200) <= D.OCTAVE_TOL_CENTS or math.abs(a - 2400) <= D.OCTAVE_TOL_CENTS
end

--- The detector frame nearest to time t in `frames` (sorted by time), from index hint on; returns it and its index.
local function nearest(frames, t, hint)
  local i = hint
  while i < #frames and frames[i + 1].time <= t do i = i + 1 end
  local best = frames[i]
  if frames[i + 1] and math.abs(frames[i + 1].time - t) < math.abs(best.time - t) then best = frames[i + 1] end
  return best, i
end

--- Truth frames against the detector's frames ({ time, note } with note nil where no pitch was read).
--- Truth frames under the floor are counted apart (floor_frames, floor_read). Returns a table of counts:
---   voiced (truth frames with a pitch above the floor), compared (of those, with a detector pitch),
---   missed (voiced, no detector pitch), rpa (share of voiced within D.RPA_CENTS), octave (frames),
---   median_cents / p95_cents (absolute error of the compared frames that are not octave errors),
---   unvoiced, false_voiced (truth says no pitch, the detector read one), floor_frames, floor_read.
function D.score_frames(truth, frames)
  local r = { voiced = 0, compared = 0, missed = 0, within = 0, octave = 0, unvoiced = 0, false_voiced = 0,
              floor_frames = 0, floor_read = 0 }
  local errs = {}
  if #frames == 0 then return r end
  local hint = 1
  for _, tf in ipairs(truth) do
    local df
    df, hint = nearest(frames, tf.t, hint)
    if df and math.abs(df.time - tf.t) <= D.FRAME_TOL_S then
      if tf.hz <= 0 then
        r.unvoiced = r.unvoiced + 1
        if df.note then r.false_voiced = r.false_voiced + 1 end
      elseif tf.hz < D.FLOOR_HZ then
        r.floor_frames = r.floor_frames + 1
        if df.note then r.floor_read = r.floor_read + 1 end
      else
        r.voiced = r.voiced + 1
        if not df.note then
          r.missed = r.missed + 1
        else
          r.compared = r.compared + 1
          local c = (df.note - D.hz_to_midi(tf.hz)) * 100
          if math.abs(c) <= D.RPA_CENTS then r.within = r.within + 1 end
          if D.is_octave(c) then r.octave = r.octave + 1 else errs[#errs + 1] = math.abs(c) end
        end
      end
    end
  end
  r.rpa = r.voiced > 0 and r.within / r.voiced or nil
  r.median_cents = percentile(errs, 0.5)
  r.p95_cents = percentile(errs, 0.95)
  return r
end

--- Do a detected note d ({ start_time, end_time }) and a truth note n ({ t0, t1 }) belong together? Yes when their
--- overlap covers half of d, or a quarter of n.
local function linked(d, n)
  local ov = overlap(d.start_time, d.end_time, n.t0, n.t1)
  return ov > 0 and (ov >= 0.5 * (d.end_time - d.start_time) or ov >= 0.25 * (n.t1 - n.t0))
end

--- Distance from t to the interval [a, b] (0 inside).
local function off_interval(t, a, b)
  if t < a then return a - t end
  if t > b then return t - b end
  return 0
end

--- Truth notes against detected notes ({ start_time, end_time, avg_note }). `others`: truth notes that are not
--- scored (vocadito's disputed ones), only kept from counting a detected note over them as extra.
--- Truth notes under the floor are counted apart (floor_notes) and not scored. Returns:
---   truth (scored truth notes), missed, split (one truth note, two or more detected), merged (one detected note
---   over two or more truth notes), extra (a detected note over no truth note), matched (one to one),
---   octave (matched notes an octave off), median_cents / p95_cents (matched, not octave), worst (list of the
---   worst matched notes "t0:cents"), onset_ok / offset_ok (share of matched within D.EDGE_S), median_onset_ms,
---   median_offset_ms, floor_notes, detected (detected notes).
function D.score_notes(truth, detected, others)
  local r = { truth = 0, missed = 0, split = 0, merged = 0, extra = 0, matched = 0, octave = 0, floor_notes = 0,
              detected = #detected }
  local scored = {}
  for _, n in ipairs(truth) do
    if n.midi < D.FLOOR_MIDI then r.floor_notes = r.floor_notes + 1 else scored[#scored + 1] = n end
  end
  r.truth = #scored
  local links_of_d = {}
  for i = 1, #detected do links_of_d[i] = {} end
  local links_of_n = {}
  for j, n in ipairs(scored) do
    links_of_n[j] = {}
    for i, d in ipairs(detected) do
      if linked(d, n) then
        links_of_n[j][#links_of_n[j] + 1] = i
        links_of_d[i][#links_of_d[i] + 1] = j
      end
    end
  end
  for i, d in ipairs(detected) do
    if #links_of_d[i] >= 2 then r.merged = r.merged + 1 end
    if #links_of_d[i] == 0 then
      local over_other = false
      for _, n in ipairs(truth) do   -- floor notes are truth too
        if linked(d, n) then over_other = true break end
      end
      for _, n in ipairs(others or {}) do
        if not over_other and linked(d, n) then over_other = true end
      end
      if not over_other then r.extra = r.extra + 1 end
    end
  end
  local errs, onsets, offsets, worst = {}, {}, {}, {}
  local on_ok, off_ok = 0, 0
  for j, n in ipairs(scored) do
    local l = links_of_n[j]
    if #l == 0 then
      r.missed = r.missed + 1
    elseif #l >= 2 then
      r.split = r.split + 1
    elseif #links_of_d[l[1]] == 1 then
      local d = detected[l[1]]
      r.matched = r.matched + 1
      local c = (d.avg_note - n.midi) * 100
      if D.is_octave(c) then r.octave = r.octave + 1 else errs[#errs + 1] = math.abs(c) end
      worst[#worst + 1] = { t0 = n.t0, c = c }
      local on = off_interval(d.start_time, n.early or n.t0, n.t0)
      local off = off_interval(d.end_time, n.t1, n.late or n.t1)
      onsets[#onsets + 1], offsets[#offsets + 1] = on, off
      if on <= D.EDGE_S then on_ok = on_ok + 1 end
      if off <= D.EDGE_S then off_ok = off_ok + 1 end
    end
  end
  r.median_cents = percentile(errs, 0.5)
  r.p95_cents = percentile(errs, 0.95)
  r.onset_ok = r.matched > 0 and on_ok / r.matched or nil
  r.offset_ok = r.matched > 0 and off_ok / r.matched or nil
  r.median_onset_ms = onsets[1] and percentile(onsets, 0.5) * 1000 or nil
  r.median_offset_ms = offsets[1] and percentile(offsets, 0.5) * 1000 or nil
  table.sort(worst, function(a, b) return math.abs(a.c) > math.abs(b.c) end)
  local list = {}
  for k = 1, math.min(3, #worst) do list[k] = string.format("%.2fs:%+.0fc", worst[k].t0, worst[k].c) end
  r.worst = table.concat(list, " ")
  return r
end

--- Fry (no truth): how much the detector heard. voiced_share = frames with a pitch / all frames; confident = detected
--- notes at least D.CONFIDENT_S long.
function D.score_fry(frames, detected)
  local voiced = 0
  for _, f in ipairs(frames) do
    if f.note then voiced = voiced + 1 end
  end
  local confident = 0
  for _, d in ipairs(detected) do
    if d.end_time - d.start_time >= D.CONFIDENT_S then confident = confident + 1 end
  end
  return { frames = #frames, voiced_share = #frames > 0 and voiced / #frames or 0, notes = #detected,
           confident = confident }
end

--- One line of text for a results note: the keys of `r` in `order`, numbers rounded.
function D.line(r, order)
  local parts = {}
  for _, k in ipairs(order) do
    local v = r[k]
    if type(v) == "number" then
      if math.type(v) == "float" then
        v = (math.abs(v) < 1 and v ~= 0) and string.format("%.3f", v) or string.format("%.1f", v)
      end
    end
    parts[#parts + 1] = k .. "=" .. tostring(v)
  end
  return table.concat(parts, " ")
end

return D
