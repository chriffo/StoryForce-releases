local C = {
    FILE_MAX=524288, SONG_MS_MAX=600000, SONG_NOTES_MAX=12000,
    CHUNK_BYTES=1100, CHUNK_EVENTS=80, CHUNKS_MAX=1000, NOTE_MS_MAX=20000,
    kinds={offer="H", chunk="C", stop="S", refuse="R", go="G", begin="B", position="P", finish="E"},
}

function C.uint(s, max)
    if type(s) ~= "string" or #s == 0 or #s > 7 or (#s > 1 and s:byte(1) == 48) then return nil end
    local n = 0
    for i = 1, #s do
        local digit = s:byte(i) - 48
        if digit < 0 or digit > 9 then return nil end
        n = n * 10 + digit
    end
    if n <= max then return n end
end

-- Rows in 'events' are usable only if the entire chunk passes.
function C.check(chunk, events)
    if type(chunk) ~= "string" or #chunk > C.CHUNK_BYTES or chunk:byte(-1) ~= 10 then return nil end
    local lines = sf.split(chunk, "\n", C.CHUNK_EVENTS + 2)
    local h = sf.split(lines[1], " ", 5)
    if #h ~= 4 or h[1] ~= "SNG1" then return nil end
    local index, first, count = C.uint(h[2], 999), C.uint(h[3], C.SONG_MS_MAX), C.uint(h[4], C.CHUNK_EVENTS)
    if not index or not first or not count or count == 0 or #lines ~= count+2 or lines[#lines] ~= "" then return nil end
    local t, ending, notes = first, first, 0
    for i = 1, count do
        local f = sf.split(lines[i+1], " ", 7)
        local dt, ch, key = C.uint(f[2], 60000), C.uint(f[3], 15), C.uint(f[4], 127)
        if not dt or not ch or not key then return nil end
        t = t + dt
        if t > C.SONG_MS_MAX then return nil end
        if f[1] == "p" and #f == 4 then
            if events then events[i] = {t, ch, key} end
            ending = math.max(ending, t)
        elseif f[1] == "n" and #f == 6 then
            local vel, dur = C.uint(f[5], 127), C.uint(f[6], C.NOTE_MS_MAX)
            if not vel or vel == 0 or not dur or dur == 0 or t + dur > C.SONG_MS_MAX then return nil end
            if events then events[i] = {t, ch, key, vel, dur} end
            notes = notes + 1
            ending = math.max(ending, t + dur)
        else
            return nil
        end
    end
    return index, first, t, count, notes, ending
end

function C.writer()
    return {chunks={}, body="", count=0, programs={}, specified={}}
end

local function header(index, t, count)
    return "SNG1 " .. index .. " " .. t .. " " .. count .. "\n"
end

