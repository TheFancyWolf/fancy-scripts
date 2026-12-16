-- @description Fancy Selected Track Meter
-- @author Fancy Scripts
-- @version 9.67.3
-- @changelog
--   + Holds and the clip log keep recording while the meter is not on screen
--   + The master track is metered when it is selected
--   + Clips are logged again on every pass of a loop; the header counts every clip
--   + RMS bar speed no longer depends on the frame rate; both RMS holds read the bar
--   + Settings tabs show the right colours; letter shortcuts act once and only as plain keys
-- @about
--   Real-time visual metering display for selected tracks.
--   Features customizable colors, peak hold, and docking support.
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

    -- Tab Navigation Theming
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
}

-- The main window's words (the design's copy deck)
local UI = {
    title            = "TRACK METER",
    show             = "Show",
    lock             = "Lock",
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
    tip_close_docked = "Close. The hidden Fancy Meter tracks stay in the project.",
    menu_linear      = "Linear scale",
    menu_curve       = "Mixer's Curve",
    menu_peak_target = "Peak target",
    menu_rms_target  = "RMS target",
    menu_balance     = "Stereo balance",
    menu_reset       = "Reset holds",
    menu_clear       = "Clear clips and holds",
    menu_settings    = "Settings…",
    status_one_on       = "At least one level stays on.",
    status_holds_reset  = "Holds reset.",
    status_cleared      = "Clips and holds cleared.",
    status_lock_removed = "Locked track was removed.",
}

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
    balance_meter_height   = 80,
    balance_db_scale       = 12.0,
    balance_window_sec     = 2.0,
    balance_window_sec_fast= 0.15,
    balance_val            = 0.0,
    balance_val_fast       = 0.0,

    column_gap    = 12,
    peak_warn_db  = DEFAULTS.warn_db,

    peak_db_min   = -60.0,
    peak_db_max   = 0.0,
    rms_db_min    = -60.0,
    rms_db_max    = 0.0,

    meter_width   = 50,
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

    -- Target Marker Appearance
    tgt_marker_size     = 1,    -- 0: Small, 1: Large (Defaulted to Large)
    tgt_marker_indent   = 8.0,  -- px
    tgt_marker_bg_alpha = 0.75, -- Glassy Opacity

    rolling_window_sec = 3.0,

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
    "rolling_window_sec"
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

-- A saved state with every point off is read as the default
if not (State.show_in or State.show_pre or State.show_post) then
    State.show_in, State.show_pre, State.show_post = DEFAULTS.show_in, DEFAULTS.show_pre, DEFAULTS.show_post
end

-- The main window's fonts come from the theme
local fonts = Theme.create_fonts(ctx)
Theme.attach_fonts(ctx, fonts)

-- The Recent Clips and Meter Settings windows keep their own fonts, at the user's preferred sizes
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

-- Plain functions on plain tables (filled in section 6b)
local Logic = {}

local function GetReadoutStr(val)
    return Logic.fmt_db(val)
end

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
    item_tooltip("Stereo Balance Drift\n\nShows the spatial center of mass for the mix.\nCalculated by taking the difference between Left and Right RMS,\nthen passing it through dual RC integration filters\n(Slow for gravity, Fast for transients).\n\nShortcut: B")
end

