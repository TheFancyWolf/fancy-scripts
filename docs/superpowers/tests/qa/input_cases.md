# Layer 4: real-input cases

Run with `request.json` = `{"run_id":"input-<n>","suites":["input"],"mode":"input"}`. The runner opens
`detuned_Cmaj` analysed and keeps `out/layout.json` (screen positions, ImGui coordinates) and `out/state.json`
(selection, note values, modal, status, undo label, edit cursor, playing, theme) up to date every 5 frames. It
obeys `out/cmd.json`: `select` / `reset` / `theme` / `quit`.

Every case follows the testing protocol loop (sweep, act, sweep, check). Clicks go through
`.agents/skills/reaper-screenshot/scripts/click.sh` at a layout position converted to screen points (calibration
below). The result is read from `state.json` **and** a screenshot (region capture when a popup or tooltip is
involved). Own edits are undone by a counted number of undos, never in a loop on a label.

Needs a free hour on the Mac, unused (it takes the mouse and keyboard).

## Calibration

1. `layout.json.notes[1]` centre → click → `state.json.selected == [1]`.
2. If not: measure ImGui → screen points (`window-origin.sh`, a `capture.sh --main` image) and store
   `to_screen = { ox, oy, scale }`; repeat step 1.

## Cases

| # | Rule | Precondition (cmd) | Input | Expected `state.json` | Screenshot |
|---|---|---|---|---|---|
| 1 | Canvas | reset | click note 3 centre | `selected == [3]` | `l4-01-select.png` |
| 2 | Canvas | select 3 | plain drag note 3 up 40 px | note 3 `target` up by whole semitones; `undo` = "Pitch Shift" | `l4-02-drag.png` |
| 3 | HC2 | select 3 | Cmd-drag note 3 up 40 px | `selected` stays [3]; `target` change smaller than case 2's (ratio noted) | `l4-03-fine.png` |
| 3b | HC2 | select 1 and 3 | Cmd-drag note 3 up 40 px; then Cmd-click note 3 without a drag | drag: notes 1 and 3 both move by the fine amount, `selected` stays [1,3]; click: `selected` = [1] (WEB-52) | `l4-03b-fine-multi.png` |
| 4 | HC5 | select 3 | drag, Esc while held (`osascript` key code 53 between `cliclick dd:` and `du:`) | `target` back to before; `undo` unchanged | `l4-04-esc-drag.png` |
| 5 | Canvas | reset | Shift-click notes 2 and 4; marquee over 5–7 | `selected` = [2,4] then [5,6,7] | `l4-05-multi.png` |
| 6 | HC3 | select 3 | double-click the Tighten value | note 3 `tighten` = DEFAULTS (0); one undo step | `l4-06-reset.png` |
| 7 | HC3 | select 3 | Cmd-click Tighten, release without drag; type 50, Return | text entry opens; `tighten` = 0.5 | `l4-07-type.png` |
| 8 | HC2 | select 3 | Cmd+wheel one notch over Tighten | `tighten` unchanged, no undo step (HC2: the wheel never adjusts a value; dropped 2026-12-02, WEB-58) | `l4-08-wheel.png` |
| 9 | HC3 | select 3 | right-click a value | its context menu opens (region capture) | `l4-09-menu.png` |
| 10 | HC4 | reset | "…" → Clear All | confirm names the count, Cancel first; Esc cancels; nothing written | `l4-10-confirm.png` |
| 11 | HC5 | select 3, modal open | Esc ×3 | modal → selection → (floating) window, in that order; docked: window stays | `l4-11-esc.png` |
| 12 | HC6 | reset | Space with the window focused | `playing` true, Space again false; not while a text field is active or a modal is open | — |
| 13 | Menus | reset | every "…" entry, note and row context menu, each modal: open once, close | no error, sweep clean | `l4-13-*.png` |
| 14 | Shortcuts | reset | each named-key shortcut of the Shortcuts panel (`key.sh`); letter keys through their menu entry | as the panel says | — |
| 15 | Tooltips | reset | hover one control of each kind | tooltip shown (region capture) | `l4-15-*.png` |
| 16 | Sweep | — | screenshots: empty state, analysing, analysed, selection, modal; Fancy Dark and Match Theme (`theme` cmd); floating and docked | as the design docs; **B-1**, **B-3** confirmed or not | `l4-16-*.png` |

