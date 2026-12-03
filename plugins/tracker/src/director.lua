-- The director's two tabs, TRANSMITTERS and RECEIVERS. Each is one list whose tick box means
-- "scrambled". Every edit echoes the scene generation and revision it was reviewed at; the server
-- rechecks permission, generation, revision and the target before anything changes.
local DR = {}
local MOUNT = {fixed = "fixed point", prop = "on a placed model", npc = "rides an NPC", vehicle = "rides a vehicle", none = "not placed"}
local LOOK_WORD = {hidden = "concealed", near = "up close", shown = "always shown"}
local LOOKS = {h = "hidden", n = "near", s = "shown"}
local LOOK_INDEX = {hidden = 1, near = 2, shown = 3}
local WAITING = "Waiting for the server..."

DR.roster, DR.selected = nil, nil
local receivers
local view, reviewed, resumeForm, pending, submitted = nil, nil, nil, false, nil

function DR.point(id)
    if DR.roster then
        for _, p in ipairs(DR.roster.points) do if p.id == id then return p end end
    end
end

function DR.reset(keepResume)
    DR.roster, DR.selected, receivers = nil, nil, nil
    if not keepResume then resumeForm = nil end
    view, reviewed, pending, submitted = nil, nil, false, nil
    sf.timer_cancel("pending")
end

-- Opening a minimised issue form returns mouse look to this window. Ask for fresh authority and
-- the same scene revision before restoring it.
function DR.resumable()
    if (view == "issue" or view == "tag") and reviewed then return {view = view, value = reviewed} end
end
function DR.setResume(form) resumeForm = form end
function DR.hasResume() return resumeForm ~= nil end

function DR.fetchList()
    if C.canDirect and C.shown then C.send("list") end
end

function DR.fetchReceivers()
    if C.canDirect and C.shown then C.send("receivers") end
end

-- An answer arrived: free the controls, and drop the waiting line (a silent success).
function DR.settled()
    if pending and C.notice == WAITING then C.report("muted", "") end
    pending = false
    sf.timer_cancel("pending")
end

local function applyEdit(verb, v, fields)
    if not v or pending then return false end
    if C.send(verb .. "\n" .. v.epoch .. "\n" .. v.rev .. (fields and ("\n" .. fields) or "")) then
        -- One edit in flight. A lost reply frees the controls again after four seconds.
        -- A scramble is not a form's edit: its answer must not close a form left open beside the list.
        pending, submitted = true, (verb ~= "jam" and verb ~= "override") and view or nil
        sf.timer("pending", 4000)
        C.report("muted", WAITING)
        return true
    end
    return false
end

