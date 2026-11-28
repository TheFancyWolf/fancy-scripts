# Design: Fancy Pitch Correct: Analysis card (tiles + keyboard)

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the Analysis card → the window's modal family (Editor / canvas)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (approved the HTML mockups in chat and asked to "Spec and Build", 2026-11-28)

## Summary

The Analysis card opens over the note canvas whenever an analysis runs and stays until the user closes it. This revision redesigns what it shows. The results become three tiles of the same height (Vocal Range, Key, Notes), and a two-octave keyboard below them shows the sung range and the notes of the key. A close call on the key is offered only when the two keys use different notes. It appears inside the Key tile as ‹ key › arrows with an amber "2 fit" badge. Where the values came from moves into an ⓘ tooltip in the title bar. The card's primary display is the result tiles and its primary action is **Done**, which keeps whichever key is shown. This supersedes the "Analysis card" layout, wireframes and copy in `docs/design/pitch-correct-auto-range-key.md` (revision 2); everything else there stands.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Card opens and fills in while an analysis runs (single, batch, Find Range and Key Again) | the running analysis | nothing | none | n/a: nothing written |
| Cancel (running) | nothing | nothing | none | n/a: the run writes nothing |
| ‹ › on a close call (switch the shown key) | the card's two candidates | nothing until Done | none | n/a: nothing written |
| Done / Enter with the runner-up shown | the item, its track | the item's Key / Scale and envelope, the track's record ("Set Key", via `K.scale_changed`) | take and track data in one undo block | Y: one undo point after the analysis's |
| Done / Enter with the key in use shown, or Esc | nothing | nothing | none | n/a |
| ⓘ hover | the card's model | nothing | none | n/a |
| Key finding drops a runner-up with the same notes (relative major/minor) | the track's pitch tally | the track's record (`alt_key_idx` only when notes differ) | P_EXT in the analysis's undo block, as today | Y, as today |

## References

- Native REAPER analogues: none for the card itself (REAPER has no analysis dialog). The keyboard follows the piano roll's key layout: C labels under the keys, black keys shorter, octaves from C (CN6).
- Redesigns only: baseline capture is the user's screenshot of v2.29.0 (the plain label/value card, 2026-11-28). The polished v2.30.0 card from the same day is the code base. `ds-lint.py` baseline: not available, because the linter stops on the palette drift between theme.lua and its port (a tooling issue, recorded since 2026-11-24).
- Mockups the user approved: `.superpowers/brainstorm/analysis-card-tiles-keyboard.html` and `.superpowers/brainstorm/analysis-card-close-call.html` (this doc wins where they differ: the button always reads "Done").

## Context and job stories

1. When an analysis finishes, I want the range, key and note count at a glance, so I can tell whether it worked before I start editing.
2. When the key is a close call, I want to flip between the two candidates and see their notes on a keyboard, so I can pick the one that matches the song.
3. When I wonder where a value came from (the track heard earlier, my own choice, a fallback), I want to find out without it cluttering the card.
4. When I'm working fast, I want Enter or Esc to close the card without reaching for the mouse.

Checkpoint 2b was held as four rounds of mockups in chat, 2026-11-28. The user chose the result tiles, the keyboard from option B, the arrows from option 4 with an amber badge, dots only for the selected key, no legend, no "from track" line, and a button that always reads "Done".

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | Item name, Vocal Range, Key, Notes, keyboard, Done; on a close call the "2 fit" badge and ‹ › | Every analysis |
| 2 one disclosure away | Where the range and key came from (ⓘ tooltip); what "2 fit" means (badge tooltip) | Occasional |
| 3 Settings | n/a | none |

## Information architecture

One modal, top to bottom: the title bar ("Analysis Complete" + ⓘ), the item row (check + bold name), the result tiles, the keyboard, any warning lines, and the footer (Done, right-aligned). While it runs: the step line, the progress bar, the tiles with pending values, and Cancel. Primary display: the tiles. Primary action: Cancel while running, then Done. One disclosure level (the tooltips); IA2 OK. The batch card keeps its track list (no tiles, no keyboard), restyled only in its footer.

## Wireframes

Default (`L.modal_sm` wide, 420 px), done:

```
┌ Analysis Complete ⓘ ──────────────────────────┐
│ ✓ 07_LeadVox copy.wav                          │
│ ┌VOCAL RANGE──┐ ┌KEY──────────┐ ┌NOTES──┐      │
│ │ A#3 – D4    │ │ A# Major    │ │ 32    │      │
│ └─────────────┘ └─────────────┘ └───────┘      │
│ ▕▔▌▔▌▔▕▔▌▔▌▔▌▔▕▔▌▔▌▔▕▔▌▔▌▔▌▔▕   (two octaves) │
│ C3              C4              C5             │
│                                        [Done]  │
└────────────────────────────────────────────────┘
```

