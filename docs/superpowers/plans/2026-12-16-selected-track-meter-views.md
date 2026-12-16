# Selected Track Meter: Input / Pre-fader / Post-fader with real RMS — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

docs/design/selected-track-meter.md is Approved (2026-12-16, TheFancyWolf (in chat)). Implement it exactly. Do not invoke skills.

**Goal:** The meter reads real peak and RMS at Input, Pre-fader and Post-fader (any combination, Post-fader by default) through hidden metering tracks, and its main window is rebuilt on the shared theme.

**Architecture:** One file, `Metering/Fancy_Selected Track Meter.lua` (house rule: one script, one file). A metering engine owns up to three hidden tracks and their sends and runs every frame outside `if visible`; its decisions are plain functions on plain tables so the spec can test them, and one thin layer applies them with `reaper.*` calls. Measuring state moves from flat `State` fields to one record per point. The main window is redrawn with `Theme.*`; the Meter Settings and Recent Clips windows keep their code except for the rows the spec removes.

**Tech Stack:** Lua 5.4, ReaScript, ReaImGui 0.10.0.5, `_lib/theme.lua`, `_lib/utils.lua`. Unit tests: `docs/superpowers/tests/track_meter_spec.lua` (loads the script with `FANCY_METER_TEST = true`; run `lua docs/superpowers/tests/track_meter_spec.lua` from the repo root, it prints `ok N tests`). Lint: `luacheck .`.

**Spec:** `docs/design/selected-track-meter.md`. Read it in full before Task 1; every string in its Copy deck is used verbatim.

## Global Constraints

- Follow `AGENTS.md`. Call `reaper.Name()` directly, every variable `local`, numbered section banners, no hand edits to `index.xml`, `.github/workflows/` or `_fancy_*.json`.
- **No fake REAPER.** The spec's stub records calls and answers with canned values. It must not grow into a model of a project (tracks that remember sends, undo, project tabs). If a test seems to need that, stop and ask the user (AGENTS.md rule 1).
- **Real REAPER tests** follow `.agents/skills/reaper-screenshot/references/testing-protocol.md` and the memory note `reaper-real-testing-limits.md` (read both first). The MCP bridge may be down: one-off Lua runs with `open -a REAPER <file.lua>`, ending in `reaper.defer(function() end)` so no undo point is made. Engine experiments run in a new project tab the script opens itself, never in the user's project. Anything that needs a prepared state in the user's "Meter Testing" project is asked of the user, not clicked.
- **If a permission prompt fails or is declined, stop and tell the user.**
- The script adds **no undo block**, never changes the selection, and never touches a user track's meter mode.
- Hidden track tag: track ext key `P_EXT:fancy_meter_tap`, value `in` / `pre` / `post`. Names: `Fancy Meter: Input (metering only)`, `Fancy Meter: Pre-fader (metering only)`, `Fancy Meter: Post-fader (metering only)`. **Hidden tracks are never deleted by the meter except a duplicate for the same point** (spec amendment of 2026-12-16): they stay when a point is switched off, on close and on a tab switch; only sends come and go.
- Send modes (`I_SENDMODE`): Input 1, Pre-fader 3, Post-fader 0. Send: `I_SRCCHAN` 0, `I_DSTCHAN` 0, `D_VOL` 1, `D_PAN` 0, `I_MIDIFLAGS` 31.
- Hidden track settings: `B_MAINSEND` 0, `B_SHOWINTCP` 0, `B_SHOWINMIXER` 0, `B_SOLO_DEFEAT` 1, `B_MUTE` 0, `D_VOL` 1, `D_PAN` 0, `I_VUMODE` = `(current & ~30) | 4`.
- ExtState section stays `FW_TrackMeter`; window label stays `'Track Meters'`; context label stays `'Selected Track Meter'`. No migration of old saved values.
- Main-window code: no hex colours, no `ImGui_CreateFont`, no numeric layout literals; palette keys and `Theme.layout` tokens only. Never call `SetTooltip` / `BeginTooltip`.
- Version: `@version 10.0.0` (settings are removed). `CHANGELOG.md` gets an entry under `## [Unreleased]`.
- **Commits:** local, on the current branch, by path (`git add -- <paths> && git commit -m "<msg>" -- <paths>`), never pushed. The tree holds the user's own uncommitted work: never stage anything outside the task's listed paths. `CHANGELOG.md` carries the user's uncommitted Pitch Correct lines: edit it, **do not commit it**, and say so in the final report. End commit messages with `Co-Authored-By: Claude Fable 5.2 <noreply@anthropic.com>`.
- UI tasks (7, 8, 9) are implemented by the repo's `ui_agent` when subagents are used.

## Review Focus

Conditions the spec implies and a user will hit; each has its test in the task named.

1. The metered track is deleted while sends point at it → no Lua error, the meter falls back to the selection (Task 3, `a deleted metered track is dropped without an error`).
2. A hidden track is deleted or altered by the user (select-all then delete or a fader move) → it is rebuilt or its settings put back on the next project change, readings never come from an invalid pointer (Task 3, `a hidden track that vanished is rebuilt`).
3. The only selected tracks are hidden metering tracks → the meter shows the empty state, it never meters its own tracks (Task 3, `a hidden metering track is never metered`).
4. The window is not drawn (another docker tab in front) while the selection changes → the sends still follow (Task 3, `sends follow the selection while the window is hidden`).
5. Loudness reads zero while the peak does not (first block after a send moves) → RMS shows silence, never peak minus 3 dB (Task 4, `RMS is never derived from the peak`).

---

## File Structure

| File | Change |
|---|---|
| `Metering/Fancy_Selected Track Meter.lua` | Sections after this plan: 1 Dependency check · 2 Library bootstrap · 3 Constants and defaults (`POINTS`, `POINT_INFO`, `DEFAULTS`, `UI`) · 4 State · 5 Persistence · 6 Logic (plain functions) · 7 Metering engine · 8 Measuring · 9 Drawing helpers · 10 Main window · 11 Recent Clips window · 12 Meter Settings window · 13 Main loop and `main()` |
| `docs/superpowers/tests/track_meter_spec.lua` | Stub extended (call log, per-track answers, integer key enums, `ImGui_Shortcut`); existing tests moved to the new state names; new tests per task |
| `_lib/theme.lua` | Two layout tokens |
| `CHANGELOG.md` | One entry (edited, not committed) |

Names used across tasks (the test switch returns all of them):

```lua
return { State = State, VisualSettings = VisualSettings, Theme = Theme, DEFAULTS = DEFAULTS,
         POINTS = POINTS, POINT_INFO = POINT_INFO, Logic = Logic, Engine = Engine, loop = loop }
```

- `POINTS = { "in", "pre", "post" }` (signal order).
- `POINT_INFO[id] = { label, short, caption, send_mode, track_name }` with the spec's strings (`"Input"`/`"In"`/`"INPUT"`, `"Pre-fader"`/`"Pre"`/`"PRE-FADER"`, `"Post-fader"`/`"Post"`/`"POST-FADER"`).
- `State.show_in`, `State.show_pre`, `State.show_post` (booleans, persisted).
- `State.points[id] = { peak_l, peak_r, rms_l, rms_r, max_peak, max_rms, history, roll_peak, roll_rms, disp_roll_peak, disp_roll_rms }`, levels in dB, silence `-150`.
- `State.status = { text, until_time }`.
- `Engine.taps[id] = { track = MediaTrack, guid = string, src = MediaTrack|nil }`.

---

### Task 0: Baseline commit

**Files:** `Metering/Fancy_Selected Track Meter.lua`, `docs/superpowers/tests/track_meter_spec.lua`, `docs/design/selected-track-meter.md`, this plan.

