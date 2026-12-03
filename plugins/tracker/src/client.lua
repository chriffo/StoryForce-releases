-- Tracker client. One window: the player-sized scanner for everyone, and for a director the
-- same window at full size with TRANSMITTERS and RECEIVERS tabs (MY SCANNER switches back).
-- Modules bundled ahead of this file: S (signal.lua), C (state.lua), U (ui.lua),
-- RX (receiver.lua), DR (director.lua).
assert(sf.item_activation and sf.item_game_sound and sf.item_hud and sf.item_instrument and sf.place_model,
    "Update StoryForce to use the Tracker.")

local SUBS = {receiver = "Transmitter Scanner", transmitters = "Transmitters", receivers = "Receivers"}

-- While a director's Transmitters tab is up, the host shows them every placed chip with a
-- "T2 - Bounty" tag. The reveal follows the tab, the window and their access.
local revealSent, labelSig = false, ""
local function syncOverlay()
    local want = C.shown and C.canDirect and C.tab == "transmitters"
    if want ~= revealSent and C.send("reveal\n" .. (want and "1" or "0")) then revealSent = want end
    local labels, sig = {}, ""
    if want then labels, sig = DR.labels() end
    if sig ~= labelSig and sf.field_labels then
        sf.field_labels(labels)
        labelSig = sig
    end
end

local function render()
    syncOverlay()
    if not C.shown then return end
    local director = (C.canDirect or C.expectDirector) and C.tab ~= "receiver"
    local h
    if director then
        h = 4100
        U.begin(5000, h, SUBS[C.tab])
        DR.header()
        if not C.canDirect then U.txt(200, 800, 4600, "Checking director access...", "muted")
        elseif C.tab == "transmitters" then DR.drawTransmitters()
        else DR.drawReceivers() end
    else
        h = 3500
        U.begin(3400, h, SUBS.receiver)
        RX.draw(200, 480, 3000)
    end
    if C.notice ~= "" then U.add("status|" .. C.noticeTone .. "|" .. C.notice) end
    U.line(200, h - 320, director and 4600 or 3000)
    if not director and C.canDirect then U.button("directorview", "DIRECTOR", true) end
    U.fill()
    U.button("host_close", "CLOSE", true)
    C.shown = U.finish()
end
C.render = render

local function forgetState()
    C.given, C.held, C.listening, C.canDirect, C.known, C.waiting = false, false, false, false, false, nil
    C.expectDirector = false
    C.carriedId, C.carriedSelected, C.plantArmed, C.refreshCustody = 0, false, false, false
    RX.forget()
    DR.reset()
    C.tab = "receiver"
end

local function leaveDirector()
    C.canDirect, C.wasDirector, C.expectDirector = false, false, false
    DR.reset()
    C.tab = "receiver"
end

local function showTab(tab)
    C.tab = tab
    if tab ~= "receiver" then C.dirTab = tab end
    C.report("muted", "")
    if tab == "transmitters" then DR.fetchList() elseif tab == "receivers" then DR.fetchReceivers()
    elseif C.canDirect then C.send("unview") end      -- MY SCANNER: the server stops resending lists
end

local function action(id, detail)
    if not U.allowed(id) then return end
    if id == "tab_transmitters" or id == "tab_receivers" then
        if C.canDirect then showTab(string.sub(id, 5)) end
    elseif id == "myscanner" then C.chosenScanner = true; showTab("receiver")
    elseif id == "directorview" then
        if C.canDirect then C.chosenScanner = false; showTab(C.dirTab) end
    elseif id == "refresh" then
        C.send("status")
        DR.settled()
        if C.canDirect then showTab(C.tab) end
    elseif RX.action(id, detail) then
    elseif C.canDirect then DR.action(id, detail) end
    render()
end

-- The state reply's access word: "1" director, "0" not, "-" unchanged.
local function access(word)
    if word == "1" then
        local first = not C.canDirect
        C.canDirect, C.wasDirector, C.expectDirector = true, true, false
        if first then
            -- A director opens on their tabs unless they chose MY SCANNER this time.
            if DR.hasResume() then C.tab = "transmitters"
            elseif C.tab == "receiver" and not C.chosenScanner then C.tab = C.dirTab end
            if C.tab == "transmitters" then DR.fetchList() elseif C.tab == "receivers" then DR.fetchReceivers() end
        end
    elseif word == "0" then
        if C.canDirect or C.expectDirector then leaveDirector() end
    end
end

local function message(payload)
    local f = sf.split(payload, "\n", 48)
    if f[1] ~= C.WIRE then return end
    local kind = f[2]
    if kind == "state" then
        local word = RX.onState(f)
        if not word then return end
        access(word)
        if C.refreshCustody then
            C.refreshCustody = false
            C.send("status")
        end
    elseif kind == "field" then RX.onField(f)
    elseif kind == "rehand" and #f == 2 then
        -- the host dropped the chip (death, instance, ...): ask again while still armed
        if C.plantArmed then C.send("hand") end
    elseif kind == "sample" then RX.onSample(f)
    elseif kind == "policy" then RX.onPolicy(f)
    elseif kind == "resample" then RX.onResample(f)
    elseif kind == "list" then DR.onList(f)
    elseif kind == "receivers" then DR.onReceivers(f)
    elseif kind == "reset" and #f == 2 then
        -- Preflight can briefly suspend a scene without replacing it. Once the
        -- server is live, only a previous carrier needs an explicit custody read.
        local needed = C.refreshCustody or C.carriedId > 0
        local director = C.canDirect
        forgetState()
        C.expectDirector = director
        C.refreshCustody = needed
        C.report("notice", "Scene changed. Refresh to check your scanner.")
    elseif kind == "restricted" and #f == 2 then
        leaveDirector()
        C.report("notice", "Director access ended.")
    elseif (kind == "error" or kind == "note") and #f == 3 then
        if kind == "error" then
            DR.onError()
            if C.waiting then
                C.waiting = nil
                sf.timer_cancel("reply")
                C.send("status")
            end
        end
        C.report(kind == "error" and "bad" or "notice", f[3])
    else return end
    render()
end

local function timer(id)
    if RX.timer(id) or DR.timer(id) then return end
end

local function lostActor()
    forgetState()
    C.report("muted", "")
    if C.shown then C.send("status"); render() end
end

return {
    open = function()
        C.readPrefs()
        -- Opening a minimised issue form returns mouse look to this window. Ask for fresh
        -- authority and the same scene revision before restoring it.
        local resume = C.shown and DR.resumable()
        C.chosenScanner = C.shown and C.chosenScanner
        C.shown = true
        C.canDirect, C.expectDirector = false, C.wasDirector
        DR.reset()
        if resume then DR.setResume(resume) end
        C.tab = C.expectDirector and (resume and "transmitters" or C.dirTab) or "receiver"
        C.report("muted", "")
        if not C.send("status") then forgetState() end
        render()
    end,
    close = function()
        if C.canDirect and C.tab ~= "receiver" then C.send("unview") end
        C.shown = false
        DR.reset()
        U.clear()
        syncOverlay()
    end,
    action = action, message = message, timer = timer,
    text = function(id, value)
        if C.shown and C.canDirect and DR.text(id, value) then render() end
    end,
    -- The native placement editor's answer (the scene hid while it was open).
    place = function(key, detail)
        DR.onPlace(key, detail)
        render()
    end,
    place_cancel = function() render() end,
    self_death = function() C.dead = true; lostActor() end,
    self_spawn = function()
        if C.dead then C.dead = false; lostActor() end
    end,
    self_character = lostActor
}
