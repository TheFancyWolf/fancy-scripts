# Fancy Pitch Correct: automated QA in real REAPER

Dev-only test code for `Pitch/Fancy_Pitch Correct.lua`. Nothing here ships (`.reapack-index.conf` ignores `docs/`).
Design: `docs/superpowers/specs/2026-11-29-pitch-correct-qa-automation-design.md`.
Tested on macOS, REAPER 7.86, this machine's ReaImGui only.

## What is here

| File | What it does |
|---|---|
| `pitch_correct_qa_runner.lua` | The REAPER action. Loads the real script live in its own Lua state and runs the cases |
| `lib/harness.lua` | Case registry, scheduler, assertions, results (pure Lua) |
| `lib/probe.lua` | Reads REAPER's real state: take Pitch envelope, saved take data, undo, ExtState, audio |
| `lib/project.lua` | The guards, and the QA project (build, reopen) |
| `lib/actions.lua` | What cases share: open an item, analyse it, the standing checks of an action |
| `gen_fixtures.lua` | Writes the synthetic WAVs with a known pitch, and `truth.json` (pure Lua) |
| `lib/dataset_truth.lua` | Reads the annotations of real singing datasets and scores an analysis against them (pure Lua). Suite `dataset_truth`; the datasets live in `~/.fancy-scripts-fixtures/{vocadito,vocalset}/` (see their README.md; never committed), and the cases skip without them |
| `suites/*.lua` | The cases |
| `wait_run.sh` | Waits for a run to end |
| `summary.py` | Prints a run's results in short form: `python3 $QA/summary.py <run_id> [--all]` |
| `*_spec.lua` | Plain-Lua tests of the pure parts |
| `out/` | Run output (git-ignored) |
| `reports/` | Findings |

## Before a run

