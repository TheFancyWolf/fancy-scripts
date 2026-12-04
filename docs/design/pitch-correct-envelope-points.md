# Design: Fancy Pitch Correct — the pitch envelope lane

Target file(s): `Pitch/Fancy_Pitch Correct.lua`
Archetype(s): main window → Editor / canvas (unchanged)
Status: Approved
Date: 2026-12-04
Approver: TheFancyWolf (in chat: the lane 2026-12-03, the adjustable height 2026-12-04, the note bands 2026-12-04)

Revision of 2026-12-04, second: the user, after using the lane ("it really helps us see the smoothing we are doing and when things start to sound artifacty"): "The line separating the notes aren't clear. Perhaps we can have it mimic the notes showing a green or blue background instead of separator lines?" Three mockups were shown (A note bands, B bars along the top edge, C bands plus a pointer guide) with three further suggestions; the user chose "A plus your three suggestions, go!". So: the note-edge lines are replaced by a tinted band per note; resting the pointer on a note or on its band highlights the other; a selected note's band is stronger; a double-click on a band selects that note. These parts are marked "bands, 2026-12-04" below.

Revision of 2026-12-04, after the user tried the lane: (1) "Get rid of the zoom in hint": the status hint for left-out dots is removed (done in code, the user's own call); (2) "Can we not make the lane height adjustable?": the lane's top edge becomes a handle to drag. Part (2) was approved in chat the same day; it is marked "new, 2026-12-04" below.

Revision of the same day: the first version of this design (the envelope drawn on the notes, each note with its own zero line, hold `E` to peek) was approved, built and tried in real REAPER. The user's verdict: "When they are on the notes you can't see where they join." This version replaces it: the envelope moves to a lane of its own with one zero line, the drawing on the notes is removed, and `E` becomes a toggle.

## Summary

A new lane under the notes shows the pitch envelope REAPER plays on the item, with its points, as one unbroken line around one zero line. It is for the moment a correction sounds wrong: the user wants to see the real points that shape the sound, and how the envelope runs from one note into the next, without zooming into the item in the arrange view. The lane is hidden by default; `E` shows or hides it, and so does a "Pitch Envelope" entry in the Layers menu. It is display only: nothing is written, and no existing gesture changes. The window's primary display (the note canvas) and primary action (dragging a note) do not change.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Show or hide the envelope lane (`E`, or Layers → Pitch Envelope) | the open take's Pitch envelope: its points and its value along the visible stretch; the take's play rate | none | ExtState: one more layer flag beside the existing four (the same flag for the key and the menu entry) | n/a: a view preference, never part of undo (as every layer toggle today) |
| Read one envelope point (rest the pointer on it) | none new (the points already read) | none | none | n/a: nothing changes |
| New, 2026-12-04: change the lane's height (drag its top edge; double-click the edge for the automatic height) | none | none | ExtState: one number beside the layer flags, the wanted height in pixels (nothing stored or 0 = automatic), saved on release | n/a: a view setting like zoom and the Pitched Items width, not part of the project; no undo point |
| Bands, 2026-12-04: select a note from the lane (double-click its band) | none | none (the script's own note selection only) | none | n/a: the note selection is not part of REAPER's undo history, as a click on a note today |
| Removed from the first version: the envelope drawn on the notes, the per-note zero lines, the hold-`E` peek | n/a | n/a | n/a | n/a |
| Existing, unchanged: every note, pitch point and edge gesture, the other layers, every other key, the top bar, the write on release, the overview and pitch strips | as today | as today | as today | as today |

**What the lane shows.** The take's Pitch envelope as the item holds it now: every point at its own time, and the line between the points as REAPER plays it. It is read from the item, not worked out from the notes, so it also shows points the script did not write (a point moved by hand in REAPER, an item marked Outdated).

**One zero, one line.** The lane has a single dashed zero line across its middle. The envelope is one line through the whole visible stretch: it does not stop between notes, so a jump or a ramp from one note's correction to the next is seen as it is played. Above the zero line the pitch is raised, below it lowered.

**Its scale.** The lane's height stands for the largest shift in the visible stretch, the same amount above and below zero, rounded up to a round number of cents (10, 20, 50, 100, 200, 300, 600, 1200, then whole octaves). A 20-cent correction therefore fills most of the lane's half height instead of a few pixels. The scale is written beside the lane (`+50¢`, `0`, `-50¢`). It can change when the view scrolls or zooms to a stretch with larger or smaller shifts; it never changes during a drag (the item only changes on release).

**Where the notes are (bands, 2026-12-04).** Behind the envelope, each note tints the lane over its own stretch, from its start to its end and over the lane's full height, in the note's own colour: the blue of an untouched note, the green of an edited one, the grey of a bypassed one. The tint is faint, so the envelope stays the strongest thing in the lane. A band ends one pixel short of each of the note's edges, so two notes that touch keep a 2 px gap between their bands: the join is where the gap is. Between notes the lane keeps its plain background, so a ramp that runs between two notes is seen to lie outside both. A selected note's band is stronger, as the note itself is brighter. The lane shares the notes' time axis, zoom, scroll and playhead. The faint vertical lines of the first lane build are gone.

**What it is not.** It is not the green Preview Curve: that is the pitch after the shift (sung pitch plus envelope). While a note or a value is being dragged, the Preview Curve previews the release; the lane keeps showing what the item holds until the release writes it.

## References

- Native REAPER analogue: the take pitch envelope drawn on the item in the arrange view (a line through small points around one centre line). Conventions matched (CN6): one centre line for the whole item; points are small dots on the line; up is a raise, down is a lower; the same time axis and playhead as the notes. Deviations recorded: REAPER draws a fixed range of several semitones, which makes a correction of a few cents a few pixels high (the reason for this feature); here the range fits the largest shift in view. REAPER's points can be dragged; here they are display only. Values are in signed cents, as every readout in this window, not in semitones.
- Baseline captures: taken 2026-12-03 from the user's running session (docked; an edited G3 note beside an F#3 note; in the arrange view above it the same item's pitch envelope is an almost flat line, not readable at that height). Captures of the first version (the envelope on the notes) were taken the same day: each note carries its own zero line on its own row, so the envelope of two neighbouring notes ends at two different heights and the join cannot be read. Not stored in the repo: the title bar shows the registration name. `ds-lint.py` summary: did not run ("theme.lua palette drifted from ds-lint's port of build_palette"), so there is no mechanical baseline; that is a tool fault, separate from this design.

## Context and job stories

Confirmed in chat (2026-12-03): the points wanted are REAPER's envelope points, not the script's pitch points; used now and then, hidden by default. After trying the first version in real REAPER the user chose the lane ("remove the notes display and add its own lane like you first suggested") and asked for `E` to be a toggle, not a hold. Carried over from the earlier Pitch Correct designs and not contradicted: lives on the existing canvas, docked, used during playback, by mouse and keyboard.

1. When a correction sounds wrong (a warble, a jump), I want to see the real envelope points at that moment, so I can tell whether the points are doing it.
2. When two notes sit side by side, I want to see how the envelope runs from one into the next, so I can spot a jump or a ramp at the join.
3. When I change a note and release, I want the envelope to redraw, so I can see what that edit actually wrote.
4. When playback runs, I want the playhead to cross the envelope, so I can match what I hear to a point.
5. When an item is marked Outdated or I moved points by hand in REAPER, I want to see what the item really holds, so I know what an edit would replace.
6. When I am just tuning notes, I want the lane gone, so the notes keep the whole canvas.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | None added. The lane is hidden by default | Used now and then; while hidden the notes keep the whole canvas height |
| 2 one disclosure away | `E` or Layers → Pitch Envelope shows the lane; the readout on a point | A few times per session, when something sounds wrong; one key away at that moment |
| 3 Settings | None | It is a display the user looks at, not a setting |

## Information architecture

Regions touched:

1. **Envelope lane (new region of the canvas).** Between the note area and the overview strip, as wide as the note area. While it is shown it takes its height from the note area. Until the user drags it the height is automatic: a third of the note area, never less than two text lines and never more than five. New, 2026-12-04: the line between the note area and the lane is a handle; dragging it sets the height, from two text lines up to half of the room the notes and the lane share, and the height is remembered. To its left, in the note-name column's width, its scale: `+N¢` at the top, `0` at the zero line, `-N¢` at the bottom (the `0` is left out when the lane is under three text lines tall). Under the pitch strip the corner stays empty. Drawing order inside the lane, bottom to top: background, note-edge lines, zero line, envelope line, envelope dots, playhead. The readout pill is drawn last on the canvas, over the status pill.
2. **Layers menu** (More → Layers): one entry, "Pitch Envelope", with a swatch (a short line with a dot on it), after "Pitch Points". It shows and hides the lane.
3. **Help modal and Shortcuts panel:** one row each for the key.

The note area itself shows nothing of the envelope any more.

Primary display: the note canvas (unchanged). Primary action: dragging a note (unchanged). Disclosure levels: `E` or the Layers entry shows the lane (level 1), resting the pointer on a point shows its value (level 2) (IA2).

**Shapes** (CL2, shape and not colour alone):

| Shape | Meaning |
|---|---|
| thin solid line | the envelope as REAPER plays it |
| small dot on that line | one envelope point of the item |
| dashed horizontal line | zero: no shift |
| tinted band, full lane height | a note's stretch; the gap between two bands is where two notes join; no band is a rest |

**Too many dots.** Where the points of a note's stretch are on average closer together than one dot's width (measured from its first point to its last), that stretch is drawn as the line alone; nothing says so (the status hint was removed on 2026-12-04). The line itself is always drawn.

**What the pointer does in the lane.** Resting on a dot shows its value. A press that starts in the lane does nothing: it does not move the edit cursor, select, deselect or start a box. The wheel over the lane does what it does over the notes (zoom and scroll). A drag that started on a note and passes over the lane carries on as today. Nothing in the note area competes with a dot any more, so the first version's rules about pitch points and edge handles are gone.

## Wireframes

Default floating size, the lane shown, two edited notes side by side (`┄` = zero line, `•` = envelope point, `┆` = the edge of a note's band, `~` = sung pitch):

```
┌ FANCY PITCH CORRECT ──────────────────────────────────────────── … ▣ × ┐
│ item · C Chromatic · Range · Natural · Tighten · Tolerance · Strength   │
├────┬─────────────────────────────────────────────────────┬─┬───────────┤
│    │ 3.3.50      3.3.75       3.4          3.4.25         │ │ PITCHED   │
│ G3 │                  ▓▓~~▓▓~▓▓▓~~▓▓▓▓▓▓▓▓▓▓              │▒│ ITEMS     │
│ F#3│  ▓▓▓~~▓▓▓▓▓▓▓▓▓▓▓                                   │ │ …         │
│ F3 │ [ Select a note to edit it ]                        │ │           │
├────┼─────────────────────────────────────────────────────┤ │ SHORTCUTS │
│+50¢│  ┆              ┆┆  •──•    [ Envelope +31¢ ]  ┆      │ │ View      │
│  0 │┄┄•┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄╱┄┄┄┄╲┄┄┄┄┄┄•──•┄┄┄┄┄┄┄┄┄┄┄•┄┄┄┄┄┄│ │  Pitch    │
│-50¢│  ┆•──•──•──•───•─╯┆      •──•─╯    ╲•──•──•──╱┆      │ │  envelope │
├────┴─────────────────────────────────────────────────────┴─┤  E        │
│ ▁▁▂▂▃▃▂▂▁▁[▂▂▃▃▂▂]▁▁▂▂                         overview    │           │
└────────────────────────────────────────────────────────────┴───────────┘
```

The line runs through both notes without a break; where the F#3 note ends and the G3 note begins it climbs from one correction to the other, and the gap between the two notes' bands marks the join (the wireframe's dotted verticals stand for the bands' edges). With the lane hidden the note area has its full height back and the canvas is exactly today's.

Narrow docker (~260 px): the right panel is hidden by the existing rule and the canvas takes the width. Notes are a few dozen pixels wide, so their points crowd:

```
┌ FANCY PITCH CORRECT ──── … × ┐
│ item · C Chromatic · Natural │
├───┬──────────────────────────┤
│ G3│  ▓▓▓▓▓▓▓▓    ▓▓▓▓▓       │
│   │ [ Select a note to ed…]  │
├───┼──────────────────────────┤
│+20│ ┆╲──╱╲──╱┆  ┆ ──── ┆     │
│-20│┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
├───┴──────────────────────────┤
│ ▁▂▃▂▁[▂▃▂]▁▂        overview │
└──────────────────────────────┘
```

The line is drawn; the dots are left out where they would touch (see "Too many dots") and nothing says so: zooming in brings them back (the status hint of the first build was removed on the user's request, 2026-12-04). A scale label that does not fit the column drops its `¢`. Nothing else moves.

Wide short strip (1200 × 150): the canvas is only a few text lines tall.

```
┌ FANCY PITCH CORRECT · item · C Chromatic · Range · Natural · Tighten · …             × ┐
│ G3 │  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓      ▓▓▓▓▓▓▓▓▓▓▓        ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓                      │
│+50¢│ ┆•──•──•───•──•┆     ┆•────•────•┆      ┆•──•───•──•──•──•┆                      │
│-50¢│┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄│
│ ▁▁▂▂▃▃▂▂▁▁[▂▂▃▃▂▂]▁▁▂▂                                                      overview   │
└────────────────────────────────────────────────────────────────────────────────────────┘
```

The lane keeps its minimum of two text lines, so the notes are left with very little; that is the price of asking for the lane in a strip this short, and `E` gives the height back. The `0` label is left out at this height. No modal or popup is added, so RB9 does not apply.

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Envelope lane | empty | An item whose envelope holds no shift: the line lies flat on the zero line and the scale reads `+10¢` / `-10¢`. An item with no Pitch envelope at all: the lane shows its zero line and, on a pill of its own (the notes' bands run under it), "No pitch envelope yet. Edit a note to write one." No item open, not analysed, or an analysis in progress: no lane (the canvas shows its card or empty state as today) | ST6 |
| Envelope lane | working | n/a: reading the visible stretch takes well under 1 s | ST3 |
| Envelope lane | error | n/a: nothing can fail that the user can act on; a take that has gone is handled by the existing "item removed" path before the lane draws | ST7 |
| Envelope lane | disabled with reason | Under the script's Bypassed overlay the lane is dimmed with the canvas, and the BYPASSED badge already says the envelope is not heard | EP2 |
| Envelope lane | overflow / long names | Many points at low zoom or in a narrow docker: the line is always drawn; dots are left out where they would touch, with no hint. A short strip: the lane keeps two text lines, and a stored height larger than half the room is shown at half (the stored wish is kept for a taller window). A scale label wider than its column drops the `¢`. The readout pill stays inside the canvas | LG4 |
| Envelope lane | missing dependency | n/a: nothing new is required | HI7 |
| Envelope lane | Fancy Dark / Match Theme | Line, dots and zero line use the two canvas palette keys added for the first version (`envelope`, `envelope_zero`), already fitted for contrast in Match Theme; background, scale and note bands use existing canvas keys | CL4 |
| Lane's top edge (new, 2026-12-04) | rest / hover / dragged | Rest: the line between notes and lane, as today. Pointer within reach: the line is drawn stronger in the handle colour and the cursor becomes the up-down resize arrow; after the canvas's usual rest delay a tooltip names the gesture. Dragged: the same look, the lane and the note area resize live | MT2 |
| Lane's top edge (new, 2026-12-04) | disabled with reason | Under the Bypassed overlay the edge takes no drag, like the overview and pitch strips today; the BYPASSED badge is the reason | EP2 |
| Layers menu entry | empty | n/a: always present | ST6 |
| Layers menu entry | disabled with reason | n/a: never disabled (with no item open it still sets the preference) | EP2 |
| Layers menu entry | overflow / long names | n/a: fixed short string | LG4 |
| Layers menu entry | Fancy Dark / Match Theme | Swatch drawn with the same palette key as the line | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Layers menu → Pitch Envelope | Click: checkbox, as the other layers; shows or hides the lane. HC2 / HC3 n/a: discrete. No context menu | off | n/a: discrete | n/a | none (view only) | n/a: not destructive |
| `E` | One press shows the lane, the next hides it: the same saved setting as the checkbox. The key always flips the setting, like the checkbox (the user, 2026-12-04: "I imagined pressing E would toggle visibility of the lane"); while there is no lane to show (no item analysed, no notes, an analysis running) the lane appears as soon as it can. Only while the window has the focus, no text field is active, no popup or modal is open, and none of Ctrl/Cmd, Shift, Alt is held. Holding the key does not repeat. HC2 / HC3 n/a: not a value | lane hidden | n/a | n/a | none | n/a |
| Envelope point (dot) in the lane | Pointer resting within the grab distance of the dot, no gesture running, no menu open: the dot grows and gains an outline, and a readout pill shows beside the pointer, above it. No press, drag, double-click or right-click: the lane takes none. HC2 / HC3 n/a: display, not a value control | n/a | Signed whole cents: `Envelope +31¢`, `Envelope -22¢`, `Envelope 0¢` | n/a: display only | none | n/a |
| The lane's top edge (new, 2026-12-04) | Drag up or down: the lane's height follows the pointer, live, once the pointer has moved `Theme.layout.xs` (a click alone changes nothing); saved on release. Double-click: back to the automatic height. Reach: from `Theme.layout.xs` above the line to `Theme.layout.sm` below it (the lane's own top padding, where no dot can be). Within reach the edge comes before a note or the lane. No modifier changes it; no context menu. HC2 / HC3 n/a: a layout divider like the Pitched Items divider, not a parameter value | automatic: a third of the note area, between two and five text lines | n/a: no number is shown | Never under two text lines; never over half of the room the notes and the lane share. A stored height outside that for the present window is shown clamped and kept as stored | none (view only) | n/a |
| A note's band in the lane (bands, 2026-12-04) | Pointer inside the band (no gesture running, no menu open, not on the lane's top edge): the band is drawn stronger and the note above gains an outline, so the two are tied together; the other way round, resting on a note makes its band stronger. Double-click: selects that note and only that note, as a click on the note does (a pending arrow-key nudge is committed first). A single press, a drag and a right-click: nothing. Not while the item is bypassed. HC2 / HC3 n/a: not a value | n/a | n/a | n/a | none (the selection is not an undo point, as today) | n/a |
| The lane itself | Single press: nothing. Double-click: on a note's band, see above; between bands, nothing. Wheel: as over the notes (zoom and scroll, with the same modifiers). Its height: see the lane's top edge | n/a | Scale labels in signed whole cents: `+50¢`, `0`, `-50¢` | The scale is the largest shift in view, rounded up to 10, 20, 50, 100, 200, 300, 600 or 1200 cents, then whole octaves; never under 10 | none | n/a |

Keyboard map: one new key, `E`, a toggle. It is read like the window's other single-letter keys (`F`, `Z`, `H`): through the shortcut route, with the same guards, so typing an `e` into a text field types the letter (EP6). Esc is unchanged (HC5): the lane is not an edit, a selection or a window, so Esc does not act on it. Space is forwarded as today (HC6). The key gets a row in the Help modal and one in the Shortcuts panel (HP1).

When it refreshes: the points and the line are read again whenever the project changes (the script's own write on release, an undo or redo, a point moved by hand in REAPER) and whenever the visible stretch changes; never every frame, and only while the lane is shown.

## Copy deck

| Where | String |
|---|---|
| labels | Layers menu: `Pitch Envelope` · Lane scale: `+50¢`, `0`, `-50¢` (the number follows the scale) |
| tooltips | Lane's top edge (new, 2026-12-04): `Drag to resize the pitch envelope lane.` / blank line / `Double-click: automatic height.` · Layers entry: `The pitch envelope REAPER plays on the item, with its points, in a lane under the notes.` / blank line / `Above the dashed line the pitch is raised, below it lowered. Press E to show or hide it.` |
| empty / error / confirm | In the lane, an item with no Pitch envelope: `No pitch envelope yet. Edit a note to write one.` · No confirm dialogs |
| status messages | Readout pill on a point: `Envelope +31¢` · No status hint for left-out dots (removed 2026-12-04) |
| undo labels | None: nothing is written |
| Help modal row | Bands, 2026-12-04: `Double-click a note's band in the envelope lane` : `Select that note` · `E` : `Show or hide the pitch envelope lane: the envelope REAPER plays on the item, with its points` · New, 2026-12-04: `Drag the envelope lane's top edge` : `Resize the lane (double-click: automatic height)` |
| Shortcuts panel row | group View: `Pitch envelope` : `E` |

## Theme mapping

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Lane background | none: canvas draw list | canvas palette `row` |
| Line between the note area and the lane | none: canvas draw list | canvas palette `ruler_edge` |
| Scale column and its labels | none: canvas draw list, as the note-name column | canvas palette `gutter_bg`, `gutter_text`; padding `Theme.layout.sm` |
| Note band (bands, 2026-12-04) | none: canvas draw list; the alpha through `Theme.with_alpha`, as the script's parameter washes | hue: canvas palette `note_border` (untouched), `note_edited_border` (edited), `note_bypassed_border` (bypassed), the keys the notes' own borders use; alpha: one level at rest, a stronger one for a selected note, a step more while its note or the band is under the pointer, and a step more for the bypassed grey, which sits close to the lane's ground (`Theme.env_band_alpha`: kept in the theme because the envelope colour is fitted on the strongest band); inset from each note edge: half of `Theme.layout.xs` |
| Outline of the note whose band is under the pointer | none: canvas draw list | canvas palette `handle_hover` |
| Zero line | none: canvas draw list | canvas palette `envelope_zero`; dash and gap `Theme.layout.xs` |
| Envelope line | none: canvas draw list, as the pitch trace | canvas palette `envelope`; the pitch trace's existing line weight |
| Envelope dot | none: canvas draw list | canvas palette `envelope`; radius `Theme.layout.xs` |
| Hovered envelope dot | none: canvas draw list | fill as at rest, radius `Theme.layout.sm`; outline canvas palette `handle_hover` |
| Grab distance of a dot (readout only) | none | `Theme.layout.sm` × 2 (the pitch points' grab distance); the nearest dot wins |
| Empty-lane text | none: canvas draw list, on a pill as the point readout | canvas palette `pill_bg`, `pill_text`; padding `Theme.layout.sm` / `Theme.layout.xs`, `Theme.layout.rounding` |
| Lane height | none | automatic: a third of the note area, between two and five text lines (the font's line height); dragged: between two text lines and half of the shared room; inner padding top and bottom `Theme.layout.sm` |
| Lane's top edge within reach or dragged (new, 2026-12-04) | none: canvas draw list; the tooltip through `Theme.tooltip` | canvas palette `handle_hover`; reach `Theme.layout.xs` above, `Theme.layout.sm` below |
| Readout pill | the script's existing canvas pill colours | canvas palette `pill_bg`, `pill_text` |
| Layers entry and swatch | the script's existing layer checkbox with a swatch; tooltip through `Theme.tooltip` behind the for-tooltip hover check (RB15) | canvas palette `envelope` |
| Help modal row, Shortcuts panel row | the script's existing shortcut tables | theme defaults |

## Library proposals

None new. The two canvas palette keys the first version added to `_lib/theme.lua` are kept and reused:

- `envelope`: the envelope line, its dots and the Layers swatch (orange; fitted to at least 3:1 on rows and note fills in every palette).
- `envelope_zero`: the dashed zero line, `envelope` at a lower alpha (a pure guide line, exempt from 3:1 as a separator, HC1). It used to be each note's zero line; it is now the lane's one zero line.

Beneficiary: Pitch Correct only.

## Acceptance criteria

| Rule | Expectation |
|---|---|
| ST1 | The lane itself is the state: shown or not, visible at rest. The Layers checkbox always agrees with it |
| ST2 | The lane appears in the frame `E` is pressed or the checkbox is ticked, and leaves in the frame of the next press or untick. An item with no Pitch envelope answers with the text in the lane, never with a blank |
| ST3 | n/a: no work over 1 s |
| ST4 | The line is the envelope's value as REAPER plays it, not straight lines guessed between points; dots are only real points of the item; the scale beside the lane is the scale the line is drawn on. During a drag the lane keeps showing what the item holds, and the tooltip says it is what REAPER plays, so it is not taken for a preview |
| ST5 | n/a: lifecycle unchanged |
| ST6 | A flat envelope lies on the zero line; an item without a Pitch envelope gets the in-lane text naming the next step |
| ST7 | n/a: no new error path; nothing is console-only |
| UC1 | No undo point is created by the lane, the key, the hover or a drag of the lane's top edge |
| UC2, HC5 | Esc routing unchanged; the lane is not on the Esc chain. A drag of the lane's top edge is a layout drag like the strips' and the Pitched Items divider's: Esc does not act on it |
| UC3 | The lane re-reads the envelope when the project state changes, so an undo or redo shows at once |
| UC4 | REAPER's item, track and time selection and the edit cursor are never changed by the lane |
| UC5, HC3 | n/a: no value control is added |
| EP1, HC4 | n/a: nothing destructive |
| EP2 | No control is disabled; under the Bypassed overlay the existing badge is the reason |
| EP3 | n/a: no input |
| EP4 | The envelope is found through the take the window already holds by GUID |
| EP5 | The lane is shown and hidden only by the user's own key or checkbox; nothing else moves it. Its height changes only by the user's drag or double-click on its top edge, or with the window while it is automatic or clamped. Dots leave only by the width rule and the `0` label only by the height rule (LG4) |
| EP6 | `E` goes through the shortcut route with the focus, text-field, popup and modifier guards; a held key does not repeat the toggle |
| CN1 | The tooltip goes through `Theme.tooltip`; the Layers entry is the script's existing layer checkbox; pills are the existing canvas pills |
| CN2, CN3 | Tokens and palette keys only; no raw colour or size in the script |
| CN4 | One term: "pitch envelope" for the lane and its line, "envelope point" for a dot. "Pitch point" keeps meaning the script's own handles and is never used for an envelope point |
| CN5, HP1 | The Help modal and the Shortcuts panel each list `E`, and they match the handler; the CHANGELOG entry matches the code |
| CN6, HC2 | One centre line, up raises, down lowers, dots on a line, as on the item in REAPER. Shift and Alt get no new meaning. The deviations (scale fitted to the view, display only, cents) are recorded under References |
| RC1 | The scale beside the lane says what its height stands for; the direction is explained in the Layers tooltip and the Help row |
| RC2 | Cents with a sign; no semitone fractions, take time, point indexes or API names in any string |
| EF1 | n/a: no value control. The wheel over the lane zooms and scrolls as over the notes |
| EF2, HC6 | Space forwarding unchanged |
| EF3 | The lane follows the canvas's time zoom, scroll, ruler and playhead; its scale does not change during a drag |
| IA1 | Nothing added to Tier 1; key and Layers entry Tier 2; nothing in Settings |
| IA2 | Two disclosure levels: show the lane, then rest on a point |
| IA3 | Primary display and primary action unchanged; no new text size or weight |
| IA4 | The entry is a user layer in the Layers menu, not a developer toggle; it always does something |
| LG1, LG2, LG3 | The lane lines up with the note area (same left and right edge, same time axis); its scale sits in the note-name column's width; the Layers entry follows the existing entries' row, swatch and spacing |
| LG4 | Works in a ~260 px docker and a 1200 × 150 strip as wireframed: line always drawn, dots left out where they would touch, lane never under two text lines and never over half the shared room, labels shortened or left out by rule, pills inside the canvas |
| MT1 | The lane's top edge is reachable over `Theme.layout.xs` + `Theme.layout.sm` of height across the whole lane width (the script's existing strip ends use `Theme.layout.md`). The readout's grab distance is 8 px per side, for reading only |
| MT2 | The lane's top edge has a rest, a hover and a dragged look and the resize cursor. An envelope dot is not a control (no press, no cursor change); it has a rest and a hover look and a readout |
| CL1, HC1 | Line and dots at least 3:1 on the lane background in both theme modes; scale labels and readout text at least 4.5:1 on their surfaces; the zero line is a guide and exempt. The line and dots stay at least 3:1 on the lane background under the strongest band (selected and hovered) |
| CL2 | Envelope by line-with-dots, zero by the dashed horizontal line, a note's stretch by a band and a join by the gap between two bands; none by colour alone. Edited or untouched is told by the band's hue, as on the note above it, which also carries its corner mark |
| CL3 | No red |
| CL4 | Checked in Fancy Dark and Match Theme |
| HI1, HI2, HI3 | n/a: window lifecycle, flags and toolbar unchanged |
| HI4 | The flag is saved when the checkbox or the key changes it; the height is saved when the drag is released or the edge is double-clicked, not on every frame of the drag |
| HI5 | Points and line values are read once per project state and visible stretch, only while the lane is shown, and only for the visible stretch; no envelope call in the per-frame path otherwise |
| HI6 | The Layers entry has a stable ID like its neighbours |
| HI7 | n/a |
| RB9, RB15, RB19 | No modal is added; the tooltip goes through the for-tooltip hover check; every ReaImGui and REAPER name is checked before use (reading the envelope's value from Lua was confirmed in real REAPER 7.86 for the first version) |

## Open questions / assumptions

Approaches considered:

- **A lane of its own under the notes (chosen, 2026-12-03, second round).** One zero line, one unbroken line, a height fitted to the largest shift in view, so small corrections read large and the join between two notes is visible. It takes up to a third of the canvas height while shown.
- **On the notes (chosen first, built, then dropped).** Around each note's centre line, on the canvas's pitch scale. No extra space, but every note has its own zero on its own row, so the envelope cannot be followed from one note into the next. The user tried it in real REAPER and asked for the lane.
- **Calculated from the notes instead of read from the item.** Dropped before the mockups: it would show what the script means to write, not what plays, and would hide exactly the cases worth looking at (an Outdated item, a hand-moved point).

Calls made in this doc, for you to check:

- **The scale fits the largest shift in view**, as in the first mockup, in round steps and never under 10 cents. A consequence: scrolling from a stretch with 20-cent corrections to one with a 200-cent move changes the scale; the labels beside the lane always say which. The other choice is one scale for the whole item, which never changes but lets a single large move flatten everything else.
- **Bands, 2026-12-04: green means edited, not selected.** In the mockup I wrote "green when selected"; in the script a note is green when it has been edited and blue when it has not, and a selected note is the same hue, brighter, with a white border. The bands follow the script: hue = edited or not, strength = selected or not.
- **Bands: three strengths** (rest, selected, and a step more under the pointer), all faint enough for the envelope to stay at least 3:1 on them.
- **Bands: the linked note gets an outline** in the handle colour while the pointer is in its band; the note's own hover look (zone washes, tooltip, pitch points) is not triggered from the lane.
- **Bands: a double-click selects only that note.** Shift or Cmd with the double-click do nothing special. A double-click between bands does nothing.
- **Bands: bypassed notes get a grey band**, as their blocks are grey. It is drawn stronger than the blue and green ones (review, 2026-12-04): at the same strength the grey could not be told from a rest.
- **Bands: the envelope colour is fitted on the lane** (review, 2026-12-04). In Match Theme the orange is now fitted to 3:1 on the lane's ground and on the strongest band of each colour, not on the note blocks it is no longer drawn on, so it stays orange and readable in a mid-grey theme too. Fancy Dark is unchanged.
- **Bands: at rest a band is a subtle guide** (the user, 2026-12-04: "it should be a subtle guide when not selected"). The resting strength is half of the first build; a selected note's band and the one under the pointer keep their strength, so they stand out more. The bypassed grey is scaled to show as much as the blue and the green.
- **Bands: the "no envelope yet" sentence sits on a pill** (review, 2026-12-04), so it reads over the bands.
- **Bands: every note in view gets a band**, also a note the envelope has no points on.
- **New, 2026-12-04: the lane's height is yours to set.** Drag the line between the notes and the lane; the height is remembered. Until you drag it, and again after a double-click on that line, it is automatic (a third of the note area, between two and five text lines).
- **New: the lane never takes more than half** of the room it shares with the notes, and never less than two text lines. Say so if you want it able to go further.
- **New: one height for every item**, stored with your other view settings (not per item, not in the project).
- **New: the height is stored in pixels**, not as a share of the window: a taller window gives the extra room to the notes.
- **New: Esc does not cancel a resize drag**, as with the Pitched Items divider and the strips.
- **New: the resize is not in the Shortcuts panel** (it lists keys); it gets a row in the Help window and a tooltip on the edge.
- **A single press in the lane does nothing**: no edit cursor move, no deselect. Say so if you want a click there to move the edit cursor like a click on empty canvas. (A double-click on a band selects its note, since 2026-12-04.)
- **No "Envelope" title inside the lane** (the first mockup had one): the scale and the orange line say what it is, and a title would sit on the line.
- **Display only.** Envelope points cannot be dragged: the script rewrites the envelope from the notes on every edit, so a hand-moved point would not survive the next one.
- **`E` toggles and is remembered**, exactly like ticking the Layers entry: the lane is still there after a restart if you left it on.
- **An item with no envelope says so inside the lane**, in place of the first version's passing status message.
- **The readout shows the value only**, in whole cents (`Envelope +31¢`), above the pointer.
- **Dots leave when they would touch**, the line stays, as built in the first version. Nothing says "zoom in" any more (removed on your request, 2026-12-04).
- **Points the script did not write are not marked.** The existing Outdated mark is what says the item differs from the notes.
- **Orange**, as built: in Match Theme it is fitted paler and comes close to the pitch-point colour, which matters less now that the two no longer share the notes.
- **Not checked in the real app for this design yet:** the narrow docker and the short strip (a docked window cannot be resized through the test tools); they are designed from the code's existing rules.
- HC6 conflicts: None.
