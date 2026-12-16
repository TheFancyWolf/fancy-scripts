-- Run from the repo root: lua docs/superpowers/tests/track_meter_spec.lua
local SCRIPT = "Metering/Fancy_Selected Track Meter.lua"

-- Names ReaImGui 0.10 no longer has (Dear ImGui renamed them to TabSelected / TabDimmed / TabDimmedSelected)
local MISSING = { ImGui_Col_TabActive = true, ImGui_Col_TabUnfocused = true, ImGui_Col_TabUnfocusedActive = true }

local function amp(db) return 10 ^ (db / 20) end

-- Loads a fresh copy of the script against a stubbed `reaper`. env is what the stub answers with:
--   now, play_state, play_pos   clock and transport
--   selected, master_selected   the selected normal track (a table) and whether the master is selected
--   levels                      Track_GetPeakInfo by channel (0, 1 peak; 1024, 1025 loudness), linear
--   tap_levels                  the same for a hidden track, by its point id; a point with no entry reads levels
--   visible                     what ImGui_Begin answers for the main window
--   docked                      what ImGui_IsWindowDocked answers
--   shortcuts, held             ImGui_Shortcut(ctx, chord, flags) answers true when shortcuts[chord] is set, or
--                               when held[chord] is set and flags has the repeat bit (a held key repeating).
--                               Keys (ImGui_Key_*) answer distinct integers, mods (ImGui_Mod_*) high bits.
--   chords                      every chord passed to ImGui_Shortcut, in call order
--   click                       ImGui_Button answers true when its label, up to ## or ###, or its whole label
--                               (for buttons with no text: "##close", "###lock") equals click;
--                               ImGui_InvisibleButton answers true when its id equals click
--   win_w, win_h                what ImGui_GetWindowWidth and ImGui_GetContentRegionAvail answer (default 360 x 720)
--   deferred                    set by reaper.defer; frame() clears it before the loop runs
--   pushed                      every PushStyleColor as { id, colour }
--   texts                       every text drawn with DrawList_AddTextEx, DrawList_AddText, Text, TextColored
--                               and every Button label (up to ## or ###)
--   ext                         what GetExtState answers, keyed "S_show_in" and the like
--   calls                       every recorded call as { name, args... } (SetExtState, InsertTrackAtIndex,
--                               CreateTrackSend, RemoveTrackSend, SetTrackSendInfo_Value,
--                               SetMediaTrackInfo_Value, GetSetMediaTrackInfo_String sets, DeleteTrack, Undo_BeginBlock,
--                               Main_OnCommand, SetToggleCommandState)
--   tracks                      what CountTracks / GetTrack answer; InsertTrackAtIndex appends { tap = true }.
--                               A test may pre-fill { tap = true, tag = "post" } for hidden tracks saved in the project
--   change_count, project       what GetProjectStateChangeCount and EnumProjects answer
--   atexit                      the functions given to reaper.atexit
--   A track table may carry name, tag (its fancy_meter_tap value), guid, dead (ValidatePtr fails),
--   values (what GetMediaTrackInfo_Value answers for it by parameter, before the canned answers),
--   items and fx (what CountTrackMediaItems and TrackFX_GetCount answer, default 0) and recv_src (what
--   GetTrackSendInfo_Value answers for P_SRCTRACK on a hidden track; unset, it answers the source the
--   engine itself last sent from, read from M.Engine.taps).
--   GetTrackNumSends answers a canned 1: the stub stores nothing about sends.
--   opts (optional table)       fields copied into env before the script loads
local function load_meter(opts)
  local env = { ext = {}, calls = {}, now = 100.0, play_state = 0, play_pos = 0, selected = nil, master_selected = false,
                master = { name = "" }, levels = {}, tap_levels = {}, visible = false, docked = false,
                shortcuts = {}, held = {}, chords = {}, click = nil, deferred = false, pushed = {}, texts = {},
                tracks = {}, change_count = 1, project = { name = "project" }, atexit = {}, win_w = 360, win_h = 720 }
  for k, v in pairs(opts or {}) do env[k] = v end
  local function record(name, ...) env.calls[#env.calls + 1] = { name, ... } end
  local function text(t) env.texts[#env.texts + 1] = t end
  local function label_text(label) return (tostring(label):match("^(.-)##") or tostring(label)) end
  -- Keys answer distinct integers below the mod bits; mods are high bits, so mod | key is a chord
  local key_ids, next_key = {}, 512
  local MODS = { ImGui_Mod_None = 0, ImGui_Mod_Ctrl = 1 << 12, ImGui_Mod_Shift = 1 << 13,
                 ImGui_Mod_Alt = 1 << 14, ImGui_Mod_Super = 1 << 15 }
  local REPEAT = 1
  -- What ImGui_GetStyleVar answers, by enum name (the values docs/superpowers/tests/reaper_stub.lua uses)
  local STYLE_VARS = { ImGui_StyleVar_WindowPadding = { 8, 8 }, ImGui_StyleVar_ItemSpacing = { 4, 4 },
                       ImGui_StyleVar_WindowBorderSize = { 1, 0 }, ImGui_StyleVar_WindowRounding = { 2, 0 } }
  local function selection(want_master)
    local list = {}
    if want_master and env.master_selected then list[#list + 1] = env.master end
    if env.selected then list[#list + 1] = env.selected end
    return list
  end
  reaper = setmetatable({
    ImGui_CreateContext = function() return "ctx" end,
    GetExtState = function(_, key) return env.ext[key] or "" end,
    SetExtState = function(section, key, value) env.calls[#env.calls + 1] = { "SetExtState", section, key, value } end,
    time_precise = function() return env.now end,
    GetPlayState = function() return env.play_state end,
    GetPlayPosition = function() return env.play_pos end,
    GetSelectedTrack = function(_, idx) return selection(false)[idx + 1] end,   -- ignores the master, as REAPER does
    GetSelectedTrack2 = function(_, idx, want_master) return selection(want_master)[idx + 1] end,
    ValidatePtr = function(ptr) return ptr ~= nil and not ptr.dead end,
    GetSetMediaTrackInfo_String = function(track, parm, value, set)
      if set then
        record("GetSetMediaTrackInfo_String", track, parm, value, set)
        if parm == "P_EXT:fancy_meter_tap" then track.tag = value end
        return true, value
      end
      if parm == "P_NAME" then return true, track.name or "" end
      if parm == "P_EXT:fancy_meter_tap" then return track.tag ~= nil, track.tag or "" end
      return false, ""
    end,
    GetMediaTrackInfo_Value = function(track, parm)
      if track.values and track.values[parm] ~= nil then return track.values[parm] end
      if parm == "I_VUMODE" then return 66 end
      if parm == "IP_TRACKNUMBER" then return track == env.master and -1 or 1 end
      return 0
    end,
    GetTrackGUID = function(track) return track.guid or tostring(track) end,
    CountTracks = function() return #env.tracks end,
    GetTrack = function(_, idx) return env.tracks[idx + 1] end,
    InsertTrackAtIndex = function(idx, defaults)
      record("InsertTrackAtIndex", idx, defaults)
      env.tracks[#env.tracks + 1] = { tap = true }
    end,
    GetProjectStateChangeCount = function() return env.change_count end,
    EnumProjects = function() return env.project, "" end,
    atexit = function(fn) env.atexit[#env.atexit + 1] = fn end,
    GetTrackNumSends = function() return 1 end,
    GetTrackSendInfo_Value = function(track, _, _, parm)
      if parm ~= "P_SRCTRACK" then return 0 end
      if track.recv_src ~= nil then return track.recv_src end
      for _, tap in pairs(env.M and env.M.Engine.taps or {}) do
        if tap.track == track then return tap.src end
      end
      return nil
    end,
    CountTrackMediaItems = function(track) return track.items or 0 end,
    TrackFX_GetCount = function(track) return track.fx or 0 end,
    CreateTrackSend = function(...) record("CreateTrackSend", ...); return 0 end,
    RemoveTrackSend = function(...) record("RemoveTrackSend", ...); return true end,
    SetTrackSendInfo_Value = function(...) record("SetTrackSendInfo_Value", ...); return true end,
    SetMediaTrackInfo_Value = function(...) record("SetMediaTrackInfo_Value", ...); return true end,
    DeleteTrack = function(...) record("DeleteTrack", ...) end,
    Undo_BeginBlock = function(...) record("Undo_BeginBlock", ...) end,
    GetTrackColor = function() return 0 end,
    Track_GetPeakInfo = function(track, channel)
      return (track and track.tap and env.tap_levels[track.tag] or env.levels)[channel] or 0
    end,
    ImGui_Begin = function(_, title)
      if title == "Track Meters" then return env.visible, true end
      return true, true
    end,
    ImGui_GetCursorScreenPos = function() return 0, 0 end,
    ImGui_GetWindowWidth = function() return env.win_w end,
    ImGui_GetWindowHeight = function() return 900 end,
    ImGui_CalcTextSize = function() return 40, 13 end,
    ImGui_GetMousePos = function() return 0, 0 end,
    ImGui_Combo = function(_, _, current) return false, current end,
    -- Settings tabs: the bar and every tab draw; each widget records its label and answers "unchanged, current value"
    ImGui_BeginTabBar = function() return true end,
    ImGui_BeginTabItem = function() return true end,
    ImGui_ColorEdit4 = function(_, label, v) text(label_text(label)); return false, v end,
    ImGui_SliderDouble = function(_, label, v) text(label_text(label)); return false, v end,
    ImGui_SliderInt = function(_, label, v) text(label_text(label)); return false, v end,
    ImGui_Checkbox = function(_, label, v) text(label_text(label)); return false, v end,
    -- Numeric answers the theme's widgets need, as in docs/superpowers/tests/reaper_stub.lua
    ImGui_GetCursorPos = function() return 0, 0 end,
    ImGui_GetCursorPosX = function() return 0 end,
    ImGui_GetCursorPosY = function() return 0 end,
    ImGui_GetContentRegionAvail = function() return env.win_w, env.win_h end,
    ImGui_GetWindowDrawList = function() return "drawlist" end,
    ImGui_GetWindowSize = function() return 400, 300 end,
    ImGui_GetWindowPos = function() return 0, 0 end,
    ImGui_GetItemRectMin = function() return 0, 0 end,
    ImGui_GetItemRectMax = function() return 40, 20 end,
    ImGui_GetItemRectSize = function() return 40, 20 end,
    ImGui_GetFontSize = function() return 13 end,
    ImGui_GetTextLineHeight = function() return 13 end,
    ImGui_GetTextLineHeightWithSpacing = function() return 17 end,
    ImGui_GetFrameHeight = function() return 21 end,
    ImGui_CalcItemWidth = function() return 120 end,
    ImGui_MouseCursor_Hand = function() return 7 end,
    ImGui_GetStyleVar = function(_, idx)
      local v = STYLE_VARS[idx] or { 0, 0 }
      return v[1], v[2]
    end,
    ImGui_InputFlags_Repeat = function() return REPEAT end,
    ImGui_Shortcut = function(_, chord, flags)
      env.chords[#env.chords + 1] = chord
      if env.shortcuts[chord] then return true end
      return env.held[chord] ~= nil and ((flags or 0) & REPEAT) ~= 0
    end,
    ImGui_IsWindowDocked = function() return env.docked end,
    ImGui_Button = function(_, label)
      local shown = label_text(label)
      text(shown)
      return env.click ~= nil and (env.click == shown or env.click == label)
    end,
    ImGui_InvisibleButton = function(_, id) return env.click ~= nil and env.click == id end,
    ImGui_Text = function(_, t) text(t) end,
    ImGui_TextColored = function(_, _, t) text(t) end,
    ImGui_PushStyleColor = function(_, id, colour) env.pushed[#env.pushed + 1] = { id, colour } end,
    ImGui_DrawList_AddText = function(_, _, _, _, t) text(t) end,
    ImGui_DrawList_AddTextEx = function(_, _, _, _, _, _, t) text(t) end,
    Main_OnCommand = function(...) record("Main_OnCommand", ...) end,
    SetToggleCommandState = function(...) record("SetToggleCommandState", ...) end,
    get_action_context = function() return false, "", 0, 1 end,
    GetResourcePath = function() return "/nonexistent/fancy-meter-spec" end,   -- no reaper-kb.ini: Space falls back to 40044
    defer = function() env.deferred = true end,
  }, {
    __index = function(_, name)
      if MISSING[name] then return nil end
      if MODS[name] then return function() return MODS[name] end end
      if name:match("^ImGui_Key_") then
        if not key_ids[name] then key_ids[name] = next_key; next_key = next_key + 1 end
        return function() return key_ids[name] end
      end
      if name:match("^ImGui_Col_") or name:match("^ImGui_StyleVar_") then
        return function() return name end   -- an enum answers with its own name
      end
      if name:match("Flags_") then return function() return 0 end end   -- flags get or-ed together
      return function() end
    end,
  })
  FANCY_METER_TEST = true   -- luacheck: ignore 111 (the script returns its internals instead of running)
  env.M = dofile(SCRIPT)
  return env.M, env
end

-- One frame of the script's loop, dt seconds after the last one
local function frame(M, env, dt)
  env.now = env.now + (dt or 1 / 30)
  env.deferred = false
  M.loop()
end

-- Seconds until a new send is read: the engine's RETARGET_DELAY (0.1 s) plus its SETTLE (0.5 s), with
-- room to spare. Change either constant and this warm-up has to change with it.
local WARM_S = 0.8
local WARM = math.ceil(WARM_S * 30)   -- the same in frames at 30 fps

local tests, count = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(a, b, msg)
  if a ~= b then
    error((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

-- The SetExtState entries of env.calls
local function ext_writes(env)
  local writes = {}
  for _, c in ipairs(env.calls) do if c[1] == "SetExtState" then writes[#writes + 1] = c end end
  return writes
end

local function near(a, b, tol, msg)
  if type(a) ~= "number" or math.abs(a - b) > tol then
    error((msg or "near") .. ": expected " .. tostring(b) .. " +/- " .. tostring(tol)
      .. ", got " .. tostring(a), 2)
  end
end

test("holds keep recording while the window is hidden", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.levels = { [0] = amp(-6), [1] = amp(-9), [1024] = amp(-20), [1025] = amp(-20) }
  env.visible = false   -- another tab of the same docker is in front
  for _ = 1, WARM do frame(M, env) end   -- the send exists and has settled
  near(M.State.points.post.max_peak, -6, 0.01, "infinite peak hold")
end)

local QUIET = { [0] = amp(-30), [1] = amp(-30), [1024] = amp(-40), [1025] = amp(-40) }
local OVER  = { [0] = amp(1), [1] = amp(-2), [1024] = amp(-8), [1025] = amp(-8) }

test("the master track is metered when it is selected", function()
  local M, env = load_meter()
  env.master_selected = true
  env.levels = { [0] = amp(-3), [1] = amp(-3), [1024] = amp(-14), [1025] = amp(-14) }
  for _ = 1, 6 do frame(M, env) end
  eq(M.State.last_active_track, env.master, "metered track")
  near(M.State.points.post.max_peak, -3, 0.01, "infinite peak hold")
end)

test("the RMS bars start at silence", function()
  local M, env = load_meter()
  frame(M, env)   -- nothing selected, nothing playing
  near(M.State.points.post.rms_l, -150, 10, "left RMS bar")
  near(M.State.points.post.rms_r, -150, 10, "right RMS bar")
end)

-- The left RMS bar half a second after the level steps from -40 to -10 dB, drawn at fps frames a second
-- (fps even, so that half a second is a whole number of frames)
-- The warm-up below (WARM_S) depends on the engine's RETARGET_DELAY and SETTLE: the sends move once the
-- selection has settled, and are read once the hidden track's meter has settled.
local function rms_after_step(fps)
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.levels = QUIET
  -- At -40 until the send exists and has settled: from silence the bar goes straight to -40
  for _ = 1, math.ceil(WARM_S * fps) do frame(M, env, 1 / fps) end
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-10), [1025] = amp(-10) }
  for _ = 1, fps // 2 do frame(M, env, 1 / fps) end
  return M.State.points.post.rms_l
end

test("RMS smoothing takes the same time at any frame rate", function()
  near(rms_after_step(60), rms_after_step(30), 0.05, "60 fps against 30 fps")
  near(rms_after_step(20), rms_after_step(30), 0.05, "20 fps against 30 fps")
  -- Smoothing 0.15 moves 7.5% of the way per frame at 30 fps: -10 - 30 * 0.925^15
  near(rms_after_step(30), -19.32, 0.05, "the speed at 30 fps stays as it was")
end)

test("the two RMS holds read what the RMS bar showed", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.levels = QUIET
  for _ = 1, WARM do frame(M, env) end   -- the send exists and has settled
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-10), [1025] = amp(-12) }
  local bar_max = -150
  for _ = 1, 10 do
    frame(M, env)
    local post = M.State.points.post
    bar_max = math.max(bar_max, post.rms_l, post.rms_r)
  end
  near(M.State.points.post.max_rms, bar_max, 1e-9, "infinite RMS hold")
  near(M.State.points.post.roll_rms, bar_max, 1e-9, "rolling RMS hold")
end)

-- A playing meter past the half second after play start in which clips are not logged
local function playing_meter()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.play_state = 1
  env.levels = QUIET
  for _ = 1, 30 do frame(M, env) end
  return M, env
end

test("a clip is logged again after the loop jumps back", function()
  local M, env = playing_meter()
  env.levels = OVER
  env.play_pos = 10.0
  frame(M, env)
  eq(#M.State.clip_log, 1, "first pass")
  env.play_pos = 4.0   -- the loop jumped back to before the logged clip
  frame(M, env)
  eq(#M.State.clip_log, 2, "after the jump")
  eq(M.State.clip_log[1].time, 4.0, "newest first")
end)

test("every clip is counted, the log keeps the last ten", function()
  local M, env = playing_meter()
  env.levels = OVER
  for pos = 1, 12 do
    env.play_pos = pos
    frame(M, env)
  end
  eq(M.State.clip_count, 12, "count")
  eq(#M.State.clip_log, 10, "log length")
  env.visible = true
  env.levels = QUIET
  frame(M, env)
  local shown = false
  for _, text in ipairs(env.texts) do
    if text == "12 clips" then shown = true end
  end
  eq(shown, true, "the track row shows 12 clips")
  env.selected = { name = "Bass" }   -- another track starts from zero
  frame(M, env)
  eq(M.State.clip_count, 0, "count after a track change")
end)

test("a letter shortcut with a modifier held does nothing", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.visible = true
  frame(M, env)
  -- Cmd+L, Ctrl+L and the like belong to REAPER or the system: only the Space chords carry a modifier
  local space = reaper.ImGui_Key_Space()
  local allowed = { [reaper.ImGui_Mod_Shift() | space] = true, [reaper.ImGui_Mod_Ctrl() | space] = true,
                    [reaper.ImGui_Mod_Alt() | space] = true }
  local mod_bits = reaper.ImGui_Mod_Ctrl() | reaper.ImGui_Mod_Shift() | reaper.ImGui_Mod_Alt() | reaper.ImGui_Mod_Super()
  assert(#env.chords > 0, "no shortcut was asked for")
  for _, chord in ipairs(env.chords) do
    assert(chord & mod_bits == 0 or allowed[chord], "a shortcut with a modifier: " .. tostring(chord))
  end
end)

test("holding L toggles the lock once", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.visible = true
  local key = reaper.ImGui_Key_L()
  env.shortcuts[key] = true
  frame(M, env)
  eq(M.State.is_locked, true, "after the press")
  env.shortcuts = {}
  env.held[key] = true
  for _ = 1, 5 do frame(M, env) end
  eq(M.State.is_locked, true, "while the key is held")
end)

test("the settings tabs get their own colours", function()
  local M, env = load_meter()
  M.State.show_settings = true
  frame(M, env)
  local by_id = {}
  for _, push in ipairs(env.pushed) do
    if type(push[1]) ~= "string" then error("a colour was pushed to the raw id " .. tostring(push[1]), 0) end
    by_id[push[1]] = push[2]   -- pushed later wins, as in ImGui
  end
  local V = M.VisualSettings
  eq(by_id.ImGui_Col_Tab, V.Tab_Inactive, "unselected tab")
  eq(by_id.ImGui_Col_TabHovered, V.Tab_Hovered, "hovered tab")
  eq(by_id.ImGui_Col_TabSelected, V.Tab_Active, "selected tab")
  eq(by_id.ImGui_Col_TabDimmed, V.Tab_Inactive, "unselected tab, window not focused")
  eq(by_id.ImGui_Col_TabDimmedSelected, V.Tab_Active, "selected tab, window not focused")
end)

test("the meter opens on Post-fader only", function()
  local M = load_meter()
  eq(table.concat(M.Logic.shown_points(M.State), ","), "post")
end)

test("shown points come back in signal order", function()
  local M = load_meter()
  M.State.show_in, M.State.show_pre, M.State.show_post = true, true, true
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in,pre,post")
  eq(M.Logic.watched_point({ "in", "pre" }), "pre")
  eq(M.Logic.watched_point({}), nil)
end)

test("the last lit point cannot be switched off", function()
  local M = load_meter()
  eq(M.Logic.toggle_point(M.State, "post"), false)
  eq(M.State.show_post, true)
  eq(M.Logic.toggle_point(M.State, "in"), true)
  eq(M.Logic.toggle_point(M.State, "post"), true)
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
end)

test("the shown points are restored from the saved settings", function()
  local M = load_meter({ ext = { S_show_in = "true", S_show_post = "false" } })
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
end)

test("a setting is saved when it changes and not otherwise", function()
  local M, env = load_meter()
  frame(M, env); env.calls = {}
  frame(M, env)
  eq(#ext_writes(env), 0, "nothing changed, nothing written")
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  local writes = ext_writes(env)
  eq(writes[1][3], "S_show_in"); eq(writes[1][4], "true"); eq(#writes, 1)
end)

test("a saved state with every point off comes back as Post-fader only", function()
  local M = load_meter({ ext = { S_show_in = "false", S_show_pre = "false", S_show_post = "false" } })
  eq(table.concat(M.Logic.shown_points(M.State), ","), "post")
end)

test("a change on the very first frame is saved", function()
  local M, env = load_meter()
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  local writes = ext_writes(env)
  eq(#writes, 1); eq(writes[1][3], "S_show_in"); eq(writes[1][4], "true")
end)

test("routing: Post-fader on a normal track needs one hidden track and one send", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } }, {})
  eq(#ops, 2); eq(ops[1].op, "add_tap"); eq(ops[1].id, "post")
  eq(ops[2].op, "send"); eq(ops[2].src, "A")
end)

test("routing: a new selection moves the sends and keeps the hidden tracks", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "B", is_master = false, points = { "in", "post" } },
                                  { ["in"] = { src = "A" }, post = { src = "A" } })
  eq(#ops, 4)
  eq(ops[1].op .. ops[2].op .. ops[3].op .. ops[4].op, "unsendunsendsendsend")
end)

test("routing: a point switched off loses its send and keeps its hidden track", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } },
                                  { pre = { src = "A" }, post = { src = "A" } })
  eq(#ops, 1); eq(ops[1].op, "unsend"); eq(ops[1].id, "pre")
  ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } }, { pre = {}, post = { src = "A" } })
  eq(#ops, 0, "an unused hidden track is left alone")
end)

test("routing: the master gets no sends", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "M", is_master = true, points = { "in", "post" } },
                                  { ["in"] = { src = "A" }, post = { src = "A" } })
  eq(#ops, 2); eq(ops[1].op, "unsend"); eq(ops[2].op, "unsend")
end)

test("hidden tracks found in the project are used again, one per point", function()
  local M = load_meter()
  local owned, dup = M.Logic.adopt({ { track = "x", point = "post" }, { track = "y", point = "in" },
                                     { track = "z", point = "post" } })
  eq(owned.post, "x"); eq(owned["in"], "y"); eq(#dup, 1); eq(dup[1], "z")
end)

test("a project that already holds the hidden track gets no second one", function()
  local M, env = load_meter({ tracks = { { tap = true, tag = "post", name = "Fancy Meter: Post-fader (metering only)" } } })
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  for _, c in ipairs(env.calls) do assert(c[1] ~= "InsertTrackAtIndex", "a second hidden track was added") end
  eq(M.Engine.taps.post.track, env.tracks[1])
end)

test("a hidden track is set up as the design says", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  for _ = 1, 6 do frame(M, env) end   -- 0.2 s: past the retarget delay
  local set = {}
  for _, c in ipairs(env.calls) do if c[1] == "SetMediaTrackInfo_Value" then set[c[3]] = c[4] end end
  eq(set.B_MAINSEND, 0); eq(set.B_SHOWINTCP, 0); eq(set.B_SHOWINMIXER, 0)
  eq(set.B_SOLO_DEFEAT, 1); eq(set.I_VUMODE, 68); eq(set.D_VOL, 1)
  eq(set.D_PANLAW, 1, "pan law +0 dB"); eq(set.I_RECARM, 0, "never armed")
  local send = {}
  for _, c in ipairs(env.calls) do if c[1] == "SetTrackSendInfo_Value" then send[c[5]] = c[6] end end
  eq(send.I_SENDMODE, 0); eq(send.I_MIDIFLAGS, 31)
  for _, c in ipairs(env.calls) do assert(c[1] ~= "Undo_BeginBlock", "no undo block") end
end)

test("sends wait for the selection to settle", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  env.calls = {}
  env.selected = { name = "B" }
  frame(M, env)                      -- 33 ms after the change
  for _, c in ipairs(env.calls) do assert(c[1] ~= "CreateTrackSend", "too early") end
  for _ = 1, 4 do frame(M, env) end  -- 167 ms
  local made = 0
  for _, c in ipairs(env.calls) do if c[1] == "CreateTrackSend" then made = made + 1 end end
  eq(made, 1)
end)

test("sends follow the selection while the window is hidden", function()
  local M, env = load_meter()
  env.visible = false
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  local made = 0
  for _, c in ipairs(env.calls) do if c[1] == "CreateTrackSend" then made = made + 1 end end
  eq(made, 1)
end)

test("a hidden metering track is never metered", function()
  local M, env = load_meter()
  env.selected = { name = "Fancy Meter: Post-fader", tag = "post" }
  frame(M, env)
  eq(M.Engine.metered_track(), nil)
end)

test("a deleted metered track is dropped without an error", function()
  local M, env = load_meter()
  local a = { name = "A" }
  env.selected = a
  for _ = 1, 6 do frame(M, env) end
  a.dead = true; env.selected = nil; env.change_count = 2
  for _ = 1, 6 do frame(M, env) end
  eq(M.Engine.metered_track(), nil)
end)

test("a hidden track that vanished is rebuilt", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  M.Engine.taps.post.track.dead = true
  env.change_count = 2; env.calls = {}
  env.now = env.now + 1
  for _ = 1, 6 do frame(M, env) end
  local inserted = 0
  for _, c in ipairs(env.calls) do if c[1] == "InsertTrackAtIndex" then inserted = inserted + 1 end end
  eq(inserted, 1)
end)

test("closing removes the sends and keeps the hidden tracks", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  env.calls = {}
  for _, fn in ipairs(env.atexit) do fn() end
  local unsent = 0
  for _, c in ipairs(env.calls) do
    assert(c[1] ~= "DeleteTrack", "a hidden track was deleted on close")
    if c[1] == "RemoveTrackSend" then unsent = unsent + 1 end
  end
  eq(unsent, 2)
end)

test("a locked track is found again by its GUID", function()
  local M, env = load_meter()
  local vox = { name = "Vox", guid = "{VOX}" }
  env.selected = vox
  env.visible = true
  env.shortcuts = { [reaper.ImGui_Key_L()] = true }
  frame(M, env)
  env.shortcuts = {}
  eq(M.State.is_locked, true, "locked")
  local again = { name = "Vox", guid = "{VOX}" }   -- an undo gave the track a new pointer
  vox.dead = true; env.tracks = { again }; env.selected = { name = "Bass" }
  frame(M, env)
  eq(M.State.is_locked, true, "still locked")
  eq(M.Engine.metered_track(), again)
end)

test("each shown point reads its own hidden track", function()
  local M, env = load_meter()
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  env.tap_levels = {
    ["in"] = { [0] = amp(-6),    [1] = amp(-12),   [1024] = amp(-9.01),  [1025] = amp(-15.01) },
    pre    = { [0] = amp(-26.07), [1] = amp(-32.07), [1024] = amp(-29.08), [1025] = amp(-35.08) },
    post   = { [0] = amp(-38.07), [1] = amp(-44.07), [1024] = amp(-41.08), [1025] = amp(-47.08) },
  }
  for _ = 1, WARM do frame(M, env) end
  near(M.State.points["in"].max_peak, -6.0, 0.01)
  near(M.State.points.pre.max_peak, -26.07, 0.01)
  near(M.State.points.post.max_peak, -38.07, 0.01)
  near(M.State.points["in"].rms_l, -9.01, 0.01)
  near(M.State.points.post.rms_l, -41.08, 0.01)
end)

test("RMS is never derived from the peak", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = 0, [1025] = 0 }
  for _ = 1, WARM do frame(M, env) end
  near(M.State.points.post.max_peak, -6, 0.01)
  near(M.State.points.post.rms_l, -150, 0.01)
end)

test("the master is read from its own meter, Post-fader only", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.master_selected = true
  env.levels = { [0] = amp(-3), [1] = amp(-3), [1024] = amp(-14), [1025] = amp(-14) }
  for _ = 1, 8 do frame(M, env) end
  near(M.State.points.post.max_peak, -3, 0.01)
  near(M.State.points["in"].max_peak, -150, 0.01)
end)

test("clips are counted at the watched point only", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  env.play_state = 1
  env.tap_levels = { ["in"] = OVER, post = QUIET }
  for i = 1, 40 do env.play_pos = i / 30; frame(M, env) end
  eq(M.State.watched, "post"); eq(M.State.clip_count, 0)
end)

test("the clip count clears when the watched point changes", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.play_state = 1
  env.tap_levels = { post = OVER, ["in"] = QUIET }
  for i = 1, 40 do env.play_pos = i / 30; frame(M, env) end
  assert(M.State.clip_count > 0)
  M.Logic.toggle_point(M.State, "in"); M.Logic.toggle_point(M.State, "post")
  frame(M, env)
  eq(M.State.watched, "in"); eq(M.State.clip_count, 0)
  eq(M.State.status.text, "Clip count cleared: now watching Input.")
end)

test("a point that is switched off forgets its holds", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 8 do frame(M, env) end
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  near(M.State.points["in"].max_peak, -150, 0.01)
end)

test("the first frame posts no status note", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  frame(M, env)
  eq(M.State.status.text, "", "nothing is announced on start")
end)

test("a point that is switched off is reset once, not every frame", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 8 do frame(M, env) end
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  near(M.State.points["in"].max_peak, -150, 0.01, "reset on the frame it turned off")
  M.State.points["in"].max_peak = -5   -- a mark that only a second reset would wipe
  frame(M, env)
  near(M.State.points["in"].max_peak, -5, 0.01, "not reset again")
end)

test("the balance starts from the centre when the watched point changes", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 8 do frame(M, env) end
  M.State.balance_val, M.State.balance_val_fast = 5, 5
  M.Logic.toggle_point(M.State, "in"); M.Logic.toggle_point(M.State, "post")
  frame(M, env)
  eq(M.State.watched, "in")
  near(M.State.balance_val, 0, 1e-9, "slow balance")
  near(M.State.balance_val_fast, 0, 1e-9, "fast balance")
end)

test("status notes use the design's words, first match first", function()
  local L = load_meter().Logic
  eq(L.standing_note({ is_master = true, shown = { "in" } }), "Master track: turn on Post-fader to meter it.")
  eq(L.standing_note({ is_master = true, shown = { "in", "post" } }), "Master track: only Post-fader is available.")
  eq(L.standing_note({ is_master = true, shown = { "post" } }), nil)
  eq(L.standing_note({ shown = { "in", "post" }, has_instrument = true }),
     "Instrument track: Input meters audio only, MIDI is not shown.")
  eq(L.standing_note({ shown = { "post" }, has_instrument = true }), nil)
  eq(L.standing_note({ shown = { "in" }, armed_unmonitored = true }), "Turn on record monitoring to meter live input.")
end)

test("a short message shows for three seconds, then the standing note returns", function()
  local M = load_meter()
  local info = { is_master = true, shown = { "in", "post" } }
  M.State.status = { text = "Holds reset.", until_time = 103 }
  eq(M.Logic.status_text(M.State, info, 102.9), "Holds reset.")
  eq(M.Logic.status_text(M.State, info, 103.1), "Master track: only Post-fader is available.")
  eq(M.Logic.status_text(M.State, { shown = { "post" } }, 103.1), "")
end)

test("levels are written the REAPER way", function()
  local L = load_meter().Logic
  eq(L.fmt_db(-150), "-inf"); eq(L.fmt_db(-38.14), "-38.1"); eq(L.fmt_db(1.04), "+1.0"); eq(L.fmt_db(-38.14, 0), "-38")
  eq(L.to_target(-19, -18, false), "–"); eq(L.to_target(-150, -18, true), "–")
  eq(L.clip_label(0), "0 clips"); eq(L.clip_label(1), "1 clip"); eq(L.clip_label(12, true), "12")
  eq(L.balance_text(0.02), "Centred"); eq(L.balance_text(-0.4), "Left by 0.4 dB"); eq(L.balance_text(0.4), "Right by 0.4 dB")
end)

test("bar colours follow the target, red only from 0 dB", function()
  local L = load_meter().Logic
  local c, o = L.zone_edges(-18, true, -6);  eq(c, -17); eq(o, -15)
  c, o = L.zone_edges(-18, false, -6);       eq(c, -6);  eq(o, nil)
  c, o = L.zone_edges(-2, true, -6);         eq(c, -1);  eq(o, nil)
  c, o = L.zone_edges(-0.5, true, -6);       eq(c, nil); eq(o, nil)
end)

test("the target snaps and stays inside the range", function()
  local L = load_meter().Logic
  eq(L.snap_target(-17.8, false, -60, 0), -18.0)
  near(L.snap_target(-17.84, true, -60, 0), -17.8, 1e-9)
  eq(L.snap_target(4, false, -60, 0), 0); eq(L.snap_target(-90, false, -60, 0), -60)
end)

test("readouts and labels shrink with the width", function()
  local L = load_meter().Logic
  eq(L.show_row_form(230, 210), "full"); eq(L.show_row_form(210, 210), "full")
  eq(L.show_row_form(200, 210), "short")
  eq(L.layout_mode(600, 400), "stack"); eq(L.layout_mode(120, 400), "strip")
  eq(L.point_available("in", true), false); eq(L.point_available("post", true), true)
end)

test("a point reads silence until its send comes from the metered track", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 6 do frame(M, env) end
  env.selected = { name = "B" }
  env.levels = OVER
  frame(M, env)   -- the send still comes from A
  near(M.State.points.post.max_peak, -150, 0.01, "during the settle")
  for _ = 1, WARM do frame(M, env) end
  near(M.State.points.post.max_peak, 1, 0.01, "once the send moved")
end)

test("a hidden track restored under a new pointer is used again, not made again", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  local old = M.Engine.taps.post.track
  old.dead = true
  local restored = { tap = true, tag = "post", name = "Fancy Meter: Post-fader (metering only)" }
  env.tracks = { old, restored }
  env.change_count = 2; env.calls = {}
  frame(M, env)   -- well inside the half second between two scans
  for _, c in ipairs(env.calls) do assert(c[1] ~= "InsertTrackAtIndex", "a new hidden track was added") end
  eq(M.Engine.taps.post.track, restored)
end)

test("a hidden track added after an open folder closes it", function()
  local folder = { name = "Folder", values = { I_FOLDERDEPTH = 1 } }
  local M, env = load_meter({ tracks = { folder } })
  frame(M, env)
  local hidden = env.tracks[2]
  assert(hidden and hidden.tap, "a hidden track was added")
  local depth
  for _, c in ipairs(env.calls) do
    if c[1] == "SetMediaTrackInfo_Value" or c[1] == "GetSetMediaTrackInfo_String" then
      assert(c[2] ~= folder, "the user's folder track was written to: " .. tostring(c[3]))
      if c[1] == "SetMediaTrackInfo_Value" and c[2] == hidden and c[3] == "I_FOLDERDEPTH" then depth = c[4] end
    end
  end
  eq(depth, -1, "the hidden track's folder depth")
end)

test("a hidden-track setting that reads wrong is put back after a project change", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  local hidden = M.Engine.taps.post.track
  hidden.values = { D_VOL = 0.5 }   -- the user moved its fader
  local function vol_writes()
    local n = 0
    for _, c in ipairs(env.calls) do
      if c[1] == "SetMediaTrackInfo_Value" and c[2] == hidden and c[3] == "D_VOL" and c[4] == 1 then n = n + 1 end
    end
    return n
  end
  env.calls = {}
  frame(M, env)
  eq(vol_writes(), 0, "no project change, nothing put back")
  env.change_count = 2
  env.now = env.now + 1
  frame(M, env)
  eq(vol_writes(), 1, "after the project change")
end)

test("the theme has the meter window sizes", function()
  local L = load_meter().Theme.layout
  eq(L.win_meter.w, 360); eq(L.win_meter.h, 720)
  eq(L.win_meter_min.w, 240); eq(L.win_meter_min.h, 140)
end)

test("with no track the window says what to do", function()
  local M, env = load_meter({ visible = true })
  frame(M, env)
  assert(table.concat(env.texts, "|"):find("Select a track to meter it.", 1, true))
end)

test("keys 1, 2 and 3 switch the points", function()
  local M, env = load_meter({ visible = true })
  env.shortcuts = { [reaper.ImGui_Key_1()] = true }
  frame(M, env); env.shortcuts = {}
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in,post")
  env.shortcuts = { [reaper.ImGui_Key_3()] = true }
  frame(M, env); env.shortcuts = {}
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
  env.shortcuts = { [reaper.ImGui_Key_1()] = true }
  frame(M, env)
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
  eq(M.State.status.text, "At least one level stays on.")
end)

test("Space goes to REAPER's transport", function()
  local M, env = load_meter({ visible = true })
  env.shortcuts = { [reaper.ImGui_Key_Space()] = true }
  frame(M, env)
  local sent
  for _, c in ipairs(env.calls) do if c[1] == "Main_OnCommand" then sent = c[2] end end
  eq(sent, 40044)
end)

test("Esc closes a floating window and leaves a docked one", function()
  local M, env = load_meter({ visible = true, docked = true })
  env.shortcuts = { [reaper.ImGui_Key_Escape()] = true }
  frame(M, env)
  eq(env.deferred, true, "docked: the loop goes on")
  env.docked = false; env.deferred = false
  frame(M, env)
  eq(env.deferred, false, "floating: the loop ends")
end)

test("the main window pushes no colour of its own making", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  frame(M, env)
  for _, p in ipairs(env.pushed) do
    assert(p[2] ~= M.VisualSettings.Color_Background, "old window background still pushed")
  end
end)

test("a locked track that is removed unlocks the meter and says so", function()
  local M, env = load_meter({ visible = true })
  local a = { name = "A" }
  env.selected = a
  env.shortcuts = { [reaper.ImGui_Key_L()] = true }
  frame(M, env); env.shortcuts = {}
  eq(M.State.is_locked, true)
  a.dead = true; env.selected = nil; env.change_count = 2
  frame(M, env)
  eq(M.State.is_locked, false)
  eq(M.State.status.text, "Locked track was removed.")
end)

test("the master note shows in the status line", function()
  local M, env = load_meter({ visible = true, master_selected = true })
  M.State.show_in = true
  frame(M, env)
  assert(table.concat(env.texts, "|"):find("Master track: only Post-fader is available.", 1, true))
end)

local function drawn(env) return "|" .. table.concat(env.texts, "|") .. "|" end

test("each shown point draws its own captioned group", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|INPUT|", 1, true) and t:find("|PRE-FADER|", 1, true) and t:find("|POST-FADER|", 1, true))
  assert(t:find("STEREO BALANCE · POST-FADER", 1, true))
end)

test("readouts show the level of their own point", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in = true
  env.selected = { name = "A" }
  env.tap_levels = { ["in"] = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-9), [1025] = amp(-9) },
                     post = { [0] = amp(-38.1), [1] = amp(-38.1), [1024] = amp(-41.1), [1025] = amp(-41.1) } }
  for _ = 1, WARM do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|-6.0|", 1, true) and t:find("|-38.1|", 1, true))
end)

test("the target box appears only while a target is on", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  assert(not drawn(env):find("|–|", 1, true), "no target, no box")
  M.State.tgt_rms_active = true
  env.texts = {}; frame(M, env)
  local dashes = 0
  for _, t in ipairs(env.texts) do if t == "–" then dashes = dashes + 1 end end
  eq(dashes, 2, "silence: a dash in the MAX half and in the rolling half of the RMS pair")
end)

test("the target box shows the target minus Max and the target minus the rolling hold", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  env.levels = QUIET   -- RMS -40: the rolling hold
  M.State.tgt_rms_active, M.State.tgt_rms_db = true, -18
  for _ = 1, WARM do frame(M, env) end
  M.State.points.post.max_rms = -16.4   -- a louder moment earlier on: Max keeps it
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|-1.6|", 1, true), "Max is 1.6 dB over the target: " .. t)
  assert(t:find("|+22.0|", 1, true), "the rolling hold is 22 dB under the target: " .. t)
end)

test("on the master, Input says why it is empty", function()
  local M, env = load_meter({ visible = true, master_selected = true })
  M.State.show_in = true
  frame(M, env)
  assert(drawn(env):find("The master track has no input level.", 1, true))
end)

test("a click on a MAX box resets that column's Max and nothing else", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in = true
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, WARM do frame(M, env) end
  env.click = "max_post_peak"
  frame(M, env)
  near(M.State.points.post.max_peak, -150, 0.01, "peak Max restarted (measuring runs before drawing)")
  near(M.State.points.post.roll_peak, -30, 0.01, "the rolling window of the same column goes on")
  assert(M.State.points.post.max_rms > -100, "the RMS column keeps its Max")
  near(M.State.points["in"].max_peak, -30, 0.01, "Input keeps its Max")
end)

test("a click on a rolling box restarts that column's rolling window and nothing else", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in = true
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, WARM do frame(M, env) end
  env.click = "roll_post_peak"
  frame(M, env)
  near(M.State.points.post.roll_peak, -150, 0.01, "the clicked column's rolling window restarted")
  near(M.State.points.post.max_peak, -30, 0.01, "the Max of the same column stays")
  near(M.State.points["in"].max_peak, -30, 0.01, "Input keeps its Max")
  near(M.State.points["in"].roll_peak, -30, 0.01, "Input keeps its rolling hold")
  near(M.State.points.post.roll_rms, -40, 0.01, "the RMS column keeps its rolling hold")
end)

test("a short, wide window uses the strip layout and still draws every group", function()
  local M, env = load_meter({ visible = true, win_w = 1200, win_h = 150 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|INPUT|", 1, true) and t:find("|POST-FADER|", 1, true))
  assert(not t:find("BALANCE", 1, true))
end)

test("in strip layout every pair has its rolling box and the balance is left out", function()
  local M, env = load_meter({ visible = true, win_w = 1200, win_h = 150 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local rolls = 0
  for _, t in ipairs(env.texts) do if t == "3 S" then rolls = rolls + 1 end end
  eq(rolls, 6, "one rolling box per pair, two pairs per group")
  assert(not drawn(env):find("BALANCE", 1, true), "balance is not drawn in the strip")
end)

test("the narrow Show row form shortens the group captions", function()
  local M, env = load_meter({ visible = true, win_w = 110, win_h = 900 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|IN|", 1, true) and t:find("|PRE|", 1, true) and t:find("|POST|", 1, true), t)
  assert(not t:find("|INPUT|", 1, true) and not t:find("|PRE-FADER|", 1, true), t)
end)

test("a column narrower than PEAK is headed PK", function()
  local M, env = load_meter({ visible = true, win_w = 200, win_h = 900 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|PK|", 1, true) and not t:find("|PEAK|", 1, true), t)
  local W, w_env = load_meter({ visible = true })
  w_env.selected = { name = "A" }
  for _ = 1, 8 do frame(W, w_env) end
  w_env.texts = {}; frame(W, w_env)
  assert(drawn(w_env):find("|PEAK|", 1, true), "a wide column keeps PEAK")
end)

test("a narrow window draws without an error at three points", function()
  local M, env = load_meter({ visible = true, win_w = 260, win_h = 900 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A long track name that will not fit" }
  for _ = 1, 8 do frame(M, env) end
end)

test("a level just under zero is written without a minus sign", function()
  local L = load_meter().Logic
  eq(L.fmt_db(-0.04), "0.0"); eq(L.fmt_db(-0.4, 0), "0"); eq(L.fmt_db(0.04), "0.0"); eq(L.fmt_db(0), "0.0")
end)

test("keys 1 and 2 on the master say why nothing changes", function()
  local M, env = load_meter({ visible = true, master_selected = true })
  env.shortcuts = { [reaper.ImGui_Key_1()] = true }
  frame(M, env)
  eq(M.State.show_in, false, "Input stays off")
  eq(M.State.status.text, "Master track: only Post-fader is available.")
end)

test("a track with no name shows as Track and its number", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "" }
  frame(M, env)
  assert(drawn(env):find("|1 · Track 1|", 1, true), drawn(env))
end)

test("the track name is skipped when not even one letter fits", function()
  local M, env = load_meter({ visible = true, win_w = 150 })
  env.selected = { name = "Long" }
  frame(M, env)
  local t = drawn(env)
  assert(not t:find("Long", 1, true) and not t:find("…", 1, true), t)
  env.click = "###lock"
  frame(M, env)
  eq(M.State.is_locked, true, "Lock is still drawn and works")
end)

test("Settings lists only what still does something", function()
  local M, env = load_meter({ visible = true })
  M.State.show_settings = true
  frame(M, env)
  local t = "|" .. table.concat(env.texts, "|") .. "|"
  for _, gone in ipairs({ "Safe Zone", "Warning Zone", "Clip Zone", "Target Line", "Meter Background",
                          "Window Background", "Unselected Dim Opacity", "Column Gap (px)",
                          "Marker Size", "Box Indent (px)", "Box Opacity" }) do
    assert(not t:find("|" .. gone .. "|", 1, true), gone .. " is still in Settings")
  end
  assert(t:find("|Meter Range|", 1, true) and t:find("|Min dB|", 1, true) and t:find("|Max dB|", 1, true))
  assert(t:find("1 / 2 / 3 : Show or hide Input / Pre-fader / Post-fader.", 1, true))
  assert(t:find("RMS is measured by REAPER; its window follows REAPER's own meter setting.", 1, true))
  assert(t:find("|Active Tab|", 1, true), "the tab colours stay")
end)

test("the removed settings are no longer kept or saved", function()
  local M, env = load_meter({ visible = true })
  for _, k in ipairs({ "column_gap", "rms_db_min", "rms_db_max", "tgt_marker_size", "tgt_marker_indent",
                       "tgt_marker_bg_alpha" }) do eq(M.State[k], nil, k) end
  for _, k in ipairs({ "Color_Safe", "Color_Warn", "Color_TargetLine", "Color_MeterBG", "Dim_Opacity_Pct" }) do
    eq(M.VisualSettings[k], nil, k)
  end
  M.State.peak_db_min = -40
  frame(M, env)
  for _, w in ipairs(ext_writes(env)) do
    assert(not w[3]:find("column_gap") and not w[3]:find("rms_db") and not w[3]:find("tgt_marker")
           and not w[3]:find("Color_Safe") and not w[3]:find("Dim_Opacity"), "still saved: " .. w[3])
  end
end)

test("after the send moves, the old level never reaches the new track's Max", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.play_state = 1
  env.tap_levels = { post = OVER }   -- A plays over 0 dB
  for i = 1, 30 do env.play_pos = i / 30; frame(M, env) end
  env.selected = { name = "B" }      -- B is quiet, but the hidden track still reads A's level
  local moved_at
  for i = 31, 90 do
    env.play_pos = i / 30
    env.calls = {}
    frame(M, env)
    for _, c in ipairs(env.calls) do if c[1] == "CreateTrackSend" then moved_at = i end end
    -- The hidden track's meter lags the new routing: A's level for a third of a second after the move
    if moved_at and i - moved_at >= 10 then env.tap_levels = { post = QUIET } end
    assert(M.State.points.post.max_peak <= -30 + 0.01,
           "B's Max read the old level at frame " .. i .. ": " .. M.State.points.post.max_peak)
  end
  assert(moved_at, "the send moved")
  eq(M.State.clip_count, 0, "no clip logged for B")
  near(M.State.points.post.max_peak, -30, 0.01, "B is read once the meter settled")
end)

test("a receive from another track is replaced after an undo", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  local hidden = M.Engine.taps.post.track
  local function receive_calls()
    local removed, made = 0, 0
    for _, c in ipairs(env.calls) do
      if c[1] == "RemoveTrackSend" and c[2] == hidden then removed = removed + 1 end
      if c[1] == "CreateTrackSend" and c[2] == env.selected and c[3] == hidden then made = made + 1 end
    end
    return removed, made
  end
  env.change_count = 2; env.calls = {}; env.now = env.now + 1
  frame(M, env)
  local removed, made = receive_calls()
  eq(removed, 0, "the meter's own receive stays"); eq(made, 0, "no second send")
  hidden.recv_src = { name = "Other" }   -- an undo brought back a send from another track
  env.change_count = 3; env.calls = {}; env.now = env.now + 1
  frame(M, env)
  removed, made = receive_calls()
  eq(removed, 1, "the wrong receive was removed"); eq(made, 1, "a new send from the metered track")
end)

test("a hidden track with metering switched off is put back to stereo RMS", function()
  local M, env = load_meter({ tracks = { { tap = true, tag = "post", values = { I_VUMODE = 1 } } } })
  frame(M, env)
  local vu
  for _, c in ipairs(env.calls) do
    if c[1] == "SetMediaTrackInfo_Value" and c[3] == "I_VUMODE" then vu = c[4] end
  end
  eq(vu, 4)
end)

test("a duplicate hidden track is deleted only when it is empty", function()
  local keep = { tap = true, tag = "post" }
  local empty = { tap = true, tag = "post" }
  local used = { tap = true, tag = "post", items = 1 }
  local M, env = load_meter({ tracks = { keep, empty, used } })
  frame(M, env)
  local deleted, untagged = {}, false
  for _, c in ipairs(env.calls) do
    if c[1] == "DeleteTrack" then deleted[#deleted + 1] = c[2] end
    if c[1] == "GetSetMediaTrackInfo_String" and c[2] == used and c[3] == "P_EXT:fancy_meter_tap"
       and c[4] == "" then untagged = true end
  end
  eq(#deleted, 1, "one track deleted"); eq(deleted[1], empty, "the empty one")
  eq(untagged, true, "the one with an item is untagged")
  eq(M.Engine.taps.post.track, keep)
end)

-- Amendment A: track-colour top bar, readout boxes, target box, text size

test("the target distance is the target minus the hold", function()
  local L = load_meter().Logic
  eq(L.to_target(-21.2, -18, true), "+3.2", "3.2 dB under the target: add 3.2")
  eq(L.to_target(-16.4, -18, true), "-1.6", "1.6 dB over the target")
  eq(L.to_target(-18.04, -18, true), "0.0", "on target")
  eq(L.to_target(-150, -18, true), "–", "silence")
  eq(L.to_target(-21.2, -18, false), "–", "target off")
end)

test("value sizes step down from the scaled size to the small one", function()
  local L = load_meter().Logic
  eq(table.concat(L.size_steps(32, 16, 13, 11), ","), "32,16,13,11")
  eq(table.concat(L.size_steps(16, 16, 13, 11), ","), "16,13,11", "Normal: the scaled size is the base")
  eq(table.concat(L.size_steps(21, 14, 13, 11), ","), "21,14,13,11")
end)

test("readout boxes take the first size that fits, then whole dB, then one over the other", function()
  local L = load_meter().Logic
  local w1, w0 = { 80, 44, 36, 28 }, 20   -- "-88.8" at each step, "-88" at the smallest
  local form, step, dec = L.readout_form(100, 204, w1, w0); eq(form, "side"); eq(step, 1); eq(dec, 1)
  form, step, dec = L.readout_form(60, 124, w1, w0);        eq(form, "side"); eq(step, 2); eq(dec, 1)
  form, step, dec = L.readout_form(30, 64, w1, w0);         eq(form, "side"); eq(step, 4); eq(dec, 1)
  form, step, dec = L.readout_form(24, 52, w1, w0);         eq(form, "side"); eq(step, 4); eq(dec, 0)
  form, step, dec = L.readout_form(15, 34, w1, w0);         eq(form, "stack"); eq(step, 4); eq(dec, 1)
  form, step, dec = L.readout_form(10, 24, w1, w0);         eq(form, "stack"); eq(step, 4); eq(dec, 0)
  form, step, dec = L.readout_form(8, 18, w1, w0);          eq(form, "stack"); eq(step, 4); eq(dec, 0)
  form, step, dec = L.readout_form(nil, 50, w1, w0);        eq(form, "stack"); eq(step, 2); eq(dec, 1)   -- the strip
end)

test("the target box drops its labels, then itself, when it does not fit", function()
  local L = load_meter().Logic
  local steps = { { w = 60, h = 28 }, { w = 40, h = 14 }, { w = 36, h = 13 }, { w = 30, h = 11 } }
  local step, labels = L.target_box_form(70, 200, steps, 22, 11, 6); eq(step, 1); eq(labels, true)
  step, labels = L.target_box_form(38, 200, steps, 22, 11, 6);       eq(step, 3); eq(labels, true)
  step, labels = L.target_box_form(70, 30, steps, 22, 11, 6);        eq(step, 3); eq(labels, true)   -- too tall above
  step, labels = L.target_box_form(30, 200, steps, 22, 11, 6);       eq(step, 4); eq(labels, true)
  step, labels = L.target_box_form(30, 20, steps, 22, 11, 6);        eq(step, 4); eq(labels, false)
  step, labels = L.target_box_form(30, 200, steps, 32, 11, 6);       eq(step, 4); eq(labels, false)
  eq(L.target_box_form(25, 200, steps, 22, 11, 6), nil, "values too wide: the line only")
  eq(L.target_box_form(30, 10, steps, 22, 11, 6), nil, "values too tall: the line only")
end)

local function number_dbs(list)
  local out = {}
  for _, n in ipairs(list) do out[#out + 1] = n.db .. "@" .. n.y end
  return table.concat(out, " ")
end

test("a scale number is skipped when it does not fit the pair or touches the target box", function()
  local L = load_meter().Logic
  local marks = { { db = 0, y = 100, w = 20 }, { db = -6, y = 130, w = 20 }, { db = -12, y = 160, w = 26 },
                  { db = -18, y = 190, w = 26 }, { db = -60, y = 300, w = 26 } }
  local a = { pair_w = 30, text_h = 12, top = 100, bottom = 300, db_min = -60, db_max = 0 }
  eq(number_dbs(L.scale_numbers(marks, a)), "0@100 -6@124 -12@154 -18@184 -60@288", "centred on its line, kept inside the bars")
  a.pair_w = 22
  eq(number_dbs(L.scale_numbers(marks, a)), "0@100 -6@124", "the wider numbers do not fit")
  a.pair_w, a.box_top, a.box_bottom = 30, 150, 175
  eq(number_dbs(L.scale_numbers(marks, a)), "0@100 -6@124 -18@184 -60@288", "-12 is under the target box")
  a.box_top, a.box_bottom = 136, 150
  eq(number_dbs(L.scale_numbers(marks, a)), "0@100 -12@154 -18@184 -60@288", "-6 touches the target box")
  a.box_top, a.box_bottom, a.db_min = nil, nil, -12
  eq(number_dbs(L.scale_numbers(marks, a)), "0@100 -6@124 -12@154", "outside the meter's range")
  a.db_min = -60
  local close = { { db = 0, y = 100, w = 20 }, { db = -6, y = 105, w = 20 }, { db = -12, y = 118, w = 20 } }
  eq(number_dbs(L.scale_numbers(close, a)), "0@100 -12@112", "a number that would overlap the one above is skipped")
end)

test("MAX resets Max only, the rolling box restarts the rolling window only", function()
  local L = load_meter().Logic
  local function point()
    return { max_peak = -3, max_rms = -9, roll_peak = -4, roll_rms = -10, disp_roll_peak = -4, disp_roll_rms = -10,
             history = { { time = 1, peak = -4, rms = -10 } } }
  end
  local p = point()
  L.reset_box(p, "peak", "max")
  eq(p.max_peak, -150); eq(p.roll_peak, -4); eq(p.disp_roll_peak, -4); eq(p.history[1].peak, -4)
  eq(p.max_rms, -9); eq(p.roll_rms, -10)
  p = point()
  L.reset_box(p, "rms", "roll")
  eq(p.roll_rms, -150); eq(p.disp_roll_rms, -150); eq(p.history[1].rms, -150)
  eq(p.max_rms, -9, "Max stays"); eq(p.roll_peak, -4); eq(p.history[1].peak, -4); eq(p.max_peak, -3)
end)

test("text size is Normal at first, is restored, and a value that is not 1, 2 or 3 reads as Normal", function()
  eq(load_meter().State.text_size, 1)
  eq(load_meter().DEFAULTS.text_size, 1)
  eq(load_meter({ ext = { S_text_size = "3" } }).State.text_size, 3)
  eq(load_meter({ ext = { S_text_size = "7" } }).State.text_size, 1)
  eq(load_meter({ ext = { S_text_size = "1.5" } }).State.text_size, 1)
  local T = load_meter().TEXT_SCALE
  eq(#T, 3); eq(T[1], 1); eq(T[2], 1.5); eq(T[3], 2)
end)

test("text size is saved when it changes", function()
  local M, env = load_meter()
  frame(M, env); env.calls = {}
  M.State.text_size = 2
  frame(M, env)
  local writes = ext_writes(env)
  eq(#writes, 1); eq(writes[1][3], "S_text_size"); eq(writes[1][4], "2")
end)

test("the options menu offers the three text sizes", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  reaper.ImGui_BeginPopup = function(_, id) return id == "options" end
  local items = {}
  reaper.ImGui_MenuItem = function(_, label, _, selected)
    items[#items + 1] = label .. (selected and "*" or "")
    return label == "Extra large"
  end
  frame(M, env)
  local t = "|" .. table.concat(items, "|") .. "|"
  assert(t:find("|Stereo balance*|Normal*|Large|Extra large|", 1, true), t)
  assert(drawn(env):find("|Text size|", 1, true), "the heading")
  eq(M.State.text_size, 3, "a click on Extra large")
end)

test("the top bar has the track name and no title, and the Show row no label", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "Piano" }
  M.State.tgt_rms_active = true
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|1 · Piano|", 1, true), t)
  for _, gone in ipairs({ "TRACK METER", "FANCY", "Show", "dB", "TGT", "Lock" }) do
    assert(not t:find("|" .. gone .. "|", 1, true), gone .. " is still drawn")
  end
  assert(t:find("|Input|", 1, true) and t:find("|Post-fader|", 1, true), "the Show buttons stay")
end)

test("a floating window has a close button, a docked one has none", function()
  local M, env = load_meter({ visible = true })
  env.click = "##close"
  frame(M, env)
  eq(env.deferred, false, "floating: the click closes the window")
  M, env = load_meter({ visible = true, docked = true })
  env.click = "##close"
  frame(M, env)
  eq(env.deferred, true, "docked: there is no close button to click")
end)

test("the padlock in the name pill locks and unlocks", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  frame(M, env)
  env.click = "###lock"
  frame(M, env)
  eq(M.State.is_locked, true)
  frame(M, env)
  eq(M.State.is_locked, false)
  env.selected = nil
  frame(M, env); frame(M, env)
  eq(M.State.is_locked, false, "no track: the padlock is not drawn")
end)

test("one group has no caption, two have one each", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  assert(not drawn(env):find("|POST-FADER|", 1, true), "one group: no caption")
  assert(drawn(env):find("STEREO BALANCE · POST-FADER", 1, true), "the balance still names its point")
  M.State.show_in = true
  for _ = 1, 3 do frame(M, env) end
  env.texts = {}; frame(M, env)
  assert(drawn(env):find("|INPUT|", 1, true) and drawn(env):find("|POST-FADER|", 1, true))
end)

test("each pair has a MAX box, a rolling box and its scale numbers", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local seen = {}
  for _, t in ipairs(env.texts) do seen[t] = (seen[t] or 0) + 1 end
  eq(seen["MAX"], 2); eq(seen["3 S"], 2)
  eq(seen["-0-"], 2, "one per pair, centred across it"); eq(seen["-6-"], 2); eq(seen["-60-"], 2)
end)

test("the Shortcuts tab explains the boxes", function()
  local M, env = load_meter({ visible = true })
  M.State.show_settings = true
  frame(M, env)
  local t = drawn(env)
  assert(t:find("|Click MAX : Reset that column's Max.|", 1, true))
  assert(t:find("|Click 3 S : Restart that column's rolling window.|", 1, true))
  assert(t:find("|MAX = highest since reset. 3 S = highest in the rolling window. "
                .. "The target box shows how far each is from the target.|", 1, true))
  assert(not t:find("Click the readouts", 1, true) and not t:find("TGT", 1, true))
end)

-- Fix batch after the first real-REAPER test of Amendment A

test("the strip's left column fits the top bar, up to a third of the window", function()
  local L = load_meter().Logic
  eq(L.strip_col_w(300, 150, 1200), 300, "the full name fits")
  eq(L.strip_col_w(500, 150, 1200), 400, "capped at a third")
  eq(L.strip_col_w(100, 150, 1200), 150, "never under the bar's least width")
  eq(L.strip_col_w(500, 150, 300), 150, "the least width wins over the cap")
end)

test("the clip count shortens to the number before the name is cut", function()
  local L = load_meter().Logic
  eq(L.clip_short(false, 120, 150), false, "the name fits beside the long label")
  eq(L.clip_short(false, 120, 120), false)
  eq(L.clip_short(false, 121, 120), true, "the name would be cut")
  eq(L.clip_short(true, 10, 150), true, "narrow window")
end)

test("the target box value is never larger than the readout value", function()
  local L = load_meter().Logic
  local steps = { { w = 60, h = 28 }, { w = 40, h = 14 }, { w = 36, h = 13 }, { w = 30, h = 11 } }
  local step, labels = L.target_box_form(70, 200, steps, 22, 11, 6, 13); eq(step, 3); eq(labels, true)
  step, labels = L.target_box_form(70, 200, steps, 22, 11, 6, 28);       eq(step, 1); eq(labels, true)
  step, labels = L.target_box_form(70, 200, steps, 22, 11, 6, 11);       eq(step, 4); eq(labels, true)
  step, labels = L.target_box_form(70, 20, steps, 22, 11, 6, 13);        eq(step, 4); eq(labels, false)
end)

test("a scale number too wide for the pair is drawn bare, or not at all", function()
  local L = load_meter().Logic
  local marks = { { db = 0, y = 100, w = 20, w_bare = 8 }, { db = -12, y = 160, w = 26, w_bare = 14 },
                  { db = -18, y = 190, w = 26, w_bare = 14 } }
  local a = { pair_w = 30, text_h = 12, top = 100, bottom = 300, db_min = -60, db_max = 0 }
  local function forms(list)
    local out = {}
    for _, n in ipairs(list) do out[#out + 1] = n.db .. (n.bare and "b" or "") end
    return table.concat(out, " ")
  end
  eq(forms(L.scale_numbers(marks, a)), "0 -12 -18", "all fit in full")
  a.pair_w = 22
  eq(forms(L.scale_numbers(marks, a)), "0 -12b -18b", "the wide ones lose their dashes")
  a.pair_w = 10
  eq(forms(L.scale_numbers(marks, a)), "0b", "the wide ones do not fit even bare")
  a.pair_w = 6
  eq(forms(L.scale_numbers(marks, a)), "", "none fits")
end)

test("after a play start, a level present only while the meters settle never reaches Max", function()
  local M, env = load_meter()
  env.selected = { name = "B" }
  env.tap_levels = { post = QUIET }
  for _ = 1, WARM do frame(M, env) end        -- stopped; the send has settled
  near(M.State.points.post.max_peak, -30, 0.01, "read while stopped")
  env.play_state = 1
  env.tap_levels = { post = OVER }            -- the hidden track still holds the last track's level
  for i = 0, 44 do
    if i == 14 then env.tap_levels = { post = QUIET } end   -- gone well inside the engine's SETTLE (0.5 s)
    env.play_pos = i / 30
    frame(M, env)
    local p = M.State.points.post
    assert(p.max_peak <= -30 + 0.01 and p.max_rms <= -30 + 0.01, "Max read the stale level at frame " .. i)
    assert(p.roll_peak <= -30 + 0.01 and p.peak_l <= -30 + 0.01, "bar or rolling hold read the stale level at frame " .. i)
  end
  eq(M.State.clip_count, 0, "no clip logged")
  near(M.State.points.post.max_peak, -30, 0.01, "read once the meters settled")
  near(M.State.points.post.max_rms, -40, 0.5)
end)

-- Tests appended by later tasks go above this line.
local failed = false
for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if ok then count = count + 1
  else failed = true; io.stderr:write("FAIL " .. t.name .. ": " .. tostring(err) .. "\n") end
end
if failed then os.exit(1) end
print("ok " .. count .. " tests")
