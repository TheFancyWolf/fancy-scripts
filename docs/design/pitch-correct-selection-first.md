# Design: Fancy Pitch Correct — select first, then edit

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (top bar Values group, note model, correction engine); "Set as System Default" confirm → the window's existing confirm modal (same archetype)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat, 2026-11-28, with the three assumptions as written)

Supersedes in part: `pitch-correct-value-levels.md` (the item level of the correction values, "an item value reaches every note", Apply's correction values, "Reset this item to defaults"), `pitch-correct-modes.md` (the item's mode, Mode in the defaults), `pitch-correct-saved-defaults.md` (Mode as a default; what "Set as … Default" reads).

## Summary

Nothing changes a note unless the user chose it. The correction values (Tighten, Tolerance, Strength, Slide In) edit **only the selected notes**; with nothing selected they are disabled, and Cmd/Ctrl+A is how the whole item is edited. Mode is always usable: with notes selected it sets theirs; with nothing selected it sets the **editing mode**, the mode the next edited note takes, and changes nothing by itself. A note is corrected only once it has been edited; on its first edit it **copies** its starting values (Mode from the editing mode, the other values from the track default, else the system default, else the factory value) and keeps them. Separation stays as it is: the whole item with nothing selected, the selected stretch with notes selected; it splits notes, it corrects nothing. Primary display: the note canvas (unchanged). Primary action: select notes, then drag a value or a note (unchanged gestures).

Visual polish (how the disabled values look, wording beyond the copy deck below, grouping Separation apart) belongs to a separate UX thread; this doc fixes behaviour and the minimum UI that behaviour needs.

## Feature inventory

Levels after this design: **starting values** (track default → system default → factory `DEFAULTS`, for Tighten, Tolerance, Strength, Slide In; the editing mode for Mode) are copied into a note on its first edit; **note** = the note's own values (take data). There is no item level for the correction values any more. Separation, Key and Scale keep their item level.

**Decided by the user (2026-11-28):**
- **A. First edit copies the starting values.** A note that has never been edited holds no values and is not corrected (left as sung). The first edit of any kind writes all five values (Mode, Tighten, Tolerance, Strength, Slide In) into the note, then applies the edit. Later changes to a default never change an edited note.
- **B. One editing mode, remembered globally.** ExtState `FancyScripts / pitch_edit_mode` (0 Natural, 1 Classic, 2 Hard; anything else reads as Natural). Mode is removed from System and Track Defaults: `pitch_def_correct_mode` is no longer read or written, a Track Default's `correct_mode` key is ignored, and the Settings Item Value Defaults grid loses its Mode field.
- **C. Item-value features.** Apply to other items… copies Key, Scale and Separation only. Set as System / Track Default reads the selected notes' values (where they agree) plus this item's Separation. Reset this item to defaults is removed.
- **D. No migration.** Stored item values for the correction keys (`data.overrides`) are dropped on load. The user re-analyses and clears track data.