function C.flush(w)
    if w.count == 0 then return end
    w.chunks[#w.chunks+1] = header(#w.chunks, w.first, w.count) .. w.body
    w.body, w.count, w.specified = "", 0, {}
end

-- A carried program makes each chunk independently playable after a seek.
function C.append(w, t, ch, key, vel, dur)
    while #w.chunks < C.CHUNKS_MAX do
        local first = w.count == 0 and t or w.first
        local dt = w.count == 0 and 0 or t-w.last
        local prefix, rows = "", 1
        if vel and not w.specified[ch] and (w.programs[ch] or 0) ~= 0 then
            prefix = "p " .. dt .. " " .. ch .. " " .. w.programs[ch] .. "\n"
            rows = 2
        end
        local delta = rows == 2 and 0 or dt
        local line
        if vel then
            line = "n " .. delta .. " " .. ch .. " " .. key .. " " .. vel .. " " .. dur .. "\n"
        else
            line = "p " .. delta .. " " .. ch .. " " .. key .. "\n"
        end
        local count = w.count + rows
        local bytes = #header(#w.chunks, first, count) + #w.body + #prefix + #line
        if count <= C.CHUNK_EVENTS and bytes <= C.CHUNK_BYTES and dt <= 60000 then
            w.body = w.body .. prefix .. line
            w.first, w.last, w.count = first, t, count
            w.specified[ch] = true
            if not vel then w.programs[ch] = key end
            return true
        end
        C.flush(w)
    end
    return false
end

-- Stable order for the performer's picker and its row actions.
C.catalog = {
    {"midi", "From MIDI", "Score arrangement"},
    {"piano", "Valachord", "Piano"},
    {"organ", "Nalargon", "Organ keyboard"},
    {"pluck", "Quetarra", "Acoustic guitar"},
    {"electric", "Xantha", "Electric guitar"},
    {"fanfar", "Fanfar", "Clarinet"},
    {"ommni", "Ommni Box", "Synth bass"},
    {"strings", "Hallikset", "Violin"},
    {"flute", "Chindinkalu flute", "Flute"},
    {"sax", "Slitherhorn", "Tenor saxophone"},
    {"pipes", "Opah-bladder bagpipes", "Bagpipes"},
    {"harmonica", "Growdi harmonique", "Harmonica"},
    {"marimba", "Balaxan", "Marimba"},
    {"cluster", "Cluster drum kit", "Rock drum kit"},
    {"gungan", "Gungan drum", "Hand drum"},
    {"ferrix", "Ferrix marching drum", "Snare drum"},
}
C.instruments = {}
for i, row in ipairs(C.catalog) do C.instruments[row[1]] = i end
-- Each instrument's own model in this package and its default placement on the playing emote
-- (bone,x,y,z,pitch,yaw,roll,scale), tuned in game with ADJUST. PICK MODEL or ADJUST replaces
-- both for that character. `seat`: the model brings its own chair (C.seated_emote).
local art = "models/plugins/instruments/"
C.models = {
    organ = {art.."nalargon.md3", "lfoot,6.2,1.1,-17.4,-90.8,-84.3,-141.0,100"},
    pluck = {art.."quetarra.md3", "chest,12.1,5.5,-15.8,-179.8,-6.1,114,100"},
    electric = {art.."xantha.md3", "chest,1.3,7.5,-25.4,-179.8,-6.1,158.2,93"},
    fanfar = {art.."fanfar.md3", "rhand,0,11,-3,70,0,0,7"},
    ommni = {art.."ommnibox.md3", "lfoot,4.3,4,7,108.2,-5.4,-1.9,20", seat=true},
    flute = {art.."flute.md3", "rhand,0,22.5,-8,70,155,0,100"},
    sax = {art.."slitherhorn.md3", "rhand,0,-4,2,70,0,0,13"},
    pipes = {art.."opah_bagpipes_play.md3", "neck,-5.3,9.7,-17.8,-39.2,-76.9,69.7,77"},
    harmonica = {art.."growdi.md3", "neck,-2,5.1,0.8,-177.5,0.3,174.9,82"},
    cluster = {art.."drumset.md3", "lfoot,13.8,-6.6,-5.9,-51.7,4.5,-176.4,77"},
    gungan = {art.."gungan_drum.md3", "lfoot,3.5,-6.6,14.6,-90.8,-84.3,-141.0,92"},
}
-- The emote an instrument plays unless the character chose another (the Manage CHANGE button).
C.emotes = {piano="console", organ="boborgan", marimba="console", pluck="bopguitar", electric="bopguitar",
    fanfar="bopwoodwind", ommni="bopsynth", flute="bopflute", sax="bopslitherhorn", pipes="bopbagpipe",
    harmonica="bopharmonica", cluster="bopdrums", gungan="bopconga", ferrix="sitlegs"}
-- An emote that lowers the player onto a seat of its own plays as the game's raw animation of the
-- same pose, which has no drop, when the shown model already brings the chair.
local unseated = {piano="BOTH_PIANO"}
function C.seated_emote(name, model)
    for _, default in pairs(C.models) do
        if default.seat and default[1] == model then return unseated[name:lower()] or name end
    end
    return name
end
-- The attachment an appearance record shows: the character's own choice ("own"), else the
-- instrument's model ("default") unless the character removed it (bare), else none.
function C.prop(id, record)
    if record.model then return record.model, record.placement, "own" end
    local default = not record.bare and C.models[id]
    if default then return default[1], default[2], "default" end
end
-- Drummers: the Cluster kit plays the rock kit's piece for each key; a single drum turns every
-- note into a hit on that drum. Automatic gives drummers channel 10 first.
C.drums = {cluster=true, gungan=true, ferrix=true}

-- The catalog instrument closest to a General MIDI program.
local family = {
    "piano", "marimba", "organ", "pluck", "ommni", "strings", "strings", "sax",
    "sax", "flute", "organ", "strings", "organ", "pluck", "marimba", "ferrix",
}
local programs = {
    [12]="marimba", [22]="harmonica", [26]="electric", [27]="electric",
    [28]="electric", [29]="electric", [30]="electric", [31]="electric",
    [43]="ommni", [68]="fanfar", [69]="fanfar", [70]="fanfar", [71]="fanfar", [109]="pipes",
}
function C.natural(program)
    return programs[program] or family[(program or 0)//8+1]
end

-- A set of 1-based MIDI channels as an ascending "<channel>,<channel>" list, and back to a bit
-- mask (bit 0 is channel 1). An empty, repeated, zero or out-of-range list is nil.
function C.channels_text(mask)
    local out = {}
    for channel = 1, 16 do
        if mask & (1 << (channel-1)) ~= 0 then out[#out+1] = channel end
    end
    return table.concat(out, ",")
end

function C.channels(text)
    if type(text) ~= "string" or text == "" then return nil end
    local fields = sf.split(text, ",", 17)
    if #fields > 16 then return nil end
    local mask = 0
    for _, field in ipairs(fields) do
        local channel = C.uint(field, 16)
        if not channel or channel == 0 or mask & (1 << (channel-1)) ~= 0 then return nil end
        mask = mask | (1 << (channel-1))
    end
    return mask
end

-- A score's parts as "<channel>.<program>.<notes>" joined by commas, or "-" for none yet.
-- Channels are 1-based; program is the one sounding at the channel's first note.
function C.parts_text(parts)
    local out = {}
    for channel = 1, 16 do
        local part = parts[channel]
        if part then out[#out+1] = channel .. "." .. part.program .. "." .. part.notes end
    end
    return #out > 0 and table.concat(out, ",") or "-"
end

function C.parts(text)
    local parts = {}
    if text == "-" then return parts end
    if type(text) ~= "string" then return nil end
    local fields = sf.split(text, ",", 17)
    if #fields > 16 then return nil end
    for _, field in ipairs(fields) do
        local f = sf.split(field, ".", 4)
        local channel, program, notes = C.uint(f[1], 16), C.uint(f[2], 127), C.uint(f[3], C.SONG_NOTES_MAX)
        if #f ~= 3 or not channel or channel == 0 or not program or not notes or notes == 0 or parts[channel] then
            return nil
        end
        parts[channel] = {program=program, notes=notes}
    end
    return parts
end

-- All group parts follow one timeline. A channel can be doubled by several players.
function C.note_routes(spec)
    if type(spec) ~= "string" or spec:sub(1, 1) ~= "@" then return nil end
    local fields = sf.split(spec:sub(2), ",", 17)
    if #fields ~= 16 then return nil end
    local routes, assigned = {}, false
    for ch, field in ipairs(fields) do
        if field ~= "-" then
            local players = sf.split(field, "+", 17)
            if #players > 16 then return nil end
            for _, id in ipairs(players) do
                if not C.instruments[id] or id == "midi" then return nil end
            end
            routes[ch], assigned = players, true
        end
    end
    if assigned then return routes end
end

return C
