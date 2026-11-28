# Design: Fancy Pitch Correct — Clear This Track

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): Settings & Audio Engine modal → Settings hub / workbench; its confirm → the script's existing confirm modal family (`request_confirm`, `docs/design/pitch-correct-modals.md`)
Status: Approved
Date: 2026-11-28
Approver: TheFancyWolf (in chat)

## Summary

Settings > Clear Data gets a third button, **Clear This Track**, between Clear This Item and Clear All Items. It clears every Pitched Items item on the open item's track (their analysis, pitch envelope points and list entries) and forgets the range and key the script heard on that track (the track record `P_EXT:fancy_pitch_track_scan`), so the next analysis on that track listens from scratch. It is for rare use: a reused track, a new singer or song, or starting over after a bad guess. Today nothing erases the track record. Clear and Clear All leave it in place, and new items on the track pick it up again. Clear All Items also forgets the records of the tracks it clears, so "All" never clears less than "Track". The primary display stays the Clear Data sentence. The primary action of the tile is the button the user picks; each one opens a confirm.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Clear This Item (existing, unchanged) | open take, its envelope, `P_EXT:fancy_pitch_data` | envelope points, take P_EXT, pitch mode | project (take P_EXT) | Y for the envelope and P_EXT (one block "Clear Pitch Analysis and Envelope"); the track record is not touched |
| **Clear This Track** (new), track with Pitched Items items | open item's track; every Pitched Items take whose track it is; their envelopes and P_EXT; the track record | per take as Remove does (`remove_take_core`: envelope points, automation items, `<PITCHENV>` chunk, pitch mode back to the project default when the script set it, take P_EXT); track `P_EXT:fancy_pitch_track_scan` set to "" | project (take and track P_EXT); in-memory: session list, pending track record, record cache, key picks (`K.pending_key`) of items on the track | N: one undo block brings the envelopes, take data and the track record back, but Pitched Items does not re-adopt the items (same as Remove and Clear All, `undoable = false`) → confirm with the red ! line (HC4, EP1) |
| **Clear This Track**, track with only a record (no item of it in Pitched Items) | the track record | track `P_EXT:fancy_pitch_track_scan` set to "" | project (track P_EXT) | Y: one block, only a track P_EXT, the record cache reloads on the project state change → confirm without the red line, and it says "Undo brings it back." |
| Clear All Items (existing, extended) | every Pitched Items take; the tracks they are on | as today, plus each of those tracks' record set to "" | project | N (as today: the list does not re-adopt items) |
| Track Default (`P_EXT:fancy_pitch_track_defaults`) | — | not touched by any Clear | — | — (it keeps its own "Clear Track Default") |

## References

- Native REAPER analogues: Track context menu "Remove tracks" style confirms (names the count, Cancel is safe); REAPER's Edit > Undo history naming the step. CN6: no dB, pan or time values here; the track is named as REAPER shows it (its name, else "Track N", via `K.track_label`).
- Redesigns only: not a redesign: one button is added to an existing tile, whose look is set in `docs/design/pitch-correct-modals.md` (revisions 3 and 5). No baseline capture; the tile was checked from code.

## Context and job stories

Confirmed at checkpoint 2b (the user, 2026-11-28): it lives in Settings with the other clear actions, it is rare, and it is a track-level button ("Clear Track"). Settings is a modal over the docked or floating editor, used with the mouse, playback stopped or running (Clear does not touch transport).

1. When a take sounded wrong and I clear the track to start over, I want the range and key heard again from scratch, so the old guess doesn't come back.
2. When the singer or the song on a track changes (a reused track, a template), I want to forget that track's range and key without touching my other tracks.
3. When I clear one bad item, I want the track's range and key kept, because the other items on the track still use them (Clear This Item, unchanged).
4. When I have already cleared every item and the track still remembers its range and key, I want a way to forget it anyway.
5. When I clear everything, I want everything gone, including what the script remembered on those tracks.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | — | Clearing is rare and destructive: nothing here belongs on the main surface |
| 2 one disclosure away | — | — |
| 3 Settings | Clear This Item, Clear This Track, Clear All Items (Clear Data tile) | Rare, important when needed; grouped by scope from small to large |

## Information architecture

One region changes: the **Clear Data** danger tile in Settings & Audio Engine. Its sentence, then three buttons in scope order: **Clear This Item · Clear This Track · Clear All Items**. Each button opens its own confirm (one disclosure level; IA2). The sentence is reworded to name the three scopes. The rest of Settings is unchanged.

## Wireframes

