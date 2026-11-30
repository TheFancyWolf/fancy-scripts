# Fancy Pitch Correct: Automated QA Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a test runner that exercises `Pitch/Fancy_Pitch Correct.lua` inside real REAPER without a person, and produce a findings report.

**Architecture:** A dev-only runner script sets the global `FANCY_PITCH_QA`, `dofile`s the real script so its window runs live in the same Lua state, and drives test cases as coroutines from its own `reaper.defer` loop. Cases call the script's own action functions, then read the outcome from REAPER (take Pitch envelope, `P_EXT:fancy_pitch_data`, undo history, ExtState, audio). The assistant starts runs, waits on a heartbeat, and drives a short real-mouse pass with the `reaper-screenshot` scripts.

**Tech Stack:** Lua 5.4 (ReaScript, ReaImGui), `_lib/json.lua`, plain `lua@5.4` for the pure-Lua parts, shell + `cliclick` / `osascript` via `.agents/skills/reaper-screenshot/scripts/`, the REAPER MCP bridge, Backlog.md.

**Spec:** `docs/superpowers/specs/2026-11-29-pitch-correct-qa-automation-design.md` (approved 2026-11-29). Read it first; section numbers below refer to it.

## Global Constraints

- **Real REAPER only.** No fake REAPER, fake ReaImGui, or copy of the detector in another language (AGENTS.md Working Rule 1). The only code that runs outside REAPER is pure Lua with no `reaper` calls (harness scheduler, chunk parser, WAV writer).
- **Bugs are reported, not fixed** (spec 9.1). The only edits to `Pitch/Fancy_Pitch Correct.lua` are the QA hook of Task 2 and later one-line additions to the hook's table. A stale test may be updated with the reason written down; a test that is red because of a script bug stays red.
- **The hook has no effect when `FANCY_PITCH_QA` is unset**, adds no chunk-level `local`, and pulls no code out of draw functions (spec 10). No `@version` bump and no CHANGELOG entry: nothing changes for users.
- **A run never touches the user's project.** The runner starts only when one project tab is open, and acts only while the active project's file is inside `~/.fancy-scripts-fixtures/qa-project/` and carries the marker (spec 7).
- **Settings are put back.** Every key of ExtState section `FancyScripts` is snapshotted before a run and restored after it, or at the next runner start if the run died.
- **Force-quit of REAPER is allowed only during a QA run, and only because the runner checked the QA project is the only tab** (spec 9.3).
- **Real-REAPER steps follow** `.agents/skills/reaper-screenshot/references/testing-protocol.md` (sweep before and after every action) and the memory note `reaper-real-testing-limits`. Bring REAPER to the front before anything reads a source (`offlineinact=1`).
- **AGENTS.md code style** applies to the test code: every variable `local`, `reaper.X()` called directly (never aliased), nil guards, `luacheck .` clean.
- **Failed or declined permission prompt: stop and tell the user** (Working Rule 2).
- **No commits unless the user says so.** Each task ends with a checkpoint (lint + tests + what was seen in REAPER), not a commit. Never push.
- Platform: macOS, REAPER 7.86, this machine's ReaImGui. Stated in every report.
- Paths: test code in `docs/superpowers/tests/qa/`; output in `docs/superpowers/tests/qa/out/` (git-ignored); reports in `docs/superpowers/tests/qa/reports/`; vocals in `~/.fancy-scripts-fixtures/qa-vocals/`; QA project in `~/.fancy-scripts-fixtures/qa-project/`.
- Pass thresholds (starting values, frozen after the first full run): detected pitch within **5 cents** (median) on steady notes; corrected audio within **10 cents** of target on the sustained part at Tighten 100%; note edges within **30 ms**.
- Severity: 4 = data loss or crash, 3 = wrong result, 2 = wrong but recoverable, 1 = cosmetic.

## Review Focus

Conditions the spec implies that are most likely to bite, each pinned by a test in the task named:

1. **The runner is started while the user's own project is open or unsaved.** Expected: it refuses, says why, and changes nothing. → Task 4 (`guard_refuses_foreign_project`).
2. **A run dies midway (REAPER force-quit) with the user's settings changed.** Expected: the next runner start restores the snapshot before doing anything else. → Task 4 (`snapshot_restored_after_dead_run`).
3. **REAPER is in the background, so sources read as offline.** Expected: the run stops with one clear message, not hundreds of false failures. → Task 4 (`offline_media_stops_run`).
4. **A case never finishes (an analysis that stalls) or the script shows its fatal window.** Expected: the case is marked `timeout` or `error`, later cases are not all poisoned, and the run can be resumed after that case. → Task 1 (`timeout_marks_case_and_continues`) and Task 2 (`fatal_ends_run_with_resume_point`).
5. **The real vocals folder is empty or missing.** Expected: vocal cases report `skip` with the reason; synthetic cases still run. → Task 5 (`vocals_missing_are_skipped`).

---

## File Structure

| File | Responsibility |
|---|---|
| `Pitch/Fancy_Pitch Correct.lua` (tail, and one line in `loop()`) | QA hook only |
| `docs/superpowers/tests/qa/lib/harness.lua` | Pure Lua: case registry, coroutine scheduler, assertions, results table |
| `docs/superpowers/tests/qa/harness_spec.lua` | Plain-Lua tests of the harness |
| `docs/superpowers/tests/qa/pitch_correct_qa_runner.lua` | REAPER action: loads the script, guards, runs suites, writes results and heartbeat |
| `docs/superpowers/tests/qa/lib/probe.lua` | Reads REAPER's real state (envelope, take data, undo, ExtState, audio) |
| `docs/superpowers/tests/qa/probe_spec.lua` | Plain-Lua tests of the pure parts of the probe |
| `docs/superpowers/tests/qa/lib/project.lua` | Guards, QA project build and reopen |
| `docs/superpowers/tests/qa/gen_fixtures.lua` + `gen_fixtures_spec.lua` | Synthetic WAVs with a known pitch, and `truth.json` |
| `docs/superpowers/tests/qa/suites/*.lua` | The cases, one file per group (`90_terminal.lua`: cases that end the script, one per run) |
| `docs/superpowers/tests/qa/lib/layout.lua` | Layer 4: writes on-screen positions and a state readout, obeys simple commands |
| `docs/superpowers/tests/qa/input_cases.md` | Layer 4 case list |
| `docs/superpowers/tests/qa/wait_run.sh` | Waits for a run: done, stalled, or REAPER gone |
| `docs/superpowers/tests/qa/README.md` | How a run is started, watched, recovered |
| `docs/superpowers/tests/qa/design_map.md` | Each design doc → its cases, or "not automated" with the reason |
| `docs/superpowers/tests/qa/reports/<date>.md` | Findings |

