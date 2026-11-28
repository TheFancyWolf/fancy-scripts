# Design: Fancy Pitch Correct — Right-click Menus

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the six menus are popups of that window (same archetype)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat)

## Summary

The six right-click menus get one consistent style: Title Case entries, no secondary text lines, no repeated names, keyboard shortcuts in the right-hand column only, and the reason for a disabled entry in its hover tooltip. The note menu becomes the most complete one. It lists the note commands with their keys first, then the note's values in the same label | control | ↺ rows the analysis card and Settings use, then the note's name on the last line. Bypass in the note menu and the B key both act on every selected note. The pitch point, top-bar value, selection pill, Key / Scale and Pitched Items row menus are trimmed and aligned with each other. The primary display stays the canvas, and the primary action of each menu is its first entry. Approved mockup: `.superpowers/mockups/pitch-correct-context-menus.html` (round 2, with the full-width value rows).

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Note menu → Bypass (B) — now every selected note, via `K.note_action("bypass")` | take, notes | pitch envelope, take data | take data, inside the undo block | Y: one undo block ("Bypass Notes" / "Unbypass Notes"); the model reloads on the state change |
| Note menu → Snap to Semitone (S), Quantize to Scale (Q), Reset to Original Pitch (R) — new entries, the existing commands | take, notes, key/scale | pitch envelope, take data | take data | Y: existing undo blocks ("Snap Note to Semitone", "Quantize Pitch to Scale", "Reset Pitch Correction") |
| Note menu → Split at Edit Cursor (X), Merge Selected Notes (M) — new entries, existing commands | take, notes, edit cursor | pitch envelope, take data | take data | Y: "Split Note", "Merge Notes" |
| Note menu → Move Edit Cursor to Note (C) — new entry | note times, item position | edit cursor | none | n/a: navigation, no undo point (as the C key today) |
| Note menu → Add Pitch Point Here, Reset Pitch Points (N) — unchanged | note, frames | envelope, take data | take data | Y: as today |
| Note menu → Mode, Tighten, Tolerance, Strength, Slide In rows — drag, type, ↺ (new), double-click reset (as today) | notes, item values | envelope, take data | take data | Y: "Adjust <name>", "Set Mode", "Reset <name>"; Esc during a drag reverts with no write (as today) |
| Pitch point menu → Offset with ↺ (replaces the Reset Point entry), Remove Point | point | envelope, take data | take data | Y: "Move Pitch Point", "Reset Pitch Point", "Remove Pitch Point" |
| Top-bar value menu → Reset to Item Value / Reset to Default, Apply to Other Items…, Set as System Default…, Set as Track Default, Clear Track Default (added here) | item, notes, track default | as today | System Default: ExtState (confirm, as today); Track Default: track P_EXT | as today: Reset/Track Y; System Default N (ExtState) so it keeps its confirm |
| Selection pill menu — same entries without the "Edits go to…" line | as today | as today | as today | as today |
| Key / Scale menu → Find Range and Key Again (added here, still in "…"), Apply Key and Scale to Other Items… | as today | as today | as today | as today |
| Pitched Items row menu → Rename…, Show in Arrange (new), Remove Item… / Remove N Items… (one entry), Clear All Items (N)… | session list, items | Show: item selection, arrange view; Remove/Clear: as today | Remove/Clear: as today | Show: Y for the selection (one undo block "Show Item in Arrange"); the view scroll is not undoable in REAPER and needs none. Remove/Clear: as today (confirm) |

## References

- Native REAPER analogues: the MIDI editor's right-click note menu (commands with their shortcuts in the right column), the arrange view item menu (acts on the selection when you right-click inside it), and REAPER's checkmarked menu toggles. CN6: right-click opens the menu; HC2/HC3 gestures on the value rows; no Alt/Shift repurposed.
- Redesigns only: baseline capture: the user's two screenshots in this session (note menu, top-bar value menu for Slide In); the other four menus are code-only (no REAPER test state was set up). `ds-lint.py` baseline: not available. It stops with "theme.lua palette drifted from ds-lint's port of build_palette" (a tooling issue, recorded in Open questions).

