# Design: Fancy Pitch Correct — Separation that sticks, with a live preview

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (top bar Values group: the Separation control; the note canvas while it is dragged)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat, 2026-11-28: "just code it for the best user experience")

## Summary

Amends `docs/design/pitch-correct-value-levels.md`, which decided "per-note Separation is not stored; with notes selected, Separation shows the item's value" (its feature-inventory row on whole-item re-splits and its Open questions). Users found that a stretch re-split works, but on release the bar jumps back to the item's value (usually 50%), so it looks as if nothing stuck. They also can't see the split until they let go, so every value is a guess. Two changes: (1) **each note remembers the Separation it was split at**, and the bar shows the selected notes' value (a range when they differ), like every other value; (2) **dragging Separation previews the split live on the canvas**, for a selected stretch and for the whole item, and letting go commits exactly what the preview showed. Primary display: the note canvas (unchanged). Primary action: dragging Separation (unchanged gesture, new live feedback).

## Approaches

- **A. A per-note value (picked by the user, 2026-11-28).** Each note can store `split_sep`, the Separation it was split at, saved with the take. A note without one falls back to the item's value (`data.separation`). Survives undo/redo and reopening because it lives in the take data the undo already reloads.
- B. Remember only for the current selection, in memory. Cheap, but the value "forgets" as soon as the selection changes: the same surprise, later. Rejected.
- C. The item keeps a list of stretches (start, end, value). Breaks when notes are moved, split or trimmed across a stretch's edges. Rejected.