- [ ] **Step 1:** Run `lua docs/superpowers/tests/track_meter_spec.lua` → `ok 10 tests`; run `luacheck .` → 0 warnings / 0 errors.
- [ ] **Step 2:** Commit the four files by path: `fix(track-meter): v9.67.3 review fixes; docs: approved design and plan for input/output views`.

### Task 1: Go/no-go checks in real REAPER (engine only, throwaway tab)

No product code. A failed check ends the work: report the numbers to the user and stop.

**Files:** Create (scratchpad only): `gate.lua`, a 30 s sine WAV at −6 dB if the earlier spike file is gone.

**Produces:** `docs/superpowers/plans/2026-12-16-selected-track-meter-views.md` gains a "Gate result" paragraph under this task with the measured values.

- [ ] **Step 1: Write `gate.lua`.** It opens a new project tab (action 40859), adds a source track named `gate source` with the tone item, adds one hidden track with the Global Constraints settings and a post-fader send, then writes its findings to a text file in the scratchpad. It runs in stages driven by `reaper.defer`, and ends by leaving the tab open for inspection.
- [ ] **Step 2: Check 9 (project stays unmarked).** After adding the hidden track and send, and after moving the send to another new track ten times: `reaper.IsProjectDirty(0)` is 0 and `reaper.Undo_CanUndo2(0)` is nil or unchanged from before. Expected: both hold.
- [ ] **Step 3: Check 6 (undo after close).** With the hidden track present, make two undo points: `reaper.Undo_BeginBlock()` → set the source's `D_VOL` to 0.5 → `reaper.Undo_EndBlock("gate: fader", -1)`, then action 40001 (insert track). Remove the send and the hidden track by API with no undo block. Call `reaper.Undo_DoUndo2(0)` three times, then `reaper.Undo_DoRedo2(0)` three times, counting tracks that carry the tag after each. Expected: 0 every time.
- [ ] **Step 4: Check 5 (no dropout when sends move).** Start playback (action 1007) with the tone looping. For 5 s, read the source's own peak every defer cycle to get the steady level. Then for 10 s remove and re-create the send once every 0.2 s while logging the source's peak each cycle. Expected: the peak never falls more than 1 dB under the steady level. Stop playback (action 1016).
- [ ] **Step 5: Close the tab** with the helper pattern from the earlier spikes (close only if track 1 is named `gate source`; answer "No" to the save prompt), sweep strays, confirm the user's project is the active tab.
- [ ] **Step 6: Record and decide.** Write the "Gate result" paragraph. All three hold → continue. Any fails → stop, tell the user which and with what numbers. Check 5 also needs the user's ears: ask them once, in Task 10, to listen while changing the selection during playback.
- [ ] **Step 7:** Commit the plan file by path: `docs(track-meter): gate result`.

**Gate result (2026-12-16, REAPER 7.86, throwaway tab, closed without saving): check 6 FAILED, work stopped.**

