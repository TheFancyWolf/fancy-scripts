-- Layer 3, Task 11: seeded random sequences of the layer 1 actions, with the invariants checked after every step.
-- A failure names the seed, the step and the steps so far; request.seed + from = "random/random_<n>" replays it.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE = "random"
  local STEPS = tonumber(QA.request.random_steps) or 200
  local STOP_AT = { ["Analyze Pitch"] = true, ["Show Pitch Envelope"] = true }   -- undo never goes past the analysis

  --- One sequence on the take named `name`. `t.rng` drives every choice.
  local function sequence(t, name, seed_label)
    local take, item, guid = A.analyze(t, name, nil, { timeout_s = 300 })
    local item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    local log = {}
    local rng = t.rng

    local function fail(i, why)
      t.fail(string.format("%s, %s, step %d: %s | steps: %s", seed_label, name, i, why,
        table.concat(log, " ", math.max(1, #log - 40))))
    end

    local function note_count() return #A.notes() end
    local function pick_note() local n = note_count(); if n == 0 then return nil end return rng(1, n) end

    local function bar(key, v, label)
      local notes, n = A.selected_notes()
      K.bar_write(key, v, notes, n)
      S.apply_envelope_to_take(label)
    end

    -- name, weight, fn(i) -> description (nil when the step was skipped)
    local actions = {
      { "nudge", 10, function()
        local i = pick_note(); if not i then return nil end
        local d = ({ 1, -1, 12, -12 })[rng(1, 4)]
        A.select({ i }); S.nudge_selected_notes(d, "qa"); S.service_nudge_burst(true)
        return "nudge" .. i .. ":" .. d end },
      { "snap", 5, function()
        local i = pick_note(); if not i then return nil end
        A.select({ i }); K.note_action("snap"); return "snap" .. i end },
      { "quantize", 5, function() A.select_all(); K.note_action("quantize"); return "quantize" end },
      { "split", 6, function()
        local i = pick_note(); if not i then return nil end
        local n = A.notes()[i]
        local at = n.start_time + (n.end_time - n.start_time) * (0.2 + 0.6 * rng())
        A.select({ i }); reaper.SetEditCurPos(pos + at, false, false); K.note_action("split")
        return string.format("split%d@%.3f", i, at) end },
      { "merge", 5, function()
        local n = note_count(); if n < 2 then return nil end
        local i = rng(1, n - 1); A.select({ i, i + 1 }); K.note_action("merge"); return "merge" .. i end },
      { "tighten", 6, function()
        local i = pick_note(); if not i then return nil end
        local v = rng(0, 100) / 100; A.select({ i }); bar("tighten", v, "Adjust Tighten")
        return string.format("tighten%d=%.2f", i, v) end },
      { "slide_in", 4, function()
        local i = pick_note(); if not i then return nil end
        local v = rng(0, 100) / 100; A.select({ i }); bar("slide_in", v, "Adjust Slide In")
        return string.format("slide%d=%.2f", i, v) end },
      { "tolerance", 4, function()
        local i = pick_note(); if not i then return nil end
        local v = rng(0, 50); A.select({ i }); bar("tolerance", v, "Adjust Tolerance")
        return "tol" .. i .. "=" .. v end },
      { "strength", 3, function()
        local i = pick_note(); if not i then return nil end
        local v = rng(0, 100) / 100; A.select({ i }); bar("retune_speed", v, "Adjust Correction Strength")
        return string.format("strength%d=%.2f", i, v) end },
      { "mode_note", 3, function()
        local i = pick_note(); if not i then return nil end
        local m = rng(0, 2); A.select({ i }); bar("correct_mode", m, "Set Mode"); return "mode" .. i .. "=" .. m end },
      { "point_add", 4, function()
        local i = pick_note(); if not i then return nil end
        local n = A.notes()[i]
        local knot = K.point_add(n, n.start_time + (n.end_time - n.start_time) * (0.2 + 0.6 * rng()))
        if not knot then return "point_add" .. i .. ":refused" end
        A.select({ i }); S.apply_envelope_to_take("Add Pitch Point"); return "point_add" .. i end },
      { "point_set", 3, function()
        local i = pick_note(); if not i then return nil end
        local n = A.notes()[i]
        for _, k in ipairs(K.points_knots(n) or {}) do
          if k.kind == "added" then
            local st = (rng(0, 600) - 300) / 100
            K.point_set(n, k, st); A.select({ i }); S.apply_envelope_to_take("Move Pitch Point")
            return string.format("point_set%d=%.2f", i, st)
          end
        end
        return nil end },
      { "point_remove", 2, function()
        local i = pick_note(); if not i then return nil end
        local n = A.notes()[i]
        for _, k in ipairs(K.points_knots(n) or {}) do
          if k.kind == "added" then
            K.point_remove(n, k); A.select({ i }); S.apply_envelope_to_take("Remove Pitch Point")
            return "point_remove" .. i
          end
        end
        return nil end },
      { "scale", 4, function() local r = rng(1, 10); K.scale_pick(r); return "scale" .. r end },
      { "key", 3, function()
        local k = rng(1, 12); state.key_idx = k; K.scale_changed("key"); return "key" .. k end },
      { "user_scale", 3, function() local pc = rng(0, 11); K.user_scale_toggle(pc); return "user_pc" .. pc end },
      { "edit_mode", 2, function() local m = rng(0, 2); K.edit_mode_set(m); return "edit_mode" .. m end },
      { "bypass", 2, function() S.toggle_take_pitch_bypass(take); return "bypass" end },
      { "undo", 8, function()
        local n, done = rng(1, 3), 0
        for _ = 1, n do
          local top = P.undo_label()
          if not top or STOP_AT[top] then break end
          reaper.Undo_DoUndo2(0); done = done + 1
        end
        return "undo" .. done end },
      { "redo", 4, function()
        local n, done = rng(1, 2), 0
        for _ = 1, n do
          if not P.redo_label() then break end
          reaper.Undo_DoRedo2(0); done = done + 1
        end
        return "redo" .. done end },
    }
    local total_w = 0
    for _, a in ipairs(actions) do total_w = total_w + a[2] end

    for i = 1, STEPS do
      local desc
      local roll = rng(1, 1000)
      if roll <= 4 then          -- rare: clear and analyse again
        H.main(S.clear_take_analysis, guid)
        t.wait_frames(2)
        A.analyze(t, name, nil, { timeout_s = 300 })
        desc = "clear+analyze"
      elseif roll <= 6 then      -- rare: save, reopen as saved (not pristine), open the item again
        H.main(Q.save)
        Q.reopen(t, true)
        take = Q.take(name)
        if not take then fail(i, "the take is gone after save + reopen") end
        A.open(t, name)
        desc = "save+reopen"
      else
        local w = rng(1, total_w)
        local pickd
        for _, a in ipairs(actions) do
          w = w - a[2]
          if w <= 0 then pickd = a break end
        end
        local ok, d = pcall(H.main, pickd[3])
        if not ok then
          log[#log + 1] = pickd[1] .. "!"
          fail(i, "the step raised: " .. tostring(d))
        end
        desc = d or (pickd[1] .. ":skip")
      end
      log[#log + 1] = desc
      t.wait_frames(2)
      A.wait_idle(t, 120, "step " .. i)
      if desc:match("^undo") or desc:match("^redo") then t.wait_frames(3) end
      -- invariants
      if state.fatal then fail(i, "fatal window") end
      if state.target_take_guid ~= guid then
        A.open(t, name)   -- a reload may leave another item open: the sequence goes on on its own item
      end
      local data = P.take_data(take)
      if not data then fail(i, "the stored data does not decode (raw " .. #P.take_raw(take) .. " bytes)") end
      local notes = A.notes()
      for k = 1, #notes do
        local n = notes[k]
        if n.start_time < -1e-6 or n.end_time > item_len + 1e-6 then
          fail(i, string.format("note %d outside the item: %.4f..%.4f of %.4f", k, n.start_time, n.end_time, item_len))
        end
        if n.end_time <= n.start_time then fail(i, "note " .. k .. " has no length") end
        if k > 1 and n.start_time < notes[k - 1].end_time - 1e-6 then
          fail(i, string.format("notes %d and %d overlap or are out of order", k - 1, k))
        end
      end
      local env = P.env(take)
      if env and env.active then
        local stale = H.main(function() K.refresh_project_cache(); return K.envelope_check(guid) end)
        if stale then fail(i, "the envelope does not match the model (K.envelope_check: stale)") end
      end
    end
    t.note(name .. "_steps", #log)
    t.note(name .. "_last_steps", table.concat(log, " ", math.max(1, #log - 15)))
  end

  for n = 0, 9 do
    H.case(SUITE, "random_" .. n, function(t)
      t.timeout(1800)
      Q.reopen(t)
      local label = "seed " .. tostring(QA.request.seed or 1) .. " case random_" .. n
      sequence(t, "scale_Cmaj", label)
      sequence(t, "detuned_Cmaj", label)
      local user = Q.user_items()[1]
      if user then sequence(t, user.name, label) else t.note("vocal", "skipped: no user item") end
    end)
  end
end
