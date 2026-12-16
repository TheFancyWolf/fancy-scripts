-- @description Fancy Selected Track Meter
-- @author Fancy Scripts
-- @version 10.1.0
-- @changelog
--   + Top bar in the track's colour: name, padlock (Lock), clip count, options and close
--   + MAX and rolling readout boxes per pair; click MAX to reset it, the rolling box to restart it
--   + dB scale numbers across each pair instead of a scale at the left
--   + Target box on the target line: how far MAX and the rolling level are from the target (+ is under)
--   + Text size in the options menu: Normal, Large, Extra large
--   - The "TRACK METER" title and the "Show" label
-- @about
--   Real-time visual metering display for selected tracks.
--   Features peak hold and docking support.
--   Input and output levels are read through hidden, clearly named metering tracks ("Fancy Meter: ...") that stay in the project.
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
-- The Meter Settings and Recent Clips windows' own look (the main window takes everything from the theme)
local VisualSettings = {
    -- Fixed colours of the two secondary windows
    Color_Background = 0x202020FF,
    Color_Clip       = 0xDD0000FF,
    Color_TextDim    = 0x777777FF,

    -- Settings Controls Theming
    Color_SettingsFrame  = 0x333333FF,
    Color_SettingsHover  = 0x4A4A4AFF,
    Color_SettingsAccent = 0x0088CCFF,

    -- Tab Navigation Theming
    Tab_Inactive         = 0x2A2A2AFF,
    Tab_Hovered          = 0x4A4A4AFF,
    Tab_Active           = 0x0088CCFF,

    -- Settings Window Title Bar Theming
    Color_TitleBg        = 0x1A1A1AFF,
    Color_TitleActive    = 0x333333FF,

    -- Typography Controls
    Global_Font_Family     = 'Verdana',
    Tooltip_Font_Size      = 16,
    Settings_Font_Size     = 16,
    Tooltip_Padding        = 12,
}

-------------------------------------------------------------------------------
-- 4. FUNCTIONAL STATE & DEFAULTS
-------------------------------------------------------------------------------
local POINTS = { "in", "pre", "post" }   -- signal order

local POINT_INFO = {
    ["in"]  = { label = "Input",      short = "In",   caption = "INPUT",
                send_mode = 1, track_name = "Fancy Meter: Input (metering only)" },
    pre     = { label = "Pre-fader",  short = "Pre",  caption = "PRE-FADER",
                send_mode = 3, track_name = "Fancy Meter: Pre-fader (metering only)" },
    post    = { label = "Post-fader", short = "Post", caption = "POST-FADER",
                send_mode = 0, track_name = "Fancy Meter: Post-fader (metering only)" },
}

local DEFAULTS = {
    show_in = false, show_pre = false, show_post = true,
    tgt_peak_db = -10.0, tgt_rms_db = -18.0, warn_db = -6.0,
    text_size = 1,
}

-- Text size 1 Normal, 2 Large, 3 Extra large: the factor on the track name, the readout box values and the
-- target box values
local TEXT_SCALE = { 1, 1.5, 2 }
local TARGET_BOX_ALPHA = 0.75   -- the target box lets the bar behind it show through, as the old meter did

-- The main window's words (the design's copy deck)
local UI = {
    master_name      = "MASTER",
    empty            = "Select a track to meter it.",
    tip_point        = {
        ["in"] = "Level before the track's FX. (1)",
        pre    = "Level after the FX, before the fader. (2)",
        post   = "Level after the fader and pan, as it leaves the track. (3)",
    },
    tip_lock_off     = "Keep metering this track when the selection changes. (L)",
    tip_lock_on      = "Follow the selected track again. (L)",
    tip_clips        = "Clips at %s since the last clear. Click for the list.",
    tip_gear         = "Meter options",
    tip_close        = "Close (Esc). The hidden Fancy Meter tracks stay in the project.",
    menu_linear      = "Linear scale",
    menu_curve       = "Mixer's Curve",
    menu_peak_target = "Peak target",
    menu_rms_target  = "RMS target",
    menu_balance     = "Stereo balance",
    menu_text_size   = "Text size",
    text_sizes       = { "Normal", "Large", "Extra large" },   -- by State.text_size
    menu_reset       = "Reset holds",
    menu_clear       = "Clear clips and holds",
    menu_settings    = "Settings…",
    status_one_on       = "At least one level stays on.",
    status_holds_reset  = "Holds reset.",
    status_cleared      = "Clips and holds cleared.",
    status_lock_removed = "Locked track was removed.",
    status_lock_none    = "Select a track to lock it.",
    status_master_only  = "Master track: only Post-fader is available.",
    unnamed_track    = "Track %d",

    -- Meter area
    head             = { peak = "PEAK", rms = "RMS" },
    head_short       = { peak = "PK", rms = "RMS" },
    box_max          = "MAX",
    box_roll         = "%g S",       -- the rolling window in seconds: "3 S"
    scale_number     = "-%d-",       -- a dB tick across a pair: "-6-"
    scale_number_bare = "%d",        -- the same where the pair is too narrow for the dashes: "6"
    left             = "L",
    right            = "R",
    balance          = "STEREO BALANCE · %s",
    balance_short    = "BALANCE · %s",
    master_no_point  = {
        ["in"] = "The master track has no input level.",
        pre    = "The master track has no pre-fader level.",
    },
    tip_max          = "Highest level since the last reset. Click to reset.",
    tip_roll         = "Highest level in the last %g seconds. Click to restart.",
    tip_tgt          = "How far Max and the last %g seconds are from the target. + is under, - is over.",
    tip_pair         = "Drag to set the target. %s-drag for fine steps, double-click to reset.",

    -- Sizes of the meter face, from the theme's spacing scale
    pair_gap         = Theme.layout.xs,          -- between the L and R bar of a pair
    kind_gap         = Theme.layout.md,          -- between the PEAK and RMS pair
    group_gap        = Theme.layout.lg,          -- between two groups
    region_gap       = Theme.layout.md,          -- between two regions
    min_meter_h      = Theme.layout.xxxl * 4,    -- the shortest bar the stacked layout allows
}

-- The fine-adjust modifier as the user's keyboard names it (Cmd on macOS, reported as Mod_Ctrl)
local os_name = reaper.GetOS() or ""
local MOD_NAME = (os_name:match("OSX") or os_name:match("macOS")) and "Cmd" or "Ctrl"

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

-- Clears the holds of a point (play start, track change, R and C); the bars keep moving
local function clear_holds(p)
    p.max_peak, p.max_rms = -150, -150
    p.history = {}
    p.disp_roll_peak, p.disp_roll_rms = -150, -150
end

local State = {
    show_in             = DEFAULTS.show_in,
    show_pre            = DEFAULTS.show_pre,
    show_post           = DEFAULTS.show_post,
    show_settings       = false,
    show_balance_meter  = true,

    meter_scale_mode    = 1,

    is_locked           = false,
    locked_track        = nil,
    locked_guid         = nil,   -- finds the locked track again if an undo gives it a new pointer
    last_active_track   = nil,

    -- Balance Drift Parameters
    balance_db_scale       = 12.0,
    balance_window_sec     = 2.0,
    balance_window_sec_fast= 0.15,
    balance_val            = 0.0,
    balance_val_fast       = 0.0,

    peak_db_min   = -60.0,
    peak_db_max   = 0.0,

    falloff_db_sec= 20.0,
    damping       = 0.15,

    points        = {},    -- [id] = a record from new_point(), one for every id in POINTS
    was_shown     = {},    -- [id] = true while the point was on last frame (it is reset once when it turns off)
    watched       = nil,   -- the point the clip log and balance follow (Logic.watched_point)
    status        = { text = "", until_time = 0 },

    tgt_peak_active = false,
    tgt_peak_db     = DEFAULTS.tgt_peak_db,
    tgt_rms_active  = false,
    tgt_rms_db      = DEFAULTS.tgt_rms_db,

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
    "balance_db_scale", "balance_window_sec", "balance_window_sec_fast",
    "peak_db_min", "peak_db_max",
    "falloff_db_sec", "damping",
    "tgt_peak_active", "tgt_peak_db", "tgt_rms_active", "tgt_rms_db",
    "rolling_window_sec", "text_size"
}

local PersistVisualKeys = {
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

-- A saved state with every point off is read as the default
if not (State.show_in or State.show_pre or State.show_post) then
    State.show_in, State.show_pre, State.show_post = DEFAULTS.show_in, DEFAULTS.show_pre, DEFAULTS.show_post
end

-- A saved text size that is not one of the three reads as the default
if not TEXT_SCALE[State.text_size] then State.text_size = DEFAULTS.text_size end

-- The main window's fonts come from the theme
local fonts = Theme.create_fonts(ctx)
Theme.attach_fonts(ctx, fonts)

-- The Recent Clips and Meter Settings windows keep their own fonts, at the user's preferred sizes
local tooltip_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Tooltip_Font_Size)
local settings_font = reaper.ImGui_CreateFont(VisualSettings.Global_Font_Family, VisualSettings.Settings_Font_Size)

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

-- Plain functions on plain tables (filled in section 6b)
local Logic = {}

-- The main window's tooltips: the theme's, after ImGui's tooltip delay
local function item_tooltip(text)
    if reaper.ImGui_IsItemHovered(ctx, reaper.ImGui_HoveredFlags_ForTooltip()) then Theme.tooltip(ctx, text) end
end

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

-------------------------------------------------------------------------------
-- 6b. SHOWN POINTS (plain functions on plain tables)
-------------------------------------------------------------------------------

