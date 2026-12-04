-- Theme tests. Run from the repo root: lua docs/superpowers/tests/theme_spec.lua
package.path = "_lib/?.lua;docs/superpowers/tests/?.lua;" .. package.path

local stub_lib = require("reaper_stub")

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

--- Fresh stub installed as the global `reaper`, fresh library.
local function load_theme(opts)
  local stub = stub_lib.new(opts)
  reaper = stub.reaper
  package.loaded.theme = nil
  local Theme = require("theme")
  return Theme, stub
end

local function all(calls, name)
  local out = {}
  for _, c in ipairs(calls) do
    if c[1] == name then out[#out + 1] = c end
  end
  return out
end

local function count(calls, name) return #all(calls, name) end
local function first(calls, name) return all(calls, name)[1] end
local function last(calls, name)
  local list = all(calls, name)
  return list[#list]
end

local function contains(list, value) -- luacheck: ignore 211 (used by later tasks)
  for _, v in ipairs(list) do
    if v == value then return true end
  end
  return false
end

local REAPERTIPS, LIGHT = stub_lib.REAPERTIPS, stub_lib.LIGHT
local WHITE, MIDGREY = stub_lib.WHITE, stub_lib.MIDGREY

--- WCAG 2.x relative luminance of 0xRRGGBBAA (alpha ignored), written independently of the library.
local function lum(c)
  local function ch(shift)
    local v = ((c >> shift) & 0xFF) / 255
    if v <= 0.03928 then return v / 12.92 end
    return ((v + 0.055) / 1.055) ^ 2.4
  end
  return 0.2126 * ch(24) + 0.7152 * ch(16) + 0.0722 * ch(8)
end

--- Alpha-composites fg over the opaque colour under; returns an opaque colour.
local function composite(fg, under)
  local a = (fg & 0xFF) / 255
  local out = 0
  for shift = 24, 8, -8 do
    local f, u = (fg >> shift) & 0xFF, (under >> shift) & 0xFF
    out = out | (math.floor(f * a + u * (1 - a) + 0.5) << shift)
  end
  return out | 0xFF
end

--- WCAG contrast of fg (alpha composited first) over the opaque colour bg.
local function contrast(fg, bg)
  local l1, l2 = lum(composite(fg, bg)), lum(bg)
  if l1 < l2 then l1, l2 = l2, l1 end
  return (l1 + 0.05) / (l2 + 0.05)
end

--- Colours pushed by Theme.push, keyed by enum name (last push wins).
local function pushed_colors(stub)
  local out = {}
  for _, c in ipairs(all(stub.calls, "ImGui_PushStyleColor")) do out[stub.enum_name(c[2])] = c[3] end
  return out
end

--- Style vars pushed by Theme.push, keyed by enum name; value is { a, b }.
local function pushed_vars(stub)
  local out = {}
  for _, c in ipairs(all(stub.calls, "ImGui_PushStyleVar")) do out[stub.enum_name(c[2])] = { c[3], c[4] } end
  return out
end

--- Recorded AddRectFilled calls: true when one fills with `colour`.
local function find_fill(fills, colour)
  for _, f in ipairs(fills) do
    if f.color == colour then return f end
  end
  return nil
end

local function has_fill(fills, colour) return find_fill(fills, colour) ~= nil end

--- Sum of the counts popped by the recorded calls named `name` (a pop without a count pops one).
local function popped(calls, name)
  local n = 0
  for _, c in ipairs(all(calls, name)) do n = n + (c[2] or 1) end
  return n
end

-------------------------------------------------------------------------------
-- Runner
-------------------------------------------------------------------------------

local failures, total = 0, 0

local function test(name, fn)
  total = total + 1
  local ok, err = xpcall(fn, debug.traceback)
  if ok then
    print("ok    " .. name)
  else
    failures = failures + 1
    print("FAIL  " .. name .. "\n" .. tostring(err))
  end
end

-------------------------------------------------------------------------------
-- Task 1: fonts
-------------------------------------------------------------------------------

test("fonts: new API loads the bundled files", function()
  local T, stub = load_theme({})                      -- CreateFontFromFile present
  local fonts = T.create_fonts(nil)
  local n = count(stub.calls, "ImGui_CreateFontFromFile")
  assert(n == 8, "8 fonts from file, got " .. n)
  assert(first(stub.calls, "ImGui_CreateFontFromFile")[2]:match("_lib[/\\]fonts[/\\]FiraSans%-Regular%.otf$"))
  assert(T.font_source == "file")
  for _, k in ipairs({ "default", "small", "medium", "large", "header", "default_bold", "medium_bold", "large_bold", "tooltip" }) do
    assert(fonts[k] ~= nil, k)
  end
  assert(T._font_sizes[fonts.default] == 13 and T._font_sizes[fonts.small] == 11 and T._font_sizes[fonts.header] == 18)
end)

test("fonts: missing file falls back to the family, no error", function()
  local T, stub = load_theme({})
  T.font_dir = "/nonexistent/"
  T.create_fonts(nil)
  assert(count(stub.calls, "ImGui_CreateFontFromFile") == 0)
  assert(first(stub.calls, "ImGui_CreateFont")[2] == "Fira Sans")
  assert(T.font_source == "family")
end)

test("fonts: file load failing falls back, no error", function()
  local T = load_theme({ fail = { "ImGui_CreateFontFromFile" } })
  local fonts = T.create_fonts(nil)
  assert(fonts.default ~= nil and T.font_source == "family")
end)

test("fonts: family failing falls back to sans-serif", function()
  local T, stub = load_theme({ fail = { "ImGui_CreateFontFromFile", "ImGui_CreateFont:Fira Sans" } })
  T.create_fonts(nil)
  assert(T.font_source == "system")
  assert(last(stub.calls, "ImGui_CreateFont")[2]:match("^sans%-serif"))
end)

test("fonts: old ReaImGui without CreateFontFromFile still works", function()
  local T, stub = load_theme({ missing = { "ImGui_CreateFontFromFile" } })
  local fonts = T.create_fonts(nil)
  assert(fonts.default ~= nil and fonts.default_bold ~= nil)
  local c = first(stub.calls, "ImGui_CreateFont")
  assert(c[3] == 13, "old API passes the size as the second argument")
end)

-------------------------------------------------------------------------------
-- Task 2: palette
-------------------------------------------------------------------------------

test("palette: curated values", function()
  local T = load_theme({ mode = "fancy" })
  local P = T.build_palette()
  local want = {
    bg = 0x323232FF, panel = 0x3E3E3EFF, card = 0x424242FF, text = 0xD9D9D9FF, accent = 0x46B9FEFF,
    accent2 = 0xA990F5FF, blue = 0xA990F5FF, green = 0x44CD8CFF, red = 0xE45E65FF, yellow = 0xFEC13AFF,
    border = 0x181818FF, outline = 0x181818FF, sep = 0x1D1D1DFF,
    btn = 0x454545FF, btn_h = 0x585858FF, btn_a = 0x2E2E2EFF, btn_on = 0x46B9FEFF,
    well = 0x2A2A2AFF, thumb = 0xC2C2C2FF, thumb_a = 0xD9D9D9FF,
    tab = 0x383838FF, tab_h = 0x4D4D4DFF, tab_sel = 0x585858FF, hover = 0x4D4D4DFF, title = 0x2D2D2DFF,
    scroll = 0xFFFFFF2B, scroll_h = 0xFFFFFF42, scroll_a = 0xFFFFFF59,
  }
  for k, v in pairs(want) do assert(P[k] == v, string.format("%s: want %08X got %08X", k, v, P[k] or 0)) end
  assert(P.select == T.with_alpha(P.accent, 0.25))
end)

test("palette: every pre-existing field is still there", function()
  local P = load_theme({ mode = "fancy" }).build_palette()
  for _, k in ipairs({ "bg", "panel", "card", "text", "text_dim", "accent", "accent_h", "accent_d", "accent_e",
    "accent_l", "accent_press", "accent2", "accent2_h", "accent2_d", "accent2_e", "accent2_l", "blue", "blue_h",
    "blue_d", "blue_e", "blue_l", "green", "green_h", "green_d", "green_l", "red", "red_h", "red_d", "red_l",
    "yellow", "yellow_l", "border", "sep", "dim_bg", "table_row", "table_row_alt", "slider_grab_active", "canvas" }) do
    assert(P[k] ~= nil, k)
  end
end)

local function contrast_rules(P)
  for _, s in ipairs({ P.bg, P.panel, P.card, P.btn, P.well }) do
    assert(contrast(P.text, s) >= 4.5, "text")
    assert(contrast(P.text_dim, s) >= 4.5, "text_dim")
  end
  -- text (not text_dim) on the hover, pressed and tab faces
  for _, k in ipairs({ "btn_h", "btn_a", "tab", "tab_h", "tab_sel", "hover" }) do
    local r = contrast(P.text, P[k])
    assert(r >= 4.5, string.format("text on %s: %.2f", k, r))
  end
  assert(contrast(P.on_text, P.btn_on) >= 4.5, "on_text on btn_on")
  assert(contrast(P.btn_on, P.btn) >= 3.0, "on vs off face")
  assert(contrast(P.thumb, P.well) >= 3.0, "thumb on well")
  assert(contrast(P.accent, P.well) >= 3.0, "check mark on well")
  for _, s in ipairs({ P.bg, P.panel, P.card }) do
    assert(contrast(P.text, composite(P.select, s)) >= 4.5, "text on selected row")
    assert(contrast(P.accent, s) >= 3.0, "selection bar")
  end
end

test("palette: contrast rules, curated", function() contrast_rules(load_theme({ mode = "fancy" }).build_palette()) end)
test("palette: contrast rules, Match Theme on Reapertips", function()
  contrast_rules(load_theme({ mode = "match", theme = REAPERTIPS }).build_palette()) end)
test("palette: Match tab faces keep their order when the selected tab's step is capped", function()
  for _, fx in ipairs({ REAPERTIPS, {} }) do
    local P = load_theme({ mode = "match", theme = fx }).build_palette()
    assert(lum(P.bg) < lum(P.tab) and lum(P.tab) < lum(P.tab_h) and lum(P.tab_h) < lum(P.tab_sel), "bg < tab < tab_h < tab_sel")
  end
end)
test("palette: contrast rules, Match Theme on a light theme", function()
  contrast_rules(load_theme({ mode = "match", theme = LIGHT }).build_palette()) end)
test("palette: contrast rules, Match Theme on a white theme; the outline stays visible on the well", function()
  local P = load_theme({ mode = "match", theme = WHITE }).build_palette()
  contrast_rules(P)
  assert(P.outline ~= P.well, "outline differs from the well")
  assert(contrast(P.outline, P.well) >= 1.2, string.format("outline on well %.2f", contrast(P.outline, P.well)))
end)
test("palette: Match accent is fitted to 3:1 on a mid-grey theme; an overridden accent is not", function()
  local P = load_theme({ mode = "match", theme = MIDGREY }).build_palette()
  for _, k in ipairs({ "bg", "panel", "card", "well" }) do
    local r = contrast(P.accent, P[k])
    assert(r >= 3.0, string.format("accent on %s: %.2f", k, r))
  end
  local O = load_theme({ mode = "match", theme = MIDGREY }).build_palette({ accent = 0x7A7A90FF })
  assert(O.accent == 0x7A7A90FF, "overrides.accent wins unfitted")
end)

test("palette: curated mode ignores the REAPER theme", function()
  local a = load_theme({ mode = "fancy", theme = LIGHT }).build_palette()
  assert(a.bg == 0x323232FF and a.btn == 0x454545FF)
end)

test("palette: overrides win for old and new fields", function()
  local P = load_theme({ mode = "fancy" }).build_palette({ accent = 0xFF0000FF, btn = 0x111111FF, well = 0x222222FF })
  assert(P.accent == 0xFF0000FF and P.btn == 0x111111FF and P.well == 0x222222FF)
  assert(P.btn_on == 0xFF0000FF, "btn_on follows an overridden accent")
end)

test("palette: Match outline is bg darkened, unfitted; border stays fitted", function()
  local P = load_theme({ mode = "match", theme = REAPERTIPS }).build_palette()
  assert(P.outline ~= P.border and lum(P.outline) < lum(P.bg), "darker than bg on a dark theme")
  assert(contrast(P.border, P.bg) >= 3.0, "border still fitted")
  local L = load_theme({ mode = "match", theme = LIGHT }).build_palette()
  assert(lum(L.outline) < lum(L.bg), "darker than bg on a light theme too")
  local O = load_theme({ mode = "match", theme = REAPERTIPS }).build_palette({ outline = 0x123456FF })
  assert(O.outline == 0x123456FF)
  local C = load_theme({ mode = "fancy" }).build_palette()
  assert(C.outline == 0x181818FF and C.border == 0x181818FF)
end)

test("palette: Match text is the stronger of the two theme text colours", function()
  for _, fx in ipairs({ REAPERTIPS, LIGHT }) do
    local P = load_theme({ mode = "match", theme = fx }).build_palette()
    assert(P.text ~= P.text_dim and contrast(P.text, P.bg) > contrast(P.text_dim, P.bg))
  end
end)

-------------------------------------------------------------------------------
-- Task 3: layout tokens and style stack
-------------------------------------------------------------------------------

test("push: counts match what was pushed, and pop balances", function()
  local T, stub = load_theme({ mode = "fancy" })
  local nc, nv = T.push("ctx", T.build_palette())
  assert(nc == count(stub.calls, "ImGui_PushStyleColor") and nv == count(stub.calls, "ImGui_PushStyleVar"))
  T.pop("ctx") -- no counts: defaults must match
  assert(last(stub.calls, "ImGui_PopStyleColor")[2] == nc and last(stub.calls, "ImGui_PopStyleVar")[2] == nv)
  T.pop("ctx", 3, 2) -- explicit counts win
  assert(last(stub.calls, "ImGui_PopStyleColor")[2] == 3 and last(stub.calls, "ImGui_PopStyleVar")[2] == 2)
end)

test("push: role mapping", function()
  local T, stub = load_theme({ mode = "fancy" })
  local P = T.build_palette(); T.push("ctx", P)
  local col = pushed_colors(stub)
  local want = {
    Button = P.btn, ButtonHovered = P.btn_h, ButtonActive = P.btn_a,
    FrameBg = P.well, FrameBgHovered = P.well_h, FrameBgActive = P.well_a,
    SliderGrab = P.thumb, SliderGrabActive = P.thumb_a, CheckMark = P.accent,
    Header = P.select, HeaderHovered = P.hover,
    Tab = P.tab, TabHovered = P.tab_h, TabSelected = P.tab_sel, TabSelectedOverline = P.accent,
    TabDimmed = P.tab, TabDimmedSelected = P.tab_sel,
    ScrollbarGrab = P.scroll, ScrollbarGrabHovered = P.scroll_h, ScrollbarGrabActive = P.scroll_a,
    Separator = P.sep, SeparatorHovered = P.accent_h, SeparatorActive = P.accent,
    TitleBg = P.title, TitleBgActive = P.title, PopupBg = P.panel, Border = P.outline,
    WindowBg = P.bg, Text = P.text, TextDisabled = P.text_dim,
    TableHeaderBg = P.card, TableBorderStrong = P.sep, TableBorderLight = P.sep, TableRowBg = P.bg,
  }
  for k, v in pairs(want) do assert(col["ImGui_Col_" .. k] == v, k) end
  assert(col.ImGui_Col_ScrollbarBg & 0xFF == 0, "scrollbar track is transparent")
  assert(col.ImGui_Col_HeaderActive >> 8 == P.select >> 8 and (col.ImGui_Col_HeaderActive & 0xFF) > (P.select & 0xFF),
    "HeaderActive is select, stronger")
  assert(col.ImGui_Col_TableRowBgAlt ~= P.bg and col.ImGui_Col_TableRowBgAlt == T.lighten(P.bg, 0.03))
end)

test("push: style vars", function()
  local T, stub = load_theme({ mode = "fancy" })
  T.push("ctx", T.build_palette())
  local v = pushed_vars(stub)
  assert(v.ImGui_StyleVar_FrameRounding[1] == 2 and v.ImGui_StyleVar_GrabRounding[1] == 2 and v.ImGui_StyleVar_WindowRounding[1] == 2)
  assert(v.ImGui_StyleVar_ItemSpacing[1] == 4 and v.ImGui_StyleVar_ItemSpacing[2] == 4)
  assert(v.ImGui_StyleVar_WindowPadding[1] == 8 and v.ImGui_StyleVar_WindowPadding[2] == 8)
  assert(v.ImGui_StyleVar_FramePadding[1] == 8 and v.ImGui_StyleVar_FramePadding[2] == 4)
  assert(v.ImGui_StyleVar_FrameBorderSize[1] == 1)
end)

test("push: an older ReaImGui without the Tab colours still balances", function()
  local T, stub = load_theme({ mode = "fancy", missing = { "ImGui_Col_TabSelected", "ImGui_Col_TabSelectedOverline",
    "ImGui_Col_TabDimmed", "ImGui_Col_TabDimmedSelected" } })
  local nc = T.push("ctx", T.build_palette())
  assert(nc == count(stub.calls, "ImGui_PushStyleColor"))
  assert(pushed_colors(stub).ImGui_Col_TabSelected == nil and pushed_colors(stub).ImGui_Col_Tab ~= nil)
  T.pop("ctx"); assert(last(stub.calls, "ImGui_PopStyleColor")[2] == nc)
end)

test("layout: scale unchanged, rounding 2", function()
  local L = load_theme({}).layout
  assert(L.xs == 2 and L.sm == 4 and L.md == 8 and L.lg == 12 and L.xl == 16 and L.xxl == 24 and L.xxxl == 32)
  assert(L.rounding == 2 and L.border == 1)
  assert(L.btn_sm.h == 15 and L.btn_default.h == 21 and L.btn_lg.h == 22)
end)


-------------------------------------------------------------------------------
-- Task 4: library widgets
-------------------------------------------------------------------------------

test("toggle_button: on is solid, off is a plain button", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.toggle_button("ctx", "id", "Label", true)
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_Button == P.btn_on and c.ImGui_Col_Text == P.on_text)
  assert(c.ImGui_Col_ButtonHovered == T.lighten(P.btn_on, 0.12) and c.ImGui_Col_ButtonActive == T.darken(P.btn_on, 0.12))
  stub.calls = {}; T.toggle_button("ctx", "id", "Label", false)
  c = pushed_colors(stub)
  assert(c.ImGui_Col_Button == P.btn and c.ImGui_Col_ButtonHovered == P.btn_h and c.ImGui_Col_Text == P.text)
  assert(c.ImGui_Col_ButtonActive == P.btn_a)
end)

test("toggle_button: a script's colours win", function()
  local T, stub = load_theme({ mode = "fancy" })
  T.toggle_button("ctx", "id", "L", true, { active_bg = 0x112233FF, active_text = 0xEEEEEEFF })
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_Button == 0x112233FF and c.ImGui_Col_Text == 0xEEEEEEFF)
  stub.calls = {}; T.toggle_button("ctx", "id", "L", true, { active_bg = 0xFEC13AFF })
  c = pushed_colors(stub)
  assert(c.ImGui_Col_Button == 0xFEC13AFF and contrast(c.ImGui_Col_Text, 0xFEC13AFF) >= 4.5, "fitted label")
end)