local function DrawStereoMeterPair(draw_list, x_pos, start_y, val_l, val_r, label, db_min, db_max, w, h, inf_val, roll_val, tgt_active, tgt_db, scale_mode)
    local s = VisualSettings.Meter_Spacing
    local total_w = (w * 2) + s
    local clicked_inf_reset = false
    local clicked_roll_reset = false
    local new_tgt_active = tgt_active
    local new_tgt_db = tgt_db or -6.0

    local label_y = start_y
    local box_y = label_y + 25
    local meter_y = box_y + 36 + 15
    local box_h = 36
    local box_w = math.floor((total_w - s) / 2)

    local lw, lh = reaper.ImGui_CalcTextSize(ctx, label)
    local btn_size = 14
    local btn_spacing = 6
    local group_w = lw + btn_spacing + btn_size
    local start_x = x_pos + (total_w / 2) - (group_w / 2)

    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 14, start_x, label_y, VisualSettings.Color_Text, label)

    reaper.ImGui_SetCursorScreenPos(ctx, start_x, label_y)
    reaper.ImGui_InvisibleButton(ctx, label.."_lbl_tt", lw, lh)
    local tt_text = nil
    if label == "PEAK" then
        tt_text = "Peak Amplitude\n\nShows the absolute highest instantaneous digital volume.\nCalculated by querying REAPER's raw audio-rate peak telemetry."
    elseif label == "RMS" then
        tt_text = "RMS (Root Mean Square)\n\nShows the sustained average energy, representing perceived loudness.\nCalculated natively by REAPER's audio engine and\nsmoothed via the script's RC damping filter."
    end
    if tt_text then item_tooltip(tt_text) end

    local btn_x = start_x + lw + btn_spacing
    local btn_y = label_y
    reaper.ImGui_SetCursorScreenPos(ctx, btn_x, btn_y)
    if reaper.ImGui_InvisibleButton(ctx, label.."_tgt_toggle", btn_size, btn_size) then
        new_tgt_active = not new_tgt_active
    end
    item_tooltip("Gain Stage Target Marker\n\nA visual reference line for gain staging.\nClick anywhere on the meter track to set the level.\nUse this to match your signal to a specific dB target.\nClick this icon to toggle visibility.")

    local icon_col = new_tgt_active and VisualSettings.Color_TargetLine or VisualSettings.Color_TargetDim
    local center_px = btn_x + (btn_size / 2)
    local center_py = btn_y + (btn_size / 2)
    reaper.ImGui_DrawList_AddCircle(draw_list, center_px + 2, center_py + 2, (btn_size/2) - 1, icon_col, 12, 1.5)
    reaper.ImGui_DrawList_AddCircleFilled(draw_list, center_px + 2, center_py + 2, 2, icon_col)

    -- 🔴 ALERT BLOCK STYLING: INFINITY HOLD
    local inf_is_clipping = inf_val >= 0.0
    local inf_bg_col  = inf_is_clipping and VisualSettings.Color_Clip or VisualSettings.Color_MeterBG
    local inf_txt_col = inf_is_clipping and 0x000000FF or VisualSettings.Color_Text
    local inf_icn_col = inf_is_clipping and 0x000000FF or VisualSettings.Color_TextDim

    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, box_y, x_pos + box_w, box_y + box_h + 4, inf_bg_col, 2.0)

    local inf_title = "∞"
    local inf_tw = reaper.ImGui_CalcTextSize(ctx, inf_title)
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 15, x_pos + (box_w/2) - (inf_tw/2), box_y + 1, inf_icn_col, inf_title)

    local inf_str = GetReadoutStr(inf_val)
    reaper.ImGui_PushFont(ctx, bold_font, 14)
    local isw = reaper.ImGui_CalcTextSize(ctx, inf_str)
    reaper.ImGui_PopFont(ctx)
    reaper.ImGui_DrawList_AddTextEx(draw_list, bold_font, 14, x_pos + (box_w/2) - (isw/2) - 2, box_y + 18, inf_txt_col, inf_str)

    reaper.ImGui_SetCursorScreenPos(ctx, x_pos, box_y)
    if reaper.ImGui_InvisibleButton(ctx, label.."_inf_btn", box_w, box_h) then clicked_inf_reset = true end
    item_tooltip("Infinite Hold.\nLogs the absolute highest value.\nClick or press 'R' to reset.\nPress 'C' to clear clips and reset.")

    -- 🔴 ALERT BLOCK STYLING: ROLLING HOLD
    local roll_is_clipping = roll_val >= 0.0
    local roll_bg_col  = roll_is_clipping and VisualSettings.Color_Clip or VisualSettings.Color_MeterBG
    local roll_txt_col = roll_is_clipping and 0x000000FF or VisualSettings.Color_Text
    local roll_icn_col = roll_is_clipping and 0x000000FF or VisualSettings.Color_TextDim

    local b2_x = x_pos + box_w + s
    reaper.ImGui_DrawList_AddRectFilled(draw_list, b2_x, box_y, b2_x + box_w, box_y + box_h + 4, roll_bg_col, 2.0)

    local roll_title = "↻"
    local roll_tw = reaper.ImGui_CalcTextSize(ctx, roll_title)
    reaper.ImGui_DrawList_AddTextEx(draw_list, nil, 14, b2_x + (box_w/2) - (roll_tw/2), box_y + 2, roll_icn_col, roll_title)

    local roll_str = GetReadoutStr(roll_val)
    reaper.ImGui_PushFont(ctx, bold_font, 14)
    local rsw = reaper.ImGui_CalcTextSize(ctx, roll_str)
    reaper.ImGui_PopFont(ctx)
    reaper.ImGui_DrawList_AddTextEx(draw_list, bold_font, 14, b2_x + (box_w/2) - (rsw/2) - 2, box_y + 18, roll_txt_col, roll_str)

    reaper.ImGui_SetCursorScreenPos(ctx, b2_x, box_y)
    if reaper.ImGui_InvisibleButton(ctx, label.."_roll_btn", box_w, box_h) then clicked_roll_reset = true end
    item_tooltip(string.format("Rolling Window.\nHighest value recorded in the last %.1f seconds.\nClick or press 'R' to reset.\nPress 'C' to clear clips and reset.", State.rolling_window_sec))

    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, meter_y, x_pos + w, meter_y + h, VisualSettings.Color_MeterBG)
    reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos + w + s, meter_y, x_pos + total_w, meter_y + h, VisualSettings.Color_MeterBG)

    -- 🧲 METER HITBOX (Click anywhere to activate and set Target)
    reaper.ImGui_SetCursorScreenPos(ctx, x_pos, meter_y)
    reaper.ImGui_InvisibleButton(ctx, label.."_meter_hitbox", total_w, h)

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
    local current_warn_db = State.peak_warn_db
    local current_clip_db = 0.0

    if new_tgt_active then
        current_warn_db = new_tgt_db + 1.0
        current_clip_db = new_tgt_db + 3.0
    end

    local y_l = GetYForDb(val_l, h, scale_mode, db_min, db_max)
    local y_r = GetYForDb(val_r, h, scale_mode, db_min, db_max)
    local y_warn = GetYForDb(current_warn_db, h, scale_mode, db_min, db_max)
    local y_clip = GetYForDb(current_clip_db, h, scale_mode, db_min, db_max)

    -- 📏 Segmented Fill: Left Meter
    if y_l < h then
        local safe_top = math.max(y_l, y_warn)
        if safe_top < h then
            reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, meter_y + safe_top, x_pos + w, meter_y + h, VisualSettings.Color_Safe)
        end
        if val_l > current_warn_db then
            local warn_top = math.max(y_l, y_clip)
            if warn_top < y_warn then
                reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, meter_y + warn_top, x_pos + w, meter_y + y_warn, VisualSettings.Color_Warn)
            end
        end
        if val_l > current_clip_db then
            if y_l < y_clip then
                reaper.ImGui_DrawList_AddRectFilled(draw_list, x_pos, meter_y + y_l, x_pos + w, meter_y + y_clip, VisualSettings.Color_Clip)
            end
        end
    end

    -- 📏 Segmented Fill: Right Meter
    local rx1 = x_pos + w + s
    local rx2 = x_pos + total_w
    if y_r < h then
        local safe_top = math.max(y_r, y_warn)
        if safe_top < h then
            reaper.ImGui_DrawList_AddRectFilled(draw_list, rx1, meter_y + safe_top, rx2, meter_y + h, VisualSettings.Color_Safe)
        end
        if val_r > current_warn_db then
            local warn_top = math.max(y_r, y_clip)
            if warn_top < y_warn then
                reaper.ImGui_DrawList_AddRectFilled(draw_list, rx1, meter_y + warn_top, rx2, meter_y + y_warn, VisualSettings.Color_Warn)
            end
        end
        if val_r > current_clip_db then
            if y_r < y_clip then
                reaper.ImGui_DrawList_AddRectFilled(draw_list, rx1, meter_y + y_r, rx2, meter_y + y_clip, VisualSettings.Color_Clip)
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

        local inf_delta_str = "---"
        if inf_val and inf_val > -140 then
            local delta = new_tgt_db - inf_val
            if delta > 0.0 then inf_delta_str = string.format("+%.1f", delta)
            else inf_delta_str = string.format("%.1f", delta) end
        end

        local roll_delta_str = "---"
        if roll_val and roll_val > -140 then
            local delta = new_tgt_db - roll_val
            if delta > 0.0 then roll_delta_str = string.format("+%.1f", delta)
            else roll_delta_str = string.format("%.1f", delta) end
        end

        -- Target Marker Background Opacity Logic
        local rgb_int = math.floor(VisualSettings.Color_Background / 256)
        local alpha_int = math.floor(255 * State.tgt_marker_bg_alpha)
        local bg_col = (rgb_int * 256) + alpha_int

        -- Icon Decoupling and Sizing
        local l_icon = "∞"
        local r_icon = "↻"
        local l_val = inf_delta_str
        local r_val = roll_delta_str

        local icon_scale_inf = 1.45
        local icon_scale_roll = 0.9

        if State.tgt_marker_size == 1 then
            -- LARGE (Stacked Layout via Math Scaling)
            reaper.ImGui_PushFont(ctx, base_font, 18)

            local inf_sz = 18 * icon_scale_inf
            local roll_sz = 18 * icon_scale_roll
            local val_sz = 18

            local li_tw, li_th = reaper.ImGui_CalcTextSize(ctx, l_icon)
            li_tw, li_th = li_tw * (inf_sz/16.0), li_th * (inf_sz/16.0)

            local ri_tw, ri_th = reaper.ImGui_CalcTextSize(ctx, r_icon)
            ri_tw, ri_th = ri_tw * (roll_sz/16.0), ri_th * (roll_sz/16.0)

            local lv_tw, lv_th = reaper.ImGui_CalcTextSize(ctx, l_val)
            lv_tw, lv_th = lv_tw * (val_sz/16.0), lv_th * (val_sz/16.0)

            local rv_tw, rv_th = reaper.ImGui_CalcTextSize(ctx, r_val)
            rv_tw, rv_th = rv_tw * (val_sz/16.0), rv_th * (val_sz/16.0)

            local pad_y = 4
            local icon_h = math.max(li_th, ri_th)
            local val_h = math.max(lv_th, rv_th)

            -- Box Shrinking Logic
            local min_w = math.max(li_tw, lv_tw) + math.max(ri_tw, rv_tw) + 24
            local handle_w = math.max(min_w, total_w - (State.tgt_marker_indent * 2))
            local handle_x = x_pos + (total_w / 2) - (handle_w / 2)

            local handle_h = icon_h + val_h + (pad_y * 3)
            local handle_y = ty - (handle_h / 2)

            reaper.ImGui_DrawList_AddRectFilled(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, bg_col, 4.0)
            reaper.ImGui_DrawList_AddRect(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, VisualSettings.Color_TargetLine, 4.0, 0, 1.5)

            local div_x = handle_x + (handle_w / 2)
            reaper.ImGui_DrawList_AddLine(draw_list, div_x, handle_y, div_x, handle_y + handle_h, VisualSettings.Color_TargetLine, 1.0)

            local q1_x = handle_x + (handle_w / 4)
            local q3_x = div_x + (handle_w / 4)

            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, inf_sz, q1_x - (li_tw/2) + 4, handle_y + pad_y + (icon_h/2 - li_th/2) + 2, VisualSettings.Color_TargetLine, l_icon)
            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, q1_x - (lv_tw/2) + 2, handle_y + pad_y*2 + icon_h + (val_h/2 - lv_th/2), VisualSettings.Color_TargetLine, l_val)

            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, roll_sz, q3_x - (ri_tw/2)+ 2, handle_y + pad_y + (icon_h/2 - ri_th/2), VisualSettings.Color_TargetLine, r_icon)
            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, q3_x - (rv_tw/2) + 2, handle_y + pad_y*2 + icon_h + (val_h/2 - rv_th/2), VisualSettings.Color_TargetLine, r_val)

            reaper.ImGui_PopFont(ctx)
        else
            -- SMALL (Inline Layout)
            reaper.ImGui_PushFont(ctx, base_font, 13)

            local inf_sz = 13 * icon_scale_inf
            local roll_sz = 13 * icon_scale_roll
            local val_sz = 13

            local li_tw, li_th = reaper.ImGui_CalcTextSize(ctx, l_icon)
            li_tw, li_th = li_tw * (inf_sz/16.0), li_th * (inf_sz/16.0)

            local ri_tw, ri_th = reaper.ImGui_CalcTextSize(ctx, r_icon)
            ri_tw, ri_th = ri_tw * (roll_sz/16.0), ri_th * (roll_sz/16.0)

            local lv_tw, lv_th = reaper.ImGui_CalcTextSize(ctx, l_val)
            lv_tw, lv_th = lv_tw * (val_sz/16.0), lv_th * (val_sz/16.0)

            local rv_tw, rv_th = reaper.ImGui_CalcTextSize(ctx, r_val)
            rv_tw, rv_th = rv_tw * (val_sz/16.0), rv_th * (val_sz/16.0)

            reaper.ImGui_PopFont(ctx)

            local icon_val_gap = 4
            local l_total_w = li_tw + icon_val_gap + lv_tw
            local r_total_w = ri_tw + icon_val_gap + rv_tw

            local pad_y = 2

            local min_w = l_total_w + r_total_w + 24
            local handle_w = math.max(min_w, total_w - (State.tgt_marker_indent * 2))
            local handle_x = x_pos + (total_w / 2) - (handle_w / 2)

            local handle_h = math.max(li_th, ri_th, lv_th, rv_th) + (pad_y * 2)
            local handle_y = ty - (handle_h / 2)

            reaper.ImGui_DrawList_AddRectFilled(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, bg_col, 4.0)
            reaper.ImGui_DrawList_AddRect(draw_list, handle_x, handle_y, handle_x + handle_w, handle_y + handle_h, VisualSettings.Color_TargetLine, 4.0, 0, 1.5)

            local div_x = handle_x + (handle_w / 2)
            reaper.ImGui_DrawList_AddLine(draw_list, div_x, handle_y, div_x, handle_y + handle_h, VisualSettings.Color_TargetLine, 1.0)

            local left_text_x = handle_x + (handle_w / 4) - (l_total_w / 2)
            local right_text_x = div_x + (handle_w / 4) - (r_total_w / 2)

            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, inf_sz, left_text_x, handle_y + pad_y + (handle_h - pad_y*2 - li_th)/2, VisualSettings.Color_TargetLine, l_icon)
            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, left_text_x + li_tw + icon_val_gap, handle_y + pad_y + (handle_h - pad_y*2 - lv_th)/2, VisualSettings.Color_TargetLine, l_val)

            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, roll_sz, right_text_x, handle_y + pad_y + (handle_h - pad_y*2 - ri_th)/2, VisualSettings.Color_TargetLine, r_icon)
            reaper.ImGui_DrawList_AddTextEx(draw_list, base_font, val_sz, right_text_x + ri_tw + icon_val_gap, handle_y + pad_y + (handle_h - pad_y*2 - rv_th)/2, VisualSettings.Color_TargetLine, r_val)
        end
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
    if info.is_master and (has_in or has_pre) then return "Master track: only Post-fader is available." end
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

