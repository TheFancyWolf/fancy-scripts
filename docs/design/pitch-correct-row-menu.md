# Design: Fancy Pitch Correct — Pitched Items Order and Row Menu

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the row menu is a popup of that window (same archetype)
Status: Approved
Date: 2026-12-04
Approver: TheFancyWolf (in chat)

## Summary

Two changes to the Pitched Items panel. The list is ordered by where each item starts on the timeline, not by when it was analyzed, so it reads like the arrange view. The right-click menu of a row grows from three entries (Rename, Remove, Clear All) to the item commands the top bar and "…" hold: Bypass, Re-Analyze, Find Range and Key Again, Reset, Apply to Other Items, the two Set as Default entries, and Clear This Track. A right-click opens the row's item first, so every entry acts on the item the canvas and the top bar show. Key, Scale, Range and the value rows stay out of the menu (the user, in chat). The primary display stays the canvas; the menu's first entries stay Rename and Bypass.

This replaces the row-menu part of `docs/design/pitch-correct-context-menus.md` and the "Right-click: row menu, selection unchanged" line of `docs/design/pitch-correct-items-multi-select.md`.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| List order: by item start, then track, top to bottom | each listed item's start and track number, read when the project changes or an item joins the list | none | none (the order is worked out, never stored) | n/a: no write. After an undo that moves an item back, the list follows on the same project change |
| Right-click a row: it becomes the open item; outside the row selection it also becomes the only selected row and its item the only selected item in REAPER (as a plain click, without scrolling the arrange view) | take, item | item selection (as a row click today: no undo point) | none | n/a: selection only, as a row click today |
| Row menu → Rename… (as today) | take name | take name | none | Y: as today |
| Row menu → Bypass (new here; the row's power icon does the same) | the item's pitch envelope | envelope bypass | none | Y: "Toggle Pitch Envelope Bypass", as the icon |
| Row menu → Re-Analyze… / Analyze Selected Items (N)… (new here; in "…" today) | open item, selected items | opens the analysis card; the analysis it starts writes as today | take data, as today | Y: as today (one undo point per analysis or batch) |
| Row menu → Find Range and Key Again (new here; in "…", Key / Scale and Range menus today) | the item's track | track record, the open item's key | track data, inside the undo block | Y: "Find Range and Key: <track>", as today |
| Row menu → Reset N notes / Reset selected (N) (new here; in "…" today) | notes | pitch envelope, take data | take data | Y: as today; resetting every note of an item with edits keeps its confirm |
| Row menu → Apply to Other Items… (new here; in "…" today) | open item, other pitched items | opens the Apply confirm, as today | take data | Y: as today |
| Row menu → Set as System Default… · Set as Track Default (new here; in "…" today) | open item's values | ExtState / track data, as today | System Default: ExtState; Track Default: track data | System Default N (ExtState): keeps its confirm. Track Default Y, as today |
| Row menu → Remove Item… / Remove N Items… (as today) | session list | as today | as today | N, as today: keeps its confirm |
| Row menu → Clear This Track… (new here; Settings > Clear Data today) | the row's track, the pitched items on it | removes them, forgets the track's range and key | as today | N with items, as today: keeps its confirm, which names the track and the count |
| Row menu → Clear All Items (N)… (as today) | session list | as today | as today | N, as today: keeps its confirm |

## References

- Native REAPER analogues: the arrange view's item menu (a right-click on an item outside the selection selects it first; inside the selection the menu acts on the selection), the Media Explorer and Region/Marker Manager lists (sortable by position). CN6: right-click opens the menu; no Alt or Shift repurposed.
- Redesigns only: baseline: code only (`K.draw_items_body`, the `##row_menu` popup: Rename…, Remove Item… / Remove N Items…, Clear All Items (N)…). No capture was taken for the design; the build is checked in real REAPER. `ds-lint.py` baseline: not available, it still stops with "theme.lua palette drifted from ds-lint's port of build_palette" (recorded in the context-menus doc).

## Context and job stories

Where the menu lives, how often it is used, playback and mouse use were confirmed for this same menu in `docs/design/pitch-correct-context-menus.md` (2026-11-28): a popup over the floating or docked main window, used every few minutes while editing, often during playback, mostly with the mouse. The entries were confirmed in chat on 2026-12-04: no Key and Scale, no Range, no value rows, and Clear This Track added.

1. When I look for a phrase in Pitched Items, I want the rows in the order the items play, so the list matches what I see in the arrange view.
2. When I move an item in REAPER, I want its row to move with it, so the list never shows a stale order.
3. When I spot a row that needs another analysis, I want to right-click it and re-analyze, so I don't have to open it and then go to "…".
4. When I have several rows selected and right-click one, I want Analyze and Remove to act on all of them, the same as today's Remove does.
5. When a whole track's corrections are wrong, I want to clear that track from one of its rows, so I don't have to open Settings.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | the list in timeline order; each row's power icon and × (unchanged) | read on every visit to the panel |
| 2 one disclosure away | the row menu and its entries | a few times per session; every entry keeps its other route (top bar, "…", Settings) |
| 3 Settings | Clear Data (Clear This Item, Clear This Track, Clear All Items), unchanged | a few times per project |

## Information architecture

Regions: the Pitched Items list (unchanged but for its order) and the row menu, one disclosure level (IA2). Primary display: the canvas (unchanged). Primary action of the menu: its first entries, Rename and Bypass (IA3).

**List order.** Rows are sorted by:

1. the item's start on the timeline, earliest first;
2. for the same start, the track, top to bottom;
3. for the same start and track (two takes of one item), the order they had.

Rows whose item is missing from the project go last, in the order they had. The order is worked out again when the project changes (an item moved, undo, redo, a project tab switch) and when an item joins the list (an analysis, a batch, a redo). While an analysis or a batch runs, the script does not read project changes (as today), so an item moved in REAPER during it moves in the list when it ends. The Apply to Other Items checklist reads the same list, so it shows the same order.

**Row menu**, top to bottom; `─` is a separator:

Rename… (Double-click) · Bypass ✓ ─ Re-Analyze… or Analyze Selected Items (N)… · Find Range and Key Again · Reset N notes ─ Apply to Other Items… · Set as System Default… · Set as Track Default ─ Remove Item… or Remove N Items… · Clear This Track… · Clear All Items (N)…

Groups: the item itself; analysis and notes; its values to other places; removal, scope small to large as in Settings > Clear Data.

**What a right-click does before the menu shows.**

- On a row outside the row selection (or with one row selected): the row becomes the open item and the only selected row, and its item the only selected item in REAPER. This is a plain click without the scroll of the arrange view.
- On a row inside a selection of two or more rows: the selection stays; the row becomes the open item.
- On a row whose item is missing: nothing opens, the selection stays.

**What each entry acts on.** Re-Analyze… / Analyze Selected Items (N)… and Remove Item… / Remove N Items… follow the row selection: one row, that item; two or more with the clicked row among them, all of them. Every other entry acts on the clicked row's item (the open item), and Clear This Track… on its track.

Left out on purpose: Key and Scale, Range, the value rows (the user, in chat); Layers, Note Tone, Settings and Help (the window's, not the item's).

## Wireframes

The menu is a popup sized to its content, so the window's width does not change it; ImGui keeps it inside the screen near an edge. Default floating, narrow docker and wide short strip all show the same menu.

One row selected (or a right-click outside the selection):

```
┌──────────────────────────────────────┐
│   Rename…               Double-click │
│ ✓ Bypass                             │   ← ticked while the item's envelope is bypassed
├──────────────────────────────────────┤
│   Re-Analyze…                        │
│   Find Range and Key Again           │
│   Reset 14 notes                     │
├──────────────────────────────────────┤
│   Apply to Other Items…              │
│   Set as System Default…             │
│   Set as Track Default               │
├──────────────────────────────────────┤
│   Remove Item…                       │
│   Clear This Track…                  │
│   Clear All Items (12)…              │
└──────────────────────────────────────┘
```

Right-click inside a selection of three rows:

```
┌──────────────────────────────────────┐
│   Rename…               Double-click │
│   Bypass                             │
├──────────────────────────────────────┤
│   Analyze Selected Items (3)…        │
│   Find Range and Key Again           │
│   Reset 14 notes                     │
├──────────────────────────────────────┤
│   Apply to Other Items…              │
│   Set as System Default…             │
│   Set as Track Default               │
├──────────────────────────────────────┤
│   Remove 3 Items…                    │
│   Clear This Track…                  │
│   Clear All Items (12)…              │
└──────────────────────────────────────┘
```

The list, before and after (items analyzed in the order Chorus, Verse 2, Verse 1):

```
before                         after
┌ Pitched Items (3) ───────┐   ┌ Pitched Items (3) ───────┐
│ ⏻ Chorus                 │   │ ⏻ Verse 1                │
│   Lead · 1:02.000 · 31 n │   │   Lead · 0:08.500 · 22 n │
│ ⏻ Verse 2                │   │ ⏻ Chorus                 │
│   Lead · 1:40.250 · 27 n │   │   Lead · 1:02.000 · 31 n │
│ ⏻ Verse 1                │   │ ⏻ Verse 2                │
│   Lead · 0:08.500 · 22 n │   │   Lead · 1:40.250 · 27 n │
└──────────────────────────┘   └──────────────────────────┘
```

Long names: no entry holds a user name (the track's name is in Clear This Track's tooltip and its confirm), so nothing truncates (LG4).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| List | empty | unchanged: "No pitched items stored." and the next step | ST6 |
| List | working | while an analysis or batch runs the rows are locked, as today; an item it adds appears at its timeline place | ST3 |
| List | error | a missing item's row sits at the bottom with "Item missing", as today's text | ST7 |
| List | overflow / long names | unchanged: the name and detail line truncate, the tooltip has the full text | LG4 |
| Row menu | empty | n/a: it opens only on a row | ST6 |
| Row menu | working | while an analysis runs the rows are locked and the menu does not open, as today | ST3 |
| Row menu | error | a command refused at run time posts its existing status message. If the open item changes while the menu is up (REAPER's selection changed), the menu closes | ST7 |
| Row menu | disabled with reason | each entry greys with its reason in its tooltip, shown on the disabled entry. Missing item: every entry but Remove and Clear All Items, "item not in project". Find Range and Key Again: `K.find_again_reason`. Reset: "Nothing to reset: no edited notes" is still a status message after the click, as in "…". Apply: "No other pitched items". Set as System / Track Default: "Already the system default", "Already the track default", "The item has no track". Clear This Track…: "The item has no track" | EP2 |
| Row menu | overflow / long names | none: fixed labels | LG4 |
| Row menu | missing dependency | n/a | HI7 |
| Both | Fancy Dark / Match Theme | stock menu entries and separators from the pushed theme; nothing new is drawn | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Row (name or power icon) | right-click: opens the item and the menu as described under Information architecture. Click, Cmd/Ctrl-click, Shift-click and double-click unchanged. HC2/HC3 n/a: not a value | — | — | — | none (selection only) | n/a |
| Rename… | as today | — | — | — | as today | undoable |
| Bypass | click toggles the item's pitch envelope, as the power icon; ticked while bypassed; the menu closes | — | — | — | "Toggle Pitch Envelope Bypass" | undoable |
| Re-Analyze… / Analyze Selected Items (N)… | click opens the analysis card on the canvas (`K.request_analyze`); with two or more rows selected the card is the batch over them, as today from "…" | — | — | — | as today | the card states what is lost, as today |
| Find Range and Key Again | click runs `K.find_again_request()` on the item's track | — | — | — | "Find Range and Key: <track>" | undoable |
| Reset N notes / Reset selected (N) | click runs the "…" Reset (same label, same rules: selected notes at once, every note of an item with edits asks first) | — | — | — | as today | as today |
| Apply to Other Items… | click opens the Apply confirm for every value (`K.apply_open`) | — | — | — | as today | confirm as today |
| Set as System Default… · Set as Track Default | as in "…" (`K.default_menu_items`) | — | — | — | as today | System Default keeps its confirm (ExtState, HC4) |
| Remove Item… / Remove N Items… | as today | — | — | — | as today | confirm as today |
| Clear This Track… | click opens the Settings confirm for the row's track ("Clear track "<name>"?", with the item count, Cancel first, Esc = Cancel). Its tooltip says what it clears, as the Settings button's | — | — | — | as today | confirm as today |
| Clear All Items (N)… | as today | — | — | — | as today | confirm as today |

Keyboard map: unchanged. HC5: Esc closes the menu (innermost) through `ImGui_Shortcut`, as today. HC6: Space is not forwarded while a popup is open, as today. No new keys (EP6 unaffected). HP1: the Help row "Right-click a row" and the row tooltip are updated (Copy deck).

## Copy deck

| Where | String |
|---|---|
| labels | `Rename…` (`Double-click`) · `Bypass` · `Re-Analyze…` / `Analyze Selected Items (3)…` · `Find Range and Key Again` · `Reset 14 notes` / `Reset selected (3)` (the "…" label, unchanged) · `Apply to Other Items…` · `Set as System Default…` · `Set as Track Default` · `Remove Item…` / `Remove 3 Items…` · `Clear This Track…` · `Clear All Items (12)…` |
| tooltips | Clear This Track…, enabled: the Settings button's text, e.g. `Clears the 5 items on "Lead" in Pitched Items and forgets the range and key heard on it`. Re-Analyze…: what the item was analyzed with, as in "…". Disabled reasons: the existing strings (`item not in project`, `Wait for the analysis to finish`, `No other pitched items`, `Already the system default`, `Already the track default`, `The item has no track`, `Nothing saved on track "<name>"`). Row tooltip, last paragraph gains: `Right-click for the item's menu` |
| empty / error / confirm | unchanged: the existing confirms (Remove, Clear Track, Clear All, Apply, System Default, Reset all notes) |
| status messages | unchanged: each command posts what it posts from "…" or Settings |
| undo labels | unchanged |
| help | "Right-click a row" → `Row menu: rename, bypass, analyze again, reset, apply or save its values, remove, clear its track or all items` |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| menu entries, tick, shortcut column, separators | `reaper.ImGui_MenuItem`, `reaper.ImGui_Separator` (stock), through the script's `K.menu_entry` | theme push defaults |
| disabled reasons and the Clear This Track tooltip | `Theme.tooltip` with `HoveredFlags_ForTooltip \| HoveredFlags_AllowWhenDisabled` | — |
| list rows | unchanged | unchanged |

## Library proposals

None.

## Acceptance criteria

- ST1: the open item is named in the top bar and marked in the list at rest; after a right-click it is the clicked row.
- ST2: each command posts the status message it posts from its other route.
- ST3: nothing long-running starts without the analysis card; the menu does not open while an analysis runs.
- ST4: counts in labels (notes, selected items, all items) are live; the list order is the items' order now.
- ST5: n/a: no lifecycle change.
- ST6: n/a for the menu; the list's empty text is unchanged.
- ST7: run-time refusals post the existing messages; the menu closes if the open item changes under it.
- UC1: no new undo label; every write is the existing single undo block of its command. Sorting and the right-click's selection write no undo point.
- UC2: Esc closes the menu first.
- UC3: the list re-sorts on the project state change, with the model reload it already does.
- UC4: a right-click outside the selection selects the row's item, as a plain click and as REAPER's arrange view do; inside the selection nothing changes. Recorded here as intended.
- UC5: n/a: no value control.
- EP1: Remove, Clear This Track, Clear All, System Default and Reset all notes keep their confirms.
- EP2: every disabled entry has its reason in a tooltip shown on the disabled entry.
- EP3: n/a: no value control.
- EP4: rows and menu entries are keyed by take GUID; the sort never stores an index.
- EP5: entries never hide by state. Re-Analyze… / Analyze Selected Items (N)… and Remove Item… / Remove N Items… are one entry each whose label follows the selection.
- EP6: n/a: no new key.
- CN1: stock menu entries through `K.menu_entry`; no new widget.
- CN2: no raw colours or sizes.
- CN3: every helper named exists.
- CN4: each label is the one its other route uses ("Clear This Track", "Find Range and Key Again", "Apply to Other Items…", the Reset label); the menu form adds "…" where a confirm or card follows.
- CN5: the Help row and the row tooltip are updated in the same change.
- CN6: right-click menu; right-click selects an unselected row first, as REAPER's item menu.
- RC1: commands are named in words; the shortcut column carries only the real gesture (Double-click).
- RC2: no internal words.
- HP1: Help's "Right-click a row" lists the new contents.
- EF1: bulk actions on the row selection (Analyze, Remove).
- EF2: unchanged, see HC6.
- EF3: n/a: the canvas is not touched.
- IA1: the commands are Tier 2 here and keep their other routes.
- IA2: one disclosure level.
- IA3: the canvas stays the primary display; the menu's first entries are the item's own (Rename, Bypass).
- IA4: no debug entries.
- LG1: four groups divided by separators.
- LG2: n/a: stock menu rows.
- LG3: the menu is as wide as its longest entry.
- LG4: no user names in entries; the popup stays on screen at every window size.
- MT1: stock menu rows, the height of every other menu's.
- MT2: n/a: nothing custom drawn.
- CL1: stock menu text on the popup surface, as the other menus.
- CL2: Bypass's state is a tick, not colour.
- CL3: no red in the menu; the confirms keep theirs.
- CL4: checked in Fancy Dark and Match Theme.
- DV1: n/a: excluded for this archetype.
- HI1: the menu stays in its Begin/EndPopup pair, drawn after the row's style is popped (RB1).
- HI2: n/a: no new window.
- HI3: n/a.
- HI4: no new stored setting.
- HI5: the sort runs when the project changes or an item joins the list, never per frame; a disabled test per entry is cheap and runs only while the menu is open.
- HI6: every entry keeps a stable `###` ID; rows keep `PushID(guid)`.
- HI7: n/a.
- RB9: n/a: a popup, not a modal; the confirms are the existing ones.
- HC1: stock menu text; nothing new to measure.
- HC2: n/a: no value control.
- HC3: n/a: no value control; right-click opens the menu.
- HC4: undoable entries have no confirm and post a status; the others keep their confirms.
- HC5: Esc innermost first, through `ImGui_Shortcut`.
- HC6: unchanged: Space is not forwarded while a popup is open.

## Amendments after the build (2026-12-04)

- **Bypass's tick is at the right edge**, where ImGui draws a menu entry's tick, as in the note menu. The wireframes show it at the left.
- **A right-click writes REAPER's item selection only when it changes it.** When the row's item is already the only selected item, nothing is written: REAPER can add an undo entry for a selection change (the user's preference), and a right-click on the open row should not add one.

## Open questions / assumptions

- **Right-click selects the row (changed from what was said in chat).** In chat the right-click was described as opening the item "without changing your row selection". That holds inside a selection. Outside it, the row becomes the only selected row, because the analysis card analyzes whatever is selected in REAPER: with rows A, B, C selected, Re-Analyze on row D would otherwise open the batch card for A, B, C. This also replaces the multi-select doc's "Right-click: row menu, selection unchanged".
- **One Analyze entry, not two.** "…" lists Re-Analyze… and Analyze Selected Items (N)… separately; with two or more items selected both open the same batch card. The row menu has one entry whose label follows the selection, as Remove does.
- **Bypass acts on the clicked row only**, also inside a multi-selection (each row's power icon stays the way to bypass several).
- **Missing items go last.** A row whose item is deleted drops to the bottom on the next project change and returns to its timeline place when an undo brings the item back.
- **No arrange scroll on right-click.** A plain click scrolls the arrange view to the item; a right-click does not (it is on the way to a command, not a visit).
- **Reset keeps its "…" label** ("Reset 14 notes", lower-case "notes"), so the two menus read the same.
- HC6 conflicts: None.

## Amendment (2026-12-05)

- **Bypass acts on the selected rows.** When the menu was opened on a row that is one of two or more selected rows, Bypass bypasses or turns on every selected row (they take the state the row gets), as the row's power icon does: see "the power icon and Solo act on the selected rows" in `docs/design/pitch-correct-row-solo.md`. Asked by the user in chat on 2026-12-05.
