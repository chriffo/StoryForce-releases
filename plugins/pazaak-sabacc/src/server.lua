-- Pazaak and Classic Sabacc table server, card message version 3. PROTOCOL.md is the contract;
-- RULES.md is the game authority. Connection handles come from the host, never from packet
-- contents, and no client-supplied text is ever echoed back (names come from the host; a
-- player's own custom deck is sent back only to that player, re-encoded from the checked cards).
--
-- HOST BUDGET (per event): 64 host calls (sf.now + every sf.send_to), 100 000 instructions.
-- The most one table operation ever sends is 2 seats + MAX_WATCHERS = 10 messages, plus at
-- most 2 direct replies to the requester; a request touches at most three tables (its own,
-- a join/watch target, both possibly expiring), so it stays under 1 + 31 calls before the
-- lobby push. Only tick can touch several tables; it stops while fewer than 10 sends remain
-- (the rest expire on the next tick, their deadlines having already passed). Lobby pushes
-- (flush) run last in every event and push only while sends < PUSH_SENDS, so a message or
-- disconnect stays <= 1 + PUSH_SENDS = 61 calls; tick's expiry loop can end at 52 + 10 = 62
-- sends (flush then sends nothing), so tick stays <= 63. Tick's second loop, the publishes a
-- rename or a login left due (t.due), stops under the same guard, so the bound holds.
-- sf.player_info (its own 64 an event) and sf.data are not host calls; a connect reads one data key, an identity event
-- reads or writes one, a deck save writes one (the data budgets are 48 reads and 8 writes).
--
-- PAYLOAD SIZES (limit 2048). Lobby worst case: header "kind=lobby\nprotocol=3" 21 +
-- "\nnotice=table_abandoned" 23 + "\nack=1000000000" 15 = 59; each table line
-- "\ntable_8=" 9 + id 10 + ",sabacc,play," 13 + name 24 + "," + name 24 + "," + detail
-- (pazaak "<set 10>,3,3,8" 16 / sabacc "5,200,200,8" 11) 16 + clock ",1" 2 = 100; 8 x 100 =
-- 800; total 859.
-- State worst case (sabacc reveal, 9-card hands, every number at its widest): fixed fields
-- about 530 bytes + hand/hand1/hand2 3 x (6 + 9 x 3) = 99 + notice 23 + ack 15 = under 700.
-- Pazaak: boards 2 x (7 + 9 x 4) = 86 (a side card is "s-6", a flip card "f-6"), fixed fields about 480: under 600;
-- waiting adds "\ncustom=" + 10 x 3 = 38 and "\naccount=1". Both far below 2048.
local MAX_PEERS,MAX_TABLES,MAX_WATCHERS=64,8,8
local TURN_LIMIT,IDLE_LIMIT=90,120     -- RULES.md: turns/readiness 90 s; waiting/finished 120 s
-- A waiting table's 120 s restart on every choice a seated player makes before the deal (preset,
-- deck, clock, ready) and on `touch`, which the side deck builder sends while it is open (its
-- edits stay on the client until SAVE DECK). A touch restarts the clock at most once in
-- TOUCH_GAP seconds, so the publish it causes is paced whatever the client sends.
local TOUCH_GAP=10
-- A table with its clock off (t.timed false, chosen before the deal) has NO deadline while a
-- match is in play or between sets/hands (t.deadline nil, limit 0); waiting and finished
-- tables still close after IDLE_LIMIT, so an empty or decided table never holds a slot.
local MAX_NUMBER=1000000000
local RATE=10                           -- accepted requests per peer per second
local peers,npeers,refused,nrefused,tables,next_id={},0,{},0,{},0
local sends=0                           -- sf.send_to calls made in the current event
-- LOBBY PUSH. A "lobby viewer" is a peer whose latest view from us was a lobby (so it is
-- neither seated nor watching). `gen` counts lobby changes a viewer would act on (bump());
-- each viewer remembers the gen it last received. flush() pushes the current lobby to viewers
-- that are behind, at most once per viewer per tick interval (`ticks`, about 1 s) and only
-- while fewer than PUSH_SENDS sends were made in this event; whoever is skipped stays behind
-- and is served by a later event or tick. Pushes never touch rate windows.
local PUSH_SENDS=60                     -- flush stops here: 1 (sf.now) + 60 + slack < 64 calls
local gen,dirty,ticks=0,false,0

