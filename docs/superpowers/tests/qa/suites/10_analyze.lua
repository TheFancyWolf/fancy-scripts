-- Layer 1, Task 6: analyse, re-analyse, cancel, batch, per-item settings, re-split.
-- Docs: pitch-correct-analysis-card, -analyze-selected, -analyze-settings, -empty-state, -separation-live.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE = "analyze"

  local function note_count(take)
    local data = P.take_data(take)
    return data and #data.notes or nil
  end

  H.case(SUITE, "analyze_writes_one_undo", function(t)
    t.timeout(240)
    Q.reopen(t)
    local take = A.open(t, "scale_Cmaj")
    -- A first single analysis adds one step: "Analyze Pitch" also creates and shows the Pitch envelope (v2.42.4,
    -- WEB-53: a cancelled analysis writes nothing), so one undo takes the analysis and the lane away together
    A.act(t, take, function() S.start_analysis() end,
      { label = "Analyze Pitch", data = true, timeout_s = 120, what = "first analysis" })
    t.ok(K.card and K.card.phase == "done", "the Analysis card shows the result")
    A.close_card(t)
    t.eq(note_count(take), 8, "the C major scale has 8 notes")
    t.note("notes", note_count(take))
    -- Analyze again: the same audio gives the same model, so the project does not change and REAPER adds no undo
    -- point (seen 2026-11-29: the history stays at "Analyze Pitch").
    local before = A.snap(take)
    H.main(S.start_analysis)
    t.wait_frames(1)
    A.wait_idle(t, 60, "the second analysis")
    A.close_card(t)
    local after = A.snap(take)
    t.ok(after.raw == before.raw, "re-analysis of the same audio stores the same model")
    t.ok(A.env_same(after.chunk, before.chunk), "and the same envelope")
    t.eq(after.undo, before.undo, "no new undo step for an identical result")
    t.eq(note_count(take), 8, "re-analysis keeps 8 notes")
  end)

  -- WEB-53: the envelope is shown inside the "Analyze Pitch" step, not before the analysis. A bypassed envelope is
  -- turned back on by a finished re-analysis, in that one step, and one undo bypasses it again
  H.case(SUITE, "reanalyze_unbypasses_envelope_in_one_step", function(t)
    t.timeout(240)
    local take = A.analyze(t, "steady_A3")
    local function act_on()
      local _, chunk = reaper.GetEnvelopeStateChunk(reaper.GetTakeEnvelopeByName(take, "Pitch"), "", false)
      return chunk and chunk:match("ACT%s+(%d)")
    end
    H.main(function()
      local env = reaper.GetTakeEnvelopeByName(take, "Pitch")
      local _, chunk = reaper.GetEnvelopeStateChunk(env, "", false)
      reaper.Undo_BeginBlock()
      reaper.SetEnvelopeStateChunk(env, (chunk:gsub("ACT%s+1", "ACT 0")), false)
      reaper.Undo_EndBlock("QA bypass Pitch envelope", -1)
    end)
    t.wait_frames(3)
    t.eq(H.main(act_on), "0", "the envelope is bypassed before the re-analysis")
    H.main(S.start_analysis)
    t.wait_frames(1)
    A.wait_idle(t, 60, "the re-analysis")
    A.close_card(t)
    t.eq(H.main(act_on), "1", "the finished re-analysis turns the envelope back on")
    t.eq(P.undo_label(), "Analyze Pitch", "in the Analyze Pitch step, with no Show Pitch Envelope step of its own")
    A.undo(t, 1)
    t.eq(H.main(act_on), "0", "one undo bypasses it again")
    t.eq(P.undo_label(), "QA bypass Pitch envelope", "one undo reaches the bypass")
  end)

  H.case(SUITE, "reanalyze_reads_uncorrected_audio", function(t)
    t.timeout(180)
    local take = A.analyze(t, "detuned_Cmaj")
    local first = {}
    for i, n in ipairs(A.notes()) do first[i] = n.avg_note end
    t.eq(#first, 8, "8 notes on the first analysis")
    A.select_all()
    A.act(t, take, function() K.note_action("snap") end, { label = "Snap Note to Semitone", env = true })
    -- the envelope is active now: a second analysis must still hear the uncorrected audio
    A.act(t, take, function() S.start_analysis() end, { label = "Analyze Pitch", timeout_s = 60, what = "re-analysis" })
    A.close_card(t)
    local second = A.notes()
    t.eq(#second, #first, "the same notes")
    local worst = 0
    for i = 1, math.min(#first, #second) do
      worst = math.max(worst, math.abs(P.cents(second[i].avg_note, first[i])))
    end
    t.note("worst_cents", worst)
    t.ok(worst <= 2, string.format("re-analysis reads the uncorrected audio: worst note %.2f cents apart", worst))
  end)

  H.case(SUITE, "cancel_restores_previous_model", function(t)
    t.timeout(240)
    local take = A.open(t, "long_10min")
    local before = A.snap(take)
    H.main(S.start_analysis)
    -- past the track pre-pass, into the analysis itself, then 20 frames
    t.wait_until(function() return state.is_analyzing and not state.pre end, 120, "the analysis proper to begin")
    t.wait_frames(20)
    local cancelled = H.main(K.cancel_analysis)
    t.eq(cancelled, true, "K.cancel_analysis says something ran")
    t.wait_frames(3)
    local after = A.snap(take)
    t.eq(A.busy(), false, "nothing runs after Cancel")
    t.ok(after.raw == before.raw, "no data stored")
    t.note("undo_after_cancel", after.undo)
    t.note("env_after_cancel", not A.env_same(after.chunk, before.chunk))
    t.eq(after.undo, before.undo, "Cancel leaves no undo point (\"nothing written\", K.card_cancel)")
    t.ok(A.env_same(after.chunk, before.chunk), "Cancel leaves the envelope as it was")
  end)

  -- WEB-54: the end of an analysis runs over several frames (state.finish); a Cancel then writes nothing either
  H.case(SUITE, "cancel_while_finishing", function(t)
    t.timeout(240)
    local take = A.open(t, "scale_Cmaj")
    local before = A.snap(take)
    local slice = K.ANALYSIS_SLICE_S
    K.ANALYSIS_SLICE_S = 0.0005   -- short slices: the end of this short item takes several frames
    local ok, err = pcall(function()
      H.main(S.start_analysis)
      t.wait_until(function() return state.finish ~= nil end, 120, "the end of the analysis to begin")
      t.wait_frames(1)
      t.ok(state.finish ~= nil, "still finishing a frame later")
      local cancelled = H.main(K.cancel_analysis)
      t.eq(cancelled, true, "K.cancel_analysis says something ran")
    end)
    K.ANALYSIS_SLICE_S = slice
    if not ok then error(err, 0) end
    t.wait_frames(3)
    local after = A.snap(take)
    t.eq(A.busy(), false, "nothing runs after Cancel")
    t.eq(state.finish, nil, "the finishing work is dropped")
    t.eq(K.frame_json, nil, "no frame text kept")
    t.ok(after.raw == before.raw, "no data stored")
    t.eq(after.undo, before.undo, "Cancel leaves no undo point")
    t.ok(A.env_same(after.chunk, before.chunk), "Cancel leaves the envelope as it was")
  end)

  H.case(SUITE, "batch_is_one_undo", function(t)
    t.timeout(240)
    Q.reopen(t)
    local names = { "steady_A3", "scale_Cmaj", "vibrato_A3", "glide_A3_E4" }
    local takes, items = {}, {}
    for i, name in ipairs(names) do takes[i], items[i] = Q.take(name) end
    H.main(Q.select_items, items)
    t.wait_frames(3)
    local before = {}
    for i = 1, #takes do before[i] = A.snap(takes[i]) end
    local entries = H.main(function() return K.batch_selection().takes end)
    t.eq(#entries, 4, "4 entries in the batch selection")
    A.act(t, takes[1], function() K.batch_start(entries) end,
      { label = "Analyze Pitch (4 items)", data = true, timeout_s = 180, no_roundtrip = true, no_envelope_check = true })
    A.close_card(t)
    for i = 1, #takes do t.ok(P.take_data(takes[i]), names[i] .. " has data") end
    A.undo(t, 1)
    for i = 1, #takes do
      local s = A.snap(takes[i])
      t.ok(s.raw == before[i].raw, "one undo clears the data of " .. names[i])
      t.ok(A.env_same(s.chunk, before[i].chunk), "one undo gives back the envelope of " .. names[i])
    end
    t.eq(P.undo_label(), before[1].undo, "one undo reaches the earlier undo point")
    A.redo(t, 1)
    for i = 1, #takes do t.ok(P.take_data(takes[i]), "redo gives back " .. names[i]) end
  end)

  H.case(SUITE, "batch_skips_midi_and_empty", function(t)
    t.timeout(240)
    local synth = Q.track(Q.QA_PREFIX .. "Synth")
    local steady, steady_item = Q.take("steady_A3")
    local quiet_take, quiet_item = Q.take("quiet")
    local midi_item = H.main(function()
      local item = reaper.CreateNewMIDIItemInProj(synth, 900, 902, false)
      reaper.UpdateArrange()
      return item
    end)
    t.ok(midi_item, "a MIDI item was made")
    H.main(Q.select_items, { steady_item, quiet_item, midi_item })
    t.wait_frames(3)
    local sel = H.main(K.batch_selection)
    t.note("entries", #sel.takes); t.note("skipped", sel.skipped)
    t.eq(#sel.takes, 2, "the two audio items are in the batch")
    t.ok((sel.skipped or 0) >= 1, "the MIDI item is counted as skipped")
    H.main(K.batch_start, sel.takes)
    A.wait_idle(t, 120, "the batch")
    t.ok(state.fatal == nil, "no fatal window")
    t.note("card_lines", K.card and K.card.lines and table.concat(K.card.lines, " | ") or "")
    t.note("status", A.status())
    A.close_card(t)
    t.ok(P.take_data(steady), "steady_A3 analysed")
    t.ok(P.take_raw(quiet_take) ~= "", "quiet analysed (stored, even if it holds no notes)")
  end)

  H.case(SUITE, "analysis_settings_per_item", function(t)
    t.timeout(180)
    Q.reopen(t)
    local other = A.analyze(t, "scale_Cmaj")
    local other_raw = P.take_raw(other)
    local values = { min_freq = 100, max_freq = 600, threshold = 0.15, block_size = 2048, hop_size = 256,
                     auto_range = false }
    local take = A.analyze(t, "steady_A3", values)
    local data = t.ok(P.take_data(take), "steady_A3 analysed")
    local used = data.analysis or {}
    for k, v in pairs(values) do t.eq(used[k], v, "the item records " .. k) end
    t.ok(P.take_raw(other) == other_raw, "the other item is unchanged")
  end)

  H.case(SUITE, "separation_resplit", function(t)
    t.timeout(180)
    local take = A.analyze(t, "glide_A3_E4")
    local counts = {}
    for _, v in ipairs({ 0.0, 1.0 }) do
      local prev = state.separation
      A.act(t, take, function()
        K.bar_write("separation", v, {}, 0)
        K.resplit(prev)
      end, { label = "Re-split item", what = "separation " .. v, no_roundtrip = (v == 0.0) })
      counts[#counts + 1] = #A.notes()
    end
    t.note("note_counts", table.concat(counts, ","))
    t.ok(counts[1] ~= counts[2], "Separation 0 and 1 split the glide differently: " .. table.concat(counts, " vs "))
  end)

  H.case(SUITE, "silence_and_noise_give_no_notes", function(t)
    t.timeout(180)
    for _, name in ipairs({ "silence", "noise" }) do
      local take = A.analyze(t, name, nil, { keep_card = true })
      local data = P.take_data(take)
      t.note(name .. "_notes", data and #data.notes or -1)
      t.note(name .. "_status", A.status())
      t.note(name .. "_card", K.card and table.concat(K.card.lines or {}, " | ") or "")
      A.close_card(t)
      t.eq(data and #data.notes or 0, 0, name .. " has no notes")
      local env = P.env(take)
      local pts = env and #env.points or 0
      t.note(name .. "_env_points", pts)
      t.ok(pts <= 1, name .. ": no correction points written (" .. pts .. ")")
    end
  end)
end