Not covered by design: letter-key shortcuts sent directly (`key.sh` sends no letters), resizing a docked window by
its splitter (limit noted in the memory note `reaper-real-testing-limits`).

## Results

Run `input-1`, 2026-11-29, REAPER 7.86, macOS, two 3440x1440 displays at scale 1. Screenshots in
`out/input-1/`. Runner result: `input_server` pass, `ext_diff_after` empty, `extstate.snapshot` removed.

**Calibration:** ImGui screen coordinates = cliclick global points (identity: ox 0, oy 0, scale 1). Main window
origin 8,33; `notes[1]` centre (199,1266) clicked → `selected == [1]` first try. Tools: `cliclick kp:space` and
`kp:arrow-*` are not delivered to REAPER; System Events `key code` (49 Space, 123-126 arrows, 51/117 Delete, 6 Z,
0 A with modifiers) is. The wheel was sent as a CGEvent scroll from JXA (`osascript -l JavaScript`), Cmd flag
`0x100000` (checked: Cmd+wheel over the canvas zooms the timeline).

1. pass. `selected [3]`, `primary 3`, undo still "Analyze Pitch". `l4-01-select.png`
2. fail (against this table; the script is as designed). `target` 64.2004 → 65.4084 (+1.208 st = 40 px / 33.1 px per
   semitone, continuous, no whole-semitone snap); undo "Pitch Shift". The code comment says snapping stays on S and
   double-click, so the expectation here is likely the outdated part. `l4-02-drag.png`
3. fail. Cmd held at the press on the selected note 3: `selected` [3] → [], `target` unchanged (the Cmd-press toggles
   the note out of the selection, then the drag moves nothing). With notes 1 and 3 selected, Cmd-drag on note 3 moved
   note 1 (+0.1208 st) and left note 3 alone, `selected` → [1]. With Cmd pressed after the drag started: +0.12081 vs
   +1.20806 plain, ratio 0.100. Top-bar Tighten with Cmd held at the press does fine-adjust (0.0303 for 40 px).
   `l4-03-fine.png`, `l4-03-cmd-drag-selected-moves-other.png`
4. pass. During the held drag `target` 66.7373, after Esc (key code 53) 65.5292 (the value before), `selected` [3]
   kept, undo unchanged. `l4-04-esc-drag.png`
5. pass (table wording). Shift-click 2 then 4 → `[2,3,4]` (Shift+Click is "Select range" in the panel and Help);
   click 2 + Cmd-click 4 → `[2,4]`; marquee from empty canvas over 5-7 → `[5,6,7]`. `l4-05-multi-shift.png`,
   `l4-05-multi.png`, `l4-05-marquee.png`
6. pass. Tighten set to 0.303 by a drag, double-click on the value → `tighten` 0, undo "Reset Tighten"; one bridge
   undo → 0.303, undo "Adjust Tighten" (one step). `l4-06-reset.png`
7. pass. Cmd-click released without drag opens a text field with the value selected; typed 50 + Return →
   `tighten` 0.5, undo "Adjust Tighten". `l4-07-type-open.png`, `l4-07-type.png`
8. fail. Cmd+wheel one notch (and the wheel at all) over Tighten: `tighten` stays 0.5, no undo step. The top-bar value
   code reads no wheel (`GetMouseWheel` only in the canvas and the key gate); HC2 asks Ctrl/Cmd+wheel fine adjust.
   `l4-08-wheel.png`
9. pass. Right-click Tighten → popup "Reset to Default / Set as System Default… / Set as Track Default"; Esc closes
   it, `selected` [3] kept. `l4-09-menu.png`
