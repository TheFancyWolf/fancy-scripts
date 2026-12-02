-- Layer 1, Task 9: clear, remove, clear track, clear all, rename; the window follows changes made outside it.
-- Docs: pitch-correct-clear-track, -items-multi-select, -modals, -selection-first, -side-panel, -context-menus.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE = "clear_sync"
  -- Cases that crash the script today (F-2) end the whole run: they are a suite of their own, run on their own
  local CRASH = "crash_paths"
  local SYNTH = Q.QA_PREFIX .. "Synth"

  local function track_ext(track, key)
    local _, v = reaper.GetSetMediaTrackInfo_String(track, "P_EXT:" .. key, "", false)
    return v or ""
  end

  local function listed(guid)
    for _, g in ipairs(state.session_order) do if g == guid then return true end end
    return false
  end

  H.case(SUITE, "clear_item", function(t)
    t.timeout(180)
    Q.reopen(t)
    local take, _, guid = A.analyze(t, "steady_A3")
    local after = A.act(t, take, function() return S.clear_take_analysis(guid) end,
      { label = "Clear Pitch Analysis and Envelope", data = true, no_envelope_check = true, no_roundtrip = true })
    t.eq(after.raw, "", "the data is gone")
    local env = P.parse_env_chunk(after.chunk)
    t.ok(#env.points <= 1, "the envelope holds no correction points (" .. #env.points .. ")")
    t.eq(listed(guid), false, "the item left Pitched Items")
    A.undo(t, 1)
    t.ok(P.take_raw(take) ~= "", "undo brings the data back")
    t.wait_until(function() return listed(guid) end, 3, "the list to adopt the item again")
  end)

  H.case(SUITE, "remove_from_session", function(t)
    t.timeout(120)
    local take, _, guid = A.analyze(t, "scale_Cmaj")
    A.act(t, take, function() return S.remove_take_from_session(guid) end,
      { label = "Remove scale_Cmaj from Pitched Items", data = true, no_envelope_check = true })
    t.eq(listed(guid), false, "off the list")
    t.eq(P.env(take), nil, "the Pitch envelope is removed from the take")
  end)

  H.case(SUITE, "clear_track", function(t)
    t.timeout(240)
    Q.reopen(t)
    local user = Q.user_items()[1]
    A.analyze(t, user.name)
    local user_raw = P.take_raw(user.take)
    local a = A.analyze(t, "steady_A3")
    local b = A.analyze(t, "vibrato_A3")
    local track = Q.track(SYNTH)
    t.ok(track_ext(track, "fancy_pitch_track_scan") ~= "", "the Synth track holds a record")
    local n = H.main(K.clear_track, track)
    t.wait_frames(3)
    t.eq(n, 2, "two items cleared")
    t.eq(P.undo_label(), "Clear Track: " .. SYNTH .. " (2 Items)", "undo label")
    t.eq(P.take_raw(a), "", "steady_A3 cleared"); t.eq(P.take_raw(b), "", "vibrato_A3 cleared")
    t.eq(track_ext(track, "fancy_pitch_track_scan"), "", "its record is forgotten")
    t.ok(P.take_raw(user.take) == user_raw, "the user's track is untouched")
  end)

  H.case(SUITE, "clear_all_one_undo", function(t)
    t.timeout(240)
    Q.reopen(t)
    local names = { "steady_A3", "scale_Cmaj", "detuned_Cmaj" }
    local takes, raws = {}, {}
    for i, name in ipairs(names) do takes[i] = A.analyze(t, name); raws[i] = P.take_raw(takes[i]) end
    local n = H.main(S.wipe_entire_session)
    t.wait_frames(3)
    t.eq(n, 3, "returns the item count")
    t.eq(P.undo_label(), "Clear All Pitched Items (3)", "undo label")
    for i = 1, 3 do t.eq(P.take_raw(takes[i]), "", names[i] .. " cleared") end
    A.undo(t, 1)
    for i = 1, 3 do t.ok(P.take_raw(takes[i]) == raws[i], "one undo restores " .. names[i]) end
  end)

  H.case(SUITE, "rename_take", function(t)
    t.timeout(120)
    local take, _, guid = A.analyze(t, "steady_A3")
    A.act(t, take, function() K.rename_take(guid, "QA name") end, { label = "Rename Take", no_envelope_check = true })
    t.eq(reaper.GetTakeName(take), "QA name", "REAPER's take name")
    t.wait_frames(3)
    t.eq(state.target_take_name, "QA name", "the window shows the new name")
  end)

  H.case(SUITE, "external_undo_reloads_model", function(t)
    t.timeout(180)
    Q.reopen(t)
    A.analyze(t, "detuned_Cmaj")
    local before = A.notes()[2].controls.center_pitch
    A.select({ 2 })
    H.main(function() S.nudge_selected_notes(2, "qa"); S.service_nudge_burst(true) end)
    t.wait_frames(2)
    t.near(A.notes()[2].controls.center_pitch, before + 2, 1e-6, "nudged")
    H.main(reaper.Undo_DoUndo2, 0)
    t.wait_until(function()
      local n = A.notes()[2]
      return n and math.abs(n.controls.center_pitch - before) < 1e-6
    end, 1, "the window to show the model before the nudge (10 frames)")
  end)

  H.case(CRASH, "external_item_delete", function(t)
    t.timeout(120)
    local _, item, guid = A.analyze(t, "vibrato_A3")
    H.main(function()
      reaper.DeleteTrackMediaItem(reaper.GetMediaItem_Track(item), item)
      reaper.UpdateArrange()
    end)
    t.wait_frames(10)
    t.ok(state.fatal == nil, "no fatal window")
    t.note("listed", listed(guid)); t.note("missing", state.missing_takes[guid] == true)
    t.ok((not listed(guid)) or state.missing_takes[guid], "the item leaves the list or shows as missing")
    -- The delete made no undo point, so one undo goes back to the state before the last step that made one (the
    -- analysis' last point): REAPER brings the item back as it was then. The window must agree with what came back:
    -- listed and not missing when the take holds an analysis, not listed as present otherwise.
    t.note("undo_label", P.undo_label())
    A.undo(t, 1)
    t.wait_frames(5)
    t.ok(state.fatal == nil, "no fatal window after the undo")
    local back = reaper.GetMediaItemTakeByGUID(0, guid)
    t.ok(back, "undo brings the item back")
    local has_data = back and P.take_raw(back) ~= nil and P.take_raw(back) ~= ""
    t.note("back_has_data", has_data and true or false)
    if has_data then
      t.ok(listed(guid) and not state.missing_takes[guid], "an item back with its analysis is listed")
    else
      t.ok(not (listed(guid) and not state.missing_takes[guid]), "an item back without its analysis is not listed as analysed")
    end
  end)

  -- The same, the way a user deletes: the item selected, REAPER's "Item: Remove items" (40006, the Delete key)
  H.case(SUITE, "external_item_delete_by_user_action", function(t)
    t.timeout(120)
    Q.reopen(t)
    local _, item, guid = A.analyze(t, "steady_A3")
    H.main(function()
      Q.select_items({ item })
      reaper.Main_OnCommand(40006, 0)
    end)
    t.wait_frames(10)
    t.ok(state.fatal == nil, "no fatal window")
    t.note("undo", P.undo_label())
    t.note("listed", listed(guid)); t.note("missing", state.missing_takes[guid] == true)
    A.undo(t, 1)
    t.wait_frames(5)
    t.ok(listed(guid) and not state.missing_takes[guid], "undo brings it back as a listed item")
  end)

  H.case(SUITE, "external_item_move_split_glue", function(t)
    t.timeout(180)
    Q.reopen(t)
    local take, item, guid = A.analyze(t, "detuned_Cmaj")
    local pos = reaper.GetMediaItemInfo_Value(item, "D_POSITION")
    H.main(function()
      reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos + 0.5)
      reaper.UpdateArrange()
    end)
    t.wait_frames(5)
    local stale = H.main(function() K.refresh_project_cache(); return K.envelope_check(guid) end)
    t.eq(stale, false, "after a move the envelope still matches the model")
    t.ok(P.take_data(take), "data intact after a move")
    -- split in the middle (Item: Split items at edit cursor), then glue the two halves (Item: Glue items)
    H.main(function()
      Q.select_items({ item })
      reaper.SetEditCurPos(pos + 0.5 + 2.4, false, false)
      reaper.Main_OnCommand(40012, 0)
    end)
    t.wait_frames(5)
    t.ok(state.fatal == nil, "no fatal window after a split")
    t.note("after_split_status", A.status())
    H.main(function()
      reaper.Main_OnCommand(40362, 0)   -- glue the selected items (both halves are selected after the split)
    end)
    t.wait_frames(10)
    t.ok(state.fatal == nil, "no fatal window after a glue")
    t.note("after_glue_listed", listed(guid)); t.note("after_glue_missing", state.missing_takes[guid] == true)
    t.note("after_glue_undo", P.undo_label())
  end)

  H.case(CRASH, "track_deleted", function(t)
    t.timeout(180)
    Q.reopen(t)
    -- The track and item get their own undo point, as a user's insert would: a first analysis is one undo point
    -- (v2.42.4), so without it one undo goes back to a state that never had the track (WEB-62)
    local track = H.main(function()
      reaper.Undo_BeginBlock()
      local tr = Q.add_track(Q.QA_PREFIX .. "Temp")
      Q.add_item(tr, Q.SYNTH .. "/steady_A3.wav", "temp_steady", 0)
      reaper.Undo_EndBlock("QA add temp track", -1)
      reaper.UpdateArrange()
      return tr
    end)
    local take, _, guid = A.analyze(t, "temp_steady")
    t.ok(P.take_raw(take) ~= "", "the analysis stored its data")
    H.main(function() reaper.DeleteTrack(track); reaper.UpdateArrange() end)
    t.wait_frames(10)
    t.ok(state.fatal == nil, "no fatal window when the open item's track goes")
    -- No undo point for the delete: one undo goes back past the analysis' last point (see external_item_delete),
    -- to "QA add temp track": the item is back as it was before the analysis
    t.note("undo_label", P.undo_label())
    A.undo(t, 1)
    t.wait_frames(5)
    t.ok(state.fatal == nil, "no fatal window after the undo")
    t.eq(P.undo_label(), "QA add temp track", "one undo lands on the track's own undo point")
    local back = reaper.GetMediaItemTakeByGUID(0, guid)
    t.ok(back, "undo restores the item")
    t.eq(P.take_raw(back), "", "the item is back without the analysis' data")
    t.ok(not (listed(guid) and not state.missing_takes[guid]), "an item back without its analysis is not listed as analysed")
  end)

  H.case(SUITE, "save_close_reopen_persists", function(t)
    t.timeout(240)
    Q.reopen(t)
    local take, _, guid = A.analyze(t, "detuned_Cmaj")
    A.select({ 3 })
    H.main(function() S.nudge_selected_notes(1, "qa"); S.service_nudge_burst(true) end)
    t.wait_frames(3)
    local before = A.snap(take)
    local key = state.key_idx
    H.main(Q.save)
    Q.reopen(t, true)
    local again = reaper.GetMediaItemTakeByGUID(0, guid)
    t.ok(again, "the take is there after reopening")
    local after = A.snap(again)
    t.ok(after.raw == before.raw, "the stored data is the same " .. A.first_diff(after.raw, before.raw))
    t.ok(A.env_same(after.chunk, before.chunk), "the envelope is the same " .. A.first_diff(after.chunk, before.chunk))
    A.open(t, "detuned_Cmaj")
    t.eq(state.key_idx, key, "the key is the same")
    t.ok(listed(guid), "listed after reopening")
  end)

  H.case(SUITE, "unreadable_data_is_listed_not_loaded", function(t)
    t.timeout(240)
    Q.reopen(t)
    local take, _, guid = A.analyze(t, "steady_A3")
    H.main(function()
      reaper.GetSetMediaItemTakeInfo_String(take, "P_EXT:fancy_pitch_data", "{not json", true)
      Q.save()
    end)
    Q.reopen(t, true)
    t.ok(state.fatal == nil, "no fatal window on a project with unreadable data")
    local bad = H.main(K.unreadable_guids)
    t.note("unreadable", #bad)
    t.note("listed", listed(guid))
    t.eq(#bad, 1, "one item is listed as unreadable (after reopening the project)")
    if #bad == 1 then
      local n = H.main(K.clear_unreadable)
      t.wait_frames(3)
      t.eq(n, 1, "one cleared")
      t.eq(P.undo_label(), "Clear Unreadable Pitched Items Data", "undo label")
    end
  end)

  H.case(SUITE, "selection_follows_arrange", function(t)
    t.timeout(180)
    Q.reopen(t)
    local _, _, ga = A.analyze(t, "steady_A3")
    local _, item_b, gb = A.analyze(t, "scale_Cmaj")
    A.open(t, "steady_A3")
    t.eq(state.target_take_guid, ga, "steady_A3 open")
    H.main(Q.select_items, { item_b })
    t.wait_until(function() return state.target_take_guid == gb end, 1, "the window to follow the selection")
    H.main(Q.select_items, {})
    t.wait_frames(5)
    t.eq(state.target_take_guid, gb, "an analysed item stays open when nothing is selected")
  end)
end
