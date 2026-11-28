# Pitch Correct: select first, then edit — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

docs/design/pitch-correct-selection-first.md is Approved (2026-11-28, TheFancyWolf). Implement it exactly. Do not invoke skills.

**Goal:** Nothing changes a note unless the user chose it: correction values edit only selected notes, Mode with nothing selected sets the editing mode, and a note is corrected only once edited, copying its starting values on that first edit.

**Architecture:** One file, `Pitch/Fancy_Pitch Correct.lua`. The engine change is central: `K.note_reached` requires an edited note, `get_effective` loses the item level for the correction keys, and `apply_envelope_to_take` stamps every edited note's missing values with its starting values just before it writes (so every edit path is covered by one hook). The bar, menus, Apply, defaults and Settings then follow.

**Tech Stack:** Lua 5.4, ReaScript, ReaImGui. Unit tests: the existing `docs/superpowers/tests/pitch_correct_spec.lua` (loads the script with `FANCY_PITCH_TEST = true`; run `lua docs/superpowers/tests/pitch_correct_spec.lua` from the repo root). Lint: `luacheck .`.

**Spec:** `docs/design/pitch-correct-selection-first.md`

## Global Constraints

- Correction keys: `correct_mode`, `tighten`, `tolerance`, `retune_speed` (Strength), `slide_in`. Separation, Key and Scale keep their item level.
- Editing mode: ExtState section `FancyScripts`, key `pitch_edit_mode`, values `0` Natural / `1` Classic / `2` Hard; anything else reads as Natural. Never part of an undo point.
- Starting value of a correction key (not Mode): track default → system default → `DEFAULTS` (`K.item_default`). Mode's starting value: the editing mode.
- Mode is no longer a default: `pitch_def_correct_mode` is not read or written, a Track Default's `correct_mode` is ignored, the Settings grid has no Mode field.
- No migration: `data.overrides` for correction keys is dropped on load.
- Copy (exact): pill with nothing selected `No notes selected`; disabled value tooltip `Select notes to edit (%s+A selects all)` (`%s` = `Cmd` on macOS, else `Ctrl`, from the script's existing modifier-name helper); Mode tooltip nothing selected `Mode for your next edits. Notes you have not edited stay as sung.`; notes selected `Mode of the selected notes.`; status `Next edits use %s` (mode name); Set as Default with no agreeing key `The selected notes differ on every value`; System confirm extra line `Skipped (the selected notes differ): %s`; pill menu first line `Values edit selected notes. Mode sets how your next edit is made; Separation re-splits this item.`; Info rows `Values edit the selected notes (Cmd+A for all)` and `Mode with nothing selected: how your next edits are made`.
- No raw colours, sizes or spacing: existing `Theme.*` / `L.*` only. Every variable `local`; `reaper.*` never aliased.
- Version `2.35.0`; CHANGELOG entry under it.

## Review Focus

1. Changing the editing mode, then changing Key/Scale (which rewrites the envelope) must not change any note already edited: test `stamp_survives_edit_mode_change` (Task 1).
2. A note with a moved pitch but no own values (old take data, or an edit path that writes only `center_pitch`) must be corrected with its starting values on the next write, not left half-set: test `stamp_fills_a_moved_note` (Task 1).
3. Bad ExtState (`"7"`, `"abc"`, `""`) for the editing mode reads as Natural: test `edit_mode_bad_ext_is_natural` (Task 1).
4. Splitting an unedited note gives two unedited, uncorrected notes: test `split_unedited_stays_unedited` (Task 1).
5. With nothing selected, a double-click or right-click on a disabled correction value must not write the item or open a menu: test `bar_value_reason_nothing_selected` (Task 2) plus the live check in Task 5.

---

### Task 1: Engine — edited-only correction, editing mode, first-edit stamp

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` — `K.item_value` (~889), `K.sys_defaults_load` / `K.ITEM_KEYS` (~546, ~1420), `K.item_default` (~1704), `K.track_defaults` (~1510), `get_effective` (~1450), `K.note_reached` (~4438), `apply_envelope_to_take` (~6125), section 4b MODES (~5731), take-data load (where `data.overrides` is read)
- Test: `docs/superpowers/tests/pitch_correct_spec.lua`

**Interfaces:**
- Produces:
  - `K.EDIT_MODE_EXT = "pitch_edit_mode"`
  - `K.edit_mode_get() -> 0|1|2` (cached in `K.edit_mode`, loaded at start next to `K.sys_defaults_load()`)
  - `K.edit_mode_set(v: 0|1|2)` — writes ExtState (persist `true`) and the cache; no undo
  - `K.CORRECTION_KEYS = { "correct_mode", "tighten", "tolerance", "retune_speed", "slide_in" }`
  - `K.starting_value(key: string, guid: string|nil) -> number` — Mode: `K.edit_mode_get()`; else `K.item_default(key, guid)`
  - `K.note_stamp(note, guid) -> boolean` — when `is_note_modified(note)` and the note is not bypassed, every nil correction key gets `K.starting_value`; true when something was written
  - `K.ITEM_KEYS = { "separation", "tighten", "tolerance", "retune_speed", "slide_in" }` (Mode removed; used by defaults and Settings)
  - `get_effective(note, key)`: own value → (Separation only) the item's → `K.item_default`; for `correct_mode` the last fallback is `K.edit_mode_get()`
  - `K.mode_value(note)`: own valid mode, else `K.edit_mode_get()` (`note` nil = the editing mode)
  - `K.note_reached(note)`: controls, not bypassed, and `is_note_modified(note)`

- [ ] **Step 1: Write the failing tests** (replace `mode_value_and_note_mode` and `build_item_mode_reaches_every_note`; delete `with_item_mode` uses that test the item mode; add new)

```lua
test("edit_mode_bad_ext_is_natural", function()
  for _, raw in ipairs({ "7", "abc", "", "1.5" }) do
    local s = load_script({ pitch_edit_mode = raw })
    eq(s.K.edit_mode_get(), 0, "ext " .. raw)
  end
  eq(load_script({ pitch_edit_mode = "2" }).K.edit_mode_get(), 2)
  eq(ext_asked.pitch_def_correct_mode, nil, "Mode is no longer a default")
end)

test("unedited_note_is_not_corrected", function() chromatic(function()
  S.K.edit_mode_set(2)
  local untouched = mode_note(1, 0.3, 60.3, 60.3)
  S.K.correction_build({ untouched }, 10)
  eq(S.K.note_reached(untouched), false)
  near(untouched.frame_shifts and untouched.frame_shifts[1] or 0, 0, 1e-9, "left as sung")
  S.K.edit_mode_set(0)
end) end)

test("stamp_copies_starting_values", function()
  S.K.edit_mode_set(1)
  local n = join_note(0.1, 0.3, 61, 0)   -- pitch moved, no own values
  eq(S.K.note_stamp(n, nil), true)
  eq(n.controls.correct_mode, 1, "the editing mode")
  for _, k in ipairs({ "tighten", "tolerance", "retune_speed", "slide_in" }) do
    eq(n.controls[k], S.K.item_default(k, nil), k)
  end
  eq(S.K.note_stamp(n, nil), false, "already stamped")
  eq(S.K.note_stamp(untouched_note(0.5), nil), false, "unedited notes are not stamped")
  S.K.edit_mode_set(0)
end)

test("stamp_survives_edit_mode_change", function()
  S.K.edit_mode_set(2)
  local n = join_note(0.1, 0.3, 61, 0); S.K.note_stamp(n, nil)
  S.K.edit_mode_set(0); S.K.note_stamp(n, nil)
  eq(S.K.mode_value(n), 2, "an edited note keeps its mode")
end)

test("stamp_fills_a_moved_note", function()
  local n = join_note(0.1, 0.3, 61, 0); n.controls.tighten = 0.4
  S.K.note_stamp(n, nil)
  eq(n.controls.tighten, 0.4, "its own value stays")
  eq(n.controls.tolerance, S.K.item_default("tolerance", nil), "the rest filled")
end)

test("split_unedited_stays_unedited", function()
  local c = S.K.controls_carry(untouched_note(0.5).controls)
  eq(S.K.controls_edited(c), false)
end)

test("item_overrides_are_ignored", function()
  -- an item that still holds data.overrides.tighten = 0.8 does not change a note's value
  -- (set up the target item as the existing value-level tests do, then:)
  -- eq(get_effective via S.K.bar_note_value or S.K.item_value(data, "tighten"), nil)
end)
```

For `item_overrides_are_ignored`, use the same target-item fixture the existing value-level tests use (search the spec for `overrides`) and assert `S.K.item_value(data, "tighten") == nil` and `S.K.item_value(data, "separation")` unchanged.

- [ ] **Step 2: Run the tests, see them fail**

Run: `lua docs/superpowers/tests/pitch_correct_spec.lua 2>&1 | grep -E "FAIL|passed"`
Expected: the new tests FAIL (`edit_mode_get` nil, untouched note corrected). `help_tiles_are_the_sections_then_words_used` already fails on `main` (Clear This Track row); leave it.

- [ ] **Step 3: Implement the Interfaces above**

`apply_envelope_to_take`: right after `data.notes = state.notes`, call `K.note_stamp(note, guid)` for every note in `state.notes` (before `Undo_BeginBlock`'s write, so the stamp is inside the edit's undo block). `K.item_value(data, key)` returns nil for correction keys. On take-data load, set `data.overrides = nil` for correction keys. `K.sys_defaults_load` and `K.track_defaults` read only `K.ITEM_KEYS` (Mode gone). Update the section 4b comment and `K.note_reached`'s comment to the new rule. Remove `K.mode_own_count`, `K.mode_item_status` once Task 2 no longer calls them (Task 2 deletes the callers).

- [ ] **Step 4: Update tests the spec reverses**

Every existing test that sets an item-level correction value (`with_item_mode`, `data.overrides.tighten`, …) and expects it to reach notes: rewrite it to set the value on the note, or delete it when it only proves the item level. Name each changed test in the commit message.

- [ ] **Step 5: Run the tests**

Run: `lua docs/superpowers/tests/pitch_correct_spec.lua 2>&1 | grep -E "FAIL|passed"`
Expected: only the pre-existing `help_tiles_are_the_sections_then_words_used` FAILs.

- [ ] **Step 6: Lint and commit**

Run: `luacheck "Pitch/Fancy_Pitch Correct.lua" docs/superpowers/tests/pitch_correct_spec.lua` → `0 warnings / 0 errors`.
Commit: `feat(pitch-correct): only edited notes are corrected; editing mode`

---

### Task 2: Top bar — values need a selection, Mode sets the editing mode

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` — TOP BAR CONTROLS (~18300–19430): `BAR_PILL_NONE`, `BAR_MODE`, `bar_view`, `draw_value`, `draw_mode`, `K.bar_write`, `K.reset_target`, `K.reset_reason`, `K.value_menu`, `draw_pill`'s menu
- Test: `docs/superpowers/tests/pitch_correct_spec.lua`

**Interfaces:**
- Consumes: `K.edit_mode_get`, `K.edit_mode_set`, `K.CORRECTION_KEYS` (Task 1)
- Produces: `K.bar_value_reason(key: string, sel_n: integer, inspector_reason: string|nil) -> string|nil` — `inspector_reason` first; then, for a correction key other than `correct_mode` with `sel_n == 0`, the "Select notes to edit" copy; else nil

- [ ] **Step 1: Write the failing tests**

```lua
test("bar_value_reason_nothing_selected", function()
  eq(S.K.bar_value_reason("tighten", 0, nil):find("Select notes to edit", 1, true) ~= nil, true)
  eq(S.K.bar_value_reason("retune_speed", 0, nil) ~= nil, true)
  eq(S.K.bar_value_reason("correct_mode", 0, nil), nil, "Mode stays usable")
  eq(S.K.bar_value_reason("separation", 0, nil), nil, "Separation stays usable")
  eq(S.K.bar_value_reason("tighten", 2, nil), nil)
  eq(S.K.bar_value_reason("tighten", 2, "Analyze an item first"), "Analyze an item first")
end)

test("bar_write_nothing_selected_writes_no_item_value", function()
  -- with a target item (existing fixture): S.K.bar_write("tighten", 0.5, {}, 0) leaves data.overrides nil
  -- S.K.bar_write("correct_mode", 2, {}, 0) sets S.K.edit_mode_get() == 2 and leaves the notes untouched
end)
```

Fill `bar_write_nothing_selected_writes_no_item_value` with the existing target-item fixture; reset the editing mode to 0 at the end.

- [ ] **Step 2: Run, see them fail**

Run: `lua docs/superpowers/tests/pitch_correct_spec.lua 2>&1 | grep -E "FAIL|passed"`
Expected: both new tests FAIL.

- [ ] **Step 3: Implement**

- `bar_view`: `view.disabled, view.reason` from `K.bar_value_reason(spec.key, sel_n, inspector_reason)`; nothing selected and a correction key → `view.blank = true` (shows `–`), `view.marked = false`.
- `draw_value`: a disabled view draws in `BeginDisabled` with its reason in the tooltip (the existing disabled path) and skips `K.value_menu`, double-click reset and drag writes.
- `K.bar_write`: `sel_n == 0` → `correct_mode` calls `K.edit_mode_set(v)`; Separation unchanged; other keys do nothing.
- `draw_mode`: nothing selected → index from `K.edit_mode_get()`, choosing calls `K.edit_mode_set(choice - 1)` and `set_status(string.format("Next edits use %s", K.MODES[choice]))` with **no** `apply_envelope_to_take`; its menu's Reset sets Natural the same way (no undo). Notes selected → as today (`K.bar_write` + `apply_envelope_to_take("Set Mode")`), Mixed when they differ. Tooltip scope lines from the Global Constraints copy; drop the `BAR_LEVELS` line for Mode.
- `BAR_PILL_NONE = "No notes selected"`; pill menu first line as in Global Constraints; remove the "Reset this item to defaults" entry (Task 3 removes its function).
- Delete `K.mode_item_status`, `K.mode_own_count`, `BAR_MODE.scope_item` and their callers.

- [ ] **Step 4: Run tests and lint**

Run: `lua docs/superpowers/tests/pitch_correct_spec.lua 2>&1 | grep -E "FAIL|passed"` → only the pre-existing failure. `luacheck .` → 0 warnings.

- [ ] **Step 5: Commit**

`feat(pitch-correct): values edit selected notes; Mode sets the editing mode`

---

### Task 3: Apply, defaults, Settings, Info

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` — `K.APPLY_ALL_KEYS` / `K.APPLY_NOTE_KEYS` (~17182), `K.apply_source` (~17195), `K.item_reset_values` / `K.reset_item_all` (~1440, ~17032), saved-defaults block (`DEFAULT_COPY`, `default_source`, `K.default_reason`, `K.set_track_default`, `K.sys_default_request`, ~18636–18790), `K.value_menu` (Apply entry), `K.ITEM_DEFAULTS_GRID` (~14545) and its two loops (~14646, ~14657), the Info modal Values rows (~12368)
- Test: `docs/superpowers/tests/pitch_correct_spec.lua`

**Interfaces:**
- Consumes: `K.CORRECTION_KEYS`, `K.ITEM_KEYS` (Task 1)
- Produces: `K.default_source_notes(keys: string[], sel_notes: table[], sel_n: integer) -> values: {[key]=number}, skipped: string[]` — `separation` from the open item; each correction key from the selected notes' `get_effective` value when every note's formatted value agrees (the bar's `spec.num` format), else listed in `skipped`; with `sel_n == 0` correction keys are omitted (not skipped)

- [ ] **Step 1: Write the failing tests**

```lua
test("apply_gives_key_scale_separation_only", function()
  local set = {}
  for _, k in ipairs(S.K.APPLY_ALL_KEYS) do set[k] = true end
  eq(set.separation and set.key_idx and set.scale_idx, true)
  for _, k in ipairs({ "correct_mode", "tighten", "tolerance", "retune_speed", "slide_in" }) do eq(set[k], nil, k) end
  eq(S.K.reset_item_all, nil, "Reset this item to defaults is gone")
end)

test("default_source_notes_agree_and_differ", function()
  -- two edited notes: tolerance 12 on both, tighten 0.2 and 0.6; open item separation 0.5
  -- values.tolerance == 12, values.separation == 0.5, values.tighten == nil, skipped == { "tighten" }
  -- sel_n == 0: values has only separation, skipped is empty
end)

test("settings_grid_has_no_mode", function()
  for _, row in ipairs(S.K.ITEM_DEFAULTS_GRID) do
    for _, id in ipairs(row) do eq(id ~= "mode", true) end
  end
end)
```

Fill `default_source_notes_agree_and_differ` with `join_note` notes and the existing target-item fixture.

- [ ] **Step 2: Run, see them fail**

Expected: the three tests FAIL.

- [ ] **Step 3: Implement**

- `K.APPLY_ALL_KEYS = { "separation", "key_idx", "scale_idx" }`; `K.APPLY_NOTE_KEYS = {}` and the code that clears notes' own values for given keys becomes dead: remove it. `K.value_menu` shows "Apply … to other items…" for Separation only.
- Remove `K.item_reset_values`, `K.reset_item_all` and every caller.
- Mode's value menu: no Set as System / Track Default entries and no Apply entry (Mode is not a default and not applied); Reset stays.
- Defaults: `default_source` → `K.default_source_notes(keys, sel_notes, sel_n)` (the bar's current selection). `K.default_reason` adds: every requested key skipped or omitted → `The selected notes differ on every value` (or, nothing selected and a correction key alone requested, the Task 2 "Select notes to edit" copy). `K.sys_default_request` adds the `Skipped (the selected notes differ): %s` line when `skipped` is not empty (names from `APPLY_LABEL` / `PARAM_LABELS`). Status lines name only saved keys (`K.apply_values_line` over the saved keys). `sys_title_all` becomes `Make these values your System Default?`.
- `K.ITEM_DEFAULTS_GRID = { { "sep", "tight" }, { "tol", "strength" }, { "slide" } }`; make both grid loops draw a row whose second cell is nil as one field.
- Info modal: replace the Values rows with the two Global Constraints strings; the Mode row text says Mode with nothing selected sets how your next edits are made.

- [ ] **Step 4: Run tests and lint**

Only the pre-existing failure; `luacheck .` clean.

- [ ] **Step 5: Commit**

`feat(pitch-correct): Apply and defaults follow the selection; Mode leaves the defaults`

---

### Task 4: Version, CHANGELOG, docs

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` header (`@version 2.35.0`, `@changelog`), `CHANGELOG.md`

- [ ] **Step 1:** `@version 2.35.0`; `@changelog` lines and a `CHANGELOG.md` `## [2.35.0]` Fancy Pitch Correct entry: Changed — values edit only the selected notes (Cmd/Ctrl+A for all); with nothing selected Mode sets how your next edits are made; a note is corrected only once you edit it, and keeps the values it started with; Apply to other items copies Key, Scale and Separation; Set as System / Track Default saves the values the selected notes share; Mode is no longer a saved default. Removed — Reset this item to defaults. Note — values stored on items by earlier versions are ignored: re-analyse.
- [ ] **Step 2:** `luacheck .` → 0 warnings; full test run → only the pre-existing failure.
- [ ] **Step 3:** Commit `chore(pitch-correct): v2.35.0`

---

### Task 5: Real REAPER check (main session, not a subagent)

Read `.agents/skills/reaper-screenshot/references/testing-protocol.md` and the memory note on real-REAPER limits first. Ask the user to prepare an analysed item (memory: they set up test states). Then, sweeping strays before and after each action:

- [ ] Open the script, nothing selected: the four correction values show `–` greyed with the "Select notes to edit" tooltip; pill reads `No notes selected`; Mode reads the editing mode. Screenshot.
- [ ] Pick Hard with nothing selected: status `Next edits use Hard`; the envelope does not change (`get_envelope_points` count before = after); no new undo point (`get_undo_state`).
- [ ] Ask the user to drag one note: it comes out Hard; others untouched.
- [ ] Ask the user to Cmd+A, then set Tighten: every note gets it; one undo point.
- [ ] Close the script; sweep strays. Report what was seen and what could not be checked.
