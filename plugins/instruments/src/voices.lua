local release = {piano=160, pluck=120, electric=120, fanfar=80, strings=140,
    ommni=120, organ=70, marimba=160, sax=80, flute=85, harmonica=75, pipes=85}

-- Every key of every bank resolves to one region. Keys no region covers use the nearest.
-- A kit key recorded at several velocities lists its bands, softest first, on its first band.
local byKey = {}
for name, sample in pairs(samples) do
    local map = {}
    for _, region in ipairs(sample.regions) do
        for key = region.lo, region.hi do
            local first = map[key]
            if not first then
                map[key] = region
            elseif region.vlo and first.vlo then
                first.bands = first.bands or {first}
                first.bands[#first.bands+1] = region
            end
        end
    end
    local last
    for key = 0, 127 do
        if map[key] then last = map[key] else map[key] = last end
    end
    for key = 127, 0, -1 do
        if map[key] then last = map[key] else map[key] = last end
    end
    byKey[name] = map
end

-- The score's own drum program picks the kit on channel 10: the Power range (16..23) is the rock
-- kit, every other program the Standard kit. The Cluster kit is always the rock kit.
local function sound_name(program, ch, instrument)
    if instrument=="cluster" then return "rock" end
    if C.drums[instrument] then return instrument end
    if ch==9 then return (program or 0)>=16 and (program or 0)<=23 and "rock" or "kit" end
    if instrument and instrument~="midi" then return instrument end
    return C.natural(program)
end

-- The Ferrix drum is the kit's snare; the Gungan drum its muted, open and low congas.
local function region_of(name, key, velocity)
    local region
    if name=="ferrix" then region=byKey.kit[38]
    elseif name=="gungan" then region=byKey.kit[(key==62 or key==64) and key or 63]
    else region=byKey[name][key] end
    if region.bands then
        for _, band in ipairs(region.bands) do
            if (velocity or 96)<=band.vhi then return band end
        end
    end
    return region
end

local V = {}

-- The region a percussive note strikes, or nil for a pitched note.
function V.strike(program, ch, key, instrument, velocity)
    local name=sound_name(program, ch, instrument)
    if release[name] then return nil end
    return region_of(name, key, velocity)
end

-- A later strike damps an earlier one of the same region, of the same kit key at any velocity,
-- or of the same exclusive class (a closed hi-hat cuts an open one), on the same channel.
function V.damps(later, earlier)
    return later==earlier or (later.vlo~=nil and earlier.vlo~=nil and later.key==earlier.key)
        or (later.class and later.class~=0 and later.class==earlier.class)
end

-- damp: milliseconds until the next strike that damps this one, if one is known.
function V.voice(program, ch, key, velocity, duration, at, instrument, damp)
    local name=sound_name(program, ch, instrument)
    local region=region_of(name, key, velocity)
    local cents=0
    if release[name] then
        cents=math.max(-3600, math.min(3600, (key-region.key)*100))
    end
    local hold=math.max(10,duration)
    local fade=release[name] or 0
    if not release[name] then
        hold=(region.last-region.first)//48
        if damp and damp<hold then hold, fade=math.max(10,damp), 30 end
    end
    return {sound=region.sound, at=at, ms=hold, cents=cents, gain=(velocity*85+126)//127,
            attack=1, release=fade, loop=region.repeat_at>0,
            first_frame=region.first, end_frame=region.last, loop_frame=region.repeat_at}
end

return V
