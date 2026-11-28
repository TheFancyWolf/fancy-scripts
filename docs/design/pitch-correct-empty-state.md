# Design: Fancy Pitch Correct: empty canvas and the item row

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the analysis form card on the canvas → Editor / canvas (its card family, as in `docs/design/pitch-correct-modals.md`)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (approved in chat with "Approve, build it", including the EP5 exception, 2026-11-28)

## Summary

When the window opens with no audio item selected, the canvas today shows the whole "Analyze an item" card. Its only instruction is one dim line, and below it sit three settings and a greyed-out Analyze button that do nothing until an item is picked. This design replaces that card, while nothing is selected, with an empty state drawn on the canvas: a small picture of an item being clicked in the arrange view, the heading "Select an audio item" and one line of instruction. Once an item is selected the card returns, and its body opens with an item row (a waveform thumbnail, the item name in large bold, then track · start · length) instead of naming the item only in the dim title strip. Primary display with nothing selected: the instruction. Primary action once an item is open: Analyze Item (unchanged).

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Empty state shows (no open item, fewer than two audio items selected, nothing analysing) | the item selection (`state.target_take_guid`, `K.batch_peek`) | nothing | none | n/a: nothing written |
| Empty state with a selection that can't be analysed (MIDI item, item without audio) | `state.selection_issue` | nothing | none | n/a: nothing written |
| Item row shows (single item open, the card showing on its own or asked from "…") | the take name, its track name and colour, item position and length, the take's peaks (`K.take_wave`) | nothing | none | n/a: nothing written |
| Analyze Item / Re-Analyze (unchanged) | as today | as today | as today | as today |
| Top-bar item pill brightens once an item is open | `state.target_take_name` | nothing | none | n/a |

The disabled settings form shown with nothing selected (`K.canvas_form` returning a defaults form with `K.FORM_COPY.no_target`) goes away: its values were never used, and defaults stay editable in Settings as today.

## References

- Native REAPER analogues: the Media Explorer and the MIDI editor with nothing open draw an empty, quiet area; REAPER itself has no illustrated empty states, so the picture follows the arrange view's own look (track lanes, an item outlined when selected, the system pointer). CN6: item start shown as REAPER's ruler shows it (`format_timestr_pos`, mode -1), length as `format_timestr_len`, as the batch list already does.
- Redesign baseline: screenshot of v2.30.0 taken 2026-11-28 in the user's session (the empty "Analyze an item" card, docked). `ds-lint.py` baseline: not available (the linter stops on the palette drift between theme.lua and its port, recorded since 2026-11-24).
- Mockups the user chose: `.superpowers/brainstorm/pitch-correct-empty-state.html`, option **A** (picture + one instruction) and option **1** (item row), 2026-11-28.

## Context and job stories

1. When I open Pitch Correct with nothing selected, I want to see at once what to do, so I'm not left reading settings that don't apply yet.
2. When I click a vocal item in the arrange view while the window is docked, I want the window to confirm which item it picked, in a size I can read from a glance, so I know I'm about to analyse the right take.
3. When several items share a name ("Vox.wav" on three tracks), I want the track and position beside the name, so I can tell them apart.
4. When I select a MIDI item by mistake, I want the empty state to say why it isn't picked up, so I can choose an audio item instead.

Checkpoint 2b was held as one round of mockups in chat on 2026-11-28. The window lives docked under the arrange view, is opened a few times per project, can be open during playback, and is mostly used with the mouse. The user chose option A for the empty canvas and option 1 for the item row.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | Empty state: picture, heading, instruction, batch hint. Card: item row (thumbnail, name, track · start · length), the settings form, Analyze Item | Every time the window opens, and before every analysis |
| 2 one disclosure away | Full item name in a tooltip when shortened; Advanced settings (unchanged) | Long names; occasional tuning |
| 3 Settings | Analysis defaults (unchanged) | Set once |

## Information architecture

The canvas has one of two faces before an item is analysed.

- **Empty canvas** (no open item): no card; the canvas is dimmed with the card's dim layer (`K.form_card_dim`), as behind the other modals. The empty state is centred on the canvas: picture, heading, instruction, hint. There is nothing to click; the next step is in REAPER's arrange view. The top bar stays as today (its controls disabled with their existing reasons, EP5).
- **Analysis card** (an item open, not analysed, or asked from "…"): as today, with the title strip reduced to a verb and the item row added as the first block of the body, above the form. Order: item row, info lines, form tile, items tile (batch), amber notes, footer.

Primary display, empty canvas: the heading. Primary action, card: Analyze Item. Disclosure levels: one (Advanced), unchanged (IA2).

## Wireframes

Default (docked strip, canvas about 1600 × 700), nothing selected:

```
┌ top bar: [No Audio Item] [C] [Chromatic] … (disabled, as today) ──────────────┐
│ B4                                                                             │
│ A4                    ┌──────────────────────────────┐                         │
│ G4                    │ ▭▭▭  [▓▓waveform▓▓]          │   picture (draw list)   │
│ F4                    │            ↖ pointer  ▭▭▭    │                         │
│ E4                    └──────────────────────────────┘                         │
│ D4                        Select an audio item                (large bold)     │
│ C4            Click one or more items in the arrange view.    (default, dim)   │
└────────────────────────────────────────────────────────────────────────────────┘
```

Item open (the card, `L.modal_sm` wide as today):

```
┌ Analyze ──────────────────────────────────────┐
│ ┌──────┐ 07_LeadVox copy.wav          (large bold)
│ │∿∿∿∿∿∿│ ■ Test · 261.1.00 · 0:42      (small, dim; ■ = track colour)
│ └──────┘                                       │
│ ┌ form tile ─────────────────────────────────┐ │
│ │ Vocal Range     [Auto            ▾] ↺      │ │
│ │ Detection Mode  [Clean / Strict  ▾] ↺      │ │
│ │ Quality / CPU   [Standard        ▾] ↺      │ │
│ │ ▸ Advanced                                  │ │
│ └─────────────────────────────────────────────┘ │
│                                  [Analyze Item] │
└─────────────────────────────────────────────────┘
```

Narrow docker (~260 px): the empty state drops the picture when the canvas is narrower than the picture plus `L.lg` at each side; heading and lines wrap, centred. The item row keeps the thumbnail; the name shortens with "…" and its full text in a tooltip; the meta line shortens from the right (the length goes first, then the start), the track name stays.

Wide short strip (1200 × 150, canvas about 110 px tall): the picture is dropped when the canvas is shorter than picture + text + `L.lg` margins; if even the text doesn't fit, only the heading and the first instruction line show. The card keeps today's behaviour (body scrolls, footer in view); the item row stays at the top of the scrolling body.

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Canvas | empty | Picture, "Select an audio item", the instruction and the batch hint | ST6 |
| Canvas | error: unusable selection | Same picture; heading "Select an audio item"; the first line is the existing reason ("MIDI item selected: select an audio item" / "Selected item has no audio: select an audio item") in `P.yellow`, then the instruction | ST7 |
| Canvas | working | n/a: an analysis has an open item, so the card or the pitch line shows | ST3 |
| Card | working | Unchanged (form locked with `K.LOCKED_REASON`, progress card) | ST3 |
| Item row | peaks not built yet / silent item | Thumbnail drawn as the empty `P.well` frame; no fallback line | ST3 |
| Card | disabled with reason | Unchanged: Analyze Item disabled while busy, reason in its tooltip | EP2 |
| Item row | overflow / long names | Name shortened with "…", full name in a tooltip on hover; meta line shortened from the right | LG4 |
| Item row | batch (2+ items) | n/a: the batch card keeps its ITEMS tile and gets no item row | ST4 |
| All | missing dependency | n/a: no SWS / js_ReaScriptAPI use | HI7 |
| All | Fancy Dark / Match Theme | All colours from the palette; the thumbnail's waveform in the track colour (`get_target_track_color`), falling back to `P.accent` when the track has none | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Empty state | None (display only); mouse wheel and canvas gestures behave as on an empty canvas today | n/a | n/a | n/a | None | n/a |
| Item row | Hover the name: full name tooltip (only when shortened). HC2 / HC3 n/a: display only | n/a | Start: `format_timestr_pos(pos, "", -1)`; length: `format_timestr_len(len, "", pos, -1)` | n/a | None | n/a |
| Analyze Item (unchanged) | Click; Enter | n/a | n/a | n/a | as today | as today |

Keyboard map: unchanged. Esc on the empty canvas follows today's chain (HC5: nothing on the canvas to close; the window closes only when floating). Space is forwarded as today (HC6). No new shortcuts, so the Info modal is unchanged (HP1).

## Copy deck