test("badge: default is a quiet tag; a coloured badge is solid with a readable label", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.badge("ctx", "Lead Vox")
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_Button == P.well and c.ImGui_Col_Text == P.text)
  for _, col in ipairs({ P.green, P.red, P.yellow, P.accent, P.accent2, P.text_dim }) do
    stub.calls = {}; T.badge("ctx", "x", { color = col })
    c = pushed_colors(stub)
    assert(c.ImGui_Col_Button == col, "solid fill")
    assert(contrast(c.ImGui_Col_Text, col) >= 4.5, "label readable")
  end
  stub.calls = {}; T.badge("ctx", "x", { color = P.green, bg = 0x101010FF, text_color = 0xFAFAFAFF })
  c = pushed_colors(stub); assert(c.ImGui_Col_Button == 0x101010FF and c.ImGui_Col_Text == 0xFAFAFAFF)
end)

test("badge: colour plus bg from a script keeps a readable label; interactive hover follows the fill", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  for _, pair in ipairs({ { P.green_l, P.green_d }, { P.red_l, P.red_d }, { P.accent_l, P.accent_d },
                          { P.yellow, T.with_alpha(P.yellow, 0.22) }, { P.red, T.with_alpha(P.red, 0.2) } }) do
    stub.calls = {}; T.badge("ctx", "x", { color = pair[1], bg = pair[2] })
    local c = pushed_colors(stub)
    assert(c.ImGui_Col_Button == pair[2], "bg wins")
    assert(contrast(c.ImGui_Col_Text, composite(pair[2], P.bg)) >= 4.5, "label readable on the bg")
  end
  stub.calls = {}; T.badge("ctx", "x", { color = P.green, interactive = true })
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_ButtonHovered == T.lighten(P.green, 0.12) and c.ImGui_Col_ButtonActive == T.darken(P.green, 0.12))
end)

