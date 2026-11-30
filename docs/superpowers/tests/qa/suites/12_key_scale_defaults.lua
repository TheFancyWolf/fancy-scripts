-- Layer 1, Task 8: key, scale, user scale, Find Range and Key, saved defaults, Apply to Other Items.
-- Docs: pitch-correct-auto-range-key, -user-scale, -saved-defaults, -header, -header-labels.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE = "key_scale"
  local MAJOR_PCS = { [0] = true, [2] = true, [4] = true, [5] = true, [7] = true, [9] = true, [11] = true }
  local SYNTH = Q.QA_PREFIX .. "Synth"

  local function round(x) return math.floor(x + 0.5) end

  local function track_ext(track, key)
    local _, v = reaper.GetSetMediaTrackInfo_String(track, "P_EXT:" .. key, "", false)
    return v or ""
  end

  local function set_key(t, take, key_idx, label)
    return A.act(t, take, function()
      state.key_idx = key_idx
      K.scale_changed("key")
    end, { label = label or "Set Key", what = "key " .. key_idx })
  end

  H.case(SUITE, "scale_pick_rewrites_targets", function(t)
    t.timeout(180)
    Q.reopen(t)
    local take = A.analyze(t, "detuned_Cmaj")
    A.select_all()
    A.act(t, take, function()
      local notes, n = A.selected_notes()
      K.bar_write("correct_mode", 2, notes, n)   -- Hard: each note one flat scale note, which follows the scale
      S.apply_envelope_to_take("Set Mode")
    end, { label = "Set Mode" })
    -- C# Major: none of the detuned C major notes is in it, so every Hard target must move (in C Major or
    -- Chromatic the nearest scale note and the nearest semitone are the same notes)
    set_key(t, take, 2)
    if state.scale_idx ~= 6 then
      A.act(t, take, function() K.scale_pick(1) end, { label = "Set Scale", what = "Chromatic" })
    end
    A.act(t, take, function() K.scale_pick(2) end, { label = "Set Scale", env = true, what = "C# Major" })
    t.eq(state.scale_idx, 1, "Major")
    t.note("status", A.status())
    -- a Hard note's target is built from the scale when the envelope is written (center_pitch keeps the detected
    -- centre): what is heard must be a C# major pitch
    for i, n in ipairs(A.notes()) do
      local samples, sr = P.read_audio(take, n.start_time, n.end_time)
      local d = n.end_time - n.start_time
      local m = samples and P.track_median(P.pitch_track(samples, sr), d * 0.2, d * 0.8)
      t.ok(m, "note " .. i .. " has a heard pitch")
      local off = P.cents(m, round(m))
      t.ok(MAJOR_PCS[(round(m) - 1) % 12] and math.abs(off) <= 15,
        string.format("Hard note %d sounds as a C# major pitch: heard %.2f (%+.0f c from %d)", i, m, off, round(m)))
    end
  end)

  H.case(SUITE, "user_scale_toggle", function(t)
    t.timeout(120)
    local take = A.open(t, "detuned_Cmaj")
    local _, ok = A.act(t, take, function() return K.user_scale_toggle(1) end, { label = "Set Scale Notes" })
    t.eq(ok, true, "K.user_scale_toggle returns true")
    t.ok(state.scale_user and K.scale_user_valid(state.scale_user), "a valid user set")
    t.note("scale_user", table.concat(state.scale_user or {}, ","))
    A.act(t, take, function() K.scale_pick(3) end, { label = "Set Scale", what = "Natural Minor" })
    t.eq(state.scale_user, nil, "a picked scale removes the user set")
  end)

  H.case(SUITE, "user_scale_busy_blocks", function(t)
    t.timeout(180)
    local take = A.open(t, "detuned_Cmaj")
    local before = A.snap(take)
    H.main(S.start_analysis)
    t.wait_frames(1)
    t.ok(A.busy(), "an analysis runs")
    local ok = H.main(K.user_scale_toggle, 3)
    t.eq(ok, false, "refused while an analysis runs")
    H.main(K.cancel_analysis)
    t.wait_frames(3)
    local after = A.snap(take)
    t.ok(after.raw == before.raw, "nothing written")
    t.eq(after.undo, before.undo, "no undo step")
  end)

  H.case(SUITE, "find_range_and_key_again", function(t)
    t.timeout(240)
    Q.reopen(t)
    local track = Q.track(SYNTH)
    local other = A.analyze(t, "steady_A3")
    set_key(t, other, 3)   -- a key picked by hand on an analysed item that is not the open one later
    local open = A.analyze(t, "scale_Cmaj")
    local record_before = track_ext(track, "fancy_pitch_track_scan")
    local other_key = P.take_data(other).key_idx
    t.eq(other_key, 3, "the other item holds the picked key D")
    H.main(K.find_again_request)
    A.wait_idle(t, 120, "Find Range and Key Again")
    t.eq(P.undo_label(), "Find Range and Key: " .. SYNTH, "undo label")
    t.ok(track_ext(track, "fancy_pitch_track_scan") ~= record_before, "the track record is replaced")
    t.note("card_info", K.card and table.concat(K.card.info or {}, " | ") or "")
    A.close_card(t)
    t.eq(P.take_data(other).key_idx, 3, "another analysed item keeps its picked key")
    t.ok(P.take_data(open), "the open item is still analysed")
  end)

  H.case(SUITE, "forget_range_and_key", function(t)
    t.timeout(180)
    -- the Synth track holds a record (the case before); clear its items, then Clear This Track forgets the record
    local track = Q.track(SYNTH)
    t.ok(track_ext(track, "fancy_pitch_track_scan") ~= "", "the track has a record")
    for _, guid in ipairs({ table.unpack(state.session_order) }) do
      local take = reaper.GetMediaItemTakeByGUID(0, guid)
      if take and reaper.GetMediaItemTake_Track(take) == track then H.main(S.clear_take_analysis, guid) end
    end
    t.wait_frames(3)
    local n, name = H.main(K.clear_track, track)
    t.wait_frames(3)
    t.note("clear_track", tostring(n) .. " " .. tostring(name))
    t.eq(P.undo_label(), "Forget Range and Key: " .. SYNTH, "undo label")
    t.eq(track_ext(track, "fancy_pitch_track_scan"), "", "the record is gone")
    A.undo(t, 1)
    t.ok(track_ext(track, "fancy_pitch_track_scan") ~= "", "undo brings the record back")
  end)

  H.case(SUITE, "sys_default_set_is_extstate_only", function(t)
    t.timeout(60)
    local undo, count = P.undo_label(), P.change_count()
    H.main(K.sys_default_set, { tighten = 0.3 })
    t.wait_frames(2)
    t.ok(reaper.HasExtState("FancyScripts", K.SYS_DEFAULT_EXT .. "tighten"), "the system default is stored")
    t.near(tonumber(reaper.GetExtState("FancyScripts", K.SYS_DEFAULT_EXT .. "tighten")), 0.3, 1e-9, "its value")
    t.eq(P.undo_label(), undo, "no undo step")
    t.eq(P.change_count(), count, "the project is not changed")
    H.main(K.sys_defaults_clear)
    t.eq(reaper.HasExtState("FancyScripts", K.SYS_DEFAULT_EXT .. "tighten"), false, "cleared")
  end)

  H.case(SUITE, "set_track_default_and_order", function(t)
    t.timeout(240)
    Q.reopen(t)
    local user = Q.user_items()[1]
    t.ok(user, "a user item")
    local user_raw = P.take_raw(user.take)
    local take = A.analyze(t, "steady_A3")
    A.select_all()
    A.act(t, take, function()
      local notes, n = A.selected_notes()
      K.bar_write("tighten", 0.7, notes, n)
      S.apply_envelope_to_take("Adjust Tighten")
    end, { label = "Adjust Tighten" })
    A.select_all()
    local _, ok = A.act(t, take, function() return K.set_track_default({ "tighten" }) end,
      { label = "Set Tighten as track default", env = false, no_envelope_check = true })
    t.eq(ok, true, "K.set_track_default returns true")
    t.ok(P.take_raw(user.take) == user_raw, "an item on another track is unchanged")
    -- order for a new item: track default, else system default, else DEFAULTS
    H.main(K.sys_default_set, { tighten = 0.3 })
    A.analyze(t, "vibrato_A3")
    t.near(S.get_effective(A.notes()[1], "tighten"), 0.7, 1e-9, "a new item on the track takes the track default")
    A.analyze(t, user.name)
    t.near(S.get_effective(A.notes()[1], "tighten"), 0.3, 1e-9, "a new item on another track takes the system default")
    H.main(K.sys_defaults_clear)
    t.wait_frames(2)
    t.near(S.get_effective(nil, "tighten"), S.DEFAULTS.tighten, 1e-9, "with no default saved: DEFAULTS")
  end)

  --- Analyses `names` (the first is the source, left open) and returns the plan of Apply Key and Scale to the others.
  local function apply_setup(t, names)
    Q.reopen(t)
    local takes = {}
    for i = #names, 1, -1 do takes[i] = A.analyze(t, names[i]) end
    set_key(t, takes[1], 5)   -- E
    local keys = { "key_idx", "scale_idx" }
    local plan = H.main(function()
      local rows = K.apply_rows()
      local ticked = {}
      for _, row in ipairs(rows) do ticked[row.id] = true end
      return K.apply_plan(K.apply_source(keys), K.apply_ticked_entries(rows, ticked), keys, false)
    end)
    return takes, plan
  end

  H.case(SUITE, "apply_to_other_items_one_undo", function(t)
    t.timeout(300)
    local names = { "steady_A3", "scale_Cmaj", "vibrato_A3", "glide_A3_E4" }
    local takes, plan = apply_setup(t, names)
    t.eq(plan.changed, 3, "three items change")
    local before = {}
    for i = 2, 4 do before[i] = P.take_raw(takes[i]) end
    H.main(K.apply_run, plan, "Key and Scale")
    A.wait_idle(t, 120, "Apply")
    t.eq(P.undo_label(), "Apply Key and Scale to 3 items", "one undo step with the count")
    for i = 2, 4 do t.eq(P.take_data(takes[i]).key_idx, 5, names[i] .. " takes the key") end
    A.undo(t, 1)
    for i = 2, 4 do t.ok(P.take_raw(takes[i]) == before[i], "one undo restores " .. names[i]) end
  end)

  H.case(SUITE, "apply_skips_items_gone", function(t)
    t.timeout(300)
    local names = { "steady_A3", "scale_Cmaj", "vibrato_A3", "glide_A3_E4" }
    local takes, plan = apply_setup(t, names)
    local gone_item = reaper.GetMediaItemTake_Item(takes[3])
    H.main(function()
      reaper.DeleteTrackMediaItem(reaper.GetMediaItem_Track(gone_item), gone_item)
      reaper.UpdateArrange()
    end)
    t.wait_frames(3)
    H.main(K.apply_run, plan, "Key and Scale")
    A.wait_idle(t, 120, "Apply")
    t.ok(state.fatal == nil, "no fatal window")
    t.note("status", A.status())
    t.note("undo", P.undo_label())
    t.eq(P.take_data(takes[2]).key_idx, 5, names[2] .. " written")
    t.eq(P.take_data(takes[4]).key_idx, 5, names[4] .. " written")
    t.ok(A.status():find("1", 1, true) ~= nil, "the summary says an item was skipped: " .. A.status())
  end)
end