-- A level the REAPER way: "-inf" at or below -140, a plus sign above 0
function Logic.fmt_db(v, decimals)
    if not v or v <= -140 then return "-inf" end
    local fmt = decimals == 0 and "%.0f" or "%.1f"
    if v > 0 then return "+" .. string.format(fmt, v) end
    return string.format(fmt, v)
end

-- How far the rolling level is from the target, signed with one decimal; a dash when there is no target
function Logic.to_target(roll_db, target_db, target_on)
    if not target_on or not roll_db or roll_db <= -140 then return "–" end
    local d = tonumber(string.format("%.1f", roll_db - target_db))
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

-- The first readout size whose measured "-88.8" fits the column; below the smallest, no decimals
function Logic.readout_size(col_w, w_large, w_default, w_small)
    if w_large <= col_w then return "large", 1 end
    if w_default <= col_w then return "default", 1 end
    if w_small <= col_w then return "small", 1 end
    return "small", 0
end

-- How the Show row is written: with its label, the full chips, or the short chips
function Logic.show_row_form(avail_w, w_label_full, w_full)
    if avail_w >= w_label_full then return "label" end
    if avail_w >= w_full then return "full" end
    return "short"
end

-- The meters stack, or fall back to a strip when the window is too short
function Logic.layout_mode(avail_h, needed_h)
    if avail_h < needed_h then return "strip" end
    return "stack"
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
-- deleted (except a duplicate for the same point); only the sends come and go.
local RETARGET_DELAY = 0.1   -- s the metered track must stay the same before the sends move
local SCAN_INTERVAL  = 0.5   -- s between two looks for the hidden tracks after project changes
local TAP_KEY        = "P_EXT:fancy_meter_tap"
local ENGINE_ERROR   = "Could not add the hidden metering track. Close the meter and open it again."

