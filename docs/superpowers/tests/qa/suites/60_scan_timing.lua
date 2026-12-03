-- WEB-64: how long the Vocal Range scan (K.pre_begin / K.pre_step) takes on a high voice, now that every reading of
-- K.PRE.FINE_FROM_HZ or more is read again at K.PRE.FINE_RATE (v2.42.9). No high-voice singer is in the QA project
-- yet, so the stand-in is the user's own audio items copied onto a track with the take pitch at +12 st: the scan reads
-- the take without its pitch offset and multiplies the reading by 2 (K.open_accessor), so the same frames are read
-- again as for a voice an octave up. Its detector work per frame is heavier than a real high voice's (the search runs
-- at twice the rate over the same samples), so the high-voice figure is an upper bound.
-- Each track is heard twice: as shipped, and with the re-read switched off (K.pre_wants_fine answering false).
return function(QA)
  local H, Q = QA.H, QA.Q
  local K = QA.S.K
  local SUITE = "scan_timing"
  local COPIES = 15

  --- A new track named `name` holding COPIES copies of every user audio item, end to end, take pitch `pitch_st`.
  local function stand_in_track(t, sources, name, pitch_st)
    local track = H.main(function()
      reaper.PreventUIRefresh(1)
      reaper.InsertTrackAtIndex(reaper.CountTracks(0), false)
      local tr = reaper.GetTrack(0, reaper.CountTracks(0) - 1)
      reaper.GetSetMediaTrackInfo_String(tr, "P_NAME", name, true)
      local pos = 0
      for _ = 1, COPIES do
        for _, u in ipairs(sources) do
          local src = reaper.GetMediaItemTake_Source(u.take)
          local file = src and reaper.GetMediaSourceFileName(src) or ""
          local len = reaper.GetMediaItemInfo_Value(u.item, "D_LENGTH")
          if file ~= "" and len > 0 then
            local item = reaper.AddMediaItemToTrack(tr)
            local take = reaper.AddTakeToMediaItem(item)
            reaper.SetMediaItemTake_Source(take, reaper.PCM_Source_CreateFromFile(file))
            reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos)
            reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
            reaper.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS",
              reaper.GetMediaItemTakeInfo_Value(u.take, "D_STARTOFFS"))
            reaper.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE",
              reaper.GetMediaItemTakeInfo_Value(u.take, "D_PLAYRATE"))
            reaper.SetMediaItemTakeInfo_Value(take, "D_PITCH", pitch_st)
            pos = pos + len
          end
        end
      end
      reaper.PreventUIRefresh(-1)
      reaper.UpdateArrange()
      return tr
    end)
    t.wait_frames(5)
    return track
  end

  --- Hears `track` once (fine = false: no frame is read again). Notes <label>_* : wall seconds and seconds per
  --- minute of audio, seconds spent inside K.pre_step, reads re-done, and the range found.
  local function time_scan(t, track, label, fine)
    local audio_s = 0
    for i = 0, reaper.CountTrackMediaItems(track) - 1 do
      audio_s = audio_s + reaper.GetMediaItemInfo_Value(reaper.GetTrackMediaItem(track, i), "D_LENGTH")
    end
    local orig_step, orig_fine, orig_wants = K.pre_step, K.pre_fine, K.pre_wants_fine
    local step_s, fine_n = 0, 0
    K.pre_step = function(...)
      local t0 = reaper.time_precise()
      orig_step(...)
      step_s = step_s + reaper.time_precise() - t0
    end
    K.pre_fine = function(...)
      fine_n = fine_n + 1
      return orig_fine(...)
    end
    if not fine then K.pre_wants_fine = function() return false end end
    t.cleanup(function() K.pre_step, K.pre_fine, K.pre_wants_fine = orig_step, orig_fine, orig_wants end)

    local result = nil
    local t0 = reaper.time_precise()
    local started = H.main(K.pre_begin, { track }, { fresh = true, on_done = function(results)
      result = results[track] or false
    end })
    t.ok(started, label .. ": the scan started")
    t.wait_until(function() return result ~= nil end, 600, label .. " scan")
    local wall = reaper.time_precise() - t0
    K.pre_step, K.pre_fine, K.pre_wants_fine = orig_step, orig_fine, orig_wants
    K.track_records_pending = {}

    local function r(x, d) local m = 10 ^ d return math.floor(x * m + 0.5) / m end
    t.note(label .. "_audio_min", r(audio_s / 60, 2))
    t.note(label .. "_wall_s", r(wall, 2))
    t.note(label .. "_wall_s_per_min", r(wall / (audio_s / 60), 3))
    t.note(label .. "_step_s_per_min", r(step_s / (audio_s / 60), 3))
    t.note(label .. "_fine_reads", fine_n)
    if result then
      t.note(label .. "_range_st", tostring(result.lo_st) .. "-" .. tostring(result.hi_st))
      local frames = 0
      for _, c in pairs(result.st or {}) do frames = frames + c end
      t.note(label .. "_voiced_frames", frames)
    end
    return wall / (audio_s / 60)
  end

  H.case(SUITE, "range_scan_seconds_per_minute", function(t)
    t.timeout(1800)
    Q.reopen(t)
    -- REAPER must stay in front: with "offline when not active" the sources stop reading (README, Before a run)
    local sources = Q.user_items()   -- taken once: the stand-in tracks have no "QA " prefix either
    t.ok(#sources > 0, "user audio items to copy")
    local low = stand_in_track(t, sources, "Timing Low", 0)
    local high = stand_in_track(t, sources, "Timing High", 12)
    -- the stand-ins must not reach the project file: a build from the live project would take them in
    t.cleanup(function()
      for _, tr in ipairs({ low, high }) do
        if reaper.ValidatePtr2(0, tr, "MediaTrack*") then reaper.DeleteTrack(tr) end
      end
    end)
    time_scan(t, low, "low_fine", true)
    time_scan(t, low, "low_nofine", false)
    local high_fine = time_scan(t, high, "high_fine", true)
    time_scan(t, high, "high_nofine", false)
    t.ok(high_fine <= 1.5, string.format("high voice within 1.5 s per minute: %.3f", high_fine))
  end)

  -- A real soprano: the "Soprano (Freesound)" track (five Freesound previews, 5.6 min, sources in
  -- ~/.fancy-scripts-fixtures/soprano-set/SOURCES.md). Three scans each way; the median is kept.
  H.case(SUITE, "soprano_scan_seconds_per_minute", function(t)
    t.timeout(900)
    Q.reopen(t)
    local track = Q.track("Soprano (Freesound)")
    if not track then t.skip("no Soprano (Freesound) track in the QA project") end
    local on, off = {}, {}
    for i = 1, 3 do
      on[i] = time_scan(t, track, "sop_fine_" .. i, true)
      off[i] = time_scan(t, track, "sop_nofine_" .. i, false)
    end
    table.sort(on) table.sort(off)
    t.note("sop_fine_median_s_per_min", math.floor(on[2] * 1000 + 0.5) / 1000)
    t.note("sop_nofine_median_s_per_min", math.floor(off[2] * 1000 + 0.5) / 1000)
    t.ok(on[2] <= 1.5, string.format("soprano within 1.5 s per minute: %.3f", on[2]))
  end)
end