- **Check 9, project stays unmarked: holds.** After adding two source tracks, the hidden track and its send, and moving the send ten times: dirty 0, no undo entry.
- **Check 5, no dropout when sends move: holds as far as a meter can show.** 47 remove-and-recreate moves in 10 s during playback; the source's peak read between -6.0 and -16.1 dB, the same spread as the 5 s before any move (-6.0 to -16.0 dB), no read lower. The hidden track read -6.00 peak / -9.01 RMS. Clicks still need the user's ears.
- **Check 6, undo after close: fails.** With the hidden track present, two undo points were made ("gate: fader", then REAPER's own "Add new track"). The send and hidden track were then removed by API with no undo block (tagged tracks: 0). The first undo brought the hidden track back (tagged tracks: 1); redo kept it. Both undo points had recorded the whole track list, hidden track included.

### Task 2: Shown points, watched point, save on change

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (sections 3, 4, 5, 6)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces:**
- Produces: `POINTS`, `POINT_INFO`, `DEFAULTS` (`show_in=false, show_pre=false, show_post=true, tgt_peak_db=-10.0, tgt_rms_db=-18.0, warn_db=-6.0`), and
  - `Logic.shown_points(state) -> { id, ... }` in signal order
  - `Logic.watched_point(shown) -> id|nil` (the last entry)
  - `Logic.toggle_point(state, id) -> boolean` (false and no change when `id` is the only one on)
  - `persist_changes()` (local; called once per frame at the end of `loop`): writes only keys whose value differs from the last written one
- Stub additions (`load_meter`): `env.ext = {}` (what `GetExtState` answers, keyed `"S_show_in"` etc.), `env.calls = {}` (every `SetExtState` appended as `{ "SetExtState", section, key, value }`; later tasks append other calls the same way).

- [ ] **Step 1: Write the failing tests**

```lua
test("the meter opens on Post-fader only", function()
  local M = load_meter()
  eq(table.concat(M.Logic.shown_points(M.State), ","), "post")
end)

test("shown points come back in signal order", function()
  local M = load_meter()
  M.State.show_in, M.State.show_pre, M.State.show_post = true, true, true
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in,pre,post")
  eq(M.Logic.watched_point({ "in", "pre" }), "pre")
  eq(M.Logic.watched_point({}), nil)
end)

test("the last lit point cannot be switched off", function()
  local M = load_meter()
  eq(M.Logic.toggle_point(M.State, "post"), false)
  eq(M.State.show_post, true)
  eq(M.Logic.toggle_point(M.State, "in"), true)
  eq(M.Logic.toggle_point(M.State, "post"), true)
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
end)

test("the shown points are restored from the saved settings", function()
  local M = load_meter({ ext = { S_show_in = "true", S_show_post = "false" } })
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
end)

test("a setting is saved when it changes and not otherwise", function()
  local M, env = load_meter()
  frame(M, env); env.calls = {}
  frame(M, env)
  eq(#env.calls, 0, "nothing changed, nothing written")
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  eq(env.calls[1][3], "S_show_in"); eq(env.calls[1][4], "true"); eq(#env.calls, 1)
end)
```

`load_meter(opts)` gains an optional table whose fields are copied into `env` before the script loads. A saved state with all three off is treated as the default (Post-fader on).

- [ ] **Step 2:** Run the spec → the five new tests fail (`Logic` is nil).
- [ ] **Step 3: Implement.** Add the constants, the three `State` fields and their names in `PersistStateKeys`, the `Logic` functions, and `persist_changes()`. Remove `reaper.atexit(SaveSettings)` and `SaveSettings`; the first `persist_changes()` call records the loaded values without writing.
- [ ] **Step 4:** Run the spec → all pass. `luacheck .` clean.
- [ ] **Step 5:** Commit script + spec: `feat(track-meter): shown points and save-on-change`.

### Task 3: Metering engine

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (section 7, `loop`)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces:**
- Consumes: `Logic.shown_points`, `POINT_INFO`.
- Produces:
  - `Logic.routing_ops(want, have) -> ops`. `want = { track = handle|nil, is_master = bool, points = { id, ... } }`; `have = { [id] = { src = handle|nil } }` holds every hidden track that exists, shown or not. Ops, in this order: `{ op = "unsend", id }` for a tap that has a `src` and whose point is not wanted or whose `src` differs from the wanted track, `{ op = "add_tap", id }` for a wanted point with no tap, `{ op = "send", id, src }` where a send is wanted and missing. On the master, or with no track, no `send` ops are produced. There is no op that removes a hidden track.
  - `Logic.adopt(tagged) -> owned, duplicates`: `tagged = { { track = handle, point = id }, ... }` in track order; `owned = { [id] = handle }` is the first track of each point, `duplicates = { handle, ... }` the rest (and any track whose tag is not a known point id is left alone).
  - `Engine.metered_track() -> MediaTrack|nil, is_master`: the locked track if valid, else the first selected track (master included) that carries no tag.
  - `Engine.update(now)`: called every frame before measuring, also when the window is not visible. Applies `routing_ops`; holds back `unsend`/`send` until the wanted track has been the same for `RETARGET_DELAY = 0.1` s (point toggles apply at once); on the first frame and on a changed `reaper.GetProjectStateChangeCount(0)` (at most twice a second) reads the tagged tracks, adopts them with `Logic.adopt` (deleting only the duplicates), re-applies the hidden-track settings, and makes again a shown point's tap whose pointer no longer validates; on a changed `reaper.EnumProjects(-1)` removes its sends in the old project if `reaper.ValidatePtr(old, "ReaProject*")` (the hidden tracks stay there) and adopts or makes the hidden tracks of the new one.
  - `Engine.shutdown()`: removes every send it made and leaves the hidden tracks; registered once with `reaper.atexit`.
  - `Engine.error` (string|nil): set to the spec's "Could not add the hidden metering track. Close the meter and open it again." when `reaper.GetTrack` returns nil after the insert.
- Stub additions: `env.tracks` (list answered by `CountTracks`/`GetTrack`; `InsertTrackAtIndex` appends a new table `{ tap = true }`; a test may pre-fill it with `{ tap = true, tag = "post" }` tables to stand for hidden tracks saved in the project), `GetSetMediaTrackInfo_String(track, parm, value, set)` answers `track.name` for `P_NAME` and `track.tag or ""` for the tag key and stores the tag on a set, `GetMediaTrackInfo_Value(track, parm)` answers `66` for `I_VUMODE`, `-1`/`1` for `IP_TRACKNUMBER`, `ValidatePtr(p)` answers `p ~= nil and not p.dead`, `GetProjectStateChangeCount` answers `env.change_count`, `EnumProjects` answers `env.project`, `env.atexit` collects the functions given to `reaper.atexit`. `CreateTrackSend`, `RemoveTrackSend`, `SetTrackSendInfo_Value`, `SetMediaTrackInfo_Value`, `DeleteTrack` only append to `env.calls`. This is call recording with canned answers; it stores nothing about sends.

- [ ] **Step 1: Write the failing tests**

```lua
test("routing: Post-fader on a normal track needs one hidden track and one send", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } }, {})
  eq(#ops, 2); eq(ops[1].op, "add_tap"); eq(ops[1].id, "post")
  eq(ops[2].op, "send"); eq(ops[2].src, "A")
end)

test("routing: a new selection moves the sends and keeps the hidden tracks", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "B", is_master = false, points = { "in", "post" } },
                                  { ["in"] = { src = "A" }, post = { src = "A" } })
  eq(#ops, 4)
  eq(ops[1].op .. ops[2].op .. ops[3].op .. ops[4].op, "unsendunsendsendsend")
end)

test("routing: a point switched off loses its send and keeps its hidden track", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } },
                                  { pre = { src = "A" }, post = { src = "A" } })
  eq(#ops, 1); eq(ops[1].op, "unsend"); eq(ops[1].id, "pre")
  ops = M.Logic.routing_ops({ track = "A", is_master = false, points = { "post" } }, { pre = {}, post = { src = "A" } })
  eq(#ops, 0, "an unused hidden track is left alone")
end)

test("routing: the master gets no sends", function()
  local M = load_meter()
  local ops = M.Logic.routing_ops({ track = "M", is_master = true, points = { "in", "post" } },
                                  { ["in"] = { src = "A" }, post = { src = "A" } })
  eq(#ops, 2); eq(ops[1].op, "unsend"); eq(ops[2].op, "unsend")
end)

test("hidden tracks found in the project are used again, one per point", function()
  local M = load_meter()
  local owned, dup = M.Logic.adopt({ { track = "x", point = "post" }, { track = "y", point = "in" },
                                     { track = "z", point = "post" } })
  eq(owned.post, "x"); eq(owned["in"], "y"); eq(#dup, 1); eq(dup[1], "z")
end)

test("a project that already holds the hidden track gets no second one", function()
  local M, env = load_meter({ tracks = { { tap = true, tag = "post", name = "Fancy Meter: Post-fader (metering only)" } } })
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  for _, c in ipairs(env.calls) do assert(c[1] ~= "InsertTrackAtIndex", "a second hidden track was added") end
  eq(M.Engine.taps.post.track, env.tracks[1])
end)

test("a hidden track is set up as the design says", function()
  local M, env = load_meter()
  env.selected = { name = "Vox" }
  for _ = 1, 6 do frame(M, env) end   -- 0.2 s: past the retarget delay
  local set = {}
  for _, c in ipairs(env.calls) do if c[1] == "SetMediaTrackInfo_Value" then set[c[3]] = c[4] end end
  eq(set.B_MAINSEND, 0); eq(set.B_SHOWINTCP, 0); eq(set.B_SHOWINMIXER, 0)
  eq(set.B_SOLO_DEFEAT, 1); eq(set.I_VUMODE, 68); eq(set.D_VOL, 1)
  local send = {}
  for _, c in ipairs(env.calls) do if c[1] == "SetTrackSendInfo_Value" then send[c[5]] = c[6] end end
  eq(send.I_SENDMODE, 0); eq(send.I_MIDIFLAGS, 31)
  for _, c in ipairs(env.calls) do assert(c[1] ~= "Undo_BeginBlock", "no undo block") end
end)

test("sends wait for the selection to settle", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  env.calls = {}
  env.selected = { name = "B" }
  frame(M, env)                      -- 33 ms after the change
  for _, c in ipairs(env.calls) do assert(c[1] ~= "CreateTrackSend", "too early") end
  for _ = 1, 4 do frame(M, env) end  -- 167 ms
  local made = 0
  for _, c in ipairs(env.calls) do if c[1] == "CreateTrackSend" then made = made + 1 end end
  eq(made, 1)
end)

test("sends follow the selection while the window is hidden", function()
  local M, env = load_meter()
  env.visible = false
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  local made = 0
  for _, c in ipairs(env.calls) do if c[1] == "CreateTrackSend" then made = made + 1 end end
  eq(made, 1)
end)

test("a hidden metering track is never metered", function()
  local M, env = load_meter()
  env.selected = { name = "Fancy Meter: Post-fader", tag = "post" }
  frame(M, env)
  eq(M.Engine.metered_track(), nil)
end)

test("a deleted metered track is dropped without an error", function()
  local M, env = load_meter()
  local a = { name = "A" }
  env.selected = a
  for _ = 1, 6 do frame(M, env) end
  a.dead = true; env.selected = nil; env.change_count = 2
  for _ = 1, 6 do frame(M, env) end
  eq(M.Engine.metered_track(), nil)
end)

test("a hidden track that vanished is rebuilt", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  M.Engine.taps.post.track.dead = true
  env.change_count = 2; env.calls = {}
  env.now = env.now + 1
  for _ = 1, 6 do frame(M, env) end
  local inserted = 0
  for _, c in ipairs(env.calls) do if c[1] == "InsertTrackAtIndex" then inserted = inserted + 1 end end
  eq(inserted, 1)
end)

test("closing removes the sends and keeps the hidden tracks", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  for _ = 1, 6 do frame(M, env) end
  env.calls = {}
  for _, fn in ipairs(env.atexit) do fn() end
  local unsent = 0
  for _, c in ipairs(env.calls) do
    assert(c[1] ~= "DeleteTrack", "a hidden track was deleted on close")
    if c[1] == "RemoveTrackSend" then unsent = unsent + 1 end
  end
  eq(unsent, 2)
end)
```

- [ ] **Step 2:** Run the spec → the new tests fail (`routing_ops` nil, no engine calls).
- [ ] **Step 3: Implement** `Logic.routing_ops`, `Logic.adopt`, then the `Engine` table. The stub's `GetTrackNumSends(tap, -1)` answers 1 for a tap the engine has sent to and 0 otherwise, read from the engine's own `Engine.taps[id].src` through a flag the test sets (`tap.has_recv`), so nothing about sends is stored by the stub itself; simpler still, the engine tracks `src` itself and calls `RemoveTrackSend(tap, -1, 0)` once per tap that has one. Hidden tracks are inserted with `reaper.InsertTrackAtIndex(reaper.CountTracks(0), false)`; if the track before it leaves a folder open (the sum of `I_FOLDERDEPTH` over all tracks is above 0), set the new track's `I_FOLDERDEPTH` so it is not left as an unclosed child and verify in Task 10 check 8. Sends are found for removal by walking the tap's receives (`reaper.GetTrackNumSends(tap, -1)`, `reaper.RemoveTrackSend(tap, -1, i)`), so nothing depends on send indexes of the user's track. The lock keeps `State.locked_track` plus its GUID (`reaper.GetTrackGUID`) and is validated each frame.
- [ ] **Step 4:** Call `Engine.update(now)` in `loop` in place of the old track-resolve block; keep `State.last_active_track` as the metered track. Run the spec → all pass; fix the existing tests that set `env.selected` only where their assertions moved. `luacheck .` clean.
- [ ] **Step 5:** Commit script + spec: `feat(track-meter): hidden metering tracks follow the selection`.

### Task 4: Measuring per point, real RMS, watched point

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (section 8, `loop`)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces:**
- Consumes: `Engine.taps`, `Engine.metered_track`, `Logic.shown_points`, `Logic.watched_point`.
- Produces:
  - `State.points[id]` records (see File Structure), created for every id at load, reset by `reset_point(p)`.
  - `measure_point(p, peak_l, peak_r, rms_l, rms_r, dt, now, is_playing, is_warming_up)` (local): the existing falloff, smoothing (`rms_alpha`), wake-from-silence snap, Max hold and rolling history, per record. A loudness of 0 gives `-150`; the `peak * 0.7071` fallback is deleted.
  - Readings: a shown point reads `reaper.Track_GetPeakInfo(tap.track, ch)` for ch 0, 1, 1024, 1025; on the master, `post` reads the master track itself and `in` / `pre` are not measured.
  - `State.watched` (id|nil). Clip logging and the two balance values use the watched point only. When `State.watched` changes: clip log, clip count and `last_clip_time` reset and the status line gets `"Clip count cleared: now watching <label>."` (not on the first frame).
  - A point that is switched off: `reset_point`.
- Stub: `Track_GetPeakInfo(track, ch)` answers `(track and track.tap and env.tap_levels[track.tag] or env.levels)[ch] or 0`; `env.tap_levels = { ["in"] = {...}, pre = {...}, post = {...} }` defaulting to `env.levels` when a point has no entry.

- [ ] **Step 1: Move the ten existing tests** to the new names: `M.State.num_peak_max` → `M.State.points.post.max_peak`, `num_rms_max` → `points.post.max_rms`, `rms_smooth_l/r` → `points.post.rms_l/r`. Each test that plays a level runs six frames first so the send exists. Their expected numbers do not change.
- [ ] **Step 2: Write the failing tests**

```lua
test("each shown point reads its own hidden track", function()
  local M, env = load_meter()
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  env.tap_levels = {
    ["in"] = { [0] = amp(-6),    [1] = amp(-12),   [1024] = amp(-9.01),  [1025] = amp(-15.01) },
    pre    = { [0] = amp(-26.07), [1] = amp(-32.07), [1024] = amp(-29.08), [1025] = amp(-35.08) },
    post   = { [0] = amp(-38.07), [1] = amp(-44.07), [1024] = amp(-41.08), [1025] = amp(-47.08) },
  }
  for _ = 1, 8 do frame(M, env) end
  near(M.State.points["in"].max_peak, -6.0, 0.01)
  near(M.State.points.pre.max_peak, -26.07, 0.01)
  near(M.State.points.post.max_peak, -38.07, 0.01)
  near(M.State.points["in"].rms_l, -9.01, 0.01)
  near(M.State.points.post.rms_l, -41.08, 0.01)
end)

test("RMS is never derived from the peak", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.levels = { [0] = amp(-6), [1] = amp(-6), [1024] = 0, [1025] = 0 }
  for _ = 1, 8 do frame(M, env) end
  near(M.State.points.post.max_peak, -6, 0.01)
  near(M.State.points.post.rms_l, -150, 0.01)
end)

test("the master is read from its own meter, Post-fader only", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.master_selected = true
  env.levels = { [0] = amp(-3), [1] = amp(-3), [1024] = amp(-14), [1025] = amp(-14) }
  for _ = 1, 8 do frame(M, env) end
  near(M.State.points.post.max_peak, -3, 0.01)
  near(M.State.points["in"].max_peak, -150, 0.01)
end)

test("clips are counted at the watched point only", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  env.play_state = 1
  env.tap_levels = { ["in"] = OVER, post = QUIET }
  for i = 1, 40 do env.play_pos = i / 30; frame(M, env) end
  eq(M.State.watched, "post"); eq(M.State.clip_count, 0)
end)

test("the clip count clears when the watched point changes", function()
  local M, env = load_meter()
  env.selected = { name = "A" }
  env.play_state = 1
  env.tap_levels = { post = OVER, ["in"] = QUIET }
  for i = 1, 40 do env.play_pos = i / 30; frame(M, env) end
  assert(M.State.clip_count > 0)
  M.Logic.toggle_point(M.State, "in"); M.Logic.toggle_point(M.State, "post")
  frame(M, env)
  eq(M.State.watched, "in"); eq(M.State.clip_count, 0)
  eq(M.State.status.text, "Clip count cleared: now watching Input.")
end)

test("a point that is switched off forgets its holds", function()
  local M, env = load_meter()
  M.State.show_in = true
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 8 do frame(M, env) end
  M.Logic.toggle_point(M.State, "in")
  frame(M, env)
  near(M.State.points["in"].max_peak, -150, 0.01)
end)
```

- [ ] **Step 3:** Run the spec → the new tests fail, the moved ones fail on the missing `points` table.
- [ ] **Step 4: Implement.** Replace the flat measuring fields in `State` (`peak_max_l/r`, `rms_smooth_l/r`, `num_peak_max`, `num_rms_max`, `audio_history`, `roll_*`, `disp_roll_*`) with the per-point records; the R and C key handlers and the play-start and track-change resets loop over `POINTS`.
- [ ] **Step 5:** Run the spec → all pass. `luacheck .` clean. The old drawing code may read `State.points[State.watched or "post"]` until Task 8 replaces it.
- [ ] **Step 6:** Commit script + spec: `feat(track-meter): real RMS per point from the hidden tracks`.

### Task 5: Status line and display logic

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (section 6)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces (all plain functions, no `reaper` calls except where named):**
- `set_status(text, now)` (local): `State.status = { text = text, until_time = now + 3 }`.
- `Logic.standing_note(info) -> string|nil`. `info = { is_master, shown = { id, ... }, has_instrument, armed_unmonitored }`. First match wins: master with `post` not shown → `"Master track: turn on Post-fader to meter it."`; master with `in` or `pre` shown → `"Master track: only Post-fader is available."`; `has_instrument` and `in` shown → `"Instrument track: Input meters audio only, MIDI is not shown."`; `armed_unmonitored` and `in` shown → `"Turn on record monitoring to meter live input."`; else nil. `has_instrument` comes from `reaper.TrackFX_GetInstrument(track) >= 0`; `armed_unmonitored` from `I_RECARM == 1 and I_RECMON == 0`, and is passed as false unless Task 10 check 4 shows the Input tap is silent in that state.
- `Logic.status_text(state, info, now) -> string`: the transient text while `now < until_time`, else the standing note, else `""`.
- `Logic.point_available(id, is_master) -> boolean` (`post` only on the master).
- `Logic.fmt_db(v, decimals) -> string`: `"-inf"` at or below −140; `"+%.1f"` above 0; `decimals` 1 (default) or 0.
- `Logic.to_target(roll_db, target_db, target_on) -> string`: `"–"` when the target is off or `roll_db <= -140`; else the signed difference with one decimal (`"+2.6"`, `"-1.0"`, `"0.0"`).
- `Logic.zone_edges(target_db, target_on, warn_db) -> caution_from, over_from`: target on → `target_db + 1`, `target_db + 3`; off → `warn_db`, nil. An edge at or above 0 is returned as nil (red takes over at 0).
- `Logic.snap_target(db, fine, db_min, db_max) -> number`: steps of 0.5 (0.1 when `fine`), clamped to the range.
- `Logic.readout_size(col_w, w_large, w_default, w_small) -> "large"|"default"|"small", decimals`: the first size whose measured width of `"-88.8"` fits; if `w_small` does not fit, `"small", 0`.
- `Logic.show_row_form(avail_w, w_label_full, w_full) -> "label"|"full"|"short"`.
- `Logic.layout_mode(avail_h, needed_h) -> "stack"|"strip"` (`"strip"` when `avail_h < needed_h`).
- `Logic.clip_label(n, short) -> string`: `"0 clips"`, `"1 clip"`, `"12 clips"`; `short` → the number only.
- `Logic.balance_text(db) -> string`: `"Centred"` within ±0.05, else `"Left by 0.4 dB"` / `"Right by 0.4 dB"`.

- [ ] **Step 1: Write the failing tests**

```lua
test("status notes use the design's words, first match first", function()
  local L = load_meter().Logic
  eq(L.standing_note({ is_master = true, shown = { "in" } }), "Master track: turn on Post-fader to meter it.")
  eq(L.standing_note({ is_master = true, shown = { "in", "post" } }), "Master track: only Post-fader is available.")
  eq(L.standing_note({ is_master = true, shown = { "post" } }), nil)
  eq(L.standing_note({ shown = { "in", "post" }, has_instrument = true }),
     "Instrument track: Input meters audio only, MIDI is not shown.")
  eq(L.standing_note({ shown = { "post" }, has_instrument = true }), nil)
  eq(L.standing_note({ shown = { "in" }, armed_unmonitored = true }), "Turn on record monitoring to meter live input.")
end)

test("a short message shows for three seconds, then the standing note returns", function()
  local M = load_meter()
  local info = { is_master = true, shown = { "in", "post" } }
  M.State.status = { text = "Holds reset.", until_time = 103 }
  eq(M.Logic.status_text(M.State, info, 102.9), "Holds reset.")
  eq(M.Logic.status_text(M.State, info, 103.1), "Master track: only Post-fader is available.")
  eq(M.Logic.status_text(M.State, { shown = { "post" } }, 103.1), "")
end)

test("levels are written the REAPER way", function()
  local L = load_meter().Logic
  eq(L.fmt_db(-150), "-inf"); eq(L.fmt_db(-38.14), "-38.1"); eq(L.fmt_db(1.04), "+1.0"); eq(L.fmt_db(-38.14, 0), "-38")
  eq(L.to_target(-15.4, -18, true), "+2.6"); eq(L.to_target(-19, -18, true), "-1.0")
  eq(L.to_target(-19, -18, false), "–"); eq(L.to_target(-150, -18, true), "–")
  eq(L.clip_label(0), "0 clips"); eq(L.clip_label(1), "1 clip"); eq(L.clip_label(12, true), "12")
  eq(L.balance_text(0.02), "Centred"); eq(L.balance_text(-0.4), "Left by 0.4 dB"); eq(L.balance_text(0.4), "Right by 0.4 dB")
end)

test("bar colours follow the target, red only from 0 dB", function()
  local L = load_meter().Logic
  local c, o = L.zone_edges(-18, true, -6);  eq(c, -17); eq(o, -15)
  c, o = L.zone_edges(-18, false, -6);       eq(c, -6);  eq(o, nil)
  c, o = L.zone_edges(-2, true, -6);         eq(c, -1);  eq(o, nil)
  c, o = L.zone_edges(-0.5, true, -6);       eq(c, nil); eq(o, nil)
end)

test("the target snaps and stays inside the range", function()
  local L = load_meter().Logic
  eq(L.snap_target(-17.8, false, -60, 0), -18.0)
  near(L.snap_target(-17.84, true, -60, 0), -17.8, 1e-9)
  eq(L.snap_target(4, false, -60, 0), 0); eq(L.snap_target(-90, false, -60, 0), -60)
end)

test("readouts and labels shrink with the width", function()
  local L = load_meter().Logic
  local size, dec = L.readout_size(60, 44, 36, 28); eq(size, "large"); eq(dec, 1)
  size, dec = L.readout_size(40, 44, 36, 28);       eq(size, "default"); eq(dec, 1)
  size, dec = L.readout_size(30, 44, 36, 28);       eq(size, "small"); eq(dec, 1)
  size, dec = L.readout_size(24, 44, 36, 28);       eq(size, "small"); eq(dec, 0)
  eq(L.show_row_form(330, 250, 210), "label"); eq(L.show_row_form(230, 250, 210), "full")
  eq(L.show_row_form(200, 250, 210), "short")
  eq(L.layout_mode(600, 400), "stack"); eq(L.layout_mode(120, 400), "strip")
  eq(L.point_available("in", true), false); eq(L.point_available("post", true), true)
end)
```

- [ ] **Step 2:** Run the spec → the six tests fail on nil functions.
- [ ] **Step 3: Implement** the functions in section 6. Delete `GetReadoutStr` once nothing calls it (Task 8 removes the last caller; until then it may delegate to `Logic.fmt_db`).
- [ ] **Step 4:** Run the spec → all pass. `luacheck .` clean.
- [ ] **Step 5:** Commit script + spec: `feat(track-meter): status notes and display logic`.

### Task 6: Window size tokens

**Files:**
- Modify: `_lib/theme.lua` (section "6. DESIGN TOKENS — LAYOUT", after the `modal_*` rows, and the LAYOUT TOKENS lines of the API quick reference at the top)
- Test: `docs/superpowers/tests/track_meter_spec.lua` (not `theme_spec.lua`: it holds the user's uncommitted work and one known failing test of theirs)

- [ ] **Step 1: Write the failing test**

```lua
test("the theme has the meter window sizes", function()
  local L = load_meter().Theme.layout
  eq(L.win_meter.w, 360); eq(L.win_meter.h, 720)
  eq(L.win_meter_min.w, 240); eq(L.win_meter_min.h, 140)
end)
```

- [ ] **Step 2:** Run → fails (`win_meter` nil).
- [ ] **Step 3:** Add `win_meter = { w = 360, h = 720 }` and `win_meter_min = { w = 240, h = 140 }` with a one-line comment (first-use and minimum size of a tall instrument window).
- [ ] **Step 4:** Run the meter spec → pass. Run `lua docs/superpowers/tests/theme_spec.lua` → the same single failure as before this task ("canvas: contrast, all three palettes") and no new one. `lua docs/superpowers/tests/pitch_correct_spec.lua` → still passes.
- [ ] **Step 5:** Commit `_lib/theme.lua` + spec: `feat(theme): meter window size tokens`.

### Task 7: Main window shell on the theme

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (sections 2, 3, 9, 10, 13)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces:**
- Consumes: everything in `Logic`, `State.status`, `Engine.error`, `POINT_INFO`.
- Produces: `draw_main_window(now, dt, info) -> open` (local), where `info = { track, is_master, name, number, color, shown, watched, has_instrument, armed_unmonitored }`; inside it the regions in spec order: header, track row, Show row, status line, then a call to `draw_meter_area(...)` which Task 8 fills (in this task it draws the empty or error text only). `open_options_menu()` / `draw_options_menu()` (local) shared by the gear and the right-click.
- Stub: `ImGui_Key_*` and `ImGui_Mod_*` answer distinct integers (mods as high bits so `mod | key` works), `ImGui_InputFlags_Repeat` answers 1, `ImGui_Shortcut(ctx, chord, flags)` answers true when `env.shortcuts[chord]` is set, or when `env.held[chord]` is set and `flags` has the repeat bit; `ImGui_Text`, `ImGui_TextColored`, `ImGui_Button` and `ImGui_DrawList_AddText` also append their text to `env.texts`; `ImGui_Button(ctx, label)` answers true when `env.click == label` up to the `###`/`##`; `ImGui_IsWindowDocked` answers `env.docked`; `Main_OnCommand` and `SetToggleCommandState` append to `env.calls`; `get_action_context` answers `false, "", 0, 1`; `GetResourcePath` answers a folder that does not exist, so the Space binding falls back to 40044. `Theme` is the real library running on the stub: for the numeric answers its widgets need (frame height, text sizes, cursor positions, content region), copy the answers from `docs/superpowers/tests/reaper_stub.lua`, the stub `theme_spec.lua` already uses, instead of inventing new ones.

Decisions:
- Bootstrap: `require("utils")` too; `Utils.init_toolbar_toggle()` once in `main()`. Fonts: `Theme.create_fonts(ctx)` + `Theme.attach_fonts(ctx, fonts)`; the four `ImGui_CreateFont` fonts stay only for the Recent Clips and Meter Settings windows.
- Window: `reaper.ImGui_SetNextWindowSize(ctx, L.win_meter.w, L.win_meter.h, reaper.ImGui_Cond_FirstUseEver())`, `reaper.ImGui_SetNextWindowSizeConstraints` with `L.win_meter_min`, flags `NoCollapse | NoNavInputs`, lifecycle exactly as the house recipe (`Theme.push_font` → `Theme.push` → `Begin` → body → `End` inside `if visible` → `Theme.pop` → `Theme.pop_font`). Cache `reaper.ImGui_IsWindowDocked(ctx)` right after `Begin`.
- Header: `Theme.header(ctx, { title = "TRACK METER", fonts = fonts, show_close = not docked, close_tooltip = docked and "Close. The hidden Fancy Meter tracks stay in the project." or "Close (Esc). The hidden Fancy Meter tracks stay in the project.", right_widgets = gear })`; the gear is `Theme.icon_btn(ctx, "options", Theme.icons.gear, { preset = L.icon_target })` with tooltip `"Meter options"`.
- Track row: colour chip (draw list, `L.lg`), name as `"<number> · <name>"` (master: `"MASTER"`), clipped with `"…"` and a tooltip when cut; `Theme.toggle_button(ctx, "lock", "Lock", State.is_locked)`; clip count `Theme.toggle_button(ctx, "clips", Logic.clip_label(n, short), n > 0, { active_bg = P.red })` toggling `State.show_clip_log` (the Recent Clips window no longer force-closes at 0).
- Show row: `Theme.toggle_button` per point, label by `Logic.show_row_form`; a point that is not available is wrapped in `BeginDisabled`; a refused toggle posts `"At least one level stays on."`.
- Status line: `Logic.status_text`, `P.text_dim`, small font, always one line high.
- Keys (all through `reaper.ImGui_Shortcut`, no repeat flag, skipped while a popup is open or an item is active): `1` `2` `3` toggle Input / Pre-fader / Post-fader, `L`, `B`, `M`, `R` (status `"Holds reset."`), `C` (status `"Clips and holds cleared."`). Esc per the HC5 recipe: closes the window only when not docked. Space per the HC6 recipe: port the `reaper-kb.ini` reader from `Pitch/Fancy_Pitch Correct.lua` (the block that starts at the comment "The bindings are read once, at startup, from reaper-kb.ini"), fallback 40044, chords plain / Shift / Ctrl / Alt.
- Options menu (`BeginPopup`, id `"options"`): `MenuItem` rows in the spec's order with their shortcut letters; the two target rows show `Logic.fmt_db(level) .. " dB"`; then `Theme.settings_widget(ctx)`; then `"Settings…"` setting `State.show_settings = true`. If `Theme.settings_widget` cannot draw inside a popup (seen in real REAPER in Task 10), use two `MenuItem`s calling `Theme.set_mode`.
- Empty and error text in the meter area: `"Select a track to meter it."`; `Engine.error` when set.
- A locked track that no longer validates: Lock off and status `"Locked track was removed."`.
- `info.has_instrument` and `info.armed_unmonitored` are read when the metered track or the project change count changes, not every frame.
- Delete from the file: the hamburger button, the header pill and hand-drawn lock, the Scale combo under the meters, the dim overlay, `DrawTooltip` calls in the main window (use `Theme.tooltip` gated by `reaper.ImGui_IsItemHovered(ctx, reaper.ImGui_HoveredFlags_ForTooltip())`).

- [ ] **Step 1: Rewrite the two keyboard tests** for `Shortcut`: "a letter shortcut with a modifier held does nothing" sets `env.shortcuts[reaper.ImGui_Mod_Ctrl() | reaper.ImGui_Key_L()] = true` and expects `is_locked` false; "holding L toggles the lock once" sets `env.shortcuts[key] = true` for one frame, then `env.held[key] = true` for five frames, and expects one toggle.
- [ ] **Step 2: Write the failing tests**

```lua
test("with no track the window says what to do", function()
  local M, env = load_meter({ visible = true })
  frame(M, env)
  assert(table.concat(env.texts, "|"):find("Select a track to meter it.", 1, true))
end)

test("keys 1, 2 and 3 switch the points", function()
  local M, env = load_meter({ visible = true })
  env.shortcuts = { [reaper.ImGui_Key_1()] = true }
  frame(M, env); env.shortcuts = {}
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in,post")
  env.shortcuts = { [reaper.ImGui_Key_3()] = true }
  frame(M, env); env.shortcuts = {}
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
  env.shortcuts = { [reaper.ImGui_Key_1()] = true }
  frame(M, env)
  eq(table.concat(M.Logic.shown_points(M.State), ","), "in")
  eq(M.State.status.text, "At least one level stays on.")
end)

test("Space goes to REAPER's transport", function()
  local M, env = load_meter({ visible = true })
  env.shortcuts = { [reaper.ImGui_Key_Space()] = true }
  frame(M, env)
  local sent
  for _, c in ipairs(env.calls) do if c[1] == "Main_OnCommand" then sent = c[2] end end
  eq(sent, 40044)
end)

test("Esc closes a floating window and leaves a docked one", function()
  local M, env = load_meter({ visible = true, docked = true })
  env.shortcuts = { [reaper.ImGui_Key_Escape()] = true }
  frame(M, env)
  eq(env.deferred, true, "docked: the loop goes on")
  env.docked = false; env.deferred = false
  frame(M, env)
  eq(env.deferred, false, "floating: the loop ends")
end)

test("the main window pushes no colour of its own making", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  frame(M, env)
  for _, p in ipairs(env.pushed) do
    assert(p[2] ~= M.VisualSettings.Color_Background, "old window background still pushed")
  end
end)

test("a locked track that is removed unlocks the meter and says so", function()
  local M, env = load_meter({ visible = true })
  local a = { name = "A" }
  env.selected = a
  env.shortcuts = { [reaper.ImGui_Key_L()] = true }
  frame(M, env); env.shortcuts = {}
  eq(M.State.is_locked, true)
  a.dead = true; env.selected = nil; env.change_count = 2
  frame(M, env)
  eq(M.State.is_locked, false)
  eq(M.State.status.text, "Locked track was removed.")
end)

test("the master note shows in the status line", function()
  local M, env = load_meter({ visible = true, master_selected = true })
  M.State.show_in = true
  frame(M, env)
  assert(table.concat(env.texts, "|"):find("Master track: only Post-fader is available.", 1, true))
end)
```

The stub's `defer` sets `env.deferred = true`; `frame` clears it before calling `M.loop()`. The last existing test ("the settings tabs get their own colours") opens Settings with `M.State.show_settings = true`, as now.

- [ ] **Step 3:** Run the spec → the new tests fail.
- [ ] **Step 4: Implement** as decided above.
- [ ] **Step 5:** Run the spec → all pass. `luacheck .` clean.
- [ ] **Step 6:** Commit script + spec: `feat(track-meter): main window shell on the shared theme`.

### Task 8: Meter area

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (sections 3 `UI`, 9, 10)
- Test: `docs/superpowers/tests/track_meter_spec.lua`

**Interfaces:**
- Consumes: `State.points`, `Logic.*`, `draw_options_menu`.
- Produces: `draw_meter_area(dl, x, y, w, h, info, fonts)`; inside it `draw_group(dl, rect, id, p, sizes)`, `draw_pair(dl, rect, kind, p)` (`kind` = `"peak"` | `"rms"`), `draw_gutter(dl, rect)`, `draw_balance(dl, rect, info)` (the existing `DrawBalanceMeter` math, recoloured). `UI` table of derived sizes, built once from `Theme.layout` (`pair_gap = L.xs`, `kind_gap = L.md`, `group_gap = L.lg`, `region_gap = L.md`, `min_meter_h = L.xxxl * 4`).

Decisions:
- Layout: `Logic.layout_mode(avail_h, needed_h)` where `needed_h` is the sum of the stacked regions at `UI.min_meter_h`. Stack: gutter then groups left to right, readout block above the bars. Strip: track row, Show row and status line in a left column sized to the Show row; groups side by side with readouts to the right of the bars; no balance, no TGT row, no L / R captions; ticks 0, −12, −24, −48.
- Group: caption (`POINT_INFO[id].caption`; at `"short"` Show-row form use the upper-cased short label), column heads `"PEAK"` / `"RMS"` (`"PK"` / `"RMS"` when the column is narrower than the measured `"PEAK"`), readout rows MAX and rolling (label = rolling window as `"3 S"`), TGT row only while either target is on.
- Gutter: `"dB"`, then the row labels, then tick labels at 0, −6, −12, −18, −24, −36, −48, −60 that fall inside `State.peak_db_min .. State.peak_db_max` (one range for PEAK and RMS; `State.rms_db_min/max` are removed).
- Readouts: size from `Logic.readout_size` using widths measured with `reaper.ImGui_CalcTextSize` in each font; bold; one `InvisibleButton` per column covering both rows: click → that column's Max to `-150` and the rolling window restarted; hover face `P.hover`; tooltip from the copy deck with the rolling seconds filled in.
- Bars: track `P.well`; fill in segments split at `Logic.zone_edges(...)` and 0 dB: `P.green`, `P.yellow`, `P.orange`, `P.red`. PEAK pairs use the peak target and `DEFAULTS.warn_db`, RMS pairs the RMS target. Rolling-hold line `P.text` at `p.disp_roll_peak` / `p.disp_roll_rms`. Y mapping stays `GetYForDb` with `State.meter_scale_mode`.
- Target, per pair, one `InvisibleButton` over the pair: drag sets `State.tgt_<kind>_db = Logic.snap_target(GetDbForY(mouse_y), ctrl, min, max)` and turns the target on; a click on a pair whose target is off turns it on at that level; Ctrl/Cmd held (`reaper.ImGui_GetKeyMods(ctx) & reaper.ImGui_Mod_Ctrl()`) = fine; double-click → `DEFAULTS.tgt_<kind>_db`; Ctrl/Cmd-click released without dragging opens a small popup with `reaper.ImGui_InputDouble` (commit on Enter, as the HC3 recipe); right-click opens the options menu; `reaper.ImGui_SetMouseCursor(ctx, reaper.ImGui_MouseCursor_ResizeNS())` while hovered; tooltip from the copy deck with `Cmd` or `Ctrl` by `reaper.GetOS()`. The line is drawn on that kind's pair in every group in `P.accent` with a small triangle at its left end; the first shown group also draws the value plate (`P.panel`, `Logic.fmt_db`).
- Master: a group whose point is not available draws its frame and `"The master track has no input level."` / `"The master track has no pre-fader level."`.
- Balance: caption `"STEREO BALANCE · " .. caption of the watched point` (short: `"BALANCE · " ..` short label upper-cased), text `Logic.balance_text(State.balance_val)`, drawn when `State.show_balance_meter` and the layout is stack.
- Delete: `DrawStereoMeterPair`, `DrawThickText`, the old target handle code, `VisualSettings.Meter_*`, `Header_Height`, `Window_Padding`, `State.column_gap`, `State.meter_width`, `State.tgt_marker_*` and their persistence keys.

- [ ] **Step 1: Write the failing tests** (the stub answers `ImGui_GetWindowWidth` / `ImGui_GetContentRegionAvail` from `env.win_w`, `env.win_h`, default 360 × 720; `ImGui_InvisibleButton(ctx, id)` answers true when `env.click == id`)

```lua
local function drawn(env) return "|" .. table.concat(env.texts, "|") .. "|" end

test("each shown point draws its own captioned group", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|INPUT|", 1, true) and t:find("|PRE-FADER|", 1, true) and t:find("|POST-FADER|", 1, true))
  assert(t:find("STEREO BALANCE · POST-FADER", 1, true))
end)

test("readouts show the level of their own point", function()
  local M, env = load_meter({ visible = true })
  M.State.show_in = true
  env.selected = { name = "A" }
  env.tap_levels = { ["in"] = { [0] = amp(-6), [1] = amp(-6), [1024] = amp(-9), [1025] = amp(-9) },
                     post = { [0] = amp(-38.1), [1] = amp(-38.1), [1024] = amp(-41.1), [1025] = amp(-41.1) } }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|-6.0|", 1, true) and t:find("|-38.1|", 1, true))
end)

test("the target row appears only while a target is on", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  assert(not drawn(env):find("|TGT|", 1, true))
  M.State.tgt_rms_active = true
  env.texts = {}; frame(M, env)
  assert(drawn(env):find("|TGT|", 1, true))
end)

test("on the master, Input says why it is empty", function()
  local M, env = load_meter({ visible = true, master_selected = true })
  M.State.show_in = true
  frame(M, env)
  assert(drawn(env):find("The master track has no input level.", 1, true))
end)

test("a click on a column's readouts resets its holds", function()
  local M, env = load_meter({ visible = true })
  env.selected = { name = "A" }
  env.levels = QUIET
  for _ = 1, 8 do frame(M, env) end
  env.click = "readout_post_peak"
  frame(M, env)
  near(M.State.points.post.max_peak, -150, 0.01, "peak Max restarted (measuring runs before drawing)")
  assert(M.State.points.post.max_rms > -100, "the RMS column keeps its Max")
end)

test("a short, wide window uses the strip layout and still draws every group", function()
  local M, env = load_meter({ visible = true, win_w = 1200, win_h = 150 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A" }
  for _ = 1, 8 do frame(M, env) end
  env.texts = {}; frame(M, env)
  local t = drawn(env)
  assert(t:find("|INPUT|", 1, true) and t:find("|POST-FADER|", 1, true))
  assert(not t:find("BALANCE", 1, true))
end)

test("a narrow window draws without an error at three points", function()
  local M, env = load_meter({ visible = true, win_w = 260, win_h = 900 })
  M.State.show_in, M.State.show_pre = true, true
  env.selected = { name = "A long track name that will not fit" }
  for _ = 1, 8 do frame(M, env) end
end)
```

The readout button ids are `"readout_<id>_<kind>"`; the pair ids `"pair_<id>_<kind>"`.

- [ ] **Step 2:** Run the spec → the new tests fail.
- [ ] **Step 3: Implement** as decided above.
- [ ] **Step 4:** Run the spec → all pass. `luacheck .` clean (no unused leftovers).
- [ ] **Step 5:** Commit script + spec: `feat(track-meter): meter groups per point with shared target lines`.

### Task 9: Settings rows, header, changelog

**Files:**
- Modify: `Metering/Fancy_Selected Track Meter.lua` (section 12, header), `CHANGELOG.md`
- Test: `docs/superpowers/tests/track_meter_spec.lua`

- [ ] **Step 1: Write the failing test** (the stub's `ImGui_BeginTabItem` answers true so every tab draws; `ImGui_ColorEdit4`, `ImGui_SliderDouble`, `ImGui_SliderInt`, `ImGui_Combo`, `ImGui_Checkbox` append their label, cut at `##`, to `env.texts`)

```lua
test("Settings lists only what still does something", function()
  local M, env = load_meter({ visible = true })
  M.State.show_settings = true
  frame(M, env)
  local t = "|" .. table.concat(env.texts, "|") .. "|"
  for _, gone in ipairs({ "Safe Zone", "Warning Zone", "Clip Zone", "Target Line", "Meter Background",
                          "Window Background", "Unselected Dim Opacity", "Column Gap (px)",
                          "Marker Size", "Box Indent (px)", "Box Opacity" }) do
    assert(not t:find("|" .. gone .. "|", 1, true), gone .. " is still in Settings")
  end
  assert(t:find("|Meter Range|", 1, true) and t:find("|Min dB|", 1, true) and t:find("|Max dB|", 1, true))
  assert(t:find("1 / 2 / 3 : Show or hide Input / Pre-fader / Post-fader.", 1, true))
  assert(t:find("RMS is measured by REAPER; its window follows REAPER's own meter setting.", 1, true))
end)
```

- [ ] **Step 2:** Run → fails.
- [ ] **Step 3: Implement.** Appearance: remove the "Meter Colors" heading and six pickers, "Unselected Dim Opacity", the "Layout" heading and "Column Gap (px)"; "Reset All Colors to Default" resets the three tab colours only. Level Meters: heading "Meter Range" with "Min dB" / "Max dB" bound to `State.peak_db_min/max`, the RMS range sliders removed, the RMS note under Smoothing. Target Markers: remove the Appearance block. Shortcuts: the lines of the spec's Copy deck row "Settings changes" replace the old mouse lines; keep R, C, B, M, L. Remove the now-unused `VisualSettings` colours and their `PersistVisualKeys` entries, keeping what the two secondary windows still read as fixed values.
- [ ] **Step 4:** Header: `@version 10.0.0`; `@changelog` lines: `+ Real RMS, measured by REAPER (no longer the peak minus 3 dB)` · `+ Input, Pre-fader and Post-fader levels, one, two or three at a time (keys 1 / 2 / 3)` · `+ Main window follows the Fancy theme; options menu on the gear or a right-click` · `+ Esc closes the floating window; Space plays and stops` · `- Meter colour pickers, column gap, marker size and the separate RMS range`; `@about` gains "Input and output levels are read through hidden metering tracks that exist only while the meter is open." `@provides` unchanged.
- [ ] **Step 5:** `CHANGELOG.md`: a first bullet under `## [Unreleased]` for "Fancy Selected Track Meter v10.0.0" saying the same in plain sentences, and removing the line of the v9.67.3 entry that says the RMS meter is unchanged. Do not commit this file.
- [ ] **Step 6:** Run the spec → all pass. `luacheck .` clean. `python3 .agents/skills/ai-skeptic-reviewer/scripts/overlay_check.py` → no FAIL for the meter script (a CHANGELOG or uncommitted-file note caused by the user's own pending work is reported, not fixed).
- [ ] **Step 7:** Commit script + spec: `feat(track-meter): v10.0.0, input and output levels with real RMS`.

### Task 10: Real REAPER verification

No code unless a check fails; a failing check is fixed test-first in the task that owns the code, then this task restarts from its first step.

- [ ] **Step 1:** Sweep strays; launch the script from its dev path; capture the docked window (`capture.sh --dock` with a dock height that covers it, or the region capture used earlier in this work). Confirm: header, track row, Show row with Post-fader lit, status line, balance, one group.
- [ ] **Step 2: Ask the user** to open "Meter Testing", select the Drums track and play. Capture with one, two and three points shown (keys 1 / 2 / 3 after one click in the window). Check 1: with the test tone the three points read −6.0 / −9.0, −26.1 / −29.1, −38.1 / −41.1 (run in the throwaway tab from Task 1 if the user's project has no tone).
- [ ] **Step 3:** Checks 2, 3, 4, 7, 8 of the spec, each on a state the user prepares or in the throwaway tab: folder parent Input; another track soloed, plain and in place; armed track with live input, monitoring on and off (decides `armed_unmonitored`); master RMS under the user's master meter mode (if it is not RMS, the master's column head names the mode: implement test-first); last track an open folder, select-all plus a fader move, project tab switch.
- [ ] **Step 4:** Checks 6 and 9 again with the real script: open, switch views, change the selection, close; the project is unmarked, the undo history has no new entry, and exactly one tagged track per point ever shown remains, with no receive on it (one-off Lua listing tracks with the tag). Undo and redo a few steps with the meter closed, then start it: still one per point. Save with the meter open, reopen, start the meter: the saved hidden tracks are used again, none is added.
- [ ] **Step 5: Ask the user** to listen while changing the selection during playback (check 5).
- [ ] **Step 6:** Looks: capture in Fancy and in Match Theme (switch in the options menu), floating at the first-use size, the user's docker width, about 260 px wide, and a 1200×150 floating strip. Confirm no clipped text, the theme selector works inside the menu, and bar / hold / target colours stand out on the meter track in both modes. `ds-lint.py` is known to fail on its stale palette copy; say so, do not repair it here.
- [ ] **Step 7:** Close the script, sweep strays, and report to the user: what was seen, each check's result, what could not be checked, that `CHANGELOG.md` is edited but uncommitted, and that nothing was pushed.
