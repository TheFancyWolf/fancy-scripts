-- Smoke: the whole loop works (script loaded live, probe reads REAPER, settings safety, vocals optional).
-- The selftest cases are registered only in the modes that ask for them (request.mode).
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local SECTION = P.EXT_SECTION

  H.case("smoke", "script_loaded", function(t)
    t.eq(type(S.K.correction_build), "function")
    t.eq(type(S.apply_envelope_to_take), "function", "the QA hook's extra names are there")
    t.wait_frames(30)
    t.ok(S.state.fatal == nil, "no fatal window after 30 frames")
    t.note("script_version", QA.script_version)
  end)

  if QA.mode == "selftest" then
    -- Review focus 4: the script shows its fatal window -> the run ends with a resume point
    H.case("smoke", "fatal_ends_run_with_resume_point", function(t)
      S.state.fatal = { message = "QA selftest", count = 1 }
      t.wait_frames(5)
    end)
    H.case("smoke", "after_fatal", function(t) t.ok(true) end)
  end

  if QA.mode == "selftest_die" then
    -- Review focus 2: a run that dies with the user's settings changed. The case changes a shared setting, says it
    -- is ready, and waits to be killed (the assistant force-quits REAPER; the guard passed, spec 9.3).
    H.case("smoke", "die_with_changed_settings", function(t)
      t.timeout(600)
      local before = reaper.GetExtState(SECTION, "theme_mode")
      local other = before == "match" and "fancy" or "match"
      reaper.SetExtState(SECTION, "theme_mode", other, true)
      reaper.SetExtState(SECTION, "qa_selftest_die", "1", true)
      P.write_file(QA.out_dir .. "ready", "theme_mode before='" .. before .. "' now='" .. other .. "'\n")
      while true do t.wait_frames(10) end
    end)
  end

  if QA.mode == "selftest_offline" then
    -- Review focus 3: REAPER goes to the background during a run (media offline). The case says it is ready, the
    -- assistant brings another app to the front, the case sees the media go offline; the guard before the next
    -- case must then end the run with that one reason.
    H.case("smoke", "wait_for_offline_media", function(t)
      P.write_file(QA.out_dir .. "ready", "bring another app to the front\n")
      t.wait_until(function() return not Q.media_online() end, 60, "the media to read as offline")
    end)
    H.case("smoke", "must_not_run_while_offline", function(t) t.fail("ran with media offline") end)
  end

  H.case("smoke", "ext_snapshot_roundtrip", function(t)
    local path = QA.out_dir .. "extstate.roundtrip"
    local n = t.ok(P.ext_snapshot(path), "snapshot written")
    t.note("keys", n)
    reaper.SetExtState(SECTION, "qa_probe", "1", true)
    local theme_before = reaper.GetExtState(SECTION, "theme_mode")
    reaper.SetExtState(SECTION, "theme_mode", theme_before == "match" and "fancy" or "match", true)
    local same = P.ext_equals(path)
    t.eq(same, false, "the two changes are seen")
    t.eq(P.ext_restore(path), n, "every saved key restored")
    t.eq(reaper.HasExtState(SECTION, "qa_probe"), false, "the added key is gone")
    t.eq(reaper.GetExtState(SECTION, "theme_mode"), theme_before, "the changed key is back")
    local equal, diff = P.ext_equals(path)
    t.ok(equal, "section equals the snapshot again: " .. table.concat(diff, "; "))
    os.remove(path)
  end)

  -- Review focus 5: no real vocals -> the vocal cases skip with the reason, the synthetic ones still run. The real
  -- material is the user's own tracks of the QA project (every track without the "QA " prefix).
  H.case("smoke", "vocals_missing_are_skipped", function(t)
    local items = Q.user_items()
    t.note("user_items", #items)
    if #items == 0 then t.skip("no audio item on the user's tracks of " .. Q.RPP) end
    local with_midi = 0
    for _, e in ipairs(items) do if e.midi then with_midi = with_midi + 1 end end
    t.note("user_items_with_midi", with_midi)
  end)

  H.case("smoke", "qa_project_has_the_synthetic_items", function(t)
    local G = require("gen_fixtures")
    for _, name in ipairs(G.FILES) do
      local take, item = Q.take(name)
      t.ok(take, "take " .. name)
      t.ok(reaper.GetMediaItemInfo_Value(item, "D_LENGTH") > 0, name .. " has a length")
    end
    t.ok(Q.track(Q.QA_PREFIX .. "Synth"), "the QA Synth track")
  end)

  -- Task 3 step 5: the probe reads what the script wrote
  H.case("smoke", "probe_reads_take_data_and_envelope", function(t)
    Q.reopen(t)
    local take = A.analyze(t, "steady_A3")
    local data = t.ok(P.take_data(take), "P.take_data decodes what the analysis saved")
    t.ok(type(data.notes) == "table" and #data.notes >= 1, "notes: " .. tostring(data.notes and #data.notes))
    t.note("notes", #data.notes)
    t.ok(P.take_raw(take) ~= "", "raw take data is stored")
    local env = P.env(take)
    t.note("env_points", env and #env.points or -1)
    t.ok(env ~= nil, "P.env reads the take's Pitch envelope")
    local samples, sr = P.read_audio(take, 1.0, 2.0)
    t.ok(samples, "P.read_audio: " .. tostring(sr))
    t.near(P.zero_cross_hz(samples, sr), 220, 1.0, "the item's audio is the 220 Hz fixture")
  end)
end
