-- Run from the repo root: lua docs/superpowers/tests/track_meter_spec.lua
local SCRIPT = "Metering/Fancy_Selected Track Meter.lua"

-- Names ReaImGui 0.10 no longer has (Dear ImGui renamed them to TabSelected / TabDimmed / TabDimmedSelected)
local MISSING = { ImGui_Col_TabActive = true, ImGui_Col_TabUnfocused = true, ImGui_Col_TabUnfocusedActive = true }

local function amp(db) return 10 ^ (db / 20) end

-- Loads a fresh copy of the script against a stubbed `reaper`. env is what the stub answers with:
--   now, play_state, play_pos   clock and transport
--   selected, master_selected   the selected normal track (a table) and whether the master is selected
--   levels                      Track_GetPeakInfo by channel (0, 1 peak; 1024, 1025 loudness), linear
--   visible                     what ImGui_Begin answers for the main window
--   keys, mods                  keys[name] = "press" | "repeat" (a held key repeating), GetKeyMods
--   pushed                      every PushStyleColor as { id, colour }
--   texts                       every text drawn with DrawList_AddTextEx
--   ext                         what GetExtState answers, keyed "S_show_in" and the like
--   calls                       every recorded call as { name, args... } (SetExtState, InsertTrackAtIndex,
--                               CreateTrackSend, RemoveTrackSend, SetTrackSendInfo_Value,
--                               SetMediaTrackInfo_Value, GetSetMediaTrackInfo_String sets, DeleteTrack, Undo_BeginBlock)
--   tracks                      what CountTracks / GetTrack answer; InsertTrackAtIndex appends { tap = true }.
--                               A test may pre-fill { tap = true, tag = "post" } for hidden tracks saved in the project
--   change_count, project       what GetProjectStateChangeCount and EnumProjects answer
--   atexit                      the functions given to reaper.atexit
--   A track table may carry name, tag (its fancy_meter_tap value), guid, and dead (ValidatePtr fails).
--   GetTrackNumSends answers a canned 1: the stub stores nothing about sends.
--   opts (optional table)       fields copied into env before the script loads
local function load_meter(opts)
  local env = { ext = {}, calls = {}, now = 100.0, play_state = 0, play_pos = 0, selected = nil, master_selected = false,
                master = { name = "" }, levels = {}, visible = false, keys = {}, mods = 0, pushed = {}, texts = {},
                tracks = {}, change_count = 1, project = { name = "project" }, atexit = {} }
  for k, v in pairs(opts or {}) do env[k] = v end
  local function record(name, ...) env.calls[#env.calls + 1] = { name, ... } end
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
    CreateTrackSend = function(...) record("CreateTrackSend", ...); return 0 end,
    RemoveTrackSend = function(...) record("RemoveTrackSend", ...); return true end,
    SetTrackSendInfo_Value = function(...) record("SetTrackSendInfo_Value", ...); return true end,
    SetMediaTrackInfo_Value = function(...) record("SetMediaTrackInfo_Value", ...); return true end,
    DeleteTrack = function(...) record("DeleteTrack", ...) end,
    Undo_BeginBlock = function(...) record("Undo_BeginBlock", ...) end,
    GetTrackColor = function() return 0 end,
    Track_GetPeakInfo = function(_, channel) return env.levels[channel] or 0 end,
    ImGui_Begin = function(_, title)
      if title == "Track Meters" then return env.visible, true end
      return true, true
    end,
    ImGui_GetCursorScreenPos = function() return 0, 0 end,
    ImGui_GetWindowWidth = function() return 400 end,
    ImGui_GetWindowHeight = function() return 900 end,
    ImGui_CalcTextSize = function() return 40, 13 end,
    ImGui_GetMousePos = function() return 0, 0 end,
    ImGui_Combo = function(_, _, current) return false, current end,
    ImGui_IsKeyPressed = function(_, key, key_repeat)
      local state = env.keys[key]
      if state == "press" then return true end
      if state == "repeat" then return key_repeat ~= false end
      return false
    end,
    ImGui_GetKeyMods = function() return env.mods end,
    ImGui_Mod_None = function() return 0 end,
    ImGui_PushStyleColor = function(_, id, colour) env.pushed[#env.pushed + 1] = { id, colour } end,
    ImGui_DrawList_AddTextEx = function(_, _, _, _, _, _, text) env.texts[#env.texts + 1] = text end,
  }, {
    __index = function(_, name)
      if MISSING[name] then return nil end
      if name:match("^ImGui_Key_") or name:match("^ImGui_Col_") then
        return function() return name end   -- an enum answers with its own name
      end
      if name:match("Flags_") then return function() return 0 end end   -- flags get or-ed together
      return function() end
    end,
  })
  FANCY_METER_TEST = true   -- luacheck: ignore 111 (the script returns its internals instead of running)
  return dofile(SCRIPT), env
end

-- One frame of the script's loop, dt seconds after the last one
local function frame(M, env, dt)
  env.now = env.now + (dt or 1 / 30)
  M.loop()
end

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
  frame(M, env)
  near(M.State.num_peak_max, -6, 0.01, "infinite peak hold")
end)

