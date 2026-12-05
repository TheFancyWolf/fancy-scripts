# Design: Fancy Pitch Correct — Solo Button on Pitched Items Rows

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the Pitched Items panel is a region of that window
Status: Approved
Date: 2026-12-04
Approver: TheFancyWolf (in chat; the amendment "Cmd-click and REAPER's solo yellow" too, the same day)

## Summary

Each Pitched Items row gets a Solo button right after its power (bypass) icon. A click solos the track the row's item is on and unsolos every other track, so only that track is heard whatever was soloed before. It is REAPER's own track solo, so the S on the track in REAPER and the S on the rows always agree, and every row of a soloed track shows it lit: the user can move from item to item on one track and keep hearing only that track. A second click unsolos the track. Ctrl/Cmd-click adds the row's track to the tracks already soloed, so a lead and its harmonies can be heard together. The lit button is yellow, the colour REAPER's own solo button has. The primary display stays the canvas; nothing else in the row changes but the name starting one button further right.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Solo button, off → on: solo the row's track alone | the solo state of every track | every other track unsoloed; the row's track soloed (in place, REAPER's default kind) | none | Y: one undo block; the lit state is read from REAPER, the script keeps none |
| Solo button, Ctrl/Cmd-click, off → on: add the row's track to the solo | that track's solo state | the row's track soloed (in place); every other track untouched | none | Y: one undo block |
| Solo button, on → off (plain or Ctrl/Cmd-click): unsolo the row's track | that track's solo state | that track unsoloed; other tracks untouched | none | Y: one undo block |
| Lit state of the button | the row's track solo state, read while the row is drawn | none | none | n/a: no write |

## References

- Native REAPER analogues: the track's S button and its "solo exclusive" click (unsolo all others, solo this one); the solo kind is "solo in place", what a plain click on S gives by default. CN6: REAPER's word "unsolo"; the letter S; no Alt or Shift repurposed. A plain click on REAPER's S adds a track to the solo; here the plain click is the exclusive one (the user's choice) and Ctrl/Cmd-click adds, as Ctrl/Cmd-click adds a row to the list's selection. REAPER's lit S is yellow in its default theme: the lit chip is the palette's `yellow`.
- Redesigns only: baseline: the row as captured on 2026-12-04 during the row-menu build (power icon, name, detail line, × on hover). `ds-lint.py` baseline: not available (it still stops with "theme.lua palette drifted").

## Context and job stories

Checkpoint 2b, in chat on 2026-12-04: the user asked for "a Solo button next to the bypass button" doing "REAPER's exclusive solo", and chose the track level over the item level: "I'll probably be skipping around at the same track". The panel's context is as confirmed in `docs/design/pitch-correct-side-panel.md`: docked or floating, used every few minutes, often during playback, mostly with the mouse.

1. When I'm tuning a vocal and other tracks are playing or soloed, I want one click on its row to hear only its track, so I don't have to find the track in REAPER and clear the other solos.
2. When I move to the next item on the same track, I want the solo to stay, so I keep listening the same way.
3. When I'm done, I want one click to unsolo, and to see at a glance on the rows which track is soloed.
4. When I solo or unsolo the track in REAPER itself, I want the rows to show it, so the panel never disagrees with REAPER.
5. When I want to hear the lead with its harmonies, I want to add a second track to the solo from its row, so I don't have to go to REAPER's track panel. (Asked in chat on 2026-12-04; Ctrl/Cmd-click chosen over "solo the selected rows".)

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | the Solo button on every row, beside the power icon | used while listening, many times per session |
| 2 one disclosure away | none | — |
| 3 Settings | none | — |

## Information architecture

One region, the Pitched Items row. Left to right: power icon · Solo · name (detail line under it) · state tag · ×. Primary display and primary action of the window are unchanged (IA3). No disclosure level is added (IA2).

Rules of the button:

