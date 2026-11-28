# Design: Fancy Pitch Correct: modals in the card style

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); its modal family (Re-analyze / analysis confirm, Settings & Audio Engine, Keyboard Shortcuts & Help, the confirm dialogs, the batch Analysis Complete card) → Editor / canvas
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (approved mockup rounds 1–3 in chat and asked to "spec and build", 2026-11-28)

## Summary

Every popup in Fancy Pitch Correct takes the look settled for the single-item Analysis card (`docs/design/pitch-correct-analysis-card.md`): a darker body, lighter tiles that group content under a small upper-case label, an accent primary button at the bottom right with Cancel to its left, red-tinted destructive actions in a red-edged "danger" tile, and amber notes for consequences. Content and behaviour stay as they are, with three exceptions the user chose: Item Value Defaults become editable in Settings, Help gets two tabs (Shortcuts with a filter, How it works in plain words), and per-row Reset buttons become a ↺ that lights up only when a value differs from its default. The style is built in the script first. The user means to carry it to all Fancy Scripts popups, which then moves its pieces into `_lib/theme.lua` (a library change with its own approval).

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Re-analyze… (analysis confirm with its settings form) | the item, its analysis values | as today (the analysis) | as today | Y, as today |
| Analysis form ↺ per row | the row's value and default | the form's value (not written until Re-Analyze) | none | n/a |
| Settings: engine, analysis defaults, appearance (unchanged behaviour) | ExtState | ExtState | ExtState | N: global settings, as today |
| Settings: Item Value Defaults (new: editable) | `K.sys_defaults` | the System Default of that value (`K.sys_default_set`) | ExtState | N: a global default, like the other settings; no confirm (not destructive, one value at a time, reversible by ↺ or double-click) |
| Settings: Restore Factory Defaults…, Clear, Wipe | as today | as today | as today | as today (their confirms stay) |
| Help: tab switch, filter text | none | none | none (session only) | n/a |
| Confirm dialogs (Wipe, Remove, Clear, Analyze N, Reset, Save as Default, Restore Factory) | as today | as today | as today | as today |
| Batch Analysis Complete card | the batch's written entries | nothing | none | n/a |

## References

- Native REAPER analogues: REAPER's Preferences group settings in framed boxes; the tiles follow that grouping. Keycaps follow macOS menu glyphs (⌘ ⇧ ⌥) on macOS (CN6).
- Redesigns only: baseline captures `settings_now.png` and the Re-analyze capture taken 2026-11-28 in this session (scratchpad); mockups `.superpowers/brainstorm/pitch-correct-modals.html`, `pitch-correct-modals-r2.html`, `pitch-correct-modals-r3.html` (r3 wins for Settings and Help). `ds-lint.py` baseline: not available (the linter stops on theme.lua palette drift, a known tooling issue).

## Context and job stories

1. When I re-analyze an item, I want the settings and the consequence in one glance, so I press Re-Analyze knowing what happens.
2. When I open Settings, I want each group to read as one box, with only the changed values standing out, so I can find and reset things quickly.
3. When I forget a shortcut, I want to type part of it and see only what matches.
4. When I'm new, I want a few friendly sentences that tell me how to start and what the script does.
5. When I confirm something that can't be undone, I want the danger to be obvious and Cancel to be the easy way out.

Checkpoint 2b was held as three rounds of mockups in chat on 2026-11-28 (the user liked all of round 1; round 2 settled the Help tabs and the Item Value Defaults list; round 3 made the values editable fields and rewrote How it works).

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | each modal's primary action, its settings and consequences | every use |
| 2 one disclosure away | Advanced (analysis form), Advanced DSP parameters, Diagnostics, the How it works tab, tooltips | occasional |
| 3 Settings | n/a (these are the Settings) | — |

## Information architecture

Shared shell for every modal: the title bar (unchanged), the body on `P.bg`, content in tiles, the footer with the buttons at the right (primary last). One disclosure level inside a tile (Advanced). Per modal:

- **Re-analyze…**: one tile "ANALYSIS SETTINGS" (right of the label: "as analyzed before", or "N changed") holding the form rows (label | control | ↺) and the Advanced disclosure; under it the consequence as an amber note; footer Cancel | Re-Analyze (accent).
- **Settings & Audio Engine**: two columns of tiles at `L.modal_xl` width: Pitch shift engine | Appearance & options, Analysis defaults | Item value defaults; then Diagnostics (a full-width tile holding its disclosure) and the Clear & wipe danger tile (full width); footer Close (accent).
- **Keyboard Shortcuts & Help**: a two-segment tab strip (Shortcuts | How it works). Shortcuts: a filter field, then one scrolling list with a tile per section (Selection & navigation, Pitch & note editing, Note topology & transport, Buttons & icons, Words used). How it works: two tiles, "Getting started" and "What it does". Footer Close (accent).
- **Confirm dialogs**: the question is the title; a destructive confirm opens with a red ! disc and a one-line warning; the body lines as today; a list (items affected) inside a tile; the consequence lines as amber notes; footer Cancel | confirm (red-tinted when destructive, accent when safe), right-aligned.
- **Batch Analysis Complete**: three stat tiles (Items, Tracks, Notes), then a "BY TRACK" tile (track | vocal range | key chip), then the lines (skipped media) as amber notes; footer Done (accent).

## Wireframes

Re-analyze (`L.modal_sm` and up, as today):

```
┌ Re-analyze 07_LeadVox copy.wav? ─────────── ✕ ┐
│ ┌ANALYSIS SETTINGS──────── as analyzed before┐│
│ │ Vocal Range     [Auto: A#3–D4       ▾]  ↺  ││
│ │ Detection Mode  [Clean / Strict     ▾]  ↺  ││
│ │ Quality / CPU   [Standard (Realtime)▾]  ↺  ││
│ │ ▸ Advanced                                 ││
│ └────────────────────────────────────────────┘│
│ ! Its values go back to the defaults. Key and │
│   Scale stay.                                 │
│                          [Cancel] [Re-Analyze]│
└───────────────────────────────────────────────┘
```

Settings (`L.modal_xl`, two columns; below 600 px of window width the tiles stack in one column):

```
┌ Settings & Audio Engine ──────────────────────────────────────── ✕ ┐
│ ┌PITCH SHIFT ENGINE──────────────┐ ┌APPEARANCE & OPTIONS──────────┐ │
│ │ Algorithm [élastique…  ▾] ↺    │ │ [Fancy ▾] Theme Mode         │ │
│ │ □ Keep each item's own …       │ │ ☑ Show Tooltips              │ │
│ └────────────────────────────────┘ │ Note Action Bar [Medium ▾]   │ │
│ ┌ANALYSIS DEFAULTS───────────────┐ └──────────────────────────────┘ │
│ │ note                           │ ┌ITEM VALUE DEFAULTS───────────┐ │
│ │ Vocal Range [Auto        ▾] ↺  │ │ note                         │ │
│ │ Detection   [Clean/Strict▾] ↺  │ │ Separation [ 50%] Mode [Nat▾]│ │
│ │ Quality     [Standard    ▾] ↺  │ │ Tighten    [  0%] Tolerance[8¢]│
│ │ ▸ Advanced DSP parameters      │ │ Strength   [100%] Slide In [0%]│
│ └────────────────────────────────┘ │ [Restore Factory Defaults…]  │ │
│ ┌▸ Diagnostics────────────────────────────────────────────────────┐ │
│ ┃CLEAR & WIPE [Clear Analysis & Envelope] [Wipe 3 Items…]         │ │
│                                                            [Close] │
```