-- Hidden-track settings put back whenever something changed them (I_VUMODE handled apart)
local TAP_SETTINGS = {
    { "B_MAINSEND", 0 }, { "B_SHOWINTCP", 0 }, { "B_SHOWINMIXER", 0 }, { "B_SOLO_DEFEAT", 1 },
    { "B_MUTE", 0 }, { "D_VOL", 1 }, { "D_PAN", 0 },
}

-- Send settings; I_SENDMODE comes from POINT_INFO
local SEND_SETTINGS = {
    { "I_SRCCHAN", 0 }, { "I_DSTCHAN", 0 }, { "D_VOL", 1 }, { "D_PAN", 0 }, { "I_MIDIFLAGS", 31 },
}

local Engine = {
    taps  = {},    -- [id] = { track = MediaTrack, guid = string, src = MediaTrack|nil }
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
    local want_vu = (vu & ~30) | 4   -- stereo RMS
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

local function add_send(id, src)
    local tap = Engine.taps[id]
    if not tap then return end
    local idx = reaper.CreateTrackSend(src, tap.track)
    if not idx or idx < 0 then return end
    reaper.SetTrackSendInfo_Value(src, 0, idx, "I_SENDMODE", POINT_INFO[id].send_mode)
    for _, s in ipairs(SEND_SETTINGS) do reaper.SetTrackSendInfo_Value(src, 0, idx, s[1], s[2]) end
    tap.src = src
end

-- Reads the tagged tracks, keeps one per point (deletes duplicates), puts back their settings and clears
-- sends the meter does not know about (an undo can bring one back)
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
    for _, tr in ipairs(duplicates) do reaper.DeleteTrack(tr) end
    local changed_view = false
    for _, id in ipairs(POINTS) do
        local tr, tap = owned[id], Engine.taps[id]
        if not tr then
            Engine.taps[id] = nil   -- made again below if its point is shown
        else
            if not (tap and tap.track == tr) then
                remove_receives(tr)
                Engine.taps[id] = { track = tr, guid = reaper.GetTrackGUID(tr), src = nil }
            elseif (reaper.GetTrackNumSends(tr, -1) or 0) ~= (tap.src and 1 or 0) then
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
            add_send(o.id, o.src)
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
-- while its send comes from the metered track, so the settle moment after a selection change is silent.
-- The master feeds no send: Post-fader reads its own meter, Input and Pre-fader are not measured.
local function point_source(id, track, track_is_master)
    if not track then return nil end
    if track_is_master then return id == "post" and track or nil end
    local tap = Engine.taps[id]
    if tap and tap.src == track and reaper.ValidatePtr(tap.track, "MediaTrack*") then return tap.track end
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

-- Clears the rolling holds of every point (R, C, a click on a rolling readout)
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
-- Regions top to bottom: header, track row, Show row, status line, meter area. Colours from the palette,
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
    if info.name == "" then return tostring(info.number) end
    return string.format("%d · %s", info.number, info.name)
end

-- The text cut to max_w with "…" (whole UTF-8 characters); the second value is true when it was cut
local fit_memo = {}
local function fit_text(text, max_w)
    if fit_memo.text == text and fit_memo.max_w == max_w then return fit_memo.out, fit_memo.cut end
    local out, cut = text, false
    if reaper.ImGui_CalcTextSize(ctx, text) > max_w then
        cut, out = true, "…"
        local utf = utf8.len(text) ~= nil
        local n = utf and utf8.len(text) or #text
        for k = n - 1, 1, -1 do
            local head = utf and text:sub(1, utf8.offset(text, k + 1) - 1) or text:sub(1, k)
            if reaper.ImGui_CalcTextSize(ctx, head .. "…") <= max_w then out = head .. "…"; break end
        end
    end
    fit_memo.text, fit_memo.max_w, fit_memo.out, fit_memo.cut = text, max_w, out, cut
    return out, cut
end

-- Width of a button with this label at the theme's frame padding
local function button_w(label)
    return reaper.ImGui_CalcTextSize(ctx, label) + Theme.layout.md * 2
end

-- Shows or hides a point (Show row, keys 1 2 3); the last lit point stays on
local function toggle_shown(id, info, now)
    if not Logic.point_available(id, info.is_master) then return end
    if not Logic.toggle_point(State, id) then set_status(UI.status_one_on, now) end
end

local function toggle_lock(info)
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
    if reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_L()) then toggle_lock(info) end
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

