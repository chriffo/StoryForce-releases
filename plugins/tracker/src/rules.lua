-- The packer binds this module as local R in the server VM. No game state or host calls.
local R = {}
R.MAX_ID = 4294967295
R.SLOTS = 8                 -- transmitters a scene can hold
R.NAME_MAX = 10
R.LEASE = 3500
R.ANGLE_MAX = 360
R.SCALE_MIN, R.SCALE_MAX = 25, 400
local WORLD_LIMIT = 131072
local OFFSET_LIMIT = 4096
local PARENT_LIMIT = 2147483646
local tags = {fixed = "f", npc = "n", vehicle = "v", prop = "p"}
local kinds = {f = "fixed", n = "npc", v = "vehicle", p = "prop"}
-- How a placed transmitter shows in the world (the host's field look words).
R.LOOKS = {hidden = "h", near = "n", shown = "s"}
local looks = {h = "hidden", n = "near", s = "shown"}
-- Per-transmitter switches, one bit each in a row's flags.
R.FLAGS = {cue = 1, recoverable = 2, radar = 4, facing = 8}
local FLAG_ORDER = {"cue", "recoverable", "radar", "facing"}

-- Accept canonical decimal only, including after deserialising director-editable scene files.
function R.uint(s, max)
    if type(s) ~= "string" or #s < 1 or #s > 10 then return nil end
    local n = tonumber(s)
    if not n or n < 0 or n > max or n ~= math.floor(n) then return nil end
    if tostring(math.floor(n)) ~= s then return nil end
    return math.floor(n)
end

function R.int(s, limit)
    if type(s) ~= "string" then return nil end
    if string.sub(s, 1, 1) == "-" then
        local magnitude = R.uint(string.sub(s, 2), limit)
        if magnitude and magnitude > 0 then return -magnitude end
        return nil
    end
    return R.uint(s, limit)
end

-- A transmitter's one name: what players see on the keypad, the HUD line and the fob face.
-- 1..10 printable characters, never " % ; \ or |.
function R.name(s)
    if type(s) ~= "string" or #s < 1 or #s > R.NAME_MAX or sf.clean(s, R.NAME_MAX) ~= s then return false end
    for i = 1, #s do
        local b = string.byte(s, i)
        if b == 34 or b == 37 or b == 59 or b == 92 then return false end
    end
    return true
end
function R.default_name(slot) return "TX " .. slot end

local function map_key(s)
    if #s < 1 or #s > 48 or string.sub(s, 1, 5) == "maps/" then return false end
    for i = 1, #s do
        local b = string.byte(s, i)
        if not ((b >= 97 and b <= 122) or (b >= 48 and b <= 57) or b == 95 or b == 45 or b == 47) then return false end
    end
    return true
end

function R.empty()
    return {map = "", highest = 0, slots = {}}
end

-- A fresh layout shares immutable rows with the previous one until scene_put succeeds.
function R.copy(old)
    local copy = {map = old.map, highest = old.highest, slots = {}}
    for slot, row in pairs(old.slots) do copy.slots[slot] = row end
    return copy
end

function R.find(layout, serial)
    for _, row in pairs(layout.slots) do
        if row.id == serial then return row end
    end
end

function R.with(row, changes)
    local copy = {}
    for k, v in pairs(row) do copy[k] = v end
    for k, v in pairs(changes) do copy[k] = v end
    return copy
end

function R.free(layout)
    for slot = 1, R.SLOTS do
        if not layout.slots[slot] then return slot end
    end
end

-- A transmitter handed out by Give but not yet planted has no home: it lives in memory only and
-- never reaches the scene block, so a scene load forgets it.
function R.placed(row) return row and row.kind ~= "none" end

local function flags_of(row)
    local n = 0
    for _, key in ipairs(FLAG_ORDER) do
        if row[key] then n = n + R.FLAGS[key] end
    end
    return n
end

-- TFL7: header "map|highest"; one row per placed transmitter,
-- serial|slot|mount|key|x|y|z|flags|look|pitch|yaw|roll|scale|name.
-- Keep the high-water mark when the last row is removed: saved trigger words never retarget.
function R.encode(layout)
    local lines = {"TFL7", layout.map .. "|" .. layout.highest}
    for slot = 1, R.SLOTS do
        local row = layout.slots[slot]
        if R.placed(row) then
            lines[#lines + 1] = table.concat({row.id, slot, tags[row.kind], row.key, row.x, row.y, row.z,
                flags_of(row), R.LOOKS[row.look], row.pitch, row.yaw, row.roll, row.scale, row.name}, "|")
        end
    end
    return table.concat(lines, "\n")
end

-- Earlier test formats (TFL1..TFL6) are not carried forward: the scene starts empty and the next
-- edit replaces the block. Anything else unknown stays read-only.
function R.decode(text)
    if text == nil or text == "" then return R.empty() end
    if type(text) ~= "string" or #text > 2048 then return nil end
    local lines = sf.split(text, "\n", R.SLOTS + 3)
    local version = lines[1]
    if version == "TFL1" or version == "TFL2" or version == "TFL3" or version == "TFL4" or version == "TFL5" or version == "TFL6" then
        return R.empty()
    end
    if version ~= "TFL7" or #lines < 2 or #lines > R.SLOTS + 2 then return nil end
    local header = sf.split(lines[2], "|", 3)
    if #header ~= 2 or not map_key(header[1]) then return nil end
    local layout = R.empty()
    layout.map = header[1]
    layout.highest = R.uint(header[2], R.MAX_ID)
    if not layout.highest then return nil end
    local seen = {}
    for i = 3, #lines do
        local f = sf.split(lines[i], "|", 15)
        if #f ~= 14 then return nil end
        local id, slot = R.uint(f[1], layout.highest), R.uint(f[2], R.SLOTS)
        local kind, key = kinds[f[3]], R.uint(f[4], PARENT_LIMIT)
        if not id or id == 0 or seen[id] or not slot or slot == 0 or layout.slots[slot] then return nil end
        if not kind or not key or ((kind == "fixed") ~= (key == 0)) then return nil end
        local bound = kind == "fixed" and WORLD_LIMIT or OFFSET_LIMIT
        local x, y, z = R.int(f[5], bound), R.int(f[6], bound), R.int(f[7], bound)
        local flags, look = R.uint(f[8], 15), looks[f[9]]
        local pitch, yaw, roll = R.int(f[10], R.ANGLE_MAX), R.int(f[11], R.ANGLE_MAX), R.int(f[12], R.ANGLE_MAX)
        local scale = R.uint(f[13], R.SCALE_MAX)
        if not x or not y or not z or not flags or not look or not pitch or not yaw or not roll then return nil end
        if not scale or scale < R.SCALE_MIN or not R.name(f[14]) then return nil end
        seen[id] = true
        local row = {id = id, slot = slot, kind = kind, key = key, x = x, y = y, z = z, look = look,
            pitch = pitch, yaw = yaw, roll = roll, scale = scale, name = f[14]}
        for _, flag in ipairs(FLAG_ORDER) do row[flag] = flags % (2 * R.FLAGS[flag]) >= R.FLAGS[flag] end
        layout.slots[slot] = row
    end
    return layout
end

function R.cue(word)
    local prefix, active
    if string.sub(word, 1, 5) == "jam_t" then prefix, active = 5, true
    elseif string.sub(word, 1, 7) == "clear_t" then prefix, active = 7, false
    else return nil end
    local id = R.uint(string.sub(word, prefix + 1), R.MAX_ID)
    if id and id > 0 then return id, active end
end

return R
