# Design: Fancy Pitch Correct — Top bar redesign (item title, correction values, Separation in the note menu)

Target file(s): `Pitch/Fancy_Pitch Correct.lua`, `_lib/theme.lua`
Archetype(s): main window → Editor / canvas (top bar; the note right-click menu; the canvas status pill; the Analyze settings form)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat, 2026-11-28: "Approve, re-analyse")

## Summary

The top bar is redesigned to do one job: show how the selected notes are corrected. On its left, the item's name, key, scale and vocal range read as a title (frameless dropdowns). On its right are the correction values in a fixed order, Mode first. The selection pill is removed. Its count moves to the canvas status pill and its menu entries move to "…". Separation leaves the top bar for the note right-click menu, as its own row above Mode, because it changes where notes begin and end rather than how they are corrected. The value fill becomes a meter (a solid fill up to the value, the text readable over it), Separation takes the accent blue, Strength the violet `accent2` and Slide In the cyan of the diamonds it moves. Primary display: the note canvas (unchanged). Primary action: dragging a correction value on the selected notes (unchanged). Decided with the user in chat over seven mockup rounds; the approved look is round 7 of `docs/design/mockups/pitch-correct-header.html`.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Changed: Key and Scale become frameless text dropdowns in the title ("A# ▾ User ▾"); picking a key or scale works as today (`K.scale_changed`, `K.scale_pick`) | take data | take data, envelope as today | take data | Y: as today |
| Changed: Range becomes a frameless dropdown ("A#3–D4 ▾"). Its list: Auto (ticked, "found A#3–D4"), Generic Vocal, Soprano, Alto, Tenor, Bass (from `VOCAL_RANGES`, each with its notes), a separator, Find Range and Key Again, Re-Analyze…. Right-click opens the same menu | take data, `VOCAL_RANGES` | picking a range: the item is analysed again with it (see Open questions) | take data | Y: Analyze is one undo point that reloads the notes (as today) |
| Removed: the selection pill in the top bar | | | | n/a |
| Moved: "Apply to Other Items…", "Set as System Default…", "Set as Track Default" / "Clear Track Default" for every value at once, from the pill's menu into "…" (same functions: `K.apply_menu_item(…, nil)`, `K.default_menu_items(…, nil)`) | as today | as today | as today (System Default is ExtState: keeps its confirm) | as today |
| Changed: the canvas status pill shows the selection count ("1 note selected", "12 notes selected") on the selection colour while notes are selected; with none it shows today's text ("Select a note to edit it") | note selection | none | none | n/a |
| Changed: the top bar values in a fixed order Mode, Tighten, Tolerance, Strength, Slide In, with no hairlines between them; one group gap between the title and the values | as today | as today | as today | as today |
| Changed: the value fill becomes a meter (a solid fill of the value's colour up to the value, the text readable over it), in the top bar and in the note menu rows (shared `K.meter_draw`) | none | none | none | n/a |
| Changed: colours: Separation uses `param_separation` (from the accent blue); Strength uses `param_strength` from `accent2` (violet); Slide In uses `param_slide_in` = the canvas `anchor` (the cyan start and end diamonds it moves; user, 2026-11-28). All five are the theme's own colours (no new hues). The meter is a solid fill up to the value with the text redrawn in `Theme.label_on` over the fill (style D of `docs/design/mockups/pitch-correct-value-colors.html`, user, 2026-11-28) | palette | none | none | n/a |
| Moved: Separation from the top bar into the note right-click menu, as its own label | control | ↺ row above Mode, with a separator under it. Drag previews the re-split of the selected stretch live, as today (`draw_separation`'s logic); letting go commits it | analysis frames, notes | notes, envelope, take data (`split_sep`; with every note selected, `data.separation`) | take data | Y: "Re-split selected notes" / "Re-split item" as today |
| Changed: Separation with every note selected stores the item's value (`data.separation`, a whole-item re-split, `K.resplit`) instead of per-note values | notes | as the whole-item re-split today | take data | Y: "Re-split item" |
| Moved: Separation of an item not analysed yet (its first analysis uses it) into the Analyze settings form, "Analysis Defaults" section, after Vocal Range | `state.separation` | `state.separation` (and the item's value once analysed, as today) | take data on analysis | as today |
| Moved: Separation's own right-click entries (Set as System / Track Default, Apply to Other Items…) to the note menu row's right-click | as today | as today | as today | as today |
| Changed: "…" becomes a frameless icon button the size of Panel and Close | none | none | none | n/a |
| Kept: item badge (track colour, tooltip), "…" menu entries, Panel toggle, Close, the note action bar on the canvas, every value's gestures and tooltips | | | | |

## References

- Native REAPER analogues: the track control panel and the MIDI editor's top bar: names and settings as text, controls as widgets; right-click menus with values (CN6); dragging a parameter previews live and commits one undo point on release.
- Redesigns only: baseline capture: the docked window at full width in this session (main-window screenshot, one note and no note selected) and the user's screenshot of today's note menu; not kept in the repo. `ds-lint.py` baseline: not available. It stops with "theme.lua palette drifted from ds-lint's port of build_palette" (the tooling issue recorded in `pitch-correct-context-menus.md`).

## Context and job stories

Confirmed in chat across seven mockup rounds (2026-11-28) instead of one 2b message: the window is mostly docked under the arrange view, used every few minutes while editing a vocal, often with playback running, mouse first with the note keys.

- When I open an item, I want to see at a glance which take it is and what key, scale and range it was heard in, so I know the correction targets the right notes.
- When I have selected notes, I want the correction values I use most (Tighten, Tolerance) right next to Mode, so I can shape them without hunting.
- When notes are cut wrongly, I want to re-split the stretch I right-clicked and watch the split change while I drag, so I can fix the cut without leaving the notes.
- When the analysis heard the wrong range, I want to pick the singer's range from the range itself, so the next analysis listens in the right place.
- When I'm done with an item, I want to send its values to other items or save them as defaults from one menu, so the bar stays about editing.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | item badge, Key, Scale, Range (as the title); Mode, Tighten, Tolerance, Strength, Slide In; "…", Panel, Close; selection count (canvas status pill) | used on every edit, or names the target |
| 2 one disclosure away | Range list and its commands; Separation (note menu); Apply to Other Items…, Set as System / Track Default ("…"); Analyze, Find Range and Key Again, Reset, Layers, Note Tone ("…") | set once per take or occasionally |
| 3 Settings | Separation of an item not analysed yet (Analyze settings form) | once per item before its first analysis |

## Information architecture

Top bar, left to right: **Title** (brand icon, item badge, Key ▾, Scale ▾, Range ▾ (each a fixed width)) | the values centred in the room left | **Values** (Mode ▾, Tighten, Tolerance, Strength, Slide In) | right-aligned **Window** ("…", Panel, Close). The title is text (frameless), the values are framed boxes: the kind of control is the divider, so there is no hairline and no background strip. Primary display: the canvas. Primary action: a value drag on the selected notes. Disclosure: one level (the Range list, "…", the note menu); typed entry stays the second level (IA2).

Note menu, top to bottom: Bypass, Reset to Original Pitch ─ Add Pitch Point Here, Reset Pitch Points ─ **Separation** ─ Mode, Tighten, Tolerance, Strength, Slide In ─ the note's name.

## Wireframes

Wide docked (≥ about 1250 px content), one row:

```
[icon][07_LeadVox copy] A# ▾ User ▾ A#3–D4 ▾    [Natural ▾][  Tighten 0%  ][ Tolerance 8¢ ][Strength 100%][ Slide In 0% ]      ⋯ ▣ ✕
```

Default floating (about 900 px), two rows (title, then values; "…", Panel, Close on row 1):

```
[icon][07_LeadVox copy] A# ▾ User ▾ A#3–D4 ▾                                   ⋯ ▣ ✕
[Natural ▾][ Tighten 0% ][ Tolerance 8¢ ][ Strength 100% ][ Slide In 0% ]
```

Narrow docker (~260 px), the values wrap by pairs:

```
[icon][07_LeadVo…]                 ⋯ ▣ ✕
A# ▾ User ▾ A#3–D4 ▾
[Natural ▾][ Tighten 0% ]
[Tolerance 8¢][Strength 100%]
[ Slide In 0% ]
```

Wide short strip (1200×150): the one-row layout; the badge shortens first (full name in its tooltip), then the plan wraps to two rows as today (`HDR_PLANS`, chosen from the width alone, LG4/EP5).

Note menu (one or several notes selected; the menu is sized to its content):

```
┌──────────────────────────────────────┐
│   Bypass                          B  │
│   Reset to Original Pitch         R  │
├──────────────────────────────────────┤
│   Add Pitch Point Here  Double-click │
│   Reset Pitch Points (0)             │
├──────────────────────────────────────┤
│ Separation [██████ 62%       ]    ↺  │   ← solid blue fill; live re-split while held
├──────────────────────────────────────┤
│ Mode       [Natural            ▾] ↺  │
│ Tighten    [|        0%         ] ↺  │
│ Tolerance  [▒|       8 ¢        ] ↺  │
│ Strength   [▒▒▒▒▒▒▒ 100% ▒▒▒▒▒▒▒|] ↺  │   ← violet
│ Slide In   [|        0%         ] ↺  │
├──────────────────────────────────────┤
│ C4 +9¢ · In Scale                    │
└──────────────────────────────────────┘
```

Range dropdown:

```
A#3–D4 ▾
┌ Vocal range for analysis ─────┐
│ ✓ Auto          found A#3–D4  │
│   Generic Vocal        C2–B5  │
│   Soprano              B3–D6  │
│   Alto                 F3–G5  │
│   Tenor                C3–B4  │
│   Bass                 E2–F4  │
├───────────────────────────────┤
│   Find Range and Key Again    │
│   Re-Analyze…                 │
└───────────────────────────────┘
```

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Title | empty | No item: the badge reads "No Audio Item"; Key, Scale and Range show their stored values dimmed and disabled with the reason "Select an audio item" in the tooltip | ST6 |
| Values | empty | No notes selected: Mode enabled; the four values show "–" disabled, tooltip "Select notes to edit (Cmd+A selects all)"; the canvas pill reads "Select a note to edit it" | ST6 |
| Values / Range | working | While an analysis runs the values and the Range list are disabled with "Wait for the analysis to finish"; progress stays in the Analysis card | ST3 |
| Range | error | A refused re-analysis posts the existing status message | ST7 |
| Range list | disabled with reason | Find Range and Key Again / Re-Analyze… greyed with their reasons in tooltips, as today | EP2 |
| Title | overflow / long names | The badge truncates with "…" and keeps the full name in its tooltip; the title wraps to its own row before anything is hidden | LG4 |
| Note menu Separation | disabled with reason | No analysed frames in memory: the row is disabled, tooltip "Analyze this item again to re-split notes" (`K.STRETCH_NO_ANALYSIS`) | EP2 |
| all | missing dependency | n/a: no extension beyond ReaImGui | HI7 |
| all | Fancy Dark / Match Theme | The meter colours come from `param_*` canvas keys fitted in both modes; the selection count uses the selection colour | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Key ▾, Scale ▾ | click opens the list; right-click: Find Range and Key Again, Apply Key and Scale to Other Items… (as today); HC2/HC3 n/a: discrete | found key | note names | n/a | as today | as today |
| Range ▾ | click or right-click opens the list; HC2/HC3 n/a: discrete | Auto | "A#3–D4" | n/a | "Analyze item" (as today) | one undo point restores the notes (see Open questions) |
| Mode ▾ | as today | Natural | names | n/a | "Set Mode" | n/a |
| Tighten, Tolerance, Strength, Slide In | as today: drag, Cmd-drag fine, double-click reset, Cmd-click type, right-click menu; no wheel | DEFAULTS | %, ¢ | `AlwaysClamp` | "Adjust <name>" / "Reset <name>" | n/a |
| Separation (note menu row) | drag with live preview; Cmd-drag fine; double-click or ↺ resets to the item's value; Cmd-click types; right-click: Set as System / Track Default, Apply to Other Items… | the item's value | % | `AlwaysClamp` 0–100 | "Re-split selected notes"; with every note selected "Re-split item" | the existing "Re-split?" confirm when edited notes would be lost; Esc mid-drag reverts |
| "…" | click opens the menu (now also Apply to Other Items…, Set as System Default…, Set as Track Default) | — | — | — | as each entry today | System Default keeps its confirm (ExtState) |

Keyboard map: unchanged. HC5: Esc closes the innermost popup first (the Range list, "…", the note menu, typed entry), then clears the selection, then closes the floating window. HC6: Space forwarded as today, never while a popup is open. The Shortcuts list (HP1) changes its "Right-click a note" line to name Separation, and drops the pill.

## Copy deck

| Where | String |
|---|---|
| labels | Note menu row: `Separation`. Range list header: `Vocal range for analysis`; rows `Auto` + `found A#3–D4`, `Generic Vocal`, `Soprano`, `Alto`, `Tenor`, `Bass` + their note span; `Find Range and Key Again`; `Re-Analyze…`. "…" menu: `Apply to Other Items…`, `Set as System Default…`, `Set as Track Default`, `Clear Track Default` |
| tooltips | Range: today's range tooltip plus "Click to pick the singer's range." Separation row: `K.VALUE_TIP.separation` plus "Drag to see the split before you let go." "…": "Menu\n\nAnalyze, Find Range and Key Again, Reset, Apply to Other Items, Defaults, Layers, Note Tone, Settings and Help." |
| empty / error / confirm | unchanged ("Select a note to edit it", "Select an audio item", the Re-split? and System Default confirms) |
| status messages | canvas status pill: `1 note selected` / `%d notes selected` |
| undo labels | unchanged: "Re-split selected notes", "Re-split item", "Adjust <name>", "Set Mode", "Analyze item" |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| item badge | `Theme.badge` (as today) | track colour, `label_on` |
| Key, Scale, Range dropdowns | `Theme.combo` with the proposed `frameless` option; Key through the proposed `Theme.begin_frameless_combo` | `text`, `text_dim`, `btn_h` |
| value meters | `K.meter_draw` (script), `Theme.label_on` | `canvas.param_*` |
| Mode | `Theme.combo` (as today) | |
| "…" | `Theme.icon_btn` with the proposed `Theme.icons.more` | `L.icon_target`, `L.icon_md` |
| Panel, Close | `Theme.icon_btn` (as today) | |
| gaps | `Theme.layout` | `L.sm`, `L.md`, `L.xl` |
| canvas selection count | `K.canvas_status` (script) | `accent`, `label_on` |
| note menu Separation row | the note menu's value rows (`K.form_rows_draw` with `reset_icon`) | as the other rows |

## Library proposals

- `Theme.combo(ctx, id, items, selected_idx, opts)` gains `opts.frameless` (boolean): the frame and arrow button are transparent at rest and take `btn_h` on hover; the arrow is drawn in `text_dim`. Why: the title's dropdowns must read as text yet stay dropdowns. Beneficiaries: Pitch Correct now; any script with a title-style selector.
- `Theme.begin_frameless_combo(ctx, id, preview, opts)` and `Theme.frameless_combo_w(ctx, preview)`: the same look for a raw combo (Key previews a short name and lists the long one, so it stays a raw combo). Built under these names instead of the push/pop pair first proposed: one call draws the caret too.
- `Theme.icons.more(dl, x, y, size, color)`: three dots, for overflow menus drawn as frameless icon buttons.
- Canvas palette: `C.param_separation` fitted from `P.accent`; `C.param_strength` fitted from `P.accent2` (it was `P.accent`), in both `build_palette` branches.

## Acceptance criteria

- ST1: the item, key, scale and range are always visible in the title; the selection count is visible on the canvas.
- ST2: every pick and drag responds at once; the count updates on selection change.
- ST3: analysis progress stays in the Analysis card; the bar disables with its reason.
- ST4: each value shows the value in effect on the selection; ranges for mixed selections as today.
- ST5: Close's tooltip unchanged ("Your corrections stay on the items.").
- ST6: no notes selected → "–" values with reasons and the canvas pill's hint.
- ST7: refused re-analysis or re-split posts its existing status message.
- UC1: one undo point per pick or drag; none when nothing changed.
- UC2: see HC5.
- UC3: the model reloads on the state change count, as today.
- UC4: no selection change as a side effect (the Range pick and Separation keep the selection).
- UC5: double-click and ↺ reset every value row, Separation included.
- EP1: see HC4.
- EP2: every disabled entry and value has its reason in a tooltip.
- EP3: `AlwaysClamp` on every drag.
- EP4: items by take GUID, as today.
- EP5: no control moves with the selection or the mode; plans change only with width.
- EP6: unchanged shortcuts.
- CN1: `Theme.combo`, `Theme.icon_btn`, `Theme.badge` throughout.
- CN2: tokens only; no new colours outside `build_palette`.
- CN3: every new `Theme.*` name exists once the Library proposals land.
- CN4: "Separation" named the same in the menu, tooltips and Shortcuts.
- CN5: the Shortcuts list and CHANGELOG match the code.
- CN6: right-click menus, Cmd-drag fine, no Alt or Shift repurposed.
- RC1: "…" keeps its tooltip; the title's carets show they are dropdowns.
- RC2: %, ¢ and note names only.
- HP1: the Shortcuts list names Separation under "Right-click a note".
- EF1: double-click reset, Cmd-drag fine, context menus on every value; no wheel in the bar.
- EF2: see HC6.
- EF3: canvas zoom and scroll unchanged; the scale is frozen during a Separation drag.
- IA1: tiers as above.
- IA2: one disclosure level plus typed entry.
- IA3: one primary display (canvas), one primary action (value drag); the title uses the default font; no new sizes.
- IA4: no dead entries; the pill's menu is not duplicated.
- LG1: the gap between the title and the values (`L.xl`) is at least 2× the gap between values (`L.sm`).
- LG2: `Theme.align` keeps the frameless title text on the frames' baseline.
- LG3: every width from the longest text it can show, as today.
- LG4: four plans by width; the badge truncates with a tooltip.
- MT1: "…", Panel and Close keep the 24 px target.
- MT2: the meter is drawn on the drag's own item; hit area and tooltip unchanged.
- CL1: see HC1.
- CL2: every value shows its number; the meter line is not the only signal.
- CL3: no red added.
- CL4: checked in Fancy Dark and Match Theme.
- HI1: RB1 unchanged.
- HI2: unchanged window conditions.
- HI3: Close semantics unchanged.
- HI4: defaults saved on release, as today.
- HI5: the range list's note spans computed once (static), not per frame.
- HI6: `###` IDs on dynamic labels ("Reset 52 notes", the count).
- HI7: n/a: no extension dependency.
- HC1: title text ≥ 4.5:1 on `bg`; the meter line ≥ 3:1 on the frame; the count's text on the selection colour ≥ 4.5:1.
- HC2: Cmd-drag fine on every value, Separation included.
- HC3: double-click resets; Cmd-click types; right-click opens the menu.
- HC4: no new destructive action without a confirm: re-split keeps its confirm; picking a range re-analyses behind one undo point, with the existing confirm when edited notes would be lost.
- HC5: Esc closes the innermost popup first.
- HC6: Space forwarded as today.

## Open questions / assumptions

- **Picking a range in the Range list (decided by the user, 2026-11-28: "re-analyse").** Picking a range sets it for this item and analyses the item again at once, with the existing confirm when edited notes would be lost; the same pick on the ticked range does nothing.
- Assumption: Separation with every note selected stores the item's value (a whole-item re-split), proposed in chat and not objected to.
- Decided by the user (2026-11-28, after testing): the title uses the regular font, each dropdown a fixed width with room for its longest entry, and the values are centred on the note canvas.
- HC6 conflicts: None.
