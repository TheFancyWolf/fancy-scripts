-- @description Fancy Selected Track Meter
-- @author Fancy Scripts
-- @version 11.1.0
-- @changelog
--   + The original look is back: track-colour header with the name pill and padlock, clip badge, menu button, stereo balance, PEAK and RMS pairs with the infinite and rolling boxes, scale numbers and the target marker
--   + Your own meter colours, colour pickers, column gap, dim opacity, separate RMS range and target marker size, indent and opacity are back
--   + IN / PRE / POST under the header (keys 1, 2 and 3) turn each level on and off: every level that is on gets its own PEAK and RMS pair, side by side; Post-fader only by default
--   + Meter Text Size in Settings: Normal, Large or Extra large for the track name, the readout values and the target marker values
--   + Kept from 10.x: real RMS, Input / Pre-fader / Post-fader through hidden metering tracks, Esc closes a floating window, Space plays and stops
--   - The Show row, status line and options menu of 10.x
-- @about
--   Real-time visual metering display for the selected track, with customizable colors, peak hold and docking support.
--   Shows Input (before the track's FX), Pre-fader (after the FX) and Post-fader, each on its own or side by side.
--   Levels are read through hidden, clearly named metering tracks ("Fancy Meter: ...") that stay in the project.
--   Requirements: ReaImGui extension (install via ReaPack)
-- @donation https://github.com/sponsors/TheFancyWolf
-- @link Website https://github.com/TheFancyWolf/fancy-scripts
-- @provides
--   [main] .
--   [nomain] ../_lib/*.lua
--   [nomain] ../_lib/fonts/*

-------------------------------------------------------------------------------
-- 1. DEPENDENCY CHECK
-------------------------------------------------------------------------------
if not reaper.ImGui_CreateContext then
  reaper.ShowMessageBox(
    "This script requires the ReaImGui extension.\n\n"
    .. "Install via Extensions > ReaPack > Browse Packages > 'ReaImGui'.",
    "Fancy Selected Track Meter -- Missing ReaImGui", 0)
  return
end

local ctx = reaper.ImGui_CreateContext('Selected Track Meter', reaper.ImGui_ConfigFlags_DockingEnable())

-------------------------------------------------------------------------------
-- 2. SHARED LIBRARY BOOTSTRAP
-------------------------------------------------------------------------------
local script_dir = debug.getinfo(1, "S").source:match([[^@?(.*[\/])[^\/]-$]])
package.path = script_dir .. "../_lib/?.lua;" .. package.path

local Theme = require("theme")
local Utils = require("utils")

-------------------------------------------------------------------------------
-- 3. VISUAL SETTINGS
-------------------------------------------------------------------------------
-- The meter's own look, by the owner's decision (not the shared theme)
local VisualSettings = {
    Window_Padding   = 15,

    -- Meter Theming (Edit these HEX values to customize)
    Color_Background = 0x202020FF,
    Color_MeterBG    = 0x1A1A1AFF,
    Color_Safe       = 0x0088CCFF,
    Color_Warn       = 0xE0B000FF,
    Color_Clip       = 0xDD0000FF,
    Color_Text       = 0xAAAAAAFF,
    Color_TextDim    = 0x777777FF,
    Color_GridLine   = 0x444444FF,
    Color_TextShadow = 0x000000AA,
    Color_TrackName  = 0xFFFFFFFF,
    Color_DefaultTrk = 0x666666FF,
    Color_TargetLine = 0x00FFCCFF,
    Color_TargetDim  = 0x444444FF,

    -- Settings Controls Theming
    Color_SettingsFrame  = 0x333333FF,
    Color_SettingsHover  = 0x4A4A4AFF,
    Color_SettingsAccent = 0x0088CCFF,

    -- Tab Navigation Theming (also the IN / PRE / POST switch)
    Tab_Inactive         = 0x2A2A2AFF,
    Tab_Hovered          = 0x4A4A4AFF,
    Tab_Active           = 0x0088CCFF,

    -- Settings Window Title Bar Theming
    Color_TitleBg        = 0x1A1A1AFF,
    Color_TitleActive    = 0x333333FF,

    Color_DimFactor  = 0.85,
    Dim_Opacity_Pct  = 0.75,

    Meter_Spacing    = 2,
    Meter_Kerning    = 2,
    Header_Height    = 50,

    -- Level switch under the header
    Switch_Height    = 20,
    Switch_Gap       = 8,
    Switch_Dim       = 0.5,   -- opacity of a level the track does not have (master: IN, PRE)

    -- Two or three levels side by side
    Level_Label_Height = 22,  -- the INPUT / PRE-FADER / POST-FADER line over each level's pairs
    Level_Gap          = 16,  -- between two levels, a grid-coloured line in its middle

    -- Typography Controls
    Global_Font_Family     = 'Verdana',
    Tooltip_Font_Size      = 16,
    Settings_Font_Size     = 16,
    Target_Large_Font_Size = 16,
    Tooltip_Padding        = 12,
}

-------------------------------------------------------------------------------
-- 4. FUNCTIONAL STATE & DEFAULTS
-------------------------------------------------------------------------------
local POINTS = { "in", "pre", "post" }   -- signal order; keys 1, 2, 3

local POINT_INFO = {
    ["in"]  = { label = "Input",      switch = "IN",   tip = "Level before the track's FX. Click to show or hide. (1)",
                send_mode = 1, track_name = "Fancy Meter: Input (metering only)" },
    pre     = { label = "Pre-fader",  switch = "PRE",  tip = "Level after the FX, before the fader. Click to show or hide. (2)",
                send_mode = 3, track_name = "Fancy Meter: Pre-fader (metering only)" },
    post    = { label = "Post-fader", switch = "POST", tip = "Level after the fader and pan, as it leaves the track. Click to show or hide. (3)",
                send_mode = 0, track_name = "Fancy Meter: Post-fader (metering only)" },
}

local TIP_MASTER_ONLY_POST = "The master track has only a post-fader level."
local TIP_INSTRUMENT_INPUT = "Input meters audio only, MIDI is not shown."

local DEFAULTS = {
    show_in   = false,   -- the levels that are on; at least one always is
    show_pre  = false,
    show_post = true,
    text_size = 1,
}

-- Text size 1 Normal, 2 Large, 3 Extra large: the factor on the track name, the readout values and the
-- target marker values
local TEXT_SCALE = { 1, 1.5, 2 }
local TEXT_SIZE_NAMES = "Normal\0Large\0Extra large\0"

-- One measuring record per point; levels in dB, silence -150
local function new_point()
    return {
        peak_l = -150, peak_r = -150,     -- peak bars (with falloff)
        rms_l  = -150, rms_r  = -150,     -- RMS bars (smoothed)
        max_peak = -150, max_rms = -150,  -- infinite holds
        history  = {},                    -- { time, peak, rms } for the rolling holds
        roll_peak = -150, roll_rms = -150,
        disp_roll_peak = -150, disp_roll_rms = -150,
    }
end

local function reset_point(p)
    for k, v in pairs(new_point()) do p[k] = v end
end

-- Clears the holds of a point (play start, track change); the bars keep moving
local function clear_holds(p)
    p.max_peak, p.max_rms = -150, -150
    p.history = {}
    p.disp_roll_peak, p.disp_roll_rms = -150, -150
end

local State = {
    show_in             = DEFAULTS.show_in,     -- the levels that are on (IN / PRE / POST, keys 1 2 3)
    show_pre            = DEFAULTS.show_pre,
    show_post           = DEFAULTS.show_post,
    shown               = {},                   -- [id] = true for every level shown last frame
    balance_point       = nil,                  -- the level the balance was read from last frame
    show_settings       = false,
    show_balance_meter  = true,

    meter_scale_mode    = 1,

    is_locked           = false,
    locked_track        = nil,
    locked_guid         = nil,   -- finds the locked track again if an undo gives it a new pointer
    last_active_track   = nil,

    -- Balance Drift Parameters
    balance_meter_height   = 80,
    balance_db_scale       = 12.0,
    balance_window_sec     = 2.0,
    balance_window_sec_fast= 0.15,
    balance_val            = 0.0,
    balance_val_fast       = 0.0,

    column_gap    = 12,
    peak_warn_db  = -6.0,

    peak_db_min   = -60.0,
    peak_db_max   = 0.0,
    rms_db_min    = -60.0,
    rms_db_max    = 0.0,

    meter_width   = 50,
    falloff_db_sec= 20.0,
    damping       = 0.15,

    points        = {},    -- [id] = a record from new_point(), one for every id in POINTS

    tgt_peak_active = false,
    tgt_peak_db     = -10.0,
    tgt_rms_active  = false,
    tgt_rms_db      = -18.0,

    -- Target Marker Appearance
    tgt_marker_size     = 1,    -- 0: Small, 1: Large (Defaulted to Large)
    tgt_marker_indent   = 8.0,  -- px
    tgt_marker_bg_alpha = 0.75, -- Glassy Opacity

    rolling_window_sec = 3.0,

    text_size          = DEFAULTS.text_size,   -- an index into TEXT_SCALE

    -- Actionable Clip Logging State
    clip_log           = {},   -- the last 10 clips, newest first
    clip_count         = 0,    -- every clip since the log was last cleared
    show_clip_log      = false,
    last_clip_time     = -100,

    play_state         = 0,
    play_start_time    = 0,
    last_time          = reaper.time_precise()
}

for _, id in ipairs(POINTS) do State.points[id] = new_point() end

local PersistStateKeys = {
    "show_in", "show_pre", "show_post",
    "show_balance_meter", "meter_scale_mode",
    "balance_meter_height", "balance_db_scale", "balance_window_sec", "balance_window_sec_fast",
    "column_gap", "peak_db_min", "peak_db_max", "rms_db_min", "rms_db_max",
    "falloff_db_sec", "damping",
    "tgt_peak_active", "tgt_peak_db", "tgt_rms_active", "tgt_rms_db",
    "tgt_marker_size", "tgt_marker_indent", "tgt_marker_bg_alpha",
    "rolling_window_sec", "text_size"
}

local PersistVisualKeys = {
    "Color_Safe", "Color_Warn", "Color_Clip", "Color_TargetLine",
    "Color_MeterBG", "Color_Background", "Dim_Opacity_Pct",
    "Tooltip_Font_Size", "Settings_Font_Size",
    "Tab_Inactive", "Tab_Hovered", "Tab_Active"
}

-------------------------------------------------------------------------------
-- 5. STATE PERSISTENCE
-------------------------------------------------------------------------------
local function LoadSettings()
    -- Load Functional State
    for _, k in ipairs(PersistStateKeys) do
        local val = reaper.GetExtState("FW_TrackMeter", "S_"..k)
        if val ~= "" then
            if type(State[k]) == "boolean" then State[k] = (val == "true")
            elseif type(State[k]) == "number" then State[k] = tonumber(val) or State[k]
            else State[k] = val end
        end
    end
    -- Load Visual Settings (Colors and Sizes)
    for _, k in ipairs(PersistVisualKeys) do
        local v = VisualSettings[k]
        local val = reaper.GetExtState("FW_TrackMeter", "V_"..k)
        if val ~= "" then
            if type(v) == "boolean" then VisualSettings[k] = (val == "true")
            elseif type(v) == "number" then VisualSettings[k] = tonumber(val) or v
            else VisualSettings[k] = val end
        end
    end
end

-- The value last written (or loaded) for each ExtState key; persist_changes() writes only what differs
local last_saved = nil

local function persist_changes()
    local first = (last_saved == nil)
    if first then last_saved = {} end
    local function sync(key, value)
        local text = tostring(value)
        if last_saved[key] == text then return end
        if not first then reaper.SetExtState("FW_TrackMeter", key, text, true) end
        last_saved[key] = text
    end
    for _, k in ipairs(PersistStateKeys) do sync("S_"..k, State[k]) end
    for _, k in ipairs(PersistVisualKeys) do sync("V_"..k, VisualSettings[k]) end
end

-- Load previously saved settings before generating fonts
LoadSettings()
persist_changes()   -- the baseline: a change on the very first frame is written

-- Saved settings with every level off open on Post-fader
if not (State.show_in or State.show_pre or State.show_post) then State.show_post = true end

-- A saved text size that is not one of the three reads as the default
if not TEXT_SCALE[State.text_size] then State.text_size = DEFAULTS.text_size end

-- Attach the dynamic font objects using the user's preferred sizes
local base_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, 16)
local bold_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family .. ' Bold', 13)
local tooltip_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Tooltip_Font_Size)
local settings_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Settings_Font_Size)

reaper.ImGui_Attach(ctx, base_font)
reaper.ImGui_Attach(ctx, bold_font)
reaper.ImGui_Attach(ctx, tooltip_font)
reaper.ImGui_Attach(ctx, settings_font)

local cached_tooltip_size = VisualSettings.Tooltip_Font_Size
local cached_settings_size = VisualSettings.Settings_Font_Size

-------------------------------------------------------------------------------
-- 6. MATH & UTILITY FUNCTIONS
-------------------------------------------------------------------------------
local function AmpToDb(amp)
    if not amp or amp <= 0.0000001 then return -150.0 end
    return 20.0 * math.log(amp, 10)
end

local function MapRange(val, in_min, in_max, out_min, out_max)
    if not val or not in_min or not in_max or not out_min or not out_max then return 0 end
    if val ~= val then val = in_min end
    local lowest_in = math.min(in_min, in_max)
    local highest_in = math.max(in_min, in_max)
    local clamped_val = math.max(lowest_in, math.min(val, highest_in))
    local denominator = (in_max - in_min)
    if denominator == 0 then return out_min end
    return (clamped_val - in_min) * (out_max - out_min) / denominator + out_min
end

local function GetYForDb(db, h, mode, min_db, max_db)
    if mode == 2 and min_db < -24.0 then
        local pivot_db = -24.0
        local pivot_y = h * 0.65
        if db >= pivot_db then return MapRange(db, pivot_db, max_db, pivot_y, 0)
        else return MapRange(db, min_db, pivot_db, h, pivot_y) end
    else
        return MapRange(db, min_db, max_db, h, 0)
    end
end

local function GetDbForY(y, h, mode, min_db, max_db)
    if mode == 2 and min_db < -24.0 then
        local pivot_db = -24.0
        local pivot_y = h * 0.65
        if y <= pivot_y then return MapRange(y, pivot_y, 0, pivot_db, max_db)
        else return MapRange(y, h, pivot_y, min_db, pivot_db) end
    else
        return MapRange(y, h, 0, min_db, max_db)
    end
end

local function NativeToImGuiColor(native_col, dim)
    if native_col == 0 then return VisualSettings.Color_DefaultTrk end
    local r_val, g_val, b_val = reaper.ColorFromNative(native_col)
    r_val = math.floor(r_val * dim)
    g_val = math.floor(g_val * dim)
    b_val = math.floor(b_val * dim)
    return (r_val * 16777216) + (g_val * 65536) + (b_val * 256) + 255
end

-- The colour with its alpha multiplied by factor (colours are 0xRRGGBBAA)
local function WithAlpha(col, factor)
    col = math.floor(col)
    return (col & ~0xFF) | math.floor((col & 0xFF) * factor)
end

-------------------------------------------------------------------------------
-- 6b. LEVEL CHOICE AND ROUTING (plain functions on plain tables)
-------------------------------------------------------------------------------
local Logic = {}

-- Only Post-fader exists on the master track
function Logic.point_available(id, is_master)
    return not is_master or id == "post"
end

-- The levels shown, in signal order: those that are on and that the track has; Post-fader when none is
-- left (the master with only Input or Pre-fader on). The choice itself is kept.
function Logic.shown_points(state, is_master)
    local list = {}
    for _, id in ipairs(POINTS) do
        if state["show_" .. id] and Logic.point_available(id, is_master) then list[#list + 1] = id end
    end
    if #list == 0 then list[1] = "post" end
    return list
end

-- The levels the engine keeps a send for: the shown ones
function Logic.wanted_points(state, is_master)
    return Logic.shown_points(state, is_master)
end

-- Turns a level on or off (switch, keys 1 2 3, Settings). Returns true when it changed. A level the track
-- does not have, an unknown one, and the last level that is on change nothing.
function Logic.toggle_point(state, id, is_master)
    if not POINT_INFO[id] or not Logic.point_available(id, is_master) then return false end
    local key = "show_" .. id
    if state[key] then
        local on = 0
        for _, other in ipairs(POINTS) do if state["show_" .. other] then on = on + 1 end end
        if on <= 1 then return false end
    end
    state[key] = not state[key]
    return true
end

-- A level the REAPER way: "-inf" at or below -140, a plus sign above 0; a level that rounds to zero has no sign
function Logic.fmt_db(v)
    if not v or v <= -140 then return "-inf" end
    local text = string.format("%.1f", v)
    if tonumber(text) == 0 then return "0.0" end
    if v > 0 then return "+" .. text end
    return text
end

-- The target minus a hold, signed with one decimal: "+3.2" is 3.2 dB under the target (add 3.2), "-1.6" is
-- 1.6 dB over. "---" for silence or when there is no target.
function Logic.to_target(hold_db, target_db, target_on)
    if not target_on or not hold_db or hold_db <= -140 then return "---" end
    local d = tonumber(string.format("%.1f", target_db - hold_db))
    if d == 0 then return "0.0" end
    if d > 0 then return string.format("+%.1f", d) end
    return string.format("%.1f", d)
end

-- Where the bar turns to the warning and to the clip colour: 1 and 3 dB over the target while it is on,
-- else the warning level and 0 dB
function Logic.zone_edges(target_db, target_on, warn_db)
    if target_on then return target_db + 1.0, target_db + 3.0 end
    return warn_db, 0.0
end

-- The smallest size a value shrinks to when its room is narrow (three levels side by side)
Logic.MIN_TEXT_SIZE = 9

-- The text size a value is drawn at: the wanted size when its width there (want_w) fits the room, else
-- smaller in proportion, never under MIN_TEXT_SIZE
function Logic.fit_size(want, want_w, room)
    if want_w <= room then return want end
    return math.max(Logic.MIN_TEXT_SIZE, math.floor(want * room / want_w))
end

-- A click on a readout box of one column (kind "peak" or "rms") of one point: "max" resets that column's
-- infinite hold only; "roll" restarts that column's rolling window only (from now on)
function Logic.reset_box(p, kind, box)
    if box == "max" then
        p["max_" .. kind] = -150
    elseif box == "roll" then
        for _, entry in ipairs(p.history) do entry[kind] = -150 end
        p["roll_" .. kind], p["disp_roll_" .. kind] = -150, -150
    end
end

-- What to change so the hidden tracks and sends match what is wanted.
--   want = { track = handle|nil, is_master = bool, points = { id, ... } }
--   have = { [id] = { src = handle|nil } }, one entry per hidden track that exists, wanted or not
-- Ops in order: unsend (a send that is not wanted any more), add_tap (a wanted point with no hidden
-- track), send (a wanted send that is missing). The master and "no track" get no sends. No op ever
-- removes a hidden track.
function Logic.routing_ops(want, have)
    local ops = {}
    local wanted = {}
    for _, id in ipairs(want.points) do wanted[id] = true end
    local can_send = want.track ~= nil and not want.is_master

    local src_after = {}
    for _, id in ipairs(POINTS) do
        local h = have[id]
        if h and h.src ~= nil then
            if not wanted[id] or not can_send or h.src ~= want.track then
                ops[#ops + 1] = { op = "unsend", id = id }
            else
                src_after[id] = h.src
            end
        end
    end
    for _, id in ipairs(want.points) do
        if not have[id] then ops[#ops + 1] = { op = "add_tap", id = id } end
    end
    if can_send then
        for _, id in ipairs(want.points) do
            if src_after[id] ~= want.track then ops[#ops + 1] = { op = "send", id = id, src = want.track } end
        end
    end
    return ops
end

-- Tagged tracks in track order -> the first track of each known point, and the rest of them (duplicates).
-- A track whose tag is not a known point id is left alone.
function Logic.adopt(tagged)
    local owned, duplicates = {}, {}
    for _, t in ipairs(tagged) do
        if POINT_INFO[t.point] then
            if owned[t.point] == nil then owned[t.point] = t.track
            else duplicates[#duplicates + 1] = t.track end
        end
    end
    return owned, duplicates
end

-------------------------------------------------------------------------------
-- 6c. METERING ENGINE (hidden metering tracks and the sends that feed them)
-------------------------------------------------------------------------------
-- No undo block, no selection change, no change to a user track's meter mode. Hidden tracks are never
-- deleted (except an empty duplicate for the same point); only the sends come and go.
local RETARGET_DELAY = 0.1   -- s the metered track must stay the same before the sends move
local SETTLE         = 0.5   -- s a hidden track reads silence after its send moved (its meter, RMS window
                             -- included, still holds the old track's audio)
local SCAN_INTERVAL  = 0.5   -- s between two looks for the hidden tracks after project changes
local TAP_KEY        = "P_EXT:fancy_meter_tap"
local ENGINE_ERROR   = "Could not add the hidden metering track. Close the meter and open it again."

-- Hidden-track settings put back whenever something changed them (I_VUMODE handled apart)
local TAP_SETTINGS = {
    { "B_MAINSEND", 0 }, { "B_SHOWINTCP", 0 }, { "B_SHOWINMIXER", 0 }, { "B_SOLO_DEFEAT", 1 },
    { "B_MUTE", 0 }, { "D_VOL", 1 }, { "D_PAN", 0 },
    { "D_PANLAW", 1 },   -- +0 dB: the project's pan law must not lower the reading
    { "I_RECARM", 0 },   -- "arm all tracks" must not arm a hidden track
}

-- Send settings; I_SENDMODE comes from POINT_INFO
local SEND_SETTINGS = {
    { "I_SRCCHAN", 0 }, { "I_DSTCHAN", 0 }, { "D_VOL", 1 }, { "D_PAN", 0 }, { "I_MIDIFLAGS", 31 },
}

local Engine = {
    taps  = {},    -- [id] = { track = MediaTrack, guid = string, src = MediaTrack|nil, settle_until = s|nil }
    error = nil,   -- set when a hidden track could not be added
}

local eng = {
    started       = false,
    project       = nil,
    change_count  = nil,
    last_scan     = -math.huge,
    pending       = nil,   -- the metered track seen last frame
    pending_since = 0,
    target        = nil,   -- the track the sends come from once settled
    target_master = false,
}

local function tap_tag(track)
    local _, tag = reaper.GetSetMediaTrackInfo_String(track, TAP_KEY, "", false)
    return tag or ""
end

local function is_master(track)
    return reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER") == -1
end

-- Removes every receive of a hidden track (they are all the meter's), highest index first, so nothing
-- depends on send indexes on the user's track
local function remove_receives(tap_track)
    for i = (reaper.GetTrackNumSends(tap_track, -1) or 0) - 1, 0, -1 do
        reaper.RemoveTrackSend(tap_track, -1, i)
    end
end

local function apply_tap_settings(track, force)
    for _, s in ipairs(TAP_SETTINGS) do
        if force or reaper.GetMediaTrackInfo_Value(track, s[1]) ~= s[2] then
            reaper.SetMediaTrackInfo_Value(track, s[1], s[2])
        end
    end
    local vu = math.floor(reaper.GetMediaTrackInfo_Value(track, "I_VUMODE") or 0)
    local want_vu = (vu & ~31) | 4   -- stereo RMS, and the "metering disabled" bit cleared
    if force or vu ~= want_vu then reaper.SetMediaTrackInfo_Value(track, "I_VUMODE", want_vu) end
end

local function make_tap(id)
    local count = reaper.CountTracks(0)
    local open_folders = 0
    for i = 0, count - 1 do
        local tr = reaper.GetTrack(0, i)
        if tr then open_folders = open_folders + reaper.GetMediaTrackInfo_Value(tr, "I_FOLDERDEPTH") end
    end
    reaper.InsertTrackAtIndex(count, false)
    local track = reaper.GetTrack(0, count)
    if not track then
        Engine.error = ENGINE_ERROR
        return
    end
    reaper.GetSetMediaTrackInfo_String(track, TAP_KEY, id, true)
    reaper.GetSetMediaTrackInfo_String(track, "P_NAME", POINT_INFO[id].track_name, true)
    if open_folders > 0 then   -- close the folder the last track left open, so it is no unclosed child
        reaper.SetMediaTrackInfo_Value(track, "I_FOLDERDEPTH", -open_folders)
    end
    apply_tap_settings(track, true)
    reaper.TrackList_AdjustWindows(false)
    Engine.taps[id] = { track = track, guid = reaper.GetTrackGUID(track), src = nil }
end

-- The send's mode and settings are set right after it is made, mode first; the point reads silence until
-- the hidden track's meter has settled on the new source
local function add_send(id, src, now)
    local tap = Engine.taps[id]
    if not tap then return end
    local idx = reaper.CreateTrackSend(src, tap.track)
    if not idx or idx < 0 then return end
    reaper.SetTrackSendInfo_Value(src, 0, idx, "I_SENDMODE", POINT_INFO[id].send_mode)
    for _, s in ipairs(SEND_SETTINGS) do reaper.SetTrackSendInfo_Value(src, 0, idx, s[1], s[2]) end
    tap.src = src
    tap.settle_until = now + SETTLE
end

-- True when a hidden track's receives are exactly the meter's send from src (none when src is nil). An
-- undo can bring back a receive from another track while the count still matches.
local function receive_matches(tap_track, src)
    local n = reaper.GetTrackNumSends(tap_track, -1) or 0
    if not src then return n == 0 end
    if n ~= 1 or not reaper.ValidatePtr(src, "MediaTrack*") then return false end
    local from = reaper.GetTrackSendInfo_Value(tap_track, -1, 0, "P_SRCTRACK")
    if not from or from == 0 then return false end
    return reaper.GetTrackGUID(from) == reaper.GetTrackGUID(src)
end

-- Reads the tagged tracks, keeps one per point, puts back their settings and clears sends the meter does
-- not know about (an undo can bring one back). An empty duplicate is deleted; one holding items or FX
-- only loses its tag and is left alone.
local function scan_taps()
    local tagged = {}
    for i = 0, reaper.CountTracks(0) - 1 do
        local tr = reaper.GetTrack(0, i)
        if tr and reaper.ValidatePtr(tr, "MediaTrack*") then
            local tag = tap_tag(tr)
            if tag ~= "" then tagged[#tagged + 1] = { track = tr, point = tag } end
        end
    end
    local owned, duplicates = Logic.adopt(tagged)
    for _, tr in ipairs(duplicates) do
        if reaper.CountTrackMediaItems(tr) == 0 and reaper.TrackFX_GetCount(tr) == 0 then
            reaper.DeleteTrack(tr)
        else
            reaper.GetSetMediaTrackInfo_String(tr, TAP_KEY, "", true)
        end
    end
    local changed_view = false
    for _, id in ipairs(POINTS) do
        local tr, tap = owned[id], Engine.taps[id]
        if not tr then
            Engine.taps[id] = nil   -- made again below if its point is the active one
        else
            if not (tap and tap.track == tr) then
                remove_receives(tr)
                Engine.taps[id] = { track = tr, guid = reaper.GetTrackGUID(tr), src = nil }
            elseif not receive_matches(tr, tap.src) then
                remove_receives(tr)
                tap.src = nil
            end
            if reaper.GetMediaTrackInfo_Value(tr, "B_SHOWINTCP") ~= 0
                or reaper.GetMediaTrackInfo_Value(tr, "B_SHOWINMIXER") ~= 0 then
                changed_view = true
            end
            apply_tap_settings(tr, false)
        end
    end
    if changed_view then reaper.TrackList_AdjustWindows(false) end
end

-- Removes every send the meter made in the current project; the hidden tracks stay
local function remove_sends(project)
    for _, tap in pairs(Engine.taps) do
        if tap.src and reaper.ValidatePtr2(project, tap.track, "MediaTrack*") then remove_receives(tap.track) end
        tap.src = nil
    end
end

local function find_track_by_guid(guid)
    if not guid or guid == "" then return nil end
    local master = reaper.GetMasterTrack(0)
    if master and reaper.GetTrackGUID(master) == guid then return master end
    for i = 0, reaper.CountTracks(0) - 1 do
        local tr = reaper.GetTrack(0, i)
        if tr and reaper.ValidatePtr(tr, "MediaTrack*") and reaper.GetTrackGUID(tr) == guid then return tr end
    end
    return nil
end

function Engine.set_lock(on, track)
    State.is_locked    = on and track ~= nil
    State.locked_track = State.is_locked and track or nil
    State.locked_guid  = State.is_locked and reaper.GetTrackGUID(track) or nil
end

-- The locked track if valid, else the first selected track (master included) that is not a hidden one
function Engine.metered_track()
    if State.is_locked and State.locked_track and reaper.ValidatePtr(State.locked_track, "MediaTrack*") then
        return State.locked_track, is_master(State.locked_track)
    end
    local i = 0
    while true do
        local tr = reaper.GetSelectedTrack2(0, i, true)
        if not tr then return nil, false end
        if tap_tag(tr) == "" then return tr, is_master(tr) end
        i = i + 1
    end
end

-- Called every frame before measuring, also while the window is not drawn
function Engine.update(now)
    -- 1. A project tab switch: the sends leave the old project, its hidden tracks stay there
    local project = reaper.EnumProjects(-1)
    if not eng.started or project ~= eng.project then
        if eng.started then
            if eng.project and reaper.ValidatePtr(eng.project, "ReaProject*") then remove_sends(eng.project) end
            Engine.set_lock(false)   -- the locked track belongs to the old project
        end
        eng.started, eng.project = true, project
        Engine.taps, eng.change_count = {}, nil
        eng.target, eng.target_master, eng.pending = nil, false, nil
    end

    -- 2. Never use a hidden track whose pointer no longer validates; scan at once, so a track REAPER
    --    restored under a new pointer (undo) is used again before a new one is made
    for id, tap in pairs(Engine.taps) do
        if not reaper.ValidatePtr(tap.track, "MediaTrack*") then
            Engine.taps[id] = nil
            eng.change_count = nil
        end
    end

    -- 3. Find the hidden tracks again on start and after project changes (at most twice a second)
    local change_count = reaper.GetProjectStateChangeCount(0)
    if eng.change_count == nil or (change_count ~= eng.change_count and now - eng.last_scan >= SCAN_INTERVAL) then
        eng.change_count, eng.last_scan = change_count, now
        scan_taps()
    end

    -- 4. The lock follows its track through a new pointer (undo), or lets go when the track is gone
    if State.is_locked and not (State.locked_track and reaper.ValidatePtr(State.locked_track, "MediaTrack*")) then
        local found = find_track_by_guid(State.locked_guid)
        if found then
            State.locked_track = found
        else
            Engine.set_lock(false)
        end
    end

    -- 5. Sends move once the metered track has settled; a level switch applies at once
    local track, master = Engine.metered_track()
    if track ~= eng.pending then eng.pending, eng.pending_since = track, now end
    if now - eng.pending_since >= RETARGET_DELAY then eng.target, eng.target_master = track, master end
    if eng.target and not reaper.ValidatePtr(eng.target, "MediaTrack*") then eng.target = nil end

    local have = {}
    for id, tap in pairs(Engine.taps) do have[id] = { src = tap.src } end
    local ops = Logic.routing_ops({ track = eng.target, is_master = eng.target_master,
                                    points = Logic.wanted_points(State, eng.target_master) }, have)
    for _, o in ipairs(ops) do
        if o.op == "unsend" then
            remove_receives(Engine.taps[o.id].track)
            Engine.taps[o.id].src = nil
        elseif o.op == "add_tap" then
            if not Engine.error then make_tap(o.id) end
        elseif o.op == "send" then
            add_send(o.id, o.src, now)
        end
    end
end

-- On close: the sends go, the hidden tracks stay
function Engine.shutdown()
    for _, tap in pairs(Engine.taps) do
        if tap.src and reaper.ValidatePtr(tap.track, "MediaTrack*") then remove_receives(tap.track) end
        tap.src = nil
    end
end

reaper.atexit(Engine.shutdown)

-------------------------------------------------------------------------------
-- 6d. MEASURING (one record per point)
-------------------------------------------------------------------------------
-- The track a shown point is read from, or nil (the point reads silence). A hidden track counts only
-- while its send comes from the metered track and SETTLE has passed since the send moved, so the old
-- track's level never reaches the new track's holds or clip log.
-- The master feeds no send: Post-fader reads its own meter, Input and Pre-fader are not measured.
local function point_source(id, track, track_is_master, now)
    if not track then return nil end
    if track_is_master then return id == "post" and track or nil end
    local tap = Engine.taps[id]
    if tap and tap.src == track and reaper.ValidatePtr(tap.track, "MediaTrack*")
        and now >= (tap.settle_until or -math.huge) then
        return tap.track
    end
    return nil
end

-- Moves one point's bars, holds and rolling history by one frame. Readings are linear amplitudes; a
-- loudness of 0 is silence (-150), never derived from the peak. Returns the frame's peaks (dB) and the
-- louder incoming RMS (dB) for the clip log and balance.
local function measure_point(p, peak_l, peak_r, rms_l, rms_r, dt, now, is_playing, is_warming_up)
    local cur_peak_l, cur_peak_r = AmpToDb(peak_l), AmpToDb(peak_r)
    local cur_rms_l, cur_rms_r = AmpToDb(rms_l), AmpToDb(rms_r)
    local max_incoming_peak = math.max(cur_peak_l, cur_peak_r)
    local max_incoming_rms = math.max(cur_rms_l, cur_rms_r)

    -- "Smoothing" is the share of the way the RMS bar moves per frame at 30 fps (halved); scaled by dt so
    -- the bar moves as fast at any frame rate
    local rms_alpha = 1.0 - (1.0 - State.damping * 0.5) ^ (dt * 30.0)

    -- Waking from silence the bar snaps to the incoming level instead of sweeping up from -150
    if p.rms_l < -100.0 then p.rms_l = cur_rms_l end
    if p.rms_r < -100.0 then p.rms_r = cur_rms_r end
    p.rms_l = p.rms_l + (cur_rms_l - p.rms_l) * rms_alpha
    p.rms_r = p.rms_r + (cur_rms_r - p.rms_r) * rms_alpha

    if max_incoming_peak > -140 or max_incoming_rms > -140 then
        if max_incoming_peak > p.max_peak then p.max_peak = max_incoming_peak end
        -- Both RMS holds read the smoothed level: the highest the RMS bar showed
        local current_smoothed_rms = math.max(p.rms_l, p.rms_r)
        if current_smoothed_rms > p.max_rms then p.max_rms = current_smoothed_rms end
        if not is_warming_up then
            table.insert(p.history, { time = now, peak = max_incoming_peak, rms = current_smoothed_rms })
        end
    end

    p.peak_l = math.max(p.peak_l - (State.falloff_db_sec * dt), cur_peak_l)
    p.peak_r = math.max(p.peak_r - (State.falloff_db_sec * dt), cur_peak_r)

    while #p.history > 0 and (now - p.history[1].time) > State.rolling_window_sec do
        table.remove(p.history, 1)
    end
    p.roll_peak, p.roll_rms = -150, -150
    for _, entry in ipairs(p.history) do
        if entry.peak > p.roll_peak then p.roll_peak = entry.peak end
        if entry.rms > p.roll_rms then p.roll_rms = entry.rms end
    end

    if is_playing then
        if p.roll_peak > p.disp_roll_peak then p.disp_roll_peak = p.roll_peak
        else p.disp_roll_peak = math.max(p.disp_roll_peak - (State.falloff_db_sec * dt), p.roll_peak) end
        if p.roll_rms > p.disp_roll_rms then p.disp_roll_rms = p.roll_rms
        else p.disp_roll_rms = math.max(p.disp_roll_rms - (State.falloff_db_sec * dt), p.roll_rms) end
    else
        p.disp_roll_peak, p.disp_roll_rms = -150, -150
    end

    return cur_peak_l, cur_peak_r, max_incoming_rms
end

-- Clears the clip log and count (track change, level change, C)
local function clear_clips()
    State.clip_log       = {}
    State.clip_count     = 0
    State.last_clip_time = -100
end

-- Clears the rolling holds of every point (R, C)
local function clear_rolling()
    for _, id in ipairs(POINTS) do
        local p = State.points[id]
        p.history = {}
        p.roll_peak, p.roll_rms = -150, -150
        p.disp_roll_peak, p.disp_roll_rms = -150, -150
    end
end

-- Resets the infinite and rolling holds of every point (R, C)
local function reset_holds()
    for _, id in ipairs(POINTS) do
        State.points[id].max_peak, State.points[id].max_rms = -150, -150
    end
    clear_rolling()
end


-------------------------------------------------------------------------------
-- 6e. KEYS
-------------------------------------------------------------------------------
-- Space forwarding (HC6). While the window is focused it has the keyboard, so Space (and its Shift,
-- Ctrl/Cmd and Alt chords) is forwarded to the command the user bound to it in REAPER's Main section.
-- The bindings are read once, at startup, from reaper-kb.ini (`KEY <mods> 32 <command> <section>`;
-- mods 1 = plain, 5 = Shift, 9 = Ctrl/Cmd, 17 = Alt; section 0 = Main). Plain Space falls back to
-- Transport: Play/stop.
local SPACE_FALLBACK_CMD = 40044

--- Returns { [kb_mods] = command_id } for Space in the Main section; { [1] = 40044 } when unbound.
local function read_space_bindings()
    local cmds = {}
    local resource_path = reaper.GetResourcePath()
    if resource_path and resource_path ~= "" then
        local opened, fh = pcall(io.open, resource_path .. "/reaper-kb.ini", "r")
        if opened and fh then
            local read_ok, text = pcall(fh.read, fh, "a")
            fh:close()
            if read_ok and text then
                for line in text:gmatch("[^\r\n]+") do
                    local mods_str, cmd_str, section = line:match("^KEY%s+(%d+)%s+32%s+(%S+)%s+(%d+)")
                    local mods = tonumber(mods_str)
                    if mods and section == "0" and not cmds[mods] then
                        local cmd
                        if cmd_str:sub(1, 1) == "_" then
                            cmd = reaper.NamedCommandLookup(cmd_str)
                        else
                            cmd = tonumber(cmd_str)
                        end
                        if cmd and cmd > 0 then cmds[mods] = cmd end
                    end
                end
            end
        end
    end
    cmds[1] = cmds[1] or SPACE_FALLBACK_CMD
    return cmds
end

local space_cmds = read_space_bindings()

-- Forwards the Space chords; the caller has checked that no popup is open and no item is active.
-- Shortcut() routes to the focused window only.
local function forward_space()
    local space = reaper.ImGui_Key_Space()
    local chords = {
        { 1, space },
        { 5, reaper.ImGui_Mod_Shift() | space },
        { 9, reaper.ImGui_Mod_Ctrl() | space },
        { 17, reaper.ImGui_Mod_Alt() | space },
    }
    for _, entry in ipairs(chords) do
        local cmd = space_cmds[entry[1]]
        if cmd and reaper.ImGui_Shortcut(ctx, entry[2]) then reaper.Main_OnCommand(cmd, 0) end
    end
end

-- Locks the meter to the track, or lets go (L, the padlock)
local function toggle_lock(track)
    if State.is_locked then
        Engine.set_lock(false)
    elseif track then
        Engine.set_lock(true, track)
    end
end

-- Clears every hold and the clip log (C)
local function clear_clips_and_holds()
    reset_holds()
    clear_clips()
end

-- Plain keys, no modifier, no repeat: 1 2 3 L B M R C
local function handle_keys(track, track_is_master)
    local point_keys = { reaper.ImGui_Key_1(), reaper.ImGui_Key_2(), reaper.ImGui_Key_3() }
    for i, id in ipairs(POINTS) do
        if reaper.ImGui_Shortcut(ctx, point_keys[i]) then Logic.toggle_point(State, id, track_is_master) end
    end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_L()) then toggle_lock(track) end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_B()) then State.show_balance_meter = not State.show_balance_meter end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_M()) then
        State.meter_scale_mode = State.meter_scale_mode == 1 and 2 or 1
    end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_R()) then reset_holds() end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_C()) then clear_clips_and_holds() end
end

-------------------------------------------------------------------------------
-- 6f. DRAWING HELPERS
-------------------------------------------------------------------------------
local function DrawTooltip(tip_ctx, text)
    if not Theme.get_show_tooltips() then return end
    if reaper.ImGui_IsItemHovered(tip_ctx) then
        reaper.ImGui_PushStyleVar(tip_ctx, reaper.ImGui_StyleVar_WindowPadding(), VisualSettings.Tooltip_Padding, VisualSettings.Tooltip_Padding)
        reaper.ImGui_PushFont(tip_ctx, tooltip_font, VisualSettings.Tooltip_Font_Size)
        if reaper.ImGui_BeginTooltip(tip_ctx) then
            reaper.ImGui_Text(tip_ctx, text)
            reaper.ImGui_EndTooltip(tip_ctx)
        end
        reaper.ImGui_PopFont(tip_ctx)
        reaper.ImGui_PopStyleVar(tip_ctx, 1)
    end
end

local function DrawThickText(draw_list, font, size, x, y, color, text, shadow_color, kerning)
    kerning = kerning or 0
    if kerning <= 0 then
        if shadow_color then
            reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, x + 1, y + 1, shadow_color, text)
            reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, x + 2, y + 1, shadow_color, text)
        end
        reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, x, y, color, text)
        reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, x + 1, y, color, text)
    else
        local cx = x
        reaper.ImGui_PushFont(ctx, font, size)
        for i = 1, #text do
            local char = text:sub(i, i)
            if shadow_color then
                reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, cx + 1, y + 1, shadow_color, char)
                reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, cx + 2, y + 1, shadow_color, char)
            end
            reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, cx, y, color, char)
            reaper.ImGui_DrawList_AddTextEx(draw_list, font, size, cx + 1, y, color, char)

            local cw = reaper.ImGui_CalcTextSize(ctx, char)
            cx = cx + cw + kerning
        end
        reaper.ImGui_PopFont(ctx)
    end
end

-- Text sizes that follow the Meter Text Size setting
local NAME_BASE_SIZE    = 16   -- the track name in the header
local READOUT_BASE_SIZE = 14   -- the values in the infinite and rolling boxes

local function scaled_size(base)
    return math.floor(base * TEXT_SCALE[State.text_size] + 0.5)
end

-- The infinite and rolling boxes grow with the readout value size
local function readout_box_h()
    return 36 + scaled_size(READOUT_BASE_SIZE) - READOUT_BASE_SIZE
end

-- The height of a pair's readout boxes: one row, or two when a narrow pair stacks them
local function readout_area_h(stacked)
    if stacked then return readout_box_h() * 2 + 4 + VisualSettings.Meter_Spacing end
    return readout_box_h()
end

local function text_width(font, size, text)
    reaper.ImGui_PushFont(ctx, font, size)
    local w = reaper.ImGui_CalcTextSize(ctx, text)
    reaper.ImGui_PopFont(ctx)
    return w
end

-- Whether the metered track has an instrument; read again only when the track or the project changes
local instrument_cache = { track = nil, change_count = nil, value = false }
local function has_instrument(track, track_is_master)
    if not track or track_is_master then return false end
    local c = instrument_cache
    local change_count = reaper.GetProjectStateChangeCount(0)
    if track ~= c.track or change_count ~= c.change_count then
        c.track, c.change_count = track, change_count
        c.value = (reaper.TrackFX_GetInstrument(track) or -1) >= 0
    end
    return c.value
end

local function DrawBalanceMeter(draw_list, width, x_pos, y_pos, balance_val, balance_val_fast, current_height)
    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, y_pos, x_pos + width, y_pos + current_height + 10, VisualSettings.Color_MeterBG, 6.0)

    local center_x = x_pos + (width / 2)
    local center_y = y_pos + (current_height / 2 + 2)

    local track_w = width - 60
    local track_x1 = center_x - (track_w / 2)
    local track_x2 = center_x + (track_w / 2)

    reaper.ImGui_DrawList_AddLine(draw_list, track_x1, center_y, track_x2, center_y, VisualSettings.Color_GridLine, 2.0)
    reaper.ImGui_DrawList_AddLine(draw_list, center_x, center_y - 8, center_x, center_y + 8, VisualSettings.Color_TextDim, 2.0)

    local max_db = State.balance_db_scale or 12.0
    local half_db = max_db / 2.0
    local ticks = {-max_db, -half_db, half_db, max_db}

    for _, db in ipairs(ticks) do
        local px = center_x + (db / max_db) * (track_w / 2)
        reaper.ImGui_DrawList_AddLine(draw_list, px, center_y - 4, px, center_y + 4, VisualSettings.Color_GridLine, 1.5)

        local txt
        if math.floor(db) == db then txt = tostring(math.abs(db))
        else txt = string.format("%.1f", math.abs(db)) end

        reaper.ImGui_PushFont(ctx, bold_font, 11)
        local tw = reaper.ImGui_CalcTextSize(ctx, txt)
        reaper.ImGui_PopFont(ctx)
        reaper.ImGui_DrawList_AddTextEx(draw_list, bold_font, 11, px - (tw/2), center_y + 10, VisualSettings.Color_TextDim, txt)
    end

    local title_tw = reaper.ImGui_CalcTextSize(ctx, "STEREO BALANCE DRIFT")
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 12, center_x - (title_tw/2), y_pos + 10, VisualSettings.Color_Text, "STEREO BALANCE DRIFT")
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 12, track_x1, y_pos + 10, VisualSettings.Color_TextDim, "L")

    local r_tw = reaper.ImGui_CalcTextSize(ctx, "R")
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 12, track_x2 - r_tw, y_pos + 10, VisualSettings.Color_TextDim, "R")

    local safe_slow = balance_val or 0.0
    local safe_fast = balance_val_fast or 0.0
    local clamped_val_slow = math.max(-max_db, math.min(safe_slow, max_db))
    local clamped_val_fast = math.max(-max_db, math.min(safe_fast, max_db))

    local bubble_x_slow = center_x + (clamped_val_slow / max_db) * (track_w / 2)
    local bubble_x_fast = center_x + (clamped_val_fast / max_db) * (track_w / 2)

    reaper.ImGui_DrawList_AddCircle(draw_list, bubble_x_fast, center_y, 9, 0xFFFFFF44, 12, 1.5)
    reaper.ImGui_DrawList_AddCircleFilled(draw_list, bubble_x_slow, center_y, 6, VisualSettings.Color_Safe)
    reaper.ImGui_DrawList_AddCircleFilled(draw_list, bubble_x_slow, center_y, 2, VisualSettings.Color_Background)

    local diff_str
    if math.abs(safe_slow) < 0.1 then diff_str = "Perfectly Centered"
    elseif safe_slow < 0 then diff_str = string.format("Left leaning by %.1f dB", math.abs(safe_slow))
    else diff_str = string.format("Right leaning by %.1f dB", math.abs(safe_slow)) end

    local diff_tw = reaper.ImGui_CalcTextSize(ctx, diff_str)
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 12, center_x - (diff_tw/2), y_pos + current_height - 10, VisualSettings.Color_TextDim, diff_str)

    reaper.ImGui_SetCursorScreenPos(ctx, x_pos, y_pos)
    reaper.ImGui_InvisibleButton(ctx, "balance_tt", width, current_height)
    DrawTooltip(ctx, "Stereo Balance Drift\n\nShows the spatial center of mass for the mix.\nCalculated by taking the difference between Left and Right RMS,\nthen passing it through dual RC integration filters\n(Slow for gravity, Fast for transients).\n\nShortcut: B")
end

-- IN / PRE / POST across the window under the header, one segment each, in the tab colours; a segment is lit
-- while its level is shown, and a click shows or hides it. On the master IN and PRE are dimmed and do nothing.
local function DrawLevelSwitch(draw_list, x_pos, y_pos, width, height, shown, track_is_master, instrument)
    local s = VisualSettings.Meter_Spacing
    local seg_w = math.max(1, (width - s * 2) / 3)
    for i, id in ipairs(POINTS) do
        local info = POINT_INFO[id]
        local seg_x = x_pos + (i - 1) * (seg_w + s)
        local available = Logic.point_available(id, track_is_master)

        reaper.ImGui_SetCursorScreenPos(ctx, seg_x, y_pos)
        local clicked = reaper.ImGui_InvisibleButton(ctx, "level_" .. id, seg_w, height)
        local hovered = reaper.ImGui_IsItemHovered(ctx)

        local bg_col = VisualSettings.Tab_Inactive
        if shown[id] then bg_col = VisualSettings.Tab_Active
        elseif hovered and available then bg_col = VisualSettings.Tab_Hovered end
        local txt_col = VisualSettings.Color_Text
        if not available then
            bg_col = WithAlpha(bg_col, VisualSettings.Switch_Dim)
            txt_col = WithAlpha(txt_col, VisualSettings.Switch_Dim)
        end
        reaper.ImGui_DrawList_AddRectFilled(draw_list, seg_x, y_pos, seg_x + seg_w, y_pos + height, bg_col, 2.0)

        local tw, th = reaper.ImGui_CalcTextSize(ctx, info.switch)
        reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 13, seg_x + (seg_w / 2) - (tw / 2), y_pos + (height / 2) - (th / 2),
                                        txt_col, info.switch)

        local tip = info.tip
        if not available then tip = TIP_MASTER_ONLY_POST
        elseif id == "in" and instrument then tip = tip .. "\n" .. TIP_INSTRUMENT_INPUT end
        DrawTooltip(ctx, tip)

        if clicked then Logic.toggle_point(State, id, track_is_master) end
    end
end

-- One infinite or rolling readout box; returns true when it was clicked. The value is drawn at the Meter
-- Text Size, or smaller when it does not fit the box.
local function DrawReadoutBox(draw_list, bx, box_y, box_w, box_h, icon, icon_size, icon_dy, val, btn_id, tip)
    local is_clipping = val >= 0.0
    local bg_col  = is_clipping and VisualSettings.Color_Clip or VisualSettings.Color_MeterBG
    local txt_col = is_clipping and 0x000000FF or VisualSettings.Color_Text
    local icn_col = is_clipping and 0x000000FF or VisualSettings.Color_TextDim

    reaper.ImGui_DrawList_AddRectFilled(draw_list, bx, box_y, bx + box_w, box_y + box_h + 4, bg_col, 2.0)

    local icon_tw = reaper.ImGui_CalcTextSize(ctx, icon)
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, icon_size, bx + (box_w/2) - (icon_tw/2), box_y + icon_dy, icn_col, icon)

    local str = Logic.fmt_db(val)
    local want = scaled_size(READOUT_BASE_SIZE)
    local size = want
    local sw = text_width(bold_font, size, str)
    size = Logic.fit_size(want, sw, box_w - 4)
    if size ~= want then sw = text_width(bold_font, size, str) end
    local val_y = box_y + 18 + math.floor((want - size) / 2)
    reaper.ImGui_DrawList_AddTextEx(draw_list, bold_font, size, bx + (box_w/2) - (sw/2) - 2, val_y, txt_col, str)

    reaper.ImGui_SetCursorScreenPos(ctx, bx, box_y)
    local clicked = reaper.ImGui_InvisibleButton(ctx, btn_id, box_w, box_h)
    DrawTooltip(ctx, tip)
    return clicked
end

-- The target marker's two halves: infinite and rolling hold, each as the target minus the hold. Large
-- (stacked) or small (inline); the values follow the Meter Text Size and shrink when the marker would be
-- wider than the pair less its indent.
local function DrawTargetMarker(draw_list, x_pos, total_w, ty, tgt_db, inf_val, roll_val, stacked)
    local l_val = Logic.to_target(inf_val, tgt_db, true)
    local r_val = Logic.to_target(roll_val, tgt_db, true)

    -- Target Marker Background Opacity Logic
    local rgb_int = math.floor(VisualSettings.Color_Background / 256)
    local alpha_int = math.floor(255 * State.tgt_marker_bg_alpha)
    local bg_col = (rgb_int * 256) + alpha_int

    -- NARROW PAIR (two or three levels side by side): the two values in rows, infinite over rolling, no
    -- icons, as wide as the pair
    if stacked then
        local line_col = VisualSettings.Color_TargetLine
        local want = scaled_size(13)
        local widest = math.max(text_width(base_font, want, l_val), text_width(base_font, want, r_val))
        local sz = Logic.fit_size(want, widest, total_w - 8)
        local row_h = sz + 4
        local handle_h = row_h * 2
        local handle_y = ty - (handle_h / 2)
        reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, handle_y, x_pos + total_w, handle_y + handle_h, bg_col, 4.0)
        reaper.ImGui_DrawList_AddRect(draw_list, x_pos, handle_y, x_pos + total_w, handle_y + handle_h, line_col, 4.0, 0, 1.5)
        reaper.ImGui_DrawList_AddLine(draw_list, x_pos, handle_y + row_h, x_pos + total_w, handle_y + row_h, line_col, 1.0)
        for row, val in ipairs({ l_val, r_val }) do
            local vw = text_width(base_font, sz, val)
            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, sz, x_pos + (total_w / 2) - (vw / 2),
                                            handle_y + (row - 1) * row_h + 2, line_col, val)
        end
        return
    end

    -- Icon Decoupling and Sizing
    local l_icon = "∞"
    local r_icon = "↻"
    local icon_scale_inf = 1.45
    local icon_scale_roll = 0.9
    local room = total_w - (State.tgt_marker_indent * 2)
    local line_col = VisualSettings.Color_TargetLine

    if State.tgt_marker_size == 1 then
        -- LARGE (Stacked Layout via Math Scaling)
        local base_sz = 18
        reaper.ImGui_PushFont(ctx, base_font, base_sz)

        local inf_sz = base_sz * icon_scale_inf
        local roll_sz = base_sz * icon_scale_roll

        local li_tw, li_th = reaper.ImGui_CalcTextSize(ctx, l_icon)
        li_tw, li_th = li_tw * (inf_sz/16.0), li_th * (inf_sz/16.0)

        local ri_tw, ri_th = reaper.ImGui_CalcTextSize(ctx, r_icon)
        ri_tw, ri_th = ri_tw * (roll_sz/16.0), ri_th * (roll_sz/16.0)

        local lv_w0, lv_h0 = reaper.ImGui_CalcTextSize(ctx, l_val)
        local rv_w0, rv_h0 = reaper.ImGui_CalcTextSize(ctx, r_val)

        local function min_width(val_sz)
            return math.max(li_tw, lv_w0 * (val_sz/16.0)) + math.max(ri_tw, rv_w0 * (val_sz/16.0)) + 24
        end
        local want_sz = scaled_size(base_sz)
        local val_sz = Logic.fit_size(want_sz, min_width(want_sz), room)

        local lv_tw, lv_th = lv_w0 * (val_sz/16.0), lv_h0 * (val_sz/16.0)
        local rv_tw, rv_th = rv_w0 * (val_sz/16.0), rv_h0 * (val_sz/16.0)

        local pad_y = 4
        local icon_h = math.max(li_th, ri_th)
        local val_h = math.max(lv_th, rv_th)

        -- Box Shrinking Logic
        local handle_w = math.max(min_width(val_sz), room)
        local handle_x = x_pos + (total_w / 2) - (handle_w / 2)

        local handle_h = icon_h + val_h + (pad_y * 3)
        local handle_y = ty - (handle_h / 2)

        reaper.ImGui_DrawList_AddRectFilled(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, bg_col, 4.0)
        reaper.ImGui_DrawList_AddRect(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, line_col, 4.0, 0, 1.5)

        local div_x = handle_x + (handle_w / 2)
        reaper.ImGui_DrawList_AddLine(draw_list, div_x, handle_y, div_x, handle_y + handle_h, line_col, 1.0)

        local q1_x = handle_x + (handle_w / 4)
        local q3_x = div_x + (handle_w / 4)

        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, inf_sz, q1_x - (li_tw/2) + 4, handle_y + pad_y + (icon_h/2 - li_th/2) + 2, line_col, l_icon)
        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, q1_x - (lv_tw/2) + 2, handle_y + pad_y*2 + icon_h + (val_h/2 - lv_th/2), line_col, l_val)

        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, roll_sz, q3_x - (ri_tw/2)+ 2, handle_y + pad_y + (icon_h/2 - ri_th/2), line_col, r_icon)
        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, q3_x - (rv_tw/2) + 2, handle_y + pad_y*2 + icon_h + (val_h/2 - rv_th/2), line_col, r_val)

        reaper.ImGui_PopFont(ctx)
    else
        -- SMALL (Inline Layout)
        local base_sz = 13
        reaper.ImGui_PushFont(ctx, base_font, base_sz)

        local inf_sz = base_sz * icon_scale_inf
        local roll_sz = base_sz * icon_scale_roll

        local li_tw, li_th = reaper.ImGui_CalcTextSize(ctx, l_icon)
        li_tw, li_th = li_tw * (inf_sz/16.0), li_th * (inf_sz/16.0)

        local ri_tw, ri_th = reaper.ImGui_CalcTextSize(ctx, r_icon)
        ri_tw, ri_th = ri_tw * (roll_sz/16.0), ri_th * (roll_sz/16.0)

        local lv_w0, lv_h0 = reaper.ImGui_CalcTextSize(ctx, l_val)
        local rv_w0, rv_h0 = reaper.ImGui_CalcTextSize(ctx, r_val)

        reaper.ImGui_PopFont(ctx)

        local icon_val_gap = 4
        local function min_width(val_sz)
            return (li_tw + icon_val_gap + lv_w0 * (val_sz/16.0)) + (ri_tw + icon_val_gap + rv_w0 * (val_sz/16.0)) + 24
        end
        local want_sz = scaled_size(base_sz)
        local val_sz = Logic.fit_size(want_sz, min_width(want_sz), room)

        local lv_tw, lv_th = lv_w0 * (val_sz/16.0), lv_h0 * (val_sz/16.0)
        local rv_tw, rv_th = rv_w0 * (val_sz/16.0), rv_h0 * (val_sz/16.0)

        local l_total_w = li_tw + icon_val_gap + lv_tw
        local r_total_w = ri_tw + icon_val_gap + rv_tw

        local pad_y = 2

        local handle_w = math.max(min_width(val_sz), room)
        local handle_x = x_pos + (total_w / 2) - (handle_w / 2)

        local handle_h = math.max(li_th, ri_th, lv_th, rv_th) + (pad_y * 2)
        local handle_y = ty - (handle_h / 2)

        reaper.ImGui_DrawList_AddRectFilled(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, bg_col, 4.0)
        reaper.ImGui_DrawList_AddRect(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, line_col, 4.0, 0, 1.5)

        local div_x = handle_x + (handle_w / 2)
        reaper.ImGui_DrawList_AddLine(draw_list, div_x, handle_y, div_x, handle_y + handle_h, line_col, 1.0)

        local left_text_x = handle_x + (handle_w / 4) - (l_total_w / 2)
        local right_text_x = div_x + (handle_w / 4) - (r_total_w / 2)

        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, inf_sz, left_text_x, handle_y + pad_y + (handle_h - pad_y*2 - li_th)/2, line_col, l_icon)
        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, left_text_x + li_tw + icon_val_gap, handle_y + pad_y + (handle_h - pad_y*2 - lv_th)/2, line_col, l_val)

        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, roll_sz, right_text_x, handle_y + pad_y + (handle_h - pad_y*2 - ri_th)/2, line_col, r_icon)
        reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, right_text_x + ri_tw + icon_val_gap, handle_y + pad_y + (handle_h - pad_y*2 - rv_th)/2, line_col, r_val)
    end
end

-- One stereo pair: label with its target toggle, the infinite and rolling boxes, the bars, the scale numbers
-- and the target marker. Returns the box clicks and the target's new state.
local function DrawStereoMeterPair(draw_list, x_pos, start_y, val_l, val_r, label, db_min, db_max, w, h, inf_val, roll_val, tgt_active, tgt_db, scale_mode, id_prefix, stacked)
    local uid = id_prefix .. "_" .. label
    local s = VisualSettings.Meter_Spacing
    local total_w = (w * 2) + s
    local clicked_inf_reset = false
    local clicked_roll_reset = false
    local new_tgt_active = tgt_active
    local new_tgt_db = tgt_db or -6.0

    local label_y = start_y
    local box_y = label_y + 25
    local box_h = readout_box_h()
    local meter_y = box_y + readout_area_h(stacked) + 15
    local box_w = math.floor((total_w - s) / 2)
    -- A narrow pair stacks the rolling box under the infinite one, each as wide as the pair
    local roll_x, roll_y = x_pos + box_w + s, box_y
    if stacked then
        box_w = total_w
        roll_x, roll_y = x_pos, box_y + box_h + 4 + s
    end

    local lw, lh = reaper.ImGui_CalcTextSize(ctx, label)
    local btn_size = 14
    local btn_spacing = 6
    local group_w = lw + btn_spacing + btn_size
    local start_x = x_pos + (total_w / 2) - (group_w / 2)

    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 14, start_x, label_y, VisualSettings.Color_Text, label)

    reaper.ImGui_SetCursorScreenPos(ctx, start_x, label_y)
    reaper.ImGui_InvisibleButton(ctx, uid.."_lbl_tt", lw, lh)
    local tt_text = nil
    if label == "PEAK" then
        tt_text = "Peak Amplitude\n\nShows the absolute highest instantaneous digital volume.\nCalculated by querying REAPER's raw audio-rate peak telemetry."
    elseif label == "RMS" then
        tt_text = "RMS (Root Mean Square)\n\nShows the sustained average energy, representing perceived loudness.\nMeasured by REAPER's audio engine and\nsmoothed by the script's Smoothing setting."
    end
    if tt_text then DrawTooltip(ctx, tt_text) end

    local btn_x = start_x + lw + btn_spacing
    local btn_y = label_y
    reaper.ImGui_SetCursorScreenPos(ctx, btn_x, btn_y)
    if reaper.ImGui_InvisibleButton(ctx, uid.."_tgt_toggle", btn_size, btn_size) then
        new_tgt_active = not new_tgt_active
    end
    DrawTooltip(ctx, "Gain Stage Target Marker\n\nA visual reference line for gain staging.\nClick anywhere on the meter track to set the level.\nUse this to match your signal to a specific dB target.\nClick this icon to toggle visibility.")

    local icon_col = new_tgt_active and VisualSettings.Color_TargetLine or VisualSettings.Color_TargetDim
    local center_px = btn_x + (btn_size / 2)
    local center_py = btn_y + (btn_size / 2)
    reaper.ImGui_DrawList_AddCircle(draw_list, center_px + 2, center_py + 2, (btn_size/2) - 1, icon_col, 12, 1.5)
    reaper.ImGui_DrawList_AddCircleFilled(draw_list, center_px + 2, center_py + 2, 2, icon_col)

    -- 🔴 ALERT BLOCK STYLING: INFINITY HOLD
    if DrawReadoutBox(draw_list, x_pos, box_y, box_w, box_h, "∞", 15, 1, inf_val, uid.."_inf_btn",
                      "Infinite Hold.\nLogs the absolute highest value.\nClick or press 'R' to reset.\nPress 'C' to clear clips and reset.") then
        clicked_inf_reset = true
    end

    -- 🔴 ALERT BLOCK STYLING: ROLLING HOLD
    if DrawReadoutBox(draw_list, roll_x, roll_y, box_w, box_h, "↻", 14, 2, roll_val, uid.."_roll_btn",
                      string.format("Rolling Window.\nHighest value recorded in the last %.1f seconds.\nClick or press 'R' to reset.\nPress 'C' to clear clips and reset.", State.rolling_window_sec)) then
        clicked_roll_reset = true
    end

    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, meter_y, x_pos + w, meter_y + h, VisualSettings.Color_MeterBG)
    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos + w + s, meter_y, x_pos + total_w, meter_y + h, VisualSettings.Color_MeterBG)

    -- 🧲 METER HITBOX (Click anywhere to activate and set Target)
    reaper.ImGui_SetCursorScreenPos(ctx, x_pos, meter_y)
    reaper.ImGui_InvisibleButton(ctx, uid.."_meter_hitbox", total_w, h)

    local is_meter_hovered = false
    local hover_mx, hover_my = 0, 0

    if reaper.ImGui_IsItemActive(ctx) then
        new_tgt_active = true
        local _, my = reaper.ImGui_GetMousePos(ctx)
        local local_y = my - meter_y
        new_tgt_db = GetDbForY(local_y, h, scale_mode, db_min, db_max)
        if new_tgt_db > db_max then new_tgt_db = db_max end
        if new_tgt_db < db_min then new_tgt_db = db_min end
    end
    if reaper.ImGui_IsItemHovered(ctx) then
        is_meter_hovered = true
        hover_mx, hover_my = reaper.ImGui_GetMousePos(ctx)
    end

    -- 🎨 Threshold Logic
    local current_warn_db, current_clip_db = Logic.zone_edges(new_tgt_db, new_tgt_active, State.peak_warn_db)

    local y_warn = GetYForDb(current_warn_db, h, scale_mode, db_min, db_max)
    local y_clip = GetYForDb(current_clip_db, h, scale_mode, db_min, db_max)

    -- 📏 Segmented Fill: Left and Right Meter
    for side, val in ipairs({ val_l, val_r }) do
        local x1 = side == 1 and x_pos or (x_pos + w + s)
        local x2 = side == 1 and (x_pos + w) or (x_pos + total_w)
        local y_val = GetYForDb(val, h, scale_mode, db_min, db_max)
        if y_val < h then
            local safe_top = math.max(y_val, y_warn)
            if safe_top < h then
                reaper.ImGui_DrawList_AddRectFilled(draw_list, x1, meter_y + safe_top, x2, meter_y + h, VisualSettings.Color_Safe)
            end
            if val > current_warn_db then
                local warn_top = math.max(y_val, y_clip)
                if warn_top < y_warn then
                    reaper.ImGui_DrawList_AddRectFilled(draw_list, x1, meter_y + warn_top, x2, meter_y + y_warn, VisualSettings.Color_Warn)
                end
            end
            if val > current_clip_db then
                if y_val < y_clip then
                    reaper.ImGui_DrawList_AddRectFilled(draw_list, x1, meter_y + y_val, x2, meter_y + y_clip, VisualSettings.Color_Clip)
                end
            end
        end
    end

    -- 📏 Dynamic Grid Ticks
    local ticks = {}
    if scale_mode == 2 then
        ticks = {0, -3, -6, -9, -12, -15, -18, -21, -24, -36, -48, -60}
    else
        for d = 0, math.floor(db_min or -60), -6 do
            table.insert(ticks, d)
        end
    end

    for _, db in ipairs(ticks) do
        if db <= db_max and db >= db_min then
            local y_offset = GetYForDb(db, h, scale_mode, db_min, db_max)
            local line_y = meter_y + y_offset
            reaper.ImGui_DrawList_AddLine(draw_list, x_pos, line_y, x_pos + total_w, line_y, VisualSettings.Color_GridLine, 1.0)

            local db_str = db == 0 and "-0-" or "-" .. tostring(math.abs(db)) .. "-"
            reaper.ImGui_PushFont(ctx, bold_font, 13)
            local str_w, str_h = reaper.ImGui_CalcTextSize(ctx, db_str)
            reaper.ImGui_PopFont(ctx)

            local kerned_w = str_w + (#db_str - 1) * VisualSettings.Meter_Kerning
            local str_x = x_pos + (total_w / 2) - (kerned_w / 2)
            local str_y = line_y - (str_h / 2)

            local is_covered = math.max(val_l, val_r) >= db
            local txt_col = is_covered and VisualSettings.Color_Background or VisualSettings.Color_Text

            if not is_covered then
                DrawThickText(draw_list, bold_font, 13, str_x, str_y, txt_col, db_str, VisualSettings.Color_TextShadow, VisualSettings.Meter_Kerning)
            else
                DrawThickText(draw_list, bold_font, 13, str_x, str_y, txt_col, db_str, nil, VisualSettings.Meter_Kerning)
            end
        end
    end

    -- 🎯 Target Marker Rendering
    if new_tgt_active then
        local ty_offset = GetYForDb(new_tgt_db, h, scale_mode, db_min, db_max)
        local ty = meter_y + ty_offset

        -- Full width base line spanning the entire meter column
        reaper.ImGui_DrawList_AddLine(draw_list, x_pos, ty, x_pos + total_w, ty, VisualSettings.Color_TargetLine, 2.0)
        DrawTargetMarker(draw_list, x_pos, total_w, ty, new_tgt_db, inf_val, roll_val, stacked)
    end

    -- 🖱️ Cursor Target Icon
    if is_meter_hovered then
        local icon_x = hover_mx + 10
        local icon_y = hover_my - 10
        reaper.ImGui_DrawList_AddCircleFilled(draw_list, icon_x, icon_y, 7, VisualSettings.Color_Background)
        reaper.ImGui_DrawList_AddCircle(draw_list, icon_x, icon_y, 6, VisualSettings.Color_TargetLine, 12, 1.5)
        reaper.ImGui_DrawList_AddCircleFilled(draw_list, icon_x, icon_y, 2, VisualSettings.Color_TargetLine)
    end

    return clicked_inf_reset, clicked_roll_reset, new_tgt_active, new_tgt_db
end

-------------------------------------------------------------------------------
-- 6g. MAIN WINDOW
-------------------------------------------------------------------------------
-- The original window: header strip in the track colour with the name pill, padlock, clip badge and menu
-- button; the IN / PRE / POST switch; the balance; a PEAK and an RMS pair for every shown level, side by
-- side in signal order and labelled when there are two or more; the scale dropdown. Returns false when Esc
-- closed a floating window. A level turned on or off this frame shows from the next frame on.
local function draw_main_contents(track, track_is_master, shown_list, docked)
    local draw_list = reaper.ImGui_GetWindowDrawList(ctx)
    local win_pos_x, win_pos_y = reaper.ImGui_GetCursorScreenPos(ctx)
    local win_width = reaper.ImGui_GetWindowWidth(ctx)
    -- The height below the cursor: a floating window's title bar is above it, so it does not count
    -- (counting it pushed the scale dropdown out of the window and brought up a scrollbar)
    local _, window_top = reaper.ImGui_GetWindowPos(ctx)
    local win_height = reaper.ImGui_GetWindowHeight(ctx) - (win_pos_y - window_top)
    local open = true

    -- ⌨️ KEYBOARD SHORTCUTS (plain keys, no repeat), Space, and Esc while floating. Taken before anything is
    -- drawn; not while a popup is open or an item (the target drag) is active.
    if not reaper.ImGui_IsPopupOpen(ctx, "", reaper.ImGui_PopupFlags_AnyPopupId())
       and not reaper.ImGui_IsAnyItemActive(ctx) then
        handle_keys(track, track_is_master)
        forward_space()
        if not docked and reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_Escape()) then open = false end
    end

    local track_name = "No Track Selected"
    local track_color_imgui = VisualSettings.Color_DefaultTrk
    if track then
        local _, name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
        if name and name ~= "" then track_name = name
        else
            local tr_num = reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER") or 0
            if tr_num == -1 then track_name = "Master"
            elseif tr_num > 0 then track_name = "Track " .. math.floor(tr_num) end
        end
        local native_color = reaper.GetTrackColor(track) or 0
        track_color_imgui = NativeToImGuiColor(native_color, VisualSettings.Color_DimFactor)
    end

    -- The header and its name pill grow with the Meter Text Size
    local name_size = scaled_size(NAME_BASE_SIZE)
    local header_h = VisualSettings.Header_Height + name_size - NAME_BASE_SIZE
    reaper.ImGui_DrawList_AddRectFilled(draw_list, win_pos_x, win_pos_y, win_pos_x + win_width, win_pos_y + header_h, track_color_imgui)

    -- ⚙️ Settings Hamburger Icon
    local hw = 16
    local hh = 12
    local btn_w = 30
    local gear_x = win_pos_x + win_width - btn_w - 5
    local gear_y = win_pos_y + (header_h / 2) - (hh / 2)

    reaper.ImGui_SetCursorScreenPos(ctx, gear_x, gear_y - 5)
    if reaper.ImGui_InvisibleButton(ctx, "settings_btn", btn_w, hh + 10) then State.show_settings = not State.show_settings end
    local btn_col = reaper.ImGui_IsItemHovered(ctx) and 0x000000FF or 0x222222FF
    reaper.ImGui_DrawList_AddLine(draw_list, gear_x, gear_y, gear_x + hw, gear_y, btn_col, 2.0)
    reaper.ImGui_DrawList_AddLine(draw_list, gear_x, gear_y + (hh / 2), gear_x + hw, gear_y + (hh / 2), btn_col, 2.0)
    reaper.ImGui_DrawList_AddLine(draw_list, gear_x, gear_y + hh, gear_x + hw, gear_y + hh, btn_col, 2.0)
    DrawTooltip(ctx, "Open Settings")

    local header_space_used = gear_x

    -- 🚨 Clip Log Header Warning
    if #State.clip_log > 0 then
        reaper.ImGui_PushFont(ctx, settings_font, VisualSettings.Settings_Font_Size)
        local log_txt = State.clip_count .. (State.clip_count == 1 and " CLIP" or " CLIPS")
        local log_tw, log_th = reaper.ImGui_CalcTextSize(ctx, log_txt)
        local log_w = log_tw + 20
        local log_x = header_space_used - log_w - 15
        local log_y = win_pos_y + (header_h/2) - (20/2)

        reaper.ImGui_DrawList_AddRectFilled(draw_list, log_x, log_y, log_x + log_w, log_y + 20, VisualSettings.Color_Clip, 10.0)
        reaper.ImGui_DrawList_AddTextEx(draw_list, nil, VisualSettings.Settings_Font_Size, log_x + 10, log_y + (20/2) - (log_th/2), 0x000000FF, log_txt)

        reaper.ImGui_SetCursorScreenPos(ctx, log_x, log_y)
        if reaper.ImGui_InvisibleButton(ctx, "clip_log_btn", log_w, 20) then State.show_clip_log = not State.show_clip_log end
        DrawTooltip(ctx, "Clips Detected. Click to view log.")
        reaper.ImGui_PopFont(ctx)

        header_space_used = log_x
    else
        State.show_clip_log = false
    end

    -- Header Pill Background
    local pill_padding_y = 6
    local pill_x = win_pos_x + 10
    local pill_w = (header_space_used - 10) - pill_x

    if pill_w > 20 then
        local pill_h = header_h - (pill_padding_y * 2)
        local pill_y = win_pos_y + pill_padding_y
        reaper.ImGui_DrawList_AddRectFilled(draw_list, pill_x, pill_y, pill_x + pill_w, pill_y + pill_h, VisualSettings.Color_MeterBG, pill_h / 2)

        local lock_x_offset = 0
        if track then
            local lock_size = 28
            local lock_w = lock_size
            local lock_h = lock_size
            local lock_x = pill_x + pill_w - lock_w - 4
            local lock_y = pill_y + (pill_h / 2) - (lock_h / 2)
            lock_x_offset = lock_w + 12

            local lock_bg_col = State.is_locked and VisualSettings.Color_Warn or 0x444444FF
            local icon_col = State.is_locked and VisualSettings.Color_MeterBG or VisualSettings.Color_Text

            local cx = lock_x + (lock_w / 2)
            local cy = lock_y + (lock_h / 2)
            reaper.ImGui_DrawList_AddCircleFilled(draw_list, cx, cy, lock_w / 2, lock_bg_col)

            local body_w = 12
            local body_h = 10
            local body_y_offset = 0
            local shackle_r = 4.25
            local rot_open = math.pi / 1.25
            local rot_closed = math.pi / 1

            if State.is_locked then
                reaper.ImGui_DrawList_PathClear(draw_list)
                reaper.ImGui_DrawList_PathArcTo(draw_list, cx, cy - body_y_offset - 4, shackle_r, math.pi + rot_closed, 0 , 10)
                reaper.ImGui_DrawList_PathStroke(draw_list, icon_col, 0, 2.0)
            else
                reaper.ImGui_DrawList_PathClear(draw_list)
                reaper.ImGui_DrawList_PathArcTo(draw_list, cx, cy - body_y_offset - 4, shackle_r, math.pi + rot_open, 0 + rot_open, 10)
                reaper.ImGui_DrawList_PathStroke(draw_list, icon_col, 0, 2.0)
            end

            reaper.ImGui_DrawList_AddRectFilled(draw_list, cx - (body_w/2), cy + body_y_offset - 2, cx + (body_w/2), cy + body_h + body_y_offset - 2, icon_col, 2.0)

            reaper.ImGui_SetCursorScreenPos(ctx, lock_x, lock_y)
            if reaper.ImGui_InvisibleButton(ctx, "lock_btn", lock_w, lock_h) then toggle_lock(track) end
            DrawTooltip(ctx, State.is_locked and "Unlock to follow selected track\n\nShortcut: L" or "Lock meter to current track\n\nShortcut: L")
        end

        local _, th = reaper.ImGui_CalcTextSize(ctx, track_name)
        th = th * name_size / NAME_BASE_SIZE
        local tx = pill_x + 15
        local clip_max_x = track and (pill_x + pill_w - lock_x_offset - 5) or (pill_x + pill_w - 10)

        reaper.ImGui_PushClipRect(ctx, pill_x, pill_y, clip_max_x, pill_y + pill_h, true)
        reaper.ImGui_DrawList_AddTextEx(draw_list, nil, name_size, tx, pill_y + (pill_h / 2) - (th / 2) - 2, VisualSettings.Color_TrackName, track_name)
        reaper.ImGui_PopClipRect(ctx)
    end

    local available_w = win_width - (VisualSettings.Window_Padding * 2)

    -- 🎚️ LEVEL SWITCH: IN / PRE / POST
    local switch_y = win_pos_y + header_h + VisualSettings.Switch_Gap
    local shown_set = {}
    for _, id in ipairs(shown_list) do shown_set[id] = true end
    DrawLevelSwitch(draw_list, win_pos_x + VisualSettings.Window_Padding, switch_y, available_w,
                    VisualSettings.Switch_Height, shown_set, track_is_master, has_instrument(track, track_is_master))

    local content_start_y = switch_y + VisualSettings.Switch_Height + 15
    local v_meter_start_y = content_start_y

    if State.show_balance_meter and available_w > 100 then
        local bal_x = win_pos_x + VisualSettings.Window_Padding
        DrawBalanceMeter(draw_list, available_w, bal_x, content_start_y, State.balance_val, State.balance_val_fast, State.balance_meter_height)
        v_meter_start_y = content_start_y + State.balance_meter_height + 20
    end

    -- With two or three levels a label line names each level over its pairs
    local n = #shown_list
    local label_h = n > 1 and VisualSettings.Level_Label_Height or 0
    local pairs_y = v_meter_start_y + label_h

    local spacing = VisualSettings.Meter_Spacing
    local level_gap = VisualSettings.Level_Gap

    -- Four bars per level, the gaps between them fixed
    local calc_meter_w = 10
    if available_w > 50 then
        local fixed_w = n * ((2 * spacing) + State.column_gap) + (n - 1) * level_gap
        calc_meter_w = math.floor((available_w - fixed_w) / (4 * n))
    end
    State.meter_width = math.max(10, calc_meter_w)

    local pair_w = (State.meter_width * 2) + spacing

    -- A pair too narrow for a readout value in half its width stacks its boxes
    local stacked = text_width(bold_font, scaled_size(READOUT_BASE_SIZE), "-60.0") > (pair_w - spacing) / 2 - 4

    local shared_box_y = pairs_y + 25
    local shared_meter_y = shared_box_y + readout_area_h(stacked) + 15

    local combo_height = 30
    local bottom_padding = 15 + combo_height + 15
    local dynamic_h = win_height - (shared_meter_y - win_pos_y) - bottom_padding
    if dynamic_h < 150 then dynamic_h = 150 end

    local group_w = pair_w + State.column_gap + pair_w
    local total_block_w = n * group_w + (n - 1) * level_gap
    local start_x = win_pos_x + (win_width / 2) - (total_block_w / 2)

    for i, id in ipairs(shown_list) do
        local p = State.points[id]
        local peak_x = start_x + (i - 1) * (group_w + level_gap)
        local rms_x = peak_x + pair_w + State.column_gap

        if n > 1 then
            local name = POINT_INFO[id].label:upper()
            local nw = reaper.ImGui_CalcTextSize(ctx, name)
            reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 13, peak_x + (group_w / 2) - (nw / 2), v_meter_start_y,
                                            VisualSettings.Color_Text, name)
        end
        if i > 1 then
            local line_x = peak_x - (level_gap / 2)
            reaper.ImGui_DrawList_AddLine(draw_list, line_x, v_meter_start_y, line_x, shared_meter_y + dynamic_h,
                                          VisualSettings.Color_GridLine, 1.0)
        end

        -- 🔴 PEAK METER
        local p_inf_reset, p_roll_reset, p_tgt_act, p_tgt_db = DrawStereoMeterPair(
            draw_list, peak_x, pairs_y, p.peak_l, p.peak_r, "PEAK",
            State.peak_db_min, State.peak_db_max, State.meter_width, dynamic_h,
            p.max_peak, p.disp_roll_peak, State.tgt_peak_active, State.tgt_peak_db, State.meter_scale_mode, id, stacked
        )
        if p_inf_reset then Logic.reset_box(p, "peak", "max") end
        if p_roll_reset then Logic.reset_box(p, "peak", "roll") end
        State.tgt_peak_active = p_tgt_act
        State.tgt_peak_db = p_tgt_db

        --  RMS METER
        local r_inf_reset, r_roll_reset, r_tgt_act, r_tgt_db = DrawStereoMeterPair(
            draw_list, rms_x, pairs_y, p.rms_l, p.rms_r, "RMS",
            State.rms_db_min, State.rms_db_max, State.meter_width, dynamic_h,
            p.max_rms, p.disp_roll_rms, State.tgt_rms_active, State.tgt_rms_db, State.meter_scale_mode, id, stacked
        )
        if r_inf_reset then Logic.reset_box(p, "rms", "max") end
        if r_roll_reset then Logic.reset_box(p, "rms", "roll") end
        State.tgt_rms_active = r_tgt_act
        State.tgt_rms_db = r_tgt_db or -18.0
    end

    -- 🎚️ METER SCALE DROPDOWN
    reaper.ImGui_PushFont(ctx, settings_font, VisualSettings.Settings_Font_Size)
    local combo_w = total_block_w
    local combo_x = start_x
    local combo_y = shared_meter_y + dynamic_h + 15
    reaper.ImGui_SetCursorScreenPos(ctx, combo_x, combo_y)
    reaper.ImGui_SetNextItemWidth(ctx, combo_w)

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBg(), VisualSettings.Color_SettingsFrame)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgHovered(), VisualSettings.Color_SettingsHover)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_FrameBgActive(), VisualSettings.Color_SettingsAccent)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_Text)
    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), VisualSettings.Color_SettingsFrame)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FrameRounding(), 2.0)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_FramePadding(), 8, 6)

    local scale_opts = "Linear\0Mixer's Curve\0"
    local changed, new_mode_idx = reaper.ImGui_Combo(ctx, "##ScaleMode", State.meter_scale_mode - 1, scale_opts)
    if changed then State.meter_scale_mode = new_mode_idx + 1 end

    DrawTooltip(ctx, "Meter Scale Mode\n\nLinear: Evenly spaced decibel increments.\nMixer's Curve: Expands the top 24 dB for high-resolution critical mixing.\n\nShortcut: M")

    reaper.ImGui_PopStyleVar(ctx, 2)
    reaper.ImGui_PopStyleColor(ctx, 5)
    reaper.ImGui_PopFont(ctx)

    -- 🌑 DIM OVERLAY WHEN NO TRACK
    if not track then
        local dim_alpha = math.floor(VisualSettings.Dim_Opacity_Pct * 255)
        local hex_alpha = dim_alpha
        reaper.ImGui_DrawList_AddRectFilled(draw_list, win_pos_x, win_pos_y + header_h, win_pos_x + win_width, win_pos_y + win_height, hex_alpha)
    end

    -- The engine could not add a hidden metering track: say so over the meters
    if Engine.error then
        local ew, eh = reaper.ImGui_CalcTextSize(ctx, Engine.error)
        reaper.ImGui_DrawList_AddRectFilled(draw_list, win_pos_x, content_start_y, win_pos_x + win_width, content_start_y + eh + 20, VisualSettings.Color_Clip)
        reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 13, win_pos_x + (win_width / 2) - (ew / 2), content_start_y + 10, 0x000000FF, Engine.error)
    end

    return open
end

-------------------------------------------------------------------------------
-- 7. MAIN LOOP
-------------------------------------------------------------------------------

local function loop()
    local now = reaper.time_precise()
    local dt = math.min(now - State.last_time, 0.1)
    State.last_time = now

    local current_play_state = reaper.GetPlayState()
    local is_playing = (current_play_state == 1 or current_play_state == 5)
    local was_playing = (State.play_state == 1 or State.play_state == 5)

    if is_playing and not was_playing then
        for _, id in ipairs(POINTS) do clear_holds(State.points[id]) end
        State.balance_val  = 0.0
        State.balance_val_fast = 0.0
        State.play_start_time = now
        State.last_clip_time = -100
    end

    State.play_state = current_play_state

    -- Dynamic Font Regeneration Engine
    if cached_tooltip_size ~= VisualSettings.Tooltip_Font_Size then
        reaper.ImGui_Detach(ctx, tooltip_font)
        tooltip_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Tooltip_Font_Size)
        reaper.ImGui_Attach(ctx, tooltip_font)
        cached_tooltip_size = VisualSettings.Tooltip_Font_Size
    end
    if cached_settings_size ~= VisualSettings.Settings_Font_Size then
        reaper.ImGui_Detach(ctx, settings_font)
        settings_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Settings_Font_Size)
        reaper.ImGui_Attach(ctx, settings_font)
        cached_settings_size = VisualSettings.Settings_Font_Size
    end

    -- A play start is treated like a send move: REAPER's meters stand still while stopped, so a hidden track
    -- still holds the level (and RMS window) of whatever fed it last. No reading reaches the bars, holds,
    -- history or clip log until SETTLE has passed since playback started.
    local is_warming_up = (is_playing and (now - State.play_start_time < SETTLE))

    -- Measuring runs every frame, also while the window is not drawn (collapsed, or another tab of its
    -- docker is in front), so the holds and the clip log miss nothing.
    -- The engine resolves the lock, keeps the hidden tracks and moves the send
    Engine.update(now)
    local track, track_is_master = Engine.metered_track()
    local shown_list = Logic.shown_points(State, track_is_master)

    -- A new track starts from zero
    if track ~= State.last_active_track then
        for _, id in ipairs(POINTS) do clear_holds(State.points[id]) end
        State.balance_val  = 0.0
        State.balance_val_fast = 0.0
        clear_clips()
        State.last_active_track = track
    end

    -- A level turned on starts from zero; the levels that stay on keep their holds and the clip count
    local now_shown = {}
    for _, id in ipairs(shown_list) do
        now_shown[id] = true
        if not State.shown[id] then reset_point(State.points[id]) end
    end
    State.shown = now_shown

    -- Every shown level is measured. Clips are logged at any of them, with the loudest level's name.
    local clip_peak, clip_point = -150, nil
    local bal_peak_l, bal_peak_r, bal_rms = -150, -150, -150
    for _, id in ipairs(shown_list) do
        local src = not is_warming_up and point_source(id, track, track_is_master, now) or nil
        local peak_l, peak_r, rms_l, rms_r = 0, 0, 0, 0
        if src then
            peak_l = reaper.Track_GetPeakInfo(src, 0) or 0
            peak_r = reaper.Track_GetPeakInfo(src, 1) or 0
            rms_l  = reaper.Track_GetPeakInfo(src, 1024) or 0
            rms_r  = reaper.Track_GetPeakInfo(src, 1025) or 0
        end
        local cur_peak_l, cur_peak_r, max_incoming_rms =
            measure_point(State.points[id], peak_l, peak_r, rms_l, rms_r, dt, now, is_playing, is_warming_up)
        local frame_peak = math.max(cur_peak_l, cur_peak_r)
        if frame_peak > clip_peak then clip_peak, clip_point = frame_peak, id end
        -- The balance follows the last shown level (the one nearest the track's output)
        bal_peak_l, bal_peak_r, bal_rms = cur_peak_l, cur_peak_r, max_incoming_rms
    end

    -- 📡 Actionable Clip Logging
    if is_playing and clip_peak >= 0.0 and not is_warming_up then
        local play_pos = reaper.GetPlayPosition()
        -- Half a second apart in either direction: a loop that jumps back logs its clips again
        if math.abs(play_pos - State.last_clip_time) > 0.5 then
            table.insert(State.clip_log, 1, {time = play_pos, val = clip_peak, point = clip_point})
            if #State.clip_log > 10 then table.remove(State.clip_log) end
            State.clip_count = State.clip_count + 1
            State.last_clip_time = play_pos
        end
    end

    -- Balance: a new level to follow starts it from the centre; silence (no track, or a level not measured
    -- yet) lets it drift back there
    local balance_point = shown_list[#shown_list]
    if balance_point ~= State.balance_point then
        State.balance_val, State.balance_val_fast = 0.0, 0.0
        State.balance_point = balance_point
    end
    local bp = State.points[balance_point]
    local target_balance_slow = 0.0
    local target_balance_fast = 0.0
    if bal_rms > -70.0 then target_balance_slow = bp.rms_r - bp.rms_l end
    if math.max(bal_peak_l, bal_peak_r) > -70.0 then target_balance_fast = bal_peak_r - bal_peak_l end

    local alpha_bal_slow = 1.0 - math.exp(-dt / State.balance_window_sec)
    State.balance_val = State.balance_val + (target_balance_slow - State.balance_val) * alpha_bal_slow

    local alpha_bal_fast = 1.0 - math.exp(-dt / State.balance_window_sec_fast)
    State.balance_val_fast = State.balance_val_fast + (target_balance_fast - State.balance_val_fast) * alpha_bal_fast

    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), VisualSettings.Color_Background)
    reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 0, 0)

    local main_flags = reaper.ImGui_WindowFlags_NoCollapse()
    local visible, open = reaper.ImGui_Begin(ctx, 'Track Meters', true, main_flags)

    if visible then
        local docked = reaper.ImGui_IsWindowDocked(ctx)   -- read right after Begin: it reports the current window
        if not draw_main_contents(track, track_is_master, shown_list, docked) then open = false end

        -- ReaImGui's Begin calls End itself when it returns false
        reaper.ImGui_End(ctx)
    end

    reaper.ImGui_PopStyleVar(ctx, 1)
    reaper.ImGui_PopStyleColor(ctx, 1)

    -------------------------------------------------------------------------------
-- 8. FLOATING CLIP LOG
-------------------------------------------------------------------------------
    if State.show_clip_log then
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_WindowBg(), VisualSettings.Color_Background)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TitleBg(), VisualSettings.Color_TitleBg)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_TitleBgActive(), VisualSettings.Color_Clip)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), VisualSettings.Color_SettingsFrame)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonHovered(), VisualSettings.Color_SettingsHover)
        reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_ButtonActive(), VisualSettings.Color_SettingsAccent)

        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 10, 10)
        reaper.ImGui_PushFont(ctx, settings_font, VisualSettings.Settings_Font_Size)

        local clip_flags = reaper.ImGui_WindowFlags_AlwaysAutoResize()
        local c_visible, c_open = reaper.ImGui_Begin(ctx, 'Recent Clips', true, clip_flags)

        if c_visible then
            if #State.clip_log == 0 then
                reaper.ImGui_Text(ctx, "No clips detected.")
            else
                if State.clip_count > #State.clip_log then
                    reaper.ImGui_Text(ctx, string.format("Last %d of %d clips. Click timestamp to jump to location:", #State.clip_log, State.clip_count))
                else
                    reaper.ImGui_Text(ctx, "Click timestamp to jump to location:")
                end
                reaper.ImGui_Separator(ctx)
                for i, clip in ipairs(State.clip_log) do
                    local time_str = reaper.format_timestr_pos(clip.time, "", -1)
                    local val_str = string.format("+%.1f dB", clip.val)
                    if clip.point then val_str = val_str .. "  |  " .. POINT_INFO[clip.point].label end
                    if reaper.ImGui_Button(ctx, time_str .. "  |  " .. val_str .. "##" .. i, -1, 30) then
                        reaper.SetEditCurPos(clip.time, true, false)
                    end
                end
                reaper.ImGui_Dummy(ctx, 0, 10)
                reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Button(), VisualSettings.Color_Clip)
                reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), 0x000000FF)
                if reaper.ImGui_Button(ctx, "Clear Log", -1, 30) then clear_clips() end
                reaper.ImGui_PopStyleColor(ctx, 2)
            end
            reaper.ImGui_End(ctx)
        end
        reaper.ImGui_PopFont(ctx)
        reaper.ImGui_PopStyleVar(ctx, 1)
        reaper.ImGui_PopStyleColor(ctx, 6)
        if not c_open then State.show_clip_log = false end
    end

    -------------------------------------------------------------------------------
-- 9. FLOATING SETTINGS MODAL
-------------------------------------------------------------------------------
    if State.show_settings then

        local num_style_colors = 0
        local function PushColor(col_id, hex_color)
            reaper.ImGui_PushStyleColor(ctx, col_id, hex_color)
            num_style_colors = num_style_colors + 1
        end

        PushColor(reaper.ImGui_Col_TitleBg(), VisualSettings.Color_TitleBg)
        PushColor(reaper.ImGui_Col_TitleBgActive(), VisualSettings.Color_TitleActive)
        PushColor(reaper.ImGui_Col_TitleBgCollapsed(), VisualSettings.Color_TitleBg)

        PushColor(reaper.ImGui_Col_WindowBg(), VisualSettings.Color_Background)
        PushColor(reaper.ImGui_Col_FrameBg(), VisualSettings.Color_SettingsFrame)
        PushColor(reaper.ImGui_Col_FrameBgHovered(), VisualSettings.Color_SettingsHover)
        PushColor(reaper.ImGui_Col_SliderGrab(), VisualSettings.Color_SettingsAccent)
        PushColor(reaper.ImGui_Col_SliderGrabActive(), VisualSettings.Color_SettingsAccent)
        PushColor(reaper.ImGui_Col_CheckMark(), VisualSettings.Color_SettingsAccent)

        -- Tab colour names as of ReaImGui 0.10 (TabSelected / TabDimmed; "Dimmed" is the unfocused window)
        PushColor(reaper.ImGui_Col_Tab(), VisualSettings.Tab_Inactive)
        PushColor(reaper.ImGui_Col_TabHovered(), VisualSettings.Tab_Hovered)
        PushColor(reaper.ImGui_Col_TabSelected(), VisualSettings.Tab_Active)
        PushColor(reaper.ImGui_Col_TabSelectedOverline(), VisualSettings.Tab_Active)
        PushColor(reaper.ImGui_Col_TabDimmed(), VisualSettings.Tab_Inactive)
        PushColor(reaper.ImGui_Col_TabDimmedSelected(), VisualSettings.Tab_Active)

        PushColor(reaper.ImGui_Col_Header(), VisualSettings.Color_SettingsFrame)
        PushColor(reaper.ImGui_Col_HeaderHovered(), VisualSettings.Color_SettingsHover)
        PushColor(reaper.ImGui_Col_HeaderActive(), VisualSettings.Color_SettingsAccent)

        reaper.ImGui_PushStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding(), 8, 8)
        reaper.ImGui_PushFont(ctx, settings_font, VisualSettings.Settings_Font_Size)

        local set_flags = reaper.ImGui_WindowFlags_AlwaysAutoResize() | reaper.ImGui_WindowFlags_NoCollapse()
        local set_visible, set_open = reaper.ImGui_Begin(ctx, 'Meter Settings', true, set_flags)

        if set_visible then
            if reaper.ImGui_BeginTabBar(ctx, "SettingsTabs") then

                -- TAB 1: Appearance
                if reaper.ImGui_BeginTabItem(ctx, "Appearance") then
                    reaper.ImGui_Text(ctx, "Meter Colors")
                    reaper.ImGui_Separator(ctx)
                    local c_changed, c_new
                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Safe Zone", VisualSettings.Color_Safe, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_Safe = c_new end
                    DrawTooltip(ctx, "Color for normal operating levels.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Warning Zone", VisualSettings.Color_Warn, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_Warn = c_new end
                    DrawTooltip(ctx, "Color when signal exceeds the warning threshold.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Clip Zone", VisualSettings.Color_Clip, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_Clip = c_new end
                    DrawTooltip(ctx, "Color when signal hits or exceeds 0 dBFS.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Target Line", VisualSettings.Color_TargetLine, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_TargetLine = c_new end
                    DrawTooltip(ctx, "Color of the draggable target markers.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Meter Background", VisualSettings.Color_MeterBG, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_MeterBG = c_new end
                    DrawTooltip(ctx, "Background color of the meter tracks.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Window Background", VisualSettings.Color_Background, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Color_Background = c_new end
                    DrawTooltip(ctx, "Main window background color.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Tab Navigation Colors")
                    reaper.ImGui_Separator(ctx)

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Active Tab", VisualSettings.Tab_Active, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Active = c_new end
                    DrawTooltip(ctx, "Selected settings tab, and the active level in the IN / PRE / POST switch.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Inactive Tab", VisualSettings.Tab_Inactive, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Inactive = c_new end
                    DrawTooltip(ctx, "Other settings tabs, and the other levels in the IN / PRE / POST switch.")

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Hovered Tab", VisualSettings.Tab_Hovered, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Hovered = c_new end
                    DrawTooltip(ctx, "A tab or a level under the mouse pointer.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    if reaper.ImGui_Button(ctx, "Reset All Colors to Default") then
                        VisualSettings.Color_Safe = 0x0088CCFF
                        VisualSettings.Color_Warn = 0xE0B000FF
                        VisualSettings.Color_Clip = 0xDD0000FF
                        VisualSettings.Color_TargetLine = 0x00FFCCFF
                        VisualSettings.Color_MeterBG = 0x1A1A1AFF
                        VisualSettings.Color_Background = 0x202020FF
                        VisualSettings.Tab_Inactive = 0x2A2A2AFF
                        VisualSettings.Tab_Hovered = 0x4A4A4AFF
                        VisualSettings.Tab_Active = 0x0088CCFF
                    end

                    local _
                    _, VisualSettings.Dim_Opacity_Pct = reaper.ImGui_SliderDouble(ctx, "Unselected Dim Opacity", VisualSettings.Dim_Opacity_Pct, 0.0, 1.0, "%.2f")
                    DrawTooltip(ctx, "Darkness of the overlay when no track is selected.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Typography")
                    reaper.ImGui_Separator(ctx)
                    _, VisualSettings.Tooltip_Font_Size = reaper.ImGui_SliderInt(ctx, "Tooltip Font Size", VisualSettings.Tooltip_Font_Size, 10, 36)
                    DrawTooltip(ctx, "Size of the hover tooltips.")

                    _, VisualSettings.Settings_Font_Size = reaper.ImGui_SliderInt(ctx, "Settings Font Size", VisualSettings.Settings_Font_Size, 10, 36)
                    DrawTooltip(ctx, "Size of the text in this menu.")

                    local ts_changed, ts_idx = reaper.ImGui_Combo(ctx, "Meter Text Size", State.text_size - 1, TEXT_SIZE_NAMES)
                    if ts_changed and TEXT_SCALE[ts_idx + 1] then State.text_size = ts_idx + 1 end
                    DrawTooltip(ctx, "Size of the track name, the values in the readout boxes\nand the values in the target marker.\nA value that does not fit its box is drawn at Normal size.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Layout")
                    reaper.ImGui_Separator(ctx)
                    _, State.column_gap = reaper.ImGui_SliderInt(ctx, "Column Gap (px)", State.column_gap, 0, 100)
                    DrawTooltip(ctx, "Space between the PEAK and RMS meters.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "💡 Tip: Ctrl/Cmd + Click any slider to type a value.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_EndTabItem(ctx)
                end

                -- TAB 2: Stereo Balance
                if reaper.ImGui_BeginTabItem(ctx, "Stereo Balance") then
                    reaper.ImGui_Text(ctx, "Visibility")
                    reaper.ImGui_Separator(ctx)
                    local _
                    _, State.show_balance_meter = reaper.ImGui_Checkbox(ctx, "Show Stereo Balance Drift", State.show_balance_meter)
                    DrawTooltip(ctx, "Toggle the top horizontal balance meter.\nShortcut: B")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Range")
                    reaper.ImGui_Separator(ctx)
                    _, State.balance_db_scale = reaper.ImGui_SliderDouble(ctx, "Max Range (+/- dB)", State.balance_db_scale, 1.0, 24.0, "%.1f")
                    DrawTooltip(ctx, "Decibel range from center to edge.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Drift Speeds")
                    reaper.ImGui_Separator(ctx)
                    _, State.balance_window_sec = reaper.ImGui_SliderDouble(ctx, "Slow Drift Speed (sec)", State.balance_window_sec, 0.1, 10.0, "%.1f")
                    DrawTooltip(ctx, "Integration time for sustained RMS balance.")

                    _, State.balance_window_sec_fast = reaper.ImGui_SliderDouble(ctx, "Fast Drift Speed (sec)", State.balance_window_sec_fast, 0.033, 2.0, "%.3f")
                    DrawTooltip(ctx, "Integration time for instantaneous Peak balance.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "💡 Tip: Ctrl/Cmd + Click any slider to type a value.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_EndTabItem(ctx)
                end

                -- TAB 3: Level Meters
                if reaper.ImGui_BeginTabItem(ctx, "Level Meters") then
                    reaper.ImGui_Text(ctx, "Levels Shown")
                    reaper.ImGui_Separator(ctx)
                    for _, id in ipairs(POINTS) do
                        local pt_changed = reaper.ImGui_Checkbox(ctx, POINT_INFO[id].label, State["show_" .. id])
                        if pt_changed then Logic.toggle_point(State, id, false) end
                        DrawTooltip(ctx, "Show or hide this level, as the IN / PRE / POST switch (keys 1 / 2 / 3).\nInput: before the track's FX. Pre-fader: after the FX, before the fader.\nPost-fader: after the fader and pan. At least one level stays on.\nThe master track has only Post-fader.")
                    end
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "Read through hidden \"Fancy Meter: ...\" tracks that stay in the project.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Peak Settings")
                    reaper.ImGui_Separator(ctx)
                    local _
                    _, State.peak_db_min = reaper.ImGui_SliderDouble(ctx, "Min DB##Peak", State.peak_db_min, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Lowest decibel value shown on Peak meters.")

                    _, State.peak_db_max = reaper.ImGui_SliderDouble(ctx, "Max DB##Peak", State.peak_db_max, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Highest decibel value shown on Peak meters.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "RMS Settings")
                    reaper.ImGui_Separator(ctx)
                    _, State.rms_db_min = reaper.ImGui_SliderDouble(ctx, "Min DB##RMS", State.rms_db_min, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Lowest decibel value shown on RMS meters.")

                    _, State.rms_db_max = reaper.ImGui_SliderDouble(ctx, "Max DB##RMS", State.rms_db_max, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Highest decibel value shown on RMS meters.")

                    _, State.damping = reaper.ImGui_SliderDouble(ctx, "Smoothing", State.damping, 0.01, 1.0, "%.2f")
                    DrawTooltip(ctx, "How fast the RMS bars follow the measured level.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Global")
                    reaper.ImGui_Separator(ctx)
                    _, State.falloff_db_sec = reaper.ImGui_SliderDouble(ctx, "Meter Falloff (dB/s)", State.falloff_db_sec, 5.0, 100.0, "%.1f")
                    DrawTooltip(ctx, "Speed at which the meter bars drop (dB per second).")

                    _, State.rolling_window_sec = reaper.ImGui_SliderDouble(ctx, "Rolling Window (sec)", State.rolling_window_sec, 1.0, 10.0, "%.1f")
                    DrawTooltip(ctx, "Time in seconds before the rolling maximum resets.")

                    if State.peak_db_min >= State.peak_db_max then State.peak_db_min = State.peak_db_max - 1 end
                    if State.rms_db_min >= State.rms_db_max then State.rms_db_min = State.rms_db_max - 1 end

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "💡 Tip: Ctrl/Cmd + Click any slider to type a value.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_EndTabItem(ctx)
                end

                -- TAB 4: Target Markers
                if reaper.ImGui_BeginTabItem(ctx, "Target Markers") then
                    reaper.ImGui_Text(ctx, "Peaks")
                    reaper.ImGui_Separator(ctx)
                    local _
                    _, State.tgt_peak_active = reaper.ImGui_Checkbox(ctx, "Enable Peak Target by Default##Peak", State.tgt_peak_active)
                    DrawTooltip(ctx, "Turn on the Peak target line automatically.")

                    _, State.tgt_peak_db = reaper.ImGui_SliderDouble(ctx, "Default Peak Target (dB)##Peak", State.tgt_peak_db, -60.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Default decibel level for the Peak target.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "RMS")
                    reaper.ImGui_Separator(ctx)
                    _, State.tgt_rms_active = reaper.ImGui_Checkbox(ctx, "Enable RMS Target by Default##RMS", State.tgt_rms_active)
                    DrawTooltip(ctx, "Turn on the RMS target line automatically.")

                    _, State.tgt_rms_db = reaper.ImGui_SliderDouble(ctx, "Default RMS Target (dB)##RMS", State.tgt_rms_db, -60.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Default decibel level for the RMS target.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Appearance")
                    reaper.ImGui_Separator(ctx)

                    local size_opts = "Small (Inline)\0Large (Stacked)\0"
                    _, State.tgt_marker_size = reaper.ImGui_Combo(ctx, "Marker Size", State.tgt_marker_size, size_opts)
                    DrawTooltip(ctx, "Choose the size and layout of the target value handle.")

                    _, State.tgt_marker_indent = reaper.ImGui_SliderDouble(ctx, "Box Indent (px)", State.tgt_marker_indent, 0.0, 50.0, "%.1f")
                    DrawTooltip(ctx, "Shrinks the target box to expose the target line underneath.")

                    _, State.tgt_marker_bg_alpha = reaper.ImGui_SliderDouble(ctx, "Box Opacity", State.tgt_marker_bg_alpha, 0.0, 1.0, "%.2f")
                    DrawTooltip(ctx, "Transparency of the target handle background.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "💡 Tip: Ctrl/Cmd + Click any slider to type a value.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_EndTabItem(ctx)
                end

                -- TAB 5: Shortcuts
                if reaper.ImGui_BeginTabItem(ctx, "Shortcuts") then
                    reaper.ImGui_Text(ctx, "Keyboard Shortcuts")
                    reaper.ImGui_Separator(ctx)

                    reaper.ImGui_Text(ctx, "1 / 2 / 3 : Show or hide Input / Pre-fader / Post-fader.")
                    reaper.ImGui_Text(ctx, "R : Reset infinite and rolling meters.")
                    reaper.ImGui_Text(ctx, "C : Clear clip log and reset meters.")
                    reaper.ImGui_Text(ctx, "B : Toggle Stereo Balance visibility.")
                    reaper.ImGui_Text(ctx, "M : Switch Meter Scale Mode (Linear/Mixer).")
                    reaper.ImGui_Text(ctx, "L : Lock/Unlock current track.")
                    reaper.ImGui_Text(ctx, "Esc : Close the window when it is floating.")
                    reaper.ImGui_Text(ctx, "Space : Your REAPER Space shortcut (Play/stop by default).")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Mouse Shortcuts")
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_Text(ctx, "Click IN / PRE / POST : Choose the level the meter shows.")
                    reaper.ImGui_Text(ctx, "Click Meter : Enable and set target marker.")
                    reaper.ImGui_Text(ctx, "Click Infinite Box (∞) : Reset infinite peak/rms.")
                    reaper.ImGui_Text(ctx, "Click Rolling Box (↻) : Reset rolling peak/rms.")
                    reaper.ImGui_Text(ctx, "Ctrl/Cmd + Click Slider : Type exact value manually.")

                    reaper.ImGui_EndTabItem(ctx)
                end

                reaper.ImGui_EndTabBar(ctx)
            end

            reaper.ImGui_End(ctx)
        end

        reaper.ImGui_PopFont(ctx)
        reaper.ImGui_PopStyleVar(ctx, 1)
        reaper.ImGui_PopStyleColor(ctx, num_style_colors)

        if not set_open then State.show_settings = false end
    end

    persist_changes()

    if open then
        reaper.defer(loop)
    end
end

local function main()
  -- Running the action again ends the running instance, so two meters never fight over the sends
  if reaper.set_action_options then reaper.set_action_options(1) end
  Utils.init_toolbar_toggle()
  reaper.defer(loop)
end

-- Test switch (unset for users: nothing here runs). FANCY_METER_TEST: docs/superpowers/tests/track_meter_spec.lua
if FANCY_METER_TEST then   -- luacheck: ignore 113
  return { State = State, VisualSettings = VisualSettings, DEFAULTS = DEFAULTS, POINTS = POINTS,
           POINT_INFO = POINT_INFO, TEXT_SCALE = TEXT_SCALE, Logic = Logic, Engine = Engine, loop = loop }
end

main()