Shell shorthand used below:

```bash
QA=docs/superpowers/tests/qa
S="$(git rev-parse --show-toplevel)/.agents/skills/reaper-screenshot/scripts"
LUA54="$(brew --prefix lua@5.4)/bin/lua"
```

---

### Task 0: Baseline on Lua 5.4

**Files:**
- Modify (only if a test is stale): `docs/superpowers/tests/pitch_correct_spec.lua`, `docs/superpowers/tests/theme_spec.lua`
- Create: `docs/superpowers/tests/qa/reports/baseline.md`

- [ ] **Step 1:** `brew install lua@5.4` (approved, spec 9.4). Verify: `"$LUA54" -v` prints `Lua 5.4`.
- [ ] **Step 2:** Run `luacheck .`, `"$LUA54" docs/superpowers/tests/pitch_correct_spec.lua`, `"$LUA54" docs/superpowers/tests/theme_spec.lua`. Record counts. On 2026-11-29 under Lua 5.5.1 each spec had 5 failures (pitch: `find_again_replaces_record`, `help_tiles_are_the_sections_then_words_used`, `pre_external_change_survives_find_again`, `find_again_drops_the_user_set`, `again_card_keeps_its_note_in_the_info`).
- [ ] **Step 3:** For each failure decide, from `git log -S` on the asserted text and the CHANGELOG: **stale test** (the script's behaviour was changed on purpose later: update the test, write the commit that changed it in `baseline.md`) or **script bug** (leave red; write it in `baseline.md` as a finding with severity, per spec 9.1).
- [ ] **Step 4:** Re-run all three. Expected: `luacheck` 0 warnings; every remaining failure is listed in `baseline.md` as a finding.

---

### Task 1: Harness core (pure Lua)

**Files:**
- Create: `docs/superpowers/tests/qa/lib/harness.lua`, `docs/superpowers/tests/qa/harness_spec.lua`

**Interfaces — Produces:**
- `H.case(suite: string, name: string, fn: function(t))` registers a case. `H.cases()` → list in registration order.
- `H.new_run(opts) -> run`, `opts = { suites = {string}|nil (nil = all), from = "suite/name"|nil, seed = integer, now = function() -> seconds, case_timeout_s = number (default 120) }`.
- `run:step() -> "running" | "done"`: resumes the current case's coroutine once. Called once per frame by the runner.
- `run:abort(reason: string)`: marks the current case `error` with `reason` and ends the run; `results.resume_from` = the next case's `"suite/name"`.
- `run:results() -> { run_id, seed, cases = { { suite, name, status = "pass"|"fail"|"skip"|"error"|"timeout", message, seconds, notes = {}, script_errors = {} } }, totals = { pass, fail, skip, error, timeout }, resume_from }`.
- Inside a case, `t` has: `t.wait_frames(n)`, `t.wait_until(pred, timeout_s, what)` (fails with `what` on timeout), `t.eq(a, b, msg)`, `t.near(a, b, tol, msg)`, `t.ok(v, msg)`, `t.skip(reason)`, `t.note(key, value)` (kept in `notes`), `t.rng` (a seeded `function(lo, hi) -> integer`, the same sequence for the same seed and case name), `t.script_error(text)` (appended to `script_errors`; any entry makes the case `fail`).

- [ ] **Step 1: Write the failing tests** in `harness_spec.lua` (same tiny `test()/eq()` style as `pitch_correct_spec.lua`, a fake clock passed as `opts.now`):

```lua
test("pass_fail_skip_are_recorded", function() ... end)        -- three cases: ok, t.eq(1,2), t.skip("x") -> pass, fail, skip; totals match
test("wait_frames_spans_steps", function() ... end)            -- a case with wait_frames(3) needs 4 run:step() calls to finish
test("wait_until_times_out_with_what", function() ... end)     -- pred never true, clock advanced past timeout -> fail, message contains `what`
test("timeout_marks_case_and_continues", function() ... end)   -- case loops on wait_frames forever, clock past case_timeout_s -> "timeout"; the next case still runs and passes
test("error_in_case_is_error_not_crash", function() ... end)   -- case calls error("boom") -> status "error", message contains "boom", run continues
test("script_error_fails_a_passing_case", function() ... end)  -- t.script_error("x") then return -> "fail"
test("abort_sets_resume_from", function() ... end)             -- abort during case 2 of 3 -> case 2 "error", resume_from == "s/case3"
test("from_skips_earlier_cases", function() ... end)           -- opts.from = "s/case2" -> case1 absent from results
test("rng_is_repeatable", function() ... end)                  -- same seed + case name -> same first 5 numbers; other seed differs
```

- [ ] **Step 2:** Run `"$LUA54" $QA/harness_spec.lua`. Expected: FAIL (module not found).
- [ ] **Step 3:** Implement `harness.lua` to the interface above. No `reaper` reference anywhere in the file.
- [ ] **Step 4:** Run the spec. Expected: `ok 9 tests`. Run `luacheck $QA`. Expected: 0 warnings.

---

### Task 2: QA hook, runner skeleton, smoke case in real REAPER

**Files:**
- Modify: `Pitch/Fancy_Pitch Correct.lua` (the `if FANCY_PITCH_TEST then … end` block at the end of the file, and the `if open then reaper.defer(loop)` line in `loop()`)
- Modify: `.gitignore` (add `docs/superpowers/tests/qa/out/`)
- Create: `$QA/pitch_correct_qa_runner.lua`, `$QA/suites/00_smoke.lua`, `$QA/wait_run.sh`, `$QA/README.md`

**Interfaces — Consumes:** Task 1's `H`.

**Interfaces — Produces:**
- `FANCY_PITCH_QA.S`: the script's internals. Everything the `FANCY_PITCH_TEST` table returns today, plus: `apply_envelope_to_take`, `nudge_selected_notes`, `service_nudge_burst`, `remove_take_from_session`, `toggle_take_pitch_bypass`, `request_reset`, `save_take_data`, `read_take_raw`, `get_target_take`, `scan_project_for_saved_takes`, `set_status`, `persist_take_model`, `process_analysis_step`. Later tasks may add a name here (one line) when a case needs a function that is still local; nothing else in the script changes.
- `K.qa_quit`: when the runner sets it to `true`, `loop()` stops re-deferring (the same path as closing the window). Never set by the script itself.
- Runner globals for suites: `QA = { H = harness, S = internals, P = probe (Task 3), Q = project (Task 4), out_dir = string }`. A suite file is `return function(QA) … QA.H.case(...) … end`.
- Files written by the runner in `$QA/out/<run-id>/`: `heartbeat` (rewritten every second with `os.time()` and the current `"suite/name"`), `results.json` (Task 1's results table, rewritten after every case), `done` (written last). `$QA/out/request.json` is read at start: `{ "suites": [...]|null, "from": "suite/name"|null, "seed": 1, "mode": "run"|"input" }`.
- `wait_run.sh <run-id> [stall_s=60]` exits `0` when `done` exists, `2` when the heartbeat is older than `stall_s`, `3` when no REAPER process is running; prints the last heartbeat line.

- [ ] **Step 1: Hook.** Replace the tail block so that one table serves both switches (the test path returns exactly what it returns today):

```lua
if FANCY_PITCH_TEST or FANCY_PITCH_QA then   -- luacheck: ignore 113
  K.internals = { --[[ the existing table, unchanged ]] }
  if FANCY_PITCH_TEST then return K.internals end   -- luacheck: ignore 113
  -- QA runner (docs/superpowers/tests/qa): the same internals, plus the action functions it calls; the script runs as normal
  K.internals.apply_envelope_to_take = apply_envelope_to_take
  -- … one line per name listed under Produces …
  FANCY_PITCH_QA.S = K.internals   -- luacheck: ignore 113
end
main()
```

and in `loop()`: `if open and not K.qa_quit then reaper.defer(loop) else … end` (the existing `else` body unchanged).

- [ ] **Step 2:** `"$LUA54" docs/superpowers/tests/pitch_correct_spec.lua` and `luacheck .`. Expected: the same results as Task 0 (the hook changed nothing for the test path).
- [ ] **Step 3: Runner.** `pitch_correct_qa_runner.lua`: bootstrap `package.path` to `$QA/lib` and `_lib`; read `request.json`; `FANCY_PITCH_QA = {}`; `dofile` the script by its repo path; load suites; make `H.new_run` with `now = reaper.time_precise`; wrap `reaper.ShowConsoleMsg` so any text containing `Fancy Pitch Correct Error` is passed to the current case's `t.script_error` (the real function is still called); each frame: `run:step()`, heartbeat, and if `S.state.fatal` is set → `run:abort("fatal window: " .. message)`. At the end: restore `reaper.ShowConsoleMsg`, set `S.K.qa_quit = true`, write `results.json` and `done`. Call `reaper.set_action_options(1)` when that function exists, so a re-run ends the old instance instead of asking (check the flag's meaning in REAPER's Help > ReaScript documentation first; AGENTS.md: never fabricate an API).
- [ ] **Step 4: Smoke suite** `00_smoke.lua`:

```lua
H.case("smoke", "script_loaded", function(t)
  t.eq(type(S.K.correction_build), "function")
  t.wait_frames(30)
  t.ok(S.state.fatal == nil, "no fatal window after 30 frames")
end)
H.case("smoke", "fatal_ends_run_with_resume_point", function(t)   -- only when request.mode == "selftest"
  S.state.fatal = { message = "QA selftest", count = 1 }
  t.wait_frames(5)
end)
H.case("smoke", "after_fatal", function(t) t.ok(true) end)
```

- [ ] **Step 5: Register the runner as an action.** Try `open -a REAPER "$PWD/$QA/register_runner.lua"` with a one-off script that calls `reaper.AddRemoveReaScript(true, 0, <runner path>, true)`; confirm with `"$S/action-id.sh" "$QA/pitch_correct_qa_runner.lua"`. If REAPER does not run a script passed this way, stop and ask the user to load the runner once in Actions > New action > Load ReaScript.
- [ ] **Step 6: Run in real REAPER** (testing protocol: sweep first). Write `request.json` with `suites = ["smoke"]`, bring REAPER to the front, start the runner with the bridge's `run_action_by_name` (fallback: `"$S/capture.sh" --relaunch "pitch_correct_qa_runner"`), then `$QA/wait_run.sh <run-id>`. Expected: exit 0; `results.json` has `script_loaded` = `pass`; the Pitch Correct window was drawn (screenshot) and is gone after `done`; sweep clean.
- [ ] **Step 7:** Run again with `mode = "selftest"`. Expected: `fatal_ends_run_with_resume_point` = `error`, `resume_from` = `"smoke/after_fatal"`, the script's window closed, no stray left. Then a third run with `from = "smoke/after_fatal"` passes that one case.
- [ ] **Step 8:** Write `README.md`: how to start a run, the request fields, the three `wait_run.sh` exits and what to do for each (exit 2: capture and sweep strays, record the running case as a finding, restart with `from`; exit 3 or a frozen REAPER: `pkill -9 -x REAPER`, `open -a REAPER <qa.rpp>`, wait 10 s, sweep the startup scripts' windows, restart with `from`, record a severity 4 finding). After a relaunch the MCP bridge is **not** running (it is not in `__startup.lua`): start the runner with `capture.sh --relaunch`.

---

### Task 3: Probe (reading REAPER's real state)

**Files:**
- Create: `$QA/lib/probe.lua`, `$QA/probe_spec.lua`; add cases to `$QA/suites/00_smoke.lua`

**Interfaces — Produces** (`P = require("probe")(S)`):
- `P.parse_env_chunk(chunk: string) -> { active = boolean, points = { { time, value, shape } } }` (pure).
- `P.env(take) -> same table | nil` (the take envelope named `"Pitch"`, via `reaper.GetTakeEnvelopeByName` + `reaper.GetEnvelopeStateChunk`).
- `P.take_raw(take) -> string` (`P_EXT:fancy_pitch_data`), `P.take_data(take) -> table | nil` (decoded the way the script decodes it: `S.load_take_data` / `S.read_take_raw`; never a second decoder).
- `P.undo_label() -> string | nil` (`reaper.Undo_CanUndo2(0)`), `P.redo_label()`, `P.change_count()`.
- `P.ext_snapshot(path) -> n_keys`, `P.ext_restore(path) -> n_keys`: section `FancyScripts`, keys read from `reaper.GetResourcePath() .. "/reaper-extstate.ini"`; restore sets every saved key (`persist = true`) and deletes keys that were not in the snapshot.
- `P.read_audio(take, t0, t1) -> samples (array of numbers, mono mix), sample_rate`: a fresh `reaper.CreateTakeAudioAccessor` (the envelope is **active**, so this is the corrected sound), destroyed before returning.
- `P.pitch_track(samples, sr) -> { { time, midi } }` using `S.yin_process_block` with `S.K.analysis_defaults()`'s parameters; `P.zero_cross_hz(samples, sr) -> hz` (independent of the detector); `P.cents(midi_a, midi_b) -> number`; `P.median(list) -> number`.

- [ ] **Step 1: Failing tests** in `probe_spec.lua` (pure parts only, plain Lua):

```lua
test("parse_env_chunk_reads_points_and_act", function() ... end)   -- a pasted real <PITCHENV chunk with ACT 1 and 3 PT lines -> active true, 3 points, values exact
test("parse_env_chunk_bypassed", function() ... end)               -- ACT 0 -> active false
test("zero_cross_hz_of_a_sine", function() ... end)                -- 220 Hz sine, 48000, 1 s -> near 220 within 0.5
test("cents_and_median", function() ... end)                       -- cents(69.1, 69) == 10 within 1e-9; median({3,1,2}) == 2
```

- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Implement. **Step 4:** Run. Expected: `ok 4 tests`; `luacheck $QA` clean.
- [ ] **Step 5: Live check** (after Task 5's project exists, run with it): smoke cases `probe_reads_take_data_and_envelope` (after analysing `steady_A3_48k`: `P.take_data` has notes, `P.env` is not nil) and `ext_snapshot_roundtrip` (snapshot, set `FancyScripts/qa_probe` = `"1"`, restore → key gone, every original key equal).

---

### Task 4: Guards, settings safety, project open

**Files:**
- Create: `$QA/lib/project.lua`; modify the runner to call the guards; add cases to `00_smoke.lua`

**Interfaces — Produces** (`Q = require("project")(S, P)`):
- `Q.DIR = os.getenv("HOME") .. "/.fancy-scripts-fixtures/qa-project"`, `Q.RPP = Q.DIR .. "/qa.rpp"`, `Q.SYNTH = Q.DIR .. "/media/synth"`, `Q.VOCALS = os.getenv("HOME") .. "/.fancy-scripts-fixtures/qa-vocals"`, `Q.SNAPSHOT = Q.DIR .. "/extstate.snapshot"`.
- `Q.guard_start() -> ok, reason`: false when a second project tab exists (`reaper.EnumProjects(1)` not nil), or the one open project is neither the QA project nor empty-and-unmodified.
- `Q.guard_case() -> ok, reason`: the active project's file path starts with `Q.DIR` and `reaper.GetProjExtState(0, "FancyQA", "marker")` is `"1"`.
- `Q.media_online() -> ok, reason`: a source of the QA project reports a sample rate above 0.
- `Q.reopen()`: reloads `Q.RPP` without a prompt (check the `noprompt:` prefix of `reaper.Main_openProject` in the ReaScript docs), waits until the script has re-synced.
- `Q.take(name) -> take, item`: by take name.

**Runner order at start:** (1) if `Q.SNAPSHOT` exists, `P.ext_restore` it and delete it; (2) `Q.guard_start()`; (3) `P.ext_snapshot(Q.SNAPSHOT)`; (4) `Q.reopen()`; (5) `Q.media_online()`. A refusal writes `results.json` with `refused = reason` and `done`, and changes nothing. Before every case: `Q.guard_case()`, else `run:abort`. At the end of a run: `P.ext_restore`, delete the snapshot, check `S.K.tone_find()` finds no tone.

- [ ] **Step 1:** Implement to the interface.
- [ ] **Step 2: `guard_refuses_foreign_project`** (real REAPER): with a second, empty project tab open, start the runner. Expected: `refused` names the second tab; ExtState file unchanged (`cmp` of `reaper-extstate.ini` before and after); no undo point added. Close the tab.
- [ ] **Step 3: `snapshot_restored_after_dead_run`**: start a run with `mode = "selftest_die"` (a case that sets `FancyScripts/theme_mode` to the other mode, then the assistant force-quits REAPER, allowed by spec 9.3 because the guard passed). Relaunch, start the smoke suite. Expected: `theme_mode` is back to its first value before any case runs; snapshot file gone at the end.
- [ ] **Step 4: `offline_media_stops_run`**: start the runner with another app in front (do not activate REAPER). Expected: `refused` = the offline-media reason; no case ran. Then activate REAPER and confirm a normal smoke run passes.

---

### Task 5: Synthetic fixtures and the QA project

**Files:**
- Create: `$QA/gen_fixtures.lua`, `$QA/gen_fixtures_spec.lua`; add `Q.build()` to `$QA/lib/project.lua`

**Interfaces — Produces:**
- `G.voice(hz_fn: function(t) -> hz|nil, dur_s, sr) -> samples` (harmonics 1 to 8 at amplitude 1/k, phase-continuous, `nil` = silence, 10 ms fades at every on/off), `G.write_wav(path, samples, sr, channels, bits)`, `G.build_all(dir) -> truth`. CLI: `"$LUA54" $QA/gen_fixtures.lua <dir>` writes the files and `<dir>/truth.json`.
- `truth[file] = { sr, segments = { { t0, t1, hz = number | nil, hz1 = number | nil (glide end), vib = { rate, cents } | nil } } }`.
- Files (48 kHz mono 16-bit unless named otherwise): `steady_A3` (220 Hz, 3 s); `scale_Cmaj` (C4 to C5, 0.5 s notes, 0.1 s gaps); `detuned_Cmaj` (the same notes at +30, −40, +20, −25, +45, −15, +35, −30 cents); `glide_A3_E4` (1 s hold, 1 s glide, 1 s hold); `vibrato_A3` (5.5 Hz, ±50 cents, 3 s); `octave_jump` (A2, A3, A2, 1 s each); `low_E2` (82.41 Hz); `high_C6` (1046.5 Hz); `quiet` (steady A3 at −50 dBFS); `clipped` (steady A3 driven to full scale); `silence` (3 s); `noise` (3 s, seeded); `steady_A3_44k`; `steady_A3_96k`; `steady_A3_stereo`; `steady_A3_24bit`; `long_10min` (the scale repeated to 600 s).
- `Q.build()`: an empty project tab → one track "Synth" with every synthetic file as its own item (take name = file name without `.wav`), one track per WAV found in `Q.VOCALS` (take name = file name), one track "Edge" built in Task 12; marker `FancyQA/marker = "1"`; saved to `Q.RPP`. A pristine copy `qa.pristine.rpp` is kept beside it; `Q.reopen()` copies it over `Q.RPP` first, so every suite starts from the same file.

- [ ] **Step 1: Failing tests** in `gen_fixtures_spec.lua`:

```lua
test("wav_header_roundtrip", function() ... end)        -- write 48000/1ch/16bit, read the 44-byte header back: rate, channels, bits, data length exact
test("steady_is_220hz", function() ... end)             -- zero crossings of G.voice(220) over 1 s -> 220 within 0.5 Hz
test("detuned_truth_is_in_cents", function() ... end)   -- truth segment 1 of detuned_Cmaj: hz == 261.6256 * 2^(30/1200) within 1e-3
test("build_all_is_deterministic", function() ... end)  -- two builds into two temp dirs -> byte-identical files (noise included)
test("stereo_and_24bit_headers", function() ... end)
```

- [ ] **Step 2:** Run → FAIL. **Step 3:** Implement. **Step 4:** Run → `ok 5 tests`; lint clean.
- [ ] **Step 5:** Generate into `Q.SYNTH`; run the runner with `mode = "build"` to call `Q.build()`. Expected in REAPER: the QA project open, "Synth" track with 17 items, saved; `qa.pristine.rpp` exists. Screenshot.
- [ ] **Step 6: `vocals_missing_are_skipped`**: with `Q.VOCALS` empty, a smoke case that asks `Q.take("<any vocal>")` gets nil and calls `t.skip("no vocals in " .. Q.VOCALS)`. Expected: `skip`, run continues.

---

### Tasks 6 to 9: Layer 1, model tests in real REAPER

One suite file per task. **Every case** uses this shape and these standing assertions (write them once as `P.act(t, take, fn, expect)` in `$QA/lib/probe.lua`):

```lua
-- expect = { label = "undo label" | nil (nil: no undo point may be added), changes_env = bool, changes_data = bool }
-- 1. record P.env, P.take_raw, P.undo_label, P.change_count
-- 2. fn()  -- the script's own action function
-- 3. t.wait_until(not busy) ; busy = S.state.is_analyzing or S.K.batch or S.state.pre
-- 4. label: P.undo_label() == expect.label, exactly one new undo point (Undo_DoUndo2 once returns to state 1)
-- 5. S.K.envelope_check(guid) says not stale (envelope matches the model)
-- 6. undo -> env and take_raw byte-equal to step 1 ; redo -> byte-equal to after step 2
-- 7. S.state.fatal == nil
```

Each suite starts with `Q.reopen()`. The expected behaviour of a case comes from the newest of the Approved design doc and the CHANGELOG (spec 10); where the script differs, the case stays red and is written up as a **disagreement**, never "fixed" in the test.

**Task 6: `suites/10_analyze.lua`** (docs: `pitch-correct-analysis-card`, `-analyze-selected`, `-analyze-settings`, `-empty-state`, `-separation-live`)

| Case | Act | Assert beyond the standing ones |
|---|---|---|
| `analyze_writes_one_undo` | `S.start_analysis(values)` on `scale_Cmaj` | 8 notes; label `"Analyze Pitch"`; data saved |
| `reanalyze_reads_uncorrected_audio` | analyse `detuned_Cmaj`, snap all, analyse again | second analysis's note pitches equal the first's within 2 cents |
| `cancel_restores_previous_model` | start on `long_10min`, `S.K.cancel_analysis()` after 20 frames | returns true; data and envelope byte-equal to before; no undo point |
| `batch_is_one_undo` | select 4 synth items, `S.K.batch_start(S.K.batch_selection())` | 4 takes have data; one undo point; undo clears all 4 |
| `batch_skips_midi_and_empty` | selection includes a MIDI item | summary counts it as skipped; no error |
| `analysis_settings_per_item` | analyse with a non-default range and block size | `P.take_data` records the values used; another item is unchanged |
| `separation_resplit` | `S.K.resplit(prev)` after changing Separation | note count changes; one undo point; undo restores notes |
| `silence_and_noise_give_no_notes` | analyse `silence`, `noise` | 0 notes; status says so; no envelope written |

**Task 7: `suites/11_note_edits.lua`** (docs: `-note-actions`, `-pitch-points`, `-tighten-tolerance`, `-value-bar`, `-value-levels`, `-modes`)

| Case | Act | Assert |
|---|---|---|
| `nudge_burst_one_undo` | select note 2; `S.nudge_selected_notes(1)` ×3; `S.service_nudge_burst()` | note 2 target +3 st; one undo point for the burst |
| `snap_quantize` | `S.K.note_action("snap")`, `("quantize")` on `detuned_Cmaj` | every selected note's target is in scale; label per action |
| `split_then_merge` | `S.K.note_action("split", i)` at the edit cursor, then `("merge")` | count +1 then back; envelope after merge equals before split |
| `note_action_noop_says_why` | split with the cursor outside the note | no undo point; status text not empty |
| `tighten_and_slide_in` | `S.K.bar_write` for Tighten 0/50/100 and Slide In 0/100, then `S.apply_envelope_to_take` | Slide In 0 leaves the slide's envelope points as at Tighten 0; Tighten 100 flattens the body (v2.42.0 changelog) |
| `tolerance_levels` | set at item level, then on one note | `S.get_effective` and `S.get_override_level` report the right level; clearing the note value falls back to the item's |
| `points_add_set_remove` | `S.K.point_add`, `point_set`, `point_remove` | `points_count` 1, 1, 0; envelope returns to the no-point bytes |
| `reset_selected_and_all` | `S.request_reset(sel_n, note_n)` | selected: immediate; all with edits: a confirm is requested (`S.K` confirm state set), nothing written yet |
| `mode_switch_keeps_other_modes_values` | `S.K.edit_mode_set(0/1/2)` | values of the other modes survive a round trip; ExtState `K.EDIT_MODE_EXT` written |
| `bypass_and_show_envelope` | `S.toggle_take_pitch_bypass(take)` | `P.env(take).active` flips; label `"Toggle Pitch Envelope Bypass"`; points untouched |

**Task 8: `suites/12_key_scale_defaults.lua`** (docs: `-auto-range-key`, `-user-scale`, `-saved-defaults`, `-header`, `-header-labels`, and Apply to Other Items)

| Case | Act | Assert |
|---|---|---|
| `scale_pick_rewrites_targets` | `S.K.scale_pick(pos)` C major on `detuned_Cmaj` | every target a C major pitch; one undo point |
| `user_scale_toggle` | `S.K.user_scale_toggle(pc)` | returns true; `S.K.scale_user_valid`; a later `scale_pick` removes the set |
| `user_scale_busy_blocks` | toggle while an analysis runs | returns false; nothing written |
| `find_range_and_key_again` | `S.K.find_again_request()` | the track record is replaced; a hand-picked key on analysed items other than the open one is kept; label `"Find Range and Key: <track>"` |
| `forget_range_and_key` | via `S.K.clear_track_default` | label starts `"Forget Range and Key: "` |
| `sys_default_set_is_extstate_only` | `S.K.sys_default_set({ … })` | ExtState key written; **no** undo point; `P.change_count` unchanged; cleared by `sys_defaults_clear` |
| `set_track_default` | `S.K.set_track_default(keys)` | returns true; one undo point; another track's items unchanged |
| `new_item_takes_defaults_in_order` | analyse a fresh item with a track default and a system default set | value = track default, else system default, else `S.DEFAULTS` |
| `apply_to_other_items_one_undo` | `S.K.apply_run(S.K.apply_plan(…), label)` over 3 items | all 3 changed; one undo point; one undo restores all 3 |
| `apply_skips_items_gone` | delete one target item before `apply_run` | summary names it; the others are written |

**Task 9: `suites/13_clear_sync_undo.lua`** (docs: `-clear-track`, `-items-multi-select`, `-modals`, `-selection-first`, `-side-panel`, `-context-menus`)

| Case | Act | Assert |
|---|---|---|
| `clear_item` | `S.clear_take_analysis(guid)` | data and Pitch envelope gone; label `"Clear Pitch Analysis and Envelope"`; undo brings both back and the list re-adopts the item |
| `remove_from_session` | `S.remove_take_from_session(guid)` | item off the list; one undo block |
| `clear_track` | `S.K.clear_track(track)` | every item of that track cleared; its record forgotten; other tracks untouched |
| `clear_all_one_undo` | `S.wipe_entire_session()` | returns the item count; one undo restores everything |
| `rename_take` | `S.K.rename_take(guid, "QA name")` | REAPER take name changed; label `"Rename Take"` |
| `external_undo_reloads_model` | edit a note, then `reaper.Undo_DoUndo2(0)` from the runner | within 10 frames `S.state` shows the pre-edit model |
| `external_item_delete` | delete the open item with `reaper.DeleteTrackMediaItem` | no error; the item leaves the list or shows as missing per the design doc |
| `external_item_move_split_glue` | move, split (action 40012), glue (40362) the open item | no error; envelope still matches the model or the item reads as outdated; data not corrupted |
| `track_deleted` | delete the open item's track | no error; undo restores the item and its data |
| `save_close_reopen_persists` | save, `Q.reopen()` without restoring pristine | notes, targets, key, envelope byte-equal to before |
| `unreadable_data_is_listed_not_loaded` | write garbage into one take's `P_EXT:fancy_pitch_data` | `#S.K.unreadable_guids() == 1`; `S.K.clear_unreadable` label `"Clear Unreadable Pitched Items Data"` |
| `selection_follows_arrange` | select another analysed item in REAPER | the open target follows per `pitch-correct-selection-first.md` |

- [ ] **For each of Tasks 6 to 9 — Step 1:** write the suite's cases. **Step 2:** run the suite in real REAPER (`request.suites = ["<suite>"]`), `wait_run.sh`. **Step 3:** for every case that is not `pass`, decide: wrong test (fix the test), script bug or disagreement (leave it, add to the findings list with steps, the seed and a screenshot). **Step 4:** run the suite a second time. Expected: identical statuses; a case that differs between the two runs is itself a finding ("flaky"). **Step 5:** add the suite's rows to `design_map.md`.

---

### Task 10: Layer 2, audio truth (`suites/20_audio_truth.lua`)

**Interfaces — Consumes:** `truth.json`, `P.read_audio`, `P.pitch_track`, `P.zero_cross_hz`, `P.cents`, `P.median`.

| Case | Assert |
|---|---|
| `detector_vs_truth_<file>` for every pitched synthetic file | per truth segment, median detected pitch within **5 cents** of `hz`; `steady_*` also agree with `P.zero_cross_hz` within 5 cents |
| `note_edges_scale_Cmaj` | each detected note's start and end within **30 ms** of the truth segment |
| `octave_jump_no_octave_error` | three notes at A2, A3, A2 (no note an octave off) |
| `low_E2_and_high_C6` | detected, or reported as a finding with the measured floor/ceiling (the 93.8 Hz floor is a known deferred limit: record, do not fail the run on it) |
| `sample_rates_and_formats_agree` | 44.1k, 96k, stereo and 24-bit `steady_A3` give the same note pitch within 2 cents and the same note times within 10 ms |
| `corrected_lands_on_target` | `detuned_Cmaj`, C major, Tighten 100: `P.read_audio` (envelope active) per note → median within **10 cents** of the scale pitch on the middle 60% of the note |
| `correction_sign_and_timing` | a note shifted +2 st reads +200 ±10 cents inside the note and unshifted audio 50 ms outside it |
| `bypass_reads_original` | envelope bypassed → `P.read_audio` pitch equals the uncorrected pitch within 2 cents |
| `render_agrees_with_accessor` | render the corrected `detuned_Cmaj` item to a new take or file (pick the action and check its id in the Action List), analyse the render → per note within 5 cents of `P.read_audio`'s reading |
| `vocal_<file>_roundtrip` for each real vocal | analyse, snap to its key, `P.read_audio`: per note of 200 ms or longer, median within 15 cents of target; write before/after WAVs to `out/<run-id>/listen/` for the user |

- [ ] **Step 1:** write the cases. **Step 2:** run twice in real REAPER, REAPER frontmost. **Step 3:** record the measured error distribution per file in the run's `notes`; if a threshold is missed by a consistent small margin on every file, that is a calibration question for the report, not a silent threshold change. **Step 4:** add to `design_map.md`.

---

### Task 11: Layer 3, random sequences (`suites/30_random.lua`)

- One case `random_<n>` per seed offset 0 to 9, each 200 steps on `scale_Cmaj`, `detuned_Cmaj` and one vocal if present.
- Each step picks with `t.rng` from: nudge ±1/±12, snap, quantize, split at a random time, merge, Tighten / Slide In / tolerance to a random valid value, point add / set / remove, scale pick, user scale toggle, mode switch, bypass toggle, undo (1 to 3), redo, clear + re-analyse (rare), save + `Q.reopen()` without pristine (rare).
- After every step: `S.state.fatal == nil`; no captured script error; `S.K.envelope_check(guid)` not stale unless the step was a bypass; `P.take_data` decodes; note list sorted, no overlap, every note inside the item.
- On failure the message holds the seed, the step number and the list of steps so far; `request.seed` + `from` replays it.

- [ ] **Step 1:** write the step table and invariants. **Step 2:** run with seed 1 and seed 2. **Step 3:** every failure: replay once to confirm it repeats, shrink by hand to the shortest step list that still fails, write it up as a finding.

---

### Task 12: Layer 5, edge cases and load (`suites/50_edge_load.lua`; extend `Q.build()` with the "Edge" track)

Edge items, all made from `detuned_Cmaj` unless said: start offset 0.7 s (`D_STARTOFFS`); play rate 0.8 and 1.25 (`D_PLAYRATE`), with and without preserve pitch; reversed; looped to twice the source length; item pitch +2 st (`D_PITCH`); two takes (analyse take 2); a MIDI item; an empty item; an item whose source file is renamed away (offline); a 40 ms item; an item on a track inside a folder with the same take name as another item.

| Case | Assert |
|---|---|
| `edge_<item>_analyze_and_correct` | analyses without error (or refuses with a clear status for MIDI / empty / offline); where it analyses, `corrected_lands_on_target` holds at 15 cents and note times match the item's own timeline |
| `second_project_tab_is_ignored` | (skipped: the guard forbids a second tab; listed in the report as not covered) |
| `long_file_analysis_time` | `long_10min`: completes; `t.note("analysis_s", …)`; UI stays responsive (no frame over 250 ms between heartbeats) |
| `batch_50_items` | 50 copies of `scale_Cmaj`: one undo point; `t.note` total time and peak Lua memory (`collectgarbage("count")`) |
| `frame_time_with_big_session` | 50 analysed items listed: median and worst frame time over 300 frames noted |
| `cache_folder_bounded` | files in `Scripts/_fancy_pitch_cache` before and after the run noted |

**Terminal cases** (`suites/90_terminal.lua`). Setting `K.qa_quit` or ending the runner stops the script's loop for good, so each of these is its own run of one case, checked by a second run:

| Case | Run A | Run B asserts |
|---|---|---|
| `window_close_mid_analysis` | start an analysis of `long_10min`, set `S.K.qa_quit = true` after 20 frames (the window-closed path of `loop()`), wait 10 frames | in the same run: `S.state.is_analyzing` false, no undo point added, data and envelope as before, `S.K.tone_find()` finds no tone |
| `batch_interrupted_keeps_finished` | start a batch of 6 items; when 2 are done the case writes `out/ready`; the assistant ends the runner by starting its action again (the script's `atexit` path) | the 2 finished items have data; undo label is `"Analyze Pitch (interrupted)"`; one undo removes both; the other 4 have none |
| `script_ended_mid_single_analysis` | start one analysis, write `out/ready`, the assistant ends the runner | no data written for that item, no undo point, no tone left |

- [ ] **Step 1:** extend `Q.build()` and rebuild the pristine project. **Step 2:** write cases. **Step 3:** run twice (terminal cases as single-case runs). **Step 4:** findings and `design_map.md`.

---

### Task 13: Layer 4, real-input pass

**Files:**
- Create: `$QA/lib/layout.lua`, `$QA/input_cases.md`; runner `mode = "input"`

**Interfaces — Produces:**
- In `mode = "input"` the runner opens the QA project, analyses `detuned_Cmaj`, and then every 5 frames writes `out/layout.json` = `{ window = { x, y, w, h }, notes = { { idx, x1, y1, x2, y2 } }, controls = { name = { x1, y1, x2, y2 } }, docked = bool }` in ImGui screen coordinates, and `out/state.json` = `{ selected = {idx}, notes = { { idx, target, tighten, slide_in, points } }, modal = name|nil, status = text, undo = label, edit_cursor, playing = bool, ext = { theme_mode, … } }`.
- It obeys `out/cmd.json` (deleted after it is read): `{ "do": "select", "idx": n }`, `"reset"` (reopen pristine and re-analyse), `"theme", "mode": "dark"|"match"`, `"quit"`.
- Note rectangles come from the script's own canvas functions (`S.K.note_body`, `S.K.frame_view`); for controls with no function that gives their position, add a recording line to the hook's QA branch only if the position cannot be computed (spec 11 limit: no effect when the global is unset).

- [ ] **Step 1:** implement `layout.lua` and the input mode. **Step 2: calibrate**: click the centre of note 1's rectangle with `"$S/click.sh"`; `state.json.selected` must become `{1}`. If not, measure the offset/scale between ImGui coordinates and `cliclick` points with `"$S/window-origin.sh"` and store it in `layout.json` as `to_screen = { ox, oy, scale }`.
- [ ] **Step 3:** write `input_cases.md`: one row per case with *precondition command, input, expected `state.json`, screenshot name*. Cases (spec 10 width: one control of each kind per rule):
  - HC2: Cmd-drag on a note is finer than a plain drag (ratio from two measured drags); Cmd+wheel on a value changes it by the fine step.
  - HC3: double-click a value control → `DEFAULTS` value, one undo point; Cmd-click released without a drag opens text entry; type a value + Return; right-click opens the context menu.
  - HC4: Clear All shows a confirm naming the count, Cancel first; Esc cancels; nothing written.
  - HC5: Esc order with a modal open over an active edit over a selection; a floating window closes on the last Esc, a docked one does not.
  - HC6: Space starts and stops playback with the window focused; not while a text field is active or a modal is open.
  - Canvas: plain note drag moves the target (one undo point); drag then Esc mid-drag reverts (`osascript` key code 53 between `cliclick dd:` and `du:`); marquee or Shift-click multi-select; pitch point drag.
  - Each top bar "…" menu entry, each note and row context menu, each modal: opened once, screenshot, closed.
  - Each shortcut in the Shortcuts panel that `key.sh` can send (named keys and chords); letter-key shortcuts are listed as **not covered** (`key.sh` sends no letters) unless triggered through their menu entry.
  - Hover tooltip on one control of each kind (region capture, not a main-window capture).
  - Screenshot sweep: empty state, analysing, analysed, selection, modal; in Fancy Dark and Match Theme; floating and docked.
- [ ] **Step 4:** run the pass inside the user's time window, following the testing protocol loop for every case (sweep, act, sweep, check). Undo a counted number of own edits; never loop undo on a label. **Step 5:** restore theme mode, close the window, sweep; write results into the report.

---

### Task 14: Full runs, design map, report, Backlog

**Files:**
- Complete: `$QA/design_map.md`; create `$QA/reports/2026-MM-DD.md`

- [ ] **Step 1:** finish `design_map.md`: one row per file of `docs/design/pitch-correct*.md` (25 files) → its cases, or "not automated: reason". A Draft doc or a superseded section is marked as not used.
- [ ] **Step 2:** full run 1: layers 0, 1, 2, 3, 5 from a freshly built pristine project, then layer 4. Full run 2: the same. Recover per `README.md` on a stall or freeze.
- [ ] **Step 3:** compare the two `results.json`: any case whose status differs is added as a "flaky" finding.
- [ ] **Step 4:** write the report: platform line; per layer pass / fail / skip / error / timeout; every finding with severity, exact steps (or seed + step list), evidence (results line, screenshot path), and the doc it disagrees with if any; the measured accuracy tables from Task 10; the performance notes from Task 12; **what was not checked** (spec 12 plus anything skipped); what a run leaves behind on the machine.
- [ ] **Step 5:** Backlog. It is **not initialised** in this repo (the Backlog MCP reports `backlog://init-required`): read that resource, tell the user what initialising will add to the repo, and wait for their go-ahead before running it. Then one Backlog task per finding, titled with the severity and linking the report section.
- [ ] **Step 6:** confirm the machine is as found: ExtState section `FancyScripts` equals the pre-run snapshot, no tone on Monitoring FX, no stray window, the user's `offlineinact` unchanged. Tell the user where the before/after listening files are.
