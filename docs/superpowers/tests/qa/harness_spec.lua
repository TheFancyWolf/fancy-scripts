-- Plain-Lua tests of the QA harness. Run from the repo root: lua docs/superpowers/tests/qa/harness_spec.lua
package.path = "docs/superpowers/tests/qa/lib/?.lua;" .. package.path

local H = require("harness")

local tests, count = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(a, b, msg)
  if a ~= b then
    error((msg or "eq") .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2)
  end
end

--- A fresh registry and a clock the test moves by hand.
local function fresh()
  H.reset()
  local clock = { t = 0 }
  clock.now = function() return clock.t end
  return clock
end

--- Steps the run to its end (at most `max` steps); returns the number of steps taken.
local function run_out(run, max)
  for i = 1, max or 1000 do
    if run:step() == "done" then return i end
  end
  error("the run did not finish in " .. tostring(max or 1000) .. " steps", 2)
end

--- The result record of case `name`, or nil.
local function result_of(run, name)
  for _, c in ipairs(run:results().cases) do
    if c.name == name then return c end
  end
  return nil
end

test("pass_fail_skip_are_recorded", function()
  local clock = fresh()
  H.case("s", "good", function(t) t.ok(true); t.eq(1, 1); t.near(1.0, 1.05, 0.1) end)
  H.case("s", "bad", function(t) t.eq(1, 2, "one is two") end)
  H.case("s", "skipped", function(t) t.skip("x") end)
  local run = H.new_run({ seed = 1, now = clock.now, run_id = "r1" })
  run_out(run)
  local r = run:results()
  eq(r.run_id, "r1"); eq(r.seed, 1); eq(#r.cases, 3)
  eq(r.cases[1].status, "pass"); eq(r.cases[1].suite, "s"); eq(r.cases[1].name, "good")
  eq(r.cases[2].status, "fail")
  eq(r.cases[2].message:find("one is two", 1, true) ~= nil, true, "the message names the assertion: " .. r.cases[2].message)
  eq(r.cases[2].message:find("expected 2, got 1", 1, true) ~= nil, true, r.cases[2].message)
  eq(r.cases[3].status, "skip"); eq(r.cases[3].message, "x")
  eq(r.totals.pass, 1); eq(r.totals.fail, 1); eq(r.totals.skip, 1); eq(r.totals.error, 0); eq(r.totals.timeout, 0)
  eq(r.resume_from, nil)
  eq(#H.cases(), 3, "registration order kept"); eq(H.cases()[2].name, "bad")
end)

test("wait_frames_spans_steps", function()
  local clock = fresh()
  local reached = false
  H.case("s", "waits", function(t) t.wait_frames(3); reached = true end)
  local run = H.new_run({ seed = 1, now = clock.now })
  eq(run:step(), "running"); eq(run:step(), "running"); eq(run:step(), "running")
  eq(reached, false, "three frames waited, not finished")
  eq(run:step(), "done"); eq(reached, true)
  eq(run:results().cases[1].status, "pass")
  eq(run:step(), "done", "a finished run stays done")
end)

test("wait_until_times_out_with_what", function()
  local clock = fresh()
  H.case("s", "never", function(t) t.wait_until(function() return false end, 5, "the analysis to finish") end)
  H.case("s", "soon", function(t)
    local n = 0
    t.wait_until(function() n = n + 1; return n >= 3 end, 5, "three polls")
  end)
  local run = H.new_run({ seed = 1, now = clock.now })
  eq(run:step(), "running"); eq(run:step(), "running")
  clock.t = 6
  run_out(run)
  local never = result_of(run, "never")
  eq(never.status, "fail")
  eq(never.message:find("the analysis to finish", 1, true) ~= nil, true, never.message)
  eq(result_of(run, "soon").status, "pass")
end)

test("timeout_marks_case_and_continues", function()
  local clock = fresh()
  local cleaned = false
  H.case("s", "stalls", function(t)
    t.cleanup(function() cleaned = true end)
    while true do t.wait_frames(1) end
  end)
  H.case("s", "after", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now, case_timeout_s = 120 })
  eq(run:step(), "running"); eq(run:step(), "running")
  clock.t = 121
  run_out(run)
  local r = run:results()
  eq(r.cases[1].status, "timeout")
  eq(r.cases[1].message:find("120", 1, true) ~= nil, true, r.cases[1].message)
  eq(cleaned, true, "a timed-out case still runs its cleanup")
  eq(r.cases[2].status, "pass", "the next case still runs")
  eq(r.totals.timeout, 1); eq(r.totals.pass, 1)
end)

test("case_can_raise_its_own_timeout", function()
  local clock = fresh()
  H.case("s", "long", function(t)
    t.timeout(900)
    t.wait_frames(2)
  end)
  local run = H.new_run({ seed = 1, now = clock.now, case_timeout_s = 120 })
  eq(run:step(), "running")
  clock.t = 500
  run_out(run)
  eq(run:results().cases[1].status, "pass")
end)

test("error_in_case_is_error_not_crash", function()
  local clock = fresh()
  H.case("s", "explodes", function() error("boom") end)
  H.case("s", "nil_call", function() local tbl = {}; tbl.missing() end)
  H.case("s", "after", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now })
  run_out(run)
  local r = run:results()
  eq(r.cases[1].status, "error")
  eq(r.cases[1].message:find("boom", 1, true) ~= nil, true, r.cases[1].message)
  eq(r.cases[2].status, "error")
  eq(r.cases[3].status, "pass")
  eq(r.totals.error, 2)
end)