## Context and job stories

Confirmed in chat through two mockup rounds, which served as checkpoint 2b: the menus pop up over the floating or docked main window, are used every few minutes while editing, often with playback running, and mostly with the mouse while the keys stay in use.

1. When I right-click a note mid-edit, I want every command for it in one place with its key beside it, so I can act now and learn the key for next time.
2. When I have three notes selected and right-click one, I want Bypass, the commands and the values to act on all three, the same as the keys do, so I don't have to check what a menu entry will reach.
3. When a note has its own value, I want to see it at a glance and put it back in one click, the way I do in Settings, so I don't have to remember that double-click resets.
4. When I right-click a top-bar value, I want short entries without the value's name repeated, so the menu stays narrow and quick to read.
5. When I right-click a Pitched Items row, I want one Remove that follows my selection and a way to find the item in the arrange view.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | the canvas, the note action bar, the top-bar values (unchanged) | every edit |
| 2 one disclosure away | all six menus and their entries, in the order below | several times a minute to a few times per session; every entry also has a key, a bar button or a top-bar control |
| 3 Settings | System / Track defaults (also reachable from the menus, as today), Clear Data | a few times per project |

## Information architecture

Each menu is one disclosure level (IA2). The value rows' typed entry stays the only second level, as today. Order inside each menu, top to bottom; `─` is a separator:

1. **Note menu:** Bypass ✓ (B) ─ Snap to Semitone (S) · Quantize to Scale (Q) · Reset to Original Pitch (R) ─ Split at Edit Cursor (X) · Merge Selected Notes (M) · Move Edit Cursor to Note (C) ─ Add Pitch Point Here (Double-click) · Reset Pitch Points (N) ─ Mode · Tighten · Tolerance · Strength · Slide In (label | control | ↺) ─ the note's name, e.g. "C4 +0¢ · In Scale".
2. **Pitch point menu:** "Pitch Point" (header) ─ Offset (label | control | ↺) ─ Remove Point.
3. **Top-bar value menu:** Reset to Item Value (notes selected) or Reset to Default (none) · Apply to Other Items… ─ Set as System Default… · Set as Track Default · Clear Track Default.
4. **Selection pill menu:** Apply to Other Items… ─ Set as System Default… · Set as Track Default · Clear Track Default ─ Reset Item to Defaults.
5. **Key / Scale menu:** Find Range and Key Again · Apply Key and Scale to Other Items….
6. **Pitched Items row menu:** Rename… (Double-click) · Show in Arrange ─ Remove Item… or Remove N Items… ─ Clear All Items (N)….

Removed: the note menu's header line, the "(N notes)" suffixes, the [note]/[item]/[default] tags, the pitch point menu's Reset Point entry (the ↺ does it), the pill's "Edits go to…" line, the separate Remove This Item / Remove Selected Items entries, and every inline reason.

## Wireframes

The menus are popups sized to their content, so the window's width does not change them. The one width case is a menu near the window or screen edge: ImGui moves the popup so it stays inside the viewport, as today.

Note menu (one selected note, or several: identical):

```
┌──────────────────────────────────────┐
│ ✓ Bypass                          B  │
├──────────────────────────────────────┤
│   Snap to Semitone                S  │
│   Quantize to Scale               Q  │
│   Reset to Original Pitch         R  │
├──────────────────────────────────────┤
│   Split at Edit Cursor            X  │
│   Merge Selected Notes            M  │   ← greyed when it cannot run
│   Move Edit Cursor to Note        C  │
├──────────────────────────────────────┤
│   Add Pitch Point Here  Double-click │
│   Reset Pitch Points (2)             │
├──────────────────────────────────────┤
│ Mode      ▌[Natural            ▾] ↺ │   ← ▌ accent edge + lit ↺: the note's own value
│ Tighten    [ 0%                 ] ↺ │   ← dim ↺: uses the item's value
│ Tolerance  [ 8 ¢                ] ↺ │   ← whole row dim while Tighten is 0%
│ Strength   [ 100%               ] ↺ │
│ Slide In  ▌[ 35%                ] ↺ │
├──────────────────────────────────────┤
│ C4 +0¢ · In Scale                    │
└──────────────────────────────────────┘
```