-- How the Show row is written at the current width: "label", "full" or "short"
local function show_row_form()
    local full = 0
    for i, id in ipairs(POINTS) do
        full = full + button_w(POINT_INFO[id].label) + (i > 1 and Theme.layout.sm or 0)
    end
    local label_full = reaper.ImGui_CalcTextSize(ctx, UI.show) + Theme.layout.sm + full
    return Logic.show_row_form(reaper.ImGui_GetContentRegionAvail(ctx), label_full, full)
end

-- Colour chip, "<number> · <name>", Lock and the clip count (the two buttons never truncate)
local function draw_track_row(info, short)
    local P, L = Theme.get_palette(), Theme.layout
    local n = State.clip_count
    local clip_label = Logic.clip_label(n, short)
    local lock_w, clip_w = button_w(UI.lock), button_w(clip_label)
    local avail_w = reaper.ImGui_GetContentRegionAvail(ctx)
    local row_x = reaper.ImGui_GetCursorPosX(ctx)
    local frame_h = reaper.ImGui_GetFrameHeight(ctx)

    local dl = reaper.ImGui_GetWindowDrawList(ctx)
    local sx, sy = reaper.ImGui_GetCursorScreenPos(ctx)
    local chip_y = sy + math.floor((frame_h - L.lg) / 2)
    reaper.ImGui_DrawList_AddRectFilled(dl, sx, chip_y, sx + L.lg, chip_y + L.lg, info.color or P.well, L.rounding)
    reaper.ImGui_DrawList_AddRect(dl, sx, chip_y, sx + L.lg, chip_y + L.lg, P.outline, L.rounding)
    reaper.ImGui_Dummy(ctx, L.lg, frame_h)

    if info.track then
        reaper.ImGui_SameLine(ctx, 0, L.sm)
        local full = track_label(info)
        local name_w = avail_w - L.lg - L.sm * 3 - lock_w - clip_w
        local text, cut = fit_text(full, name_w)
        Theme.align(ctx)
        reaper.ImGui_Text(ctx, text)
        if cut then item_tooltip(full) end
    end

    reaper.ImGui_SameLine(ctx)
    reaper.ImGui_SetCursorPosX(ctx, row_x + avail_w - lock_w - L.sm - clip_w)
    reaper.ImGui_BeginDisabled(ctx, info.track == nil)
    if Theme.toggle_button(ctx, "lock", UI.lock, State.is_locked,
                           { tooltip = State.is_locked and UI.tip_lock_on or UI.tip_lock_off }) then
        toggle_lock(info)
    end
    reaper.ImGui_EndDisabled(ctx)
    reaper.ImGui_SameLine(ctx, 0, L.sm)
    if Theme.toggle_button(ctx, "clips", clip_label, n > 0,
                           { active_bg = P.red, tooltip = UI.tip_clips:format(POINT_INFO[info.watched or "post"].label) }) then
        State.show_clip_log = not State.show_clip_log
    end
