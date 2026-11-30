-- Layer 1, Task 7: note edits on the model, as the UI handlers make them.
-- Docs: pitch-correct-note-actions, -pitch-points, -tighten-tolerance, -value-bar, -value-levels, -modes.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE = "note_edits"
  local MAJOR_PCS = { [0] = true, [2] = true, [4] = true, [5] = true, [7] = true, [9] = true, [11] = true }

  local function round(x) return math.floor(x + 0.5) end

  --- The note's first knot of kind "added" (K.points_knots also lists its start, end and detected spots).
  local function added_knot(note)
    for _, k in ipairs(K.points_knots(note) or {}) do
      if k.kind == "added" then return k end
    end
    return nil
  end

  --- Fresh project, detuned_Cmaj analysed and open, key C Major. Returns take, item.
  local function setup(t, name)
    Q.reopen(t)
    local take, item = A.analyze(t, name or "detuned_Cmaj")
    if not name then
      H.main(function()
        state.key_idx = 1
        K.scale_changed("key")
        K.scale_pick(2)   -- row 2 of K.SCALE_ORDER: Major
      end)
      t.wait_frames(3)
      t.eq(state.scale_idx, 1, "C Major is the item's scale")
    end
    return take, item
  end

  --- Writes `key` = v on the selected notes and the envelope with the UI's label, as the value bar does.
  local function bar(t, take, key, v, label)
    return A.act(t, take, function()
      -- the undo / redo of the act before reloaded the model, which clears the selection: all notes then
      if next(state.selected_notes or {}) == nil then A.select_all() end
      local notes, n = A.selected_notes()
      K.bar_write(key, v, notes, n)
      S.apply_envelope_to_take(label)
    end, { label = label, what = key .. " = " .. tostring(v) })
  end

  H.case(SUITE, "nudge_burst_one_undo", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select({ 2 })
    local before = A.notes()[2].controls.center_pitch
    A.act(t, take, function()
      S.nudge_selected_notes(1, "qa"); S.nudge_selected_notes(1, "qa"); S.nudge_selected_notes(1, "qa")
      S.service_nudge_burst(true)
    end, { label = "Nudge Pitch +3.0 st", env = true, data = true })
    t.near(A.notes()[2].controls.center_pitch, before + 3, 1e-6, "note 2's target is 3 semitones up")
  end)

  H.case(SUITE, "snap_quantize", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select_all()
    A.act(t, take, function() K.note_action("snap") end, { label = "Snap Note to Semitone", env = true })
    for i, n in ipairs(A.notes()) do
      local cp = n.controls.center_pitch
      t.near(cp, round(cp), 1e-6, "note " .. i .. " snapped to a semitone")
    end
    -- every note one semitone up and out of C major where it can go, then Quantize brings it back into the scale
    A.select_all()
    A.act(t, take, function()
      S.nudge_selected_notes(0.5, "qa")
      S.service_nudge_burst(true)
    end, { label = "Nudge Pitch +0.5 st" })
    A.select_all()
    A.act(t, take, function() K.note_action("quantize") end, { label = "Quantize Pitch to Scale", env = true })
    for i, n in ipairs(A.notes()) do
      local cp = n.controls.center_pitch
      t.ok(MAJOR_PCS[round(cp) % 12] and math.abs(cp - round(cp)) < 1e-6,
        string.format("note %d is a C major pitch after Quantize: %.3f", i, cp))
    end
  end)

  H.case(SUITE, "split_then_merge", function(t)
    t.timeout(180)
    local take, item = setup(t)
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local n3 = A.notes()[3]
    local count = #A.notes()
    local before = A.snap(take)
    A.select({ 3 })
    H.main(reaper.SetEditCurPos, pos + (n3.start_time + n3.end_time) / 2, false, false)
    A.act(t, take, function() K.note_action("split") end, { label = "Split Note" })
    t.eq(#A.notes(), count + 1, "one note more after Split")
    A.select({ 3, 4 })
    A.act(t, take, function() K.note_action("merge") end, { label = "Merge Notes" })
    t.eq(#A.notes(), count, "back to the same count after Merge")
    local after = A.snap(take)
    t.note("env_same_after_merge", A.env_same(after.chunk, before.chunk))
    t.ok(A.env_same(after.chunk, before.chunk), "the envelope after Merge equals the one before Split")
  end)

  H.case(SUITE, "note_action_noop_says_why", function(t)
    t.timeout(180)
    local take, item = setup(t)
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local n1 = A.notes()[1]
    A.select({ 1 })
    H.main(reaper.SetEditCurPos, pos + n1.end_time + 0.05, false, false)   -- in the gap after note 1
    A.act(t, take, function() K.note_action("split") end, { label = nil, what = "split outside the note" })
    t.eq(A.status(), "Move the edit cursor into the note to split it", "the status says why")
    A.select({ 1, 3 })
    A.act(t, take, function() K.note_action("merge") end, { label = nil, what = "merge of notes apart" })
    t.eq(A.status(), "Can't merge: notes must be next to each other", "the status says why")
  end)

  H.case(SUITE, "tighten_and_slide_in", function(t)
    t.timeout(180)
    -- pitch movement wider than Tolerance (8 cents by default) is needed: a steady synthetic note and the user's
    -- rendered synth voice gave the same envelope at Tighten 0 and 100 (runs l2-b, full1); vibrato_A3 moves ±50 c
    local name = "vibrato_A3"
    t.note("item", name)
    local take = setup(t, name)
    A.select_all()
    local env = {}
    for _, v in ipairs({ 0, 0.5, 1 }) do
      env["t" .. v] = bar(t, take, "tighten", v, "Adjust Tighten").chunk
    end
    t.ok(not A.env_same(env.t0, env.t1), "Tighten 0 and 100 write different envelopes")
    t.ok(not A.env_same(env.t0, env["t0.5"]) and not A.env_same(env["t0.5"], env.t1), "Tighten 50 lies between")
    A.select_all()
    -- Slide In acts on a note's slide into its pitch (K.slide_frames), which vibrato_A3 has not: the glide file,
    -- at Tighten 100. Slide In starts at 1 (DEFAULTS.slide_in): 0 first, then back to 1
    take = setup(t, "glide_A3_E4")
    A.select_all()
    bar(t, take, "tighten", 1, "Adjust Tighten")
    local sliding = 0
    for _, n in ipairs(A.notes()) do if K.slide_frames(n) then sliding = sliding + 1 end end
    t.note("glide_notes_with_a_slide", sliding)
    if sliding == 0 then t.fail("no note of glide_A3_E4 has a slide Slide In acts on: Slide In is not checked") end
    local s0 = bar(t, take, "slide_in", 0, "Adjust Slide In").chunk
    local s1 = bar(t, take, "slide_in", 1, "Adjust Slide In").chunk
    t.ok(not A.env_same(s0, s1), "Slide In 0 and 100 differ at Tighten 100 (v2.42.0: Tighten reaches the slide, Slide In scales it)")
  end)

  H.case(SUITE, "tolerance_levels", function(t)
    t.timeout(180)
    local take = setup(t)
    local note = A.notes()[4]
    t.eq(S.get_override_level(note, "tolerance"), "default", "a fresh note's Tolerance is the default")
    t.eq(S.get_effective(note, "tolerance"), S.DEFAULTS.tolerance, "the default value")
    A.select({ 4 })
    bar(t, take, "tolerance", 20, "Adjust Tolerance")
    note = A.notes()[4]
    t.eq(S.get_override_level(note, "tolerance"), "note", "set on the note")
    t.eq(S.get_effective(note, "tolerance"), 20, "the note's own value")
    t.eq(S.get_override_level(A.notes()[5], "tolerance"), "default", "the next note is untouched")
    -- Separation is the one value an item holds itself: once set, the item's level shows
    A.act(t, take, function()
      local prev = state.separation
      K.bar_write("separation", 0.8, {}, 0)
      K.resplit(prev)
    end, { label = "Re-split item", what = "Separation 0.8 on the item" })
    t.eq(S.get_override_level(nil, "separation"), "item", "Separation set on the item reads as the item's")
  end)

  H.case(SUITE, "points_add_set_remove", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select({ 2 })
    local before = A.snap(take)
    local knot
    A.act(t, take, function()
      local note = A.notes()[2]
      knot = K.point_add(note, (note.start_time + note.end_time) / 2)
      S.apply_envelope_to_take("Add Pitch Point")
    end, { label = "Add Pitch Point" })
    t.ok(knot, "a point was added")
    t.eq(K.points_count(A.notes()[2]), 1, "one point")
    A.act(t, take, function()
      local note = A.notes()[2]
      local k = added_knot(note) or knot
      K.point_set(note, k, 1.0)
      S.apply_envelope_to_take("Move Pitch Point")
    end, { label = "Move Pitch Point", env = true })
    t.eq(K.points_count(A.notes()[2]), 1, "still one point")
    A.act(t, take, function()
      local note = A.notes()[2]
      local k = added_knot(note) or knot
      t.ok(K.point_remove(note, k), "K.point_remove says it removed the point")
      S.apply_envelope_to_take("Remove Pitch Point")
    end, { label = "Remove Pitch Point" })
    t.eq(K.points_count(A.notes()[2]), 0, "no point left")
    t.note("env_back_to_no_point_bytes", A.env_same(A.snap(take).chunk, before.chunk))
  end)

  H.case(SUITE, "reset_selected_and_all", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select({ 1, 2 })
    A.act(t, take, function() S.nudge_selected_notes(1, "qa"); S.service_nudge_burst(true) end,
      { label = "Nudge Pitch +1.0 st" })
    A.select({ 1 })
    local n = #A.notes()
    A.act(t, take, function() S.request_reset(1, n) end, { label = "Reset Pitch Correction", env = true })
    t.eq(A.status(), "Reset 1 selected note. Undo reverts this.", "the status names the scope")
    -- nothing selected, note 2 still edited: Reset asks first and writes nothing yet
    A.select({})
    local _, id = A.act(t, take, function()
      S.request_reset(0, n)
      local c = state.confirm
      local cid = c and c.id
      if c and c.open_pending then   -- answer Cancel before the window draws the confirm
        state.confirm = nil
        if c.on_cancel then c.on_cancel() end
      end
      return cid
    end, { label = nil, what = "Reset with nothing selected" })
    t.eq(id, "reset_all_notes", "Reset with nothing selected and edits asks first (confirm \"Reset all notes?\")")
  end)

  H.case(SUITE, "mode_switch_keeps_note_modes", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select({ 3 })
    bar(t, take, "correct_mode", 2, "Set Mode")
    t.eq(A.notes()[3].controls.correct_mode, 2, "note 3 is Hard")
    for _, m in ipairs({ 1, 2, 0 }) do
      H.main(K.edit_mode_set, m)
      t.eq(reaper.GetExtState("FancyScripts", K.EDIT_MODE_EXT), tostring(m), "the editing mode is stored: " .. m)
      t.eq(A.notes()[3].controls.correct_mode, 2, "note 3 keeps its own mode when the editing mode is " .. m)
    end
    t.eq(P.undo_label(), "Set Mode", "switching the editing mode adds no undo step")
  end)

  H.case(SUITE, "bypass_and_show_envelope", function(t)
    t.timeout(180)
    local take = setup(t)
    A.select_all()
    bar(t, take, "tighten", 1, "Adjust Tighten")
    local env0 = P.env(take)
    t.ok(env0 and env0.active, "the envelope is active")
    local after = A.act(t, take, function() S.toggle_take_pitch_bypass(take) end,
      { label = "Toggle Pitch Envelope Bypass", env = true, no_envelope_check = true })
    local env1 = P.parse_env_chunk(after.chunk)
    t.eq(env1.active, false, "bypassed")
    t.eq(#env1.points, #env0.points, "the points are untouched")
    A.act(t, take, function() S.toggle_take_pitch_bypass(take) end,
      { label = "Toggle Pitch Envelope Bypass", env = true })
    t.eq(P.env(take).active, true, "active again")
  end)
end