The controls fill the width between the label column and the ↺, so the ↺ column ends at the shortcut column's right edge. The menu is as wide as its widest entry ("Add Pitch Point Here  Double-click"), and the value controls take what is left. The range fill on each control stays as today (`K.value_fill`).

Pitch point menu:

```
┌───────────────────────────────┐
│ Pitch Point                   │
├───────────────────────────────┤
│ Offset ▌[ +35 ¢            ] ↺│
├───────────────────────────────┤
│   Remove Point                │   ← greyed for points the analysis found
└───────────────────────────────┘
```

Top-bar value menu, selection pill menu, Key / Scale menu, row menu:

```
┌──────────────────────────┐  ┌──────────────────────────┐
│ Reset to Item Value      │  │ Apply to Other Items…    │
│ Apply to Other Items…    │  ├──────────────────────────┤
├──────────────────────────┤  │ Set as System Default…   │
│ Set as System Default…   │  │ Set as Track Default     │
│ Set as Track Default     │  │ Clear Track Default      │
│ Clear Track Default      │  ├──────────────────────────┤
└──────────────────────────┘  │ Reset Item to Defaults   │
                              └──────────────────────────┘
┌─────────────────────────────────────┐  ┌──────────────────────────────┐
│ Find Range and Key Again            │  │ Rename…         Double-click │
│ Apply Key and Scale to Other Items… │  │ Show in Arrange              │
└─────────────────────────────────────┘  ├──────────────────────────────┤
                                         │ Remove 3 Items…              │
                                         ├──────────────────────────────┤
                                         │ Clear All Items (12)…        │
                                         └──────────────────────────────┘
```