end

-- Input / Pre-fader / Post-fader; a point the track does not have is disabled (the reason is in the status line)
local function draw_show_row(info, form, now)
    local P, L = Theme.get_palette(), Theme.layout
    if form == "label" then
        Theme.align(ctx)
        reaper.ImGui_TextColored(ctx, P.text_dim, UI.show)
        reaper.ImGui_SameLine(ctx, 0, L.sm)
    end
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

-- One line, always: a short message, a standing note, or nothing (the height stays)
local function draw_status_line(info, now)
    local pushed = Theme.push_font(ctx, fonts.small)
    reaper.ImGui_TextColored(ctx, Theme.get_palette().text_dim, Logic.status_text(State, info, now))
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

-- The previous meter face (balance and the watched point's PEAK and RMS pairs), in the meter area
local function draw_legacy_meters(draw_list, x_pos, y_pos, available_w, available_h)
    local do_roll_reset = false
    local v_meter_start_y = y_pos

    if State.show_balance_meter and available_w > 100 then
        DrawBalanceMeter(draw_list, available_w, x_pos, y_pos, State.balance_val, State.balance_val_fast, State.balance_meter_height)
        v_meter_start_y = y_pos + State.balance_meter_height + 20
    end

    local shared_meter_y = v_meter_start_y + 25 + 36 + 15
    local dynamic_h = (y_pos + available_h) - shared_meter_y
    if dynamic_h < 150 then dynamic_h = 150 end

    local spacing = VisualSettings.Meter_Spacing

    local calc_meter_w = 10
    if available_w > 50 then
        local fixed_w = (2 * spacing) + State.column_gap
        calc_meter_w = math.floor((available_w - fixed_w) / 4)
    end
    State.meter_width = math.max(10, calc_meter_w)

    local pair_w = (State.meter_width * 2) + spacing
    local total_block_w = pair_w + State.column_gap + pair_w
    local start_x = x_pos + (available_w / 2) - (total_block_w / 2)
    local peak_x = start_x
    local rms_x = peak_x + pair_w + State.column_gap

    -- Until the meter area is redrawn per point, it shows the watched point
    local drawn = State.points[State.watched or "post"]

    local p_inf_reset, p_roll_reset, p_tgt_act, p_tgt_db = DrawStereoMeterPair(
        draw_list, peak_x, v_meter_start_y, drawn.peak_l, drawn.peak_r, "PEAK",
        State.peak_db_min, State.peak_db_max, State.meter_width, dynamic_h,
        drawn.max_peak, drawn.disp_roll_peak, State.tgt_peak_active, State.tgt_peak_db, State.meter_scale_mode
    )
    if p_inf_reset then drawn.max_peak = -150 end
    if p_roll_reset then do_roll_reset = true end
    State.tgt_peak_active = p_tgt_act
    State.tgt_peak_db = p_tgt_db

    local r_inf_reset, r_roll_reset, r_tgt_act, r_tgt_db = DrawStereoMeterPair(
        draw_list, rms_x, v_meter_start_y, drawn.rms_l, drawn.rms_r, "RMS",
        State.rms_db_min, State.rms_db_max, State.meter_width, dynamic_h,
        drawn.max_rms, drawn.disp_roll_rms, State.tgt_rms_active, State.tgt_rms_db, State.meter_scale_mode
    )
    if r_inf_reset then drawn.max_rms = -150 end
    if r_roll_reset then do_roll_reset = true end
    State.tgt_rms_active = r_tgt_act
    State.tgt_rms_db = r_tgt_db or -18.0

    if do_roll_reset then clear_rolling() end
end

-- What is left below the status line: the meters, or the empty or error text. A right-click opens the
-- options menu.
local function draw_meter_area(info)
    local x, y = reaper.ImGui_GetCursorScreenPos(ctx)
    local w, h = reaper.ImGui_GetContentRegionAvail(ctx)
    if Engine.error then
        centred_note(Engine.error)
    elseif not info.track then
        centred_note(UI.empty)
    else
        draw_legacy_meters(reaper.ImGui_GetWindowDrawList(ctx), x, y, w, h)
    end
    if reaper.ImGui_IsWindowHovered(ctx) and reaper.ImGui_IsMouseHoveringRect(ctx, x, y, x + w, y + h)
       and reaper.ImGui_IsMouseClicked(ctx, reaper.ImGui_MouseButton_Right()) then
        open_options_menu()
    end
end

-- The window's content; returns false when the window should close (close button, or Esc while floating)
local function draw_main_body(now, info, docked)
    local L = Theme.layout
    -- Taken before anything is drawn: a menu closed by Esc this frame must not also close the window (HC5)
    local popup_open = reaper.ImGui_IsPopupOpen(ctx, "", reaper.ImGui_PopupFlags_AnyPopupId())

    local gear_w = L.icon_target.size + L.icon_target.pad * 2
    local open = Theme.header(ctx, {
        title         = UI.title,
        fonts         = fonts,
        show_close    = not docked,
        close_tooltip = docked and UI.tip_close_docked or UI.tip_close,
        right_width   = gear_w,
        right_widgets = function(hdr_ctx, hdr_h)
            Theme.align(hdr_ctx, hdr_h, gear_w)
            if Theme.icon_btn(hdr_ctx, "options", Theme.icons.gear, { preset = L.icon_target, tooltip = UI.tip_gear }) then
                open_options_menu()
            end
        end,
    })

    local form = show_row_form()
    draw_track_row(info, form == "short")
    region_gap()
    draw_show_row(info, form, now)
    region_gap()
    draw_status_line(info, now)
    region_gap()
    draw_meter_area(info)
    draw_options_menu(now)

    if not popup_open and not reaper.ImGui_IsAnyItemActive(ctx) then
        handle_keys(info, now)
        forward_space()
        if not docked and reaper.ImGui_Shortcut(ctx, reaper.ImGui_Key_Escape()) then open = false end
    end
    return open
end

-- The main window; returns false when it should close
local function draw_main_window(now, _dt, info)
    local L = Theme.layout
    reaper.ImGui_SetNextWindowSize(ctx, L.win_meter.w, L.win_meter.h, reaper.ImGui_Cond_FirstUseEver())
    reaper.ImGui_SetNextWindowSizeConstraints(ctx, L.win_meter_min.w, L.win_meter_min.h, math.huge, math.huge)
    local flags = reaper.ImGui_WindowFlags_NoCollapse() | reaper.ImGui_WindowFlags_NoNavInputs()
        | reaper.ImGui_WindowFlags_NoTitleBar()   -- Theme.header is the title (and the close button when floating)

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

    local warmup_duration = 0.5
    local is_warming_up = (is_playing and (now - State.play_start_time < warmup_duration))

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
            local src = point_source(id, track, track_is_master)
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

    local open = draw_main_window(now, dt, track_info(track, track_is_master, shown, watched))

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
                if reaper.ImGui_Button(ctx, "Clear Log", -1, 30) then
                    State.clip_log = {}
                    State.clip_count = 0
                    State.last_clip_time = -100
                end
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

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Inactive Tab", VisualSettings.Tab_Inactive, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Inactive = c_new end

                    c_changed, c_new = reaper.ImGui_ColorEdit4(ctx, "Hovered Tab", VisualSettings.Tab_Hovered, reaper.ImGui_ColorEditFlags_NoInputs())
                    if c_changed then VisualSettings.Tab_Hovered = c_new end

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

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Layout")
                    reaper.ImGui_Separator(ctx)
                    _, State.column_gap = reaper.ImGui_SliderInt(ctx, "Column Gap (px)", State.column_gap, 0, 100)
                    DrawTooltip(ctx, "Space between the Left/Right meters and the Crest Factor column.")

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
                    DrawTooltip(ctx, "RC filter speed for the RMS calculation. Lower is slower.")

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

                    reaper.ImGui_Text(ctx, "R : Reset infinite and rolling meters.")
                    reaper.ImGui_Text(ctx, "C : Clear clip log and reset meters.")
                    reaper.ImGui_Text(ctx, "B : Toggle Stereo Balance visibility.")
                    reaper.ImGui_Text(ctx, "M : Switch Meter Scale Mode (Linear/Mixer).")
                    reaper.ImGui_Text(ctx, "L : Lock/Unlock current track.")

                    reaper.ImGui_Dummy(ctx, 0, 10)
                    reaper.ImGui_Text(ctx, "Mouse Shortcuts")
                    reaper.ImGui_Separator(ctx)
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
  Utils.init_toolbar_toggle()
  reaper.defer(loop)
end

-- Test switch (unset for users: nothing here runs). FANCY_METER_TEST: docs/superpowers/tests/track_meter_spec.lua
if FANCY_METER_TEST then   -- luacheck: ignore 113
  return { State = State, VisualSettings = VisualSettings, Theme = Theme, DEFAULTS = DEFAULTS, POINTS = POINTS,
           POINT_INFO = POINT_INFO, Logic = Logic, Engine = Engine, loop = loop }
end

main()