-- TF9 list epoch rev, rows serial|slot|flags|mount|where|jam|look|scale|name|wearer|changed.
-- changed is the revision of the row's last edit.
function DR.onList(f)
    if not C.canDirect or not C.shown or #f < 4 or #f > 4 + C.SLOTS then return end
    local epoch, revision = C.counter(f[3]), C.counter(f[4])
    if not epoch or epoch < 1 or not revision then return end
    local r = DR.roster
    if r and (epoch < r.epoch or (epoch == r.epoch and revision < r.rev)) then return end
    local points, ids, slots = {}, {}, {}
    for i = 5, #f do
        local x = sf.split(f[i], "|", 12)
        local id, slot, flags = C.number(x[1], C.MAX), C.number(x[2], C.SLOTS), C.number(x[3], 15)
        local scale = C.number(x[8], 400)
        local stamp = C.counter(x[11])
        local worn = x[5] == "w"
        if #x ~= 11 or not id or id < 1 or not slot or slot < 1 or ids[id] or slots[slot] or not flags or not MOUNT[x[4]]
           or not (x[5] == "a" or x[5] == "h" or x[5] == "c" or worn) or not C.flag(x[6]) or not LOOKS[x[7]]
           or not scale or scale < 25 or not C.name(x[9]) or (worn ~= (x[10] ~= ""))
           or #x[10] > 24 or sf.clean(x[10], 24) ~= x[10] or not stamp or stamp > revision then return end
        ids[id], slots[slot] = true, true
        points[#points + 1] = {id = id, slot = slot, cue = flags % 2 == 1, recoverable = flags % 4 >= 2,
            radar = flags % 8 >= 4, facing = flags >= 8, kind = x[4], where = x[5], jam = x[6] == "1",
            look = LOOKS[x[7]], scale = scale, name = x[9], wearer = worn and x[10] or nil, changed = stamp}
    end
    if reviewed then
        -- A form stands while its own transmitter is unchanged since it was reviewed: a scramble,
        -- another transmitter's edit or a pick-up elsewhere leaves it open. Its own confirmed
        -- edit just closes it.
        local mine = nil
        for _, p in ipairs(points) do if p.id == reviewed.id then mine = p end end
        local own = submitted and submitted == view
        if own then
            view, reviewed = nil, nil
        elseif epoch ~= reviewed.epoch or not mine or mine.changed > reviewed.rev then
            C.report("notice", "That transmitter changed. Check the current selection.")
            view, reviewed = nil, nil
        end
    end
    submitted = nil
    if r and epoch ~= r.epoch then DR.selected = nil end
    DR.settled()
    DR.roster = {epoch = epoch, rev = revision, points = points}
    if not DR.point(DR.selected) then DR.selected = points[1] and points[1].id end
    if resumeForm then
        local form = resumeForm.value
        local mine = DR.point(form.id)
        if form.epoch == epoch and mine and mine.changed <= form.rev then
            DR.selected, reviewed, view = form.id, form, resumeForm.view
        else C.report("notice", "Scene changed while aiming. Review the current transmitters.") end
        resumeForm = nil
    end
end

