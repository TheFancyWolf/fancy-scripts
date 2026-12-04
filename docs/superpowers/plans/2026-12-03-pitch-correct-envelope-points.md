# Pitch Correct Pitch Envelope Layer Implementation Plan

> **Superseded (2026-12-03 and 2026-12-04).** This plan describes the first version: the envelope drawn on the notes with a hold-E peek and a zoom hint. That version was built, tried and replaced by the lane; the code no longer matches this file. The current design is `docs/design/pitch-correct-envelope-points.md`.

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

docs/design/pitch-correct-envelope-points.md is Approved (2026-12-03, TheFancyWolf). Implement it exactly. Do not invoke skills.

**Goal:** Fancy Pitch Correct can show the pitch envelope REAPER plays on the item, with its points, on top of the notes: while `E` is held, or all the time through a Layers checkbox.

**Architecture:** A read-only canvas layer. A reader takes the visible stretch of the take's Pitch envelope (its points, and its value every few pixels through REAPER's own evaluation), cut into one span per note; the result is cached with the project cache, so it is read again only when the project or the view changes. The canvas draws each span around its note's centre line on the canvas pitch scale, under the pitch points. Nothing is written to the project.

**Tech Stack:** Lua 5.4, ReaScript API, ReaImGui 0.10, `_lib/theme.lua` (two new canvas palette keys).

**Spec:** `docs/design/pitch-correct-envelope-points.md`

## Global Constraints