- **Lit** when the row's track is soloed in REAPER, by any route (this button, another row of the same track, REAPER's own S).
- **Click while off:** every track is unsoloed, then the row's track is soloed. One undo point.
- **Ctrl/Cmd-click while off:** the row's track is soloed; every other track keeps its state. One undo point.
- **Click or Ctrl/Cmd-click while lit:** the row's track is unsoloed. Other soloed tracks stay soloed. One undo point.
- **Lit colour:** yellow, as REAPER's own solo button.
- It does not open the row's item and does not change any selection, like the power icon.
- Disabled with its reason while the item is missing from the project or an analysis runs, like the power icon.

## Wireframes

The panel is a fixed-width column of the window, so the window's width does not change the row: default floating, narrow docker and wide short strip show the same row at the panel's width. The two widths that matter are the panel's default and its minimum.

Panel at its default width (track "Lead" soloed; both of its rows lit):

```
┌ Pitched Items (3) ─────────────────┐
│ ⏻ [S] Verse 1                      │   ← [S] lit: filled yellow chip, dark letter
│       Lead · 0:08.500 · 22 notes   │
│ ⏻ [S] Chorus                     × │   ← the open, hovered row
│       Lead · 1:02.000 · 31 notes   │
│ ⏻  S  Harmony                      │   ← off: dim letter, no fill
│       BVs · 1:02.000 · 18 notes    │
└────────────────────────────────────┘
```

Panel at its minimum width: the name and the detail line give up the room (they truncate with "…", full text in the tooltip, as today); the power icon, Solo and the × slot keep their size.

```
┌ Pitched Items (3) ──────┐
│ ⏻ [S] Verse 1           │
│       Lead · 0:08.500   │
│ ⏻ [S] Chorus          × │
│       Lead · 1:02.0…    │
└─────────────────────────┘
```

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Solo button | empty | n/a: it is drawn only on a row | ST6 |
| Solo button | working | n/a: the solo is immediate | ST3 |
| Solo button | error | the track went between the frame and the click: nothing is written, status "This item is no longer in the project" | ST7 |
| Solo button | disabled with reason | missing item: dim, tooltip "The item no longer exists in this project". Analysis running: dim, tooltip "Wait for the analysis to finish". Both shown on the disabled button | EP2 |
| Solo button | overflow / long names | the button never shrinks; the name truncates first | LG4 |
| Solo button | missing dependency | n/a | HI7 |
| Solo button | Fancy Dark / Match Theme | lit: a filled chip in the palette's yellow where it reads at 3:1 on the row, else the text colour (a light Match Theme surface), with a letter that reads on it; off: the dim text colour (the text colour on a hovered or selected row) | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Solo (row) | click toggles as described; Ctrl/Cmd-click (Cmd on macOS, tested via `Mod_Ctrl`) adds the track to the solo; right-click opens the row menu, as on the power icon and the name. HC2/HC3 n/a: not a value | off | — | — | "Solo Track Alone: <track>" / "Solo Track: <track>" (added) / "Unsolo Track: <track>" | not destructive; one Ctrl/Cmd+Z restores every track's solo state, so no confirm. A status message is posted |

Keyboard map: unchanged, no new key (EP6). HC5 Esc and HC6 Space unchanged. HP1: Help > Buttons & Icons gains a row for the button.

## Copy deck