test("script_error_fails_a_passing_case", function()
  local clock = fresh()
  H.case("s", "quiet", function(t) t.script_error("Fancy Pitch Correct Error: x"); t.note("k", 3) end)
  H.case("s", "outside", function(t) t.wait_frames(1) end)
  local run = H.new_run({ seed = 1, now = clock.now })
  eq(run:step(), "running")   -- "quiet" ended, "outside" not started yet
  local c = run:results().cases[1]
  eq(c.status, "fail"); eq(#c.script_errors, 1); eq(c.script_errors[1], "Fancy Pitch Correct Error: x")
  eq(c.message:find("Fancy Pitch Correct Error: x", 1, true) ~= nil, true, c.message)
  eq(c.notes.k, 3)
  -- the runner reports a console error through the run: it lands on the case that is running
  eq(run:step(), "running")
  run:script_error("late one")
  run_out(run)
  local o = run:results().cases[2]
  eq(o.status, "fail"); eq(o.script_errors[1], "late one")
end)

test("abort_sets_resume_from", function()
  local clock = fresh()
  H.case("s", "case1", function(t) t.ok(true) end)
  H.case("s", "case2", function(t) while true do t.wait_frames(1) end end)
  H.case("s", "case3", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now })
  eq(run:step(), "running")   -- case1 ends
  eq(run:step(), "running")   -- case2 is waiting
  eq(run:current().name, "case2")
  run:abort("fatal window: QA")
  eq(run:step(), "done")
  local r = run:results()
  eq(#r.cases, 2); eq(r.cases[2].status, "error"); eq(r.cases[2].message, "fatal window: QA")
  eq(r.resume_from, "s/case3")
  eq(r.aborted, "fatal window: QA")
end)

test("abort_between_cases_resumes_at_the_next_one", function()
  local clock = fresh()
  H.case("s", "case1", function(t) t.ok(true) end)
  H.case("s", "case2", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now })
  eq(run:peek().name, "case1", "the case the next step starts")
  eq(run:step(), "running")
  eq(run:current(), nil); eq(run:peek().name, "case2")
  run:abort("not the QA project")   -- a guard said no before case2 started: it is not marked, it is where to resume
  eq(run:step(), "done")
  local r = run:results()
  eq(#r.cases, 1); eq(r.resume_from, "s/case2"); eq(r.aborted, "not the QA project")
end)

test("from_skips_earlier_cases", function()
  local clock = fresh()
  H.case("a", "case1", function(t) t.ok(true) end)
  H.case("s", "case1", function(t) t.ok(true) end)
  H.case("s", "case2", function(t) t.ok(true) end)
  H.case("z", "case1", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now, from = "s/case2" })
  run_out(run)
  local r = run:results()
  eq(#r.cases, 2); eq(r.cases[1].suite .. "/" .. r.cases[1].name, "s/case2"); eq(r.cases[2].suite, "z")
  -- suites: only the named ones, in registration order
  run = H.new_run({ seed = 1, now = clock.now, suites = { "s" } })
  run_out(run)
  eq(#run:results().cases, 2); eq(run:results().cases[1].name, "case1")
  -- a `from` that names no case runs nothing and says so
  run = H.new_run({ seed = 1, now = clock.now, from = "s/nope" })
  eq(run:step(), "done")
  eq(#run:results().cases, 0); eq(run:results().aborted, "from: no case named s/nope")
end)

test("main_runs_outside_the_coroutine", function()
  -- REAPER 7.86: a ReaScript call that takes a reaper.array returns nothing inside a coroutine, so a case hands such
  -- work to the main state with H.main (and H.main called outside any case just calls the function)
  local clock = fresh()
  local seen = {}
  H.case("s", "uses_main", function(t)
    local _, in_main = H.main(function() return coroutine.running() end)
    seen.in_main = select(2, coroutine.running()) == false and in_main
    seen.sum, seen.extra = H.main(function(a, b) return a + b, "x" end, 2, 3)
    t.eq(seen.sum, 5)
  end)
  H.case("s", "main_error_is_case_error", function()
    H.main(function() error("deep") end)
  end)
  H.case("s", "main_fail_is_case_fail", function(t)
    H.main(function() t.eq(1, 2, "inside main") end)
  end)
  local run = H.new_run({ seed = 1, now = clock.now })
  run_out(run)
  local r = run:results()
  eq(r.cases[1].status, "pass", tostring(r.cases[1].message))
  eq(seen.in_main, true, "the function ran in the main state, not the case's coroutine")
  eq(seen.extra, "x", "every return value comes back")
  eq(r.cases[2].status, "error"); eq(r.cases[2].message:find("deep", 1, true) ~= nil, true, r.cases[2].message)
  eq(r.cases[3].status, "fail"); eq(r.cases[3].message:find("inside main", 1, true) ~= nil, true, r.cases[3].message)
  local _, plain = H.main(function() return coroutine.running() end)
  eq(plain, true, "outside a case H.main just calls")
end)

test("after_starts_at_the_next_case", function()
  -- after a crash took the runner down, a run goes on with the case after the one that was running
  local clock = fresh()
  H.case("s", "case1", function(t) t.ok(true) end)
  H.case("s", "case2", function(t) t.ok(true) end)
  H.case("t", "case1", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now, after = "s/case1" })
  run_out(run)
  local r = run:results()
  eq(#r.cases, 2); eq(r.cases[1].name, "case2"); eq(r.cases[2].suite, "t")
  run = H.new_run({ seed = 1, now = clock.now, after = "t/case1" })
  eq(run:step(), "done"); eq(#run:results().cases, 0); eq(run:results().aborted, nil, "nothing after the last case")
  run = H.new_run({ seed = 1, now = clock.now, after = "s/nope" })
  eq(run:step(), "done"); eq(run:results().aborted, "after: no case named s/nope")
end)

test("only_runs_one_case", function()
  local clock = fresh()
  H.case("s", "case1", function(t) t.ok(true) end)
  H.case("s", "case2", function(t) t.ok(true) end)
  H.case("s", "case3", function(t) t.ok(true) end)
  local run = H.new_run({ seed = 1, now = clock.now, only = "s/case2" })
  run_out(run)
  eq(#run:results().cases, 1); eq(run:results().cases[1].name, "case2")
  run = H.new_run({ seed = 1, now = clock.now, only = "s/none" })
  eq(run:step(), "done"); eq(run:results().aborted, "only: no case named s/none")
end)

test("rng_is_repeatable", function()
  local function first5(seed, name)
    local clock = fresh()
    local got = {}
    H.case("s", name, function(t)
      for i = 1, 5 do got[i] = t.rng(1, 1000000) end
      local f = t.rng()
      assert(f >= 0 and f < 1, "no arguments: a float in [0, 1)")
    end)
    local run = H.new_run({ seed = seed, now = clock.now })
    run_out(run)
    eq(run:results().cases[1].status, "pass", tostring(run:results().cases[1].message))
    return table.concat(got, ",")
  end
  local a = first5(1, "case1")
  eq(first5(1, "case1"), a, "same seed, same case")
  eq(first5(2, "case1") ~= a, true, "another seed differs")
  eq(first5(1, "case2") ~= a, true, "another case differs")
  for n in a:gmatch("%d+") do
    eq(tonumber(n) >= 1 and tonumber(n) <= 1000000, true, "inside the range: " .. n)
  end
end)

local failed = false
for _, t in ipairs(tests) do
  local ok, err = pcall(t.fn)
  if ok then count = count + 1
  else failed = true; io.stderr:write("FAIL " .. t.name .. ": " .. tostring(err) .. "\n") end
end
if failed then os.exit(1) end
print("ok " .. count .. " tests")
