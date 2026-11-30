-- QA build, Task 12: the "QA Edge" track (items that are unusual in one way each), a folder with a take named like
-- another, and the "QA Load" track (50 copies of scale_Cmaj). Called by Q.build (runner mode "build"). REAPER only.
local E = {}

E.LOAD_COPIES = 50

--- Every edge item: take name -> how it is made (from detuned_Cmaj unless `file` says otherwise).
--- rate / preserve: D_PLAYRATE and B_PPITCH; offset: D_STARTOFFS (seconds of source skipped); pitch: D_PITCH;
--- loop_x: B_LOOPSRC with the item `loop_x` times the source; len: the item's length; reverse; two_takes; midi; empty;
--- offline (its own copy of the source; the case sets it offline with "Item: Set selected media temporarily offline").
E.ITEMS = {
  { name = "edge_offset",      offset = 0.7 },
  { name = "edge_rate_0.8_pp", rate = 0.8, preserve = true },
  { name = "edge_rate_0.8",    rate = 0.8, preserve = false },
  { name = "edge_rate_1.25",   rate = 1.25, preserve = false },
  { name = "edge_reversed",    reverse = true },
  { name = "edge_looped",      loop_x = 2 },
  { name = "edge_pitch_2st",   pitch = 2 },
  { name = "edge_two_takes",   two_takes = true },
  { name = "edge_midi",        midi = true },
  { name = "edge_empty",       empty = true },
  { name = "edge_offline",     offline = true },
  { name = "edge_40ms",        len = 0.04 },
}

--- The offline item's source: its own copy of detuned_Cmaj (taking it offline leaves the Synth item alone).
function E.offline_paths(Q)
  return Q.DIR .. "/media/edge_offline_source.wav"
end

local function copy(from, to)
  local f = io.open(from, "rb")
  if not f then return false end
  local data = f:read("a"); f:close()
  local g = io.open(to, "wb")
  if not g then return false end
  g:write(data); g:close()
  return true
end

--- Adds the QA Edge, QA Folder / QA Child and QA Load tracks. Returns true, or false and why.
function E.build(Q)
  local detuned = Q.SYNTH .. "/detuned_Cmaj.wav"
  local edge = Q.add_track(Q.QA_PREFIX .. "Edge")
  local pos = 0
  for _, spec in ipairs(E.ITEMS) do
    local item, take, len
    if spec.midi then
      item = reaper.CreateNewMIDIItemInProj(edge, pos, pos + 2, false)
      take = item and reaper.GetActiveTake(item)
      if take then reaper.GetSetMediaItemTakeInfo_String(take, "P_NAME", spec.name, true) end
      len = 2
    elseif spec.empty then
      item = reaper.AddMediaItemToTrack(edge)
      reaper.SetMediaItemInfo_Value(item, "D_POSITION", pos)
      reaper.SetMediaItemInfo_Value(item, "D_LENGTH", 2)
      reaper.GetSetMediaItemInfo_String(item, "P_NOTES", spec.name, true)
      len = 2
    else
      local file = detuned
      if spec.offline then
        local path = E.offline_paths(Q)
        if not copy(detuned, path) then return false, "cannot copy the offline source" end
        file = path
      end
      item, take, len = Q.add_item(edge, file, spec.name, pos)
      if not item then return false, take end
      if spec.offset then
        reaper.SetMediaItemTakeInfo_Value(take, "D_STARTOFFS", spec.offset)
        len = len - spec.offset
        reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
      end
      if spec.rate then
        reaper.SetMediaItemTakeInfo_Value(take, "D_PLAYRATE", spec.rate)
        reaper.SetMediaItemTakeInfo_Value(take, "B_PPITCH", spec.preserve and 1 or 0)
        len = len / spec.rate
        reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
      end
      if spec.pitch then reaper.SetMediaItemTakeInfo_Value(take, "D_PITCH", spec.pitch) end
      if spec.loop_x then
        reaper.SetMediaItemInfo_Value(item, "B_LOOPSRC", 1)
        len = len * spec.loop_x
        reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
      end
      if spec.len then
        len = spec.len
        reaper.SetMediaItemInfo_Value(item, "D_LENGTH", len)
      end
      if spec.reverse then
        Q.select_items({ item })
        reaper.Main_OnCommand(41051, 0)   -- Item properties: Toggle take reverse
      end
      if spec.two_takes then
        -- take 1: steady_A3; take 2 (active): detuned_Cmaj, named as the item
        local first = reaper.AddTakeToMediaItem(item)
        local src = reaper.PCM_Source_CreateFromFile(Q.SYNTH .. "/steady_A3.wav")
        reaper.SetMediaItemTake_Source(first, src)
        reaper.GetSetMediaItemTakeInfo_String(first, "P_NAME", spec.name .. "_take1", true)
        reaper.SetActiveTake(take)
      end
    end
    pos = pos + len + Q.ITEM_GAP_S
  end
  reaper.SelectAllMediaItems(0, false)

  -- a folder whose child holds a take named like the Synth track's detuned_Cmaj
  local folder = Q.add_track(Q.QA_PREFIX .. "Folder")
  local child = Q.add_track(Q.QA_PREFIX .. "Child")
  reaper.SetMediaTrackInfo_Value(folder, "I_FOLDERDEPTH", 1)
  reaper.SetMediaTrackInfo_Value(child, "I_FOLDERDEPTH", -1)
  local ok, why = Q.add_item(child, detuned, "detuned_Cmaj", 0)
  if not ok then return false, why end

  local load = Q.add_track(Q.QA_PREFIX .. "Load")
  pos = 0
  for i = 1, E.LOAD_COPIES do
    local item, err, len = Q.add_item(load, Q.SYNTH .. "/scale_Cmaj.wav", string.format("load_%02d", i), pos)
    if not item then return false, err end
    pos = pos + len + 0.2
  end
  return true
end

--- After the save: nothing. (Renaming the offline item's file away made REAPER ask "Replace missing file..." on every
--- project load, which blocks a run: the offline case takes the source offline itself, with REAPER's own action.)
function E.after_save(_Q) end

return E
