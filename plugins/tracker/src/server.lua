-- The native inventory owns the Transmitter Scanner and the Transmitter items. Lua owns which
-- transmitter a scanner is tuned to, the scene's transmitters and the private reading.
assert(sf.item_activation and sf.field_reveal and sf.point_place and sf.field_receive and sf.field_spot and sf.field_tag,
    "Update StoryForce to use the Tracker.")
local SCANNER = "scanner"
local FIELD = "transmitter"
local CHIP = "models/plugins/tracker/tracking_chip.md3"
assert(sf.item_define(SCANNER, "Transmitter Scanner"))
-- give = true lists "Transmitter" in native Give: each Give makes a new transmitter (field_give).
assert(sf.field_define(FIELD, "Transmitter", {model = CHIP, near = 256, give = true}))
-- In the right hand while armed for planting: the chip lies across the palm.
local HAND = "rhand,0,0,0,0,0,0,100"
local WIRE = "TF9"
local GIVEN_GRACE = 5      -- seconds a new Give has to reach its carrier's inventory
local peers, order = {}, {}
local cursor, reviewCursor, tickNumber = 1, 1, 0
local epoch, revision, layout, jammed
local sceneJam, now
local nextToken = 0
local busy, fieldsReady = false, false
local pendingRebind
local layoutSent           -- the host takes one field layout per event
local SAMPLE_BATCH = 11
local REQUESTS_PER_TICK = 12

local function send(peer, verb, ...)
    return sf.send_to(peer, table.concat({WIRE, verb, ...}, "\n"))
end

local function fail(peer, message)
    send(peer, "error", message)
end

-- p.tuned is the serial a scanner listens to; p.lost says that serial is gone (see tuned_row).
-- p.tab is the director list a peer has open ("list" or "receivers"), p.listDirty that it is out
-- of date and the tick should resend it.
local function forget(p)
    p.sent, p.tuned, p.lost, p.viewed, p.selection, p.lastSignal = nil, nil, false, nil, nil, nil
    p.tab, p.listDirty = nil, false
end

-- Something an open director list shows changed: the tick resends it to every peer viewing it
-- (service_reviews, one a tick). The acting director gets theirs at once and is cleared again.
local function touch(tab)
    for _, p in pairs(peers) do
        if p.tab == tab and p.viewed == epoch then p.listDirty = true end
    end
end

local function forget_all()
    for _, p in pairs(peers) do forget(p) end
    sf.send_all(WIRE .. "\nreset")
end

