# Fancy Pitch Correct: automated QA in real REAPER (design)

Date: 2026-11-29. Status: **Approved by the user, 2026-11-29.** Reviewed once by a fresh reader; its questions are answered in sections 9 and 10.
Target: `Pitch/Fancy_Pitch Correct.lua` (v2.42.0, 20,534 lines), tested in REAPER 7.86 on macOS.

## 1. Intent

Features and UX are in a good place. The next phase is heavy QA: find the bugs that are left before release, without
the user having to sit at the keyboard. The assistant must be able to start a test run, wait for it, read the results
and report (and, if the user chooses, fix) on its own.

## 2. Goals, non-goals, anti-goals

**Goals**

- Every test runs in **real REAPER**, against the real script, on real audio.
- A run needs no person: started, watched, read and reported by the assistant.
- Results are facts read back from REAPER (envelope points, saved take data, undo history, stored settings,
  rendered audio), not judgments from screenshots alone.
- Every run starts from the same saved project, so a failure can be repeated.
- Every approved design doc for the script (`docs/design/pitch-correct*.md`, 25 files) is mapped to test cases, or
  listed as "not automated" with the reason.

**Non-goals**

- Windows and Linux, other REAPER versions, other ReaImGui versions: not covered. Said in every report.
- Judging how the correction *sounds* (artifacts, naturalness). The run produces before/after audio files for the
  user to listen to; numbers only prove pitch.
- New features or UX changes. QA finds and fixes defects only.
- A second REAPER install. The user's own install is used (decided 2026-11-29).

**Anti-goals** (would make this a failure even if it "works")

- A fake REAPER, fake ReaImGui or a copy of the detector in another language (AGENTS.md Working Rule 1).
- Any test that can touch the user's own project, or that leaves their settings changed.
- Test code that changes how the shipped script behaves for users.
- Green results that come from loosening a test instead of fixing the script.

## 3. Where things stand today

- `docs/superpowers/tests/pitch_correct_spec.lua` (about 530 tests) and `theme_spec.lua` (52 tests) run outside
  REAPER against a stubbed `reaper` table. **Both fail on main at `2c3f255`: 5 failures each** (run with Lua 5.5.1;
  the script targets 5.4). Not triaged yet: stale tests or real regressions.
- The script already has a test switch: when the global `FANCY_PITCH_TEST` is set, the file returns its internals
  (`K`, `state`, `DEFAULTS`, …) instead of running `main()`.
- Real-REAPER tools today: the REAPER MCP bridge and the `reaper-screenshot` scripts (`capture.sh`, `click.sh`,
  `key.sh`, `sweep.sh`, `action-id.sh`). Known limits are recorded in the assistant's memory note
  "reaper-real-testing-limits": the bridge cannot read a take envelope, `key.sh` sends no letter keys, a dock
  splitter cannot be dragged, media reads as offline while REAPER is in the background (`offlineinact=1`).
- The script works on the **active** project tab and stores: analysis per take (`P_EXT:fancy_pitch_data`), the
  correction as the take's Pitch envelope, global settings in ExtState section `FancyScripts` (Theme Mode, saved
  defaults `K.SYS_DEFAULT_EXT…`, edit mode, panel open/width keys), a cache folder `Scripts/_fancy_pitch_cache`, and
  a preview tone on the Monitoring FX chain.

## 4. Approaches considered

| | Approach | Trade-off |
|---|---|---|
| A | Pixel-only: clicks and screenshots with today's tools | No new code, but slow, needs the mouse, cannot read take envelopes, results are judged by eye. Not thorough. |
| **B** | **In-REAPER runner, plus a short real-input pass** | Needs a small QA hook in the script and a dev-only runner. Fast, repeatable, reads REAPER's real state. |
| C | More tests against the stub | Fast, but it is the fake: it cannot find what real REAPER does differently. Kept as the baseline only. |

**Picked: B** (the user, 2026-11-29: "definitely the Reaper runner"). The user also decided against a separate QA
REAPER install; the tests run in their current install with the safeguards in section 7.

## 5. Design

### 5.1 The pieces

All test code lives under `docs/superpowers/tests/qa/` (`.reapack-index.conf` ignores `docs`, so none of it ships).

