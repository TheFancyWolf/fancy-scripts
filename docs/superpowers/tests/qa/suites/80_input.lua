-- Layer 4, Task 13: the input server for the real-mouse pass (request.mode = "input", suites = { "input" }).
-- It opens detuned_Cmaj analysed, then every 5 frames writes out/layout.json (where things are on screen, in ImGui
-- screen coordinates) and out/state.json (what the script holds), and obeys out/cmd.json (deleted once read):
--   { "do": "select", "idx": n } | { "do": "reset" } | { "do": "theme", "mode": "fancy"|"match" } | { "do": "quit" }
-- The assistant clicks with the reaper-screenshot scripts and checks state.json and a screenshot (input_cases.md).
return function(QA)
  if QA.mode ~= "input" then return end
  local H, S, P, Q, A, JSON = QA.H, QA.S, QA.P, QA.Q, QA.A, QA.JSON
  local K, state = S.K, S.state
  local OUT = QA.here .. "out/"

  local function rect_of_note(map, n)
    local function x(tt) return map.px + (tt - map.vt0) / (map.vt1 - map.vt0) * map.w end
    local function y(p) return map.py + map.h - ((p - map.min) / map.range) * map.h end
    local cp = n.controls.center_pitch
    return { x1 = x(n.start_time), y1 = y(cp + 0.5), x2 = x(n.end_time), y2 = y(cp - 0.5) }
  end

  local function write_layout()
    local map = state.draw_cache and state.draw_cache.map
    local notes = {}
    if map and map.w and map.w > 0 then
      for i, n in ipairs(A.notes()) do
        local r = rect_of_note(map, n)
        r.idx = i
        notes[#notes + 1] = r
      end
    end
    local c = K.canvas_rect
    P.write_file(OUT .. "layout.json", JSON.encode(P.json_clean({
      canvas = c and { x = c.x, y = c.y, w = c.w, h = c.h } or nil,
      note_area = map and { x = map.px, y = map.py, w = map.w, h = map.h } or nil,
      notes = notes,
      note_bar = state.note_bar_rect,
    })))
  end

  local function write_state()
    local sel = {}
    for i in pairs(state.selected_notes or {}) do sel[#sel + 1] = i end
    table.sort(sel)
    local notes = {}
    for i, n in ipairs(A.notes()) do
      notes[#notes + 1] = { idx = i, target = n.controls.center_pitch, tighten = n.controls.tighten,
                            tolerance = n.controls.tolerance, slide_in = n.controls.slide_in,
                            points = K.points_count(n) }
    end
    P.write_file(OUT .. "state.json", JSON.encode(P.json_clean({
      time = reaper.time_precise(),
      selected = sel, primary = state.selected_note, notes = notes,
      modal = (state.confirm and state.confirm.id) or (K.card and "analysis_card") or nil,
      status = A.status(), undo = P.undo_label(), redo = P.redo_label(),
      edit_cursor = reaper.GetCursorPosition(), playing = reaper.GetPlayState() & 1 == 1,
      theme_mode = reaper.GetExtState("FancyScripts", "theme_mode"),
      edit_mode = K.edit_mode, target = state.target_take_name,
    })))
  end

  local function read_cmd()
    local text = P.read_file(OUT .. "cmd.json")
    if not text then return nil end
    os.remove(OUT .. "cmd.json")
    local ok, cmd = pcall(JSON.decode, text)
    return ok and cmd or nil
  end

  H.case("input", "input_server", function(t)
    t.timeout(4 * 3600)
    Q.reopen(t)
    A.analyze(t, "detuned_Cmaj")
    local frame = 0
    while true do
      t.wait_frames(1)
      frame = frame + 1
      if frame % 5 == 0 then
        H.main(write_layout)
        H.main(write_state)
      end
      local cmd = read_cmd()
      if cmd then
        t.note("last_cmd", cmd["do"])
        if cmd["do"] == "quit" then break end
        if cmd["do"] == "select" then A.select({ tonumber(cmd.idx) or 1 }) end
        if cmd["do"] == "reset" then Q.reopen(t); A.analyze(t, "detuned_Cmaj") end
        if cmd["do"] == "theme" then reaper.SetExtState("FancyScripts", "theme_mode", cmd.mode or "fancy", true) end
      end
    end
  end)
end