-- Every transmitter is a field row. A placed one carries its look, surface angles, recovery flag
-- and scale; an unplaced one (given, not yet planted) is kind "none" and never drawn.
-- The native ledger preserves custody for unchanged serials in this epoch.
local function sync_fields()
    if layoutSent then fieldsReady = false; return end   -- the next event resubmits
    local rows = {}
    for slot = 1, R.SLOTS do
        local row = layout and layout.slots[slot]
        if R.placed(row) then
            rows[#rows + 1] = {row.id, row.kind, row.key, row.x, row.y, row.z, row.look, row.pitch, row.yaw, row.roll,
                row.recoverable and true or false, row.scale}
        elseif row then
            rows[#rows + 1] = {row.id, "none", 0, 0, 0, 0, "hidden", 0, 0, 0, true, 100}
        end
    end
    local map = #rows > 0 and layout.map or ""
    local rebind = pendingRebind and R.find(layout, pendingRebind)
    layoutSent = true
    fieldsReady = sf.field_layout(FIELD, epoch, map, rows, R.placed(rebind) and rebind.id or nil) and true or false
    if fieldsReady then pendingRebind = nil end
end

-- Block reads are authoritative, even when a delayed scene_load callback follows the first
-- action in a newly completed scene. An unknown inner format stays in the host untouched.
local function sync_scene(deferFields)
    local current = sf.scene_epoch()
    if not current then
        if not busy then
            busy = true
            forget_all()
        end
        return false
    end
    if current ~= epoch then
        if epoch and not busy then forget_all() end
        epoch, revision, jammed, sceneJam = current, 0, {}, false
        for _, p in pairs(peers) do p.jam, p.selection = false, nil end
        layout = R.decode(sf.scene_get())
        fieldsReady, pendingRebind = false, nil
    end
    if not fieldsReady and not deferFields then sync_fields() end
    now = sf.now()
    busy = false
    return true
end

local function can_direct(peer)
    local info = sf.player_info(peer)
    if not info or not info.logged_in or not info.director then return false end
    local actor = sf.actor_of(peer)
    if not actor or not sf.actor_can(actor, "scene") then return false end
    local _, _, _, map = sf.point_origin(peer)
    return map ~= nil and (not layout or layout.map == "" or map == layout.map)
end

-- Resolve at the time of observation. A retired parent, a hidden body or a change
-- of space must immediately lose its return, even if the transmitter is scrambled.
-- A transmitter can be worn by a player (a director's tag, or a carrier planting it on someone).
-- The host resolves a worn serial to its wearer and never tells them. worn: the wearer's actor
-- handle when the caller already asked, false when it knows there is none.
local function worn_by(row)
    if not fieldsReady then return nil end
    return sf.field_tagged(FIELD, epoch, row.id)
end

local function position(row, worn)
    if worn == nil and (not R.placed(row) or not row.recoverable) then worn = worn_by(row) end
    if not R.placed(row) and not worn then return nil end
    local x, y, z, map
    if row.recoverable or worn then
        if not fieldsReady then return nil end
        x, y, z, map = sf.field_position(FIELD, epoch, row.id)
    elseif row.kind == "fixed" then
        return row
    else
        x, y, z, map = sf.point_resolve(row.kind, row.key, row.x, row.y, row.z, epoch)
    end
    if x and map == layout.map then return {x = x, y = y, z = z} end
end

-- Custody is cached from the field reads this VM already makes, so the director's list can
-- tell a carried serial from a hidden one without a host call per player.
local function carried(id)
    for _, p in pairs(peers) do
        if p.carried == id then return true end
    end
    return false
end

-- The placed transmitters' names, public to every scanner: "slot=name|slot=name".
local function names()
    local out = {}
    if layout then
        for slot = 1, R.SLOTS do
            local row = layout.slots[slot]
            -- A worn given transmitter is on the keypad too: everyone sees the same names.
            if row and (R.placed(row) or row.worn) then out[#out + 1] = slot .. "=" .. row.name end
        end
    end
    return table.concat(out, "|")
end

local function flags(row)
    return (row.cue and 1 or 0) + (row.recoverable and 2 or 0) + (row.radar and 4 or 0) + (row.facing and 8 or 0)
end

-- Director-only: serial|slot|flags|mount|where|jam|look|scale|name|wearer|changed per transmitter.
-- where is a (available), h (hidden), c (carried) or w (worn by the named player). changed is
-- the revision of the row's last edit: an edit reviewed at an older revision is refused.
local function send_list(peer, p)
    p.tab = "list"
    local rows = {WIRE, "list", epoch, revision}
    for slot = 1, R.SLOTS do
        local row = layout.slots[slot]
        if row then
            local actor = worn_by(row)
            local info = actor and sf.actor_info(actor)
            local wearer = actor and sf.clean(info and info.name or "", 24) or ""
            if actor and wearer == "" then wearer = "a player" end
            local where = actor and "w" or position(row, false) and "a" or (carried(row.id) and "c" or "h")
            rows[#rows + 1] = table.concat({row.id, slot, flags(row), row.kind, where, jammed[row.id] and 1 or 0,
                R.LOOKS[row.look], row.scale, row.name, wearer, row.changed or 0}, "|")
        end
    end
    if sf.send_to(peer, table.concat(rows, "\n")) then p.viewed, p.listDirty = epoch, false end
end

-- The chip in the carrier's hand while it is armed for planting. Showing it needs the
-- carrier's own message (the client asks when its armed state changes); any custody read
-- that finds it no longer armed takes it away. A refusal (another plugin's prop) goes without.
local function update_hand(peer, p, armed, own)
    if armed and not p.hand and own then
        p.hand = sf.prop_show(peer, CHIP, HAND) and true or false
    elseif not armed and p.hand then
        sf.prop_hide(peer)
        p.hand = false
    end
end

local function send_custody(peer)
    local serial, selected, armed = sf.field_state(peer, FIELD)
    local p = peers[peer]
    if (serial or 0) ~= (p.carried or 0) then touch("list") end   -- a carried row reads CARRIED
    p.carried = serial or 0
    update_hand(peer, p, armed and p.carried > 0, false)
    p.custodyDirty = not send(peer, "field", serial or 0, selected and 1 or 0, armed and 1 or 0)
end

-- A director sees every placed chip while their Transmitters tab is open. On needs their
-- own message; off works from any event.
local function set_reveal(peer, p, on)
    if on then
        p.revealed = sf.field_reveal(peer, FIELD, true) and true or false
    elseif p.revealed then
        sf.field_reveal(peer, FIELD, false)
        p.revealed = false
    end
end

-- Reserve five host calls per tick for a dropped private reply or an editor whose
-- access changed while their screen was open. Round-robin includes idle receivers.
local function service_reviews()
    for _ = 1, #order do
        if reviewCursor > #order then reviewCursor = 1 end
        local peer = order[reviewCursor]
        reviewCursor = reviewCursor + 1
        local p = peers[peer]
        if p.custodyDirty then
            send_custody(peer)
            return
        end
        if p.viewed or p.revealed then
            if not can_direct(peer) then
                set_reveal(peer, p, false)
                if send(peer, "restricted") then p.viewed, p.selection = nil, nil end
            end
            return
        end
    end
end

-- Native notifications coalesce. A fresh grant of the same item on the same
-- character is a different scanner even when Lua never saw it leave inventory.
local function receiver_gear(peer, p)
    local gear = sf.item_state(peer, SCANNER)
    local grant = gear and gear.owned and gear.grant
    if grant ~= p.grant then
        if p.grant or grant then touch("receivers") end
        p.grant, p.token, p.jam = grant, nil, false
        if grant and nextToken < R.MAX_ID then
            nextToken = nextToken + 1
            p.token = nextToken
            local info = sf.player_info(peer)
            p.name = sf.clean(info and info.name or "", 24)
            if p.name == "" then p.name = "Scanner " .. p.token end
        end
    end
    return gear
end

local function public_origin(peer)
    local x, y, z, map = sf.point_origin(peer)
    if map and (layout.map == "" or map == layout.map) then return x, y, z, map end
end

-- The transmitter this scanner listens to, by serial: a slot freed by a removal and reused by
-- the next Place or Give never retunes a scanner. A fresh scanner (p.tuned nil, not lost) takes
-- the first transmitter there is and keeps it. Once its transmitter is gone it is untuned (slot
-- 0) until the player picks another.
local function tuned_row(p)
    if not layout then return nil end
    if p.tuned then
        local row = R.find(layout, p.tuned)
        if not row then p.tuned, p.lost = nil, true end
        return row
    end
    if p.lost then return nil end
    for slot = 1, R.SLOTS do
        local row = layout.slots[slot]
        if row and (R.placed(row) or row.worn) then p.tuned = row.id; return row end
    end
end

local function tuned_slot(p)
    local row = tuned_row(p)
    return row and row.slot or 0
end

-- The state reply carries the placed transmitters' names to every scanner, and the tuned slot
-- (0: none).
local function update_receiver(peer, p, force, permission, probe, activation)
    local gear = receiver_gear(peer, p)
    local owned = gear and gear.owned and 1 or 0
    local selected = gear and gear.selected and 1 or 0
    local active = gear and gear.active and 1 or 0
    local list = names()
    local row = tuned_row(p)
    local slot = row and row.slot or 0
    local stamp = table.concat({owned, selected, active, slot, list}, "\n")
    if force or stamp ~= p.sent or permission ~= nil then
        local access = permission == nil and "-" or (permission and "1" or "0")
        if send(peer, "state", owned, selected, active, slot, access, list) then p.sent = stamp end
    end
    if active == 0 then p.lastSignal = nil; return end
    -- Only a recent request from this exact activation can produce a reading.
    if not probe or sf.item_activation(peer, SCANNER) ~= activation then return end
    if row and not R.placed(row) and not row.worn then row = nil end
    -- Radar and the facing cue belong to the tuned transmitter.
    local radar, facing = row and row.radar, row and row.facing
    local square, sector, ring, elevation, aligned
    local signal, ms
    if layout and (sceneJam or p.jam) then
        -- Broad interference does not depend on a source. Observe the operating
        -- receiver's own point to enforce the same native privacy and view gates.
        local x, y, z, map = public_origin(peer)
        local valid = x and sf.point_observe(peer, SCANNER, map, x, y, z, 1, "range")
        signal, ms = valid and "jam" or "quiet", 0
    else
        local source = row and position(row)
        if source then
            local mode = "range"
            if not jammed[row.id] then
                if radar then mode = facing and "both" or "radar"
                elseif facing then mode = "facing" end
            end
            square, sector, ring, elevation, aligned = sf.point_observe(peer, SCANNER, layout.map,
                source.x, source.y, source.z, 2048, mode)
        end
        signal, ms = S.fromSquare(square, row and jammed[row.id])
    end
    facing = facing and aligned ~= nil
    -- The mode word lists what this sample carries: r (radar fields follow) and f (one facing
    -- bit follows). A scrambled or quiet reading carries only r, which clears the contact.
    local sample = {WIRE, "sample", epoch, slot, signal, ms, R.LEASE}
    if signal == "clean" and (radar or facing) then
        sample[8] = (radar and "r" or "") .. (facing and "f" or "")
        if radar then sample[9], sample[10], sample[11] = sector, ring, elevation end
        if facing then sample[#sample + 1] = aligned and 1 or 0 end
    elseif signal ~= "clean" and radar then
        sample[8] = "r"
    end
    sample[#sample + 1] = probe
    if sf.send_to(peer, table.concat(sample, "\n")) then p.lastSignal = signal end
end

-- Everyone carrying a scanner, by a token that changes with each grant, and whether their own
-- scanner is scrambled. No host calls: tokens and names are kept up by receiver_gear.
local function send_receivers(peer, p)
    p.tab, p.listDirty = "receivers", false
    local rows = {WIRE, "receivers", epoch, revision, sceneJam and 1 or 0}
    for _, other in ipairs(order) do
        local target = peers[other]
        if target.token then rows[#rows + 1] = table.concat({target.token, target.jam and 1 or 0, target.name}, "|") end
    end
    p.selection = nil
    if sf.send_to(peer, table.concat(rows, "\n")) then p.viewed, p.selection = epoch, {epoch = epoch, rev = revision} end
end

local function by_token(token)
    for _, other in ipairs(order) do
        local target = peers[other]
        if target.token and tostring(target.token) == token then return other, target end
    end
end

local function set_override(peer, p, f)
    local seen = p.selection
    if #f ~= 6 or (f[6] ~= "0" and f[6] ~= "1") then fail(peer, "Invalid receiver setting."); return end
    -- A scramble sets a state, so it needs no revision: only the scene, and the token below
    -- (a fresh grant is a new token, so an old list cannot scramble a new scanner).
    if not seen or seen.epoch ~= epoch or f[3] ~= tostring(epoch) then
        send_receivers(peer, p)
        fail(peer, "Receivers changed. Review the current list.")
        return
    end
    local on = f[6] == "1"
    if f[5] == "scene" then
        if sceneJam ~= on then
            sceneJam = on
            touch("receivers")
            -- Stop only previously clean private readouts.
            if on then
                for _, recipient in ipairs(order) do
                    if peers[recipient].lastSignal == "clean" then send(recipient, "resample", epoch) end
                end
            end
        end
    else
        -- A fresh grant is a new token, so an old list cannot scramble a new scanner.
        local other, target = by_token(f[5])
        local gear = target and receiver_gear(other, target)
        if not gear or not gear.owned or tostring(target.token) ~= f[5] then
            send_receivers(peer, p)
            fail(peer, "That scanner changed. Review the current list.")
            return
        end
        if target.jam ~= on then
            target.jam = on
            touch("receivers")
            send(other, "resample", epoch)
        end
    end
    send_receivers(peer, p)
end

-- An edit names the scene and the list revision it was reviewed at. It is refused only when the
-- scene changed or its own transmitter was edited since: another transmitter's edit, a Give or
-- a carrier planting elsewhere leaves it standing. A scramble (anyOrder) sets a state and needs
-- the scene alone.
local function current_edit(peer, p, f, row, anyOrder)
    local reviewed = R.uint(f[4] or "", R.MAX_ID)
    if p.viewed ~= epoch or f[3] ~= tostring(epoch) or not reviewed or reviewed > revision
       or (not anyOrder and row and (row.changed or 0) > reviewed) then
        send_list(peer, p)
        fail(peer, "That transmitter changed. Review the refreshed list.")
        return false
    end
    return true
end

-- Write the scene block and the field layout. False when the scene refused it. Rows that are
-- new or replaced in the candidate are stamped with the new revision (unchanged rows are the
-- same tables, R.copy).
local function commit(candidate, rebindSerial)
    local text = R.encode(candidate)
    if #text > 2048 then return false, "full" end
    local ok, why = sf.scene_put(text, epoch)
    if not ok then return false, why end
    revision = revision + 1
    for slot = 1, R.SLOTS do
        local row = candidate.slots[slot]
        if row and row ~= (layout and layout.slots[slot]) then row.changed = revision end
    end
    layout = candidate
    pendingRebind = rebindSerial or pendingRebind
    sync_fields()
    touch("list")
    return true
end

local function save(peer, p, candidate, notice, removed, rebindSerial)
    local ok, why = commit(candidate, rebindSerial)
    if not ok then
        if why == "full" then fail(peer, "The scene storage is full. The layout was kept.")
        else fail(peer, "The scene could not accept this edit. Refresh and try again.") end
        return false
    end
    if removed then jammed[removed] = nil end
    send_list(peer, p)
    if notice then send(peer, "note", notice) end
    return true
end

local function claim_map(peer, candidate)
    if candidate.map ~= "" then return true end
    local _, _, _, map = sf.point_origin(peer)
    if not map then return false end
    candidate.map = map
    return true
end

-- A transmitter's radar or facing cue changed: scanners tuned to it drop any old contact now.
local function revoke(serial)
    for _, other in ipairs(order) do
        if peers[other].tuned == serial then send(other, "policy", epoch) end
    end
end

local SWITCH = {["1"] = false, ["2"] = true}
local LOOK_OPTION = {"hidden", "near", "shown"}

-- A director's placement from the in-world editor: "x y z pitch yaw roll scale target" and the
-- five choices Look, Recoverable, Radar, Facing cue and Trigger cues. The host checks the pose
-- is plausible for this director now and turns an entity target into a scene parent.
local function place(peer, p, f, row)
    local v = sf.split(f[6] or "", " ", 14)
    if #f ~= 6 or #v ~= 13 then fail(peer, "Invalid placement."); return end
    local n = {}
    for i = 1, 8 do n[i] = R.int(v[i], 131072) end
    local look = LOOK_OPTION[R.uint(v[9], 3) or 0]
    local rec, radar, facing, cue = SWITCH[v[10]], SWITCH[v[11]], SWITCH[v[12]], SWITCH[v[13]]
    for i = 1, 8 do if not n[i] then fail(peer, "Invalid placement."); return end end
    if not look or rec == nil or radar == nil or facing == nil or cue == nil or n[7] < R.SCALE_MIN or n[7] > R.SCALE_MAX
       or n[8] < -1 or n[8] > 1023 or math.abs(n[4]) > 360 or math.abs(n[5]) > 360 or math.abs(n[6]) > 360 then
        fail(peer, "Invalid placement."); return
    end
    if f[5] ~= "new" then
        if not row then fail(peer, "That transmitter no longer exists."); return end
    elseif not R.free(layout) then
        fail(peer, "All eight transmitters are in use."); return
    elseif layout.highest >= R.MAX_ID then
        fail(peer, "This scene has used all transmitter serials."); return
    end
    local kind, key, x, y, z, map, _, pitch, yaw, roll = sf.point_place(peer, n[1], n[2], n[3], n[4], n[5], n[6], n[8])
    if not kind then fail(peer, "Place it on a visible surface or scene model within reach."); return end
    if layout.map ~= "" and map ~= layout.map then fail(peer, "This hunt belongs to another map."); return end
    local candidate = R.copy(layout)
    candidate.map = map
    local pose = {kind = kind, key = key, x = x, y = y, z = z, pitch = pitch or 0, yaw = yaw or 0, roll = roll or 0,
        scale = n[7], look = look, recoverable = rec, radar = radar, facing = facing, cue = cue}
    if row then
        candidate.slots[row.slot] = R.with(row, pose)
        if save(peer, p, candidate, nil, nil, rec and row.id or nil) and (row.radar ~= radar or row.facing ~= facing) then
            revoke(row.id)
        end
    else
        local slot = R.free(layout)
        candidate.highest = layout.highest + 1
        pose.id, pose.slot, pose.name = candidate.highest, slot, R.default_name(slot)
        candidate.slots[slot] = pose
        save(peer, p, candidate, "Placed T" .. pose.id .. ".")
    end
end

-- value false restores, true scrambles until a director or a trigger clears it.
-- A scramble is a state, not a layout edit: it raises no revision, so it never voids a
-- director's edit in progress, and open lists pick it up on the tick.
local function set_jam(row, on)
    if (jammed[row.id] == true) == on then return end
    jammed[row.id] = on or nil
    touch("list")
    if on then
        for _, peer in ipairs(order) do
            local p = peers[peer]
            if p.tuned == row.id and p.lastSignal == "clean" then send(peer, "resample", epoch) end
        end
    end
end

-- One changed property of an existing transmitter.
local function set_property(peer, p, row, key, value)
    local candidate = R.copy(layout)
    if R.FLAGS[key] then
        if value ~= "0" and value ~= "1" then fail(peer, "Invalid transmitter setting."); return end
        candidate.slots[row.slot] = R.with(row, {[key] = value == "1"})
    elseif key == "look" then
        if not R.LOOKS[value] then fail(peer, "Invalid transmitter setting."); return end
        candidate.slots[row.slot] = R.with(row, {look = value})
    elseif key == "name" then
        if not R.name(value) then fail(peer, "A name is 1 to 10 plain characters."); return end
        candidate.slots[row.slot] = R.with(row, {name = value})
    else fail(peer, "Invalid transmitter setting."); return end
    if save(peer, p, candidate) and (key == "radar" or key == "facing") then revoke(row.id) end
end

-- A transmitter given out but not planted has no home. Once its carrier plants it, where it
-- went becomes its home; planted on a player it is worn and stays unplaced while worn; if it
-- leaves their hands any other way (death, logout, a failed Give), or its wear ends, it is
-- removed. One scene write per event covers every such transmitter.
local function settle_given()
    if not layout or not epoch or not fieldsReady then return end
    local candidate
    for slot = 1, R.SLOTS do
        local row = layout.slots[slot]
        if row and not R.placed(row) then
            local held = row.carrier and peers[row.carrier] and sf.field_state(row.carrier, FIELD) == row.id
            if held then row.held = true end
            if not held and (row.held or not row.since or not now or now - row.since >= GIVEN_GRACE) then
                local kind, key, x, y, z, map, pitch, yaw, roll = sf.field_spot(FIELD, epoch, row.id)
                if kind and map == layout.map then
                    candidate = candidate or R.copy(layout)
                    candidate.slots[slot] = R.with(row, {kind = kind, key = key, x = x, y = y, z = z,
                        pitch = pitch or 0, yaw = yaw or 0, roll = roll or 0, worn = false})
                elseif worn_by(row) then
                    row.worn = true            -- on a player: kept, unsaved, until the wear ends
                else
                    candidate = candidate or R.copy(layout)
                    candidate.slots[slot] = nil
                    jammed[row.id] = nil
                end
            end
        end
    end
    if candidate then commit(candidate) end
end

local function request(peer, wire)
    local p = peers[peer]
    if not p or #wire > 256 then return end
    if p.window ~= tickNumber then p.window, p.count = tickNumber, 0 end
    p.count = p.count + 1
    if p.count > REQUESTS_PER_TICK then return end
    local f = sf.split(wire, "\n", 9)
    if #f < 2 or f[1] ~= WIRE then return end
    local verb = f[2]
    local authoring = verb == "place" or verb == "remove" or verb == "set"
    if verb == "reveal" and #f == 3 and f[3] == "0" then set_reveal(peer, p, false); return end
    -- The director closed the window or went to MY SCANNER: stop resending their list.
    if verb == "unview" and #f == 2 then p.tab, p.listDirty = nil, false; return end
    if not sync_scene(authoring) then fail(peer, "Scene loading. Try again when it finishes."); return end
    if verb == "hand" and #f == 2 then
        local serial, _, armed = sf.field_state(peer, FIELD)
        update_hand(peer, p, armed and serial ~= nil and serial > 0, true)
        return
    end
    if verb == "reveal" and #f == 3 and f[3] == "1" then
        set_reveal(peer, p, can_direct(peer))
        return
    end
    if verb == "status" and #f == 2 then
        local can = can_direct(peer)
        if not can then p.viewed, p.selection = nil, nil end
        update_receiver(peer, p, true, can)
        send_custody(peer)
        return
    end
    if verb == "probe" and #f == 5 then
        local token = R.uint(f[3], R.MAX_ID)
        local activation = R.uint(f[4], R.MAX_ID)
        if token and token > 0 and activation and activation > 0 and f[5] == tostring(tuned_slot(p)) then
            update_receiver(peer, p, false, nil, token, activation)
        end
        return
    end
    if verb == "tune" and #f == 3 then
        local slot = R.uint(f[3], R.SLOTS)
        local row = slot and slot > 0 and layout and layout.slots[slot]
        if not row or not (R.placed(row) or row.worn) then
            update_receiver(peer, p, true)
            fail(peer, "That transmitter is gone. Choose another.")
            return
        end
        p.tuned, p.lost = row.id, false
        update_receiver(peer, p, true)
        return
    end
    if not can_direct(peer) then
        p.viewed, p.selection = nil, nil
        set_reveal(peer, p, false)
        update_receiver(peer, p, true, false)
        fail(peer, "Use the scene tools as a director on the public base map.")
        return
    end
    if not layout then fail(peer, "Unrecognized tracking data. This scene is read-only."); return end
    if verb == "receivers" and #f == 2 then send_receivers(peer, p); return end
    if verb == "override" then set_override(peer, p, f); return end
    if verb == "list" and #f == 2 then send_list(peer, p); return end
    if verb ~= "place" and verb ~= "remove" and verb ~= "jam" and verb ~= "issue" and verb ~= "set" and verb ~= "tag" then
        fail(peer, "Unknown tracker action."); return
    end
    local id, row
    if not (verb == "place" and f[5] == "new") then
        id = R.uint(f[5] or "", R.MAX_ID)
        row = id and R.find(layout, id)
    end
    if not current_edit(peer, p, f, row, verb == "jam") then return end
    if verb == "place" then place(peer, p, f, row); return end
    if not row then send_list(peer, p); fail(peer, "That transmitter no longer exists."); return end
    if verb == "remove" and #f == 5 then
        local candidate = R.copy(layout)
        candidate.slots[row.slot] = nil
        save(peer, p, candidate, "Removed transmitter T" .. id .. ".", id)
    elseif verb == "set" and #f == 7 then
        set_property(peer, p, row, f[6], f[7])
    elseif verb == "issue" and #f == 6 and row.recoverable and R.placed(row) and (f[6] == "aim" or f[6] == "self") then
        if not sf.field_issue(peer, FIELD, epoch, id, f[6]) then
            fail(peer, "Cannot issue this transmitter. Check custody, recipient and Give permission.")
            return
        end
        touch("list")
        send_list(peer, p)
        send(peer, "note", "Issued transmitter T" .. id .. ".")
    elseif verb == "tag" and #f == 6 and (f[6] == "0" or f[6] == "1") then
        -- On the player under this director's crosshair, or back home. The wearer is never told.
        if not sf.field_tag(peer, FIELD, epoch, id, f[6] == "1") then
            fail(peer, f[6] == "1" and "Aim at another player within sight who uses Tracker to tag them." or "That transmitter is not on a player.")
            return
        end
        touch("list")
        send_list(peer, p)
    elseif verb == "jam" and #f == 6 and (f[6] == "0" or f[6] == "1") then
        -- The cue flag governs trigger boxes. A director can always scramble a transmitter.
        set_jam(row, f[6] == "1")
        send_list(peer, p)
    else fail(peer, "Invalid transmitter action.") end
end

-- Resend one out-of-date director list a tick (touch marks them): a trigger cue, another
-- director, a pick-up or a new scanner shows without a Refresh. Access is checked first, as
-- service_reviews does. A list costs up to two host calls a row, so the tick samples fewer
-- receivers when it sends one (see tick). True when a list was sent.
local dirtyCursor = 1
local function push_dirty()
    for _ = 1, #order do
        if dirtyCursor > #order then dirtyCursor = 1 end
        local peer = order[dirtyCursor]
        dirtyCursor = dirtyCursor + 1
        local p = peers[peer]
        if p.listDirty and p.viewed == epoch and layout then
            p.listDirty = false
            if not can_direct(peer) then
                set_reveal(peer, p, false)
                if send(peer, "restricted") then p.viewed, p.selection, p.tab = nil, nil, nil end
            elseif p.tab == "list" then send_list(peer, p)
            elseif p.tab == "receivers" then send_receivers(peer, p) end
            return true
        end
    end
    return false
end

return {
    connect = function(peer)
        if peers[peer] then return end
        peers[peer] = {lost = false}
        order[#order + 1] = peer
    end,
    disconnect = function(peer)
        layoutSent = false
        peers[peer] = nil
        for i = 1, #order do
            if order[i] == peer then
                table.remove(order, i)
                if i < cursor then cursor = cursor - 1 end
                break
            end
        end
        if sync_scene() then settle_given() end
    end,
    message = function(peer, wire)
        layoutSent = false
        request(peer, wire)
    end,
    scene_load = function() layoutSent = false; sync_scene() end,
    identity = function(peer)
        layoutSent = false
        local p = peers[peer]
        if not p then return end
        forget(p)
        set_reveal(peer, p, false)
        send(peer, "reset")
        if sync_scene() then update_receiver(peer, p, true, can_direct(peer)) end
    end,
    -- The host took the chip away (death, character, instance...): the client asks again from
    -- its own message if it is still armed, since only that may show it.
    prop_dropped = function(peer)
        local p = peers[peer]
        if not p then return end
        p.hand = false
        send(peer, "rehand")
    end,
    item_change = function(peer, id)
        layoutSent = false
        local p = peers[peer]
        if not p or not sync_scene() then return end
        if id == SCANNER then update_receiver(peer, p, true)
        elseif id == FIELD then
            send_custody(peer)
            settle_given()
        end
    end,
    -- A Give of "Transmitter": a new transmitter in the next free of the eight slots, unplaced,
    -- straight into the recipient's inventory. When all eight are in use nothing is given.
    field_give = function(peer, id)
        layoutSent = false
        if id ~= FIELD or not peers[peer] or not sync_scene(true) or not layout then return end
        local slot = R.free(layout)
        if not slot or layout.highest >= R.MAX_ID then return end
        local candidate = R.copy(layout)
        if not claim_map(peer, candidate) then return end
        candidate.highest = layout.highest + 1
        local row = {id = candidate.highest, slot = slot, kind = "none", key = 0, x = 0, y = 0, z = 0,
            pitch = 0, yaw = 0, roll = 0, scale = 100, look = "near", recoverable = true, radar = true,
            facing = false, cue = false, name = R.default_name(slot), since = now, carrier = peer}
        candidate.slots[slot] = row
        if not commit(candidate) then return end
        -- A refused hand-over leaves the row to the next settle, which removes it.
        if not fieldsReady or not sf.field_receive(peer, FIELD, epoch, row.id) then row.since = nil end
    end,
    cue = function(_, word)
        layoutSent = false
        if not sync_scene() or not layout then return end
        local id, active = R.cue(word)
        local row = id and R.find(layout, id)
        if row and row.cue then set_jam(row, active) end
    end,
    tick = function()
        layoutSent = false
        tickNumber = tickNumber + 1
        if not sync_scene() then return end
        service_reviews()
        local pushed = push_dirty()
        -- Reconcile inventory and retry missed state notifications for all 32 peers
        -- in three ticks (fewer on a tick that resent a director list, for the host-call
        -- budget). Active clients request observations on their own bounded timer.
        for i = 1, math.min(#order, pushed and 4 or SAMPLE_BATCH) do
            if cursor > #order then cursor = 1 end
            local peer = order[cursor]
            cursor = cursor + 1
            local p = peers[peer]
            if p then update_receiver(peer, p, false) end
        end
        settle_given()
    end
}
