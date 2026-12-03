-- Layer 2, Task 10: audio truth. (a) The detector against known pitches (synthetic files, truth.json; the user's
-- MIDI for their rendered items). (b) The corrected sound itself, read through a fresh take audio accessor (the
-- Pitch envelope active), and once through a real render.
-- Thresholds (spec 10, starting values): detected pitch 5 cents (median) on steady notes; corrected audio 10 cents
-- on the sustained part at Tighten 100; note edges 30 ms.
return function(QA)
  local H, S, P, Q, A, JSON = QA.H, QA.S, QA.P, QA.Q, QA.A, QA.JSON
  local K, state = S.K, S.state
  local SUITE = "audio_truth"
  local DETECT_CENTS, CORRECT_CENTS, EDGE_S = 5, 10, 0.030
  -- The detector is under test here, not the Auto range: a fixed wide range (the Auto range learned from the mixed
  -- QA Synth track left out A2 and read C6 an octave down, run l2-a). Block 1024 at 48 kHz puts the floor at 93.8 Hz
  -- (a known, deferred limit): low_E2 is recorded, not failed.
  local WIDE = { min_freq = 60, max_freq = 1200, threshold = 0.08, block_size = 1024, hop_size = 512, auto_range = false }
  local FLOOR_MIDI = 42.2   -- 93.8 Hz

  local truth = nil
  local function get_truth(t)
    if not truth then
      local text = P.read_file(Q.SYNTH .. "/truth.json")
      if not text then t.fail("no truth.json in " .. Q.SYNTH) end
      truth = JSON.decode(text)
    end
    return truth
  end

  --- The median detected note of the analysis frames inside [t0, t1] (item seconds), and how many frames had one.
  local function frames_median(data, t0, t1)
    local list = {}
    for _, f in ipairs(data.results or {}) do
      if f.note and f.time >= t0 and f.time <= t1 then list[#list + 1] = f.note end
    end
    return P.median(list), #list
  end

  local function round(x) return math.floor(x + 0.5) end

  --- Corrected-sound pitch: reads the take's audio between t0 and t1 with the envelope as it is, returns the median
  --- MIDI pitch over the middle 60 % and the samples read.
  local function heard(t, take, t0, t1)
    local samples, sr = P.read_audio(take, t0, t1)
    if not samples then t.fail("P.read_audio: " .. tostring(sr)) end
    local track = P.pitch_track(samples, sr)
    local d = (t1 - t0)
    local m = P.track_median(track, d * 0.2, d * 0.8)
    return m, samples, sr
  end

  -----------------------------------------------------------------------------
  -- (a) the detector against known pitches
  -----------------------------------------------------------------------------

  local PITCHED = { "steady_A3", "scale_Cmaj", "detuned_Cmaj", "glide_A3_E4", "vibrato_A3", "octave_jump",
                    "low_E2", "high_C6", "quiet", "clipped" }

  for _, name in ipairs(PITCHED) do
    H.case(SUITE, "detector_vs_truth_" .. name, function(t)
      t.timeout(240)
      if name == PITCHED[1] then Q.reopen(t) end
      local tr = get_truth(t)[name .. ".wav"]
      local take = A.analyze(t, name, WIDE)
      local data = t.ok(P.take_data(take), name .. " analysed")
      local worst, measured, missing = 0, {}, 0
      for i, seg in ipairs(tr.segments) do
        if not seg.hz1 then   -- held parts only (a glide's middle is not one pitch)
          local margin = math.min(0.1, (seg.t1 - seg.t0) * 0.2)
          local m, n = frames_median(data, seg.t0 + margin, seg.t1 - margin)
          if not m then
            missing = missing + 1
            measured[#measured + 1] = string.format("seg%d: no pitch (%d frames)", i, n)
          else
            local c = P.cents(m, P.hz_to_midi(seg.hz))
            measured[#measured + 1] = string.format("seg%d %.2fc", i, c)
            worst = math.max(worst, math.abs(c))
          end
        end
      end
      t.note("cents", table.concat(measured, " "))
      t.note("worst_cents", worst)
      t.note("notes", #data.notes)
      if name == "low_E2" and missing > 0 then
        t.skip("known limit, deferred: 82.4 Hz is under the 93.8 Hz floor (block 1024 at 48 kHz)")
      end
      t.eq(missing, 0, "every held part has a detected pitch")
      t.ok(worst <= DETECT_CENTS, string.format("median within %d cents of the truth (worst %.2f)", DETECT_CENTS, worst))
      if name:match("^steady") then
        local samples, sr = P.read_audio(take, 1.0, 2.0)
        local zc = P.zero_cross_hz(samples, sr)
        local c = P.cents(P.hz_to_midi(zc), P.hz_to_midi(tr.segments[1].hz))
        t.note("zero_cross_cents", c)
        t.ok(math.abs(c) <= DETECT_CENTS, "the independent zero-crossing count agrees with the truth")
      end
    end)
  end

  -- What a user gets by default: Vocal Range on Auto learns the range from the item's track. On the QA Synth track
  -- (many files of very different pitch) it read C6 an octave down and found no A2 (run l2-a). Pinned here; a
  -- finding for the user to rule on (F-7), not a detector fault.
  H.case(SUITE, "auto_range_reads_every_note_on_its_track", function(t)
    t.timeout(300)
    Q.reopen(t)
    local hi = A.analyze(t, "high_C6")
    local oj = A.analyze(t, "octave_jump")
    local d6 = A.analyze(t, "high_D6")
    local hi_notes, oj_notes, d6_notes = P.take_data(hi).notes, P.take_data(oj).notes, P.take_data(d6).notes
    local an = P.take_data(hi).analysis or {}
    t.note("auto_range_hz", tostring(an.min_freq) .. " to " .. tostring(an.max_freq))
    t.note("auto_notes", tostring(an.auto_lo_st) .. " to " .. tostring(an.auto_hi_st))
    t.note("high_C6", #hi_notes > 0 and string.format("%.2f", hi_notes[1].avg_note) or "no note")
    t.note("high_D6", #d6_notes > 0 and string.format("%.2f", d6_notes[1].avg_note) or "no note")
    local list = {}
    for i, n in ipairs(oj_notes) do list[i] = string.format("%.2f", n.avg_note) end
    t.note("octave_jump", table.concat(list, " "))
    t.ok(#hi_notes == 1 and math.abs(P.cents(hi_notes[1].avg_note, P.hz_to_midi(1046.5))) <= DETECT_CENTS,
      "C6 is read as C6 under the Auto range")
    -- WEB-63: the range scan heard a held D6 as G4, so the Auto range stopped under it
    -- (C6's margin reaches over D6, so the scan's own top note is what shows it)
    t.ok(type(an.auto_hi_st) == "number" and an.auto_hi_st >= 86, "the range scan hears the held D6 (MIDI 86)")
    t.ok(#d6_notes == 1 and math.abs(P.cents(d6_notes[1].avg_note, P.hz_to_midi(1174.66))) <= DETECT_CENTS,
      "D6 is read as D6 under the Auto range")
    t.eq(#oj_notes, 3, "the three notes of octave_jump (A2, A3, A2) are found under the Auto range")
  end)

  -- WEB-65: notes with strong overtones the range scan heard an octave or more down (G#5 and B5: its second read;
  -- E4: its quick read). Each alone on a track of its own, so the Auto range is learned from it only and the scan's
  -- notes show what it heard
  H.case(SUITE, "auto_range_hears_notes_with_strong_overtones", function(t)
    t.timeout(300)
    Q.reopen(t)
    local cases = { { file = "high_Gs5_3rd", midi = 80, hz = 830.61 }, { file = "mid_E4_3rd", midi = 64, hz = 329.63 },
      { file = "mid_D4_3rd", midi = 62, hz = 293.66 },
      { file = "high_B5_upper", midi = 83, hz = 987.77 } }
    H.main(function()
      for _, c in ipairs(cases) do
        local tr = Q.add_track(Q.QA_PREFIX .. "Temp " .. c.file)
        Q.add_item(tr, Q.SYNTH .. "/" .. c.file .. ".wav", "temp_" .. c.file, 0)
      end
      reaper.UpdateArrange()
    end)
    for _, c in ipairs(cases) do
      local take = A.analyze(t, "temp_" .. c.file)
      local data = P.take_data(take)
      local an, notes = data.analysis or {}, data.notes or {}
      t.note(c.file, tostring(an.auto_lo_st) .. " to " .. tostring(an.auto_hi_st) .. ", note "
        .. (#notes > 0 and string.format("%.2f", notes[1].avg_note) or "none"))
      t.ok(an.auto_lo_st == c.midi and an.auto_hi_st == c.midi,
        c.file .. ": the range scan hears MIDI " .. c.midi .. " only (heard " .. tostring(an.auto_lo_st) .. " to "
        .. tostring(an.auto_hi_st) .. ")")
      t.ok(#notes == 1 and math.abs(P.cents(notes[1].avg_note, P.hz_to_midi(c.hz))) <= DETECT_CENTS,
        c.file .. " is read at its pitch under the Auto range")
    end
  end)

  -- WEB-67: the range scan's second read searched only up to 1200 Hz and heard E6 and above an octave down, so the
  -- Auto range stopped under them. Each alone on a track of its own, as above
  H.case(SUITE, "auto_range_hears_e6_and_g6", function(t)
    t.timeout(300)
    Q.reopen(t)
    local cases = { { file = "high_E6", midi = 88, hz = 1318.51 }, { file = "high_G6", midi = 91, hz = 1567.98 } }
    H.main(function()
      for _, c in ipairs(cases) do
        local tr = Q.add_track(Q.QA_PREFIX .. "Temp " .. c.file)
        Q.add_item(tr, Q.SYNTH .. "/" .. c.file .. ".wav", "temp_" .. c.file, 0)
      end
      reaper.UpdateArrange()
    end)
    for _, c in ipairs(cases) do
      local take = A.analyze(t, "temp_" .. c.file)
      local data = P.take_data(take)
      local an, notes = data.analysis or {}, data.notes or {}
      t.note(c.file, tostring(an.auto_lo_st) .. " to " .. tostring(an.auto_hi_st) .. ", max " .. tostring(an.max_freq)
        .. " Hz, note " .. (#notes > 0 and string.format("%.2f", notes[1].avg_note) or "none"))
      t.ok(an.auto_lo_st == c.midi and an.auto_hi_st == c.midi,
        c.file .. ": the range scan hears MIDI " .. c.midi .. " only (heard " .. tostring(an.auto_lo_st) .. " to "
        .. tostring(an.auto_hi_st) .. ")")
      t.ok(#notes == 1 and math.abs(P.cents(notes[1].avg_note, P.hz_to_midi(c.hz))) <= DETECT_CENTS,
        c.file .. " is read at its pitch under the Auto range")
    end
  end)

  -- WEB-65: the analysis itself (48 kHz) read a B5 with strong upper overtones an octave down, whatever the range
  H.case(SUITE, "detector_hears_b5_with_strong_upper_overtones", function(t)
    local take = A.analyze(t, "high_B5_upper", WIDE)
    local notes = P.take_data(take).notes or {}
    t.note("notes", #notes > 0 and string.format("%.2f", notes[1].avg_note) or "no note")
    t.ok(#notes == 1 and math.abs(P.cents(notes[1].avg_note, P.hz_to_midi(987.77))) <= DETECT_CENTS,
      "B5 is read as B5 under a wide fixed range")
  end)

  H.case(SUITE, "note_edges_scale_Cmaj", function(t)
    local tr = get_truth(t)["scale_Cmaj.wav"]
    local take = A.analyze(t, "scale_Cmaj", WIDE)
    local notes = P.take_data(take).notes
    t.eq(#notes, #tr.segments, "one note per truth segment")
    local worst = 0
    for i = 1, math.min(#notes, #tr.segments) do
      worst = math.max(worst, math.abs(notes[i].start_time - tr.segments[i].t0),
        math.abs(notes[i].end_time - tr.segments[i].t1))
    end
    t.note("worst_edge_ms", math.floor(worst * 1000 + 0.5))
    t.ok(worst <= EDGE_S, string.format("note edges within %d ms (worst %.1f ms)", EDGE_S * 1000, worst * 1000))
  end)

  H.case(SUITE, "octave_jump_no_octave_error", function(t)
    local take = A.analyze(t, "octave_jump", WIDE)
    local notes = P.take_data(take).notes
    local got = {}
    for i, n in ipairs(notes) do got[i] = string.format("%.2f", n.avg_note) end
    t.note("notes", table.concat(got, " "))
    t.eq(#notes, 3, "three notes")
    local want = { 45, 57, 45 }
    for i = 1, math.min(3, #notes) do t.eq(round(notes[i].avg_note), want[i], "note " .. i .. " in its octave") end
  end)

  H.case(SUITE, "sample_rates_and_formats_agree", function(t)
    t.timeout(240)
    local function one(name)
      local take = A.analyze(t, name, WIDE)
      local n = P.take_data(take).notes
      t.eq(#n, 1, name .. ": one note")
      return n[1]
    end
    local ref = one("steady_A3")
    for _, name in ipairs({ "steady_A3_44k", "steady_A3_96k", "steady_A3_stereo", "steady_A3_24bit" }) do
      local n = one(name)
      local c = P.cents(n.avg_note, ref.avg_note)
      t.note(name, string.format("%.2fc start %+.1fms end %+.1fms", c, (n.start_time - ref.start_time) * 1000,
        (n.end_time - ref.end_time) * 1000))
      t.ok(math.abs(c) <= 2, name .. ": the same pitch within 2 cents")
      t.ok(math.abs(n.start_time - ref.start_time) <= 0.010 and math.abs(n.end_time - ref.end_time) <= 0.010,
        name .. ": the same note times within 10 ms")
    end
  end)

  -----------------------------------------------------------------------------
  -- (b) the corrected sound
  -----------------------------------------------------------------------------

  --- detuned_Cmaj in C Major, every note quantized to the scale at Tighten 100. Returns take, item.
  local function corrected_detuned(t)
    Q.reopen(t)
    local take, item = A.analyze(t, "detuned_Cmaj", WIDE)
    H.main(function()
      state.key_idx = 1
      K.scale_changed("key")
      K.scale_pick(2)
      A.select_all()
      K.note_action("quantize")
      A.select_all()
      local notes, n = A.selected_notes()
      K.bar_write("tighten", 1, notes, n)
      S.apply_envelope_to_take("Adjust Tighten")
    end)
    t.wait_frames(4)
    return take, item
  end

  H.case(SUITE, "corrected_lands_on_target", function(t)
    t.timeout(240)
    local take = corrected_detuned(t)
    local worst, list = 0, {}
    for i, n in ipairs(A.notes()) do
      local target = n.controls.center_pitch
      local m = heard(t, take, n.start_time, n.end_time)
      local c = m and P.cents(m, target) or 999
      list[#list + 1] = string.format("%d:%+.1fc", i, c)
      worst = math.max(worst, math.abs(c))
    end
    t.note("cents_from_target", table.concat(list, " "))
    t.note("worst_cents", worst)
    t.ok(worst <= CORRECT_CENTS, string.format("the corrected sound is within %d cents of every target (worst %.1f)",
      CORRECT_CENTS, worst))
  end)

  H.case(SUITE, "correction_sign_and_timing", function(t)
    t.timeout(240)
    Q.reopen(t)
    local take = A.analyze(t, "octave_jump", WIDE)
    local notes = A.notes()
    t.eq(#notes, 3, "three notes")
    A.select({ 2 })
    H.main(function() S.nudge_selected_notes(2, "qa"); S.service_nudge_burst(true) end)
    t.wait_frames(4)
    local n2 = A.notes()[2]
    local inside = heard(t, take, n2.start_time, n2.end_time)
    local c_in = inside and P.cents(inside, n2.avg_note + 2) or 999
    t.note("inside_cents_from_plus_2st", c_in)
    t.ok(math.abs(c_in) <= CORRECT_CENTS, "inside the note the sound is 2 semitones up (sign and size)")
    -- 50 ms before the note and 50 ms after it, the neighbours are not moved
    local n1, n3 = A.notes()[1], A.notes()[3]
    local before = heard(t, take, n1.start_time, n2.start_time - 0.05)
    local after = heard(t, take, n2.end_time + 0.05, n3.end_time)
    local c_b = before and P.cents(before, n1.avg_note) or 999
    local c_a = after and P.cents(after, n3.avg_note) or 999
    t.note("before_cents", c_b); t.note("after_cents", c_a)
    t.ok(math.abs(c_b) <= CORRECT_CENTS and math.abs(c_a) <= CORRECT_CENTS, "the notes either side are not shifted")
  end)

  H.case(SUITE, "bypass_reads_original", function(t)
    t.timeout(240)
    local take = corrected_detuned(t)
    H.main(S.toggle_take_pitch_bypass, take)
    t.wait_frames(4)
    local worst = 0
    for _, n in ipairs(A.notes()) do
      local m = heard(t, take, n.start_time, n.end_time)
      worst = math.max(worst, m and math.abs(P.cents(m, n.avg_note)) or 999)
    end
    t.note("worst_cents_from_uncorrected", worst)
    t.ok(worst <= 2 * 1.5, "bypassed, the take sounds as recorded (worst " .. string.format("%.2f", worst) .. " c)")
  end)

  H.case(SUITE, "render_agrees_with_accessor", function(t)
    t.timeout(300)
    local take, item = corrected_detuned(t)
    local notes = A.notes()
    local via_accessor = {}
    for i, n in ipairs(notes) do via_accessor[i] = heard(t, take, n.start_time, n.end_time) end
    local takes_before = reaper.CountTakes(item)
    H.main(function()
      Q.select_items({ item })
      reaper.Main_OnCommand(40601, 0)   -- Item: Render items to new take
    end)
    t.wait_frames(10)
    t.ok(reaper.CountTakes(item) == takes_before + 1, "a rendered take was added")
    local rendered = reaper.GetActiveTake(item)
    t.ok(rendered ~= take, "the rendered take is active")
    t.note("rendered_take", reaper.GetTakeName(rendered))
    local worst, list = 0, {}
    for i, n in ipairs(notes) do
      local m = heard(t, rendered, n.start_time, n.end_time)
      local c = (m and via_accessor[i]) and P.cents(m, via_accessor[i]) or 999
      list[#list + 1] = string.format("%+.1f", c)
      worst = math.max(worst, math.abs(c))
    end
    t.note("render_minus_accessor_cents", table.concat(list, " "))
    t.ok(worst <= DETECT_CENTS, string.format("the render agrees with the accessor within %d cents (worst %.1f)",
      DETECT_CENTS, worst))
  end)

  -----------------------------------------------------------------------------
  -- The user's material: their rendered items against the MIDI they came from, and a round trip with a listening pair
  -----------------------------------------------------------------------------

  --- The MIDI take's notes in item seconds: { { t0, t1, pitch } }.
  local function midi_notes(midi_take, item)
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local _, n = reaper.MIDI_CountEvts(midi_take)
    local out = {}
    for i = 0, n - 1 do
      local ok, _, muted, sppq, eppq, _, pitch = reaper.MIDI_GetNote(midi_take, i)
      if ok and not muted then
        out[#out + 1] = { t0 = reaper.MIDI_GetProjTimeFromPPQPos(midi_take, sppq) - pos,
                          t1 = reaper.MIDI_GetProjTimeFromPPQPos(midi_take, eppq) - pos, pitch = pitch }
      end
    end
    return out
  end

  local user_listed = false
  H.case(SUITE, "user_items_listed", function(t)
    local items = Q.user_items()
    if #items == 0 then t.skip("no user material in " .. Q.RPP) end
    local names = {}
    for i, e in ipairs(items) do names[i] = e.name .. (e.midi and " (+MIDI)" or "") end
    t.note("items", table.concat(names, "; "))
    user_listed = true
  end)

  for idx = 1, 8 do
    H.case(SUITE, "vocal_" .. idx .. "_roundtrip", function(t)
      t.timeout(900)
      if not Q.user_items()[idx] then t.skip("no user item " .. idx) end
      if idx == 1 or not user_listed then Q.reopen(t) end
      local e = Q.user_items()[idx]   -- after the reopen: the item pointers of before are gone
      t.note("item", e.name)
      local take = A.analyze(t, e.name, nil, { timeout_s = 600 })
      local data = t.ok(P.take_data(take), "analysed")
      local problems = {}   -- both checks run; the case fails at the end with every problem
      t.note("notes", #data.notes)
      -- (a) against the MIDI it was rendered from: each MIDI note of 200 ms or longer has a detected note over its
      -- middle at that pitch (the median of the frames, within 50 cents)
      if e.midi then
        local hits, total, off, below = 0, 0, {}, 0
        -- MIDI notes under the floor are not compared: the detector cannot hear them (known limit). On the user's
        -- F Major items this also leaves out a second set of low notes (MIDI 36 to 40) that the render does not
        -- play: the heard pitch was 24 to 40 semitones above them, a different offset per note (run l2-a). An item
        -- read for low notes (read_rate stored) hears down to its range's bottom, so its low notes are compared too:
        -- until 2026-12-02 they were not, and D2 / F2 missed on Low Vocal Melody 1 went unseen
        local floor_midi = FLOOR_MIDI
        if data.read_rate and data.analysis and tonumber(data.analysis.min_freq) then
          floor_midi = P.hz_to_midi(data.analysis.min_freq)
        end
        t.note("midi_floor", string.format("%.1f", floor_midi))
        for _, mn in ipairs(midi_notes(e.midi, e.item)) do
          if mn.pitch < floor_midi then below = below + 1   -- under the floor: a known limit
          elseif mn.t1 - mn.t0 >= 0.2 then
            total = total + 1
            local d = mn.t1 - mn.t0
            local m = frames_median(data, mn.t0 + d * 0.25, mn.t1 - d * 0.25)
            local c = m and P.cents(m, mn.pitch) or nil
            if c and math.abs(c) <= 50 then hits = hits + 1 else off[#off + 1] = string.format("%d@%.2fs:%s", mn.pitch,
              mn.t0, c and string.format("%+.0fc", c) or "none") end
          end
        end
        t.note("midi_notes_matched", hits .. "/" .. total)
        t.note("midi_notes_below_floor", below)
        if #off > 0 then t.note("midi_misses", table.concat(off, " ", 1, math.min(#off, 20))) end
        if total > 0 and hits / total < 0.9 then
          problems[#problems + 1] = string.format("only %d of %d MIDI notes found at their pitch", hits, total)
        end
      end
      -- (b) snapped to semitones at Tighten 100: each note of 200 ms or longer sounds within 15 cents of its target
      local item_len = reaper.GetMediaItemInfo_Value(e.item, "D_LENGTH")
      local listen_s = math.min(item_len, 30)
      local before_audio, sr = P.read_audio(take, 0, listen_s)
      -- `heard` reads one block at a time, like the detector without K.low_reread: under the floor it can hear an
      -- overtone instead of the note. A low note it already hears more than 6 semitones off before the correction is
      -- not measured after it (Low Vocal Melody 1 and 2's D2 opening: three octaves up, before and after alike)
      local unheard_at = {}
      for _, n in ipairs(A.notes()) do
        if n.end_time - n.start_time >= 0.2 and n.avg_note < FLOOR_MIDI then
          local m = heard(t, take, n.start_time, n.end_time)
          if not m or math.abs(m - n.avg_note) > 6 then unheard_at[n.start_time] = true end
        end
      end
      H.main(function()
        A.select_all()
        K.note_action("snap")
        A.select_all()
        local notes, n = A.selected_notes()
        K.bar_write("tighten", 1, notes, n)
        S.apply_envelope_to_take("Adjust Tighten")
      end)
      t.wait_frames(4)
      local after_audio = P.read_audio(take, 0, listen_s)
      local G = require("gen_fixtures")
      local dir = QA.out_dir .. "listen/"
      reaper.RecursiveCreateDirectory(dir, 0)
      local base = (e.name:gsub("[^%w%-_ ]", "_"))
      if before_audio then G.write_wav(dir .. base .. " - before.wav", before_audio, sr, 1, 24) end
      if after_audio then G.write_wav(dir .. base .. " - after.wav", after_audio, sr, 1, 24) end
      local worst, checked, unheard = 0, 0, 0
      local cents = {}
      for _, n in ipairs(A.notes()) do
        if n.end_time - n.start_time >= 0.2 and not n.controls.bypassed and unheard_at[n.start_time] then
          unheard = unheard + 1
        elseif n.end_time - n.start_time >= 0.2 and not n.controls.bypassed then
          local m = heard(t, take, n.start_time, n.end_time)
          if not m then
            problems[#problems + 1] = string.format("no heard pitch in the corrected note at %.2f s", n.start_time)
          else
            local c = P.cents(m, n.controls.center_pitch)
            cents[#cents + 1] = c
            worst = math.max(worst, math.abs(c))
            checked = checked + 1
            if math.abs(c) > 15 then
              t.note(string.format("over_15c_at_%.2fs", n.start_time),
                string.format("%+.0f c, note %.2f..%.2f s, target %.2f, detected %.2f", c, n.start_time, n.end_time,
                  n.controls.center_pitch, n.avg_note))
            end
          end
        end
      end
      t.note("checked_notes", checked)
      t.note("low_notes_not_heard", unheard)
      t.note("median_abs_cents", P.median((function() local l = {} for i, c in ipairs(cents) do l[i] = math.abs(c) end return l end)()))
      t.note("worst_cents", worst)
      local over = 0
      for _, c in ipairs(cents) do if math.abs(c) > 15 then over = over + 1 end end
      t.note("notes_over_15c", over)
      if over > 0 then
        problems[#problems + 1] = string.format("%d of %d notes of 200 ms or longer sound more than 15 cents from target",
          over, checked)
      end
      if #problems > 0 then t.fail(table.concat(problems, "; ")) end
      if checked == 0 and not e.midi then t.skip("nothing measurable on " .. e.name .. ": no note of 200 ms or longer") end
      if checked == 0 then t.skip("nothing measurable on " .. e.name .. ": no detected note (its notes are under the 93.8 Hz floor)") end
    end)
  end

  -- A low voice under Auto has its unheard blocks read again at a lower rate (K.low_reread): its note under the 93.8 Hz
  -- floor is found. Those blocks are read twice, so an item sung almost all under the floor takes up to about twice
  -- as long. Timed against K.read_rate held at the item's rate (nothing read again), alternating, twice each.
  H.case(SUITE, "low_voice_read_rate", function(t)
    t.timeout(600)
    Q.reopen(t)
    local e
    for _, it in ipairs(Q.user_items()) do if it.track == "Low Vocal Sustain" then e = it end end
    if not e then t.skip("no item on a track named Low Vocal Sustain") end
    local name = e.name
    local real_read_rate = K.read_rate
    local times = { low = {}, std = {} }
    local low_data
    local ok, err = pcall(function()
      for _, mode in ipairs({ "low", "std", "low", "std" }) do
        K.read_rate = mode == "low" and real_read_rate or function(rate) return rate, false end
        local t0 = reaper.time_precise()
        local take = A.analyze(t, name, nil, { timeout_s = 300 })
        times[mode][#times[mode] + 1] = reaper.time_precise() - t0
        local data = P.take_data(take)
        if mode == "low" then low_data = data end
        t.note(mode .. "_notes_" .. #times[mode], data and #data.notes or "no data")
      end
    end)
    K.read_rate = real_read_rate
    if not ok then error(err, 0) end
    local function mean(l) local s = 0 for _, v in ipairs(l) do s = s + v end return s / #l end
    local low_s, std_s = mean(times.low), mean(times.std)
    t.note("low_seconds", string.format("%.2f", low_s))
    t.note("std_seconds", string.format("%.2f", std_s))
    t.note("ratio", string.format("%.3f", low_s / std_s))
    t.ok(low_data and low_data.read_rate and low_data.read_rate < low_data.sample_rate,
      "the Auto analysis read at a lower rate than the item's")
    t.note("read_rate", low_data and tostring(low_data.read_rate))
    local notes = low_data and low_data.notes or {}
    t.ok(#notes > 0, "the low note is found")
    if e.midi and #notes > 0 then
      local mn = midi_notes(e.midi, e.item)
      local want = mn[1] and mn[1].pitch
      local list = {}
      for i, n in ipairs(notes) do list[i] = string.format("%.2f", n.avg_note) end
      t.note("notes", table.concat(list, " "))
      t.note("midi", tostring(want))
      if want then
        local best = math.huge
        for _, n in ipairs(notes) do best = math.min(best, math.abs(P.cents(n.avg_note, want))) end
        t.ok(best <= 50, string.format("a note within 50 cents of the MIDI note %d (closest %.0f c)", want, best))
      end
    end
    t.ok(low_s / std_s <= 2.5, "reading the unheard blocks again takes at most 2.5 times as long")
  end)

  -- Singing outside a fixed range (docs/design/pitch-correct-out-of-range.md): the analysis finds it, the card says
  -- so, and Analyze With Wider Range reads it right in one named undo step. A clean analysis never listens again.
  local GENERIC = { min_freq = 65, max_freq = 1000, threshold = 0.15, block_size = 1024, hop_size = 512,
    auto_range = false }
  local TENOR = { min_freq = 130, max_freq = 500, threshold = 0.15, block_size = 1024, hop_size = 512,
    auto_range = false }

  --- Analyse `name` with `values`, then with Analyze With Wider Range; returns both models and the seconds each took.
  local function wider_round(t, name, values)
    local t0 = reaper.time_precise()
    local take = A.analyze(t, name, values, { timeout_s = 300, keep_card = true })
    local first_s = reaper.time_precise() - t0
    local first = P.take_data(take)
    t.ok(first and first.out_of_range, "the analysis found singing outside " .. K.range_name(values))
    t.note("finding", first and first.out_of_range and JSON.encode(first.out_of_range) or "none")
    local card = K.card
    t.ok(card and card.oor_lines and #card.oor_lines > 0, "the done card says so")
    t.note("card_lines", card and card.oor_lines and table.concat(card.oor_lines, " | ") or "none")
    t.ok(card and card.oor_values ~= nil, "the card offers Analyze With Wider Range")
    local wider_values = card and card.oor_values
    A.close_card(t)
    t.note("wider_range", wider_values and K.range_name(wider_values) or "none")
    local t1 = reaper.time_precise()
    H.main(K.analyze_wider, wider_values)
    t.wait_frames(1)
    A.wait_idle(t, 300, "the wider analysis of " .. name)
    local wider_s = reaper.time_precise() - t1
    local undo_label = reaper.Undo_CanUndo2(0)
    t.eq(undo_label, "Analyze Pitch (wider range)", "the wider analysis is one named undo step")
    t.ok(K.card and K.card.lines and K.card.lines[#K.card.lines] == K.OOR_COPY.done, "the card says it was widened")
    A.close_card(t)
    t.note("first_seconds", string.format("%.2f", first_s))
    t.note("wider_seconds", string.format("%.2f", wider_s))
    return first, P.take_data(take), take
  end

  H.case(SUITE, "out_of_range_under_the_floor", function(t)
    t.timeout(600)
    Q.reopen(t)
    local e
    for _, it in ipairs(Q.user_items()) do if it.track == "Low Vocal Sustain" then e = it end end
    if not e then t.skip("no item on a track named Low Vocal Sustain") end
    local first, wide = wider_round(t, e.name, GENERIC)
    t.eq(first.out_of_range and first.out_of_range.lo_floor, true, "the low side is under the floor")
    t.ok(wide and wide.read_rate and wide.read_rate < wide.sample_rate, "the wider analysis read for low notes")
    t.eq(K.range_name(wide.analysis), "Generic Vocal", "Generic Vocal keeps its name")
    local notes = wide and wide.notes or {}
    local list = {}
    for i, n in ipairs(notes) do list[i] = string.format("%.2f", n.avg_note) end
    t.note("notes", table.concat(list, " "))
    local best = math.huge
    for _, n in ipairs(notes) do best = math.min(best, math.abs(P.cents(n.avg_note, 41))) end
    t.ok(best <= 50, string.format("F2 is found (closest %.0f c)", best))
    t.eq(wide.out_of_range, nil, "nothing is left outside the wider range")
  end)

  H.case(SUITE, "out_of_range_above_the_top", function(t)
    t.timeout(600)
    Q.reopen(t)
    local first, wide = wider_round(t, "high_C6", GENERIC)
    t.eq(first.out_of_range and first.out_of_range.hi_st, 84, "C6 is heard above Generic Vocal")
    t.ok(first.notes[1] and math.abs(P.cents(first.notes[1].avg_note, 72)) <= 50, "first read an octave down (C5)")
    local name = K.range_name(wide.analysis)
    t.note("range_name", name)
    t.ok(name:match("^Custom: ") ~= nil, "the widened range is named Custom with its notes")
    t.ok(wide.notes[1] and math.abs(P.cents(wide.notes[1].avg_note, P.hz_to_midi(1046.5))) <= DETECT_CENTS,
      "C6 is read as C6")
    t.eq(wide.out_of_range, nil, "nothing is left outside the wider range")
  end)

  H.case(SUITE, "out_of_range_clean_never_listens", function(t)
    t.timeout(300)
    Q.reopen(t)
    for _, name in ipairs({ "steady_A3", "glide_A3_E4", "vibrato_A3" }) do
      local take = A.analyze(t, name, TENOR)
      local data = P.take_data(take)
      t.eq(data and data.out_of_range, nil, name .. ": nothing outside Tenor")
      t.eq(state.oor_listen, nil, name .. ": the item was not listened to again")
      t.note(name .. "_signs", state.oor and string.format("loud %d hi %d lo %d run %d/%d", state.oor.loud, state.oor.hi,
        state.oor.lo, state.oor.max_hi, state.oor.max_lo) or "none")
    end
  end)
end