-- Actions whose argument is not empty; every other action requires arg == "".
local HAS_ARG={create=true,preset=true,side=true,lock=true,trade=true,clock=true,deck=true}
-- Actions that do not open a new decision window: they never reset the turn clock unless the
-- turn, phase or round changes as a result (an optional card/field choice or one player's
-- readiness does not buy more thinking time).
local FREE={side=true,lock=true,next=true,preset=true,ready=true,deck=true}
-- CUSTOM DECKS. One per player (p.deck, checked cards, or nil). p.acct is the account it belongs
-- to: > 0 it is kept on that StoryForce account (sf.data "account" scope, key DECK); 0 the player
-- is not logged in and it lasts only for this session; -1 not read yet. sf.data is never called
-- for a player who is not logged in (the host would print a login hint in their console).
local DECK="deck"

local function flag(b) return b and "1" or "0" end
local function find(id)
    for slot=1,MAX_TABLES do local t=tables[slot];if t and t.id==id then return t end end
end
local function set_deadline(t,now,limit) t.deadline=now+limit;t.limit=limit end
-- The deadline for a decision in play or between sets/hands: none at a table without a clock.
local function turn_deadline(t,now)
    if t.timed then set_deadline(t,now,TURN_LIMIT) else t.deadline,t.limit=nil,0 end
