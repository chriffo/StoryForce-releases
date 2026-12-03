-- The live Transmitter Scanner. Native inventory controls selection and activation; the server
-- supplies the private reading. Closing the window leaves the held item alone. Also draws the
-- scanner window that players (and directors, from MY SCANNER) use.
local RX = {}
local signal, deadline, lastBeat, nextBeat = nil, 0, nil, nil
local shownLevel                    -- the strength at the last chirp: the meter follows what you hear
local radarShown = false
local faceOk, faceReadout = nil, nil  -- the host's fob face: nil until asked, then true or false
local probeNumber, lastAccepted, observedActivation = 0, 0, nil
local probes = {}
local lastProbeAt
local readingEpoch

-- No HUD text line: the fob face carries the reading (user decision, 1.0.1).
local function flushHUD() end
RX.flushHUD = flushHUD

local function clearRadar()
    if radarShown then sf.instrument(); radarShown = false end
end

-- The fob face (a device with a readout and lamp) when the host has it, showing the tuned
-- transmitter's name. Without it the scope stays the plain disc and audio-only shows nothing.
function RX.syncFace()
    if faceOk == false or not sf.instrument_face then faceOk = false; return end
    local readout = C.tuned > 0 and C.nameOf(C.tuned) or "NO TX"
    if readout == faceReadout then return end
    faceOk = sf.instrument_face("fob", readout) and true or false
    faceReadout = faceOk and readout or nil
end

-- The dark-glass face of an audio-only scene: the beat, never a direction.
local function blindFace()
    return faceOk == true and C.blindFace
end

local function stopSignal()
    signal, deadline, lastBeat, nextBeat = nil, 0, nil, nil
    shownLevel = nil
    sf.timer_cancel("pulse")
    sf.timer_cancel("lease")
    clearRadar()
    flushHUD()
end

-- The client owns the lease clock. A queued reply can use only the unexpired
-- portion of the request's original lease, even if the connection stalled.
local function resetProbes()
    probes = {}
    observedActivation = nil
    sf.timer_cancel("probe")
end

local function probe(fromEvent)
    if not C.listening or C.waiting or C.dead then return end
    local stamp = sf.item_activation("scanner")
    if stamp ~= observedActivation then
        probes = {}
        if signal then stopSignal() end
        observedActivation = stamp
    end
    local now = C.clock()
    if not stamp or not now then sf.timer("probe", 200); return end
    -- Coalesce immediate authoring/status notifications; the timer already observes this gap.
    if fromEvent and lastProbeAt and now >= lastProbeAt and now - lastProbeAt < 200 then
        sf.timer("probe", math.max(100, 200 - (now - lastProbeAt)))
        return
    end
    lastProbeAt = now
    probeNumber = probeNumber % C.MAX + 1
    if probeNumber == 1 then probes = {}; lastAccepted = 0 end
    if sf.send(C.WIRE .. "\nprobe\n" .. probeNumber .. "\n" .. stamp .. "\n" .. C.tuned) then
        probes[probeNumber % 4] = {id = probeNumber, sent = now, activation = stamp}
    end
    sf.timer("probe", 1200)
end

local function beep(now, quiet)
    if not signal or signal.kind ~= "clean" or now >= deadline then return end
    if sf.item_activation("scanner") ~= observedActivation then stopSignal(); return end
    C.chirpSound(signal.facing, true)
    shownLevel = S.level(signal.interval)
    -- The face rings out with the chirp you hear and its meter shows the strength (1 at the edge,
    -- 5 at the source); bright lights its forward wedge.
    if radarShown and sf.item_instrument_pulse then sf.item_instrument_pulse("scanner", signal.facing == true, shownLevel) end
    lastBeat, nextBeat = now, now + signal.interval
    if not quiet then flushHUD() end
end

local function schedule(now)
    if not nextBeat or now >= deadline then return end
    sf.timer("pulse", math.max(100, nextBeat - now))
end

