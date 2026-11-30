-- QA project: the guards, and the build / reopen of the project the cases work on. Runs inside REAPER only.
-- The QA project is the user's test project "Pitch Detection Analysis", edited in place (the user, 2026-11-29: "dont
-- make a copy ... touch it break it whatever"). Every other project of theirs is refused.
--   local Q = require("project")(S, P)   -- S: the script's internals (may be nil until Q.attach), P: the probe

return function(S, P)
  local Q = {}

  local HOME = os.getenv("HOME") or ""
  Q.DIR      = HOME .. "/.fancy-scripts-fixtures/qa-project"      -- QA files that are not the project
  Q.RPP      = HOME .. "/Documents/Reaper/Projects/Pitch Detection Analysis/Pitch Detection Analysis.RPP"
  Q.PRISTINE = Q.DIR .. "/pitch-detection-analysis.pristine.RPP"  -- the project as built: every suite starts from it
  Q.ORIGINAL = Q.DIR .. "/pitch-detection-analysis.before-qa.RPP" -- written once, before the first build; never read
  Q.SYNTH    = Q.DIR .. "/media/synth"
  Q.SNAPSHOT = Q.DIR .. "/extstate.snapshot"
  Q.MARKER_SECTION, Q.MARKER_KEY = "FancyQA", "marker"
  Q.QA_PREFIX = "QA "      -- tracks the build adds; every other track is the user's material
  Q.ITEM_GAP_S = 1.0       -- between two items of a track

  --- The script's internals arrive after the project is open (the runner loads the script last).
  function Q.attach(internals) S = internals end

  local function file_exists(path)
    local f = io.open(path, "rb")
    if f then f:close() return true end
    return false
  end
  Q.file_exists = file_exists

  local function is_qa_project(path)
    return path ~= nil and path ~= "" and path:lower() == Q.RPP:lower()
  end

  --- The file of the project in tab `idx` (-1: the active one); "" for a project never saved; nil when no such tab.
  function Q.project_file(idx)
    local proj, path = reaper.EnumProjects(idx or -1)
    if not proj then return nil end
    return path or ""
  end

  ---------------------------------------------------------------------------
  -- 1. GUARDS
  ---------------------------------------------------------------------------

  --- Is an instance of Fancy Pitch Correct running as its own action (the user's window)? Every registration of
  --- the script in reaper-kb.ini is asked for its toggle state (the script sets it while it runs). The runner's own
  --- copy does not count: it runs under the runner's action.
  function Q.script_running()
    local kb = P.read_file(reaper.GetResourcePath() .. "/reaper-kb.ini") or ""
    for line in kb:gmatch("[^\r\n]+") do
      if line:match("^SCR ") and line:find("Fancy_Pitch Correct.lua", 1, true) then
        local id = line:match("^SCR %d+ %d+ (%S+)")
        local cmd = id and reaper.NamedCommandLookup("_" .. id) or 0
        if cmd ~= 0 and reaper.GetToggleCommandStateEx(0, cmd) == 1 then return true end
      end
    end
    return false
  end

  --- May a run start? Only with one project tab open, and that one either the QA project or a project never saved,
  --- not modified and without a media item (nothing of the user's can be lost by replacing it); and not while
  --- another Fancy Pitch Correct window runs.
  function Q.guard_start()
    if Q.script_running() then
      return false, "Fancy Pitch Correct is already running in REAPER. Close its window first."
    end
    local second = Q.project_file(1)
    if second ~= nil then
      local count = 2
      while Q.project_file(count) ~= nil do count = count + 1 end
      return false, string.format("%d project tabs are open (tab 2: %s). Close every project except one empty tab.",
        count, second ~= "" and second or "an unsaved project")
    end
    local path = Q.project_file(0)
    if path == nil then return false, "no project tab is open" end
    if is_qa_project(path) then return true end
    if path ~= "" then
      return false, "the open project is not the QA project: " .. path .. ". Close it (File > Close project) first."
    end
    if reaper.IsProjectDirty(0) ~= 0 then
      return false, "the open project is unsaved and modified. Save or close it first."
    end
    if reaper.CountMediaItems(0) > 0 then
      return false, "the open project is unsaved and holds media items. Save or close it first."
    end
    return true
  end

  --- Is the active project the QA project? Asked before every case: a tab switch stops the run.
  function Q.guard_case()
    local path = Q.project_file(-1) or ""
    if not is_qa_project(path) then
      return false, "the active project is not the QA project " .. Q.RPP .. ": " .. (path ~= "" and path or "(unsaved)")
    end
    local _, marker = reaper.GetProjExtState(0, Q.MARKER_SECTION, Q.MARKER_KEY)
    if marker ~= "1" then return false, "the active project has no QA marker: " .. path end
    if Q.project_file(1) ~= nil then return false, "a second project tab was opened during the run" end
    -- REAPER takes loaded sources offline when it stops being the front application (offlineinact=1): every case
    -- after that would fail for the same reason, so the run stops here with that one reason
    local online, why = Q.media_online()
    if not online then return false, why end
    return true
  end

  --- Can sources be read? With "Set media items offline when application is not active" on (the user's setting), a
  --- source reports sample rate 0 while REAPER is in the background.
  function Q.media_online()
    for i = 0, reaper.CountMediaItems(0) - 1 do
      local take = reaper.GetActiveTake(reaper.GetMediaItem(0, i))
      if take and not reaper.TakeIsMIDI(take) then
        local source = reaper.GetMediaItemTake_Source(take)
        local rate = source and reaper.GetMediaSourceSampleRate(source) or 0
        if rate > 0 then return true end
        return false, "media reads as offline (sample rate 0 for '" .. reaper.GetTakeName(take)
          .. "'): REAPER must be the front application during a run"
      end
    end
    return false, "the QA project holds no audio item"
  end

  ---------------------------------------------------------------------------
  -- 2. OPEN / REOPEN
  ---------------------------------------------------------------------------

  local function copy_file(from, to)
    local text = P.read_file(from)
    if not text then return false, "cannot read " .. from end
    return P.write_file(to, text)
  end

  function Q.is_built() return file_exists(Q.RPP) and file_exists(Q.PRISTINE) end

  -- What the runner last wrote to the project file (a signature), so a file the user saved in between is noticed
  -- and kept before the pristine copy replaces it (the in-place project must not lose new material silently).
  Q.STAMP = Q.DIR .. "/runner-last-write.sig"
  Q.REPLACED_DIR = Q.DIR .. "/replaced"
  Q.replaced_files = {}

  --- A cheap signature of a file's text: its length and a hash of every 61st byte.
  function Q.signature(text)
    local h = 2166136261
    for i = 1, #text, 61 do h = ((h ~ text:byte(i)) * 16777619) & 0xffffffff end
    return #text .. ":" .. h
  end

  local function stamp_now()
    local text = P.read_file(Q.RPP)
    if text then P.write_file(Q.STAMP, Q.signature(text)) end
  end
  Q.stamp_now = stamp_now

  --- Before the project file is replaced: when it is not what the runner last wrote (nor the pristine copy), the
  --- user saved something into it: keep a copy in qa-project/replaced/ and remember its path.
  local function keep_user_file()
    local text = P.read_file(Q.RPP)
    local stamp = P.read_file(Q.STAMP)
    if not text or not stamp then return end
    local sig = Q.signature(text)
    if sig == stamp then return end
    local pristine = P.read_file(Q.PRISTINE)
    if pristine and Q.signature(pristine) == sig then return end
    reaper.RecursiveCreateDirectory(Q.REPLACED_DIR, 0)
    local path = Q.REPLACED_DIR .. "/Pitch Detection Analysis " .. os.date("%Y-%m-%d %H%M%S") .. ".RPP"
    if P.write_file(path, text) then Q.replaced_files[#Q.replaced_files + 1] = path end
  end
  Q.keep_user_file = keep_user_file

  --- Loads the QA project into the one tab, without a prompt. keep_file: load it as it was last saved;
  --- otherwise the pristine copy is put over it first, so the project is exactly as it was built.
  function Q.open(keep_file)
    if not keep_file then
      keep_user_file()
      local ok, err = copy_file(Q.PRISTINE, Q.RPP)
      if not ok then return false, err end
      stamp_now()
    end
    reaper.Main_openProject("noprompt:" .. Q.RPP)
    local ok, why = Q.guard_case()
    if not ok then return false, "after opening: " .. why end
    return true
  end

  --- Inside a case: reload the QA project (pristine unless keep_file) and wait until the script has caught up
  --- with it (no analysis running, its change count read again, a few frames drawn).
  function Q.reopen(t, keep_file)
    if S then
      pcall(S.K.cancel_analysis)
      t.wait_frames(2)
    end
    local ok, err = Q.open(keep_file)
    if not ok then t.fail("Q.reopen: " .. tostring(err)) end
    t.wait_frames(5)
    if S then
      t.wait_until(function()
        return not S.state.is_analyzing and not S.K.batch and not S.state.pre
          and S.state.last_change_count == reaper.GetProjectStateChangeCount(0)
      end, 20, "the script to follow the reopened project")
      t.wait_frames(3)
    end
  end

  --- Saves the QA project to its own file (never a prompt: it has a file name).
  function Q.save()
    reaper.Main_SaveProject(0, false)
    stamp_now()
  end

  ---------------------------------------------------------------------------
  -- 3. FINDING THINGS
  ---------------------------------------------------------------------------

  --- The take named `name` (any take of any item) and its item, or nil.
  function Q.take(name)
    for i = 0, reaper.CountMediaItems(0) - 1 do
      local item = reaper.GetMediaItem(0, i)
      for k = 0, reaper.CountTakes(item) - 1 do
        local take = reaper.GetTake(item, k)
        if take and reaper.GetTakeName(take) == name then return take, item end
      end
    end
    return nil
  end

  function Q.track(name)
    for i = 0, reaper.CountTracks(0) - 1 do
      local track = reaper.GetTrack(0, i)
      local _, track_name = reaper.GetTrackName(track)
      if track_name == name then return track end
    end
    return nil
  end

  --- REAPER's item selection becomes exactly `items`.
  function Q.select_items(items)
    reaper.SelectAllMediaItems(0, false)
    for _, item in ipairs(items) do reaper.SetMediaItemSelected(item, true) end
    reaper.UpdateArrange()
  end

  --- The .wav files of `dir`, sorted.
  function Q.list_wavs(dir)
    local names = {}
    local i = 0
    while true do
      local name = reaper.EnumerateFiles(dir, i)
      if not name then break end
      if name:lower():match("%.wav$") then names[#names + 1] = name end
      i = i + 1
    end
    table.sort(names)
    return names
  end

  --- The user's own material: every item on a track not added by the build (no "QA " prefix) whose active take is
  --- audio. Each entry { take, item, name (the take's), track (its name), midi = the item's MIDI take or nil }.
  function Q.user_items()
    local list = {}
    for i = 0, reaper.CountMediaItems(0) - 1 do
      local item = reaper.GetMediaItem(0, i)
      local track = reaper.GetMediaItem_Track(item)
      local _, track_name = reaper.GetTrackName(track)
      local take = reaper.GetActiveTake(item)
      if take and not reaper.TakeIsMIDI(take) and track_name:sub(1, #Q.QA_PREFIX) ~= Q.QA_PREFIX then
        local midi = nil
        for k = 0, reaper.CountTakes(item) - 1 do
          local other = reaper.GetTake(item, k)
          if other and reaper.TakeIsMIDI(other) then midi = other break end
        end
        list[#list + 1] = { take = take, item = item, name = reaper.GetTakeName(take), track = track_name, midi = midi }
      end
    end
    return list
  end

  ---------------------------------------------------------------------------
  -- 4. BUILD
  ---------------------------------------------------------------------------

  --- One audio item on `track` at `position`: a take named `take_name` on the file `path`, as long as the file
  --- (or `length`). Returns the item, its take and its length; nil and why when the file cannot be read.
  function Q.add_item(track, path, take_name, position, length)
    local source = reaper.PCM_Source_CreateFromFile(path)
    if not source then return nil, "REAPER cannot open " .. path end
    local source_len = reaper.GetMediaSourceLength(source)
    if not source_len or source_len <= 0 then
      reaper.PCM_Source_Destroy(source)
      return nil, "no length for " .. path .. " (is REAPER the front application?)"
    end
    local item = reaper.AddMediaItemToTrack(track)
    local take = reaper.AddTakeToMediaItem(item)
    reaper.SetMediaItemTake_Source(take, source)
    reaper.GetSetMediaItemTakeInfo_String(take, "P_NAME", take_name, true)
    reaper.SetMediaItemInfo_Value(item, "D_POSITION", position)
    reaper.SetMediaItemInfo_Value(item, "D_LENGTH", length or source_len)
    -- no fades and no loop: a test reads the item's audio from its first sample
    reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN", 0)
    reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN", 0)
    reaper.SetMediaItemInfo_Value(item, "D_FADEINLEN_AUTO", 0)
    reaper.SetMediaItemInfo_Value(item, "D_FADEOUTLEN_AUTO", 0)
    reaper.SetMediaItemInfo_Value(item, "B_LOOPSRC", 0)
    return item, take, length or source_len
  end

  function Q.add_track(name)
    local idx = reaper.CountTracks(0)
    reaper.InsertTrackAtIndex(idx, false)
    local track = reaper.GetTrack(0, idx)
    reaper.GetSetMediaTrackInfo_String(track, "P_NAME", name, true)
    return track
  end

  --- Makes the user's test project the QA project, in the one open tab (which guard_start allowed):
  ---   1. a rebuild starts from the last build's pristine file (from_live: from the project as it is in REAPER, to
  ---      take in material the user added); the first build saves the project as it is in REAPER, or opens it;
  ---   2. the first time only, a backup of it is written to Q.ORIGINAL (never overwritten, never read);
  ---   3. tracks a previous build added ("QA " prefix) are deleted, the "QA Synth" track is added with every synthetic
  ---      file as its own item (take name = file name without .wav), then `extra(Q)` adds more QA tracks;
  ---   4. the QA marker is set, the project saved, and that file copied to Q.PRISTINE.
  --- synth_files: the fixture names in order (gen_fixtures' G.FILES), already written to Q.SYNTH.
  --- Returns a summary { synth, user_items, tracks }, or nil and why.
  function Q.build(synth_files, extra, after_save, from_live)
    for _, name in ipairs(synth_files) do
      if not file_exists(Q.SYNTH .. "/" .. name .. ".wav") then
        return nil, "missing fixture " .. Q.SYNTH .. "/" .. name .. ".wav (run gen_fixtures.lua first)"
      end
    end
    if not file_exists(Q.RPP) then return nil, "the QA project is not there: " .. Q.RPP end
    reaper.RecursiveCreateDirectory(Q.DIR, 0)
    if file_exists(Q.PRISTINE) and not from_live then
      -- a rebuild starts from the last build (the user's tracks as they were then, no test leftovers)
      local ok, err = copy_file(Q.PRISTINE, Q.RPP)
      if not ok then return nil, err end
      reaper.Main_openProject("noprompt:" .. Q.RPP)
      if not is_qa_project(Q.project_file(-1)) then return nil, "could not open " .. Q.RPP end
    elseif is_qa_project(Q.project_file(-1)) then
      reaper.Main_SaveProject(0, false)   -- from_live / first build: the project as the user has it now
    else
      reaper.Main_openProject("noprompt:" .. Q.RPP)
      if not is_qa_project(Q.project_file(-1)) then return nil, "could not open " .. Q.RPP end
    end
    if not file_exists(Q.ORIGINAL) then
      local ok, err = copy_file(Q.RPP, Q.ORIGINAL)
      if not ok then return nil, "backup failed: " .. tostring(err) end
    end
    reaper.PreventUIRefresh(1)
    for i = reaper.CountTracks(0) - 1, 0, -1 do
      local track = reaper.GetTrack(0, i)
      local _, name = reaper.GetTrackName(track)
      if name:sub(1, #Q.QA_PREFIX) == Q.QA_PREFIX then reaper.DeleteTrack(track) end
    end
    local failed = nil
    local summary = { synth = 0 }
    local synth = Q.add_track(Q.QA_PREFIX .. "Synth")
    local pos = 0
    for _, name in ipairs(synth_files) do
      local item, why, len = Q.add_item(synth, Q.SYNTH .. "/" .. name .. ".wav", name, pos)
      if not item then failed = why; break end
      pos = pos + len + Q.ITEM_GAP_S
      summary.synth = summary.synth + 1
    end
    if not failed and extra then
      local ok, why = extra(Q)
      if ok == false then failed = why end
    end
    reaper.PreventUIRefresh(-1)
    if failed then return nil, failed end
    summary.user_items = #Q.user_items()
    summary.tracks = reaper.CountTracks(0)
    reaper.SetProjExtState(0, Q.MARKER_SECTION, Q.MARKER_KEY, "1")
    reaper.UpdateArrange()
    reaper.Main_OnCommand(40047, 0)   -- Peaks: Build any missing peaks
    reaper.Main_SaveProject(0, false)
    stamp_now()
    local ok, err = copy_file(Q.RPP, Q.PRISTINE)
    if not ok then return nil, err end
    if after_save then after_save(Q) end
    -- load what was saved, so the run works on the file exactly as a later reopen will find it
    ok, err = Q.open(true)
    if not ok then return nil, err end
    return summary
  end

  return Q
end
