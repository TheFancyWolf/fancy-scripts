# Pitch Correct: Pitched Items in timeline order, fuller row menu — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

docs/design/pitch-correct-row-menu.md is Approved (2026-12-04, TheFancyWolf (in chat)). Implement it exactly. Do not invoke skills.

**Goal:** The Pitched Items list is ordered by item start (then track), and a row's right-click menu opens the row's item and offers the item commands of the top bar, "…" and Settings.

**Architecture:** One file, `Pitch/Fancy_Pitch Correct.lua`. `state.session_order` stays the single list every consumer reads; it is re-sorted in place of being appended-only, once per project change or when its length changes, never per frame. The row menu keeps its `##row_menu` popup in `K.draw_items_body`; the item entries are one function defined in the top bar controls block (where the Apply and Default entries live) and called from the popup. A right-click is one more deferred row action (`kind = "menu"`).

**Tech Stack:** Lua 5.4, ReaScript, ReaImGui. Unit tests: `docs/superpowers/tests/pitch_correct_spec.lua` (loads the script with `FANCY_PITCH_TEST = true`; run `lua docs/superpowers/tests/pitch_correct_spec.lua` from the repo root). Lint: `luacheck .`.

**Spec:** `docs/design/pitch-correct-row-menu.md`

## Global Constraints

- Sort keys, in order: item start (`D_POSITION`) ascending; track number (`IP_TRACKNUMBER`) ascending; the order the rows had. Rows whose item is missing go last, in the order they had.
- The sort runs when `GetProjectStateChangeCount` moved (inside `sync_with_project`, so not while an analysis or batch runs) or when `#state.session_order` changed; never per frame.
- Menu order and labels (exact): `Rename…` (`Double-click`) · `Bypass` ─ `Re-Analyze…` or `Analyze Selected Items (N)…` · `Find Range and Key Again` · the "…" Reset label ─ `Apply to Other Items…` · `Set as System Default…` · `Set as Track Default` ─ `Remove Item…` or `Remove N Items…` · `Clear This Track…` · `Clear All Items (N)…`.
- A disabled entry has its reason in its tooltip (`K.menu_entry`); missing item: `item not in project` on every entry but Remove and Clear All Items.
- No new undo label, status message, ExtState key or confirm: every entry calls the function its other route calls.
- Every entry keeps a stable `###` ID. No raw colours, sizes or spacing. Every variable `local`; `reaper.*` never aliased.
- Version `2.46.0`; `@changelog` and a CHANGELOG entry under `[Unreleased]`.

## Review Focus

1. Two takes of one item, or two items at the same start on one track, must keep a steady order from one sort to the next (no flicker): test `order_ties_keep_their_order` (Task 1).
2. A deleted item's row must not jump around between sorts and must return to its place on undo: test `order_missing_last_in_order` (Task 1) plus the live check (Task 3).
3. Right-click on the already open row must not reload it (its note selection decides the Reset label): test `row_menu_keeps_open_item` (Task 2).
4. Right-click on row D with rows A, B, C selected must leave only D selected in REAPER, or Re-Analyze opens the batch card for A, B, C: test `row_menu_sel_outside` (Task 2) plus the live check.
5. Right-click on a missing item's row must open nothing and offer only Remove and Clear All Items: live check (Task 3).

---