-- A scrambled receiver makes no sound at all: the HUD line and the scope say so.
local function sample(kind, interval, lease, radar, facing, sector, ring, altitude, now)
    C.readPrefs()
    RX.syncFace()
    local expiredLease = now >= deadline
    local oldKind = signal and signal.kind
    signal = {kind = kind, interval = interval, radar = radar, facing = facing}
    deadline = now + lease
    sf.timer("lease", lease)
    -- Show the face before the first beat of this sample, so that beat can pulse it.
    if radar then
        local ok
        -- Native selection may have changed before this server sample arrives.
        if kind == "clean" then ok = sf.item_instrument("contact", sector, ring, altitude, lease, "scanner")
        else ok = sf.item_instrument(kind == "jam" and "jam" or "empty", lease, "scanner") end
        if ok then radarShown = true else clearRadar() end
    elseif blindFace() then
        if sf.item_instrument("blind", lease, "scanner") then radarShown = true else clearRadar() end
    else clearRadar() end
    if kind == "clean" then
        -- Repeated heartbeats prolong the lease. They do not introduce extra beats.
        if expiredLease or oldKind ~= "clean" or not lastBeat then
            beep(now, true)
        else
            nextBeat = lastBeat + interval
            if now >= nextBeat then beep(now, true) end
        end
        schedule(now)
    else
        sf.timer_cancel("pulse")
        lastBeat, nextBeat, shownLevel = nil, nil, nil
    end
    flushHUD(true)
end

-- clean | quiet | jam, then the optional mode word: r = radar fields, f = facing bit. Both
-- follow the tuned transmitter's own settings. Quiet and scrambled readings carry r alone.
local MODES = {r = true, f = true, rf = true}

