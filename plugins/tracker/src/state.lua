-- Client state shared by the receiver and director modules, and the helpers they use. The packer
-- binds this module as local C before them; client.lua sets C.render.
local C = {}
C.WIRE = "TF9"
C.SLOTS = 8
C.MAX = 4294967295
C.CHIP = "models/plugins/tracker/tracking_chip.md3"
C.placed = {}              -- slot -> name of every placed transmitter (what the keypad lists)
C.tuned = 0                -- the tuned slot; 0 is none (the server's state reply sets it)
C.given, C.held, C.listening, C.known, C.dead = false, false, false, false, false
C.canDirect, C.wasDirector, C.expectDirector = false, false, false
C.waiting = nil
C.carriedId, C.carriedSelected, C.plantArmed, C.refreshCustody = 0, false, false, false
C.shown, C.tab, C.dirTab = false, "receiver", "transmitters"
C.notice, C.noticeTone = "", "muted"
C.chirp, C.prefsRead, C.stock = 1, false, false
C.blindFace = true
C.render = function() end

function C.number(s, limit)
    if type(s) ~= "string" or #s == 0 or #s > 10 or (#s > 1 and string.byte(s, 1) == 48) then return nil end
    local value = 0
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 48 or b > 57 then return nil end
        value = value * 10 + b - 48
        if value > limit then return nil end
    end
    return value
end

-- Scene generations are 64-bit host integers. Keep counters exact when echoing
-- a reviewed edit, including generations above the transmitter serial limit.
function C.counter(s)
    if type(s) ~= "string" or #s == 0 or #s > 19 then return nil end
    local n = tonumber(s)
    if n and n >= 0 and tostring(math.floor(n)) == s then return math.floor(n) end
end

function C.flag(s) return s == "0" or s == "1" end

-- A transmitter's one name: 1..10 printable characters, never " % ; \ or |.
function C.name(s)
    if type(s) ~= "string" or #s < 1 or #s > 10 or sf.clean(s, 10) ~= s then return false end
    for i = 1, #s do
        local b = string.byte(s, i)
        if b == 34 or b == 37 or b == 59 or b == 92 then return false end
    end
    return true
end
function C.defaultName(slot) return "TX " .. slot end
function C.nameOf(slot) return C.placed[slot] or C.defaultName(slot) end

-- "slot=name|slot=name" (placed transmitters only, possibly none) -> {slot = name}, or nil.
function C.parsePlaced(s)
    local out = {}
    if s == "" then return out end
    local parts = sf.split(s, "|", C.SLOTS + 1)
    if #parts > C.SLOTS then return nil end
    for _, part in ipairs(parts) do
        local slot = C.number(string.sub(part, 1, 1), C.SLOTS)
        local name = string.sub(part, 3)
        if not slot or slot < 1 or out[slot] or string.sub(part, 2, 2) ~= "=" or not C.name(name) then return nil end
        out[slot] = name
    end
    return out
end

function C.report(tone, s)
    C.noticeTone, C.notice = tone, sf.clean(s, 76)
end

function C.send(body)
    if sf.send(C.WIRE .. "\n" .. body) then return true end
    C.report("bad", "The server plugin is not connected.")
    return false
end

function C.clock()
    local t = sf.now()
    return t and math.floor(t * 1000) or nil
end

-- Both preferences live on this player's own client and no director can change them.
function C.readPrefs()
    if C.prefsRead then return end
    local set = sf.data.get("profile", "chirp")
    C.chirp = (set == 1 or set == 2 or set == 3) and set or 1
    C.blindFace = sf.data.get("profile", "blind_face") ~= false   -- on unless the player turned it off
    C.prefsRead = true
end

-- The package's chirps are ordinary game sounds at the player's Effects volume. On an engine
-- that cannot serve package sounds the path is missing: the scanner falls back to the stock
-- interface sounds for the rest of the session. "none" means the file is missing; an inactive
-- item answers "stale" and never triggers the fallback.
local PACKAGE = "sound/plugins/tracker/chirp"
local STOCK = {"sound/interface/button1.mp3", "sound/interface/shieldcon_done.mp3"}

function C.chirpPath(set, facing)
    if C.stock then return STOCK[facing and 2 or 1] end
    return PACKAGE .. set .. (facing and "_facing" or "") .. ".wav"
end

local function play(path, live)
    if live then return sf.item_game_sound(path, 100, "scanner") end
    return sf.game_sound(path)
end

function C.chirpSound(facing, live, set)
    set = set or C.chirp
    local ok, why = play(C.chirpPath(set, facing), live)
    if not ok and why == "none" and not C.stock then
        C.stock = true
        ok = play(C.chirpPath(set, facing), live)
    end
    return ok
end

-- The key bound to "plugin open tracker" in Controls > Plugins, or nil.
function C.openKey()
    return sf.open_key and sf.open_key() or nil
end

return C