-- TF9 receivers epoch rev everyone, rows token|jam|name
function DR.onReceivers(f)
    if not C.shown or not C.canDirect or #f < 5 or #f > 37 then return end
    local epoch, revision = C.counter(f[3]), C.counter(f[4])
    if not epoch or epoch < 1 or not revision or not C.flag(f[5]) then return end
    local rows, keys = {}, {}
    for i = 6, #f do
        local x = sf.split(f[i], "|", 4)
        local id = C.number(x[1], C.MAX)
        if #x ~= 3 or not id or id < 1 or keys[id] or not C.flag(x[2]) or #x[3] < 1 or #x[3] > 24 or sf.clean(x[3], 24) ~= x[3] then return end
        keys[id] = true
        rows[#rows + 1] = {key = x[1], jam = x[2] == "1", name = x[3]}
    end
    if receivers and (epoch < receivers.epoch or (epoch == receivers.epoch and revision < receivers.rev)) then return end
    DR.settled()
    receivers = {epoch = epoch, rev = revision, scene = f[5] == "1", rows = rows}
end

-- What a director sees floating over each chip while the Transmitters tab is open: "T2 - Bounty".
function DR.labels()
    local out, sig = {}, {}
    if DR.roster then
        for _, p in ipairs(DR.roster.points) do
            if p.kind ~= "none" then
                local text = "T" .. p.id .. " - " .. p.name
                out[p.id] = text
                sig[#sig + 1] = p.id .. "=" .. text
            end
        end
    end
    return out, table.concat(sig, "|")
end

-- ---------------------------------------------------------------- the header
function DR.header()
    U.line(200, 480, 4600)
    U.button("tab_transmitters", "TRANSMITTERS", C.canDirect, C.tab == "transmitters")
    U.button("tab_receivers", "RECEIVERS", C.canDirect, C.tab == "receivers")
    U.fill()
    U.button("myscanner", "MY SCANNER", true)
    U.button("refresh", "REFRESH", true)
end

-- ---------------------------------------------------------------- TRANSMITTERS
local function where(p)
    if p.wearer then return "on " .. p.wearer end
    if p.kind == "none" then return p.where == "c" and "NOT PLACED, CARRIED" or "NOT PLACED" end
    if p.where == "c" then return "CARRIED" end
    if p.where == "h" then return "HIDDEN" end
    return string.upper(LOOK_WORD[p.look])
end

local function card(p)
    local x, w = 2600, 2200
    local usable = not pending
    U.txt(x, 900, w, p.name, "text", 72)
    U.txt(x, 1120, w, "T" .. p.id .. ", " .. (p.wearer and ("on " .. p.wearer) or MOUNT[p.kind])
        .. (p.kind ~= "none" and (", " .. LOOK_WORD[p.look]) or ""), "muted", 44)
    U.line(x, 1260, w)
    U.button("editworld", "EDIT IN WORLD", usable, true)
    U.button("rename", "RENAME", usable)
    U.line(x, 1500, w)
    U.toggle("radar", p.radar, usable, "Radar")
    U.toggle("facing", p.facing, usable, "Facing cue")
    U.line(x, 1740, w)
    U.toggle("cue", p.cue, usable, "Trigger cues")
    U.toggle("recoverable", p.recoverable, usable, "Recoverable")
    if p.cue then
        U.txt(x, 1990, w, "jam     plugin tracker jam_t" .. p.id, "field", 42)
        U.txt(x, 2130, w, "clear   plugin tracker clear_t" .. p.id, "field", 42)
    else
        U.txt(x, 2050, w, "Trigger boxes cannot scramble it.", "muted", 42)
    end
    local issuable = usable and p.recoverable and p.kind ~= "none" and not p.wearer   -- take it off first
    U.line(x, 2320, w)
    U.label("ISSUE", "accent", 44)
    U.button("issue_self", "TO ME", issuable)
    U.button("issue_aim", "TO AIMED PLAYER", issuable)
    -- On a player: the wearer is never told, and it comes off on their death, logout or a
    -- character change, or here.
    U.line(x, 2560, w)
    if p.wearer then U.button("takeoff", "TAKE OFF", usable, true)
    else U.button("tag_aim", "TAG AIMED PLAYER", usable and p.kind ~= "none" and p.where ~= "c") end
    U.line(x, 2800, w)
    U.button("remove", "REMOVE...", usable)
end

local function form()
    local x, w = 2600, 2200
    if view == "issue" and reviewed then
        local p = DR.point(reviewed.id)
        U.txt(x, 900, w, "Issue " .. reviewed.name, "text", 72)
        U.txt(x, 1120, w, "Aim at a player, then reopen the window and confirm.", "muted", 44)
        U.line(x, 1300, w)
        U.button("host_minimize", "AIM", true)
        U.button("confirmissue", "CONFIRM", p ~= nil and p.recoverable and not pending, true)
        U.button("back", "BACK", true)
    elseif view == "tag" and reviewed then
        U.txt(x, 900, w, "Tag a player", "text", 72)
        U.para(x, 1080, w, 400, "Aim at a player, then reopen the window and confirm. " .. reviewed.name
            .. " follows them until they die, log out or change character. They are never told.", "muted", 44)
        U.line(x, 1500, w)
        U.button("host_minimize", "AIM", true)
        U.button("confirmtag", "CONFIRM", DR.point(reviewed.id) ~= nil and not pending, true)
        U.button("back", "BACK", true)
    elseif view == "remove" and reviewed then
        U.txt(x, 900, w, "Remove " .. reviewed.name .. "?", "text", 72)
        U.txt(x, 1120, w, "T" .. reviewed.id .. " leaves the scene. Its serial is retired.", "muted", 44)
        U.line(x, 1300, w)
        U.button("confirmremove", "REMOVE", not pending, true)
        U.button("back", "KEEP IT", true)
    end
end

function DR.drawTransmitters()
    local r = DR.roster
    if not r then U.txt(200, 800, 4600, "Fetching transmitters...", "muted"); return end
    U.txt(200, 760, 4600, "Click a row to edit it. SCRAMBLE silences it on every scanner until you restore it.", "muted", 42)
    local rows = {}
    for _, p in ipairs(r.points) do
        -- A click on the row selects it; only the row's own button scrambles (a host row click
        -- is also its tick box's, so the list carries no tick box).
        rows[#rows + 1] = {tone = p.jam and "bad" or p.where == "h" and "muted" or "text", text = "T" .. p.id .. "   " .. p.name,
            right = where(p) .. (p.jam and ", SCRAMBLED" or ""), value = p.id,
            a1 = "jam_" .. p.id, l1 = p.jam and "RESTORE" or "SCRAMBLE"}
    end
    U.list("txlist", 200, 900, 2200, 1760, 220, rows, DR.selected)
    if #rows == 0 then U.txt(250, 960, 2100, "No transmitters yet. Place one, or Give one to a player.", "muted", 44) end
    U.line(200, 2720, 2200)
    U.button("placenew", "+ PLACE IN WORLD", #r.points < C.SLOTS and not pending, true)
    U.fill()
    U.label(#r.points .. " of " .. C.SLOTS, "muted", 44)
    local sel = DR.point(DR.selected)
    if view then form()
    elseif sel then card(sel) end
    if view == "issue" or view == "tag" then
        local key = C.openKey()
        U.add("mini|accent|0|" .. (key and ("Aim, then press " .. key) or "Reopen the Tracker"))
    end
end

-- ---------------------------------------------------------------- RECEIVERS
function DR.drawReceivers()
    if not receivers then U.txt(200, 800, 4600, "Fetching receivers...", "muted"); return end
    U.txt(200, 760, 4600, "SCRAMBLE silences that scanner. Everyone scrambles them all, on any transmitter.", "muted", 42)
    local function button(on) return on and "RESTORE" or "SCRAMBLE" end
    local rows = {{tone = receivers.scene and "bad" or "text", text = "Everyone",
        right = receivers.scene and "every scanner, SCRAMBLED" or "every scanner in the scene", value = "scene",
        a1 = "rxjam_scene", l1 = button(receivers.scene)}}
    for _, row in ipairs(receivers.rows) do
        rows[#rows + 1] = {tone = row.jam and "bad" or "text", text = row.name, right = row.jam and "SCRAMBLED" or "",
            value = row.key, a1 = "rxjam_" .. row.key, l1 = button(row.jam)}
    end
    U.list("rxlist", 200, 900, 4600, 2640, 220, rows, nil)
    if #receivers.rows == 0 then U.txt(250, 1200, 4500, "No one else is carrying a scanner.", "muted", 44) end
end

-- ---------------------------------------------------------------- the place editor
-- The choice fields of the native editor, in the order the place event reports them.
local function placeFields(p)
    local function switch(on) return on and 2 or 1 end
    return {
        {id = "look", label = "Look", options = {"Concealed", "Up close", "Always"}, value = p and LOOK_INDEX[p.look] or 2},
        {id = "recoverable", label = "Recoverable", options = {"Off", "On"}, value = switch(not p or p.recoverable)},
        {id = "radar", label = "Radar", options = {"Off", "On"}, value = switch(not p or p.radar)},
        {id = "facing", label = "Facing cue", options = {"Off", "On"}, value = switch(p and p.facing)},
        {id = "cues", label = "Trigger cues", options = {"Off", "On"}, value = switch(p and p.cue)},
    }
end

local function openEditor(key, p)
    local spec = {fields = placeFields(p)}
    if p then spec.scale = p.scale end
    local ok, why = sf.place_model(key, C.CHIP, spec)
    if not ok then
        C.report("bad", why == "busy" and "Another placement tool is open." or "The placement editor is unavailable.")
    end
end

-- place(key, "x y z pitch yaw roll scale target look recoverable radar facing cues")
function DR.onPlace(key, detail)
    local r = DR.roster
    if not C.canDirect or not r then return end
    local target = key == "new" and "new" or (string.sub(key, 1, 1) == "t" and C.number(string.sub(key, 2), C.MAX))
    if not target or #sf.split(detail, " ", 15) ~= 13 then return end
    applyEdit("place", r, target .. "\n" .. detail)
end

-- ---------------------------------------------------------------- actions
function DR.action(id, detail)
    local r = DR.roster
    if id == "txlist" then
        local row = U.pick("txlist", detail)
        if row and not view and DR.point(row.value) then DR.selected = row.value end
        return true
    end
    if string.sub(id, 1, 4) == "jam_" then
        local row = U.pick("txlist", detail)
        local p = row and DR.point(row.value)
        if p and r and "jam_" .. p.id == id then
            -- Show the new state until the list confirms it.
            if applyEdit("jam", r, p.id .. "\n" .. (p.jam and "0" or "1")) then p.jam = not p.jam end
        end
        return true
    end
    if id == "rxlist" then return true end      -- a row click does nothing: the button scrambles
    if string.sub(id, 1, 6) == "rxjam_" then
        local row = U.pick("rxlist", detail)
        if row and receivers and "rxjam_" .. row.value == id then
            local target = row.value == "scene" and receivers or nil
            for _, rx in ipairs(receivers.rows) do if rx.key == row.value then target = rx end end
            local on = target and not (target.scene or target.jam)
            if target and applyEdit("override", receivers, row.value .. "\n" .. (on and "1" or "0")) then
                if row.value == "scene" then target.scene = on else target.jam = on end
            end
        end
        return true
    end
    local p = DR.point(DR.selected)
    if id == "placenew" then openEditor("new", nil)
    elseif id == "editworld" and p then openEditor("t" .. p.id, p)
    elseif id == "rename" and p then
        DR.renaming = p.id
        sf.input("rename", "Name for T" .. p.id .. " (every scanner sees it)", p.name, 10)
    elseif (id == "radar" or id == "facing" or id == "cue" or id == "recoverable") and p and r then
        if applyEdit("set", r, p.id .. "\n" .. id .. "\n" .. (detail == "on" and "1" or "0")) then p[id] = detail == "on" end
    elseif id == "issue_self" and p and r then applyEdit("issue", r, p.id .. "\nself")
    elseif (id == "issue_aim" or id == "remove" or id == "tag_aim") and p and r then
        reviewed = {id = p.id, name = p.name, epoch = r.epoch, rev = r.rev}
        view = id == "issue_aim" and "issue" or id == "tag_aim" and "tag" or "remove"
        C.report("muted", "")
    elseif id == "back" then view, reviewed = nil, nil; C.report("muted", "")
    elseif id == "confirmissue" and reviewed then applyEdit("issue", reviewed, reviewed.id .. "\naim")
    elseif id == "confirmtag" and reviewed then applyEdit("tag", reviewed, reviewed.id .. "\n1")
    elseif id == "takeoff" and p and r then applyEdit("tag", r, p.id .. "\n0")
    elseif id == "confirmremove" and reviewed then applyEdit("remove", reviewed, "" .. reviewed.id)
    else return false end
    return true
end

function DR.text(id, value)
    if id == "rename" and DR.renaming then
        local p = DR.point(DR.renaming)
        DR.renaming = nil
        if not p then return true end
        if not C.name(value) then C.report("bad", "A name is 1 to 10 plain characters.")
        elseif value ~= p.name then applyEdit("set", DR.roster, p.id .. "\nname\n" .. value) end
        return true
    end
    return false
end

-- Clear the busy flag when the server answers an edit with an error.
function DR.onError() submitted = nil; DR.settled() end

function DR.timer(id)
    if id == "pending" then
        if pending then pending = false; C.render() end
        return true
    end
    return false
end

return DR