### Task 1: Timeline order

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` — new functions next to `K.row_sel_sync` (~13487); `sync_with_project` (~5949); `loop_body` right after its `sync_with_project()` call (~21536); `main` before it picks the first item to open (~21946)
- Test: `docs/superpowers/tests/pitch_correct_spec.lua`

**Interfaces:**
- Produces: `K.order_sorted(order, keys) -> table` (pure: `order` an array of guids, `keys[guid] = { pos = number, track = number }` or nil for a missing item; returns a new array); `K.session_order_refresh(force)` (sorts `state.session_order` when `force`, `state.order_dirty` or its length differs from `state.order_n`; then clears the flag and stores the length).

- [x] **Step 1: Failing tests** `order_by_start`, `order_same_start_by_track`, `order_ties_keep_their_order`, `order_missing_last_in_order`, `order_empty` on `K.order_sorted`: `{ "c", "a", "b" }` with pos 30 / 10 / 20 gives `a b c`; same pos, tracks 3 / 1 / 2 gives `a b c` by track; identical keys keep the input order; guids without a key come last in input order; `{}` gives `{}`.
- [x] **Step 2:** Run the spec: the five fail (`K.order_sorted` is nil).
- [x] **Step 3:** Implement `K.order_sorted` (decorate with the input index, `table.sort` with a total order) and `K.session_order_refresh` (keys from `resolve_take_by_guid(guid, true)` → `K.take_item` → `D_POSITION`, `GetMediaItem_Track` → `IP_TRACKNUMBER`; a take or item that does not resolve has no key).
- [x] **Step 4:** `sync_with_project` sets `state.order_dirty = true` once it knows the count moved; `loop_body` calls `K.session_order_refresh()` right after `sync_with_project()`; `main` calls `K.session_order_refresh(true)` after the startup scan.
- [x] **Step 5:** Run the spec: all pass. `luacheck .` clean.

### Task 2: Row menu

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` — `BODY` strings (~13690); `K.draw_items_body` (right-click detection after the power icon and the name; the `##row_menu` popup, ~14448); `K.run_row_action` (~14581); `K.request_clear_track_confirm` and the Settings Clear This Track tooltip (~13774, ~16599); `draw_header`'s Reset label (~20251); `K.apply_menu_item`, `K.default_menu_items` (~20596, ~20833); `K.INFO_SECTIONS` "Right-click a row" (~13854)
- Test: `docs/superpowers/tests/pitch_correct_spec.lua`