local function receiveSample(f)
    local e, ch = C.counter(f[3]), C.number(f[4], C.SLOTS)
    local mode, ms, lease = f[5], C.number(f[6], 2200), C.number(f[7], 3500)
    if not e or e < 1 or (readingEpoch and e < readingEpoch) or ch ~= C.tuned or lease ~= 3500 then return end
    local token = C.number(f[#f], C.MAX)
    local request = token and probes[token % 4]
    if not request or token ~= request.id or token <= lastAccepted or sf.item_activation("scanner") ~= request.activation then return end
    local now = C.clock()
    if not now or now < request.sent or now - request.sent > lease - 100 then return end
    lease = lease - (now - request.sent)
    f[#f] = nil
    if not ((mode == "clean" and ms and ms >= 400) or ((mode == "quiet" or mode == "jam") and ms == 0)) then return end
    local tag = f[8]
    if tag and (not MODES[tag] or (mode ~= "clean" and tag ~= "r")) then return end
    tag = tag or ""
    local radar = string.sub(tag, 1, 1) == "r"
    local facingBit = tag == "f" or tag == "rf"
    local expected = 7 + (tag ~= "" and 1 or 0) + ((radar and mode == "clean") and 3 or 0) + (facingBit and 1 or 0)
    if #f ~= expected then return end
    local sector, ring, altitude
    local facing = false
    if radar and mode == "clean" then
        sector = f[9] == "-1" and -1 or C.number(f[9], 15)
        ring = C.number(f[10], 4)
        altitude = f[11] == "-1" and -1 or C.number(f[11], 1)
        if not sector or not ring or not altitude or ((sector == -1) ~= (ring == 0)) then return end
    end
    if facingBit then
        local bit = f[expected]
        if not C.flag(bit) or (ring == 0 and bit == "1") then return end
        facing = bit == "1"
    end
    if readingEpoch ~= e then stopSignal(); readingEpoch = e end
    probes[token % 4] = nil
    lastAccepted = token
    sample(mode, ms, lease, radar, facing, sector, ring, altitude, now)
end

function RX.stop()
    stopSignal()
end

function RX.forget()
    readingEpoch = nil
    resetProbes()
    stopSignal()
end

function RX.tune(slot)
    if slot == C.tuned or C.waiting or not C.known then return end
    if C.send("tune\n" .. slot) then
        resetProbes()
        stopSignal()
        C.waiting = slot
        sf.timer("reply", 3500)
        C.report("muted", "")
    end
end

-- TF9 state owned selected active slot access placed. slot 0: tuned to nothing (its transmitter
-- was removed; a reused slot never retunes it). Returns the access word.
function RX.onState(f)
    if #f ~= 8 or not C.flag(f[3]) or not C.flag(f[4]) or not C.flag(f[5]) or not (f[7] == "-" or C.flag(f[7])) then return nil end
    local ch = C.number(f[6], C.SLOTS)
    local names = C.parsePlaced(f[8])
    if not ch or not names or (f[4] == "1" and f[3] == "0") or (f[5] == "1" and f[4] == "0") then return nil end
    local active = not C.dead and f[5] == "1"
    local changed = ch ~= C.tuned or active ~= C.listening
    if changed then resetProbes(); stopSignal() end
    C.given, C.held, C.listening, C.tuned, C.known = f[3] == "1", f[4] == "1", active, ch, true
    C.placed = names
    local tunedReply = C.waiting == ch
    if tunedReply then
        C.waiting = nil
        sf.timer_cancel("reply")
    end
    if active and (changed or tunedReply or not observedActivation) then probe(true) end
    flushHUD()
    RX.syncFace()
    return f[7]
end

function RX.onField(f)
    if #f ~= 5 or not C.flag(f[4]) or not C.flag(f[5]) then return end
    local id = C.number(f[3], C.MAX)
    if not id or (f[4] == "1" and id == 0) or (f[5] == "1" and f[4] == "0") or (C.dead and id > 0) then return end
    local armed = f[5] == "1"
    -- The server can show the chip in the carrier's hand only from the carrier's own message.
    if armed ~= C.plantArmed then C.send("hand") end
    C.carriedId, C.carriedSelected, C.plantArmed = id, f[4] == "1", armed
    C.refreshCustody = false
end

function RX.onPolicy(f)
    local e = C.counter(f[3])
    if #f ~= 3 or not e or e < 1 or (readingEpoch and e < readingEpoch) then return end
    readingEpoch = e
    if signal then signal.radar, signal.facing = false, false end
    clearRadar()
    flushHUD()
    probes = {}
    probe(true)
end

function RX.onResample(f)
    local e = C.counter(f[3])
    if #f ~= 3 or not e or e < 1 or (readingEpoch and e < readingEpoch) then return end
    if signal and (signal.kind ~= "jam" or e ~= readingEpoch) then stopSignal() end
    readingEpoch = e
    probes = {}
    probe(true)
end

function RX.onSample(f)
    if #f >= 8 and C.listening and C.given and not C.waiting then receiveSample(f) end
end

function RX.timer(id)
    if id == "probe" then probe(); return true end
    if id == "reply" then
        if C.waiting then
            C.waiting = nil
            C.send("status")
            C.report("bad", "Tuning reply timed out. Checking the receiver.")
            C.render()
        end
        return true
    end
    if id ~= "pulse" and id ~= "lease" then return false end
    if not signal then return true end
    local now = C.clock()
    if not now or now >= deadline or sf.item_activation("scanner") ~= observedActivation then
        stopSignal()
        C.render()
    elseif id == "lease" then
        sf.timer("lease", math.max(100, deadline - now))
    elseif signal.kind == "clean" then
        if nextBeat and now >= nextBeat then beep(now) end
        schedule(now)
    end
    return true
end

-- The banner's state, the meter, and a word: what the player needs first.
local function banner()
    local name = C.nameOf(C.tuned)
    if not C.known then return "Checking your scanner", "One moment.", "muted" end
    if C.waiting then return "Tuning to " .. C.nameOf(C.waiting), "Waiting for the scanner.", "muted" end
    if not C.given then return "No scanner", "Ask a director for a Transmitter Scanner in Give.", "muted" end
    if not C.held then return "Scanner stowed", "Select Transmitter Scanner with Inventory Next or Previous.", "muted" end
    if C.tuned == 0 then
        for slot = 1, C.SLOTS do
            if C.placed[slot] then return "Not tuned", "Click a transmitter below to tune.", "notice" end
        end
        return "Nothing to tune", "No transmitters are placed yet.", "muted"
    end
    if not C.listening then return "Ready on " .. name, "Press Use Held Item to start scanning.", "field" end
    local tone = signal and (signal.kind == "clean" and "accent" or signal.kind == "jam" and "bad") or "muted"
    return "Scanning " .. name, "Use Held Item to stow. Close this window to walk.", tone
end

-- The scanner window: banner, a 4 x 2 keypad of the placed transmitters, a carried transmitter,
-- the audio-only face switch, the tune key and the chirp sound. Height 2490 tenths.
function RX.draw(x, y, w)
    local title, hint, tone = banner()
    U.sprite(x, y, w, 420, "white", "navy")
    U.sprite(x, y, 50, 420, "white", tone)
    U.txt(x + 160, y + 80, w - 1000, title, "text", 68)
    U.txt(x + 160, y + 250, w - 400, hint, "muted", 44)
    if C.listening then
        local meter, word = S.meter(0), "Listening"
        if signal and signal.kind == "clean" then meter, word = S.meter(shownLevel or S.level(signal.interval)), ""
        elseif signal and signal.kind == "jam" then word = "Scrambled"
        elseif signal then word = "No signal" end
        U.txt(x + w - 900, y + 70, 800, meter, tone, 68, "r")
        if word ~= "" then U.txt(x + w - 1400, y + 250, 1300, word, "muted", 44, "r") end
    end
    local slots = {}
    for slot = 1, C.SLOTS do if C.placed[slot] then slots[#slots + 1] = slot end end
    U.txt(x, y + 480, w, #slots > 0 and "TRANSMITTERS - CLICK ONE TO TUNE" or "No transmitters are placed yet.", "muted", 42)
    local kw = (w - 180) // 4
    for i, slot in ipairs(slots) do
        local col, row = (i - 1) % 4, (i - 1) // 4
        local kx, ky = x + col * (kw + 60), y + 640 + row * 360
        local tuned = slot == C.tuned and C.known
        local usable = C.known and not C.waiting and not tuned
        U.key(kx, ky, kw, 300, C.placed[slot], {action = usable and ("tune_" .. slot) or nil,
            fill = tuned and "FFFFFF30" or "FFFFFF1C", mark = tuned and "accent" or nil, scale = 48,
            tone = tuned and "accent" or C.waiting == slot and "notice" or "text"})
    end
    U.txt(x, y + 1380, w, "CARRYING", "muted", 42)
    if C.carriedId > 0 then
        U.txt(x, y + 1500, w, "Transmitter T" .. C.carriedId, "accent", 56)
        local step = C.plantArmed and "Aim within reach, then Use Held Item to plant."
            or C.carriedSelected and "Press Use Held Item to prepare placement."
            or "Select it in your inventory to plant it."
        U.txt(x + w - 1800, y + 1520, 1800, step, "field", 44, "r")
    else
        U.txt(x, y + 1500, w, "Nothing. Press Use near a recoverable transmitter to pick it up.", "muted", 46)
    end
    -- Only a host with the fob face can show the audio-only face.
    U.line(x, y + 1700, w)
    U.toggle("blindface", C.blindFace, faceOk ~= false, "")
    U.label("Still show radar if tracker is audio only", "text", 50)
    local key = C.openKey()
    U.txt(x, y + 1960, w, key and ("Tune key: " .. key) or "Tune key: bind it in Controls > Plugins", "muted", 44)
    U.txt(x, y + 2160, w, "CHIRP SOUND - PLAYS ON YOUR EFFECTS VOLUME", "muted", 42)
    U.line(x, y + 2280, w)
    for set = 1, 3 do U.button("chirp_" .. set, "CHIRP " .. set, true, C.chirp == set) end
    U.button("hearfacing", "FACING", not C.listening)
end

-- Receiver-tab actions. Returns true when handled.
function RX.action(id, detail)
    if string.sub(id, 1, 5) == "tune_" then
        local slot = C.number(string.sub(id, 6), C.SLOTS)
        if slot and slot > 0 then RX.tune(slot) end
        return true
    end
    if id == "blindface" then
        C.blindFace = detail == "on"
        -- Off goes back to nothing on the HUD in an audio-only scene; on waits for the next reading.
        if not C.blindFace and signal and not signal.radar then clearRadar() end
        if not sf.data.put("profile", "blind_face", C.blindFace) then C.report("notice", "This setting applies for this session.") end
        return true
    end
    if string.sub(id, 1, 6) == "chirp_" then
        local set = C.number(string.sub(id, 7), 3)
        if not set or set < 1 then return true end
        C.chirp = set
        -- A live receiver plays the new set on its next beat; otherwise let the player hear it.
        if not C.listening then C.chirpSound(false, false, set) end
        if not sf.data.put("profile", "chirp", set) then C.report("notice", "This chirp applies for this session.") end
        return true
    end
    if id == "hearfacing" then
        if not C.listening then C.chirpSound(true, false) end
        return true
    end
    return false
end

return RX