end
-- Whole seconds until the deadline, rounded up, never negative (sf.now is a float); 0 with none.
local function remaining(t,now)
    if not t.deadline then return 0 end
    local r=t.deadline-now
    if r<=0 then return 0 end
    return (-((-r)//1))|0
end

local function bump() gen=gen+1;dirty=true end
local function deliver(peer,text)
    local p=peers[peer]
    p.viewer=false              -- lobby() sets it back after delivering a lobby
    if p.notice then text=text.."\nnotice="..p.notice;p.notice=nil end
    sends=sends+1;sf.send_to(peer,text.."\nack="..p.seq)
end
local function send_error(peer,code,ack)
    sends=sends+1;sf.send_to(peer,"kind=error\nprotocol=3\ncode="..code.."\nack="..ack)
end

local function detail(t)
    local g=t.game
    if t.kind=="pazaak" then
        if not g then return "0,0,0,"..#t.watchers end
        return g.round..","..g.wins[1]..","..g.wins[2]..","..#t.watchers
    end
    if not g then return "0,100,100,"..#t.watchers end
    return g.hand_number..","..g.chips[1]..","..g.chips[2]..","..#t.watchers
end
local function lobby_text()
    local s="kind=lobby\nprotocol=3"
    for slot=1,MAX_TABLES do
        local t=tables[slot]
        if t then
            local open=not t.game and not t.seat[2]
            s=s.."\ntable_"..slot.."="..t.id..","..t.kind..","..(open and "open" or "play")..","..t.names[1]..","..t.names[2]..","..detail(t)..","..flag(t.timed)
        end
    end
    return s
end
local function lobby(peer,text)
    deliver(peer,text or lobby_text())
    local p=peers[peer];p.viewer=true;p.seen=gen;p.urgent=false
end
-- Push the lobby to viewers that have not seen the latest change (see LOBBY PUSH above).
-- Pass 1 serves players just returned to the lobby by close() (`urgent`: they carry the
-- notice and are not held by the once-per-tick gate); pass 2 everyone else, gated.
local function flush()
    if not dirty then return end
    local text,behind
    for pass=1,2 do
        for peer,p in pairs(peers) do
            if p.viewer and p.seen~=gen and (pass==2 or p.urgent) then
                if sends>=PUSH_SENDS or (pass==2 and p.pushed==ticks) then behind=true
                else text=text or lobby_text();lobby(peer,text);p.pushed=ticks end
            end
        end
    end
    dirty=behind or false
end

-- Everything any viewer of the table may see (PROTOCOL.md "Privacy").
local function public(t,now)
    local g=t.game
    local s="kind=state\nprotocol=3\nid="..t.id.."\nrevision="..t.revision.."\ngame="..t.kind..
        "\nname1="..t.names[1].."\nname2="..t.names[2].."\npresent1="..flag(t.seat[1]).."\npresent2="..flag(t.seat[2])..
        "\nwatchers="..#t.watchers.."\nremaining="..remaining(t,now).."\nlimit="..t.limit.."\ntimed="..flag(t.timed)
    if not g then
        return s.."\nphase=waiting\nturn=0\nready1="..flag(t.ready[1]).."\nready2="..flag(t.ready[2])
    end
    s=s.."\nphase="..g.phase.."\nturn="..g.turn.."\nround="..g.round.."\nwinner="..g.winner.."\nmatch="..g.match_winner..
        "\nreason="..g.reason.."\nready1="..flag(g.ready[1]).."\nready2="..flag(g.ready[2]).."\nwins1="..g.wins[1].."\nwins2="..g.wins[2]
    if t.kind=="pazaak" then
        -- a side card on a board is "s" + its value and a flip card "f" + its played value, so
        -- everyone (a watcher who came in mid-set too) can tell them from the main cards
        local function board(i) local b={};for j,v in ipairs(g.boards[i]) do b[j]=(g.flips[i][j] and "f" or g.sides[i][j] and "s" or "")..v end;return C.join(b,",") end
        return s.."\nboard1="..board(1).."\nboard2="..board(2)..
            "\ntotal1="..C.sum(g.boards[1]).."\ntotal2="..C.sum(g.boards[2])..
            "\nstand1="..flag(g.stood[1]).."\nstand2="..flag(g.stood[2])..
            "\nside1="..#g.hands[1].."\nside2="..#g.hands[2].."\nused="..flag(g.used)
    end
    local h1,h2=g.hands[1],g.hands[2]
    s=s.."\nhandno="..g.hand_number.."\nlead="..g.lead.."\nchips1="..g.chips[1].."\nchips2="..g.chips[2]..
        "\npot="..g.pot.."\nsabacc_pot="..g.sabacc_pot.."\nbet="..g.bet.."\nbettor="..g.bettor.."\ncaller="..(g.caller or 0)..
        "\ncount1="..#h1.."\ncount2="..#h2.."\nlock1="..g.locked[1].."\nlock2="..g.locked[2]..
        "\nfield1="..(h1[g.locked[1]] or 0).."\nfield2="..(h2[g.locked[2]] or 0)..
        "\nfieldused="..flag(g.field_used).."\ndice="..g.dice[1]..","..g.dice[2].."\nshifted="..flag(g.shifted)..
        "\nreveal="..flag(g.reveal)
    if g.reveal then s=s.."\nhand1="..C.join(h1,",").."\nhand2="..C.join(h2,",") end
    return s
end
-- What only the player in `seat` may additionally see: their own preset, custom deck and whether
-- it is kept on an account (before the deal), or their hand.
local function private(t,seat)
    if seat==0 then return "\nseat=0" end
    if not t.game then
        if t.kind~="pazaak" then return "\nseat="..seat end
        local p=peers[t.seat[seat]]
        return "\nseat="..seat.."\npreset="..t.presets[seat].."\ncustom="..C.join(p.deck or {},",").."\naccount="..flag(p.acct>0)
    end
    return "\nseat="..seat.."\nhand="..C.join(t.game.hands[seat],",")
end
local function publish(t,now,except)
    t.due=nil
    local base=public(t,now)
    for s=1,2 do local peer=t.seat[s];if peer and peer~=except then deliver(peer,base..private(t,s)) end end
    for _,peer in ipairs(t.watchers) do if peer~=except then deliver(peer,base.."\nseat=0") end end
end

-- The table the peer is seated at (seat 1/2) or watching (seat 0), or nil.
local function current(p)
    if p.table~=0 then
        local t=find(p.table)
        if t then return t,(t.seat[1]==p.peer and 1 or 2) end
        p.table=0
    end
    if p.watch~=0 then
        local t=find(p.watch)
        if t then return t,0 end
        p.watch=0
    end
end
local function view(peer,now)
    local t,seat=current(peers[peer])
    if t then deliver(peer,public(t,now)..private(t,seat)) else lobby(peer) end
end

-- Remove the table and return every attached seat and watcher to the lobby with a notice.
-- Nothing is sent here: they become lobby viewers that are behind, and the flush() at the
-- end of the event sends each ONE lobby carrying the notice and every change of the event
-- (the requester, `except`, gets it as its answer instead).
local function close(t,notice)
    tables[t.slot]=nil;bump()
    local function back(p) p.notice=notice;p.viewer=true;p.seen=-1;p.urgent=true end
    for s=1,2 do
        local peer=t.seat[s]
        if peer then local p=peers[peer];p.table=0;back(p) end
    end
    for _,peer in ipairs(t.watchers) do local p=peers[peer];p.watch=0;back(p) end
end
local function unwatch(t,peer,now)
    local w=t.watchers
    if #w==MAX_WATCHERS then bump() end   -- watching this table is possible again
    for i=1,#w do if w[i]==peer then C.remove(w,i);break end end
    peers[peer].watch=0
    publish(t,now,peer)
end
-- A seated player leaves (explicitly, or by disconnecting). `why` is the forfeit reason code.
local function leave(peer,now,why)
    local p=peers[peer];local t,seat=current(p)
    p.table=0
    if not t or seat==0 then return end
    if not t.game then
        if seat==2 then
            -- The joiner left before the deal: the table is open again for the creator.
            t.seat[2]=nil;t.names[2]="";t.ready={false,false};t.presets[2]="balanced"
            t.revision=t.revision+1;set_deadline(t,now,IDLE_LIMIT);bump()
            peers[t.seat[1]].notice="opponent_left";publish(t,now,peer)
        else
            t.seat[1]=false;close(t,"host_left")
        end
        return
    end
    t.seat[seat]=false
    if t.game.phase~="finished" then R.forfeit(t.game,seat,why);t.revision=t.revision+1 end
    if not t.seat[1] and not t.seat[2] then close(t,"table_abandoned");return end
    set_deadline(t,now,IDLE_LIMIT);publish(t,now,peer)
end
-- Apply the table's deadline. True when something changed (closed, or forfeited).
local function expired(t,now,except)
    if not t.deadline or now<t.deadline then return false end
    local g=t.game
    if not g or g.phase=="finished" then close(t,"table_expired");return true end
    if g.phase=="between" then
        if g.ready[1]==g.ready[2] then close(t,"table_inactive");return true end
        R.forfeit(g,g.ready[1] and 2 or 1,"ready_timeout")
    else R.forfeit(g,g.turn,"turn_timeout") end
    t.revision=t.revision+1;set_deadline(t,now,IDLE_LIMIT);publish(t,now,except);return true
end

-- Keep the player's custom deck on their account. False (and a notice) when the host refused.
-- opts.account: the host resolves the owner live, but a login reaches us as an event later, so a
-- login and a deck in one packet would otherwise write this deck to the new account ("stale").
local function save(p)
    if p.acct<1 or sf.data.put("account",DECK,{v=1,cards=C.join(p.deck,",")},{who=p.peer,account=p.acct}) then return true end
    p.notice="deck_unsaved";return false
end
-- Re-read who the peer is (player.identity): the current name, and on a login, logout or account
-- switch, whose deck they hold. A seated player's table gets the new name, and before the deal
-- the new deck (a custom choice then clears that player's Ready); the table is published from the
-- next tick (t.due), so a burst of renames costs one publish a second. A name is not game state:
-- it goes out with the same revision, so a rename never makes the opponent's next click stale.
-- A deck change is (it can clear a Ready), so it moves the revision at once.
local function refresh(p)
    local info=sf.player_info(p.peer)
    local acct=info and info.account or 0
    local t,seat=current(p)
    seat=t and seat or 0
    if info and C.safe_name(info.name)~=p.name then
        p.name=C.safe_name(info.name)
        if seat>0 then t.names[seat]=p.name;t.due=true;bump() end
    end
    if acct==p.acct then return end
    local unsaved=p.deck and p.acct==0   -- built while logged out: the new account keeps it
    p.acct=acct
    if acct==0 then p.deck=nil
    elseif unsaved then save(p)
    else
        local v=sf.data.get("account",DECK,{who=p.peer,account=acct})
        p.deck=type(v)=="table" and C.parse_deck(v.cards) or nil
    end
    if seat>0 and not t.game and t.kind=="pazaak" then
        if t.presets[seat]=="custom" then t.ready[seat]=false end
        t.revision=t.revision+1;t.due=true
    end
end
local function admit(peer,name)
    peers[peer]={peer=peer,name=name,seq=0,table=0,watch=0,window=-1,requests=0,viewer=false,seen=0,pushed=-1,acct=-1}
    npeers=npeers+1
    refresh(peers[peer])
end
-- The deck a seat plays with: a preset's cards, or the seated player's custom deck checked again;
-- nil and a refusal code when there is none or it breaks the rules.
local function side_deck(t,seat)
    local name=t.presets[seat]
    if name~="custom" then return R.presets[name] end
    local p=peers[t.seat[seat]]
    if not p or not p.deck then return nil,"no_deck" end
    return C.deck(p.deck)
end

-- One request. Returns nil on success or an error code (PROTOCOL.md "Errors").
local function dispatch(peer,p,now,action,id,revision,arg)
    if not HAS_ARG[action] and arg~="" then return "invalid" end
    local t,seat=current(p)
    if t and expired(t,now,peer) then t,seat=current(p) end
    if action=="sync" then return end
    if action=="create" then
        if t then return "busy" end
        if id~=0 or revision~=0 or (arg~="pazaak" and arg~="sabacc") then return "invalid" end
        local slot
        for i=1,MAX_TABLES do if not tables[i] then slot=i;break end end
        if not slot then return "no_slot" end
        if next_id>=MAX_NUMBER then return "id_exhausted" end
        next_id=next_id+1;refresh(p)   -- the name the player has now, not the one they connected with
        t={id=next_id,slot=slot,revision=1,kind=arg,seat={peer},names={p.name,""},ready={false,false},
            presets={"balanced","balanced"},watchers={},timed=true}
        set_deadline(t,now,IDLE_LIMIT);tables[slot]=t;p.table=t.id;bump();return
    elseif action=="join" or action=="watch" then
        if t then return "busy" end
        if revision~=0 then return "invalid" end
        local target=find(id)
        if target and expired(target,now,peer) then target=find(id) end
        if not target then return "no_table" end
        if action=="join" then
            if target.game or target.seat[2] then return "table_full" end
            refresh(p);target.seat[2]=peer;target.names[2]=p.name;p.table=target.id
            target.revision=target.revision+1;set_deadline(target,now,IDLE_LIMIT);bump()
        else
            if #target.watchers>=MAX_WATCHERS then return "table_full" end
            target.watchers[#target.watchers+1]=peer;p.watch=target.id
            if #target.watchers==MAX_WATCHERS then bump() end   -- now refuses watchers
        end
        publish(target,now,peer);return
    end
    if not t then return "no_table" end
    if id~=t.id then return "stale" end
    if action=="unwatch" then
        if seat~=0 then return "not_watching" end
        unwatch(t,peer,now);return
    end
    if seat==0 then return "watching" end
    if action=="leave" then leave(peer,now,"left");return end
    local g=t.game
    -- The side deck builder is open at this seat: the table is not idle. Not bound to the
    -- revision and never changes it; after the deal it does nothing (answered with the view).
    if action=="touch" then
        if not g and t.deadline and t.deadline-now<IDLE_LIMIT-TOUCH_GAP then
            set_deadline(t,now,IDLE_LIMIT);publish(t,now,peer)
        end
        return
    end
    -- A custom deck is private and does not depend on the table, so saving one is not bound to
    -- the revision (an opponent's Ready must not throw away a deck being saved). It also chooses
    -- CUSTOM. Checked here, and again before every deal.
    if action=="deck" and not g then
        if t.kind~="pazaak" then return "bad_preset" end
        local d,code=C.parse_deck(arg)
        if not d then return code end
        p.deck=d;save(p)
        t.presets[seat]="custom";t.ready[seat]=false
        t.revision=t.revision+1;set_deadline(t,now,IDLE_LIMIT);publish(t,now,peer);return
    end
    if revision~=t.revision then return "stale" end
    local turn,phase,round=g and g.turn,g and g.phase,g and g.round
    if not g then
        if action=="preset" then
            -- A side deck is private: changing it clears only this player's own Ready.
            if t.kind~="pazaak" or (arg~="custom" and not R.presets[arg]) then return "bad_preset" end
            if arg=="custom" and not p.deck then return "no_deck" end
            if t.presets[seat]==arg then return end
            t.presets[seat]=arg;t.ready[seat]=false
        elseif action=="clock" then
            -- Either seat sets the table's clock before the deal. A change clears both players'
            -- readiness, so the deal always has the agreement of both to the clock it runs with.
            if arg~="on" and arg~="off" then return "invalid" end
            if t.timed==(arg=="on") then return end
            t.timed=arg=="on";t.ready={false,false}
            if not t.seat[2] then bump() end   -- an open table's clock is part of choosing to join
        elseif action=="ready" then
            if not t.seat[2] then return "no_opponent" end
            if t.ready[seat] then return "already_ready" end
            if t.kind=="pazaak" then local d,code=side_deck(t,seat);if not d then return code end end
            t.ready[seat]=true
            if t.ready[1] and t.ready[2] then
                if t.kind=="pazaak" then
                    -- both decks checked again at the deal; one that no longer passes is not dealt
                    local d1,d2=side_deck(t,1),side_deck(t,2)
                    if d1 and d2 then t.game=R.pazaak(sf.random,{d1,d2}) else t.ready[d1 and 2 or 1]=false end
                else t.game=R.sabacc(sf.random) end
                if t.game then bump() end   -- the match started: set/hand 1 replaces 0
            end
        else return "bad_action" end
    else
        local ok,why=R.action(g,seat,action,arg)
        if not ok then return why end
    end
    t.revision=t.revision+1
    g=t.game
    if not g then set_deadline(t,now,IDLE_LIMIT)   -- a choice before the deal: the table is not idle
    elseif not FREE[action] or turn~=g.turn or phase~=g.phase or round~=g.round then
        if g.phase=="finished" then set_deadline(t,now,IDLE_LIMIT) else turn_deadline(t,now) end
    end
    publish(t,now,peer)
end

return {
    connect=function(peer,name)
        if peers[peer] or refused[peer] then return end
        name=C.safe_name(type(name)=="string" and name or "")
        if npeers<MAX_PEERS then admit(peer,name)
        elseif nrefused<MAX_PEERS then refused[peer]={name=name,last=-1};nrefused=nrefused+1 end
    end,
    disconnect=function(peer)
        sends=0
        if refused[peer] then refused[peer]=nil;nrefused=nrefused-1 end
        local p=peers[peer];if not p then return end
        local now=sf.now();local t,seat=current(p)
        if t then if seat==0 then unwatch(t,peer,now) else leave(peer,now,"disconnect") end end
        peers[peer]=nil;npeers=npeers-1
        flush()
    end,
    shutdown=function() peers,npeers,refused,nrefused,tables={},0,{},0,{};dirty=false end,
    tick=function()
        sends=0;ticks=ticks+1;local now=sf.now()
        for slot=1,MAX_TABLES do
            if sends>63-1-(2+MAX_WATCHERS) then break end
            local t=tables[slot];if t then expired(t,now) end
        end
        -- a rename or a login left these tables to be published (see refresh)
        for slot=1,MAX_TABLES do
            if sends>63-1-(2+MAX_WATCHERS) then break end
            local t=tables[slot];if t and t.due then publish(t,now) end
        end
        flush()
    end,
    -- player.identity: a login, logout, character switch or rename (no data: read it again)
    identity=function(peer)
        sends=0
        local p=peers[peer];if p then refresh(p);flush() end
    end,
    message=function(peer,payload)
        sends=0
        local p=peers[peer]
        if not p then
            -- Refused at connect (peer table full): admit now if room, else one error per second.
            local r=refused[peer];if not r then return end
            if npeers<MAX_PEERS then refused[peer]=nil;nrefused=nrefused-1;admit(peer,r.name);p=peers[peer]
            else
                local now=sf.now()
                if now-r.last>=1 then r.last=now;send_error(peer,"server_full",0) end
                return
            end
        end
        local now=sf.now()
        if now-p.window>=1 then p.window=now;p.requests=0 end
        p.requests=p.requests+1
        if p.requests>RATE then
            -- Exactly one reply per rate window (>= 1 s), so the reply path cannot amplify.
            if p.requests==RATE+1 then send_error(peer,"rate_limited",p.seq) end
            return
        end
        if #payload>256 then send_error(peer,"too_large",p.seq);return end
        local tag=string.sub(payload,1,4)
        if tag=="PS1|" or tag=="PS2|" then send_error(peer,"protocol",p.seq);return end
        local parts=C.split(payload,"|")
        if #parts~=6 or parts[1]~="PS3" then send_error(peer,"invalid",p.seq);return end
        local seq,id,revision=C.uint(parts[2],MAX_NUMBER),C.uint(parts[3],MAX_NUMBER),C.uint(parts[4],MAX_NUMBER)
        if not seq or seq<1 or not id or not revision then send_error(peer,"invalid",p.seq);return end
        -- A replayed or reordered request is never executed; it is answered with the current view.
        if seq<=p.seq then view(peer,now);return end
        p.seq=seq
        local code=dispatch(peer,p,now,parts[5],id,revision,parts[6])
        if code then send_error(peer,code,seq) end
        view(peer,now)
        flush()   -- after the requester's own reply: it is never pushed in its own event
    end
}