**Interfaces:**
- Consumes: `state.session_order` in timeline order (Task 1).
- Produces:
  - `K.row_menu_keeps_sel(row_sel, guid) -> boolean` (pure: true when `guid` is in `row_sel` and `row_sel` holds two or more rows).
  - Row action `{ kind = "menu", guid, take }`: when `K.row_menu_keeps_sel` is false, `state.row_sel = { [guid] = true }`, anchor = guid, mirrored to REAPER (`K.mirror_row_sel_to_arrange`), no arrange scroll. In both cases `switch_active_target(guid, take)` only when `guid ~= state.target_take_guid`, then `state.row_sel_target = state.target_take_guid`.
  - Row action `{ kind = "clear_track", guid }` → `K.request_clear_track_confirm(K.take_track(guid))`.
  - `K.request_clear_track_confirm(track)`: `track` optional, default `K.clear_track_target()`.
  - `K.clear_track_tip(track) -> reason, tip` (what Settings' button shows today: `nil, "Clears the N items on …"` / `nil, "Forgets the range and key heard on …"` / `"Nothing saved on track …", nil`); Settings and the menu both use it.
  - `K.reset_menu_label(has_notes) -> label, sel_n, note_n` (the "…" Reset label; `draw_header` uses it).
  - `K.apply_menu_item(mctx, text, keys, reason)` and `K.default_menu_items(mctx, keys, reason)`: `reason` optional, disables the entries with that tooltip.
  - `K.row_menu_item_entries(mctx, reason)`: draws Analyze, Find Range and Key Again, Reset, a separator, Apply, the two Default entries for the open item; `reason` non-nil (missing item, or the row is not the open item yet) draws them all disabled with it. Analyze: `K.batch_peek(now).n >= 2` → `Analyze Selected Items (N)…` → `K.form_card_open()`; else `Re-Analyze…` / `Analyze` → `K.request_analyze()`, tooltip `K.analyzed_with_tip`.
- The popup closes itself when its row was the open item on an earlier frame and no longer is (`K.row_menu_seen`, the guid it was drawn open for; cleared by a `menu` row action).

- [x] **Step 1: Failing tests** `row_menu_sel_inside` (`{a,b}`, `a` → true), `row_menu_sel_outside` (`{a,b}`, `c` → false), `row_menu_sel_single` (`{a}`, `a` → false); `row_menu_keeps_open_item` (with `state.target_take_guid = "a"` and a selected note, `K.run_row_action({ kind = "menu", guid = "a" })` leaves `state.selected_notes` as it was and `state.row_sel` = `{ a = true }`); `reset_menu_label` (no notes → `"Reset"`, 0, 0).
- [x] **Step 2:** Run the spec: they fail.
- [x] **Step 3:** Implement the interfaces above; Bypass is drawn in the popup itself (`toggle_take_pitch_bypass(take_obj)`, ticked when bypassed, disabled with the missing reason).
- [x] **Step 4:** Copy: `BODY.menu_bypass = "Bypass"`, `BODY.menu_clear_track = "Clear This Track…"`, `BODY.menu_apply = "Apply to Other Items…"` (the header's `HDR_APPLY_ALL` reads it); row tooltip's last paragraph gains `Right-click for the item's menu`; Help row → `Row menu: rename, bypass, analyze again, reset, apply or save its values, remove, clear its track or all items`.
- [x] **Step 5:** Run the spec: all pass. `luacheck .` clean.

### Task 3: Version, changelog, real REAPER

- [x] **Step 1:** `@version 2.46.0`, `@changelog`, CHANGELOG entry.
- [x] **Step 2:** Real REAPER (`reaper-screenshot` testing protocol): relaunch, capture the list (order matches the row positions shown), right-click a row (capture the menu), right-click inside a multi-selection (capture), Esc. Run only commands that change nothing or are undone (Bypass on and off). Report what was not checked.

### Task 4: Solo button on rows (added the same day)

docs/design/pitch-correct-row-solo.md is Approved (2026-12-04, TheFancyWolf (in chat)).

- [x] **Step 1:** Tests `solo_plan_off_to_on`, `solo_plan_nothing_else_soloed`, `solo_plan_on_to_off`, `solo_status_text`, `row_solo_toggle_writes_one_undo_block`.
- [x] **Step 2:** `K.solo_plan(solos, at)`, `K.solo_status(name, on, others)`, `K.row_track_soloed(guid)`, `K.row_solo_toggle(guid)` (one undo block: "Solo Track Alone: <track>" / "Unsolo Track: <track>"); row action `{ kind = "solo", guid }`.
- [x] **Step 3:** The button in `K.draw_items_body` after the power icon (`Theme.icon_btn`, 24 px target); the name and detail line start one target plus `xs` further right; `BODY.solo_letter`, `tip_solo_off`, `tip_solo_on`; Help > Buttons & Icons row.
- [x] **Step 4:** Spec and `luacheck .` pass; checked in real REAPER (solo, unsolo, undo).

### Task 5: Cmd-click adds to the solo, yellow chip (added the same day)

The amendment "Cmd-click and REAPER's solo yellow" of docs/design/pitch-correct-row-solo.md is approved (2026-12-04, TheFancyWolf (in chat)).

- [x] **Step 1:** Tests `solo_plan_add`, `solo_plan_add_on_lit_unsolos_it`, `solo_status_added`, `row_solo_toggle_add_keeps_other_solos`, `panel_on_color_takes_the_colour_to_try`.
- [x] **Step 2:** `K.solo_plan(solos, at, add)` (returns `add`, `total` too), `K.solo_status(name, on, others, total)`, `K.row_solo_toggle(guid, add)` (undo label "Solo Track: <track>" for an add); row action `{ kind = "solo", guid, add }`, `add` = `Mod_Ctrl` held at the click.
- [x] **Step 3:** `K.panel_on_color(P, surface, want)`: `want` defaults to the accent; the Solo chip passes `P.yellow`. Tooltip line and Help row.
- [x] **Step 4:** Spec and `luacheck .` pass; checked in real REAPER (add, unsolo, tooltip, two rows of one track lit).

### Task 6: The power icon and Solo act on the selected rows (2026-12-05)

Asked in chat on 2026-12-05; written up in docs/design/pitch-correct-row-solo.md ("the power icon and Solo act on the selected rows").

- [x] **Step 1:** Tests `row_group_of_a_click`, `bypass_plan_follows_the_clicked_row`, `bypass_status_and_label`, `rows_bypass_toggle_writes_the_selection_as_one_undo_block`, `solo_plan_group_alone`, `solo_plan_group_add_and_off`, `solo_status_group`, `row_solo_toggle_solos_the_selected_rows_tracks`.
- [x] **Step 2:** `K.row_group(row_sel, guid, order)`, `K.bypass_plan(states, n, at)`, `K.bypass_status`, `K.bypass_undo_label`, `K.rows_bypass_toggle(guid)`; `K.take_bypass_env`, `K.env_bypass_flip`, `K.take_bypass_flip` (the chunk write of `toggle_take_pitch_bypass` without its undo block); `K.solo_plan(solos, at, add, group)` (returns `n`), `K.solo_status(..., n)`, `K.solo_undo_label(name, on, add, n)`.
- [x] **Step 3:** Row action `{ kind = "bypass", guid }` from the power icon and the menu's Bypass; group tooltips; Help row.
- [x] **Step 4:** Spec and `luacheck .` pass; checked in real REAPER with six rows selected.