Live preview (asked for by the user, 2026-11-28, for both the selected-notes and the whole-item case): the same pattern as dragging a note: the model changes in memory during the gesture, the write and the undo point happen once on release.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Changed: Separation drag with notes selected **previews** the re-split of their stretch on the canvas at every displayed step (1%); nothing is written while held | the take's analysis frames in memory | none (in-memory preview only) | none | n/a: nothing written |
| Changed: letting go (or a typed value) re-splits that stretch at the value (`K.resplit_stretch`), each new note in it stores `split_sep = value`, they come back selected, and **the bar keeps showing that value** | analysis frames | notes, envelope | take data (notes now carry `split_sep`) | **Y**: one undo step "Re-split selected notes"; the undo reloads the notes and their `split_sep`, so the bar follows |
| Changed: Separation drag with nothing selected **previews** the whole-item re-split live; letting go stores the item's value and re-splits (`K.resplit`) as today | analysis frames | `data.separation`, notes, envelope | take data | **Y**: one undo step "Re-split item" (unchanged) |
| Changed: a whole-item re-split (drag, typed, reset, Apply, Reset this item) produces fresh notes with no `split_sep`: every note then shows the item's value | | | | as today |
| Changed: reset (double-click / right-click Reset) with notes selected re-splits their stretch at the item's value and clears `split_sep` on the new notes (they follow the item again) | analysis frames | notes, envelope | take data | **Y**: "Re-split selected notes" |
| Changed: Separation shown with notes selected = their `split_sep` (or the item's value for notes without one); a range "40–60%" when they differ; `*` when any selected note has its own value that differs from the item's (as the other values) | notes | none | none | n/a |
| Kept: if the release would discard edits on notes, the existing "Re-split?" confirm asks first; Cancel puts back the notes and the value from before the press | | | | as today |
| Kept: Esc during the drag ends the preview; the notes and the value go back to before the press, nothing written | | | | n/a |
| My call: splitting a note gives both halves its `split_sep`; merging gives the merged note the first note's `split_sep`; trims, nudges and pitch edits keep it; a re-analysis produces fresh notes without it | | notes | take data | as each action today |

## References

- Native REAPER analogues: dragging any REAPER parameter shows its effect live (item fades, stretch markers), committing one undo point on release (CN6). The script's own note drag (`state.drag`, "Live preview: update note boundary directly") is the house precedent.
- Redesigns only: baseline: the current behaviour in `draw_separation` (`Pitch/Fancy_Pitch Correct.lua`, `commit()` sets `state.separation` back to the item's value after `K.resplit_stretch`). ds-lint not run: no layout changes, only the Separation control's value and the canvas content change.

## Context and job stories

- When a few notes of a phrase are joined, I want to drag Separation on just those notes and watch them split, so I can stop at the value that splits them right instead of guessing and checking.
- When I come back to notes I re-split earlier, I want the bar to show what they were split at, so I know where to start from.
- When the whole item is split badly, I want to drag Separation with nothing selected and watch the whole item re-split, so I can choose the value by eye.
- When the live result looks worse, I want Esc to put everything back, so trying costs nothing.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | Separation in the bar (unchanged place); the live preview on the canvas during a drag | the core edit of this flow |
| 2 one disclosure away | right-click Reset (unchanged) | occasional |
| 3 Settings | none | |

## Information architecture

No new regions or controls. The Separation control (Notes group) and the note canvas, as today. The pill still says what the drag acts on ("This item" / "N notes"). Disclosure levels unchanged (IA2).

## Wireframes

Unchanged layout at every width: only the Separation text and the canvas contents change.

```
Notes selected, split at different values (after two stretch re-splits):
| [3 notes v] | Separation 40–60% * | Mode [Natural v] Tighten 0% Tolerance 8¢ | Strength 100% Slide In 0% |

While dragging (canvas, stretch from first to last selected note):
  before press:   ====A====      ========B========      ==C==
  dragging 70%:   ====A====      ==B1==  ==B2== =B3=    ==C==     <- preview notes, drawn as real notes, selected
  release:        same as the preview; bar stays "Separation 70%"
```

Narrow docker / wide short strip: the Separation text may show a range ("40–60%"); it is measured with the existing value width (`s.unit_w.sep`), which already fits "100%" plus the mark. My call: widen the measure to the range text "100–100% *" only if it clips (LG4).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Separation | empty | no target: disabled, as today | ST6 |
| Canvas | working | the preview notes replace the real ones in the stretch (or the whole item) while held; no spinner: each step is recomputed at once | ST3 |
| Separation | error | stretch has no analysis frames: disabled with "This stretch has no analysis: Re-analyze the item" (unchanged) | ST7 |
| Separation | disabled with reason | analysing / no target / confirm open, unchanged; a drag cut short by any of these ends the preview and restores the notes | EP2 |
| Separation | overflow / long names | range text "40–60% *" | LG4 |
| Separation | missing dependency | n/a: no new dependency | HI7 |
| Canvas | Fancy Dark / Match Theme | preview notes use the normal note colours | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Separation, notes selected | drag: live preview, commit on release; Cmd-drag fine (HC2); Cmd-click typed value commits at once (no preview); double-click / right-click Reset → re-split at the item's value (HC3) | item's value | `%.0f%%`; the preview recomputes only when the shown % changes | 0–100% | "Re-split selected notes"; none when the notes come out the same (UC1) | HC4 kept: confirm only when edits would be lost |
| Separation, nothing selected | drag: live preview of the whole item, commit on release; typed and reset as today | `DEFAULTS.separation` (50%) | as above | 0–100% | "Re-split item" | as above |

A drag over mixed notes starts from the first selected note's value (my call: one value is written to the whole stretch anyway).

Speed (decided by the user, 2026-11-28): build for the best experience first. Every displayed step recomputes the preview at once, the green corrected-pitch curve included, for the stretch and the whole item. No throttling or hiding is built in; the user judges the speed in REAPER and decides any concession afterwards. The compute time per step is measured and reported.

Keyboard map: Esc during the drag cancels the preview (HC5, innermost first: active edit before selection); Space unchanged (HC6).

## Copy deck

| Where | String |
|---|---|
| labels | "Separation 40–60%" (range of a mixed selection, with the existing range dash) |
| tooltips | Separation, notes: "Splits the selected stretch again: only the notes from the first to the last selected one change. Drag to see the split before you let go." · nothing selected: the existing re-split line, plus "Drag to see the split before you let go." |
| empty / error / confirm | unchanged |
| status messages | unchanged ("Re-split N notes into M.", "Nothing to re-split.") |
| undo labels | unchanged: "Re-split selected notes", "Re-split item" |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Separation value | existing `param_drag` + `K.value_fill` (range fill as the other values) | `P.accent` |
| Preview notes | the canvas's normal note drawing | existing note colours |

## Library proposals

None.

## Acceptance criteria

- After a stretch re-split at 70%, the bar shows 70% and keeps showing it; reselecting those notes later shows 70%; selecting them with a 40% note shows "40–70%".
- Undo of a stretch re-split brings back the old notes and the bar shows their value; redo shows 70% again (UC1).
- A whole-item re-split clears every note's own value: the bar shows the item's value for any selection.
- Dragging shows the split live, for a stretch and for the whole item; letting go gives exactly the previewed notes, as one undo point; Esc restores the notes and value from before the press, nothing written (HC5).
- Edits that would be lost still ask first; Cancel restores (HC4).
- Cmd-drag fine-adjusts; double-click resets (HC2, HC3).
- The preview, green curve included, updates at every displayed step; the compute time per step on a long item is measured and reported to the user, who decides any concession.
- Reopening the project keeps each note's value.
- HC1, HC6: n/a: no new colours, no keyboard change.

## Open questions / assumptions

- Assumption: `split_sep` is not an "edit": it does not make a note count as edited (no ask-first, no "edited" mark), because a re-split replaces it anyway.
- To check in REAPER: the report that dragging a second time makes the value stick; by the code it should not, so the test will show which path it takes.
- The parallel top-bar redesign (nothing selected disables the other values) keeps Separation's both paths; this change touches only `draw_separation`, `K.resplit_stretch`, the note save/load and the canvas note source during a drag.
- HC6 conflicts: None.
