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
--   calls                       every SetExtState as { "SetExtState", section, key, value }
--   opts (optional table)       fields copied into env before the script loads
local function load_meter(opts)
  local env = { ext = {}, calls = {}, now = 100.0, play_state = 0, play_pos = 0, selected = nil, master_selected = false,
                master = { name = "" }, levels = {}, visible = false, keys = {}, mods = 0, pushed = {}, texts = {} }
  for k, v in pairs(opts or {}) do env[k] = v end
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
    ValidatePtr = function(ptr) return ptr ~= nil end,
    GetSetMediaTrackInfo_String = function(track) return true, track.name end,
    GetMediaTrackInfo_Value = function(track) return track == env.master and -1 or 1 end,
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
  eq(#env.calls, 0, "nothing changed, nothing written")
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  eq(env.calls[1][3], "S_show_in"); eq(env.calls[1][4], "true"); eq(#env.calls, 1)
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
