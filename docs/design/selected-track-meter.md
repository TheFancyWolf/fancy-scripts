# Design: Fancy Selected Track Meter, input and output levels with real RMS

Target file(s): `Metering/Fancy_Selected Track Meter.lua`, `docs/superpowers/tests/track_meter_spec.lua`, `_lib/theme.lua` (two size tokens, see Library proposals)
Archetype(s): main window "Track Meters" → Glanceable instrument; options menu → popover of that window. The Meter Settings and Recent Clips windows are not redesigned here.
Status: Approved
Date: 2026-12-16
Approver: TheFancyWolf (in chat)

## Summary

The meter shows peak and RMS of the selected track. Today its RMS is not real (on a normal track it is the peak minus 3 dB) and it can only read the level after the fader. This design gives it real RMS and three measuring points, Input (before the FX), Pre-fader (after the FX) and Post-fader, shown one, two or three at a time, with no plugin on any track. It opens on Post-fader only. The primary display is the meter group of the point nearest the output; there is no primary action, the window is watched, not operated. The main window is rebuilt on the shared theme at the same time.

## Intent, goals and limits

- **Why.** Gain staging needs the level going into the plugins, mixing needs the level after the fader, and comparing the two shows what a chain or a fader move does. RMS has to be measured, not guessed from the peak.
- **Goals.** Real RMS at every shown point. Input, Pre-fader and Post-fader, any combination, side by side. Native REAPER only. No surprises in the project: the hidden metering tracks are clearly named and stay in the project once made (amended 2026-12-16, see Metering engine). The meter comes back in the last view.
- **Non-goals.** LUFS. Metering more than channels 1/2. Metering several tracks at once. Redesigning the Meter Settings or Recent Clips windows. A tuned layout for a wide, short docker (it works there, see Wireframes, but the narrow left docker is the design target).
- **Anti-goals.** Changing how the user's own track meters look or behave. Adding undo points or marking the project as changed. Changing the track selection. Any audible change to the mix.

## Approaches

| Approach | What it gives | Why not / why |
|---|---|---|
| A. Read the item audio directly (audio accessor) | Input level with no change to the project | Only the audio in items: no live input, nothing after the FX, so no Output. Rejected. |
| B. Switch the selected track's own meter to RMS and use REAPER's global "pre-fader track metering" option | Real RMS with no extra track | Changes the meters the user sees on their tracks, flips every track's meter at once, one point at a time, no Input. Rejected. |
| C. Hidden metering tracks fed by sends from the selected track | Real RMS and peak at all three points at once, native | Sends appear in the selected track's routing while the meter is open. **Chosen by the user.** |

Variant of C that was tested and dropped: one hidden 6-channel track for all three points. Peaks read on all six channels, but REAPER reports RMS for the first stereo pair only, so each point shown at once needs its own hidden track.

Measured in REAPER on a test tone (−6 dB left, −20 dB gain FX, fader at −12 dB): Input −6.0 peak / −9.0 RMS, Pre-fader −26.1 / −29.1, Post-fader −38.1 / −41.1. Adding the hidden tracks and sends from a script left the project unmarked and added no undo entries.

## Metering engine

One hidden track per shown point, so one by default and three at most.