-- The ids of the points that are on, in signal order
function Logic.shown_points(state)
    local shown = {}
    for _, id in ipairs(POINTS) do
        if state["show_"..id] then shown[#shown + 1] = id end
    end
    return shown
end

-- The point the header, hold readouts and clip log follow: the last one shown
function Logic.watched_point(shown)
    return shown[#shown]
end

-- Flips a point; the only point that is on stays on (returns false, no change)
function Logic.toggle_point(state, id)
    local key = "show_"..id
    if state[key] and #Logic.shown_points(state) <= 1 then return false end
    state[key] = not state[key]
    return true
end

-- The standing note under the meters, or nil. First match wins.
--   info = { is_master, shown = { id, ... }, has_instrument, armed_unmonitored }
function Logic.standing_note(info)
    local has_in, has_pre, has_post = false, false, false
    for _, id in ipairs(info.shown or {}) do
        if id == "in" then has_in = true elseif id == "pre" then has_pre = true elseif id == "post" then has_post = true end
    end
    if info.is_master and not has_post then return "Master track: turn on Post-fader to meter it." end
    if info.is_master and (has_in or has_pre) then return UI.status_master_only end
    if info.has_instrument and has_in then return "Instrument track: Input meters audio only, MIDI is not shown." end
    if info.armed_unmonitored and has_in then return "Turn on record monitoring to meter live input." end
    return nil
end

-- What the status line says: a short message for its three seconds, then the standing note, else ""
function Logic.status_text(state, info, now)
    local status = state.status
    if status and status.text ~= "" and now < status.until_time then return status.text end
    return Logic.standing_note(info) or ""
end

-- Only Post-fader exists on the master track
function Logic.point_available(id, is_master)
    return not is_master or id == "post"
end

-- A level the REAPER way: "-inf" at or below -140, a plus sign above 0; a level that rounds to zero has no sign
function Logic.fmt_db(v, decimals)
    if not v or v <= -140 then return "-inf" end
    local fmt = decimals == 0 and "%.0f" or "%.1f"
    local text = string.format(fmt, v)
    if tonumber(text) == 0 then return string.format(fmt, 0) end
    if v > 0 then return "+" .. text end
    return text
end

-- The target minus a hold, signed with one decimal: "+3.2" is 3.2 dB under the target (add 3.2), "-1.6" is
-- 1.6 dB over. A dash for silence or when there is no target.
function Logic.to_target(hold_db, target_db, target_on)
    if not target_on or not hold_db or hold_db <= -140 then return "–" end
    local d = tonumber(string.format("%.1f", target_db - hold_db))
    if d == 0 then return "0.0" end
    if d > 0 then return string.format("+%.1f", d) end
    return string.format("%.1f", d)
end

-- Where the bar turns to caution and to over; an edge at or above 0 is nil (red takes over at 0)
function Logic.zone_edges(target_db, target_on, warn_db)
    local caution_from, over_from
    if target_on then caution_from, over_from = target_db + 1, target_db + 3 else caution_from = warn_db end
    if caution_from and caution_from >= 0 then caution_from = nil end
    if over_from and over_from >= 0 then over_from = nil end
    return caution_from, over_from
end

-- The target in steps of 0.5 dB (0.1 when fine), kept inside the range
function Logic.snap_target(db, fine, db_min, db_max)
    local step = fine and 0.1 or 0.5
    local snapped = math.floor(db / step + 0.5) * step
    return math.max(db_min, math.min(db_max, snapped))
end

-- The sizes a value steps down through until it fits its box: the size asked for (the base times the
-- text-size factor), the base, the default and the small size; each one smaller than the one before
function Logic.size_steps(scaled, base, default, small)
    local steps = {}
    for _, size in ipairs({ scaled, base, default, small }) do
        if #steps == 0 or size < steps[#steps] then steps[#steps + 1] = size end
    end
    return steps
end

-- How a pair's two readout boxes are drawn. side_w / stack_w: the room for a value in a box when the two sit
-- side by side / one over the other (side_w nil: side by side is not offered, as in the strip). w1: the
-- width of "-88.8" at each size step, largest first; w0: the width of "-88" at the smallest step.
-- Returns "side" or "stack", the size step, and the decimals (0: whole dB). Side by side is kept as long as
-- anything fits there; when nothing fits anywhere: stacked, smallest, whole dB.
function Logic.readout_form(side_w, stack_w, w1, w0)
    local n = #w1
    if side_w then
        for i = 1, n do
            if w1[i] <= side_w then return "side", i, 1 end
        end
        if w0 <= side_w then return "side", n, 0 end
    end
    for i = 1, n do
        if w1[i] <= stack_w then return "stack", i, 1 end
    end
    return "stack", n, 0
end

-- How the target box is drawn. half_w: the room for text in one half; avail_h: the height it may take;
-- steps: { w, h } of a value at each size step, largest first; label_w, label_h: the small label over a
-- value; pad_h: the box's own height around the text; max_h (optional): the size of the readout values
-- above, which a target value never exceeds.
-- Returns the size step and true (labels over the values), the smallest step and false (values only), or
-- nil (nothing fits: the line only).
function Logic.target_box_form(half_w, avail_h, steps, label_w, label_h, pad_h, max_h)
    local n = #steps
    if label_w <= half_w then
        for i = 1, n do
            local s = steps[i]
            if (i == n or not max_h or s.h <= max_h) and s.w <= half_w and s.h + label_h + pad_h <= avail_h then
                return i, true
            end
        end
    end
    if steps[n].w <= half_w and steps[n].h + pad_h <= avail_h then return n, false end
    return nil
end

-- The scale numbers drawn across one pair, top down.
--   marks = { { db, y = its tick line, w = its width as "-12-", w_bare = its width as "12" (optional) }, ... }
--           from the highest dB down
--   a = { pair_w, text_h, top, bottom (of the bars), db_min, db_max, box_top, box_bottom (target box, or nil) }
-- A number sits centred on its line, moved inside the bars at their ends. Wider than the pair with its
-- dashes, it is drawn bare; wider than the pair even bare, it is skipped. It is also skipped outside the
-- range, when it touches the target box, or when it would overlap the number above.
-- Returns { { db, y = top of its text, bare = true when drawn without dashes }, ... }.
function Logic.scale_numbers(marks, a)
    local out = {}
    local last_bottom = -math.huge
    for _, m in ipairs(marks) do
        local full = m.w <= a.pair_w
        local bare = not full and m.w_bare ~= nil and m.w_bare <= a.pair_w
        if m.db >= a.db_min and m.db <= a.db_max and (full or bare) and a.bottom - a.top >= a.text_h then
            local y = math.floor(m.y - a.text_h / 2)
            y = math.max(a.top, math.min(y, a.bottom - a.text_h))
            local on_box = a.box_top ~= nil and y <= a.box_bottom and y + a.text_h >= a.box_top
            if not on_box and y >= last_bottom then
                out[#out + 1] = { db = m.db, y = y, bare = bare }
                last_bottom = y + a.text_h
            end
        end
    end
    return out
end

-- A click on a readout box of one column (kind "peak" or "rms") of one point: "max" resets that column's
-- Max hold only; "roll" restarts that column's rolling window only (from now on)
function Logic.reset_box(p, kind, box)
    if box == "max" then
        p["max_" .. kind] = -150
    elseif box == "roll" then
        for _, entry in ipairs(p.history) do entry[kind] = -150 end
        p["roll_" .. kind], p["disp_roll_" .. kind] = -150, -150
    end
end

-- How the Show row is written: the full chips, or the short chips
function Logic.show_row_form(avail_w, w_full)
    if avail_w >= w_full then return "full" end
    return "short"
end

-- The meters stack, or fall back to a strip when the window is too short
function Logic.layout_mode(avail_h, needed_h)
    if avail_h < needed_h then return "strip" end
    return "stack"
end

-- The clip count is written as the number alone in a narrow window, and whenever the track name (name_w)
-- would not fit the room it has beside the long label (name_room): the label shortens before the name is cut
function Logic.clip_short(narrow, name_w, name_room)
    return narrow or name_w > name_room
end

-- The width of the strip layout's left column: what the top bar wants (the full name and its controls), at
-- most a third of the window, never under the bar's least width
function Logic.strip_col_w(want_w, min_w, avail_w)
    return math.max(min_w, math.min(want_w, math.floor(avail_w / 3)))
end

function Logic.clip_label(n, short)
    if short then return tostring(n) end
    return n == 1 and "1 clip" or string.format("%d clips", n)
end

function Logic.balance_text(db)
    if math.abs(db) <= 0.05 then return "Centred" end
    return string.format("%s by %.1f dB", db < 0 and "Left" or "Right", math.abs(db))
end

-- What to change so the hidden tracks and sends match what is wanted.
--   want = { track = handle|nil, is_master = bool, points = { id, ... } }
--   have = { [id] = { src = handle|nil } }, one entry per hidden track that exists, shown or not
-- Ops in order: unsend (a send that is not wanted any more), add_tap (a shown point with no hidden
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

-- A short message in the status line for three seconds
local function set_status(text, now)
    State.status.text = text
    State.status.until_time = now + 3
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
            Engine.taps[id] = nil   -- made again below if its point is shown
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
            set_status(UI.status_lock_removed, now)
        end
    end

    -- 5. Sends move once the metered track has settled; point toggles apply at once
    local track, master = Engine.metered_track()
    if track ~= eng.pending then eng.pending, eng.pending_since = track, now end
    if now - eng.pending_since >= RETARGET_DELAY then eng.target, eng.target_master = track, master end
    if eng.target and not reaper.ValidatePtr(eng.target, "MediaTrack*") then eng.target = nil end

    local have = {}
    for id, tap in pairs(Engine.taps) do have[id] = { src = tap.src } end
    local ops = Logic.routing_ops({ track = eng.target, is_master = eng.target_master,
                                    points = Logic.shown_points(State) }, have)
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

-- Clears the clip log and count (track change, watched point change, C)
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

-- Resets the infinite and rolling holds of every point (R, the menu)
local function reset_holds()
    for _, id in ipairs(POINTS) do
        State.points[id].max_peak, State.points[id].max_rms = -150, -150
    end
    clear_rolling()
end

-------------------------------------------------------------------------------
-- 6e. MAIN WINDOW
-------------------------------------------------------------------------------
-- Regions top to bottom: top bar, Show row, status line, meter area. Colours from the palette,
-- sizes from Theme.layout, fonts from Theme.create_fonts.

-- What the window shows of the metered track. Name, number, colour, instrument and arm state are read again
-- only when the metered track or the project change count changes.
local track_cache = { track = nil, change_count = nil }

local function track_info(track, track_is_master, shown, watched)
    local c = track_cache
    local change_count = reaper.GetProjectStateChangeCount(0)
    if track ~= c.track or change_count ~= c.change_count then
        c.track, c.change_count = track, change_count
        c.name, c.number, c.color, c.has_instrument, c.armed_unmonitored = "", 0, nil, false, false
        if track then
            local _, name = reaper.GetSetMediaTrackInfo_String(track, "P_NAME", "", false)
            c.name = name or ""
            c.number = math.floor(reaper.GetMediaTrackInfo_Value(track, "IP_TRACKNUMBER") or 0)
            local native = reaper.GetTrackColor(track) or 0
            if native ~= 0 then c.color = Theme.bgr_to_rgba(native) end   -- 0: the track has no colour of its own
            if not track_is_master then
                c.has_instrument = (reaper.TrackFX_GetInstrument(track) or -1) >= 0
                c.armed_unmonitored = reaper.GetMediaTrackInfo_Value(track, "I_RECARM") == 1
                    and reaper.GetMediaTrackInfo_Value(track, "I_RECMON") == 0
            end
        end
    end
    return { track = track, is_master = track_is_master, name = c.name, number = c.number, color = c.color,
             shown = shown, watched = watched, has_instrument = c.has_instrument,
             armed_unmonitored = c.armed_unmonitored }
end

local function track_label(info)
    if info.is_master then return UI.master_name end
    local name = info.name ~= "" and info.name or UI.unnamed_track:format(info.number)
    return string.format("%d · %s", info.number, name)
end

-- The text cut to max_w with "…" (whole UTF-8 characters) in the font that is pushed (size: its size, for the
-- memo); the second value is true when it was cut. nil when not even one character and "…" fit.
local fit_memo = {}
local function fit_text(text, max_w, size)
    if fit_memo.text == text and fit_memo.max_w == max_w and fit_memo.size == size then
        return fit_memo.out, fit_memo.cut
    end
    local out, cut = text, false
    if reaper.ImGui_CalcTextSize(ctx, text) > max_w then
        cut, out = true, nil
        local utf = utf8.len(text) ~= nil
        local n = utf and utf8.len(text) or #text
        for k = n - 1, 1, -1 do
            local head = utf and text:sub(1, utf8.offset(text, k + 1) - 1) or text:sub(1, k)
            if reaper.ImGui_CalcTextSize(ctx, head .. "…") <= max_w then out = head .. "…"; break end
        end
    end
    fit_memo.text, fit_memo.max_w, fit_memo.size, fit_memo.out, fit_memo.cut = text, max_w, size, out, cut
    return out, cut
end

-- Width of a button with this label at the theme's frame padding
local function button_w(label)
    return reaper.ImGui_CalcTextSize(ctx, label) + Theme.layout.md * 2
end

-- Shows or hides a point (Show row, keys 1 2 3); the last lit point stays on
local function toggle_shown(id, info, now)
    if not Logic.point_available(id, info.is_master) then
        set_status(UI.status_master_only, now)
        return
    end
    if not Logic.toggle_point(State, id) then set_status(UI.status_one_on, now) end
end

local function toggle_lock(info, now)
    if not State.is_locked and info.track == nil then
        set_status(UI.status_lock_none, now)
        return
    end
    Engine.set_lock(not State.is_locked, info.track)
end

local function clear_clips_and_holds(now)
    reset_holds()
    clear_clips()
    set_status(UI.status_cleared, now)
end

local function open_options_menu()
    reaper.ImGui_OpenPopup(ctx, "options")
end

-- The options menu, shared by the gear and a right-click on the meter area
local function draw_options_menu(now)
    if not reaper.ImGui_BeginPopup(ctx, "options") then return end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_Escape()) then reaper.ImGui_CloseCurrentPopup(ctx) end
    if reaper.ImGui_MenuItem(ctx, UI.menu_linear, nil, State.meter_scale_mode == 1) then
        State.meter_scale_mode = 1
    end
    if reaper.ImGui_MenuItem(ctx, UI.menu_curve, "M", State.meter_scale_mode == 2) then
        State.meter_scale_mode = 2
    end
    reaper.ImGui_Separator(ctx)
    if reaper.ImGui_MenuItem(ctx, UI.menu_peak_target, Logic.fmt_db(State.tgt_peak_db) .. " dB", State.tgt_peak_active) then
        State.tgt_peak_active = not State.tgt_peak_active
    end
    if reaper.ImGui_MenuItem(ctx, UI.menu_rms_target, Logic.fmt_db(State.tgt_rms_db) .. " dB", State.tgt_rms_active) then
        State.tgt_rms_active = not State.tgt_rms_active
    end
    if reaper.ImGui_MenuItem(ctx, UI.menu_balance, "B", State.show_balance_meter) then
        State.show_balance_meter = not State.show_balance_meter
    end
    reaper.ImGui_TextColored(ctx, Theme.get_palette().text_dim, UI.menu_text_size)
    for i, label in ipairs(UI.text_sizes) do
        if reaper.ImGui_MenuItem(ctx, label, nil, State.text_size == i) then State.text_size = i end
    end
    reaper.ImGui_Separator(ctx)
    if reaper.ImGui_MenuItem(ctx, UI.menu_reset, "R") then
        reset_holds()
        set_status(UI.status_holds_reset, now)
    end
    if reaper.ImGui_MenuItem(ctx, UI.menu_clear, "C") then clear_clips_and_holds(now) end
    reaper.ImGui_Separator(ctx)
    Theme.settings_widget(ctx)
    if reaper.ImGui_MenuItem(ctx, UI.menu_settings) then State.show_settings = true end
    reaper.ImGui_EndPopup(ctx)
end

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

-- Plain keys, no modifier, no repeat (EP6): 1 2 3 L B M R C
local function handle_keys(info, now)
    local point_keys = { reaper.ImGui_Key_1(), reaper.ImGui_Key_2(), reaper.ImGui_Key_3() }
    for i, id in ipairs(POINTS) do
        if reaper.ImGui_Shortcut(ctx, point_keys[i]) then toggle_shown(id, info, now) end
    end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_L()) then toggle_lock(info, now) end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_B()) then State.show_balance_meter = not State.show_balance_meter end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_M()) then
        State.meter_scale_mode = State.meter_scale_mode == 1 and 2 or 1
    end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_R()) then
        reset_holds()
        set_status(UI.status_holds_reset, now)
    end
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_C()) then clear_clips_and_holds(now) end
end