| Where | String |
|---|---|
| labels | Empty heading: "Select an audio item" · card title strip: "Analyze" (single item, new), "Re-analyze" (single item, analysed), "Analyze 3 items" (batch, unchanged) |
| tooltips | Item name: the full take name, only when shortened |
| empty / error / confirm | "Click one or more items in the arrange view." · error lines: the existing `issue_midi` / `issue_no_audio` strings |
| status messages | unchanged |
| undo labels | none (nothing written) |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Empty picture: lanes | draw list rects | `P.panel` (lanes), `P.btn_h` (other items, with the waveform faint in `P.text_dim` at `K.EMPTY_PIC_GHOST`), `L.rounding` |
| Empty picture: the selected item | draw list rect + outline, waveform as a polyline of fixed sample shape | fill `P.accent_e`, outline and waveform `P.accent`, `L.border` |
| Empty picture: pointer | draw list polygon | `P.text` fill, `P.bg` outline |
| Picture size | scaled from the large font size (width 16 × `Theme.font_sizes.large`, height 0.36 × width) so it follows the font scale | — |
| Heading | `Theme.push_font` with `fonts.large_bold`, centred with `Theme.hcenter` | `P.text` |
| Instruction / hint | `K.text_wrap` centred (`fonts.default` / `fonts.small`) | `P.text_dim` (instruction), `P.text_dim` small (hint), `P.yellow` (error line), `L.sm` between picture and heading, `L.xs` between lines |
| Item row thumbnail | draw list: `P.well` rect, peaks from `K.take_wave` drawn as min/max lines | track colour or `P.accent`, `L.rounding`; height = the name line + the meta line, width 1.5 × height |
| Item row name | `fonts.large_bold`, shortened with `fit_text` | `P.text` |
| Item row meta | `fonts.small`; a square swatch of the track colour before the track name | `P.text_dim`, `L.sm` (gap thumbnail → text) |
| Gap item row → form | `K.gap(S.block_gap)` (the card's own block spacing) | `K.MODAL_SPACE.block_gap` |
| Card title strip | unchanged (`P.title`, `P.text_dim`) | — |
| Top-bar item pill | its existing draw, text switched to `P.text` when an item is open | `P.text`, `P.text_dim` |

## Library proposals

None.

## Acceptance criteria

- ST6: with no item open and fewer than two items selected, the canvas shows the picture, the heading and the instruction; never the disabled form.
- ST7: a MIDI or no-audio selection names the reason in the empty state, in `P.yellow`.
- ST3: the card's working states are unchanged.
- ST4: the batch card keeps its ITEMS tile; no item row with two or more items.
- EP2: Analyze Item keeps its disabled reason while busy; the top bar's disabled controls keep theirs.
- EP5: the top bar's controls stay in place, disabled, as today. The settings form is not hidden inside a visible card: the whole card is replaced by the empty state (see Open questions).
- IA2: one disclosure level (Advanced), unchanged.
- IA3: empty state uses two sizes (large bold, default) plus small for the hint; the card adds large bold for the name: card sizes are small, default, large (≤3), two weights.
- LG4: at ~260 px the picture drops and the text wraps; at a 110 px tall strip the picture drops first, then the hint and second line; the item name shortens with a tooltip.
- HC1: heading `P.text` and lines `P.text_dim` on `P.bg` ≥ 4.5:1 (theme.lua fits both); the yellow error line on the canvas ≥ 4.5:1 (checked when built, in both theme modes); the pointer has a `P.bg` outline so it shows on the lit item.
- HC2 / HC3: n/a, no value controls added.
- HC4: n/a, nothing written.
- HC5: Esc unchanged (the empty state adds no layer).
- HC6: Space forwarded as today.
- CL2: the selected item in the picture differs by outline, not colour alone.
- CL4: all colours from the palette; works in Fancy Dark and Match Theme.
- CN6: start and length formatted as REAPER's ruler shows them.
- HI6: the item row's tooltip hit area uses a fixed ID (`##form_card_item`).
- RC2: copy uses "audio item", "arrange view", "analyze", not take / GUID / accessor.
- DV1: no canvas gesture changes; the empty state is display only.

## Open questions / assumptions

- Revised with the user (2026-11-28, after the first build): the empty state sits on the same dim layer as the analysis card and the other modals. An item that was never analysed closes when the selection becomes empty or holds no audio item, so the empty state comes back without a relaunch; an analysed item stays open as before. The item length keeps following REAPER's timeline format. The instruction is one line, "Click one or more items in the arrange view." (the second line and the hint are gone), and the grey items are lighter with a faint waveform so they read as items.

- EP5 exception (approved by the user, 2026-11-28): EP5 asks for controls to be disabled with a reason rather than hidden. Today's disabled form follows EP5 literally, but the user asked for it to go because it competes with the instruction. The design replaces the whole card with the ST6 empty state, rather than hiding controls inside a card that stays, and keeps the top bar's controls in place and disabled.
- Assumption (my call): the empty state has no button. The next step happens in the arrange view, and a button there would only repeat the instruction.
- Assumption (my call): the instruction does not say "above", because the window can float or dock anywhere (the reason option C was not chosen).
- Assumption (my call): the Pitched Items sidebar text ("No pitched items stored. Select an audio item in REAPER and click Analyze.") stays as it is; it describes the list, not the canvas.
- Assumption (my call): the item row also shows when the card is asked from "…" (Re-Analyze) over an analysed item, so the item is named the same way in both cases.
- HC6 conflicts: None.