Help (`L.modal_lg`, height fixed to the window's fit; the list scrolls):

```
┌ Keyboard Shortcuts & Help ───────────────── ✕ ┐
│ [  Shortcuts  |  How it works  ]              │
│ [Filter shortcuts…                          ] │
│ ┌SELECTION & NAVIGATION──────────── 2 of 15 ┐ │
│ │ [⌘][A]      Select all notes in phrase    │ │
│ │ …                                         │ │
│                                       [Close] │
```

Confirm (destructive):

```
┌ Wipe 3 items? ────────────────────────────── ✕ ┐
│ (!) ⌘Z can't bring the list back.               │
│ body lines…                                     │
│ ┌ITEMS──────────────────────────────────────┐   │
│ │ list…                                     │   │
│ └───────────────────────────────────────────┘   │
│ ! consequence lines                             │
│                          [Cancel] [Wipe 3 Items]│
```

Narrow docker (~260 px) and short strip: every modal is capped to the window by `K.fit_modal` as today and its body scrolls; tiles keep their padding, Settings stacks to one column, values shorten with a tooltip (LG4).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Form rows | at default | ↺ dim (disabled, tooltip "Already at its default") | EF1 |
| Form rows | changed | the control's left edge in accent; ↺ lit (tooltip "Restore the default value") | ST1 |
| Item value defaults | at factory | fields plain; Restore Factory Defaults… disabled with its reason | ST2 |
| Item value defaults | changed | the field's accent edge; Restore enabled; "N values differ" | ST1 |
| Help filter | no match | "No shortcuts match "x"." in the list | ST6 |
| Help filter | match | rows filtered, sections without a match hidden, "n of m" right of each tile label, the match highlighted | ST2 |
| Confirm | blocked | the reason line above the buttons and the confirm disabled with tooltip (as today) | ST7 |
| Batch card | skipped media / failures | amber note lines | ST7 |
| Card | empty | n/a: every modal has content | ST6 |
| Card | working | n/a here (the Analysis card keeps its running state) | ST3 |
| Card | error | as today in each modal | ST7 |
| All | disabled with reason | as today (tooltip with AllowWhenDisabled) | EF1 |
| All | overflow / long names | titles and item names shortened with a tooltip; bodies scroll | LG4 |
| All | missing dependency | n/a | HI7 |
| All | Fancy Dark / Match Theme | palette keys only; Match Theme takes `P.bg` / `P.card` from the REAPER theme | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| ↺ (form and settings rows) | Click | n/a | n/a | n/a | none (form) / none (ExtState) | none: restores one default |
| Item value default fields (Separation, Tighten, Tolerance, Strength, Slide In) | `param_drag`: drag, Cmd-drag fine (HC2), Cmd-click to type, double-click resets to the factory value (HC3) | the factory value | as the top bar (%, ¢) | the value's `K.LIMITS` | none (ExtState) | none |
| Item value default Mode | Combo (Natural / Classic / Hard) | factory | — | — | none | none |
| Help tabs | Click | Shortcuts | — | — | — | — |
| Help filter | Type; Esc clears it first (HC5), then closes the modal | empty | case-insensitive substring of key or description | — | — | — |
| Confirm buttons | Click; Enter confirms where it does today; Esc cancels | Cancel has default focus | — | — | as today | as today |

Keyboard map: HC5 innermost first, in each modal: an open combo → an active field (the filter: Esc clears it, then a second Esc closes the modal) → the modal. HC6: no Space forwarding while a modal is open (as today). Help lists no new keys.

## Copy deck

| Where | String |
|---|---|
| labels | Tile labels (upper-case): "ANALYSIS SETTINGS", "PITCH SHIFT ENGINE", "ANALYSIS DEFAULTS", "APPEARANCE & OPTIONS", "ITEM VALUE DEFAULTS", "DIAGNOSTICS", "CLEAR & WIPE", "SELECTION & NAVIGATION", "PITCH & NOTE EDITING", "NOTE TOPOLOGY & TRANSPORT", "BUTTONS & ICONS", "WORDS USED", "GETTING STARTED", "WHAT IT DOES", "ITEMS", "TRACKS", "NOTES", "BY TRACK" · tabs "Shortcuts", "How it works" · filter hint "Filter shortcuts…" · form note "as analyzed before" / "%d changed" |
| tooltips | ↺: "Restore the default value" / "Already at its default" (existing strings) · item value field: "Drag to change, %s-drag for fine steps. %s-click to type a value, double-click for the factory value." |
| empty / error / confirm | Help: `No shortcuts match "%s".` · destructive confirm warning line: "%s+Z can't bring this back." where the confirm is not undoable (Wipe, Remove, Restore Factory Defaults), none for undoable ones · Words used: "Reset — Undo your edits to the notes", "Clear — Throw away the analysis", "Remove — Take an item off Pitched Items", "Wipe — Remove every item" |
| How it works | Getting started: "Select a vocal item in REAPER, then click **Analyze**. Fancy Pitch Correct listens to it and draws every note the singer sang as a block on the grid, with the actual pitch running through it as a line." / "To fix a note, drag it up or down, or select it and press S to snap it to the nearest note. The values in the top bar, like **Strength** and **Tighten**, set how firmly notes are pulled into tune: they change the selected notes, or the whole item when nothing is selected. Press Space to listen." · What it does: "It works out the singer's range and the song's key from the whole track, then nudges each note toward the right pitch, as gently or as firmly as you set it." / "Your audio is never changed. The correction is a pitch envelope on the item, so you can switch it off with the item's checkbox in Pitched Items, and undo any step with %s+Z." |
| status messages | unchanged |
| undo labels | unchanged |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Modal body | `Col_PopupBg` pushed around each `BeginPopupModal` (script-local for now) | `P.bg` |
| Tile | script helper (draw-list rect behind a group: `DrawList_ChannelsSplit`, content on channel 1, rect on channel 0) | `P.card`, `L.md` padding, `L.sm` gap, `L.rounding`; label `fonts.small`, `P.text_dim` |
| Danger tile | same, with a left edge | `P.red`, label tinted from `P.red` |
| Controls inside a tile | `FrameBg` / `Button` faces pushed to the well | `P.well`, `P.hover` |
| ↺ | `Theme.icon_btn` with a script-local reset icon (a 300° arc and an arrowhead on the draw list) | `P.text`, `P.text_dim` |
| Primary button | `Theme.toggle_button` "on" look | `P.btn_on`, `P.on_text` |
| Destructive button | `K.push_danger` / `K.pop_danger` (existing) | `P.red_d`, `P.red_h` |
| Amber note | text with a "!" in `P.yellow` | `P.yellow`, `P.text_dim` |
| Red ! disc | draw-list circle + text | `P.red`, `Theme.label_on(P.red)` |
| Tabs | two `Theme.toggle_button`s on a `P.well` strip | `P.well`, `P.card` |
| Keycaps | draw-list rect behind each key part | `P.well`, `P.border`, `fonts.small` bold |
| Filter match | draw-list rect behind the matched text | `P.accent_d` |
| Batch stats and track tiles | as the Analysis card's tiles | `P.card`, `fonts.large_bold` |

**Spacing rules (revision 2, 2026-11-28, after the user's review in REAPER: "spacing is too tight; match the mockups and make global rules").** One table of named constants in the script (`K.MODAL_SPACE`), used by every modal; values are sums of `L.*` tokens taken from the mockups' CSS (12 / 10 / 8 / 6 / 4 px):

| Rule | Mockup | Constant (tokens) |
|---|---|---|
| Modal body padding | 12 px | `L.lg` |
| Tile padding, horizontal / vertical | 12 / 12 px (revision 3: 10 / 8 was too tight) | `L.lg` / `L.lg` |
| Gap between tiles (both directions) | 6 px | `L.sm + L.xs` |
| Tile label → first content line | 8 px (revision 3) | `L.md` |
| Gap between form rows | 5 px (≈ 27 px row pitch) | `L.sm` + frame height |
| Gap label column → control | 10 px | `L.md + L.xs` |
| Wrapped body text: extra space between lines | line-height 1.35 (≈ 4–5 px at 13 px) | `L.sm` |
| Paragraph text (How it works): extra space between lines / after a paragraph | line-height 1.55 / 10 px | `L.sm + L.xs` / `L.md + L.xs` |
| Shortcut rows: gap between rows / key → description | 5 / 14 px | `L.sm` / `L.lg + L.xs` |
| Keycap padding / gap between caps | 1×6 px / 3 px | `L.xs`×(`L.sm + L.xs`) / `L.xs` + a dim "+" |
| Tabs / filter → next element | 8 px | `L.md` |
| Footer: gap above the buttons / button padding / gap between buttons | 12 px / 4×12 px / 6 px | `L.lg` / `L.sm`×`L.lg` / `L.sm + L.xs` |
| Tiles in one row | equal height | the row's tallest (measured the previous frame) |

Wrapped text never uses `TextWrapped` in these modals: a script word-wrapper draws each line with the line gap above (ImGui has no line-height setting).

**Revision 2 changes by modal (the user's review):**
- Re-analyze: no amber "values go back to the defaults" line, no "as analyzed before" note; form labels `P.text_dim`; combos flat on the well with a small dim ▾ (no separate arrow square), as the mockup.
- Single and batch Analysis cards, running and done: the batch card uses tiles while it runs too (progress, then the BY TRACK tile with "–" for tracks not heard yet). Done: column heads TRACK / VOCAL RANGE / KEY, track names bold, keys in chips.
- Find Range and Key Again card: the line "Items already analyzed keep theirs." moves into its ⓘ tooltip.
- Settings: label-left rows in every tile ("Algorithm", "Theme Mode", "Note Action Bar", as the mockup), no "Reset section" buttons (each row's ↺ and Restore Factory Defaults remain), equal tile heights per row, the danger buttons followed by their dim scope text ("the active item", "everything in Pitched Items").
- Help tabs: the selected tab is the `P.card` face with bold `P.text`, the other `P.text_dim` on the well (not the accent, which stays for the one primary button). Keycaps of a chord are joined by a dim "+" ("Cmd + A").

**Revision 3 (2026-11-28, the user's second review):** tiles roomier (above); checkboxes in modals use a slim frame padding (`L.sm` × `L.xs`/2) so the box is near the text height; disclosures (Advanced, Advanced DSP Parameters, Diagnostics) sit flush left with the content above them; Settings: the notes under Analysis Defaults and Item Value Defaults become an ⓘ in the tile's label row with the note as its tooltip, "Already at the factory defaults" is dropped (the count shows only when values differ); "Clear & Wipe" becomes **Clear Data** with one sentence under its label ("Removes the analysis and pitch correction, from the open item or from every item in Pitched Items.") and two buttons, **Clear This Item** and **Clear All Items**, with no scope text; "Wipe" is renamed "Clear all" everywhere the user reads it (its confirm "Clear all N items?" / "Clear N Items", the Pitched Items menu "Clear All Items (N)…", its status "Cleared N items.", its undo label "Clear All Pitched Items (N)", Help's Words Used).

**Revision 4 (2026-11-28, the user's third review):**
- The batch card's track tile has no "BY TRACK" label (its column heads say it); the analysis form's tile has no "ANALYSIS SETTINGS" label (the title says it).
- Settings: Diagnostics is removed with its code (the Split Markers layer, its setting and its drawing). Notes inside tiles use the body font size, not the small one.
- Every confirm is sized to its content (no empty space above the buttons).
- **The analysis form becomes one canvas card for new analysis, Re-analyze and Analyze Selected Items.** Today the new-analysis form is an old-style panel on a blank canvas, and Re-analyze / Analyze Selected Items are true modals, which block the Pitched Items list (the user could not select more items while Re-analyze was open). Instead:
  - The canvas always draws its note rows (lanes and note names); an item that has notes keeps them drawn. Over them a dim layer (the modal scrim's colour, on the canvas only), and centred on the canvas a card drawn like a modal: a title strip ("Analyze 07_LeadVox copy.wav", "Re-analyze 07_LeadVox copy.wav", or "Analyze 3 items"), the `P.bg` body, the form tile (rows, ↺, Advanced, no label), the items tile when more than one item is selected (as the batch confirm's list), the existing notes as amber notes (an item with edits: "…replaces their notes and any edits", the undo line), and the footer: Cancel (only when the card was opened from the "…" menu over an analysed item) and the primary: "Analyze Item" / "Re-Analyze" / "Analyze N Items" — red-tinted when edits would be lost, accent otherwise.
  - It is not a popup: the top bar and the Pitched Items list stay usable while it shows. Selecting rows in Pitched Items (or items in REAPER) updates the card's targets and its title and button at once, as the empty-canvas button does today.
  - It shows on an item with no notes (as today), and on an analysed item after "Re-Analyze…" or "Analyze Selected Items (N)…" until Cancel, Esc (HC5: innermost first; the card counts as the canvas's innermost layer), or the analysis starts. The Analysis card (progress and results) replaces it when the analysis starts.
  - Undo, batch behaviour, Save as Default and the form's values are unchanged.

**Revision 5 (2026-11-28):** messages name Undo in words, never the shortcut ("Undo reverts this.", "Undo restores them.", "This can't be undone."; the Help shortcut list keeps its keys); Item Value Defaults' fields share the tile's width so the right column ends at the tile's padding like the other tiles; Clear Data shows no reason text under its buttons (a disabled button's tooltip says why).

## Library proposals

None for this build. Once the style is approved here, a follow-up proposes `Theme.tile_begin` / `Theme.tile_end`, `Theme.icons.reset`, `Theme.keycap`, a darker `PopupBg`, and the "controls in a tile" faces for `_lib/theme.lua`, and migrates the other scripts.

## Acceptance criteria

- HC1: tile labels and text ≥ 4.5:1 on `P.card`; body text on `P.bg`; controls in tiles on `P.well` (theme.lua fits `text` / `text_dim` on all three); the red ! disc label fitted by `Theme.label_on`.
- HC2 / HC3: the Item value default fields use `param_drag` (Cmd-drag fine, Cmd-click type, double-click factory value).
- HC4: every destructive confirm keeps its modal; Cancel first; Esc cancels.
- HC5: innermost first in every modal, the Help filter included.
- HC6: unchanged (no forwarding while a modal is open).
- ST1: a changed value is marked by the accent edge and a lit ↺.
- ST2: every action keeps its existing feedback.
- ST6: the filter's no-match state names the text.
- ST7: consequences and blocked reasons stay in the modal.
- CL2: changed state is an edge plus a lit icon, not colour alone; destructive is red plus a "!" and the action's name.
- CL4: palette keys only.
- IA2: one disclosure level inside a tile.
- IA3: one accent primary per modal.
- LG4: modals capped to the window, bodies scroll, Settings stacks below 600 px.
- CN4: Close / Cancel / Done as today; tabs "Shortcuts" and "How it works".
- CN5: the Help content equals the real handlers (the shortcut table stays `K.INFO_SECTIONS`; Buttons & icons and Words used come from the existing Icons rows and Terms).
- HI6: tab, filter, ↺ and field IDs fixed and unique per row.
- UC3: unchanged.
- RB9: unchanged.

## Open questions / assumptions

- Assumption (my call): the darker body applies to every Fancy Pitch Correct popup now (the user's direction), script-local until the theme follow-up.
- Assumption (my call): Settings uses `L.modal_xl` width; below 600 px of window width its tiles stack into one column.
- Assumption (my call): the Help modal remembers its tab for the session; the filter is cleared each time Help opens.
- Assumption (my call): the "can't bring this back" line shows only on confirms that are not undoable (their existing `safe` flag and consequence text decide).
- HC6 conflicts: None.