**What counts as a note's first edit** (each stamps the note, then acts): dragging a note's pitch; arrow-key nudge (Up/Down, Shift+Up/Down); Snap; Quantize to scale; adding, moving or deleting pitch points; any value write to the note from the bar, the note menu or a canvas value drag; Mode from the note menu or the bar. Split: both halves take the original's values (an unedited note splits into two unedited notes). Merge: the result takes the first selected note's values, or stays unedited when no merged note was edited. Re-split: matched notes keep their values (K.resplit_match, unchanged); new notes start unedited. Bypass, Reset of a note (drop own values), and selection are not edits.

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Changed: Tighten, Tolerance, Strength, Slide In with **nothing selected**: disabled, reason "Select notes to edit" | none | none | none | n/a: no write |
| Unchanged: the same values with **notes selected** write the selected notes' own values; an unedited selected note is stamped first (A) | the open take, its note model | note values in take data; the take's pitch envelope | take data (`P_EXT`) inside the undo block | **Y**: one undo block, as today |
| Changed: Mode with **notes selected** sets those notes' mode (stamping unedited ones) | same | same | take data | **Y** |
| New: Mode with **nothing selected** sets the editing mode; no note changes | none | none | ExtState `pitch_edit_mode` | **N**, and nothing to undo: no note, envelope or take data changes. HC4 n/a: not destructive. No undo point |
| Changed: a note's first edit (list above) copies the starting values into it | track default (track `P_EXT`), system defaults (ExtState), editing mode | the note's values, inside the same undo block as the edit | take data | **Y**: part of the edit's undo block |
| Changed (engine): `K.note_reached` is true only for a note that is edited (holds its own values) and not bypassed; unedited notes write no correction | note model | envelope | take data | **Y** (follows the edit that caused it) |
| Unchanged: Separation, nothing selected → re-split the item; notes selected → re-split their stretch (the snap-back of the shown value is handled in its own thread) | analysis frames | notes; envelope | take data | **Y** (as today, with K.resplit's ask-first) |
| Changed: pill menu / value menu **Apply to other items…** copies Key, Scale and Separation only; "Apply <Value> to other items…" exists only for Separation | the pitched items | the ticked items' Key, Scale, Separation (re-split where it changes) | take data, one undo block | **Y** (as today) |
| Changed: **Set as Track Default** / **Set as System Default…** (pill: all values; value menu: one value) save the selected notes' value of each correction key where every selected note agrees, plus this item's Separation; keys where the notes differ are skipped and named | selected notes, the item's Separation | Track: track `P_EXT` in one undo block. System: ExtState after its confirm | as today | Track **Y**. System **N** → confirm (HC4), as today |
| Removed: pill menu **Reset this item to defaults** (Cmd/Ctrl+A then Reset does it on purpose) | | | | |
| Removed: Settings → Item Value Defaults → Mode field; Mode in "Set as … Default" | | | | |
| Removed: `data.overrides` for correction keys (D) | | | | |
| Unchanged: Key and Scale combos, the canvas, note actions, bypass, the "…" menu | | | | |

## References

- Native REAPER analogues: the MIDI editor, where velocity and pitch edits act on the selected notes and with nothing selected act on nothing (CC lane edits need a selection or a drawn range); Item Properties (F2) edits the selected item only. ReaTune's correction mode as the inspiration for an editing mode that applies to what you work on next. Conventions matched (CN6): Cmd/Ctrl+A selects all notes, right-click menus on values, Ctrl/Cmd-drag fine, double-click reset, no Shift/Alt repurposed.
- Redesigns only: baseline capture **not taken**: this is a behaviour change to a bar whose layout is unchanged, and the UX thread will capture before it changes visuals. `ds-lint.py` summary: **not run** for the same reason (it also reported a palette drift on earlier Pitch Correct designs).

## Context and job stories

Window context carried over from `pitch-correct-value-bar.md` and confirmed in chat (2026-11-28): docked with the bar at the top, values dragged during looped playback, edited by mouse, keys for note actions.

1. When a few notes are off, I want to select them and set Tighten or Strength, so only those notes change.
2. When I always work in Hard (or Classic), I want to set it once, so every note I edit comes out that way, in any item and any session.
3. When the whole vocal needs the same treatment, I want Cmd+A then a change, so it happens because I asked for it.
4. When notes are split wrong, I want Separation on the item or on a selected group, so the split changes without correcting anything.
5. When I open an item to start working, I want nothing to happen until I touch a note, so the vocal stays as sung.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | Mode (editing mode / selected notes), Tighten, Tolerance, Strength, Slide In (selected notes), Separation | used on every edit |
| 2 one disclosure away | value right-click menus (Reset, Apply Separation, Set as default), pill menu (Apply to other items…, Set as System / Track Default, Clear Track Default) | a few times per project |
| 3 Settings | Item Value Defaults (Separation, Tighten, Tolerance, Strength, Slide In), Restore Factory Defaults… | rarely |

## Information architecture

Unchanged regions: Clip group (brand, target badge, Key, Scale), Values group (pill, Separation, Mode, Tighten, Tolerance, Strength, Slide In), Right group. No control moves or hides because of selection (EP5); the four correction values switch between enabled and disabled.

**The pill** still names what the bar edits: `N notes` / `1 note` with a selection. With nothing selected it reads `No notes selected`, and its menu's first line reads "Values edit selected notes. Mode sets how your next edit is made; Separation re-splits this item." (exact wording may change in the UX thread).

**Mode's two meanings are shown by its tooltip and the pill**, not by a second control: nothing selected → "Mode for your next edits"; notes selected → "Mode of the selected notes".

Disclosure: pill menu → confirm (Set as System Default, Apply). Two levels (IA2).

## Wireframes

Layout is unchanged from `pitch-correct-value-levels.md` at every width (one row, two rows, narrow docker); only states change. `‹ ›` marks a disabled control.

**Wide (one row), nothing selected:**
```
[brand] [Item 3 ▾] Key [A ▾] Scale [Minor ▾] │ [No notes selected] │ Sep 50% │ Mode [Natural ▾] ‹Tighten –› ‹Tol –› │ ‹Strength –› ‹Slide In –› │ … ▣ ✕
```

**Wide, three Hard notes selected:**
```
[brand] [Item 3 ▾] Key [A ▾] Scale [Minor ▾] │ [3 notes] │ Sep 50% │ Mode [Hard ▾] ‹Tighten 40%› Tol 8¢ │ Strength 100% Slide In 0% │ … ▣ ✕
```
(Tighten is dim because Hard does not use it, as today.)

**Wide, an edited Classic note and an edited Natural note selected:** `Mode [Mixed ▾]`, other values show a range where they differ, as today.

**Narrow docker (~260 px):** two rows as today; the disabled values keep their width (LG3), so selecting notes never reflows the bar.

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Values | empty (no item / not analysed) | as today: every value disabled with "Analyze an item first" | ST6 |
| Values | nothing selected | Mode and Separation enabled; the four correction values disabled, tooltip "Select notes to edit (Cmd+A selects all)" | EP2 |
| Values | unedited notes selected | values show the starting values the notes would take, Mode shows the editing mode; the first change stamps them | ST4 |
| Values | working (analysis running) | as today: disabled with the reason | ST3 |
| Values | error | n/a: no new failure path; Set as Default with every key differing is disabled "The selected notes differ on every value" | ST7 |
| Values | overflow / long names | widths from the longest label, as today | LG4 |
| Values | missing dependency | unchanged (ReaImGui check at start) | HI7 |
| Values | Fancy Dark / Match Theme | disabled values use the existing `BeginDisabled` alpha; checked in both | CL4 |
| Canvas | unedited note | drawn as an unedited note today (no correction colour) | ST4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Tighten, Tolerance, Strength, Slide In (notes selected) | as today: drag, Ctrl/Cmd-drag fine, Ctrl/Cmd-click type, double-click reset to the starting value (HC3: the script's default for a note is its starting value), right-click menu | starting value | as today | as today, `AlwaysClamp` | as today ("Tighten", …) | undoable; no confirm |
| Same, nothing selected | none (disabled); hover shows the reason; right-click opens nothing | — | shows `–` | — | none | — |
| Mode, notes selected | click opens Natural / Classic / Hard; right-click menu (Reset = back to the editing mode, Set as … Default removed) | — | Natural / Classic / Hard / Mixed | n/a: discrete | "Mode" | undoable |
| Mode, nothing selected | click opens Natural / Classic / Hard; choosing sets the editing mode; no right-click menu entries but Reset (to Natural) | Natural | Natural / Classic / Hard | n/a: discrete (HC2/HC3 n/a: discrete) | none: no project change | not destructive; status "Next edits use Hard" |
| Separation | unchanged | item default | as today | as today | as today | as today |
| Pill menu: Set as System Default… / Set as Track Default | click | — | — | — | Track: "Set track default"; System: none (ExtState) | System: confirm naming the values saved and skipped, Cancel first, Esc = Cancel |
| Pill menu: Apply to other items… | as today; the confirm lists Key, Scale, Separation | — | — | — | as today | as today |

Keyboard map: unchanged. Esc (HC5): modal → active edit → selection → window (floating only). Cmd/Ctrl+A selects all notes (exists). Space forwarded (HC6) as today. No new shortcuts (EP6). The Info modal's Values rows are updated (HP1): "Values edit the selected notes (Cmd+A for all)", "Mode with nothing selected: how your next edits are made".

## Copy deck

| Where | String |
|---|---|
| labels | Pill, nothing selected: `No notes selected` |
| tooltips | Disabled value: "Select notes to edit (%s+A selects all)". Mode, nothing selected: "Mode for your next edits. Notes you have not edited stay as sung." Mode, notes selected: "Mode of the selected notes." |
| empty / error / confirm | Set as Default with no agreeing value: "The selected notes differ on every value". System Default confirm adds "Skipped (the selected notes differ): Tighten, Slide In" when keys were skipped |
| status messages | "Next edits use Natural / Classic / Hard". "Track default set: Separation 50%, Tolerance 12¢" (names saved keys). Pill menu first line as in Information architecture |
| undo labels | unchanged ("Mode", "Tighten", …, "Set track default", "Apply to other items") |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| disabled value controls | `reaper.ImGui_BeginDisabled` around the existing K.bar_frame unit | existing bar tokens |
| tooltips | `Theme.tooltip` | `layout.tooltip_w` as today |
| System Default confirm | existing confirm path, `Theme.center_next_window`, `Theme.modal_scrim` | `layout.modal_md` as today |

## Library proposals

None.

## Acceptance criteria

- ST1: the pill names what the bar edits (`No notes selected` / `N notes`).
- ST2: setting the editing mode, Set as Default and Apply post a status message.
- ST3: unchanged (analysis states).
- ST4: values show what the selected notes hold, or would take on first edit.
- ST5: n/a: closing unchanged.
- ST6: no item / not analysed states unchanged.
- ST7: Set as Default with every key differing is disabled with a reason; skipped keys are named.
- UC1: one undo point per note edit, including the stamp; none for the editing mode.
- UC2: Esc order unchanged.
- UC3: stamp and edit share one undo block; the editing mode (ExtState) is never claimed undoable.
- UC4: selection is never changed by Mode or by a value write.
- UC5: double-click reset per value on notes; the item group reset is removed (Cmd+A, then Reset).
- EP1: System Default keeps its confirm.
- EP2: every disabled value has its reason in the tooltip.
- EP3: unchanged clamps.
- EP4: unchanged (take GUIDs).
- EP5: nothing moves or hides with selection.
- EP6: no new shortcuts.
- CN1: only existing helpers.
- CN2: no literals.
- CN3: all names exist.
- CN4: one term each: "selected notes", "next edits", "starting value".
- CN5: Info rows and CHANGELOG match the handlers.
- CN6: Cmd/Ctrl+A select-all as in REAPER's MIDI editor.
- RC1: n/a: no new icon-only control.
- RC2: no "stamp", "override" or "level" in the UI.
- HP1: Info modal rows updated.
- EF1: right-click menus kept on enabled values.
- EF2: Space unchanged.
- EF3: n/a: canvas gestures unchanged.
- IA1: tiers as the table.
- IA2: two levels.
- IA3: unchanged.
- IA4: removed entries leave nothing dead (Reset this item, Mode default field, Apply of correction values).
- LG1, LG2, LG3: unchanged layout; disabled values keep their width.
- LG4: as wireframed.
- MT1, MT2: unchanged.
- CL1: n/a for disabled controls (HC1 exemption); enabled text as today.
- CL2: the disabled state also has the `–` value and the pill text, not only dimming.
- CL3: no red added.
- CL4: both theme modes checked.
- DV1: n/a: Editor / canvas excludes it.
- HI1–HI7: unchanged lifecycle; HI5: the starting values are read once per edit, not every frame (track default from the existing cache).
- RB6: Esc via `Shortcut()`. RB15: tooltips via `Theme.tooltip`.
- HC1: as CL1. HC2, HC3: on enabled value controls. HC4: the editing mode is not destructive; System Default keeps its confirm. HC5: unchanged. HC6: unchanged.

## Open questions / assumptions

- **Assumption:** picking a Mode with notes selected changes only those notes, not the editing mode. (The other reading, "the last mode you picked is the editing mode", hides state; say if you want it.)
- **Assumption:** selected notes that were never edited show the starting values and the editing mode, so the bar shows what they would become.
- **Assumption:** an unedited note dragged on the canvas is stamped with the editing mode, so with Hard as the editing mode a dragged note snaps flat at once. That is the intended "always Hard" behaviour.
- The snap-back of Separation on a selection is handled in its own thread and not specified here.
- Visual treatment of the disabled values, the pill wording and placing Separation apart: UX thread.
- HC6 conflicts: None.