Settings is `L.modal_xl` wide, capped to the editor window by `K.fit_modal`. The Clear Data tile is full width.

Default floating (Settings at full width):
```
┌ CLEAR DATA ─────────────────────────────────────────────────────────────┐
│ Removes the analysis and pitch correction, from the open item, from all │
│ the items on its track, or from every item in Pitched Items.            │
│ [ Clear This Item ] [ Clear This Track ] [ Clear All Items ]            │
└─────────────────────────────────────────────────────────────────────────┘
```

Narrow docker (~260 px: Settings capped to the window): each button that does not fit after the one before it goes to the next line, as the two do today (`K.footer_btn_w` sum against `t.inner_w`); the sentence wraps.
```
┌ CLEAR DATA ──────────────┐
│ Removes the analysis and │
│ pitch correction, from   │
│ the open item, from all  │
│ the items on its track,  │
│ or from every item in    │
│ Pitched Items.           │
│ [ Clear This Item ]      │
│ [ Clear This Track ]     │
│ [ Clear All Items ]      │
└──────────────────────────┘
```

Wide short strip (e.g. 1200×150): Settings is a modal that opens at its own height and scrolls inside the window; the tile looks like the default layout, all three buttons on one line.

Confirm, track with items (`L.modal_sm`, content height):
```
┌ Clear track "Lead Vox"? ─────────────────────────┐
│ ! This can't be undone.                          │
│ This removes 4 items from Pitched Items, deletes │
│ their pitch envelope points and clears their     │
│ saved analysis.                                  │
│ It also forgets the range and key heard on       │
│ "Lead Vox". The next analysis listens again.     │
│ The pitch algorithm of 2 items returns to the    │
│ project default.                                 │
│                        [ Cancel ] [ Clear Track ]│
└──────────────────────────────────────────────────┘
```

Confirm, track with only a record:
```
┌ Clear track "Lead Vox"? ─────────────────────────┐
│ This forgets the range and key heard on          │
│ "Lead Vox". The next analysis listens again.     │
│ None of its items are in Pitched Items.          │
│ Undo brings it back.                             │
│                        [ Cancel ] [ Clear Track ]│
└──────────────────────────────────────────────────┘
```

Clear All Items confirm: unchanged, plus one line after the first: "It also forgets the range and key heard on 3 tracks." (shown only when at least one of those tracks has a record).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Clear This Track | empty | No item open and no track selected: the button is disabled, tooltip "Open an item or select a track to clear it"; several tracks selected: "Select one track to clear it". Open track has no Pitched Items item and no record: disabled, tooltip "Nothing saved on track "Lead Vox"" | ST6, EP2 |
| Clear This Track | working | Clearing is immediate (a few items, under 1 s); the status line reports when done | ST3, ST2 |
| Clear This Track | error | The track or an item went between the click and the confirm: the confirm acts on what is left; if the track is gone, status "This track is no longer in the project" and nothing is written | ST7 |
| Clear This Track | disabled with reason | While an analysis runs (or a batch holds models): disabled, tooltip `K.REASON_ANALYZING`, as the other two buttons | EP2 |
| Clear This Track | overflow / long names | Long track names wrap in the confirm body and tooltip; the confirm title shortens the name with "…" to fit the modal width (full name in the body) | LG4 |
| Clear This Track | missing dependency | n/a: no extension beyond ReaImGui, which the script already checks | HI7 |
| Clear Data tile, confirms | Fancy Dark / Match Theme | Same danger tint and red ! line as the existing Clear buttons in both modes (`P.red_d`, `P.red_h`, `P.red`) | CL4, CL1 |
| Clear All Items | extended | The extra line appears only when at least one track has a record; its count is the number of those tracks | ST4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Clear This Track (button) | click opens the confirm (Settings closes first, as the other confirms do); HC2/HC3 n/a: not a value control; no wheel; no context menu | — | track named via `K.track_label`; item counts with `plural` | n/a | "Clear Track: Lead Vox (4 Items)"; record only: "Forget Range and Key: Lead Vox" | Confirm, Cancel first, Esc = Cancel. With items: `undoable = false` (red ! line). Record only: undoable, says "Undo brings it back." Status message on every path |
| Clear Track (confirm primary) | click or Enter (as the existing confirms) | — | — | — | (as above) | danger-styled primary |
| Clear All Items (button, existing) | unchanged | — | — | — | unchanged "Clear All Pitched Items (N)"; the records are written in the same block | unchanged confirm; one extra line |
| Clear This Item (button, existing) | unchanged; it never forgets the track record | — | — | — | unchanged | unchanged |

