-- Fancy Pitch Correct QA runner. Dev only: registered as a REAPER action from this path, never shipped
-- (.reapack-index.conf ignores docs/). See README.md beside this file.
--
-- It sets the global FANCY_PITCH_QA, dofile()s the real script so its window runs live in this Lua state, and runs
-- the cases of suites/*.lua as coroutines from its own defer loop. It reads out/request.json and writes
-- out/<run-id>/heartbeat, results.json and done.

-------------------------------------------------------------------------------
-- 1. PATHS AND MODULES
-------------------------------------------------------------------------------

local HERE = debug.getinfo(1, "S").source:match([[^@?(.*[\/])[^\/]-$]])
local ROOT = HERE:gsub("docs[\\/]superpowers[\\/]tests[\\/]qa[\\/]$", "")
local SCRIPT = ROOT .. "Pitch/Fancy_Pitch Correct.lua"
local OUT = HERE .. "out/"

package.path = HERE .. "lib/?.lua;" .. HERE .. "?.lua;" .. ROOT .. "_lib/?.lua;" .. package.path

-- Starting the action again ends the running instance (the script's atexit path) instead of asking.
-- set_action_options flag 1: "script should auto-terminate if re-launched" (REAPER 7.03+)
if reaper.set_action_options then reaper.set_action_options(1) end

local JSON = require("json")
local H = require("harness")
local make_probe = require("probe")
local make_project = require("project")

local P = make_probe(nil)        -- replaced once the script's internals exist
local Q = make_project(nil, P)

local ERROR_MARK = "Fancy Pitch Correct Error"
local HEARTBEAT_S = 1.0
local SETTLE_FRAMES = 4          -- frames between telling the script to stop and reading the end state

-------------------------------------------------------------------------------
-- 2. FILES
-------------------------------------------------------------------------------

local function write_json(path, value)
  return P.write_file(path, JSON.encode(P.json_clean(value)))
end

local function read_request()
  local text = P.read_file(OUT .. "request.json")
  if not text then return nil, "no " .. OUT .. "request.json" end
  local ok, request = pcall(JSON.decode, text)
  if not ok or type(request) ~= "table" then return nil, "request.json is not a JSON object" end
  return request
end

-------------------------------------------------------------------------------
-- 3. THE RUN
-------------------------------------------------------------------------------

-- (1) A run that died left the user's settings changed: put them back before anything else, even before the request
-- is read (a start without one still restores). When that fails, nothing goes on: the snapshot is kept, and every
-- run's own copy is in out/<run>/extstate.before.
local dead_run = nil
if Q.file_exists(Q.SNAPSHOT) then
  local n, why = P.ext_restore(Q.SNAPSHOT)
  local same, diff = P.ext_equals(Q.SNAPSHOT)
  dead_run = { restored = n and (n .. " keys") or ("failed: " .. tostring(why)), equal = same, diff = diff }
  if n and same then
    os.remove(Q.SNAPSHOT)
  else
    reaper.ShowConsoleMsg("Fancy Pitch Correct QA runner: the settings of a run that died could not be put back ("
      .. tostring(why or table.concat(diff or {}, "; ")) .. "). The snapshot is kept: " .. Q.SNAPSHOT
      .. ". Nothing was started.\n")
    reaper.defer(function() end)
    return
  end
end

-- One runner at a time: a live run holds out/runner.lock (its run id) and rewrites its heartbeat every second
local LOCK = OUT .. "runner.lock"
do
  local held = P.read_file(LOCK)
  local held_id = held and held:match("^(%S+)")
  if held_id then
    local beat = P.read_file(OUT .. held_id .. "/heartbeat")
    local t = beat and tonumber(beat:match("^(%d+)"))
    if t and os.time() - t < 30 then
      reaper.ShowConsoleMsg("Fancy Pitch Correct QA runner: run " .. held_id .. " is live. Nothing was started.\n")
      reaper.defer(function() end)
      return
    end
  end
end

local request, request_err = read_request()
if not request then
  reaper.ShowConsoleMsg("Fancy Pitch Correct QA runner: " .. tostring(request_err)
    .. ". Nothing was started (see docs/superpowers/tests/qa/README.md).\n")
  reaper.defer(function() end)   -- no "ReaScript: Run" undo point
  return
end
-- A request is used once: a second start of the action without a new request does nothing
os.remove(OUT .. "request.json")

local RUN_ID = type(request.run_id) == "string" and request.run_id:match("^[%w%-_%.]+$")
  or os.date("%Y%m%d-%H%M%S")
local RUN_DIR = OUT .. RUN_ID .. "/"
reaper.RecursiveCreateDirectory(RUN_DIR, 0)
-- a run id used before: its old end marks go, so nothing waiting on this run reads the old run's results
for _, f in ipairs({ "done", "results.json", "ready", "heartbeat", "finish_error.txt" }) do os.remove(RUN_DIR .. f) end
P.write_file(OUT .. "latest", RUN_ID .. "\n")
P.write_file(LOCK, RUN_ID .. "\n")

local MODE = request.mode or "run"
local started_at = os.time()

-- What every results.json says about the run
local info = {
  run_id = RUN_ID, mode = MODE, request = request, started_at = os.date("%Y-%m-%d %H:%M:%S", started_at),
  platform = { reaper = reaper.GetAppVersion(), os = reaper.GetOS(),
               reaimgui = reaper.ImGui_GetVersion and select(3, reaper.ImGui_GetVersion()) or "?" },
  stray_script_errors = {},   -- script errors printed while no case was running
  monitoring_fx_before = reaper.TrackFX_GetRecCount(reaper.GetMasterTrack(0)),
}

local phase = "starting"
local last_beat = -1
local function heartbeat(force)
  local now = reaper.time_precise()
  if not force and now - last_beat < HEARTBEAT_S then return end
  last_beat = now
  P.write_file(RUN_DIR .. "heartbeat", os.time() .. " " .. phase .. "\n")
end

local function write_results(run, extra)
  info.written_at = os.date("%Y-%m-%d %H:%M:%S")
  -- files the user had saved into the test project, kept before the pristine copy replaced them
  if Q.replaced_files and #Q.replaced_files > 0 then info.user_files_kept = Q.replaced_files end
  local results = run and run:results() or { cases = {}, totals = { pass = 0, fail = 0, skip = 0, error = 0, timeout = 0 } }
  for k, v in pairs(info) do results[k] = v end
  if extra then for k, v in pairs(extra) do results[k] = v end end
  results.run_id = RUN_ID
  write_json(RUN_DIR .. "results.json", results)
end

local function write_done()
  P.write_file(RUN_DIR .. "done", os.time() .. "\n")
  if (P.read_file(LOCK) or ""):match("^(%S+)") == RUN_ID then os.remove(LOCK) end
end

--- REAPER adds a "ReaScript: Run" undo point (and marks the project modified) when a script ends without a defer:
--- every path that ends the runner at once goes through this, so a refusal leaves no trace in the project.
local function end_quietly() reaper.defer(function() end) end

--- The run does not start: say why in results.json, leave everything as it was.
local function refuse(reason)
  phase = "refused"
  heartbeat(true)
  write_results(nil, { refused = reason })
  write_done()
  end_quietly()
end

heartbeat(true)

if dead_run then
  info.restored_dead_run = dead_run.restored
  info.restored_dead_run_equal = dead_run.equal
end

-- (2) Only one project tab, and not a project of the user's
local guard_ok, guard_why = Q.guard_start()
if not guard_ok then
  refuse(guard_why)
  return
end

-------------------------------------------------------------------------------
-- 4. MODE "build": make the QA project, nothing else
-------------------------------------------------------------------------------

if MODE == "build" then
  phase = "build"
  heartbeat(true)
  local G = require("gen_fixtures")
  local edge_ok, edge = pcall(require, "edge_items")   -- the Edge and Load tracks (Task 12); absent until then
  local summary, why = Q.build(G.FILES, edge_ok and edge.build or nil, edge_ok and edge.after_save or nil,
    request.rebuild_from == "live")
  if not summary then
    refuse("build failed: " .. tostring(why))
    return
  end
  local online_ok, online_why = Q.media_online()
  write_results(nil, { built = summary, media_online = online_ok, media_online_reason = online_why })
  write_done()
  return
end

if not Q.is_built() then
  refuse("the QA project is not built yet (" .. Q.RPP .. "): start a run with mode = \"build\" first")
  return
end

-------------------------------------------------------------------------------
-- 5. SETTINGS SNAPSHOT, PROJECT, SCRIPT
-------------------------------------------------------------------------------

-- (3) Every key of ExtState section FancyScripts, kept until the run's end (and a copy beside the results)
local snap_n, snap_why = P.ext_snapshot(Q.SNAPSHOT)
if not snap_n then
  refuse("cannot snapshot the settings: " .. tostring(snap_why))
  return
end
P.write_file(RUN_DIR .. "extstate.before", P.read_file(Q.SNAPSHOT) or "")
info.ext_keys = snap_n
-- The runner ended before its own end (its action started again, REAPER quit): the settings go back now
reaper.atexit(function()
  if Q.file_exists(Q.SNAPSHOT) then
    local n = P.ext_restore(Q.SNAPSHOT)
    if n and P.ext_equals(Q.SNAPSHOT) then os.remove(Q.SNAPSHOT) end
  end
  if (P.read_file(LOCK) or ""):match("^(%S+)") == RUN_ID then os.remove(LOCK) end
end)

--- Puts the settings back and removes the snapshot. Returns what differs afterwards (empty when exact).
local function restore_settings()
  local n, why = P.ext_restore(Q.SNAPSHOT)
  if not n then return { "restore failed: " .. tostring(why) } end
  local same, diff = P.ext_equals(Q.SNAPSHOT)
  if same then os.remove(Q.SNAPSHOT) end
  return diff
end

-- The script's own settings start from its defaults, so a run does not depend on what the user last set (and the
-- developer dump folder pitch_dev_dump is off). Shared keys (theme_mode, other scripts') are left as they are.
for key in pairs(P.ext_read()) do
  if key:match("^pitch_") then reaper.DeleteExtState(P.EXT_SECTION, key, true) end
end

-- (4) The QA project, exactly as built. no_reopen: leave the live project as it is (a terminal_check run reads what
-- an ended instance left behind; the per-case guard still requires the QA project)
local open_ok, open_why
if request.no_reopen then
  open_ok, open_why = Q.guard_case()
else
  open_ok, open_why = Q.open(false)
end
if not open_ok then
  info.ext_diff_after = restore_settings()
  refuse("cannot open the QA project: " .. tostring(open_why))
  return
end

-- (5) Media must read (REAPER in front)
local online_ok, online_why = Q.media_online()
if not online_ok then
  info.ext_diff_after = restore_settings()
  refuse(online_why)
  return
end

-- Script errors go to the console; every one is also kept (the real function is still called)
local run = nil
local real_console = reaper.ShowConsoleMsg
reaper.ShowConsoleMsg = function(msg, ...)
  local text = tostring(msg)
  if text:find(ERROR_MARK, 1, true) then
    if not (run and run:script_error(text)) then
      info.stray_script_errors[#info.stray_script_errors + 1] = text
    end
  end
  return real_console(msg, ...)
end

phase = "loading the script"
heartbeat(true)
FANCY_PITCH_QA = {}   -- luacheck: ignore 111 (the script's QA hook reads this global)
local load_ok, load_err = xpcall(dofile, debug.traceback, SCRIPT)
local S = FANCY_PITCH_QA.S   -- luacheck: ignore 113
if not load_ok or type(S) ~= "table" then
  reaper.ShowConsoleMsg = real_console
  if S and S.K then S.K.qa_quit = true end
  info.ext_diff_after = restore_settings()
  refuse("the script did not load: " .. tostring(load_err or "FANCY_PITCH_QA.S was not set"))
  return
end

P = make_probe(S)
local kept_before = Q.replaced_files   -- files kept by the open at the start (the first project module)
Q = make_project(S, P)
Q.replaced_files = kept_before
local A = require("actions")(S, P, Q)
info.script_version = (P.read_file(SCRIPT) or ""):match("%-%- @version ([%d%.]+)")

-------------------------------------------------------------------------------
-- 6. SUITES
-------------------------------------------------------------------------------

local QA = { H = H, S = S, P = P, Q = Q, A = A, JSON = JSON, out_dir = RUN_DIR, request = request, mode = MODE,
             root = ROOT, here = HERE, script_version = info.script_version,
             frame = { dt = 0, max_dt = 0 } }   -- the runner's own frame times (seconds), max since the case began

local suite_errors = {}
do
  local names = {}
  local i = 0
  while true do
    local name = reaper.EnumerateFiles(HERE .. "suites", i)
    if not name then break end
    if name:match("%.lua$") then names[#names + 1] = name end
    i = i + 1
  end
  table.sort(names)
  for _, name in ipairs(names) do
    local chunk, err = loadfile(HERE .. "suites/" .. name)
    local ok, why = false, err
    if chunk then
      ok, why = xpcall(function() chunk()(QA) end, debug.traceback)
    end
    if not ok then suite_errors[#suite_errors + 1] = name .. ": " .. tostring(why) end
  end
end
if #suite_errors > 0 then info.suite_load_errors = suite_errors end

run = H.new_run({
  suites = request.suites, from = request.from, after = request.after, only = request.only,
  seed = tonumber(request.seed) or 1,
  now = reaper.time_precise, case_timeout_s = tonumber(request.case_timeout_s) or 120, run_id = RUN_ID,
})

-------------------------------------------------------------------------------
-- 7. THE FRAME LOOP
-------------------------------------------------------------------------------

local finishing = nil          -- frames left before the end state is read
local cases_written = -1
local last_frame = reaper.time_precise()

--- The end of a run. The settings are put back first, whatever fails after; every later step is guarded, and
--- "done" is always written (a failure is named in results.json as finish_errors).
local function finish_now()
  local extra = { finish_errors = {} }
  local function step(name, fn)
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then extra.finish_errors[#extra.finish_errors + 1] = name .. ": " .. tostring(err) end
  end
  step("restore settings", function() extra.ext_diff_after = restore_settings() end)
  reaper.ShowConsoleMsg = real_console
  -- the tone must be gone from the Monitoring FX chain
  step("tone check", function()
    local tone_ok, tone = pcall(S.K.tone_find)
    extra.tone_left = (tone_ok and tone ~= nil) and tostring(tone) or false   -- K.tone_find: its FX index, or nil
    extra.monitoring_fx_after = reaper.TrackFX_GetRecCount(reaper.GetMasterTrack(0))
  end)
  step("results", function() write_results(run, extra) end)
  if #extra.finish_errors > 0 then
    -- the full results could not be written: at least the totals and the errors
    pcall(write_json, RUN_DIR .. "results.json", { run_id = RUN_ID, finish_errors = extra.finish_errors,
      totals = run and run:results().totals, ext_diff_after = extra.ext_diff_after })
  end
  write_done()
end

local function frame()
  local now = reaper.time_precise()
  QA.frame.dt = now - last_frame
  if QA.frame.dt > QA.frame.max_dt then QA.frame.max_dt = QA.frame.dt end
  last_frame = now

  if finishing then
    finishing = finishing - 1
    if finishing <= 0 then
      local ok, err = xpcall(finish_now, debug.traceback)
      if not ok then   -- last resort: say so, and still end the wait
        P.write_file(RUN_DIR .. "finish_error.txt", tostring(err) .. "\n")
        P.write_file(RUN_DIR .. "done", os.time() .. "\n")
      end
      return
    end
    reaper.defer(frame)
    return
  end

  local ok, err = xpcall(function()
    local next_case = run:peek()
    if next_case then
      QA.frame.max_dt = 0
      local guard, why = Q.guard_case()
      if not guard then run:abort("guard: " .. tostring(why)) end
    end
    local current = run:current() or next_case
    phase = current and (current.suite .. "/" .. current.name) or "between cases"
    local status = run:step()
    local rec = run:current()
    if rec then rec.notes.max_frame_ms = math.floor(QA.frame.max_dt * 1000 + 0.5) end
    if S.state.fatal then
      run:abort("fatal window: " .. tostring(S.state.fatal.message))
      status = "done"
    end
    local finished = #run.done_cases - (run:current() and 1 or 0)   -- cases with a final status
    if finished ~= cases_written or status == "done" then
      cases_written = finished
      write_results(run)
    end
    heartbeat(false)
    if status == "done" then
      phase = "finishing"
      heartbeat(true)
      S.K.qa_quit = true          -- the script's loop stops on its next frame (the window-closed path)
      finishing = SETTLE_FRAMES
    end
  end, debug.traceback)
  if not ok then
    info.runner_error = tostring(err)
    run:abort("runner error: " .. tostring(err))
    S.K.qa_quit = true
    finishing = SETTLE_FRAMES
  end
  reaper.defer(frame)
end

reaper.defer(frame)