-- The width of the Show row with its full chips
local function show_row_full_w()
    local full = 0
    for i, id in ipairs(POINTS) do
        full = full + button_w(POINT_INFO[id].label) + (i > 1 and Theme.layout.sm or 0)
    end
    return full
end

-- How the Show row is written in avail_w: "full" or "short"
local function show_row_form(avail_w)
    return Logic.show_row_form(avail_w, show_row_full_w())
end

-- The height a line of text takes at a font and size (taller than the size itself: it includes the room
-- above and below the letters), so text can be centred and padded by what is really drawn
local line_h_memo = {}
local function line_h(font, size)
    local key = tostring(font) .. ":" .. size
    local h = line_h_memo[key]
    if not h then
        local pushed = Theme.push_font(ctx, font, size)
        local _, th = reaper.ImGui_CalcTextSize(ctx, "0")
        Theme.pop_font(ctx, pushed)
        h = math.ceil(th or size)
        line_h_memo[key] = h
    end
    return h
end

-- The track name's size: the header size times the text-size factor
local function name_size()
    return math.floor(Theme.font_sizes.header * TEXT_SCALE[State.text_size] + 0.5)
end

-- The side of the Lock plate and of the gear and close plates
local function plate_size()
    local target = Theme.layout.icon_target
    return target.size + target.pad * 2
end

-- The height of the name pill: the name, or the Lock plate, with room around it
local function pill_height()
    local L = Theme.layout
    return math.max(line_h(fonts.large_bold, name_size()) + L.sm * 2, plate_size() + L.xs * 2)
end

-- The least width the top bar needs when it is not full-bleed: the Lock plate in its pill, the clip count as a
-- number, the gear and (floating) the close button
local function top_bar_min_w(docked)
    local L = Theme.layout
    local plates = plate_size() + (docked and 0 or L.sm + plate_size())
    return L.sm * 2 + pill_height() + L.sm + button_w(Logic.clip_label(State.clip_count, true)) + L.sm + plates
end

-- The width of the track's "<number> · <name>" at the name size (0 with no track); measured when it changes
local name_memo = {}
local function name_width(info)
    if not info.track then return 0 end
    local text, size = track_label(info), name_size()
    if name_memo.text ~= text or name_memo.size ~= size then
        local pushed = Theme.push_font(ctx, fonts.large_bold, size)
        name_memo.text, name_memo.size, name_memo.w = text, size, (reaper.ImGui_CalcTextSize(ctx, text))
        Theme.pop_font(ctx, pushed)
    end
    return name_memo.w
end

-- What the top bar's row holds beside the name itself: the pill's ends and the Lock plate in it, then the
-- clip count with this label, the gear and (floating) the close button
local function top_bar_chrome_w(clip_label, docked)
    local L = Theme.layout
    local plate = plate_size()
    local inset = math.floor((pill_height() - plate) / 2)
    local plates = plate + (docked and 0 or L.sm + plate)
    return L.lg + L.sm + plate + inset + L.sm + button_w(clip_label) + L.sm + plates
end

-- The width at which the strip layout's left column shows the whole name with the long clip count
local function top_bar_want_w(info, docked)
    return Theme.layout.sm * 2 + name_width(info) + top_bar_chrome_w(Logic.clip_label(State.clip_count, false), docked)
end

