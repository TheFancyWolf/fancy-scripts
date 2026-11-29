# Design: Fancy Pitch Correct — Key and Scale as one name, a "Range" label

Target file(s): `Pitch/Fancy_Pitch Correct.lua`, `_lib/theme.lua`
Archetype(s): main window → Editor / canvas (the top bar's title: Key, Scale and Range)
Status: Approved
Date: 2026-11-29
Approver: TheFancyWolf (in chat, 2026-11-29: "Approve")

## Summary

This changes the title of the top bar laid down in `docs/design/pitch-correct-header.md`. Today Key, Scale and Range are three unlabelled frameless dropdowns ("A# ▾ Major ▾ A#3–D4 ▾"), and nothing says that "A#3–D4" is the singer's range. Key and Scale become one dropdown that reads the way a musician says it ("A# Major ▾"). It opens one popup with the twelve keys on the left and the scales on the right. Only Range gets a word, drawn dim in front of its value ("Range A#3–D4 ▾"). The title gets narrower (about 250 px against 306 px today) and keeps the same height, so the centred values do not move. Primary display: the note canvas (unchanged). Primary action: dragging a correction value on the selected notes (unchanged). Chosen by the user in chat (2026-11-29, "B: A# Major · Range") from round 8 of `docs/design/mockups/pitch-correct-header-labels.html`.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Changed: Key and Scale become one frameless dropdown, previewing "<key> <scale>" ("A# Major", "C# User") | take data | none (display) | none | n/a |
| Changed: the Key + Scale popup: a Key grid (4 × 3, short names) and a Scale list side by side; a pick applies at once and the popup stays open (`K.scale_changed("key")`, `K.scale_pick`) | take data | take data, envelope, track record as today | take data | Y: one undo point per pick, "Set Key" / "Set Scale" as today |
| Moved: Key's and Scale's right-click entries (Find Range and Key Again, Apply Key and Scale to Other Items…) to the foot of the popup's Key column; right-click on the dropdown opens the same menu as today (`hdr_key_menu`) | as today | as today | as today | as today |
| Changed: Range shows a dim word before its value ("Range A#3–D4 ▾"); its list and gestures are unchanged | take data | as today | take data | Y: as today |
| Kept: Key and Scale tooltips (`K.key_tooltip`, `K.scale_tooltip`), now one tooltip on the merged dropdown with both | | | | |
| Kept: everything else in the bar (badge, values, "…", Panel, Close), the Range list, the plans by width | | | | |

## References

- Native REAPER analogues: the MIDI editor's key snap ("Key snap: A# Major") shows root and scale as one phrase; REAPER's own menus put a label before a value where the value alone is ambiguous (CN6).
- Redesigns only: baseline capture: the docked window at full width (2026-11-29, main-window screenshot, one note selected); not kept in the repo. `ds-lint.py` baseline: not run (it stops on the palette drift recorded in `pitch-correct-context-menus.md`).

## Context and job stories

Confirmed in chat (2026-11-29, round 8 mockups) instead of a separate 2b message. The window is mostly docked under the arrange view and used every few minutes while editing a vocal, often with playback running, mostly with the mouse.

- When I open an item, I want to read its key and scale the way I would say them, so I can check at a glance that the correction targets the right notes.
- When the key was heard wrong, I want to change both root and scale in one place, so I fix it in one trip instead of two dropdowns.
- When I look at the bar, I want to know that "A#3–D4" is the singer's range, so I know what that dropdown changes before I open it.
- When the window is docked narrow, I want the title to stay on one row, so the values do not wrap sooner.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | item badge, "<key> <scale>", "Range <range>"; the values; "…", Panel, Close | names the target on every edit |
| 2 one disclosure away | the Key grid and Scale list; Find Range and Key Again, Apply Key and Scale to Other Items…; the Range list | set once per take |
| 3 Settings | none new | |

## Information architecture

Top bar, left to right (unchanged except the title): **Title** (brand icon, item badge, **Key + Scale ▾**, a small gap, **Range ▾** with its dim label) | the values centred in the room left | right-aligned **Window**. The title stays frameless text, the values stay framed boxes. Disclosure: one level (the Key + Scale popup, the Range list); typed entry stays the second level (IA2). The Key + Scale dropdown and Range each keep a fixed width from their longest text, so a pick never moves anything (EP5).

## Wireframes

Wide docked (≥ about 1250 px content), one row:

```
[icon][07_LeadVox copy] A# Major ▾  Range A#3–D4 ▾     [Natural ▾][ Tighten 0% ][ Tolerance 8¢ ][Strength 100%][ Slide In 0% ]     ⋯ ▣ ✕
                        └ text ─┘    └dim┘└ text ┘
```

Default floating (about 900 px), two rows:

```
[icon][07_LeadVox copy] A# Major ▾  Range A#3–D4 ▾                              ⋯ ▣ ✕
[Natural ▾][ Tighten 0% ][ Tolerance 8¢ ][ Strength 100% ][ Slide In 0% ]
```

Narrow docker (~260 px): the title now fits one row under the badge (it was already its own row):

```
[icon][07_LeadVo…]                 ⋯ ▣ ✕
A# Major ▾  Range A#3–D4 ▾
[Natural ▾][ Tighten 0% ]
[Tolerance 8¢][Strength 100%]
[ Slide In 0% ]
```

Below about 230 px the Range value truncates with "…" (full text in its tooltip); its label is never dropped.

Wide short strip (1200×150): the one-row layout, as today.

Key + Scale popup (opens under the dropdown; a pick applies at once and keeps it open; Esc or a click outside closes it):

```
A# Major ▾
┌ Key ──────────────────────┬ Scale ─────────────┐
│  C    C#   D    D#        │ ✓ Major            │
│  E    F    F#   G         │   Natural Minor    │
│  G#   A   [A#]  B         │   Dorian           │
│                           │   Pentatonic       │
├───────────────────────────┤   Minor Pentatonic │
│ Find Range and Key Again  │   Chromatic        │
│ Apply Key and Scale to    │   Phrygian         │
│   Other Items…            │   Lydian           │
│                           │   Mixolydian       │
│                           │   Locrian          │
└───────────────────────────┴────────────────────┘
```

While the item's user set is in use the preview reads "A# User", no Scale row is ticked (as today), and picking a row removes the set (`K.scale_pick`).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Title | empty | No item: "<key> <scale>" and "Range –" dimmed and disabled, tooltip "Select an audio item" (as today) | ST6 |
| Title | working | While an analysis runs Key + Scale stays usable as today; the Range list's entries are disabled with "Wait for the analysis to finish" (as today) | ST3 |
| Title | error | An envelope that cannot be written puts the key back (`K.key_restore`) and posts today's status message | ST7 |
| Popup | disabled with reason | Find Range and Key Again / Apply… greyed with their reasons in tooltips, as today | EP2 |
| Title | overflow / long names | The badge truncates first (as today); at the narrowest the Range value truncates with "…", full text in the tooltip; "C# Minor Pentatonic" always fits its fixed slot | LG4 |
| all | missing dependency | n/a: no extension beyond ReaImGui | HI7 |
| all | Fancy Dark / Match Theme | The label uses `text_dim`, checked ≥ 4.5:1 on `bg` in both modes | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Key + Scale ▾ | click opens the popup; a key cell or scale row applies at once, the popup stays open (`SelectableFlags_NoAutoClosePopups`); arrow keys move between cells and rows, Enter picks; right-click opens today's Key menu; HC2/HC3 n/a: discrete | the found key | "A# Major"; key cells short names ("C#"), each cell's tooltip the long name ("C# / Db") | n/a | "Set Key" / "Set Scale", one per pick, none when the pick is the current one | n/a: one Cmd+Z per pick restores it |
| Range ▾ | as today (click or right-click opens the list) | Auto | dim "Range" + "A#3–D4" | n/a | "Analyze item" (as today) | as today |

Keyboard map: unchanged. HC5: Esc closes the Key + Scale popup first (innermost), then the selection, then the floating window. HC6: Space forwarded as today, never while the popup is open.

## Copy deck

| Where | String |
|---|---|
| labels | Range prefix: `Range`. Popup column heads: `Key`, `Scale`. Popup entries (moved, unchanged): `Find Range and Key Again`, `Apply Key and Scale to Other Items…` |
| tooltips | Key + Scale: today's `K.key_tooltip` text, then today's `K.scale_tooltip` text, then "Click to change the key or scale." Key cells: the long name (`SCALE_KEYS[i].name`, "C# / Db"). Range: unchanged |
| empty / error / confirm | unchanged ("Select an audio item") |
| status messages | unchanged (`K.key_changed_status`) |
| undo labels | unchanged: "Set Key", "Set Scale", "Analyze item" |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Key + Scale dropdown | `Theme.begin_frameless_combo` with `opts.w` (fixed slot) and `opts.list_w` | `text`, `btn_h`, `btn_a` |
| Key grid cells | `Theme.selectable` (fixed cell width, selected tint) | `select`, `hover`, `text` |
| Scale rows | `Theme.selectable` | `select`, `hover`, `text` |
| column heads | `reaper.ImGui_TextDisabled` (as the Range list's head) | `text_dim` |
| Range label | `Theme.begin_frameless_combo` with the proposed `opts.label` | `text_dim` |
| cell and row tooltips | `Theme.tooltip` | |
| gaps | `Theme.layout` | `L.sm`, `L.md` |

## Library proposals

- `Theme.begin_frameless_combo(ctx, id, preview, opts)` gains `opts.label` (string): drawn in `text_dim` before the preview, inside the same hit area, with `L.sm` between them; `Theme.frameless_combo_w(ctx, preview, label)` counts it. Why: a frameless dropdown whose value alone is ambiguous needs a quiet name that is part of the control (clicking the word opens it too); no helper draws two colours in one combo face. Beneficiaries: Pitch Correct's Range now; any title-style selector later.

## Acceptance criteria

- ST1: key, scale and range always visible in the title; "Range" names the third.
- ST2: a pick in the popup applies at once and the preview updates the same frame.
- ST3: unchanged.
- ST4: the preview shows the item's key and scale ("User" for a user set).
- ST5: unchanged.
- ST6: no item: the title is disabled with its reason.
- ST7: an unwritable pick restores the key and posts today's message.
- UC1: one undo point per pick, none when nothing changed.
- UC2: see HC5.
- UC3: unchanged.
- UC4: picks keep the note selection.
- UC5: n/a: no value rows here.
- EP1: see HC4.
- EP2: disabled entries keep their reasons.
- EP3: n/a: discrete lists.
- EP4: items by take GUID, as today.
- EP5: both slots are fixed widths, so a pick never moves Range or the values.
- EP6: unchanged shortcuts.
- CN1: `Theme.begin_frameless_combo`, `Theme.selectable`, `Theme.tooltip`.
- CN2: tokens only; the label is `text_dim`.
- CN3: `opts.label` exists once the Library proposal lands.
- CN4: "Range" matches the list head ("Vocal range for analysis") and the Analyze form's Vocal Range.
- CN5: CHANGELOG and the Shortcuts list match the code.
- CN6: right-click menus kept; no Alt or Shift repurposed.
- RC1: the caret still marks both as dropdowns.
- RC2: note names only.
- HP1: the Shortcuts list needs no change (no new key).
- EF1: no wheel in the title.
- EF2: see HC6.
- EF3: unchanged.
- IA1: tiers as above.
- IA2: one disclosure level.
- IA3: default font, no new sizes.
- IA4: no entry duplicated: the moved entries are in the popup and the right-click menu, as they were on two dropdowns before.
- LG1: the title-to-values gap stays `L.xl`.
- LG2: the label and value share the frames' baseline (`Theme.align`).
- LG3: each slot from its longest text: "C# Minor Pentatonic" and "Range G#4–G#4" / the longest range name.
- LG4: the badge truncates first, then the Range value; the label stays.
- MT1: key cells at least `L.row_h` tall and as wide as "C#" plus padding.
- MT2: n/a.
- CL1: see HC1.
- CL2: the ticked key and scale are marked by the selection tint and the accent bar, not colour alone.
- CL3: no red added.
- CL4: checked in Fancy Dark and Match Theme.
- HI1: unchanged.
- HI2: unchanged.
- HI3: unchanged.
- HI4: n/a.
- HI5: the slot widths measured once (`measure_header_static`).
- HI6: `###` IDs on the key cells and the preview.
- HI7: n/a.
- HC1: "Range" in `text_dim` ≥ 4.5:1 on `bg`; values in `text` as today.
- HC2: n/a: no parameter value control.
- HC3: n/a: no parameter value control; right-click opens the menu.
- HC4: no destructive action added.
- HC5: Esc closes the popup first.
- HC6: Space forwarded as today.

## Open questions / assumptions

- Assumption: a pick keeps the popup open so root and scale can be set in one trip, at the cost of two undo points ("Set Key" then "Set Scale"). The alternative is closing on each pick, as a stock combo does.
- Assumption: the word is "Range" (not "Voice"): it matches the Range list's head and the Analyze form.
- Assumption: the canvas band for the range (option E of the mockups) is not part of this change; the user did not pick it.
- HC6 conflicts: None.
