-- Task 12, terminal cases: each ends the script, so each is its own run (request.suites = { "terminal" },
-- from = the case), and a "check" case in the next run (mode "run", suites { "terminal_check" }) reads what it left.
-- Run A of batch_interrupted / single_interrupted writes out/<run>/ready; the assistant then starts the runner's
-- action again, which ends the running instance (set_action_options(1)): the script's atexit path runs.
return function(QA)
  local H, S, P, Q, A = QA.H, QA.S, QA.P, QA.Q, QA.A
  local K, state = S.K, S.state
  local SUITE, CHECK = "terminal", "terminal_check"
  local STATE_FILE = Q.DIR .. "/terminal_state.json"
  local JSON = QA.JSON

  local function save_state(t, tbl)
    P.write_file(STATE_FILE, JSON.encode(tbl))
    t.note("saved_state", STATE_FILE)
  end

  local function load_state(t)
    local text = P.read_file(STATE_FILE)
    if not text then t.skip("no terminal state: run the terminal case first") end
    return JSON.decode(text)
  end

  -- The window closes during an analysis (the window-closed path of loop(), as the window's close button does)
  H.case(SUITE, "window_close_mid_analysis", function(t)
    t.timeout(300)
    Q.reopen(t)
    local take = A.open(t, "long_10min")
    local before = A.snap(take)
    H.main(S.start_analysis)
    t.wait_until(function() return state.is_analyzing and not state.pre end, 200, "the analysis proper")
    t.wait_frames(20)
    local mid = A.snap(take)
    S.K.qa_quit = true
    t.wait_frames(10)
    t.eq(state.is_analyzing, false, "the analysis stopped with the window")
    t.eq(K.card, nil, "the Analysis card went with the window")
    local after = A.snap(take)
    t.ok(after.raw == before.raw, "no data written")
    t.eq(after.undo, mid.undo, "no undo step added after the close")
    t.eq(H.main(K.tone_find), nil, "no tone left on the Monitoring FX chain")
  end)

  -- A batch of 6 is interrupted by ending the script after 2 items
  H.case(SUITE, "batch_interrupted_keeps_finished", function(t)
    t.timeout(900)
    Q.reopen(t)
    local names = { "steady_A3", "scale_Cmaj", "detuned_Cmaj", "vibrato_A3", "glide_A3_E4", "octave_jump" }
    local items, guids = {}, {}
    for i, name in ipairs(names) do
      local take, item = Q.take(name)
      items[i], guids[i] = item, P.take_guid(take)
    end
    H.main(Q.select_items, items)
    t.wait_frames(3)
    H.main(function() K.batch_start(K.batch_selection().takes) end)
    t.wait_until(function() return K.batch and #K.batch.done >= 2 end, 600, "two items of the batch to finish")
    local done = {}
    for _, d in ipairs(K.batch.done) do done[#done + 1] = d.guid end
    save_state(t, { kind = "batch", guids = guids, names = names, done = done, undo_before = P.undo_label() })
    P.write_file(QA.out_dir .. "ready", "start the runner action again now\n")
    t.timeout(3600)
    while true do t.wait_frames(10) end
  end)

  -- One analysis is interrupted by ending the script
  H.case(SUITE, "script_ended_mid_single_analysis", function(t)
    t.timeout(900)
    Q.reopen(t)
    local take, _, guid = A.open(t, "long_10min")
    H.main(S.start_analysis)
    t.wait_until(function() return state.is_analyzing and not state.pre end, 300, "the analysis proper")
    t.wait_frames(10)
    save_state(t, { kind = "single", guids = { guid }, names = { "long_10min" }, done = {}, undo_before = P.undo_label(),
                    raw_before = P.take_raw(take) })
    P.write_file(QA.out_dir .. "ready", "start the runner action again now\n")
    t.timeout(3600)
    while true do t.wait_frames(10) end
  end)

  -- Run B: what the interrupted run left (the project as it was saved by nobody: the runner reopens it only when
  -- asked, so this check runs with keep_file and reads the live project the dead instance left)
  H.case(CHECK, "interrupted_left_a_clean_state", function(t)
    local st = load_state(t)
    t.note("kind", st.kind)
    -- the batch goes on between the "ready" mark and the end of the script: every item finished by then is kept
    -- (the ones marked done at least), every other item has nothing stored
    local marked = {}
    for _, g in ipairs(st.done or {}) do marked[g] = true end
    local stored, list = 0, {}
    for i, guid in ipairs(st.guids) do
      local take = reaper.GetMediaItemTakeByGUID(0, guid)
      t.ok(take, st.names[i] .. " is in the project")
      local raw = P.take_raw(take)
      if raw ~= "" then
        stored = stored + 1
        list[#list + 1] = st.names[i]
        t.ok(P.take_data(take), st.names[i] .. ": what is stored decodes")
      elseif marked[guid] then
        t.fail(st.names[i] .. " finished before the end but nothing is stored")
      end
    end
    t.note("stored", table.concat(list, ", "))
    if st.kind == "batch" then t.ok(stored < #st.guids, "the batch was interrupted: not every item is stored") end
    if st.kind == "batch" then
      -- pitch-correct-analyze-selected.md: every way a batch stops writes the finished items as one undo step,
      -- "Analyze Pitch (N items)" (the plan's "(interrupted)" is only the label of a block a failed write left open)
      t.eq(P.undo_label(), string.format("Analyze Pitch (%d %s)", stored, stored == 1 and "item" or "items"),
        "the finished items are one undo step")
    else
      t.eq(P.undo_label(), st.undo_before, "no undo step added")
    end
    t.eq(H.main(K.tone_find), nil, "no tone left")
    os.remove(STATE_FILE)
  end)
end