Close call (notes differ):

```
│ ┌VOCAL RANGE──┐ ┌KEY    [2 fit]┐ ┌NOTES──┐      │
│ │ A3 – F4     │ │ ‹ C Major ›  │ │ 31    │      │
```

Running:

```
┌ Analyzing 07_LeadVox copy.wav ───────────────┐
│ Listening to track "Test"…                     │
│ [██████████░░░░░░░░░░░░ 42%]                   │
│ ┌VOCAL RANGE──┐ ┌KEY──────────┐ ┌NOTES──┐      │
│ │ listening…  │ │ listening…  │ │ waiting│     │
│                                      [Cancel]  │
```

Narrow (the card is capped to the window by `K.fit_modal`, ~260 px): the tiles keep their three columns, and values that no longer fit are shortened with the full text in a tooltip (LG4). The keyboard scales to the content width; below about 10 px per white key it draws without the C labels. Wide short strip: the card is centred and held inside the window as today (`K.card_center`); a strip shorter than the card makes it its own OS window (RB9, unchanged).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Tiles | working | Pending values in `P.text_dim`: "listening…", "finding…", "waiting" | ST3 |
| Tiles | done | Values in `P.text`, large bold | ST2 |
| Key tile | close call | "2 fit" badge (amber) and ‹ key ›; the key in use is shown first | CL2 |
| Keyboard | done | The sung range lit in accent; dots on the shown key's notes only, all one size: yellow, and green for the root | CL2 |
| Keyboard | Chromatic or no key | Dots on all twelve notes, ring on C (Chromatic) | ST4 |
| Card | empty | n/a: the card exists only while a run has something to show | ST6 |
| Warning lines | error: no singing found | Range tile "Generic Vocal"; line: "No singing found on track "Test": used the Generic Vocal range." | ST7 |
| Warning lines | error: key not told | Key tile "C Chromatic"; line: "Not enough singing to tell the key: kept C Chromatic." | ST7 |
| Warning lines | error: media unreadable | The existing skipped line ("Couldn't read 2 of 12 items…") | ST7 |
| Warning lines | no pitched notes | Notes tile "None"; line: "No pitched notes found. Try another Vocal Range or Detection Mode." | ST7 |
| Card | disabled with reason | n/a: no disabled controls | ST2 |
| Tiles | overflow / long names | A value that doesn't fit is shortened with the full text in its tooltip; the item name likewise | LG4 |
| Card | missing dependency | n/a: no SWS / js_ReaScriptAPI use | HI7 |
| All | Fancy Dark / Match Theme | Surfaces, accent, green and amber from the palette; the root's green dot is `P.canvas.preview`, the same green as corrected pitch | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| ‹ › (Key tile, close call) | Click; Left / Right arrow keys. HC2 / HC3 n/a: discrete | The key in use | Key name + scale ("C Major") | Two choices; either arrow switches | None (nothing written until Done) | n/a |
| Done | Click; Enter / Keypad Enter | n/a | n/a | n/a | "Set Key" only when the runner-up is shown | No confirm: one undo point |
| Cancel (running) | Click; Esc | n/a | n/a | n/a | None | Nothing was written |
| ⓘ (title bar) | Hover | n/a | n/a | n/a | None | n/a |

Keyboard map: Esc cancels a running card and closes a done one without changing the key (HC5: the card is the innermost layer). Enter = Done. Left / Right switch the key on a close call. Space is not forwarded while the modal is open (HC6). The Info modal's shortcut table gains "Left / Right: switch between two keys in the Analysis card" (HP1).

## Copy deck