test("label_on: P.text when it reads, else the better of dark and white, fitted", function()
  local T = load_theme({ mode = "fancy" }); local P = T.get_palette()
  assert(T.label_on(P.well) == P.text and T.label_on(P.btn) == P.text)
  assert(T.label_on(P.accent) == 0x0F2B3BFF)
  assert(T.label_on(0x2E51DEFF) == 0xFFFFFFFF)
  assert(contrast(T.label_on(P.red), P.red) >= 4.5)
end)

test("selectable: selected row is the tint plus a 2 px accent bar", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.selectable("ctx", "Row", true)
  local fills = all(stub.calls, "ImGui_DrawList_AddRectFilled")
  assert(has_fill(fills, P.select), "tint")
  local bar = find_fill(fills, P.accent); assert(bar and (bar.x2 - bar.x1) == 2, "bar")
  assert(bar.x1 == 0 and bar.y1 == 0 and bar.y2 == 20, "bar spans the row at its left edge")
  assert(last(stub.calls, "ImGui_DrawList_AddText").color == P.text)
  stub.calls = {}; T.selectable("ctx", "Row", false)
  assert(count(stub.calls, "ImGui_DrawList_AddRectFilled") == 0, "nothing at rest")
  stub.calls = {}; T.selectable("ctx", "Row", true, nil, nil, nil, { bg_sel = 0x123456FF, text_col = 0xABCDEFFF })
  fills = all(stub.calls, "ImGui_DrawList_AddRectFilled")
  assert(has_fill(fills, 0x123456FF) and last(stub.calls, "ImGui_DrawList_AddText").color == 0xABCDEFFF)
end)

