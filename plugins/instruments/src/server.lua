local skill = "instruments"
local limits = {0, 1, 3, 5}
local ensembleMax = 16
local learnedKey = "learned"
local firstRankCost = C.uint(sf.config("instruments_cost"), 100000) or 15
sf.ability_define(skill, "skill", "Instruments", firstRankCost .. ",20,30", "use=passive art=performing",
    "Learn one, three or five instruments. Rank 2 unlocks duets, and rank 3 unlocks ensembles.")

local peers, aliases, members, active = {}, {}, {}, {}
local nextalias, nextid, rotation, stored = 0, 0, 0, 0
local range, minutes, directors
-- A performer whose song ends keeps the instrument out this long, unless they perform again or put
-- it away.
local lingerMs = 300000
-- A group's setlist: songs its members have read, each kept on its owner's client until the server
-- asks for it. At most setMax songs, setPerMember from one member. The next song is uploaded while
-- the current one plays and starts changeoverMs after it ends; an owner has cueWaitMs to send it.
local setMax, setPerMember, changeoverMs, cueWaitMs = 12, 8, 6000, 20000
local nextkey = 0
-- Music notes follow the performer's own part, in half-second steps of the score.
local beatMs = 500
-- Group songs kept loaded after they play (or after five minutes waiting unplayed): no relay
-- slot and no performance number until they start again, oldest first out under memory pressure.
local parked = {}

local function setting(key, low, high, default)
    local n = C.uint(sf.config(key), high)
    return n and n >= low and n or default
end

local function configure()
    range = setting("range", 200, 4096, 1200)
    minutes = setting("max_minutes", 1, 10, 10)
    directors = setting("directors_only", 0, 1, 0)
end

local function now()
    return math.floor((sf.now() or 0) * 1000)
end

local function refuse(m, why)
    sf.send_to(m.peer, "R " .. why)
end

local function instrument(id)
    return id ~= "midi" and C.instruments[id]
end

local function load_learned(m)
    if m.character == 0 then return {}, "login" end
    local value, version = sf.data.get("character", learnedKey, {who=m.peer})
    if value == nil then
        if version == "none" then return {}, 0 end
        return {}, version
    end
    if type(value) ~= "table" or #value > limits[4] then return {}, "unavailable" end
    local seen = {}
    for i = 1, #value do
        local id = value[i]
        if type(id) ~= "string" or not instrument(id) or seen[id] then return {}, "unavailable" end
        seen[id] = true
    end
    for i in pairs(value) do
        if type(i) ~= "number" or i % 1 ~= 0 or i < 1 or i > #value then return {}, "unavailable" end
    end
    return value, version
end

