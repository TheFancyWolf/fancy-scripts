-- QA actions: what the cases share. Every step goes through the script's own functions (the ones its UI handlers
-- call) or through REAPER, the way a user would get there. Runs inside REAPER only.
--   local A = require("actions")(S, P, Q)

local H = require("harness")

return function(S, P, Q)
  local A = {}
  local K, state = S.K, S.state

  -----------------------------------------------------------------------------
  -- 1. WAITING
  -----------------------------------------------------------------------------

  --- Is the script in the middle of something that spans frames (an analysis, a batch, hearing a track)?
  function A.busy()
    return state.is_analyzing or K.batch ~= nil or state.pre ~= nil
  end

  --- Waits until the script is idle; fails with `what` after `timeout_s`.
  function A.wait_idle(t, timeout_s, what)
    t.wait_until(function() return not A.busy() end, timeout_s or 60, what or "the script to be idle")
    t.wait_frames(2)
  end

  --- The status line's text now ("" when none).
  function A.status()
    local s = state.status
    if type(s) == "table" then return s.text or "" end
    return tostring(s or "")
  end

  -----------------------------------------------------------------------------
  -- 2. OPENING AND ANALYSING AN ITEM
  -----------------------------------------------------------------------------

  --- Opens the take named `name` the way a user does: selects its item in REAPER and waits for the window to
  --- follow the selection. Returns take, item, guid.
  function A.open(t, name)
    local take, item = Q.take(name)
    if not take then t.fail("no take named " .. tostring(name) .. " in the QA project") end
    local guid = P.take_guid(take)
    H.main(Q.select_items, { item })
    t.wait_until(function() return state.target_take_guid == guid end, 5, "the window to open " .. name)
    t.wait_frames(2)
    return take, item, guid
  end

  --- Closes the Analysis card as Esc does (nothing written), if one is open.
  function A.close_card(t)
    if K.card then
      K.card_close(false)
      t.wait_frames(2)
    end
  end

  --- Opens `name` and analyses it with `values` (nil: the Settings' values, as the Analyze button does). Waits for
  --- the analysis to end, closes the Analysis card. Returns take, item, guid.
  --- opts.timeout_s: how long the analysis may take (default 60); opts.keep_card: leave the card open.
  function A.analyze(t, name, values, opts)
    opts = opts or {}
    local take, item, guid = A.open(t, name)
    A.close_card(t)
    H.main(S.start_analysis, values)
    t.wait_frames(1)
    if not A.busy() and not state.session_takes[guid] then
      t.fail("the analysis of " .. name .. " did not start: " .. A.status())
    end
    A.wait_idle(t, opts.timeout_s or 60, "the analysis of " .. name)
    t.ok(state.fatal == nil, "no fatal window after analysing " .. name)
    if not opts.keep_card then A.close_card(t) end
    return take, item, guid
  end

  -----------------------------------------------------------------------------
  -- 3. NOTES
  -----------------------------------------------------------------------------

  --- The open item's notes (state.notes; a new table after every reload).
  function A.notes() return state.notes or {} end

  --- Selects exactly the notes `idxs` (1-based), the first one the primary, as a click and Shift-clicks do.
  --- An empty list clears the selection.
  function A.select(idxs)
    state.selected_notes = {}
    for _, i in ipairs(idxs) do state.selected_notes[i] = true end
    state.selected_note = idxs[1]
  end

  function A.select_all()
    local all = {}
    for i = 1, #A.notes() do all[i] = i end
    A.select(all)
  end

  --- The selected note tables and their count, in index order (what K.bar_write takes).
  function A.selected_notes()
    local list = {}
    local notes = A.notes()
    for i = 1, #notes do
      if state.selected_notes[i] then list[#list + 1] = notes[i] end
    end
    return list, #list
  end

  -----------------------------------------------------------------------------
  -- 4. AN ACTION AND ITS STANDING CHECKS (plan, Tasks 6 to 9)
  -----------------------------------------------------------------------------

  --- What a case compares before and after an action: the take's Pitch envelope chunk, its stored data, the undo
  --- label and the project's change count.
  function A.snap(take)
    if take and not reaper.ValidatePtr2(0, take, "MediaItem_Take*") then
      return { chunk = "<take gone>", raw = "<take gone>", undo = P.undo_label(), count = P.change_count() }
    end
    return { chunk = P.env_chunk(take) or "", raw = P.take_raw(take), undo = P.undo_label(),
             count = P.change_count() }
  end

  --- The first line where two texts differ, for a failure message: "line N: 'a' vs 'b'" (or "" when equal).
  function A.first_diff(a, b)
    if a == b then return "" end
    if not a:find("\n") and not b:find("\n") then   -- one long line (the stored model): around the first difference
      local na, nb = a:gsub('"auto_none":false,?', ""), b:gsub('"auto_none":false,?', "")
      local i = 1
      while i <= #na and na:sub(i, i) == nb:sub(i, i) do i = i + 1 end
      return string.format("at char %d of %d/%d (auto_none dropped): '%s' vs '%s'", i, #na, #nb,
        na:sub(math.max(1, i - 60), i + 80), nb:sub(math.max(1, i - 60), i + 80))
    end
    local la, lb = {}, {}
    for line in (a .. "\n"):gmatch("([^\n]*)\n") do la[#la + 1] = line end
    for line in (b .. "\n"):gmatch("([^\n]*)\n") do lb[#lb + 1] = line end
    for i = 1, math.max(#la, #lb) do
      if la[i] ~= lb[i] then
        return string.format("line %d of %d/%d: '%s' vs '%s'", i, #la, #lb, tostring(la[i]):sub(1, 120),
          tostring(lb[i]):sub(1, 120))
      end
    end
    return "same lines, different bytes"
  end

  --- Whether two Pitch envelope chunks hold the same envelope: every line other than a point equal, and the points
  --- equal as numbers (REAPER writes a zero value as "0" or "-0" depending on the path; they are the same point).
  function A.env_same(a, b)
    if a == b then return true end
    local function split(chunk)
      local rest, pts = {}, {}
      for line in (chunk .. "\n"):gmatch("%s*([^\n]-)%s*\n") do
        local nums = line:match("^PT%s+(.*)$")
        if nums then
          local list = {}
          for n in nums:gmatch("%S+") do list[#list + 1] = tonumber(n) end
          pts[#pts + 1] = list
        elseif line ~= "" then
          rest[#rest + 1] = line
        end
      end
      return table.concat(rest, "\n"), pts
    end
    local ra, pa = split(a)
    local rb, pb = split(b)
    if ra ~= rb or #pa ~= #pb then return false end
    for i = 1, #pa do
      if #pa[i] ~= #pb[i] then return false end
      for k = 1, #pa[i] do
        if pa[i][k] ~= pb[i][k] then return false end
      end
    end
    return true
  end

  --- Whether two stored models are the same: byte for byte, or decoded and equal, an explicit "auto_none":false
  --- counting as absent (the script reads an absent auto_none as false, K.analysis_values).
  --- Exactly equal, except two differences seen after a reload (2026-11-29, diag-2): a note's avg_note may come back
  --- one unit off in its 10th digit (features recomputed), and analysis.auto_none = false may be written out (the
  --- script reads an absent auto_none as false). Everything else must be equal as decoded.
  local function deep_same(x, y, key)
    if type(x) == "number" and type(y) == "number" then
      if key == "avg_note" then return math.abs(x - y) <= 1e-6 end
      return x == y
    end
    if type(x) ~= "table" or type(y) ~= "table" then return x == y end
    for k, v in pairs(x) do
      local skip = key == "analysis" and k == "auto_none" and v == false and y[k] == nil
      if not skip and not deep_same(v, y[k], k) then return false end
    end
    for k, v in pairs(y) do
      if x[k] == nil and not (key == "analysis" and k == "auto_none" and v == false) then return false end
    end
    return true
  end

  function A.data_same(a, b)
    if a == b then return true end
    local JSON = require("json")
    local ok_a, da = pcall(JSON.decode, a)
    local ok_b, db = pcall(JSON.decode, b)
    if not (ok_a and ok_b) or type(da) ~= "table" or type(db) ~= "table" then return false end
    return deep_same(da, db, nil)
  end

  --- Undo (n times, default 1) or redo as REAPER's own commands do it, then lets the script follow the change.
  function A.undo(t, n)
    for _ = 1, n or 1 do H.main(reaper.Undo_DoUndo2, 0) end
    t.wait_frames(4)
  end
  function A.redo(t, n)
    for _ = 1, n or 1 do H.main(reaper.Undo_DoRedo2, 0) end
    t.wait_frames(4)
  end

  --- Runs `fn` (the script's own action function, called in the main state) on the open item `take`, waits until the
  --- script is idle, then checks what every action must do:
  ---   expect.label   the undo label it must leave on top (nil: it must add no undo point and change nothing)
  ---   expect.points  how many undo points it adds (default 1; a first analysis adds 2)
  ---   expect.env / expect.data  true: the envelope / the stored data must change; false: must not; nil: either
  ---   expect.no_roundtrip  skip the undo / redo check (when a case does its own)
  --- With a label: the envelope matches the model (K.envelope_check), `points` undos give back the envelope and the
  --- data byte for byte and the earlier undo label, the same number of redos give back what the action wrote.
  --- Always: no fatal window. Returns the snapshot after the action, then fn's own return values.
  function A.act(t, take, fn, expect)
    expect = expect or {}
    local guid = take and P.take_guid(take)
    local before = A.snap(take)
    local out = table.pack(H.main(fn))
    t.wait_frames(2)
    A.wait_idle(t, expect.timeout_s or 60, "the action to finish")
    local after = A.snap(take)
    local what = expect.what or tostring(expect.label)
    if expect.label == nil then
      t.eq(after.undo, before.undo, what .. ": no undo point may be added")
      t.ok(A.env_same(after.chunk, before.chunk), what .. ": the envelope must not change")
      t.ok(A.data_same(after.raw, before.raw), what .. ": the stored data must not change")
    else
      t.eq(after.undo, expect.label, what .. ": undo label")
      if expect.env == true then t.ok(not A.env_same(after.chunk, before.chunk), what .. ": the envelope must change") end
      if expect.env == false then t.ok(A.env_same(after.chunk, before.chunk), what .. ": the envelope must not change") end
      if expect.data == true then t.ok(not A.data_same(after.raw, before.raw), what .. ": the stored data must change") end
      if expect.data == false then t.ok(A.data_same(after.raw, before.raw), what .. ": the stored data must not change") end
      if guid and not expect.no_envelope_check then
        local stale = H.main(function()
          K.refresh_project_cache()
          return K.envelope_check(guid)
        end)
        t.eq(stale, false, what .. ": the envelope matches the model (K.envelope_check)")
      end
      if not expect.no_roundtrip then
        local n = expect.points or 1
        A.undo(t, n)
        local undone = A.snap(take)
        t.eq(undone.undo, before.undo, what .. ": " .. n .. " undo(s) reach the earlier undo point")
        t.ok(A.env_same(undone.chunk, before.chunk), what .. ": undo gives back the envelope byte for byte "
          .. A.first_diff(undone.chunk, before.chunk))
        t.ok(A.data_same(undone.raw, before.raw), what .. ": undo gives back the stored data byte for byte "
          .. A.first_diff(undone.raw, before.raw))
        A.redo(t, n)
        local redone = A.snap(take)
        t.eq(redone.undo, expect.label, what .. ": redo comes back to the action")
        t.ok(A.env_same(redone.chunk, after.chunk), what .. ": redo gives back the envelope " .. A.first_diff(redone.chunk, after.chunk))
        t.ok(A.data_same(redone.raw, after.raw), what .. ": redo gives back the stored data " .. A.first_diff(redone.raw, after.raw))
      end
    end
    t.ok(state.fatal == nil, what .. ": no fatal window")
    return after, table.unpack(out, 1, out.n)
  end

  return A
end