What Clear This Track clears, in one undo block: each Pitched Items item on the open item's track (`remove_take_core`); that track's record (`GetSetMediaTrackInfo_String(track, K.TRACK_SCAN_KEY, "", true)`), its pending record (`K.track_records_pending[track]`) and the record cache (`state.cache.trackscan`); key picks waiting on its unanalysed items (`K.pending_key` entries whose take is on the track). The open item, when on that track, returns to a new item's values (`reset_analysis_model`, `K.adopt_new_item_values`), as Clear All does. Selection: REAPER's item selection is not changed (UC4); Pitched Items' row selection drops the removed rows (`K.row_sel_reset`).

Keyboard map: Esc (HC5) is owned innermost first: the confirm cancels; Settings closes on Esc when no confirm is open (existing). Space (HC6): a modal is open, so Space is not forwarded (existing behaviour). No new shortcut (EP6 n/a). Help's Words Used gets a "Clear This Track" row (HP1).

## Copy deck

| Where | String |
|---|---|
| labels | "Clear This Item" · "Clear This Track" · "Clear All Items" |
| labels | Clear Data sentence: "Removes the analysis and pitch correction, from the open item, from all the items on its track, or from every item in Pitched Items." |
| tooltips | Clear This Track (enabled, with items): "Clears the 4 items on "Lead Vox" in Pitched Items and forgets the range and key heard on it" |
| tooltips | Clear This Track (enabled, record only): "Forgets the range and key heard on "Lead Vox"" |
| tooltips | disabled: "Open an item or select a track to clear it" · "Select one track to clear it" · "Nothing saved on track "Lead Vox"" · `K.REASON_ANALYZING` (existing) |
| empty / error / confirm | title: "Clear track "Lead Vox"?" · primary: "Clear Track" · Cancel: "Cancel" |
| empty / error / confirm | with items: "This removes 4 items from Pitched Items, deletes their pitch envelope points and clears their saved analysis." / "It also forgets the range and key heard on "Lead Vox". The next analysis listens again." / (when any) "The pitch algorithm of 2 items returns to the project default." |
| empty / error / confirm | record only: "This forgets the range and key heard on "Lead Vox". The next analysis listens again." / "None of its items are in Pitched Items." / "Undo brings it back." |
| empty / error / confirm | Clear All Items extra line: "It also forgets the range and key heard on 3 tracks." (1: "on 1 track") |
| empty / error / confirm | error: "This track is no longer in the project" |
| status messages | with items: "Cleared 4 items on "Lead Vox" and forgot its range and key." · record only: "Forgot the range and key heard on "Lead Vox". Undo reverts this." |
| undo labels | "Clear Track: Lead Vox (4 Items)" · "Forget Range and Key: Lead Vox" |
| Help, Words Used | "Clear This Track" — "Clear every item on the open item's track and forget the range and key heard on it" |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Clear Data tile | `K.tile_begin` / `K.tile_end` with `danger = true` (existing script helpers), `K.tile_note` | `P.red`; `K.MODAL_SPACE.note_after`, `.btn_gap`, `.row_gap` |
| Clear This Track button | `K.push_danger` / `K.pop_danger`, `reaper.ImGui_Button` with `###clear_track`, width `K.footer_btn_w` | `P.red_d`, `P.red_h` |
| Disabled tooltip | `Theme.tooltip` behind `HoveredFlags_ForTooltip | AllowWhenDisabled` (as the existing `danger_button`) | — |
| Confirm | `request_confirm` (existing: `Theme.modal_scrim`, `Theme.center_next_window`, red ! line when `undoable = false`) | `L.modal_sm` |
| Palette | `Theme.get_palette` | — |

## Library proposals

None.

## Acceptance criteria