| Where | String |
|---|---|
| labels | `S` |
| tooltips | off: `Solo this item's track alone (every other track is unsoloed)`, then a blank line and `Cmd-click: add it to the tracks already soloed` (`Ctrl-click` off macOS) · lit: `Track soloed: click to unsolo it` · disabled: the existing `The item no longer exists in this project` / `Wait for the analysis to finish` |
| empty / error / confirm | `This item is no longer in the project` (existing) |
| status messages | `Soloed "Lead" alone.` · `Soloed "Lead" alone (2 other tracks unsoloed).` · added: `Soloed "BVs" too (2 tracks soloed).` (nothing else soloed: `Soloed "BVs".`) · `Unsoloed "Lead".` |
| undo labels | `Solo Track Alone: Lead` · `Solo Track: BVs` · `Unsolo Track: Lead` |
| help | Buttons & Icons: `S (item row)` → `Solo the item's track alone / unsolo it` · Selection & Navigation: `Cmd + Click S on a row` → `Add the item's track to the tracks already soloed` |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Solo button | `Theme.toggle_button` (label `S`, `active_bg` / `active_text` / `inactive_bg` / `inactive_text` / `inactive_hover` options) at the power icon's target size | `Theme.layout` `icon_target` (size, pad), `xs` gap; lit fill `yellow` where it reads at 3:1 on the row surface, else `text` (the script's `K.panel_on_color`, given the colour to try), its letter from `Theme.label_on`; off: `text_dim` (`text` on a filled row), no face; hover `hover` |
| tooltip, disabled reason | `Theme.tooltip` with `HoveredFlags_ForTooltip \| HoveredFlags_AllowWhenDisabled` | — |
| row geometry | unchanged helpers (`K.panel_columns`); the name's column starts one target plus one `xs` gap further right on rows | `Theme.layout` `xs` |

## Library proposals

None.

## Acceptance criteria

- ST1: the solo state is visible at rest on every row of the soloed track (a filled chip), not hover-only.
- ST2: a click posts a status message; unsoloing other tracks is said with their count.
- ST3: n/a: immediate.
- ST4: the chip shows REAPER's own solo state, read while drawn; it is never a remembered value.
- ST5: n/a.
- ST6: n/a.
- ST7: a track gone at click time writes nothing and says so.
- UC1: one undo block per click, with the labels above (three: alone, added, unsolo); no undo point when nothing would change.
- UC2: n/a: no Esc change.
- UC3: nothing is stored by the script; after an undo the rows show REAPER's state again.
- UC4: no selection is changed.
- UC5: n/a: not a value control.
- EP1: n/a: not destructive (one undo restores it).
- EP2: disabled with the reason in a tooltip shown on the disabled button.
- EP3: n/a.
- EP4: the track is found from the row's take GUID at click time.
- EP5: the button is on every row, always in the same place.
- EP6: n/a: no key; the Ctrl/Cmd-click is named in the button's tooltip and in Help.
- CN1: `Theme.toggle_button`; no hand-built control.
- CN2: no raw colours or sizes.
- CN3: every helper named exists.
- CN4: "Solo" and "unsolo", REAPER's words; the letter S as on REAPER's tracks.
- CN5: Help's Buttons & Icons row is added in the same change.
- CN6: the S button, its yellow and the solo-in-place kind match REAPER's track solo; no Alt or Shift repurposed; Ctrl/Cmd-click adds, as in the list's selection.
- RC1: the letter S is REAPER's own label for solo; the tooltip and the Help row name it.
- RC2: no internal words.
- HP1: listed in Help > Buttons & Icons.
- EF1: one click replaces finding the track and clearing other solos.
- EF2: unchanged, see HC6.
- EF3: n/a.
- IA1: Tier 1, on the row.
- IA2: no disclosure added.
- IA3: the canvas stays primary; the row keeps its two text sizes and two weights.
- IA4: no debug UI.
- LG1: power and Solo sit one `xs` gap apart as one group; the name follows after the column gap.
- LG2: Solo is centred on the row's two lines, on the power icon's centre line.
- LG3: the button is the icon target's size, not a typed width.
- LG4: at the panel's minimum width the name truncates; the button keeps its size.
- MT1: a 24 px target, as the power icon and the ×.
- MT2: n/a: a stock button through the theme helper.
- CL1: see HC1.
- CL2: lit is a filled chip, off is a bare letter: shape as well as colour.
- CL3: no red. Yellow is the palette's warning colour elsewhere in this script (the "!" notes, the BYPASSED badge on the card); on a Pitched Items row nothing else is yellow, and here it is a filled chip with the letter S, REAPER's own solo look, so it does not read as a warning.
- CL4: checked in Fancy Dark and Match Theme.
- DV1: n/a: excluded for this archetype.
- HI1: n/a: no new window or popup.
- HI2: n/a.
- HI3: n/a.
- HI4: nothing is stored.
- HI5: one solo read per drawn row (the list clipper draws only the rows in view); the track comes from the per-project-state cache.
- HI6: the button's ID sits under the row's `PushID(guid)`.
- HI7: n/a.
- RB1: n/a: no Begin/End pair added.
- HC1: the lit chip's fill (yellow, else the text colour) reads at 3:1 on the row surface (plain, hovered, selected) through `K.panel_on_color`; its letter at 4.5:1 on the fill through `Theme.label_on`; the off letter is `text_dim` on the plain row and `text` on a filled row, as the row's other dim text.
- HC2: n/a: not a value control.
- HC3: n/a: not a value control; right-click opens the row menu.
- HC4: no confirm: one Ctrl/Cmd+Z restores every track's solo state and nothing else is stored; a status message is posted.
- HC5: unchanged.
- HC6: unchanged: Space still reaches REAPER's transport, so play and solo work together.

