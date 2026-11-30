-- QA probe: reads REAPER's real state for the test cases (take Pitch envelope, saved take data, undo history,
-- ExtState, audio). The functions of section 1 are pure Lua (tested outside REAPER by probe_spec.lua); the rest
-- call REAPER and run only inside it.
--   local P = require("probe")(S)     -- S: the script's internals (FANCY_PITCH_QA.S), nil for the pure parts

return function(S)
  local P = {}

  P.EXT_SECTION = "FancyScripts"

  -----------------------------------------------------------------------------
  -- 1. PURE PARTS
  -----------------------------------------------------------------------------

  --- A take envelope chunk -> { active = boolean, points = { { time, value, shape } } }.
  function P.parse_env_chunk(chunk)
    local env = { active = false, points = {} }
    for line in (chunk .. "\n"):gmatch("%s*([^\n]-)\r?\n") do
      local act = line:match("^ACT%s+(%-?%d+)")
      if act then env.active = act == "1" end
      local time, value, rest = line:match("^PT%s+(%S+)%s+(%S+)%s*(.*)$")
      if time then
        env.points[#env.points + 1] = { time = tonumber(time), value = tonumber(value),
                                        shape = tonumber(rest:match("^(%-?%d+)")) or 0 }
      end
    end
    return env
  end

  --- The fundamental of a steady periodic wave from its upward zero crossings (independent of the script's
  --- detector). A crossing counts once the wave has first dipped below -10 % of its peak, so ripples near zero
  --- are not counted. nil for silence or fewer than two crossings.
  function P.zero_cross_hz(samples, sr)
    local n = #samples
    local peak = 0
    for i = 1, n do
      local a = samples[i]
      if a < 0 then a = -a end
      if a > peak then peak = a end
    end
    if peak <= 0 then return nil end
    local low = -0.1 * peak
    local armed = false
    local first, last, crossings = nil, nil, 0
    for i = 2, n do
      local a, b = samples[i - 1], samples[i]
      if b < low then
        armed = true
      elseif armed and a < 0 and b >= 0 then
        local pos = (i - 1) + (0 - a) / (b - a)   -- fractional sample index of the crossing
        if not first then first = pos end
        last = pos
        crossings = crossings + 1
        armed = false
      end
    end
    if crossings < 2 then return nil end
    return (crossings - 1) * sr / (last - first)
  end

  function P.hz_to_midi(hz) return 69 + 12 * math.log(hz / 440, 2) end

  --- The distance from b up to a in cents (both MIDI note numbers, fractional).
  function P.cents(midi_a, midi_b) return (midi_a - midi_b) * 100 end

  function P.median(list)
    local n = #list
    if n == 0 then return nil end
    local sorted = {}
    for i = 1, n do sorted[i] = list[i] end
    table.sort(sorted)
    if n % 2 == 1 then return sorted[(n + 1) // 2] end
    return (sorted[n // 2] + sorted[n // 2 + 1]) / 2
  end

  --- The keys (in file order) and values of one section of an .ini text.
  function P.ini_section(text, section)
    local keys, values = {}, {}
    local inside = false
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
      line = line:gsub("\r$", "")
      local header = line:match("^%[(.-)%]%s*$")
      if header then
        inside = header == section
      elseif inside then
        local k, v = line:match("^([^=]+)=(.*)$")
        if k then
          keys[#keys + 1] = k
          values[k] = v
        end
      end
    end
    return keys, values
  end

  --- A copy of `v` that JSON.encode writes as valid JSON: in strings, ASCII control characters (not new lines)
  --- become spaces and a byte sequence that is not UTF-8 loses its non-ASCII bytes; numbers that are not finite
  --- become strings; functions and other values are dropped. (Not %c: on macOS it also matches bytes 0x80-0x9F.)
  function P.json_clean(v)
    local kind = type(v)
    if kind == "string" then
      v = v:gsub("[\0\1-\9\11-\31\127]", " ")
      if not utf8.len(v) then v = v:gsub("[\128-\255]", "?") end
      return v
    elseif kind == "number" then
      if v ~= v then return "nan" end
      if v == math.huge then return "inf" end
      if v == -math.huge then return "-inf" end
      return v
    elseif kind == "table" then
      local out = {}
      for k, x in pairs(v) do out[k] = P.json_clean(x) end
      return out
    elseif kind == "boolean" then
      return v
    end
    return nil
  end

  local SNAP_MAGIC = "FANCYQA-EXTSTATE-1\n"

  --- { key = value } -> text that holds any bytes exactly (each value by its length), keys sorted.
  function P.snapshot_encode(values)
    local keys = {}
    for k in pairs(values) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = { SNAP_MAGIC }
    for _, k in ipairs(keys) do
      out[#out + 1] = k .. "\t" .. #values[k] .. "\n" .. values[k] .. "\n"
    end
    return table.concat(out)
  end

  --- The inverse of snapshot_encode; nil when the text is not a snapshot.
  function P.snapshot_decode(text)
    if type(text) ~= "string" or text:sub(1, #SNAP_MAGIC) ~= SNAP_MAGIC then return nil end
    local values = {}
    local pos = #SNAP_MAGIC + 1
    while pos <= #text do
      local key, len, after = text:match("^([^\t\n]+)\t(%d+)\n()", pos)
      if not key then return nil end
      len = tonumber(len)
      values[key] = text:sub(after, after + len - 1)
      pos = after + len + 1
    end
    return values
  end

  -----------------------------------------------------------------------------
  -- 2. ENVELOPE AND TAKE DATA
  -----------------------------------------------------------------------------

  --- The raw chunk of the take's Pitch envelope, or nil when the take has none.
  function P.env_chunk(take)
    if not take then return nil end
    local env = reaper.GetTakeEnvelopeByName(take, "Pitch")
    if not env then return nil end
    local ok, chunk = reaper.GetEnvelopeStateChunk(env, "", false)
    if not ok then return nil end
    return chunk
  end

  --- The take's Pitch envelope as parse_env_chunk gives it, or nil.
  function P.env(take)
    local chunk = P.env_chunk(take)
    if not chunk then return nil end
    return P.parse_env_chunk(chunk)
  end

  --- What the take stores under P_EXT:fancy_pitch_data ("" when nothing).
  function P.take_raw(take)
    if not take then return "" end
    local ok, raw = reaper.GetSetMediaItemTakeInfo_String(take, "P_EXT:fancy_pitch_data", "", false)
    if not ok or not raw then return "" end
    return raw
  end

  --- The take's saved model, decoded by the script's own loader (never a second decoder). nil when the take has
  --- none or the script cannot read it.
  function P.take_data(take)
    local raw = S.read_take_raw(take)
    if raw == "" then return nil end
    return S.load_take_data(take, raw)
  end

  function P.take_guid(take)
    local ok, guid = reaper.GetSetMediaItemTakeInfo_String(take, "GUID", "", false)
    if ok and guid ~= "" then return guid end
    return nil
  end

  -----------------------------------------------------------------------------
  -- 3. UNDO HISTORY
  -----------------------------------------------------------------------------

  function P.undo_label() return reaper.Undo_CanUndo2(0) end
  function P.redo_label() return reaper.Undo_CanRedo2(0) end
  function P.change_count() return reaper.GetProjectStateChangeCount(0) end

  -----------------------------------------------------------------------------
  -- 4. EXTSTATE (section FancyScripts)
  -----------------------------------------------------------------------------

  local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local text = f:read("a")
    f:close()
    return text
  end

  local function write_file(path, text)
    local f, err = io.open(path, "wb")
    if not f then return false, err end
    f:write(text)
    f:close()
    return true
  end

  P.read_file, P.write_file = read_file, write_file

  function P.ext_ini_path() return reaper.GetResourcePath() .. "/reaper-extstate.ini" end

  --- Every persisted key of the section (from reaper-extstate.ini: REAPER has no call that lists them) with the
  --- value REAPER holds for it now.
  function P.ext_read()
    local keys = P.ini_section(read_file(P.ext_ini_path()) or "", P.EXT_SECTION)
    local values = {}
    for _, k in ipairs(keys) do
      if reaper.HasExtState(P.EXT_SECTION, k) then values[k] = reaper.GetExtState(P.EXT_SECTION, k) end
    end
    return values
  end

  --- Saves every key of the section to `path`. Returns the number of keys, or nil and why.
  function P.ext_snapshot(path)
    local values = P.ext_read()
    local n = 0
    for _ in pairs(values) do n = n + 1 end
    local ok, err = write_file(path, P.snapshot_encode(values))
    if not ok then return nil, "cannot write " .. path .. ": " .. tostring(err) end
    return n
  end

  --- Puts the section back as `path` holds it: every saved key is set (persisted), every other persisted key of
  --- the section is deleted. Returns the number of keys restored, or nil and why.
  function P.ext_restore(path)
    local saved = P.snapshot_decode(read_file(path))
    if not saved then return nil, "not a snapshot: " .. path end
    for k in pairs(P.ext_read()) do
      if saved[k] == nil then reaper.DeleteExtState(P.EXT_SECTION, k, true) end
    end
    local n = 0
    for k, v in pairs(saved) do
      if not reaper.HasExtState(P.EXT_SECTION, k) or reaper.GetExtState(P.EXT_SECTION, k) ~= v then
        reaper.SetExtState(P.EXT_SECTION, k, v, true)
      end
      n = n + 1
    end
    return n
  end

  --- Whether the section equals the snapshot at `path`; the second value lists what differs.
  function P.ext_equals(path)
    local saved = P.snapshot_decode(read_file(path))
    if not saved then return false, { "not a snapshot: " .. path } end
    local now = P.ext_read()
    local diff = {}
    for k, v in pairs(saved) do
      if now[k] ~= v then diff[#diff + 1] = k .. ": saved '" .. v .. "', now '" .. tostring(now[k]) .. "'" end
    end
    for k in pairs(now) do
      if saved[k] == nil then diff[#diff + 1] = k .. ": not in the snapshot" end
    end
    table.sort(diff)
    return #diff == 0, diff
  end

  -----------------------------------------------------------------------------
  -- 5. AUDIO
  -----------------------------------------------------------------------------

  --- The take's audio between t0 and t1 (seconds from the item's start) as REAPER plays it: a fresh take audio
  --- accessor, so an active Pitch envelope is heard and a bypassed one is not. Returns the samples (mono mix) and
  --- the sample rate they were read at (the source's), or nil and why.
  local read_audio_main
  function P.read_audio(take, t0, t1)
    -- the accessor reads only in the main Lua state (H.main: REAPER gives nothing back inside a coroutine)
    return require("harness").main(read_audio_main, take, t0, t1)
  end

  read_audio_main = function(take, t0, t1)
    local source = take and reaper.GetMediaItemTake_Source(take)
    if not source then return nil, "no source" end
    local sr = reaper.GetMediaSourceSampleRate(source)
    if sr and sr > 0 then sr = math.floor(sr + 0.5) end   -- an integer: the accessor takes one
    if not sr or sr <= 0 then return nil, "the source reports no sample rate (offline, or REAPER is in the background)" end
    local channels = math.max(1, math.min(2, reaper.GetMediaSourceNumChannels(source) or 1))
    local accessor = reaper.CreateTakeAudioAccessor(take)
    if not accessor then return nil, "no audio accessor" end
    local total = math.floor((t1 - t0) * sr + 0.5)
    local samples = {}
    local block = 16384
    local buf = reaper.new_array(block * channels)
    local done = 0
    local failed = nil
    while done < total do
      local n = math.min(block, total - done)
      buf.clear()
      local got = reaper.GetAudioAccessorSamples(accessor, sr, channels, t0 + done / sr, n, buf)
      if type(got) ~= "number" or got < 0 then
        failed = string.format("GetAudioAccessorSamples gave %s (rate %s, channels %s, at %.3f s, %s samples)",
          tostring(got), tostring(sr), tostring(channels), t0 + done / sr, tostring(n))
        break
      end
      local got_samples = buf.table(1, n * channels)   -- a plain table: indexing a reaper.array is slow
      if channels == 1 then
        for i = 1, n do samples[done + i] = got_samples[i] end
      else
        for i = 1, n do samples[done + i] = (got_samples[2 * i - 1] + got_samples[2 * i]) / 2 end
      end
      done = done + n
    end
    reaper.DestroyAudioAccessor(accessor)
    if failed then return nil, failed end
    return samples, sr
  end

  --- The pitch of `samples` over time, measured with the script's own detector (S.yin_process_block), block 2048,
  --- hop 512, 60 to 1200 Hz: { { time = block centre in seconds, midi } } for every block that has a pitch.
  --- Measures audio only after Layer 2(a) has checked that detector against known pitches.
  function P.pitch_track(samples, sr, opts)
    opts = opts or {}
    local block, hop = opts.block or 2048, opts.hop or 512
    local params = { block_size = block, min_freq = opts.min_freq or 60, max_freq = opts.max_freq or 1200,
                     threshold = opts.threshold or 0.15 }
    local out = {}
    local buf = {}
    for start = 1, #samples - block + 1, hop do
      for i = 1, block do buf[i] = samples[start + i - 1] end
      local _, freq = S.yin_process_block(buf, sr, params)
      if freq and freq > 0 then
        out[#out + 1] = { time = (start - 1 + block / 2) / sr, midi = P.hz_to_midi(freq) }
      end
    end
    return out
  end

  --- The median MIDI pitch of a pitch track between t0 and t1 (track times), or nil when no block has a pitch there.
  function P.track_median(track, t0, t1)
    local list = {}
    for _, f in ipairs(track) do
      if f.time >= t0 and f.time <= t1 then list[#list + 1] = f.midi end
    end
    return P.median(list), #list
  end

  return P
end
