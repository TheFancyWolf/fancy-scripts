-- QA harness: case registry, coroutine scheduler, assertions and the results table.
-- Pure Lua 5.4: nothing here touches REAPER, so it is tested outside it (harness_spec.lua). The runner
-- (pitch_correct_qa_runner.lua) calls run:step() once per frame; a case is a coroutine that may wait frames.

local H = {}

local registry = {}

-------------------------------------------------------------------------------
-- 1. REGISTRY
-------------------------------------------------------------------------------

--- Registers a case. `fn(t)` runs as a coroutine; `t` is described at new_t below.
function H.case(suite, name, fn)
  assert(type(suite) == "string" and type(name) == "string" and type(fn) == "function", "H.case(suite, name, fn)")
  registry[#registry + 1] = { suite = suite, name = name, fn = fn }
end

--- Every registered case, in registration order.
function H.cases() return registry end

--- Forgets every case (the spec starts each test from an empty registry).
function H.reset() registry = {} end

-------------------------------------------------------------------------------
-- 2. FAILURES AND RANDOM NUMBERS
-------------------------------------------------------------------------------

-- A failed assertion and a skip are raised as tables, so that any other error reads as "error", not "fail"
local SIGNAL = {}

local function where(level)
  local info = debug.getinfo(level + 1, "Sl")
  if not info or info.currentline < 0 then return "" end
  return " (" .. info.short_src .. ":" .. info.currentline .. ")"
end

local function raise(kind, message)
  error(setmetatable({ kind = kind, message = message }, SIGNAL), 0)
end

--- A seeded generator: rng(lo, hi) -> integer in [lo, hi]; rng() -> float in [0, 1). The sequence depends only on
--- `seed` and `label`, on every Lua 5.4 (its own 64-bit generator, not math.random).
local function new_rng(seed, label)
  local state = 0xcbf29ce484222325   -- FNV-1a over "seed:label"
  local text = tostring(seed) .. ":" .. label
  for i = 1, #text do
    state = (state ~ text:byte(i)) * 0x100000001b3
  end
  local function next_bits()
    state = state * 6364136223846793005 + 1442695040888963407
    return (state >> 33) & 0x7fffffff   -- 31 bits
  end
  next_bits()
  return function(lo, hi)
    if lo == nil then return next_bits() / 0x80000000 end
    return lo + next_bits() % (hi - lo + 1)
  end
end

--- Runs fn(...) in the main Lua state and returns what it returns. Inside a case (a coroutine) the case yields the
--- call to the run, which makes it between two resumes; anywhere else fn is just called. Needed because REAPER 7.86
--- gives nothing back from a ReaScript call that takes a reaper.array (GetAudioAccessorSamples) inside a coroutine.
--- An error or a failed assertion inside fn is raised in the case as if fn had run there.
local MAIN = {}
function H.main(fn, ...)
  if coroutine.isyieldable() then
    local reply = coroutine.yield(setmetatable({ fn = fn, args = table.pack(...) }, MAIN))
    if not reply.ok then error(reply.err, 0) end
    return table.unpack(reply.values, 1, reply.values.n)
  end
  return fn(...)
end

-------------------------------------------------------------------------------
-- 3. THE CASE'S TOOLS
-------------------------------------------------------------------------------

--- `t`, handed to a case:
---   t.wait_frames(n)                   come back n frames later
---   t.wait_until(pred, timeout_s, what) wait until pred() is true; fails with `what` after timeout_s
---   t.eq(a, b, msg) / t.near(a, b, tol, msg) / t.ok(v, msg) / t.fail(msg)
---   t.skip(reason)                     ends the case as "skip"
---   t.note(key, value)                 kept in the case's notes
---   t.rng(lo, hi)                      seeded integers (see new_rng)
---   t.script_error(text)               a script error seen during the case: the case fails even if it ends well
---   t.timeout(seconds)                 this case may take longer than the run's case_timeout_s
---   t.cleanup(fn)                      fn runs when the case ends, however it ends (outside the coroutine: no waiting)
local function new_t(run, rec, key)
  local t = {}
  function t.wait_frames(n)
    for _ = 1, n do coroutine.yield() end
  end
  function t.wait_until(pred, timeout_s, what)
    local t0 = run.now()
    while true do
      local v = pred()
      if v then return v end
      if run.now() - t0 > timeout_s then
        raise("fail", "timed out after " .. tostring(timeout_s) .. " s waiting for " .. tostring(what) .. where(2))
      end
      coroutine.yield()
    end
  end
  function t.fail(msg) raise("fail", tostring(msg) .. where(2)) end
  function t.ok(v, msg)
    if not v then raise("fail", (msg or "ok") .. ": got " .. tostring(v) .. where(2)) end
    return v
  end
  function t.eq(a, b, msg)
    if a ~= b then
      raise("fail", (msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a) .. where(2))
    end
  end
  function t.near(a, b, tol, msg)
    if type(a) ~= "number" or type(b) ~= "number" or a ~= a or math.abs(a - b) > tol then   -- a ~= a: NaN
      raise("fail", (msg or "near") .. ": expected " .. tostring(b) .. " +/- " .. tostring(tol) .. ", got "
        .. tostring(a) .. where(2))
    end
  end
  function t.skip(reason) raise("skip", tostring(reason)) end
  function t.note(k, v) rec.notes[k] = v end
  function t.script_error(text) rec.script_errors[#rec.script_errors + 1] = tostring(text) end
  function t.timeout(seconds) run.cur.timeout_s = seconds end
  function t.cleanup(fn) run.cur.cleanups[#run.cur.cleanups + 1] = fn end
  t.rng = new_rng(run.seed, key)
  t.suite, t.name = rec.suite, rec.name
  return t
end

-------------------------------------------------------------------------------
-- 4. A RUN
-------------------------------------------------------------------------------

local Run = {}
Run.__index = Run

local function key_of(case) return case.suite .. "/" .. case.name end

--- opts = { suites = {string}|nil (nil = all), from = "suite/name"|nil, after = "suite/name"|nil,
---          only = "suite/name"|nil, seed = integer,
---          now = function() -> seconds, case_timeout_s = number (default 120), run_id = string|nil }
function H.new_run(opts)
  opts = opts or {}
  local run = setmetatable({
    seed = opts.seed or 1,
    now = opts.now or os.clock,
    case_timeout_s = opts.case_timeout_s or 120,
    run_id = opts.run_id or os.date("%Y%m%d-%H%M%S"),
    queue = {}, idx = 1, cur = nil, finished = false,
    done_cases = {}, resume_from = nil, aborted = nil,
  }, Run)
  local wanted
  if opts.suites then
    wanted = {}
    for _, s in ipairs(opts.suites) do wanted[s] = true end
  end
  -- from: start at that case; after: start at the case after it (a run that a crash took down goes on)
  local mark = opts.from or opts.after
  local started, seen = mark == nil, false
  for _, case in ipairs(registry) do
    if not wanted or wanted[case.suite] then
      if not started and key_of(case) == mark then
        seen = true
        started = true
        if opts.after then goto continue end
      end
      if started then run.queue[#run.queue + 1] = case end
    end
    ::continue::
  end
  if mark ~= nil and not seen then
    run.aborted = (opts.from and "from" or "after") .. ": no case named " .. tostring(mark)
    run.finished = true
  end
  -- only: that one case (a terminal case, which ends the script, runs alone)
  if opts.only then
    local one = nil
    for _, case in ipairs(registry) do
      if key_of(case) == opts.only then one = case end
    end
    run.queue = { one }
    if not one then
      run.aborted = "only: no case named " .. tostring(opts.only)
      run.finished = true
    end
  end
  return run
end

--- The case the next step() will start, or nil while a case is running or none is left.
function Run:peek()
  if self.finished or self.cur then return nil end
  return self.queue[self.idx]
end

--- The running case's result record (with .t, its tools), or nil between cases.
function Run:current()
  return self.cur and self.cur.rec or nil
end

--- A script error seen by the runner: it belongs to the running case (dropped between cases; the runner logs it).
function Run:script_error(text)
  if not self.cur then return false end
  local errs = self.cur.rec.script_errors
  errs[#errs + 1] = tostring(text)
  return true
end

local function close_case(self, status, message)
  local cur = self.cur
  local rec = cur.rec
  for i = #cur.cleanups, 1, -1 do
    local ok, err = pcall(cur.cleanups[i])
    if not ok then rec.script_errors[#rec.script_errors + 1] = "cleanup failed: " .. tostring(err) end
  end
  if coroutine.status(cur.co) ~= "dead" then coroutine.close(cur.co) end
  if status == "pass" and #rec.script_errors > 0 then
    status = "fail"
    message = "script error during the case: " .. rec.script_errors[1]
  end
  rec.status, rec.message = status, message
  rec.seconds = self.now() - cur.t0
  rec.t = nil
  self.cur = nil
  self.idx = self.idx + 1
end

--- Runs the current case for one frame (starting the next case when none is running).
--- Returns "running" or "done".
function Run:step()
  if self.finished then return "done" end
  if not self.cur then
    local case = self.queue[self.idx]
    if not case then
      self.finished = true
      return "done"
    end
    local rec = { suite = case.suite, name = case.name, status = "running", message = nil, seconds = 0,
                  notes = {}, script_errors = {} }
    self.cur = { rec = rec, co = coroutine.create(case.fn), t0 = self.now(), timeout_s = self.case_timeout_s,
                 cleanups = {} }
    rec.t = new_t(self, rec, key_of(case))
    self.done_cases[#self.done_cases + 1] = rec
  end
  local cur = self.cur
  local ok, err = coroutine.resume(cur.co, cur.rec.t)
  -- H.main requests: made here, in the main state, and handed straight back (within the same frame)
  while ok and getmetatable(err) == MAIN do
    local req = err
    local reply = { values = table.pack(pcall(req.fn, table.unpack(req.args, 1, req.args.n))) }
    reply.ok = table.remove(reply.values, 1)
    reply.values.n = reply.values.n - 1
    if not reply.ok then reply.err = reply.values[1] end
    ok, err = coroutine.resume(cur.co, reply)
  end
  if not ok then
    if getmetatable(err) == SIGNAL then
      close_case(self, err.kind, err.message)
    else
      close_case(self, "error", debug.traceback(cur.co, tostring(err)))
    end
  elseif coroutine.status(cur.co) == "dead" then
    close_case(self, "pass", nil)
  elseif self.now() - cur.t0 > cur.timeout_s then
    close_case(self, "timeout", "no result after " .. tostring(cur.timeout_s) .. " s")
  end
  if not self.cur and not self.queue[self.idx] then
    self.finished = true
    return "done"
  end
  return "running"
end

--- Ends the run. A running case becomes "error" with `reason` and the run resumes at the case after it; between
--- cases nothing is marked and the run resumes at the case that had not started.
function Run:abort(reason)
  if self.finished then return end
  if self.cur then close_case(self, "error", tostring(reason)) end
  local next_case = self.queue[self.idx]
  self.resume_from = next_case and key_of(next_case) or nil
  self.aborted = tostring(reason)
  self.finished = true
end

--- { run_id, seed, cases = { { suite, name, status, message, seconds, notes, script_errors } }, totals, resume_from, aborted }
function Run:results()
  local totals = { pass = 0, fail = 0, skip = 0, error = 0, timeout = 0 }
  local cases = {}
  for _, rec in ipairs(self.done_cases) do
    if totals[rec.status] then totals[rec.status] = totals[rec.status] + 1 end
    cases[#cases + 1] = { suite = rec.suite, name = rec.name, status = rec.status, message = rec.message,
                          seconds = rec.seconds, notes = rec.notes, script_errors = rec.script_errors }
  end
  return { run_id = self.run_id, seed = self.seed, cases = cases, totals = totals,
           resume_from = self.resume_from, aborted = self.aborted }
end

return H