## Amendments after the build (2026-12-04)

- **The button is a `Theme.icon_btn`, not a `Theme.toggle_button`.** It is built as the power icon beside it: a 24 px target that is transparent at rest with the theme's hover face, and a glyph drawn in it. The glyph is the letter S; lit, a filled chip a little smaller than the target (the icon target's size plus one `xs`) sits behind it in the row's "on" colour, the letter in `Theme.label_on` of that fill. A `Theme.toggle_button` would have filled the whole 24 px target and brought its own hover rules.
- **Tested in real REAPER:** a click soloed the row's track and unsoloed the one soloed before (status line and undo label as in the copy deck); a second click unsoloed it; two undos restored the earlier solo. Not seen live: two rows of one track lit together (the test project has one pitched item per track), the disabled state, Match Theme, the panel at its minimum width.

## Amendment: Cmd-click and REAPER's solo yellow (2026-12-04, approved in chat)

Asked by the user in chat on 2026-12-04 ("Cmd-click and also can you make it yellow to match the color Reaper uses for solo?"). Written into the sections above; what changes against the build:

- **Ctrl/Cmd-click on an unlit S** solos the row's track and leaves every other track as it is (undo label "Solo Track: <track>", status `Soloed "<track>" too (N tracks soloed).`). On a lit S it unsolos the track, as a plain click.
- **The lit chip is the palette's yellow**, not the accent; the text colour where yellow does not reach 3:1 on the row.
- **Copy:** the off tooltip gains the Cmd-click line; Help gains a row.
- **Tested in real REAPER (Fancy Dark):** with one track soloed, a Cmd-click on another row's S soloed its track too (both chips yellow, status `Soloed "QA Dataset vocadito_4" too (2 tracks soloed).`, undo label "Solo Track: QA Dataset vocadito_4"); a Cmd-click on the lit S unsoloed only that track ("Unsolo Track: …"); two rows of one track were lit together; the off tooltip shows the Cmd-click line. Not seen live: the text-colour fallback on a light Match Theme surface, the disabled state, the panel at its minimum width.

## Amendment: the power icon and Solo act on the selected rows (2026-12-05)

Asked by the user in chat on 2026-12-05 ("bypass and Solo obey whatever items are selected like standard reaper does … all the selected pitched items should get those clicks"). Built on that request; the details below are REAPER's own rules for selected tracks, taken as the reference the user named.