local QUIET = { [0] = amp(-30), [1] = amp(-30), [1024] = amp(-40), [1025] = amp(-40) }
local OVER  = { [0] = amp(1), [1] = amp(-2), [1024] = amp(-8), [1025] = amp(-8) }

test("the master track is metered when it is selected", function()
  local M, env = load_meter()
  env.master_selected = true
  env.levels = { [0] = amp(-3), [1] = amp(-3), [1024] = amp(-14), [1025] = amp(-14) }
  frame(M, env)
  eq(M.State.last_active_track, env.master, "metered track")
  near(M.State.num_peak_max, -3, 0.01, "infinite peak hold")
end)

test("the RMS bars start at silence", function()
  local M, env = load_meter()
  frame(M, env)   -- nothing selected, nothing playing
  near(M.State.rms_smooth_l, -150, 10, "left RMS bar")
  near(M.State.rms_smooth_r, -150, 10, "right RMS bar")
end)

-- The left RMS bar half a second after the level steps from -40 to -10 dB, drawn at fps frames a second
-- (fps even, so that half a second is a whole number of frames)
local function rms_after_step(fps)
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.levels = QUIET
  frame(M, env, 1 / fps)   -- from silence the bar goes straight to -40
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-10), [1025] = amp(-10) }
  for _ = 1, fps // 2 do frame(M, env, 1 / fps) end
  return M.State.rms_smooth_l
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
  frame(M, env)
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-10), [1025] = amp(-12) }
  local bar_max = -150
  for _ = 1, 10 do
    frame(M, env)
    bar_max = math.max(bar_max, M.State.rms_smooth_l, M.State.rms_smooth_r)
  end
  near(M.State.num_rms_max, bar_max, 1e-9, "infinite RMS hold")
  near(M.State.roll_rms_max, bar_max, 1e-9, "rolling RMS hold")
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
    if text == "12 CLIPS" then shown = true end
  end
  eq(shown, true, "the header shows 12 CLIPS")
  env.selected = { name = "Bass" }   -- another track starts from zero
  frame(M, env)
  eq(M.State.clip_count, 0, "count after a track change")
end)

test("a letter shortcut with a modifier held does nothing", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.visible = true
  env.keys = { ImGui_Key_L = "press" }
  env.mods = 4096   -- Cmd+L, Ctrl+L and the like belong to REAPER or the system
  frame(M, env)
  eq(M.State.is_locked, false, "lock")
end)

test("holding L toggles the lock once", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  env.visible = true
  env.keys = { ImGui_Key_L = "press" }
  frame(M, env)
  eq(M.State.is_locked, true, "after the press")
  env.keys = { ImGui_Key_L = "repeat" }
  frame(M, env)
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
  env.keys = { ImGui_Key_L = "press" }
  frame(M, env)
  env.keys = {}
  eq(M.State.is_locked, true, "locked")
  local again = { name = "Vox", guid = "{VOX}" }   -- an undo gave the track a new pointer
  vox.dead = true; env.tracks = { again }; env.selected = { name = "Bass" }
  frame(M, env)
  eq(M.State.is_locked, true, "still locked")
  eq(M.Engine.metered_track(), again)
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
