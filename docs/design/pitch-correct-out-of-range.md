# Design: Fancy Pitch Correct: singing outside the Vocal Range

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged); the Analysis card and the empty-canvas form card → the window's modal family (Editor / canvas)
Status: Approved
Date: 2026-12-02
Approver: TheFancyWolf (in chat, 2026-12-02: "1. keep the rule 2. yes GO!")

## Summary

A fixed Vocal Range (Bass, Tenor, Generic Vocal, Custom …) can lose singing at both ends. Notes under the detector's floor (93.8 Hz at block 1024, 48 kHz) are dropped. Notes under the range's bottom are dropped or read an octave up. Notes over its top are read an octave down and look normal. After every analysis the script now notices such singing at no cost to a clean analysis, and says so on the Analysis card instead of the bare "No pitched notes found". It offers one button, **Analyze With Wider Range**, which analyses the item again with its range widened to the notes heard and shown as "Custom: F2 – C6". The card's primary display stays the result tiles and its primary action stays **Done**. An Auto range already covers what the track's listen heard, and on its own reads a low voice's unheard blocks again at a lower rate, so this UI only appears for a fixed range. (Ruled 2026-12-02: only blocks the item's own rate could not hear are read again, looking only under the floor; reading the whole item at the lower rate was as fast but put short false high readings at the start of low notes. Every loud block that heard nothing qualifies, not only those with the "lo" sign: the sign missed D2 and F2 on Low Vocal Melody 1, user's ruling 2026-12-02.)

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Out-of-range check after an analysis (automatic): the free signs while frames are read, then, only when they add up, a quick listen of this item alone (the Auto listen's code, about 0.25 s per 17 s of audio) | the item's audio (take audio accessor) | the finding, inside the analysis's own undo block (take P_EXT data, beside the notes) | take P_EXT (part of the analysis's write) | Y: it is written in the "Analyze Pitch" block; undo removes the analysis and the finding together; the model reloads on `GetProjectStateChangeCount` |
| Message on the done Analysis card (single item) | the finding | none | none | n/a: display only |
| **Analyze With Wider Range** (card, single item) | the finding, the item's values | the item's notes, its analysis values (range widened, read rate lowered when under the floor) | take P_EXT | Y: one "Analyze Pitch (wider range)" undo block, as any analysis; the earlier analysis comes back whole |
| Message and button on the empty-canvas form card (an item whose last analysis found singing out of range) | the stored finding | as above | take P_EXT | Y, as above. When the item has edited notes, the existing "This replaces the detected notes and discards your edits to N notes" line stands (HC4, unchanged) |
| Batch: summary line and **Analyze N With Wider Range** | each written item's finding | the N items' notes and values | take P_EXT | Y: one "Analyze Pitch (N items, wider range)" block, as a batch already writes |
| Range box and card tile show "Custom: F2 – C6" | the item's analysis values | none | none | n/a |
| Auto range under the floor: unheard blocks read again at a lower rate (no UI) | the track's listen | none beyond the analysis | take P_EXT (`read_rate`) | Y: inside the analysis's block |

## References

- Native REAPER analogues: REAPER's render and glue results report "N items could not be …" in their own dialog, with no auto-retry; the closest pattern here is the existing Analysis card warning lines (`K.card_warnings`) and the "Find Range and Key Again" entry. Conventions: Hz with no decimals, note names as the script writes them (`F2`, `C#6`), en dash between notes.
- Redesigns only: a new section in drawn UI. Baseline is code-only: the done card's warning line `K.CARD_NO_NOTES` and the form card's `K.FORM_CARD_COPY.no_notes` (both "No pitched notes found. Try another Vocal Range or Detection Mode."), the batch summary "(N have no pitched notes)". No capture: opening Low Vocal Sustain in the window would change the user's item selection (UC4). `ds-lint.py` summary: not available (it stops with "theme.lua palette drifted from ds-lint's port", 2026-12-02).

## Context and job stories

Confirmed at checkpoint 2b (2026-12-02): the message shows also when some notes were found (1b); the button analyses again at once with the range widened (2a, then "Custom with note names"); a batch gets one button for its items (3a); the free signs come first and the quick listen runs only when they add up (4a). It lives in the docked or floating main window, inside the Analysis card, a few times per project, usually with playback stopped, by mouse.