test("selectable: hover fill", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  stub.reaper.ImGui_IsItemHovered = function() return true end
  T.selectable("ctx", "Row", false)
  assert(has_fill(all(stub.calls, "ImGui_DrawList_AddRectFilled"), P.hover))
end)

test("icon_btn: transparent at rest", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.icon_btn("ctx", "##x", T.icons.close)
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_Button & 0xFF == 0 and c.ImGui_Col_ButtonHovered == P.btn_h and c.ImGui_Col_ButtonActive == P.btn_a)
end)

test("icon_btn_colored and progress_bar defaults", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.icon_btn_colored("ctx", "##y", T.icons.plus)
  local c = pushed_colors(stub); assert(c.ImGui_Col_Button == P.btn and c.ImGui_Col_ButtonHovered == P.btn_h)
  stub.calls = {}; T.progress_bar("ctx", 0.5)
  local fills = all(stub.calls, "ImGui_DrawList_AddRectFilled")
  assert(has_fill(fills, P.well) and has_fill(fills, P.accent))
  assert(first(stub.calls, "ImGui_DrawList_AddRect").color == P.outline)
end)

test("combo: the preview is a button face", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.combo("ctx", "##c", { "A", "B" }, 1)
  -- The theme paints the face itself (before BeginCombo, so it stays while the list is open), from the btn colours
  -- pushed for it; ImGui's own frame colours are cleared around BeginCombo
  local face = first(stub.calls, "ImGui_DrawList_AddRectFilled")
  assert(face and face.color == P.btn, "the face is palette.btn")
  local pushes = all(stub.calls, "ImGui_PushStyleColor")
  assert(stub.enum_name(pushes[1][2]) == "ImGui_Col_FrameBg" and pushes[1][3] == P.btn)
  assert(stub.enum_name(pushes[2][2]) == "ImGui_Col_FrameBgHovered" and pushes[2][3] == P.btn_h)
end)

test("section_divider, collapsing_header, tooltip, brand_icon, header colours", function()
  local T, stub = load_theme({ mode = "fancy" }); local P = T.get_palette()
  T.section_divider("ctx", "Section")
  assert(pushed_colors(stub).ImGui_Col_Separator == P.sep)
  stub.calls = {}; T.collapsing_header("ctx", "Head")
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_Header == P.btn and c.ImGui_Col_HeaderHovered == P.btn_h and c.ImGui_Col_HeaderActive == P.btn_a)
  stub.calls = {}; T.tooltip("ctx", "Tip")
  c = pushed_colors(stub)
  assert(c.ImGui_Col_PopupBg == P.panel and c.ImGui_Col_Border == P.outline)
  stub.calls = {}; T.brand_icon("ctx", 24)
  assert(first(stub.calls, "ImGui_DrawList_AddRectFilled").color == P.well)
  assert(first(stub.calls, "ImGui_DrawList_AddRect").color == P.outline)
  stub.calls = {}; T.header("ctx", { title = "T", icon_fn = false })
  local fills = all(stub.calls, "ImGui_DrawList_AddRectFilled")
  local strip, line = find_fill(fills, P.title), find_fill(fills, P.sep)
  assert(strip and line and line.y2 - line.y1 == 1 and line.y1 == strip.y2, "title strip with a hairline under it")
  local fonts = T.create_fonts(nil)
  stub.calls = {}; T.header("ctx", { title = "T", icon_fn = false, fancy_prefix = false, fonts = fonts })
  assert(first(stub.calls, "ImGui_PushFont")[2] == fonts.default_bold, "title in the bold font")
end)

test("settings label", function()
  assert(load_theme({}).mode_labels[1] == "Fancy" and load_theme({}).mode_labels[2] == "Match Theme")
end)

test("widgets: every push has its pop, on every path", function()
  local function run(fn, hovered)
    local T, stub = load_theme({ mode = "fancy" })
    local fonts = T.create_fonts(nil)
    local r = stub.reaper
    for _, n in ipairs({ "ImGui_BeginCombo", "ImGui_BeginTooltip", "ImGui_IsItemHovered", "ImGui_IsPopupOpen",
                         "ImGui_CollapsingHeader" }) do
      r[n] = function() return hovered end
    end
    stub.calls = {}
    fn(T, fonts)
    local tag = hovered and " (hovered/open)" or " (at rest)"
    assert(count(stub.calls, "ImGui_PushStyleColor") == popped(stub.calls, "ImGui_PopStyleColor"), "colours" .. tag)
    assert(count(stub.calls, "ImGui_PushStyleVar") == popped(stub.calls, "ImGui_PopStyleVar"), "vars" .. tag)
    assert(count(stub.calls, "ImGui_PushFont") == count(stub.calls, "ImGui_PopFont"), "fonts" .. tag)
    assert(count(stub.calls, "ImGui_DrawList_PushClipRect") == count(stub.calls, "ImGui_DrawList_PopClipRect"),
      "clip rects" .. tag)
  end
  local cases = {
    function(T, f) T.toggle_button("ctx", "a", "A", true, { preset = "small", fonts = f, rounding = 3, tooltip = "t" }) end,
    function(T, f) T.toggle_button("ctx", "a", "A", false, { preset = "large", fonts = f, pad_x = 2 }) end,
    function(T, f) T.badge("ctx", "B", { preset = "small", fonts = f, rounding = 3, interactive = true, tooltip = "t" }) end,
    function(T) T.badge("ctx", "B", { color = 0xE45E65FF }) end,
    function(T) T.selectable("ctx", "a very long label that does not fit##s", true) end,
    function(T) T.icon_btn("ctx", "x", T.icons.close, { tooltip = "t" }) end,
    function(T) T.icon_btn_colored("ctx", "y", T.icons.plus, { tooltip = "t" }) end,
    function(T, f) T.progress_bar("ctx", 0.5, { preset = "small", fonts = f, overlay = "50%", tooltip = "t" }) end,
    function(T) T.combo("ctx", "##c", { "A", "B" }, 1, { disabled = true, tooltip = "t" }) end,
    function(T) T.multi_combo("ctx", "##m", { "A", "B" }, { true }, { tooltip = "t" }) end,
    function(T) T.section_divider("ctx", "S", { tooltip = "t" }) end,
    function(T) T.collapsing_header("ctx", "H##h", { close_id = "c", close_tooltip = "t" }) end,
    function(T) T.tooltip("ctx", "t") end,
    function(T) T.brand_icon("ctx", 24) end,
    function(T) T.settings_widget("ctx") end,
    function(T, f) T.header("ctx", { title = "T", subtitle = "S", fonts = f, show_settings = true, show_close = true }) end,
    function(T, f) T.header("ctx", { title = "T", fonts = f, show_separator = false, icon_fn = T.icons.gear }) end,
  }
  for i, fn in ipairs(cases) do
    for _, hovered in ipairs({ false, true }) do
      local ok, err = pcall(run, fn, hovered)
      if not ok then error("case " .. i .. ": " .. tostring(err), 0) end
    end
  end
end)

-------------------------------------------------------------------------------
-- Task 4, fix round 1: hover / pressed states keep labels and icons readable in every palette
-------------------------------------------------------------------------------

local PALETTES = {
  { "fancy", { mode = "fancy" } },
  { "match reapertips", { mode = "match", theme = REAPERTIPS } },
  { "match light", { mode = "match", theme = LIGHT } },
}

