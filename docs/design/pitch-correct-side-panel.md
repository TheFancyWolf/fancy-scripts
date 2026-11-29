# Design: Fancy Pitch Correct — side panel polish (Pitched Items and Shortcuts)

Target file(s): `Pitch/Fancy_Pitch Correct.lua`, `_lib/theme.lua`
Archetype(s): main window → Editor / canvas (unchanged); the right panel is one region of it
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat, 2026-11-28)
## Summary

The right panel keeps its two folding sections, Pitched Items and Shortcuts, and gets a polish pass from a UX review held in chat on 2026-11-28. Rows in Pitched Items get a second, dim line (track · position · note count), so takes with the same name can be told apart. The bypass checkbox becomes a quiet power icon, and the row's × shows only on the hovered row and the active row. Shortcuts stays one fixed list, regrouped into six smaller groups, with keys drawn as keycaps like the Help modal. Everything in the panel sits on two shared columns. The window's primary display (the note canvas) and primary action (dragging a note) do not change.

Supersedes, for the panel only: the row layout in `pitch-correct-items-multi-select.md` (selection behaviour unchanged) and the list layout and grouping in `pitch-correct-shortcuts.md` (folding, `H`, height sharing and default width unchanged).

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Row second line: track · position · notes (new, display only) | the take's item, its position, its track name; the project's time format | none | none | n/a: display only |
| Bypass toggle (was a checkbox, now a power icon; same action) | the take's Pitch envelope | envelope `ACT` in its state chunk | none | Y: one undo point "Toggle Pitch Envelope Bypass" (unchanged) |
| Remove × on a row (now shown on hover and on the active row only) | as today | as today | as today | as today: it asks to confirm (HC4 unchanged) |
| Row click, Cmd/Ctrl-click, Shift-click, double-click rename, right-click menu, Remove Selected | as today | as today | as today | as today |
| Fold / unfold either section, `H`, divider drag, panel show / hide | none | none | ExtState as today | n/a: view preference (unchanged) |
| Shortcuts list (regrouped, keycaps; display only) | none | none | none | n/a |
| Unreadable-data banner and its Clear, empty text | as today | as today | as today | as today |

No feature is added or removed. The Analyze button from the first mockup was dropped (chat, 2026-11-28).

## References

- Native REAPER analogues: the Media Explorer / Track Manager side lists (name plus dim detail columns, row hover shows actions); the Actions list for key | description. Conventions (CN6): position shown in the project's own time format (whatever REAPER's ruler shows), modifier named per OS from `K.MOD_LABEL`, no new meaning for Alt or Shift.
- Baseline capture: taken 2026-11-28 from the user's running session (docked, Match Theme blue accent, three rows all named "07_LeadVox copy", Shortcuts filling about three quarters of the panel). Observe-only: nothing clicked. `ds-lint.py` did not run ("theme.lua palette drifted from ds-lint's port of build_palette", the same tool fault as 2026-11-19), so there is no mechanical baseline.

## Context and job stories

Confirmed in chat (2026-11-28): docked or floating, used all session, during playback, mouse and keyboard together. Checkpoint answers: one fixed Shortcuts list; Pitched Items folds only when the user folds it; × on the hovered and the active row; second line = track · position · notes.

1. When I have several takes with the same name, I want to tell the rows apart at a glance, so I open the right one without clicking through them.
2. When I bypass an item, I want the row to show it quietly (a dim icon and a dim name), so the list does not shout about something I rarely change.
3. When I am editing notes and forget a key, I want to find it fast in a short, well-grouped list, so I stay on the canvas.
4. When I scan the panel, I want every row, heading and key to start on the same edges, so it reads as one tidy column instead of ragged text.
5. When I know the keys, I fold Shortcuts away (header or `H`), so the items get the room (unchanged).

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | Section headers; item rows with name, detail line and power icon; the active row's × | Items are switched and checked constantly |
| 2 one disclosure away | × on other rows (hover), the row menu (right-click), the shortcut rows (header or `H`) | Remove is rare; shortcuts are read often at first, rarely later |
| 3 Settings | None | |

## Information architecture

Regions of the right panel, top to bottom (unchanged order):

1. **Pitched Items (n)** header. Folded or open, it shows only the arrow, the title and the count. Nothing else is added when it is folded.
2. Pitched Items body: unreadable banner (as today), the selection bar (Remove Selected, shown while 2+ rows are selected, as today), the item rows, or the empty text. The "On" label above the checkboxes is removed: the power icon has a tooltip and a Help legend row.
3. **Shortcuts** header.
4. Shortcuts body: six groups, always the same rows (EP5).