- **Hidden track.** Added at the end of the track list. Named "Fancy Meter: Input (metering only)", "Fancy Meter: Pre-fader (metering only)" or "Fancy Meter: Post-fader (metering only)" so a send seen in a routing window explains itself. Hidden in the arrange view and the mixer, master send off, solo defeat on (another track's solo must not silence it), meter mode stereo RMS, volume 0 dB, pan centre, no FX. Tagged with the track ext value `fancy_meter_tap` holding the point name.
- **Send.** One send from the metered track to each hidden track, channels 1/2, unity gain, MIDI off. Send mode: Input = pre-FX, Pre-fader = post-FX, Post-fader = post-fader.
- **Reading.** Peak from the hidden track's channels 1/2, RMS from its loudness channels (`Track_GetPeakInfo` 1024/1025). The RMS window is REAPER's own meter setting. The script's Smoothing, falloff, Max hold and rolling window work per point exactly as they do today.
- **Following the selection.** When the metered track changes, the sends move after the selection has been stable for a short moment (one named constant, about a tenth of a second), so arrowing through tracks does not rebuild routing for each one. Lock keeps the sends on the locked track. The metered track is the first selected track that is not a hidden metering track.
- **Hidden tracks stay, sends do not** (amended 2026-12-16 at the user's direction, after the undo check failed: a hidden track removed on close came back on the next undo). No undo block, no selection change. A hidden track is made the first time its point is shown in a project and is then left in that project for good: it is not removed when its point is switched off, when the meter closes or when the project tab changes, and it is saved with the project. On start, and whenever the project's change counter moves, the meter looks for tracks carrying the tag and uses them again (one per point; a duplicate for the same point is removed), makes any that a shown point needs and that an undo took away, and puts back their settings (volume, pan, mute, visibility, meter mode) if something changed them. On close (`reaper.atexit`) only the sends are removed. On a project tab switch the meter's sends are removed from the old project and the new project's hidden tracks are found or made.
- **Master track.** It cannot feed a send. Post-fader reads REAPER's own master meter; Input and Pre-fader are not available.
- **Shown point that is switched off.** Its send is removed, its hidden track stays, and its holds are cleared.
- **Clip log and balance.** They watch one point, the *watched point*: the shown point nearest the output (Post-fader, else Pre-fader, else Input). When the watched point changes, the clip log and clip count clear, as they do on a track change.
- **Saving.** The shown points and every other main-window setting are saved when they change, in the existing `FW_TrackMeter` section. Nothing is migrated.

- **Bar colours.** As today, the colours follow the target when one is on: normal up to the target, a caution colour from 1 dB over it, a stronger one from 3 dB over it. With the target off the caution colour starts at −6 dB (the existing fixed warning level, kept as a named default for both PEAK and RMS). Red is drawn only from 0 dB up; today's red at "3 dB over the target" becomes orange so that red keeps one meaning.
- **One range.** PEAK and RMS share one dB range and one gutter. The four range sliders in Meter Settings › Level Meters become two.

**Order of work: three checks came first** (run 2026-12-16: checks 5 and 9 hold, check 6 failed and led to the amendment above). Before any window code, the engine alone is tried in real REAPER on a throwaway project tab for checks 5, 6 and 9 of the list under Acceptance criteria (no click when sends move during playback; no hidden track comes back on undo after the script has closed; project stays unmarked with no undo entries). They guard the anti-goals. If one fails, the build stops there and the result goes back to the user; nothing is worked around.

**Tests.** The spec covers the engine's decisions as plain functions on plain tables (which points are shown, the watched point, which sends and hidden tracks should exist for a given state, tagged tracks to use again and duplicates to remove, layout breakpoints, number formats, per-point holds), with the existing stub recording the calls made. It does not grow into a model of a REAPER project; anything of that kind needs the user's OK first (AGENTS.md rule 1). The routing itself is proven in real REAPER by the checks.

**Left to the builder:** the internal split into functions, the spec cases in `docs/superpowers/tests/track_meter_spec.lua` (written first, test by test), and the exact draw code.

## Feature inventory

| Feature / action | REAPER state read | REAPER state written | Persistence (ExtState / JSON / file / none) | One Ctrl/Cmd+Z fully restores it incl. script state (Y/N, why) |
|---|---|---|---|---|
| Show or hide Input, Pre-fader, Post-fader (new) | selected track, track type | sends added or removed, a hidden track made the first time a point is shown, no undo point | ExtState | N: script view state, not a project edit. Nothing destructive. |
| Peak and RMS bars per shown point (RMS now real) | hidden tracks' meters; master meter | none | none | n/a: display |
| Max hold and rolling hold per column, click to reset | none | none | none | N: measurement data, re-created by playing |
| Follow the selected track; Lock (L) | selected track, track name, number, colour | sends move with the track | none | N: script state |
| Clip count and Recent Clips window | play position, watched point's peak | edit cursor moves on a click in the list (existing) | none | N: measurement data |
| Stereo balance of the watched point, show or hide (B) | watched point's RMS | none | ExtState | N: script state |
| Scale: Linear or Mixer's Curve (M) | none | none | ExtState | N: script state |
| Peak target and RMS target: on/off, level | none | none | ExtState | N: script state; double-click resets to the default |
| Reset holds (R); clear clips and holds (C) | none | none | none | N: see Open questions, HC4 |
| Meter Settings window (existing, opened from the options menu) | none | none | ExtState | N: unchanged |
| Close | none | sends removed, hidden tracks stay, no undo point | ExtState | n/a |

Existing UI that goes away because it would no longer do anything (IA4):

- Main window: the Scale dropdown under the meters (moves into the options menu), the per-meter target toggle buttons (move into the options menu and the meter's right-click menu), the dark overlay when no track is selected (replaced by an empty state).
- Meter Settings › Appearance: the six "Meter Colors" pickers, "Unselected Dim Opacity" and "Column Gap". The main window takes its colours and gaps from the theme; the theme mode is chosen in the options menu.
- Meter Settings › Level Meters: the separate RMS "Min DB" and "Max DB" sliders. The two Peak sliders become "Min dB" and "Max dB" under the heading "Meter Range" and apply to both.
- Meter Settings › Target Markers: "Marker Size", "Box Indent" and "Box Opacity". The target marker has one form.
- Saved custom meter colours and the saved RMS range are dropped.

The Meter Settings and Recent Clips windows otherwise keep their present look: their own fixed colours and fonts, their tab-colour pickers and font-size sliders, which still act on those two windows. They do not follow the theme mode until they are redesigned.

## References

- Native REAPER analogues: the track and master meters in the mixer (peak with a hold line, dB scale with 0 at the top, red for clipping, click the readout to clear it) and the track Routing window (send modes named "Post-Fader (Post-Pan)", "Pre-FX", "Pre-Fader (Post-FX)"). Conventions matched (CN6): dB with one decimal and `-inf` for silence, right-click opens a menu, Ctrl/Cmd-drag is fine adjust, Alt and Shift are not used.
- Baseline capture: the docked window was captured earlier in this session without signal (session scratchpad, not kept in the repo). `ds-lint.py` could not run: its copy of the palette is out of date against `_lib/theme.lua` (22 unknown keys), so there is no lint baseline.

## Context and job stories

Confirmed at the checkpoint: the meter lives in a narrow left docker about 350 px wide and full height, floating also works; views are switched every few minutes, so the switches are always visible; it is used during playback, mostly with the mouse.

1. When I am mixing with playback running and the meter docked, I want the selected track's level after the fader, so I can judge it in the mix.
2. When I gain stage before mixing, I want peak and RMS going into the plugins, so I can trim to my target.
3. When I check a plugin chain, I want input and output side by side, so I can gain-match the chain.
4. When I ride the fader or automation, I want pre-fader and post-fader side by side, so I can see what the fader is doing.
5. When I close and reopen the script, I want my last view back and nothing in the project that I cannot explain.
6. When the master or an instrument track is selected, I want to be told plainly which levels are not available there.

## Priority tiers

| Tier | Features | Why (frequency × importance) |
|---|---|---|
| 1 always visible | meter groups of the shown points with Max and rolling readouts; track name and colour; Lock; clip count; the three Show buttons; status line | read constantly, or switched every few minutes |
| 2 one disclosure away | options menu (gear, or right-click on the meters): Scale, Peak target, RMS target, Stereo balance, Reset holds, Clear clips and holds; Recent Clips window (click the clip count) | a few times per session |
| 3 Settings | ranges, smoothing, falloff, rolling window, balance speeds, target levels, theme mode, shortcut list | set once |

## Information architecture

Regions of the main window, top to bottom in the docker layout:

1. **Header.** Script title, options gear, close button when floating.
2. **Track row.** Colour chip, track number and name, Lock, clip count.
3. **Show row.** Three on/off buttons: Input, Pre-fader, Post-fader. At least one stays on.
4. **Status line.** One line, always reserved. Short messages for a few seconds, and standing notes while they apply (master, instrument track, unmonitored armed track).
5. **Balance.** Optional strip, labelled with the watched point.
6. **Meters.** A dB gutter on the left, then one group per shown point in signal order (Input, Pre-fader, Post-fader). Each group has a caption, a readout block (Max, rolling, and "to target" while a target is on) and two stereo pairs, PEAK and RMS.

Primary display: the group of the watched point; it is always the rightmost. Primary action: none (AR4: nothing set-once sits on the glance surface). Disclosure: options menu (level 1) → Meter Settings window (level 2).

The three Show buttons replace the two three-way switches sketched in the brainstorm ("View: Input / Output / Both" and "Output: Pre-fader / Post-fader / Both"). They give the same seven combinations in one row, and no switch has to be greyed out when Input is shown alone. This is the designer's call, see Open questions.

## Wireframes

**Default floating size and the user's left docker (about 350 px wide), opening view (Post-fader only), a target on for RMS:**

```
┌────────────────────────────────────────────┐
│ ◆ FANCY TRACK METER                  ⚙  ×  │  × only when floating
├────────────────────────────────────────────┤
│ ■ 4 · Drums               [Lock] [0 clips] │
│ Show  [Input] [Pre-fader] [■Post-fader■]   │
│ (status line)                              │
│        STEREO BALANCE · POST-FADER         │
│  L ─────────────┼──◆────────── R           │
│              Right by 0.4 dB               │
│                                            │
│                POST-FADER                  │
│  dB        PEAK             RMS            │
│  MAX       -6.1            -18.3           │
│  3 S       -7.4            -19.0           │
│  TGT         –              -1.0           │
│   0 ─   ┌─────┐┌─────┐  ┌─────┐┌─────┐     │
│  -6 ─   │     ││     │  │     ││     │     │
│ -12 ─   │▒▒▒▒▒││▒▒▒▒▒│  │-18.0││     │     │
│ -18 ─   │█████││█████│  ▸═════╪╪═════│     │  target line + value plate
│ -24 ─   │█████││█████│  │█████││█████│     │
│ -36 ─   │█████││█████│  │█████││█████│     │
│ -48 ─   │█████││█████│  │█████││█████│     │
│ -60 ─   └─────┘└─────┘  └─────┘└─────┘     │
│            L      R        L      R        │
└────────────────────────────────────────────┘
```

**Same width, all three points shown:** the groups share the width equally; readouts step down from the large to the default size.

```
│ Show  [■Input■] [■Pre-fader■] [■Post-fader■] │
│                                              │
│        INPUT       PRE-FADER    POST-FADER   │
│  dB   PEAK  RMS   PEAK   RMS    PEAK   RMS   │
│  MAX  -6.0  -9.0  -26.1 -29.1  -38.1 -41.1   │
│  3 S  -6.0  -9.0  -26.1 -29.1  -38.1 -41.1   │
│   0 ─ ┌┐┌┐ ┌┐┌┐   ┌┐┌┐  ┌┐┌┐   ┌┐┌┐  ┌┐┌┐    │
│  -6 ─ ││││ ││││   ││││  ││││   ││││  ││││    │
│  ...                                         │
```

**Narrow docker (~260 px), all three shown:** the "Show" label drops first, then the button labels shorten to In / Pre / Post (full names in the tooltip and the help list). The track name truncates with "…" and a tooltip. The clip count shortens to the number. Readouts use the small size; if one decimal no longer fits a column they round to whole dB. The balance caption shortens to "BALANCE · POST". L / R captions under the bars hide.

```
┌──────────────────────────────┐
│ ◆ FANCY TRACK METER        ⚙ │
├──────────────────────────────┤
│ ■ 4 · Drums Overh… [Lock] [0]│
│ [■In■] [■Pre■] [■Post■]      │
│ (status line)                │
│      BALANCE · POST          │
│ L ───────┼─◆───── R          │
│     INPUT   PRE     POST     │
│ dB  PK  RMS PK  RMS PK  RMS  │
│ MAX -6.0 -9.0 -26 -29 -38 -41│
│ 3 S -6.0 -9.0 -26 -29 -38 -41│
│  0 ─ ▯▯ ▯▯  ▯▯ ▯▯  ▯▯ ▯▯     │
│ -12─ ▯▯ ▯▯  ▯▯ ▯▯  ▯▯ ▯▯     │
│ ...                          │
└──────────────────────────────┘
```

**Wide, short strip (e.g. 1200×150):** used when the stacked layout cannot fit at the minimum meter height. Track row, Show row and status line form a left column; the groups sit side by side to its right with the readouts beside the bars instead of above them. The balance strip, the "to target" row and the L / R captions hide; tick labels thin out to 0, −12, −24, −48. Not tuned further (non-goal).

```
┌──────────────────────────────────────────────────────────────────────────────────────────┐
│ ◆ FANCY TRACK METER                                                                 ⚙    │
├───────────────────────────────┬───────────────────┬───────────────────┬─────────────────┤
│ ■ 4 · Drums    [Lock] [0 clips]│ INPUT   PEAK  RMS │ PRE-FADER PEAK RMS│ POST-FADER …    │
│ Show [Input][Pre-fader][Post…] │ ▯▯ ▯▯ MAX -6.0 -9.0│ ▯▯ ▯▯ MAX -26.1 … │ ▯▯ ▯▯ MAX …     │
│ (status line)                  │ ▯▯ ▯▯ 3 S -6.0 -9.0│ ▯▯ ▯▯ 3 S -26.1 … │ ▯▯ ▯▯ 3 S …     │
└───────────────────────────────┴───────────────────┴───────────────────┴─────────────────┘
```

**Options menu (popover from the gear; the same menu on right-click over the meters):**

```
┌──────────────────────────────┐
│ ● Linear scale               │
│ ○ Mixer's Curve            M │
│ ──────────────────────────── │
│ ✓ Peak target     -10.0 dB   │
│   RMS target      -18.0 dB   │
│ ✓ Stereo balance           B │
│ ──────────────────────────── │
│   Reset holds              R │
│   Clear clips and holds    C │
│ ──────────────────────────── │
│   Theme  [ Fancy         ▾ ] │
│   Settings…                  │
└──────────────────────────────┘
```

## Amendment D (2026-12-17): no stereo balance drift

Decided by TheFancyWolf in chat on 2026-12-17: "i dont think the stereo drift feature is useful. Can we remove all that feature and its related code?" **This section wins over every earlier mention of the balance strip.** The strip, the "Stereo Balance" Settings tab (visibility, range, drift speeds), the B shortcut, its Shortcuts line and the saved `S_show_balance_meter`, `S_balance_*` settings are gone; the meters start right under the IN / PRE / POST switch.

## Amendment C (2026-12-17): several levels at once, in the original look

Asked by TheFancyWolf in chat on 2026-12-17: "it was nice being able to see multiple meters, can we add that feature back so we are turning them on and off and it can show all three meters at the same time input pre and post?" **This section wins over Amendment B's "one at a time" and its "Not kept: several levels side by side".** Everything else in Amendment B stands.

- **Switch:** IN, PRE and POST each turn their level on and off (click, keys 1 / 2 / 3, or three checkboxes "Input", "Pre-fader", "Post-fader" under "Levels Shown" in Meter Settings > Level Meters). A segment is lit while its level is shown. The last level that is on cannot be turned off. Post-fader only is the default. Saved as `S_show_in`, `S_show_pre`, `S_show_post`.
- **Meters:** one group per shown level, side by side in signal order, each with the original PEAK and RMS pairs. With two or more groups a caption ("INPUT", "PRE-FADER", "POST-FADER") sits over each group and a grid-coloured line separates the groups. With one group the window is exactly Amendment B's.
- **Narrow pairs:** when a readout value does not fit half a pair, the ↻ box is stacked under the ∞ box, each as wide as the pair, and the target marker shows the two distances in rows (infinite over rolling) without icons. Values shrink to fit, never under 9 px.
- **Targets** stay one peak and one RMS target shared by every group, so the same line sits on each level.
- **Engine:** every shown level has its own send; a level turned off loses its send and keeps its hidden track. On the master only Post-fader is shown, the saved choice is kept.
- **Holds and clips:** a level turned on starts from zero; the others keep their holds and the clip count. Clips are logged at any shown level, each with the level's name in Recent Clips.

## Amendment B (2026-12-16): back to the original look

Decided by TheFancyWolf in chat on 2026-12-16 after using the redesign: "I think this is a step backwards. We should go for the visual look of the original. This is harder to read." **This section wins over everything above about the main window's look, including Amendment A.** The metering engine, the measuring, the key handling and the code fixes stay.

- **Look:** the main window, Recent Clips and Meter Settings are the original ones (the script as it was at commit 2dbe90d): track-colour header with the name pill and padlock, clip badge, menu button, balance strip, one PEAK pair and one RMS pair with the ∞ and ↻ readout boxes, centred scale numbers, the large or small target marker, and the script's own colours, colour pickers and font. The shared theme is not used for this window, by the owner's decision.
- **Level choice, one at a time:** a small IN / PRE / POST switch in the original style under the header; keys 1 / 2 / 3 switch too; Post-fader is the default. Only the chosen level's send exists. On the master only POST is available.
- **Kept from the redesign:** a text size setting (Normal / Large / Extra large) for the track name, the readout values and the target marker values.
- **Not kept:** several levels side by side, the Show row, the status line, the options popover, the theme mode selector in the meter.

## Amendment A (2026-12-16): old layout, new styling

Approved by TheFancyWolf in chat on 2026-12-16 from a mock-up. The meter is read from across the room, so the old meter's layout comes back, drawn with the shared theme. **Where this section and an earlier section disagree, this section wins.** Engine, measuring, keys, options menu, Settings and Recent Clips are unchanged unless named here.

**Regions, top to bottom:**

1. **Top bar** (replaces the Header and the Track row; `Theme.header` is no longer used and the title "TRACK METER" is gone). A full-width strip filled with the track's colour (`P.card` when there is no track or the track has no colour). On it, left to right:
   - a pill (`P.well`, fully rounded) holding the track number and name in bold at the name size (see Text size), truncated with "…" and a tooltip; inside the pill at its right end the **Lock** control, now an icon (a padlock, open when off, closed when on) on a round plate: `P.btn` when off, `P.btn_on` with the icon in `Theme.label_on(P.btn_on)` when on. Hidden when there is no track.
   - the clip count button (unchanged behaviour and colours).
   - the options gear, and when the window is floating a close ×, each drawn on a `P.well` plate so that their contrast never depends on the track colour.
   The bar's height follows the name size. Empty areas of the bar drag a floating window.
2. **Show row.** The three buttons only; the word "Show" is removed at every width. Short labels when narrow, as before.
3. **Status line**, **Balance**: unchanged.
4. **Meters.** The left dB gutter (with its "dB", "MAX", "3 S", "TGT" row labels) is removed. One group per shown point, in signal order; a group caption only when more than one group is shown. Each group has two pairs, PEAK and RMS. A pair is, top to bottom:
   - its head, "PEAK" or "RMS";
   - two readout boxes side by side (`P.well`, `L.rounding`), each with a small label over a bold value: "MAX" and "3 S" (the rolling window in seconds). A box whose value is at or above 0 dB is filled `P.red` with text in `Theme.label_on(P.red)` and shows the "+" value. Each box is its own click target: MAX resets that column's Max hold; the rolling box restarts that column's rolling window. Hover face `P.hover`.
   - the L and R bars, with the **dB scale numbers centred across the pair** on each tick line, written "-0-", "-6-", "-12-" … in bold `font_sizes.default`. A number is drawn in `P.text` where no bar is behind it and in `P.well` where the pair's level covers it. A number is skipped when it does not fit the pair's width or would touch the target box. Tick lines stay.
   - L / R captions (hidden when narrow, as before).
5. **Target box** (replaces the "TGT" readout row and the small value plate). While a pair's target is on: the target line spans the pair (`P.accent`, 2 px as today) and a box sits centred on it, as wide as the pair less `L.xs` each side, fill `P.panel` at 75% opacity (named constant `TARGET_BOX_ALPHA`, so the bar shows through as in the old meter), border `P.accent`, split in two halves by a `P.accent` line. Left half: label "MAX" over the distance of the Max hold from the target; right half: "3 S" over the distance of the rolling hold. **Distance is target minus hold**: "+3.2" means the level is 3.2 dB under the target (add 3.2 dB), "-1.6" means 1.6 dB over; "0.0" on target; "–" for silence. Text in `P.text`, labels `font_sizes.small`, values bold at the target size (see Text size). If the two halves do not fit at the smallest size, the labels are dropped; if the values still do not fit, only the line is drawn. While the target is hovered or dragged, the target's own level ("-18.0") shows in the existing small plate at the pair's edge. Gestures on the pair are unchanged.

**Text size.** New setting `text_size` (1 Normal, 2 Large, 3 Extra large; default Normal; saved like the other settings). In the options menu, after "Stereo balance": a "Text size" heading with three radio items "Normal", "Large", "Extra large". It scales three things by a named factor table in the script (`TEXT_SCALE = { 1, 1.5, 2 }`): the track name (base `font_sizes.header`), the readout box values (base `font_sizes.large`) and the target box values (base `font_sizes.medium`). Readout and target values step down (scaled size → base → `font_sizes.default` → `font_sizes.small`) until they fit their box, so with three groups in a narrow docker they are smaller than asked. Buttons, labels, captions and scale numbers do not scale.

**Strip mode (wide and short).** The top bar is the first row of the left column; no "Show" word; readouts stay beside the bars as boxes; scale numbers thin out as the tick labels did; the target box is not drawn (line only). Not tuned further.

**Wireframe, one level shown, about 350 px:**

```
┌────────────────────────────────────────────┐
│▓ ( 3 · Piano                  (🔓) ) [0 clips] (⚙) ▓│  strip in the track colour
│ [Input] [Pre-fader] [■Post-fader■]         │
│ (status line)                              │
│        STEREO BALANCE · POST-FADER         │
│  L ─────────────┼──◆────────── R           │
│        PEAK                  RMS           │
│  ┌ MAX ──┐┌ 3 S ──┐   ┌ MAX ──┐┌ 3 S ──┐   │
│  │ -8.4  ││ -9.1  │   │ -16.2 ││ -17.0 │   │
│  └───────┘└───────┘   └───────┘└───────┘   │
│  ┌──────┐ ┌──────┐    ┌──────┐ ┌──────┐    │
│  │     -0-       │    │     -0-       │    │
│  │     -6-       │    │     -6-       │    │
│  ╔═ MAX ═╦═ 3 S ═╗    │    -12-       │    │
│  ║ -1.6  ║ -0.9  ║    ╔═ MAX ═╦═ 3 S ═╗    │  target box on the target line
│  ╚═══════╩═══════╝    ║ -1.8  ║ -1.0  ║    │
│  │█████-18-██████│    ╚═══════╩═══════╝    │
│  │█████-24-██████│    │█████-24-██████│    │
│  └──────┘ └──────┘    └──────┘ └──────┘    │
│     L        R           L        R        │
└────────────────────────────────────────────┘
```

**Copy changes.** Removed: "TRACK METER", "Show", "dB" / "TGT" gutter labels, the TGT-row tooltip. Lock tooltips unchanged (the icon has no text label). New: "Text size" · "Normal" · "Large" · "Extra large" · MAX box tooltip "Highest level since the last reset. Click to reset." · rolling box tooltip "Highest level in the last <n> seconds. Click to restart." · target box tooltip "How far Max and the last <n> seconds are from the target. + is under, - is over." Shortcuts tab: "Click MAX : Reset that column's Max." · "Click 3 S : Restart that column's rolling window." · "MAX = highest since reset. 3 S = highest in the rolling window. The target box shows how far each is from the target."

**Rules touched.** LG4: about 260 px and the strip still work; the name truncates, Lock, clip count and gear never do. MT1: the Lock plate and the gear are `L.icon_target`; each readout box is one click target. CL1/HC1: nothing drawn straight on the track colour except the pill and plates. IA3: the name is now the largest text. Earlier designer's calls replaced by this amendment: "To target shows one figure per column" and "One click target per readout column".

## State inventory

| Region | State | What the user sees | Rule |
|---|---|---|---|
| Meters | empty: no track selected | bars and readouts replaced by "Select a track to meter it." centred in the meter area; Show buttons stay usable | ST6 |
| Meters | empty: point not available on the master | that group's frame with "The master track has no input level." or "The master track has no pre-fader level."; other groups draw normally | ST6 |
| Meters | empty: only unavailable points shown on the master | each group's text as above, plus the status line "Master track: turn on Post-fader to meter it." | ST6 |
| Meters | silence | bars empty, readouts `-inf` | ST4 |
| Meters | working: sends moving to a new track | bars at silence for the debounce moment; no spinner (well under 1 s) | ST3 |
| Meters | error: a hidden track could not be added | "Could not add the hidden metering track. Close the meter and open it again." in the meter area | ST7 |
| Meters | clip | bar segment above 0 dB and the readout in the clip colour, readout shows a "+" value, clip count rises | CL2 |
| Show row | disabled with reason: master selected | Input and Pre-fader disabled; the reason stands in the status line, so it is visible with tooltips off | EP2 |
| Show row | last lit button clicked | nothing changes; status line "At least one level stays on." | ST2 |
| Status line | standing note: instrument track with Input shown | "Instrument track: Input meters audio only, MIDI is not shown." | ST4 |
| Status line | standing note: armed track, monitoring off, Input shown (only if the real-REAPER check shows the tap is silent there) | "Turn on record monitoring to meter live input." | ST4 |
| Status line | nothing to say | empty, height kept so nothing below moves | EP5 |
| Track row | overflow / long names | name truncated with "…", full name in the tooltip; Lock and clip count never truncate | LG4 |
| Track row | locked track deleted | Lock turns off, the meter follows the selection again; status line "Locked track was removed." | ST7 |
| Whole window | missing dependency | ReaImGui missing: the existing message box at start. No SWS or js_ReaScriptAPI needed | HI7 |
| Whole window | Fancy Dark / Match Theme | every colour comes from the palette; bar, hold, target and clip colours measured against the meter track colour in both modes | CL4 |

## Interaction spec

| Control | Gestures (HC2, HC3, context menu) | Default | Units / format / precision (RC2, CN6) | Clamp / scale (EP3) | Undo label (UC1) | Destructive policy (HC4) |
|---|---|---|---|---|---|---|
| Show: Input / Pre-fader / Post-fader | click toggles; keys 1 / 2 / 3. HC2/HC3 n/a: discrete | Post-fader on, others off | n/a | at least one on | none: no project edit by the user | not destructive (holds of a hidden point clear) |
| Lock | click toggles; key L. n/a: discrete | off | n/a | n/a | none | not destructive |
| Clip count | click opens or closes Recent Clips. n/a: discrete | closed | "0 clips", "1 clip", "12 clips" | n/a | none | n/a |
| Options gear | click opens the menu; right-click on the meter area opens the same menu | n/a | n/a | n/a | none | n/a |
| Scale (menu) | click; key M. n/a: discrete | Linear | n/a | n/a | none | n/a |
| Peak target / RMS target on-off (menu) | click. n/a: discrete | off | level shown beside it, "-10.0 dB" | n/a | none | n/a |
| Target level, on a PEAK or RMS pair | drag up/down sets that target on every shown group (a click on a pair whose target is off turns it on at that level); Ctrl/Cmd-drag fine; double-click resets to the default; Ctrl/Cmd-click released without dragging opens text entry; right-click opens the options menu | Peak −10.0 dB, RMS −18.0 dB (the script's `DEFAULTS` table, AR1 pattern) | dB, one decimal; coarse steps of 0.5 dB, fine 0.1 dB | clamped to the meter's range, linear in dB | none: script setting, no undo point | not destructive |
| Readout block of a column | click resets that column's Max hold and restarts the rolling window | n/a | dB, one decimal, `-inf` for silence, "+" above 0 | n/a | none | measurement data, no confirm |
| Stereo balance (menu) | click; key B. n/a: discrete | shown | "Centred", "Left by 0.4 dB", "Right by 0.4 dB" | n/a | none | n/a |
| Theme (menu) | pick from the list. n/a: discrete | the suite-wide theme mode | "Fancy" / "Match Theme" | n/a | none | n/a |
| Reset holds / Clear clips and holds (menu) | click; keys R / C | n/a | n/a | n/a | none | no confirm, status message; see Open questions |
| Close (× in the header, floating only) | click; Esc when floating | n/a | n/a | n/a | none | removes the sends; the hidden tracks stay |

Keyboard map: Esc closes the open menu first, then the window, and the window only when it is floating (HC5, through `Shortcut()`). Space and its modifier chords are forwarded to the user's REAPER transport binding while the window is focused and no text entry or menu is open (HC6). Plain keys 1, 2, 3, L, B, M, R, C act only with no modifier held and do not repeat (EP6). All of them, the target gestures and the readout click are listed in Meter Settings › Shortcuts (HP1, CN5). Shift and Alt are never used.

## Copy deck

| Where | String |
|---|---|
| labels | "TRACK METER" (header title) · "Show" · "Input" · "Pre-fader" · "Post-fader" (narrow: "In" · "Pre" · "Post") · "Lock" · "0 clips" / "1 clip" / "12 clips" · group captions "INPUT" / "PRE-FADER" / "POST-FADER" · column heads "PEAK" / "RMS" (narrow: "PK" / "RMS") · gutter "dB" / "MAX" / "3 S" (the rolling window in seconds) / "TGT" · "STEREO BALANCE · POST-FADER" (narrow: "BALANCE · POST") · "L" / "R" · master track name "MASTER" |
| menu | "Linear scale" · "Mixer's Curve" · "Peak target" · "RMS target" · "Stereo balance" · "Reset holds" · "Clear clips and holds" · theme mode selector (library widget, its own label) · "Settings…" |
| tooltips | Input: "Level before the track's FX. (1)" · Pre-fader: "Level after the FX, before the fader. (2)" · Post-fader: "Level after the fader and pan, as it leaves the track. (3)" · Lock off: "Keep metering this track when the selection changes. (L)" · Lock on: "Follow the selected track again. (L)" · clip count: "Clips at <point> since the last clear. Click for the list." · gear: "Meter options" · readout block: "Highest level since the last reset, and highest in the last <n> seconds. Click to reset." · TGT row: "How far the last <n> seconds are from the target." · meter pair: "Drag to set the target. <Cmd or Ctrl>-drag for fine steps, double-click to reset." · close: "Close (Esc). The hidden Fancy Meter tracks stay in the project." / docked: "Close. The hidden Fancy Meter tracks stay in the project." |
| empty / error / confirm | "Select a track to meter it." · "The master track has no input level." · "The master track has no pre-fader level." · "Could not add the hidden metering track. Close the meter and open it again." · no confirm dialogs |
| status messages | "At least one level stays on." · "Master track: only Post-fader is available." · "Master track: turn on Post-fader to meter it." · "Instrument track: Input meters audio only, MIDI is not shown." · "Turn on record monitoring to meter live input." · "Holds reset." · "Clips and holds cleared." · "Clip count cleared: now watching <point>." · "Locked track was removed." |
| undo labels | none: the script adds no undo points |
| Settings changes | Level Meters: heading "Meter Range", sliders "Min dB" and "Max dB" · under Smoothing: "RMS is measured by REAPER; its window follows REAPER's own meter setting." · Shortcuts: "1 / 2 / 3 : Show or hide Input / Pre-fader / Post-fader." · "Drag on a meter : Set the target. Cmd/Ctrl-drag for fine steps, double-click to reset, Cmd/Ctrl-click to type." · "Click the readouts : Reset Max and the rolling window for that column." · "Right-click the meters, or the gear : Options." · "Esc : Close the window when it is floating." · "MAX = highest since reset. 3 S = highest in the rolling window. TGT = distance to the target." |

## Theme mapping

`P` is `Theme.get_palette()`, `L` is `Theme.layout`.

| Element | `Theme.*` helper | Tokens (keys only) |
|---|---|---|
| Window shell | `Theme.push` / `Theme.pop`, `Theme.create_fonts`, `Theme.attach_fonts`, `Theme.push_font` | window label stays "Track Meters" (it is the saved-layout key) |
| Header | `Theme.header` with title "TRACK METER", `fonts`, `show_close` when floating, `close_tooltip`, `right_widgets` | `L.row_h` |
| Options gear | `Theme.icon_btn` with `Theme.icons.gear` | `L.icon_target` |
| Options menu | `reaper.ImGui_BeginPopup` + `reaper.ImGui_MenuItem` under `Theme.push` | `P.panel`, `P.hover`, `P.select` |
| Track colour chip | draw list rect | `L.lg` size, `L.rounding`; track colour, `P.outline` frame |
| Track name | text, clipped; `Theme.tooltip` for the full name | `P.text`, `font_sizes.default` |
| Lock, Show buttons | `Theme.toggle_button` | default button preset, `P.btn`, `P.btn_on`, `P.on_text` |
| Clip count | `Theme.toggle_button` (lit when the count is above 0) with `active_bg` | `P.red`; label colour from `Theme.label_on` |
| Status line | text | `P.text_dim`, `font_sizes.small` |
| Group captions, column heads, gutter labels, tick labels | draw list text | `P.text_dim`, `font_sizes.small` |
| Readouts | draw list text over an `InvisibleButton`; hover face | `P.text`; bold; `font_sizes.large`, stepping to `default` then `small` by column width; hover `P.hover`; clip `P.red` |
| Meter track (bar background) | draw list rect | `P.well`, `L.rounding` |
| Bar fill: normal / caution (1 dB over the target, or above −6 dB with no target) / 3 dB over the target / 0 dB and above | draw list rect | `P.green` / `P.yellow` / `P.orange` / `P.red` |
| Rolling-hold line on each bar | draw list line | `P.text` |
| Tick lines | draw list line | `P.sep` |
| Target line, marker and value plate | draw list; `InvisibleButton` over the pair, `reaper.ImGui_SetMouseCursor` | `P.accent`; plate `P.panel`, text `P.text`, `font_sizes.small` |
| Balance strip | existing drawing, recoloured | `P.well`, `P.sep`, `P.text_dim`, marker `P.accent` |
| Empty and error text | text, centred with `Theme.hcenter` | `P.text_dim` |
| Gaps | n/a | inside a pair `L.xs`; PEAK to RMS `L.md`; between groups `L.lg`; between regions `L.md` |
| Tooltips | `Theme.tooltip`, gated by `HoveredFlags_ForTooltip` | `L.tooltip_wrap` |
| Theme mode, in the options menu | `Theme.settings_widget` (if it cannot draw inside a popup, two menu items calling `Theme.set_mode`) | n/a |

## Library proposals

- `Theme.layout.win_meter = { w = 360, h = 720 }` and `Theme.layout.win_meter_min = { w = 240, h = 140 }`: first-use size and minimum size of a tall instrument window. Why no token fits: the layout table has modal sizes only. Beneficiaries: this script and later metering scripts.
- `Theme.icons.lock(dl, cx, cy, hs, col, open)` (Amendment A): a padlock icon, open or closed. Why no helper fits: the icon set has none. Not added with this change; the padlock is drawn in the script for now, from palette colours and `L` tokens.
- No canvas keys are proposed for the meter colours: the bars use the semantic `green`, `yellow`, `orange` and `red`. If the contrast check at build time (HC1, both theme modes) fails for one of them on `well`, fitted meter keys in the canvas palette become a proposal then, through the review skill's Tier C flow.

## Acceptance criteria

Glanceable instrument: every rule applies except EF3.

- **ST1** Track number, name and colour, Lock state, the lit Show buttons and each group's caption are visible at rest. **ST2** Every click and key answers at once; actions with no visible effect post a status-line message. **ST3** n/a: no work over 1 s; sends move after a short debounce held in a named constant. **ST4** RMS is measured, never derived from the peak; every group names its point; balance and clip count name the watched point; the master and instrument notes say what is not metered. **ST5** The close tooltip says the hidden Fancy Meter tracks stay in the project. **ST6** No track, and points missing on the master, show text that names the next step. **ST7** A hidden track that cannot be added, and a removed locked track, are reported in the window in plain words.
- **UC1** The script adds no undo points, ever. **UC2** as HC5. **UC3** On a project change count the script finds its hidden tracks again, removes duplicates and puts their settings back; nothing else is cached from the project. **UC4** The selection is never changed. **UC5** Double-click resets a target to its default.
- **EP1** n/a: nothing of the user's is deleted; see Open questions for the C key. **EP2** Input and Pre-fader disabled on the master, reason in the status line. **EP3** Target drag clamped to the meter range, linear in dB. **EP4** The locked track and the hidden tracks are held by GUID and validated before use. **EP5** Show buttons, Lock, clip count and the status line never move or hide because of state; only width hides things. **EP6** Plain keys only without modifiers, no repeat, routed through `Shortcut()`.
- **CN1** Header, toggles, gear, tooltips and the theme mode selector are library helpers. **CN2** No hex colours, no `CreateFont`, no numeric layout literals in the main window code; the two windows that are not redesigned keep theirs for now. **CN3** Every token and palette key named here exists. **CN4** One name per point everywhere: Input, Pre-fader, Post-fader. **CN5** The Shortcuts tab matches the handlers. **CN6** dB with one decimal and `-inf`, right-click menu, Ctrl/Cmd-drag fine, no Alt or Shift.
- **RC1** The gear has a tooltip and is listed in the Shortcuts tab; MAX / 3 S / TGT are explained there too. **RC2** dB shown in the gutter; no API terms in any string.
- **HP1** Every key and gesture is listed in Meter Settings › Shortcuts.
- **EF1** Double-click reset, Ctrl/Cmd-drag fine and a right-click menu on the meters; no wheel adjust. **EF2** as HC6.
- **IA1** Tiers as in the table. **IA2** Options menu, then Settings: two levels. **IA3** The watched point's group is the primary display; three type sizes on the meter face, four with the header, two weights. **IA4** The settings that stop doing anything are removed (list in Feature inventory).
- **LG1** Gaps between groups are at least twice the gaps inside them. **LG2** Text on the button rows is baseline-aligned with `Theme.align`. **LG3** Buttons take their width from their labels. **LG4** Works at about 260 px wide and as a 1200×150 strip as wireframed; a minimum size is set.
- **MT1** Show buttons, Lock and clip count have the default button height; the gear is `L.icon_target`; each readout block is one click target. **MT2** Readout blocks and meter pairs have an `InvisibleButton`, hover and active states, a mouse cursor for the target drag and a tooltip.
- **CL1** as HC1. **CL2** Clip shows as colour plus a "+" value plus the count; the target is a line with a marker and a number; lit buttons differ by face and label colour. **CL3** Red is used for 0 dB and above only; over the target is yellow, then orange. **CL4** Checked in Fancy Dark and in Match Theme.
- **DV1** Ticks at 0, −6, −12, −18, −24, −36, −48, −60 dB within the range, "dB" in the gutter, a separate hold line, smoothing by time.
- **HI1** `End` only inside `if visible`. **HI2** Main window sized with `Cond_FirstUseEver`; the window label does not change. **HI3** The toolbar button shows the script running (`Utils.init_toolbar_toggle`). **HI4** Settings save when they change, not every frame and not only at exit. **HI5** No track enumeration per frame; the stray check runs on a project change count, rate-limited. **HI6** Buttons with changing labels use `###` ids. **HI7** n/a: only ReaImGui is needed and its absence is reported at start.
- **AR4** With one group shown the readouts use the large size; at the minimum width with three groups they are still the small text size and whole dB; Scale and targets on/off are off the glance surface.
- **HC1** Text 4.5:1; bars, hold line, target line and lit buttons 3:1 on their surface, measured in both modes. **HC2** Target drag: Ctrl/Cmd-drag fine, no wheel. **HC3** Target: double-click reset, Ctrl/Cmd-click to type, right-click menu; no undo point because nothing in the project changes. **HC4** No destructive action on project data; see Open questions for the C key. **HC5** Esc: menu, then the window when floating. **HC6** Space forwarded; no conflict.
- **RB1–RB19** apply as written; in particular RB2 (fonts from the library), RB3 and RB4 (no removed names, no integer colour indexes), RB6 (`Shortcut()`), RB11 (`IsWindowDocked` cached after `Begin`), RB12, RB15 (tooltips through the library), RB17.

**Checks in real REAPER before the work is reported done** (the user prepares the project state; nothing is clicked in their arrange view):

1. Test tone numbers at the three points match the spike figures above, peak and RMS.
2. Folder parent: Input includes the children.
3. Another track soloed, plain and in place: the meter reads what REAPER's own meter reads.
4. Armed track with live input, monitoring on and off.
5. Selection changes during playback: no click or dropout (the user listens).
6. Close the script, then undo and redo a few steps: at most one hidden track per point exists, and a send that an undo brings back is harmless (silent) and is removed when the meter next starts. Save with the meter open, reopen the project, start the meter: the saved hidden tracks are used again, none is added.
7. Master selected: what its RMS reads under the user's master meter mode.
8. Project whose last track is an open folder; select-all then a fader move; switching project tabs.
9. Project stays unmarked and the undo history gains no entry from opening, switching views, changing the selection or closing.

## Open questions / assumptions

- **Three Show buttons instead of two three-way switches** (designer's call). Same seven combinations, one row, nothing greyed out. If the two switches are preferred, the Show row becomes two rows and the Output switch is disabled with a reason while only Input is shown.
- **Main-window colour pickers are removed** (designer's call, follows from putting the window on the shared theme). Meter colours come from the theme mode; the normal level turns from blue to the theme's green.
- **"To target" shows one figure per column** (designer's call): the distance of the rolling value from the target. Today the marker shows two (Max and rolling). The Max distance is dropped from the face.
- **One click target per readout column** (designer's call): it resets Max and restarts the rolling window together. Today they are two small boxes.
- **Bar colours over the target use orange, not red** (designer's call): today a bar turns red 3 dB over the target; red is kept for 0 dB and above.
- **One dB range for PEAK and RMS** (designer's call): one gutter cannot label two different ranges, so the separate RMS range setting goes.
- **Meter Settings and Recent Clips keep their present look** (designer's call, from "the Settings window stays as it is for now"): they will not follow the theme mode until their own redesign, so the theme selector sits in the main window's options menu.
- **Checks 5, 6 and 9 are a stop-and-report gate** (designer's call), see Metering engine.
- **HC4, C key and "Clear clips and holds":** they discard the clip log without a confirm and cannot be undone. Proposed deviation: it is a measurement log that playing again re-creates, the action is as today, and a status message is posted. Approved with this doc.
- **Assumption, master RMS:** REAPER reports loudness for the master in whatever mode the master meter is set to. If the check in real REAPER shows it is not RMS, the master's column head names what is shown.
- **Assumption, armed tracks:** whether Input reads live input with monitoring off is not tested yet; the status note in the State inventory is added only if it does not.
- **Known costs:** while the meter is open, the selected track shows up to three extra sends in its routing. The hidden tracks (one per point that was ever shown, three at most) stay in the project, are saved with it and are listed in the Track Manager. An undo may take a hidden track away or bring back a send that was removed on close; the meter puts both right when it is running, and neither is audible.
- **Sends are removed on close, tracks are not** (designer's call within the user's direction to keep the tracks): a send left behind would keep the hidden track processing audio while the meter is closed.
- **Not verified:** the contrast of `green`, `yellow` and `red` on `well` in Match Theme (the lint tool's contrast probe could not run).
- HC6 conflicts: None.