Long names: no menu entry holds a user-provided name any more, so nothing truncates. The note's name line is at most "C#4 -50¢ · Out of Scale".

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Note menu | empty | n/a: it opens only on a note | ST6 |
| Note menu | working | n/a: every entry finishes at once; the menu closes on a command | ST3 |
| Note menu | error | a command that is refused at run time (e.g. Split with the cursor at the note's very edge) posts its existing status message, as the key and the bar do | ST7 |
| Note menu | disabled with reason | Merge greyed when fewer than two notes are selected or they are not next to each other; Split greyed when the edit cursor is outside the note; Add Pitch Point Here and Reset Pitch Points greyed as today. The reason is in each entry's tooltip, shown on the disabled entry (`HoveredFlags_AllowWhenDisabled`). Tolerance row dim while Tighten is 0% (still editable, as today's mode-unused dim) | EP2 |
| Note menu | overflow / long names | none: fixed command labels; the value controls take the width left | LG4 |
| Note menu | missing dependency | n/a | HI7 |
| Note menu | Fancy Dark / Match Theme | the accent edge, the lit/dim ↺ and the dim row come from the palette (`accent`, `text`, `text_dim`) in both modes | CL4 |
| Pitch point menu | disabled with reason | Remove Point greyed for a detected point; tooltip "Only points you added can be removed." The ↺ is dim and disabled at 0¢ | EP2 |
| Pitch point menu | error | the point is gone (undo, reload): the menu closes, as today | ST7 |
| Value / pill menus | disabled with reason | Reset greyed when the value is already what Reset would give; Set as System/Track Default greyed when already the default; Clear Track Default greyed when the track has none; Apply greyed when there is no other pitched item or an analysis runs. Each reason is in the tooltip (today's reason strings, moved) | EP2 |
| Key / Scale menu | disabled with reason | Find Range and Key Again greyed with `K.find_again_reason` in the tooltip; Apply as today | EP2 |
| Row menu | disabled with reason | Rename greyed for a missing item (tooltip "item not in project"); Show in Arrange greyed for a missing item (same reason) | EP2 |
| Row menu | working | while an analysis runs the rows are locked and the menu does not open, as today | ST3 |
| All menus | missing dependency | n/a | HI7 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Bypass (note menu) | click toggles: if every selected note is bypassed, turn bypass off on all; otherwise bypass all (`K.note_action("bypass")`, the same path as B). Checkmark shown when every selected note is bypassed. The menu closes | — | — | — | "Bypass Notes" / "Unbypass Notes" | undoable; status message as B posts |
| Snap · Quantize · Reset to Original Pitch | click runs `K.note_action` / `reset_selected_note` on the selection; the menu closes | — | — | — | existing labels | undoable, status as the keys |
| Split at Edit Cursor | click runs `K.note_action("split", menu note)` | — | — | — | "Split Note" | undoable |
| Merge Selected Notes | click runs `K.note_action("merge")` | — | — | — | "Merge Notes" | undoable |
| Move Edit Cursor to Note | click runs `K.note_action("cursor", menu note)` | — | — | — | none (navigation) | n/a |
| Mode row | combo as today; ↺ (lit when the note has its own mode) drops the note's mode on every selected note | the item's mode | mode names | n/a: discrete | "Set Mode" / "Reset Mode" | undoable |
| Tighten · Tolerance · Strength · Slide In rows | `param_drag` as today: drag, Cmd-drag fine (HC2), double-click reset, Cmd-click type (HC3). ↺ click = the double-click reset. Writes to every selected note when the menu's note is one of them (as today). No wheel: the canvas under the popup scrolls (EF1) | the item's value (↺ target) | %, ¢ as today | `AlwaysClamp` as today | "Adjust <name>" / "Reset <name>" | undoable; Esc mid-drag reverts with no write |
| Offset row (point menu) | `param_drag` as today; ↺ = reset to 0¢ (dim and disabled at 0¢) | 0¢ | "+35 ¢" | ±`K.POINT_MAX_ST` | "Move Pitch Point" / "Reset Pitch Point" | undoable |
| Remove Point | click as today | — | — | — | "Remove Pitch Point" | undoable |
| Value menu / pill menu entries | click as today | — | — | — | as today | System Default keeps its confirm (ExtState, HC4); the rest are undoable |
| Find Range and Key Again (Key / Scale menu) | click runs `K.find_again_request()` | — | — | — | as today | as today |
| Show in Arrange (row menu) | click: select the row's item in REAPER (or every selected row's item when the clicked row is in the selection) and scroll the arrange view horizontally so the first one is in view (`GetSet_ArrangeView2`), keeping the zoom | — | — | — | "Show Item in Arrange" (the selection change only) | undoable |
| Remove Item… / Remove N Items… | click inside the row selection (2+ rows) → `K.request_remove_selected_confirm()`; otherwise selects the clicked row and → `request_remove_confirm(guid)` | — | — | — | as today | confirm as today |
| Clear All Items (N)… | as today | — | — | — | as today | confirm as today |

Keyboard map: unchanged. HC5: Esc closes the innermost popup first (a typed entry, then the menu), as each menu does today through `ImGui_Shortcut`; Esc during a value drag reverts it. HC6: Space is not forwarded while a popup is open, as today. The shortcut column only shows keys that already exist; the Shortcuts list (HP1) gets its "Right-click a note" row updated to "Note menu: bypass, note commands, values, pitch points". No new keys, so EP6 is unaffected.

## Copy deck