test("states: labels stay 4.5:1 on rest, hover and pressed fills, all palettes", function()
  for _, pal in ipairs(PALETTES) do
    local T, stub = load_theme(pal[2]); local P = T.get_palette()
    local cases = {
      { "toggle on", function() T.toggle_button("ctx", "id", "L", true) end },
      { "toggle off", function() T.toggle_button("ctx", "id", "L", false) end },
      { "toggle off, own bg", function() T.toggle_button("ctx", "id", "L", false, { inactive_bg = P.green }) end },
      { "badge interactive", function() T.badge("ctx", "x", { interactive = true }) end },
    }
    for _, k in ipairs({ "green", "red", "yellow", "accent", "accent2" }) do
      cases[#cases + 1] = { "badge " .. k, function() T.badge("ctx", "x", { color = P[k], interactive = true }) end }
    end
    for _, case in ipairs(cases) do
      stub.calls = {}; case[2]()
      local c = pushed_colors(stub)
      local tag = pal[1] .. ", " .. case[1]
      for _, state in ipairs({ "ImGui_Col_Button", "ImGui_Col_ButtonHovered", "ImGui_Col_ButtonActive" }) do
        local fill = composite(c[state], P.bg)
        local r = contrast(c.ImGui_Col_Text, fill)
        assert(r >= 4.5, string.format("%s: %s %.2f", tag, state, r))
      end
      assert(c.ImGui_Col_ButtonHovered ~= c.ImGui_Col_Button, tag .. ": hover differs from rest")
      assert(c.ImGui_Col_ButtonActive ~= c.ImGui_Col_Button, tag .. ": pressed differs from rest")
    end
  end
end)

test("states: icons stay 3:1 at rest, hovered and pressed, all palettes", function()
  for _, pal in ipairs(PALETTES) do
    for _, which in ipairs({ "text", "text_dim" }) do
      for _, state in ipairs({ "rest", "hover", "active" }) do
        local T, stub = load_theme(pal[2]); local P = T.get_palette()
        local seen
        local function icon(_, _, _, _, col) seen = col end
        stub.reaper.ImGui_IsItemHovered = function() return state ~= "rest" end
        stub.reaper.ImGui_IsItemActive = function() return state == "active" end
        stub.calls = {}
        T.icon_btn("ctx", "##i", icon, which == "text_dim" and { color = P.text_dim } or nil)
        local c = pushed_colors(stub)
        local face = state == "rest" and P.bg
          or composite(state == "hover" and c.ImGui_Col_ButtonHovered or c.ImGui_Col_ButtonActive, P.bg)
        local r = contrast(seen, face)
        assert(r >= 3.0, string.format("%s, icon_btn %s %s: %.2f", pal[1], which, state, r))
        if state == "hover" and which == "text" then
          local dark_ui = contrast(P.text, 0x000000FF) > contrast(P.text, 0xFFFFFFFF)
          assert(dark_ui == (contrast(seen, 0x000000FF) >= contrast(P.text, 0x000000FF)),
            pal[1] .. ": hover brightening moves toward the text colour's extreme")
        end
        if which == "text" then
          stub.calls = {}; seen = nil
          T.icon_btn_colored("ctx", "##c", icon)
          c = pushed_colors(stub)
          local key = state == "rest" and "ImGui_Col_Button" or state == "hover" and "ImGui_Col_ButtonHovered"
            or "ImGui_Col_ButtonActive"
          r = contrast(seen, composite(c[key], P.bg))
          assert(r >= 3.0, string.format("%s, icon_btn_colored %s: %.2f", pal[1], state, r))
        end
      end
    end
  end
end)

test("icon_btn: an explicit hover colour is fitted to 3:1 on the hover and pressed faces, all palettes", function()
  for _, pal in ipairs(PALETTES) do
    for _, state in ipairs({ "hover", "active" }) do
      local T, stub = load_theme(pal[2]); local P = T.get_palette()
      local seen
      stub.reaper.ImGui_IsItemHovered = function() return true end
      stub.reaper.ImGui_IsItemActive = function() return state == "active" end
      T.icon_btn("ctx", "##rm", function(_, _, _, _, col) seen = col end, { color = P.text_dim, hover_color = P.red })
      local c = pushed_colors(stub)
      local face = composite(state == "hover" and c.ImGui_Col_ButtonHovered or c.ImGui_Col_ButtonActive, P.bg)
      local r = contrast(seen, face)
      assert(r >= 3.0, string.format("%s, %s: %.2f", pal[1], state, r))
    end
  end
end)

test("icon_btn: an id without ## still gives ImGui_Button a hidden label", function()
  local T, stub = load_theme({ mode = "fancy" })
  T.icon_btn("ctx", "remove", T.icons.close)
  local b = first(stub.calls, "ImGui_Button")
  assert(b and b[2]:sub(1, 2) == "##", "label starts with ##: " .. tostring(b and b[2]))
end)

test("cache: a second identical call pushes the same colours; a mode switch is never served stale", function()
  local T, stub = load_theme({ mode = "fancy", theme = LIGHT })
  local function run()
    stub.calls = {}; T.toggle_button("ctx", "id", "L", true)
    local a = pushed_colors(stub)
    stub.calls = {}; T.badge("ctx", "x", { color = T.get_palette().green, interactive = true })
    return a, pushed_colors(stub)
  end
  local t1, b1 = run()
  local t2, b2 = run()
  for _, k in ipairs({ "ImGui_Col_Button", "ImGui_Col_ButtonHovered", "ImGui_Col_ButtonActive", "ImGui_Col_Text" }) do
    assert(t1[k] == t2[k] and b1[k] == b2[k], "same colours on the second call: " .. k)
  end
  T.set_mode("match")
  local t3, b3 = run()
  local F, fresh = load_theme({ mode = "match", theme = LIGHT }) -- a fresh library in the new mode
  local function run_fresh()
    fresh.calls = {}; F.toggle_button("ctx", "id", "L", true)
    local a = pushed_colors(fresh)
    fresh.calls = {}; F.badge("ctx", "x", { color = F.get_palette().green, interactive = true })
    return a, pushed_colors(fresh)
  end
  local t4, b4 = run_fresh()
  assert(t3.ImGui_Col_Button ~= t1.ImGui_Col_Button, "the on face follows the new palette")
  for _, k in ipairs({ "ImGui_Col_Button", "ImGui_Col_ButtonHovered", "ImGui_Col_ButtonActive", "ImGui_Col_Text" }) do
    assert(t3[k] == t4[k] and b3[k] == b4[k], "after set_mode, as a fresh library: " .. k)
  end
end)

test("header: the title strip stays inside the window border and follows the real padding and spacing", function()
  local T, stub = load_theme({ mode = "fancy", style_vars = { ImGui_StyleVar_WindowPadding = { 12, 12 },
    ImGui_StyleVar_ItemSpacing = { 4, 6 } } })
  local P = T.get_palette()
  stub.reaper.ImGui_GetCursorScreenPos = function() return 12, 12 end   -- first item of a window without a title bar
  T.header("ctx", { title = "T", icon_fn = false, height = 24 })
  local strip = find_fill(all(stub.calls, "ImGui_DrawList_AddRectFilled"), P.title)
  assert(strip.x1 == 1 and strip.y1 == 1, string.format("inset by the border: %s, %s", strip.x1, strip.y1))
  assert(strip.x2 <= 399, "right edge inside the border: " .. strip.x2)
  assert(strip.y2 == 12 + 24 + 6, "down to the item spacing under the row: " .. strip.y2)
  assert(strip[8] == T.layout.rounding and stub.enum_name(strip[9]) == "ImGui_DrawFlags_RoundCornersTop", "rounded top corners")
  local T2, stub2 = load_theme({ mode = "fancy", style_vars = { ImGui_StyleVar_WindowBorderSize = { 0, 0 },
    ImGui_StyleVar_WindowRounding = { 0, 0 } } })
  stub2.reaper.ImGui_GetCursorScreenPos = function() return 8, 8 end
  T2.header("ctx", { title = "T", icon_fn = false })
  local s2 = find_fill(all(stub2.calls, "ImGui_DrawList_AddRectFilled"), T2.get_palette().title)
  assert(s2.x1 == 0 and s2.y1 == 0 and (s2[8] or 0) == 0, "no border, no rounding: edge to edge, square")
end)

test("states: a caller's own hover and pressed colours are pushed unchanged", function()
  local T, stub = load_theme({ mode = "match", theme = LIGHT })
  T.toggle_button("ctx", "id", "L", true, { active_hover = 0x010203FF, active_active = 0x040506FF })
  local c = pushed_colors(stub)
  assert(c.ImGui_Col_ButtonHovered == 0x010203FF and c.ImGui_Col_ButtonActive == 0x040506FF)
  stub.calls = {}; T.badge("ctx", "x", { interactive = true, bg_hover = 0x070809FF, bg_active = 0x0A0B0CFF })
  c = pushed_colors(stub)
  assert(c.ImGui_Col_ButtonHovered == 0x070809FF and c.ImGui_Col_ButtonActive == 0x0A0B0CFF)
  stub.calls = {}; T.icon_btn_colored("ctx", "##c", function() end, { bg_hover = 0x0D0E0FFF })
  assert(pushed_colors(stub).ImGui_Col_ButtonHovered == 0x0D0E0FFF)
end)

-------------------------------------------------------------------------------
-- Task 6: canvas palette
-------------------------------------------------------------------------------

-- The sorted keys of P.canvas before this plan (taken from HEAD before Task 6 edited anything), plus span_edge and
-- span_fill (the setting highlights of Pitch Correct, 2026-11-19)
local CANVAS_KEYS = {
  "anchor", "bypass_border", "bypass_title", "grid", "grid_dim", "grid_plain", "grid_plain_black", "grid_tonic",
  "gutter_bg", "gutter_bg_dim", "gutter_strip", "gutter_text", "gutter_text_dim", "gutter_text_tonic", "handle", "handle_drag",
  "handle_hover", "key_black", "key_dim_black", "key_dim_white", "key_outline", "key_plain_black", "key_text_black",
  "key_text_dim_black", "key_text_dim_white", "key_text_plain_black", "key_text_plain_white", "key_text_tonic_black",
  "key_text_tonic_white", "key_text_white", "key_tonic_black", "key_tonic_strip", "key_tonic_white", "key_white",
  "marker_split", "marker_split_text", "marquee_border", "marquee_fill", "marquee_text", "note_border",
  "note_bypassed", "note_bypassed_border", "note_edit_mark", "note_edited", "note_edited_border", "note_fill",
  "note_label", "note_label_edited", "note_label_selected", "note_selected", "note_selected_border",
  "note_selected_edited", "note_wave", "overview_bg", "overview_note", "pill_bg", "pill_text", "playhead", "preview",
  "row", "row_black", "row_dim", "row_dim_black", "row_plain", "row_plain_black", "row_tint", "row_tonic",
  "row_tonic_tint", "ruler_bg", "scrim", "span_edge", "span_fill", "spot", "trace", "trend", "vibrato", "view_border", "view_fill", "view_grip",
  "zone_divider", "zone_drift", "zone_shift",
  -- one colour per parameter of Pitch Correct (2026-11-23)
  "param_tighten", "param_strength", "param_tolerance", "param_slide_in",
  -- added by later releases, list brought up to date on 2026-11-29 (QA baseline): the trace's two dimmer steps
  -- (v2.14.0, aa76959), the time ruler (v2.18.0, 269b358), the note readout (4a8b367), Separation (v2.37.0, d741dc9)
  "trace_far", "trace_note", "ruler_edge", "ruler_text", "ruler_tick",
  "readout_cents_in", "readout_cents_off", "readout_name", "readout_name_dim", "readout_name_tonic", "param_separation",
  -- the Pitch Envelope layer (2026-12-03): the item's pitch envelope and the lane's zero line
  "envelope", "envelope_zero",
}

local CANVAS_PALETTES = { { mode = "fancy" }, { mode = "match", theme = REAPERTIPS }, { mode = "match", theme = LIGHT } }

test("canvas: key set unchanged, both modes", function()
  assert(#CANVAS_KEYS == 99)
  for _, o in ipairs(CANVAS_PALETTES) do
    local C = load_theme(o).build_palette().canvas
    for _, k in ipairs(CANVAS_KEYS) do assert(C[k] ~= nil, k) end
    for k in pairs(C) do assert(contains(CANVAS_KEYS, k), "new key " .. k) end
  end
end)

test("canvas: curated values", function()
  local P = load_theme({ mode = "fancy" }).build_palette(); local C = P.canvas
  assert(C.row == 0x2E2E2EFF and C.row_black == 0x2B2B2BFF and C.row_tonic == 0x2E2E2EFF)
  assert(C.row_dim == 0x282828FF and C.row_dim_black == 0x262626FF)
  assert(C.row_plain == 0x2E2E2EFF and C.row_plain_black == 0x2A2A2AFF)
  assert(C.grid_dim == 0x1D1D1DFF and C.grid_plain == 0x1D1D1DFF and C.grid_plain_black == 0x1D1D1DFF)
  assert(C.gutter_bg == 0x333333FF and C.overview_bg == P.inset)   -- P.inset since v2.14.0 (aa76959); it was P.well
  assert(C.note_border == P.accent and C.note_edited_border == P.green and C.note_selected_border == 0xEDEDEDFF)
  assert(C.marker_split & 0xFFFFFF00 == P.accent2 & 0xFFFFFF00, "split markers follow the secondary accent")
end)

test("canvas: contrast, all three palettes", function()
  for _, o in ipairs(CANVAS_PALETTES) do
    local C = load_theme(o).build_palette().canvas
    local tag = (o.theme == LIGHT and "match light") or (o.theme and "match reapertips") or "fancy"
    local function check(r, need, what)
      assert(r >= need, string.format("%s: %s %.2f", tag, what, r))
    end
    local rows = { C.row, C.row_black, C.row_tonic, C.row_dim, C.row_dim_black, C.row_plain, C.row_plain_black }
    for _, r in ipairs(rows) do
      check(contrast(C.note_border, r), 3.0, "note border")
      check(contrast(C.note_edited_border, r), 3.0, "edited note border")
      check(contrast(C.note_selected_border, r), 3.0, "selection border")
      check(contrast(C.note_label, composite(C.note_fill, r)), 4.5, "label on untouched note")
      check(contrast(C.note_label_edited, composite(C.note_edited, r)), 4.5, "label on edited note")
      check(contrast(C.note_label_selected, composite(C.note_selected, r)), 4.5, "label on selected note")
      check(contrast(C.playhead, r), 3.0, "playhead")
      check(contrast(C.trace, r), 3.0, "trace")
      -- Setting highlights: the edge of a span and the outline of a reached note, on a row and on every note fill
      check(contrast(C.span_edge, r), 3.0, "span edge on a row")
      for _, k in ipairs({ "param_tighten", "param_strength", "param_tolerance", "param_slide_in" }) do
        check(contrast(C[k], r), 3.0, k .. " on a row")
      end
      for _, fill in ipairs({ C.note_fill, C.note_edited, C.note_selected, C.note_selected_edited }) do
        check(contrast(C.span_edge, composite(fill, r)), 3.0, "span edge on a note fill")
        -- The value colours edge spans and outlines over the blocks. One known exception: in a light Match Theme,
        -- Slide In cannot reach 3:1 on the note fills and stay apart from Tolerance (both are pushed to L* ~21, where
        -- yellow and orange differ by Delta E 17); it keeps 3:1 on the rows and the distance, and 2.4:1 on the fills
        for _, k in ipairs({ "param_tighten", "param_strength", "param_tolerance", "param_slide_in" }) do
          local need = (o.theme == LIGHT and k == "param_slide_in") and 2.4 or 3.0
          check(contrast(C[k], composite(fill, r)), need, k .. " on a note fill")
        end
      end
    end
    check(contrast(C.gutter_text, C.gutter_bg), 4.5, "gutter text")
    -- Out-of-scale names step back on purpose (user request, 2026-11-21): 3:1 on their darker cell, and dimmer
    check(contrast(C.gutter_text_dim, composite(C.gutter_bg_dim, C.gutter_bg)), 3.0, "gutter text dim")
    assert(contrast(C.gutter_text_dim, C.gutter_bg_dim) < contrast(C.gutter_text, C.gutter_bg), tag .. ": dim name dimmer")
    check(contrast(C.pill_text, composite(C.pill_bg, C.row)), 4.5, "pill text")
  end
end)

-- The Pitch Envelope layer: its line and dots are a state the user reads. Since the lane (2026-12-03) they are drawn
-- only there, on C.row and on the notes' bands, no longer on the rows and note fills: see the two lane tests below.
-- The envelope lane's note bands (2026-12-04): a wash of the note's border hue over the lane's row, at the strengths of
-- Theme.env_band_alpha. Every palette, the mid-grey and white fixtures included: a band has to show against the bare
-- row (a rest has no band), the bypassed grey as much as the two hues, and the envelope has to read on the strongest
-- band (selected and under the pointer).
local LANE_PALETTES = {
  { "fancy", { mode = "fancy" } }, { "match reapertips", { mode = "match", theme = REAPERTIPS } },
  { "match light", { mode = "match", theme = LIGHT } }, { "match white", { mode = "match", theme = WHITE } },
  { "match midgrey", { mode = "match", theme = MIDGREY } }, { "match empty", { mode = "match", theme = {} } },
}
local function lane_band(T, C, key, selected, hot)
  local A = T.env_band_alpha
  local alpha = (selected and A.selected or A.rest) + (hot and A.hover or 0)
  if key == "note_bypassed_border" then alpha = math.min(1, alpha * A.bypassed_gain) end
  return composite(T.with_alpha(C[key], alpha), C.row)
end

-- At rest a band is a subtle guide (the user, 2026-12-04: "it should be a subtle guide when not selected"): it shows
-- against the bare row, the bypassed grey as much as the blue and the green, but only just; a selected note's band
-- and the one under the pointer stand clearly above it.
test("canvas: a resting band is a subtle guide on the envelope lane, bypassed included, every palette", function()
  for _, o in ipairs(LANE_PALETTES) do
    local T = load_theme(o[2]); local C = T.build_palette().canvas
    for _, key in ipairs({ "note_border", "note_edited_border", "note_bypassed_border" }) do
      local rest = contrast(lane_band(T, C, key), C.row)
      assert(rest >= 1.07, string.format("%s: %s band on the row %.2f: it has to show", o[1], key, rest))
      assert(rest <= 1.20, string.format("%s: %s band on the row %.2f: too strong for a guide", o[1], key, rest))
      local hot = contrast(lane_band(T, C, key, false, true), C.row)
      local sel = contrast(lane_band(T, C, key, true), C.row)
      assert(hot >= rest + 0.10, string.format("%s: %s band under the pointer %.2f (rest %.2f)", o[1], key, hot, rest))
      assert(sel >= rest + 0.20, string.format("%s: %s band of a selected note %.2f (rest %.2f)", o[1], key, sel, rest))
    end
  end
end)

test("canvas: the envelope reads on the lane under the strongest band, every palette", function()
  for _, o in ipairs(LANE_PALETTES) do
    local T = load_theme(o[2]); local C = T.build_palette().canvas
    local r = contrast(C.envelope, C.row)
    assert(r >= 3.0, string.format("%s: envelope on the lane %.2f", o[1], r))
    for _, key in ipairs({ "note_border", "note_edited_border", "note_bypassed_border" }) do
      r = contrast(C.envelope, lane_band(T, C, key, true, true))
      assert(r >= 3.0, string.format("%s: envelope on a %s band %.2f", o[1], key, r))
    end
  end
end)

test("canvas: the envelope guide is the envelope colour, fainter", function()
  for _, o in ipairs(CANVAS_PALETTES) do
    local C = load_theme(o).build_palette().canvas
    assert(C.envelope & 0xFF == 0xFF, "the envelope is opaque")
    assert(C.envelope_zero >> 8 == C.envelope >> 8, "the zero line has the envelope's colour")
    assert(C.envelope_zero & 0xFF < 0xFF, "the zero line is fainter")
  end
end)

-- CIE L*a*b* (D65) and LCh of an opaque colour, for the value colours of Pitch Correct
local function lab(c)
  local function lin(c8) local v = c8 / 255; if v <= 0.04045 then return v / 12.92 end; return ((v + 0.055) / 1.055) ^ 2.4 end
  local r, g, b = lin((c >> 24) & 0xFF), lin((c >> 16) & 0xFF), lin((c >> 8) & 0xFF)
  local function f(t) return t > 0.008856 and t ^ (1 / 3) or 7.787 * t + 16 / 116 end
  local fx = f((0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047)
  local fy = f(0.2126 * r + 0.7152 * g + 0.0722 * b)
  local fz = f((0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883)
  return 116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)
end
local function lch(c)
  local l, a, b = lab(c)
  return l, math.sqrt(a * a + b * b), math.deg(math.atan(b, a)) % 360
end
local function delta_e(c1, c2)
  local l1, a1, b1 = lab(c1)
  local l2, a2, b2 = lab(c2)
  return math.sqrt((l1 - l2) ^ 2 + (a1 - a2) ^ 2 + (b1 - b2) ^ 2)
end

test("canvas: the four value colours stay apart and keep their hue, all three palettes", function()
  -- v2.37.0 (d741dc9): Strength is the violet accent2 (it was the accent); Slide In is the canvas anchor (below)
  local SOURCE = { param_tighten = "green", param_strength = "accent2", param_tolerance = "yellow" }
  local KEYS = { "param_tighten", "param_strength", "param_tolerance", "param_slide_in" }
  for _, o in ipairs(CANVAS_PALETTES) do
    local P = load_theme(o).build_palette(); local C = P.canvas
    local tag = (o.theme == LIGHT and "match light") or (o.theme and "match reapertips") or "fancy"
    -- One known limit (WEB-60, QA B-2): in a light Match Theme, Tighten and Slide In are both pushed dark enough to
    -- read on the note fills, and at that lightness no cyan with C* >= 20 is 25 from the green and still 2.4:1 on the
    -- fills (best found: Delta E 19.9). Contrast wins; the floors below hold today's values (17.2 and 16.1)
    local light = o.theme == LIGHT
    for i, k in ipairs(KEYS) do
      -- Told apart at a glance: Delta E*ab >= 25 (the closest pair the user chose, Fancy yellow and orange, is 35)
      for j = i + 1, #KEYS do
        local d = delta_e(C[k], C[KEYS[j]])
        local need = (light and k == "param_tighten" and KEYS[j] == "param_slide_in") and 17 or 25
        assert(d >= need, string.format("%s: %s vs %s Delta E %.1f", tag, k, KEYS[j], d))
      end
      -- Its hue survives the fit: still colourful (C* >= 20) and within 10 degrees of the palette colour's hue
      local _, c, h = lch(C[k])
      local _, _, h0 = lch(SOURCE[k] and P[SOURCE[k]] or C.anchor)
      local dh = math.abs(h - h0); dh = math.min(dh, 360 - dh)
      local c_need = (light and k == "param_slide_in") and 16 or 20
      assert(c >= c_need, string.format("%s: %s chroma %.1f", tag, k, c))
      assert(dh <= 10, string.format("%s: %s hue %.0f vs %.0f", tag, k, h, h0))
    end
  end
  -- Fancy Dark: the colours the user chose; since v2.37.0 (d741dc9) Slide In is the cyan of the diamonds it moves
  local P = load_theme({ mode = "fancy" }).build_palette(); local C = P.canvas
  assert(C.param_tighten == P.green and C.param_strength == P.accent2 and C.param_tolerance == P.yellow)
  assert(C.param_slide_in == C.anchor, "slide in: the anchor diamonds' colour")
end)

test("canvas: Match Theme keeps its derivation (the note column follows the theme's panel)", function()
  for _, fx in ipairs({ REAPERTIPS, LIGHT }) do
    local P = load_theme({ mode = "match", theme = fx }).build_palette()
    assert(P.canvas.gutter_bg == P.panel, "gutter_bg is P.panel")
  end
end)

test("canvas: the time ruler takes REAPER's timeline colours in both modes; its labels read on it", function()
  for _, mode in ipairs({ "fancy", "match" }) do
    -- No timeline keys in the theme: the default theme's values
    local C = load_theme({ mode = mode }).build_palette().canvas
    assert(C.ruler_bg == 0x333333FF and C.ruler_tick == 0x585858FF, mode .. ": fallbacks")
    assert(contrast(C.ruler_text, C.ruler_bg) >= 4.5, mode .. ": fallback labels")
    -- A theme's own timeline colours are used as they are; the labels are fitted to 4.5:1 on the strip
    local keys = { col_tl_bg = 0x202428, col_tl_fg = 0x505050, col_tl_fg2 = 0x445566 }
    C = load_theme({ mode = mode, theme = keys }).build_palette().canvas
    assert(C.ruler_bg == 0x202428FF and C.ruler_tick == 0x445566FF, mode .. ": theme colours")
    assert(contrast(C.ruler_text, C.ruler_bg) >= 4.5, mode .. ": fitted labels")
  end
end)

-------------------------------------------------------------------------------
-- Task 5: symbols the font lacks are drawn as icons or ASCII
test("icons: check, dot and ring exist and each draws", function()
  local T, stub = load_theme({})
  for _, name in ipairs({ "check", "dot", "ring" }) do
    assert(type(T.icons[name]) == "function", name .. " is a function")
    stub.calls = {}
    T.icons[name]("dl", 10, 10, 6, 0xFFFFFFFF)
    local n = count(stub.calls, "ImGui_DrawList_AddLine") + count(stub.calls, "ImGui_DrawList_AddCircle")
              + count(stub.calls, "ImGui_DrawList_AddCircleFilled")
    assert(n >= 1, name .. " issued no draw-list call")
  end
end)

test("icons: snap, quantize, split and merge exist and each draws", function()
  local T, stub = load_theme({})
  for _, name in ipairs({ "snap", "quantize", "cursor_to_note", "split", "merge" }) do
    assert(type(T.icons[name]) == "function", name .. " is a function")
    stub.calls = {}
    T.icons[name]("dl", 10, 10, 6, 0xFFFFFFFF)
    local n = count(stub.calls, "ImGui_DrawList_AddLine") + count(stub.calls, "ImGui_DrawList_AddCircle")
              + count(stub.calls, "ImGui_DrawList_AddRectFilled") + count(stub.calls, "ImGui_DrawList_AddTriangleFilled")
    assert(n >= 2, name .. " issued too few draw-list calls")
  end
end)

test("multi_combo: a selected row draws the check icon, not a check glyph", function()
  local T, stub = load_theme({})
  local r = reaper
  r.ImGui_BeginCombo = function() return true end
  stub.calls = {}
  T.multi_combo("ctx", "##m", { "A", "B" }, { true })
  for _, c in ipairs(all(stub.calls, "ImGui_DrawList_AddText")) do
    assert(not tostring(c[6]):find("\xe2\x9c\x93", 1, true), "AddText drew a check glyph")
  end
  assert(count(stub.calls, "ImGui_DrawList_AddLine") >= 2, "the check icon (two segments) was drawn")
end)

--- Source text with comments removed (strings kept raw). Callers blank lines marked `allow-glyph` first.
local function code_only(src)
  local out, i, n = {}, 1, #src
  while i <= n do
    local c = src:sub(i, i)
    if src:sub(i, i + 1) == "--" then
      local eq = src:match("^%-%-%[(=*)%[", i)
      if eq then
        local _, e = src:find("]" .. eq .. "]", i, true)
        i = (e or n) + 1
      else
        local e = src:find("\n", i, true)
        i = e or (n + 1)
      end
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= n and src:sub(j, j) ~= c do
        if src:sub(j, j) == "\\" then j = j + 1 end
        j = j + 1
      end
      out[#out + 1] = src:sub(i, j)
      i = j + 1
    else
      local eq = src:match("^%[(=*)%[", i)
      if eq then
        local _, e = src:find("]" .. eq .. "]", i, true)
        e = e or n
        out[#out + 1] = src:sub(i, e)
        i = e + 1
      else
        out[#out + 1] = c
        i = i + 1
      end
    end
  end
  return table.concat(out)
end

test("source: no script or library string holds a glyph the font lacks", function()
  local files = { "_lib/theme.lua", "Pitch/Fancy_Pitch Correct.lua", "FX/Fancy_Parameter Link.lua",
                  "Mixing/Fancy_Mapper Settings.lua", "Utility/Fancy_Design System.lua" }
  -- UTF-8 bytes of: check, small right tri, left tri, small down tri, left-right arrow, black circle, white circle
  local seqs = { "\xe2\x9c\x93", "\xe2\x96\xb8", "\xe2\x97\x80", "\xe2\x96\xbe", "\xe2\x86\x94", "\xe2\x97\x8f", "\xe2\x97\x8b" }
  local cps = { "2713", "25b8", "25c0", "25be", "2194", "25cf", "25cb" }
  local allowed = 0
  for _, path in ipairs(files) do
    local f = assert(io.open(path, "rb")); local src = f:read("a"); f:close()
    local lines = {}
    for line in (src .. "\n"):gmatch("(.-)\n") do
      if line:find("allow-glyph", 1, true) then
        allowed = allowed + 1
        lines[#lines + 1] = ""
      else
        lines[#lines + 1] = line
      end
    end
    local text = code_only(table.concat(lines, "\n"))
    for k, seq in ipairs(seqs) do
      assert(not text:find(seq, 1, true), path .. " holds the literal glyph U+" .. cps[k])
      local esc = ""
      for b in seq:gmatch(".") do esc = esc .. "\\x" .. string.format("%02x", b:byte()) end
      assert(not text:lower():find(esc, 1, true), path .. " holds the escaped glyph U+" .. cps[k])
      assert(not text:lower():find("\\u{" .. cps[k] .. "}", 1, true), path .. " holds a \\u escape for U+" .. cps[k])
    end
  end
  assert(allowed <= 1, "at most one allow-glyph line (the draw-time label substitution)")
end)

-------------------------------------------------------------------------------

print(string.format("\n%d tests, %d failed", total, failures))
os.exit(failures == 0 and 0 or 1)
