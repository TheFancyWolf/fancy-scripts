-- One-off: registers the QA runner as a REAPER action (Main section) from this dev path, and writes the result
-- beside it in out/register.txt. Run once: open -a REAPER <this file>, or Actions > Load ReaScript.
local here = debug.getinfo(1, "S").source:match([[^@?(.*[\/])[^\/]-$]])
local runner = here .. "pitch_correct_qa_runner.lua"
local id = reaper.AddRemoveReaScript(true, 0, runner, true)
reaper.RecursiveCreateDirectory(here .. "out", 0)
local f = io.open(here .. "out/register.txt", "w")
if f then
  local named = id ~= 0 and reaper.ReverseNamedCommandLookup(id) or nil
  f:write(id ~= 0 and ("ok " .. id .. " _" .. tostring(named) .. "\n") or "failed\n")
  f:close()
end