| Group | Rows (key → description) |
|---|---|
| Select | `Cmd + A` Select all · `← / →` Prev / next note · `Shift + Click` Select range · `Cmd + Click` Add / remove · `Drag empty` Box select · `Esc` Deselect |
| Pitch | `↑ / ↓` ±1 semitone · `Shift + ↑ / ↓` ±1 octave · `Cmd + ↑ / ↓` ±10 cents · `S` Snap to semitone · `Q` Quantize to scale · `R` Reset pitch · `B` Bypass note |
| Shape | `Drag note side` Tighten · Tolerance · `Shift + Drag` Slide In · `Drag edge` Trim note · `Drag dot` Pitch point |
| Notes | `X` Split at cursor · `M` Merge notes · `Right-click` Note menu |
| View | `Z` Zoom to selection · `F` Fit whole item · `Cmd + Wheel` Zoom time · `Shift + Wheel` Scroll time · `Alt + Wheel` Zoom pitch · `H` Hide this list |
| Play | `Space` Play / stop · `W` Go to item start · `C` Cursor to note · `C + Wheel` Move cursor |

Same 30 rows as today; Edit is split into Pitch, Shape and Notes; General becomes Play, and `H` moves to View (it changes what the panel shows). Snap's key changes from `Double-click` to `S` (the key the Help modal and the note action bar teach; double-click stays in the Help modal).

One disclosure level (a header opens its body); headers predict their content (IA2). Primary display and action unchanged (IA3).

**Two shared columns (alignment).** Measured once per font, never a pixel constant:

- **Column A, the icon column:** its centre is where ImGui draws the header's fold arrow (the frame's horizontal padding plus half the font size, from the panel's left edge). The power icons centre on it. Group headings and the first keycap start at the arrow's left edge.
- **Column B, the text column:** the x of the header titles, passed to `Theme.collapsing_header` as `opts.text_offset` so it is the same number the rows use. Item names and their detail lines start on it.
- **Shortcut descriptions** start on one x for all six groups: column A's left edge + the widest key in the list (measured as keycaps) + `K.MODAL_SPACE.key_desc_gap`. Every group uses the same key width, so descriptions never shift between groups.
- **Right edge:** the row × and the Remove Selected button end on the same right edge, the panel's content edge minus `L.sm`.
- **Row cards** span the full panel width, like the headers. The active row's accent bar is drawn over the card's left edge and moves no content.
- **Vertical:** within a row, the power icon and the × centre on the two-line text block; the name and the detail line share column B.

## Wireframes

Panel at its default width (about 200 px), both sections open, the top row hovered, the second row active, the third bypassed:

```
A    B
┌──────────────────────────────┐
│▾   Pitched Items 3           │  header: arrow on A, title on B
│⏻   07_LeadVox copy        ×  │  hovered: hover fill, × shown
│    Lead Vox · 33.1.00 · 41 notes
│▌⏻  07_LeadVox copy        ×  │  active: accent bar, bold name, × shown
│    Lead Vox · 97.3.00 · 38 notes
│⏻   07_LeadVox copy           │  bypassed: icon and name dim, no extra text
│    Dbl Vox · 97.3.00 · 36 notes
│▾   Shortcuts                 │
│Select ───────────────────────│  heading starts on A's left edge
│[Cmd]+[A]          Select all │  keys on A's left edge
│[←]/[→]            Prev / next note
│[Shift]+[Click]    Select range
│Drag empty         Box select │  a gesture: plain text, no cap
│Pitch ────────────────────────│
│[↑]/[↓]            ±1 semitone│  descriptions on one shared x
│[S]                Snap to semitone
│ …                            │  body scrolls
└──────────────────────────────┘
```

Pitched Items folded (by the user only):

```
┌──────────────────────────────┐
│▸   Pitched Items 3           │  nothing else on the folded header
│▾   Shortcuts                 │
│Select ───────────────────────│
│ …  (fills the panel)         │
└──────────────────────────────┘
```

Panel at its minimum width (160 px): the name truncates with an ellipsis (tooltip has the full name, as today). The detail line drops its parts from the right as room runs out: first the note count, then the position; the track name truncates with an ellipsis last. Shortcut descriptions wrap in their column; keycaps never shrink below the widest key.