-- A padlock in an icon box of half size hs: closed, or open (the shackle lifted, its right leg out of the body)
local function draw_padlock(dl, cx, cy, hs, col, is_open)
    local thickness = math.max(1.5, hs * 0.22)
    local body_hw = hs * 0.7
    local body_top, body_bottom = cy - hs * 0.05, cy + hs * 0.8
    local radius = hs * 0.42
    local lift = is_open and hs * 0.3 or 0
    local arc_y = body_top - hs * 0.3 - lift
    reaper.ImGui_DrawList_PathClear(dl)
    reaper.ImGui_DrawList_PathLineTo(dl, cx - radius, body_top)
    reaper.ImGui_DrawList_PathArcTo(dl, cx, arc_y, radius, math.pi, math.pi * 2)
    reaper.ImGui_DrawList_PathLineTo(dl, cx + radius, body_top - lift)
    reaper.ImGui_DrawList_PathStroke(dl, col, 0, thickness)
    reaper.ImGui_DrawList_AddRectFilled(dl, cx - body_hw, body_top, cx + body_hw, body_bottom, col, Theme.layout.rounding)
end

-- The top bar: a strip in the track's colour (the card colour with no track or no track colour) with the name
-- pill, the Lock padlock inside the pill's right end, the clip count, the options gear and, when the window is
-- floating, the close button. Only the pill, the plates and the clip button are drawn on the track colour.
-- The name truncates; Lock, the clip count and the gear never do. Empty parts of the bar hold no item, so
-- they drag a floating window.
-- bleed: the strip runs to the window's top and side edges (stacked layout); otherwise it is w wide, rounded
-- (the strip layout's left column). narrow: the clip count is the number alone; it also shortens whenever
-- the name would otherwise be cut. Returns false when the close button was clicked.
local function draw_top_bar(info, narrow, w, bleed, docked, now)
    local P, L = Theme.get_palette(), Theme.layout
    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local x, y = reaper.ImGui_GetCursorScreenPos(ctx)
    local pill_h, plate = pill_height(), plate_size()
    local fill = info.color or P.card
    local open = true

    -- The strip, and the row (rx, ry, rw) the pill and the plates sit in
    local rx, ry, rw = x, y, w
    local bar_h
    if bleed then
        local win_x, win_y = reaper.ImGui_GetWindowPos(ctx)
        local win_w, win_h = reaper.ImGui_GetWindowSize(ctx)
        local pad_x, pad_y = reaper.ImGui_GetStyleVar(ctx, reaper.ImGui_StyleVar_WindowPadding())
        local border = reaper.ImGui_GetStyleVar(ctx, reaper.ImGui_StyleVar_WindowBorderSize()) or 0
        local win_round = reaper.ImGui_GetStyleVar(ctx, reaper.ImGui_StyleVar_WindowRounding()) or 0
        pad_x, pad_y = pad_x or L.md, pad_y or L.md
        local top = win_y + border
        local x1 = win_x + border
        local x2 = math.min(win_x + win_w - border, x + w + pad_x)   -- a scrollbar stays uncovered
        local y1 = math.max(top, y - pad_y)
        local y2 = y + pill_h + math.max(0, y - y1)                  -- as much colour under the row as over it
        bar_h = y2 - y
        reaper.ImGui_DrawList_PushClipRect(dl, win_x, win_y, win_x + win_w, win_y + win_h, false)
        if win_round > 0 and y1 <= top then
            reaper.ImGui_DrawList_AddRectFilled(dl, x1, y1, x2, y2, fill, L.rounding, reaper.ImGui_DrawFlags_RoundCornersTop())
        else
            reaper.ImGui_DrawList_AddRectFilled(dl, x1, y1, x2, y2, fill)
        end
        reaper.ImGui_DrawList_PopClipRect(dl)
    else
        bar_h = pill_h + L.sm * 2
        reaper.ImGui_DrawList_AddRectFilled(dl, x, y, x + w, y + bar_h, fill, L.rounding)
        rx, ry, rw = x + L.sm, y + L.sm, w - L.sm * 2
    end
    reaper.ImGui_Dummy(ctx, w, bar_h)
    local after_x, after_y = reaper.ImGui_GetCursorScreenPos(ctx)

    -- From the right: close (floating only), gear, clip count. Each icon sits on a well plate.
    local right = rx + rw
    local function plate_btn(id, icon, tip)
        right = right - plate
        local py = ry + math.floor((pill_h - plate) / 2)
        reaper.ImGui_DrawList_AddRectFilled(dl, right, py, right + plate, py + plate, P.well, L.rounding)
        reaper.ImGui_SetCursorScreenPos(ctx, right, py)
        local clicked = Theme.icon_btn(ctx, id, icon, { preset = L.icon_target, tooltip = tip })
        right = right - L.sm
        return clicked
    end
    if not docked and plate_btn("close", Theme.icons.close, UI.tip_close) then open = false end
    if plate_btn("options", Theme.icons.gear, UI.tip_gear) then open_options_menu() end

    local n = State.clip_count
    local long_label = Logic.clip_label(n, false)
    local short = Logic.clip_short(narrow, name_width(info), rw - top_bar_chrome_w(long_label, docked))
    local clip_label = Logic.clip_label(n, short)
    local frame_h = reaper.ImGui_GetFrameHeight(ctx)
    right = right - button_w(clip_label)
    reaper.ImGui_SetCursorScreenPos(ctx, right, ry + math.floor((pill_h - frame_h) / 2))
    if Theme.toggle_button(ctx, "clips", clip_label, n > 0,
                           { active_bg = P.red, tooltip = UI.tip_clips:format(POINT_INFO[info.watched or "post"].label) }) then
        State.show_clip_log = not State.show_clip_log
    end
    right = right - L.sm

    -- The pill takes what is left; never narrower than its own height (the Lock plate's room)
    local pill_x2 = math.max(right, rx + pill_h)
    reaper.ImGui_DrawList_AddRectFilled(dl, rx, ry, pill_x2, ry + pill_h, P.well, pill_h / 2)
    if info.track then
        local inset = math.floor((pill_h - plate) / 2)
        local lock_x, lock_y = pill_x2 - inset - plate, ry + inset
        reaper.ImGui_SetCursorScreenPos(ctx, lock_x, lock_y)
        if Theme.toggle_button(ctx, "lock", "", State.is_locked,
                               { w = plate, h = plate, rounding = plate / 2,
                                 tooltip = State.is_locked and UI.tip_lock_on or UI.tip_lock_off }) then
            toggle_lock(info, now)
        end
        draw_padlock(dl, lock_x + plate / 2, lock_y + plate / 2, L.icon_target.size / 2,
                     State.is_locked and Theme.label_on(P.btn_on) or P.text, not State.is_locked)

        local full = track_label(info)
        local size = name_size()
        local name_x = rx + L.lg
        local pushed = Theme.push_font(ctx, fonts.large_bold, size)
        local text, cut = fit_text(full, lock_x - L.sm - name_x, size)
        if text then   -- skipped when not even one letter fits: Lock, the clip count and the gear keep their place
            reaper.ImGui_SetCursorScreenPos(ctx, name_x, ry + math.floor((pill_h - line_h(fonts.large_bold, size)) / 2))
            reaper.ImGui_Text(ctx, text)
        end
        Theme.pop_font(ctx, pushed)
        if text and cut then item_tooltip(full) end
    end

    reaper.ImGui_SetCursorScreenPos(ctx, after_x, after_y)
    return open
end

-- Input / Pre-fader / Post-fader; a point the track does not have is disabled (the reason is in the status line)
local function draw_show_row(info, form, now)
    local L = Theme.layout
    for i, id in ipairs(POINTS) do
        if i > 1 then reaper.ImGui_SameLine(ctx, 0, L.sm) end
        local label = form == "short" and POINT_INFO[id].short or POINT_INFO[id].label
        reaper.ImGui_BeginDisabled(ctx, not Logic.point_available(id, info.is_master))
        if Theme.toggle_button(ctx, "show_" .. id, label, State["show_" .. id], { tooltip = UI.tip_point[id] }) then
            toggle_shown(id, info, now)
        end
        reaper.ImGui_EndDisabled(ctx)
    end
end

-- One line, always: a short message, a standing note, or nothing (the height stays). In the strip layout
-- it wraps at the left column's width (wrap_w).
local function draw_status_line(info, now, wrap_w)
    local pushed = Theme.push_font(ctx, fonts.small)
    if wrap_w then reaper.ImGui_PushTextWrapPos(ctx, reaper.ImGui_GetCursorPosX(ctx) + wrap_w) end
    reaper.ImGui_TextColored(ctx, Theme.get_palette().text_dim, Logic.status_text(State, info, now))
    if wrap_w then reaper.ImGui_PopTextWrapPos(ctx) end
    Theme.pop_font(ctx, pushed)
end

-- Space between two regions: ItemSpacing above and below the dummy make it Theme.layout.md in all
local function region_gap()
    local L = Theme.layout
    reaper.ImGui_Dummy(ctx, 0, math.max(0, L.md - L.sm * 2))
end

-- A dim line centred in what is left of the window (wrapped when it does not fit)
local function centred_note(text)
    local avail_w, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
    local text_w, text_h = reaper.ImGui_CalcTextSize(ctx, text)
    if avail_h > text_h then
        reaper.ImGui_SetCursorPosY(ctx, reaper.ImGui_GetCursorPosY(ctx) + math.floor((avail_h - text_h) / 2))
    end
    local dim = Theme.get_palette().text_dim
    if text_w <= avail_w then
        Theme.hcenter(ctx, text_w)
        reaper.ImGui_TextColored(ctx, dim, text)
    else
        reaper.ImGui_PushTextWrapPos(ctx, 0)
        reaper.ImGui_TextColored(ctx, dim, text)
        reaper.ImGui_PopTextWrapPos(ctx)
    end
end

-------------------------------------------------------------------------------
-- 6f. METER AREA (one group per shown point: caption, then a PEAK and an RMS pair, each with its head, its
--     MAX and rolling readout boxes, its bars with the scale numbers across them, and the target box)
-------------------------------------------------------------------------------
local KINDS        = { "peak", "rms" }
local STACK_TICKS  = { 0, -6, -12, -18, -24, -36, -48, -60 }
local STRIP_TICKS  = { 0, -12, -24, -48 }
local READOUT_PROBE       = "-88.8"   -- the widest readout with one decimal
local READOUT_PROBE_WHOLE = "-88"     -- and in whole dB
local TARGET_PROBE        = "+88.8"   -- the widest distance in the target box

local function text_w(font, text, size)
    local pushed = Theme.push_font(ctx, font, size)
    local w = reaper.ImGui_CalcTextSize(ctx, text)
    Theme.pop_font(ctx, pushed)
    return w
end

-- Small dim label text (captions, pair heads, L / R)
local function label_text(dl, x, y, text)
    reaper.ImGui_DrawList_AddTextEx(dl, fonts.small, Theme.font_sizes.small, x, y, Theme.get_palette().text_dim, text)
end

local function label_centred(dl, x, w, y, text)
    label_text(dl, x + math.floor((w - text_w(fonts.small, text)) / 2), y, text)
end

-- The bold font a value of this size is drawn in
local function value_font(size)
    return size > Theme.font_sizes.default and fonts.large_bold or fonts.default_bold
end

-- The sizes a value steps down through (Logic.size_steps from base and the text size) and the width of its
-- probe at each. Fonts never change, so each is measured once per text size.
local step_memo = {}
local function value_steps(base, probe)
    local key = probe .. State.text_size
    local m = step_memo[key]
    if not m then
        local F = Theme.font_sizes
        local scaled = math.floor(base * TEXT_SCALE[State.text_size] + 0.5)
        m = { sizes = Logic.size_steps(scaled, base, F.default, F.small), widths = {} }
        for i, size in ipairs(m.sizes) do m.widths[i] = text_w(value_font(size), probe, size) end
        step_memo[key] = m
    end
    return m
end

-- Widths that never change, measured once: the whole-dB readout at the small size, and each scale number
local whole_w = nil
local function whole_width()
    if not whole_w then
        whole_w = text_w(value_font(Theme.font_sizes.small), READOUT_PROBE_WHOLE, Theme.font_sizes.small)
    end
    return whole_w
end

local number_w = {}
local function number_text(db, bare)
    return (bare and UI.scale_number_bare or UI.scale_number):format(math.abs(db))
end
local function number_width(db, bare)
    local text = number_text(db, bare)
    if not number_w[text] then number_w[text] = text_w(fonts.default_bold, text) end
    return number_w[text]
end

local function db_y(db, top, h)
    return top + GetYForDb(db, h, State.meter_scale_mode, State.peak_db_min, State.peak_db_max)
end

local function ctrl_held()
    return (reaper.ImGui_GetKeyMods(ctx) & reaper.ImGui_Mod_Ctrl()) ~= 0
end

-- Where everything of the meter area goes. mode "stack": balance, captions, heads, readout boxes and bars
-- one under the other; "strip": groups side by side, the readout boxes beside the bars. needed_h is the
-- height the stacked layout needs at the shortest bar.
local function meter_layout(x, y, w, h, info, mode, narrow)
    local L, F = Theme.layout, Theme.font_sizes
    local small = F.small
    local shown = info.shown
    local n = math.max(1, #shown)
    local S = { mode = mode, x = x, y = y, w = w, h = h, small = small, narrow = narrow,
                roll_label = UI.box_roll:format(State.rolling_window_sec),
                captions = #shown > 1,   -- one group needs no caption
                ticks = mode == "stack" and STACK_TICKS or STRIP_TICKS }

    local group_w = math.floor((w - (n - 1) * UI.group_gap) / n)
    S.groups = {}
    for i = 1, n do
        S.groups[i] = { x = x + (i - 1) * (group_w + UI.group_gap), w = group_w }
    end

    -- Readout boxes: side by side over the pair, or one over the other when two do not fit (and in the strip,
    -- where they stand in a column beside the bars)
    local side_w = nil
    if mode == "stack" then
        S.pair_w = math.floor((group_w - UI.kind_gap) / 2)
        S.col_w = S.pair_w
        side_w = math.floor((S.pair_w - UI.pair_gap) / 2) - L.sm * 2
    else
        S.pair_w = L.lg * 2 + UI.pair_gap
        S.bars_w = S.pair_w * 2 + UI.kind_gap
        S.col_w = math.floor((group_w - S.bars_w - L.md - L.sm) / 2)
    end
    local steps = value_steps(F.large, READOUT_PROBE)
    local form, step, dec = Logic.readout_form(side_w, S.col_w - L.sm * 2, steps.widths, whole_width())
    S.side, S.fsize, S.dec = form == "side", steps.sizes[step], dec
    S.font = value_font(S.fsize)
    S.box_w = S.side and math.floor((S.pair_w - UI.pair_gap) / 2) or S.col_w
    local box_label_w = math.max(text_w(fonts.small, UI.box_max), text_w(fonts.small, S.roll_label))
    S.small_h = line_h(fonts.small, small)
    S.val_h = line_h(S.font, S.fsize)
    S.box_labels = box_label_w + L.xs * 2 <= S.box_w   -- a box too narrow for its label shows the value alone
    S.box_h = L.sm * 2 + (S.box_labels and S.small_h or 0) + S.val_h   -- L.sm clear of the text on every side
    local boxes_h = S.side and S.box_h or (S.box_h * 2 + UI.pair_gap)
    S.head = S.col_w < text_w(fonts.small, UI.head.peak) and UI.head_short or UI.head

    local cy = y
    if mode == "stack" then
        if State.show_balance_meter then
            S.balance = { x = x, y = cy, w = w, h = small * 2 + L.lg + L.xs * 2 }
            cy = cy + S.balance.h + UI.region_gap
        end
        if S.captions then S.caption_y = cy; cy = cy + small + L.xs end
        S.head_y = cy;     cy = cy + small + L.xs
        S.box_y = cy;      cy = cy + boxes_h
        S.bar_top = cy + L.sm
        local lr_h = narrow and 0 or (L.xs + small)
        S.bar_h = math.max(0, y + h - lr_h - S.bar_top)
        if not narrow then S.lr_y = S.bar_top + S.bar_h + L.xs end
        S.needed_h = (S.bar_top - y) + UI.min_meter_h + lr_h

        -- Target box: as wide as the pair less L.xs each side, two halves; nil when only the line is drawn
        local tsteps = value_steps(F.medium, TARGET_PROBE)
        local dims = {}
        for i, size in ipairs(tsteps.sizes) do dims[i] = { w = tsteps.widths[i], h = line_h(value_font(size), size) } end
        local box_w = S.pair_w - L.xs * 2
        local half_w = math.floor((box_w - L.border) / 2)
        local tstep, labels = Logic.target_box_form(half_w - L.sm * 2, S.bar_h, dims, box_label_w, S.small_h, L.sm * 2, S.val_h)
        if tstep then
            local size = tsteps.sizes[tstep]
            S.tbox = { w = box_w, half_w = half_w, size = size, font = value_font(size), labels = labels,
                       h = L.sm * 2 + (labels and S.small_h or 0) + dims[tstep].h }
        end
    else
        S.caption_y, S.head_y = y, y
        S.box_y = y + small + L.xs
        S.bar_top = S.box_y
        S.bar_h = math.max(0, y + h - S.bar_top)
    end
    return S
end

-- One readout box: a small label over a bold value, on a well; red with a "+" value at 0 dB and above.
-- Its own click target; returns true when it was clicked.
local function draw_box(dl, bid, bx, by, label, v, tip, S)
    local P, L = Theme.get_palette(), Theme.layout
    local w, h = S.box_w, S.box_h
    reaper.ImGui_SetCursorScreenPos(ctx, bx, by)
    local clicked = reaper.ImGui_InvisibleButton(ctx, bid, math.max(1, w), math.max(1, h))
    local hovered, active = reaper.ImGui_IsItemHovered(ctx), reaper.ImGui_IsItemActive(ctx)
    if hovered then reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_Hand()) end
    item_tooltip(tip)

    local clip = v >= 0
    local label_col, value_col = P.text_dim, P.text
    if clip then
        label_col = Theme.label_on(P.red)
        value_col = label_col
    end
    reaper.ImGui_DrawList_AddRectFilled(dl, bx, by, bx + w, by + h, clip and P.red or P.well, L.rounding)
    if not clip and (hovered or active) then   -- a clipped box keeps its red, so its label keeps its contrast
        reaper.ImGui_DrawList_AddRectFilled(dl, bx, by, bx + w, by + h, active and P.select or P.hover, L.rounding)
    end
    local ty = by + L.sm
    if S.box_labels then
        reaper.ImGui_DrawList_AddTextEx(dl, fonts.small, S.small, bx + math.floor((w - text_w(fonts.small, label)) / 2),
                                        ty, label_col, label)
        ty = ty + S.small_h
    end
    local text = Logic.fmt_db(v, S.dec)
    reaper.ImGui_DrawList_AddTextEx(dl, S.font, S.fsize, bx + math.floor((w - text_w(S.font, text, S.fsize)) / 2),
                                    ty, value_col, text)
    return clicked
end

-- The scale numbers across one pair ("-6-" centred on its tick line): text colour over the well, well colour
-- where a bar's level is behind the number. fill_top[side] is the y each bar's level reaches.
local function draw_scale_numbers(dl, r, bar_w, fill_top, box, S)
    local P = Theme.get_palette()
    local L = Theme.layout
    local num_size = Theme.font_sizes.default
    local num_h = line_h(fonts.default_bold, num_size)
    local marks = {}
    for _, db in ipairs(S.ticks) do
        marks[#marks + 1] = { db = db, y = db_y(db, r.y, r.h), w = number_width(db), w_bare = number_width(db, true) }
    end
    local numbers = Logic.scale_numbers(marks, {
        pair_w = r.w - L.xs * 2, text_h = num_h, top = r.y + L.xs, bottom = r.y + r.h - L.xs,
        db_min = State.peak_db_min, db_max = State.peak_db_max,
        box_top = box and box.y or nil, box_bottom = box and (box.y + box.h) or nil })
    for _, number in ipairs(numbers) do
        local text = number_text(number.db, number.bare)
        local nx = r.x + math.floor((r.w - number_width(number.db, number.bare)) / 2)
        local y1, y2 = number.y, number.y + num_h
        local function part(x1, top, x2, bottom, col)
            if bottom <= top then return end
            reaper.ImGui_DrawList_PushClipRect(dl, x1, top, x2, bottom, true)
            reaper.ImGui_DrawList_AddTextEx(dl, fonts.default_bold, num_size, nx, y1, col, text)
            reaper.ImGui_DrawList_PopClipRect(dl)
        end
        if fill_top[1] >= y2 and fill_top[2] >= y2 then
            part(r.x, y1, r.x + r.w, y2, P.text)   -- clipped to the pair like the parts below: never over a neighbour
        else
            -- Each bar: text colour above its level, well colour over it; the gap between the bars stays text colour
            for side = 1, 2 do
                local bx = r.x + (side - 1) * (bar_w + UI.pair_gap)
                local level = math.max(y1, math.min(fill_top[side], y2))
                part(bx, y1, bx + bar_w, level, P.text)
                part(bx, level, bx + bar_w, y2, P.well)
            end
            part(r.x + bar_w, y1, r.x + bar_w + UI.pair_gap, y2, P.text)
        end
    end
end

-- The target box on the target line: MAX and the rolling hold, each as the target minus the hold
local function draw_target_box(dl, box, kind, p, S)
    local P, L = Theme.get_palette(), Theme.layout
    local T = S.tbox
    local target_db = State["tgt_" .. kind .. "_db"]
    reaper.ImGui_DrawList_AddRectFilled(dl, box.x, box.y, box.x + box.w, box.y + box.h, Theme.with_alpha(P.panel, TARGET_BOX_ALPHA), L.rounding)
    reaper.ImGui_DrawList_AddRect(dl, box.x, box.y, box.x + box.w, box.y + box.h, P.accent, L.rounding)
    local mid_x = box.x + T.half_w
    reaper.ImGui_DrawList_AddLine(dl, mid_x, box.y, mid_x, box.y + box.h, P.accent)
    local halves = { { UI.box_max, p["max_" .. kind], box.x }, { S.roll_label, p["roll_" .. kind], mid_x + L.border } }
    for _, half in ipairs(halves) do
        local hx, ty = half[3], box.y + L.sm
        if T.labels then
            reaper.ImGui_DrawList_AddTextEx(dl, fonts.small, S.small,
                                            hx + math.floor((T.half_w - text_w(fonts.small, half[1])) / 2), ty, P.text, half[1])
            ty = ty + S.small_h
        end
        local text = Logic.to_target(half[2], target_db, true)
        reaper.ImGui_DrawList_AddTextEx(dl, T.font, T.size, hx + math.floor((T.half_w - text_w(T.font, text, T.size)) / 2),
                                        ty, P.text, text)
    end
end

-- The target drag in progress ({ id, ctrl, dragged, was_on }) and the typed entry ({ kind, value })
local target_drag, typed_entry = nil, nil

-- One stereo pair: wells, ticks, fill by zone, rolling-hold line, scale numbers, and the target control over
-- it with the target line and box. kind "peak" or "rms".
local function draw_pair(dl, r, id, kind, p, S)
    local P, L = Theme.get_palette(), Theme.layout
    local db_key, on_key = "tgt_" .. kind .. "_db", "tgt_" .. kind .. "_active"
    local caution, over = Logic.zone_edges(State[db_key], State[on_key], DEFAULTS.warn_db)
    local zones = { { from = -math.huge, col = P.green } }
    if caution then zones[#zones + 1] = { from = caution, col = P.yellow } end
    if over then zones[#zones + 1] = { from = over, col = P.orange } end
    zones[#zones + 1] = { from = 0, col = P.red }

    local bottom = r.y + r.h
    local bar_w = math.floor((r.w - UI.pair_gap) / 2)
    local fill_top = {}
    for side, v in ipairs({ p[kind .. "_l"], p[kind .. "_r"] }) do
        local bx = r.x + (side - 1) * (bar_w + UI.pair_gap)
        fill_top[side] = db_y(v, r.y, r.h)
        reaper.ImGui_DrawList_AddRectFilled(dl, bx, r.y, bx + bar_w, bottom, P.well, L.rounding)
        for _, db in ipairs(S.ticks) do
            if db > State.peak_db_min and db < State.peak_db_max then
                local ty = db_y(db, r.y, r.h)
                reaper.ImGui_DrawList_AddLine(dl, bx, ty, bx + bar_w, ty, P.sep)
            end
        end
        for i, z in ipairs(zones) do
            local hi = zones[i + 1] and zones[i + 1].from or math.huge
            if v > z.from then
                local y1 = db_y(math.min(v, hi), r.y, r.h)
                local y2 = z.from == -math.huge and bottom or db_y(z.from, r.y, r.h)
                if y2 > y1 then reaper.ImGui_DrawList_AddRectFilled(dl, bx, y1, bx + bar_w, y2, z.col) end
            end
        end
        local hold = p["disp_roll_" .. kind]
        if hold > State.peak_db_min then
            local hy = db_y(hold, r.y, r.h)
            reaper.ImGui_DrawList_AddLine(dl, bx, hy, bx + bar_w, hy, P.text)
        end
    end

    -- Target (HC2 / HC3): drag sets it (Ctrl/Cmd: fine steps); a click on a pair whose target is off turns it
    -- on there; double-click resets; Ctrl/Cmd-click released without dragging opens text entry
    local bid = "pair_" .. id .. "_" .. kind
    reaper.ImGui_SetCursorScreenPos(ctx, r.x, r.y)
    reaper.ImGui_InvisibleButton(ctx, bid, math.max(1, r.w), math.max(1, r.h))
    local hovered, active = reaper.ImGui_IsItemHovered(ctx), reaper.ImGui_IsItemActive(ctx)
    if hovered or active then reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_ResizeNS()) end
    if reaper.ImGui_IsItemActivated(ctx) then
        target_drag = { id = bid, ctrl = ctrl_held(), dragged = false, was_on = State[on_key] }
    end
    local drag = target_drag and target_drag.id == bid and target_drag or nil
    if active and drag then
        if reaper.ImGui_IsMouseDragging(ctx, reaper.ImGui_MouseButton_Left()) then drag.dragged = true end
        if drag.dragged or not (drag.ctrl or drag.was_on) then
            local _, my = reaper.ImGui_GetMousePos(ctx)
            local db = GetDbForY(my - r.y, r.h, State.meter_scale_mode, State.peak_db_min, State.peak_db_max)
            State[db_key] = Logic.snap_target(db, ctrl_held(), State.peak_db_min, State.peak_db_max)
            State[on_key] = true
        end
    end
    if drag and reaper.ImGui_IsItemDeactivated(ctx) then
        if drag.ctrl and not drag.dragged then
            typed_entry = { kind = kind, value = State[db_key] }
            reaper.ImGui_OpenPopup(ctx, "type_target")
        end
        target_drag = nil
    end
    if hovered and reaper.ImGui_IsMouseDoubleClicked(ctx, reaper.ImGui_MouseButton_Left()) then
        State[db_key] = DEFAULTS[db_key]
    end

    -- Where the target line and its box are this frame (the box is kept inside the bars)
    local line_y, box = nil, nil
    if State[on_key] then
        line_y = db_y(State[db_key], r.y, r.h)
        if S.tbox then
            local by = math.max(r.y, math.min(math.floor(line_y - S.tbox.h / 2), bottom - S.tbox.h))
            box = { x = r.x + L.xs, y = by, w = S.tbox.w, h = S.tbox.h }
        end
    end
    -- The pointer is on the target: on its box, or (line only) within reach of the line
    local on_target = false
    if line_y and hovered then
        if box then
            on_target = reaper.ImGui_IsMouseHoveringRect(ctx, box.x, box.y, box.x + box.w, box.y + box.h)
        else
            local _, my = reaper.ImGui_GetMousePos(ctx)
            on_target = math.abs(my - line_y) <= L.sm
        end
    end
    if on_target and box then
        item_tooltip(UI.tip_tgt:format(State.rolling_window_sec))
    else
        item_tooltip(UI.tip_pair:format(MOD_NAME))
    end

    draw_scale_numbers(dl, r, bar_w, fill_top, box, S)

    if line_y then
        reaper.ImGui_DrawList_AddLine(dl, r.x, line_y, r.x + r.w, line_y, P.accent, L.xs)
        if box then
            draw_target_box(dl, box, kind, p, S)
        else
            Theme.icons.tri_right(dl, r.x, line_y, L.md, P.accent)
        end
        -- The target's own level, at the pair's edge, while the target is hovered or dragged
        if on_target or (active and drag) then
            local text = Logic.fmt_db(State[db_key])
            local pw, ph = text_w(fonts.small, text) + L.xs * 2, S.small + L.xs * 2
            local above, below = box and box.y or line_y, box and (box.y + box.h) or line_y
            local py = above - ph - L.xs
            if py < r.y then py = below + L.xs end
            reaper.ImGui_DrawList_AddRectFilled(dl, r.x, py, r.x + pw, py + ph, P.panel, L.rounding)
            reaper.ImGui_DrawList_AddTextEx(dl, fonts.small, S.small, r.x + L.xs, py + L.xs, P.text, text)
        end
    end
end

-- One point's group. A point the track does not have (master: Input, Pre-fader) draws its frame and why.
local function draw_group(dl, g, id, p, S, info)
    local P, L = Theme.get_palette(), Theme.layout
    if S.captions then
        local caption = S.narrow and POINT_INFO[id].short:upper() or POINT_INFO[id].caption
        if S.mode == "stack" then label_centred(dl, g.x, g.w, S.caption_y, caption)
        else label_text(dl, g.x, S.caption_y, caption) end
    end

    if not Logic.point_available(id, info.is_master) then
        local top = S.mode == "stack" and S.head_y or S.box_y
        local bottom = S.bar_top + S.bar_h
        reaper.ImGui_DrawList_AddRect(dl, g.x, top, g.x + g.w, bottom, P.outline, L.rounding)
        local note, wrap_w = UI.master_no_point[id], math.max(1, g.w - L.sm * 2)
        local nx = g.x + L.sm + math.max(0, math.floor((wrap_w - text_w(fonts.small, note)) / 2))
        reaper.ImGui_DrawList_AddTextEx(dl, fonts.small, S.small, nx, top + L.sm, P.text_dim, note, wrap_w)
        return
    end

    for k, kind in ipairs(KINDS) do
        local r = { x = g.x + (k - 1) * (S.pair_w + UI.kind_gap), y = S.bar_top, w = S.pair_w, h = S.bar_h }
        -- Head and boxes above the pair (stack), or in a column right of the bars (strip)
        local col_x = S.mode == "stack" and r.x or g.x + S.bars_w + L.md + (k - 1) * (S.col_w + L.sm)
        label_centred(dl, col_x, S.col_w, S.head_y, S.head[kind])
        local roll_x, roll_y = col_x, S.box_y + S.box_h + UI.pair_gap
        if S.side then roll_x, roll_y = col_x + S.box_w + UI.pair_gap, S.box_y end
        if draw_box(dl, "max_" .. id .. "_" .. kind, col_x, S.box_y, UI.box_max, p["max_" .. kind], UI.tip_max, S) then
            Logic.reset_box(p, kind, "max")
        end
        if draw_box(dl, "roll_" .. id .. "_" .. kind, roll_x, roll_y, S.roll_label, p["roll_" .. kind],
                    UI.tip_roll:format(State.rolling_window_sec), S) then
            Logic.reset_box(p, kind, "roll")
        end
        draw_pair(dl, r, id, kind, p, S)
        if S.lr_y then
            local bar_w = math.floor((r.w - UI.pair_gap) / 2)
            label_centred(dl, r.x, bar_w, S.lr_y, UI.left)
            label_centred(dl, r.x + bar_w + UI.pair_gap, bar_w, S.lr_y, UI.right)
        end
    end
end

-- The watched point's stereo balance: caption, a groove from L to R, the slow marker and the fast ring, the text
local function draw_balance(dl, r, info, narrow)
    local P, L = Theme.get_palette(), Theme.layout
    local small = Theme.font_sizes.small
    local w = POINT_INFO[info.watched or "post"]
    local caption = narrow and UI.balance_short:format(w.short:upper()) or UI.balance:format(w.caption)
    label_centred(dl, r.x, r.w, r.y, caption)

    local ty = r.y + small + L.xs + math.floor(L.lg / 2)
    local wl, wr = text_w(fonts.small, UI.left), text_w(fonts.small, UI.right)
    label_text(dl, r.x, ty - math.floor(small / 2), UI.left)
    label_text(dl, r.x + r.w - wr, ty - math.floor(small / 2), UI.right)
    local x1, x2 = r.x + wl + L.md, r.x + r.w - wr - L.md
    local cx, half_w = (x1 + x2) / 2, (x2 - x1) / 2
    reaper.ImGui_DrawList_AddRectFilled(dl, x1, ty - L.xs, x2, ty + L.xs, P.well, L.rounding)

    local max_db = State.balance_db_scale
    for _, db in ipairs({ -max_db, -max_db / 2, max_db / 2, max_db }) do
        local px = cx + (db / max_db) * half_w
        reaper.ImGui_DrawList_AddLine(dl, px, ty - L.sm, px, ty + L.sm, P.sep)
    end
    reaper.ImGui_DrawList_AddLine(dl, cx, ty - L.sm - L.xs, cx, ty + L.sm + L.xs, P.text_dim)

    local slow = math.max(-max_db, math.min(State.balance_val or 0, max_db))
    local fast = math.max(-max_db, math.min(State.balance_val_fast or 0, max_db))
    reaper.ImGui_DrawList_AddCircle(dl, cx + (fast / max_db) * half_w, ty, L.sm + L.xs, P.text_dim)
    reaper.ImGui_DrawList_AddCircleFilled(dl, cx + (slow / max_db) * half_w, ty, L.sm, P.accent)

    label_centred(dl, r.x, r.w, ty + math.floor(L.lg / 2) + L.xs, Logic.balance_text(State.balance_val or 0))
end

-- The typed entry a Ctrl/Cmd-click on a pair opens; Enter commits, a click outside or Esc leaves it
local function draw_target_entry()
    if not reaper.ImGui_BeginPopup(ctx, "type_target") then return end
    local e = typed_entry
    if not e or reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_Escape()) then
        reaper.ImGui_CloseCurrentPopup(ctx)
    else
        if reaper.ImGui_IsWindowAppearing(ctx) then reaper.ImGui_SetKeyboardFocusHere(ctx) end
        reaper.ImGui_SetNextItemWidth(ctx, text_w(fonts.default_bold, READOUT_PROBE) + Theme.layout.md * 2)
        local _, typed = reaper.ImGui_InputDouble(ctx, "##typed", e.value, 0, 0, "%.1f")
        e.value = typed
        if reaper.ImGui_IsItemDeactivated(ctx)
           and (reaper.ImGui_IsKeyPressed(ctx, reaper.ImGui_Key_Enter(), false)
                or reaper.ImGui_IsKeyPressed(ctx, reaper.ImGui_Key_KeypadEnter(), false)) then
            State["tgt_" .. e.kind .. "_db"] = math.max(State.peak_db_min, math.min(State.peak_db_max, typed))
            State["tgt_" .. e.kind .. "_active"] = true
            typed_entry = nil
            reaper.ImGui_CloseCurrentPopup(ctx)
        end
    end
    reaper.ImGui_EndPopup(ctx)
end

-- The meters in the rect (x, y, w, h), or the empty or error text. A right-click opens the options menu.
local function draw_meter_area(dl, x, y, w, h, info, mode, narrow)
    if Engine.error or not info.track then
        reaper.ImGui_SetCursorScreenPos(ctx, x, y)
        centred_note(Engine.error or UI.empty)
    else
        local S = meter_layout(x, y, w, h, info, mode, narrow)
        if S.balance then draw_balance(dl, S.balance, info, narrow) end
        for i, id in ipairs(info.shown) do
            draw_group(dl, S.groups[i], id, State.points[id], S, info)
        end
    end
    draw_target_entry()   -- also with no track, so an open entry is closed and never left blocking the keys
    if reaper.ImGui_IsWindowHovered(ctx) and reaper.ImGui_IsMouseHoveringRect(ctx, x, y, x + w, y + h)
       and reaper.ImGui_IsMouseClicked(ctx, reaper.ImGui_MouseButton_Right()) then
        open_options_menu()
    end
end

-------------------------------------------------------------------------------
-- 6g. MAIN WINDOW BODY AND WINDOW
-------------------------------------------------------------------------------
-- The window's content; returns false when the window should close (close button, or Esc while floating)
local function draw_main_body(now, info, docked)
    local L = Theme.layout
    -- Taken before anything is drawn: a menu closed by Esc this frame must not also close the window (HC5)
    local popup_open = reaper.ImGui_IsPopupOpen(ctx, "", reaper.ImGui_PopupFlags_AnyPopupId())
    local open = true

    -- Stack when the rows above and the meters at their shortest fit the height, else the strip
    local avail_w, avail_h = reaper.ImGui_GetContentRegionAvail(ctx)
    local form = show_row_form(avail_w)
    local narrow = form == "short"
    local top_h = pill_height() + L.md + reaper.ImGui_GetFrameHeight(ctx) + Theme.font_sizes.small + UI.region_gap * 3
    local needed_h = meter_layout(0, 0, avail_w, avail_h, info, "stack", narrow).needed_h
    local mode = Logic.layout_mode(avail_h - top_h, needed_h)
    local dl = reaper.ImGui_GetWindowDrawList(ctx)

    if mode == "stack" then
        if not draw_top_bar(info, narrow, avail_w, true, docked, now) then open = false end
        region_gap()
        draw_show_row(info, form, now)
        region_gap()
        draw_status_line(info, now)
        region_gap()
        local x, y = reaper.ImGui_GetCursorScreenPos(ctx)
        local w, h = reaper.ImGui_GetContentRegionAvail(ctx)
        draw_meter_area(dl, x, y, w, h, info, mode, narrow)
    else
        -- Top bar, Show row and status line in a left column wide enough for the whole name, at most a third
        -- of the window; the groups take the rest
        local x, y = reaper.ImGui_GetCursorScreenPos(ctx)
        local col_w = Logic.strip_col_w(math.max(top_bar_want_w(info, docked), show_row_full_w()),
                                        top_bar_min_w(docked), avail_w)
        local col_form = show_row_form(col_w)
        reaper.ImGui_BeginGroup(ctx)
        if not draw_top_bar(info, col_form == "short", col_w, false, docked, now) then open = false end
        region_gap()
        draw_show_row(info, col_form, now)
        region_gap()
        draw_status_line(info, now, col_w)
        reaper.ImGui_EndGroup(ctx)
        draw_meter_area(dl, x + col_w + UI.region_gap, y, avail_w - col_w - UI.region_gap, avail_h, info, mode, false)
    end
    draw_options_menu(now)

    if not popup_open and not reaper.ImGui_IsAnyItemActive(ctx) then
        handle_keys(info, now)
        forward_space()
        if not docked and reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_Escape()) then open = false end
    end
    return open
end

-- The main window; returns false when it should close
local function draw_main_window(now, info)
    local L = Theme.layout
    reaper.ImGui_SetNextWindowSize(ctx, L.win_meter.w, L.win_meter.h, reaper.ImGui_Cond_FirstUseEver())
    reaper.ImGui_SetNextWindowSizeConstraints(ctx, L.win_meter_min.w, L.win_meter_min.h, math.huge, math.huge)
    local flags = reaper.ImGui_WindowFlags_NoCollapse() | reaper.ImGui_WindowFlags_NoNavInputs()
        | reaper.ImGui_WindowFlags_NoTitleBar()   -- the top bar stands in for it (it drags and closes a floating window)

    local pushed_font = Theme.push_font(ctx, fonts.default)
    Theme.push(ctx)
    local visible, open = reaper.ImGui_Begin(ctx, 'Track Meters', true, flags)
    if visible then
        local docked = reaper.ImGui_IsWindowDocked(ctx)   -- read right after Begin: it reports the current window
        if not draw_main_body(now, info, docked) then open = false end
        -- ReaImGui's Begin calls End itself when it returns false
        reaper.ImGui_End(ctx)
    end
    Theme.pop(ctx)
    Theme.pop_font(ctx, pushed_font)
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
    -- The engine resolves the lock, keeps the hidden tracks and moves the sends
    Engine.update(now)
    local track, track_is_master = Engine.metered_track()
    local shown = Logic.shown_points(State)
    local watched = Logic.watched_point(shown)

    -- A new track starts from zero
    if track ~= State.last_active_track then
        for _, id in ipairs(POINTS) do clear_holds(State.points[id]) end
        State.balance_val  = 0.0
        State.balance_val_fast = 0.0
        clear_clips()
        State.last_active_track = track
    end

    -- The clip log follows the watched point: it starts again when that point changes
    if watched ~= State.watched then
        if State.watched ~= nil and watched ~= nil then
            clear_clips()
            set_status("Clip count cleared: now watching " .. POINT_INFO[watched].label .. ".", now)
        end
        State.balance_val  = 0.0
        State.balance_val_fast = 0.0
        State.watched = watched
    end

    local is_shown = {}
    for _, id in ipairs(shown) do is_shown[id] = true end

    for _, id in ipairs(POINTS) do
        local p = State.points[id]
        if not is_shown[id] then
            if State.was_shown[id] then reset_point(p) end   -- once, on the frame it turns off
            State.was_shown[id] = false
        else
            State.was_shown[id] = true
            local src = not is_warming_up and point_source(id, track, track_is_master, now) or nil
            local peak_l, peak_r, rms_l, rms_r = 0, 0, 0, 0
            if src then
                peak_l = reaper.Track_GetPeakInfo(src, 0) or 0
                peak_r = reaper.Track_GetPeakInfo(src, 1) or 0
                rms_l  = reaper.Track_GetPeakInfo(src, 1024) or 0
                rms_r  = reaper.Track_GetPeakInfo(src, 1025) or 0
            end
            local cur_peak_l, cur_peak_r, max_incoming_rms =
                measure_point(p, peak_l, peak_r, rms_l, rms_r, dt, now, is_playing, is_warming_up)

            if id == watched then
                local max_incoming_peak = math.max(cur_peak_l, cur_peak_r)

                -- 📡 Actionable Clip Logging
                if is_playing and max_incoming_peak >= 0.0 and not is_warming_up then
                    local play_pos = reaper.GetPlayPosition()
                    -- Half a second apart in either direction: a loop that jumps back logs its clips again
                    if math.abs(play_pos - State.last_clip_time) > 0.5 then
                        table.insert(State.clip_log, 1, {time = play_pos, val = max_incoming_peak})
                        if #State.clip_log > 10 then table.remove(State.clip_log) end
                        State.clip_count = State.clip_count + 1
                        State.last_clip_time = play_pos
                    end
                end

                -- Balance: silence (no track, or a point not measured) lets it drift back to the centre
                local target_balance_slow = 0.0
                local target_balance_fast = 0.0
                if max_incoming_rms > -70.0 then target_balance_slow = p.rms_r - p.rms_l end
                if max_incoming_peak > -70.0 then target_balance_fast = cur_peak_r - cur_peak_l end

                local alpha_bal_slow = 1.0 - math.exp(-dt / State.balance_window_sec)
                State.balance_val = State.balance_val + (target_balance_slow - State.balance_val) * alpha_bal_slow

                local alpha_bal_fast = 1.0 - math.exp(-dt / State.balance_window_sec_fast)
                State.balance_val_fast = State.balance_val_fast
                    + (target_balance_fast - State.balance_val_fast) * alpha_bal_fast
            end
        end
    end

    local open = draw_main_window(now, track_info(track, track_is_master, shown, watched))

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
                    local c_changed, c_new
                    reaper.ImGui_Text(ctx, "Tab Navigation Colors")
                    reaper.ImGui_Separator(ctx)

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Active Tab", VisualSettings.Tab_Active, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Active = c_new end

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Inactive Tab", VisualSettings.Tab_Inactive, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Inactive = c_new end

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Hovered Tab", VisualSettings.Tab_Hovered, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Hovered = c_new end

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    if reaper.ImGui_Button(ctx, "Reset All Colors to Default") then
                        VisualSettings.Tab_Inactive = 0x2A2A2AFF
                        VisualSettings.Tab_Hovered = 0x4A4A4AFF
                        VisualSettings.Tab_Active = 0x0088CCFF
                    end

                    local _
                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Typography")
                    reaper.ImGui_Separator(ctx)
                    _, VisualSettings.Tooltip_Font_Size = reaper.ImGui_SliderInt(ctx, "Tooltip Font Size", VisualSettings.Tooltip_Font_Size, 10, 36)
                    DrawTooltip(ctx, "Size of the hover tooltips.")

                    _, VisualSettings.Settings_Font_Size = reaper.ImGui_SliderInt(ctx, "Settings Font Size", VisualSettings.Settings_Font_Size, 10, 36)
                    DrawTooltip(ctx, "Size of the text in this menu.")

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
                    reaper.ImGui_Text(ctx, "Meter Range")
                    reaper.ImGui_Separator(ctx)
                    local _
                    _, State.peak_db_min = reaper.ImGui_SliderDouble(ctx, "Min dB", State.peak_db_min, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Lowest decibel value shown on the meters.")

                    _, State.peak_db_max = reaper.ImGui_SliderDouble(ctx, "Max dB", State.peak_db_max, -100.0, 0.0, "%.1f")
                    DrawTooltip(ctx, "Highest decibel value shown on the meters.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Smoothing")
                    reaper.ImGui_Separator(ctx)
                    _, State.damping = reaper.ImGui_SliderDouble(ctx, "Smoothing", State.damping, 0.01, 1.0, "%.2f")
                    DrawTooltip(ctx, "How fast the RMS bars follow the measured level. Lower is slower.")
                    reaper.ImGui_PushStyleColor(ctx, reaper.ImGui_Col_Text(), VisualSettings.Color_TextDim)
                    reaper.ImGui_Text(ctx, "RMS is measured by REAPER; its window follows REAPER's own meter setting.")
                    reaper.ImGui_PopStyleColor(ctx)

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Global")
                    reaper.ImGui_Separator(ctx)
                    _, State.falloff_db_sec = reaper.ImGui_SliderDouble(ctx, "Meter Falloff (dB/s)", State.falloff_db_sec, 5.0, 100.0, "%.1f")
                    DrawTooltip(ctx, "Speed at which the meter bars drop (dB per second).")

                    _, State.rolling_window_sec = reaper.ImGui_SliderDouble(ctx, "Rolling Window (sec)", State.rolling_window_sec, 1.0, 10.0, "%.1f")
                    DrawTooltip(ctx, "Time in seconds before the rolling maximum resets.")

                    if State.peak_db_min >= State.peak_db_max then State.peak_db_min = State.peak_db_max - 1 end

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
                    local changed, value
                    _, State.tgt_peak_active = reaper.ImGui_Checkbox(ctx, "Peak Target##Peak", State.tgt_peak_active)
                    DrawTooltip(ctx, "Show the Peak target line on the meters.")

                    changed, value = reaper.ImGui_SliderDouble(ctx, "Peak Target (dB)##Peak", State.tgt_peak_db, State.peak_db_min, State.peak_db_max, "%.1f")
                    if changed then State.tgt_peak_db = math.max(State.peak_db_min, math.min(State.peak_db_max, value)) end
                    DrawTooltip(ctx, "Level of the Peak target line, within the meter range.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "RMS")
                    reaper.ImGui_Separator(ctx)
                    _, State.tgt_rms_active = reaper.ImGui_Checkbox(ctx, "RMS Target##RMS", State.tgt_rms_active)
                    DrawTooltip(ctx, "Show the RMS target line on the meters.")

                    changed, value = reaper.ImGui_SliderDouble(ctx, "RMS Target (dB)##RMS", State.tgt_rms_db, State.peak_db_min, State.peak_db_max, "%.1f")
                    if changed then State.tgt_rms_db = math.max(State.peak_db_min, math.min(State.peak_db_max, value)) end
                    DrawTooltip(ctx, "Level of the RMS target line, within the meter range.")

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
                    reaper.ImGui_Text(ctx, "R : Reset holds.")
                    reaper.ImGui_Text(ctx, "C : Clear clips and holds.")
                    reaper.ImGui_Text(ctx, "B : Toggle Stereo Balance visibility.")
                    reaper.ImGui_Text(ctx, "M : Switch Meter Scale Mode (Linear/Mixer).")
                    reaper.ImGui_Text(ctx, "L : Lock/Unlock current track.")
                    reaper.ImGui_Text(ctx, "Esc : Close the window when it is floating.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Mouse Shortcuts")
                    reaper.ImGui_Separator(ctx)
                    reaper.ImGui_Text(ctx, "Drag on a meter : Set the target. Cmd/Ctrl-drag for fine steps, double-click to reset, Cmd/Ctrl-click to type.")
                    reaper.ImGui_Text(ctx, "Click MAX : Reset that column's Max.")
                    reaper.ImGui_Text(ctx, "Click 3 S : Restart that column's rolling window.")
                    reaper.ImGui_Text(ctx, "Right-click the meters, or the gear : Options.")
                    reaper.ImGui_Text(ctx, "Ctrl/Cmd + Click Slider : Type exact value manually.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "MAX = highest since reset. 3 S = highest in the rolling window. The target box shows how far each is from the target.")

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
  return { State = State, VisualSettings = VisualSettings, Theme = Theme, DEFAULTS = DEFAULTS, POINTS = POINTS,
           POINT_INFO = POINT_INFO, TEXT_SCALE = TEXT_SCALE, Logic = Logic, Engine = Engine, loop = loop }
end

main()