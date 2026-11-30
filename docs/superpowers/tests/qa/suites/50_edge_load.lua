-- Layer 5, Task 12: unusual items (start offset, play rate, reversed, looped, item pitch, two takes, MIDI, empty,
-- offline, 40 ms, a folder with a twin take name) and load (10 minutes, a batch of 50, frame time, memory).
return function(QA)
  local H, S, P, Q, A, JSON = QA.H, QA.S, QA.P, QA.Q, QA.A, QA.JSON
  local K, state = S.K, S.state
  local SUITE = "edge_load"
  local E = require("edge_items")
  local TOL_CENTS, EDGE_S = 15, 0.030

  local truth = nil
  local function detuned_truth(t)
    if not truth then
      local text = P.read_file(Q.SYNTH .. "/truth.json")
      if not text then t.fail("no truth.json") end
      truth = JSON.decode(text)["detuned_Cmaj.wav"]
    end
    return truth
  end

  --- What the item plays of detuned_Cmaj, in item time and heard pitch: { { t0, t1, midi } }.
  local function expected_notes(t, spec, item_len)
    local tr = detuned_truth(t)
    local rate = spec.rate or 1
    local shift = (spec.pitch or 0) + ((spec.rate and not spec.preserve) and 12 * math.log(rate, 2) or 0)
    local src_len = tr.seconds
    local out = {}
    local copies = spec.loop_x or 1
    for c = 0, copies - 1 do
      for _, seg in ipairs(tr.segments) do
        local s0, s1 = seg.t0, seg.t1
        if spec.reverse then s0, s1 = src_len - seg.t1, src_len - seg.t0 end
        s0, s1 = s0 - (spec.offset or 0), s1 - (spec.offset or 0)
        local t0, t1 = s0 / rate + c * src_len / rate, s1 / rate + c * src_len / rate
        if t1 > 0.05 and t0 < item_len - 0.05 then
          out[#out + 1] = { t0 = math.max(0, t0), t1 = math.min(item_len, t1), midi = P.hz_to_midi(seg.hz) + shift }
        end
      end
    end
    table.sort(out, function(a, b) return a.t0 < b.t0 end)
    return out
  end

  local function frames_median(data, t0, t1)
    local list = {}
    for _, f in ipairs(data.results or {}) do
      if f.note and f.time >= t0 and f.time <= t1 then list[#list + 1] = f.note end
    end
    return P.median(list)
  end

  for _, spec in ipairs(E.ITEMS) do
    H.case(SUITE, "edge_" .. spec.name:gsub("^edge_", "") .. "_analyze_and_correct", function(t)
      t.timeout(300)
      if spec == E.ITEMS[1] then Q.reopen(t) end
      if spec.midi or spec.empty or spec.offline then
        -- not analysable: a clear refusal, nothing written, no error
        local item
        if spec.empty then
          for i = 0, reaper.CountMediaItems(0) - 1 do
            local it = reaper.GetMediaItem(0, i)
            local _, notes = reaper.GetSetMediaItemInfo_String(it, "P_NOTES", "", false)
            if notes == spec.name then item = it end
          end
        else
          item = select(2, Q.take(spec.name))
        end
        t.ok(item, "the item is in the project")
        H.main(Q.select_items, { item })
        if spec.offline then
          H.main(reaper.Main_OnCommand, 40440, 0)   -- Item: Set selected media temporarily offline
          t.cleanup(function()
            Q.select_items({ item })
            reaper.Main_OnCommand(40439, 0)         -- Item: Set selected media online
          end)
        end
        local undo = P.undo_label()
        t.wait_frames(4)
        local open_before = state.target_take_guid
        if spec.offline then
          -- an audio item that is offline: it opens, and Analyze says why it cannot read it
          H.main(S.start_analysis)
          t.wait_frames(2)
          A.wait_idle(t, 60, "the refusal")
          A.close_card(t)
          local take = Q.take(spec.name)
          t.eq(P.take_raw(take), "", "nothing stored on the offline item")
          t.eq(A.status(), "Couldn't read this item's audio. Check that its media is online, then try again.",
            "the status line says why")
        else
          -- a MIDI or empty item cannot be opened: the window says why (the Analyze button is gated on it)
          t.ok(state.selection_issue ~= nil, "the window names the selection issue: " .. tostring(state.selection_issue))
          t.eq(state.target_take_guid, open_before, "the open item does not change to it")
        end
        t.note("status", A.status())
        t.ok(state.fatal == nil, "no fatal window")
        t.eq(P.undo_label(), undo, "no undo step")
        return
      end
      local take, item = Q.take(spec.name)
      t.ok(take, "edge item " .. spec.name)
      local item_len = reaper.GetMediaItemInfo_Value(item, "D_LENGTH")
      A.analyze(t, spec.name, nil, { timeout_s = 240 })
      local data = P.take_data(take)
      t.ok(data, "analysed")
      local want = expected_notes(t, spec, item_len)
      local notes = data.notes
      t.note("notes", #notes); t.note("expected_notes", #want)
      if spec.len and spec.len < 0.1 then
        t.note("short_item_notes", #notes)   -- a 40 ms item: no note is expected, no error allowed
        return
      end
      -- (a) detection in the item's own timeline and heard pitch
      local worst_c, worst_t, list = 0, 0, {}
      for i, w in ipairs(want) do
        local d = w.t1 - w.t0
        local m = frames_median(data, w.t0 + d * 0.25, w.t1 - d * 0.25)
        local c = m and P.cents(m, w.midi) or 999
        worst_c = math.max(worst_c, math.abs(c))
        local best
        for _, n in ipairs(notes) do
          if n.end_time > w.t0 and n.start_time < w.t1 then
            local dt = math.max(math.abs(n.start_time - w.t0), math.abs(n.end_time - w.t1))
            if not best or dt < best then best = dt end
          end
        end
        worst_t = math.max(worst_t, best or 9)
        list[#list + 1] = string.format("%d:%+.0fc/%.0fms", i, c, (best or 9) * 1000)
      end
      t.note("per_note", table.concat(list, " "))
      t.ok(worst_c <= TOL_CENTS, string.format("detected pitch matches what the item plays (worst %.1f c)", worst_c))
      t.ok(worst_t <= EDGE_S * (spec.rate and 1 / spec.rate or 1) + 0.001,
        string.format("note times match the item's own timeline (worst %.0f ms)", worst_t * 1000))
      -- (b) corrected: quantize to semitones (chromatic) at Tighten 100, the sound lands on each target
      H.main(function()
        A.select_all(); K.note_action("snap")
        A.select_all()
        local sel, n = A.selected_notes()
        K.bar_write("tighten", 1, sel, n)
        S.apply_envelope_to_take("Adjust Tighten")
      end)
      t.wait_frames(4)
      local worst = 0
      list = {}
      for _, n in ipairs(A.notes()) do
        if n.end_time - n.start_time >= 0.2 then
          local samples, sr = P.read_audio(take, n.start_time, n.end_time)
          t.ok(samples, "audio read: " .. tostring(sr))
          local m = P.track_median(P.pitch_track(samples, sr), (n.end_time - n.start_time) * 0.2,
            (n.end_time - n.start_time) * 0.8)
          local c = m and P.cents(m, n.controls.center_pitch) or 999
          worst = math.max(worst, math.abs(c))
          list[#list + 1] = string.format("%.2fs:%+.0fc", n.start_time, c)
        end
      end
      t.note("corrected_per_note", table.concat(list, " "))
      t.note("corrected_worst_cents", worst)
      t.ok(worst <= TOL_CENTS, string.format("the corrected sound lands on target (worst %.1f c)", worst))
      -- the envelope just written reads as current (K.envelope_check compares in take time too)
      local guid = P.take_guid(take)
      local stale = H.main(function() K.refresh_project_cache(); return K.envelope_check(guid) end)
      t.ok(not stale, "the written envelope matches the model (K.envelope_check)")
    end)
  end

  H.case(SUITE, "twin_take_name_in_a_folder", function(t)
    t.timeout(180)
    local child = Q.track(Q.QA_PREFIX .. "Child")
    local item = reaper.GetTrackMediaItem(child, 0)
    local take = reaper.GetActiveTake(item)
    local guid = P.take_guid(take)
    H.main(Q.select_items, { item })
    t.wait_until(function() return state.target_take_guid == guid end, 5, "the child item to open")
    H.main(S.start_analysis)
    t.wait_frames(2)
    A.wait_idle(t, 120, "the analysis")
    A.close_card(t)
    t.ok(P.take_data(take), "the child item is analysed")
    local synth = Q.take("detuned_Cmaj")   -- the first one by name: the Synth track's
    t.ok(synth ~= take, "the twin on the Synth track is another take")
    t.eq(P.take_raw(synth), "", "and it is untouched")
  end)

  H.case(SUITE, "second_project_tab_is_ignored", function(t)
    t.skip("not covered: the runner's guard forbids a second project tab during a run")
  end)

  H.case(SUITE, "cache_folder_bounded", function(t)
    t.skip("not applicable: the script writes no cache folder (Scripts/_fancy_pitch_cache is not created by it)")
  end)

  H.case(SUITE, "long_file_analysis_time", function(t)
    t.timeout(1200)
    Q.reopen(t)
    local take = A.open(t, "long_10min")
    local t0 = reaper.time_precise()
    H.main(S.start_analysis)
    t.wait_frames(2)
    QA.frame.max_dt = 0
    local worst_frame = 0
    t.wait_until(function()
      worst_frame = math.max(worst_frame, QA.frame.dt)
      return not A.busy()
    end, 1100, "the 10-minute analysis")
    local secs = reaper.time_precise() - t0
    A.close_card(t)
    t.note("analysis_s", math.floor(secs * 10 + 0.5) / 10)
    t.note("worst_frame_ms", math.floor(worst_frame * 1000 + 0.5))
    t.ok(P.take_data(take), "analysed")
    t.note("notes", #P.take_data(take).notes)
    t.ok(worst_frame <= 0.25, string.format("the window stays responsive: worst frame %.0f ms", worst_frame * 1000))
  end)

  H.case(SUITE, "batch_50_items", function(t)
    t.timeout(1800)
    Q.reopen(t)
    local load = Q.track(Q.QA_PREFIX .. "Load")
    local items = {}
    for i = 0, reaper.CountTrackMediaItems(load) - 1 do items[#items + 1] = reaper.GetTrackMediaItem(load, i) end
    t.eq(#items, E.LOAD_COPIES, "50 items on the Load track")
    H.main(Q.select_items, items)
    t.wait_frames(3)
    local entries = H.main(function() return K.batch_selection().takes end)
    local t0 = reaper.time_precise()
    collectgarbage("collect")
    local mem0, peak, worst_frame = collectgarbage("count"), 0, 0
    H.main(K.batch_start, entries)
    t.wait_frames(2)
    t.wait_until(function()
      peak = math.max(peak, collectgarbage("count"))
      worst_frame = math.max(worst_frame, QA.frame.dt)
      return not A.busy()
    end, 1700, "the batch of 50")
    local secs = reaper.time_precise() - t0
    A.close_card(t)
    t.note("batch_s", math.floor(secs + 0.5))
    t.note("lua_mem_start_kb", math.floor(mem0)); t.note("lua_mem_peak_kb", math.floor(peak))
    t.note("worst_frame_ms", math.floor(worst_frame * 1000 + 0.5))
    t.eq(P.undo_label(), "Analyze Pitch (50 items)", "one undo step for the batch")
    local stored = 0
    for _, it in ipairs(items) do if P.take_raw(reaper.GetActiveTake(it)) ~= "" then stored = stored + 1 end end
    t.eq(stored, 50, "all 50 stored")
  end)

  H.case(SUITE, "frame_time_with_big_session", function(t)
    t.timeout(300)
    -- the 50 analysed items of the case before are in Pitched Items; one is open
    A.open(t, "load_25")
    local dts = {}
    for i = 1, 300 do
      t.wait_frames(1)
      dts[i] = QA.frame.dt
    end
    table.sort(dts)
    t.note("session_items", #state.session_order)
    t.note("median_frame_ms", math.floor(P.median(dts) * 1000 + 0.5))
    t.note("worst_frame_ms", math.floor(dts[#dts] * 1000 + 0.5))
    t.ok(P.median(dts) <= 0.05, "median frame under 50 ms with 50 listed items")
  end)
end