- **Which rows.** A click on the power icon or Solo of a row that is one of two or more selected rows acts on every selected row. On a row outside the selection, or with one row selected, it acts on that row alone and the selection stays as it is. The row menu's Bypass follows the same rule.
- **Which state.** Every row takes the state the clicked row gets (REAPER's rule: the selected tracks follow the clicked one; they are not toggled one by one). Rows already in that state are not written. Rows whose item is missing are skipped.
- **Bypass.** One undo point, "Bypass Pitch Envelope: N Items" / "Turn On Pitch Envelope: N Items", and a status message, `Bypassed the pitch envelope of N items.` / `Turned on the pitch envelope of N items.` (ST2: rows out of view change too). One row alone keeps "Toggle Pitch Envelope Bypass" and no message, as before.
- **Solo.** The group is the tracks of the selected rows. Click on an unlit S: those tracks are soloed and every other track unsoloed; Ctrl/Cmd-click: they are added to the tracks already soloed; click on a lit S: the group's soloed tracks are unsoloed. Undo labels "Solo N Tracks Alone" / "Solo N Tracks" / "Unsolo N Tracks"; status `Soloed N tracks alone.` (with `(M other tracks unsoloed)`), `Soloed N tracks too (T tracks soloed).`, `Unsoloed N tracks.` When the selected rows share one track, the single-track labels with the track's name are used.
- **Tooltips** on a row that is one of several selected rows say what the click does: `Envelope on: click to bypass the N selected items`, `Envelope bypassed: click to turn on the N selected items`, `Solo the tracks of the N selected items alone (every other track is unsoloed)` plus the Cmd-click line `Cmd-click: add them to the tracks already soloed`, `Track soloed: click to unsolo the tracks of the N selected items`. Help > Selection & Navigation gains `Power or S on a selected row` → `With several rows selected: bypass or solo all of them`.
- **Rules.** UC1: one undo block per click. HC4: no confirm, one Ctrl/Cmd+Z restores every envelope or solo state and nothing else is stored. EP2/EP6: the tooltip names the count before the click. CN6: REAPER's selected-tracks rule. UC4: no selection is changed.
- **Tested in real REAPER (Fancy Dark)**, six rows selected: a click on one power icon bypassed all six (status and undo label as above), a click on another turned all six on; a click on one S soloed the six tracks alone, a click on a lit S unsoloed the six; each undo restored the rows; the two group tooltips were read. Not seen live: Ctrl/Cmd-click on S with several rows selected, the menu's Bypass with several rows selected, a selection holding a missing item, selected rows sharing a track.

## Open questions / assumptions

- **Approaches considered.** Item-level solo (REAPER's "Item properties: Solo exclusive") mutes every other item but does not override a soloed track, so it can play silence; item solo plus setting track solos aside fixes that but needs the script to remember and restore solos. Track-level solo is REAPER's own track state, needs nothing remembered, and stays on while moving between items of one track: chosen by the user.
- **Unsolo does not bring back earlier solos.** Soloing a row's track alone unsolos the others for good, as REAPER's exclusive solo does; Ctrl/Cmd+Z brings them back.
- **Solo in place.** The track is soloed "in place" (its sends and the buses it feeds stay audible), what a plain click on REAPER's S gives by default.
- **Lit means "this track is soloed"**, also when other tracks are soloed too (the user added them in REAPER). A click on a lit button unsolos only its track.
- **The lit colour is yellow** (the palette's `yellow`), asked for by the user on 2026-12-04 to match REAPER's solo button. It replaces the accent the first build used. REAPER draws its solo button from the theme's images, and the script reads no colour from them, so Match Theme uses the same palette yellow (a theme whose solo button is another colour will not be matched); on a row surface where yellow does not reach 3:1 (a light theme) the chip falls back to the text colour.
- **A plain click on a lit button unsolos only its track**, also when several are soloed; it does not reduce the solo to that one track. To hear one of them alone: unsolo it and click it again, or Ctrl/Cmd+Z.
- **"Solo the selected rows" was not built**: the user chose Ctrl/Cmd-click.
- **No row-menu entry** for Solo: the button is on every row. The menu's Bypass mirrors the power icon because it was asked for; a Solo entry can be added if wanted.
- **A folder or grouped track** follows REAPER's own solo rules (a child soloed plays through its parent); the script adds nothing.
- HC6 conflicts: None.