```
┌──────────────────────┐
│▾   Pitched Items 3   │
│⏻   07_LeadVox c… ×   │
│    Lead Vox · 33.1.00│  notes dropped
│▾   Shortcuts         │
│[Cmd]+[A]    Select   │
│             all      │  wraps
└──────────────────────┘
```

Narrow docker (about 260 px wide): unchanged. The canvas and panel minimums do not both fit, so the panel shows as the existing 20 px tag; `H` posts "Widen the window to show Shortcuts".

Wide short strip (about 1200 × 150): unchanged sharing (Pitched Items up to half the room under the headers, each body scrolls). Rows are now two lines tall, so about one and a half rows fit with both open; folding Shortcuts gives the rows all of it.

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Pitched Items body | empty | Unchanged text: "No pitched items stored." and the next step | ST6 |
| Shortcuts body | empty | Cannot be empty: fixed text | ST6 |
| Rows | working (analysis or batch running) | As today: rows read-only, every control's tooltip gives the reason; the × does not appear on hover while locked | ST3, EP2 |
| Rows | error: item missing | Name and detail dim; detail line reads "Item missing" in place of track · position · notes; power icon disabled with its reason in the tooltip; × still on hover and active (Remove works on a missing item, as today) | ST7, EP2, CL2 |
| Rows | outdated | As today: the small "outdated" tag before the ×, with its tooltip; it stays visible on rows without a × (the tag keeps its own slot) | ST1, CL2 |
| Rows | bypassed | Power icon and name in `P.text_dim`; detail line unchanged; tooltip says "Envelope bypassed: click to turn it on". The word "bypassed" is not added to the row (chat, 2026-11-28). This is colour only at rest (icon and name both dim), a deliberate exception to CL2 recorded under Acceptance criteria | ST1, CL2 |
| Rows | disabled with reason | Power icon while locked or missing: reason in its tooltip (`AllowWhenDisabled`) | EP2 |
| Rows | overflow / long names | Name: ellipsis plus tooltip (as today). Detail: parts dropped from the right, then ellipsis; the row tooltip lists track, position and notes in full. Many items: the clipper is kept | LG4, HI5 |
| Rows | unnamed track | Detail uses REAPER's own fallback ("Track 3") | ST4 |
| Shortcuts rows | overflow | Descriptions wrap; body scrolls | LG4 |
| Both | missing dependency | None new | HI7 |
| Both | Fancy Dark / Match Theme | Power icon on: `P.accent` if it reads at 3:1 on the row surface, else `P.text` (same rule as the existing key colour helper); off: `P.text_dim`. Keycaps as in the Help modal. Checked in both modes | CL4, HC1 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Power icon (row) | Click toggles the item's pitch envelope on / bypassed. HC2/HC3 n/a: discrete. Right-click on it opens the row menu (same as the name) | On (as today) | n/a | n/a | "Toggle Pitch Envelope Bypass" (unchanged) | n/a: fully undoable, not destructive |
| Row name + detail line | Unchanged: click, Cmd/Ctrl-click, Shift-click, double-click rename, right-click menu. The detail line is part of the same hit area | n/a | Position: `reaper.format_timestr_pos(pos, "", -1)` (project default, as the ruler); notes as "%d notes" ("1 note") | n/a | as today | as today |
| Row × | Shown while the row is hovered or is the active row; click asks to confirm (unchanged). Hidden elsewhere; Remove is always in the row menu | n/a | n/a | n/a | as today | Confirm (unchanged, HC4) |
| Section headers, `H`, divider, panel button | Unchanged | as today | as today | n/a | none | n/a |
| Shortcut rows | None: text only | n/a | Keys as keycaps (`K.keycaps_draw`); gestures of more than one word ("Drag empty", "Drag note side", "Right-click") drawn as plain text without a cap, as the Help modal draws gestures | n/a | n/a | n/a |

Keyboard map: unchanged. Esc (HC5) order unchanged; Space (HC6) unchanged; `H` unchanged (EP6). The Help modal's Buttons & Icons rows change: "Checkbox (item row)" becomes "Power icon (item row)" → "Pitch envelope on / bypassed"; "× (item row)" → "Remove the item from Pitched Items (shows on hover and on the open item)" (HP1, CN5).

Implementation notes for the builder (not user-visible):