- ST1: the tile's sentence names all three scopes; the confirm says what each will clear before it does.
- ST2: every path posts a status message (with items, record only, track gone).
- ST3: n/a: clearing finishes in under a second; no progress UI.
- ST4: counts in the tooltip, confirm, primary label context and status are the real counts at confirm time (items on the track in Pitched Items; tracks with a record).
- ST5: n/a: no background job.
- ST6: with nothing to clear the button is disabled and its tooltip says so.
- ST7: a track or item that went before the confirm is handled; status says so and nothing is written for it.
- UC1: one undo block per action, labelled as in the copy deck; the record write is inside it.
- UC2: Esc cancels the confirm; Settings keeps its Esc behaviour.
- UC3: after Cmd+Z the record cache reloads on the project state change, so the script shows the restored range and key.
- UC4: REAPER's item and track selection are not changed.
- UC5: n/a: no value control.
- EP1: every Clear opens a confirm; Cancel first; the primary is danger-styled.
- EP2: each disabled state has a tooltip reason.
- EP3: n/a: no input.
- EP4: the button has a stable ID (`###clear_track`) independent of its label.
- EP5: the tile height changes only when the buttons wrap at narrow widths, as today.
- EP6: n/a: no new shortcut.
- CN1: uses `K.tile_begin`, `K.push_danger`, `K.footer_btn_w`, `request_confirm`; no new widget.
- CN2: no raw colours, sizes or spacing.
- CN3: every helper named exists in the script or `_lib/theme.lua`.
- CN4: "Clear This Track" matches "Clear This Item" casing; "range and key" matches "Find Range and Key Again".
- CN5: Help's Words Used, the Clear Data sentence and the CHANGELOG describe the same behaviour.
- CN6: tracks are named as REAPER shows them.
- RC1: the scope is in the button's own label; no need to remember what "Clear" covers.
- RC2: user words only ("range and key heard on the track"), never "record", "P_EXT" or "scan".
- HP1: Help's Words Used lists Clear This Track.
- EF1: n/a: no value control.
- EF2: n/a: a modal is open; no key passes through it today.
- EF3: n/a: no timeline canvas in Settings.
- IA1: the action is Tier 3, in Settings.
- IA2: one disclosure (the confirm).
- IA3: the three buttons share one visual weight; scope order small → large.
- IA4: no debug UI.
- LG1: the three buttons sit together under the tile's sentence.
- LG2: the buttons share a baseline on one line.
- LG3: each button's width comes from its label (`K.footer_btn_w`).
- LG4: buttons wrap one per line when they don't fit; long track names wrap in the body and shorten with "…" in the confirm title.
- MT1: n/a: standard button sizes, as the existing two.
- MT2: n/a: no DrawList control.
- CL1: danger button text meets 4.5:1 on `P.red_d` in both modes, as the existing buttons.
- CL2: the danger state is in the words ("Clear", the red ! line text), not colour alone.
- CL3: red keeps its meaning (destructive).
- CL4: checked in Fancy Dark and Match Theme.
- DV1: n/a: excluded for this archetype.
- HI1: the button is drawn inside the tile's Begin/End pair; the confirm is the only modal (Settings closes first).
- HI2: n/a: no new window.
- HI3: n/a: no toolbar change.
- HI4: nothing is saved to ExtState; the record is project data written only on confirm.
- HI5: the enabled state and counts are computed from the session list per frame, cheap (no chunk reads; the record read is cached per project state).
- HI6: IDs `###clear_track` and confirm id `clear_track` are unique.
- HI7: n/a: no new dependency.
- RB9: the confirm keeps the existing `L.modal_sm` sizing capped to the parent window.
- AR1: n/a: no default value involved.
- AR2: n/a: no form row.
- AR5: the confirm's text gives the count it will clear; the button is disabled when it would do nothing.
- HC1: as CL1.
- HC2: n/a: not a value control.
- HC3: n/a: not a value control.
- HC4: with items: confirm with the red ! line, since the list does not re-adopt after undo. Record only: one Cmd+Z restores it, still confirmed (consistency with its neighbours) and it says "Undo brings it back." Status message on every path.
- HC5: Esc closes the confirm first, then Settings.
- HC6: n/a: a modal is open; Space is not forwarded while a modal is open.

## Open questions / assumptions

- Assumption (from the 2b discussion): "items on that track" means the Pitched Items items on the open item's track. Audio items on the track that were never analysed have nothing to clear; only their key picks waiting in memory (`K.pending_key`) are dropped.
- Assumption: forgetting the record also forgets a key picked by hand that the track was following (the record holds it). This is a full reset of what the script remembers for the track; the Track Default is not touched.
- Assumption: Clear All Items forgets the records of the tracks of the items it clears, not every track in the project. A track whose items were all cleared earlier keeps its record until Clear This Track is used on it.
- Assumption: Clear This Track always confirms, even when only the record is cleared and one undo restores it, so the three Clear buttons behave alike.
- Not in scope: a right-click entry in Pitched Items or the "…" menu for the same action.
- Revision 2 (2026-11-28, the user after testing): with no item open, Clear This Track acts on the one track selected in REAPER. The open item's track still wins when an item is open. Several selected tracks: disabled, "Select one track to clear it". Help's row reads "Clear every item on the open item's track (or the selected track) and forget the range and key heard on it". The confirm, tooltip and status mention forgetting the range and key only when the track has them saved.
- HC6 conflicts: None.
