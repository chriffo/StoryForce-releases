local midi = {SLICE=160}
local state
local PAGE = 65536
local QUEUE_PAGE = 128

function midi.close()
    state = nil
    midi.chunks, midi.notes, midi.ms, midi.progress = {}, 0, 0, 0
    midi.channels, midi.channelMask = {}, 0
    -- Per 1-based channel: notes, and the program sounding at the first of them.
    midi.counts, midi.programs = {}, {}
end

function midi.open(read, size)
    midi.close()
    if size and size > C.FILE_MAX then return "too_big" end
    if type(read) ~= "function" or (size and size < 0) then return "invalid" end
    local writer = C.writer()
    state = {read=read, size=size, pages={}, loaded=0, phase="load", tracks={}, writer=writer,
             queue={}, head=0, tail=0, keys={}, pedal={}, held={}, tick=0, units=0,
             tempo=500000, now=0, endTime=0, consumed=0, events=0,
             volume={}, expression={}, level={}, program={}}
    midi.chunks = writer.chunks
    return "more"
end

local function byte(s, pos)
    return s.pages[pos // PAGE + 1]:byte(pos % PAGE + 1)
end

local function number(s, pos, width)
    local n = 0
    for i = pos, pos + width - 1 do n = n * 256 + byte(s, i) end
    return n
end

local function load_page(s)
    local want = math.min(PAGE, (s.size or C.FILE_MAX+1) - s.loaded)
    if want > 0 then
        local data = s.read(s.loaded, want)
        if type(data) ~= "string" or #data > want or (s.size and #data ~= want) then return "invalid" end
        s.pages[#s.pages+1] = data
        s.loaded = s.loaded + #data
        if s.loaded > C.FILE_MAX then return "too_big" end
        midi.progress = s.loaded * 20 // math.max(1, s.size or C.FILE_MAX)
        if #data == want and s.loaded ~= s.size then return end
    end
    if s.loaded < 14 or number(s, 0, 4) ~= 0x4d546864 then return "invalid" end
    local len, format = number(s, 4, 4), number(s, 8, 2)
    s.trackCount, s.division = number(s, 10, 2), number(s, 12, 2)
    if len < 6 or len > s.loaded-8 or format > 1 or s.trackCount < 1 or s.trackCount > 32
        or (format == 0 and s.trackCount ~= 1) or s.division < 1 or s.division >= 32768 then return "invalid" end
    s.seek, s.phase, s.read = len+8, "tracks", nil
    s.consumed = s.seek
end

local function vlq(s, tr)
    local n = 0
    for i = 1, 4 do
        if tr.pos == tr.limit then return nil end
        local b = byte(s, tr.pos)
        tr.pos = tr.pos+1
        n = n*128 + b%128
        if b < 128 then return n end
    end
end

local function scan_track(s)
    local pos = s.seek
    if pos == s.loaded then
        if #s.tracks ~= s.trackCount then return "invalid" end
        s.phase = "play"
        return
    end
    if s.loaded-pos < 8 then return "invalid" end
    local tag, len = number(s, pos, 4), number(s, pos+4, 4)
    if len > s.loaded-pos-8 then return "invalid" end
    s.seek = pos+8+len
    if tag ~= 0x4d54726b then
        s.consumed = s.consumed+8+len
        return
    end
    if #s.tracks == s.trackCount then return "invalid" end
    local tr = {pos=pos+8, limit=s.seek}
    tr.tick = vlq(s, tr)
    if not tr.tick then return "invalid" end
    s.tracks[#s.tracks+1] = tr
    s.consumed = s.consumed+tr.pos-pos
end

-- One packed integer per pending event. Whole pages are dropped as the writer catches up.
local function queue(s, ch, key, vel)
    local index = s.tail
    local page = index // QUEUE_PAGE
    if index % QUEUE_PAGE == 0 then s.queue[page] = {} end
    s.queue[page][index % QUEUE_PAGE+1] = (((s.now*16+ch)*128+key)*128+vel)*32768
    s.tail = index+1
    return index
end

local function finish_key(s, id)
    local index = s.keys[id]
    if not index then return end
    local page, slot = s.queue[index // QUEUE_PAGE], index % QUEUE_PAGE+1
    local packed = page[slot]
    local dur = math.min(C.NOTE_MS_MAX, math.max(1, s.now - (packed >> 33)))
    page[slot] = packed + dur
    s.keys[id] = nil
    local held = s.held[id // 128]
    if held then held[id] = nil end
end

local function write_front(s)
    local i = s.head
    if i == s.tail then return false end
    local page, slot = s.queue[i // QUEUE_PAGE], i % QUEUE_PAGE+1
    local packed = page[slot]
    local t, ch, key = packed >> 33, (packed >> 29) & 15, (packed >> 22) & 127
    local vel, dur = (packed >> 15) & 127, packed & 32767
    if vel ~= 0 and dur == 0 then
        if s.phase ~= "end" and s.now - t < C.NOTE_MS_MAX then return false end
        finish_key(s, ch*128+key)
        dur = page[slot] & 32767
    end
    if t+dur > C.SONG_MS_MAX then return "too_long" end
    if not C.append(s.writer, t, ch, key, vel ~= 0 and vel or nil, dur) then return "too_many" end
    s.endTime = math.max(s.endTime, t+dur)
    page[slot] = nil
    if slot == QUEUE_PAGE then s.queue[i // QUEUE_PAGE] = nil end
    s.head = i+1
    return true
end

local function channel(s, tr, status, first)
    local kind, ch = status // 16, status % 16
    local width = (kind == 12 or kind == 13) and 1 or 2
    if tr.limit-tr.pos < width then return "invalid" end
    local key = first or byte(s, tr.pos)
    local vel = width == 2 and byte(s, tr.pos+1) or 0
    if key >= 128 or vel >= 128 then return "invalid" end
    tr.pos = tr.pos+width
    local id = ch*128+key
    if kind == 9 and vel > 0 then
        midi.channelMask = midi.channelMask | (1 << ch)
        midi.notes = midi.notes+1
        if midi.notes > C.SONG_NOTES_MAX then return "too_many" end
        finish_key(s, id)
        local count = midi.counts[ch+1]
        if not count then midi.programs[ch+1], count = s.program[ch] or 0, 0 end
        midi.counts[ch+1] = count+1
        local level = s.level[ch]
        if level then vel = math.max(1, (vel*level + 8192) // 16384) end
        s.keys[id] = queue(s, ch, key, vel)
    elseif kind == 8 or kind == 9 then
        if s.keys[id] then
            if s.pedal[ch] then s.held[ch][id] = true else finish_key(s, id) end
        end
    elseif kind == 11 and key == 64 then
        if vel >= 64 then
            s.pedal[ch] = true
            if not s.held[ch] then s.held[ch] = {} end
        elseif s.pedal[ch] then
            s.pedal[ch], s.lifting = nil, ch
        end
    elseif kind == 11 and (key == 7 or key == 11 or key == 121) then
        -- Channel volume and expression scale later notes, as a fraction of the General MIDI
        -- defaults (volume 100, expression 127). Louder than the default leaves notes as written.
        if key == 7 then s.volume[ch] = vel
        elseif key == 11 then s.expression[ch] = vel
        else s.expression[ch] = nil end
        local volume, expression = math.min(100, s.volume[ch] or 100), s.expression[ch] or 127
        local level = volume*volume*expression*expression*16384 // 161290000
        s.level[ch] = level < 16384 and level or nil
    elseif kind == 12 then
        s.program[ch] = key
        queue(s, ch, key, 0)
    end
    if s.tail > C.CHUNKS_MAX*C.CHUNK_EVENTS then return "too_many" end
end

local function event(s, tr)
    local start = tr.pos
    if start >= tr.limit then return "invalid" end
    local dt = tr.tick-s.tick
    s.units, s.tick = s.units + dt*s.tempo, tr.tick
    if s.units > C.SONG_MS_MAX*1000*s.division then return "too_long" end
    s.now = s.units // (1000*s.division)
    local status, first = byte(s, tr.pos), nil
    if status < 128 then
        if not tr.running then return "invalid" end
        first, status = status, tr.running
    else
        tr.pos = tr.pos+1
    end
    if status < 240 then
        tr.running = status
        local why = channel(s, tr, status, first)
        if why then return why end
    else
        tr.running = nil
        local meta
        if status == 255 then
            if tr.pos == tr.limit then return "invalid" end
            meta = byte(s, tr.pos)
            tr.pos = tr.pos+1
            if meta >= 128 then return "invalid" end
        elseif status ~= 240 and status ~= 247 then
            return "invalid"
        end
        local len = vlq(s, tr)
        if not len or len > tr.limit-tr.pos then return "invalid" end
        if meta == 81 then
            if len ~= 3 then return "invalid" end
            s.tempo = number(s, tr.pos, len)
            if s.tempo == 0 then return "invalid" end
        elseif meta == 47 then
            if len ~= 0 or tr.pos ~= tr.limit then return "invalid" end
            tr.tick = nil
        end
        tr.pos = tr.pos+len
    end
    if tr.tick then
        local delta = vlq(s, tr)
        if not delta then return "invalid" end
        tr.tick = tr.tick+delta
    end
    s.consumed = s.consumed+tr.pos-start
end

local function advance(s)
    if s.phase == "tracks" then return scan_track(s) end
    local emitted = write_front(s)
    if emitted then return emitted ~= true and emitted or nil end
    if s.lifting then
        local id = next(s.held[s.lifting])
        if id then finish_key(s, id) else s.lifting = nil end
        return
    end
    if s.phase == "end" then
        if midi.notes == 0 then return "empty" end
        C.flush(s.writer)
        for ch = 0, 15 do
            if midi.channelMask & (1 << ch) ~= 0 then midi.channels[#midi.channels+1] = ch+1 end
        end
        midi.ms, midi.progress = math.max(s.now, s.endTime), 100
        return "done"
    end
    local earliest
    for i = 1, #s.tracks do
        local tr = s.tracks[i]
        if tr.tick and (not earliest or tr.tick < earliest.tick) then earliest = tr end
    end
    if earliest then return event(s, earliest) end
    s.phase = "end"
end

function midi.step(n)
    local s = state
    if not s then return "invalid" end
    local result
    if s.phase == "load" then
        result = load_page(s)
    else
        for i = 1, math.min(n, midi.SLICE) do
            result = advance(s)
            if result then break end
        end
        if not result then midi.progress = math.min(99, 20 + s.consumed*80 // s.loaded) end
    end
    if not result then return "more" end
    state = nil
    if result ~= "done" then midi.close() end
    return result
end

midi.close()
return midi