- **Detail line cost (HI5):** cache per row guid `{ track_name, pos_text, notes }`, rebuilt when `GetProjectStateChangeCount` changes or the project's time format may have changed (rebuild on state change is enough: the ruler format is a project setting). Only rows the clipper draws are looked up.
- **Row height:** two lines: the default font for the name, `fonts.small` for the detail, `L.xs` between them; the card is at least the `icon_target` height so the 24 px × and power targets fit (MT1). The clipper's row height is this one fixed value.
- **Groups and order** come from `K.INFO_SECTIONS` `panel` fields as today (`K.PANEL_GROUPS` becomes `{ "Select", "Pitch", "Shape", "Notes", "View", "Play" }`); Snap's panel entry drops its `"Double-click"` short key so the `S` key shows.
- **Default panel width:** `K.panel_fit_w` measures keys as keycaps (`K.keycaps_layout` with `K.keycap_metrics`) instead of plain text, plus the new column positions.
- **Key text colour helper:** `K.panel_key_color` is no longer needed for keys (keycaps use `P.text`); its contrast check is reused for the power icon's on colour against the row surface.

## Copy deck

| Where | String |
|---|---|
| labels | `Pitched Items` + count (`Pitched Items (%d)` today; the count stays, the brackets go only if the user asks) · `Shortcuts` · groups `Select`, `Pitch`, `Shape`, `Notes`, `View`, `Play` |
| detail line | `%s · %s · %d notes` (track, position, count); `1 note`; `Item missing` |
| shortcut rows | as listed under Information architecture; `S` → `Snap to semitone` |
| tooltips | Power icon on: `Envelope on: click to bypass it` · off: `Envelope bypassed: click to turn it on` · locked: the existing analysing reason · missing: `The item no longer exists in this project` · × (unchanged) `Remove from Pitched Items and clear its envelope and saved analysis (asks to confirm)` · row tooltip adds `Track: %s` and `Position: %s` above `Notes: %d` |
| empty / error / confirm | Unchanged |
| status messages | Unchanged |
| Help modal | `Power icon (item row)` → `Pitch envelope on / bypassed` · `× (item row)` → `Remove the item from Pitched Items (shows on hover and on the open item)` |
| undo labels | Unchanged ("Toggle Pitch Envelope Bypass") |

`Cmd` reads `Ctrl` on Windows and Linux.

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Section headers | `Theme.collapsing_header` with `opts.text_offset` = column B | palette `btn`, `btn_h`, `btn_a`, `text` |
| Power icon | `Theme.icon_btn` with `Theme.icons.power` (Library proposal) | `Theme.layout.icon_target` (target), `Theme.layout.icon_md` (glyph); palette `accent` / `text` (on), `text_dim` (off) |
| Row ×  | `Theme.icon_btn` with `Theme.icons.close` (as today) | `Theme.layout.icon_target`, `Theme.layout.icon_md`; palette `text_dim`, `red` on hover |
| Row card, hover, selection, accent bar | draw list rects (as today) | palette `hover`, `select`, `accent`; `Theme.layout.rounding` |
| Name | `reaper.ImGui_Selectable` (as today) | `Theme.font_sizes.default`; bold font on the active row |
| Detail line | `reaper.ImGui_DrawList_AddText` inside the row's hit area | `Theme.font_sizes.small`; palette `text_dim` (`text` on a filled card, as the state tag today) |
| Group heading | `Theme.section_divider` | palette `text_dim` (was `yellow`) |
| Keys | `K.keycaps_draw` (script helper used by the Help modal) | palette `well`, `border`, `text`, `text_dim` |
| Description | `reaper.ImGui_TextWrapped` | palette `text` |
| Spacing | `reaper.ImGui_Dummy` | `Theme.layout.xs` (line gap in a row), `Theme.layout.sm` (row gap), `Theme.layout.md` (group gap) |

## Library proposals