local function knows(m, id)
    for i = 1, math.min(limits[m.rank+1], #m.learned) do
        if m.learned[i] == id then return true end
    end
    return false
end

local function live_profile(m)
    local info = sf.player_info(m.peer)
    local actor = sf.actor_of(m.peer)
    local character = info and info.character or 0
    local level = character > 0 and actor and sf.ability_level(actor, skill) or 0
    return info, actor, character, math.max(0, math.min(3, level or 0))
end

local function read_identity(m, info, actor, character, rank)
    if character ~= m.character then m.identityPending = true end
    local changed = character ~= m.character or actor ~= m.actor
    m.character, m.actor, m.rank = character, actor, rank
    m.director = info and info.director or false
    if info then
        local name = sf.clean(info.name, 48)
        if name ~= "" then m.name = name end
    end
    m.learned = load_learned(m)
    return changed
end

local function send_access(m, send)
    if m.identityPending then
        if not send(m.peer, "K") then
            m.accessPending = true
            return
        end
        m.identityPending = false
    end
    local msg = {"A", m.rank}
    for i = 1, math.min(limits[m.rank+1], #m.learned) do msg[#msg+1] = m.learned[i] end
    m.accessPending = not send(m.peer, table.concat(msg, " "))
end

local function group_state(m)
    local g = m.group
    if not g then return "W 0" end
    local p = g.score
    local phase = not p and "I" or p.anchor and "P" or p.ready and "R" or "L"
    local rows, own = {}, 0
    for i, member in ipairs(g.members) do
        if member == m then own = i end
        rows[i] = table.concat({member.alias, member.rank, member.instrument,
            member.parts == 0 and "0" or C.channels_text(member.parts), member.out and 1 or 0, member.name}, " ")
    end
    return table.concat({"W", g.members[1].alias, own, phase, p and p.id or 0,
        p and p.ms or 0, p and p.mask or 0, p and C.parts_text(p.parts) or "-", p and p.title or "-"}, " ")
        .. "\n" .. table.concat(rows, "\n")
end

local function send_group(m, send)
    m.groupPending = not send(m.peer, group_state(m))
end

local function invite_text(m)
    local g = m.invited and m.invited.group
    local leader = g and g.members[1]
    return leader and ("I " .. leader.alias .. " " .. leader.name) or "I 0"
end

local function send_invite(m, send)
    m.invitePending = not send(m.peer, invite_text(m))
end

local function update_group(g, immediate)
    for _, m in ipairs(g.members) do
        if immediate then send_group(m, sf.send_to) else m.groupPending = true end
    end
end

-- The group's setlist: "L <running> <wait> <repeat> <next>", then "<key> <owner> <token> <ms> <title>"
-- per queued song. <running> is 1 while the set moves on by itself, <wait> the ms until the staged
-- score starts by itself (0: not counting down), <repeat> 1 when a song that plays to its end goes
-- back to the end of the list, <next> the title already uploaded to follow the current song, or
-- "-". A song the server kept for REPEAT has token 0.
local function set_text(g)
    local wait = g.autoAt and math.max(1, g.autoAt - now()) or 0
    local rows = {"L " .. (g.running and 1 or 0) .. " " .. wait .. " " .. (g.loop and 1 or 0) .. " " ..
        (g.next and g.next.title or "-")}
    for _, e in ipairs(g.setlist) do
        rows[#rows+1] = table.concat({e.key, e.owner.alias, e.token, e.ms, e.title}, " ")
    end
    return table.concat(rows, "\n")
end

local function update_set(g, immediate)
    for _, m in ipairs(g.members) do
        if immediate then m.setPending = not sf.send_to(m.peer, set_text(g)) else m.setPending = true end
    end
end

-- The half-second steps of the score in which a note on one of 'mask's channels sounds.
local function sounding(p, mask, from, to)
    local beats = p.beats
    if not beats or not mask or mask == 0 then return false end
    for b = math.max(0, from) // beatMs + 1, math.max(0, to) // beatMs + 1 do
        if (beats[b] or 0) & mask ~= 0 then return true end
    end
    return false
end

-- A score the set moved on to: members' chosen parts it lacks are dropped (none left: Automatic).
local function fit_parts(g, p)
    for _, member in ipairs(g.members) do
        if member.parts ~= 0 then member.parts = member.parts & p.mask end
    end
end

-- The group's current score has gone. The staged next song takes its place and, while the set
-- runs, starts by itself after the changeover; a song that did not finish halts the set.
local function promote(g, completed)
    local clock = now()
    g.autoAt = nil
    if completed then g.endedAt = clock else g.running = false end
    local n = g.next
    if n then
        g.next, g.score, n.staged, n.activity = nil, n, nil, clock
        if n.owner.staging == n then n.owner.staging, n.owner.own = nil, n end
        if n.ready then
            fit_parts(g, n)
            if g.running then g.autoAt = clock + changeoverMs end
        end
    elseif #g.setlist == 0 and not g.awaiting then
        g.running = false
    end
end

-- While the set runs, ask the owner of the first queued song to upload it: as the current song
-- once there is none, or staged behind a whole current score. One request at a time.
local function request_next(g)
    if not g.running or g.awaiting or #g.setlist == 0 or #active >= 3 then return false end
    if g.next or (g.score and not g.score.ready) then return false end
    local e = table.remove(g.setlist, 1)
    if e.score then
        -- a song the server kept for REPEAT is already whole: no upload
        local k = e.score
        if g.score then
            g.next, k.staged = k, true
        else
            g.score, k.activity = k, now()
            fit_parts(g, k)
            g.autoAt = math.max(now(), (g.endedAt or 0) + changeoverMs)
            update_group(g)
        end
        update_set(g)
        return true
    end
    g.awaiting = {entry=e, deadline=now()+cueWaitMs}
    sf.send_to(e.owner.peer, "U " .. e.token)
    update_set(g)
    return true
end

-- The player's own hold state for the Learned instruments rows: "H <held> <playing> <shown>", the
-- instrument held away from a performance, the instrument performing, and whether the performer's
-- model shows (1), was put away (0) or has none to show (-).
local function send_hold(m, send)
    local vis = m.visual
    local shown = "-"
    if vis then shown = vis.prop and "1" or (m.hidden[vis.id] and "0" or "-") end
    return (send or sf.send_to)(m.peer, "H " .. (m.held and m.held.id or "-") .. " " ..
        (vis and vis.id or "-") .. " " .. shown)
end

-- Put a held instrument away: its emote ends and its model goes.
local function drop_hold(m)
    local h = m.held
    if not h then return end
    m.held = nil
    if h.anim then sf.anim_stop(m.peer) end
    if h.prop then sf.prop_hide(m.peer) end
    send_hold(m)
end

-- A performance's look ends. An instrument held before the performance stays held: its emote and
-- model simply carry on. With 'linger' (the song ended) a shown model stays out with its emote for
-- lingerMs, until the next performance or PUT AWAY. With 'away' (STOP, or the player left the
-- playing emote) everything is put away, a held instrument too.
local function clear_visual(m, linger, away)
    local vis = m.visual
    if not vis then return end
    m.visual = nil
    if vis.notes then sf.fx_clear(vis.notes) end
    if vis.tag then sf.tag_clear(vis.actor) end
    if not away and (vis.held or (linger and vis.prop)) then
        m.held = {id=vis.id, anim=vis.anim, prop=vis.prop, untilTime=not vis.held and now()+lingerMs or nil}
        -- the music has stopped: stand still on the pose the emote is in (released by the next
        -- emote, PUT AWAY or leaving the emote; a server older than anim_freeze keeps it playing)
        if vis.anim and type(sf.anim_freeze) == "function" then sf.anim_freeze(m.peer, true) end
    else
        if vis.anim then sf.anim_stop(m.peer) end
        if vis.prop then sf.prop_hide(m.peer) end
    end
    send_hold(m)
end

local function unpark(p)
    for i, kept in ipairs(parked) do
        if kept == p then table.remove(parked, i); return end
    end
end

-- A whole group song that played: a fresh copy of it, ready to PERFORM again with no upload.
local function keep(p)
    local k = {owner=p.owner, origin=p.origin, group=p.group, title=p.title, instrument=p.instrument,
        name=p.name, ms=p.ms, promised=p.promised, notes=p.notes, mask=p.mask, received=p.received,
        bytes=p.bytes, parts=p.parts, programs=p.programs, chunks=p.chunks, starts=p.starts,
        beats=p.beats, pos=0, cover=p.ms, last=p.last, activity=now(), ready=true, kept=true, id=0,
        play=p.play}
    parked[#parked+1] = k
    return k
end

-- A ready group score nobody started for five minutes gives up its relay slot but stays loaded.
local function park(p)
    for i, playing in ipairs(active) do
        if playing == p then table.remove(active, i); break end
    end
    if p.owner.own == p then p.owner.own = nil end
    p.kept, p.id = true, 0
    parked[#parked+1] = p
    update_group(p.group)
end

-- 'discard': the song goes for good. Otherwise a group's current song that played stays loaded
-- (or, played to its end with REPEAT on, goes back to the end of the setlist) unless another
-- song follows it.
local function retire(p, discard)
    if not p or p.finished then return end
    for i, playing in ipairs(active) do
        if playing == p then table.remove(active, i); break end
    end
    if p.kept then unpark(p) end
    local g = p.group
    local kept = g and not discard and not p.kept and p.started and p.ready and g.score == p and keep(p)
    stored = stored - p.bytes + (kept and kept.bytes or 0)
    p.chunks, p.starts, p.beats, p.finished = nil, nil, nil, true
    local owner = p.owner
    if owner.own == p then owner.own = nil end
    if owner.staging == p then owner.staging = nil end
    if not p.kept and peers[owner.peer] and not owner.heard[p] then owner.heard[p] = {} end
    if g then
        if g.score == p then
            g.score = nil
            if kept and p.completed and g.loop and #g.setlist < setMax and g.members[1] then
                nextkey = nextkey % 9999 + 1
                local holder = kept.owner.group == g and kept.owner or g.members[1]
                g.setlist[#g.setlist+1] = {key=nextkey, owner=holder, token=0, ms=kept.ms, title=kept.title, score=kept}
                kept = nil
            end
            promote(g, p.completed)
            if kept then
                if g.score or #g.setlist > 0 or g.awaiting or not g.members[1] then retire(kept, true)
                else g.score = kept end
            end
        elseif g.next == p then
            g.next = nil
        end
        update_group(g)
        update_set(g)
    end
end

-- Memory for an upload: the oldest kept song goes, with its setlist place.
local function evict(k)
    local g = k.group
    if g then
        for i, e in ipairs(g.setlist) do
            if e.score == k then table.remove(g.setlist, i); break end
        end
    end
    retire(k, true)
end

-- A member stops playing a song already under way: their parts go quiet for every listener and
-- the song plays on without them.
local function drop_parts(m, p)
    if not p or not p.started or p.finished or not p.voiced[m] then return end
    p.voiced[m], p.played[m] = nil, nil
    local routes = {}
    for channel = 1, 16 do
        local layer, ids, seen = p.assign[channel], {}, {}
        for _, player in ipairs(layer and layer.players or {}) do
            local id = p.voiced[player]
            if id and not seen[id] then ids[#ids+1], seen[id] = id, true end
        end
        routes[channel] = #ids > 0 and table.concat(ids, "+") or "-"
    end
    p.routes, p.routeRev = "@" .. table.concat(routes, ","), p.routeRev + 1
end

local function group_fits(roster, joining)
    local count = #roster + (joining and 1 or 0)
    if count < 2 then return true end
    if count > ensembleMax then return false end
    local lowest, highest = joining and joining.rank or 3, joining and joining.rank or 0
    for _, m in ipairs(roster) do
        lowest, highest = math.min(lowest, m.rank), math.max(highest, m.rank)
    end
    return lowest >= 1 and (highest == 3 or (count == 2 and highest >= 2))
end

local function exit_group(m)
    local g = m.group
    if not g then return end
    retire(m.staging)
    -- The leader leaving ends the song for everyone; anyone else drops out of it. A song this
    -- member was still uploading goes with them; one loaded and waiting stays loaded.
    local leader = g.members[1] == m
    local p = g.score
    if p and ((leader and p.started) or (p.owner == m and not p.ready)) then retire(p)
    elseif p and p.started then drop_parts(m, p) end
    if m.own == g.score then m.own = nil end
    clear_visual(m)
    -- the songs this member queued go with them
    for i = #g.setlist, 1, -1 do
        if g.setlist[i].owner == m then retire(table.remove(g.setlist, i).score, true) end
    end
    if g.awaiting and g.awaiting.entry.owner == m then g.awaiting = nil end
    for i, player in ipairs(g.members) do
        if player == m then table.remove(g.members, i); break end
    end
    m.group, m.instrument, m.parts, m.setPending, m.out = nil, nil, nil, nil, nil
    m.groupPending = true
    if g.score and not g.score.finished and g.score.owner == m and g.members[1] then g.score.owner = g.members[1] end
    -- the last member gone is a disband too: a loaded song must not outlive its group in `active`
    local disband = #g.members == 0 or not group_fits(g.members)
    if leader or disband then
        for _, invitee in ipairs(members) do
            if invitee.invited and invitee.invited.group == g then
                invitee.invited, invitee.invitePending = nil, true
            end
        end
    end
    if disband then
        retire(g.next, true)
        retire(g.score, true)
        for _, e in ipairs(g.setlist) do retire(e.score, true) end
        for _, player in ipairs(g.members) do
            player.group, player.instrument, player.parts, player.setPending, player.out = nil, nil, nil, nil, nil
            player.groupPending = true
        end
        g.members, g.setlist, g.awaiting, g.running = {}, {}, nil, false
    end
    update_group(g)
    update_set(g)
end

local function refresh(m, defer, info, actor, character, rank)
    if character == nil then info, actor, character, rank = live_profile(m) end
    local changed = read_identity(m, info, actor, character, rank)
    if changed then
        if m.invited then m.invited, m.invitePending = nil, true end
        exit_group(m)
    elseif m.group and (not knows(m, m.instrument) or not group_fits(m.group.members)) then
        exit_group(m)
    elseif m.group then
        update_group(m.group)
    end
    if changed then retire(m.staging) end
    if m.own and (changed or m.rank == 0 or (not m.own.group and not knows(m, m.own.instrument))) then
        retire(m.own)
        clear_visual(m)
    end
    if m.held and (changed or not knows(m, m.held.id)) then drop_hold(m) end
    if changed then m.hidden = {} end
    if defer then
        m.accessPending, m.groupPending = true, true
    else
        send_access(m, sf.send_to)
        send_group(m, sf.send_to)
        if m.invitePending then send_invite(m, sf.send_to) end
    end
end

-- Game identity and ability changes are queued, so a message can arrive before its update.
local function current(m, defer)
    local info, actor, character, rank = live_profile(m)
    if character ~= m.character or actor ~= m.actor or rank ~= m.rank then
        refresh(m, defer, info, actor, character, rank)
        return false
    end
    m.director = info and info.director or false
    return true
end

local function learn(m, id)
    if m.character == 0 then return refuse(m, "login") end
    if m.rank == 0 then return refuse(m, "skill") end
    if not instrument(id) then return refuse(m, "invalid") end
    local learned, version = load_learned(m)
    if type(version) ~= "number" then return refuse(m, version == "rate" and "rate" or "unavailable") end
    for _, existing in ipairs(learned) do
        if id == existing then
            m.learned = learned
            return send_access(m, sf.send_to)
        end
    end
    if #learned >= limits[m.rank+1] then return refuse(m, "slots") end
    learned[#learned+1] = id
    local saved, why = sf.data.put("character", learnedKey, learned, {who=m.peer,version=version})
    if not saved then
        if why == "stale" then m.learned = load_learned(m); send_access(m, sf.send_to) end
        return refuse(m, why == "rate" and "rate" or "unavailable")
    end
    m.learned = learned
    send_access(m, sf.send_to)
end

local function found(m, id)
    if m.group or m.own then return refuse(m, "busy") end
    if m.rank == 0 then return refuse(m, "skill") end
    if not knows(m, id) then return refuse(m, "instrument") end
    m.group, m.instrument, m.parts = {members={m}, setlist={}}, id, 0
    if m.invited then m.invited = nil; send_invite(m, sf.send_to) end
    send_group(m, sf.send_to)
end

local function nearby(a, b)
    if not a.actor or not b.actor then return false end
    if not range then configure() end
    local distance = sf.actor_dist(a.actor, b.actor)
    return distance and distance <= range
end

local function candidates(m)
    local rows = {"D"}
    if m.group and m.group.members[1] == m and (not m.group.score or not m.group.score.started) then
        if not range then configure() end
        for _, hit in ipairs(sf.near(m.peer, range) or {}) do
            local target = peers[hit.peer]
            if target and not target.group and not target.own and knows(target, target.learned[1])
                and group_fits(m.group.members, target) then
                rows[#rows+1] = table.concat({target.alias, target.rank, target.name}, " ")
            end
        end
    end
    sf.send_to(m.peer, table.concat(rows, "\n"))
end

local function invite(m, alias)
    local g, target = m.group, aliases[alias]
    if not g or g.members[1] ~= m or not target or target.group then return refuse(m, "group") end
    if (g.score and g.score.started) or target.own then return refuse(m, "busy") end
    if not knows(target, target.learned[1]) or not group_fits(g.members, target) then return refuse(m, "skill") end
    if not nearby(m, target) then return refuse(m, "near") end
    local clock = now()
    if (m.nextInvite or 0) > clock then return refuse(m, "rate") end
    if target.invited and target.invited.untilTime > clock then return refuse(m, "busy") end
    m.nextInvite = clock + 1000
    target.invited = {group=g, untilTime=clock+30000}
    send_invite(target, sf.send_to)
    if target.actor then sf.tell(target.actor, m.name .. " invited you to play. Open Instruments to respond.") end
end

local function join(m, alias)
    local pending = m.invited
    if alias == 0 then
        m.invited = nil
        return send_invite(m, sf.send_to)
    end
    local g = pending and pending.group
    local leader = g and g.members[1]
    if not leader or leader.alias ~= alias or now() >= pending.untilTime then return refuse(m, "invite") end
    if (g.score and g.score.started) or m.own or m.group then return refuse(m, "busy") end
    if not group_fits(g.members, m) or not knows(m, m.learned[1]) then return refuse(m, "skill") end
    if not nearby(leader, m) then return refuse(m, "near") end
    m.group, m.instrument, m.parts, m.invited = g, m.learned[1], 0, nil
    g.members[#g.members+1] = m
    send_invite(m, sf.send_to)
    update_group(g, true)
    -- the newcomer has no setlist yet: send it now, or the tick does
    m.setPending = not sf.send_to(m.peer, set_text(g))
end

-- parts: a channel mask, 0 for automatic. 'target' is another member whose parts the leader deals
-- out. Parts may change during a song: they apply from the next start. An instrument may not.
local function change_part(m, id, parts, target)
    local g = m.group
    target = target or m
    if not g or target.group ~= g or (target ~= m and g.members[1] ~= m) then return refuse(m, "group") end
    if id and g.score and g.score.started then return refuse(m, "busy") end
    if id and not knows(m, id) then return refuse(m, "instrument") end
    if parts and parts ~= 0 and g.score and g.score.ready and (g.score.mask & parts) ~= parts then
        return refuse(m, "part")
    end
    target.parts, m.instrument = parts or target.parts, id or m.instrument
    update_group(g, true)
end

-- "A <token> <ms> <title>": a member adds a song they have read to the group's setlist. The score
-- stays on their client under <token> until request_next asks for it.
local function cue(m, arg)
    local g = m.group
    if not g then return refuse(m, "group") end
    if not minutes then configure() end
    local f = sf.split(arg, " ", 3)
    local token, ms, title = C.uint(f[1], 999), C.uint(f[2], 9999999), f[3]
    if #f ~= 3 or not token or token == 0 or not ms or ms == 0 or #title > 48 or title == ""
        or title ~= sf.clean(title, 48) then return refuse(m, "invalid") end
    if ms > minutes * 60000 then return refuse(m, "too_long") end
    local mine = 0
    for _, e in ipairs(g.setlist) do
        if e.owner == m then
            mine = mine + 1
            if e.token == token then return refuse(m, "invalid") end
        end
    end
    if #g.setlist >= setMax or mine >= setPerMember then return refuse(m, "setlist_full") end
    nextkey = nextkey % 9999 + 1
    g.setlist[#g.setlist+1] = {key=nextkey, owner=m, token=token, ms=ms, title=title}
    if not request_next(g) then update_set(g, true) end
end

-- "B <key> <u|d|r>": the leader moves a queued song up or down or removes it; its owner may also
-- remove it.
local function edit_set(m, arg)
    local g = m.group
    local f = sf.split(arg, " ", 3)
    local key = C.uint(f[1], 9999)
    if not g or #f ~= 2 or not key then return refuse(m, "invalid") end
    local at
    for i, e in ipairs(g.setlist) do if e.key == key then at = i end end
    if not at then return refuse(m, "setlist") end
    local leader, op = g.members[1] == m, f[2]
    if op == "r" and (leader or g.setlist[at].owner == m) then
        retire(table.remove(g.setlist, at).score, true)
    elseif leader and op == "u" and at > 1 then
        g.setlist[at], g.setlist[at-1] = g.setlist[at-1], g.setlist[at]
    elseif leader and op == "d" and at < #g.setlist then
        g.setlist[at], g.setlist[at+1] = g.setlist[at+1], g.setlist[at]
    elseif op == "u" or op == "d" or op == "r" then
        return refuse(m, leader and "setlist" or "leader")
    else
        return refuse(m, "invalid")
    end
    update_set(g, true)
end

local function appearance_key(id)
    return "appearance." .. id
end

-- Older character appearance records store the emote token verbatim.
local former_emotes = {boporgan="boborgan", oboebop="bopwoodwind", woodwindbop="bopwoodwind", slitherhornplay="bopslitherhorn",
    fluteplay="bopflute", guitarbop="bopguitar", bagpipebop="bopbagpipe"}
local function emote_name(name)
    if type(name) ~= "string" or #name < 1 or #name > 48 then return nil end
    for i = 1, #name do
        local b = name:byte(i)
        local letter = (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
        if not letter and (i == 1 or (b ~= 95 and (b < 48 or b > 57))) then return nil end
    end
    return former_emotes[name:lower()] or name
end

local function load_appearance(m, id)
    local record, version = sf.data.get("character", appearance_key(id), {who=m.peer})
    if not record and version == "none" then return {}, 0 end
    if type(record) ~= "table" then return {}, nil end
    record.emote = emote_name(record.emote)
    if type(record.model) ~= "string" or type(record.placement) ~= "string" then
        record.model, record.placement = nil, nil
    end
    if record.bare ~= true then record.bare = nil end
    return record, version
end

local function send_appearance(m, id, record)
    local extra = record.model and ("\n" .. record.model .. "|" .. record.placement) or (record.bare and "\n-" or "")
    sf.send_to(m.peer, "Y " .. id .. " " .. (record.emote or "-") .. extra)
end

local function appearance(m, command, arg)
    local id, value
    if command == "M" then
        local fields = sf.split(arg, " ", 2)
        id, value = fields[1], fields[2]
        if value ~= "-" then
            value = emote_name(value)
            if not value then return refuse(m, "appearance") end
        end
    elseif command == "O" then
        local lines = sf.split(arg, "\n", 2)
        id, value = lines[1], lines[2]
    else
        id = arg
    end
    if not knows(m, id) then return refuse(m, "instrument") end
    local record, version = load_appearance(m, id)
    if command == "Y" then return send_appearance(m, id, record) end
    if not version then return refuse(m, "unavailable") end
    if command == "M" then
        record.emote = value ~= "-" and value or nil
    elseif value == "-" then
        record.model, record.placement, record.bare = nil, nil, true
    elseif value then
        local fields = sf.split(value, "|", 2)
        local model, placement = fields[1], fields[2]
        if not placement or not sf.prop_valid or not sf.prop_valid(model, placement) then
            return refuse(m, "appearance")
        end
        record.model, record.placement, record.bare = model, placement, nil
    else
        record.model, record.placement, record.bare = nil, nil, nil
    end
    local saved, why = sf.data.put("character", appearance_key(id), record, {who=m.peer,version=version})
    if not saved then return refuse(m, why == "rate" and "rate" or "unavailable") end
    send_appearance(m, id, record)
end

-- The character's emote, else the instrument's, played without its seated drop when the shown
-- model brings the chair.
local function playing_emote(id, record)
    return C.seated_emote(record.emote or C.emotes[id] or "hold2", (C.prop(id, record)))
end

-- Hold the instrument's playing emote while the player places its attachment ("P <id>"), and
-- end it when the editor closes ("P -"). A performance's own emote is never touched. A held
-- instrument is put away first, so its model never doubles the editor's preview.
local function pose(m, arg)
    if arg == "-" then
        if m.posing and not m.visual then sf.anim_stop(m.peer) end
        m.posing = nil
        return
    end
    if not knows(m, arg) then return refuse(m, "instrument") end
    if m.visual or m.posing == arg then return end
    drop_hold(m)
    local record = load_appearance(m, arg)
    if sf.anim_play(m.peer, playing_emote(arg, record)) then m.posing = arg end
end

-- "D <id>": the Learned instruments row toggle. Away from a performance it takes the instrument out
-- (its playing emote and model, no music) or puts it away. During a performance of that instrument
-- it hides or shows the performer's model while the music and emote go on, for playing an
-- instrument the map already has; a hidden model stays hidden in later performances of that
-- instrument until the player holds it again.
local function toggle_hold(m, id)
    if not knows(m, id) then return refuse(m, "instrument") end
    local vis = m.visual
    if vis then
        if vis.id ~= id then return send_hold(m) end
        if vis.prop then
            sf.prop_hide(m.peer)
            vis.prop, m.hidden[id] = nil, true
        else
            m.hidden[id] = nil
            local model, placement = C.prop(id, load_appearance(m, id))
            if model and sf.prop_show then vis.prop = sf.prop_show(m.peer, model, placement) end
        end
        return send_hold(m)
    end
    if m.held and m.held.id == id then return drop_hold(m) end
    if m.held then
        -- another instrument: its model goes, the new emote replaces its emote
        if m.held.prop then sf.prop_hide(m.peer) end
        m.held = nil
    end
    m.hidden[id], m.posing = nil, nil
    local record = load_appearance(m, id)
    local h = {id=id}
    h.anim = sf.anim_play(m.peer, playing_emote(id, record))
    -- no music: the tick stands them still on the playing pose once it has settled in
    if h.anim then h.freezeAt = now() + 1000 end
    local model, placement = C.prop(id, record)
    if model and sf.prop_show then h.prop = sf.prop_show(m.peer, model, placement) end
    m.held = h
    send_hold(m)
end

local function show_visual(m, perf)
    local p = m.group and m.group.score or m.own
    if not p or p.id ~= perf or not p.anchor or p.finished or not m.actor then return end
    local id = p.group and p.voiced[m] or (not p.group and p.instrument)
    if not id or (m.visual and m.visual.p == p) then return end
    clear_visual(m)
    m.posing = nil
    -- A held instrument: the same one is carried through the performance and held again after it;
    -- any other is put away. One still out after the last song is carried through too, but lingers
    -- after this song rather than staying held.
    local carried = m.held and m.held.id == id
    local held = carried and not m.held.untilTime
    if carried then
        if m.held.prop then sf.prop_hide(m.peer) end
        m.held = nil
    else
        drop_hold(m)
    end
    local record = load_appearance(m, id)
    local vis = {p=p, actor=m.actor, id=id, held=held, mask=p.group and p.played[m] or p.play}
    m.visual = vis
    -- Music notes drift up off the performer while their part sounds (the tick turns them off in
    -- a rest and on again); a server without the notes effect marks them with the overhead badge.
    local why
    vis.notes, why = sf.fx_attach(m.actor, "at=chest efx=notes")
    vis.fx = vis.notes and true or why ~= "unknown"
    if not vis.fx then
        vis.tag = sf.tag_put(m.actor, "", "art=performing icon=star size=normal")
        if not vis.tag then vis.tag = sf.tag_put(m.actor, "", "icon=star size=normal") end
    end
    vis.anim = sf.anim_play(m.peer, playing_emote(id, record))
    local model, placement = C.prop(id, record)
    if model and sf.prop_show and not m.hidden[id] then
        vis.prop = sf.prop_show(m.peer, model, placement)
    end
    send_hold(m)
end

local function performance_id()
    for i = 1, 99 do
        nextid = nextid % 99 + 1
        local used = false
        for _, p in ipairs(active) do if p.id == nextid then used = true end end
        for _, m in ipairs(members) do
            for p in pairs(m.heard) do if p.id == nextid then used = true end end
        end
        if not used then return nextid end
    end
end

local function offer(m, msg)
    if m.rank == 0 then return refuse(m, "skill") end
    local g = m.group
    -- The setlist song this member was asked for: the current score when there is none, otherwise
    -- staged behind the whole current score (in m.staging, as m.own may hold the current one).
    local cue = g and g.awaiting and g.awaiting.entry.owner == m
    local staged = cue and g.score ~= nil
    -- A loaded group song nobody is playing or counting down to is replaced by a new pick.
    local replace
    if staged then
        if g.next or not g.score.ready or m.staging then return refuse(m, "busy") end
    elseif g and g.score then
        replace = g.score
        if (m.own and m.own ~= replace) or replace.started or not replace.ready or g.autoAt or g.next then
            return refuse(m, "busy")
        end
    elseif m.own then
        return refuse(m, "busy")
    end
    if #active - ((replace and not replace.kept) and 1 or 0) >= 3 then return refuse(m, "busy") end
    if not minutes then configure() end
    local f = sf.split(msg, " ", 6)
    local ms, notes, chunks = C.uint(f[2], 9999999), C.uint(f[3], 9999999), C.uint(f[4], C.CHUNKS_MAX)
    -- "<instrument>" plays the whole score; "<instrument>:<channel>,<channel>" chosen channels of a solo.
    local choice = sf.split(f[5] or "", ":", 3)
    local id, parts = choice[1], #choice == 2 and C.channels(choice[2]) or 0
    if #f ~= 6 or #choice > 2 or (#choice == 2 and (parts == 0 or g)) or not C.instruments[id]
        or not ms or ms == 0 or not notes or notes == 0 or not chunks or chunks == 0
        or #f[6] > 48 or f[6] == "" or f[6] ~= sf.clean(f[6], 48) then return refuse(m, "invalid") end
    if not knows(m, g and m.instrument or id) then return refuse(m, "instrument") end
    if ms > minutes * 60000 then return refuse(m, "too_long") end
    if notes > C.SONG_NOTES_MAX then return refuse(m, "too_many") end
    if directors == 1 and not m.director then return refuse(m, "denied") end
    local number = performance_id()
    if not number then return refuse(m, "busy") end
    if replace then retire(replace, true) end
    local origin = g and g.members[1] or m
    local p = {id=number, owner=m, origin=origin, group=g, title=f[6], instrument=id,
        name=g and sf.clean(origin.name:sub(1, 38) .. " ensemble", 48) or m.name,
        ms=ms, promised=chunks, notes=notes, mask=0, received=0, bytes=0, parts={}, programs={},
        chunks={}, starts={}, beats={}, pos=0, cover=0, last=0, activity=now(),
        play=parts ~= 0 and parts or 0xFFFF}
    if parts ~= 0 then
        local routes = {}
        for channel = 1, 16 do routes[channel] = parts & (1 << (channel-1)) ~= 0 and id or "-" end
        p.routes = "@" .. table.concat(routes, ",")
    end
    if not sf.send_to(m.peer, "G " .. number) then return end
    active[#active+1] = p
    if cue then g.awaiting = nil end
    if staged then
        m.staging, g.next, p.staged = p, p, true
        update_set(g)
    else
        m.own = p
        if g then g.score = p; update_group(g, true) end
    end
end

local function advance(p, clock)
    if p.anchor then
        p.pos = math.min(p.cover, p.pos + math.max(0, clock-p.anchor))
        p.anchor = clock
    end
end

local function chunk(m, raw)
    local p = m.staging or m.own
    if not p then return refuse(m, "invalid") end
    local rows = {}
    local index, first, last, _, notes, ending = C.check(raw, rows)
    local n = #p.chunks + 1
    if not index or index ~= n-1 or n > p.promised or first < p.last or ending > p.ms
        or p.received+notes > p.notes or (n == p.promised and p.received+notes ~= p.notes) then
        retire(p)
        return refuse(m, "invalid")
    end
    while stored + #raw > 2*1024*1024 and parked[1] do evict(parked[1]) end
    if stored + #raw > 2*1024*1024 then
        retire(p)
        return refuse(m, "rate")
    end
    local clock = now()
    advance(p, clock)
    p.activity, p.received, p.last = clock, p.received+notes, last
    p.chunks[n], p.starts[n] = raw, first
    p.bytes, stored = p.bytes+#raw, stored+#raw
    p.ready = n == p.promised
    -- Future chunks may still contain onsets under a held note.
    p.cover = p.ready and p.ms or last
    -- The half seconds each channel sounds in, for the music notes (a long note counts 1.5 s).
    local beats = p.beats
    for _, row in ipairs(rows) do
        if row[4] then
            local channel = 1 << row[2]
            for b = row[1] // beatMs + 1, (row[1] + math.min(row[5], 1500)) // beatMs + 1 do
                beats[b] = (beats[b] or 0) | channel
            end
        end
    end
    if p.group then
        for _, row in ipairs(rows) do
            local channel = row[2]+1
            if row[4] then
                p.mask = p.mask | (1 << row[2])
                local summary = p.parts[channel]
                if not summary then
                    summary = {program=p.programs[channel] or 0, notes=0}
                    p.parts[channel] = summary
                end
                summary.notes = summary.notes+1
            else
                p.programs[channel] = row[3]
            end
        end
        local g = p.group
        if p.ready and g.score == p then
            -- A setlist song that arrived after the one before it ended starts once it is whole,
            -- no sooner than the changeover after that song.
            if g.running and not p.started then
                fit_parts(g, p)
                g.autoAt = math.max(now(), (g.endedAt or 0) + changeoverMs)
                update_set(g, true)
            end
            update_group(g, true)
        end
    end
end

-- Start the staged score. 'starter' is whoever started the set when a member's client starts the
-- next song by itself (the director rule is theirs). True once started.
local function start_group(m, starter)
    local g = m.group
    local p = g and g.score
    if not p or not p.ready then return refuse(m, "score") end
    if p.started then return refuse(m, "busy") end
    if #g.members < 2 or not group_fits(g.members) then return refuse(m, "group") end
    if directors == 1 and not (starter or m).director then return refuse(m, "denied") end
    -- a kept song takes a relay slot and a number again
    local number = p.kept and #active < 3 and performance_id()
    if p.kept and not number then return refuse(m, "busy") end
    local playing = 0
    for _, player in ipairs(g.members) do if not player.out then playing = playing + 1 end end
    if playing == 0 then return refuse(m, "group") end
    local assigned, auto, voiced, played = {}, {}, {}, {}
    local function assign(channel, player)
        local layer = assigned[channel]
        if not layer then
            layer = {instruments={}, seen={}, players={}}
            assigned[channel] = layer
        end
        layer.players[#layer.players+1] = player
        local id = player.instrument
        if not layer.seen[id] then
            layer.instruments[#layer.instruments+1] = id
            layer.seen[id] = true
        end
        voiced[player] = id
        played[player] = (played[player] or 0) | (1 << (channel-1))
    end
    -- the leader now is the one the others play near, and names the ensemble
    local origin = g.members[1]
    for _, player in ipairs(g.members) do
        if player ~= m then
            local info = sf.player_info(player.peer)
            local rank = player.actor and sf.ability_level(player.actor, skill)
            if not info or info.character ~= player.character or rank ~= player.rank then
                return refuse(m, "group")
            end
        end
        if player.out then
            -- sitting out the set
        elseif not knows(player, player.instrument) then return refuse(m, "instrument")
        elseif player ~= origin and not nearby(origin, player) then return refuse(m, "near")
        elseif player.parts == 0 then
            auto[#auto+1] = player
        elseif (p.mask & player.parts) ~= player.parts then
            return refuse(m, "part")
        else
            for channel = 1, 16 do
                if player.parts & (1 << (channel-1)) ~= 0 then assign(channel, player) end
            end
        end
    end
    -- Automatic drummers take channel 10 and automatic melodic players the pitched channels.
    -- Channel 10 falls to a melodic player only without a drummer; it then sounds as the kit.
    local kit, pitched = (p.mask & (1 << 9)) ~= 0, {}
    for channel = 1, 16 do
        if channel ~= 10 and (p.mask & (1 << (channel-1))) ~= 0 then pitched[#pitched+1] = channel end
    end
    local drummers, players = {}, {}
    for _, player in ipairs(auto) do
        if kit and C.drums[player.instrument] then drummers[#drummers+1] = player
        else players[#players+1] = player end
    end
    for _, player in ipairs(drummers) do assign(10, player) end
    local pool, load, open = players, {}, {}
    for _, channel in ipairs(pitched) do
        if not assigned[channel] then open[#open+1] = channel end
    end
    local function suits(player, channel)
        local part = p.parts[channel]
        return channel ~= 10 and player.instrument == C.natural(part and part.program or 0)
    end
    local function take(channel, player)
        assign(channel, player)
        load[player] = (load[player] or 0) + 1
    end
    -- Each automatic player first gets a part of their own, one that suits their instrument's
    -- MIDI program where possible.
    for pass = 1, 2 do
        for _, player in ipairs(pool) do
            if not load[player] then
                for i, channel in ipairs(open) do
                    if pass == 2 or suits(player, channel) then
                        take(channel, player)
                        table.remove(open, i)
                        break
                    end
                end
            end
        end
    end
    -- Remaining parts go to a player they suit, otherwise to the one with the fewest parts.
    local function cover(channel)
        local best, bestScore
        for order, player in ipairs(pool) do
            local score = (suits(player, channel) and 0 or 1000) + (load[player] or 0)*20 + order
            if not best or score < bestScore then best, bestScore = player, score end
        end
        take(channel, best)
    end
    if #pool > 0 then
        for _, channel in ipairs(open) do cover(channel) end
        if kit and not assigned[10] then cover(10) end
    end
    -- If the file has fewer unmatched channels than automatic players, share the existing parts.
    local shared = #pitched > 0 and pitched or {10}
    for i, player in ipairs(players) do
        if not voiced[player] then assign(shared[(i-1) % #shared+1], player) end
    end
    local routes = {}
    for channel = 1, 16 do
        local layer = assigned[channel]
        routes[channel] = layer and table.concat(layer.instruments, "+") or "-"
    end
    p.voiced, p.played, p.routes, p.started = voiced, played, "@" .. table.concat(routes, ","), true
    p.assign, p.routeRev = assigned, 0
    p.origin, p.name = origin, sf.clean(origin.name:sub(1, 38) .. " ensemble", 48)
    if p.kept then
        unpark(p)
        p.kept, p.id, p.activity = nil, number, now()
        if p.owner.group ~= g then p.owner = origin end
        active[#active+1] = p
    end
    g.autoAt = nil
    return true
end

-- "U": PERFORM. Starts the staged score, or with none the setlist from its first song. Either way
-- the set then moves on by itself while songs are queued.
local function start_set(m)
    local g = m.group
    if not g then return refuse(m, "group") end
    if g.score and g.score.started then
        -- REJOIN: a member sitting out plays again from the next song
        if not m.out then return refuse(m, "busy") end
        m.out = nil
        return update_group(g, true)
    end
    -- a PERFORM is a fresh start: everyone sitting out the last set plays again
    for _, member in ipairs(g.members) do member.out = nil end
    if g.score then
        if start_group(m) then
            g.running, g.starter = true, m
            request_next(g)
            update_set(g)
        end
        return
    end
    if #g.setlist == 0 and not g.awaiting then return refuse(m, "score") end
    if #g.members < 2 or not group_fits(g.members) then return refuse(m, "group") end
    if directors == 1 and not m.director then return refuse(m, "denied") end
    g.running, g.starter = true, m
    if not request_next(g) then update_set(g, true) end
end

-- "U A": a member's client saw the changeover end. The first one starts the song; the rest find it
-- started and are ignored. A song that cannot start halts the set.
local function auto_start(m)
    local g = m.group
    local p = g and g.score
    if not p or p.started or not p.ready or not g.running or not g.autoAt or now() + 500 < g.autoAt then return end
    local starter = g.starter and g.starter.group == g and g.starter or g.members[1]
    if start_group(m, starter) then
        request_next(g)
    else
        g.running, g.autoAt = false, nil
    end
    update_set(g)
end

local function join_at(p, pos)
    local a, b = 1, #p.starts
    while a < b do
        local mid = (a+b+1)//2
        if p.starts[mid] <= pos then a = mid else b = mid-1 end
    end
    local t = p.starts[a]
    local left, right = 1, a
    while left < right do
        local mid = (left+right)//2
        if p.starts[mid] < t then left = mid+1 else right = mid end
    end
    return left
end

local function participates(m, p)
    return p.owner == m or (p.group ~= nil and p.group == m.group)
end

local function want(m, p, distance)
    if not m then return end
    local slot = {p=p, d=distance}
    local function before(other)
        if not other or distance ~= other.d then return not other or distance < other.d end
        local own, otherOwn = participates(m, p), participates(m, other.p)
        if own ~= otherOwn then return own end
        return p.id < other.p.id
    end
    if before(m.first) then m.second, m.first = m.first, slot
    elseif before(m.second) then m.second = slot end
end

local function tick()
    if not range then configure() end
    local clock = now()
    for _, m in ipairs(members) do m.first, m.second, m.sent = nil, nil, 0 end
    -- Reserve calls for config and the clock, then count queries and sends against the budget.
    local budget = 60
    for i = #active, 1, -1 do
        local p = active[i]
        local check = p.owner
        if p.group then
            p.check = (p.check or 0) % #p.group.members+1
            check = p.group.members[p.check]
        end
        budget = budget - 3
        if not current(check, true) then budget = budget - 3 end
        if not p.finished then
            advance(p, clock)
            if not p.ready and clock-p.activity > 15000 then
                refuse(p.owner, "rate")
                budget = budget - 1
                retire(p)
            elseif p.group and p.ready and not p.started and not p.staged and clock-p.activity > 300000 then
                if p.group.score == p then park(p) else retire(p, true) end
            elseif p.pos >= p.ms then
                -- Played to its end: the set moves on, and a soloist's client cues its next song.
                p.completed = true
                if not p.group then p.owner.finishedSend = p.id end
                retire(p)
            elseif p.anchor or (p.group and p.started) or (not p.group and p.cover >= math.min(8000,p.ms)) then
                if not p.anchor then
                    p.anchor = clock
                    if p.group then update_group(p.group) end
                end
                local distances = {}
                local function hear_near(performer)
                    -- the host raises past 64 counted calls an event: a crowded tick skips listeners
                    if budget <= 0 then return end
                    budget = budget - 1
                    for _, hit in ipairs(sf.near(performer.peer, range) or {}) do
                        local listener = peers[hit.peer]
                        local distance = listener and distances[listener]
                        if listener and (not distance or hit.distance < distance) then
                            distances[listener] = hit.distance
                        end
                    end
                end
                if p.group then
                    for _, m in ipairs(p.group.members) do
                        distances[m] = 0
                        if p.voiced[m] then hear_near(m) end
                    end
                else
                    distances[p.owner] = 0
                    hear_near(p.owner)
                end
                for m, distance in pairs(distances) do want(m, p, distance) end
            end
        end
    end
    if #members == 0 then return end
    rotation = (rotation + math.max(1, #members//4) - 1) % #members + 1
    local ordered = {}
    for k = 1, #members do ordered[k] = members[(rotation+k-2)%#members+1] end
    local function send(peer, msg)
        if budget <= 0 then return false end
        budget = budget-1
        return sf.send_to(peer, msg)
    end
    -- Keep crowded lobbies and simultaneous arrivals from spending the whole score relay budget.
    local setupBudget = #active > 0 and (budget*2)//3 or budget
    local function setup(peer, msg)
        if setupBudget <= 0 then return false end
        setupBudget = setupBudget-1
        return send(peer, msg)
    end
    -- Setlists: an owner who never sent the song they were asked for loses that turn, and a running
    -- set asks for its next song.
    local groups = {}
    for _, m in ipairs(ordered) do
        local g = m.group
        if g and not groups[g] then
            groups[g] = true
            if g.awaiting and clock >= g.awaiting.deadline then
                g.awaiting = nil
                update_set(g)
            end
            if budget > 20 and request_next(g) then budget = budget - 1 end
        end
    end
    local fxCalls = 0
    local targets, reserved = {}, 0
    for _, m in ipairs(ordered) do
        if m.visual and m.visual.p.finished and budget >= 5 then
            clear_visual(m, true)
            budget = budget - 5
        end
        -- A finished song's instrument goes away after lingerMs.
        if m.held and m.held.untilTime and clock >= m.held.untilTime and budget >= 4 then
            drop_hold(m)
            budget = budget - 4
        end
        -- A HOLD (no song) stands still on the playing pose.
        local h = m.held
        if h and h.freezeAt and clock >= h.freezeAt and budget >= 1 then
            h.freezeAt, budget = nil, budget - 1
            if type(sf.anim_freeze) == "function" then sf.anim_freeze(m.peer, true) end
        end
        -- Music notes only while the performer's part sounds: on when a note sounds within the
        -- next second and a quarter, off after a rest from a second back to a second and a half on.
        local vis = m.visual
        local p = vis and vis.p
        if vis and vis.fx and p.anchor and not p.finished and budget >= 8 and fxCalls < 6 then
            if vis.notes and not sounding(p, vis.mask, p.pos - 1000, p.pos + 1500) then
                sf.fx_clear(vis.notes)
                vis.notes, budget = nil, budget - 1
            elseif not vis.notes and sounding(p, vis.mask, p.pos, p.pos + 1250) then
                vis.notes = sf.fx_attach(vis.actor, "at=chest efx=notes") or nil
                fxCalls, budget = fxCalls + 1, budget - 1
            end
        end
        if m.finishedSend and setup(m.peer, "F " .. m.finishedSend) then m.finishedSend = nil end
        if m.setPending then
            if not m.group then m.setPending = nil
            elseif setup(m.peer, set_text(m.group)) then m.setPending = nil end
        end
        if m.invited and (not m.invited.group.members[1] or clock >= m.invited.untilTime) then
            m.invited, m.invitePending = nil, true
        end
        if m.accessPending then send_access(m, setup) end
        if m.groupPending then send_group(m, setup) end
        if m.invitePending then send_invite(m, setup) end
        local count = 0
        for p in pairs(m.heard) do
            if (not m.first or m.first.p ~= p) and (not m.second or m.second.p ~= p)
                and setup(m.peer, "E " .. p.id) then
                m.heard[p] = nil
            else
                count = count+1
            end
        end
        for _, slot in ipairs({m.first, m.second}) do
            local p = slot.p
            local h = m.heard[p]
            local route = p.routes or p.instrument
            if not h and count < 2 and setup(m.peer, "B " .. p.id .. " " .. p.ms .. " " .. route .. " " .. p.name) then
                h = {index=join_at(p,p.pos), routeRev=p.routeRev}
                m.heard[p] = h
                count = count+1
            end
            -- "O <id> <routes>": a member dropped out, so their parts go quiet
            if h and h.routeRev ~= p.routeRev and setup(m.peer, "O " .. p.id .. " " .. p.routes) then
                h.routeRev = p.routeRev
            end
            if h then
                targets[#targets+1] = {m=m, p=p, h=h, gain=(range-slot.d)*100//range}
                if h.synced then reserved=reserved+1 end
            end
        end
    end
    reserved = math.min(reserved, (budget*2)//3)
    for round = 1, 4 do
        for _, t in ipairs(targets) do
            local m, p, h = t.m, t.p, t.h
            local n = h.index
            if budget > reserved and m.sent < 4 and not t.blocked and p.starts[n] and p.starts[n] <= p.pos+15000 then
                if send(m.peer, "C " .. p.id .. "\n" .. p.chunks[n]) then
                    h.index = n+1
                    m.sent = m.sent+1
                else
                    t.blocked = true
                end
            end
        end
    end
    for phase = 1, 2 do
        for _, t in ipairs(targets) do
            local p, h = t.p, t.h
            -- A first position certifies at least two seconds of onsets or a short ending.
            local covered = p.starts[h.index] or p.cover
            if (phase == 1 and not h.synced and covered >= math.min(p.pos+2000,p.ms))
                or (phase == 2 and h.synced and not t.positionSent) then
                if send(t.m.peer, "P " .. p.id .. " " .. p.pos .. " " .. t.gain) then
                    h.synced, t.positionSent = true, true
                end
            end
        end
    end
end

-- STOP (also CLEAR SCORE). Solo it ends the performance and puts the instrument away. In a group
-- the leader's STOP stops everyone and halts the set: the song stays loaded (or one already staged
-- behind it takes its place), a requested one not yet offered loses its turn, and every member's
-- instrument is put away. Anyone else drops out of the song under way and sits out the rest of the
-- set (REJOIN, or the next PERFORM, brings them back); before a song starts they can only cancel
-- their own upload. 'quiet': no refusal (death, downed, leaving the emote).
local function stop(m, quiet)
    local g = m.group
    if not g then
        retire(m.own)
        return clear_visual(m, false, true)
    end
    local p = g.score
    if g.members[1] ~= m then
        if p and p.started and not p.finished then
            m.out = true
            drop_parts(m, p)
            clear_visual(m, false, true)
            update_group(g, true)
        elseif p and p.owner == m and not p.ready then
            retire(p)
            update_group(g, true)
        elseif not quiet then
            refuse(m, "stop")
        end
        return
    end
    g.running, g.autoAt, g.awaiting = false, nil, nil
    retire(p)
    for _, member in ipairs(g.members) do clear_visual(member, false, true) end
    update_group(g, true)
    update_set(g)
end

-- "W <0|1>": the leader sets the group to repeat; solo repeat is the client's own.
local function set_loop(m, arg)
    local g = m.group
    if not g then return refuse(m, "group") end
    if g.members[1] ~= m then return refuse(m, "loop") end
    if arg ~= "0" and arg ~= "1" then return refuse(m, "invalid") end
    g.loop = arg == "1"
    update_set(g, true)
end

-- The player left the playing emote (jumped, crouched, Exit Emote, another emote...): it ends like STOP. A held
-- instrument is put away, and the attachment editor's pose simply ends.
local function emote_ended(m)
    local vis = m.visual
    if vis and vis.anim then
        vis.anim = nil
        if vis.p.finished then clear_visual(m, false, true) else stop(m, true) end
    elseif m.held and m.held.anim then
        m.held.anim = nil
        drop_hold(m)
    else
        m.posing = nil
    end
end

local function refresh_peer(peer)
    local m = peers[peer]
    if m then refresh(m) end
end

return {
    connect=function(peer, name)
        if peers[peer] then return end
        repeat nextalias = nextalias % 999 + 1 until not aliases[nextalias]
        local m = {peer=peer, alias=nextalias, name=sf.clean(name,48), heard={}, hidden={}}
        if m.name == "" then m.name = "Player" end
        peers[peer], aliases[m.alias], members[#members+1] = m, m, m
        refresh(m)
    end,
    identity=refresh_peer,
    ability_level=function(actor, detail)
        if sf.split(detail, " ", 2)[1] ~= skill then return end
        local peer = sf.actor_peer(actor)
        if peer then refresh_peer(peer) end
    end,
    death=function(peer)
        local m = peers[peer]
        if m then stop(m, true); clear_visual(m); drop_hold(m) end
    end,
    downed=function(peer, detail)
        local m = detail == "1" and peers[peer]
        if m then stop(m, true); clear_visual(m); drop_hold(m) end
    end,
    anim_end=function(peer)
        local m = peers[peer]
        if m then emote_ended(m) end
    end,
    disconnect=function(peer)
        local m = peers[peer]
        if not m then return end
        peers[peer], aliases[m.alias] = nil, nil
        for i, player in ipairs(members) do
            if player == m then table.remove(members, i); break end
        end
        exit_group(m)
        retire(m.own)
        clear_visual(m)
        drop_hold(m)
    end,
    message=function(peer, msg)
        local m = peers[peer]
        if not m then return end
        local command, arg = msg:sub(1, 1), msg:sub(3)
        if msg == "Q" then
            refresh(m)
            send_invite(m, sf.send_to)
        elseif not current(m) then
            return
        elseif msg == "S" then stop(m)
        elseif msg == "X" then candidates(m)
        elseif msg == "V" then
            local group = m.group
            exit_group(m)
            send_group(m, sf.send_to)
            if group then update_group(group, true) end
        elseif msg == "U" then start_set(m)
        elseif msg == "U A" then auto_start(m)
        elseif msg:sub(1, 2) == "C\n" then chunk(m, arg)
        elseif msg:sub(2, 2) == " " then
            if command == "H" then offer(m, msg)
            elseif command == "L" then learn(m, arg)
            elseif command == "F" then found(m, arg)
            elseif command == "T" then change_part(m, arg)
            elseif command == "I" then invite(m, C.uint(arg, 999))
            elseif command == "J" then join(m, C.uint(arg, 999))
            elseif command == "N" then
                -- "N <parts>" for this member, "N <parts> <alias>" the leader dealing a member's
                local f = sf.split(arg, " ", 3)
                local parts = f[1] == "0" and 0 or C.channels(f[1])
                -- an alias that is no longer connected is refused, never read as the sender's own
                local target = m
                if f[2] then target = aliases[C.uint(f[2], 999) or 0] end
                if not parts or #f > 2 then refuse(m, "part")
                elseif not target then refuse(m, "group")
                else change_part(m, nil, parts, target) end
            elseif command == "A" then cue(m, arg)
            elseif command == "B" then edit_set(m, arg)
            elseif command == "Z" then show_visual(m, C.uint(arg, 99))
            elseif command == "Y" or command == "M" or command == "O" then appearance(m, command, arg)
            elseif command == "P" then pose(m, arg)
            elseif command == "D" then toggle_hold(m, arg)
            elseif command == "W" then set_loop(m, arg)
            else refuse(m, "invalid") end
        else
            refuse(m, "invalid")
        end
    end,
    tick=tick, config=configure,
}