1. **One project tab.** The runner refuses to start unless exactly one project tab is open, and that tab is either the
   QA project or a project that was never saved, is not modified and holds no media item. The QA project is the
   user's test project `~/Documents/Reaper/Projects/Pitch Detection Analysis/Pitch Detection Analysis.RPP`, edited in
   place (the user's decision, 2026-11-29). The build adds the `QA …` tracks; before every suite the project file is
   put back to the pristine copy in `~/.fancy-scripts-fixtures/qa-project/` (hand edits made between runs are lost).
   A backup from before the first build is kept there as `pitch-detection-analysis.before-qa.RPP`.
2. **Close the Fancy Pitch Correct window** if it is open (the runner loads its own copy of the script).
3. **Leave REAPER alone during the run**, and keep it the front application: with "Set media items offline when
   application is not active" on, REAPER takes the loaded sources offline the moment another app comes to the front.
   The guard before every case checks a source: the run then ends with that one reason (`aborted`, `resume_from`).
   A case already running when it happens may fail. (A run started with REAPER already in the background works:
   the runner reopens the project, and freshly loaded sources read.)

The runner snapshots every key of ExtState section `FancyScripts` to
`~/.fancy-scripts-fixtures/qa-project/extstate.snapshot`, clears the script's own `pitch_*` keys for the run (so the
run starts from the script's defaults whatever was last set), and puts every key back at the end. If a run dies, the
next runner start puts them back first.

## One-time setup

```bash
QA=docs/superpowers/tests/qa
LUA54="$(brew --prefix lua@5.4)/bin/lua"
S="$(git rev-parse --show-toplevel)/.agents/skills/reaper-screenshot/scripts"

# 1. synthetic fixtures (24 WAVs + truth.json)
mkdir -p ~/.fancy-scripts-fixtures/qa-project/media/synth
"$LUA54" $QA/gen_fixtures.lua ~/.fancy-scripts-fixtures/qa-project/media/synth

# 2. register the runner as an action (once); out/register.txt holds its command id
#    (on 2026-11-29: _RS3a54eeb7e14a0e0d6015236d6e146af37fdc8209). action-id.sh does not find it: a path
#    without spaces is stored unquoted in reaper-kb.ini
open -a REAPER "$PWD/$QA/register_runner.lua"; cat $QA/out/register.txt

# 3. build the QA project (in the one empty tab): a run with mode "build"
```

**New material (another singer):** add it to the test project in REAPER on a track of its own (no `QA ` prefix),
save, and build with `{"run_id":"<id>","mode":"build","rebuild_from":"live"}`: the build takes the project as it is
now, replaces the `QA …` tracks and makes a new pristine copy. Every audio item on a track without the `QA ` prefix
is the user's material (`Q.user_items`); without any, the vocal cases report `skip`.

A plain run puts the pristine copy over the project file before every suite. If the file on disk is not what the
runner last wrote (the user saved into it), a copy is kept first in `~/.fancy-scripts-fixtures/qa-project/replaced/`
and the run lists it as `user_files_kept` in `results.json`. Unsaved changes in REAPER's open project are not kept.

## Starting a run

```bash
mkdir -p $QA/out
echo '{"run_id":"smoke-1","suites":["smoke"],"seed":1,"mode":"run"}' > $QA/out/request.json
osascript -e 'tell application "REAPER" to activate'
# start the action: the bridge's run_action_by_name with the runner's command id,
# or (no bridge): open -a REAPER "$PWD/$QA/pitch_correct_qa_runner.lua"
$QA/wait_run.sh smoke-1
```

`request.json` (used once: the runner deletes it when it starts):

| Field | Meaning |
|---|---|
| `run_id` | Name of the output folder `out/<run_id>/` (letters, digits, `-`, `_`, `.`). Default: a time stamp, also written to `out/latest` |
| `suites` | List of suite names, or absent for all |
| `from` | `"suite/name"`: start at this case (after a stall or a crash) |
| `seed` | Integer for `t.rng` (default 1). The same seed gives the same random sequences |
| `mode` | `"run"` (default), `"build"` (make the QA project), `"input"` (layer 4), `"selftest"`, `"selftest_die"`, `"selftest_offline"` (the harness's own failure paths) |
| `only` | `"suite/name"`: run that one case (the terminal cases) |
| `after` | `"suite/name"`: start at the case after it (after a crash took the runner down) |
| `rebuild_from` | `"live"` (mode `build`): build from the project as it is now, to take in new material |
| `no_reopen` | `true`: do not reopen the project at the start (the `terminal_check` run reads what an ended instance left) |
| `random_steps` | Steps per item in the `random` suite (default 200) |
| `case_timeout_s` | Seconds before a case is marked `timeout` (default 120; a case may raise its own) |

One runner at a time: a live run holds `out/runner.lock`, and a start while its heartbeat is fresh refuses. A run id
used before has its old `done` and `results.json` removed at the start. `run_full.sh` refuses a tag used before.
The settings snapshot is restored before anything else at every start (also one without a request), and by the
runner's `atexit` when it is ended early.

Output in `out/<run_id>/`: `heartbeat` (rewritten every second: unix time and the running case), `results.json`
(rewritten after every case), `done` (written last), `extstate.before` (the settings snapshot).

`results.json`: `cases[]` = `{ suite, name, status, message, seconds, notes, script_errors }` with status `pass`,
`fail`, `skip`, `error` or `timeout`; `totals`; `resume_from`; `refused` (the run did not start, and why);
`ext_diff_after` (settings that are not as before: must be empty); `tone_left`; `stray_script_errors`.

A case fails when an assertion fails, when the script printed a "Fancy Pitch Correct Error" line during it, or when
the script's fatal window came up (that ends the run: restart with `from` = `resume_from`).

## The three ways a wait ends

| `wait_run.sh` exit | Meaning | Do |
|---|---|---|
| 0 | `done` was written | Read `results.json`. Sweep (`sweep.sh`): a ReaScript console window is expected when a script error was printed |
| 2 | The heartbeat is older than 60 s: a hang, or a window that blocks REAPER | Capture the windows (`capture.sh --list`, `screencapture`), read and close the stray (`sweep.sh`), record the running case (the heartbeat line) as a finding, start again with `from` = the case after it |
| 3 | No REAPER process | Record a severity 4 finding with the heartbeat's case. `open -a REAPER ~/Documents/Reaper/Projects/"Pitch Detection Analysis"/"Pitch Detection Analysis.RPP"`, wait 10 s, sweep the startup scripts' windows, start again with `after` = the heartbeat's case |

**When the script itself crashes, the runner ends with it** (they share one Lua state): a frame that fails inside an
ImGui child leaves the context unbalanced, ReaImGui shows "ImGui programming error … Missing EndChild()" and stops
the script instance, runner included. `wait_run.sh` then exits 2 with the heartbeat on `finishing` or on the case.
`results.json` already holds every case up to the crash (with the script's traceback in `script_errors`), but the
settings were not put back yet: capture the error windows (`capture.sh "<title>"`), sweep, and start the next run
(its first step restores the settings from the snapshot; check `restored_dead_run` in its results).

A frozen REAPER (exit 2 and it does not answer): `pkill -9 -x REAPER`, then as for exit 3. Force-quitting is allowed
only during a QA run, because the runner checked that the QA project is the only open tab.

After a relaunch the MCP bridge is **not** running (it is not in `__startup.lua`), and the runner is not in REAPER's
Actions menu, so `capture.sh --relaunch` cannot find it. Start the runner, and then the bridge, as one-off scripts:

```bash
osascript -e 'tell application "REAPER" to activate'
open -a REAPER "$PWD/$QA/pitch_correct_qa_runner.lua"
open -a REAPER ~/Library/Application\ Support/REAPER/Scripts/reaper_mcp_bridge.lua   # prints a console line: sweep it
```

Starting the runner's action while it runs ends it (`set_action_options(1)`); the script's `atexit` path runs. The
terminal cases of `suites/90_terminal.lua` use this.

## Plain-Lua tests

```bash
"$LUA54" $QA/harness_spec.lua && "$LUA54" $QA/probe_spec.lua && "$LUA54" $QA/gen_fixtures_spec.lua
luacheck .
```

## What a run leaves on the machine

- The user's test project as last left by a case (analyses, Pitch envelopes, the `QA …` tracks), and its
  `.RPP-bak` beside it.
- `~/.fancy-scripts-fixtures/qa-project/` (the pristine copy, the before-QA backup, the synthetic WAVs and their
  REAPER peak files).
- Timed backups of the project in REAPER's auto-save folder (auto-save is on, every 5 minutes).
- `out/<run_id>/` here. (The script writes no cache folder: `Scripts/_fancy_pitch_cache` is not its.)
