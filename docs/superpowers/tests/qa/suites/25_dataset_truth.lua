-- Dataset truth: the detector against real singing with annotated pitch (vocadito, Annotated-VocalSet), kept outside
-- the repo in ~/.fancy-scripts-fixtures/{vocadito,vocalset}/ (see the README.md in each). A case per file: the WAV
-- goes on a track of its own (so the Auto range is learned from that singer only), is analysed with the defaults
-- (Auto range, what a user gets) and then with the fixed wide range of 20_audio_truth, and each analysis is scored
-- (lib/dataset_truth.lua): octave errors, cents off, missed / split / merged / extra notes, note edges, voicing.
-- Report only for now (the user's decision, 2026-12-03): the numbers are notes; a case fails only when the file
-- cannot be analysed. Missing fixtures: skip.
return function(QA)
  local H, P, Q, A = QA.H, QA.P, QA.Q, QA.A
  local D = require("dataset_truth")
  local SUITE = "dataset_truth"
  local WIDE = { min_freq = 60, max_freq = 1200, threshold = 0.08, block_size = 1024, hop_size = 512, auto_range = false }
  local HOME = os.getenv("HOME") or ""
  local VOCADITO = HOME .. "/.fancy-scripts-fixtures/vocadito"
  local VOCALSET = HOME .. "/.fancy-scripts-fixtures/vocalset"
  local VS_ANN = VOCALSET .. "/annotations/Annotated VocalSet"

  local FRAME_KEYS = { "voiced", "rpa", "octave", "missed", "median_cents", "p95_cents", "false_voiced",
                       "floor_frames", "floor_read" }
  local NOTE_KEYS = { "truth", "detected", "matched", "octave", "missed", "split", "merged", "extra", "median_cents",
                      "p95_cents", "onset_ok", "offset_ok", "median_onset_ms", "median_offset_ms", "floor_notes",
                      "worst" }

  --- The first files (the plan in the session notes, approved 2026-12-03): low male voices, breathy, vibrato, belt,
  --- fry, a high control. kind: "vocadito" (id), "vocalset" (wav, technique, name) or "fry" (wav, no truth).
  local FILES = {
    { id = "vocadito_4", kind = "vocadito", n = 4, why = "low male, under the floor" },
    { id = "vocadito_26", kind = "vocadito", n = 26, why = "low male, under the floor" },
    { id = "vocadito_28", kind = "vocadito", n = 28, why = "low male, under the floor" },
    { id = "vocadito_35", kind = "vocadito", n = 35, why = "low male, under the floor" },
    { id = "vocadito_23", kind = "vocadito", n = 23, why = "low, above the floor" },
    { id = "vocadito_18", kind = "vocadito", n = 18, why = "low, above the floor" },
    { id = "vocadito_2", kind = "vocadito", n = 2, why = "high control" },
    { id = "m8_arpeggios_straight_a", kind = "vocalset", tech = "straight",
      wav = "male8/arpeggios/straight", why = "bass, straight" },
    { id = "m10_arpeggios_straight_a", kind = "vocalset", tech = "straight",
      wav = "male10/arpeggios/straight", why = "bass-baritone, straight" },
    { id = "m4_arpeggios_breathy_a", kind = "vocalset", tech = "breathy",
      wav = "male4/arpeggios/breathy", why = "bass(?), breathy" },
    { id = "m8_scales_vibrato_a", kind = "vocalset", tech = "vibrato",
      wav = "male8/scales/vibrato", why = "bass, vibrato" },
    { id = "m1_arpeggios_belt_a", kind = "vocalset", tech = "belt",
      wav = "male1/arpeggios/belt", why = "baritone, belt" },
    { id = "f2_arpeggios_belt_a", kind = "vocalset", tech = "belt",
      wav = "female2/arpeggios/belt", why = "soprano, belt" },
    { id = "f2_arpeggios_vibrato_a", kind = "vocalset", tech = "vibrato",
      wav = "female2/arpeggios/vibrado", why = "soprano, vibrato" },   -- (the dataset's folder is spelt "vibrado")
    { id = "m8_arpeggios_vocal_fry_a", kind = "fry",
      wav = "male8/arpeggios/vocal_fry", why = "bass, fry (no annotation)" },
  }

  --- The file's WAV path and its truth: frames, notes, others (vocadito's disputed notes). nil and why when a file
  --- is missing.
  local function load(f)
    local wav, frames, notes, others
    if f.kind == "vocadito" then
      local base = VOCADITO .. "/Annotations/"
      wav = VOCADITO .. "/Audio/vocadito_" .. f.n .. ".wav"
      local f0 = P.read_file(base .. "F0/vocadito_" .. f.n .. "_f0.csv")
      local a1 = P.read_file(base .. "Notes/vocadito_" .. f.n .. "_notesA1.csv")
      local a2 = P.read_file(base .. "Notes/vocadito_" .. f.n .. "_notesA2.csv")
      if not (f0 and a1 and a2) then return nil, "vocadito annotations missing for " .. f.id end
      frames = D.vocadito_f0(f0)
      notes, others = D.agreed_notes(D.vocadito_notes(a1), D.vocadito_notes(a2))
    else
      wav = VOCALSET .. "/audio/FULL/" .. f.wav .. "/" .. f.id .. ".wav"
      if f.kind == "vocalset" then
        local raw = P.read_file(VS_ANN .. "/raw 1/csv/" .. f.tech .. "/" .. f.id .. ".csv")
        local ext = P.read_file(VS_ANN .. "/extended 1/without file header/" .. f.tech .. "/" .. f.id .. ".csv")
        if not (raw and ext) then return nil, "Annotated-VocalSet files missing for " .. f.id end
        frames, notes = D.vocalset_f0(raw), D.vocalset_notes(ext)
      end
    end
    if not Q.file_exists(wav) then return nil, "no " .. wav end
    return { wav = wav, frames = frames, notes = notes, others = others }
  end

  --- Scores the take's analysis now and writes the notes under `label` ("auto" or "wide").
  local function score(t, take, truth, label)
    local data = t.ok(P.take_data(take), "the " .. label .. " analysis was saved")
    local frames, notes = data.results or {}, data.notes or {}
    local an = data.analysis or {}
    t.note(label .. "_range", string.format("%s to %s Hz (auto notes %s to %s)", tostring(an.min_freq),
      tostring(an.max_freq), tostring(an.auto_lo_st), tostring(an.auto_hi_st)))
    if not truth.frames then
      t.note(label .. "_fry", D.line(D.score_fry(frames, notes), { "frames", "voiced_share", "notes", "confident" }))
      return
    end
    t.note(label .. "_frames", D.line(D.score_frames(truth.frames, frames), FRAME_KEYS))
    t.note(label .. "_notes", D.line(D.score_notes(truth.notes, notes, truth.others), NOTE_KEYS))
  end

  for i, f in ipairs(FILES) do
    H.case(SUITE, f.id, function(t)
      t.timeout(600)
      local truth, why = load(f)
      if not truth then t.skip(why) end
      t.note("file", f.why)
      if truth.notes then t.note("truth_notes", #truth.notes) end
      if truth.others then t.note("disputed_notes", #truth.others) end
      if i == 1 then Q.reopen(t) end
      local name = "ds_" .. f.id
      local added, err
      H.main(function()
        local tr = Q.add_track(Q.QA_PREFIX .. "Dataset " .. f.id)
        added, err = Q.add_item(tr, truth.wav, name, 0)
        reaper.UpdateArrange()
      end)
      if not added then t.fail(err) end
      local take = A.analyze(t, name, nil, { timeout_s = 240 })
      score(t, take, truth, "auto")
      A.analyze(t, name, WIDE, { timeout_s = 240 })
      score(t, take, truth, "wide")
    end)
  end
end