| Where | String |
|---|---|
| labels | Note menu: `Bypass` · `Snap to Semitone` · `Quantize to Scale` · `Reset to Original Pitch` · `Split at Edit Cursor` · `Merge Selected Notes` · `Move Edit Cursor to Note` · `Add Pitch Point Here` · `Reset Pitch Points (2)` · `Mode` · `Tighten` · `Tolerance` · `Strength` · `Slide In` · name line `C4 +0¢ · In Scale` / `· Out of Scale`. Shortcut column: `B` `S` `Q` `R` `X` `M` `C` `Double-click` |
| labels | Point menu: `Pitch Point` · `Offset` · `Remove Point`. Value menu: `Reset to Item Value` / `Reset to Default` · `Apply to Other Items…` · `Set as System Default…` · `Set as Track Default` · `Clear Track Default`. Pill: the same plus `Reset Item to Defaults`. Key / Scale: `Find Range and Key Again` · `Apply Key and Scale to Other Items…`. Row: `Rename…` (`Double-click`) · `Show in Arrange` · `Remove Item…` / `Remove 3 Items…` · `Clear All Items (12)…` |
| tooltips | ↺ lit: "Back to the item's value." ↺ dim: "Uses the item's value." Offset ↺: "Back to 0¢." Value rows keep today's tooltips, scope line included ("Changes the 3 selected notes."), with the [note]/[item]/[default] lines removed. Disabled reasons, moved from beside the entry into its tooltip: "Already the system default" · "Already the track default" · "No track default" · "The item has no track" · "No other pitched items" · "Already at the defaults" · "Already at the item's value" (new) · "Select at least 2 notes next to each other" (new, Merge) · "Put the edit cursor inside the note first" (new, Split) · "Only points you added can be removed." · "item not in project" |
| empty / error / confirm | unchanged: the existing confirms (remove, wipe, Apply, System Default) and status messages |
| status messages | unchanged; Show in Arrange posts none (the arrange view moving is the feedback) |
| undo labels | as today, plus "Show Item in Arrange" and "Reset Mode" |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| menu entries, separators, checkmark, shortcut column | `reaper.ImGui_MenuItem` (stock), `reaper.ImGui_Separator` | theme push defaults |
| disabled reasons | `Theme.tooltip` with `HoveredFlags_ForTooltip \| HoveredFlags_AllowWhenDisabled` | — |
| value row label | `reaper.ImGui_TextColored` | `text_dim` |
| value row control | `param_drag` + `K.value_fill` (script helpers, as today); Mode: `Theme.combo` | width from the content region; gaps from `Theme.layout` (no fixed 120) |
| ↺ | `Theme.icon_btn` with `K.icon_reset` (as the form rows' `reset_icon`) | `text` lit, `text_dim` via `GetColorEx` when disabled |
| changed edge | `K.changed_edge` | `accent` |
| dim Tolerance row | push `Col_Text` | `text_dim` |
| "Pitch Point" header, note name line | `Theme.push_font` / `Theme.pop_font` | `fonts.medium_bold` (as today's header) |
| palette | `Theme.get_palette` | — |

## Library proposals

None. The label | control | ↺ row reuses `K.icon_reset`, `K.changed_edge` and the `reset_icon` pattern from `K.form_rows_draw`. If the implementer finds the menu rows and the form rows share enough, factoring the ↺ into one script-level helper is an implementation choice, not a Library change.

## Acceptance criteria

- ST1: each command's result is visible on the canvas; each value row shows its value and whether it is the note's own (↺, accent edge).
- ST2: commands post the same status messages as their keys.
- ST3: n/a: nothing long-running starts from a menu.
- ST4: counts in labels ("Reset Pitch Points (2)", "Remove 3 Items…", "Clear All Items (12)…") are live.
- ST5: n/a: no background job.
- ST6: n/a: each menu opens only on an object.
- ST7: run-time refusals post the existing messages; a vanished point closes its menu.
- UC1: every write is one undo block with the label in the interaction spec.
- UC2: Esc closes the menu; Esc mid-drag cancels the edit.
- UC3: after Cmd+Z the model reloads on the state change (as today).
- UC4: only Show in Arrange changes REAPER's item selection, which is what it is for; row clicks already do.
- UC5: value rows commit on release, not per frame (as today).
- EP1: Remove, Clear All and System Default keep their confirms.
- EP2: every disabled entry and the disabled ↺ have their reason in a tooltip shown on the disabled item.
- EP3: value rows keep `AlwaysClamp`.
- EP4: every entry keeps a stable `###` ID independent of its counted label.
- EP5: entries never hide by state; they grey out. Reset to Item Value / Reset to Default and Remove Item… / Remove N Items… are one entry whose label follows the selection, as today's Reset does.
- EP6: n/a: no new key.
- CN1: stock MenuItem/Separator; `param_drag`, `Theme.combo`, `Theme.icon_btn`; no new widget.
- CN2: no raw colours or sizes; the hardcoded `PushItemWidth(…, 120)` in the note and point menus is removed.
- CN3: every helper named exists.
- CN4: Title Case across all six menus; "Strength" and the value order match the top bar; "Reset to Original Pitch" matches the Shortcuts list's Reset meaning.
- CN5: Help's Shortcuts row for the note menu is updated in the same change.
- CN6: right-click menus; keys in the shortcut column as REAPER's menus do.
- RC1: keys shown next to their commands (recognition over recall).
- RC2: no internal words; the [note]/[item]/[default] tags are gone.
- HP1: the Shortcuts list mentions the note menu's new contents.
- EF1: value rows: no wheel adjust (the canvas scrolls); Cmd-drag fine; double-click and ↺ reset.
- EF2: n/a: no keys pass through a popup.
- EF3: canvas gestures unchanged.
- IA1: commands are Tier 2 here and keep their Tier 1 routes (keys, note action bar).
- IA2: one disclosure level per menu (plus the typed entry, as today).
- IA3: each menu's first entry is its most frequent action.
- IA4: no debug entries.
- LG1: entries grouped by kind with separators (toggle, pitch commands, edit commands, pitch points, values, name).
- LG2: value rows share one label column, control column and ↺ column.
- LG3: value controls fill the width left by the label and ↺ columns; the ↺ ends at the shortcut column's right edge.
- LG4: no user names in entries; nothing truncates.
- MT1: ↺ uses the form rows' size (`reset_w` derived from the frame height).
- MT2: n/a: no new DrawList control.
- CL1: shortcut column and dim labels use `text_dim` on `panel`, as menus do today.
- CL2: "own value" is the ↺ state and the accent edge (shape plus colour), not colour alone.
- CL3: accent keeps its meaning (changed from inherited).
- CL4: checked in Fancy Dark and Match Theme.
- DV1: n/a: excluded for this archetype.
- HI1: each menu stays in its existing Begin/EndPopup pair.
- HI2: n/a: no new window.
- HI3: n/a: no toolbar change.
- HI4: no new ExtState.
- HI5: disabled tests are cheap per frame (selection count, contiguity of selected indices, cursor vs note times).
- HI6: IDs unique per menu (`###cm_*`, `###pt_*`, `###menu_*`).
- HI7: n/a: no new dependency.
- RB9: n/a: popups, not modals.
- AR1: n/a: no default changed.
- AR2: value rows follow the form rows' label | control | ↺ layout.
- AR5: n/a: no count-bearing primary button.
- HC1: as CL1; the dim Tolerance row is a disabled-looking state but stays editable, so its text keeps `text_dim` (≥ 4.5:1 on `panel` in Fancy Dark, to be measured in Match Theme).
- HC2: value rows: Cmd-drag fine, `NoInput | NoSpeedTweaks` as today.
- HC3: value rows: double-click resets, Cmd-click types, right-click on the canvas still opens the menu.
- HC4: undoable entries have no confirm and post a status; Remove/Clear/System Default keep theirs.
- HC5: Esc innermost first, through `ImGui_Shortcut`.
- HC6: unchanged: Space not forwarded while a popup is open.

## Amendments after the first build (2026-11-28, TheFancyWolf in chat)

These replace the matching parts of the sections above.

- **Note menu, shorter.** Snap to Semitone, Quantize to Scale, Split at Edit Cursor, Merge Selected Notes and Move Edit Cursor to Note are removed: they are on the note action bar with their keys, and the menu was too tall. The menu now reads: Bypass (B) · Reset to Original Pitch (R) ─ Add Pitch Point Here · Reset Pitch Points (N) ─ the value rows ─ the note's name. The Help row reads "Note menu: bypass, reset, pitch points, values".
- **Clear Track Default only in Settings.** It is removed from the top-bar value menu and the selection pill menu. Settings > Item Value Defaults gets a **Clear Track Default** button beside Restore Factory Defaults… (same quiet style; on the same line when it fits, else below). It is disabled with its reason in the tooltip ("No track default", "The item has no track", or analysing), and runs the existing `K.clear_track_default` (one undo point, status message).
- **Range box menu (new).** Right-click the read-only Range box in the top bar: **Find Range and Key Again** (as in "…" and the Key / Scale menu) and **Analyze** / **Re-Analyze…** (the analysis settings, where Vocal Range is chosen). Each is disabled with its reason in the tooltip. Esc closes it (HC5).
- **Pitched Items row menu.** It is drawn after the row's own style is popped (no item spacing, transparent hover fill, row text colour and font), so its spacing and hover highlight match the other menus.

- **Show in Arrange scrolls vertically too.** After the horizontal scroll it selects the item's track alone, runs REAPER's "Track: Vertical scroll selected tracks into view" (40913) and puts the user's track selection back, inside the same undo block. This replaces the open question below about vertical scrolling.
- **Note menu keys right-aligned.** The key of each note menu entry is drawn flush with the menu's right edge, where the value rows' ↺ end.
- **Rows under an open menu take no hover.** The Pitched Items rows draw their hover fill only while the list itself is hovered, not while the row menu covers it.

- **Show in Arrange removed from the row menu; a plain row click does it.** A plain click on a Pitched Items row (which already makes it the active item and selects it in REAPER) also scrolls the arrange view to the item when it is out of view: sideways keeping the zoom, and up or down to its track (40913, track selection put back). View only: no undo point. Cmd- and Shift-clicks only change the selection. The row menu reads Rename… · Remove Item… / Remove N Items… · Clear All Items (N)…. The row tooltip and the Help row say the click shows the item.

## Open questions / assumptions

- **Show in Arrange vs Select in Arrange (needs your call).** You approved "Select in Arrange", but clicking a Pitched Items row already selects its item in the arrange view (`K.mirror_row_sel_to_arrange`), so that entry would add nothing. This doc specifies **Show in Arrange**: it selects the item and scrolls the arrange view horizontally to it. Vertical scrolling to the item's track has no clean API that leaves track selection alone, so it is left out. Alternatively, drop the entry.
- **"Clear All Items" kept, not "Remove All Items".** The round-2 mockup said "Remove All Items (12)…", but Settings > Clear Data uses "Clear All Items" for the same action (CN4). This doc keeps "Clear All Items (12)…" in the row menu. Remove (one or the selection) stays "Remove".
- **Bypass is a checkmark menu item, not a checkbox.** It closes the menu when clicked, as every other command does, and matches REAPER's menu toggles and "Note Tone" in "…". The current checkbox kept the menu open.
- **Disabled reasons live in tooltips** (EP2's tooltip form), as agreed: no secondary text lines.
- **ds-lint is broken**: `ds-lint.py` stops with "theme.lua palette drifted" (new palette keys such as `btn`, `well`, `orange`). Fixing the linter is out of scope here.
- HC6 conflicts: None.