10. pass. "…" → Settings → Clear All Items → confirm "Clear all 1 item?", "This can't be undone.", count named, Cancel
    left of "Clear 1 item"; `modal` "wipe_session"; Esc → `modal` gone, 8 notes, undo "Analyze Pitch". Copy reads
    "Clear all 1 item?" / "removes all 1 pitched item". `l4-10-confirm.png`, `l4-10-confirm-zoom.png`
11. pass. Help open with `selected` [3]: Esc 1 closes Help (`selected` [3]), Esc 2 → `selected` [], Esc 3 → docked
    window stays. Esc 3 reached REAPER: undo became "Unselect all items" (REAPER's own Esc action, an undo point and
    the arrange item selection cleared). `l4-11-esc.png`
12. pass. Space (key code 49) with the window focused → `playing` true, again → false; with the Tighten text field
    active → false (field keeps "0", Esc reverts, `selected` kept); with Help open → false. `l4-12-space-textfield.png`,
    `l4-12-space-modal.png`
13. pass. Opened and closed, sweep clean each time, no error window: "…" menu, Layers submenu, Re-Analyze… modal
    (Esc), Settings (Close button), Keyboard Shortcuts & Help (Esc), Find Range and Key Again card (Esc →
    "Analysis cancelled.", no undo step), key/scale popup, range popup, mode combo, note context menu, row context
    menu, Remove confirm (Cancel). Not run (actions, not menus): Reset selected, Set as Track Default, Note Tone;
    disabled: Analyze Selected Items, Apply to Other Items…, Set as System Default…; point menu not covered (no
    points on this item). Esc with the pointer still on "Layers" re-opens the submenu each frame (moved off: Esc
    closes submenu then menu). `l4-13-*.png`
14. pass (named keys and menu entries). Cmd+A → [1..8]; → → [2], [3]; Shift+→ → [3,4]; ← → [3]; ↑ +1.0 "Nudge Pitch
    +1.0 st"; Shift+↑ +12; Cmd+↑ +0.1; Cmd+↓, Shift+↓, ↓ back to 64.2004; Cmd+Z → 65.2004 and redo "Nudge Pitch -1.0
    st"; Cmd+Shift+Z → 64.2004; Backspace and Delete → "Reset Pitch Correction". Action bar: Snap (S) → 64,
    Quantize (Q) → "Already in scale", Cursor (C) → edit_cursor 11.2507, Split (X) → 9 notes, Merge (M) on the two
    halves → 8 notes; note menu Bypass (B) → "Bypass Notes", Reset to Original Pitch (R) → 64.2004. Not covered: W,
    Z, F, H (letter keys without a menu entry). Cmd+Z clears the note selection (`selected` [] after each undo).
    `l4-14-split.png`, `l4-14-bypass.png`
15. pass. Tooltips shown for a top-bar value (Tighten, Strength), an icon button ("…", panel switch), an action-bar
    icon, a disabled entry with its reason (Merge), a Pitched Items row. `l4-15-*.png`
16. pass with gaps. Analysing card (2 % and 75 %), analysed, selection, modal, in Fancy Dark and Match Theme. The
    runner's `theme` command only sets ExtState: the running script keeps its cached palette (Settings showed "Fancy"
    while ExtState was "match"); Match Theme was shown by picking it in Settings, then set back to Fancy there and with
    the `theme` command. Empty state seen only behind the analysing card; floating not covered (no float control in
    the script, REAPER's docker menu is out of bounds). **B-3 confirmed** in both themes: the Help row reads
    "? / ? (section header)". **B-1 not seen as stated**: the only canvas use of Strength's colour on screen is the
    hover outline, drawn 2 px outside the note block over the row colour (#242424, about 5.9:1); measured on screen
    the selected edited fill is (67,117,94), against which #A990F5 would be 2.03:1, but the outline does not sit on
    it. During each reset a "Fancy Wolf / Effects for Audio" image covers the canvas for about a second (not the
    script's drawing). `l4-16-*.png`

Count: 12 pass, 3 fail (2, 3, 8), 0 not covered (parts not covered are named in 13, 14, 16).