| Piece | What it is |
|---|---|
| QA hook | A few lines at the tail of `Fancy_Pitch Correct.lua`, next to the `FANCY_PITCH_TEST` block. When the global `FANCY_PITCH_QA` is a table, the script puts its internals table into it and then runs `main()` as normal. No effect when the global is unset. Adds no new chunk-level `local` (the file was near Lua's 200-local limit on 2026-11-23); anything new goes on `K`. |
| Runner | `qa/pitch_correct_qa_runner.lua`, registered once as a REAPER action from the dev path. It sets `FANCY_PITCH_QA`, `dofile`s the real script (so the real window runs live in the same Lua state), then runs test cases from its own `reaper.defer` loop. Each case is a coroutine that can wait frames or wait for a condition (an analysis finishing) with a timeout. |
| Suites | `qa/suites/*.lua`: the cases, grouped by layer (5.3). |
| Fixture generator | `qa/gen_fixtures.lua`: pure Lua, writes WAV files with a known pitch (5.2). |
| Request / results | The assistant writes `qa/out/request.json` (which suites, seed). The runner writes `qa/out/<run-id>/results.json`, a heartbeat file updated every second, and a `done` file. `qa/out/` is git-ignored. |

The runner calls **the same functions the UI handlers call**, then reads the outcome from REAPER itself:
`GetEnvelopeStateChunk` on the take's Pitch envelope, `P_EXT:fancy_pitch_data`, `Undo_CanUndo2` / `Undo_CanRedo2`,
`GetProjectStateChangeCount`, ExtState. The script's own `K.envelope_check` is used as one check, never the only one.

Every case also fails if the script reported an error: the runner wraps `reaper.ShowConsoleMsg` for the run to catch
"Fancy Pitch Correct Error:" lines with their traceback, and checks `state.fatal`.

### 5.2 Test material

- **Synthetic WAVs with a known pitch** (generated, deterministic, small): steady notes across the vocal ranges,
  slow and fast glides, vibrato at several rates and depths, octave jumps, notes a few cents off the scale, silence
  and noise between notes, very quiet and clipped audio, 44.1 / 48 / 96 kHz, mono and stereo, 16 and 24 bit. Sine
  alone is too easy for a pitch detector, so most use a harmonic, voice-like wave.
- **Real vocals from the user** (section 8), kept in `~/.fancy-scripts-fixtures/qa-vocals/`, never committed.
- **The QA project** is built by the runner from those files and saved under `~/.fancy-scripts-fixtures/qa-project/`.
  The user does not build it. It holds one track of synthetic material, one track per vocal, and an "edge cases"
  track (5.3, layer 5).

### 5.3 Layers

| # | Layer | What it proves | Needs the mouse |
|---|---|---|---|
| 0 | **Baseline** | `luacheck .` clean; both existing specs green. The 10 failures are triaged first: each is either a script bug (reported as a finding, not fixed; the test stays red and is listed) or a stale test (the test is updated, with the reason written down). Run on Lua 5.4. | No |
| 1 | **Model tests in real REAPER** | Each user action does what its design doc says to REAPER's real state: analyze / re-analyze / cancel, batch analyze, note edits (move, split, join, delete, Tighten, Slide In, tolerance, pitch points), modes, key / scale / user scale, Find Range and Key, reset / clear / clear track / clear all / remove, apply to other items, saved defaults, bypass and show envelope, rename. For each: envelope written, data saved, one undo point with the right label, undo and redo restore everything, the window follows a project change made outside the script. | No |
| 2 | **Audio truth** | (a) The detector reads the synthetic files within a few cents of the known pitch, with note edges in the right place. (b) After correction, the item's audio (read with the envelope active, and one real render per run to confirm the two agree) sits on the target pitch. Catches wrong sign, time offsets, wrong handling of item offset and play rate. | No |
| 3 | **Random sequences** | Seeded random runs of layer-1 actions (hundreds of steps), checking after every step: no script error, envelope matches the model, undo count as expected, data survives save and reload. A failure prints its seed and step list so it can be replayed. | No |
| 4 | **Real-input pass** | What only a real mouse and keyboard prove: note drag, Ctrl/Cmd-drag fine adjust and Cmd+wheel (HC2), double-click reset and Cmd-click text entry (HC3), right-click menus, confirm modals and Esc order (HC4, HC5), Space forwarding (HC6), shortcuts, hover tooltips, floating and docked, Fancy Dark and Match Theme. Clicks aim at positions the runner writes to a layout file, not at pixels guessed from a picture; each result is checked by the runner's state readout **and** a screenshot. Follows the Real REAPER Testing Protocol. | **Yes** |
| 5 | **Edge cases and load** | Items with a start offset, play rate other than 1, reversed, looped, several takes, a MIDI take, an empty item, offline media; an item moved, split, glued or deleted while open; a track deleted; project tab switched; project saved, closed and reopened; unreadable saved data; a 10-minute file; 50 items in one batch; a batch interrupted by closing the window. Records analysis time and frame time so a slowdown shows up between runs. | No |

### 5.4 A run, end to end

1. The assistant runs layer 0 from the shell.
2. It writes `request.json`, brings REAPER to the front, and starts the runner action through the bridge.
3. The runner checks its guards (section 7), snapshots settings, opens the QA project, runs the suites, restores
   settings, writes results.
4. The assistant waits on the `done` file. A heartbeat that stops for 60 s means a hang or a blocking error window:
   capture it, sweep it per the testing protocol, record it as a failure, restart from the next suite. If REAPER
   itself is frozen or gone, the assistant force-quits and relaunches it (section 9.3), records a severity 4
   finding with the case that was running, and carries on from the next suite.
5. Layer 4 runs last, only inside the time window the user gave.
6. The assistant writes a report to `docs/superpowers/tests/qa/reports/<date>.md`: per layer pass/fail counts, each
   finding with severity (4 = data loss or crash, 3 = wrong result, 2 = wrong but recoverable, 1 = cosmetic), exact
   steps, seed, screenshot, and the list of what was not checked.

### 5.5 Done means

- Every layer has been built and has run to the end twice in a row from a fresh QA project, with the same
  results both times (a test that passes once and fails once is itself a finding).
- Every failure is in the report and in Backlog, with severity, steps and evidence.
- The design-doc map is complete (every doc covered or listed as not automated).
- The user has listened to the before/after files the run produced.

## 6. Order of work

1. Layer 0 triage.
2. QA hook + runner skeleton + one smoke case passing in real REAPER (proves the whole loop before more is built).
3. Fixture generator and QA project builder.
4. Layer 1 suites, in the order of the design docs.
5. Layer 2, then 3, then 5.
6. Layer 4.
7. Full run, report and Backlog tasks. Fixing waits for the user's decision on the findings.

## 7. Safeguards in the user's install

- **Only tab.** The runner refuses to start unless the QA project is the only open project tab (section 9.3).
- **Project guard.** The runner refuses to act unless the active project's file is inside
  `~/.fancy-scripts-fixtures/qa-project/` and carries a QA marker. It checks again before every case, so a tab switch
  stops the run instead of writing to another project.
- **Settings.** Before a run, every key in the `FancyScripts` ExtState section is copied to a file; after the run
  (or at the next runner start, if the run died) they are put back exactly. Theme Mode is shared with the user's
  other scripts and is included.
- **Offline media.** The run needs REAPER in front, or `offlineinact` off. The runner checks that a source reports
  a real sample rate before starting and stops with a clear message if not.
- **Leftovers named, not hidden.** Cache files, QA project backups, a recent-projects entry. The preview tone is
  checked gone at the end of every run.
- **No concurrent use.** The script follows the active tab, so the user cannot work in REAPER during a run.
- **AGENTS.md rule 2 holds.** A failed or declined permission prompt stops the run and the user is told.

## 8. What the user provides

1. **Real vocals:** 4 to 6 dry mono WAVs, 20 to 60 s each, varied (low and high voices, vibrato, fast runs, breathy),
   in `~/.fancy-scripts-fixtures/qa-vocals/`, with each one's key if known.
2. **No prompts mid-run:** an allowlist for the test scripts, `lua`, `luacheck`, `cliclick`, `osascript`,
   `screencapture` and the REAPER tools.
3. **A time window** with the Mac awake, unlocked and unused, for layer 4. Layers 1, 2, 3 and 5 need REAPER
   unused but not the mouse.
4. **Possibly one click:** loading the runner in Actions > Load ReaScript, if the assistant cannot register it itself.
5. **A listening pass** on the before/after files at the end (about 15 minutes).

## 9. Decided by the user (2026-11-29)

1. **Bugs are reported, not fixed.** A run changes nothing in `Fancy_Pitch Correct.lua` beyond the QA hook. Every
   finding is written up with steps and evidence; the user decides what gets fixed, and fixing is separate work.
2. **Tracking:** the report file, and each finding also becomes a Backlog task.
3. **A frozen or crashed REAPER:** the assistant may force-quit and relaunch REAPER during a run. The condition:
   the runner refuses to start unless the QA project is the only open project tab, so no unsaved work of the
   user's can be lost. The user closes their own projects before a run.
4. **Lua 5.4:** installed with Homebrew (`brew install lua@5.4`); layer 0 must be green on 5.4.

## 10. The assistant's calls (not yet agreed; correct any of them)

- Test code lives in `docs/superpowers/tests/qa/`; output in `qa/out/` (git-ignored); reports in `qa/reports/`.
- Synthetic WAVs are generated by a small Lua file. They are test material, not a substitute for REAPER; flagged
  here because Working Rule 1 asks before anything test-shaped is built.
- The script's own detector is the measuring tool for corrected audio, but only after layer 2(a) has proved it
  against known pitches, and pure tones are also checked by an independent zero-crossing count.
- Pass thresholds start at: detected pitch within 5 cents (median) of the known pitch on steady notes; corrected
  audio within 10 cents of target on the sustained part at Tighten 100%; note edges within 30 ms. They are
  calibrated on the first full run, then frozen and written into the suites.
- Wrapping `reaper.ShowConsoleMsg` during a run to catch script errors (the real function is still called).
- Severity scale 1 to 4 as in 5.4.
- **When the script and a design doc disagree** (found by the reviewer: of the 25 docs, 23 are Approved, 1 is a
  Draft and 3 mention being superseded, and the script has moved on since many of them): the newest of an Approved
  doc and the CHANGELOG is the expected behaviour. Drafts and superseded parts are not used. Where the script still
  differs, the finding is filed as a **disagreement for the user to rule on** and is never fixed automatically.
  Where no doc speaks, layer 1 pins what the script does today, and says so.
- **How far the shipped script may change for testing:** only assignments that put an existing function on `K`
  (many handlers are block-local inside two large `do ... end` blocks near the end of the file). No inline draw
  code is pulled out into new functions during QA: that is a refactor that could itself add bugs. An action that
  is only committed inside draw code (a drag, for example) is tested in layer 4 with the real mouse.
- **Layer 4 width:** one representative control of each kind per house rule (HC2 to HC6), every modal and every
  context menu opened once, each shortcut once, and one screenshot sweep of the main states in both theme modes
  and both floating and docked. Not every control in every combination. Estimated window: about one hour.

## 11. Left to the builder

- The exact contents of the internals table the hook exposes, and whether a few layout rectangles (top bar buttons)
  need recording for layer 4. Limit: the hook has no effect when the global is unset.
- How the runner is started unattended (bridge `run_action_by_name` with the id from `action-id.sh`; fallback
  `capture.sh --relaunch`), and how it is registered (`reaper.AddRemoveReaScript` from a one-off run, or the user's
  one click).
- How a case returns to a clean state (reopen the saved QA project, or undo back to a recorded point).
- How ImGui screen positions map to `cliclick` points on this display (calibrate with one known click).
- Which REAPER action renders an item for the layer 2 cross-check.
- Reading all keys of an ExtState section (there is no API to list them; `reaper-extstate.ini` can be read).

## 12. Known limits (will be stated in every report)

- Sound quality is not judged.
- A docked window cannot be resized by dragging REAPER's splitter, so narrow-dock layouts are checked only at the
  sizes the dock already has.
- The preview tone is checked as present and removed on the Monitoring FX chain, not as heard.
- macOS, REAPER 7.86, this machine's ReaImGui only.