- A. When some singing is outside my fixed range, I want to be told which side and roughly which notes, so I know the result is not trustworthy there.
- B. I want one button that widens this item's range and analyses again, so the notes come out right without me touching settings.
- C. When notes outside the range were read an octave off rather than dropped, I want that said too, because those notes look normal.
- D. In a batch, the summary names how many items have singing outside their range, with one button for all of them.
- E. When I come back to such an item later (empty canvas or the form card), I want the same message and button, so I do not have to remember why it had no notes.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | the out-of-range line(s) and **Analyze With Wider Range** on the done card; the batch line and **Analyze N With Wider Range** | appears only when it applies; a wrong or missing note is the worst result an analysis can give |
| 2 one disclosure away | the same line and button on the form card of an item opened later; the widened range's Hz in the Range box tooltip | needed when coming back, not at the moment of analysis |
| 3 Settings | none | no new setting: the check always runs and costs nothing on a clean analysis |

## Information architecture

No new region. The Analysis card keeps its order: title strip → item row → tiles → keyboard → lines → footer. The out-of-range text goes in the **lines** region as warning lines (`K.card_warnings`, drawn as the card's lines are today), replacing `K.CARD_NO_NOTES` when the cause is singing out of range. The footer gains one secondary button, left of **Done**; Done stays the one primary action (IA3). A batch's summary lines (above its tiles) gain one line, and its footer the same secondary button with a count (AR5 pattern). The form card's info line takes the same text, and its footer the same secondary button left of Analyze / Re-analyze. Disclosure: the card itself is level 1, the Range box tooltip level 2 (IA2).

## Wireframes

Done card, default (`L.modal_sm`), no notes found, singing under the floor:

```
┌ Analysis Complete ⓘ ───────────────────────────┐
│ ✓ Low Vocal Sustain                             │
│ ┌VOCAL RANGE──┐ ┌KEY──────────┐ ┌NOTES──┐       │
│ │ Bass        │ │ F Major     │ │ None  │       │
│ └─────────────┘ └─────────────┘ └───────┘       │
│ ▕▔▌▔▌▔▕▔▌▔▌▔▌▔▕▔▌▔▌▔▕▔▌▔▌▔▌▔▕                   │
│ Some singing is lower than this range can hear  │
│ (around F2), so it was left out.                │
│        [Analyze With Wider Range]  [ Done ]     │
└─────────────────────────────────────────────────┘
```

Done card, notes found, both sides:

```
│ ┌VOCAL RANGE──┐ ┌KEY──────────┐ ┌NOTES──┐       │
│ │ Tenor       │ │ A Minor     │ │ 41    │       │
│ Some singing is above Tenor (around A5): it was │
│ read an octave too low.                         │
│ Some singing is below Tenor (around F2): it was │
│ read an octave off or left out.                 │
│        [Analyze With Wider Range]  [ Done ]     │
```

After the button (the card runs the analysis as any analysis, then):

```
│ ┌VOCAL RANGE──────┐ ┌KEY─────────┐ ┌NOTES──┐    │
│ │ Custom: F2 – A5 │ │ A Minor    │ │ 46    │    │
│ Analyzed with a wider range (Undo reverts this).│
│                                     [ Done ]    │
```

Batch done card (summary above the tiles, as today):

```
│ 12 items analyzed. 3 have singing outside their │
│ Vocal Range.                                    │
│ ┌ITEMS──┐ ┌NOTES──┐ ┌BY TRACK ...             │ │
│     [Analyze 3 With Wider Range]  [ Done ]      │
```

Form card (empty canvas, item opened later):

```
┌ Re-analyze ─────────────────────────────────────┐
│ Low Vocal Sustain                               │
│ Some singing is lower than this range can hear  │
│ (around F2), so it was left out.                │
│ Vocal Range [Bass ▾]  Detection [Standard ▾] …  │
│        [Analyze With Wider Range] [Re-analyze]  │
└─────────────────────────────────────────────────┘
```

Narrow docker (~260 px, the card capped by `K.fit_modal`): the lines wrap (`K.text_wrap`); when the two footer buttons do not fit side by side, **Analyze With Wider Range** moves to its own row above, right-aligned, and Done stays bottom right (the footer row never clips a label, LG4). The tile value "Custom: F2 – C6" shortens with the full text in a tooltip, as tile values already do. Wide short strip: the card is centred and held in the window as today (`K.card_center`); a strip shorter than the card opens it as its own OS window (RB9, unchanged).

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| card lines | empty | no out-of-range line (nothing found outside the range); "No pitched notes found. Try another Vocal Range or Detection Mode." stays for no notes with no singing outside | ST6 |
| card lines | working | while the quick listen runs after the frames: the step line reads "Checking for notes outside the range…" and the bar holds at its last value (the listen is under 1 s for a short item, time-sliced like the Auto listen) | ST3 |
| card lines | error | the quick listen cannot read the item (media offline): no out-of-range line; the analysis result stands; nothing claimed | ST7 |
| footer button | disabled with reason | never shown disabled: it appears only with a finding. While a batch or analysis runs the card shows Cancel only, as today | EP2 |
| card lines / tile | overflow / long names | lines wrap; a long range name in the tile shortens with a tooltip | LG4 |
| card | missing dependency | n/a: no extension needed beyond ReaImGui (checked at start) | HI7 |
| card lines | Fancy Dark / Match Theme | the warning lines use the card's line colour (`P.text_dim` on `panel`), as the existing warnings, in both modes | CL4 |
| Range box | after the button | "Custom: F2 – A5"; tooltip "Vocal Range: Custom, widened to the notes heard (F2 – A5, 73–1109 Hz)" plus ", read for low notes" when the read rate was lowered | ST4 |

## Interaction spec

| Control | Gestures (HC2, HC3, wheel EF1, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Analyze With Wider Range (done card, form card) | click; n/a: discrete (no fine adjust, no reset, no context menu) | shown only with a finding | the range in note names, en dash | the widened range is the fixed range joined with the notes heard ± Auto's margins (3 semitones below, 4 above), within the detector's limits | "Analyze Pitch (wider range)" | no confirm on the done card: one Cmd+Z restores the earlier analysis whole and nothing outside the undo history changes. On the form card the existing "replaces … discards your edits to N notes" line stands when the item has edits |
| Analyze N With Wider Range (batch done card) | click; n/a: discrete | shown only when N ≥ 1 | count in the label | n/a | "Analyze Pitch (N items, wider range)" | as a batch today: one undo block; no confirm (nothing edited since the batch wrote them) |

Keyboard map: Esc unchanged (closes the card as Done does, HC5); Return on the done card stays Done; Space forwarded as today (HC6, the card does not take Space); no new shortcut. The Info modal gets one line under Analysis: "When some singing is outside a fixed Vocal Range, the Analysis card says so and offers Analyze With Wider Range." (HP1)

## Copy deck

| Where | String |
|---|---|
| labels | "Analyze With Wider Range" · "Analyze %d With Wider Range" |
| tooltips | button: "Analyzes this item again with its Vocal Range widened to %s, the notes heard. Very low notes take a little longer." · batch button: "Analyzes the %d items again, each with its Vocal Range widened to the notes heard in it." · Range box: "Vocal Range: Custom, widened to the notes heard (%s, %.0f–%.0f Hz)" (+ ", read for low notes") |
| empty / error / confirm | under the floor: "Some singing is lower than this range can hear (around %s), so it was left out." · below the range: "Some singing is below %s (around %s): it was read an octave off or left out." · above the range: "Some singing is above %s (around %s): it was read an octave too low." · batch line: "%d %s singing outside their Vocal Range." (has / have) · the step line: "Checking for notes outside the range…" |
| status messages | done card line after the button: "Analyzed with a wider range (Undo reverts this)." (replaces "Re-analyzed: values back to the defaults" for this analysis) |
| undo labels | "Analyze Pitch (wider range)" · "Analyze Pitch (%d items, wider range)" |

"around %s" names the held note farthest outside the range on that side. "%s" after "below" / "above" is the range's name as the Vocal Range row shows it ("Tenor", "Custom").

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| warning lines | the card's line drawing (`K.card_warnings` → `c.lines` → `K.text_wrap`) | `P.text_dim`, the card's `K.MODAL_SPACE` line gaps |
| Analyze With Wider Range | `reaper.ImGui_Button` with `###card_wider` (a plain button, as the card's Cancel) | width from `K.footer_btn_w` (CalcTextSize + padding, LG3) |
| Done / Re-analyze | `Theme.toggle_button` (unchanged primary face) | unchanged |
| footer layout | `Theme.right_align` for the pair; the stacked case uses the same call per row | `K.MODAL_SPACE.btn_gap` between the buttons (the house footer gap), `K.MODAL_SPACE` footer gap |
| tooltips | `Theme.tooltip` | unchanged |
| step line | the card's existing step line | `P.text_dim` |

## Library proposals

None.

## Acceptance criteria

- ST1: the range in effect is visible in the tile and Range box at rest ("Custom: F2 – A5").
- ST2: the button starts the analysis at once and the card shows its progress; the done card states the result line.
- ST3: the quick listen is time-sliced; the step line says what runs; Cancel stays available as for any analysis.
- ST4: an octave-off reading is named as such; the widened range is labelled Custom with the notes heard; the tooltip says when it was read for low notes.
- ST5: n/a: no change to the window's lifecycle.
- ST6: with nothing out of range the existing no-notes line names the next step; with a finding the line names what happened and the button is the next step.
- ST7: an unreadable item during the listen claims nothing; text in user terms, no Hz-only or API words in the lines.
- UC1: one named undo point per button press ("Analyze Pitch (wider range)"); the finding is written inside the analysis's block, never on its own.
- UC2: Esc closes the card as today (HC5).
- UC3: the finding is P_EXT written in the same block as the notes; the model reloads on the change count.
- UC4: no selection change; the card acts on the item it analysed.
- UC5: n/a: no value control added.
- EP1: HC4 met: one Cmd+Z restores everything; the form card keeps its edits-lost line.
- EP2: n/a: the button is never drawn disabled; it exists only with a finding.
- EP3: the widened Hz are clamped to the detector's limits (`K.LIMITS`).
- EP4: items are found by take GUID, as the card does.
- EP5: the button appears only with a finding, in a fixed slot left of Done; nothing else moves (an event-driven addition to a result, like the existing warning lines).
- EP6: no new shortcut.
- CN1: existing helpers only (`Theme.toggle_button`, `Theme.right_align`, `Theme.tooltip`, the card's own line helpers).
- CN2: no literals; widths from `K.footer_btn_w`; colours from the palette.
- CN3: every symbol named exists (`P.text_dim`, `K.MODAL_SPACE`, `K.card_warnings`, `K.text_wrap`, `K.footer_btn_w`, `K.fit_modal`, `K.card_center`).
- CN4: "Vocal Range" and "Analyze" as the window already writes them; "Custom" as the presets do.
- CN5: the Info line and CHANGELOG describe the real behaviour.
- CN6: note names and Hz as the script writes them; plain click buttons.
- RC1: n/a: no icon-only control.
- RC2: "lower than this range can hear", "read an octave too low": no "floor", "Hz cap", "tau".
- HP1: the Info modal line above.
- EF1: n/a: no value control.
- EF2: Space forwarded as today (HC6).
- EF3: n/a: the canvas is unchanged.
- IA1: Tier 1 on the card when it applies, Tier 2 on the form card and tooltip.
- IA2: two levels at most (card, tooltip).
- IA3: Done stays the one primary action; the new button is secondary.
- IA4: no developer UI.
- LG1: the warning lines keep the card's line gaps; the footer gap above the buttons is unchanged.
- LG2: buttons on one row share the footer's alignment.
- LG3: button widths from their labels.
- LG4: lines wrap; the footer stacks at the narrow width; tile values shorten with a tooltip.
- MT1: both footer buttons at the card's button height.
- MT2: n/a: no DrawList control.
- CL1: the lines keep the card's `P.text_dim` on `panel`, already at 4.5:1 or more in both modes (HC1).
- CL2: the warning is a sentence; no colour carries it.
- CL3: no red used.
- CL4: checked in Fancy Dark and Match Theme.
- DV1: n/a: excluded for Editor / canvas.
- HI1: drawn inside the card's existing Begin/End.
- HI2: unchanged modal conditions.
- HI3: n/a.
- HI4: the finding is stored with the analysis's write, never per frame.
- HI5: the finding is computed once per analysis; the card reads the stored result, no per-frame work.
- HI6: `###card_wider` and `###card_wider_batch` IDs.
- HI7: n/a: no extra dependency.
- HC1: as CL1. HC2, HC3: n/a: no parameter value control. HC4: as EP1. HC5: as UC2. HC6: as EF2.

## Open questions / assumptions

- **Re-analyze afterwards (ruled 2026-12-02: keep the rule).** House rule: every re-analysis puts the item's values back to the defaults ("Re-analyzed: values back to the defaults"). So a later Re-analyze from the top bar drops the widened range again, and the check finds the same singing and shows the message again. Assumption: keep the house rule; the widened range lasts until the next plain re-analysis. The alternative is to keep a widened range through Re-analyze, an exception to that rule.
- **Generic Vocal with notes under the floor (ruled 2026-12-02: yes).** Generic Vocal already reaches 65 Hz, so widening it changes nothing in Hz; the item is then read for low notes and the range stays named "Generic Vocal" (tooltip: "read for low notes"), not "Custom".
- **When the free signs count (my numbers, to tune in QA).** Too high: the best match lies at a cycle shorter than the range's top allows and is clearly better than the one chosen. Too low: the match is still improving at the longest cycle checked, on a loud frame with no pitch. The quick listen runs when either sign covers at least 3 frames in a row or 2 % of the loud frames. The message shows only when the listen hears a held note (the WEB-57 rule, about a quarter second) outside the range.
- **The Pitched Items list** keeps "0 notes" for such items (no badge added: out of the inventory).
- HC6 conflicts: None.