| Where | String |
|---|---|
| labels | Tile labels (small, upper-case): "VOCAL RANGE" · "KEY" · "NOTES" · badge: "2 fit" · button: "Done" (running: "Cancel") · titles as before ("Analysis Complete", "Analyzing …") |
| tooltips | ⓘ (lines as they apply): `Vocal range and key: from track "Test", heard earlier.` · `Vocal range: heard on track "Test" for this analysis.` · `Vocal range: from track "Test", heard earlier.` · `Vocal range: Tenor, your choice.` · `Key: found from track "Test".` · `Key: from track "Test", heard earlier.` · `Key: your choice.` · `Key: this item's own, kept from its earlier analysis.` · closing line when the track was heard: `Find Range and Key Again (in the … menu) listens to the track afresh.` · badge: `These two keys fit about equally well. Use ‹ › or the arrow keys to switch; Done keeps the one shown.` |
| empty / error / confirm | `No singing found on track "Test": used the Generic Vocal range.` · `Not enough singing to tell the key: kept C Chromatic.` · `No pitched notes found. Try another Vocal Range or Detection Mode.` · the existing skipped and re-analysed lines |
| status messages | unchanged |
| undo labels | "Set Key" (unchanged) |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Title-bar ⓘ | `Theme.icons.info` drawn after the title text, with `Theme.tooltip` on hover | `P.text_dim`, `P.text` (hovered) |
| Card body | `Col_PopupBg` pushed for this popup only | `P.bg` (the other popups stay `P.panel` for now) |
| Item row | `Theme.icons.check` in a `P.green` disc; name in `fonts.default_bold` | `L.sm` |
| Tiles | draw-list rects, labels in `fonts.small`, values in `fonts.large_bold` | `P.card` (lighter than the card's `P.bg` body), `P.text_dim`, `P.text`, `L.sm` (gap), `L.md` (padding), `L.rounding` |
| "2 fit" badge | `Theme.badge` with `opts.color` | `P.yellow`, `L.btn_sm` |
| ‹ › | `Theme.icon_btn` with `Theme.icons.tri_left` / `Theme.icons.tri_right` | `P.text` |
| Keyboard | draw list | white keys `P.thumb`, black keys `P.border`, lit `P.accent` / `P.accent_press`, dots `P.yellow` (the key's notes) and `P.canvas.preview` (the root), each with a `P.border` ring, C labels `fonts.small` `P.text_dim` |
| Done | `Theme.toggle_button` "on" look (as the Analyze button) | `P.btn_on`, `P.on_text` |
| Progress (running) | `Theme.progress_bar` | as today |

## Library proposals

None.

## Acceptance criteria

- HC1: tile values and labels keep ≥ 4.5:1 on `P.card` and `P.bg` (theme.lua fits `text` and `text_dim` on both); badge label fitted by `Theme.badge`; dots ≥ 3:1 on the key faces (the dark ring guarantees it on lit and white keys).
- HC2 / HC3: n/a, no value controls.
- HC4: Done with the runner-up writes one undo point; nothing else writes.
- HC5: Esc cancels a running card and closes a done one, with no key change; routed through `Shortcut()`.
- HC6: n/a while the modal is open.
- ST2: Done closes at once; a key switch redraws the keyboard on the same frame.
- ST3: running cards keep the progress bar and Cancel.
- ST4: the tiles show the values in effect; fallbacks (Generic Vocal, kept key) are stated in a warning line.
- ST7: every fallback or error has a line in the card, not only in the tooltip.
- CL2: the shown key is named in text; the root ring is a shape, not colour alone.
- CL4: all colours come from the palette and follow Match Theme.
- IA3: one primary action (Done, accent); no more than three type sizes in the card (small, default, large).
- LG4: long values and names shorten with a tooltip; the keyboard scales with the card.
- CN4: the button is always "Done"; "Cancel" while running.
- HI6: the arrows and the badge use `###` / fixed IDs; the title keeps `###analysis_card`.
- UC1: one "Set Key" point for a switched key, none otherwise.
- RB9: unchanged (the card is capped to the window).

## Open questions / assumptions

- Revised with the user (2026-11-28, after the first build): the card's body is `P.bg` (pushed as `Col_PopupBg` for this popup only) and the tiles `P.card`, so the tiles sit lighter on a darker body as in the mockups; the user means to carry this style to every popup in Fancy Scripts if it works here; the title reads "Analysis Complete"; the ⓘ tooltip puts a blank line between its sentences; the root is a green dot and the key's other notes yellow dots (no amber ring).
- Match Theme: `P.bg` and `P.card` come from the REAPER theme (`col_main_bg2`, `col_tr2_bg`); a theme where the track colour is not lighter than the main background shows the tiles darker than the body. Not checked: the user's session runs Fancy Dark.
- Assumption (my call): the keyboard appears only once the card is done, so the card doesn't jump while it runs.
- Assumption (my call): the "Find Range and Key Again" card uses the same tiles (Vocal Range, Key) and keyboard. The batch card keeps its track list.
- Assumption (my call): key finding skips a runner-up with the same notes and offers the next candidate with different notes if it is within the same margin (`K.PRE.KEY_CLOSE`).
- HC6 conflicts: None.