- Target files: `Pitch/Fancy_Pitch Correct.lua` (v2.43.5 → v2.44.0), `_lib/theme.lua` (canvas palette only), `CHANGELOG.md` under `[Unreleased]`, and the two existing spec files in `docs/superpowers/tests/`. No change to `index.xml`, `.github/` or `_fancy_*.json`.
- **The layer writes nothing:** no envelope, no take data, no undo point, no selection change. Its only stored value is the layer flag.
- Copy is fixed by the spec's Copy deck. `¢` is written `\xC2\xA2` as elsewhere in the script; minus is the ASCII `-` as in the note readout (`B3 -5¢`).
- Values: dot radius `Theme.layout.xs`; hovered dot radius `Theme.layout.sm`; grab distance `Theme.layout.sm * 2`; dots are left out of a span when its points are on average closer than `Theme.layout.xs * 2` px; the line is sampled every `Theme.layout.xs` px; zero-line dash and gap `Theme.layout.xs`.
- Colours only from the canvas palette: `envelope`, `envelope_zero` (new, Task 1), `handle_hover`, and the existing pill keys.
- Confirmed in real REAPER 7.86 on 2026-12-03 (read-only probe on the user's item): `reaper.Envelope_Evaluate(env, t, 0, 0)` exists in Lua, takes a take envelope in take time (item seconds × play rate), and returns the point values exactly at the point times (second return value, semitones). Between two of the script's Bezier points it differs from a straight line by up to about 1 cent, so the line must come from it. `reaper.GetEnvelopePointByTimeEx(env, -1, t)` returns the index of the point at or before `t`. 2000 evaluations took 0.15 ms.
- The script chunk is near Lua's 200-locals limit and `draw_graph` is very large: new constants and functions go into the existing `K` and `state` tables, not new top-level locals.
- `reaper.*` called directly; every variable `local`; nil-guard API returns; every ReaImGui name checked against `.agents/skills/reaimgui-ux-review/scripts/reaimgui_api_names.txt` before use.
- Tests: `lua docs/superpowers/tests/pitch_correct_spec.lua`, `lua docs/superpowers/tests/theme_spec.lua`, `luacheck .`, and real REAPER following `.agents/skills/reaper-screenshot/references/testing-protocol.md` and the memory note `reaper-real-testing-limits`. No new stub, mock or framework. Real-REAPER checks are look-only (captures, a held key, a menu click): do not edit notes; if a check needs another item, zoom or selection, ask the user to set it up. Put back the layer checkbox and Theme Mode.
- Work on a new branch `feat/pitch-correct-envelope-layer` cut from `main`. Commit only when the user says so; never push. Commit messages end with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- If a permission prompt fails or the bridge times out: stop and tell the user.

## Review Focus

1. **An item with a play rate other than 1.** Points and line sit at the right moment: take time ÷ play rate. (Task 2, test c.)
2. **A take with no Pitch envelope, an envelope with no points, or only REAPER's default point.** No error window; the first gets the status message once, not every frame; the others draw flat on the zero lines. (Task 2, test d; Task 3, Step 5.)
3. **Undo, redo, a switch to another item or a live Separation preview while the layer is shown or `E` is held.** Nothing indexes a note that is gone; the view is rebuilt. (Task 2, test e; Task 3, Step 5.)
4. **A long item zoomed far out with thousands of points.** Only the visible stretch is read, once per project state and view; dots are left out, the line is drawn, the frame time does not climb. (Task 2, test f; Task 3, Step 5.)
5. **`E` typed into a text field (renaming a Pitched Items row, a typed value) or pressed with a modifier or an open menu.** The letter is typed, nothing peeks; a peek ends when the key is released even if the pointer left the window. (Task 3, Step 5.)

---

### Task 1: Canvas palette keys

**Files:** Modify `_lib/theme.lua` (`build_canvas_fancy`, after `C.spot` near line 781; `build_canvas_match`, after `C.spot` near line 963). Test: `docs/superpowers/tests/theme_spec.lua` (`CANVAS_KEYS` near line 686; "canvas: contrast, all three palettes" near line 729).

**Interfaces — Produces:** `P.canvas.envelope` (opaque) and `P.canvas.envelope_zero` (the same colour at alpha 0.45) in both theme modes.

- [ ] **Step 1: Write the failing tests** in `theme_spec.lua`: add `"envelope"` and `"envelope_zero"` to `CANVAS_KEYS`; in the contrast test add, per row `r`, `check(contrast(C.envelope, r), 3.0, "envelope on a row")` and, per note fill, `check(contrast(C.envelope, composite(fill, r)), 3.0, "envelope on a note fill")`; add a test "canvas: the envelope guide is the envelope colour, fainter" asserting for all three palettes `C.envelope & 0xFF == 0xFF`, `C.envelope_zero >> 8 == C.envelope >> 8` and `C.envelope_zero & 0xFF < 0xFF`.
- [ ] **Step 2:** Run `lua docs/superpowers/tests/theme_spec.lua`. Expected: the three touched tests FAIL.
- [ ] **Step 3: Add the keys.** Fancy: `C.envelope = P.orange`. Match: `C.envelope = fit_contrast(P.orange, curve_on, 3.0, rows, true)` (the call `C.spot` uses). Both: `C.envelope_zero = with_alpha(C.envelope, 0.45)`. If the Fancy value fails the note-fill check, fit it the same way as Match instead of changing the test.
- [ ] **Step 4:** Run the theme spec and `luacheck .`. Expected: all pass, no warnings.

### Task 2: Reading the envelope into per-note spans

**Files:** Modify `Pitch/Fancy_Pitch Correct.lua`: `K` constants (near line 377), `state.cache` (line 483) and `K.drop_project_cache` (line 1331), new functions next to `K.points_shown` (near line 9328). Test: `docs/superpowers/tests/pitch_correct_spec.lua`.

**Interfaces — Produces:**
- Constants: `K.ENV_DOT_R = Theme.layout.xs`, `K.ENV_DOT_HOVER_R = Theme.layout.sm`, `K.ENV_GRAB = Theme.layout.sm * 2`, `K.ENV_DOT_GAP = Theme.layout.xs * 2`, `K.ENV_STEP_PX = Theme.layout.xs`.
- `K.env_spans(notes, t0, t1) -> spans`: pure. One `{ note = <the note table>, t0, t1 }` per note with `controls` whose share of `[t0, t1]` is not empty, in time order, together covering `[t0, t1]`. Divisions: the shared edge of two notes that touch; the middle of a gap; before the first note and after the last, the nearest note. `{}` when no note has `controls`.
- `K.env_dots_fit(n, width_px) -> boolean`: pure. `n < 2 or width_px / (n - 1) >= K.ENV_DOT_GAP`.
- `K.env_view(take, notes, t0, t1, w) -> view`: `{ missing = boolean, spans = { { note, t0, t1, line = { { t, st } ... }, dots = { { t, st } ... }, show_dots = boolean } ... } }`. Times are item seconds. `missing` is true (and `spans` empty) when the take has no Pitch envelope. `dots` are the item's real points inside the span; `line` is the envelope's value at the span's two ends, at every dot, and every `K.ENV_STEP_PX` px between (`w` px for `t1 - t0`), sorted by `t`; `show_dots = K.env_dots_fit(#dots, <span width in px>)`. Reads only the visible stretch: the first index from `GetEnvelopePointByTimeEx` at `t0 × rate` (never below 0), then forward until a point is past `t1 × rate`. Play rate from `K.take_rate(take)`. Cached in `state.cache.env` and returned as is while `take`, `notes`, `#notes`, `t0`, `t1` and `w` are the same; `K.drop_project_cache` clears it.

- [ ] **Step 1: Write the failing tests** (the spec's `reaper` global is a plain table: set the envelope functions on it inside the test and clear them after):
  - a `env_spans_divisions`: notes `[1,2]` and `[2,3]` then `[4,5]`, window `[0,6]` → spans `0..2`, `2..3.5`, `3.5..6` on notes 1, 2, 3; window `[1.2,1.8]` → one span `1.2..1.8` on note 1; a note without `controls` is skipped; no notes → `{}`.
  - b `env_dots_fit`: `(1, 0)` true, `(11, 40)` true, `(11, 39)` false.
  - c `env_view_play_rate`: a fake envelope of points at take times `2, 4, 6` with values `0, -0.3, 0`, play rate 2, one note `[0,4]`, window `[0,4]`, `w = 400` → dots at item times `1, 2, 3` with those values; every `line` entry's `st` equals what the test's `Envelope_Evaluate` returns for `t × 2`; `line` starts at `t = 0` and ends at `t = 4`.
  - d `env_view_missing_and_empty`: `GetTakeEnvelopeByName` returns nil → `missing == true`, `#spans == 0`; an envelope with 0 points → `missing == false`, one span, `#dots == 0`, every `line` value 0.
  - e `env_view_cache`: two calls with the same arguments return the same table and call `GetEnvelopePointEx` no more often the second time; after `S.K.drop_project_cache()` a new table is built; a call with another `notes` table builds a new one.
  - f `env_view_reads_the_view_only`: 10000 points one per 10 ms, window of 1 s → `GetEnvelopePointEx` is called fewer than 200 times, and `show_dots` is false for `w = 200`.
- [ ] **Step 2:** Run `lua docs/superpowers/tests/pitch_correct_spec.lua`. Expected: the six new tests FAIL (functions missing).
- [ ] **Step 3: Implement** the constants, `K.env_spans`, `K.env_dots_fit`, `K.env_view`, the `env = nil` field of `state.cache` and its reset in `K.drop_project_cache`.
- [ ] **Step 4:** Run the spec and `luacheck .`. Expected: all pass, no warnings.

### Task 3: The layer on the canvas, the checkbox and the hold key

**Files:** Modify `Pitch/Fancy_Pitch Correct.lua`: `state` (layer flags near line 456; transient fields near line 433), the `flag("layers", …)` list (line 1239), `draw_graph` (key handling near line 11148; drawing between the Preview Curve block and the `K.draw_points` call near line 11614), the Layers menu (after the "Pitch Points" entry near line 19495), the status hint (near line 20413), the places that reset `state.points_zoom_hint` on a model reload (lines 3024, 5227, 12545).

**Interfaces — Consumes:** `K.env_view`, the Task 2 constants, `P.canvas.envelope`, `P.canvas.envelope_zero`.

**Interfaces — Produces:**
- `state.show_envelope` (default `false`, stored as `pitch_show_envelope` in the `"layers"` group); `state.env_peek` (true while `E` is held this frame); `state.env_dots_hint` (a visible span has its dots left out); `state.env_missing_said` (the take GUID the "no envelope" message was last posted for).
- `K.env_shown() -> boolean`: `state.show_envelope or state.env_peek`.
- `K.env_peek_down(dctx) -> boolean`: `E` is down, the window (root and child windows) has the focus, no popup is open (`PopupFlags_AnyPopupId`), no text field is active (the guard the Space forwarding near line 18895 uses), and none of Ctrl, Shift, Alt, Super is held. Read with `ImGui_IsKeyDown`, like the hold `C` + Wheel near line 10320. It must stay true while a note is being dragged.
- `K.draw_envelope(draw_list, C, view, t_to_x, pitch_to_y)`: per span, in this order: the zero line (dashed, `C.envelope_zero`) from the span's start to its end at `span.note.controls.center_pitch`; the line (`C.envelope`, the pitch trace's weight) through `line` at `center_pitch + st`; when `show_dots`, a filled circle of `K.ENV_DOT_R` per dot. A span whose `note.controls` is gone is skipped.
- Layers menu entry `Pitch Envelope` on `show_envelope`, with a swatch (a line across the swatch with a dot of `K.ENV_DOT_R` at its middle, both `envelope`), after "Pitch Points", with the spec's tooltip.
- Status: when `K.env_shown()` becomes true or the open take changes while it is true, and the view is `missing`, post once per take `This item has no pitch envelope yet. Edit a note to write one.` through `set_status`. The hint `Zoom in to see the envelope points` is returned by the status hint function when `K.env_shown() and state.env_dots_hint`, no gesture runs and no note is selected: below "Zoom in to move pitch points" and the Outdated hint, in place of "Select a note to edit it".

- [ ] **Step 1:** Add the state fields, the stored flag, `K.env_shown`, `K.env_peek_down`, and set `state.env_peek` once per frame in `draw_graph`'s key handling.
- [ ] **Step 2:** Add `K.draw_envelope` and call it after the Preview Curve and before `K.draw_points`, only when `K.env_shown()` and the take has notes; build the view from the visible window and the note area's width; set `state.env_dots_hint`.
- [ ] **Step 3:** Add the Layers entry, the missing-envelope message and the hint; clear `state.env_dots_hint` where `state.points_zoom_hint` is cleared.
- [ ] **Step 4:** Run both spec files and `luacheck .`. Expected: all pass, no warnings.
- [ ] **Step 5: Real REAPER** (read the testing protocol and the memory note first; note the layer checkbox state before starting). On the user's open, zoomed-in item, capture and report:
  - Layer off: the canvas is as before (compare with a capture taken before any change).
  - Hold `E` (`cliclick kd:` is not available for letters: hold it with `osascript` key down / key up around the capture, after a click on the window's title area): the envelope appears on every note in view, below the zero line where the voice is sharp, flat on the zero line on untouched notes; release: it is gone.
  - Tick More → Layers → Pitch Envelope: the same picture stays; swatch and tooltip read as specified; relaunch the script: still ticked; untick it again at the end.
  - With the layer on, ask the user to undo and redo one of their edits, switch to another Pitched Item and back, and drag the Separation value: no error window, the envelope follows.
  - Ask the user to zoom out until dots would touch: the line stays, the dots leave, the hint reads "Zoom in to see the envelope points" with no note selected.
  - Ask the user to start renaming a Pitched Items row and type an `e`: the letter is typed and nothing peeks.
  - Ask the user to open an item that was never corrected (no Pitch envelope) with the layer on: the status message appears once.
  - Say plainly what could not be checked.

### Task 4: The value of a point under the pointer

**Files:** Modify `Pitch/Fancy_Pitch Correct.lua`: next to `K.point_hit` (line 9392); `draw_graph` hover handling (near line 10489 to 10600) and the pill drawing after the points (near line 11620). Test: `docs/superpowers/tests/pitch_correct_spec.lua`.

**Interfaces — Consumes:** the view of Task 3 (`show_dots`, `dots`, `note`), `K.ENV_GRAB`, `K.ENV_DOT_HOVER_R`.

**Interfaces — Produces:**
- `K.env_hit(view, mx, my, t_to_x, pitch_to_y) -> { span, dot, x, y } | nil`: pure. The nearest dot within `K.ENV_GRAB` px (straight-line distance) among spans with `show_dots`; nil when none or when `view` is nil.
- `K.env_readout(st) -> string`: pure. Whole cents: `Envelope 0¢` at 0, otherwise `Envelope %+d¢`.
- `state.hovered_env`: the hit of this frame, or nil. Set only when `K.env_shown()`, the canvas is hovered, no pitch point, edge handle or trim handle is under the pointer, no popup is open and no gesture runs (`state.drag`, `state.edge_drag`, `state.marquee`, `state.point_drag`, `state.view_drag`); cleared wherever `state.hovered_point` is cleared. It changes no cursor and takes no press.
- Drawing: the hit dot again at `K.ENV_DOT_HOVER_R` with a `C.handle_hover` outline, and the readout through the canvas's existing `pill_text` beside the pointer (clamped to the note area as the drag readout is).

- [ ] **Step 1: Write the failing tests:**
  - a `env_hit_nearest`: identity mappings, one span with `show_dots`, dots at `(10, 0)` and `(30, 0)` on a note centred at 0: pointer `(12, 3)` → the first dot; `(22, 0)` → the second; `(20, 40)` → nil; the same span with `show_dots = false` → nil; `view = nil` → nil.
  - b `env_readout`: `0.314` → `Envelope +31¢`; `-0.216` → `Envelope -22¢`; `0.004` and `-0.004` → `Envelope 0¢`; `2` → `Envelope +200¢`.
- [ ] **Step 2:** Run the spec. Expected: both FAIL.
- [ ] **Step 3: Implement** the two functions, the hover state and the drawing.
- [ ] **Step 4:** Run both spec files and `luacheck .`. Expected: all pass.
- [ ] **Step 5: Real REAPER:** with the layer ticked, move the pointer (no click) onto an envelope dot away from any pitch point: the dot grows, the pill reads its value, and the value agrees with the dot's distance from the zero line on the row scale. Move onto a pitch point that lies near an envelope dot: the pitch point's own hover wins and no envelope pill shows. Capture both.

### Task 5: Help, Shortcuts panel, version and the full check

**Files:** Modify `Pitch/Fancy_Pitch Correct.lua`: `K.INFO_SECTIONS` (line 13246: the section that holds `H`, `Z`, `F`), the header (`@version`, `@changelog`); `CHANGELOG.md`.

**Interfaces — Produces:**
- Help row `{ "Hold E", "Show the pitch envelope REAPER plays on the item, with its points", panel = { "View", 6, "Pitch envelope", "Hold E" } }`; the existing "Hide this list" row moves to position 7 of the View group.
- `@version 2.44.0`, a one-line `@changelog`, and a `CHANGELOG.md` entry above v2.43.5 that says: what the layer shows (the item's real envelope and points, read from the item), where zero is and which way is up, hold `E` and the Layers entry, that it is display only and off by default, and the value shown on a point.

- [ ] **Step 1:** Make the changes. **Step 2:** Run both spec files and `luacheck .`.
- [ ] **Step 3: Real REAPER:** captures of the Help modal row and the Shortcuts panel row; close the modal.
- [ ] **Step 4:** The layer in Match Theme: line, dots and zero line readable on rows and on untouched, edited and selected note fills. Put Theme Mode back.
- [ ] **Step 5:** Walk the spec's Acceptance criteria table row by row against the running script and the code; list every row that could not be checked in real REAPER (the narrow docker and the short strip are expected there).