- `Theme.icons.power(dl, cx, cy, hs, col)`: the standard power glyph (an open ring with a vertical bar through its gap), stroked like `Theme.icons.ring`. No existing icon says "on / off" without looking like a checkbox or a play button. Beneficiaries: this panel; any script with a per-row enable (Parameter Link's paused links, Mapper rows). Goes through the review skill's Tier C flow.

## Acceptance criteria

| Rule | Expectation |
|---|---|
| ST1 | Bypass state visible at rest on every row (icon colour and dim name); the active item named by bold name and accent bar |
| ST2 | Power icon click changes the icon in the same frame |
| ST3 | Locked rows during analysis as today |
| ST4 | Detail line shows the item's real track and position; unnamed tracks use REAPER's own name |
| ST5 | n/a: lifecycle unchanged |
| ST6 | Empty text unchanged |
| ST7 | A missing item says "Item missing" on its detail line |
| UC1 | Bypass keeps its one named undo point; no new undo points |
| UC2, HC5 | Esc order unchanged |
| UC3, UC4 | n/a: no new writes or selection changes |
| UC5, HC2, HC3 | n/a: no value controls in the panel |
| EP1, HC4 | Remove keeps its confirm; bypass is fully undoable |
| EP2 | Power icon disabled while locked or missing, reason in its tooltip |
| EP3, EP4 | Rows keyed by take GUID (as today); EP3 n/a |
| EP5 | Shortcuts rows never change with selection or mode. Deliberate exception, approved in chat 2026-11-28: the row × is shown only on the hovered and the active row; Remove is always reachable in the row menu |
| EP6 | `H` unchanged |
| CN1 | Headers via `Theme.collapsing_header`, icons via `Theme.icon_btn`, headings via `Theme.section_divider`, keys via the Help modal's keycap helper |
| CN2, CN3 | Tokens only; `Theme.icons.power` exists before use |
| CN4 | "Pitched Items", "Shortcuts", "bypass" used as today |
| CN5, HP1 | Panel rows still built from `K.INFO_SECTIONS`; Help legend rows for the power icon and × updated |
| CN6 | Position in the project's time format |
| RC1 | Power icon and × have tooltips and Help legend rows; the × is also in the row menu |
| RC2 | User terms only |
| EF1 | n/a: no adjustable control; bodies scroll |
| EF2, HC6 | Space forwarding unchanged |
| EF3 | n/a: canvas untouched |
| IA1 | Tiers as above |
| IA2 | One disclosure level; folded header carries only title and count |
| IA3 | Panel uses the default and small sizes and one bold weight |
| IA4 | The "On" label is removed (its meaning moves to the tooltip and Help) |
| LG1 | Group gap at least twice the row gap |
| LG2 | Header arrow, power icons, headings and first keycaps share column A; titles, names and detail lines share column B; descriptions share one x across groups; × and Remove Selected share the right edge |
| LG3 | Key column width from the widest measured keycap row |
| LG4 | Works at 160 px (name ellipsis, detail parts dropped, descriptions wrap), 260 px docker (tag), 1200 × 150 strip (bodies scroll) |
| MT1 | Power and × targets at `icon_target` (24 px) |
| MT2 | Row card hit areas as today; detail text measured in the small font it is drawn in |
| CL1, HC1 | Names, detail and descriptions 4.5:1 on their surface; power icon on and off at least 3:1 (state indicator) in both modes |
| CL2 | Missing is told by its words. Deliberate exception, approved in chat 2026-11-28: bypass is told by a dim icon and a dim name only (no text at rest); the tooltip and the Help legend say it |
| CL3 | Red only on the × hover (destructive) |
| CL4 | Checked in Fancy Dark and Match Theme |
| HI1 | Child windows unchanged (RB1) |
| HI2, HI3 | n/a |
| HI4 | n/a: nothing new persisted |
| HI5 | Detail cache keyed on the project state-change count; clipper kept; no per-frame track lookups for rows out of view |
| HI6 | `PushID(guid)` per row as today; the icon buttons use fixed `##` IDs |
| HI7 | n/a |
| RB13, RB15, RB19 | Clipper kept; tooltips through `Theme.tooltip` with `ForTooltip`; `format_timestr_pos` and `GetTrackName` checked with reaper-dev (2026-11-28) |

## Open questions / assumptions

- **Assumption: the count keeps its brackets** ("Pitched Items (3)"). The mockup showed the count without brackets in dim text; say if you want that.
- **Changed from the mockup: mouse gestures are plain text, not a pointer icon.** The Help modal already draws gestures as plain text without a keycap; matching it needs no new icons. A pointer / wheel icon would be two more Library proposals.
- **Assumption: the outdated tag stays** on the row (before the × slot), as today.
- **Not in scope, noticed:** `ds-lint.py` cannot run on this repo (palette drift); Cmd/Ctrl+Z is still not in the Help modal.
- HC6 conflicts: None.
